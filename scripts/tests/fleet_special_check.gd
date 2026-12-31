extends SceneTree

const Driver := preload("fleet_drive_check.gd").Driver
const Catalog := preload("res://scripts/vehicles/fleet_catalog.gd")
var fails := 0
var vs := preload("res://scripts/vehicles/vehicle_system.gd").new()
var player := Driver.new()


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("fleet_special_check FAIL " + label)


func _enter(car: CarController) -> void:
	player.global_position = car.global_position + car.exit_offset()
	vs._update_nearest()
	_check(car.freeze and vs.nearest == car and vs.try_enter() and vs.occupied == car, car.fleet_entry.id + " enter")
	vs._tick_board_anim(1.)


func _exit() -> void:
	_check(vs.try_exit(), "exit")
	vs._tick_board_anim(1.)


func _run() -> void:
	root.add_child(player)
	root.add_child(vs)
	vs.player = player
	vs.current_map = "city"
	vs.set_physics_process(false)
	vs.set_process(false)
	var city := preload("res://scenes/maps/city.tscn").instantiate()
	root.add_child(city)
	await physics_frame
	await physics_frame
	vs.core_options = {"fleet_parked": false}
	vs._spawn_parked_fleet()
	_check(vs.vehicles.is_empty(), "parking disabled")
	vs.core_options = {"fleet_harbor_count": 3.}
	vs._spawn_parked_fleet()
	_check(vs.vehicles.size() == 5, "five surveyed pads")
	for car in vs.vehicles:
		_check(car.is_default and not car.is_menu_spawned, "parked")
		if car.fleet_entry.id == "aviation_fuel_tanker_truck":
			_check(car.position.z > 280., "airport only")
		_enter(car)
		_exit()
	city.queue_free()
	var plaza := StaticBody3D.new()
	plaza.name = "Plaza"
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(120, 1, 120)
	plaza.add_child(shape)
	plaza.position.y = -.5
	root.add_child(plaza)
	await physics_frame
	for entry in Catalog.load_entries():
		if entry.id not in ["parked_bicycle", "food_delivery_bicycle", "cargo_forklift", "wheeled_loader", "tracked_excavator", "scissor_lift_platform"]:
			continue
		var car := vs._spawn_car(Vector3.ZERO, 0., false, "city", true, entry) as CarController
		_enter(car)
		var rig := car.visuals
		var mode := car.fleet.mode
		var start := car.global_position
		car.set_driver_input(0. if mode in ["tracks", "lift"] else 1., .65, 0., false, false)
		var platform_y := 0.
		if mode == "lift":
			platform_y = car.to_local(rig.platform.global_position).y
			vs.touch_car_brake = true
			player.touch_move = Vector2.DOWN
			vs._drive_input(1. / 60.)
		for i in 65:
			await physics_frame
		print(entry.id, " pos=", car.position, " yaw=", car.rotation.y, " up=", car.basis.y, " tracks=", car.fleet.track_speed)
		match mode:
			"bike":
				_check(car._wheels.size() == 2 and car.grounded_wheel_count() == 2 and car.basis.y.y > .97, "two-wheel balance")
				_check(start.distance_to(car.position) > .3 and rig.rotation.z > .01 and rig.pivots[0].rotation.y > 0., "plaza ride and lean")
				for hub in rig.hubs:
					_check(absf(hub.rotation.x) > .001, "wheel spin")
				vs.core_options.fleet_pedestrian = false
				for i in 80:
					await physics_frame
				_check(car.linear_velocity.length() < .2 and car.basis.y.y > .97, "plaza opt-out and balance")
				vs.core_options.fleet_pedestrian = true
			"fork":
				_check(car._wheels[0].rotation.y == 0 and car._wheels[2].rotation.y < 0 and car.rotation.y > 0, "rear steer")
				for pivot in rig.pivots:
					_check(pivot.rotation.y < 0., "rear assembly")
			"loader":
				_check(rig.pivots[0].rotation.y > .1 and car.get_node("Collision_Bucket").rotation.y > .1 and car.rotation.y > 0., "hitch")
			"tracks":
				_check(car.fleet.track_speed.x < 0 and car.fleet.track_speed.y > 0 and car.rotation.y > .1, "counter-rotation")
				_check(car.to_global(car.center_of_mass).distance_to(start + car.center_of_mass) < .3, "stationary pivot")
			"lift":
				_check(car.deck_height < 2.6 and is_equal_approx(car.get_node("Collision_Platform").position.y + .095, car.deck_height), "lower deck")
				var contact := preload("res://scripts/vehicles/roof_contact.gd").new()
				player.position = car.to_global(Vector3.UP * car.deck_height)
				contact.attach(car, player.position, false)
				var drop := platform_y - car.to_local(rig.platform.global_position).y
				_check(is_equal_approx(drop, 3.14 - car.deck_height), "visual travel matches collision")
				_check(is_equal_approx(rig.baked.walkable[0].height, car.deck_height), "moving walkable surface")
				player.touch_move = Vector2.UP
				vs._drive_input(1. / 60.)
				for i in 70:
					await physics_frame
				vs.touch_car_brake = false
				player.touch_move = Vector2.ZERO
				contact.restore(player, {}, .016)
				_check(is_equal_approx(car.deck_height, 3.14) and is_equal_approx(car.to_local(player.position).y, 3.14), "raise and carry")
				_check(car.get_node("Collision_Rails").disabled and rig.platform.scale.is_equal_approx(Vector3.ONE), "clear deck")
			_: _check(false, "missing controller")
		_exit()
		vs.clear_spawned()
		await physics_frame
	print("fleet_special_check: fails=", fails)
	quit(int(fails > 0))
