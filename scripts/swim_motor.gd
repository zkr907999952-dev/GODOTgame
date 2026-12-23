extends RefCounted

# Capsule origin is at the feet. The baked poses put the neck at 1.22 m.
const DRAFT := 1.18
var active := false
var diving := false
var surface := 0.0
var floor_y := 0.0
var descend := false
var climbing := false


func reset(loco) -> void:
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
	surface = ocean.get_water_level_at(p.x, p.z) - DRAFT
	floor_y = ocean.get_seabed_height_at(p.x, p.z)
	return climbing or ocean.get_submersion_depth(p) >= (0.87 if active else 1.05)


# With 20 m/s² gravity this clears the 1.18 m draft plus a low ledge.
func launch_velocity(stick: Vector2, yaw: float) -> Vector3:
	var horizontal := Vector3(stick.x, 0., stick.y).rotated(Vector3.UP, yaw)
	return Vector3.UP * 9.2 + horizontal * (4.2 if stick.y < 0. else 3.)


func steer(body: CharacterBody3D, loco, wish: Vector3, fast: bool, delta: float) -> void:
	var moving := wish.length_squared() > .0025
	var clip := "swimTread"
	if moving:
		clip = "swimFreestyle" if fast and not diving else "swimBreast"
	var target := wish * (3.3 if fast and not diving else 2.05)
	var p := body.global_position
	if not diving:
		target.y = clampf((surface - p.y) * 9., -2., 2.)
	elif descend:
		if p.y <= surface - .72:
			descend = false
		else:
			target.y = minf(target.y, -1.45)
	# The city's original sand mesh ends in a submerged lip above the
	# procedural basin. Lift only toward a walkable shelf below the waves.
	climbing = false
	var flat := Vector3(wish.x, 0., wish.z)
	if flat.length_squared() > .01 and (floor_y > surface - 1.5 or body.is_on_wall()):
		var ahead := p + flat.normalized() * .46
		ahead.y = surface + DRAFT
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
