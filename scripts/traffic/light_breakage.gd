extends Node3D
## One FIFO for street lamps and signals. Only broken assemblies use physics.
const Pole = preload("light_pole.gd")
const CELL := 16.
var game: Node
var grid := {}
var active := []
var spare := []
var box := BoxMesh.new()


func setup(root: Node) -> void:
	game = root
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("474d53")
	box.material = metal
	game.traffic.lights.supports_changed.connect(reindex)
	reindex()


func reindex() -> void:
	grid.clear()
	for i in range(active.size()-1, -1, -1):
		if not active[i].pole.lanes.is_empty():
			_restore(i)
	for pole in game.city_lights.streets_by_index + game.traffic.lights.supports.values():
		grid.get_or_add(_cell(pole.base), []).append(pole)


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


func _physics_process(dt: float) -> void:
	if not game:
		return
	var cfg = game.settings
	var enabled: bool = game.city_lights._active and cfg.core_value("traffic_break_lights")
	for i in range(active.size()-1, -1, -1):
		active[i].age += dt
		if not enabled or active[i].age >= cfg.core_value("traffic_break_delay"):
			_restore(i)
	if not enabled:
		return
	var cap := int(cfg.core_value("traffic_break_cap"))
	while active.size() > cap:
		_restore(0)
	var threshold: float = cfg.core_value("traffic_break_speed")
	for vehicle in game.vehicle_system.vehicles:
		if vehicle is CarController and vehicle.visuals and not vehicle.freeze and vehicle.is_visible_in_tree():
			sweep(vehicle.global_transform, vehicle.linear_velocity, vehicle.visuals.half_w, vehicle.visuals.half_l, dt, threshold, cap)
	for car in game.traffic._physical:
		if car.body:
			var size: Dictionary = game.traffic.visuals.models[car.model].dimensions_m
			sweep(car.body.global_transform, car.body.linear_velocity, size.width*.5, car.half, dt, threshold, cap)


# Sweep the vehicle footprint through the next physics step, before a baked
# street-light collider can stop the car. No Area3D per pole.
func sweep(xf: Transform3D, velocity: Vector3, width: float, length: float, dt: float, threshold: float, cap: int) -> void:
	velocity.y = 0.
	if velocity.length_squared() <= threshold * threshold:
		return
	var radius := Vector3.ONE * (width + length + velocity.length()*dt + .12)
	var lo := _cell(xf.origin-radius)
	var hi := _cell(xf.origin+radius)
	var inv := xf.inverse()
	var travel := inv.basis * velocity * dt
	var half := Vector3(width+.11, 1., length+.11)
	var footprint := AABB(-half, half*2.)
	for x in range(lo.x, hi.x+1):
		for z in range(lo.y, hi.y+1):
			var cell := Vector2i(x,z)
			if not grid.has(cell):
				continue
			for pole: Pole in grid[cell]:
				if pole.broken or xf.origin.y-pole.base.y < -1.5 or xf.origin.y-pole.base.y > pole.height:
					continue
				if not pole.lanes.is_empty() and not game.traffic.lights.signs.is_visible_in_tree():
					continue
				if not pole.model and pole.lanes.is_empty() and not game.city_lights.visible:
					continue
				var p := inv * pole.base
				p.y = 0.
				travel.y = 0.
				if footprint.intersects_segment(p, p-travel) != null:
					_knock(pole, velocity, cap)


func _slot() -> Dictionary:
	if not spare.is_empty():
		return spare.pop_back()
	var slot := {"parts": [], "age": 0., "pole": null}
	for i in 3:
		var body := RigidBody3D.new()
		body.collision_layer = 0
		body.collision_mask = 1
		body.angular_damp = 1.6
		body.linear_damp = .55
		body.mass = 6.
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		body.add_child(shape)
		var visual := MeshInstance3D.new()
		visual.mesh = box
		visual.layers = 1
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(visual)
		add_child(body)
		slot.parts.append(body)
	return slot


func _knock(pole: Pole, velocity: Vector3, cap: int) -> void:
	if active.size() >= cap:
		_restore(0)
	var slot := _slot()
	active.append(slot)
	slot.pole = pole
	slot.age = 0.
	pole.set_broken(true)
	var top := pole.base + Vector3.UP * pole.height
	var arm := pole.tip - top
	if arm.length() < .3:
		arm = Vector3.RIGHT * .35
	var basis := Basis(Vector3.UP, -atan2(arm.z, arm.x))
	var signal_head := not pole.lanes.is_empty()
	var head := Vector3(.46,1.08,.25) if signal_head else Vector3(.65,.2,.42)
	var sizes := [Vector3(.16,pole.height,.16), Vector3(arm.length(),.15,.15), head]
	var centers := [pole.base.lerp(top,.5) + Vector3.UP*.12, top + arm*.5, pole.tip - Vector3.UP*head.y*.5]
	for i in 3:
		var body: RigidBody3D = slot.parts[i]
		body.get_child(0).shape.size = sizes[i]
		body.get_child(1).scale = sizes[i]
		body.global_transform = Transform3D(basis, centers[i])
		body.reset_physics_interpolation()
		body.show()
		body.collision_mask = 1
		body.freeze = false
		body.sleeping = false
		body.linear_velocity = velocity.limit_length(22.) * (.24+.1*i) + Vector3.UP * (2.+i*.4)
		body.angular_velocity = Vector3.UP.cross(velocity.normalized()) * (3.+i) + Vector3.UP * i


func _restore(index: int) -> void:
	var slot: Dictionary = active.pop_at(index)
	slot.pole.set_broken(false)
	slot.pole = null
	for body in slot.parts:
		body.freeze = true
		body.collision_mask = 0
		body.hide()
	spare.append(slot)
