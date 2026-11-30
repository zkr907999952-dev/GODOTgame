extends RefCounted
## 手术模式「阴道扩张器」：沿阴道轴闭合插入、滑条开合、柔体撑开阴道壁，
## 点击先闭合再取出；切换其它工具时保持开口与位姿，并跟随身体（含拖拽/布娃娃/检查床）。

const MeshFactory := preload("res://scripts/surgery/speculum_mesh.gd")

const MAX_ANGLE := 24.0
const INSERT_SEC := 0.55
const CLOSE_SEC := 0.32
const WITHDRAW_SEC := 0.45
const HINGE_OUT := 0.008
const START_EXTRA := 0.07
## 叶片尖端停在宫颈前方的余量。叶片比阴道长，铰链因此落在体外。
const TIP_CLEARANCE := 0.004
## 插入（即使闭合）时阴唇 / 外口的拨开程度，与开合滑条无关。
const LABIA_SPREAD := 0.92

var host: Node = null
var organs: Node = null
var skel: Skeleton3D = null
var node: Node3D = null
var state: String = "idle"  # idle | inserting | inserted | closing | withdrawing
var angle: float = 0.0
var target_angle: float = 0.0
var _anim_t: float = 0.0
var _hold_angle: float = 0.0
var _seat_ab: Vector3 = Vector3.ZERO
var _start_ab: Vector3 = Vector3.ZERO
var _axis_ab: Vector3 = Vector3(0, 1, 0)
var _up_ab: Vector3 = Vector3(0, 0, 1)
var _open_ab: Vector3 = Vector3.ZERO
var _canal_len: float = 0.055
var _depth: float = 0.0
var _present: bool = false
var _spread_drive: float = 0.0
## 0.4.20 手动控制：初始在体外，拖插入深度，「放置」锁定，「插入/拔出」切换深度控制。
var insert_depth: float = -0.02
var depth_control: bool = true
var _drag_depth := false
var _drag_s0 := 0.0
var _drag_d0 := 0.0
const LIGHT_ENERGY := 0.24
const LIGHT_RANGE := 0.11
const LIGHT_ATTEN := 2.4
const LIGHT_SPEC := 0.08
const LIGHT_ANGLE := 28.0


func setup(s: Node, o: Node, sk: Skeleton3D) -> void:
	host = s
	organs = o
	skel = sk


func is_present() -> bool:
	return _present and node != null and is_instance_valid(node)


func is_inserted() -> bool:
	return is_present() and (state == "inserted" or state == "held" or state == "closing" or state == "withdrawing")


func is_ready() -> bool:
	return is_present() and state == "inserted"


func is_animating() -> bool:
	return state == "inserting" or state == "closing" or state == "withdrawing"


func opening_angle() -> float:
	return angle


func max_angle() -> float:
	return MAX_ANGLE


func set_opening_angle(deg: float) -> void:
	target_angle = clampf(deg, 0.0, MAX_ANGLE)
	if state == "inserted" or state == "held":
		angle = target_angle
		_apply_jaws()
		_push_deform()


func begin_insert() -> bool:
	if is_present() and state != "idle":
		return true
	if not _refresh_canal():
		return false
	_ensure_node()
	state = "held"
	depth_control = true
	insert_depth = -0.02
	_anim_t = 0.0
	angle = 0.0
	target_angle = 0.0
	_present = true
	node.visible = true
	_sync_depth_pose()
	_apply_jaws()
	_push_deform()
	return true


func request_remove() -> bool:
	if not is_present():
		return false
	if state == "closing" or state == "withdrawing":
		return true
	if state == "inserting" or state == "held":
		# 未放置或插入中途取出：直接撤回。
		state = "withdrawing"
		_anim_t = 0.0
		_hold_angle = angle
		return true
	state = "closing"
	_anim_t = 0.0
	_hold_angle = angle
	return true


func force_clear() -> void:
	_clear_deform()
	_present = false
	state = "idle"
	angle = 0.0
	target_angle = 0.0
	_spread_drive = 0.0
	insert_depth = -0.02
	depth_control = true
	_drag_depth = false
	if node and is_instance_valid(node):
		node.visible = false
		node.queue_free()
	node = null


func hits_ray(origin: Vector3, dir: Vector3) -> bool:
	if not is_present() or node == null or not node.visible:
		return false
	var d := dir.normalized()
	# 叶片沿 +Z，两只手柄主要沿 −Y（库斯科式后侧握把），另有一小段在铰链后方。
	var hinge := node.global_position
	var tip := hinge + node.global_transform.basis.z * MeshFactory.BLADE_LEN
	var handle := hinge - node.global_transform.basis.y * MeshFactory.HANDLE_LEN
	var back := hinge - node.global_transform.basis.z * 0.055
	return _ray_seg(origin, d, hinge, tip, 0.032) or _ray_seg(origin, d, handle, hinge, 0.028) or _ray_seg(origin, d, back, hinge, 0.028)


func step(dt: float) -> void:
	if not _present:
		return
	if not _refresh_canal() and state != "withdrawing":
		return
	if state == "inserting":
		# 保留旧动画路径，给仍走自动插入的调试调用用。
		_anim_t = minf(1.0, _anim_t + dt / INSERT_SEC)
		var u := _smooth(_anim_t)
		insert_depth = lerpf(-0.02, _full_insert_depth(), u)
		_sync_depth_pose()
		angle = 0.0
		_apply_jaws()
		_push_deform()
		if _anim_t >= 1.0:
			state = "inserted"
			depth_control = false
			insert_depth = _full_insert_depth()
			angle = target_angle
			_sync_depth_pose()
			_apply_jaws()
			_push_deform()
	elif state == "held" or state == "inserted":
		angle = target_angle
		_sync_depth_pose()
		_apply_jaws()
		_push_deform()
	elif state == "closing":
		_anim_t = minf(1.0, _anim_t + dt / CLOSE_SEC)
		var u2 := _smooth(_anim_t)
		angle = lerpf(_hold_angle, 0.0, u2)
		target_angle = 0.0
		_sync_depth_pose()
		_apply_jaws()
		_push_deform()
		if _anim_t >= 1.0:
			state = "withdrawing"
			_anim_t = 0.0
			_drag_d0 = insert_depth
	elif state == "withdrawing":
		_anim_t = minf(1.0, _anim_t + dt / WITHDRAW_SEC)
		var u3 := _smooth(_anim_t)
		angle = 0.0
		insert_depth = lerpf(_drag_d0, -0.04, u3)
		_sync_depth_pose()
		_apply_jaws()
		_push_deform()
		if _anim_t >= 1.0:
			force_clear()


func debug_finish_anim() -> void:
	if not _present:
		return
	if state == "held" or state == "inserting" or state == "idle":
		if not _refresh_canal() and _canal_len <= 0.01:
			return
		insert_depth = _full_insert_depth()
		depth_control = false
		state = "inserted"
		_anim_t = 1.0
		angle = target_angle
		_sync_depth_pose()
		_apply_jaws()
		_push_deform()
		return
	if state == "closing":
		_anim_t = 1.0
		step(0.0)
		if state == "withdrawing":
			_anim_t = 1.0
			step(0.0)
	elif state == "withdrawing":
		_anim_t = 1.0
		step(0.0)


func world_transform() -> Transform3D:
	if node and is_instance_valid(node):
		return node.global_transform
	return Transform3D.IDENTITY


func _ensure_node() -> void:
	if node and is_instance_valid(node):
		return
	node = MeshFactory.build_root()
	node.top_level = true
	node.add_to_group("camera_ignore")
	node.visible = false
	if host:
		host.add_child(node)
	_ensure_canal_light()


func _refresh_canal() -> bool:
	if organs == null or not organs.has_method("vagina_canal"):
		return false
	var d: Dictionary = organs.call("vagina_canal")
	if d.is_empty():
		return false
	_open_ab = d["opening_ab"]
	_axis_ab = (d["axis_ab"] as Vector3).normalized()
	_up_ab = (d["up_ab"] as Vector3).normalized()
	_canal_len = float(d["length"])
	# 座位参考（完全插入时的铰链位置）；不要覆盖用户正在调的 insert_depth。
	var in_len := _full_insert_depth()
	_seat_ab = _open_ab - _axis_ab * (MeshFactory.BLADE_LEN - in_len)
	_start_ab = _seat_ab - _axis_ab * START_EXTRA
	# 拖拽 / 软位移：铰链跟着开口走，避免阴部被拖走时器械留在原地。
	if organs.has_method("soft_offset_ab"):
		var off: Vector3 = organs.call("soft_offset_ab", _open_ab)
		_seat_ab += off
		_start_ab += off
	return _axis_ab.length() > 0.5


func _place_at(hinge_ab: Vector3) -> void:
	if node == null or organs == null or not organs.has_method("abdomen_frame"):
		return
	var fr: Transform3D = organs.call("abdomen_frame")
	var z := (fr.basis * _axis_ab).normalized()
	var y := (fr.basis * _up_ab).normalized()
	y = (y - z * y.dot(z)).normalized()
	if y.length() < 0.4:
		y = fr.basis.y
		y = (y - z * y.dot(z)).normalized()
	var x := y.cross(z).normalized()
	y = z.cross(x).normalized()
	if not x.is_finite() or not y.is_finite() or not z.is_finite():
		return
	var origin: Vector3 = fr * hinge_ab
	if not origin.is_finite():
		return
	node.global_transform = Transform3D(Basis(x, y, z), origin)


func _apply_jaws() -> void:
	if node:
		MeshFactory.set_open_angle(node, angle)


func _blade_half_at(station: float) -> float:
	# 距铰链 station 处的叶片半开距（闭合半高 + 力臂 * tan(半角)）。
	var half := deg_to_rad(angle * 0.5)
	return MeshFactory.CLOSED_HALF + clampf(station, 0.0, MeshFactory.BLADE_LEN) * tan(half)


func _push_deform() -> void:
	if organs == null or not organs.has_method("set_speculum_deform"):
		return
	# 尖端还在体外、或器械已不在：阴道壁和阴唇都要回到原状，不能按整段叶片去撑。
	if not _present or insert_depth <= 0.0005:
		_clear_deform()
		return
	var mixv := 1.0
	if state == "inserting":
		mixv = _smooth(_anim_t)
	elif state == "withdrawing":
		mixv = 1.0 - _smooth(_anim_t)
	# 只按当前实际插入深度计算：外口截面 = 叶片与外口相交处的横截面；
	# 通道深处的半开距 = 已插入这一段叶片在尖端的开度，不再用整根 114 mm 叶片。
	var in_len := clampf(insert_depth, 0.0, MeshFactory.BLADE_LEN)
	var half_gap := _blade_half_at(in_len)
	var station_intro := maxf(MeshFactory.BLADE_LEN - in_len, 0.0)
	var half_intro := _blade_half_at(station_intro)
	var origin := _open_ab
	if organs.has_method("soft_offset_ab"):
		origin += organs.call("soft_offset_ab", _open_ab)
	var half_width := MeshFactory.BLADE_WIDTH * 0.5 + MeshFactory.BLADE_THICK
	const CORNER := 0.004
	organs.call("set_speculum_deform", origin, _axis_ab, _up_ab, in_len, half_gap, mixv, MeshFactory.CLOSED_HALF, half_width, CORNER)
	var t_along := clampf(station_intro / MeshFactory.BLADE_LEN, 0.0, 1.0)
	var taper := lerpf(1.0, 0.85, t_along)
	var hx := MeshFactory.BLADE_WIDTH * 0.5 * taper + MeshFactory.BLADE_THICK
	var hy := half_intro + 0.0008
	var blade_sep := maxf(hy - CORNER, 0.0)
	# 拨开程度跟插入深度走：刚碰到外口几乎为 0，完全拔出后归零。闭合插入只撑到叶片闭合截面，不再保底 48%。
	var occ := smoothstep(0.0, 0.010, in_len)
	var labia_mix := mixv * occ
	var closed_spread := clampf(hy / 0.028, 0.0, 0.55)
	_spread_drive = labia_mix * lerpf(closed_spread, LABIA_SPREAD, clampf(angle / MAX_ANGLE, 0.0, 1.0))
	if organs.has_method("set_speculum_labia"):
		organs.call("set_speculum_labia", labia_mix, hx, hy, _axis_ab, _up_ab, angle, blade_sep)
	_sync_canal_light(mixv * occ)


func _clear_deform() -> void:
	_sync_canal_light(0.0)
	if organs and organs.has_method("clear_speculum_deform"):
		organs.call("clear_speculum_deform")
	if organs and organs.has_method("set_vulva_spread") and _spread_drive > 0.0:
		var keep := 0.0
		# 若动作栏仍在拨开，让动作系统下一帧接手；这里先回到 0 以免残留。
		var p = organs.get("player") if organs != null else null
		if p == null and host:
			p = host.get("player")
		if p and p.has_method("get_actions"):
			var acts = p.call("get_actions")
			if acts and str(acts.get("active_id")) == "spread_vulva":
				keep = -1.0
		if keep >= 0.0 and organs.has_method("vulva_spread"):
			if float(organs.call("vulva_spread")) <= _spread_drive + 0.02:
				organs.call("set_vulva_spread", 0.0)
	_spread_drive = 0.0


func _ensure_canal_light() -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.get_node_or_null("CanalLight") != null:
		return
	var L := SpotLight3D.new()
	L.name = "CanalLight"
	# 灯光沿局部 -Z；扩张器 +Z 指向宫颈，所以绕 Y 转 180° 往里照。
	L.rotation = Vector3(0.0, PI, 0.0)
	L.position = Vector3(0.0, 0.0, 0.02)
	L.spot_range = LIGHT_RANGE
	L.spot_angle = LIGHT_ANGLE
	L.spot_attenuation = LIGHT_ATTEN
	L.light_color = Color(1.0, 0.93, 0.88)
	L.light_energy = LIGHT_ENERGY
	L.light_specular = LIGHT_SPEC
	L.shadow_enabled = false
	L.visible = false
	node.add_child(L)


func _sync_canal_light(mixv: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	_ensure_canal_light()
	var L := node.get_node_or_null("CanalLight") as SpotLight3D
	if L == null:
		return
	var on := _present and state != "idle" and mixv > 0.05
	L.visible = on
	L.light_energy = LIGHT_ENERGY * clampf(mixv, 0.0, 1.0)
	L.spot_range = LIGHT_RANGE
	L.spot_attenuation = LIGHT_ATTEN
	L.light_specular = LIGHT_SPEC
	L.spot_angle = LIGHT_ANGLE


func _full_insert_depth() -> float:
	return maxf(_canal_len - TIP_CLEARANCE, 0.03)


func _sync_depth_pose() -> void:
	var full := _full_insert_depth()
	insert_depth = clampf(insert_depth, -0.05, full)
	# 还在体外时变形深度为 0，浅插入只撑开外口。
	_depth = maxf(insert_depth, 0.0)
	var hinge := _open_ab + _axis_ab * (insert_depth - MeshFactory.BLADE_LEN)
	if organs and organs.has_method("soft_offset_ab"):
		hinge += organs.call("soft_offset_ab", _open_ab)
	_place_at(hinge)


func place() -> void:
	if not is_present():
		return
	depth_control = false
	state = "inserted"
	_sync_depth_pose()
	_apply_jaws()
	_push_deform()


func toggle_depth_control() -> void:
	if not is_present():
		return
	depth_control = not depth_control
	if depth_control:
		state = "held"
	else:
		state = "inserted"
	_sync_depth_pose()
	_apply_jaws()
	_push_deform()


func is_depth_control() -> bool:
	return depth_control and is_present()


func _project_along(origin: Vector3, dir: Vector3) -> float:
	if organs == null or not organs.has_method("abdomen_frame"):
		return insert_depth
	var fr: Transform3D = organs.call("abdomen_frame")
	var o: Vector3 = fr * _open_ab
	var ax := (fr.basis * _axis_ab).normalized()
	var d := dir.normalized()
	var w0 := origin - o
	var c := d.dot(ax)
	var den := 1.0 - c * c
	var t := 0.0
	if absf(den) >= 1e-6:
		t = (c * w0.dot(ax) - w0.dot(d)) / den
	t = maxf(t, 0.0)
	var p := origin + d * t
	return (p - o).dot(ax)


func begin_depth_drag(origin: Vector3, dir: Vector3) -> bool:
	if not is_present() or not depth_control:
		return false
	_drag_depth = true
	_drag_d0 = insert_depth
	_drag_s0 = _project_along(origin, dir)
	return true


func update_depth_drag(origin: Vector3, dir: Vector3) -> void:
	if not _drag_depth:
		return
	var s := _project_along(origin, dir)
	insert_depth = _drag_d0 + (s - _drag_s0)
	_sync_depth_pose()
	_apply_jaws()
	_push_deform()


func end_depth_drag() -> void:
	_drag_depth = false


func debug_canal_light() -> Dictionary:
	_ensure_canal_light()
	var out := {"energy": 0.0, "range": 0.0, "attenuation": 0.0, "specular": 0.0, "angle": 0.0, "visible": false}
	if node == null:
		return out
	var L := node.get_node_or_null("CanalLight") as SpotLight3D
	if L == null:
		return out
	out["energy"] = L.light_energy
	out["range"] = L.spot_range
	out["attenuation"] = L.spot_attenuation
	out["specular"] = L.light_specular
	out["angle"] = L.spot_angle
	out["visible"] = L.visible
	return out


func _smooth(t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


func _ray_seg(o: Vector3, d: Vector3, a: Vector3, b: Vector3, rad: float) -> bool:
	var ab := b - a
	var len := ab.length()
	if len < 1e-6:
		return o.distance_to(a) <= rad + 0.01 or _ray_sphere(o, d, a, rad)
	var n := ab / len
	# 射线到线段最短距离
	var ao := a - o
	var dd := d.dot(d)
	var dn := d.dot(n)
	var det := dd - dn * dn
	var t: float
	var s: float
	if absf(det) < 1e-8:
		t = 0.0
		s = clampf((-ao).dot(n), 0.0, len)
	else:
		t = (ao.dot(d) - ao.dot(n) * dn) / det
		s = clampf((t * dn - ao.dot(n)), 0.0, len)
	if t < -0.02:
		return false
	var p := o + d * t
	var q := a + n * s
	return p.distance_to(q) <= rad + 0.008


func _ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> bool:
	var v := o - c
	var b := v.dot(d)
	var disc := b * b - v.dot(v) + r * r
	if disc < 0.0:
		return false
	var t := -b - sqrt(disc)
	if t < -0.02:
		t = -b + sqrt(disc)
	return t >= -0.02
