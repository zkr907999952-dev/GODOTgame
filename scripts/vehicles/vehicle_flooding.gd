extends RefCounted
## Shared by ground vehicles, ships and aircraft. Jolt still resolves hull contacts.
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
var age := 0.
var _support_time := 0.
var _footprint := Vector2.ONE
var _bottom_contacts := 0
var _bed_up := Vector3.UP


func recyclable(options: Dictionary, pos: Vector3, player: Vector3, camera: Vector3, radius := 0.) -> bool:
	if not settled or not options.get("vehicle_wreck_recycle", true) or age <= options.get("vehicle_wreck_timeout", 120.):
		return false
	var limit: float = options.get("vehicle_wreck_distance", 150.) + radius
	return pos.distance_squared_to(player) > limit*limit and pos.distance_squared_to(camera) > limit*limit


func _supported(body: RigidBody3D, ocean: Node3D) -> bool:
	if absf(body.linear_velocity.y) > .16:
		return false
	var count := 0
	for offset in [Vector2.ZERO, Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		var q: Vector2 = offset * _footprint
		var p := body.global_transform * Vector3(q.x, -_clearance, q.y)
		var gap: float = p.y - ocean.get_seabed_height_at(p.x, p.z)
		if absf(gap) < .35:
			count += 1
	return count >= 2 or _bottom_contacts >= 2


func _resume(body: RigidBody3D) -> void:
	active = false
	progress = 0.
	_bubble_time = 0.
	body.custom_integrator = false
	body.can_sleep = not body.occupied


func tick(body: RigidBody3D, ocean: Node3D, dt: float, fx: bool, ship := false) -> void:
	if settled:
		age += dt
		return
	if not wrecked and not body.core_options.get("vehicle_water_sinking", true):
		if active:
			_resume(body)
		return
	var pos := body.global_position
	# Anchored vessels and ordinary wave motion must never trigger flooding.
	if ship and not active and (body.freeze or pos.y > ocean.live_sea_level - 2.):
		return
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
		if ship and surface - pos.y < maxf(2., body.profile.draft_m + 1.):
			return
		active = true
		_draft = -.12 if plane else .43
		if ship:
			_clearance = body.profile.draft_m
			_footprint = Vector2(body.profile.beam_m*.25, body.profile.length_m*.24)
			_draft = surface - pos.y
		else:
			_clearance = maxf(.05, body.spawn_lift())
			if body.visuals:
				_footprint = Vector2(body.visuals.half_w*.55, body.visuals.half_l*.5)
		_inverted = body.global_basis.y.y < 0.
		body.freeze = false
		body.can_sleep = false
		body.sleeping = false
		body.custom_integrator = true
		if fx:
			ocean.spawn_splash(pos, clampf(1. + body.linear_velocity.length() * .06, 1., 2.), "vehicle")
		body.linear_velocity = body.linear_velocity.limit_length(8.)
		body.angular_velocity = body.angular_velocity.limit_length(1.)
		if ship:
			body.set_driver_input(0.,0.,true)
			body._set_deck_dormant(false)
			body.collision_mask = 1
			if body.pilot:
				body.pilot.relinquish(body)
		else:
			body.stop_water_engine()
	# A shore impact can carry the body back out during the initial drift.
	if not wrecked and surface - _bed < .35:
		_resume(body)
		return
	var extra := clampf(surface - pos.y - 1., 0., 1.)
	var rate := (1.7 if _inverted else 1.) + .5 * extra
	progress = minf(1., progress + dt * rate / float(body.core_options.get("vehicle_flood_seconds", 7.)))
	wrecked = progress >= 1.
	# The normal landing gear uses suspension rays, which are inactive
	# under custom integration. Follow the bed tangent on final approach.
	if wrecked and pos.y - _clearance - _bed < 3.:
		var r := clampf(_footprint.x, .5, 3.)
		var dx: float = ocean.get_seabed_height_at(pos.x-r,pos.z) - ocean.get_seabed_height_at(pos.x+r,pos.z)
		var dz: float = ocean.get_seabed_height_at(pos.x,pos.z-r) - ocean.get_seabed_height_at(pos.x,pos.z+r)
		_bed_up = Vector3(dx,2.*r,dz).normalized()
	else:
		_bed_up = Vector3.UP
	_support_time = _support_time + dt if wrecked and _supported(body, ocean) else 0.
	if _support_time >= .5:
		settled = true
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.freeze = true
		return
	_bubble_time -= dt


func integrate(state: PhysicsDirectBodyState3D) -> void:
	_bottom_contacts = 0
	for i in state.get_contact_count():
		if state.get_contact_local_normal(i).y > .55 and state.get_contact_collider_object(i) is StaticBody3D:
			var collider := state.get_contact_collider_object(i) as StaticBody3D
			if collider.get_parent().name != "Seabed":
				continue
			_bottom_contacts += 1
	var dt := state.step
	var xf := state.transform
	var fade := smoothstep(.25, 1., progress)
	var target := surface - _draft - .9 * fade
	var buoyancy := clampf((target - xf.origin.y) * 3., -1.5, 2.)
	var descent := lerpf(buoyancy, -1.45, smoothstep(.6, 1., progress))
	if wrecked and not _inverted and _bed_up.y > .55:
		var support_y := _bed + _clearance / _bed_up.y
		descent = maxf(descent, minf(1., (support_y-xf.origin.y)*5.))
	var velocity := state.linear_velocity
	velocity.y = lerpf(clampf(velocity.y, -1.8, 1.8), descent, 1. - exp(-6. * dt))
	velocity.x *= exp(-2.6 * dt)
	velocity.z *= exp(-2.6 * dt)
	state.linear_velocity = velocity
	# Trim nose down while filling, flatten as the wheels approach the bottom.
	var trim := .32 * fade * smoothstep(.0, 2., xf.origin.y - _bed - _clearance)
	var up := xf.basis.y * (-1. if _inverted else 1.)
	var error := up.cross(_bed_up) - xf.basis.x * trim
	state.angular_velocity = state.angular_velocity.lerp(error * 2., 1. - exp(-4. * dt))


func emit_bubbles(body: RigidBody3D, pool) -> void:
	if _bubble_time > 0. or settled or surface - body.global_position.y > 35.:
		return
	_bubble_time = .08
	var pos := body.global_position + Vector3(randf_range(-.85,.85), 0., randf_range(-.8,.8))
	pos.y = minf(surface - .45, pos.y + .2)
	var size := randf_range(.08, .19)
	pool.put(pos, Basis.IDENTITY.scaled(Vector3.ONE * size), Vector3(0., .9, 0.), minf(3., (surface - pos.y) / .9))
