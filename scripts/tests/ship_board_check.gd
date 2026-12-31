extends SceneTree

const Ship := preload("res://scripts/vehicles/ship_controller.gd")
const Catalog := preload("res://scripts/vehicles/ship_catalog.gd")
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("ship_board_check FAIL " + label)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _frames(6)
	game.switch_map("city", 4)
	await _frames(12)
	var vs: Node = game.vehicle_system
	var player: Node = game.get_node("Player")
	var water: Node = game.get_node("City/OceanWaterSystem")
	water.core_options = water.core_options.duplicate()
	water.core_options.graphics_ocean_swell = 0.
	water.clock = 0.
	water.set_process(false)
	player.set_play_mode(1)
	game._hud.close_panels()
	for entry in Catalog.load_entries():
		var id: String = entry.id
		var ship := vs.spawn_at_aim(id) as Ship
		_check(ship != null, id + " spawn")
		if not ship:
			continue
		await _frames(5)
		var start: Vector3 = ship.boarding[0].water
		_check(ship.boarding_distance(start) < .01, id + " boarding marker")
		if id == "hms_belfast":
			# Port quarter, far from both the helm and the midship ladder.
			start = Vector3(-11., 0., 29.)
			_check(ship.boarding_distance(start) < 2.5 and ship.boarding_distance(start + Vector3.LEFT * 2.) > 2.5, "hull outline")
		player.global_position = ship.to_global(start) - Vector3.UP * 1.5
		player.velocity = Vector3.ZERO
		await _frames(3)
		vs._update_nearest()
		_check(not ship.landing(start, player, false).is_empty(), id + " climb point")
		var npc := Node3D.new()
		game.add_child(npc)
		npc.global_position = ship.to_global(ship.helm)
		ship.captain = npc
		_check(player.is_swimming() and vs.nearest == ship and vs.try_enter(), id + " water entry")
		_check(not player.is_swimming() and player.collision_mask == 0 and ship.captain == null and ship.to_local(npc.global_position).distance_to(ship.helm) > .4, id + " theft")
		npc.queue_free()
		await _frames(42)
		_check(vs.occupied == ship and ship.to_local(player.global_position).distance_to(ship.helm) < .2, id + " helm")
		_check(vs.try_exit(), id + " exit")
		var local := ship.to_local(player.global_position)
		_check(player.parkour.roof.car == ship and player.collision_mask != 0, id + " deck " + str(local))
		if id in ["motor_cruiser", "feeder_container_ship"]:
			var beside := false
			for point in ship.exits:
				beside = beside or local.distance_to(point) < .2
			_check(beside, id + " beside helm " + str(local))
			var origin := ship.global_position
			ship.linear_velocity = ship.global_basis.z * 3.
			ship.angular_velocity = Vector3.UP * .04
			await _frames(36)
			var drift := ship.to_local(player.global_position).distance_to(local)
			_check(not player.is_swimming() and ship.global_position.distance_to(origin) > .5 and drift < .06, id + " carry " + str(drift))
			if player.parkour.roof.car == ship:
				var expected: Vector3 = player.parkour.roof.speed_at(player.global_position)
				player.touch_jump_req = true
				await _frames(1)
				_check(player.parkour.roof.car == null and player.velocity.y > 3. and player.velocity.slide(Vector3.UP).distance_to(expected.slide(Vector3.UP)) < .2, id + " jump " + str([expected, player.velocity]))
			else:
				_check(false, id + " lost contact")
		if id == "hms_belfast":
			player.set_facing(ship.global_rotation.y)
			Input.action_press("move_right")
			await _frames(8)
			Input.action_release("move_right")
			_check(player.parkour.roof.car == ship and ship.to_local(player.global_position).distance_to(local) > .05, "walk on bridge " + str([local, ship.to_local(player.global_position), player.parkour.roof.car, player.velocity, player.input_locked]))
		if id == "motor_cruiser":
			player.global_position = ship.to_global(start) - Vector3.UP * 1.5
			player.velocity = Vector3.ZERO
			await _frames(4)
			_check(vs.try_enter(true), "climb")
			await _frames(42)
			_check(not vs.occupied and not player.is_swimming() and player.parkour.roof.car == ship, "climb landing")
		vs.clear_spawned()
		await _frames(2)
	game.queue_free()
	await process_frame
	print("ship_board_check: fails=", fails)
	quit(int(fails > 0))
