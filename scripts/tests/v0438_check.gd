extends "res://scripts/tests/v0409b_check.gd"
## 0.4.24：正常插入与悬挂顶回后共用宫底顶升（沿插入轴朝体内），
## 以及脱垂子宫外壁在宫口脉搏后仍保留全部表面。
##   godot --headless --path . -s res://scripts/tests/v0438_check.gd

const DT := 1.0 / 60.0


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
	var org: Node = player.call("get_organs")
	if not await _enter_bed():
		print("v0438_check: fails=", fails)
		quit(1)
		return
	await _check_normal_lift(org)
	await _check_handoff_lift(org)
	await _check_prolapse_walls(org)
	print("v0438_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _inward_world(org: Node, ctl: Node) -> Vector3:
	var axis := Vector3(0, 1, 0)
	if org and org.has_method("canal_inward_axis_world"):
		axis = org.call("canal_inward_axis_world")
	elif ctl:
		axis = ctl.call("_axis_world")
	if axis.length_squared() > 1e-8:
		return axis.normalized()
	return Vector3(0, 1, 0)


func _drag_past_fundus(ctl: Node, org: Node, tag: String) -> void:
	_ok(ctl != null, "%s: ball rod ready" % tag)
	if ctl == null:
		return
	ctl.call("set_diameter", 0.026)
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv + 0.014)
	await _phys(3)
	_ok(bool(ctl.get("through_cervix")), "%s: ball is through the cervix" % tag)
	var contact0 := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact0 - 0.002)
	await _phys(2)
	var lift0 := float(ctl.call("debug_fundus_lift"))
	var shift0: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var c0: Vector3 = ctl.call("debug_visible_uterus_center")
	var opening: Vector3 = ctl.call("_opening_world")
	var axis := _inward_world(org, ctl)
	var aim := opening + axis * (contact0 + 0.12)
	var side := Vector3.UP.cross(axis)
	if side.length_squared() < 1e-6:
		side = Vector3.RIGHT.cross(axis)
	side = side.normalized()
	var origin := aim + side * 0.35
	var dir := (aim - origin).normalized()
	var proj: Vector3 = ctl.call("project_pointer", origin, dir)
	var desired := (proj - opening).dot(axis)
	_ok(desired > contact0 + 0.04, "%s: pointer projects past the fundus (desired=%.1f contact=%.1f mm)" % [
		tag, desired * 1000.0, contact0 * 1000.0])
	ctl.call("begin_drag", Vector2.ZERO, origin, dir)
	for i in 16:
		ctl.call("update_drag", Vector2.ZERO, origin, dir)
		await _phys(1)
	ctl.call("end_drag")
	var lift1 := float(ctl.call("debug_fundus_lift"))
	var shift1: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var along := (shift1 - shift0).dot(axis)
	var c1: Vector3 = c0 + shift1
	var center_along := (c1 - c0).dot(axis)
	_ok(lift1 > 0.02 and lift1 > lift0 + 0.015, "%s: deep insertion lifts the fundus (%.1f -> %.1f mm)" % [
		tag, lift0 * 1000.0, lift1 * 1000.0])
	_ok(along > 0.015 and center_along > 0.015,
		"%s: uterus center moves inward along the insertion axis (shift=%.1f center=%.1f mm, axis=%s)" % [
			tag, along * 1000.0, center_along * 1000.0, axis])
	print("v0438 %s lift=%.1f mm along=%.1f mm center=%.1f mm" % [
		tag, lift1 * 1000.0, along * 1000.0, center_along * 1000.0])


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


func _check_normal_lift(org: Node) -> void:
	var ctl: Node = await _enter_ball_rod()
	await _drag_past_fundus(ctl, org, "normal")
	ctl.call("debug_set_depth", -0.03)
	await _phys(2)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _open_ring_cut() -> bool:
	s = player.call("get_surgery")
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
		await _frames(2)
	var nav: Vector3 = s.get("_navel_rest") if "_navel_rest" in s else Vector3.ZERO
	var org: Node = player.call("get_organs")
	if nav == Vector3.ZERO and org:
		nav = org.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	s.call("set_cut_mode", "ring")
	if not bool(s.call("debug_set_ring_preview", c, 0.03, 0.022)):
		return false
	if not bool(s.call("confirm_cut", false)):
		return false
	if s.has_method("debug_finish_cut_anim"):
		s.call("debug_finish_cut_anim")
	if s.has_method("debug_settle_eversion"):
		s.call("debug_settle_eversion")
	await _phys(3)
	await _frames(2)
	return bool(s.get("cut_open"))


func _extract_uterus() -> Node:
	s = player.call("get_surgery")
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
		await _frames(2)
	if not bool(s.get("cut_open")):
		await _open_ring_cut()
	if s.get("speculum") and s.get("speculum").has_method("force_clear"):
		s.get("speculum").call("force_clear")
	s.call("set_tool", "forceps")
	s.call("debug_begin_extract", "uterus")
	s.call("debug_forceps_end")
	for i in 40:
		s.call("debug_add_extract_charge", "uterus", 1.0, 1.0 / 30.0)
		s.call("_update_guts", DT)
		await _phys(1)
	for i2 in 80:
		s.call("_update_guts", DT)
		await _phys(1)
	s.call("set_tool", "")
	return s.call("soft_organ", "uterus")


func _push_hanging_in(ctl: Node, lk) -> bool:
	ctl.call("set_diameter", 0.016)
	if not bool(ctl.call("_link_on")):
		lk.call("update", 0.0)
	var sc := float(lk.get("s_cervix"))
	var sf := float(lk.get("s_fundus"))
	var contact := float(lk.call("fundus_contact_depth", ctl.call("radius"))) if lk.has_method("fundus_contact_depth") else lerpf(sc, sf, 0.9)
	ctl.call("debug_set_depth", lerpf(sc, sf, 0.55))
	await _phys(4)
	_ok(bool(ctl.call("is_in_uterus")), "ball is inside the hanging uterus")
	ctl.set("dragging", true)
	var d := maxf(float(ctl.get("depth")), contact - 0.002)
	var started := false
	s = player.call("get_surgery")
	for i in 120:
		d += 0.003
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
		if bool(lk.get("reeling")) and bool(lk.get("reel_push")):
			started = true
			break
	_ok(started, "pushing past the fundus starts reinsertion")
	if not started:
		ctl.set("dragging", false)
		return false
	var steps := 0
	while bool(lk.get("reeling")) and steps < 400:
		d += 0.004
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
		steps += 1
	ctl.set("dragging", false)
	return int(lk.get("handoff_count")) >= 1


func _check_handoff_lift(org: Node) -> void:
	var so: Node = await _extract_uterus()
	_ok(so != null and bool(so.call("is_extracted")), "uterus is extracted and hanging")
	if so == null:
		return
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "ball rod ready after extract")
	if ctl == null:
		return
	var lk = ctl.call("link")
	_ok(lk != null, "extracted-uterus link ready")
	if lk == null:
		return
	_ok(await _push_hanging_in(ctl, lk), "hanging uterus is pushed back into the body")
	await _frames(3)
	_ok(not bool(org.get_meta("uterus_extracted", true)), "uterus is no longer marked extracted")
	_ok(bool(ctl.get("through_cervix")), "ball stays in the in-body uterus after handoff")
	# 交接后再深插：必须走体内顶升，且沿休息插入轴朝里，不能沿悬挂残留方向往下。
	await _drag_past_fundus(ctl, org, "after-handoff")
	ctl.call("debug_set_depth", -0.03)
	await _phys(2)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	s = player.call("get_surgery")
	if s and bool(s.call("is_active")):
		s.call("exit_surgery")
	await _frames(2)


func _check_prolapse_walls(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	if vm and not bool(vm.call("is_active")):
		_ok(bool(vm.call("enter")), "enter vagina mode for prolapse walls")
	await _frames(2)
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(pc != null, "prolapse controller exists")
	if pc == null:
		return
	pc.call("set_amount", 0.45)
	await _phys(8)
	var model = pc.get("_model")
	_ok(model != null, "prolapse model exists")
	if model == null:
		return
	var before: Dictionary = model.call("debug_wall_surfaces") if model.has_method("debug_wall_surfaces") else {}
	var sc0 := int(before.get("surface_count", model.mesh.get_surface_count() if model.mesh else 0))
	_ok(sc0 >= 2, "prolapsed uterus has inner and outer surfaces before pulse (count=%d)" % sc0)
	var mid: Dictionary = model.call("debug_force_os_pulse", 0.80) if model.has_method("debug_force_os_pulse") else {}
	var after: Dictionary = model.call("debug_force_os_pulse", 1.20) if model.has_method("debug_force_os_pulse") else mid
	var sc1 := int(after.get("surface_count", 0))
	_ok(sc1 >= 2 and sc1 >= sc0, "os pulse keeps all surfaces, including the outer wall (%d -> %d)" % [sc0, sc1])
	_ok(bool(after.get("aabb_ok", false)) and bool(after.get("visible", false)),
		"prolapsed uterus stays visible with a valid AABB after pulse")
	if pc.has_method("reset"):
		pc.call("reset")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)
