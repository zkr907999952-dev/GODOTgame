extends RefCounted

# Capsule origin is at the feet. The baked poses put the neck at 1.22 m.
const DRAFT := 1.18
var options: Dictionary = {}
var active := false
var diving := false
var surface := 0.0
var floor_y := 0.0
var descend := false
var climbing := false
var camera_lift := 0.
const BOUNDS := preload("res://scripts/ocean_water_system.gd").BOUNDS
var last_safe := Vector2.ZERO


func reset(loco) -> void:
	camera_lift = 0.
	climbing = false
	active = false
	diving = false
	descend = false
	if loco:
		loco.set_swim("", 0.0)


func probe(actor, game) -> bool:
	if game.get("current_map") != "city":
		return false
	var ocean = actor.get_tree().get_first_node_in_group("ocean_water")
	var p: Vector3 = actor.global_position
	if not ocean or not ocean.is_visible_in_tree() or not ocean.is_in_water_bounds(p.x, p.z):
		return false
	# The horizon disc has no collision. Recover a swimmer pushed past
	# the final row of bed triangles by a vehicle or a teleport.
	var xz := Vector2(p.x,p.z)
	if BOUNDS.has_point(xz):
		last_safe = xz
	else:
		if not active:
			last_safe = xz.clamp(BOUNDS.position+Vector2.ONE, BOUNDS.end-Vector2.ONE)
		p.x = last_safe.x
		p.z = last_safe.y
		actor.global_position = p
	surface = ocean.get_water_level_at(p.x, p.z) - float(options.get("swim_surface_draft", DRAFT))
	floor_y = ocean.get_seabed_height_at(p.x, p.z)
	var entry_depth: float = options.get("swim_entry_depth", 1.05)
	return (climbing and options.get("swim_climb_shore", true)) or ocean.get_submersion_depth(p) >= (entry_depth - 0.18 if active else entry_depth)


# With 20 m/s² gravity this clears the 1.18 m draft plus a low ledge.
func launch_velocity(stick: Vector2, yaw: float) -> Vector3:
	var horizontal := Vector3(stick.x, 0., stick.y).rotated(Vector3.UP, yaw)
	return Vector3.UP * float(options.get("swim_leap_speed", 9.2)) + horizontal * (4.2 if stick.y < 0. else 3.)


func steer(body: CharacterBody3D, loco, wish: Vector3, fast: bool, delta: float) -> void:
	# Release over several ticks on a falling wave or when diving.
	camera_lift *= exp(-16. * delta)
	fast = fast and options.get("swim_freestyle", true)
	var moving := wish.length_squared() > .0025
	var clip := "swimTread"
	if moving:
		clip = "swimFreestyle" if fast and not diving else "swimBreast"
	var target := wish * float(options.get("swim_fast_speed", 3.3) if fast and not diving else options.get("swim_speed", 2.05))
	var p := body.global_position
	var inner := BOUNDS.grow(-20.)
	var edge := Vector2(p.x,p.z)
	var inward := (edge.clamp(inner.position,inner.end)-edge)/20.
	target.x = target.x*(1.-absf(inward.x)) + inward.x
	target.z = target.z*(1.-absf(inward.y)) + inward.y
	if not diving:
		target.y = clampf((surface - p.y) * float(options.get("swim_buoyancy", 9.)), -2., 2.)
	elif descend:
		if p.y <= surface - .72:
			descend = false
		else:
			target.y = minf(target.y, -1.45)
	# The city's original sand mesh ends in a submerged lip above the
	# procedural basin. Lift only toward a walkable shelf below the waves.
	climbing = false
	var flat := Vector3(wish.x, 0., wish.z)
	if options.get("swim_climb_shore", true) and flat.length_squared() > .01 and (floor_y > surface - 1.5 or body.is_on_wall()):
		var ahead := p + flat.normalized() * .46
		ahead.y = surface + float(options.get("swim_surface_draft", DRAFT))
		var ray := PhysicsRayQueryParameters3D.create(ahead, ahead - Vector3.UP * 1.45, 1)
		var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and hit.normal.y > .72 and hit.position.y > p.y + .01:
			climbing = true
			target.y = clampf((hit.position.y + .06 - p.y) * 10., .45, 2.5)
	body.velocity = body.velocity.lerp(target, 1. - exp(-12. * delta))
	# Follow the rising ramp even during a downward stroke.
	var clearance := .12 if diving and floor_y < surface - .2 else .005
	body.velocity.y = maxf(body.velocity.y, minf(2., (floor_y + clearance - p.y) / delta))
	var pitch := 0.
	if diving and moving:
		var v := body.velocity
		pitch = clampf(atan2(v.y, Vector2(v.x, v.z).length()), -1.05, 1.05)
	loco.set_swim(clip, lerpf(loco.swim_pitch, pitch, 1. - exp(-7. * delta)))


# Sample the actual projection, including portrait aspect and camera pan.
func eye_lift(cam: Camera3D, ocean) -> float:
	if not active or not ocean:
		return 0.
	if diving:
		return camera_lift
	var eye := cam.global_position
	var floor_height: float = ocean.get_water_height_at(eye)
	for offset in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		floor_height = maxf(floor_height, ocean.get_water_height_at(eye + offset * .22))
	var size := cam.get_viewport().get_visible_rect().size
	for uv in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE, Vector2(.5, 1.)]:
		var point := cam.project_position(size * uv, cam.near)
		floor_height = maxf(floor_height, ocean.get_water_height_at(point) + eye.y - point.y)
	# The sampled height now includes the displaced triangles even on the coarse grid.
	if not Rect2(ocean.ORIGIN, Vector2(ocean.CITY)*ocean.STEP).grow(-.4).has_point(Vector2(eye.x,eye.z)):
		floor_height = maxf(floor_height, ocean.outer_mesh_height(eye) + cam.near * 1.6)
	camera_lift = maxf(camera_lift, floor_height + .045 - eye.y)
	return camera_lift
