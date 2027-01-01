extends SceneTree

const Ship := preload("res://scripts/vehicles/ship_controller.gd")
const Settings := preload("res://scripts/game_settings.gd")
var fails := 0
var crimes := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("gb210_route_ships_check FAIL " + label)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _settings(game: Node) -> void:
	var settings: Node = game.settings
	var backup := ConfigFile.new()
	var saved := backup.load(Settings.PATH) == OK
	for tier in 4:
		settings.apply_quality_preset(tier)
		_check(settings.core_value("ship_route_count") == 2 + tier * 2, "preset " + str(tier))
	settings.set_numeric_input_mode(true)
	var values := {"ship_route_speed": 1.25, "ship_route_avoid": 1.4, "ship_route_count": 5.,
		"ship_route_distance": 95., "ship_routes": false, "ship_route_steal": false, "ship_route_dock": false}
	for key in values:
		var control: Control = game._hud._core_controls[key]
		_check(Settings.CORE_SETTINGS[key][0] == "vehicle_ship", key)
		if values[key] is float:
			_check(control.get_meta("numeric_setting", {}).get("key") == key and control.get_node("NumericInputTap").visible, "赋值 " + key)
			game._hud.numeric_input._apply_range(values[key], control)
		else:
			settings.set_core_value(values[key], key)
	var loaded := Settings.new()
	loaded.load_cfg()
	for key in values:
		_check(is_equal_approx(float(loaded.core_value(key)), float(values[key])), "roundtrip " + key)
	loaded.clock.free()
	loaded.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	settings.load_cfg()


# Run the same far follower at 30 Hz for long passages without advancing the
# entire city. No waypoint, timer or avoidance decisions are mocked.
func _encounter(vs: Node, a: Ship, b: Ship) -> void:
	var center := Vector3(700., -4.6, -650.)
	var axis := Vector3.RIGHT
	for ship: Ship in [a,b]:
		var x := axis if ship == a else -axis
		var path := PackedVector3Array([center - x * 80., center + x * 80.])
		ship.pilot = Ship.Pilot.new({"points": path}, 1)
		ship.pilot.direction = 1
		ship.global_transform = Transform3D(Basis.looking_at(x), center - x * 32.)
	var minimum := INF
	for i in 30 * 16:
		a.pilot.tick(a, vs, 1./30.)
		b.pilot.tick(b, vs, 1./30.)
		minimum = minf(minimum, a.global_position.distance_to(b.global_position))
	print("crossing minimum ", minimum)
	_check(minimum > 8. and a.global_position.x > center.x and b.global_position.x < center.x, "head-on clearance and progress")


func _blocked(vs: Node, ship: Ship) -> void:
	# Simulate a pinned hull through the no-progress timeout, then release it.
	var end: Vector3 = ship.pilot.lane.points[-1]
	var first: Vector3 = ship.pilot.lane.points[0]
	ship.pilot = Ship.Pilot.new(ship.pilot.lane, 0)
	var pose := Transform3D(Basis.looking_at(end.direction_to(first)), first.lerp(end, .2))
	for i in 30 * 12:
		ship.global_transform = pose
		ship.pilot.tick(ship, vs, 1./30.)
	_check(ship.pilot.direction == 1, "blocked approach reverses")
	for i in 30 * 8:
		ship.pilot.tick(ship, vs, 1./30.)
	_check(ship.global_position.distance_to(first) > pose.origin.distance_to(first) + 5., "escaped")


func _voyages(vs: Node, fleet: Dictionary) -> void:
	var visits := {}
	var clearance := INF
	for i in 240 * 10:
		for slot in fleet:
			var ship: Ship = fleet[slot]
			ship.pilot.tick(ship, vs, .1)
			if ship.pilot.wait > 0.:
				visits[slot] = true
			for other in fleet:
				if other < slot:
					clearance = minf(clearance, ship.global_position.distance_to(fleet[other].global_position))
	print("dock visits ", visits.keys(), " minimum spacing ", clearance)
	_check(visits.size() == fleet.size() and clearance > 7., "all routes reach port safely")


func _dock(vs: Node, ship: Ship) -> void:
	var pilot := ship.pilot
	var end: Vector3 = pilot.lane.points[-1]
	ship.global_transform = Transform3D(Basis.looking_at(end.direction_to(pilot.lane.points[0])), end)
	ship.pilot = Ship.Pilot.new(pilot.lane, pilot.lane.points.size()-2)
	pilot = ship.pilot
	var start := pilot.target
	for i in 30 * 90:
		pilot.tick(ship, vs, 1./30.)
		if pilot.wait > 0.:
			break
	_check(start != pilot.target and pilot.wait > 0., "progress and dock")
	var p := ship.global_position
	_check(p.distance_to(pilot.lane.points[0]) < 2., "dock point")
	for i in 30 * 5:
		pilot.tick(ship, vs, 1./30.)
	_check(ship.global_position.distance_to(p) < 1. and pilot.wait > 0., "wait at berth")
	for i in 30 * 17:
		pilot.tick(ship, vs, 1./30.)
	_check(pilot.wait == 0. and pilot.direction == 1 and ship.global_position.distance_to(p) > 6., "depart")


func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _frames(6)
	_settings(game)
	var vs: Node = game.vehicle_system
	vs.core_options = vs.core_options.duplicate()
	vs.core_options.merge({"ship_zone": false, "ship_moor": false, "ship_enabled": true, "ship_routes": true,
		"ship_route_count": 20., "ship_route_distance": 65., "ship_route_dock": true, "ship_route_speed": 1.,
		"ship_route_avoid": 1.}, true)
	game.switch_map("city", 4)
	await _frames(35)
	var routes = vs.ship_population.routes
	var water: Node = game.get_node("City/OceanWaterSystem")
	var zones := {}
	_check(routes.fleet.size() == 8, "global cap " + str(routes.fleet.keys()))
	for slot in routes.fleet:
		var ship: Ship = routes.fleet[slot]
		var lane := ship.pilot.lane
		var points: PackedVector3Array = lane.points
		zones[Ship.Spawn.zone_at(points[-1])] = true
		_check(Ship.Spawn.zone_at(points[-1]) == lane.zone and not lane.dock.is_empty(), "destination")
		for i in range(1, points.size()):
			for j in 20:
				var p := points[i-1].lerp(points[i], j / 20.)
				_check(Ship.Spawn.zone_at(p) != 0 and water.get_water_height_at(p) - water.get_seabed_height_at(p.x, p.z) > ship.profile.minimum_spawn_depth_m, "depth")
		_check(ship.captain != null and ship.captain.is_visible_in_tree() and ship.captain.position.distance_to(ship.helm) < .25 and ship.captain.has_node("Skeleton3D"), "captain " + str(slot))
	if routes.fleet.size() == 8:
		_check(zones.size() == 4, "all zones")
		_voyages(vs, routes.fleet)
		_encounter(vs, routes.fleet[2], routes.fleet[3])
		_blocked(vs, routes.fleet[0])
		_dock(vs, routes.fleet[0])
		vs.core_options.ship_route_count = 2.
		await _frames(3)
		_check(routes.fleet.size() == 2, "live reduction")
		await _boarding(game, vs, routes.fleet[1])
	vs.core_options.ship_routes = false
	await _frames(3)
	_check(routes.fleet.is_empty(), "off")
	for ship in vs.vehicles:
		if ship is Ship:
			_check(not ship.pilot and ship == vs.occupied, "only stolen ship retained")
	print("gb210_route_ships_check: fails=", fails)
	quit(int(fails > 0))


func _boarding(game: Node, vs: Node, ship: Ship) -> void:
	var player: Node = vs.player
	player.set_play_mode(1)
	game._hud.close_panels()
	var before := ship.global_position
	_check(ship.freeze and ship.deck_dormant, "far")
	player.global_position = before + Vector3.RIGHT * 20.
	await _frames(4)
	_check(not ship.freeze and not ship.deck_dormant and ship.global_position.distance_to(before) < 1. and ship.probes[0].has("level"), "near buoyancy")
	before = ship.global_position
	player.global_position += Vector3.RIGHT * 110.
	await _frames(4)
	_check(ship.freeze and ship.global_position.distance_to(before) < 1., "far again")
	player.global_position = ship.to_global(ship.boarding[0].water) - Vector3.UP * 1.5
	player.velocity = Vector3.ZERO
	await _frames(4)
	vs._update_nearest()
	var crew := ship.captain
	vs.ship_stolen.connect(func(_pos, weight): crimes += weight)
	vs.core_options.ship_route_steal = false
	_check(vs.nearest == ship and not vs.try_enter() and ship.captain == crew, "theft disabled")
	vs.core_options.ship_route_steal = true
	_check(vs.try_enter(), "water takeover")
	await _frames(45)
	_check(vs.occupied == ship and ship.occupied and not ship.pilot and not ship.freeze and not ship.is_default, "driver")
	_check(crimes == 1 and not ship.captain and crew.position.distance_to(ship.helm) > .4, "crew and crime hook")
	_check(ship.to_local(player.global_position).distance_to(ship.helm) < .3, "at helm")
	ship.set_driver_input(1., .5, false)
	_check(ship._drive_speed(0., .1, 1., 1., 1.) > 0., "drive")
