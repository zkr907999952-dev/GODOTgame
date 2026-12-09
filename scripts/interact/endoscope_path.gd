extends RefCounted
## t117u 内窥镜通过路径：体外起点 → 入口 → 体内中心线（肠道路线 GutRoute 的一段节点）。
## 参数 s = 静止弧长（米，0 = 体外起点，length() = 路径末端）；位置每帧按蒙皮取（只蒙皮用到的节点子集）。
## 每个插入位置（肛门 / 阴道 / 口腔）只需提供：入口点 + 入口轴（世界，每帧）、体内节点下标表（GutRoute 的节点序号，按前进顺序）。
## 见 endoscope_sites.gd。
class_name EndoscopePath

const NODE_STEP := 0.006         # 体内节点最小间距（米）：子集蒙皮，大肠 ≈ 1.3 m → 约 200 点
const EXT_LEN := 0.05            # 体外起点在入口外多远（米）

var ok := false
var site := ""
var route = null                 # GutRoute
var organs: Node = null
var idx := PackedInt32Array()    # 体内节点（GutRoute 下标），按前进顺序
var S := PackedFloat32Array()    # 每个路径点的静止弧长：[体外起点, 入口, 体内节点...]
var entry_s := EXT_LEN           # 入口处的 s
var entry_fn: Callable           # () -> Vector3 入口（世界）
var axis_fn: Callable            # () -> Vector3 入口指向体内的单位轴（世界）
var _posed := PackedVector3Array()
var _posed_frame := -1


## 体内节点表 + 入口（静止 / 绑定空间）建路径。entry_rest / axis_rest 用来算体外段与入口→第一个节点的静止弧长。
func build(p_site: String, p_organs: Node, p_route, nodes: PackedInt32Array, entry_rest: Vector3, p_entry_fn: Callable, p_axis_fn: Callable) -> bool:
	ok = false
	site = p_site
	organs = p_organs
	route = p_route
	entry_fn = p_entry_fn
	axis_fn = p_axis_fn
	idx = PackedInt32Array()
	S = PackedFloat32Array()
	if route == null or not bool(route.ok) or nodes.size() < 2:
		return false
	var P: PackedVector3Array = route.P
	# 子集：相邻保留节点静止间距 ≥ NODE_STEP，首尾必留
	var last := Vector3.INF
	for k in nodes.size():
		var i := nodes[k]
		if i < 0 or i >= P.size():
			continue
		if k == 0 or k == nodes.size() - 1 or last == Vector3.INF or P[i].distance_to(last) >= NODE_STEP:
			idx.append(i)
			last = P[i]
	if idx.size() < 2:
		return false
	S.append(0.0)
	S.append(EXT_LEN)
	var acc := EXT_LEN + entry_rest.distance_to(P[idx[0]])
	S.append(acc)
	for k in range(1, idx.size()):
		acc += P[idx[k]].distance_to(P[idx[k - 1]])
		S.append(acc)
	entry_s = EXT_LEN
	_posed_frame = -1
	ok = true
	return true


func length() -> float:
	return S[S.size() - 1] if ok else 0.0


func point_count() -> int:
	return S.size()


## 当前帧世界坐标（每帧最多算一次）：[体外起点, 入口, 体内节点...]
func posed() -> PackedVector3Array:
	var f := Engine.get_process_frames()
	if f == _posed_frame and _posed.size() == S.size():
		return _posed
	_posed_frame = f
	var e: Vector3 = entry_fn.call()
	var ax: Vector3 = axis_fn.call()
	var inner: PackedVector3Array = route.call("skin_indices", idx)
	_posed = PackedVector3Array()
	_posed.resize(S.size())
	_posed[0] = e - ax * EXT_LEN
	_posed[1] = e
	for k in inner.size():
		_posed[k + 2] = inner[k]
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


func position_at(s: float) -> Vector3:
	var pts := posed()
	s = clampf(s, 0.0, length())
	var i := _seg_index(s)
	var j := mini(i + 1, S.size() - 1)
	var t := 0.0 if j == i else clampf((s - S[i]) / maxf(S[j] - S[i], 1e-9), 0.0, 1.0)
	return pts[i].lerp(pts[j], t)


## 切线：取 s 前后各 h 的割线（比单段方向平滑，节点间不跳）。
func tangent_at(s: float, h: float = 0.012) -> Vector3:
	var a := position_at(maxf(s - h, 0.0))
	var b := position_at(minf(s + h, length()))
	var d := b - a
	if d.length_squared() < 1e-12:
		var ax: Vector3 = axis_fn.call()
		return ax.normalized()
	return d.normalized()


## 路径点 i（≥ 2）对应的 GutRoute 节点；体外 / 入口返回 -1。
func route_index_at(s: float) -> int:
	if s < S[min(2, S.size() - 1)]:
		return -1
	var i := _seg_index(s)
	var j := mini(i + 1, S.size() - 1)
	var t := 0.0 if j == i else clampf((s - S[i]) / maxf(S[j] - S[i], 1e-9), 0.0, 1.0)
	var k := (j if t >= 0.5 else i) - 2
	return idx[clampi(k, 0, idx.size() - 1)]


## 沿路径 s 处的段名（体外 = "outside"，入口到第一个节点之间 = 第一个节点的段）。
func segment_at(s: float) -> String:
	if s < entry_s:
		return "outside"
	var ri := route_index_at(s)
	if ri < 0:
		ri = idx[0]
	return str(route.SEG[ri])


## 肠腔半径（米）；体外返回 0。
func lumen_radius_at(s: float) -> float:
	if s < entry_s:
		return 0.0
	if s < S[2]:
		return float(route.R[idx[0]])
	var i := _seg_index(s)
	var j := mini(i + 1, S.size() - 1)
	var t := 0.0 if j == i else clampf((s - S[i]) / maxf(S[j] - S[i], 1e-9), 0.0, 1.0)
	return lerpf(float(route.R[idx[maxi(i - 2, 0)]]), float(route.R[idx[maxi(j - 2, 0)]]), t)


## 所在肠管 mesh 的 along（CUSTOM0.x）；体外返回 -1，入口到第一个节点之间取第一个节点的 along。
func along_at(s: float) -> float:
	if s < entry_s:
		return -1.0
	if s < S[2]:
		return float(route.A[idx[0]])
	var i := _seg_index(s)
	var j := mini(i + 1, S.size() - 1)
	var t := 0.0 if j == i else clampf((s - S[i]) / maxf(S[j] - S[i], 1e-9), 0.0, 1.0)
	return lerpf(float(route.A[idx[maxi(i - 2, 0)]]), float(route.A[idx[maxi(j - 2, 0)]]), t)


## 对应的 GutRoute 静止弧长（GutSegments.id_at_arc 用）；体外 / 入口段返回第一个体内节点的弧长。
func route_arc_at(s: float) -> float:
	if s < S[min(2, S.size() - 1)]:
		return float(route.S[idx[0]])
	var i := _seg_index(s)
	var j := mini(i + 1, S.size() - 1)
	var t := 0.0 if j == i else clampf((s - S[i]) / maxf(S[j] - S[i], 1e-9), 0.0, 1.0)
	return lerpf(float(route.S[idx[maxi(i - 2, 0)]]), float(route.S[idx[maxi(j - 2, 0)]]), t)


## 体内节点所属肠管类别（"colon" / "small_intestine" / ...）。
func kind_at(s: float) -> String:
	var ri := route_index_at(s)
	if ri < 0:
		ri = idx[0]
	return str(route.K[ri])


## 从 s0 到 s1 均匀取 n 个点（世界）。
func sample_points(s0: float, s1: float, n: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(maxi(n, 0))
	for k in n:
		var t := float(k) / float(maxi(n - 1, 1))
		out[k] = position_at(lerpf(s0, s1, t))
	return out
