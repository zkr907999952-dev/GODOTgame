extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const Traffic = preload("res://scripts/traffic/city_traffic_system.gd")
const DT := 1. / 60.
const BASE := Vector3(0, 100, 0)
var fails := 0
var game: Node
var rig: Node
var player: CharacterBody3D
var traffic: Traffic


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func hidden(where: String) -> void:
	check(not rig.xray_enabled and not rig.gut_route_should_show(), where + " x-ray off")
	check(not rig.gut_route().is_shown() and not rig.repro_route().is_shown(), where + " routes hidden")
	check(not rig.gut_route()._root.visible and not rig.repro_route()._root.visible, where + " labels hidden")
	check(rig.skin_marks.nodes.size() == 16 and rig.skin_marks.marks.is_empty(), where + " warm pool")
	check(not rig.skin_marks.nodes.any(func(n): return n.visible), where + " no stray quads")


func settings() -> void:
	var cfg: Node = game.settings
	var hud: Node = game._hud
	for tier in [0, 1, 3, 2]:
		cfg.apply_quality_preset(tier)
		check(traffic._cfg.far_count == [40,100,180,300][tier], "far preset %d" % tier)
		check(is_equal_approx(traffic._cfg.local_density, [.45,.55,.65,.75][tier]), "local preset %d" % tier)
	cfg.set_numeric_input_mode(true)
	hud._btn_settings.pressed.emit()
	var edits := {"traffic_local_density": .7, "traffic_far_count": 283., "vehicle_mark_slip": 2.7}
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
	var gates := ["vehicle_skid_tracks", "vehicle_snow_tracks", "traffic_map_markers"]
	for key in gates:
		cfg.set_core_value(false, key)
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode and saved.quality_preset == Settings.Quality.CUSTOM, "saved custom")
	for key in edits:
		check(is_equal_approx(saved.core_value(key), edits[key]), "saved " + key)
	for key in gates:
		check(not saved.core_value(key), "saved " + key)
		cfg.set_core_value(true, key)
	saved.clock.free()
	saved.free()
	cfg.set_core_value(3.8, "vehicle_mark_slip")
	cfg.apply_quality_preset(2)
	hud.close_panels()


func drive(system: VehicleSystem, car: CarController, start: int) -> void:
	car.linear_velocity = Vector3.FORWARD * 7.
	for i in range(start, start + 6):
		car.position.z = -i * .6
		for ray in car._wheels:
			ray.force_raycast_update()
		system.wheel_effects.tick(system, .08)


func tyre_check() -> void:
	var system := VehicleSystem.new()
	system.set_physics_process(false)
	system.current_map = "city"
	root.add_child(system)
	var car := CarController.new()
	root.add_child(car)
	car.position = BASE + Vector3.UP * car.spawn_lift()
	system.occupied = car
	var fx := system.wheel_effects
	await physics_frame
	await physics_frame
	car._wheel_slip.fill(0.)
	drive(system, car, 0)
	check(not fx.tracks, "straight dry driving")
	car._wheel_slip.fill(3.7)
	drive(system, car, 6)
	check(not fx.tracks, "below slip threshold")
	car._wheel_slip.fill(5.)
	drive(system, car, 12)
	check(fx.cursor > 0, "drift/high slip")
	var cursor: int = fx.cursor
	car._wheel_slip.fill(0.)
	drive(system, car, 18)
	check(fx.cursor == cursor and fx.last[0] == Vector3.INF, "break dry strip")
	car.handbrake = true
	drive(system, car, 24)
	check(fx.cursor != cursor, "handbrake")
	cursor = fx.cursor
	system.core_options.vehicle_skid_tracks = false
	drive(system, car, 30)
	check(fx.cursor == cursor, "dry tracks disabled")
	# The sports car also owns ribbons, separate from the tread pool.
	car.handbrake = false
	car.occupied = true
	car._wheel_in_contact.fill(true)
	car._wheel_hit_n.fill(Vector3.UP)
	for step in 5:
		car._wheel_hit_pos.fill(BASE + Vector3.FORWARD * step)
		car._apply_visuals(DT)
	check(car._skids.active_count() == 0, "straight dry ribbon")
	car._wheel_slip.fill(5.)
	for step in 8:
		car._wheel_hit_pos.fill(BASE + Vector3.FORWARD * (5. + step * .1))
		car._apply_visuals(DT)
	check(car._skids.active_count() > 0, "burnout ribbon at short frame steps")
	car._wheel_slip.fill(0.)
	car._apply_visuals(DT)
	car.handbrake = true
	car._wheel_hit_pos.fill(BASE + Vector3.FORWARD * 20.)
	car._apply_visuals(DT)
	check(car._skids.active_count() == 0, "no ribbon across non-slip gap")
	system.occupied = null
	system.free()
	car.free()


func corner_check() -> void:
	var turn: Traffic.Track
	for candidate: Traffic.Track in traffic.routes.turns.values():
		var angle := candidate.directions[0].angle_to(candidate.directions[-1])
		if angle > 1.4 and angle < 1.75 and candidate.length > 12. and candidate.limit > 2.:
			turn = candidate
			break
	check(turn != null, "real right-angle connector")
	if not turn:
		return
	var source := traffic.routes.lanes[turn.lane]
	var target := traffic.routes.lanes[turn.target]
	for hz in [2, 10]:
		var car := Traffic.Car.new()
		car.interval = 1. / hz
		car.track = source
		car.s = source.length - 1.3
		car.pose = source.pose(car.s)
		car.rendered = car.pose
		var peak := 0.
		var travel := 0.
		var speed := minf(turn.limit, 5.)
		for frame in ceili((turn.length + 4.) / speed / DT):
			if frame % roundi(60. / hz) == 0:
				car.elapsed = 0.
				car.from_track = car.track
				car.from_s = car.s
				car.s += speed * car.interval
				if car.s >= car.track.length:
					car.s -= car.track.length
					car.track = turn if car.track == source else target
				car.pose = car.track.pose(car.s)
			var before := car.display()
			car.elapsed += DT
			car.interpolate(DT)
			var angle := before.basis.z.angle_to(car.display().basis.z)
			peak = maxf(peak, rad_to_deg(angle))
			travel += before.origin.distance_to(car.display().origin)
		print("corner Hz=", hz, " peak degrees=", peak, " travel=", travel)
		check(peak < 2.3 and travel > turn.length and car.display().basis.z.angle_to(-target.directions[0]) < .15,
				"smooth turn and exit %d Hz" % hz)


func map_check(preview: bool) -> void:
	game.open_overhead()
	await frames(4)
	var map: Node = game.map_view
	var agents := traffic.far.agents
	check(agents.size() == 180, "high city-wide population")
	if not agents.is_empty():
		var cells := {}
		for agent in agents:
			var p: Vector3 = agent.track.pose(agent.s).origin
			cells[Vector2i(floori(p.x / 300.), floori(p.z / 300.))] = true
		print("map regions=", cells.size(), " preview=", preview)
		check(cells.size() >= 10, "distant regions")
		var batch: MultiMesh = map._traffic_batch
		check(batch and batch.visible_instance_count > agents.size() * .55, "map markers")
		if batch:
			var first := batch.get_instance_transform(0)
			var pos: Vector3 = agents[0].track.pose(agents[0].s).origin
			await frames(18)
			check(pos.distance_to(agents[0].track.pose(agents[0].s).origin) > .1, "moving marker source")
			# Dummy rendering always returns identity from MultiMesh readback.
			if DisplayServer.get_name() != "headless":
				check(first != batch.get_instance_transform(0), "moving marker upload")
			check(batch == map._traffic_batch, "stable map batch")
		if preview:
			check(traffic.cars.is_empty() and not traffic.is_physics_processing(), "preview is virtual only")
	game.close_overhead()
	check(not map._traffic_batch or map._traffic_batch.visible_instance_count == 0, "hide map batch")


func boarding() -> void:
	var vs: VehicleSystem = game.vehicle_system
	game.settings.set_core_value(false, "car_doors")
	game.settings.set_core_value(false, "traffic_spawn")
	while not traffic.cars.is_empty():
		traffic._release(traffic.cars.back())
	var c := traffic._place_car(traffic.routes.lanes[26], 20., 0)
	c.pose = Transform3D(Basis.IDENTITY, BASE)
	var entry := traffic.visuals.models[0]
	player.global_position = BASE + Vector3(-2., .05, Traffic.Visuals.EYES[entry.id].z)
	traffic._physics_process(DT)
	vs._update_nearest()
	check(vs.nearest == traffic and vs.try_enter() and vs.occupied is CarController, "carjack AI")
	hidden("carjack")
	await frames(5)
	hidden("seated")
	player.set_play_mode(0)
	hidden("view change while seated")
	await frames(4)
	hidden("paused after seated view change")
	check(vs.try_exit() and not vs.occupied, "exit stolen car")
	hidden("exit")
	await frames(6)
	hidden("after exit")


func exercise() -> void:
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(120., 1., 120.)
	collider.shape = shape
	floor_body.add_child(collider)
	floor_body.position = BASE - Vector3.UP * .5
	root.add_child(floor_body)
	await tyre_check()
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(18)
	player = game._player
	rig = player.get_organs()
	traffic = game.traffic
	game.apply_xray_enabled(false)
	rig.set_gut_route_enabled(true)
	await frames(8)
	check(rig._idle_ready and game.current_map == "room", "room idle pause")
	player.set_play_mode(1)
	player.toggle_control_view()
	hidden("room camera")
	await frames(6)
	hidden("room paused")
	game.apply_xray_enabled(true)
	await frames(3)
	check(rig.gut_route().is_shown() and rig.repro_route().is_shown(), "intentional routes")
	game.apply_xray_enabled(false)
	hidden("immediate x-ray off")
	await frames(6)
	hidden("x-ray off again")
	settings()
	await map_check(true)
	await game.switch_map("city", 4)
	await frames(12)
	game.settings.set_core_value(false, "traffic_time")
	traffic._population()
	check(traffic._target == 26, "high local target")
	await map_check(false)
	corner_check()
	await boarding()
	game.free()
	floor_body.free()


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
	print("gb208_batch1_check: fails=", fails)
	quit(int(fails > 0))
