extends "res://scripts/tests/v0409b_check.gd"
## 0.4.30：可见子宫实例顶升、真实宫底触壁、15°杠杆+小平移、回收后只向上顶、脱垂同轴与缩短。
##   godot --headless --path . -s res://scripts/tests/v0443_check.gd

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
		print("v0443_check: fails=", fails)
		quit(1)
		return
	await _check_visible_lift_and_contact()
	await _check_lever_and_wrap()
	await _check_prolapse_axis_and_length()
	await _check_handoff_only_lifts_up()
	await _check_section_planes()
	print("v0443_check: fails=", fails)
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


func _swipe(ctl: Node, s0: Vector2, s1: Vector2, steps: int) -> void:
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


func _check_visible_lift_and_contact() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "ball rod ready for lift")
	if ctl == null:
		return
	ctl.call("set_diameter", 0.024)
	var opening: Vector3 = ctl.call("_opening_world")
	var axis := _axis(org, ctl)
	var apex := float(org.call("cavity_fundus_along_world", opening, axis))
	var contact := float(ctl.call("fundus_contact_depth"))
	var r := float(ctl.call("radius"))
	print("v0443 contact=%.1f apex=%.1f radius=%.1f mm" % [contact * 1000.0, apex * 1000.0, r * 1000.0])
	_ok(apex > 0.08, "cavity apex along the insertion axis is a real fundus (%.1f mm)" % (apex * 1000.0))
	# 触壁应贴近实际宫底内壁，不能再浅 30 mm。
	var cerv := float(ctl.call("_cervix_depth"))
	print("v0443 cerv=%.1f contact=%.1f apex=%.1f" % [cerv * 1000.0, contact * 1000.0, apex * 1000.0])
	_ok(contact > cerv + 0.025, "contact0 is clearly past the cervix (contact=%.1f cerv=%.1f mm)" % [
		contact * 1000.0, cerv * 1000.0])
	_ok(contact > (apex - r) + 0.004, "contact0 is deeper than the old anteverted-axis apex (contact=%.1f, old apex-r=%.1f mm)" % [
		contact * 1000.0, (apex - r) * 1000.0])
	# 先顶到真实触壁附近，子宫应尚未大幅顶起。
	ctl.call("debug_set_depth", contact - 0.001)
	await _phys(3)
	var vis0: Dictionary = org.call("debug_visible_uterus_lift")
	_ok(bool(vis0.get("visible", false)), "in-body uterus mesh is visible")
	# 再往里一段，顶升必须写到可见材质，并且网格位移约等于 lift。
	ctl.call("debug_set_depth", contact + 0.040)
	# debug_set_depth 不走闸门，需要再跑一次顶升写入。
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", contact + 0.040, 0.25)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(4)
	var lift := float(ctl.call("debug_fundus_lift"))
	var vis: Dictionary = org.call("debug_visible_uterus_lift")
	var shift: Vector3 = vis.get("shift_world", Vector3.ZERO)
	var along := shift.dot(axis)
	var tip: Vector3 = ctl.call("tip_world")
	var tip_s := (tip - opening).dot(axis)
	print("v0443 lift uniform=%.1f tool=%.1f rigid=%.1f along=%.1f tip=%.1f apex+l=%.1f n=%s" % [
		float(vis.get("uniform", 0.0)) * 1000.0, lift * 1000.0, float(vis.get("rigid", 0.0)),
		along * 1000.0, tip_s * 1000.0, (apex + lift) * 1000.0, vis.get("n")])
	_ok(lift > 0.025, "lift value grows when the ball goes past the real fundus (%.1f mm)" % (lift * 1000.0))
	# 0.4.30：宫体顶升走节点变换，着色器 fundus_lift 在宫体材质上应为 0。
	var node_along := Vector3(vis.get("node_shift_world", Vector3.ZERO)).dot(axis)
	_ok(absf(float(vis.get("uniform", 0.0))) < 0.001, "visible uterus shader fundus_lift is zero (lift is on the instance, uniform=%.1f)" % (float(vis.get("uniform", 0.0)) * 1000.0))
	_ok(along > 0.020 and absf(along - lift) < 0.008, "visible uterus posed verts move ≈ lift (%.1f vs %.1f mm)" % [
		along * 1000.0, lift * 1000.0])
	_ok(absf(node_along - lift) < 0.008, "visible uterus instance transform moves ≈ lift (%.1f vs %.1f mm)" % [
		node_along * 1000.0, lift * 1000.0])
	_ok(tip_s < contact + lift + 0.004, "ball does not pass the lifted inner fundus (tip=%.1f, wall=%.1f mm)" % [
		tip_s * 1000.0, (contact + lift) * 1000.0])
	ctl.call("debug_set_depth", -0.03)
	await _phys(1)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_lever_and_wrap() -> void:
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
	ctl.set("lateral", side * 0.04)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(2)
	var tip: Vector3 = ctl.call("tip_world")
	var rod: Vector3 = ctl.call("rod_axis_world")
	var ang := float(ctl.call("rod_tilt_angle"))
	var slide: Vector3 = ctl.call("pivot_slide_world")
	var pivot: Vector3 = opening + slide
	var perp := (tip - pivot).cross(rod).length()
	var handle := pivot - rod * 0.05
	var tip_side := (tip - pivot).dot(side)
	var handle_side := (handle - pivot).dot(side)
	print("v0443 lever ang=%.1f deg slide=%.1f perp=%.2f tip_side=%.1f handle_side=%.1f mm" % [
		rad_to_deg(ang), slide.length() * 1000.0, perp * 1000.0, tip_side * 1000.0, handle_side * 1000.0])
	_ok(perp < 0.003, "rigid rod still passes through the slid introitus pivot (perp=%.2f mm)" % (perp * 1000.0))
	_ok(ang > deg_to_rad(5.0) and ang <= deg_to_rad(10.5), "side tilt is within the 10° limit (%.1f°)" % rad_to_deg(ang))
	_ok(slide.length() > 0.003 and slide.length() <= 0.009 + 0.0005, "pivot slides a little, within 9 mm (%.1f mm)" % (slide.length() * 1000.0))
	_ok(tip_side * handle_side < 0.0, "handle and in-body tip swing to opposite sides of the pivot")
	# 再加大偏移，角度仍不超过上限，平移仍钳在 9 mm。
	ctl.set("lateral", side * 0.12)
	ctl.call("_sync_pose", 0.0)
	_ok(float(ctl.call("rod_tilt_angle")) <= deg_to_rad(10.5) + 0.002, "huge side offset is clamped to 10°")
	_ok(Vector3(ctl.call("pivot_slide_world")).length() <= 0.009 + 0.0005, "huge pointer offset keeps slide at 9 mm")
	var depth := float(ctl.get("depth"))
	var opening2: Vector3 = opening + Vector3(ctl.call("pivot_slide_world"))
	var w: Dictionary = org.call("debug_canal_wraps_rod", opening2, rest, ctl.call("rod_axis_world"), depth, 0.0065, float(ctl.call("radius")), 10)
	_ok(float(w.get("worst", 99.0)) < 0.008, "canal follows the tilted rod from the introitus (worst=%.2f mm open=%.2f)" % [
		float(w.get("worst", 0.0)) * 1000.0, float(w.get("open_err", 0.0)) * 1000.0])
	_ok(float(w.get("open_err", 1.0)) < 0.005, "introitus stays at the pivot (err=%.2f mm)" % (float(w.get("open_err", 0.0)) * 1000.0))
	ctl.set("lateral", Vector3.ZERO)
	ctl.call("debug_set_depth", -0.03)
	await _phys(1)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_prolapse_axis_and_length() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(pc != null, "prolapse controller exists")
	if pc == null:
		return
	var unscaled := float(pc.call("descent_max_unscaled")) if pc.has_method("descent_max_unscaled") else 0.0
	# 先激活几何
	ctl.call("set_diameter", 0.026)
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv + 0.016)
	await _phys(2)
	if pc.has_method("force_ball_rod_prolapse"):
		pc.call("force_ball_rod_prolapse", {"in_uterus": true, "ball_radius": ctl.call("radius"), "target": ctl.call("tip_world")})
		ctl.set("caught", true)
	pc.call("set_amount", 0.45)
	await _phys(6)
	unscaled = float(pc.call("descent_max_unscaled")) if pc.has_method("descent_max_unscaled") else unscaled
	var scaled := float(pc.call("descent_max"))
	print("v0443 descent_max %.1f -> %.1f mm (ratio=%.3f)" % [unscaled * 1000.0, scaled * 1000.0, scaled / maxf(unscaled, 1e-6)])
	_ok(unscaled > 0.05 and absf(scaled / unscaled - 0.88) < 0.02, "max prolapse length shortened by 12%% (%.1f -> %.1f mm)" % [
		unscaled * 1000.0, scaled * 1000.0])
	_ok(bool(org.call("kinds_hidden", "uterus")), "only the prolapse mesh is visible (in-body uterus hidden)")
	var opening: Vector3 = pc.call("introitus_world") if pc.has_method("introitus_world") else ctl.call("_opening_world")
	var axis := _axis(org, ctl)
	if pc.has_method("canal_axis_world"):
		var ain: Vector3 = pc.call("canal_axis_world")
		if ain.length_squared() > 1e-8:
			axis = ain.normalized()
	var nodes: PackedVector3Array = pc.call("node_positions")
	var worst := 0.0
	for i in nodes.size():
		var lat := (nodes[i] - opening).cross(axis).length()
		if lat > worst:
			worst = lat
	print("v0443 prolapse mid-descent lateral worst=%.1f mm n=%d" % [worst * 1000.0, nodes.size()])
	_ok(worst < 0.012, "prolapsing uterus stays coaxial with the canal/rod (worst lat=%.1f mm)" % (worst * 1000.0))
	# 再拉到完全脱出悬挂，检查子宫/阴道网格没有被挤成一点。
	pc.call("set_amount", 0.92)
	await _phys(6)
	if pc.has_method("debug_mesh_collapse"):
		var col: Dictionary = pc.call("debug_mesh_collapse")
		print("v0443 hanging collapse min_ring=%.2f min_edge=%.2f clustered=%s ok=%s" % [
			float(col.get("min_ring", 0)) * 1000.0, float(col.get("min_edge", 0)) * 1000.0,
			col.get("clustered"), col.get("ok")])
		_ok(bool(col.get("ok", false)) and float(col.get("min_ring", 0)) > 0.003,
			"hanging uterus mesh has no collapsed ring (min_ring=%.2f mm, clustered=%s)" % [
				float(col.get("min_ring", 0)) * 1000.0, col.get("clustered")])
	if org.has_method("debug_vagina_collapse"):
		var vcol: Dictionary = org.call("debug_vagina_collapse")
		print("v0443 vagina collapse mid-canal min_ring=%.2f min_edge=%.2f clustered=%s ok=%s" % [
			float(vcol.get("min_ring", 0)) * 1000.0, float(vcol.get("min_edge", 0)) * 1000.0,
			vcol.get("clustered"), vcol.get("ok")])
		_ok(bool(vcol.get("ok", false)), "vagina mid-canal is not pinched to a point (min_ring=%.2f mm, clustered=%s)" % [
			float(vcol.get("min_ring", 0)) * 1000.0, vcol.get("clustered")])
	if pc.has_method("reset"):
		pc.call("reset")
	ctl.set("caught", false)
	ctl.call("debug_set_depth", -0.03)
	await _phys(2)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_handoff_only_lifts_up() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	ctl.call("set_diameter", 0.024)
	var contact := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact - 0.004)
	await _phys(2)
	# 模拟悬挂回收完成：必须清掉外翻/拉长/脱垂残留，再按真触屏往里拖。
	if ctl.has_method("_leave_hanging_to_body"):
		ctl.call("_leave_hanging_to_body")
	await _phys(3)
	_ok(not bool(ctl.call("_link_on")), "hanging link is off after recovery")
	_ok(not bool(ctl.get("caught")), "not left in the caught branch after recovery")
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(pc == null or not bool(pc.call("is_active")), "prolapse is inactive after recovery")
	if org.has_method("canal_stretch_amount"):
		_ok(float(org.call("canal_stretch_amount")) < 0.02, "canal stretch/eversion is cleared after recovery")
	var vis_ut := not bool(org.call("kinds_hidden", "uterus")) if org.has_method("kinds_hidden") else true
	_ok(vis_ut, "in-body uterus is visible after recovery")
	var axis := _axis(org, ctl)
	var vis0: Dictionary = org.call("debug_visible_uterus_lift")
	var s0: Vector3 = vis0.get("shift_world", Vector3.ZERO)
	var tip: Vector3 = ctl.call("tip_world")
	var vis_rect := root.get_visible_rect()
	var cam := _cam()
	var p0 := _logical_of(tip)
	var p_in := _logical_of(tip + axis * 0.10)
	if p0.x < 0.0 or not vis_rect.grow(-4.0).has_point(p0):
		p0 = vis_rect.position + vis_rect.size * 0.5
	if p_in.x < 0.0 or not vis_rect.grow(-4.0).has_point(p_in):
		p_in = p0 + Vector2(0, -vis_rect.size.y * 0.22)
	await _swipe(ctl, p0, p_in, 16)
	var vis1: Dictionary = org.call("debug_visible_uterus_lift")
	var s1: Vector3 = vis1.get("shift_world", Vector3.ZERO)
	var along := (s1 - s0).dot(axis)
	var down := (s1 - s0).dot(-axis)
	print("v0443 after-recovery inward along=%.1f down=%.1f lift=%.1f" % [
		along * 1000.0, down * 1000.0, float(vis1.get("lift", 0.0)) * 1000.0])
	_ok(along > 0.010, "after recovery, continued inward drag lifts the visible uterus up (%.1f mm)" % (along * 1000.0))
	_ok(down <= 0.002, "after recovery, the visible uterus never moves downward (%.1f mm)" % (down * 1000.0))
	ctl.call("debug_set_depth", -0.03)
	await _phys(1)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_section_planes() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	var vm: Node = player.call("get_vagina_mode")
	var sec: Node = vm.call("cross_section") if vm else null
	_ok(sec != null and sec.has_method("debug_long_clearance"), "section view exposes clearance")
	if sec == null:
		return
	if sec.has_method("set_view_mode"):
		sec.call("set_view_mode", "both")
	if "visible_on" in sec:
		sec.set("visible_on", true)
	ctl.call("set_diameter", 0.022)
	var cerv := float(ctl.call("_cervix_depth"))
	# 几种姿态：中轴深插、杠杆侧摆、顶升后。
	var poses := [
		{"depth": cerv + 0.012, "lat": Vector3.ZERO, "tag": "mid"},
		{"depth": cerv + 0.012, "lat": Vector3(0.05, 0, 0), "tag": "tilt"},
	]
	var contact := float(ctl.call("fundus_contact_depth"))
	poses.append({"depth": contact + 0.030, "lat": Vector3.ZERO, "tag": "lift"})
	var opening: Vector3 = ctl.call("_opening_world")
	var rest := _axis(org, ctl)
	var up: Vector3 = ctl.call("_up_world") if ctl.has_method("_up_world") else Vector3.UP
	var side := rest.cross(up)
	if side.length_squared() < 1e-8:
		side = rest.cross(Vector3.RIGHT)
	side = side.normalized()
	for pose in poses:
		ctl.call("debug_set_depth", float(pose["depth"]))
		if pose["tag"] == "lift" and ctl.has_method("_update_fundus_lift"):
			ctl.call("_update_fundus_lift", float(pose["depth"]), 0.25)
			ctl.call("_sync_pose", 0.0)
			ctl.call("_apply_deform")
		if pose["lat"] != Vector3.ZERO:
			ctl.set("lateral", side * 0.05)
		else:
			ctl.set("lateral", Vector3.ZERO)
		ctl.call("_sync_pose", 0.0)
		ctl.call("_apply_deform")
		await _phys(2)
		if sec.has_method("debug_snap_section_planes"):
			sec.call("debug_snap_section_planes")
		var d: Dictionary = sec.call("debug_long_clearance")
		var half_u := 0.010 * 1.15 + 0.018
		var half_v := 0.009 * 1.15
		print("v0443 section %s rod_l=%.1f vag_l=%.1f ut_l=%.1f rod_c=%.1f vag_c=%.1f ut_c=%.1f mm" % [
			pose["tag"],
			float(d.get("rod_long", 99)) * 1000.0, float(d.get("vagina_long", 99)) * 1000.0,
			float(d.get("uterus_long", 99)) * 1000.0, float(d.get("rod_coronal", 99)) * 1000.0,
			float(d.get("vagina_coronal", 99)) * 1000.0, float(d.get("uterus_coronal", 99)) * 1000.0])
		_ok(float(d.get("rod_long", 99)) < half_v, "%s: rod is inside the sagittal slab (%.1f mm)" % [
			pose["tag"], float(d.get("rod_long", 99)) * 1000.0])
		_ok(float(d.get("vagina_long", 99)) < half_v, "%s: vagina is inside the sagittal slab (%.1f mm)" % [
			pose["tag"], float(d.get("vagina_long", 99)) * 1000.0])
		_ok(float(d.get("uterus_long", 99)) < half_u, "%s: uterus is inside the sagittal slab (%.1f mm)" % [
			pose["tag"], float(d.get("uterus_long", 99)) * 1000.0])
		_ok(float(d.get("rod_coronal", 99)) < half_u + 0.006, "%s: rod is inside the coronal slab (%.1f mm)" % [
			pose["tag"], float(d.get("rod_coronal", 99)) * 1000.0])
		_ok(float(d.get("uterus_coronal", 99)) < half_u + 0.006, "%s: uterus is inside the coronal slab (%.1f mm)" % [
			pose["tag"], float(d.get("uterus_coronal", 99)) * 1000.0])
	ctl.set("lateral", Vector3.ZERO)
	ctl.call("debug_set_depth", -0.03)
	await _phys(1)
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)

