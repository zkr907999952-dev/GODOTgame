extends "res://scripts/tests/v0409b_check.gd"
## 0.4.20：侧向跟随与夹紧、宫底顶推、慢拉回收策略、扩张器灯光/壁厚/手动深度、
## 自由视角平移、宫颈管连通、脱垂宫口开口、子宫/膀胱配色。
##   godot --headless --path . -s res://scripts/tests/v0434_check.gd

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
		print("v0434_check: fails=", fails)
		quit(1)
		return
	var org: Node = player.call("get_organs")
	_check_colors(org)
	_check_cervix_canal(org)
	await _check_lateral_and_fundus(org)
	await _check_speculum_and_pan(org)
	await _check_prolapse_os(org)
	print("v0434_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_colors(org: Node) -> void:
	var uter_c := Color.BLACK
	var blad_c := Color.BLACK
	for mi in org.call("viscera_meshes", "uterus"):
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat:
			uter_c = mat.get_shader_parameter("base_color")
			break
	for mi2 in org.call("viscera_meshes", "bladder"):
		var mat2 := (mi2 as MeshInstance3D).material_override as ShaderMaterial
		if mat2:
			blad_c = mat2.get_shader_parameter("base_color")
			break
	# 不再是包装里的深红 (0.80, 0.09, 0.07)，应接近脱垂黏膜粉 (0.80, 0.48, 0.46)。
	_ok(uter_c.g > 0.38 and uter_c.b > 0.35 and uter_c.r > 0.70 and uter_c.g / maxf(uter_c.r, 0.01) > 0.50,
		"static uterus is pink like the prolapsed mucosa (rgb %.2f %.2f %.2f)" % [uter_c.r, uter_c.g, uter_c.b])
	# 不再是黄绿 (0.75, 0.80, 0.33)
	_ok(blad_c.b > blad_c.g * 0.85 and blad_c.r > 0.80 and blad_c.g > 0.70 and blad_c.b > 0.70,
		"bladder is pale fleshy pink, not yellow-green (rgb %.2f %.2f %.2f)" % [blad_c.r, blad_c.g, blad_c.b])
	var vesc := 0.0
	for mi3 in org.call("viscera_meshes", "bladder"):
		var mat3 := (mi3 as MeshInstance3D).material_override as ShaderMaterial
		if mat3:
			vesc = float(mat3.get_shader_parameter("vessel_amp"))
			break
	_ok(vesc > 0.1, "bladder material has subtle vessels (vessel_amp=%.2f)" % vesc)


func _check_cervix_canal(org: Node) -> void:
	var d: Dictionary = org.call("debug_cervix_canal_open") if org.has_method("debug_cervix_canal_open") else {}
	_ok(bool(d.get("ok", false)), "cervical canal stays open from cavity to vagina (min_r=%.1f mm, os=%.1f mm, blocked=%s)" % [
		float(d.get("min_r", 0.0)) * 1000.0, float(d.get("r_os", 0.0)) * 1000.0, d.get("blocked", -1)])


func _check_lateral_and_fundus(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "enter vagina mode")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	var ctl: Node = vm.call("tool_controller")
	_ok(ctl != null, "ball rod ready")
	if ctl == null:
		return
	ctl.call("set_diameter", 0.020)
	# 先插入到阴道中段，再侧向拖。
	var L: float = float(ctl.call("_canal_length"))
	ctl.call("debug_set_depth", L * 0.55)
	await _phys(3)
	var axis: Vector3 = ctl.call("_axis_world")
	var up := Vector3.UP
	if absf(up.dot(axis.normalized())) > 0.9:
		up = Vector3.RIGHT
	var side := up.cross(axis.normalized()).normalized()
	# 超过余量的平移必须被夹住，杆不能跑到器官外面。
	ctl.call("debug_step_lateral", side * 0.06, 0.016)
	await _phys(1)
	var lat: Vector3 = ctl.get("lateral")
	_ok(lat.length() <= 0.012 + 0.0008, "lateral drag is clamped to canal slack (%.1f mm)" % (lat.length() * 1000.0))
	var follow: Vector3 = org.call("canal_follow_offset") if org.has_method("canal_follow_offset") else Vector3.ZERO
	_ok(follow.length() > 0.003, "vagina / uterus follow the rod sideways (follow %.1f mm)" % (follow.length() * 1000.0))
	var enc: Dictionary = org.call("debug_insert_enclosure", ctl.call("tip_world"), ctl.call("radius")) if org.has_method("debug_insert_enclosure") else {}
	_ok(bool(enc.get("ok", false)) or float(enc.get("wall_min", -1.0)) >= -0.0005,
		"ball stays enclosed after a clamped lateral drag (ok=%s wall=%.2f mm)" % [enc.get("ok", false), float(enc.get("wall_min", -1.0)) * 1000.0])
	# 3 mm 搅动仍应包住（与 v0424 一致）。
	ctl.call("debug_step_lateral", side * 0.003, 0.016)
	await _phys(1)
	var enc3: Dictionary = org.call("debug_insert_enclosure", ctl.call("tip_world"), ctl.call("radius")) if org.has_method("debug_insert_enclosure") else {}
	_ok(bool(enc3.get("ok", false)) or float(enc3.get("wall_min", -1.0)) >= -0.0004,
		"3 mm stir still encloses the ball (wall=%.2f mm)" % (float(enc3.get("wall_min", -1.0)) * 1000.0))
	# 宫底顶推：先放到宫腔内再往里顶，深度停在触壁+顶起，不会穿出。
	var cerv := float(ctl.call("_cervix_depth")) if ctl.has_method("_cervix_depth") else float(ctl.call("_gate_depth"))
	ctl.call("debug_set_depth", cerv + 0.012)
	await _phys(3)
	var contact0 := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_push_depth", contact0 + 0.08, 0.05)
	for i in 8:
		ctl.call("debug_push_depth", contact0 + 0.08, DT)
		await _phys(1)
	var depth := float(ctl.get("depth"))
	var lift := float(ctl.call("debug_fundus_lift"))
	_ok(lift > 0.01, "deep push lifts the fundus (lift=%.1f mm)" % (lift * 1000.0))
	_ok(depth <= contact0 + lift + 0.003, "ball stays at the pushed fundus, does not clip through (depth=%.1f contact=%.1f lift=%.1f mm)" % [
		depth * 1000.0, contact0 * 1000.0, lift * 1000.0])
	# 慢拉回收策略：大球 + 慢速外拉应该抓住，而不是弹出。
	var pol: Dictionary = ctl.call("debug_reel_policy", 0.013, 0.05, 0.01, 0.08, true)
	_ok(bool(pol.get("would_catch", false)) and not bool(pol.get("would_pop", true)),
		"slow outward pull of a catchable ball reels the uterus (policy %s)" % str(pol))
	var pol_small: Dictionary = ctl.call("debug_reel_policy", 0.009, 0.05, 0.01, 0.08, true)
	_ok(not bool(pol_small.get("would_catch", true)), "a small ball still does not catch")
	ctl.call("debug_step_lateral", Vector3.ZERO, 0.2)
	ctl.call("debug_set_depth", -0.03)
	await _phys(2)
	vm.call("exit")
	await _frames(2)


func _check_speculum_and_pan(org: Node) -> void:
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(3)
	s.call("set_tool", "speculum")
	await _frames(2)
	_ok(s.has_method("is_speculum_present") and bool(s.call("is_speculum_present")), "speculum starts present")
	var d0 := float(s.call("speculum_insert_depth")) if s.has_method("speculum_insert_depth") else 1.0
	_ok(d0 < 0.0, "speculum starts outside the body (depth=%.1f mm)" % (d0 * 1000.0))
	_ok(s.has_method("is_speculum_depth_control") and bool(s.call("is_speculum_depth_control")), "depth control is on at start")
	# 手动把深度推到中段，再放置锁定。
	if s.get("speculum"):
		s.get("speculum").insert_depth = 0.025
		s.get("speculum").call("_sync_depth_pose")
		s.get("speculum").call("_push_deform")
	await _phys(2)
	s.call("place_speculum")
	_ok(not bool(s.call("is_speculum_depth_control")), "place locks the insertion depth")
	_ok(absf(float(s.call("speculum_insert_depth")) - 0.025) < 0.004, "placed depth stays (%.1f mm)" % (float(s.call("speculum_insert_depth")) * 1000.0))
	s.call("toggle_speculum_depth_control")
	_ok(bool(s.call("is_speculum_depth_control")), "insert/remove button turns depth control back on")
	# 旧测试路径：debug_finish 仍然一次插到位。
	s.call("debug_finish_speculum_anim")
	await _frames(3)
	_ok(bool(s.call("is_speculum_inserted")), "debug_finish still seats the speculum fully")
	s.call("set_speculum_angle", 24.0)
	await _frames(4)
	var light: Dictionary = s.call("debug_canal_light") if s.has_method("debug_canal_light") else {}
	_ok(float(light.get("energy", 9.0)) > 0.15 and float(light.get("energy", 9.0)) <= 0.80,
		"speculum light is dim enough to see the canal (energy=%.2f)" % float(light.get("energy", -1.0)))
	_ok(float(light.get("range", 0.0)) <= 0.22, "speculum light range is short (%.2f m)" % float(light.get("range", -1.0)))
	var wall: Dictionary = org.call("debug_speculum_wall_min") if org.has_method("debug_speculum_wall_min") else {}
	_ok(int(wall.get("samples", 0)) > 0 and float(wall.get("wall_min", -1.0)) >= 0.0015, "dilated vagina keeps wall thickness (min=%.2f mm, samples=%s)" % [
		float(wall.get("wall_min", -1.0)) * 1000.0, wall.get("samples", 0)])
	# 自由视角平移
	var vm: Node = player.call("get_vagina_mode")
	if vm and vm.has_method("enter"):
		# 手术仍开着，阴道模式应能进
		if not bool(vm.call("is_active")):
			player.call("set_play_mode", 0)
			vm.call("enter")
			await _frames(2)
		if vm.has_method("set_camera_preset"):
			vm.call("set_camera_preset", "free")
		await _frames(2)
	var pan0: Vector3 = Vector3.ZERO
	var st: Dictionary = player.call("debug_tp_state")
	pan0 = st.get("pan", Vector3.ZERO)
	if player.has_method("touch_pan"):
		player.call("touch_pan", Vector2(80, 0))
	await _frames(2)
	var st1: Dictionary = player.call("debug_tp_state")
	var pan1: Vector3 = st1.get("pan", Vector3.ZERO)
	_ok((pan1 - pan0).length() > 0.01, "vagina free view can pan like observation mode (pan move %.1f mm)" % ((pan1 - pan0).length() * 1000.0))
	s.call("request_remove_speculum")
	if s.has_method("debug_finish_speculum_anim"):
		s.call("debug_finish_speculum_anim")
	await _frames(2)
	if vm and vm.has_method("is_active") and bool(vm.call("is_active")):
		vm.call("exit")
	if bool(s.call("is_active")):
		s.call("exit_surgery")
	await _frames(2)


func _check_prolapse_os(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	if not bool(vm.call("is_active")):
		_ok(bool(vm.call("enter")), "re-enter vagina mode for prolapse os")
	await _frames(2)
	var pc: Node = org.call("prolapse")
	_ok(pc != null, "prolapse controller exists")
	if pc == null:
		return
	pc.call("set_amount", 0.45)
	await _phys(8)
	var os: Dictionary = pc.call("debug_os_canal") if pc.has_method("debug_os_canal") else {}
	_ok(bool(os.get("open", false)) and float(os.get("inner_r", 0.0)) >= 0.0020,
		"prolapsed os is a real opening (inner_r=%.1f mm)" % (float(os.get("inner_r", 0.0)) * 1000.0))
	_ok(bool(os.get("inside_ok", false)), "a probe through the os enters the uterine cavity")
	if os.has("os") and os.has("axis"):
		var o: Vector3 = os["os"]
		var ax: Vector3 = os["axis"]
		if ax.length_squared() > 1e-8:
			ax = ax.normalized()
			var hit: Dictionary = pc.call("point_in_prolapse_cavity", o + ax * 0.010)
			_ok(bool(hit.get("inside", false)), "point just inside the os is in the cavity")
	pc.call("set_amount", 0.0)
	await _phys(4)
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
