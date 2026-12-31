extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const DEFAULTS := {
	"night_exposure": 1.10, "night_ambient": 1.20, "moon_light": .06, "camera_fill": .15,
	"star_pulse": 1., "star_gain": 1.35, "moon_size": 2.5, "moon_gain": 1.25,
	"sun_halo": 1., "lamp_gain": 1., "window_gain": 1.2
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

func check_occlusion(city: Node3D, sky):
	var cam := Camera3D.new()
	city.add_child(cam)
	cam.look_at(sky.sun_dir)
	sky.low = false
	sky._update_optics(cam, .2)
	check(sky.screen.visible and sky.strength > .5, "unobstructed flare")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	wall.add_child(shape)
	var blocker := MeshInstance3D.new()
	blocker.mesh = BoxMesh.new()
	var matte := StandardMaterial3D.new()
	matte.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	matte.albedo_color = Color(.65, .65, .65)
	blocker.material_override = matte
	wall.add_child(blocker)
	wall.position = sky.sun_dir * 5.
	city.add_child(wall)
	await physics_frame
	await physics_frame
	for direct in [1., 0.]:
		sky.strength = 1.
		sky.state.weather.direct = direct
		sky._update_optics(cam, .001)
		check(not sky.screen.visible and sky.strength == 0. and sky.optics.get_shader_parameter("strength") == 0., "occluded flare including fade")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var center := frame.get_size() / 2
		var reference := frame.get_pixelv(center + Vector2i(18, 0)).get_luminance()
		var darkest := 1.
		for y in range(-8, 9):
			for x in range(-8, 9):
				darkest = minf(darkest, frame.get_pixelv(center + Vector2i(x,y)).get_luminance())
		check(reference > .1 and darkest > reference * .85, "no black square on sun blocker")
	wall.free()
	cam.free()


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
		var spec: Array = Settings.CORE_SETTINGS["graphics_"+key]
		check(is_equal_approx(snappedf(spec[2]-spec[3],spec[5]),spec[2]-spec[3]), "step " + key)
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
	settings.clock.set_process(false)
	sky.set_process(false)
	settings.clock.day = 1
	settings.clock.weather.select(0, true)
	settings.clock.seek(1320)
	sky._apply_light(0.)
	check(is_equal_approx(sky.sun.light_energy, sky.state.energy + DEFAULTS.moon_light), "full moon key")
	check(is_equal_approx(sky.camera_fill.light_energy, DEFAULTS.camera_fill), "camera fill")
	check(not (sky.camera_fill.light_cull_mask & (1 << 19)), "organ mask")
	var env: Environment = rig.city_env
	check(is_equal_approx(env.tonemap_exposure, DEFAULTS.night_exposure),"night exposure")
	check(env.ambient_light_source == Environment.AMBIENT_SOURCE_SKY and is_equal_approx(env.ambient_light_sky_contribution,.96), "sky dominates night ambient")
	check(is_equal_approx(env.ambient_light_energy, DEFAULTS.night_ambient), "night ambient energy")
	var base: Vector3 = sky.puff.get_shader_parameter("cloud_base")
	check(base.z > base.y and base.y > base.x and base.z > .05, "blue night clouds")
	check(sky.state.moon_dir.y > .5 and sky.state.phase > .95, "first night moon")
	settings.clock.day = 16
	settings.clock.seek(0)
	sky._apply_light(0.)
	check(sky.state.phase < .01 and sky.state.moon_dir.y < 0. and sky._visible_moon().y > .25, "new moon above horizon")
	check(sky.sun.global_basis.z.dot(sky._visible_moon()) > .999 , "new moon direction")
	check(is_equal_approx(sky.sun.light_energy, DEFAULTS.moon_light), "new moon key")
	settings.clock.seek(720)
	sky._apply_light(0.)
	check(is_equal_approx(env.ambient_light_sky_contribution,1.) and is_equal_approx(env.ambient_light_energy,.34), "day ambient")
	check(is_equal_approx(env.tonemap_exposure,1.05) and sky.camera_fill.light_energy == 0., "day defaults")
	settings.clock.seek(0)
	for key in DEFAULTS:
		if key != "moon_size":
			var toggle: String = "graphics_" + key + "_enabled"
			check(settings.core_value(toggle), "default " + toggle)
			settings.set_core_value(false, toggle)
	sky._apply_light(0.)
	for key in ["star_pulse", "star_gain", "moon_gain", "sun_halo"]:
		check(sky.sky.get_shader_parameter(key) == 0., "off " + key)
	check(sky.camera_fill.light_energy == 0. and sky.sun.light_energy < .001 and is_equal_approx(rig.city_env.tonemap_exposure,1.05), "lighting off")
	settings.clock.seek(720)
	sky._apply_light(0.)
	check(is_equal_approx(rig.city_env.tonemap_exposure,1.05) and sky.camera_fill.light_energy == 0.,"day")
	await check_occlusion(city, sky)
	settings.set_night_brightness(1.)
	for key in DEFAULTS:
		settings.set_core_value(.85,"graphics_"+key)
	settings.load_cfg()
	check(settings.night_brightness == 1., "one-time migration")
	for key in DEFAULTS:
		check(is_equal_approx(settings.core_value("graphics_"+key),.85),"persist "+key)
		if key != "moon_size":
			check(not settings.core_value("graphics_"+key+"_enabled"),"persist toggle "+key)
	for kind in ["grass","sand","asphalt","concrete","facade","metal","wet","frost"]:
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
