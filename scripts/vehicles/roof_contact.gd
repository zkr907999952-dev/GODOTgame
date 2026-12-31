extends RefCounted

# Physics always uses the current hull. Only the camera/body sample the render clock.
var car: CarController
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


func attach(body: CarController, pos: Vector3, action: bool) -> void:
	var changed := car != body
	car = body
	frame = car.global_transform
	local = car.to_local(pos)
	deck_at_contact = car.deck_height
	if changed:
		previous = local
		car.get_global_transform_interpolated()
	point_speed = speed_at(pos)
	animating = action


func leave(p, inherit: bool) -> void:
	if is_instance_valid(car) and inherit:
		p.velocity += speed_at(car.to_global(local))
	car = null
	animating = false


func current(pos: Vector3) -> bool:
	return is_instance_valid(car) and car.is_inside_tree() and pos.distance_squared_to(frame * local) <= .0001


func restore(p, options: Dictionary, dt: float) -> void:
	if not current(p.global_position):
		leave(p,false)
		return
	previous = local
	if options.get("roof_carry",true):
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
		if not hit.is_empty() and hit.normal.y >= .72 and eligible(hit.collider):
			attach(hit.collider,pos,false)
			return
	leave(p,options.get("roof_inherit",true))


func render_origin(fallback: Vector3, fraction: float, smoothing: float) -> Vector3:
	if not is_instance_valid(car) or not car.is_inside_tree():
		return fallback
	var target := car.get_global_transform_interpolated() * previous.lerp(local,fraction)
	return (frame * local).lerp(target,smoothing)
