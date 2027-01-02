extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
const Ship := preload("res://scripts/vehicles/ship_controller.gd")
const Catalog := preload("res://scripts/vehicles/ship_catalog.gd")
var fails := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		print("FAIL ", label)


func run():
	var backup := ConfigFile.new()
	var saved := backup.load(Settings.PATH) == OK
	var old := ConfigFile.new()
	old.set_value("core", "graphics_ocean_foam_amount", .65)
	old.save(Settings.PATH)
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 18:
		await physics_frame
	game.switch_map("city")
	await physics_frame
	var cfg = game.settings
	var o: Ocean = game.get_node("City/OceanWaterSystem")
	o.set_process(false)
	var mesh := o.surface.mesh
	var time = cfg.clock
	time.speed = 0.
	time.day = 1
	time.seconds = 0.
	o.clock = 0.
	check(o.game_clock == time and is_equal_approx(o.live_sea_level,-4.6), "HUD clock low")
	check(is_equal_approx(o.foam_amount,.65) and cfg.core_value("graphics_ocean_tide_range") == .55
		and cfg.core_value("graphics_ocean_contact_foam"), "migration")
	var point := Vector3(1100., Ocean.SEA + .2, 1100.)
	var swimmer := CharacterBody3D.new()
	root.add_child(swimmer)
	swimmer.position = point
	var swim := preload("res://scripts/swim_motor.gd").new()
	check(not swim.probe(swimmer,game) and not o.is_point_underwater(point), "low dry")
	time.seconds = Ocean.TIDE_HOURS * 1800.
	o.clock = 13.
	check(is_equal_approx(o.tide_offset,.55) and o.swash_high_water >= o.live_sea_level, "high")
	o.clock += 123.
	check(is_equal_approx(o.tide_offset,.55), "paused tide")
	time.day = 2
	time.seconds = 0.
	o.clock += 1.
	check(is_equal_approx(o.tide_offset,.275*(1.-cos(TAU*24./12.42))), "continuous across days")
	time.day = 1
	time.seconds = Ocean.TIDE_HOURS * 1800.
	cfg.set_numeric_input_mode(true)
	var edits := {"tide_range":1.5,"tide_speed":2.,"tide_level":2.25,"surf_width":16.,
		"runup":1.8,"foam_amount":1.25,"foam_width":.6}
	for suffix in edits:
		var key: String = "graphics_ocean_"+suffix
		var control: Control = game._hud._core_controls[key]
		check(control.get_meta("numeric_setting",{}).get("key")==key and control.get_node("NumericInputTap").visible, "赋值 "+key)
		game._hud.numeric_input._apply_range(edits[suffix], control)
		check(is_equal_approx(cfg.core_value(key),edits[suffix]), "edit "+key)
	check(is_zero_approx(o.tide_offset) and o.surface.mesh == mesh, "double speed and mesh reuse")
	time.seconds *= .5
	o.clock += 1.
	check(is_equal_approx(o.get_water_height_at(point),Ocean.SEA+1.5)
		and is_equal_approx(o.get_submersion_depth(point),1.3), "height and depth")
	check(swim.probe(swimmer,game) and is_equal_approx(swim.surface,o.live_sea_level-swim.DRAFT), "swim")
	swimmer.free()
	var ship := Ship.new()
	ship.setup(Catalog.load_entries()[0],o,{})
	ship.position = point
	root.add_child(ship)
	for i in 60:
		await physics_frame
	print("ship y=",ship.position.y," vy=",ship.linear_velocity.y," probe=",ship.probes[0].get("level")," level=",o.live_sea_level)
	check(ship.linear_velocity.y > 0. and is_equal_approx(ship.probes[0].level,o.live_sea_level), "buoyancy")
	ship.freeze = true
	ship.berth = "test"
	cfg.set_core_value(true,"graphics_ocean_tide_manual")
	await physics_frame
	await physics_frame
	check(is_equal_approx(ship.global_position.y,Ocean.SEA+2.25), "manual berth")
	ship.free()
	var population := preload("res://scripts/vehicles/ship_population.gd").new()
	population.plan({})
	for level in [0., .55, 1.5, 2.5]:
		cfg.set_core_value(level,"graphics_ocean_tide_level")
		check(is_equal_approx(o.live_sea_level,Ocean.SEA+level), "manual level "+str(level))
		for spec in population.routes.SERVICES:
			var lane := population.routes._trace(spec, population.moorings, o, population.catalog)
			check(not lane.is_empty(), "tide lane "+str(level)+" "+str(spec))
	cfg.set_core_value(false,"graphics_ocean_tide")
	check(is_zero_approx(o.tide_offset), "tide off")
	cfg.set_core_value(false,"graphics_ocean_contact_foam")
	check(not o.water.get_shader_parameter("contact_foam") and is_equal_approx(o.water.get_shader_parameter("foam_width"),.6), "contact controls")
	check(is_equal_approx(o.shore_depth,16.*Ocean.GRADE) and is_equal_approx(o.runup_height,1.8*Ocean.GRADE), "surf controls")
	var uniforms := {}
	for entry in o.water.shader.get_shader_uniform_list():
		uniforms[entry.name] = true
	check(uniforms.has_all(["contact_foam","foam_width","runup_height","shore_depth"]), "shader uniforms")
	for tier in 4:
		cfg.apply_quality_preset(tier)
		check(o.water.get_shader_parameter("detail")==tier+1, "foam quality")
	game.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("gb215_tide_foam_check: fails=",fails)
	quit(int(fails>0))
