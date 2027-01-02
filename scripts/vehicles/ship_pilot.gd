extends RefCounted

const Spawn := preload("ship_spawn.gd")
const DECISION_STEP := .2
const WAIT := 9.
var lane: Dictionary
var target: int
var direction := -1
var wait := 0.
var far := true
var speed := 0.
var yaw_rate := 0.
var _desired := Vector3.ZERO
var _cruise := 0.
var _decision := 0.
var _level := 0.
var _best := INF
var _stalled := 0.


func _init(route: Dictionary, next: int) -> void:
	lane = route
	target = next


static func navigable(water: Node3D, point: Vector3, depth: float) -> bool:
	# Plan against the live tide with a wave reserve, independent of crests.
	return Spawn.zone_at(point) != 0 and not water.city_pools.at(point.x, point.z) and (
		water.live_sea_level - water.get_seabed_height_at(point.x, point.z) >= depth + Spawn.RESERVE)


func board_captain(ship: Node3D, factory: RefCounted, slot: int) -> void:
	var sex := "male" if slot % 2 == 0 else "female"
	var look: Dictionary = factory.build_appearance(210 + slot, sex, "worker", {})
	var rig: Node3D = factory.build_standin(sex + "_worker_mid", look)
	ship.captain = rig
	rig.name = "Captain"
	rig.rotation.y = PI
	rig.position += ship.helm
	ship.add_child(rig)
	var anim := AnimationPlayer.new()
	anim.name = "Locomotion"
	anim.add_animation_library("", preload("res://assets/npc/anim/npc_loco.res"))
	rig.add_child(anim)
	anim.play("idle")
	anim.seek(.35, true)
	anim.pause()


func relinquish(ship: Node3D) -> void:
	# Keep the displaced crew member on deck, clear of the driver and exit.
	var crew: Node3D = ship.captain
	ship.captain = null
	ship.pilot = null
	ship.is_default = false
	ship.freeze = false
	ship._set_deck_dormant(false)
	crew.position += ship.nearest_points(ship.helm).back().floor - ship.helm
	var anim: AnimationPlayer = crew.get_node("Locomotion")
	anim.add_animation_library("life", preload("res://assets/npc/anim/npc_life.res"))
	anim.play("life/scared")
	anim.seek(.22, true)
	anim.pause()


func _switch(ship: Node3D, distant: bool) -> void:
	far = distant
	ship.freeze = far
	ship.collision_mask = 0 if far else 1
	ship._set_deck_dormant(far)
	var anim: AnimationPlayer = ship.captain.get_node("Locomotion")
	_decision = 0.
	if far:
		anim.pause()
		speed = maxf(0., -ship.global_basis.z.dot(ship.linear_velocity))
	else:
		anim.play()
		for probe in ship.probes:
			probe.erase("level")
		ship.linear_velocity = -ship.global_basis.z.slide(Vector3.UP).normalized() * speed
		ship.angular_velocity = Vector3.UP * yaw_rate


func tick(ship: Node3D, system: Node, dt: float) -> void:
	var radius := float(system.core_options.get("ship_route_distance", 120.)) + (0. if far else 15.)
	# Switch before the bow of a large player ship reaches the follower.
	if is_instance_of(system.occupied, system.Ship):
		radius += system.occupied.profile.length_m * .5
	var distant := ship.global_position.distance_squared_to(system.player.global_position) > radius * radius
	if distant != far:
		_switch(ship, distant)
	wait = maxf(0., wait - dt) if system.core_options.get("ship_route_dock", true) else 0.
	_decision -= dt
	if _decision <= 0.:
		_decision += DECISION_STEP
		_plan(ship, system)
		if far:
			_level = ship.ocean.get_water_height_at(ship.global_position)
	var forward := -ship.global_basis.z.slide(Vector3.UP).normalized()
	var angle := forward.signed_angle_to(_desired, Vector3.UP)
	var rate: float = ship.yaw_limit()
	yaw_rate = clampf(angle / dt, -rate, rate) if wait <= 0. else 0.
	var requested := _cruise * smoothstep(.15, .94, cos(angle)) if wait <= 0. else 0.
	speed = move_toward(speed, requested, dt * (4. if requested < speed else 1.7))
	if far:
		var upright := Basis(Vector3.UP, atan2(-forward.x, -forward.z) + yaw_rate * dt)
		var pose := ship.global_transform
		var target_basis := upright * Basis.from_euler(ship.running_trim(speed, yaw_rate))
		pose.basis = pose.basis.rotated(Vector3.UP, yaw_rate * dt).slerp(target_basis, minf(1., dt * 3.))
		pose.origin -= upright.z * speed * dt
		pose.origin.y = lerpf(pose.origin.y, _level, minf(1., dt * 5.))
		ship.global_transform = pose


func _advance(index: int) -> void:
	target = index
	_stalled = 0.
	_best = INF


func _plan(ship: Node3D, system: Node) -> void:
	var points: PackedVector3Array = lane.points
	var p := ship.global_position
	var distance := (points[target] - p).slide(Vector3.UP).length()
	var terminal := target == 0 or target == points.size() - 1
	if wait <= 0.:
		if distance < (1.6 if terminal else 6.):
			if terminal:
				direction *= -1
				if target == 0 and system.core_options.get("ship_route_dock", true):
					wait = WAIT
			_advance(target + direction)
		elif distance < _best - .4:
			_best = distance
			_stalled = 0.
		else:
			_stalled += DECISION_STEP
			# An occupied approach or a grounded peer must not trap a queue.
			if _stalled > 5. + PI / ship.yaw_limit():
				direction *= -1
				_advance(target + direction)
	var delta := (points[target] - p).slide(Vector3.UP)
	_desired = delta.normalized()
	_cruise = minf(8., ship.profile.max_speed_mps * .78) * system.core_options.get("ship_route_speed", 1.)
	if target == 0 or target == points.size()-1:
		_cruise = minf(_cruise, sqrt(4. * delta.length()))
	if wait > 0.:
		_cruise = 0.
		return
	_avoid(ship, system, p)
	# Check the actual heading as well as the detour before accelerating.
	var ahead := -ship.global_basis.z.slide(Vector3.UP).normalized()
	var reach: float = ship.profile.length_m * .5 + 3. + speed * speed / 8.
	for heading in [_desired, ahead]:
		var side: Vector3 = heading.cross(Vector3.UP) * ship.profile.beam_m * .5
		for step in range(1, ceili(reach) + 1):
			for offset in [Vector3.ZERO, side, -side]:
				if not navigable(ship.ocean, p + heading * step + offset, ship.profile.minimum_spawn_depth_m):
					_cruise = 0.
					_desired = delta.normalized()
					return


func _avoid(ship: Node3D, system: Node, p: Vector3) -> void:
	var radius := float(ship.profile.length_m) * .5
	var scale := float(system.core_options.get("ship_route_avoid", 1.))
	var obstacles := []
	for peer in system.vehicles:
		if peer == ship or not is_instance_valid(peer) or not peer.visible or not is_instance_of(peer, system.Ship):
			continue
		# Nearest point on the keel, so even an ocean liner has usable ends.
		var along: Vector3 = peer.global_basis.z.slide(Vector3.UP).normalized()
		var half := float(peer.profile.length_m - peer.profile.beam_m) * .5
		var offset: Vector3 = (peer.global_position - p).slide(Vector3.UP)
		offset -= along * clampf(offset.dot(along), -half, half)
		if offset.length_squared() > 10000.:
			continue
		var velocity: Vector3 = -along * peer.pilot.speed if peer.pilot else peer.linear_velocity
		obstacles.append([offset, velocity.slide(Vector3.UP), peer.profile.beam_m * .5])
	if not far:
		if system.player.is_swimming():
			obstacles.append([(system.player.global_position-p).slide(Vector3.UP), system.player.velocity.slide(Vector3.UP), .8])
		for agent in system.game.npc_spawner.agents:
			if agent.swimmer and agent.visible:
				obstacles.append([(agent.global_position-p).slide(Vector3.UP), agent.velocity.slide(Vector3.UP), .8])
	var closest := INF
	var steer := _desired
	for obstacle in obstacles:
		var offset: Vector3 = obstacle[0]
		var clearance := (radius + float(obstacle[2])) * maxf(1., scale) + 3. * scale
		var relative: Vector3 = _desired * maxf(speed, _cruise) - obstacle[1]
		var closing := offset.dot(relative)
		if closing <= 0. or offset.length_squared() >= closest:
			continue
		var time := clampf(closing / maxf(.01, relative.length_squared()), 0., 4. * scale)
		if (offset - relative * time).length() > clearance:
			continue
		closest = offset.length_squared()
		var side := _desired.cross(Vector3.UP)
		# In a head-on encounter both helms choose starboard.
		var sign_side := -1. if offset.dot(side) > .5 else 1.
		steer = (_desired * .45 + side * sign_side).normalized()
		_cruise = minf(_cruise, maxf(.75, (sqrt(closest) - clearance) * .45))
	_desired = steer
