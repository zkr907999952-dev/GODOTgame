extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
const SkyState := preload("res://scripts/environment_state.gd")
const Weather := preload("res://scripts/weather_controller.gd")
const HUD := preload("res://scripts/hud.gd")
var fails := 0
var ocean: Ocean
var settings: Settings


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func param(key: String) -> Variant:
	return ocean.water.get_shader_parameter(key)


# Independent forward evaluation from the actual mesh and material uniforms.
func displaced(v: Vector3) -> Vector3:
	var mean: float = param("sea_level") + param("tide_offset")
	var depth := mean - v.y
	var p := Vector2(v.x, v.z)
	var gain: float = param("amplitude") * smoothstep(0., param("shore_depth"), depth)
	gain *= 1. - smoothstep(1050.,1340.,p.distance_to(Vector2(-269,29)))
	v.y = mean + .245 * sin(.93 * param("clock") + .85 * depth) * (1. - smoothstep(.25,2.,absf(depth)))
	for i in int(param("wave_count")):
		var wave: Vector4 = param("wave%d" % i)
		var k := Vector2(wave.x, wave.y)
		var phase: float = k.dot(p) + wave.z * param("wave_time")
		var d: Vector2 = k.normalized() * param("chop_ratio") * gain * wave.w * cos(phase)
		v += Vector3(d.x, gain * wave.w * sin(phase), d.y)
	return v


func parity() -> void:
	var mesh := ocean.surface.mesh
	var data := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var max_error := 0.
	var samples := 0
	for i in range(0, indices.size(), 3 * 4093):
		var a := displaced(vertices[indices[i]])
		var b := displaced(vertices[indices[i+1]])
		var c := displaced(vertices[indices[i+2]])
		var p := a * .2 + b * .3 + c * .5
		if Vector2(p.x,p.z).distance_to(Ocean.BOUNDS.get_center()) > 1400.:
			continue
		for q in [a, p]:
			max_error = maxf(max_error, absf(ocean.get_water_height_at(q) - q.y))
			samples += 1
	print("tier=", ocean.detail, " vertices=", vertices.size(), " samples=", samples, " max_error=", max_error)
	check(samples > 50 and max_error < .0005, "displaced vertex and triangle height")
	var start := Vector3(500, 3, 100)
	var hit := ocean.raycast_water_surface(start, start - Vector3.UP * 20.)
	check(hit.hit and absf(hit.position.y - ocean.get_water_level_at(500,100)) < .001
		and hit.normal.y > .7 and hit.normal.is_normalized(), "ray height and normal")


func weather_check() -> void:
	var state := SkyState.new()
	var weather := Weather.new()
	state.weather = weather.current
	state.evaluate(1, 43200.)
	ocean.apply_environment(state)
	var mesh := ocean.surface.mesh
	var old_phase: float = param("wave_time")
	var base_foam: float = param("foam_amount")
	var base_amp: float = param("amplitude")
	var y := ocean.get_water_level_at(500,100) - ocean.tide_offset
	weather.select(4, true)
	ocean.apply_environment(state)
	check(param("amplitude") == base_amp and param("wave_time") == old_phase, "no weather snap")
	ocean.clock += .1
	var mid: float = param("amplitude")
	var foam: float = param("foam_amount")
	check(mid > base_amp and mid < base_amp * 1.2 and foam > base_foam
		and param("wave_time") - old_phase < .12, "smooth storm onset")
	for i in 60:
		ocean.clock += .1
	check(param("amplitude") > mid and param("foam_amount") > foam and ocean.wave_speed > 1.
		and param("chop_ratio") > Ocean.CHOP, "storm gain, speed, steepness and foam")
	check(absf(y - ocean.get_water_level_at(500,100) + ocean.tide_offset) > .005, "time varying beyond tide")
	check(ocean.surface.mesh == mesh, "no per-frame mesh replacement")
	settings.set_core_value(2., "graphics_ocean_swell")
	parity()
	settings.set_core_value(1., "graphics_ocean_swell")
	settings.set_core_value(false, "graphics_ocean_weather")
	ocean.clock += 1.
	check(is_equal_approx(param("amplitude"),base_amp) and is_equal_approx(param("foam_amount"),base_foam)
		and ocean.wave_speed == 1., "weather off")
	for key in ["graphics_ocean_refraction", "graphics_ocean_caustics", "graphics_ocean_foam", "graphics_water_glint"]:
		settings.set_core_value(false, key)
	ocean.apply_environment(state)
	check(param("refraction_strength") == 0. and param("foam_amount") == 0.
		and ocean.sand.get_shader_parameter("caustics_strength") == 0.
		and param("solar") == Vector3.ZERO and ocean.horizon_mat.get_shader_parameter("solar") == Vector3.ZERO, "features off")


func roundtrip(hud: HUD) -> void:
	settings.set_numeric_input_mode(true)
	var values := {"detail": 3., "swell": 1.25, "speed": 1.4, "shallow": .9, "deep": 8.2,
		"foam_amount": .65, "caustics_strength": .75, "refraction_strength": .55}
	for suffix in values:
		var key: String = "graphics_ocean_" + suffix
		var slider: HSlider = hud._core_controls[key]
		check(slider.get_meta("numeric_setting").key == key and slider.get_node("NumericInputTap").visible,
			"numeric input " + key)
		hud.numeric_input._apply_range(values[suffix], slider)
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode, "numeric mode saved")
	for suffix in values:
		check(is_equal_approx(saved.core_value("graphics_ocean_" + suffix),values[suffix]), "saved " + suffix)
	for key in ["graphics_ocean_weather", "graphics_ocean_refraction", "graphics_ocean_caustics", "graphics_ocean_foam", "graphics_water_glint"]:
		check(not saved.core_value(key), "saved " + key)
		settings.set_core_value(true, key)
	check(is_equal_approx(param("clear_depth"), .9) and is_equal_approx(param("opaque_depth"), 8.2)
		and is_equal_approx(param("refraction_strength"), .55) and is_equal_approx(param("foam_amount"), .65)
		and is_equal_approx(ocean.sand.get_shader_parameter("caustics_strength"), .75)
		and param("solar") != Vector3.ZERO, "restored effects and amounts")
	saved.clock.free()
	saved.free()


func run() -> void:
	var original := ConfigFile.new()
	var existed := original.load(Settings.PATH) == OK
	if existed:
		DirAccess.remove_absolute(Settings.PATH)
	var main := Node.new()
	root.add_child(main)
	var model := Node3D.new()
	model.name = "Model"
	main.add_child(model)
	ocean = Ocean.new()
	main.add_child(ocean)
	ocean.set_process(false)
	settings = Settings.new()
	settings.name = "GameSettings"
	main.add_child(settings)
	ocean.bind_core_settings(settings)
	var hud := HUD.new()
	main.add_child(hud)
	hud.setup(null)
	for mat in [ocean.water, ocean.sand]:
		check(mat.shader != null and not mat.shader.get_shader_uniform_list().is_empty(), "shader uniforms")
	var count := 0
	for tier in 4:
		settings.apply_quality_preset(tier)
		ocean.clock = 9.75
		check(param("wave_count") == tier + 2 and param("detail") == tier + 1, "wave and foam detail")
		check(ocean.surface_points.size() > count, "increasing density")
		count = ocean.surface_points.size()
		check((param("refraction_strength") > 0.) == (tier > 0)
			and (ocean.sand.get_shader_parameter("caustics_strength") > 0.) == (tier > 0), "low gates")
		parity()
	weather_check()
	roundtrip(hud)
	main.free()
	if existed:
		original.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(Settings.PATH)
	print("gb211_ocean_check: fails=", fails)
	quit(int(fails > 0))
