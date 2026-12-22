extends RefCounted
## 0.4.47 肠道中心路线（后续肠镜通过路径）。
## 数据：assets/organs/gut_route.json（tools/gb26_rebuild_guts.py 按重建肠管的中心线导出）。
## 顺序（0.4.56 起从口腔开始）：口腔 → 咽 → 食管（颈 / 胸 / 腹段）→ 贲门 → 胃底 → 胃体 → 胃窦 → 幽门 → 十二指肠（球部 / 降部 / 水平部 / 升部）→ 空肠 → 回肠 → 回盲部 → 升结肠 → 横结肠 → 降结肠 → 乙状结肠 → 直肠 → 肛管。
## 每个节点带 along / 骨骼权重 / 所属肠段 mesh，与肠壁顶点同一套参数：
##  - 显示：细管 ArrayMesh 一次建好，用 gut_route.gdshader 走肠壁同一条顶点位移链 → 每帧跟着变形（不重建网格）。
##  - CPU：sample(s) 按弧长取 位置 / 切线 / 段名（蒙皮跟随，同一姿态复用蒙皮结果）。
class_name GutRoute

const SI_RADIUS_SCALE := 1.12
const ROUTE_PATH := "res://assets/organs/gut_route.json"
const ROUTE_SHADER := preload("res://shaders/gut_route.gdshader")
const TUBE_R := 0.0013
const TUBE_SIDES := 6
## 小肠入口（十二指肠球部）→ 肛管。十二指肠 C 形四段（同一种颜色），空肠:回肠 ≈ 2:3。
const SEG_ORDER := ["oral_cavity", "pharynx", "esophagus_cervical", "esophagus_thoracic", "esophagus_abdominal", "cardia", "fundus", "stomach_body", "antrum", "pylorus", "duodenum_bulb", "duodenum_descending", "duodenum_horizontal", "duodenum_ascending", "jejunum", "ileum", "ileocecal", "ascending", "transverse", "descending", "sigmoid", "rectum", "anus"]
const SEG_LABEL := {
	"oral_cavity": "口腔", "pharynx": "咽", "esophagus_cervical": "食管颈段", "esophagus_thoracic": "食管胸段", "esophagus_abdominal": "食管腹段",
	"cardia": "贲门", "fundus": "胃底", "stomach_body": "胃体", "antrum": "胃窦", "pylorus": "幽门",
	"duodenum_bulb": "十二指肠球部", "duodenum_descending": "十二指肠降部", "duodenum_horizontal": "十二指肠水平部", "duodenum_ascending": "十二指肠升部",
	"jejunum": "空肠", "ileum": "回肠", "ileocecal": "回盲部", "ascending": "升结肠", "transverse": "横结肠", "descending": "降结肠",
	"sigmoid": "乙状结肠", "rectum": "直肠", "anus": "肛管",
}
const DUODENUM_COLOR := Color(0.82, 0.5, 0.18)
const ESOPHAGUS_COLOR := Color(0.78, 0.62, 1.0)
const STOMACH_COLOR := Color(0.35, 0.82, 0.70)
## 上消化道（食管 / 胃）先于小肠、大肠；路线显示管按这个顺序首尾相接
const ROUTE_KINDS := ["esophagus", "stomach", "small_intestine", "colon"]
const SEG_COLOR := {
	"oral_cavity": ESOPHAGUS_COLOR, "pharynx": ESOPHAGUS_COLOR, "esophagus_cervical": ESOPHAGUS_COLOR, "esophagus_thoracic": ESOPHAGUS_COLOR, "esophagus_abdominal": ESOPHAGUS_COLOR,
	"cardia": STOMACH_COLOR, "fundus": STOMACH_COLOR, "stomach_body": STOMACH_COLOR, "antrum": STOMACH_COLOR, "pylorus": STOMACH_COLOR,
	"duodenum_bulb": DUODENUM_COLOR, "duodenum_descending": DUODENUM_COLOR, "duodenum_horizontal": DUODENUM_COLOR, "duodenum_ascending": DUODENUM_COLOR,
	"jejunum": Color(1.0, 0.92, 0.1), "ileum": Color(1.0, 0.55, 0.0), "ileocecal": Color(1.0, 0.1, 0.6),
	"ascending": Color(0.1, 1.0, 0.3), "transverse": Color(0.0, 0.85, 1.0), "descending": Color(0.25, 0.4, 1.0),
	"sigmoid": Color(0.7, 0.3, 1.0), "rectum": Color(1.0, 0.2, 0.2), "anus": Color(1.0, 1.0, 1.0),
}

var P := PackedVector3Array()      # 绑定空间
var A := PackedFloat32Array()      # 所在 mesh 的 CUSTOM0.along
var R := PackedFloat32Array()      # 肠腔半径
var S := PackedFloat32Array()      # 静止弧长
var K := PackedStringArray()       # "esophagus" / "stomach" / "small_intestine" / "colon"
var SEG := PackedStringArray()
var B := PackedInt32Array()        # 4 / 节点
var W := PackedFloat32Array()      # 4 / 节点
var ok := false

var _rig: Node
var _skel: Skeleton3D
var _mis: Dictionary = {}          # kind -> MeshInstance3D
var _src: Dictionary = {}          # kind -> 肠壁 MeshInstance3D
var _labels: Array = []            # [Label3D, node index]
var _root: Node3D
var _posed := PackedVector3Array()
var _posed_frame := -1
var _uniform_names: Array = []
## t183u：膨腹位移（OrganRig.belly_gut_offset_world）。蒙皮后的路线点加上与肠壁着色器同式的位移，内窥镜 / 气球 / 标签不脱节。
var deform_rig: Object = null


func load_data(path: String = ROUTE_PATH) -> bool:
	ok = false
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (d is Dictionary) or not d.has("nodes"):
		return false
	return load_from_dict(d)


func load_from_dict(d: Dictionary) -> bool:
	ok = false
	if not d.has("nodes"):
		return false
	P.clear(); A.clear(); R.clear(); S.clear(); K.clear(); SEG.clear(); B.clear(); W.clear()
	var acc := 0.0
	for n in d["nodes"]:
		var p := Vector3(float(n["p"][0]), float(n["p"][1]), float(n["p"][2]))
		if not P.is_empty():
			acc += p.distance_to(P[P.size() - 1])
		P.append(p)
		S.append(acc)
		A.append(float(n["a"]))
		R.append(float(n["r"]) * (SI_RADIUS_SCALE if n["m"] == "small_intestine" else 1.0))
		K.append(str(n["m"]))
		SEG.append(str(n["seg"]))
		for j in 4:
			B.append(int(n["b"][j]))
			W.append(float(n["w"][j]))
	ok = P.size() > 2
	_posed_frame = -1
	return ok


func node_count() -> int:
	return P.size()


func length() -> float:
	return S[S.size() - 1] if not S.is_empty() else 0.0


func segment_names() -> Array:
	var out: Array = []
	for s in SEG:
		if out.is_empty() or out[out.size() - 1] != s:
			out.append(s)
	return out


## 段起点弧长（静止）
func segment_start(seg: String) -> float:
	for i in SEG.size():
		if SEG[i] == seg:
			return S[i]
	return -1.0


func _index_at(s: float) -> int:
	var lo := 0
	var hi := S.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if S[mid] <= s:
			lo = mid
		else:
			hi = mid
	return lo


## 按弧长 s（静止弧长，0 = 口腔（唇后），length() = 肛门）取当前帧（蒙皮跟随）的点。
## 返回 {pos, tangent, seg, kind, along, radius, index}
func sample(s: float, posed := true) -> Dictionary:
	if not ok:
		return {}
	s = clampf(s, 0.0, length())
	var i := _index_at(s)
	var j := mini(i + 1, P.size() - 1)
	var t := 0.0 if j == i else clampf((s - S[i]) / maxf(S[j] - S[i], 1e-9), 0.0, 1.0)
	var pts := posed_points() if posed else P
	var a := pts[i]
	var b := pts[j]
	var tan := (b - a)
	if tan.length_squared() < 1e-14 and i > 0:
		tan = pts[i] - pts[i - 1]
	return {"pos": a.lerp(b, t), "tangent": tan.normalized(), "seg": SEG[i if t < 0.5 else j], "kind": K[i],
		"along": lerpf(A[i], A[j], t) if K[i] == K[j] else A[i], "radius": lerpf(R[i], R[j], t), "index": i}


## 按所在肠管（"small_intestine" / "colon"）的 along（0..1，沿肠管弧长比例）取点，同 sample()。
func sample_along(kind: String, along: float, posed := true) -> Dictionary:
	if not ok:
		return {}
	var i0 := -1
	var i1 := -1
	for i in K.size():
		if K[i] == kind:
			if i0 < 0:
				i0 = i
			i1 = i
	if i0 < 0:
		return {}
	var s0 := S[i0]
	var s1 := S[i1]
	return sample(lerpf(s0, s1, clampf(along, 0.0, 1.0)), posed)


## 0.4.47 体外悬挂的肠袢并入路线：每根 {kind, along, points(世界)}，与体内路线在创口处衔接（由手术系统每帧登记）。
var hanging: Array = []


func set_hanging(list: Array) -> void:
	hanging = list


func hanging_count() -> int:
	return hanging.size()


func invalidate_pose() -> void:
	_posed_frame = -1


## 当前姿态的世界坐标（蒙皮）。
func posed_points() -> PackedVector3Array:
	var f := Engine.get_process_frames()
	if f == _posed_frame and _posed.size() == P.size():
		return _posed
	_posed_frame = f
	_posed = _apply_belly(_skin_points(), null)
	return _posed


func _apply_belly(pts: PackedVector3Array, indices: Variant) -> PackedVector3Array:
	if deform_rig == null or not is_instance_valid(deform_rig) or not bool(deform_rig.call("gut_deform_active")):
		return pts
	for i in pts.size():
		var j: int = i if indices == null else indices[i]
		pts[i] += deform_rig.call("belly_gut_offset_world", pts[i], K[j], A[j])
	return pts


func _bind_transform(skin: Skin, b: int, world: Transform3D) -> Transform3D:
	var bone := _skel.find_bone(skin.get_bind_name(b))
	if bone < 0:
		bone = skin.get_bind_bone(b)
	if bone < 0 or bone >= _skel.get_bone_count():
		return world
	return world * _skel.get_bone_global_pose(bone) * skin.get_bind_pose(b)


## 单点版 _skin_points，保留线性部分以传递截面朝向。
func point_skin_transform(i: int) -> Transform3D:
	var mi: MeshInstance3D = _src.get("esophagus", _src.get("colon"))
	if mi == null or _skel == null or mi.skin == null:
		return Transform3D.IDENTITY if mi == null else interp_xf(mi)
	var skin := mi.skin
	var world := interp_xf(_skel)
	var basis := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	var origin := Vector3.ZERO
	var total := 0.0
	for j in 4:
		var b := B[i * 4 + j]
		var w := W[i * 4 + j]
		if w <= 0.0 or b < 0 or b >= skin.get_bind_count():
			continue
		var xf := _bind_transform(skin, b, world)
		basis.x += xf.basis.x * w
		basis.y += xf.basis.y * w
		basis.z += xf.basis.z * w
		origin += xf.origin * w
		total += w
	return Transform3D(basis * (1.0 / total), origin / total) if total > 1e-6 else world


func _skin_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(P.size())
	# 0.4.56：食管 / 胃的蒙皮含颈 / 头骨（骨骼表的超集），整条路线都按它算；没有时回退到结肠
	var mi: MeshInstance3D = _src.get("esophagus", _src.get("colon", null))
	if mi == null or _skel == null or mi.skin == null:
		for i in P.size():
			out[i] = P[i] if mi == null else interp_xf(mi) * P[i]
		return out
	var skin: Skin = mi.skin
	var skel_xf := interp_xf(_skel)
	var xfs: Array = []
	xfs.resize(skin.get_bind_count())
	for bi in skin.get_bind_count():
		xfs[bi] = _bind_transform(skin, bi, skel_xf)
	for i in P.size():
		var acc := Vector3.ZERO
		var ws := 0.0
		for j in 4:
			var w := W[i * 4 + j]
			if w <= 0.0:
				continue
			var b := B[i * 4 + j]
			if b < 0 or b >= xfs.size():
				continue
			acc += ((xfs[b] as Transform3D) * P[i]) * w
			ws += w
		out[i] = acc / ws if ws > 1e-6 else skel_xf * P[i]
	return out


## 与 OrganRig 共用渲染姿态。Player 在 _process 手动插值 Body 后，不能再取物理插值缓存。
static func interp_xf(n: Node3D) -> Transform3D:
	var live := n.global_transform
	if not n.is_physics_interpolated_and_enabled():
		return live
	var itp := n.get_global_transform_interpolated()
	return live if itp.origin.distance_squared_to(live.origin) > 0.25 else itp


func skin_indices(idx: PackedInt32Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(idx.size())
	var mi: MeshInstance3D = _src.get("esophagus", _src.get("colon", null))
	if mi == null or _skel == null or mi.skin == null:
		for k in idx.size():
			var i := idx[k]
			out[k] = P[i] if mi == null else interp_xf(mi) * P[i]
		return _apply_belly(out, idx)
	var skin: Skin = mi.skin
	var skel_xf := interp_xf(_skel)
	var xfs: Array = []
	xfs.resize(skin.get_bind_count())
	for bi in skin.get_bind_count():
		xfs[bi] = _bind_transform(skin, bi, skel_xf)
	for k in idx.size():
		var i := idx[k]
		var acc := Vector3.ZERO
		var ws := 0.0
		for j in 4:
			var w := W[i * 4 + j]
			if w <= 0.0:
				continue
			var b := B[i * 4 + j]
			if b < 0 or b >= xfs.size():
				continue
			acc += ((xfs[b] as Transform3D) * P[i]) * w
			ws += w
		out[k] = acc / ws if ws > 1e-6 else skel_xf * P[i]
	return _apply_belly(out, idx)


# ---------------------------------------------------------------- 显示
func build_display(rig: Node, skel: Skeleton3D) -> void:
	_rig = rig
	_skel = skel
	if not ok or skel == null:
		return
	for kind in ROUTE_KINDS:
		var arr: Array = rig.call("viscera_meshes", kind)
		if arr.is_empty():
			continue
		var src: MeshInstance3D = arr[0]
		_src[kind] = src
		var mesh := _tube_mesh(kind)
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "GutRoute_" + kind
		mi.mesh = mesh
		mi.skin = src.skin
		mi.layers = src.layers
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 0.5
		var mat := ShaderMaterial.new()
		mat.shader = ROUTE_SHADER
		mat.render_priority = 10
		mi.material_override = mat
		mi.visible = false
		skel.add_child(mi)
		mi.skeleton = mi.get_path_to(skel)
		_mis[kind] = mi
	_root = Node3D.new()
	_root.name = "GutRouteLabels"
	skel.add_child(_root)
	_root.top_level = true
	_root.visible = false
	var last := ""
	for i in SEG.size():
		if SEG[i] == last:
			continue
		last = SEG[i]
		var lb := Label3D.new()
		lb.text = str(SEG_LABEL.get(SEG[i], SEG[i]))
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.no_depth_test = true
		lb.fixed_size = true
		lb.pixel_size = 0.0009
		lb.font_size = 22
		lb.outline_size = 6
		lb.modulate = SEG_COLOR.get(SEG[i], Color.WHITE)
		lb.render_priority = 11
		_root.add_child(lb)
		_labels.append([lb, i])


func _tube_mesh(kind: String) -> ArrayMesh:
	var idx := PackedInt32Array()
	var ids: Array = []
	for i in P.size():
		if K[i] == kind:
			ids.append(i)
	# 每种管的末端节点接到下一种管的第一个节点（食管→胃→十二指肠→…→回肠→大肠），路线不断开
	if not ids.is_empty():
		var nxt: int = int(ids[ids.size() - 1]) + 1
		if nxt < P.size() and K[nxt] != kind:
			ids.append(nxt)
	if ids.size() < 2:
		return null
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var TG := PackedFloat32Array()
	var C := PackedColorArray()
	var CU := PackedFloat32Array()
	var BB := PackedInt32Array()
	var WW := PackedFloat32Array()
	var prev_n := Vector3.ZERO
	for q in ids.size():
		var i: int = ids[q]
		var a: int = ids[maxi(q - 1, 0)]
		var b: int = ids[mini(q + 1, ids.size() - 1)]
		var t := (P[b] - P[a]).normalized()
		var n := prev_n - t * prev_n.dot(t)
		if n.length_squared() < 1e-8:
			n = t.cross(Vector3.FORWARD if absf(t.z) < 0.9 else Vector3.RIGHT)
		n = n.normalized()
		prev_n = n
		var bn := t.cross(n)
		var al := A[i] if K[i] == kind else A[ids[maxi(q - 1, 0)]]
		var col: Color = SEG_COLOR.get(SEG[i], Color.WHITE)
		for k in TUBE_SIDES:
			var th := TAU * float(k) / float(TUBE_SIDES)
			var d := n * cos(th) + bn * sin(th)
			V.append(P[i] + d * TUBE_R)
			N.append(d)
			# 切线 = t × d，使 d × 切线 = t（着色器里 cross(NORMAL, TANGENT) 得到沿管轴方向，与肠壁一致）
			var tg := t.cross(d)
			TG.append(tg.x); TG.append(tg.y); TG.append(tg.z); TG.append(1.0)
			C.append(col)
			CU.append(al)
			CU.append(d.x * TUBE_R)
			CU.append(d.y * TUBE_R)
			CU.append(d.z * TUBE_R)
			for j in 4:
				BB.append(B[i * 4 + j])
				WW.append(W[i * 4 + j])
	for q in ids.size() - 1:
		for k in TUBE_SIDES:
			var k2 := (k + 1) % TUBE_SIDES
			var a0 := q * TUBE_SIDES + k
			var a1 := q * TUBE_SIDES + k2
			var b0 := a0 + TUBE_SIDES
			var b1 := a1 + TUBE_SIDES
			idx.append_array([a0, b0, a1, a1, b0, b1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = V
	arrays[Mesh.ARRAY_NORMAL] = N
	arrays[Mesh.ARRAY_TANGENT] = TG
	arrays[Mesh.ARRAY_COLOR] = C
	arrays[Mesh.ARRAY_BONES] = BB
	arrays[Mesh.ARRAY_WEIGHTS] = WW
	arrays[Mesh.ARRAY_CUSTOM0] = CU
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return am


func display_meshes() -> Array:
	return _mis.values()


## 释放路线显示管与段标（切换小肠模式时重建前调用）。
func clear_display() -> void:
	for mi in _mis.values():
		if is_instance_valid(mi):
			mi.queue_free()
	_mis.clear()
	_src.clear()
	_labels.clear()
	if _root != null and is_instance_valid(_root):
		_root.queue_free()
	_root = null


func is_shown() -> bool:
	for mi in _mis.values():
		if (mi as MeshInstance3D).visible:
			return true
	return false


## 每帧：显示时把对应肠壁材质的 uniform（蠕动 / gut_eat / 跟随 / 扩张…）原样抄到路线材质，再更新段标位置。
func update_display(show: bool) -> void:
	for kind in _mis:
		var mi: MeshInstance3D = _mis[kind]
		var src: MeshInstance3D = _src.get(kind, null)
		var vis := show and src != null and src.visible and src.is_visible_in_tree()
		mi.visible = vis
		if not vis:
			continue
		var sm := src.material_override as ShaderMaterial
		var dm := mi.material_override as ShaderMaterial
		if sm == null or dm == null:
			continue
		if _uniform_names.is_empty() and sm.shader:
			var own := {}
			for u in ROUTE_SHADER.get_shader_uniform_list():
				own[str(u["name"])] = true
			for u2 in sm.shader.get_shader_uniform_list():
				var nm := str(u2["name"])
				# t117u：内窥镜挤压 / 撑开（scope_*）只作用于肠壁，路线中心线不跟着被推开
				if own.has(nm) and nm != "route_alpha" and not nm.begins_with("scope_"):
					_uniform_names.append(nm)
		for nm2 in _uniform_names:
			dm.set_shader_parameter(nm2, sm.get_shader_parameter(nm2))
	if _root:
		_root.visible = show and is_shown()
		if _root.visible:
			var pts := posed_points()
			for rec in _labels:
				var lb: Label3D = rec[0]
				lb.global_position = pts[int(rec[1])] + Vector3(0, 0.012, 0)
