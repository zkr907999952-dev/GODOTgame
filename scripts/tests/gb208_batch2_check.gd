extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const Agent = preload("res://scripts/npc/npc_agent.gd")
const DT := 1. / 60.
var fails := 0
var game: Node
var vs: VehicleSystem


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func settings() -> void:
	var cfg: Node = game.settings
	var hud: Node = game._hud
	check(cfg.core_value("npc_obey_crossings") and cfg.core_value("npc_jaywalk_probability") == 0., "strict defaults")
	cfg.set_numeric_input_mode(true)
	hud._btn_settings.pressed.emit()
	hud._npc_box.get_parent().get_child(0).button_pressed = true
	var edits := {"npc_jaywalk_probability": .37, "vehicle_flood_seconds": 2.5}
	for key in edits:
		var group: String = Settings.CORE_SETTINGS[key][0]
		if group == "vehicle":
			hud.close_panels()
			hud._btn_vehicle.pressed.emit()
		hud._core_groups[group].get_parent().get_child(0).button_pressed = true
		var tap := (hud._core_controls[key] as HSlider).get_node("NumericInputTap")
		check(tap.is_visible_in_tree(), key + " 赋值模式")
		tap._open.call()
		if not hud.numeric_input._dialog or not hud.numeric_input._dialog.visible:
			check(false, "open numeric input " + key)
			continue
		hud.numeric_input._edit.text = str(edits[key])
		hud.numeric_input._confirm()
	var gates := ["vehicle_water_fx", "vehicle_water_sinking", "npc_obey_crossings"]
	for key in gates:
		cfg.set_core_value(false, key)
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode, "saved numeric mode")
	for key in edits:
		check(is_equal_approx(saved.core_value(key), edits[key]), "saved " + key)
	for key in gates:
		check(not saved.core_value(key), "saved " + key)
		cfg.set_core_value(true, key)
	saved.clock.free()
	saved.free()
	cfg.set_core_value(0., "npc_jaywalk_probability")
	hud.close_panels()


func run() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".gb208.%d" % OS.get_process_id()
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "settings isolation")
	else:
		await exercise()
		DirAccess.remove_absolute(path)
		if existed:
			check(DirAccess.rename_absolute(backup, path) == OK, "settings restore")
	print("gb208_batch2_check: fails=", fails)
	quit(int(fails > 0))


func pedestrians() -> void:
	var graph = game.npc_spawner.graph
	var blocked := 0
	for edge in graph._costs:
		if graph.edge_cost(edge.x, edge.y) < 4.:
			continue
		blocked += 1
		check(not graph.spawn_edge(edge.x, edge.y), "no road spawn")
		check(graph.path(edge.x, edge.y, 1, true).is_empty(), "no road shortcut")
	check(blocked > 0, "road connectors present")
	var a: Agent = game.npc_spawner._acquire()
	a._graph = graph
	a._rng = RandomNumberGenerator.new()
	a._last = 38
	a._route.assign([21])
	a.state = Agent.State.WALK
	a.global_position = graph.positions[38]
	check(not graph.spawn_edge(38,21) and graph.walkable_edge(38,21), "marked crossing only on foot")
	var gate: Callable = graph.crossing_gate
	graph.crossing_gate = func(_agent, _edge): return false
	for i in 30:
		a._steer(.25)
	check(a._direction == Vector3.ZERO and a._route[0] == 21 and a.obeys_crossings(), "wait through red")
	var along: Vector3 = (graph.positions[21] - a.global_position).normalized()
	check(not a._within_path(a.global_position + along.cross(Vector3.UP)), "no lateral wandering")
	graph.crossing_gate = func(_agent, _edge): return true
	a._steer(.1)
	check(a._direction.dot(along) > .9, "walk on green")
	graph.crossing_gate = func(_agent, _edge): return false
	a.flee(a.global_position - along)
	check(a.state == Agent.State.FLEE and not a.obeys_crossings(), "panic bypasses gate")
	graph.crossing_gate = gate
	a.free()


func controls(car: CarController) -> void:
	var hud: Node = game._hud
	var old := root.size
	for size in [Vector2i(1280,720), Vector2i(1600,720), Vector2i(640,1280)]:
		root.size = size
		hud.debug_force_mobile(2., Vector4(8, 4, 12, 8))
		var touch: Node = hud.get_touch_controls()
		var stick: Vector2 = touch.stick_center()
		var bounds := root.get_visible_rect()
		for button in hud._car_buttons.values():
			var box: Rect2 = button.get_global_rect()
			check(bounds.encloses(box) and not box.intersects(hud._btn_enter_exit.get_global_rect()), "safe pedal " + str(size))
			check(not box.grow(touch.stick_radius() + 8.).has_point(stick), "stick clear " + str(size))
	root.size = old
	hud.debug_force_mobile(1.5, Vector4(8, 4, 12, 8))
	var boxes := {}
	for id in ["accel", "brake", "drift", "nitro"]:
		var button: Button = hud._car_buttons[id]
		var box := button.get_global_rect()
		check(button.is_visible_in_tree() and hud.driving_button_at(box.get_center()) == id, id + " hit")
		check(button.text == TouchLayout.IDS[id], id + " label")
		for other in boxes.values():
			check(not box.intersects(other), id + " no overlap")
		boxes[id] = box
	check(boxes.accel.end.y < boxes.brake.position.y and boxes.brake.end.y < boxes.drift.position.y, "vertical order")
	check(boxes.accel.position.x == boxes.brake.position.x and boxes.drift.position.x == boxes.brake.position.x, "column")
	check(boxes.nitro.end.x < boxes.brake.position.x and boxes.nitro.position.y == boxes.brake.position.y, "nitro left")
	var touch: Node = hud.get_touch_controls()
	touch._on_down(1, boxes.accel.get_center())
	vs._drive_input(DT)
	car._drive(DT)
	check(car.throttle_in == 1. and not car.nitro_active, "throttle only")
	touch._on_down(2, boxes.nitro.get_center())
	touch._on_up(1, boxes.accel.get_center())
	vs._drive_input(DT)
	car._drive(DT)
	check(not vs.touch_car_accel and car.nitro_active and car.throttle_in > 0., "independent boost")
	touch._on_up(2, boxes.nitro.get_center())
	touch._on_down(3, boxes.brake.get_center())
	car.linear_velocity = Vector3.FORWARD * 10.
	vs._drive_input(DT)
	check(car.brake_in == 1. and not car.handbrake and car.throttle_in == 0., "service brake")
	car.linear_velocity = Vector3.ZERO
	vs._drive_input(DT)
	check(car.throttle_in < 0. and car.throttle_in > -1. and car.brake_in == 0., "ease into reverse")
	for i in 20:
		vs._drive_input(DT)
	check(car.throttle_in == -1., "sustained reverse")
	touch._on_up(3, boxes.brake.get_center())
	touch._on_down(4, boxes.drift.get_center())
	vs._drive_input(DT)
	check(car.handbrake and not car.nitro, "handbrake")
	touch._on_up(4, boxes.drift.get_center())
	vs._drive_input(DT)
	check(not car.handbrake and not vs.touch_car_nitro and not vs.touch_car_brake, "pedal release")


func plunge(plane: bool) -> void:
	var ocean := get_first_node_in_group("ocean_water")
	var start := Vector3(820., -2., 200. if plane else 120.)
	var body = vs._spawn_plane(start,0.,false,"city") if plane else vs._spawn_car(start,0.,false,"city")
	var label := "plane" if plane else "car"
	vs.nearest = body
	check(vs.try_enter(), label + " board")
	if not plane:
		controls(body)
	body.linear_velocity = Vector3(0.,-7.,-4.)
	for i in 90:
		await physics_frame
		if body.immersion.active:
			break
	var wet = body.immersion
	check(wet.active and wet.progress < .1 and not wet.wrecked, label + " water entry")
	check(ocean.pool.any(func(f): return f.visible and f.get_meta("kind","") == "vehicle"), "pooled splash")
	await frames(42)
	check(wet.progress > .1 and wet.progress < .6 and absf(body.position.y - wet.surface) < 1., label + " floats")
	check(absf(body.linear_velocity.z) < 1. and vs._bubbles and vs._bubbles.mesh.visible_instance_count > 0, label + " drag + bubbles")
	var float_y: float = body.position.y
	var tilt := 0.
	for i in 7800:
		await physics_frame
		tilt = maxf(tilt, body.global_basis.z.y)
		if wet.settled:
			break
	var floor_y: float = ocean.get_seabed_height_at(body.position.x, body.position.z)
	print(label, " float=", float_y, " bottom=", body.position.y, " bed=", floor_y, " tilt=", tilt)
	check(wet.wrecked and wet.settled and wet.progress == 1. and tilt > .05, label + " wreck")
	check(body.freeze and body.position.y < float_y - 3. and absf(body.position.y - floor_y - body.spawn_lift()) < .4, label + " seabed")
	check(vs.occupied == null and game._player.is_swimming(), label + " swim exit")
	vs.nearest = body
	check(not vs.try_enter(), label + " stale offer refused")
	body.on_enter()
	if plane:
		body.set_throttle(1.)
		check(body.thrust == 0., "engine dead")
	else:
		body.set_driver_input(1.,1.,0.,false,true)
		check(body.throttle_in == 0. and not body.nitro, "motor dead")
	check(not body.occupied, label + " cannot board directly")


class Shore extends Node3D:
	func get_water_height_at(_p: Vector3) -> float:
		return -4.

	func get_seabed_height_at(_x: float, _z: float) -> float:
		return -4.45

	func get_submersion_depth(p: Vector3) -> float:
		return maxf(0., -4. - p.y)


func fleet_exit() -> void:
	var entry: Dictionary = preload("res://scripts/vehicles/fleet_catalog.gd").load_entries()[1]
	var car := vs._spawn_car(Vector3(820., -4.3, 280.), 0., false, "city", false, entry) as CarController
	vs._taken[car] = 0.
	vs.nearest = car
	check(vs.try_enter(), "fleet board")
	var shore := Shore.new()
	car.immersion.tick(car, shore, DT, false)
	check(not car.immersion.active, "shallow water")
	shore.free()
	game.settings.set_core_value(false, "vehicle_water_sinking")
	car.global_position.y = -5.5
	var ocean := get_first_node_in_group("ocean_water")
	car.immersion.tick(car, ocean, DT, false)
	check(not car.immersion.active, "disabled sinking")
	game.settings.set_core_value(true, "vehicle_water_sinking")
	game.settings.set_core_value(false, "vehicle_water_fx")
	var index: int = ocean.cursor
	vs._tick_flooding(DT)
	check(car.immersion.active and vs.try_exit(), "early swim exit")
	check(ocean.cursor == index, "disabled splash")
	await frames(180)
	check(car.immersion.wrecked and not car.occupied and not car.freeze, "abandoned fleet still sinking")


func exercise() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(18)
	vs = game.vehicle_system
	settings()
	await game.switch_map("city", 4)
	await frames(12)
	game.settings.set_core_value(false, "car_doors")
	game.settings.set_core_value(false, "traffic_spawn")
	pedestrians()
	await plunge(false)
	await plunge(true)
	await fleet_exit()
	game.free()
