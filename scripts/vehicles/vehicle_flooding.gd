extends RefCounted
## Shared by ground vehicles and aircraft. Jolt still resolves hull contacts.
const MIN_DEPTH := .8
var active := false
var progress := 0.
var wrecked := false
var settled := false
var surface := 0.
var _draft := 0.
var _clearance := 0.
var _bed := 0.
var _bubble_time := 0.
var _inverted := false


func _resume(body: RigidBody3D) -> void:
	active = false
	progress = 0.
	_bubble_time = 0.
	body.custom_integrator = false
	body.can_sleep = not body.occupied


func tick(body: RigidBody3D, ocean: Node3D, dt: float, fx: bool) -> void:
	if settled:
		return
	if not wrecked and not body.core_options.get("vehicle_water_sinking", true):
		if active:
			_resume(body)
		return
	var pos := body.global_position
	# Stagger parked spawns. Moving bodies always sample, even after early exit.
	if not active and body.freeze and (Engine.get_physics_frames() + body.get_instance_id()) % 12 != 0:
		return
	surface = ocean.get_water_height_at(pos)
	if not active and pos.y > surface + .55:
		return
	_bed = ocean.get_seabed_height_at(pos.x, pos.z)
	if not active:
		if surface - _bed < MIN_DEPTH:
			return
		var plane := body is PlaneController
		var probe := pos - Vector3.UP * (.65 if plane else 0.)
		if ocean.get_submersion_depth(probe) < (.2 if plane else .15):
			return
		active = true
		_draft = -.12 if plane else .43
		_clearance = maxf(.05, body.spawn_lift())
		_inverted = body.global_basis.y.y < 0.
		body.freeze = false
		body.can_sleep = false
		body.sleeping = false
		body.custom_integrator = true
		if fx:
			ocean.spawn_splash(pos, clampf(1. + body.linear_velocity.length() * .06, 1., 2.), "vehicle")
		body.linear_velocity = body.linear_velocity.limit_length(8.)
		body.angular_velocity = body.angular_velocity.limit_length(1.)
		body.stop_water_engine()
	# A shore impact can carry the body back out during the initial drift.
	if not wrecked and surface - _bed < .35:
		_resume(body)
		return
	var extra := clampf(surface - pos.y - 1., 0., 1.)
	var rate := (1.7 if _inverted else 1.) + .5 * extra
	progress = minf(1., progress + dt * rate / float(body.core_options.get("vehicle_flood_seconds", 7.)))
	wrecked = progress >= 1.
	var resting := body.get_contact_count() > 0 and absf(body.linear_velocity.y) < .12
	if wrecked and (pos.y <= _bed + _clearance + .04 or resting):
		settled = true
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.freeze = true
		return
	_bubble_time -= dt


func integrate(state: PhysicsDirectBodyState3D) -> void:
	var dt := state.step
	var xf := state.transform
	var fade := smoothstep(.25, 1., progress)
	var target := surface - _draft - .9 * fade
	var buoyancy := clampf((target - xf.origin.y) * 3., -1.5, 2.)
	var descent := lerpf(buoyancy, -1.45, smoothstep(.6, 1., progress))
	var velocity := state.linear_velocity
	velocity.y = lerpf(clampf(velocity.y, -1.8, 1.8), descent, 1. - exp(-6. * dt))
	velocity.x *= exp(-2.6 * dt)
	velocity.z *= exp(-2.6 * dt)
	state.linear_velocity = velocity
	# Trim nose down while filling, flatten as the wheels approach the bottom.
	var trim := .32 * fade * smoothstep(.0, 2., xf.origin.y - _bed - _clearance)
	var up := xf.basis.y * (-1. if _inverted else 1.)
	var error := up.cross(Vector3.UP) - xf.basis.x * trim
	state.angular_velocity = state.angular_velocity.lerp(error * 2., 1. - exp(-4. * dt))


func emit_bubbles(body: RigidBody3D, pool) -> void:
	if _bubble_time > 0. or settled:
		return
	_bubble_time = .08
	var pos := body.global_position + Vector3(randf_range(-.85,.85), 0., randf_range(-.8,.8))
	pos.y = minf(surface - .45, pos.y + .2)
	var size := randf_range(.08, .19)
	pool.put(pos, Basis.IDENTITY.scaled(Vector3.ONE * size), Vector3(0., .9, 0.), minf(3., (surface - pos.y) / .9))
