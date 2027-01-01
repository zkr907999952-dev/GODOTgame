extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Numeric := preload("res://scripts/ui/numeric_input.gd")
const Weather := preload("res://scripts/coast_weather_fx.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL ", label)
		fails += 1


func settings_roundtrip() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".wheel-weather-check"
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "cannot isolate settings")
		return
	var cfg := Settings.new()
	var input := Numeric.new()
	root.add_child(input)
	cfg.numeric_input_mode_changed.connect(input.set_mode)
	cfg.set_numeric_input_mode(true)
	var values := {"weather_puddle_amount": .85, "weather_ripple_strength": .65,
		"vehicle_track_life": 8.5, "vehicle_spray_strength": 1.35}
	for key: String in values:
		var def: Array = Settings.CORE_SETTINGS[key]
		check(def[0] == key.get_slice("_", 0), key + " category")
		var slider := HSlider.new()
		root.add_child(slider)
		slider.min_value = def[3]
		slider.max_value = def[4]
		slider.step = def[5]
		slider.value = def[2]
		slider.value_changed.connect(cfg.set_core_value.bind(key))
		input.register_range(slider, def[1], key)
		var tap := slider.get_node("NumericInputTap")
		check(tap.visible, key + " tap surface")
		tap._open.call()
		if input._dialog and input._dialog.visible:
			input._edit.text = str(values[key])
			input._confirm()
		check(is_equal_approx(cfg.core_value(key), values[key]), key + " exact entry")
		slider.free()
	input.free()
	var gates := ["weather_puddles","weather_rings","weather_water_rings",
		"vehicle_tyre_tracks","vehicle_wheel_splash","vehicle_wheel_snow"]
	for key in gates:
		check(cfg.core_value(key), key + " default")
		cfg.set_core_value(false, key)
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode, "赋值模式 reload")
	for key in gates:
		check(not saved.core_value(key), key + " reload")
	for key in values:
		check(is_equal_approx(saved.core_value(key), values[key]), key + " reload")
	for s in [cfg, saved]:
		s.clock.free()
		s.free()
	DirAccess.remove_absolute(path)
	if existed:
		check(DirAccess.rename_absolute(backup, path) == OK, "restore settings")


func run() -> void:
	settings_roundtrip()
	for shader in [preload("res://shaders/coast_ground.gdshader"), preload("res://shaders/ocean_water.gdshader"),
			preload("res://shaders/pool_water.gdshader")]:
		check(not shader.get_shader_uniform_list().is_empty(), shader.resource_path)
	var cfg := Settings.new()
	var opts := cfg.core_overrides()
	var w := cfg.clock.weather.current
	var weather := Weather.new()
	root.add_child(weather)
	var model := Node3D.new()
	root.add_child(model)
	var road := MeshInstance3D.new()
	road.name = "Island_Ground"
	road.mesh = BoxMesh.new()
	road.mesh.size = Vector3(200,1,200)
	road.position.y = -.5
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = GradientTexture2D.new()
	road.mesh.material = mat
	model.add_child(road)
	road.create_trimesh_collision()
	weather.setup(model, cfg)
	weather.apply_core_settings(cfg)
	weather.sync_surface(w, 0., 0., false)
	check(weather.surface_rain == Vector3.ZERO, "dry")
	w.precipitation = 1.
	weather.sync_surface(w, 1., 0., false)
	check(weather.surface_rain == Vector3.ONE, "wet rain")
	check(weather.puddle_at(Vector3(.65,0.,.9)) > .5 and weather.puddle_at(Vector3.ZERO) == 0., "puddle patches")
	for key in ["weather_puddles","weather_rings","weather_water_rings","weather_precip_fx"]:
		opts[key] = false
		weather.apply_core_settings(cfg)
		weather.sync_surface(w, 1., 0., false)
		var expected: Vector3 = {"weather_puddles": Vector3(0,0,1), "weather_rings": Vector3(1,0,1),
			"weather_water_rings": Vector3(1,1,0), "weather_precip_fx": Vector3(1,0,0)}[key]
		check(weather.surface_rain == expected, key)
		opts.erase(key)
	weather.apply_core_settings(cfg)
	w.precipitation = 0.
	weather.sync_surface(w, 1., 0., false)
	check(weather.surface_rain == Vector3.RIGHT, "residual puddles after rain")
	var system := VehicleSystem.new()
	system.set_physics_process(false)
	system.current_map = "city"
	system.core_options = opts
	root.add_child(system)
	var fx := system.wheel_effects
	fx.weather = weather
	var car := CarController.new()
	root.add_child(car)
	car.position.y = car.spawn_lift()
	system.occupied = car
	await physics_frame
	await physics_frame
	car.handbrake = true
	drive(system, car, 0, 50)
	car.handbrake = false
	check(fx.tracks and fx.splash, "suspension contacts leave tracks and splash")
	if fx.tracks and fx.splash:
		check(fx.tracks.instance_count == fx.TRACKS and fx.tracks.visible_instance_count == fx.TRACKS, "track cap")
		var surface := fx.tracks.mesh.material as StandardMaterial3D
		check(surface.normal_enabled and surface.normal_texture.get_size() == Vector2(32,64), "tread normal")
		var stable := [fx.tracks, fx.tracks.mesh, fx.splash.mesh, fx.splash.mesh.mesh]
		w.precipitation = .48
		w.snow_fraction = 1.
		weather.sync_surface(w, .12, 1., false)
		check(weather.surface_rain == Vector3.ZERO, "snow replaces puddles and rain")
		drive(system, car, 50, 65)
		check(fx.powder != null and fx.colors[(fx.cursor + fx.TRACKS - 1) % fx.TRACKS].b > .4, "snow tracks and spray")
		if fx.powder:
			var snow_mesh := fx.powder.mesh.mesh
			drive(system, car, 65, 90)
			check(snow_mesh == fx.powder.mesh.mesh and fx.powder.mesh.instance_count == fx.DROPS, "snow pool")
		check(stable == [fx.tracks, fx.tracks.mesh, fx.splash.mesh, fx.splash.mesh.mesh], "stable meshes after wrap")
		opts.vehicle_wheel_snow = false
		fx.tick(system, .1)
		check(fx.powder and fx.powder.slots.count(null) == fx.DROPS, "snow spray off")
		weather.sync_surface(w, 0., 0., false)
		var ocean := Ocean.new()
		ocean.heights.resize(ocean.WIDTH * ocean.ROWS)
		ocean.heights.fill(ocean.SEA - .3)
		fx.ocean = ocean
		road.position.y += ocean.SEA - .3
		car.position.y += ocean.SEA - .3
		await physics_frame
		await physics_frame
		drive(system, car, 90, 96)
		check(fx.splash.mesh == stable[2] and fx.splash.slots.count(null) < fx.DROPS, "shallow sea reuses spray")
		opts.vehicle_wheel_splash = false
		fx.tick(system, .1)
		check(fx.splash.slots.count(null) == fx.DROPS, "water spray off")
		system.occupied = null
		var i := (fx.cursor + fx.TRACKS - 1) % fx.TRACKS
		var before := fx.remaining[i]
		fx.tick(system, 1.)
		check(fx.remaining[i] > 0. and fx.remaining[i] < before, "fade after exit")
		fx.tick(system, 8.)
		check(fx.tracks.visible_instance_count == 0, "expired tracks")
		# Re-enter on dry ground and verify the live switch and map cleanup.
		fx.ocean = null
		system.occupied = car
		car._wheel_slip.fill(5.)
		drive(system, car, 0, 5)
		check(fx.tracks.visible_instance_count > 0 and fx.splash.mesh.visible_instance_count == 0, "dry tyres")
		opts.vehicle_tyre_tracks = false
		fx.tick(system, .1)
		check(fx.tracks.visible_instance_count == 0, "tracks off")
		opts.vehicle_tyre_tracks = true
		drive(system, car, 6, 10)
		system.current_map = "room"
		fx.tick(system, .1)
		check(fx.tracks.visible_instance_count == 0 and fx.last.is_empty(), "clear on map exit")
		ocean.overlay.free()
		ocean.shafts.free()
		ocean.free()
	system.free()
	car.free()
	model.free()
	weather.free()
	cfg.clock.free()
	cfg.free()
	print("wheel_weather_check: fails=", fails)
	quit(int(fails > 0))


func drive(system: VehicleSystem, car: CarController, first: int, end: int) -> void:
	car.linear_velocity = Vector3.FORWARD * 7.
	for i in range(first, end):
		car.position.z = -i * .6
		for ray in car._wheels:
			ray.force_raycast_update()
		system.wheel_effects.tick(system, .08)
