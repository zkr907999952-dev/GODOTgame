extends RefCounted

const Ship := preload("ship_controller.gd")
const Pilot := preload("ship_pilot.gd")
const Spawn := Ship.Spawn
# Harbour, outbound bearing from +X, destination zone, maximum run, hull.
# Trace the lane from the seaward berth through the navigation raster. Smaller
# craft can cross zone boundaries and turn around in the harbour approaches.
const SERVICES := [
	["Harbor", 60, 1, 155, "hanga_roa_fishing_boat"],
	["SmallDock", 0, 2, 180, "ships_longboat"],
	["Boulevard_Pier", 300, 3, 480, "motor_cruiser"],
	["Boulevard_Pier", 30, 4, 700, "motor_cruiser"],
	["SmallDock001", 180, 1, 105, "ships_longboat"],
	["Harbor", 0, 2, 205, "hanga_roa_fishing_boat"],
	["Boulevard_Pier", 0, 3, 190, "hanga_roa_fishing_boat"],
	["Boulevard_Pier", 60, 4, 600, "motor_cruiser"],
]

const CAP := 8

var lanes := []
var fleet := {}
var retry := 0.
var suppressed := false


func reset(system: Node) -> void:
	suppressed = false
	retry = 0.
	_trim(system, 0)


func _trim(system: Node, count: int) -> void:
	for slot in CAP:
		if not fleet.has(slot):
			continue
		var ship = fleet[slot]
		if not is_instance_valid(ship) or ship.is_queued_for_deletion() or not ship.pilot:
			fleet.erase(slot)
		elif slot >= count and ship != system.occupied:
			fleet.erase(slot)
			system._free_matching(func(v): return v == ship)


func tick(system: Node, dt: float, catalog: Dictionary, moorings: Array) -> void:
	var options: Dictionary = system.core_options
	var count := clampi(int(options.get("ship_route_count", 6)), 0, CAP)
	if suppressed or not options.get("ship_routes", true) or not options.get("ship_enabled", true):
		count = 0
	if not fleet.is_empty():
		_trim(system, count)
		for slot in fleet:
			var ship: Ship = fleet[slot]
			ship.pilot.tick(ship, system, dt)
	if count == 0 or (count <= fleet.size() and lanes.size() == CAP) or catalog.is_empty():
		return
	retry -= dt
	if retry > 0.:
		return
	var water := system.get_tree().get_first_node_in_group("ocean_water") as Node3D
	if not water:
		return
	# Budget at most one new lane and one hull per tick.
	if lanes.size() < CAP:
		var spec: Array = SERVICES[lanes.size()]
		lanes.append(_trace(spec, moorings, water, catalog))
	if count <= fleet.size():
		return
	for slot in mini(count, lanes.size()):
		if not fleet.has(slot) and not lanes[slot].is_empty():
			if _spawn(system, slot, water, catalog[lanes[slot].id]):
				return
	if lanes.size() >= count:
		retry = 2.


func _trace(spec: Array, moorings: Array, water: Node3D, catalog: Dictionary) -> Dictionary:
	var profile: Dictionary = catalog[spec[4]].physics_profile
	Spawn.load_grid()
	var direction := Vector3.RIGHT.rotated(Vector3.UP, -deg_to_rad(spec[1]))
	var origin := Vector3.ZERO
	var best := -INF
	var clearance := 0.
	for berth in moorings:
		if berth.dock == spec[0]:
			var p := Ship._vec(berth.position)
			if p.dot(direction) > best:
				origin = p
				best = p.dot(direction)
				# Even when that berth is occupied, leave both hulls room to swing.
				clearance = (catalog[berth.ship].physics_profile.length_m + profile.length_m) * .5 + 4.
	var start := -1
	var end := -1
	var side := direction.cross(Vector3.UP)
	var radius := ceili(profile.length_m * .5 + 2.)
	for distance in range(maxi(8, ceili(clearance) - 6), spec[3] + 1):
		var p := origin + direction * distance
		var safe := true
		for offset in range(-radius, radius+1):
			if not Pilot.navigable(water, p + side*offset, profile.minimum_spawn_depth_m):
				safe = false
				break
		if not safe:
			if start >= 0 and end - start >= 30:
				break
			# A rising tide can open a short pocket before the full channel.
			start = -1
			end = -1
			continue
		if start < 0:
			start = distance + maxi(6,radius)
		if Spawn.zone_at(p - direction * radius) == spec[2]:
			end = distance - radius
	if end - start < 30 or start < 0:
		push_error("No navigable lane for %s bearing %d" % [spec[0], spec[1]])
		return {}
	var points := PackedVector3Array()
	var steps := maxi(2, ceili((end - start) / 50.))
	for i in steps + 1:
		points.append(origin + direction * lerpf(start, end, float(i) / steps))
	return {"dock": spec[0], "zone": spec[2], "id": spec[4], "points": points}


func _spawn(system: Node, slot: int, water: Node3D, entry: Dictionary) -> bool:
	var lane: Dictionary = lanes[slot]
	var points: PackedVector3Array = lane.points
	var heading := points[-1].direction_to(points[0])
	var yaw := atan2(-heading.x, -heading.z)
	for index in range(points.size()-1, 0, -1):
		var p := points[index]
		if system.player.global_position.distance_squared_to(p) < 20.*20.:
			continue
		var location: Variant = Spawn.find_spawn(water, entry.physics_profile, p, yaw, true, true)
		if location == null:
			continue
		var ship := Ship.new()
		ship.setup(entry, water, system.core_options)
		ship.pilot = Pilot.new(lane, index - 1)
		ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		ship.freeze = true
		ship._set_deck_dormant(true)
		ship.transform = system.global_transform.affine_inverse() * Transform3D(Basis(Vector3.UP, yaw), location)
		system._register(ship, system._next_id("route", true), true, false, "city")
		ship.pilot.board_captain(ship, system.game.npc_spawner._factory, slot)
		fleet[slot] = ship
		return true
	return false
