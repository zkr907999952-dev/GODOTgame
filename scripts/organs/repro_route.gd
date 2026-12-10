extends RefCounted
## t124u 生殖道中心路线（阴道 → 宫颈 → 子宫腔；左右输卵管口 → 输卵管 → 伞端 → 卵巢），数据 assets/organs/repro_route.json
## （tools/gen_repro_route.gd 生成）。每个节点锚定在一块网格上（阴道 / 宫腔 / 输卵管 / 卵巢），带该网格 skin 的骨骼权重：
##   世界位置 = 该网格的蒙皮（骨骼）→ 该网格的实例变换（宫体刚体顶升 / 宫底顶起走的就是实例变换）→ 阴道段再加 CPU 镜像的
##   宫底顶起 / 脱垂位移（阴道着色器链里的 fundus_lift_offset / prolapse_offset）。所以路线跟着当前子宫姿态走，不是静态的。
## 显示：每条路线一根静态细管（shaders/repro_route.gdshader，中心线 uniform 数组每帧写），Label3D 段标；和肠道路线同一个开关 /
## 透视条件（OrganRig.gut_route_should_show），内窥镜时一起隐藏。
## 同时提供「路线接口」给内窥镜（EndoscopePath 只用到 P / A / R / S / K / SEG / ok / skin_indices）：节点按 main、tube_l、tube_r 顺序拼接。
const ROUTE_PATH := "res://assets/organs/repro_route.json"
const SHADER := preload("res://shaders/repro_route.gdshader")
const NPTS := 32
const TUBE_R := 0.0013
const TUBE_SIDES := 6
const ROUTES := ["main", "tube_l", "tube_r"]
const SEG_LABEL := {
	"vagina": "阴道", "cervix": "宫颈", "cavity": "子宫腔",
	"tube_l_ostium": "左输卵管口", "tube_l_isthmus": "左输卵管 峡部", "tube_l_ampulla": "左输卵管 壶腹部", "tube_l_fimbria": "左输卵管 伞部", "tube_l_ovary": "左卵巢",
	"tube_r_ostium": "右输卵管口", "tube_r_isthmus": "右输卵管 峡部", "tube_r_ampulla": "右输卵管 壶腹部", "tube_r_fimbria": "右输卵管 伞部", "tube_r_ovary": "右卵巢",
}
const SEG_PAL := {"vagina": 0, "cervix": 1, "cavity": 2}

var P := PackedVector3Array()      # 绑定空间
var A := PackedFloat32Array()      # 无 along 空间（全 0；内窥镜的 scope_tube 因此不作用在生殖道上）
var R := PackedFloat32Array()
var S := PackedFloat32Array()      # 每条路线内的静止弧长
var K := PackedStringArray()       # "vagina" / "uterus" / "tube" / "ovary"
var SEG := PackedStringArray()     # vagina / cervix / cavity / tube_l_isthmus …
var B := PackedInt32Array()
var W := PackedFloat32Array()
var MESH := PackedStringArray()
var ROUTE_OF := PackedStringArray()
var range_of: Dictionary = {}      # route -> [first index, last index]
var ovary_idx: Dictionary = {}     # "l"/"r" -> 节点下标（卵巢质心，标签用，不在路线里）
var ok := false

var _rig: Node
var _skel: Skeleton3D
var _mis: Dictionary = {}          # 网格名 -> MeshInstance3D
var _disp: Dictionary = {}         # route -> MeshInstance3D
var _labels: Array = []            # [Label3D, node index]
var _root: Node3D
var _posed := PackedVector3Array()
var _posed_frame := -1
var _xfs_cache: Dictionary = {}
var pose_usec := 0


func load_data(path: String = ROUTE_PATH) -> bool:
	ok = false
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (d is Dictionary):
		return false
	for r in ROUTES:
		if not d.has(r):
			return false
		var i0 := P.size()
		var acc := 0.0
		for n in d[r]:
			var seg := str(n["seg"])
			if r != "main":
				seg = r + "_" + seg
			var p := Vector3(float(n["p"][0]), float(n["p"][1]), float(n["p"][2]))
			if P.size() > i0:
				acc += p.distance_to(P[P.size() - 1])
			_add(n, seg, r, acc)
		range_of[r] = [i0, P.size() - 1]
	for side in ["l", "r"]:
		var key: String = "ovary_" + str(side)
		if d.has(key):
			ovary_idx[side] = P.size()
			_add(d[key], "tube_%s_ovary" % side, "ovary_" + side, 0.0)
	ok = P.size() > 4
	return ok


func _add(n: Dictionary, seg: String, route: String, s: float) -> void:
	P.append(Vector3(float(n["p"][0]), float(n["p"][1]), float(n["p"][2])))
	A.append(0.0)
	R.append(float(n.get("r", 0.003)))
	S.append(s)
	SEG.append(seg)
	var base := str(n["seg"])
	K.append("vagina" if base == "vagina" else ("uterus" if base in ["cervix", "cavity", "ostium"] else ("ovary" if base == "ovary" else "tube")))
	MESH.append(str(n.get("mesh", "")))
	ROUTE_OF.append(route)
	for j in 4:
		B.append(int(n["b"][j]))
		W.append(float(n["w"][j]))


func indices(route: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	if range_of.has(route):
		for i in range(int(range_of[route][0]), int(range_of[route][1]) + 1):
			out.append(i)
	return out


## 当前帧所有节点世界坐标（每帧最多算一次）。
func posed_points() -> PackedVector3Array:
	var f := Engine.get_process_frames()
	if f == _posed_frame and _posed.size() == P.size():
		return _posed
	_posed_frame = f
	var all := PackedInt32Array()
	all.resize(P.size())
	for i in P.size():
		all[i] = i
	_posed = _skin(all)
	return _posed


func skin_indices(idx: PackedInt32Array) -> PackedVector3Array:
	var pts := posed_points()
	var out := PackedVector3Array()
	out.resize(idx.size())
	for k in idx.size():
		out[k] = pts[idx[k]]
	return out


func _mesh_xfs(mi: MeshInstance3D) -> Array:
	var f := Engine.get_process_frames()
	var key := mi.get_instance_id()
	var c: Array = _xfs_cache.get(key, [])
	if not c.is_empty() and int(c[0]) == f:
		return c
	var xfs: Array = []
	var skel_xf := GutRoute.interp_xf(_skel)
	if mi.skin:
		var skin: Skin = mi.skin
		var nb := _skel.get_bone_count()
		xfs.resize(skin.get_bind_count())
		for bi in skin.get_bind_count():
			var bone_i := _skel.find_bone(str(skin.get_bind_name(bi)))
			if bone_i < 0:
				bone_i = skin.get_bind_bone(bi)
			xfs[bi] = skel_xf * _skel.get_bone_global_pose(bone_i) * skin.get_bind_pose(bi) if bone_i >= 0 and bone_i < nb else skel_xf
	var extra := Transform3D.IDENTITY
	if mi.get_parent() == _skel:
		extra = GutRoute.interp_xf(mi) * skel_xf.affine_inverse()
	c = [f, xfs, extra]
	_xfs_cache[key] = c
	return c


func _skin(idx: PackedInt32Array) -> PackedVector3Array:
	var t0 := Time.get_ticks_usec()
	var out := PackedVector3Array()
	out.resize(idx.size())
	if _skel == null:
		for k in idx.size():
			out[k] = P[idx[k]]
		return out
	var frame: Transform3D = _rig.get("_frame")
	var inv := frame.affine_inverse()
	var prol: bool = _rig.has_method("has_prolapse") and bool(_rig.call("has_prolapse"))
	for k in idx.size():
		var i := idx[k]
		var mi: MeshInstance3D = _mis.get(MESH[i], null)
		if mi == null:
			out[k] = GutRoute.interp_xf(_skel) * P[i]
			continue
		var c := _mesh_xfs(mi)
		var xfs: Array = c[1]
		var acc := Vector3.ZERO
		var ws := 0.0
		for j in 4:
			var w := W[i * 4 + j]
			var b := B[i * 4 + j]
			if w <= 0.0 or b < 0 or b >= xfs.size():
				continue
			acc += ((xfs[b] as Transform3D) * P[i]) * w
			ws += w
		var p := acc / ws if ws > 1e-6 else GutRoute.interp_xf(mi) * P[i]
		p = (c[2] as Transform3D) * p
		if K[i] == "vagina":
			# 阴道着色器链里的宫底顶起 / 脱垂（CPU 镜像），宫体本身走实例变换已在 extra 里
			var l: Vector3 = inv * p
			var off := Vector3.ZERO
			if _rig.has_method("fundus_lift_offset_at"):
				off += _rig.call("fundus_lift_offset_at", l)
			if prol:
				var po: Vector4 = _rig.call("prolapse_offset_ab", l + off)
				off += Vector3(po.x, po.y, po.z)
			if off.length_squared() > 1e-12:
				p = frame * (l + off)
		out[k] = p
	pose_usec = int(Time.get_ticks_usec() - t0)
	return out


# ---------------------------------------------------------------- 显示
func build_display(rig: Node, skel: Skeleton3D) -> void:
	_rig = rig
	_skel = skel
	_mis.clear()
	for mi in rig.get("organ_meshes"):
		if mi and is_instance_valid(mi):
			_mis[str((mi as Node).name)] = mi
	if not ok or skel == null:
		return
	for r in ROUTES:
		var mi := MeshInstance3D.new()
		mi.name = "ReproRoute_" + r
		mi.mesh = _tube_mesh()
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.render_priority = 10
		mat.set_shader_parameter("radius", TUBE_R)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))
		mi.top_level = true
		mi.visible = false
		var src: Variant = _mis.values()[0] if not _mis.is_empty() else null
		if src:
			mi.layers = (src as MeshInstance3D).layers
		skel.add_child(mi)
		_disp[r] = mi
	_root = Node3D.new()
	_root.name = "ReproRouteLabels"
	_root.top_level = true
	_root.visible = false
	skel.add_child(_root)
	# 段标：阴道 / 宫颈 / 子宫腔（段中点）、左右输卵管（中点）、左右卵巢（质心）
	var marks := {}
	for i in P.size():
		var seg := SEG[i]
		var key: String = seg
		if seg.begins_with("tube_l") and not seg.ends_with("ovary"):
			key = "tube_l"
		elif seg.begins_with("tube_r") and not seg.ends_with("ovary"):
			key = "tube_r"
		if ROUTE_OF[i].begins_with("ovary") or not (key in ["vagina", "cervix", "cavity", "tube_l", "tube_r"]):
			continue
		if not marks.has(key):
			marks[key] = []
		(marks[key] as Array).append(i)
	var names := {"vagina": "阴道", "cervix": "宫颈", "cavity": "子宫腔", "tube_l": "左输卵管", "tube_r": "右输卵管"}
	var cols := {"vagina": Color(1.0, 0.45, 0.75), "cervix": Color(1.0, 0.85, 0.3), "cavity": Color(1.0, 0.3, 0.35), "tube_l": Color(0.3, 0.95, 1.0), "tube_r": Color(0.55, 1.0, 0.45)}
	for key in marks:
		var arr: Array = marks[key]
		_add_label(names[key], int(arr[arr.size() / 2]), cols[key])
	for side in ovary_idx:
		_add_label("左卵巢" if side == "l" else "右卵巢", int(ovary_idx[side]), Color(1, 1, 1))


func _add_label(text: String, idx: int, col: Color) -> void:
	var lb := Label3D.new()
	lb.text = text
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.fixed_size = true
	lb.pixel_size = 0.0009
	lb.font_size = 22
	lb.outline_size = 6
	lb.modulate = col
	lb.render_priority = 11
	_root.add_child(lb)
	_labels.append([lb, idx])


func labels() -> Array:
	var out: Array = []
	for rec in _labels:
		out.append((rec[0] as Label3D).text)
	return out


func label_nodes() -> Array:
	return _labels


func _tube_mesh() -> ArrayMesh:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var ind := PackedInt32Array()
	var sub := 2
	var rings := (NPTS - 1) * sub + 1
	for r in rings:
		var t := float(r) / float(sub)
		for k in TUBE_SIDES + 1:
			v.append(Vector3(0, 0, t) * 0.001)
			uv.append(Vector2(float(k) / float(TUBE_SIDES), t))
	for r in rings - 1:
		for k in TUBE_SIDES:
			var a0 := r * (TUBE_SIDES + 1) + k
			var b0 := a0 + TUBE_SIDES + 1
			ind.append_array([a0, a0 + 1, b0, a0 + 1, b0 + 1, b0])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = ind
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func display_meshes() -> Array:
	return _disp.values()


func is_shown() -> bool:
	for mi in _disp.values():
		if (mi as MeshInstance3D).visible:
			return true
	return false


func clear_display() -> void:
	for mi in _disp.values():
		if is_instance_valid(mi):
			mi.queue_free()
	_disp.clear()
	_labels.clear()
	if _root != null and is_instance_valid(_root):
		_root.queue_free()
	_root = null


## 每帧：显示时按当前姿态写中心线 uniform、挪段标。uterus_vis = 宫体 / 附件当前是否可见（摘除 / 隐藏时不画）。
func update_display(show: bool, uterus_vis: bool = true) -> void:
	var vis := show and ok and uterus_vis
	for r in _disp:
		(_disp[r] as MeshInstance3D).visible = vis
	if _root:
		_root.visible = vis
	if not vis:
		return
	var pts := posed_points()
	for r in _disp:
		var ids := indices(r)
		var arr := PackedVector4Array()
		arr.resize(NPTS)
		var n := mini(ids.size(), NPTS)
		for k in NPTS:
			var i := ids[mini(k, n - 1)]
			var pal := float(SEG_PAL.get(SEG[i], 3 if r == "tube_l" else 4))
			if SEG[i].ends_with("ovary"):
				pal = 5.0
			var p := pts[i]
			arr[k] = Vector4(p.x, p.y, p.z, pal)
		var mat := (_disp[r] as MeshInstance3D).material_override as ShaderMaterial
		mat.set_shader_parameter("pts", arr)
		mat.set_shader_parameter("npts", n)
	for rec in _labels:
		(rec[0] as Label3D).global_position = pts[int(rec[1])] + Vector3(0, 0.008, 0)
