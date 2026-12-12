extends "res://scripts/interact/ball_rod_tool.gd"
## t183u / t184u（0.4.89）阴道互动「子宫气球」：黑色乳胶气球 + 细软导管。
## 进入：沿用长柄金属球的整套插入（外口 / 阴道撑开、宫颈闸门与突破、宫体摆正），只是外观换成黑色气球、导管代替金属杆。
## 进入子宫后用 + / -（按住）或滑条连续调大小（0–5000 ml）：
##   0–45 ml：球径 16 → 44 mm，就是钢球式的局部撑开（set_uterus_ball）；
##   45–150 ml 起：子宫 / 宫腔逐渐重映射成圆润椭球（OrganRig.set_uterus_balloon → uinf_* uniform），挤开肠子，体积计入真实腹部膨胀。
## 子宫脱垂时：点宫口把气球塞进体外子宫（父类 try_begin_os_insert），膨胀时体外子宫撑成大球，宫口在外端，导管从宫口垂出；
##   只有体内占比部分计入膨腹 / 挤肠。导管 = 共享 CylinderMesh 的 18 段节点，每帧只写变换，不重建网格。

const BalloonShader := preload("res://shaders/uterus_balloon.gdshader")
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")
const ML_MAX := 5000.0
const DEFLATED_D := 0.016
const TUBE_SEGS := 18
const TUBE_R := 0.0022

signal balloon_changed(ml: float)

var balloon_ml := 0.0
var hold := 0                      # +1 放大 / -1 缩小（按钮 / 按键按住）
var key_input := true
var _tube_root: Node3D
var _tube_mis: Array = []
var _tube_pts := PackedVector3Array()
var _bal_mat: ShaderMaterial
var _last_pushed := -1.0


func setup(p_mode: Node, p_organs: Node, p_player: Node) -> void:
	super.setup(p_mode, p_organs, p_player)
	diameter = DEFLATED_D
	_bal_mat = ShaderMaterial.new()
	_bal_mat.shader = BalloonShader
	if _tip_mi:
		_tip_mi.material_override = _bal_mat
		_tip_mi.name = "BalloonTip"
	if _sphere_mesh:
		_sphere_mesh.radial_segments = 32
		_sphere_mesh.rings = 16
	if _shaft_mi:
		_shaft_mi.visible = false
	if _root:
		_root.name = "UterusBalloon"
	_build_tube()
	_sync_visual()


func _build_tube() -> void:
	_tube_root = Node3D.new()
	_tube_root.name = "UterusBalloonTube"
	_tube_root.top_level = true
	if organs:
		organs.add_child(_tube_root)
	else:
		add_child(_tube_root)
	var cyl := CylinderMesh.new()
	cyl.top_radius = TUBE_R
	cyl.bottom_radius = TUBE_R
	cyl.height = 1.0
	cyl.radial_segments = 8
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.10, 0.09, 0.09, 0.82)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.3
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in TUBE_SEGS:
		var mi := MeshInstance3D.new()
		mi.name = "Seg%d" % i
		mi.mesh = cyl
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tube_root.add_child(mi)
		_tube_mis.append(mi)


func activate() -> void:
	diameter = DEFLATED_D
	balloon_ml = 0.0
	hold = 0
	super.activate()
	if _shaft_mi:
		_shaft_mi.visible = false
	if _tube_root:
		_tube_root.visible = true
	_push_balloon()


func deactivate() -> void:
	if organs and is_instance_valid(organs) and organs.has_method("clear_uterus_balloon"):
		organs.call("clear_uterus_balloon")
	var pc := _prolapse()
	if pc and caught:
		pc.call("clear_ball_floor")
	balloon_ml = 0.0
	hold = 0
	super.deactivate()
	if _tube_root:
		_tube_root.visible = false


func _exit_tree() -> void:
	super._exit_tree()
	if _tube_root and is_instance_valid(_tube_root):
		_tube_root.queue_free()
		_tube_root = null


func _hide_bent_shaft() -> void:
	super._hide_bent_shaft()
	if _shaft_mi:
		_shaft_mi.visible = false


func _sync_visual() -> void:
	super._sync_visual()
	if _shaft_mi:
		_shaft_mi.visible = false


## 滑条 / 外部：球径不由用户直接设，由体积决定。
func set_diameter(_d: float) -> void:
	pass


## 只有气球在宫腔里（体内过了宫颈，或塞进了脱垂子宫）才能充；任何时候都能放气。
func can_inflate() -> bool:
	return caught or is_in_uterus()


func in_prolapse() -> bool:
	return caught


static func ball_diameter_for(ml: float) -> float:
	var d := pow(6.0 * maxf(ml, 0.0) * 1e-6 / PI, 1.0 / 3.0)
	return clampf(d, DEFLATED_D, DIAMETER_MAX)


func set_balloon_ml(ml: float) -> void:
	ml = clampf(ml, 0.0, ML_MAX)
	if ml > balloon_ml and not can_inflate():
		ml = balloon_ml
	if is_equal_approx(ml, balloon_ml):
		return
	balloon_ml = ml
	var d := ball_diameter_for(ml)
	if absf(d - diameter) > 1e-5:
		diameter = d
		_sync_visual()
		if caught:
			var pc := _prolapse()
			if pc:
				pc.call("set_ball_floor", radius(), radius() + 0.003, radius() * PULL_SHIFT_K)
		_apply_deform()
	balloon_changed.emit(balloon_ml)
	_push_balloon()


func set_hold(dirn: int) -> void:
	hold = clampi(dirn, -1, 1)


func inflate_rate() -> float:
	return maxf(30.0, balloon_ml * 0.6)


## 巨胀后（> 45 ml）气球卡在宫腔里拖不动（脱垂里拖 = 拖子宫，照旧交给父类）。
func locked() -> bool:
	return not caught and balloon_ml > OrganRigScript.UB_STAGE_A_ML


func begin_drag(screen: Vector2, origin: Vector3, dir: Vector3) -> bool:
	if locked():
		dragging = false
		return true
	return super.begin_drag(screen, origin, dir)


func update_drag(screen: Vector2, origin: Vector3, dir: Vector3) -> void:
	if locked():
		return
	super.update_drag(screen, origin, dir)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _root == null or not _root.visible:
		return
	var h := hold
	if key_input and h == 0 and mode and bool(mode.call("is_active")):
		if Input.is_physical_key_pressed(KEY_EQUAL) or Input.is_physical_key_pressed(KEY_KP_ADD) or Input.is_physical_key_pressed(KEY_BRACKETRIGHT):
			h = 1
		elif Input.is_physical_key_pressed(KEY_MINUS) or Input.is_physical_key_pressed(KEY_KP_SUBTRACT) or Input.is_physical_key_pressed(KEY_BRACKETLEFT):
			h = -1
	if h != 0:
		set_balloon_ml(balloon_ml + float(h) * inflate_rate() * delta)
	elif balloon_ml > 0.0 and not can_inflate():
		# 被拖出宫腔（缩小后滑出）：放气
		set_balloon_ml(0.0)
	_push_balloon()
	_update_tube()


func _frame_xf() -> Transform3D:
	if organs and organs.has_method("abdomen_frame"):
		return organs.call("abdomen_frame")
	return Transform3D.IDENTITY


## 把气球状态写给 OrganRig（椭球 / 膨腹 / 挤肠），并把同一组 uinf_* 抄给气球材质。
func _push_balloon() -> void:
	if organs == null or not organs.has_method("set_uterus_balloon"):
		return
	var xf := _frame_xf()
	var inv := xf.affine_inverse()
	if balloon_ml <= 0.0 or not can_inflate():
		organs.call("clear_uterus_balloon")
	elif caught:
		var pc := _prolapse()
		if pc == null:
			organs.call("clear_uterus_balloon")
		else:
			var nodes: PackedVector3Array = pc.call("node_positions")
			var mid := Vector3.ZERO
			for p in nodes:
				mid += p
			mid /= float(maxi(nodes.size(), 1))
			var os_ab: Vector3 = inv * (pc.call("cervix_world") as Vector3)
			var model = pc.call("soft_organ")
			if model and model.has_method("os_center_ab"):
				var o2: Vector3 = model.call("os_center_ab")
				if o2.length_squared() > 1e-10:
					os_ab = o2
			var anchor_ab: Vector3 = inv * (pc.call("introitus_world") as Vector3)
			var n_out := int(pc.call("outside_count"))
			var in_frac := 1.0 - float(n_out) / float(maxi(nodes.size(), 1))
			var look: Dictionary = pc.call("mucosa_look")
			var mats: Array = []
			for k in ["body", "cervix"]:
				if look.get(k) is ShaderMaterial:
					mats.append(look[k])
			organs.call("set_uterus_balloon", balloon_ml, inv * mid, anchor_ab, true, os_ab - anchor_ab, in_frac, mats)
	else:
		var canal: Dictionary = organs.call("canal_rest") if organs.has_method("canal_rest") else {}
		var cerv_ab: Vector3 = canal.get("cervix_ab", inv * _cervix_world())
		organs.call("set_uterus_balloon", balloon_ml, inv * tip_world(), cerv_ab, false)
	if organs.has_method("_step_uterus_inflate"):
		organs.call("_step_uterus_inflate")
	_sync_balloon_mat(xf)


func _sync_balloon_mat(xf: Transform3D) -> void:
	if _bal_mat == null:
		return
	var p: Dictionary = organs.call("uterus_inflate_params") if organs.has_method("uterus_inflate_params") else {}
	_bal_mat.set_shader_parameter("ab_navel", xf.origin)
	_bal_mat.set_shader_parameter("ab_right", xf.basis.x)
	_bal_mat.set_shader_parameter("ab_up", xf.basis.y)
	_bal_mat.set_shader_parameter("ab_fwd", xf.basis.z)
	if p.is_empty():
		_bal_mat.set_shader_parameter("uinf_a", Vector4.ZERO)
		return
	var c0: Vector3 = p["c0"]
	var c1: Vector3 = p["c1"]
	var E: Vector3 = p["E"]
	var A: Vector3 = p["anchor"]
	_bal_mat.set_shader_parameter("uinf_a", Vector4(c0.x, c0.y, c0.z, float(p["w"])))
	_bal_mat.set_shader_parameter("uinf_b", Vector4(c1.x, c1.y, c1.z, 0.0))
	_bal_mat.set_shader_parameter("uinf_e", Vector4(E.x, E.y, E.z, 0.0))
	_bal_mat.set_shader_parameter("uinf_p", Vector4(A.x, A.y, A.z, float(p["fade"])))
	_bal_mat.set_shader_parameter("inflate_thick", -0.004 if not bool(p["prolapse"]) else -0.003)


## 气球（巨胀后）在 ab 里实际占的位置：小阶段 = 球心，巨胀 = 椭球中心。
func balloon_center_world() -> Vector3:
	var p: Dictionary = organs.call("uterus_inflate_params") if organs and organs.has_method("uterus_inflate_params") else {}
	if p.is_empty() or float(p["w"]) < 0.5:
		return tip_world()
	return _frame_xf() * (p["c1"] as Vector3)


# ------------------------------------------------------------------ 导管
## 导管路径（世界坐标）。t198u：导管头端始终接在气球尾端（接口），并严格跟随放入过程：
##   气球尾端还在体外（未进入阴道 / 未塞进脱垂宫口）→ 整根导管在体外，从尾端沿插入反方向向后、向下自然延伸；
##   尾端进入后 → 从尾端沿气球走过的通道回到阴道口（或外露宫口），再向外穿出、自然垂下；
##   巨胀后（子宫椭球重映射）→ 气球尾端即宫颈锚点，照旧从宫颈经阴道穿出。
func tube_points() -> PackedVector3Array:
	var xf := _frame_xf()
	var pts := PackedVector3Array()
	var down := -xf.basis.y if absf(xf.basis.y.y) > 0.5 else Vector3.DOWN
	down = Vector3.DOWN.lerp(down, 0.2).normalized()
	var opening := _opening_world()
	var axis_in := _inward_axis_world()
	var tip := tip_world()
	var back := -axis_in
	if _root and is_instance_valid(_root):
		var bz: Vector3 = (_root as Node3D).global_transform.basis.z
		if bz.length_squared() > 1e-8:
			back = -bz.normalized()
	var start: Vector3
	var exit_p: Vector3
	var out_dir: Vector3
	var inside := false
	if caught:
		var pc := _prolapse()
		var os_w: Vector3 = pc.call("cervix_world") if pc else tip
		var model = pc.call("soft_organ") if pc else null
		if model and model.has_method("os_center_ab"):
			var o2: Vector3 = model.call("os_center_ab")
			if o2.length_squared() > 1e-10:
				var oab: Vector3 = o2
				if organs.has_method("uterus_inflate_offset_ab"):
					oab += organs.call("uterus_inflate_offset_ab", oab, 0.0)
				os_w = xf * oab
		var intro: Vector3 = pc.call("introitus_world") if pc else opening
		out_dir = (os_w - intro).normalized() if os_w.distance_to(intro) > 1e-4 else down
		start = os_w - out_dir * minf(radius(), 0.02)
		exit_p = os_w
		pts.append(start)
		pts.append(exit_p)
	else:
		var p: Dictionary = organs.call("uterus_inflate_params") if organs and organs.has_method("uterus_inflate_params") else {}
		var giant := not p.is_empty() and float(p["w"]) > 0.3
		start = tip + back * radius()
		if giant:
			start = (xf * (p["anchor"] as Vector3)) + axis_in * 0.012
		var s_tail := (start - opening).dot(axis_in)
		inside = giant or s_tail > 0.0
		var pc0 := _prolapse()
		if pc0 and pc0.has_method("is_active") and bool(pc0.call("is_active")):
			inside = false   # 脱垂：塞进外露宫口之前（未 caught）导管全部在体外
		exit_p = opening
		out_dir = -axis_in
		pts.append(start)
		if inside:
			if s_tail > 0.02:
				pts.append(start.lerp(opening, 0.5))
			pts.append(opening)
		else:
			# 体外：整根导管留在体外，从尾端向后（略向下）延伸
			var ext := (back * 0.8 + down * 0.35).normalized()
			for i in range(1, 5):
				pts.append(start + ext * (0.04 * float(i)) + down * (0.012 * float(i) * float(i)))
			return _resample(pts, TUBE_SEGS + 1)
	# 体外：沿出口方向 4 cm，再垂下 15 cm（二次贝塞尔）
	var p1 := exit_p + out_dir * 0.045
	var p2 := p1 + down * 0.15 + out_dir * 0.03
	for i in range(1, 9):
		var t := float(i) / 8.0
		var a := exit_p.lerp(p1, t)
		var b := p1.lerp(p2, t)
		pts.append(a.lerp(b, t))
	return _resample(pts, TUBE_SEGS + 1)


static func _resample(pts: PackedVector3Array, n: int) -> PackedVector3Array:
	var L := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		L.append(L[i - 1] + pts[i].distance_to(pts[i - 1]))
	var tot := L[L.size() - 1]
	var out := PackedVector3Array()
	var j := 0
	for k in n:
		var s := tot * float(k) / float(n - 1)
		while j < pts.size() - 2 and L[j + 1] < s:
			j += 1
		var seg := maxf(L[j + 1] - L[j], 1e-6)
		out.append(pts[j].lerp(pts[j + 1], clampf((s - L[j]) / seg, 0.0, 1.0)))
	return out


func _update_tube() -> void:
	if _tube_root == null:
		return
	_tube_pts = tube_points()
	for i in _tube_mis.size():
		var mi: MeshInstance3D = _tube_mis[i]
		var a := _tube_pts[i]
		var b := _tube_pts[i + 1]
		var d := b - a
		var L := d.length()
		if L < 1e-5:
			mi.visible = false
			continue
		mi.visible = true
		var y := d / L
		var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
		var z := x.cross(y).normalized()
		mi.global_transform = Transform3D(Basis(x, y * L, z), (a + b) * 0.5)


func debug_tube_points() -> PackedVector3Array:
	return _tube_pts


func tube_root() -> Node3D:
	return _tube_root


func balloon_material() -> ShaderMaterial:
	return _bal_mat
