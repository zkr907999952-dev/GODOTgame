extends SceneTree
## GB-92：模拟壁距、真实探头与无线显示器共用显示层光学状态。
const FX := preload("res://scripts/fx/probe_fisheye.gd")
var fails := 0


func _initialize() -> void:
	Engine.max_fps = 60
	call_deferred("_run")


func _ok(condition: bool, message: String) -> void:
	if not condition:
		fails += 1
		push_error("v0566: FAIL " + message)


func _state(m: ShaderMaterial) -> Vector2:
	return Vector2(m.get_shader_parameter("exposure_gain"), m.get_shader_parameter("near_blur"))


func _same(a: ShaderMaterial, b: ShaderMaterial) -> bool:
	return _state(a) == _state(b) and a.get_shader_parameter("optics_on") == b.get_shader_parameter("optics_on")


func _simulate(m: ShaderMaterial) -> void:
	_ok(FX.optics_enabled() and m.get_shader_parameter("optics_on"), "default enabled")
	_ok(_state(m) == Vector2.RIGHT, "initial neutral gain / focus")
	var prev := _state(m)
	for phase in 4:
		for i in 180:
			var distance := 0.004
			if phase == 0:
				distance = lerpf(0.030, 0.004, minf(i / 40.0, 1.0))
			elif phase == 1:
				distance = 0.004 if i % 2 else 0.040
			elif phase == 3:
				distance = 0.040
			FX.update_optics(distance, 0.5 if phase == 1 and i % 5 == 0 else 1.0 / 60.0)
			var now := _state(m)
			var diff := now - prev
			_ok(absf(diff.x) <= 0.02241 and absf(diff.y) <= 0.219, "bounded step")
			_ok(now.x >= 0.71999 and now.x <= 1.0 and now.y >= 0.0 and now.y <= 1.0, "range")
			if phase == 0 or phase == 2:
				_ok(diff.x <= 0.0 and diff.y >= 0.0, "smooth approach")
			elif phase == 3:
				_ok(diff.x >= 0.0 and diff.y <= 0.0, "smooth recovery")
			prev = now
		if phase == 0 or phase == 2:
			_ok(prev.is_equal_approx(Vector2(0.72, 1.0)), "near convergence")
	_ok(prev == Vector2.RIGHT, "open convergence")
	for i in 180:
		FX.update_optics(0.060, 1.0 / 60.0, 1.0)
	_ok(_state(m).is_equal_approx(Vector2(0.72, 1.0)), "side contact with open view")
	FX.reset_optics()
	for i in 12:
		FX.update_optics(0.003, 1.0 / 60.0)
	var at_60 := _state(m)
	FX.reset_optics()
	for i in 24:
		FX.update_optics(0.003, 1.0 / 120.0)
	_ok(_state(m).is_equal_approx(at_60), "equal elapsed time at 60 and 120 Hz")
	var before := FX._screens.size()
	var late := FX.new_screen_material()
	_ok(_same(m, late), "late screen inherits adaptation")
	FX.set_optics_enabled(false)
	FX.update_optics(0.003, 0.2)
	_ok(not FX.optics_enabled() and not m.get_shader_parameter("optics_on") and _state(m) == Vector2.RIGHT and _same(m, late), "disabled bypass")
	late = null
	FX.set_optics_enabled(true)
	_ok(FX._screens.size() == before, "discard freed screen")


func _route(em, site: String, m: ShaderMaterial) -> void:
	if not em.enter(site):
		_ok(false, "enter " + site)
		return
	var start: float = em.path.entry_s
	var stop: float = em.path.exit_s if em.path.has_exit() else em.path.length()
	for fraction in [0.05, 0.15, 0.30, 0.50, 0.70]:
		var depth := lerpf(start, stop, fraction)
		em.set_depth_now(depth)
		for i in 60:
			await process_frame
		var state := _state(m)
		var radius: float = em.path.lumen_radius_at(em.camera_s())
		print("optics ", site, " ", fraction, " mm=", radius * 1000, " forward=", state)
		_ok(is_equal_approx(em.depth, depth) and radius > 0.0, site + " inside lumen")
		_ok(state.x >= 0.97 and state.y <= 0.02, site + " neutral forward")
	em.begin_free_rotate()
	em.rotate_by_pixels(Vector2(1000, 0))
	var prev := _state(m)
	for phase in 2:
		if phase == 1:
			em.reset_view_dir()
			em.end_rotate()
		for i in 90:
			await process_frame
			var now := _state(m)
			var diff := now - prev
			_ok(absf(diff.x) <= 0.02241 and absf(diff.y) <= 0.219, site + " bounded live step")
			if phase == 1:
				_ok(diff.x >= 0.0 and diff.y <= 0.0, site + " smooth recovery")
			prev = now
		print("optics ", site, " wall=" if phase == 0 else " recovery=", prev)
		if phase == 0:
			_ok(prev.x < 0.9 and prev.y > 0.2, site + " near wall")
		else:
			_ok(prev.x >= 0.97 and prev.y <= 0.02, site + " recovered")
	em.force_off()


func _run() -> void:
	var m := FX.canvas_material()
	var screen := FX.new_screen_material()
	_ok(m.shader == FX.CANVAS_SHADER and screen.shader == FX.SCREEN_SHADER, "both shaders attached")
	for mat in [m, screen]:
		_ok(mat.get_rid().is_valid() and mat.shader.get_rid().is_valid(), "valid material and shader")
		var names := []
		for param in mat.shader.get_shader_uniform_list():
			names.append(param.name)
		_ok(&"optics_on" in names and &"exposure_gain" in names and &"near_blur" in names, "compiled optics uniforms")
		_ok(mat.shader.code.contains("probe_sample.gdshaderinc"), "shared sampling")
	screen = null
	var inc := FileAccess.get_file_as_string("res://shaders/probe_sample.gdshaderinc")
	var branch := inc.split("if (near_blur > 0.0)")
	_ok(branch.size() == 2 and branch[0].count("texture(") == 1 and branch[1].count("texture(") <= 4, "one base tap + up to four conditional taps")
	_ok(FX.map_uv(Vector2(0.5, 0.5), FX.STRENGTH, 4.0 / 3.0) == Vector3(0.5, 0.5, 1.0), "center")
	_ok(is_equal_approx(FX.map_uv(Vector2(1, 0.5), FX.STRENGTH, 4.0 / 3.0).x, 1.0), "edge")
	_simulate(m)
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 40:
		await process_frame
	var em = main.get_node("Player").get_endoscope()
	var ui = main.get_node("HUD").endoscope_ui
	_ok(em.enter("anus"), "enter anus")
	em.set_depth_now(em.path.entry_s + 0.008)
	em.advance(0.02)
	em.begin_free_rotate()
	em.rotate_by_pixels(Vector2(1000, 0))
	var prev := Vector2.RIGHT
	var darkest := 1.0
	var monitors: Array[ShaderMaterial] = []
	for i in 45:
		if i in [3, 15]:
			var mon = main.vehicle_system.spawn_at_aim("endo_monitor")
			monitors.append(mon.get_node("Screen").material_override)
		if i == 22:
			ui.set_fullscreen(true)
		await process_frame
		var now := _state(m)
		darkest = minf(darkest, now.x)
		_ok(absf(now.x - prev.x) <= 0.02241, "live gain step")
		prev = now
		_ok(ui.view.material == m and ui.fullscreen == (i >= 22), "HUD / fullscreen")
		for sm in monitors:
			_ok(_same(m, sm), "live monitor sync")
	_ok(darkest < 0.999, "real lumen drives adaptation")
	em.end_rotate()
	ui.set_fullscreen(false)
	em.force_off()
	_ok(_state(m) == Vector2.RIGHT and _same(m, monitors[0]), "shutdown reset")
	for site in ["anus", "mouth", "vagina"]:
		await _route(em, site, m)
	print("v0566_endoscope_optics_check: fails=", fails)
	quit(1 if fails else 0)
