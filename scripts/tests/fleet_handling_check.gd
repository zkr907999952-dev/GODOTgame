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
		"fleet_grip": 1.15, "fleet_stability_strength": .75, "fleet_anti_roll": 1.35, "fleet_steer_assist": .85,
		"fleet_boost_mult": 1.75, "fleet_boost_top_mult": 1.32}
	for key in values:
		check(Settings.CORE_SETTINGS[key][0] == "vehicle_fleet", key)
		cfg.set_core_value(values[key], key)
	for key in ["fleet_stability", "fleet_detail", "fleet_boost", "fleet_torque_curve"]:
		check(cfg.core_value(key), key)
		cfg.set_core_value(false, key)
	cfg.clock.free()
	cfg.free()
	cfg = Settings.new()
	cfg.load_cfg()
	check(cfg.numeric_input_mode and not cfg.core_value("fleet_stability") and not cfg.core_value("fleet_detail") and not cfg.core_value("fleet_boost") and not cfg.core_value("fleet_torque_curve"), "reload toggles")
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


# Stub only the offer/ejection result. Exercise the actual takeover spawn,
# boarding, input and contact physics on the same road as menu vehicles.
class Offer extends Node:
	var entry: Dictionary

	func takeover(_position: Vector3) -> Dictionary:
		return {"entry": entry, "pose": Transform3D(Basis.IDENTITY, Vector3.UP * .02), "velocity": Vector3.ZERO}


func road_test(hijack: bool):
	var vs := preload("res://scripts/vehicles/vehicle_system.gd").new()
	var player := preload("fleet_drive_check.gd").Driver.new()
	root.add_child(player)
	root.add_child(vs)
	vs.player = player
	vs.core_options = {"car_passengers": false}
	vs.set_physics_process(false)
	vs.set_process(false)
	var label := "traffic" if hijack else "menu"
	if hijack:
		var offer := Offer.new()
		for entry in preload("res://scripts/vehicles/fleet_catalog.gd").load_entries():
			if entry.id == "small_hatchback_car":
				offer.entry = entry.duplicate()
				offer.entry.traffic_passenger = true
		vs.add_child(offer)
		vs.traffic = offer
		vs.nearest = offer
	else:
		vs.nearest = vs.spawn_at_aim("saloon_car")
	if not vs.try_enter():
		check(false, label + " board")
		vs.free()
		player.free()
		return
	vs._tick_board_anim(1.)
	var car := vs.occupied as Car
	check(car.is_menu_spawned != hijack and vs._taken.has(car) == hijack, label + " source")
	for i in 40:
		await physics_frame
	player.touch_move = Vector2.UP
	vs._drive_input(1./60.)
	var accel := 0
	while car.linear_velocity.length() < 60./3.6 and accel < 480:
		await physics_frame
		accel += 1
	player.touch_move = Vector2.ZERO
	vs.touch_car_brake = true
	vs._drive_input(1./60.)
	check(car.brake_in == 1. and not car.handbrake, label + " service brake")
	var stop := 0
	while car.linear_velocity.length() > .1 and stop < 300:
		await physics_frame
		stop += 1
	check(accel > 90 and accel < 480 and stop > 60 and stop < 300, label + " acceleration/braking")
	vs.touch_car_brake = false
	player.touch_move = Vector2.LEFT
	vs._drive_input(1./60.)
	var yaw := 0.
	var slip := 0.
	for i in 120:
		# Hold longitudinal speed so coasting cannot mask persistent slide.
		var forward := -car.global_basis.z
		car.linear_velocity += forward * (40./3.6 - car.linear_velocity.dot(forward))
		await physics_frame
		if i >= 30:
			yaw = maxf(yaw, absf(car.angular_velocity.y))
			slip = maxf(slip, absf(car.linear_velocity.dot(car.global_basis.x)))
	print(label, " 0-60=", accel/60., " 60-0=", stop/60., " yaw=", yaw, " slip=", slip)
	check(yaw > .4 and yaw < 1. and slip < 1.8, label + " 40 km/h full steer")
	vs.free()
	player.free()
	await physics_frame


func run():
	settings_roundtrip()
	check(Car.MASS_KG == 1760. and Car.ENGINE_POWER == 18800. and Car.ENGINE_POWER_SHIFT == 42000.
		and Car.ENGINE_POWER_NITRO == 36000. and Car.MAX_STEER == .70 and Car.STEER_SPEED == 5.2, "sports car defaults")
	var road := StaticBody3D.new()
	var surface := CollisionShape3D.new()
	surface.shape = WorldBoundaryShape3D.new()
	road.add_child(surface)
	root.add_child(road)
	await physics_frame
	await road_test(false)
	await road_test(true)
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
