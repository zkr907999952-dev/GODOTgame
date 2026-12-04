extends MeshInstance3D
## 脱垂专用的简化子宫 + 宫颈模型（t68u）：脱垂期间替换原子宫 / 宫颈网格。
##
## 沿脱垂链（宫颈外口 → 宫底）的中线生成一根低面数的管：截面 = 原子宫网格测得的 8 段剖面
## （与外口撑开、阴道着色器同一公式 mass_radius_at）。
## 宫颈外口是真正的开口（不是封口小凹），内膜宫颈管通向宫腔，钢球可以从宫口进入；
## 宫底收口；IV 度宫底出了外口后，宫底到外口之间接一段细颈（阴道穹窿的蒂）。
## 两个面都用阴道黏膜材质再统一染成更红润、湿润的肉色：面 0 = 宫颈（宫口周围略深），
## 面 1 = 宫体 + 细颈（同一色系，交接处没有子宫红 / 阴道粉的硬边）。
##
## 网格建在腹部局部坐标里，节点变换 = 腹部坐标系：身体移动 / 呼吸时不用重建，只有链形状变了才重建
## （约 24 边 × ~26 环 + 6 段圆滑宫口唇；脉搏只变形宫口顶点，外壁等面一起保留，不重建拓扑）。
class_name ProlapseUterusModel

const SIDES := 24
const BODY_RINGS := 14
const CERVIX_RINGS := 6
const LIP_SEGS := 6
const NECK_RINGS := 5
const REBUILD_EPS := 0.00008
const OS_INNER_MIN := 0.0024
const OS_SLIT_RX := 0.0015
const OS_SLIT_RY := 0.0034
const OS_DIMPLE := 0.0025
const MESH_STYLE := 2

var vertex_count := 0
var rebuilds := 0
var neck_radius := 0.0      # 最近一次重建的细颈半径（0 = 没有细颈）
var _am: ArrayMesh
var _mat_body: Material = null
var _mat_cervix: Material = null
var _last_centers := PackedVector3Array()
var _last_radii := PackedFloat32Array()
var _last_arcs := PackedFloat32Array()
var _sig_nodes := PackedVector3Array()
var _sig_neck := -1.0
var _cs := PackedFloat32Array()
var _sn := PackedFloat32Array()
var _os_inner := 0.0
var _wall := 0.0032
var _os_pulse := 1.0
var _applied_pulse := 1.0
var _os_open := 0.0     # 0.4.39：宫口张开系数（相对 _os_ref）
var _os_ref := 0.0
var _applied_open := 0.0
var _os_R0 := 0.012
var _pulse_ms := 0
var _rest_vin := PackedVector3Array()
var _os_c := Vector3.ZERO
var _os_out := Vector3.UP
var _os_Rmaj := 0.008
var _surf_bags: Array = []  # 全表面缓存；脉搏只改宫口顶点，不得清掉外壁


func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if _am == null:
		_am = ArrayMesh.new()
		mesh = _am
	extra_cull_margin = 1.0
	_cs.resize(SIDES + 1)
	_sn.resize(SIDES + 1)
	for j in SIDES + 1:
		_cs[j] = cos(TAU * float(j) / float(SIDES))
		_sn[j] = sin(TAU * float(j) / float(SIDES))


## t96u：登记为可被普通互动工具抓取的悬垂器官（HangGrab 接口，解算在父节点 ProlapseController）。
func _enter_tree() -> void:
	add_to_group("hang_grab_organs")


func set_materials(body: Material, cervix: Material) -> void:
	_mat_body = body
	_mat_cervix = cervix if cervix else body


## 最近一次重建的中线采样（局部 = 腹部坐标；自检用）：环心、半径、弧长（宫颈尖 = 0，向宫底为正）。
func ring_centers() -> PackedVector3Array:
	return _last_centers


func ring_centers_world() -> PackedVector3Array:
	var out := PackedVector3Array()
	var xf := global_transform
	for c in _last_centers:
		out.append(xf * c)
	return out


func ring_radii() -> PackedFloat32Array:
	return _last_radii


func ring_arcs() -> PackedFloat32Array:
	return _last_arcs


func os_inner_radius() -> float:
	return _os_inner


func set_os_pulse(p: float) -> void:
	_os_pulse = clampf(p, 0.72, 1.28)
	_os_inner = 0.5 * (OS_SLIT_RX + OS_SLIT_RY) * _os_pulse
	# 真正变形放到 rebuild/_same_shape 里做，避免每帧 MeshDataTool 提交。


## 0.4.39：宫口张开（t106u 拔出过渡 / t107u 拔出后过冲再缩回）。f 可大于 1，ref = 张开半径基准（米）。
func set_os_open(f: float, ref: float) -> void:
	_os_open = clampf(f, 0.0, 1.8)
	_os_ref = maxf(ref, 0.0)


func os_open_applied() -> float:
	return _applied_open


func os_is_open() -> bool:
	return _os_inner > 0.0011


func os_center_ab() -> Vector3:
	return _last_centers[0] if _last_centers.size() > 0 else Vector3.ZERO


func invalidate() -> void:
	_sig_nodes = PackedVector3Array()


## frame：腹部坐标系（节点变换）；nodes_ab：宫颈 → 宫底的链节点（腹部局部）；arcs：各节点弧长；
## radius_fn(a)：截面半径；cervix_len：宫颈段长；neck_ab：宫底之后接到外口的细颈中线（可为空）。
## 返回是否真的重建了网格（形状没变只更新变换）。
func rebuild(frame: Transform3D, nodes_ab: PackedVector3Array, arcs: PackedFloat32Array, radius_fn: Callable, U: float, cervix_len: float, neck_ab: PackedVector3Array, neck_r: float, up_ab: Vector3, wall: float = 0.0032) -> bool:
	global_transform = frame
	visible = true
	var n := mini(nodes_ab.size(), arcs.size())
	if n < 2:
		return false
	var neck_len := 0.0
	for i in maxi(neck_ab.size() - 1, 0):
		neck_len += neck_ab[i].distance_to(neck_ab[i + 1])
	if _same_shape(nodes_ab, neck_len):
		_morph_os_pulse()
		return false
	_sig_nodes = nodes_ab.duplicate()
	_sig_neck = neck_len
	rebuilds += 1
	if _am == null:
		_am = ArrayMesh.new()
		mesh = _am
	if _cs.size() != SIDES + 1:
		_ready()
	var r0 := maxf(float(radius_fn.call(0.0)), 0.004)
	var has_neck := neck_ab.size() >= 2 and neck_len > 1e-4
	_wall = maxf(wall, 0.0025)
	# 网格按中性宫口建；一缩一缩只改顶点。开口是水平细缝，不是大圆孔。
	var os_in := 0.5 * (OS_SLIT_RX + OS_SLIT_RY)
	# ---- 环的弧长采样：宫颈外口（a=0，开口）→ 宫颈段 → 宫体 → （细颈）
	var ring_a := PackedFloat32Array()
	ring_a.append(0.0)
	for k in range(1, CERVIX_RINGS + 1):
		ring_a.append(cervix_len * float(k) / float(CERVIX_RINGS))
	for k2 in range(1, BODY_RINGS + 1):
		ring_a.append(lerpf(cervix_len, U, float(k2) / float(BODY_RINGS)))
	if has_neck:
		for k3 in range(1, NECK_RINGS + 1):
			ring_a.append(U + neck_len * float(k3) / float(NECK_RINGS))
	var R := ring_a.size()
	var centers := PackedVector3Array()
	var radii := PackedFloat32Array()
	var inner := PackedFloat32Array()
	centers.resize(R)
	radii.resize(R)
	inner.resize(R)
	for ri in R:
		var a := ring_a[ri]
		centers[ri] = _center_at(a, nodes_ab, arcs, n, U, neck_ab)
		var r: float
		if a > U:
			r = neck_r
		else:
			r = float(radius_fn.call(minf(maxf(a, 0.0), U * 0.999)))
			if a > U * 0.86:
				var t2 := clampf((a - U * 0.86) / (U * 0.14), 0.0, 1.0)
				if has_neck:
					r = lerpf(r, neck_r, t2)
				else:
					r *= sqrt(maxf(1.0 - t2 * t2, 0.0))
		# 外口至少能让宫颈管张开（内膜半径 ≥ OS_INNER_MIN），外壁再加壁厚。
		r = maxf(r, os_in + _wall)
		radii[ri] = r
		# 细颈是实心蒂，不挖内腔；宫体 / 宫颈全程有内膜管。
		# 外口内径是较小的宫口，向外口唇过渡后再扩到宫腔，避免宫口像一个大喇叭。
		if a > U + 1e-6:
			inner[ri] = 0.0
		else:
			var flare := clampf(a / maxf(cervix_len * 0.35, 0.006), 0.0, 1.0)
			flare = flare * flare * (3.0 - 2.0 * flare)
			inner[ri] = lerpf(os_in, maxf(r - _wall, os_in), flare)
	# 平滑半径，去掉宫颈前方突然的收缩/破面。
	if R >= 4:
		var sm := radii.duplicate()
		for si in range(1, R - 1):
			sm[si] = radii[si] * 0.5 + radii[si - 1] * 0.25 + radii[si + 1] * 0.25
		radii = sm
		for si2 in R:
			if inner[si2] <= 1e-5:
				continue
			var a2 := ring_a[si2]
			var flare2 := clampf(a2 / maxf(cervix_len * 0.35, 0.006), 0.0, 1.0)
			flare2 = flare2 * flare2 * (3.0 - 2.0 * flare2)
			inner[si2] = lerpf(os_in, maxf(radii[si2] - _wall, os_in), flare2)
	_os_inner = inner[0]
	_last_centers = centers
	_last_radii = radii
	neck_radius = neck_r if has_neck else 0.0
	_last_arcs = ring_a
	# ---- 切线 + 平行移动标架
	var tans := PackedVector3Array()
	var bxs := PackedVector3Array()
	var bys := PackedVector3Array()
	tans.resize(R)
	bxs.resize(R)
	bys.resize(R)
	for i2 in R:
		var tg := centers[mini(i2 + 1, R - 1)] - centers[maxi(i2 - 1, 0)]
		if tg.length_squared() > 1e-12:
			tans[i2] = tg.normalized()
		elif i2 > 0:
			tans[i2] = tans[i2 - 1]
		else:
			tans[i2] = Vector3.UP
	var nx := up_ab - tans[0] * up_ab.dot(tans[0])
	if nx.length_squared() < 1e-8:
		nx = tans[0].cross(Vector3.RIGHT if absf(tans[0].x) < 0.9 else Vector3.UP)
	if nx.length_squared() < 1e-8:
		nx = tans[0].cross(Vector3.FORWARD)
	nx = nx.normalized()
	for i3 in R:
		if i3 > 0:
			var q := nx - tans[i3] * nx.dot(tans[i3])
			if q.length_squared() > 1e-10:
				nx = q.normalized()
			else:
				nx = tans[i3].cross(Vector3.RIGHT if absf(tans[i3].x) < 0.9 else Vector3.UP)
				if nx.length_squared() < 1e-10:
					nx = tans[i3].cross(Vector3.FORWARD)
				if nx.length_squared() > 1e-10:
					nx = nx.normalized()
		bxs[i3] = nx
		var by := tans[i3].cross(nx)
		if by.length_squared() < 1e-10:
			by = tans[i3].cross(Vector3.RIGHT if absf(tans[i3].x) < 0.9 else Vector3.UP)
		bys[i3] = by.normalized() if by.length_squared() > 1e-12 else Vector3.RIGHT
	# 面 0 = 内膜 + 宫口唇（宫颈材质）；面 1 = 宫颈外壁；面 2 = 宫体 / 细颈外壁。
	# 最后一面保持为宫体外壁，兼容自检对最后一厘外法线的检查。
	var v_in := PackedVector3Array()
	var n_in := PackedVector3Array()
	var u_in := PackedVector2Array()
	var i_in := PackedInt32Array()
	var v0 := PackedVector3Array()
	var n0 := PackedVector3Array()
	var u0 := PackedVector2Array()
	var i0 := PackedInt32Array()
	var v1 := PackedVector3Array()
	var n1 := PackedVector3Array()
	var u1 := PackedVector2Array()
	var i1 := PackedInt32Array()
	var W := SIDES + 1
	# 外壁：宫颈 / 宫体分段
	var prev_surf := -1
	for k4 in R - 1:
		var amid := 0.5 * (ring_a[k4] + ring_a[k4 + 1])
		var surf := 0 if amid < cervix_len else 1
		var V: PackedVector3Array = v0 if surf == 0 else v1
		var N: PackedVector3Array = n0 if surf == 0 else n1
		var UV: PackedVector2Array = u0 if surf == 0 else u1
		var I: PackedInt32Array = i0 if surf == 0 else i1
		if surf != prev_surf:
			_ring(V, N, UV, centers, radii, ring_a, tans, bxs, bys, k4, R, false)
		var base := V.size() - W
		_ring(V, N, UV, centers, radii, ring_a, tans, bxs, bys, k4 + 1, R, false)
		for j2 in SIDES:
			var a0 := base + j2
			var b0 := base + W + j2
			I.append_array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1])
		if surf == 0:
			v0 = V
			n0 = N
			u0 = UV
			i0 = I
		else:
			v1 = V
			n1 = N
			u1 = UV
			i1 = I
		prev_surf = surf
	# 内膜管：从外口走到宫底（细颈不挖空）。
	var last_inner := 0
	for ri2 in R:
		if inner[ri2] > 1e-5:
			last_inner = ri2
	if last_inner >= 1:
		for k5 in last_inner:
			if k5 == 0:
				_ring_os(v_in, n_in, u_in, centers[0], tans[0], bxs[0], bys[0], OS_SLIT_RX, OS_SLIT_RY, true, 0.0)
			var base_i := v_in.size() - W
			_ring_r(v_in, n_in, u_in, centers, inner, ring_a, tans, bxs, bys, k5 + 1, R, true)
			for j3 in SIDES:
				var a1 := base_i + j3
				var b1 := base_i + W + j3
				# 内膜朝轴，绕序与外壁相反。
				i_in.append_array([a1, a1 + 1, b1, a1 + 1, b1 + 1, b1])
		# 宫颈口：圆滑的甜甜圈唇，开口是水平细缝，前唇略厚。
		_append_doughnut_lip(v_in, n_in, u_in, i_in, centers, radii, tans, bxs, bys)
		# 宫底内膜封口（腔在宫底闭合，只从宫颈口进出）。
		_cap(v_in, n_in, u_in, i_in, centers[last_inner], -tans[last_inner], bxs[last_inner], bys[last_inner], inner[last_inner], false)
	# 无细颈时宫底外壁封口。
	if not has_neck:
		_cap(v1, n1, u1, i1, centers[R - 1], tans[R - 1], bxs[R - 1], bys[R - 1], radii[R - 1], false)
	vertex_count = 0
	_surf_bags = []
	var bags := [
		[v_in, n_in, u_in, i_in, _mat_cervix],
		[v0, n0, u0, i0, _mat_cervix],
		[v1, n1, u1, i1, _mat_body],
	]
	_fix_winding(v_in, n_in, i_in)
	_fix_winding(v0, n0, i0)
	_fix_winding(v1, n1, i1)
	var first := true
	for bag in bags:
		var VV: PackedVector3Array = bag[0]
		var II: PackedInt32Array = bag[3]
		if II.is_empty():
			continue
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = VV
		arr[Mesh.ARRAY_NORMAL] = bag[1]
		arr[Mesh.ARRAY_TEX_UV] = bag[2]
		arr[Mesh.ARRAY_INDEX] = II
		_surf_bags.append({"arr": arr, "mat": bag[4]})
		vertex_count += VV.size()
		if first:
			first = false
			_rest_vin = VV.duplicate()
			_os_c = centers[0]
			_os_out = -tans[0]
			_os_Rmaj = 0.5 * (radii[0] + os_in)
			_os_R0 = radii[0]
			_applied_pulse = 1.0
			_applied_open = 0.0
	_commit_surfaces(_surf_bags)
	_os_inner = os_in * _os_pulse
	_morph_os_pulse()
	return true


func _fix_winding(V: PackedVector3Array, N: PackedVector3Array, I: PackedInt32Array) -> void:
	# Godot 正面为顺时针：右手几何法线应与顶点法线相反。
	for t in range(0, I.size(), 3):
		var a := I[t]
		var b := I[t + 1]
		var c := I[t + 2]
		if a >= V.size() or b >= V.size() or c >= V.size():
			continue
		var gn := (V[b] - V[a]).cross(V[c] - V[a])
		if gn.length_squared() < 1e-16:
			continue
		var vn := N[a] + N[b] + N[c]
		if gn.dot(vn) > 0.0:
			I[t + 1] = c
			I[t + 2] = b


func _same_shape(nodes_ab: PackedVector3Array, neck_len: float) -> bool:
	if _sig_nodes.size() != nodes_ab.size() or absf(neck_len - _sig_neck) > REBUILD_EPS:
		return false
	for i in nodes_ab.size():
		if nodes_ab[i].distance_squared_to(_sig_nodes[i]) > REBUILD_EPS * REBUILD_EPS:
			return false
	return true


func _ring(V: PackedVector3Array, N: PackedVector3Array, UV: PackedVector2Array, centers: PackedVector3Array, radii: PackedFloat32Array, ring_a: PackedFloat32Array, tans: PackedVector3Array, bxs: PackedVector3Array, bys: PackedVector3Array, rr: int, R: int, invert: bool = false) -> void:
	_ring_r(V, N, UV, centers, radii, ring_a, tans, bxs, bys, rr, R, invert)


func _ring_r(V: PackedVector3Array, N: PackedVector3Array, UV: PackedVector2Array, centers: PackedVector3Array, radii: PackedFloat32Array, ring_a: PackedFloat32Array, tans: PackedVector3Array, bxs: PackedVector3Array, bys: PackedVector3Array, rr: int, R: int, invert: bool) -> void:
	var c := centers[rr]
	var r := radii[rr]
	var bx := bxs[rr]
	var by := bys[rr]
	var tg := tans[rr]
	var i_lo := maxi(rr - 1, 0)
	var i_hi := mini(rr + 1, R - 1)
	var dr := (radii[i_hi] - radii[i_lo]) / maxf(ring_a[i_hi] - ring_a[i_lo], 1e-5)
	var dr_lim := 2.4 if ring_a[rr] < 0.018 else 4.0
	dr = clampf(dr, -dr_lim, dr_lim)
	var v := ring_a[rr] * 12.0
	for j in SIDES + 1:
		var dirv := bx * _cs[j] + by * _sn[j]
		V.append(c + dirv * r)
		var nm := (-dirv - tg * dr) if invert else (dirv - tg * dr)
		N.append(nm.normalized())
		UV.append(Vector2(float(j) / float(SIDES), v))


func _cap(V: PackedVector3Array, N: PackedVector3Array, UV: PackedVector2Array, I: PackedInt32Array, c: Vector3, out: Vector3, bx: Vector3, by: Vector3, r: float, dimple: bool) -> void:
	var base := V.size()
	var tip := c - out * minf(OS_DIMPLE, r * 0.5) if dimple else c
	V.append(tip)
	N.append(out)
	UV.append(Vector2(0.5, 0.0))
	for j in SIDES + 1:
		var dirv := bx * _cs[j] + by * _sn[j]
		V.append(c + dirv * r)
		N.append((dirv + out).normalized())
		UV.append(Vector2(float(j) / float(SIDES), 0.02))
	# 绕序：从 out 一侧看为顺时针（Godot 正面），与侧面一致。
	var flip := by.cross(bx).dot(out) < 0.0
	for j2 in SIDES:
		var a := base + 1 + j2
		if flip:
			I.append_array([base, a + 1, a])
		else:
			I.append_array([base, a, a + 1])



func os_slit_radii() -> Vector2:
	return Vector2(OS_SLIT_RX * _os_pulse, OS_SLIT_RY * _os_pulse)


func _ellipse_r(rx: float, ry: float, j: int) -> float:
	var den := sqrt((ry * _cs[j]) * (ry * _cs[j]) + (rx * _sn[j]) * (rx * _sn[j]))
	return (rx * ry) / maxf(den, 1e-6)


func _ring_os(V: PackedVector3Array, N: PackedVector3Array, UV: PackedVector2Array, c: Vector3, tg: Vector3, bx: Vector3, by: Vector3, rx: float, ry: float, invert: bool, v: float) -> void:
	for j in SIDES + 1:
		var r := _ellipse_r(rx, ry, j)
		var dirv := bx * _cs[j] + by * _sn[j]
		V.append(c + dirv * r)
		var nm := (-dirv) if invert else dirv
		N.append((nm - tg * 0.05).normalized())
		UV.append(Vector2(float(j) / float(SIDES), v))


func _append_doughnut_lip(V: PackedVector3Array, N: PackedVector3Array, UV: PackedVector2Array, I: PackedInt32Array, centers: PackedVector3Array, radii: PackedFloat32Array, tans: PackedVector3Array, bxs: PackedVector3Array, bys: PackedVector3Array) -> void:
	var c := centers[0]
	var out := -tans[0]
	var bx := bxs[0]
	var by := bys[0]
	var r_out := radii[0]
	var W := SIDES + 1
	var base := V.size()
	for k in LIP_SEGS + 1:
		var phi := PI * (1.0 - float(k) / float(LIP_SEGS))
		for j in W:
			var r_in := _ellipse_r(OS_SLIT_RX, OS_SLIT_RY, j)
			var ant := maxf(_cs[j], 0.0)
			var Rmaj := 0.5 * (r_out + r_in)
			var rmin := 0.5 * (r_out - r_in) * (1.0 + 0.32 * ant)
			var dirv := bx * _cs[j] + by * _sn[j]
			var pos := c + out * (rmin * sin(phi)) + dirv * (Rmaj + rmin * cos(phi))
			var nm := (out * sin(phi) + dirv * cos(phi)).normalized()
			V.append(pos)
			N.append(nm)
			UV.append(Vector2(float(j) / float(SIDES), 0.03 * float(k)))
	for k2 in LIP_SEGS:
		var row := base + k2 * W
		for j2 in SIDES:
			var a0 := row + j2
			var b0 := row + W + j2
			I.append_array([a0, a0 + 1, b0, a0 + 1, b0 + 1, b0])


func _commit_surfaces(bags: Array) -> void:
	# 整网原子替换，避免 clear_surfaces 清空后只加回面 0，把子宫外壁丢掉并闪一帧空网格。
	var next := ArrayMesh.new()
	var aabb := AABB()
	var have := false
	var sidx := 0
	for bag in bags:
		var arr: Array = bag["arr"]
		if arr.is_empty() or arr[Mesh.ARRAY_INDEX] == null:
			continue
		var II: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if II.is_empty():
			continue
		next.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m: Material = bag["mat"]
		if m:
			next.surface_set_material(sidx, m)
		sidx += 1
		var VV: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for v in VV:
			if not have:
				aabb = AABB(v, Vector3.ZERO)
				have = true
			else:
				aabb = aabb.expand(v)
	if have:
		aabb = aabb.grow(0.08)
		next.custom_aabb = aabb
		custom_aabb = aabb
	_am = next
	mesh = _am


func debug_wall_surfaces() -> Dictionary:
	var sc := _am.get_surface_count() if _am else 0
	var aabb := custom_aabb
	if aabb.size.length_squared() < 1e-10 and _am:
		aabb = _am.get_aabb()
	return {
		"surface_count": sc,
		"bag_count": _surf_bags.size(),
		"vertex_count": vertex_count,
		"aabb_ok": aabb.size.length() > 0.01,
		"visible": visible,
	}


func debug_force_os_pulse(p: float) -> Dictionary:
	_os_pulse = clampf(p, 0.72, 1.28)
	_applied_pulse = -1.0
	_pulse_ms = 0
	_morph_os_pulse()
	return debug_wall_surfaces()


func _morph_os_pulse() -> void:
	if _rest_vin.is_empty() or _surf_bags.is_empty():
		return
	var open_r := _os_open * _os_ref
	var d_open := absf(open_r - _applied_open) / maxf(_os_ref, 0.004)
	if absf(_os_pulse - _applied_pulse) < 0.012 and d_open < 0.01:
		return
	# 最多约 20 Hz；只改宫口附近顶点，整网其它面原样提交。
	var now := Time.get_ticks_msec()
	if now - _pulse_ms < 50 and absf(_os_pulse - _applied_pulse) < 0.05 and d_open < 0.05:
		return
	_pulse_ms = now
	var p := _os_pulse
	var V := PackedVector3Array()
	V.resize(_rest_vin.size())
	var Rmaj := maxf(_os_Rmaj, 0.002)
	var os_in0 := 0.5 * (OS_SLIT_RX + OS_SLIT_RY)
	for i in _rest_vin.size():
		var v := _rest_vin[i]
		var rel := v - _os_c
		var along := rel.dot(_os_out)
		var inplane := rel - _os_out * along
		var rad := inplane.length()
		if along > -0.006 and along < 0.012 and rad < Rmaj + 0.005:
			var w := clampf(1.0 - rad / (Rmaj + 0.002), 0.0, 1.0)
			w *= w
			var s := 1.0 + (p - 1.0) * (0.28 + 0.72 * w)
			v = _os_c + _os_out * along + inplane * s
		if open_r > os_in0 + 0.0003:
			# 宫口张开：在宫口平面附近把内圈半径推到 open_r（呼吸起伏按比例叠加），越靠外壁推得越少，向宫腔方向 12 mm 内渐弱。
			var rel2 := v - _os_c
			var al2 := rel2.dot(_os_out)
			var ip2 := rel2 - _os_out * al2
			var rd2 := ip2.length()
			var R0e := maxf(_os_R0, open_r + 0.004)
			var kk := clampf((R0e - rd2) / maxf(R0e - os_in0, 1e-4), 0.0, 1.0)
			var aw := 1.0 - smoothstep(0.0, 0.012, al2)
			if kk > 0.0 and aw > 0.0 and rd2 > 1e-6:
				var delta := (open_r * (1.0 + (p - 1.0) * 0.6) - os_in0) * kk * aw
				v = _os_c + _os_out * al2 + ip2 * ((rd2 + delta) / rd2)
		V[i] = v
	var bag0: Dictionary = _surf_bags[0]
	var arr: Array = bag0["arr"]
	if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
		return
	if (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != V.size():
		return
	arr[Mesh.ARRAY_VERTEX] = V
	_commit_surfaces(_surf_bags)
	_applied_pulse = p
	_applied_open = open_r
	_os_inner = maxf(0.5 * (OS_SLIT_RX + OS_SLIT_RY) * p, open_r)


## 悬挂网格是否把一圈顶点挤到几乎同一个点。min_ring = 最细环半径；min_edge = 相邻顶点最短边。
func debug_collapse(min_ring: float = 0.003, min_edge: float = 0.0008) -> Dictionary:
	var out := {"ok": true, "min_ring": 99.0, "min_edge": 99.0, "worst_ring": -1, "clustered": 0, "n_rings": _last_radii.size()}
	if _last_radii.is_empty() or _last_centers.is_empty():
		out["ok"] = false
		return out
	for i in _last_radii.size():
		var r := float(_last_radii[i])
		if r < out["min_ring"]:
			out["min_ring"] = r
			out["worst_ring"] = i
		if r < min_ring:
			out["ok"] = false
	if _am == null:
		return out
	var short := 0
	for s in _am.get_surface_count():
		var arr := _am.surface_get_arrays(s)
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
			continue
		var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if I.is_empty():
			for a in range(1, V.size()):
				var e := V[a].distance_to(V[a - 1])
				if e < out["min_edge"] and e > 1e-8:
					out["min_edge"] = e
				if e < min_edge:
					short += 1
			continue
		for t in range(0, I.size(), 3):
			if t + 2 >= I.size():
				break
			for pair in [[I[t], I[t + 1]], [I[t + 1], I[t + 2]], [I[t + 2], I[t]]]:
				var e2 := V[pair[0]].distance_to(V[pair[1]])
				if e2 < 1e-8:
					continue
				if e2 < out["min_edge"]:
					out["min_edge"] = e2
				if e2 < min_edge:
					short += 1
	out["clustered"] = short
	# 真正挤点：某一环半径收掉。宫口细缝本身有短边，不算挤点。
	out["ok"] = float(out["min_ring"]) >= min_ring
	return out


func _center_at(a: float, nodes: PackedVector3Array, arcs: PackedFloat32Array, n: int, U: float, neck: PackedVector3Array) -> Vector3:
	if a <= 0.0:
		var d := nodes[0] - nodes[1]
		if d.length_squared() < 1e-12:
			d = Vector3.DOWN
		return nodes[0] + d.normalized() * (-a)
	if a > U and neck.size() >= 2:
		var s := a - U
		# 跳过长度为 0 的细颈段，避免整段环叠到同一个点。
		for i in neck.size() - 1:
			var l := neck[i].distance_to(neck[i + 1])
			if l < 1e-6:
				continue
			if s <= l or i == neck.size() - 2:
				return neck[i].lerp(neck[i + 1], clampf(s / l, 0.0, 1.0))
			s -= l
		return neck[neck.size() - 1]
	for i2 in range(1, n):
		if a <= arcs[i2] or i2 == n - 1:
			var span := maxf(arcs[i2] - arcs[i2 - 1], 1e-6)
			var t := clampf((a - arcs[i2 - 1]) / span, 0.0, 1.0)
			var p1 := nodes[i2 - 1]
			var p2 := nodes[i2]
			# 节点几乎重合或拐角过锐时改用线性插值，避免 Catmull-Rom 打出尖点/打圈。
			if p1.distance_squared_to(p2) < 1e-10:
				return p1
			var p0 := nodes[i2 - 2] if i2 >= 2 else p1 * 2.0 - p2
			var p3 := nodes[i2 + 1] if i2 + 1 < n else p2 * 2.0 - p1
			var d1 := p2 - p1
			var d0 := p1 - p0
			var d2 := p3 - p2
			if d1.dot(d0) < 0.0 or d1.dot(d2) < 0.0 or d1.length_squared() < 1e-10:
				return p1.lerp(p2, t)
			var t2 := t * t
			var t3 := t2 * t
			return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
	return nodes[n - 1]
