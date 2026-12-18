extends RefCounted
## t117u / t121u 内窥镜通过路径：[体外起点, 入口, GutRoute 体内节点子集…, (出口, 出口外端)]。
## 参数 s = 静止弧长（米，0 = 体外起点，length() = 末端）。位置每帧按蒙皮取（只蒙皮用到的节点子集，GutRoute.skin_indices）。
## 入口 / 出口点由插入位置提供的 Callable 每帧给世界坐标（肛门：OrganRig.anus_world；口腔：唇前一点）。
## 关口（gates）：路线段名在这些交界处切换时视为关口（回盲瓣 / 幽门 / 喉部），路径里按前进顺序记下 s。
class_name EndoscopePath

const NODE_STEP := 0.008         # 体内节点最小间距（米）
const EXT_LEN := 0.05            # 体外起点在入口外多远（米）
const EXIT_LEN := 0.15           # 从出口（嘴 / 肛门）穿出后最多能再伸出多远（米）
## 关口：段交界（两侧任意顺序）→ 名字
const GATE_DEFS := [
	{"id": "ileocecal", "label": "回盲瓣", "a": ["ileocecal", "ileum"], "b": ["ascending"]},
	# 经典小肠模式没有十二指肠，幽门后直接是空肠
	{"id": "pylorus", "label": "幽门", "a": ["pylorus", "antrum"], "b": ["duodenum_bulb", "jejunum"]},
	{"id": "throat", "label": "喉部", "a": ["pharynx", "oral_cavity"], "b": ["esophagus_cervical"]},
	# t124u 生殖道（ReproRoute 段名）：宫颈外口；输卵管口（关口就在 b 节点上——内口到输卵管口之间是宫腔里的一段直线）
	{"id": "cervix", "label": "宫颈", "a": ["vagina"], "b": ["cervix"]},
	{"id": "tube_l", "label": "左输卵管", "a": ["cavity", "cervix"], "b": ["tube_l_ostium", "tube_l_isthmus"], "at": "b"},
	{"id": "tube_r", "label": "右输卵管", "a": ["cavity", "cervix"], "b": ["tube_r_ostium", "tube_r_isthmus"], "at": "b"},
]

var ok := false
var site := ""
var route = null                 # GutRoute
var idx := PackedInt32Array()    # 体内节点（GutRoute 下标），按前进顺序
var S := PackedFloat32Array()    # 每个路径点的静止弧长
var RI := PackedInt32Array()     # 每个路径点对应的 GutRoute 下标（体外 / 入口 / 出口 = -1）
var entry_s := EXT_LEN           # 入口处 s
var exit_s := -1.0               # 出口处 s（无出口 = -1）
var head_fns: Array = []         # [体外起点, 入口] 的 Callable
var tail_fns: Array = []         # [出口, 出口外端] 的 Callable（可空）
var axis_fn: Callable            # 入口指向体内的单位轴（世界）
var exit_axis_fn: Callable       # 出口指向体外的单位轴（世界）
var gates: Array = []            # [{id, label, s}]，按 s 升序
var kind_range: Dictionary = {}  # 肠管类别 -> [s_min, s_max, along_at_s_min, along_at_s_max]
var seg_range: Dictionary = {}   # 路线段名 -> [s_min, s_max]
var _posed := PackedVector3Array()
var _posed_frame := -1
var _inner_k0 := 2               # 体内节点在 _posed 里的起始下标
## t132u：可选的每帧后处理（PackedVector3Array -> PackedVector3Array），阴道路径用它把阴道段钉到通道轴（撑开中心）上
var post_fn: Callable


## nodes：GutRoute 下标，按前进顺序；entry_rest / exit_rest：入口 / 出口的静止（绑定）坐标。
func build(p_site: String, p_route, nodes: PackedInt32Array, entry_rest: Vector3, entry_fn: Callable, p_axis_fn: Callable,
		exit_rest = null, exit_fn = null, p_exit_axis_fn = null) -> bool:
	ok = false
	site = p_site
	route = p_route
	axis_fn = p_axis_fn
	idx = PackedInt32Array()
	S = PackedFloat32Array()
	RI = PackedInt32Array()
	gates.clear()
	kind_range.clear()
	seg_range.clear()
	if route == null or not bool(route.ok) or nodes.size() < 2:
		return false
	var P: PackedVector3Array = route.P
	var SEG: PackedStringArray = route.SEG
	var last := Vector3.INF
	for k in nodes.size():
		var i := nodes[k]
		if i < 0 or i >= P.size():
			continue
		var keep := k == 0 or k == nodes.size() - 1 or last == Vector3.INF or P[i].distance_to(last) >= NODE_STEP
		# 关口两侧的节点必留（关口位置准确）
		if not keep and k + 1 < nodes.size() and SEG[nodes[k + 1]] != SEG[i]:
			keep = true
		if not keep and k > 0 and SEG[nodes[k - 1]] != SEG[i]:
			keep = true
		if keep:
			idx.append(i)
			last = P[i]
	if idx.size() < 2:
		return false
	var ax_cb: Callable = p_axis_fn
	head_fns = [func() -> Vector3: return (entry_fn.call() as Vector3) - (ax_cb.call() as Vector3) * EXT_LEN, entry_fn]
	S.append(0.0); RI.append(-1)
	S.append(EXT_LEN); RI.append(-1)
	var acc := EXT_LEN + entry_rest.distance_to(P[idx[0]])
	S.append(acc); RI.append(idx[0])
	for k in range(1, idx.size()):
		acc += P[idx[k]].distance_to(P[idx[k - 1]])
		S.append(acc)
		RI.append(idx[k])
	entry_s = EXT_LEN
	exit_s = -1.0
	tail_fns = []
	if exit_rest != null and exit_fn != null:
		exit_axis_fn = p_exit_axis_fn
		var ex_cb: Callable = exit_fn
		var exa: Callable = p_exit_axis_fn
		tail_fns = [ex_cb, func() -> Vector3: return (ex_cb.call() as Vector3) + (exa.call() as Vector3) * EXIT_LEN]
		acc += (exit_rest as Vector3).distance_to(P[idx[idx.size() - 1]])
		exit_s = acc
		S.append(acc); RI.append(-1)
		acc += EXIT_LEN
		S.append(acc); RI.append(-1)
	# 关口
	for k in range(1, idx.size()):
		var sa := SEG[idx[k - 1]]
		var sb := SEG[idx[k]]
		if sa == sb:
			continue
		for g in GATE_DEFS:
			if ((g["a"] as Array).has(sa) and (g["b"] as Array).has(sb)) or ((g["b"] as Array).has(sa) and (g["a"] as Array).has(sb)):
				var gs := S[k + 2] if str(g.get("at", "")) == "b" else 0.5 * (S[k + 1] + S[k + 2])
				gates.append({"id": g["id"], "label": g["label"], "s": gs})
	# 各肠管在路径上的范围（along 方向用于着色器撑开）
	var K: PackedStringArray = route.K
	var A: PackedFloat32Array = route.A
	for k in idx.size():
		var kind := K[idx[k]]
		var s := S[k + 2]
		if not kind_range.has(kind):
			kind_range[kind] = [s, s, A[idx[k]], A[idx[k]]]
		else:
			var r: Array = kind_range[kind]
			r[1] = s
			r[3] = A[idx[k]]
		var sg := SEG[idx[k]]
		if not seg_range.has(sg):
			seg_range[sg] = [s, s]
		else:
			seg_range[sg][1] = s
	_posed_frame = -1
	ok = true
	return true


func length() -> float:
	return S[S.size() - 1] if ok else 0.0


func point_count() -> int:
	return S.size()


func has_exit() -> bool:
	return exit_s > 0.0


## 丢弃同帧姿态更新前的世界点。
func invalidate_pose() -> void:
	_posed_frame = -1


func posed() -> PackedVector3Array:
	var f := Engine.get_process_frames()
	if f == _posed_frame and _posed.size() == S.size():
		return _posed
	_posed_frame = f
	_posed = PackedVector3Array()
	_posed.resize(S.size())
	_posed[0] = head_fns[0].call()
	_posed[1] = head_fns[1].call()
	var inner: PackedVector3Array = route.call("skin_indices", idx)
	for k in inner.size():
		_posed[k + 2] = inner[k]
	if not tail_fns.is_empty():
		_posed[S.size() - 2] = tail_fns[0].call()
		_posed[S.size() - 1] = tail_fns[1].call()
	if post_fn.is_valid():
		_posed = post_fn.call(_posed)
	return _posed


func _seg_index(s: float) -> int:
	var lo := 0
	var hi := S.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if S[mid] <= s:
			lo = mid
		else:
			hi = mid
	return lo


func _ij_t(s: float) -> Array:
	s = clampf(s, 0.0, length())
	var i := _seg_index(s)
	var j := mini(i + 1, S.size() - 1)
	var t := 0.0 if j == i else clampf((s - S[i]) / maxf(S[j] - S[i], 1e-9), 0.0, 1.0)
	return [i, j, t]


func position_at(s: float) -> Vector3:
	var pts := posed()
	var q := _ij_t(s)
	return pts[q[0]].lerp(pts[q[1]], q[2])


func tangent_at(s: float, h: float = 0.012) -> Vector3:
	var a := position_at(maxf(s - h, 0.0))
	var b := position_at(minf(s + h, length()))
	var d := b - a
	if d.length_squared() < 1e-12:
		return (axis_fn.call() as Vector3).normalized()
	return d.normalized()


## 离 s 最近的体内节点（GutRoute 下标）；不在体内（体外 / 出口外）返回 -1。
func route_index_at(s: float) -> int:
	if s < entry_s or (has_exit() and s > exit_s):
		return -1
	var q := _ij_t(s)
	var k: int = q[1] if float(q[2]) >= 0.5 else q[0]
	if RI[k] >= 0:
		return RI[k]
	# 入口 / 出口点：取相邻体内节点
	return idx[0] if k <= 2 else idx[idx.size() - 1]


func is_outside(s: float) -> bool:
	return s < entry_s - 1e-6 or (has_exit() and s > exit_s + 1e-6)


func segment_at(s: float) -> String:
	var ri := route_index_at(s)
	return "outside" if ri < 0 else str(route.SEG[ri])


func _lerp_route(s: float, arr) -> float:
	var q := _ij_t(s)
	var ra := RI[q[0]]
	var rb := RI[q[1]]
	if ra < 0 and rb < 0:
		var ri := route_index_at(s)
		return float(arr[ri]) if ri >= 0 else 0.0
	if ra < 0:
		ra = rb
	if rb < 0:
		rb = ra
	return lerpf(float(arr[ra]), float(arr[rb]), q[2])


func lumen_radius_at(s: float) -> float:
	if is_outside(s):
		return 0.0
	return _lerp_route(s, route.R)


func along_at(s: float) -> float:
	if is_outside(s):
		return -1.0
	return _lerp_route(s, route.A)


func route_arc_at(s: float) -> float:
	var ri := route_index_at(s)
	if ri < 0:
		return -1.0
	return _lerp_route(s, route.S)


func kind_at(s: float) -> String:
	var ri := route_index_at(s)
	return "" if ri < 0 else str(route.K[ri])


func sample_points(s0: float, s1: float, n: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(maxi(n, 0))
	for k in n:
		var t := float(k) / float(maxi(n - 1, 1))
		out[k] = position_at(lerpf(s0, s1, t))
	return out
