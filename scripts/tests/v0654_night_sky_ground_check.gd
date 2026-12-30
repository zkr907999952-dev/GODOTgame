extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const DEFAULTS := {
	"night_exposure": 1.65, "night_ambient": 1.45, "moon_light": .38, "camera_fill": .65,
	"star_pulse": 1., "star_gain": 1.35, "moon_size": 2.5, "moon_gain": 1.25,
	"sun_halo": 1., "lamp_gain": 1.4, "window_gain": 1.2
}
var fails := 0

class Water extends Node:
	func apply_environment(_state):
		pass

func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)

func _initialize():
	run.call_deferred()

func run():
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".gb191"
	var restore := FileAccess.file_exists(path)
	if restore and (FileAccess.file_exists(backup) or DirAccess.rename_absolute(path,backup) != OK):
		push_error("Cannot back up settings")
		quit(1)
		return
	var cfg := ConfigFile.new()
	var settings := Settings.new()
	settings.name = "GameSettings"
	for key in DEFAULTS:
		check(settings.core_value("graphics_"+key) == DEFAULTS[key], key)
	for old in [.75,1.]:
		cfg.set_value("graphics","night_brightness",old)
		check(cfg.save(path) == OK,"legacy fixture")
		settings.load_cfg()
		check(settings.night_brightness == (1.35 if old == 1. else old),"migration")
	var city := Node3D.new()
	root.add_child(city)
	city.add_child(settings)
	var rig := preload("res://scripts/lighting_rig.gd").new()
	var sky := preload("res://scripts/dynamic_sky_system.gd").new()
	var water := Water.new()
	city.add_child(rig)
	city.add_child(water)
	city.add_child(sky)
	sky.setup(rig,water)
	rig.set_map("city")
	settings.clock.seek(1320)
	sky._apply_light(0.)
	check(sky.sun.light_energy >= .379 and sky.camera_fill.light_energy > .6,"night floor")
	check(not (sky.camera_fill.light_cull_mask & (1 << 19)), "organ mask")
	check(is_equal_approx(rig.city_env.tonemap_exposure,1.65),"night exposure")
	settings.clock.seek(720)
	sky._apply_light(0.)
	check(is_equal_approx(rig.city_env.tonemap_exposure,1.05) and sky.camera_fill.light_energy == 0.,"day")
	settings.set_night_brightness(1.)
	for key in DEFAULTS:
		settings.set_core_value(.85,"graphics_"+key)
	settings.load_cfg()
	check(settings.night_brightness == 1., "one-time migration")
	for key in DEFAULTS:
		check(is_equal_approx(settings.core_value("graphics_"+key),.85),"persist "+key)
	for kind in ["wet","frost"]:
		for channel in ["normal","roughness"]:
			var tile := load("res://assets/maps/pbr/%s_%s.png" % [kind,channel]) as Texture2D
			check(tile and tile.get_size() == Vector2(256,256),kind+channel)
	for shader in [preload("res://shaders/dynamic_sky.gdshader"),preload("res://shaders/sun_god_rays.gdshader"),preload("res://shaders/underwater_seabed.gdshader")]:
		check(not shader.get_shader_uniform_list().is_empty(),shader.resource_path)
	city.free()
	check(DirAccess.remove_absolute(path) == OK,"cleanup")
	if restore:
		check(DirAccess.rename_absolute(backup,path) == OK,"restore")
	print("v0654_night_sky_ground_check: fails=", fails)
	quit(int(fails > 0))
