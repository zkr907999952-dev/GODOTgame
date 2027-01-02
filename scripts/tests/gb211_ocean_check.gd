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
	v.y = mean + param("runup_height") * sin(.93 * param("clock") + .85 * depth) * (1. - smoothstep(param("runup_height"),param("shore_depth"),absf(depth)))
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


func underwater_check(cam: Camera3D) -> void:
	var sky := SkyState.new()
	var weather := Weather.new()
	sky.weather = weather.current
	sky.evaluate(1,43200.)
	ocean.apply_environment(sky)
	var base := Environment.new()
	cam.environment = base
	var level := ocean.get_water_level_at(500,100)
	cam.position = Vector3(500,level-.5,100)
	ocean._process(.016)
	check(ocean.fade > 0. and ocean.fade < 1. and cam.environment != base, "entry fade")
	ocean._process(.25)
	var near_density := cam.environment.fog_density
	var near_blue := cam.environment.fog_light_color.b
	var near_tint: Vector3 = ocean.overlay.material.get_shader_parameter("transmission")
	cam.position.y -= 4.
	ocean._process(0.)
	var dense := cam.environment.fog_density
	var tint: Vector3 = ocean.overlay.material.get_shader_parameter("transmission")
	check(dense > near_density and cam.environment.fog_light_color.b < near_blue and tint.x < near_tint.x,
		"deeper water is darker, red attenuates")
	check(is_equal_approx(param("underwater_density"), dense), "underside fog matches environment")
	settings.set_core_value(30., "graphics_underwater_visibility")
	ocean._process(0.)
	check(is_equal_approx(cam.environment.fog_density, 2.*dense), "half visibility")
	settings.set_core_value(.5, "graphics_underwater_fog_density")
	ocean._process(0.)
	check(is_equal_approx(cam.environment.fog_density, dense), "half density")
	var light := ocean.light_pass
	var strength: float = ocean.beam_mat.get_shader_parameter("shaft_strength")
	settings.set_core_value(.5, "graphics_underwater_shaft_strength")
	ocean._process(0.)
	check(strength > 0. and is_equal_approx(ocean.beam_mat.get_shader_parameter("shaft_strength"), .5*strength),
		"shaft intensity")
	var noon := cam.environment.fog_light_color.b
	sky.evaluate(1,0.)
	ocean.apply_environment(sky)
	ocean._process(0.)
	check(cam.environment.fog_light_color.b < noon and not ocean.shafts.visible and not ocean.beams.visible, "night attenuation")
	weather.select(4,true)
	sky.evaluate(1,43200.)
	ocean.apply_environment(sky)
	ocean._process(0.)
	check(cam.environment.fog_density > dense, "storm attenuation")
	weather.select(0,true)
	sky.evaluate(1,43200.)
	ocean.apply_environment(sky)
	settings.set_core_value(false, "graphics_underwater_shafts")
	ocean._process(0.)
	check(ocean.beam_mat.get_shader_parameter("shaft_strength") == 0. and light.get_shader_parameter("caustics_strength") > 0.,
		"caustics independent of shafts")
	settings.set_core_value(false, "graphics_underwater_caustics")
	settings.set_core_value(false, "graphics_underwater_refraction")
	ocean._process(0.)
	check(not ocean.shafts.visible and not param("refract_below") and param("refraction_strength") > 0.
		and ocean.sand.get_shader_parameter("caustics_strength") == 0., "underwater toggles")
	cam.position.y += 10.
	ocean._process(.05)
	check(ocean.fade > 0. and ocean.fade < 1., "exit fade")
	ocean._process(.25)
	check(cam.environment == base and not ocean.overlay.visible and param("underwater_density") == 0.
		and ocean.sand.get_shader_parameter("caustics_strength") > 0., "restore air and bed")


func roundtrip(hud: HUD) -> void:
	settings.set_numeric_input_mode(true)
	var values := {
		"graphics_ocean_detail": 3., "graphics_ocean_swell": 1.25, "graphics_ocean_speed": 1.4,
		"graphics_ocean_shallow": .9, "graphics_ocean_deep": 8.2, "graphics_ocean_foam_amount": .65,
		"graphics_ocean_caustics_strength": .75, "graphics_ocean_refraction_strength": .55,
		"graphics_underwater_visibility": 48., "graphics_underwater_fog_density": 1.25,
		"graphics_underwater_shaft_strength": .65,
	}
	for key in values:
		var slider: HSlider = hud._core_controls[key]
		check(slider.get_meta("numeric_setting").key == key and slider.get_node("NumericInputTap").visible,
			"numeric input " + key)
		hud.numeric_input._apply_range(values[key], slider)
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode, "numeric mode saved")
	for key in values:
		check(is_equal_approx(saved.core_value(key),values[key]), "saved " + key)
	for suffix in ["shafts","caustics","refraction"]:
		var key: String = "graphics_underwater_" + suffix
		check(hud._core_controls.has(key) and not saved.core_value(key), "saved " + key)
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
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.make_current()
	for mat in [ocean.water, ocean.sand, ocean.overlay.material, ocean.light_pass]:
		check(mat.shader != null and not mat.shader.get_shader_uniform_list().is_empty(), "shader uniforms")
	check((ocean.shafts.layers | ocean.surface.layers) & (1 << 19) == 0, "exclude organ layer")
	var count := 0
	for tier in 4:
		settings.apply_quality_preset(tier)
		ocean.clock = 9.75
		check(param("wave_count") == tier + 2 and param("detail") == tier + 1, "wave and foam detail")
		check(ocean.surface_points.size() > count, "increasing density")
		count = ocean.surface_points.size()
		if tier == 0:
			# 0.4.250 shared the seabed grid, (608 + 65) x (428 + 65).
			check(ocean.surface.mesh.surface_get_array_len(0) <= 673 * 493, "0.4.250 vertex budget")
		cam.position = Vector3(500,Ocean.SEA-2.,100)
		ocean._process(.2)
		check(param("refract_below") == (tier > 0)
			and (ocean.beam_mat.get_shader_parameter("shaft_strength") > 0.) == (tier >= 2)
			and (ocean.light_pass.get_shader_parameter("caustics_strength") > 0.) == (tier >= 2)
			and (ocean.sand.get_shader_parameter("caustics_strength") > 0.) == (tier == 1),
			"underwater tier " + str(tier))
		if tier < 2:
			settings.set_core_value(true, "graphics_underwater_shafts")
			ocean._process(0.)
			check(ocean.beams.visible == (tier == 1) and not ocean.shafts.visible, "manual shaft override")
		cam.position.y = 2.
		ocean._process(.2)
		check((param("refraction_strength") > 0.) == (tier > 0)
			and (ocean.sand.get_shader_parameter("caustics_strength") > 0.) == (tier > 0), "low gates")
		parity()
	underwater_check(cam)
	weather_check()
	roundtrip(hud)
	main.free()
	if existed:
		original.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(Settings.PATH)
	print(get_script().resource_path.get_file().get_basename(), ": fails=", fails)
	quit(int(fails > 0))
