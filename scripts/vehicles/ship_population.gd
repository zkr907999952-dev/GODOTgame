extends RefCounted

const Ship := preload("ship_controller.gd")
const Catalog := preload("ship_catalog.gd")
var started := false
var pending := []
var counts := {}
var catalog := {}
var moorings := []
var routes := preload("ship_routes.gd").new()


func reset(system: Node) -> void:
	routes.reset(system)
	started = false
	pending.clear()
	counts.clear()
	system._free_matching(func(v): return v is Ship and v.berth != "" and v != system.occupied)


func plan(options: Dictionary) -> void:
	started = true
	for entry in Catalog.load_entries():
		catalog[entry.id] = entry
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/vehicles/ships/navigation/placements.json"))
	moorings = data.moorings
	if options.get("ship_moor", true):
		data.moorings.shuffle()
		for point in data.moorings:
			if randf() * 100. < options.get("ship_moor_probability", 50.):
				pending.append([point])
	if options.get("ship_zone", true):
		# One group per type, so even at maximum density only two are far-sea.
		var groups := {}
		for point in data.spawns:
			if point.zone != catalog[point.ship].physics_profile.spawn_zone:
				continue
			if not groups.has(point.ship):
				groups[point.ship] = []
			groups[point.ship].append(point)
		var types := groups.keys()
		types.shuffle()
		# Give each zone a turn before filling remaining slots.
		var zones := {}
		for id in types:
			groups[id].shuffle()
			var zone: String = groups[id][0].zone
			if not zones.has(zone):
				pending.append(groups[id])
				zones[zone] = id
		for id in types:
			if not id in zones.values():
				pending.append(groups[id])


func tick(system: Node, dt: float) -> void:
	if not started:
		plan(system.core_options)
	if pending.is_empty():
		routes.tick(system, dt, catalog, moorings)
		return
	var water := system.get_tree().get_first_node_in_group("ocean_water") as Node3D
	if not water:
		return
	# Allow a physics step between hulls so the overlap query sees the last one.
	while not pending.is_empty():
		var candidates: Array = pending.pop_front()
		var dock: String = candidates[0].get("dock", "")
		var limit := int(system.core_options.get("ship_zone_count", 8) if dock == "" else system.core_options.get("ship_moor_limit", 3))
		if counts.get(dock, 0) >= limit:
			continue
		for point in candidates:
			var entry: Dictionary = catalog[point.ship]
			if dock != "" and not entry.physics_profile.spawn_zone in ["harbor", "near_shore"]:
				continue
			var pos := Ship._vec(point.position)
			var location: Variant = Ship.Spawn.find_spawn(water, entry.physics_profile, pos, point.yaw_rad, true, dock != "")
			if location == null:
				continue
			var ship := Ship.new()
			ship.setup(entry, water, system.core_options)
			ship.berth = point.get("dock", point.get("zone", ""))
			ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
			ship.freeze = true
			ship.transform = system.global_transform.affine_inverse() * Transform3D(Basis(Vector3.UP, point.yaw_rad), location)
			system._register(ship, system._next_id("ship", true), true, false, "city")
			counts[dock] = counts.get(dock, 0) + 1
			return
