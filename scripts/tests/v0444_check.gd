extends "res://scripts/tests/v0409b_check.gd"
## 0.4.30：枚举真实主场景里画出的子宫，用触屏深插断言可见网格世界位移；杠杆 15° + 小平移。
##   godot --headless --path . -s res://scripts/tests/v0444_check.gd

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
		print("v0444_check: fails=", fails)
		quit(1)
		return
	await _check_enumerate_and_visible_lift()
	await _check_lever_slide_and_wrap()
	print("v0444_check: fails=", fails)
	quit(1 if fails > 0 else 0)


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
	var a: Vector3 = org.call("canal_inward_axis_world") if org.has_method("canal_inward_axis_world") else ctl.call("_inward_axis_world")
	return a.normalized() if a.length_squared() > 1e-8 else Vector3(0, 1, 0)


func _cam() -> Camera3D:
	return player.get("_camera") as Camera3D if player else null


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


func _swipe(s0: Vector2, s1: Vector2, steps: int) -> void:
	_inject_touch(0, true, s0)
	await _frames(1)
	var prev := s0
	for i in steps:
		var p: Vector2 = s0.lerp(s1, float(i + 1) / float(steps))
		_inject_drag(0, p, prev)
		prev = p
		await _phys(1)
	_inject_touch(0, false, prev)
	await _frames(1)


func _screen_in(ctl: Node, org: Node, tip: Vector3) -> Array:
	var axis := _axis(org, ctl)
	var vis := root.get_visible_rect()
	var s0 := _logical_of(tip)
	var s_in := _logical_of(tip + axis * 0.10)
	if s0.x < 0.0 or not vis.grow(-4.0).has_point(s0):
		s0 = vis.position + vis.size * 0.5
	if s_in.x < 0.0 or not vis.grow(-4.0).has_point(s_in):
		s_in = s0 + Vector2(0, -vis.size.y * 0.22)
	return [s0, s_in]


func _check_enumerate_and_visible_lift() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "ball rod ready")
	if ctl == null or org == null:
		return
	ctl.call("set_diameter", 0.024)
	await _phys(2)
	var rows: Array = org.call("debug_enumerate_uterus_renderers")
	print("v0444 uterus renderers n=", rows.size())
	var vis_body := 0
	var vis_lift_nodes := 0
	var hidden_lift := 0
	var other_visible := 0
	for row in rows:
		var d: Dictionary = row
		print("v0444 mesh name=%s kind=%s vis=%s layers=%s organ=%s shader=%s ov=%s lift=%.1f rigid=%.1f node_lift=%s overlap=%.2f blend=%s path=%s" % [
			d.get("name"), d.get("kind"), d.get("visible"), d.get("layers"), d.get("in_organ_meshes"),
			str(d.get("shader", "")).get_file(), d.get("has_override"),
			float(d.get("fundus_lift", -1.0)) * 1000.0, float(d.get("fundus_lift_rigid", -1.0)),
			d.get("node_lift"), float(d.get("aabb_overlap", 0.0)), d.get("blend_count"), d.get("path")])
		var kind := str(d.get("kind", ""))
		var vis := bool(d.get("visible", false))
		var layers := int(d.get("layers", 1))
		var on_main := (layers & 1) != 0
		var is_ut_body := kind == "uterus" or kind == "uterus_cavity" or kind == "tube" or kind == "ovary" or bool(d.get("is_uterus_meta", false))
		if vis and on_main and is_ut_body:
			vis_body += 1
			if bool(d.get("node_lift", false)):
				vis_lift_nodes += 1
		elif is_ut_body and bool(d.get("node_lift", false)) and not vis:
			hidden_lift += 1
		elif vis and on_main and not is_ut_body and float(d.get("aabb_overlap", 0.0)) > 0.25:
			var path := str(d.get("path", ""))
			var nm2 := str(d.get("name", ""))
			var kind2 := str(d.get("kind", ""))
			var sz: Vector3 = d.get("size", Vector3.ZERO)
			# 忽略断面拷贝、皮肤/衣服、肠管、检查床/房间等大包围盒误伤。
			var ignore := (
				path.find("/Player/Body/") < 0
				or nm2.begins_with("Section")
				or kind2 == "colon" or kind2 == "small_intestine" or kind2 == "vagina"
				or nm2.find("Dress") >= 0 or nm2.find("Skin") >= 0 or nm2.find("Gut_") >= 0
			)
			# 只有体量和子宫差不多的网格，才可能是「看到的那个子宫」。
			var uter_like := sz.length() < 0.25 and sz.length() > 0.02
			if not ignore and uter_like:
				other_visible += 1
				print("v0444 SUSPECT unlifted visible mesh ", nm2, " kind=", kind2, " size=", sz, " path=", path)
	_ok(vis_body > 0, "at least one uterus-family mesh is visible on the main layer (n=%d)" % vis_body)
	_ok(vis_lift_nodes == vis_body, "every visible uterus-family mesh is on the instance-lift list (lifted=%d visible=%d)" % [
		vis_lift_nodes, vis_body])
	_ok(hidden_lift == 0 or vis_lift_nodes > 0, "lift is not only on hidden duplicates (hidden=%d visible_lifted=%d)" % [
		hidden_lift, vis_lift_nodes])
	_ok(other_visible == 0, "no other similar-size visible body mesh is an unlifted uterus stand-in (extra=%d)" % other_visible)

	var contact := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact - 0.001)
	await _phys(3)
	var axis := _axis(org, ctl)
	var c0: Vector3 = org.call("debug_visible_uterus_centroid_world")
	var vis0: Dictionary = org.call("debug_visible_uterus_lift")
	_ok(bool(vis0.get("visible", false)), "in-body uterus mesh is visible before the inward swipe")
	var tip: Vector3 = ctl.call("tip_world")
	var pair: Array = _screen_in(ctl, org, tip)
	print("v0444 swipe contact=%.1f depth=%.1f screen %s -> %s centroid0=%s" % [
		contact * 1000.0, float(ctl.get("depth")) * 1000.0, pair[0], pair[1], c0])
	await _swipe(pair[0], pair[1], 18)
	var lift := float(ctl.call("debug_fundus_lift"))
	var c1: Vector3 = org.call("debug_visible_uterus_centroid_world")
	var vis: Dictionary = org.call("debug_visible_uterus_lift")
	var along := Vector3(vis.get("shift_world", Vector3.ZERO)).dot(axis)
	var node_along := Vector3(vis.get("node_shift_world", Vector3.ZERO)).dot(axis)
	var centroid_along := (c1 - c0).dot(axis)
	var st: Dictionary = ctl.call("debug_insert_state") if ctl.has_method("debug_insert_state") else {}
	print("v0444 after swipe lift=%.1f posed=%.1f node=%.1f centroid=%.1f desired=%.1f clamp=%s uniform=%.1f n=%s" % [
		lift * 1000.0, along * 1000.0, node_along * 1000.0, centroid_along * 1000.0,
		float(st.get("desired", 0.0)) * 1000.0, str(st.get("clamp", "")),
		float(vis.get("uniform", 0.0)) * 1000.0, vis.get("n")])
	_ok(lift > 0.015, "real touch past the fundus produces a lift value (%.1f mm)" % (lift * 1000.0))
	_ok(along > 0.012 and absf(along - lift) < 0.010, "posed visible uterus verts move ≈ lift (%.1f vs %.1f mm)" % [
		along * 1000.0, lift * 1000.0])
	_ok(node_along > 0.012 and absf(node_along - lift) < 0.010, "visible uterus instance origin moves ≈ lift (%.1f vs %.1f mm)" % [
		node_along * 1000.0, lift * 1000.0])
	_ok(centroid_along > 0.012 and absf(centroid_along - lift) < 0.012, "visible uterus world centroid moves ≈ lift (%.1f vs %.1f mm)" % [
		centroid_along * 1000.0, lift * 1000.0])
	_ok(absf(float(vis.get("uniform", 0.0))) < 0.001, "uterus shader uniform is not the lift path (%.1f mm)" % (
		float(vis.get("uniform", 0.0)) * 1000.0))
	ctl.call("debug_set_depth", -0.03)
	await _phys(1)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_lever_slide_and_wrap() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	ctl.call("set_diameter", 0.022)
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv - 0.008)
	await _phys(2)
	var opening: Vector3 = ctl.call("_opening_world")
	var rest := _axis(org, ctl)
	var up: Vector3 = ctl.call("_up_world") if ctl.has_method("_up_world") else Vector3.UP
	var side := rest.cross(up)
	if side.length_squared() < 1e-8:
		side = rest.cross(Vector3.RIGHT)
	side = side.normalized()
	# 中等侧向：应同时有平移和摆角。
	ctl.set("lateral", side * 0.04)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(2)
	var slide: Vector3 = ctl.call("pivot_slide_world")
	var ang := float(ctl.call("rod_tilt_angle"))
	var rod: Vector3 = ctl.call("rod_axis_world")
	var tip: Vector3 = ctl.call("tip_world")
	var pivot := opening + slide
	var perp := (tip - pivot).cross(rod).length()
	print("v0444 lever ang=%.1f slide=%.1f perp=%.2f mm" % [rad_to_deg(ang), slide.length() * 1000.0, perp * 1000.0])
	_ok(slide.length() > 0.003 and slide.length() <= 0.009 + 0.0005, "medium offset uses a small pivot slide (%.1f mm)" % (slide.length() * 1000.0))
	_ok(ang > deg_to_rad(5.0) and ang <= deg_to_rad(10.5), "medium side offset tilt stays within 10° (%.1f°)" % rad_to_deg(ang))
	_ok(perp < 0.003, "rod stays rigid through the slid pivot (perp=%.2f mm)" % (perp * 1000.0))
	# 纯小平移（小于 9 mm）不应再被迫摆角。
	ctl.set("lateral", side * 0.005)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(1)
	var slide_s: Vector3 = ctl.call("pivot_slide_world")
	var ang_s := float(ctl.call("rod_tilt_angle"))
	print("v0444 small slide=%.1f ang=%.2f deg" % [slide_s.length() * 1000.0, rad_to_deg(ang_s)])
	_ok(absf(slide_s.length() - 0.005) < 0.001, "sub-limit offset is taken as translation (%.1f mm)" % (slide_s.length() * 1000.0))
	_ok(ang_s < deg_to_rad(1.0), "sub-limit offset does not force a tilt (%.2f°)" % rad_to_deg(ang_s))
	# 大偏移：角和平移都钳住，阴道仍包住杆。
	ctl.set("lateral", side * 0.12)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(2)
	_ok(float(ctl.call("rod_tilt_angle")) <= deg_to_rad(10.5) + 0.002, "large side offset clamps tilt to 10°")
	_ok(Vector3(ctl.call("pivot_slide_world")).length() <= 0.009 + 0.0005, "large offset clamps slide to 9 mm")
	var depth := float(ctl.get("depth"))
	var opening2: Vector3 = opening + Vector3(ctl.call("pivot_slide_world"))
	var w: Dictionary = org.call("debug_canal_wraps_rod", opening2, rest, ctl.call("rod_axis_world"), depth, 0.0065, float(ctl.call("radius")), 10)
	_ok(float(w.get("worst", 99.0)) < 0.008, "canal still wraps the slid+tilted rod (worst=%.2f mm)" % (float(w.get("worst", 0.0)) * 1000.0))
	ctl.set("lateral", Vector3.ZERO)
	ctl.call("debug_set_depth", -0.03)
	await _phys(1)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)
