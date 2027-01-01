extends SceneTree

const Ship := preload("res://scripts/vehicles/ship_controller.gd")
const Catalog := preload("res://scripts/vehicles/ship_catalog.gd")
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("ship_drive_check FAIL " + label)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


# Isolate longitudinal handling from waves, harbor boundaries and other hulls.
func _handling(ship: Ship) -> void:
	const DT := 1. / 60.
	var id: String = ship.entry.id
	var top: float = ship.profile.max_speed_mps
	var bounds := Vector2(3., 6.)
	if ship.profile.length_m >= 70.:
		bounds = Vector2(10., 15.)
	elif ship.profile.length_m >= 15.:
		bounds = Vector2(6., 10.)
	ship.set_driver_input(1., 0., false)
	var v := 0.
	var ticks := 0
	while v < .9 * top and ticks < 960:
		v = ship._drive_speed(v, DT, 1., 1., 1.)
		ticks += 1
	var elapsed := ticks * DT
	_check(elapsed >= bounds.x and elapsed <= bounds.y, id + " time to 90%")
	ship.set_driver_input(-1., 0., false)
	ticks = 0
	while v > 0. and ticks < 960:
		var prev := v
		v = ship._drive_speed(v, DT, 1., 1., 1.)
		ticks += 1
		if v >= prev or ship.throttle != 0.:
			break
	print(id, " t90=", elapsed, " stop=", ticks * DT)
	_check(v == 0. and ticks * DT <= bounds.y and ticks * DT >= .5 * bounds.x, id + " brake before reverse")
	for i in 75:
		v = ship._drive_speed(v, DT, 1., 1., 1.)
	_check(v < 0., id + " reverse")
	ship.set_driver_input(0., 0., true)
	v = top
	for i in 300:
		v = ship._drive_speed(v, DT, 1., 1., 1.)
	_check(v == 0., id + " service brake holds")
	ship.set_driver_input(1., 0., false)
	var dock := ship._water_factor(-.1)
	ship._stroke = 0.
	var deep := ship._drive_speed(0., DT, 1., 1., 1.)
	ship.throttle = 0.
	ship._stroke = 0.
	var start := ship._drive_speed(0., DT, dock, 1., 1.)
	_check(deep > 0. and start >= .59 * deep and dock < 1., id + " shallow thrust")
	_check(ship._drive_speed(top, DT, dock, 1., 1.) >= .59 * top, id + " shallow speed")
	ship.throttle = 0.
	ship._stroke = 0.
	ship.set_driver_input(0., 0., false)


func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _frames(6)
	game.switch_map("city", 4)
	await _frames(12)
	var vs: Node = game.vehicle_system
	var player: Node = game.get_node("Player")
	var water: Node = game.get_node("City/OceanWaterSystem")
	var panel: Node = game.get_node("HUD")._panel_vehicle
	var buttons := {}
	for b in panel.find_children("*", "Button", true, false):
		buttons[b.text] = b
	var ships := {}
	var original_options: Dictionary = water.core_options
	water.core_options = original_options.duplicate()
	water.core_options.graphics_ocean_swell = 0.
	water.set_process(false)
	water.clock = 0.
	var target := Vector3(-886.5, water.SEA, -478.5)
	var camera: Camera3D = player.get_camera()
	for entry in Catalog.load_entries():
		var label: String = "生成" + Catalog.MENU_LABELS[entry.id]
		_check(buttons.has(label), label)
		if entry.id == "motor_cruiser":
			# Leave a clear turning lane, away from the bridge at the nearest harbor.
			camera.global_position = target + Vector3.UP * 18.
			camera.look_at(target, Vector3.FORWARD)
		var ship := vs.spawn_at_aim(entry.id) as Ship
		_check(ship != null, entry.id + " spawn")
		if not ship:
			continue
		ships[entry.id] = ship
		_handling(ship)
		var p := ship.global_position
		if entry.id == "motor_cruiser":
			_check(p.distance_to(target) < .1, "aimed harbor")
		_check(Ship.Spawn.ZONES[Ship.Spawn.zone_at(p)] == entry.spawn_zone, entry.id + " zone")
		_check(water.get_water_height_at(p) - water.get_seabed_height_at(p.x, p.z) >= ship.profile.minimum_spawn_depth_m, entry.id + " depth")
		_check(ship.get_child_count() > 1 and vs.kind_of(ship) == "ship", entry.id + " hull")
		print(entry.id, " spawn ", p)
		await _frames(1)
	if ships.has("harbour_tug"):
		ships.harbour_tug.rotate_z(.2)
	await _frames(200)
	for ship: Ship in ships.values():
		_check(absf(ship.global_position.y - water.SEA - water.tide_offset) < .12 and ship.global_basis.y.y > .99, ship.entry.id + " float " + str(ship.global_transform))
	water.core_options = original_options
	water.set_process(true)
	if ships.has("motor_cruiser"):
		var boat: Ship = ships.motor_cruiser
		player.global_position = boat.to_global(boat.helm)
		vs._update_nearest()
		_check(vs.nearest == boat and vs.try_enter() and vs.is_drive_occupied(), "helm entry")
		var start := boat.global_transform
		Input.action_press("move_forward")
		await _frames(120)
		_check((boat.global_position - start.origin).dot(-start.basis.z) > .8, "forward " + str(boat.linear_velocity))
		Input.action_press("move_left")
		await _frames(90)
		_check(boat.angular_velocity.y > .01 and start.basis.z.cross(boat.global_basis.z).y > .02, "rudder " + str([boat.angular_velocity, boat.linear_velocity, boat.rudder, boat.global_position]))
		Input.action_release("move_left")
		Input.action_release("move_forward")
		vs.release_occupancy()
	_check(vs.clear_spawned() == ships.size(), "clear")
	game.queue_free()
	await process_frame
	print("ship_drive_check: fails=", fails)
	quit(int(fails > 0))
