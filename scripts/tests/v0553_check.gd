extends "res://scripts/tests/v0544_surgery_preview_belly_check.gd"
## t251u 膨腹惯性、前壁泄压、直肠压力及切口预览。

func _motion(fps: int) -> void:
	var jig = org.belly_jiggle_state()
	var dt := 1.0 / fps
	for orbit in [false, true]:
		jig.reset()
		var prev := Vector3.ZERO
		var peak := Vector3.ZERO
		var speed := 0.0
		for i in fps * 4:
			var t := i * dt
			var fr := Transform3D.IDENTITY
			if orbit:
				jig.push_view_spin(2.0 if t < 1 else (-2.0 if t < 2 else 0.0), 1.2 if t < 2 else 0.0)
			else:
				var u := minf(t, 2.0)
				fr.origin = Vector3(0.014 * sin(TAU * u), 0.018 * sin(2 * TAU * u), minf(u, 1.0) + maxf(0, u - 1) * 4)
				fr.basis = Basis(Vector3.UP, clampf((u - 1.4) * 18.0, 0, PI))
			var d: Vector3 = jig.step(fr, 1.0, dt)
			peak = peak.max(d.abs())
			speed = maxf(speed, prev.distance_to(d) / dt)
			prev = d
		print("probe553 fps=", fps, " orbit=", orbit, " peak=", peak, " speed=", speed)
		_ok(peak.x > 0.015 and peak.y > 0.009 and speed <= 0.321 and prev.length() < 0.0003, "centimeter swing and smooth stop")


func _pressure() -> void:
	var gp = org.gut_physics()
	gp.reset()
	gp.cavity_fluid_ml = 1200.0
	var bl = org.belly_leak
	org.register_belly_hole(Vector3(0, 0, -0.2), Vector3.FORWARD, true)
	bl.surgery_open = true
	bl.surgery_n_ab = Vector3.FORWARD
	bl.step(0.1, gp)
	org._sync_belly_leak_fx()
	_ok(bl.leak_weight == 0 and bl.visible_count() == 0 and org.belly_leak_emitter(0).is_empty(), "back closed")
	org.register_belly_hole(Vector3.ZERO, Vector3.BACK, true)
	bl.step(0.1, gp)
	org._sync_belly_leak_fx()
	_ok(bl.leak_weight == 1 and bl.visible_count() == 1, "front only")
	bl.step(1000.0, gp)
	_ok(gp.total_contents().total == 500.0 and bl.step(1.0, gp) == 0.0, "500 ml floor")
	gp.reset()
	var ids: Array = gp.segments.ids_of_route_seg("rectum")
	_ok(not ids.is_empty(), "rectum route")
	if ids.is_empty():
		return
	var id := int(ids.back())
	gp.segments.set_value(id, "pressure", 95.0)
	org._sync_belly_leak_fx()
	var jet: MeshInstance3D = org._rectal_jet
	_ok(jet != null and jet.visible, "high pressure jet")
	if jet == null:
		return
	var mat := jet.material_override as ShaderMaterial
	_ok(mat.get_shader_parameter("intensity") > 0, "jet intensity")
	_ok(jet.global_position.distance_to(org.anus_world()) < 0.001, "jet position")
	_ok(mat.get_shader_parameter("dir_w").dot(org.anus_axis_world()) < -0.999, "jet points outward")
	gp.segments.set_value(id, "pressure", 70.0)
	org._sync_belly_leak_fx()
	_ok(not jet.visible, "pressure release")
	gp.segments.set_value(id, "pressure", 100.0)
	org._sync_belly_leak_fx()
	org.reset_interaction()
	_ok(not jet.visible and mat.get_shader_parameter("intensity") == 0, "jet reset")
	gp.reset()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	vs = main.vehicle_system
	org = player.get_organs()
	_motion(25)
	_motion(30)
	_pressure()
	if not await _enter_bed():
		quit(1)
		return
	s = player.get_surgery()
	s.enter_surgery()
	s.set_tool("scalpel")
	await _phys(6)
	fwd = s._ab_frame().basis.z.normalized()
	_set_belly(5000.0)
	var path := _preview()
	var gaps := _gaps(path, true)
	_ok(path.size() >= 2 and not gaps.any(func(g): return is_nan(g)) and _min_of(gaps) > -0.008 and _max_of(gaps) < 0.012, "inflated preview geometry")
	org._skin_widths.clear()
	for m in [s._dash_mat, s._handles_mat, s._trail_mat]:
		m.set_shader_parameter("skin_grid", Vector2.ZERO)
		s._register_deform_mat(m, true)
	org._build_skin_widths()
	org.belly_jiggle_impulse(Vector3(0.4, 0.2, 0.0))
	await _frames(4)
	await create_timer(0.0).timeout
	_ok(org.belly_jig.length() > 0.005, "live jiggle")
	for m in [s._dash_mat, s._handles_mat, s._trail_mat]:
		for key in ["skin_grid", "skin_hx0", "skin_hx1", "skin_hx2", "skin_hx3", "skin_hx4", "belly_a", "belly_b", "belly_g", "belly_jig"]:
			_ok(m.get_shader_parameter(key) == org._skin_mats[0].get_shader_parameter(key), "skin matches " + key)
	_set_belly(0.0)
	print("v0553_check: fails=", fails)
	quit(1 if fails else 0)
