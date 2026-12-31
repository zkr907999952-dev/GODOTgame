extends RefCounted

# Physics always uses the current hull. Only the camera/body sample the render clock.
const Ship := preload("ship_controller.gd")
var car: RigidBody3D
var local := Vector3.ZERO
var previous := Vector3.ZERO
var frame := Transform3D.IDENTITY
var point_speed := Vector3.ZERO
var animating := false
var deck_at_contact := 0.


static func eligible(body) -> bool:
	return body is CarController and (not body.fleet or not body.visuals.baked.walkable.is_empty())


func speed_at(point: Vector3) -> Vector3:
	var center := car.to_global(car.center_of_mass)
	return car.linear_velocity + car.angular_velocity.cross(point - center)


func attach(body: RigidBody3D, pos: Vector3, action: bool) -> void:
	var changed := car != body
	car = body
	frame = car.global_transform
	local = car.to_local(pos)
	deck_at_contact = car.deck_height if car is CarController else 0.
	if changed:
		previous = local
		car.get_global_transform_interpolated()
	point_speed = speed_at(pos)
	animating = action


func aboard() -> bool:
	return is_instance_valid(car) and car is Ship and car.visible and not car.is_queued_for_deletion()


func carry(options: Dictionary) -> bool:
	return options.get("ship_carry" if aboard() else "roof_carry", true)


func depart(p, options: Dictionary) -> void:
	if aboard():
		leave(p, options.get("ship_inherit", true), options.get("ship_leave_scale", 1.))
	else:
		leave(p, options.get("roof_inherit", true))


func leave(p, inherit: bool, scale := 1.) -> void:
	if is_instance_valid(car) and inherit:
		p.velocity += speed_at(car.to_global(local)) * scale
	car = null
	animating = false


func current(pos: Vector3) -> bool:
	return is_instance_valid(car) and car.is_inside_tree() and pos.distance_squared_to(frame * local) <= .0001


func restore(p, options: Dictionary, dt: float) -> void:
	if not current(p.global_position) or not car.visible or car.is_queued_for_deletion():
		leave(p,false)
		return
	previous = local
	if aboard():
		if carry(options):
			p.global_position = car.to_global(local)
	elif carry(options):
		local.y += car.deck_height - deck_at_contact
		deck_at_contact = car.deck_height
		p.global_position = car.to_global(local)
		var threshold := float(options.get("roof_slide",0.))
		if threshold > 0.:
			var change := (point_speed-speed_at(p.global_position)).slide(Vector3.UP)
			p.velocity += change.move_toward(Vector3.ZERO,threshold*dt)


func update_floor(p, options: Dictionary, grounded: bool) -> void:
	if grounded:
		var pos: Vector3 = p.global_position
		var query := PhysicsRayQueryParameters3D.create(pos+Vector3.UP*.12,pos-Vector3.UP*.16,p.collision_mask,[p.get_rid()])
		var hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and hit.normal.y >= .72:
			var body = hit.collider
			if body is StaticBody3D and body.get_parent() is Ship:
				body = body.get_parent()
			if body is Ship or eligible(body):
				attach(body,pos,false)
				return
	depart(p, options)


func render_origin(fallback: Vector3, fraction: float, smoothing: float) -> Vector3:
	if not is_instance_valid(car) or not car.is_inside_tree():
		return fallback
	var target := car.get_global_transform_interpolated() * previous.lerp(local,fraction)
	return (frame * local).lerp(target,smoothing)
