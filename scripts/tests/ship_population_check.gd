extends SceneTree

const Ship := preload("res://scripts/vehicles/ship_controller.gd")
const Catalog := preload("res://scripts/vehicles/ship_catalog.gd")
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("ship_population_check FAIL " + label)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _frames(6)
	var vs: Node = game.vehicle_system
	vs.core_options = vs.core_options.duplicate()
	vs.core_options.ship_routes = false
	vs.core_options.ship_moor_probability = 100.
	vs.core_options.ship_moor_limit = 2.
	vs.core_options.ship_zone_count = 10.
	game.switch_map("city", 4)
	await _frames(50)
	var docks := {}
	var zones := {}
	var boat: Ship
	Ship.Spawn.load_grid()
	for ship in vs.vehicles:
		if not ship is Ship:
			continue
		_check(ship.freeze and not ship.occupied and not ship.captain and not ship.is_menu_spawned, "empty anchored")
		var zone: String = ship.profile.spawn_zone
		if ship.berth in Ship.Spawn.ZONES:
			_check(ship.berth == zone and Ship.Spawn.ZONES[Ship.Spawn.zone_at(ship.global_position)] == zone, ship.entry.id)
			zones[ship.entry.id] = zone
		else:
			_check(zone in ["harbor","near_shore"], "small berth")
			docks[ship.berth] = docks.get(ship.berth, 0) + 1
			_check(docks[ship.berth] <= 2, "dock cap")
			boat = ship
	print(docks, zones)
	_check(docks.size() == 5, "all docks")
	_check(zones.size() == 10 and zones.get("feeder_container_ship") == "far_sea" and zones.get("transatlantic_ocean_liner") == "far_sea", "all zones")
	if boat:
		var origin := boat.global_position
		await _frames(8)
		_check(boat.global_position.x == origin.x and boat.global_position.z == origin.z, "no drift")
		var player: Node = vs.player
		player.set_play_mode(1)
		game._hud.close_panels()
		player.global_position = boat.to_global(boat.boarding[0].water) - Vector3.UP * 1.5
		player.velocity = Vector3.ZERO
		await _frames(3)
		vs._update_nearest()
		_check(vs.nearest == boat and vs.try_enter() and not boat.freeze and boat.berth == "", "take helm")
		await _frames(42)
		var fx = vs.ship_effects
		boat.linear_velocity = -boat.global_basis.z * 8.
		fx.tick(vs, .1)
		if fx.foam:
			var resources := [fx.foam.mesh, fx.foam.mesh.mesh, fx.spray.mesh, fx.spray.mesh.mesh]
			for i in 30:
				boat.global_position -= boat.global_basis.z * .4
				fx.tick(vs, .05)
			_check(fx.foam.cursor > 2 and fx.spray.slots.count(null) < 36, "distance and spray")
			_check(resources == [fx.foam.mesh, fx.foam.mesh.mesh, fx.spray.mesh, fx.spray.mesh.mesh], "stable meshes")
		else:
			_check(false, "missing effects")
	print("ship_population_check: fails=", fails)
	quit(int(fails > 0))
