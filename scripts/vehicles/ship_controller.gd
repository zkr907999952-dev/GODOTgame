extends RigidBody3D

const KIND := "ship"
const Spawn := preload("ship_spawn.gd")
var vehicle_id := ""
var spawn_map := "city"
var is_default := false
var is_menu_spawned := true
var berth := ""
var bows: Array[Vector3] = []
var stern := Vector3.ZERO
var occupied := false
var immersion := preload("vehicle_flooding.gd").new()
var core_options: Dictionary
var entry: Dictionary
var profile: Dictionary
var ocean: Node3D
var helm: Vector3
var captain: Node3D
const Pilot := preload("ship_pilot.gd")
var pilot: Pilot
var deck := StaticBody3D.new()
var deck_dormant := false
var exits: Array[Vector3] = []
var boarding: Array = []
var outline: Array[PackedVector2Array] = []
var probes: Array
var propellers: Array[Vector3] = []
var density: float
var throttle := 0.
var rudder := 0.
var _input := Vector2.ZERO
var _brake := false
var _stroke := 0.
var _heavy := 0.


static func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func setup(data: Dictionary, water: Node3D, options: Dictionary) -> void:
	entry = data
	ocean = water
	core_options = options
	Spawn.load_grid()
	var ship: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(entry.ship_data))
	for marker in ship.bow_splash_emitters:
		bows.append(_vec(marker.position))
	for marker in ship.stern_wake_emitters:
		stern += _vec(marker.position) / ship.stern_wake_emitters.size()
	profile = ship.physics
	_heavy = smoothstep(15., 65., profile.length_m)
	helm = _vec(ship.helm.driver_floor)
	exits.append(_vec(ship.helm.exit))
	for alt in ship.helm.exit_alternatives:
		exits.append(_vec(alt))
	for point in ship.boarding:
		boarding.append({"water": _vec(point.water_position), "floor": _vec(point.deck_position)})
	for prop in ship.propellers:
		propellers.append(_vec(prop.position))
	var flotation: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(entry.buoyancy_data))
	probes = flotation.probes
	density = flotation.water_density_kg_m3
	for probe in probes:
		probe.position = _vec(probe.position)
	mass = profile.mass_kg
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = _vec(profile.center_of_mass)
	# Catalog order is roll, yaw, pitch. Godot's bow points down -Z.
	var moments := _vec(profile.moment_of_inertia)
	inertia = Vector3(moments.z, moments.y, moments.x)
	can_sleep = false
	max_contacts_reported = 8
	linear_damp_mode = DAMP_MODE_REPLACE
	angular_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.
	angular_damp = 0.
	var collision: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(entry.collision_data))
	# A separate static contact surface keeps capsule impulses off the rigid hull.
	deck.collision_mask = 0
	add_child(deck)
	add_collision_exception_with(deck)
	# Closed x,z projections of each baked hull section, in collision.json order.
	var sections: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/vehicles/ships/navigation/hull_outlines.json"))
	for section in sections[entry.id]:
		var polygon := PackedVector2Array()
		for i in range(0, section.size(), 2):
			polygon.append(Vector2(section[i], section[i+1]))
		outline.append(polygon)
	for part in collision.shapes:
		var node := CollisionShape3D.new()
		node.name = part.name
		if part.type == "box":
			var box := BoxShape3D.new()
			box.size = _vec(part.size)
			node.shape = box
			var q: Array = part.rotation
			node.transform = Transform3D(Basis(Quaternion(q[0], q[1], q[2], q[3])), _vec(part.center))
		else:
			var points := PackedVector3Array()
			for point in part.points:
				var vertex := _vec(point)
				if vertex.y < 0.:
					vertex.y *= profile.draft_m / profile.model_submerged_depth_m
				points.append(vertex)
			var shape := ConvexPolygonShape3D.new()
			shape.points = points
			node.shape = shape
			if part.category == "hull":
				var rigid := CollisionShape3D.new()
				rigid.shape = shape
				add_child(rigid)
		deck.add_child(node)
	add_child(preload("ship_catalog.gd").instantiate_visual(entry))


func cockpit_offset() -> Vector3:
	return _vec(entry.helm.driver_seat) + Vector3.UP * .72


func _set_deck_dormant(dormant: bool) -> void:
	if dormant == deck_dormant:
		return
	deck_dormant = dormant
	# Peer vehicles and placement queries still see the full rigid hull.
	for shape in deck.get_children():
		if shape is CollisionShape3D:
			shape.disabled = dormant


func on_enter() -> void:
	if immersion.active:
		return
	_set_deck_dormant(false)
	occupied = true
	if not berth.is_empty():
		berth = ""
		is_default = false
		freeze = false


func on_exit() -> void:
	occupied = false
	set_driver_input(0., 0., false)


func set_driver_input(power: float, steer: float, brake: bool) -> void:
	_input = Vector2(clampf(power, -1., 1.), clampf(steer, -1., 1.))
	_brake = brake


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	# Jolt still invokes this callback on a moving kinematic body. The
	# anchored height comes from the wave below, never from probe forces.
	if freeze:
		return
	if immersion.active:
		immersion.integrate(state)
		return
	var xf := state.transform
	var dt := state.step
	var response: float = profile.wave_response * core_options.get("ship_wave", 1.)
	var alpha := 1. - exp(-10. * response * dt)
	var drag := float(core_options.get("ship_drag", 1.))
	var depth := INF
	var wet := false
	for probe in probes:
		var arm: Vector3 = xf.basis * probe.position
		var bottom := xf.origin + arm
		var level: float = ocean.get_water_height_at(bottom)
		var previous: float = probe.get("level", level)
		var surface := lerpf(previous, level, alpha)
		probe.level = surface
		depth = minf(depth, level - ocean.get_seabed_height_at(bottom.x, bottom.z))
		var fraction := clampf((surface - bottom.y) / probe.column_height_m, 0., 1.)
		if fraction <= 0.:
			continue
		wet = true
		var lift: float = density * state.total_gravity.length() * probe.full_volume_m3 * fraction * core_options.get("ship_buoyancy", 1.)
		var velocity := state.linear_velocity + state.angular_velocity.cross(arm - xf.basis * center_of_mass)
		var damping: float = profile.vertical_drag_ns_m * drag * (velocity.y - (surface-previous)/dt) / probes.size()
		state.apply_force(Vector3.UP * (lift - damping), arm)
	if not wet:
		return
	for end in [-.5, 0., .5]:
		var p: Vector3 = xf.origin + xf.basis.z * profile.length_m * end
		if Spawn.zone_at(p) == 0 or ocean.city_pools.at(p.x, p.z):
			depth = 0.
			break
		depth = minf(depth, ocean.get_water_height_at(p) - ocean.get_seabed_height_at(p.x, p.z))
	var clearance: float = depth - profile.draft_m - .2
	var factor := _water_factor(clearance) if depth > 0. else 0.
	if occupied and not core_options.get("ship_arcade", true):
		# Check the leading end in the requested direction. A grounded bow
		# should not lock out low-speed reverse into clear water.
		var direction := -xf.basis.z if _input.x >= 0. else xf.basis.z
		var speed := maxf(0., state.linear_velocity.dot(direction))
		var reach := 3. + speed * speed / 4.
		var safe := true
		for step in range(0, ceili(reach)+1, 2):
			var end: Vector3 = xf.origin + direction*(profile.length_m*.5+step)
			for side in [-.5,0.,.5]:
				if not Pilot.navigable(ocean, end+xf.basis.x*profile.beam_m*side, profile.minimum_spawn_depth_m):
					safe = false
					break
			if not safe:
				break
		if safe and _input.x < 0.:
			factor = maxf(.2, factor)
		elif not safe:
			factor = 0.
	_drive(state, factor, drag)


func _water_factor(clearance: float) -> float:
	var floor_factor := float(core_options.get("ship_shallow_floor", .6)) if core_options.get("ship_arcade", true) else 0.
	return lerpf(floor_factor, 1., smoothstep(0., 1., clearance))


func _drive_speed(speed: float, dt: float, shallow: float, drag: float, immersion: float) -> float:
	var arcade := bool(core_options.get("ship_arcade", true))
	var scale := float(core_options.get("ship_speed", 1.))
	var top: float = profile.max_speed_mps
	var length_m: float = profile.length_m
	# Small craft, harbor vessels, then ocean ships with a gentler slope.
	var seconds := minf(14., 3.6 + .18 * minf(length_m, 26.) + .035 * maxf(0., length_m - 26.))
	if arcade and (_brake or speed * _input.x < 0.):
		throttle = 0.
		var strength := float(core_options.get("ship_brake", 1.))
		var decel := top * scale * strength / seconds
		# End this step at rest before admitting opposite thrust.
		return move_toward(speed, 0., dt * maxf(decel, absf(speed) * strength if _brake else 0.))
	throttle = move_toward(throttle, 0. if _brake else _input.x, dt * (4. if arcade else 1.4))
	var drive: float = throttle * (profile.thrust_n if throttle >= 0. else profile.reverse_thrust_n)
	if profile.human_powered:
		_stroke = fmod(_stroke + dt * TAU * .8, TAU)
		var pulse := PI * maxf(0., sin(_stroke))
		drive *= lerpf(1., pulse, .5) if arcade else pulse
	else:
		drive *= immersion
	var normalized := speed / scale
	var resistance: float = (profile.forward_linear_drag_ns_m + profile.forward_quadratic_drag_ns2_m2 * absf(normalized)) * normalized * drag
	var power: float = drive * shallow * core_options.get("ship_thrust", 1.)
	if _brake:
		power = -speed * mass * .65
	if throttle == 0. and not _brake:
		resistance *= lerpf(1., .58, _heavy)
	var accel := (power - resistance) / mass
	if arcade and throttle != 0.:
		# Integral to 90% for the catalog drag curve (20% linear, 80% quadratic).
		# Scale net acceleration to preserve thrust/drag equilibrium.
		accel *= 1.58 * top / (seconds * profile.initial_acceleration_mps2) * core_options.get("ship_accel", 1.)
	return clampf(speed + accel * dt, -profile.reverse_speed_knots * .514444 * scale * shallow, top * scale * shallow)


# Scale both the rudder flow and the catalog cap. Leave ocean ships at 1x.
func agility() -> float:
	return lerpf(1.45 * core_options.get("ship_agility", 1.), 1., _heavy)


func yaw_limit() -> float:
	return deg_to_rad(profile.max_yaw_rate_deg_s) * agility()


# Local +X lifts the -Z bow. Positive yaw turns left, so +Z lowers port.
func running_trim(speed: float, yaw: float) -> Vector3:
	if speed <= 0. or not core_options.get("ship_planing", true):
		return Vector3.ZERO
	var drive := smoothstep(.4, maxf(1.5, profile.max_speed_mps * .85), speed)
	var turn := clampf(yaw / yaw_limit(), -1., 1.)
	var pitch := minf(deg_to_rad(3.2), .55 / profile.length_m)
	var bank: float = deg_to_rad(5.) * turn * core_options.get("ship_bank_scale", 1.)
	return Vector3(pitch, 0., bank) * drive * lerpf(1., .08, _heavy)


# Bias the existing righting spring against probe stiffness. Never rotate
# the visible hull independently of deck contacts, crew or boarding markers.
func _righting(xf: Transform3D, spin: Vector3, drag: float, speed: float) -> Vector3:
	var accel := xf.basis.y.cross(Vector3.UP) * xf.basis * 12. - (spin * xf.basis) * 4. * drag
	accel += running_trim(speed, spin.y) * 22.
	accel.y = 0.
	return accel


func _drive(state: PhysicsDirectBodyState3D, shallow: float, drag: float) -> void:
	var xf := state.transform
	var forward := Vector3(-xf.basis.z.x, 0., -xf.basis.z.z).normalized()
	var side := forward.cross(Vector3.UP)
	var speed := state.linear_velocity.dot(forward)
	var slip := state.linear_velocity.dot(side)
	var dt := state.step
	if pilot:
		# Pilot controls propulsion and yaw only. Keep probe lift, wave motion,
		# righting torque and physical contacts on the same body as player drive.
		state.linear_velocity = forward * pilot.speed * shallow + Vector3.UP * state.linear_velocity.y
		var spin := state.angular_velocity
		spin.y = pilot.yaw_rate
		state.angular_velocity = spin
		var restoring := _righting(xf, spin, drag, pilot.speed * shallow)
		state.apply_torque(xf.basis * (restoring * inertia))
		return
	var steering := float(core_options.get("ship_steering", 1.))
	var response := agility()
	rudder = move_toward(rudder, clampf(_input.y * steering, -1., 1.) * 35., dt * 60. * steering * response)
	var immersion := 0.
	if not profile.human_powered:
		for prop in propellers:
			var point := xf * prop
			immersion += clampf((ocean.get_water_height_at(point) - point.y) / maxf(.05, -prop.y), 0., 1.)
		immersion /= propellers.size()
	speed = _drive_speed(speed, dt, shallow, drag, immersion)
	if shallow <= 0.:
		speed = 0.
		slip = 0.
	else:
		var lateral: float = (profile.lateral_linear_drag_ns_m + profile.lateral_quadratic_drag_ns2_m2 * absf(slip)) * slip * drag
		state.apply_central_force(-side * lateral)
	state.linear_velocity = forward * speed + side * slip + Vector3.UP * state.linear_velocity.y

	# Rudder flow sets a signed target yaw. Azimuth thrusters also work at rest.
	var rate := yaw_limit()
	var flow: float = speed * response / profile.turning_radius_m
	if entry.id == "harbour_tug" and absf(speed) < 1.:
		flow = (.35 * rate) * (-1. if speed < -.05 else 1.)
	var cap := minf(absf(flow), rate) * shallow
	var target := signf(flow) * cap * rudder / 35.
	var omega := state.angular_velocity
	omega.y = clampf(omega.y, -cap, cap)
	state.angular_velocity = omega
	var accel := _righting(xf, omega, drag, speed)
	accel.y = (target - omega.y) * 3. * response
	state.apply_torque(xf.basis * (accel * inertia))


func boarding_distance(local: Vector3) -> float:
	var p := Vector2(local.x, local.z)
	var best := INF
	for point in boarding:
		best = minf(best, p.distance_to(Vector2(point.water.x, point.water.z)))
	for section in outline:
		if Geometry2D.is_point_in_polygon(p, section):
			return 0.
		for i in range(1, section.size()):
			best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, section[i-1], section[i])))
	return best


func nearest_points(local: Vector3) -> Array:
	var points := boarding.duplicate()
	points.sort_custom(func(a, b): return local.distance_squared_to(a.water) < local.distance_squared_to(b.water))
	return points


func water_exit(local: Vector3) -> Vector3:
	var p: Vector3 = nearest_points(local)[0].water
	if absf(p.x) < .1:
		p.z = maxf(p.z + .8, profile.length_m * .5 + .6)
	else:
		p.x = signf(p.x) * maxf(absf(p.x) + .8, profile.beam_m * .5 + .6)
	var world := to_global(p)
	world.y = ocean.get_water_height_at(world) - 1.18
	return world


func landing(local: Vector3, actor: Node3D, at_helm: bool, captain_only := false) -> Dictionary:
	var candidates: Array[Vector3] = []
	if at_helm:
		candidates.append_array(exits)
	if not captain_only:
		for point in nearest_points(local):
			candidates.append(point.floor)
			# Narrow boats can have benches directly across a boarding marker.
			if not at_helm:
				for radius in [.35, .7, 1.05]:
					for i in 8:
						candidates.append(point.floor + Vector3.RIGHT.rotated(Vector3.UP, i * PI/4.) * radius)
		if not at_helm:
			candidates.append_array(exits)
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 1 | 2
	query.exclude = [get_rid(), actor.get_rid()] if actor is CollisionObject3D else [get_rid()]
	var capsule := CapsuleShape3D.new()
	query.shape = capsule
	for candidate in candidates:
		var pos := to_global(candidate)
		var ray := PhysicsRayQueryParameters3D.create(pos + Vector3.UP*.32, pos - Vector3.UP*.36, 1, query.exclude)
		var hit := space.intersect_ray(ray)
		if hit.get("collider") != deck or hit.normal.y < .72:
			continue
		pos = hit.position + Vector3.UP*.025
		var crouch: bool = candidate in exits and not entry.helm.standing_at_helm and not captain_only
		capsule.radius = .26 if crouch else .30
		capsule.height = .94 if crouch else 1.64
		query.transform = Transform3D(Basis.IDENTITY, pos + Vector3.UP * (capsule.height*.5 + .02))
		if space.intersect_shape(query, 1).is_empty():
			return {"local": to_local(pos), "crouch": crouch}
	return {}


func remove_captain() -> void:
	if not is_instance_valid(captain):
		return
	var npc := captain
	captain = null
	var spot := landing(helm, npc, true, true)
	if npc.get_parent() == self or npc.get_parent() == deck:
		npc.reparent(get_parent())
	npc.global_position = water_exit(helm) if spot.is_empty() else to_global(spot.local)
	if npc is CharacterBody3D:
		npc.velocity = Vector3.ZERO
	npc.reset_physics_interpolation()


func _physics_process(_delta: float) -> void:
	if berth != "" and visible:
		var system := get_parent() as VehicleSystem
		if system and system.player:
			# Include the entire vessel, plus a hysteresis band on the way out.
			var radius: float = core_options.get("ship_deck_distance", 1000.) + profile.length_m
			if not deck_dormant:
				radius += 50.
			_set_deck_dormant(not captain and not occupied and
				system.player.global_position.distance_squared_to(global_position) > radius * radius)
		global_position.y = ocean.get_water_height_at(global_position)
