extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const Agent = preload("res://scripts/npc/npc_agent.gd")
var sp := preload("res://scripts/npc/npc_spawner.gd").new()
var vision := sp.vision
var settings := Settings.new()
var fails := 0
var eye := Vector3.UP * 1.5


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func apply_settings() -> void:
	vision.configure(settings.npc_vision, settings.npc_vision_angle,
		settings.npc_vision_distance, settings.npc_night_vision, settings.clock,
		settings.npc_night_vision_scale, settings.npc_awareness_radius)
	sp.vehicle_damage_scale = settings.npc_vehicle_damage_scale
	sp.dodge_min_speed = settings.npc_dodge_min_speed
	sp.dodge_prediction_time = settings.npc_dodge_prediction_time


func sees(meters: float, degrees := 0.) -> bool:
	var offset := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(degrees)) * meters
	return vision.can_see(sp.get_world_3d().direct_space_state, eye, Vector3.FORWARD, eye + offset)


func check_settings() -> void:
	check(settings.npc_vision and settings.npc_night_vision and settings.npc_vision_angle == 60
		and settings.npc_vision_distance == 30, "defaults")
	check_parameter_defaults(settings, "new defaults")
	var existed := FileAccess.file_exists(Settings.PATH)
	var original := FileAccess.get_file_as_bytes(Settings.PATH) if existed else PackedByteArray()
	settings.changed.connect(apply_settings)
	settings.set_npc_vision_angle(120)
	check(sees(8, 55) and not sees(8, 61), "wide cone")
	settings.set_npc_vision_angle(30)
	check(not sees(8, 16), "narrow cone")
	settings.set_npc_vision_distance(60)
	check(sees(60) and not sees(60.1), "extended range")
	settings.set_npc_vision_distance(10)
	check(not sees(11), "short range")
	settings.clock.seconds = 0.
	check(not sees(9), "night range")
	settings.set_npc_night_vision_scale(.8)
	check(sees(8) and not sees(8.1), "configured night range")
	settings.set_npc_awareness_radius(5.)
	check(sees(5, 180) and not sees(5.1, 180), "expanded rear awareness")
	settings.set_npc_awareness_radius(0.)
	check(not sees(.5, 180), "zero awareness")
	settings.set_npc_awareness_radius(5.)
	settings.set_npc_night_vision(false)
	check(sees(9), "night off")
	settings.set_npc_vision(false)
	check(sees(30, 180) and not sees(31), "legacy range without cone")
	settings.set_npc_vehicle_damage_scale(.5)
	settings.set_npc_dodge_min_speed(6.5)
	settings.set_npc_dodge_prediction_time(2.4)
	var saved := Settings.new()
	saved.load_cfg()
	check(not saved.npc_vision and not saved.npc_night_vision and saved.npc_vision_angle == 30
		and saved.npc_vision_distance == 10, "settings round trip")
	check(saved.npc_vehicle_damage_scale == .5 and saved.npc_dodge_min_speed == 6.5
		and saved.npc_dodge_prediction_time == 2.4 and saved.npc_night_vision_scale == .8
		and saved.npc_awareness_radius == 5., "parameter round trip")
	var config := ConfigFile.new()
	check(config.load(Settings.PATH) == OK, "read saved config")
	var keys := ["vehicle_damage_scale", "dodge_min_speed", "dodge_prediction_time",
		"night_vision_scale", "awareness_radius"]
	for key in keys:
		config.erase_section_key("npc", key)
	check(config.save(Settings.PATH) == OK, "write legacy config")
	saved.load_cfg()
	check_parameter_defaults(saved, "legacy config defaults")
	for test in [[-1., [.1, 1., .5, .2, 0.]], [99., [3., 15., 3., 1., 8.]]]:
		for key in keys:
			config.set_value("npc", key, test[0])
		check(config.save(Settings.PATH) == OK, "write out-of-range config")
		saved.load_cfg()
		for i in keys.size():
			var value: Variant = saved.get("npc_" + keys[i])
			check(value is float and value == test[1][i], "clamp " + keys[i])
	saved.clock.free()
	saved.free()
	if existed:
		var file := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		file.store_buffer(original)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	settings.changed.disconnect(apply_settings)


func check_parameter_defaults(s: Node, label: String) -> void:
	check(s.npc_vehicle_damage_scale == 1. and s.npc_dodge_min_speed == 4.
		and s.npc_dodge_prediction_time == 1.5 and s.npc_night_vision_scale == .55
		and s.npc_awareness_radius == 3., label)


func spawn(pos: Vector3) -> Agent:
	var a := sp._acquire()
	a.activate(sp.graph, sp.rng, pos, 0, "female", sp.graph.categories[0], {}, true)
	sp.agents.append(a)
	a.rotation = Vector3.ZERO
	return a


func run() -> void:
	root.add_child(sp)
	sp.set_physics_process(false)
	sp.graph.load_graph()
	sp.graph._boxes.clear()
	var ground := StaticBody3D.new()
	var floor_collider := CollisionShape3D.new()
	floor_collider.shape = WorldBoundaryShape3D.new()
	ground.add_child(floor_collider)
	root.add_child(ground)
	sp.rng.seed = 649
	apply_settings()
	check(sees(10, 30) and not sees(10, -31), "half angle")
	check(sees(30) and not sees(30.01), "distance boundary")
	check(sees(3, 180) and not sees(3.01, 180), "rear awareness")
	for hour in [0, 5, 6, 7, 12, 18, 19, 20, 23]:
		settings.clock.seconds = hour * 3600.
		var expected := 1. if hour >= 7 and hour <= 18 else .55
		if hour == 6 or hour == 19:
			expected = .775
		check(is_equal_approx(vision.range_scale(), expected), "time %d" % hour)
	check(sees(16.5) and not sees(16.6), "night boundary")
	settings.clock.weather.select(4, true)
	check(is_equal_approx(vision.range_scale(), .45), "storm")
	settings.clock.weather.select(0, true)
	settings.clock.seconds = 43200.
	check_settings()
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	wall.add_child(collider)
	wall.position = eye + Vector3.BACK * 1.5
	root.add_child(wall)
	await physics_frame
	await physics_frame
	check(not sees(2.5, 180), "legacy occlusion")
	vision.configure(true, 60, 30, true, settings.clock)
	check(not sees(2.5, 180), "awareness occlusion")
	settings.clock.seconds = 43200.
	# GB-193 默认立即奔跑。旧惊吓动作的停顿时长仍可区分目击和听见。
	sp.core_options.npc_flee_run_anim = false
	var front := spawn(Vector3.ZERO)
	var back := spawn(Vector3(0, 0, -16))
	var heard := spawn(Vector3(45, 0, -8))
	var far := spawn(Vector3(46, 0, -8))
	sp._spread_left = 1.
	sp._sense(.1, Vector3.ZERO)
	sp._on_shot(eye + Vector3.FORWARD * 8, Vector3.ZERO, "test")
	sp._sense(.01, Vector3.ZERO)
	check(front.state != Agent.State.FLEE, "wait for sense tick")
	sp._sense(.1, Vector3.ZERO)
	check(is_equal_approx(front._remaining, .35) and is_equal_approx(back._remaining, .55), "seen vs heard")
	check(heard.state == Agent.State.FLEE and far.state != Agent.State.FLEE, "hearing boundary")
	sp.core_options.erase("npc_flee_run_anim")
	sp.clear_all()
	var system := VehicleSystem.new()
	root.add_child(system)
	system.set_physics_process(false)
	sp.vehicle_system = system
	var car := preload("res://scenes/vehicles/car.tscn").instantiate() as CarController
	root.add_child(car)
	car.set_physics_process(false)
	system.occupied = car
	car.position = Vector3.FORWARD * 8
	var a := spawn(Vector3.ZERO)
	await physics_frame
	await physics_frame
	car.linear_velocity = Vector3.BACK * 8
	a.rotation.y = PI / 4.
	sp._vehicle_tick(.016, true)
	check(a.dodge_left == 0., "approach outside cone")
	vision.configure(true, 120, 30, true, settings.clock)
	check(sp._sees_car(a, car), "car body excluded from sight ray")
	sp._vehicle_tick(.016, true)
	check(a.dodge_left > 0., "wide cone permits dodge")
	check(not sees(2.5, 180), "regular ray after car exclusion")
	a.rotation.y = PI
	check(not sp._sees_car(a, car), "rear approach")
	car.position = Vector3.FORWARD * 2
	check(sp._sees_car(a, car), "rear awareness for car")
	car.position = Vector3.FORWARD * 8
	vision.enabled = false
	sp._release(a)
	a = spawn(Vector3.ZERO)
	a.rotation.y = deg_to_rad(106.)
	sp._vehicle_tick(.016, true)
	check(a.dodge_left == 0., "legacy rear cutoff")
	a.rotation.y = deg_to_rad(104.)
	sp.dodge_min_speed = 8.
	sp._vehicle_tick(.016, true)
	check(a.dodge_left == 0., "speed at threshold")
	sp.dodge_min_speed = 7.5
	sp.dodge_prediction_time = .9
	sp._vehicle_tick(.016, true)
	check(a.dodge_left == 0., "outside prediction window")
	wall.position = Vector3.FORWARD * 4 + Vector3.UP
	await physics_frame
	await physics_frame
	car.position = Vector3.FORWARD * 8
	car.linear_velocity = Vector3.BACK * 8
	sp.dodge_prediction_time = 1.
	sp._vehicle_tick(.016, true)
	check(a.dodge_left == 0., "legacy car occlusion")
	wall.queue_free()
	await physics_frame
	await physics_frame
	car.position = Vector3.FORWARD * 8
	car.linear_velocity = Vector3.BACK * 8
	sp._vehicle_tick(.016, true)
	check(a.dodge_left > 0., "legacy dodge at prediction boundary and outside vision cone")
	sp._release(a)
	a = spawn(Vector3.ZERO)
	car.position = Vector3.FORWARD
	car.linear_velocity = Vector3.BACK * 3
	sp._vehicle_tick(.016, false)
	check(is_equal_approx(a.hp, 100. - Agent.vehicle_damage(3.) * .5), "scaled collision damage")
	sp.clear_all()
	settings.clock.free()
	settings.free()
	print("v0649_npc_vision_check: fails=", fails)
	quit(int(fails > 0))
