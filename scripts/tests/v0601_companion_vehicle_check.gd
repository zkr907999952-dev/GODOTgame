extends SceneTree

var fails := 0

func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


# Movement distances and stuck timers are measured in 60 Hz physics ticks.
func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	await frames(30)
	var p = g._player
	var sys = g.companion_system
	p.set_play_mode(1)
	g._hud.close_panels()
	seed(152)
	var base := Vector3(0, 80, 0)
	box(base - Vector3.UP * 0.5, Vector3(100, 1, 100))
	g.spawn_clone(base + Vector3.RIGHT * 5)
	var c = g.get_clones()[0]
	var vs = g.vehicle_system
	var car = vs._spawn_car(base, 0, false, g.current_map)
	p.global_position = base + Vector3.LEFT * 2
	sys.set_companion(c, true)
	await frames(5)
	var layer = c.collision_layer
	var mask = c.collision_mask
	vs.nearest = car
	check(vs.try_enter(), "enter")
	var eye = car.cockpit_offset()
	print("offsets ", eye, " ", car.passenger_seat_local().origin)
	check(car.passenger_seat_local().origin.is_equal_approx(Vector3(-eye.x, eye.y, eye.z)) and eye.x < 0 and -eye.x < car.visuals.half_w, "front right")
	check(vs.boarded_companions() == [c] and c.collision_layer == 0 and c.collision_mask == 0 and c.body.rotation.x < -0.25, "seated")
	car.global_position += Vector3.FORWARD * 4
	car.rotation.y = 0.7
	car.linear_velocity = Vector3(1, 0, -2)
	car.angular_velocity = Vector3.UP * 0.4
	await frames(5)
	check(c.global_position.distance_to(vs.passenger_seat_global().origin) < 0.08 and c.global_basis.z.dot(-car.global_basis.z) > 0.99, "rigid")
	vs.try_exit()
	await frames(40)
	check(vs.boarded_companions().is_empty() and c.collision_layer == layer and c.collision_mask == mask and sys.companion_can_follow(c), "restore follow")
	check(car.to_local(c.global_position).x > car.visuals.half_w and absf(c.global_position.y - base.y) < 0.1, "ground")
	for i in 2:
		g.spawn_clone(base + Vector3.RIGHT * (5 + i * 2))
		sys.set_companion(g.get_clones()[-1], true)
	vs.nearest = car
	check(vs.try_enter() and vs.boarded_companions() == [c] and sys.members.size() == 3, "capacity")
	for other in g.get_clones().slice(1):
		check(vs.passenger_seat_index(other) == -1 and other.global_position.distance_to(car.global_position) > 3 and other.collision_layer != 0, "overflow")
	sys.set_companion(c, false)
	check(vs.boarded_companions().is_empty() and c.collision_layer == layer, "dismiss")
	vs.release_occupancy()
	vs.nearest = car
	check(vs.try_enter() and vs.boarded_companions().size() == 1, "reboard")
	vs.release_occupancy()
	check(vs.boarded_companions().is_empty(), "release")
	vs.nearest = car
	check(vs.try_enter(), "enter before removal")
	vs.boarded_companions()[0].queue_free()
	await frames(3)
	check(vs.boarded_companions().is_empty(), "removed")
	vs.release_occupancy()
	vs._spawn_plane(base + Vector3.RIGHT * 20, 0, false, g.current_map)
	var solo := []
	for v in vs.vehicles:
		if vs.kind_of(v) in ["plane", "exam_bed"]:
			solo.append(vs.kind_of(v))
			vs.nearest = v
			check(vs.try_enter() and vs.passenger_seat_count(v) == 0 and vs.boarded_companions().is_empty(), "solo " + vs.kind_of(v))
			vs.release_occupancy()
	check("plane" in solo and "exam_bed" in solo, "solo fixtures")
	print("v0601_companion_vehicle_check: fails=", fails)
	quit(int(fails > 0))


func box(center: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	b.add_child(cs)
	root.add_child(b)
	b.global_position = center
	return b
