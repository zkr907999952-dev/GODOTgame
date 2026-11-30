extends "res://scripts/tests/v0411_check.gd"
## 0.4.18（t13u）：子宫扯出后阴道接到宫颈；切到阴道互动不关创口并隐藏手术钳；
## 钢球沿体内插入方向一边把体外部分拉进体内一边捋直；大球外拉仍衔接脱垂。
##   godot --headless --path . -s res://scripts/tests/v0432_check.gd

const DT := 1.0 / 60.0

var vm: Node
var ctl: Node
var lk: RefCounted
var org: Node


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	if not await _enter_bed():
		print("v0432_check: fails=", fails)
		quit(1)
		return
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	var so := await _extract_keep_forceps()
	_ok(so != null and bool(so.call("is_extracted")), "uterus pulled out of the abdominal wound")
	if so == null:
		print("v0432_check: fails=", fails)
		quit(1)
		return
	await _check_join(so)
	await _check_mode_switch(so)
	await _check_straighten_in(so)
	print("v0432_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _extract_keep_forceps() -> Node:
	await _open_wound()
	s.call("set_tool", "forceps")
	s.call("debug_begin_extract", "uterus")
	s.call("debug_forceps_end")
	var so: Node = s.call("soft_organ", "uterus")
	for i in 40:
		s.call("debug_add_extract_charge", "uterus", 1.0, 1.0 / 30.0)
		s.call("_update_guts", DT)
	for i2 in 200:
		s.call("_update_guts", DT)
	# 再夹住体外子宫，让手术钳可见，供切模式检查。
	s.call("set_tool", "forceps")
	var cam: Camera3D = player.call("get_camera")
	var p: Vector3 = so.call("fundus_world")
	var o := (cam.global_position if cam else p + Vector3(0, 0, 0.25))
	var d := (p - o).normalized()
	s.call("debug_forceps_begin", o, d)
	s.call("_update_guts", DT)
	return so


func _check_join(so: Node) -> void:
	var gap := float(so.call("vagina_cervix_gap"))
	var st: PackedVector3Array = so.call("transition_stump_points")
	var os: Vector3 = so.call("visual_cervix_os_world")
	var cj: Vector3 = so.call("cervix_join_world")
	var hang: Vector3 = so.call("hang_point")
	print("JOIN gap %.1f mm, stump pts %d, os→join %.1f mm, hang→os %.1f mm" % [gap * 1000.0, st.size(), os.distance_to(cj) * 1000.0, hang.distance_to(os) * 1000.0])
	_ok(st.size() >= 2, "vagina transition stump is drawn to the hanging uterus")
	_ok(gap < 0.006, "vagina stays attached to the cervix (gap %.1f mm)" % (gap * 1000.0))
	# 悬挂点在「阴道顶端 → 宫颈口」这条连接线上（创口平面附近）
	var apex: Vector3 = so.call("canal_os_world")
	var conn := os - apex
	if conn.length_squared() > 1e-8:
		conn = conn.normalized()
		var off: float = ((hang - apex) - conn * (hang - apex).dot(conn)).length()
		_ok(off < 0.02, "hang point sits on the vagina–cervix connection (off %.1f mm)" % (off * 1000.0))


func _check_mode_switch(so: Node) -> void:
	var fn: Node3D = s.get("_forceps_node")
	var vis0 := fn != null and is_instance_valid(fn) and fn.visible
	var clamped0 := bool(s.call("is_forceps_clamped")) if s.has_method("is_forceps_clamped") else vis0
	_ok(vis0 or clamped0, "forceps are visible / clamped while holding the extracted uterus")
	var cut0 := bool(s.get("cut_open"))
	var flap0 := bool(s.get("flap_peeled"))
	_ok(cut0, "wound is open before switching mode")
	vm = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "enter vagina mode")
	await _frames(3)
	s.call("_update_guts", DT)
	await _phys(2)
	var fn2: Node3D = s.get("_forceps_node")
	var vis1 := fn2 != null and is_instance_valid(fn2) and fn2.visible
	_ok(not vis1, "forceps are hidden after switching to vagina mode")
	_ok(not bool(s.call("is_forceps_clamped")), "forceps release the tissue when hidden")
	_ok(bool(s.get("cut_open")) and bool(s.get("flap_peeled")), "vagina mode does not close the surgical wound (cut=%s flap=%s)" % [s.get("cut_open"), s.get("flap_peeled")])
	_ok(bool(s.call("is_active")), "surgery stays active so the wound and extracted uterus keep updating")
	_ok(bool(so.call("is_extracted")), "extracted uterus is still hanging after entering vagina mode")
	_ok(cut0 and flap0, "wound flags unchanged")


func _check_straighten_in(so: Node) -> void:
	org = player.call("get_organs")
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	ctl = vm.call("tool_controller")
	lk = ctl.call("link")
	_ok(ctl != null and lk != null, "ball rod + extracted-uterus link ready")
	ctl.call("set_diameter", 0.026)
	await _phys(2)
	var out0: Vector3 = so.get("outward")
	var fund0: Vector3 = so.call("fundus_world")
	var cerv0: Vector3 = so.call("cervix_world")
	var rest_c: Vector3 = so.call("rest_node_world", 0)
	var rest_f: Vector3 = so.call("rest_node_world", 5)
	var d0: float = fund0.distance_to(rest_f) + cerv0.distance_to(rest_c)
	var out_n0 := int(so.call("body_out_count"))
	var L: float = float(ctl.call("_canal_length"))
	var d := 0.0
	while d < L + 0.04:
		d += 0.004
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
	# 再往里推一段，让 ku 升起来
	for i in 80:
		ctl.call("debug_push_depth", d + 0.004 * float(i + 1), DT)
		await _phys(1)
		s.call("_update_guts", DT)
	var fund1: Vector3 = so.call("fundus_world")
	var cerv1: Vector3 = so.call("cervix_world")
	var d1: float = fund1.distance_to(rest_f) + cerv1.distance_to(rest_c)
	var out_n1 := int(so.call("body_out_count"))
	var ax: Vector3 = so.call("cervix_axis_world")
	var rod: Vector3 = ctl.call("_axis_world_canal")
	var ang := rad_to_deg(ax.angle_to(rod))
	print("INWARD dist-to-rest %.1f → %.1f mm, out nodes %d → %d, axis vs rod %.1f°, ku=%.2f k=%.2f" % [d0 * 1000.0, d1 * 1000.0, out_n0, out_n1, ang, float(lk.get("ku")), float(lk.get("k"))])
	_ok(d1 < d0 - 0.015, "external part is pulled into the body along the rod (dist to rest %.1f → %.1f mm)" % [d0 * 1000.0, d1 * 1000.0])
	_ok(ang < 20.0 or float(lk.get("ku")) > 0.5, "uterus aligns with the in-body rod direction (%.1f°, ku=%.2f)" % [ang, float(lk.get("ku"))])
	var a_dot_out := rod.normalized().dot(out0.normalized())
	_ok(a_dot_out < 0.85, "rod insertion direction is the in-body canal axis, not the outward wound normal (dot=%.2f)" % a_dot_out)
