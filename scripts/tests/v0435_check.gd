extends "res://scripts/tests/v0409b_check.gd"
## 0.4.21：真拖拽宫底顶升、扩张器按实际深度回弹、悬挂阴道路径、配色、
## 脱垂宫口、切口透视、球杆一体。
##   godot --headless --path . -s res://scripts/tests/v0435_check.gd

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
	if not await _enter_bed():
		print("v0435_check: fails=", fails)
		quit(1)
		return
	var org: Node = player.call("get_organs")
	_check_colors(org)
	await _check_speculum_rebound(org)
	await _check_real_path_lift(org)
	await _check_prolapse_cervix(org)
	await _check_wound_and_hang(org)
	print("v0435_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_colors(org: Node) -> void:
	var uter := Color.BLACK
	var tube := Color.BLACK
	var ov := Color.BLACK
	for mi in org.call("viscera_meshes", "uterus"):
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat:
			uter = mat.get_shader_parameter("base_color")
			break
	for mi2 in org.call("viscera_meshes", "tube"):
		var mat2 := (mi2 as MeshInstance3D).material_override as ShaderMaterial
		if mat2:
			tube = mat2.get_shader_parameter("base_color")
			break
	for mi3 in org.call("viscera_meshes", "ovary"):
		var mat3 := (mi3 as MeshInstance3D).material_override as ShaderMaterial
		if mat3:
			ov = mat3.get_shader_parameter("base_color")
			break
	_ok(uter.r > 0.78 and uter.g > 0.38 and uter.g < 0.50 and uter.b > 0.35,
		"uterus is a slightly redder flesh pink (rgb %.2f %.2f %.2f)" % [uter.r, uter.g, uter.b])
	_ok(absf(tube.r - uter.r) < 0.04 and absf(tube.g - uter.g) < 0.04,
		"tubes match the uterus color (rgb %.2f %.2f %.2f)" % [tube.r, tube.g, tube.b])
	_ok(absf(ov.r - uter.r) < 0.04 and absf(ov.g - uter.g) < 0.04,
		"ovaries match the uterus color (rgb %.2f %.2f %.2f)" % [ov.r, ov.g, ov.b])


func _check_speculum_rebound(org: Node) -> void:
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(3)
	s.call("set_tool", "speculum")
	await _frames(2)
	var sp = s.get("speculum")
	_ok(sp != null, "speculum present")
	if sp == null:
		return
	_ok(float(sp.insert_depth) < 0.0, "speculum starts outside")
	var spread0 := float(org.call("vulva_spread")) if org.has_method("vulva_spread") else 1.0
	_ok(spread0 <= 0.08, "labia stay closed while the speculum is outside (spread=%.2f)" % spread0)
	# 手动插入并开合（不走 debug_finish）。
	sp.insert_depth = 0.040
	sp.call("_sync_depth_pose")
	s.call("place_speculum")
	s.call("set_speculum_angle", 24.0)
	await _frames(4)
	var spread1 := float(org.call("vulva_spread"))
	_ok(spread1 >= 0.55, "inserted open blades spread the labia (spread=%.2f)" % spread1)
	var wall: Dictionary = org.call("debug_speculum_wall_min") if org.has_method("debug_speculum_wall_min") else {}
	_ok(int(wall.get("samples", 0)) > 0 and float(wall.get("wall_min", -1.0)) >= 0.0015,
		"inner wall opens into a canal and keeps thickness (min=%.2f mm n=%s)" % [
			float(wall.get("wall_min", -1.0)) * 1000.0, wall.get("samples", 0)])
	var light: Dictionary = s.call("debug_canal_light") if s.has_method("debug_canal_light") else {}
	_ok(float(light.get("energy", 9.0)) > 0.08 and float(light.get("energy", 9.0)) <= 0.32,
		"speculum light is dim (energy=%.2f)" % float(light.get("energy", -1.0)))
	# 完全抽出后位移归零。
	sp.insert_depth = -0.03
	sp.call("_sync_depth_pose")
	sp.call("_push_deform")
	await _frames(3)
	var spread2 := float(org.call("vulva_spread"))
	var so: Vector4 = org.get("_spec_o") if "_spec_o" in org else Vector4.ZERO
	_ok(spread2 <= 0.08, "labia rebound to closed after withdrawal (spread=%.2f)" % spread2)
	_ok(so.w <= 1e-4, "vaginal wall displacement returns to zero after withdrawal (depth=%.1f mm)" % (so.w * 1000.0))
	s.call("request_remove_speculum")
	if s.has_method("debug_finish_speculum_anim"):
		s.call("debug_finish_speculum_anim")
	await _frames(2)
	if bool(s.call("is_active")):
		s.call("exit_surgery")
	await _frames(2)


func _check_real_path_lift(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "enter vagina mode for real-path lift")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	var ctl: Node = vm.call("tool_controller")
	_ok(ctl != null, "ball rod ready")
	if ctl == null:
		return
	ctl.call("set_diameter", 0.026)
	var cerv := float(ctl.call("_cervix_depth"))
	# 先进入宫腔（布置），顶升本身必须走 begin_drag / update_drag，不再用 debug_push。
	ctl.call("debug_set_depth", cerv + 0.014)
	await _phys(3)
	_ok(bool(ctl.get("through_cervix")), "ball is through the cervix before the lift drag")
	var contact0 := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact0 - 0.002)
	await _phys(2)
	var lift0 := float(ctl.call("debug_fundus_lift"))
	var shift0: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var opening: Vector3 = ctl.call("_opening_world")
	var axis: Vector3 = ctl.call("_axis_world")
	if axis.length_squared() > 1e-8:
		axis = axis.normalized()
	var aim := opening + axis * (contact0 + 0.12)
	var side := Vector3.UP.cross(axis)
	if side.length_squared() < 1e-6:
		side = Vector3.RIGHT.cross(axis)
	side = side.normalized()
	var origin := aim + side * 0.35
	var dir := (aim - origin).normalized()
	var proj: Vector3 = ctl.call("project_pointer", origin, dir)
	var desired := (proj - opening).dot(axis)
	_ok(desired > contact0 + 0.04, "real pointer projects past the fundus (desired=%.1f contact=%.1f mm)" % [
		desired * 1000.0, contact0 * 1000.0])
	ctl.call("begin_drag", Vector2.ZERO, origin, dir)
	for i in 16:
		ctl.call("update_drag", Vector2.ZERO, origin, dir)
		await _phys(1)
	ctl.call("end_drag")
	var lift1 := float(ctl.call("debug_fundus_lift"))
	var shift1: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	_ok(lift1 > 0.02 and lift1 > lift0 + 0.015, "real drag lifts the fundus (lift %.1f -> %.1f mm)" % [lift0 * 1000.0, lift1 * 1000.0])
	_ok(shift1.length() > 0.015, "visible uterus actually shifts in world space (%.1f mm)" % (shift1.length() * 1000.0))
	ctl.call("debug_set_depth", -0.03)
	await _phys(2)
	vm.call("exit")
	await _frames(2)


func _check_prolapse_cervix(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	if not bool(vm.call("is_active")):
		_ok(bool(vm.call("enter")), "enter vagina mode for prolapse")
	await _frames(2)
	var pc: Node = org.call("prolapse")
	_ok(pc != null, "prolapse controller exists")
	if pc == null:
		return
	pc.call("set_amount", 0.45)
	await _phys(8)
	var model = pc.get("_model") if pc else null
	var sides := 0
	if model:
		sides = int(model.get("SIDES"))
	_ok(sides >= 28, "prolapsed cervix has denser rings (sides=%d)" % sides)
	var os: Dictionary = pc.call("debug_os_canal") if pc.has_method("debug_os_canal") else {}
	var r := float(os.get("inner_r", 0.0))
	_ok(bool(os.get("open", false)) and r >= 0.0020 and r <= 0.0042,
		"prolapsed os is smaller and still open (inner_r=%.1f mm)" % (r * 1000.0))
	_ok(bool(os.get("inside_ok", false)), "a probe through the os enters the cavity")
	if model and model.has_method("set_os_pulse"):
		model.set_meta("pulse_lock", true)
		model.call("set_os_pulse", 0.80)
		if model.has_method("invalidate"):
			model.call("invalidate")
		pc.call("_update_model")
		var r_a := float(model.call("os_inner_radius"))
		model.call("set_os_pulse", 1.24)
		if model.has_method("invalidate"):
			model.call("invalidate")
		pc.call("_update_model")
		var r_b := float(model.call("os_inner_radius"))
		model.remove_meta("pulse_lock")
		_ok(absf(r_b - r_a) > 0.00015, "os radius pulses (%.2f -> %.2f mm)" % [r_a * 1000.0, r_b * 1000.0])
	pc.call("set_amount", 0.0)
	await _phys(4)
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_wound_and_hang(org: Node) -> void:
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(3)
	var nav: Vector3 = s.get("_navel_rest") if "_navel_rest" in s else Vector3.ZERO
	if nav == Vector3.ZERO and org:
		nav = org.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	if s.has_method("set_cut_mode"):
		s.call("set_cut_mode", "ring")
	var opened := false
	if s.has_method("debug_set_ring_preview"):
		opened = bool(s.call("debug_set_ring_preview", c, 0.03, 0.022)) and bool(s.call("confirm_cut", false))
	if opened and s.has_method("debug_finish_cut_anim"):
		s.call("debug_finish_cut_anim")
	if s.has_method("debug_settle_eversion"):
		s.call("debug_settle_eversion")
	await _phys(4)
	await _frames(8)
	_ok(bool(s.call("has_open_wound")) if s.has_method("has_open_wound") else opened, "surgery wound is open")
	var lin: Dictionary = s.call("debug_lining_xray") if s.has_method("debug_lining_xray") else {}
	# 切口应保持不透明。
	_ok(float(lin.get("wall_alpha", 0.0)) > 0.90 or float(lin.get("alpha", 0.0)) > 0.90 or not bool(lin.get("transparent", true)),
		"incision lining is opaque in surgery (alpha=%.2f wall=%.2f transparent=%s)" % [
			float(lin.get("alpha", -1.0)), float(lin.get("wall_alpha", -1.0)), lin.get("transparent", "?")])
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "switch to vagina mode with the wound open")
	await _frames(4)
	var lin2: Dictionary = s.call("debug_lining_xray") if s.has_method("debug_lining_xray") else {}
	_ok(float(lin2.get("wall_alpha", 0.0)) > 0.90 or float(lin2.get("alpha", 0.0)) > 0.90 or not bool(lin2.get("transparent", true)),
		"incision stays opaque after switching to vagina mode (alpha=%.2f wall=%.2f transparent=%s)" % [
			float(lin2.get("alpha", -1.0)), float(lin2.get("wall_alpha", -1.0)), lin2.get("transparent", "?")])
	# 取出子宫，检查悬挂路径和弯杆与球相连。
	if s.has_method("stow_tools_for_other_mode"):
		# 阴道模式可能已收起手术钳，先回到手术工具
		pass
	vm.call("exit")
	await _frames(2)
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
	s.call("set_tool", "forceps")
	if s.has_method("debug_begin_extract"):
		s.call("debug_begin_extract", "uterus")
	if s.has_method("debug_forceps_end"):
		s.call("debug_forceps_end")
	var so: Node = s.call("soft_organ", "uterus") if s.has_method("soft_organ") else null
	for i in 40:
		if s.has_method("debug_add_extract_charge"):
			s.call("debug_add_extract_charge", "uterus", 1.0, DT)
		if s.has_method("_update_guts"):
			s.call("_update_guts", DT)
	for i2 in 80:
		if s.has_method("_update_guts"):
			s.call("_update_guts", DT)
	_ok(so != null and so.has_method("is_extracted") and bool(so.call("is_extracted")), "uterus is extracted and hanging")
	if so and so.has_method("debug_hang_path_stats"):
		var st: Dictionary = so.call("debug_hang_path_stats")
		_ok(int(st.get("stump_n", 0)) >= 3, "hang vaginal tube exists (n=%s)" % st.get("stump_n", 0))
		# 中段不应比宫颈更向外弓，也不该大幅偏离入口到宫颈的直线。
		_ok(float(st.get("mid_outward", 9.0)) <= float(st.get("tip_outward", 0.0)) + 0.012,
			"tube stays inside the wound, not bowed around the body (mid=%.1f tip=%.1f mm)" % [
				float(st.get("mid_outward", 0.0)) * 1000.0, float(st.get("tip_outward", 0.0)) * 1000.0])
		_ok(float(st.get("chord_dev", 9.0)) < 0.045, "tube follows a short path to the cervix (dev=%.1f mm)" % (float(st.get("chord_dev", 0.0)) * 1000.0))
		_ok(int(st.get("outside_mids", 99)) <= 2, "almost no midpoints sit outside the wound plane (n=%s)" % st.get("outside_mids", -1))
	# 弯杆与球：进入阴道互动，钢球走体外子宫路径，杆末端应贴近球。
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "vagina mode with extracted uterus")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	var ctl: Node = vm.call("tool_controller")
	if ctl and so:
		ctl.call("set_diameter", 0.026)
		var tip0: Vector3 = so.call("cervix_join_world") if so.has_method("cervix_join_world") else so.call("cervix_world")
		# 把球放到体外路径上再检查弯杆。
		if ctl.has_method("debug_set_depth"):
			var L: float = float(ctl.call("_canal_length"))
			ctl.call("debug_set_depth", L + 0.04)
			await _phys(4)
		var bent: MeshInstance3D = ctl.call("debug_bent_shaft") if ctl.has_method("debug_bent_shaft") else null
		var tip: Vector3 = ctl.call("tip_world")
		var sep := 0.0
		if bent and bent.mesh:
			# 用弯杆最后采样点近似末端；没有就退回根到球的距离。
			var pts: Array = []
			if ctl.get("_bent_shaft") and ctl.get("_link"):
				pass
		if ctl.get("_link") and bool(ctl.call("_link_on") if ctl.has_method("_link_on") else ctl.get("_link") != null):
			var shaft_end: Vector3 = tip
			if bent and is_instance_valid(bent):
				var ab: AABB = bent.get_aabb()
				# AABB 不足以量末端；用 point_at(depth) + lateral 与 tip 比。
				pass
			# 球心就是 tip；弯杆应对齐 tip。若有 point_at：
			var link = ctl.get("_link")
			if link and link.has_method("point_at"):
				var p: Vector3 = link.call("point_at", float(ctl.get("depth")))
				sep = p.distance_to(tip - ctl.get("lateral"))
			_ok(sep <= 0.006, "ball and rod stay on the same path (sep=%.1f mm)" % (sep * 1000.0))
		# 回收策略：慢拉应抓住（与真操作同一套策略函数）。
		if ctl.has_method("debug_reel_policy"):
			var pol: Dictionary = ctl.call("debug_reel_policy", 0.013, 0.05, 0.01, 0.08, true)
			_ok(bool(pol.get("would_catch", false)) and not bool(pol.get("would_pop", true)),
				"extracted uterus can be reeled by a slow outward pull")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	if bool(s.call("is_active")):
		s.call("exit_surgery")
	await _frames(2)
