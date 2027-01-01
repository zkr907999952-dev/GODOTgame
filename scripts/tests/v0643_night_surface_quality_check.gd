extends SceneTree

const OPTIONS := {
	"city_ao_enabled": "OptCityAO",
	"volumetric_light_enabled": "OptVolumetricLight",
	"night_atmosphere_enabled": "OptNightAtmosphere",
	"city_bloom_enabled": "OptCityBloom",
	"terrain_detail_enabled": "OptTerrainDetail",
	"surface_pbr_enabled": "OptSurfacePBR",
}

# Headless rendering has no shader global readback. Observe actual writes.
class TestSky extends "res://scripts/dynamic_sky_system.gd":
	var writes := {}
	func _set_city_global(key: StringName, value: float) -> void:
		writes[key] = value
		super._set_city_global(key, value)

class SettingsHUD extends "res://scripts/hud.gd":
	func _ready() -> void:
		add_child(numeric_input)
		add_child(pair_menu)
		pair_menu.setup(self)
		add_child(_build_settings_panel())

class Water extends Node:
	func apply_environment(_state):
		pass

var fails := 0


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func _initialize():
	run.call_deferred()


func check_maps():
	for shader in [preload("res://shaders/coast_ground.gdshader"), preload("res://shaders/city_surface.gdshader")]:
		check(not shader.get_shader_uniform_list().is_empty(), shader.resource_path)
	for kind in ["grass", "sand", "asphalt", "concrete", "facade", "metal"]:
		for channel in ["normal", "roughness"]:
			var path := "res://assets/maps/pbr/%s_%s.png" % [kind, channel]
			var tex := load(path) as Texture2D
			check(tex and tex.get_size() == Vector2(256,256), path)
			if tex and kind == "grass" and channel == "roughness":
				var img := tex.get_image()
				var total := 0.
				for y in 256:
					for x in 256:
						total += img.get_pixel(x,y).r
				check(total/65536. >= .85, "matte grass")


func check_surfaces(system, fx, enabled: bool):
	var unique := {}
	for row in system.surfaces:
		var actual = row[0].get_surface_override_material(row[1])
		check(actual == row[3 if enabled else 2], "city override")
		if enabled:
			unique[actual] = true
	if enabled:
		check(unique.size() == system.materials.size() and unique.size() <= 12 and unique.size() >= 8, "shared materials %d" % unique.size())
	var trees := 0
	var ground := 0
	for row in fx.surfaces:
		var actual = row[0].get_surface_override_material(row[1])
		check(actual == row[3 if enabled else 2], "ground override")
		if enabled:
			check(actual.shader == preload("res://shaders/coast_ground.gdshader"), "ground shader")
		if "Grass_Trees_" in row[0].name:
			trees += 1
		elif "MAT_Miami_Ground" in row[0].name:
			ground += 1
	check(trees > 0 and ground > 0, "both ground groups")


func exercise(city, settings):
	# Isolate the legacy AO/PBR override owners from GB-212 material switches.
	for effect in ["night_asphalt", "paving", "tower_glass"]:
		settings.set_core_value(false, "graphics_" + effect + "_enabled")
	var model := preload("res://assets/maps/city.glb").instantiate()
	model.name = "Model"
	city.add_child(model)
	var water := Water.new()
	city.add_child(water)
	var rig := preload("res://scripts/lighting_rig.gd").new()
	city.add_child(rig)
	var sky := TestSky.new()
	city.add_child(sky)
	sky.setup(rig, water)
	var lights := preload("res://scripts/city_light_system.gd").new()
	city.add_child(lights)
	lights.setup(model, city, settings, sky)
	var system := preload("res://scripts/city_surface_system.gd").new()
	city.add_child(system)
	system.setup(model, settings)
	var tower := false
	for row in system.surfaces:
		if "Skyscraper" in row[0].name and row[3].get_shader_parameter("tower_atlas"):
			tower = true
	check(tower, "tower glass atlas")
	var asphalt := false
	for row in sky.fx.surfaces:
		if "MAT_Miami_Ground" in row[0].name and row[3].get_shader_parameter("city_atlas"):
			asphalt = true
	check(asphalt, "asphalt atlas")
	check(lights._pools.get_shader_parameter("warmth") == 1., "warm street lamps")
	settings.set_core_value(false,"graphics_lamp_warmth_enabled")
	check(lights._heads.get_shader_parameter("warmth") == 0., "warmth switch")
	settings.clock.seek(0)
	rig.set_map("city")
	var batch: MultiMesh = lights._shafts.multimesh
	for tier in 3:
		settings.set_city_light_quality(tier)
		check(lights._shafts.multimesh == batch and batch.visible_instance_count == [60,110,160][tier], "shaft tier")
	check(city.find_children("*","SpotLight3D",true,false).is_empty(), "no spots")
	for light in city.find_children("*","Light3D",true,false):
		check(not (light.light_cull_mask & (1 << 19)), "light mask " + light.name)
	var hud := SettingsHUD.new()
	city.add_child(hud)
	# This fixture builds only the settings panel. Other tabs have no containers.
	var unused := VBoxContainer.new()
	hud.add_child(unused)
	for definition in settings.CORE_SETTINGS.values():
		hud._core_groups.get_or_add(definition[0], unused)
	hud._build_core_controls(settings)
	for key in ["night_asphalt", "street_reflection", "lamp_warmth", "window_variation", "violet_haze",
			"day_sun", "tower_glass", "leaf_color", "paving", "street_trees", "furniture"]:
		var id: String = "graphics_" + key
		check(hud._core_controls[id].get_meta("numeric_setting").key == id, "numeric entry " + key)
		check(hud._core_controls[id + "_enabled"] is CheckButton, "toggle " + key)
	for on in [true,false,true]:
		for key in OPTIONS:
			var button := hud.find_child(OPTIONS[key],true,false) as CheckButton
			check(button != null, OPTIONS[key])
			if button:
				button.button_pressed = on
				check(settings.get(key) == on, "HUD " + key)
		sky._apply_light(0.)
		for key in ["city_ao_strength","city_terrain_detail","city_surface_pbr","city_night_glow"]:
			check(sky.writes.get(key,-1.) == float(on) * (settings.night_brightness if key == "city_night_glow" else 1.), key)
		check(rig.city_env.glow_enabled == on, "bloom")
		check((rig.city_env.fog_height_density > 0.) == on, "height haze")
		check(not rig.room_env.glow_enabled and not rig.room_env.ssao_enabled, "room isolation")
		check(lights._shafts.visible == on and lights._shafts.multimesh == batch, "shaft switch")
		check(not sky.fx.damp, "dry weather")
		check_surfaces(system, sky.fx, on)
		settings.save_cfg()
		for key in OPTIONS:
			settings.set(key, not on)
		settings.load_cfg()
		for key in OPTIONS:
			check(settings.get(key) == on, "saved " + key)
	settings.set_city_ao_enabled(false)
	settings.set_surface_pbr_enabled(false)
	check(not system.active and sky.fx.enhanced, "terrain alone")
	settings.set_terrain_detail_enabled(false)
	var camera := Camera3D.new()
	city.add_child(camera)
	sky.state.weather.wetness = .7
	sky.fx.update(camera, 0., sky.state, false)
	check(sky.fx.enhanced and not system.active, "rain with all quality options off")
	sky.state.weather.wetness = 0.
	sky.fx.update(camera, 0., sky.state, false)
	check_surfaces(system, sky.fx, false)
	settings.set_surface_pbr_enabled(true)
	check(system.active and sky.fx.enhanced, "PBR alone")
	settings.set_city_ao_enabled(true)
	settings.set_surface_pbr_enabled(false)
	check(system.active and sky.fx.enhanced, "AO alone")


func run():
	check(FileAccess.get_sha256("res://shaders/organ.gdshader") == "47e410a9fc8eae00de3506df6f98c0f3a25536b6a47151f3d687e5c7f7a337e6", "organ checksum")
	check_maps()
	var settings := preload("res://scripts/game_settings.gd").new()
	for key in OPTIONS:
		check(settings.get(key), "default " + key)
	var path := ProjectSettings.globalize_path(settings.PATH)
	var backup := path + ".v0643"
	var existed := FileAccess.file_exists(path)
	if existed and (FileAccess.file_exists(backup) or DirAccess.rename_absolute(path,backup) != OK):
		push_error("Cannot back up settings")
		quit(1)
		return
	var city := Node3D.new()
	root.add_child(city)
	settings.name = "GameSettings"
	city.add_child(settings)
	exercise(city, settings)
	city.free()
	check(DirAccess.remove_absolute(path) == OK, "remove test config")
	if existed:
		check(DirAccess.rename_absolute(backup,path) == OK, "restore config")
	print("v0643_night_surface_quality_check: fails=", fails)
	quit(int(fails > 0))
