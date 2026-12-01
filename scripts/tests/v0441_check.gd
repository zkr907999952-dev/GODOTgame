extends "res://scripts/tests/v0409b_check.gd"
## 0.4.27：屏幕增量顶升（鼠标/触屏）、顶回后方向、脱垂滞回、点宫口再插入、
## 阴道随顶升拉长、大偏移时阴道包裹杆。不打包。
##   godot --headless --path . -s res://scripts/tests/v0441_check.gd

const DT := 1.0 / 60.0
const ANDROID_RES := [
	{"size": Vector2i(2400, 1080), "dpi": 2.75, "tag": "2400x1080"},
	{"size": Vector2i(1920, 1080), "dpi": 2.0, "tag": "1920x1080"},
]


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
		print("v0441_check: fails=", fails)
		quit(1)
		return
	_check_debug_overlay_api()
	await _check_canal_wraps_rod()
	await _check_mouse_and_touch_lift()
	await _check_prolapse_stable_and_os_insert()
	print("v0441_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _cam() -> Camera3D:
	return player.get("_camera") as Camera3D if player else null


func _enter_ball_rod() -> Node:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
		await _frames(2)
	_ok(bool(vm.call("enter")), "enter vagina mode")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	return vm.call("tool_controller")


func _axis(org: Node, ctl: Node) -> Vector3:
	var a: Vector3 = org.call("canal_inward_axis_world") if org.has_method("canal_inward_axis_world") else ctl.call("_axis_world")
	return a.normalized() if a.length_squared() > 1e-8 else Vector3(0, 1, 0)


func _logical_of(world: Vector3) -> Vector2:
	var cam := _cam()
	if cam == null or cam.is_position_behind(world):
		return Vector2(-1, -1)
	return cam.unproject_position(world)


func _inject_touch(idx: int, pressed: bool, logical: Vector2) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.pressed = pressed
	ev.position = root.get_final_transform() * logical
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _inject_drag(idx: int, logical: Vector2, prev: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = root.get_final_transform() * logical
	ev.relative = root.get_final_transform().basis_xform(logical - prev)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _inject_mouse(pressed: bool, logical: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = logical
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _inject_mouse_move(logical: Vector2, prev: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = logical
	ev.relative = logical - prev
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _swipe_logical(ctl: Node, s0: Vector2, s1: Vector2, steps: int, use_mouse: bool) -> void:
	if use_mouse:
		_inject_mouse(true, s0)
	else:
		_inject_touch(0, true, s0)
	await _frames(1)
	var prev := s0
	for i in steps:
		var p: Vector2 = s0.lerp(s1, float(i + 1) / float(steps))
		if use_mouse:
			_inject_mouse_move(p, prev)
		else:
			_inject_drag(0, p, prev)
		prev = p
		await _phys(1)
	if use_mouse:
		_inject_mouse(false, prev)
	else:
		_inject_touch(0, false, prev)
	await _frames(1)


func _screen_in_out(ctl: Node, org: Node, tip: Vector3) -> Array:
	var axis := _axis(org, ctl)
	var vis := root.get_visible_rect()
	var s0 := _logical_of(tip)
	var s_in := _logical_of(tip + axis * 0.10)
	var s_out := _logical_of(tip - axis * 0.10)
	if s0.x < 0.0 or not vis.grow(-4.0).has_point(s0):
		s0 = vis.position + vis.size * 0.5
	if s_in.x < 0.0 or not vis.grow(-4.0).has_point(s_in):
		s_in = s0 + Vector2(0, -vis.size.y * 0.22)
	if s_out.x < 0.0 or not vis.grow(-4.0).has_point(s_out):
		s_out = s0 + Vector2(0, vis.size.y * 0.22)
	return [s0, s_in, s_out]


func _check_debug_overlay_api() -> void:
	var settings = main.get_node_or_null("GameSettings") if main else null
	_ok(settings != null, "GameSettings exists")
	if settings == null:
		return
	_ok(not bool(settings.get("debug_lift_overlay")), "lift debug overlay is off by default")
	if settings.has_method("set_debug_lift_overlay"):
		settings.call("set_debug_lift_overlay", true)
		_ok(bool(settings.get("debug_lift_overlay")), "lift debug overlay can be turned on")
		settings.call("set_debug_lift_overlay", false)


func _check_canal_wraps_rod() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "ball rod ready for wrap test")
	if ctl == null:
		return
	ctl.call("set_diameter", 0.022)
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv - 0.01)
	await _phys(3)
	var opening: Vector3 = ctl.call("_opening_world")
	var axis := _axis(org, ctl)
	var up: Vector3 = ctl.call("_up_world") if ctl.has_method("_up_world") else Vector3.UP
	var side := axis.cross(up)
	if side.length_squared() < 1e-8:
		side = axis.cross(Vector3.RIGHT)
	side = side.normalized()
	var shaft := 0.0065
	var r := float(ctl.call("radius"))
	var depth := float(ctl.get("depth"))
	var offsets := [side * 0.016, -side * 0.016, up * 0.014, (side + up).normalized() * 0.020]
	for off in offsets:
		ctl.set("lateral", off)
		ctl.call("_sync_pose", 0.0)
		ctl.call("_apply_deform")
		await _phys(2)
		var rod: Vector3 = ctl.call("rod_axis_world") if ctl.has_method("rod_axis_world") else (axis + off).normalized()
		var w: Dictionary = org.call("debug_canal_wraps_rod", opening, axis, rod, depth, shaft, r, 10)
		_ok(float(w.get("worst", 99.0)) < 0.008, "canal wraps rod at offset %.1f mm (worst err=%.2f mm at s=%.1f, follow=%.1f)" % [
			off.length() * 1000.0, float(w.get("worst", 0.0)) * 1000.0,
			float(w.get("fail_s", 0.0)) * 1000.0, float(w.get("follow", 0.0)) * 1000.0])
		print("v0441 wrap offset=%.1f worst=%.2f follow=%.1f mm" % [
			off.length() * 1000.0, float(w.get("worst", 0.0)) * 1000.0, float(w.get("follow", 0.0)) * 1000.0])
	ctl.set("lateral", Vector3.ZERO)
	ctl.call("debug_set_depth", -0.03)
	await _phys(1)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_mouse_and_touch_lift() -> void:
	root.size = Vector2i(1280, 720)
	await _frames(3)
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	# 先用鼠标：球顶到宫底后再沿屏幕插入方向继续拖。
	await _lift_from_fundus(ctl, org, "mouse", true)
	# 触屏同样路径。
	await _apply_res(Vector2i(2400, 1080), 2.75)
	ctl = await _enter_ball_rod()
	if ctl:
		await _lift_from_fundus(ctl, org, "touch-2400x1080", false)
	await _apply_res(Vector2i(1920, 1080), 2.0)
	ctl = await _enter_ball_rod()
	if ctl:
		await _lift_from_fundus(ctl, org, "touch-1920x1080", false)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _apply_res(sz: Vector2i, dpi: float) -> void:
	root.size = sz
	if hud and hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", dpi)
	await _frames(4)


func _lift_from_fundus(ctl: Node, org: Node, tag: String, use_mouse: bool) -> void:
	ctl.call("set_diameter", 0.024)
	var contact0 := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact0 - 0.001)
	await _phys(3)
	_ok(bool(ctl.get("through_cervix")), "%s: ball is through the cervix at the fundus" % tag)
	var st: Dictionary = ctl.call("debug_insert_state") if ctl.has_method("debug_insert_state") else {}
	_ok(st.has("desired") and st.has("contact0") and st.has("lift") and st.has("clamp") and st.has("branch"),
		"%s: debug_insert_state has desired/contact/lift/clamp/branch" % tag)
	var lift0 := float(ctl.call("debug_fundus_lift"))
	var shift0: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var vag0: Dictionary = org.call("debug_vagina_lift_offsets") if org.has_method("debug_vagina_lift_offsets") else {}
	var opening: Vector3 = ctl.call("_opening_world")
	var axis := _axis(org, ctl)
	var tip: Vector3 = ctl.call("tip_world")
	var dist0 := tip.distance_to(opening)
	var pair: Array = _screen_in_out(ctl, org, tip)
	var s0: Vector2 = pair[0]
	var s_in: Vector2 = pair[1]
	var s_out: Vector2 = pair[2]
	print("v0441 %s at fundus contact=%.1f depth=%.1f lift=%.1f screen %s -> in %s" % [
		tag, contact0 * 1000.0, float(ctl.get("depth")) * 1000.0, lift0 * 1000.0, s0, s_in])
	await _swipe_logical(ctl, s0, s_in, 18, use_mouse)
	var lift1 := float(ctl.call("debug_fundus_lift"))
	var shift1: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var along := (shift1 - shift0).dot(axis)
	var vag1: Dictionary = org.call("debug_vagina_lift_offsets") if org.has_method("debug_vagina_lift_offsets") else {}
	var st1: Dictionary = ctl.call("debug_insert_state") if ctl.has_method("debug_insert_state") else {}
	print("v0441 %s after inward lift=%.1f->%.1f along=%.1f desired=%.1f contact=%.1f clamp=%s vag open=%.2f cerv=%.1f" % [
		tag, lift0 * 1000.0, lift1 * 1000.0, along * 1000.0,
		float(st1.get("desired", 0.0)) * 1000.0, float(st1.get("contact0", 0.0)) * 1000.0, str(st1.get("clamp", "")),
		float(vag1.get("open", 0.0)) * 1000.0, float(vag1.get("cerv", 0.0)) * 1000.0])
	_ok(lift1 > 0.015 and lift1 > lift0 + 0.012, "%s: continued inward drag past the fundus lifts the uterus (%.1f -> %.1f mm)" % [
		tag, lift0 * 1000.0, lift1 * 1000.0])
	_ok(along > 0.012, "%s: whole uterus moves inward/up along the insertion axis (%.1f mm)" % [tag, along * 1000.0])
	if not vag1.is_empty():
		_ok(float(vag1.get("open", 1.0)) < 0.004, "%s: introitus stays put while lifting (%.2f mm)" % [
			tag, float(vag1.get("open", 0.0)) * 1000.0])
		_ok(float(vag1.get("cerv", 0.0)) > 0.010, "%s: upper vagina follows the cervix (%.1f mm)" % [
			tag, float(vag1.get("cerv", 0.0)) * 1000.0])
	# 向外：沿屏幕朝外口方向拖，球应靠近外口。
	var tip2: Vector3 = ctl.call("tip_world")
	var pair2: Array = _screen_in_out(ctl, org, tip2)
	await _swipe_logical(ctl, pair2[0], pair2[2], 16, use_mouse)
	var tip3: Vector3 = ctl.call("tip_world")
	var dist3 := tip3.distance_to(opening)
	var dist2 := tip2.distance_to(opening)
	print("v0441 %s outward tip dist %.1f -> %.1f mm" % [tag, dist2 * 1000.0, dist3 * 1000.0])
	_ok(dist3 < dist2 - 0.006, "%s: dragging toward the introitus on screen moves the ball closer to the opening (%.1f -> %.1f mm)" % [
		tag, dist2 * 1000.0, dist3 * 1000.0])
	ctl.call("debug_set_depth", -0.03)
	await _phys(2)


func _check_prolapse_stable_and_os_insert() -> void:
	root.size = Vector2i(1280, 720)
	if hud and hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", 1.0)
	await _frames(2)
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	ctl.call("set_diameter", 0.026)
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv + 0.016)
	await _phys(3)
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(pc != null, "prolapse controller exists")
	if pc == null:
		return
	var ctx := {
		"in_uterus": true,
		"ball_radius": ctl.call("radius"),
		"pull_speed": 1.0,
		"pull_force": 1.0,
		"target": ctl.call("tip_world"),
	}
	var n0 := int(ctl.get("prolapse_trigger_count"))
	var ok := false
	if pc.has_method("force_ball_rod_prolapse"):
		ok = bool(pc.call("force_ball_rod_prolapse", ctx))
	if ok:
		ctl.set("caught", true)
	pc.call("set_amount", 0.70)
	await _phys(8)
	_ok(bool(pc.call("is_active")) and float(pc.get("descent")) > 0.04, "uterus is fully hanging/prolapsed")
	# 滞回：刚触发且 descent 已经较大时，连续 8 帧不得被立刻复位。
	var flicker := 0
	for i in 8:
		await _phys(1)
		if not bool(pc.call("is_active")) or not bool(ctl.get("caught")):
			flicker += 1
	var n1 := int(ctl.get("prolapse_trigger_count"))
	_ok(flicker == 0, "prolapse stays on for 8 frames without flicker (drops=%d, triggers %d->%d)" % [flicker, n0, n1])
	# 拔出球，点宫口再插入。
	if ctl.has_method("_release_catch"):
		ctl.call("_release_catch", true)
	await _phys(2)
	ctl.set("caught", false)
	ctl.call("debug_set_depth", -0.05)
	await _phys(2)
	_ok(bool(pc.call("is_active")), "hanging uterus remains after the ball is withdrawn")
	var os: Vector3 = pc.call("cervix_world")
	var cam := _cam()
	var inserted := false
	if cam and ctl.has_method("try_begin_os_insert"):
		var origin: Vector3 = cam.global_position
		var dir: Vector3 = (os - origin).normalized()
		inserted = bool(ctl.call("try_begin_os_insert", origin, dir))
	await _phys(2)
	var tip: Vector3 = ctl.call("tip_world")
	_ok(inserted, "clicking the prolapsed cervix re-inserts the ball")
	_ok(bool(ctl.get("caught")) or tip.distance_to(os) < 0.04,
		"ball sits at the prolapsed os after re-insert (dist=%.1f mm caught=%s)" % [
			tip.distance_to(os) * 1000.0, ctl.get("caught")])
	# 顶回后切回正常体内：悬挂网格隐藏，体内子宫显示。
	pc.call("set_amount", 0.0)
	if ctl.has_method("_finish_prolapse_to_body"):
		ctl.call("_finish_prolapse_to_body")
	await _phys(3)
	_ok(not bool(pc.call("is_active")), "prolapse is cleared after push-back")
	_ok(not bool(ctl.get("caught")), "caught is cleared; back to normal ball-rod mode")
	var vis_ut := true
	if org.has_method("kinds_hidden"):
		vis_ut = not bool(org.call("kinds_hidden", "uterus"))
	_ok(vis_ut, "in-body uterus is visible again after handoff")
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)
