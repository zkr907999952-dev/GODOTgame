extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const EFFECTS := ["sky_depth", "cirrus", "cloud_bank", "cumulus"]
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
	var backup := path + ".gb212"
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
	for tier in 4:
		settings.apply_quality_preset(tier)
		sky._apply_light(0.)
		check(sky.sky.get_shader_parameter("cloud_steps") == [3.,4.,6.,6.][tier], "samples %d" % tier)
		check(settings.core_value("graphics_far_clouds") == (tier > 0), "far clouds")
		check((sky.sky.get_shader_parameter("cirrus") > 0.) == (tier >= 2), "cirrus tier")
		check((sky.sky.get_shader_parameter("cloud_bank") > 0.) == (tier > 0), "bank tier")
		check(sky.clouds_enabled == (tier >= 2), "near clouds")
		check((sky.puff.get_shader_parameter("cumulus") > 0.) == (tier > 0), "cumulus tier")
		if tier == 1:
			var cfg := ConfigFile.new()
			cfg.load(path)
			for key in ["graphics_cloud_steps", "graphics_cloud_bank_enabled", "graphics_cumulus_enabled", "graphics_cirrus_enabled"]:
				if cfg.has_section_key("core", key):
					cfg.erase_section_key("core", key)
			cfg.save(path)
			settings.load_cfg()
			check(settings.quality_preset == tier and settings.core_value("graphics_cloud_steps") == 4., "legacy medium")
	for shader in [sky.sky.shader, sky.puff.shader]:
		check(not shader.get_shader_uniform_list().is_empty(), shader.resource_path)
	settings.set_core_value(5., "graphics_cloud_steps")
	sky._apply_light(0.)
	check(sky.sky.get_shader_parameter("cloud_steps") == 5., "manual samples")
	settings.apply_quality_preset(3)
	sky._apply_light(0.)
	var render := DisplayServer.get_name() != "headless"
	var enhanced: Image
	if render:
		camera.rotation.x = .38
		await process_frame
		settings.apply_render_scale()
		await frame()
		enhanced = await frame()
	for effect in EFFECTS:
		var key: String = "graphics_" + effect
		settings.set_core_value(.85, key)
		sky._apply_light(0.)
		check(is_equal_approx(sky.sky.get_shader_parameter(effect), .85), key)
		settings.set_core_value(false, key + "_enabled")
		sky._apply_light(0.)
		check(sky.sky.get_shader_parameter(effect) == 0., "off " + effect)
	check(sky.puff.get_shader_parameter("cumulus") == 0., "near cloud switch")
	if render:
		var plain := await frame()
		var changed := 0
		for y in range(0, plain.get_height(), 8):
			for x in range(0, plain.get_width(), 8):
				if plain.get_pixel(x,y).g - enhanced.get_pixel(x,y).g > .035:
					changed += 1
		check(changed > plain.get_width()*plain.get_height()/1280., "visible blue gradient")
	settings.load_cfg()
	for effect in EFFECTS:
		var key: String = "graphics_" + effect
		check(is_equal_approx(settings.core_value(key), .85) and not settings.core_value(key + "_enabled"), "saved " + key)
	city.free()
	check(DirAccess.remove_absolute(path) == OK, "cleanup")
	if restore:
		check(DirAccess.rename_absolute(backup, path) == OK, "restore settings")
	print("v04253_check: fails=", fails)
	quit(int(fails > 0))
