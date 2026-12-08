extends RefCounted
## 0.4.62 扯肠时体内肠管的平滑位移曲线（t146u）。
## 旧做法（直线段 + smoothstep 混合）在体内扯肠处弯曲半径低至 0.2~5 mm、单步折角可达 100°，且管被压缩。
## 新做法：每侧在 CPU 上算一条三次 Bezier 中心线：起点 = 创口锚点、起始切线 = 拉直方向，
## 终点 = 原路线上离断端 Lt 处的点、终点切线 = 原路线切线（C1 接回原位，无折角）；
## 句柄长度在小网格里取「最大曲率 + 弧长压缩 / 拉伸惩罚」最小者，并随时间低通（逐帧连续）。
## 结果按等弧长取 N 个点（位置 + 单位切线）上传为 uniform 数组，着色器用三次 Hermite 取值（不重建网格）。

const N := 16
const MULT := 1.4       # Lt = MULT * |锚点 - 断端原位置|（0.4.63：3.0 → 1.6，过渡更紧贴）
const LT_MIN := 0.045
const LT_MAX := 0.14
const HS := [0.1, 0.2, 0.35, 0.5, 0.7, 1.0]
const MS := [1.0, 1.35, 1.8]   # 长度倍数候选
const M_PENALTY := 25.0         # 每多 1 倍长度的代价（1/m 曲率当量），偏好紧贴
const SEARCH_EVERY := 5
const H_RESPONSE := 0.12   # 句柄低通时间常数（秒）
const LT_RESPONSE := 0.15  # 受影响长度低通时间常数（秒）：弧长拉伸比逐帧连续
const CURV_SAMPLES := 20

static var _basis_ready := false
static var _b := PackedFloat32Array()   # CURV_SAMPLES * 4（位置基）
static var _d := PackedFloat32Array()   # 一阶导基
static var _e := PackedFloat32Array()   # 二阶导基


static func _init_basis() -> void:
	if _basis_ready:
		return
	_basis_ready = true
	for i in CURV_SAMPLES:
		var u := float(i) / float(CURV_SAMPLES - 1)
		var w := 1.0 - u
		_b.append_array([w * w * w, 3.0 * w * w * u, 3.0 * w * u * u, u * u * u])
		_d.append_array([-3.0 * w * w, 3.0 * w * w - 6.0 * w * u, 6.0 * w * u - 3.0 * u * u, 3.0 * u * u])
		_e.append_array([6.0 * w, -12.0 * w + 6.0 * u, 6.0 * w - 12.0 * u, 6.0 * u])


static func bezier(p: Array, u: float) -> Vector3:
	var w := 1.0 - u
	return p[0] * (w * w * w) + p[1] * (3.0 * w * w * u) + p[2] * (3.0 * w * u * u) + p[3] * (u * u * u)


static func bezier_d(p: Array, u: float) -> Vector3:
	var w := 1.0 - u
	return (p[1] - p[0]) * (3.0 * w * w) + (p[2] - p[1]) * (6.0 * w * u) + (p[3] - p[2]) * (3.0 * u * u)


## 沿路线最大曲率 + 弧长比惩罚；越小越好。
static func _cost(p: Array, lt: float) -> float:
	var kmax := 0.0
	var arc := 0.0
	var prev := Vector3.INF
	for i in CURV_SAMPLES:
		var pos: Vector3 = p[0] * _b[i * 4] + p[1] * _b[i * 4 + 1] + p[2] * _b[i * 4 + 2] + p[3] * _b[i * 4 + 3]
		var d1: Vector3 = p[0] * _d[i * 4] + p[1] * _d[i * 4 + 1] + p[2] * _d[i * 4 + 2] + p[3] * _d[i * 4 + 3]
		var d2: Vector3 = p[0] * _e[i * 4] + p[1] * _e[i * 4 + 1] + p[2] * _e[i * 4 + 2] + p[3] * _e[i * 4 + 3]
		var l1 := d1.length()
		if l1 > 1e-6:
			kmax = maxf(kmax, d1.cross(d2).length() / (l1 * l1 * l1))
		if prev != Vector3.INF:
			arc += pos.distance_to(prev)
		prev = pos
	var r := arc / maxf(lt, 1e-4)
	return kmax + 300.0 * maxf(0.85 - r, 0.0) + 80.0 * maxf(r - 1.25, 0.0) + 40.0 * absf(r - 1.0)


## 小肠 along → 路线弧长（m）。取路线里该管的首尾静止弧长。
static func route_len(gr, kind: String) -> float:
	var s0 := -1.0
	var s1 := -1.0
	for i in gr.K.size():
		if gr.K[i] == kind:
			if s0 < 0.0:
				s0 = gr.S[i]
			s1 = gr.S[i]
	return maxf(s1 - s0, 0.05)


## 构建一侧曲线。side = -1（a < edge）/ +1（a > edge）；anchor / dir 世界坐标（dir 指向体内的单位向量）。
## prev = 上一帧该侧的返回值（{} = 无，直接取最优）。返回 {} 表示失败。
static func build(gr, kind: String, ls: float, anchor: Vector3, dir: Vector3, side: int, edge: float, prev: Dictionary, dt: float, frame: int) -> Dictionary:
	_init_basis()
	var sc: Dictionary = gr.call("sample_along", kind, clampf(edge, 0.0, 1.0), true)
	if sc.is_empty():
		return {}
	var c_edge: Vector3 = sc["pos"]
	var room := (edge if side < 0 else 1.0 - edge) * ls
	var lt_base := clampf(MULT * anchor.distance_to(c_edge), LT_MIN, LT_MAX)
	var d0 := dir.normalized()
	# 0.4.63：每 SEARCH_EVERY 帧在「长度倍数 × 两端句柄」网格里重搜最优（偏好短 = 紧贴），其余帧沿用；
	# 实际使用的长度与句柄都低通跟随，逐帧连续。
	var h_best := Vector2(0.4, 0.4)
	var m_best := 1.0
	var cnt := 0
	if not prev.is_empty():
		h_best = prev["h_best"]
		m_best = float(prev.get("m_best", 1.0))
		cnt = int(prev["cnt"])
	if prev.is_empty() or (cnt + (0 if side < 0 else 2)) % SEARCH_EVERY == 0:
		var best_cost := INF
		for m in MS:
			var ltc := maxf(minf(lt_base * float(m), room), 0.012)
			var aec := clampf(edge + float(side) * ltc / ls, 0.0, 1.0)
			ltc = absf(aec - edge) * ls
			if ltc < 1e-3:
				continue
			var sec: Dictionary = gr.call("sample_along", kind, aec, true)
			if sec.is_empty():
				continue
			var pec: Vector3 = sec["pos"]
			var t3c: Vector3 = -(sec["tangent"] as Vector3) if side < 0 else sec["tangent"]
			for h0 in HS:
				for h3 in HS:
					var p := [anchor, anchor + d0 * (h0 * ltc), pec - t3c * (h3 * ltc), pec]
					var c: float = _cost(p, ltc) + M_PENALTY * (float(m) - 1.0)
					if c < best_cost:
						best_cost = c
						h_best = Vector2(h0, h3)
						m_best = float(m)
	var lt := lt_base * m_best
	if not prev.is_empty():
		lt = lerpf(float(prev["lt_f"]), lt, 1.0 - exp(-maxf(dt, 0.0) / LT_RESPONSE))
	var lt_f := lt
	lt = maxf(minf(lt, room), 0.012)
	var ae := clampf(edge + float(side) * lt / ls, 0.0, 1.0)
	lt = absf(ae - edge) * ls
	if lt < 1e-3:
		return {}
	var se: Dictionary = gr.call("sample_along", kind, ae, true)
	if se.is_empty():
		return {}
	var pe: Vector3 = se["pos"]
	var tan_e: Vector3 = se["tangent"]
	var t3 := -tan_e if side < 0 else tan_e   # 沿 t 增大（远离断端）的方向
	var h := h_best
	if not prev.is_empty():
		var k := 1.0 - exp(-maxf(dt, 0.0) / H_RESPONSE)
		h = (prev["h"] as Vector2).lerp(h_best, k)
	var ctrl := [anchor, anchor + d0 * (h.x * lt), pe - t3 * (h.y * lt), pe]
	# 等弧长重采样 N 点
	var M := 96
	var us := PackedFloat32Array()
	var cum := PackedFloat32Array()
	var acc := 0.0
	var pp := anchor
	for i in M + 1:
		var u := float(i) / float(M)
		var q := bezier(ctrl, u)
		if i > 0:
			acc += q.distance_to(pp)
		pp = q
		us.append(u)
		cum.append(acc)
	var pos := PackedVector3Array()
	var tans := PackedVector3Array()
	var j := 0
	for n in N:
		var target := acc * float(n) / float(N - 1)
		while j < M - 1 and cum[j + 1] < target:
			j += 1
		var span := maxf(cum[j + 1] - cum[j], 1e-9)
		var uu := lerpf(us[j], us[j + 1], clampf((target - cum[j]) / span, 0.0, 1.0))
		pos.append(bezier(ctrl, uu))
		var dd := bezier_d(ctrl, uu)
		tans.append(dd.normalized() if dd.length_squared() > 1e-12 else d0)
	return {"pos": pos, "tan": tans, "h": h, "h_best": h_best, "m_best": m_best, "cnt": cnt + 1, "lt_f": lt_f, "lt": lt, "lb": acc, "tail": lt / ls, "ae": ae, "edge": edge, "side": side}


## 着色器同一套取值：三次 Hermite（位置）+ 切线线性插值再归一（t ∈ [0,1]，沿 t 增大 = 远离断端）。返回 {pos, tan}。
static func eval_table(pos: PackedVector3Array, tans: PackedVector3Array, t: float) -> Dictionary:
	var n := pos.size()
	var f := clampf(t, 0.0, 1.0) * float(n - 1)
	var i := mini(int(f), n - 2)
	var hh := f - float(i)
	var p0 := pos[i]
	var p1 := pos[i + 1]
	var t0 := tans[i]
	var t1 := tans[i + 1]
	var l := p0.distance_to(p1)
	var h2 := hh * hh
	var h3 := h2 * hh
	var q := p0 * (2.0 * h3 - 3.0 * h2 + 1.0) + t0 * (l * (h3 - 2.0 * h2 + hh)) + p1 * (-2.0 * h3 + 3.0 * h2) + t1 * (l * (h3 - h2))
	var tn := t0.lerp(t1, hh).normalized()
	return {"pos": q, "tan": tn}
