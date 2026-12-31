extends SceneTree

const Car = preload("res://scripts/vehicles/car_controller.gd")
const Settings = preload("res://scripts/game_settings.gd")
const SAMPLES := ["gt3_gymkhana_car", "saloon_car", "istanbul_yellow_city_bus",
	"food_delivery_bicycle", "cargo_forklift", "wheeled_loader", "tracked_excavator",
	"scissor_lift_platform", "muscle_car_60s", "police_cruiser", "box_delivery_truck"]
var fails := 0
var track_yaw := 0.


func check(ok: bool, message: String):
	if not ok:
		print("FAIL ", message)
		fails += 1


func _initialize():
	run.call_deferred()


func settings_roundtrip():
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".handling-check"
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "cannot isolate settings file")
		return
	var cfg := Settings.new()
	cfg.set_numeric_input_mode(true)
	var values := {"fleet_detail_normal": .41, "fleet_detail_roughness": .32,
		"fleet_anti_roll": 1.35, "fleet_steer_assist": .85,
		"fleet_boost_mult": 1.75, "fleet_boost_top_mult": 1.32}
	for key in values:
		check(Settings.CORE_SETTINGS[key][0] == "vehicle_fleet", key)
		cfg.set_core_value(values[key], key)
	for key in ["fleet_detail", "fleet_boost", "fleet_torque_curve"]:
		check(cfg.core_value(key), key)
		cfg.set_core_value(false, key)
	cfg.clock.free()
	cfg.free()
	cfg = Settings.new()
	cfg.load_cfg()
	check(cfg.numeric_input_mode and not cfg.core_value("fleet_detail") and not cfg.core_value("fleet_boost") and not cfg.core_value("fleet_torque_curve"), "reload toggles")
	for key in values:
		check(is_equal_approx(cfg.core_value(key), values[key]), key + " reload")
	cfg.clock.free()
	cfg.free()
	DirAccess.remove_absolute(path)
	if existed:
		check(DirAccess.rename_absolute(backup, path) == OK, "restore settings")


func sample(entry: Dictionary, boost: bool) -> float:
	var car := Car.new()
	car.fleet_entry = entry
	car.position.y = .02
	root.add_child(car)
	car.on_enter()
	for i in 40:
		await physics_frame
	# Exercise Shift alone and both live gates.
	if boost:
		for key in ["vehicle_nitro", "fleet_boost"]:
			car.core_options[key] = false
			car.set_driver_input(0., 0., 0., false, true)
			await physics_frame
			check(not car.nitro_active, entry.id + key)
			car.core_options.erase(key)
	car.set_driver_input(0. if boost else 1., 0., 0., false, boost)
	for i in 45:
		await physics_frame
	var launch := -car.linear_velocity.z
	var limit := car.fleet.top_speed * (1.18 if boost else 1.)
	# Exercise the final approach without a full runway in the regression suite.
	car.linear_velocity = Vector3.FORWARD * limit * .98
	for i in 120:
		await physics_frame
	check(absf(-car.linear_velocity.z / limit - 1.) < .005, entry.id + " top speed")
	if boost:
		car.set_driver_input(1., 0., 0., false, false)
		for i in 15:
			await physics_frame
		check(-car.linear_velocity.z < limit and -car.linear_velocity.z > car.fleet.top_speed * .98, entry.id + " release")
	car.linear_velocity = Vector3.FORWARD * minf(limit, 20.)
	car.set_driver_input(1., 1., 0., false, boost)
	var upright := 1.
	for i in 120:
		await physics_frame
		upright = minf(upright, car.global_basis.y.y)
	check(upright > .85 and absf(car.global_basis.z.x) + absf(1. - car.global_basis.z.z) > .04, entry.id + " corner")
	if car.fleet.mode == "tracks":
		if boost:
			check(car.angular_velocity.y > track_yaw * 1.1, "boosted track turn")
		else:
			track_yaw = car.angular_velocity.y
	var speed := car.linear_velocity.length()
	car.set_driver_input(0., 0., 1., false, false)
	for i in 60:
		await physics_frame
	check(car.linear_velocity.length() < maxf(.3, speed * .88), entry.id + " braking")
	if entry.id == "saloon_car":
		car.linear_velocity = -car.global_basis.z * 2.
		car.set_driver_input(-1., 0., 0., false, false)
		for i in 60:
			await physics_frame
		check(car.linear_velocity.dot(car.global_basis.z) > 1., "direction change")
	car.queue_free()
	await process_frame
	return launch


func run():
	settings_roundtrip()
	check(Car.MASS_KG == 1760. and Car.ENGINE_POWER == 18800. and Car.ENGINE_POWER_SHIFT == 42000.
		and Car.ENGINE_POWER_NITRO == 36000. and Car.MAX_STEER == .70 and Car.STEER_SPEED == 5.2, "sports car defaults")
	var road := StaticBody3D.new()
	var surface := CollisionShape3D.new()
	surface.shape = WorldBoundaryShape3D.new()
	road.add_child(surface)
	root.add_child(road)
	var launches := {}
	for entry in JSON.parse_string(FileAccess.get_file_as_string("res://assets/vehicles/fleet/catalog.json")).vehicles:
		if entry.id in SAMPLES:
			var normal := await sample(entry, false)
			var boosted := await sample(entry, true)
			check(normal > 0 and boosted > normal * 1.15, entry.id + " boost")
			launches[entry.id] = normal
	check(launches.size() == SAMPLES.size() and launches.gt3_gymkhana_car > launches.saloon_car * 1.6
		and launches.saloon_car > launches.istanbul_yellow_city_bus * 1.5
		and launches.istanbul_yellow_city_bus > launches.tracked_excavator * 1.4, "class launch order")
	print("fleet_handling_check: fails=", fails)
	quit(int(fails > 0))
