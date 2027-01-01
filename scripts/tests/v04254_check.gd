extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const EFFECTS := ["night_asphalt", "street_reflection", "lamp_warmth", "window_variation", "violet_haze",
	"day_sun", "tower_glass", "paving", "leaf_color", "street_trees", "furniture"]
var fails := 0

class Water extends Node:
	func apply_environment(_state):
		pass


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func frame() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func run():
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".gb212b"
	var restore := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (restore and DirAccess.rename_absolute(path, backup) != OK):
		push_error("Cannot isolate settings")
		quit(1)
		return
	var city := Node3D.new()
	root.add_child(city)
	var settings := Settings.new()
	settings.name = "GameSettings"
	var rig := preload("res://scripts/lighting_rig.gd").new()
	var sky := preload("res://scripts/dynamic_sky_system.gd").new()
	var water := Water.new()
	var camera := Camera3D.new()
	for node in [settings, rig, water, sky, camera]:
		city.add_child(node)
	sky.setup(rig, water)
	rig.set_map("city")
	settings.clock.set_process(false)
	sky.set_process(false)
	settings.clock.weather.select(0, true)
	settings.clock.seek(720)
	sky.sky_eye = Vector4(0., 2., 0., 0.)
	RenderingServer.global_shader_parameter_set("coast_eye", sky.sky_eye)
	var props := preload("res://scripts/city_streets.gd").new()
	city.add_child(props)
	settings.apply_quality_preset(0)
	props.setup(settings)
	for tier in 4:
		settings.apply_quality_preset(tier)
		sky._apply_light(0.)
		check(sky.street_finish.x == 0., "dry noon")
		check((sky.street_style.x > 0.) == (tier > 0), "glass")
		for effect in EFFECTS:
			var mid: bool = effect in ["lamp_warmth", "window_variation", "day_sun", "tower_glass", "leaf_color"]
			check((settings.night_value(effect) > 0.) == (tier >= 2 or (tier == 1 and mid)), effect)
		if tier < 2:
			check(props.get_child_count() == 0, "no low tier allocation")
		else:
			var count := 0
			for group in props.get_children():
				for batch in group.get_children():
					check(batch.visibility_range_end == (85. if tier == 2 else 115.), "distance")
					count += batch.multimesh.instance_count
					check(batch.multimesh.mesh.get_aabb().size.y > 2., "merged geometry")
			check(count == 316, "sidewalk sites")
		var cfg := ConfigFile.new()
		cfg.load(path)
		for effect in EFFECTS:
			for suffix in ["", "_enabled"]:
				var key: String = "graphics_" + effect + suffix
				if cfg.has_section_key("core", key):
					cfg.erase_section_key("core", key)
		cfg.save(path)
		settings.load_cfg()
		check(settings.quality_preset == tier, "migrate tier %d" % tier)
	var bright := float(sky.sun.light_energy)
	settings.set_core_value(false,"graphics_day_sun_enabled")
	sky._apply_light(0.)
	check(bright > sky.sun.light_energy, "sun gain")
	settings.clock.seek(0)
	sky._apply_light(0.)
	check(sky.street_finish.x > .7 and sky.street_finish.y > .7 and sky.street_finish.z > .7, "night film")
	check(sky.fx.surface_rain.x == 0. and not sky.fx.damp, "no synthetic precipitation")
	settings.set_core_value(false, "weather_puddles")
	sky._apply_light(0.)
	check(sky.street_finish.y == 0. and sky.street_finish.x > 0., "puddle switch")
	settings.set_core_value(false, "graphics_wet_ground")
	sky._apply_light(0.)
	check(sky.street_finish.x == 0. and sky.street_finish.z == 0., "wet switch")
	settings.apply_quality_preset(2)
	settings.set_core_value(false, "graphics_night_asphalt_enabled")
	sky.state.weather.wetness = .74
	sky._apply_light(0.)
	check(sky.street_finish.x == 0. and is_equal_approx(sky.fx.surface_rain.x,.74), "rain independent of film")
	check(sky.street_finish.z > .7, "rain streaks")
	sky.state.weather.wetness = 0.
	settings.apply_quality_preset(2)
	sky._apply_light(0.)
	var index := 0
	for shader_name in ["city_lamps", "city_surface", "city_windows", "coast_ground", "foliage_wind", "traffic_patch"]:
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/" + shader_name + ".gdshader")
		check(not mat.shader.get_shader_uniform_list().is_empty(), shader_name)
		var quad := QuadMesh.new()
		quad.material = mat
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_custom_data = true
		mesh.mesh = quad
		mesh.instance_count = 1
		mesh.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3((index%3)-1, .5-floori(index/3.), -4.)))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mesh
		city.add_child(node)
		index += 1
	check(not sky.sky.shader.get_shader_uniform_list().is_empty(), "sky")
	if DisplayServer.get_name() != "headless":
		await process_frame
		await frame()
		var shot := await frame()
		check(shot != null and not shot.is_empty(), "OpenGL readback")
	for effect in EFFECTS:
		var key: String = "graphics_" + effect
		var value := 65. if effect in ["street_trees", "furniture"] else .65
		settings.set_core_value(value, key)
		check(is_equal_approx(settings.night_value(effect), value), "slider " + effect)
		settings.set_core_value(false,key + "_enabled")
		check(settings.night_value(effect) == 0., "disable " + effect)
	for group in props.get_children():
		check(not group.visible, "hide props")
	sky._street_materials(.8,0.)
	check(sky.street_finish == Vector4.ZERO, "effects off")
	city.free()
	check(DirAccess.remove_absolute(path) == OK, "cleanup")
	if restore:
		check(DirAccess.rename_absolute(backup,path) == OK, "restore")
	print("v04254_check: fails=", fails)
	quit(int(fails > 0))
