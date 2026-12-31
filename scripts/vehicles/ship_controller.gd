extends RigidBody3D

const KIND := "ship"
const Spawn := preload("ship_spawn.gd")
var vehicle_id := ""
var spawn_map := "city"
var is_default := false
var is_menu_spawned := true
var occupied := false
var core_options: Dictionary
var entry: Dictionary
var profile: Dictionary
var ocean: Node3D
var helm: Vector3
var probes: Array
var propellers: Array[Vector3] = []
var density: float
var throttle := 0.
var rudder := 0.
var _input := Vector2.ZERO
var _brake := false
var _stroke := 0.


static func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func setup(data: Dictionary, water: Node3D, options: Dictionary) -> void:
	entry = data
	ocean = water
	core_options = options
	Spawn.load_grid()
	var ship: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(entry.ship_data))
	profile = ship.physics
	helm = _vec(ship.helm.driver_floor)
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
	linear_damp_mode = DAMP_MODE_REPLACE
	angular_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.
	angular_damp = 0.
	var collision: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(entry.collision_data))
	for part in collision.shapes:
		if part.category != "hull" or part.lod != "far":
			continue
		var points := PackedVector3Array()
		for point in part.points:
			points.append(_vec(point))
		var hull := ConvexPolygonShape3D.new()
		hull.points = points
		var node := CollisionShape3D.new()
		node.shape = hull
		node.name = part.name
		add_child(node)
	add_child(preload("ship_catalog.gd").instantiate_visual(entry))


func cockpit_offset() -> Vector3:
	return _vec(entry.helm.driver_seat) + Vector3.UP * .72


func on_enter() -> void:
	occupied = true


func on_exit() -> void:
	occupied = false
	set_driver_input(0., 0., false)


func set_driver_input(power: float, steer: float, brake: bool) -> void:
	_input = Vector2(clampf(power, -1., 1.), clampf(steer, -1., 1.))
	_brake = brake


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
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
	_drive(state, smoothstep(0., 1., clearance), drag)


func _drive(state: PhysicsDirectBodyState3D, shallow: float, drag: float) -> void:
	var xf := state.transform
	var forward := Vector3(-xf.basis.z.x, 0., -xf.basis.z.z).normalized()
	var side := forward.cross(Vector3.UP)
	var speed := state.linear_velocity.dot(forward)
	var slip := state.linear_velocity.dot(side)
	var dt := state.step
	throttle = move_toward(throttle, 0. if _brake else _input.x, dt * 1.4)
	var steering := float(core_options.get("ship_steering", 1.))
	rudder = move_toward(rudder, clampf(_input.y * steering, -1., 1.) * 35., dt * 60. * steering)
	var drive: float = throttle * (profile.thrust_n if throttle >= 0. else profile.reverse_thrust_n)
	if profile.human_powered:
		_stroke = fmod(_stroke + dt * TAU * .8, TAU)
		drive *= PI * maxf(0., sin(_stroke))
	else:
		var immersion := 0.
		for prop in propellers:
			var point := xf * prop
			immersion += clampf((ocean.get_water_height_at(point) - point.y) / maxf(.05, -prop.y), 0., 1.)
		drive *= immersion / propellers.size()
	var scale := float(core_options.get("ship_speed", 1.))
	var limit: float = (profile.max_speed_mps if speed >= 0. else profile.reverse_speed_knots * .514444) * scale * shallow
	# Evaluate the drag curve at normalized speed so its equilibrium scales too.
	var normalized := speed / scale
	var resistance: float = (profile.forward_linear_drag_ns_m + profile.forward_quadratic_drag_ns2_m2 * absf(normalized)) * normalized * drag
	var lateral: float = (profile.lateral_linear_drag_ns_m + profile.lateral_quadratic_drag_ns2_m2 * absf(slip)) * slip * drag
	var power: float = drive * shallow * core_options.get("ship_thrust", 1.)
	if _brake:
		power = -speed * mass * .65
	if shallow <= 0.:
		speed = 0.
		slip = 0.
	else:
		state.apply_central_force(forward * (power - resistance) - side * lateral)
	speed = clampf(speed, -limit, limit)
	state.linear_velocity = forward * speed + side * slip + Vector3.UP * state.linear_velocity.y

	# Rudder flow sets a signed target yaw. Azimuth thrusters also work at rest.
	var rate := deg_to_rad(profile.max_yaw_rate_deg_s)
	var flow: float = speed / profile.turning_radius_m
	if entry.id == "harbour_tug" and absf(speed) < 1.:
		flow = (.35 * rate) * (-1. if speed < -.05 else 1.)
	var cap := minf(absf(flow), rate) * shallow
	var target := signf(flow) * cap * rudder / 35.
	var omega := state.angular_velocity
	omega.y = clampf(omega.y, -cap, cap)
	state.angular_velocity = omega
	var local_spin := omega * xf.basis
	var righting := xf.basis.y.cross(Vector3.UP) * xf.basis
	var accel := righting * 12. - local_spin * 4. * drag
	accel.y = (target - omega.y) * 3.
	state.apply_torque(xf.basis * (accel * inertia))
