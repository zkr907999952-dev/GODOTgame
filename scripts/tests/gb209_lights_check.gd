extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")

const DT := 1. / 60.
var fails := 0
var game: Node


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)


func run() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".gb209.%d" % OS.get_process_id()
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "settings isolation")
	else:
		await exercise()
		DirAccess.remove_absolute(path)
		if existed:
			check(DirAccess.rename_absolute(backup, path) == OK, "settings restore")
	print("gb209_lights_check: fails=", fails)
	quit(int(fails > 0))


func settings_check() -> void:
	var cfg: Node = game.settings
	var hud: Node = game._hud
	check(cfg.core_value("traffic_break_lights"), "enabled by default")
	cfg.set_numeric_input_mode(true)
	hud._btn_settings.pressed.emit()
	hud._weather_box.get_parent().get_child(0).button_pressed = true
	hud._core_groups.traffic_light.get_parent().get_child(0).button_pressed = true
	var edits := {"traffic_break_speed": 6.5, "traffic_break_delay": 5., "traffic_break_cap": 2.}
	for key in edits:
		var tap := (hud._core_controls[key] as HSlider).get_node("NumericInputTap")
		check(tap.is_visible_in_tree(), key + " 赋值模式")
		tap._open.call()
		hud.numeric_input._edit.text = str(edits[key])
		hud.numeric_input._confirm()
	cfg.set_core_value(false, "traffic_break_lights")
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode and not saved.core_value("traffic_break_lights"), "mode and toggle")
	for key in edits:
		check(is_equal_approx(saved.core_value(key), edits[key]), "saved " + key)
	saved.clock.free()
	saved.free()
	hud.close_panels()
	cfg.set_core_value(false, "traffic_spawn")


func check_parts(pole, hidden: bool) -> void:
	for item in pole.instances:
		var pose: Transform3D = pole.instance_pose(item)
		check(pose.basis == Basis.from_scale(Vector3.ZERO) if hidden else pose == item[2], "pole and light transforms")


func exercise() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 10:
		await physics_frame
	settings_check()
	await game.switch_map("city", 4)
	for i in 4:
		await physics_frame
	var t = game.traffic
	var lights = t.lights
	var pool = game.light_breakage
	var streets = game.city_lights.streets_by_index
	var imported := 0
	var street
	for p in streets:
		if p.model:
			imported += 1
			street = p
	print("imported=", imported, " supports=", lights.supports.size(), " heads=", lights.approaches.size())
	check(imported == 421 and streets.size() == 433, "street model mapping")
	var chosen
	var count := 0
	for outer in lights.supports:
		var pole = lights.supports[outer]
		for id in t.graph.nearby(pole.base, 5., true):
			var lane = t.graph.lanes[id]
			check(not t.graph.nearby(pole.base, lane.width*.5+.08, true).has(id), "roadway %s lane %s" % [outer,id])
		var arm: Transform3D = pole.instances[1][2]
		check(absf(arm.basis.x.y) < .01, "horizontal arm")
		for i in pole.lanes.size():
			count += 1
			var head: Transform3D = pole.instances[2+i*4][2]
			var mount := arm.affine_inverse() * (head.origin + head.basis.y*.5)
			check(absf(mount.x) <= .501 and absf(mount.y)+absf(mount.z) < .01, "attached head %s" % outer)
		if pole.lanes.size() > 1:
			chosen = pole
	check(count == lights.approaches.size() and chosen != null, "lane coverage")
	if street and chosen:
		var car = game.vehicle_system._spawn_car(street.base + Vector3.BACK*2., 0., false, "city")
		var city = game.city_lights
		game.settings.set_city_light_quality(2)
		city._assigned[0] = streets.find(street)
		city._lights[0].light_energy = 1.
		car._freeze_parked(false)
		car.linear_velocity = Vector3.FORWARD*10.
		pool._physics_process(DT)
		check(not street.broken, "toggle off")
		game.settings.set_core_value(true, "traffic_break_lights")
		car.linear_velocity = Vector3.FORWARD*6.
		pool._physics_process(DT)
		check(not street.broken, "below threshold")
		car.linear_velocity = Vector3.FORWARD*10.
		pool._physics_process(DT)
		print("street broken=", street.broken, " colliders=", street.colliders.size(), " active=", pool.active.size())
		check(street.broken and not street.model.visible and street.colliders.size() > 0 and street.colliders[0][0].collision_layer == 0, "street down")
		check_parts(street, true)
		check(city._lights[0].light_energy == 0. and city._assigned[0] == -1, "extinguished road light")
		game.city_lights._select_nearest()
		check(not game.city_lights._wanted.has(streets.find(street)), "no local glow")
		car.global_position = chosen.base + Vector3.BACK*2.
		pool._physics_process(DT)
		print("signal broken=", chosen.broken, " active=", pool.active.size())
		check(chosen.broken and pool.active.size() == 2, "signal down")
		check_parts(chosen, true)
		for slot in pool.active:
			check(slot.parts.size() == 3, "shaft arm head")
			for part in slot.parts:
				check(part.visible and not part.freeze and part.collision_mask == 1 and part.angular_velocity.length() > 0., "moving debris")
		car.freeze = true
		var turn = lights.approaches[chosen.lanes[0]]
		var j = t.junctions
		var before: float = j.time
		await physics_frame
		await physics_frame
		check(j.time > before, "junction ticks")
		for phase in [0.,28.]:
			j.time = phase
			lights.begin(1.)
			check(j.permits(turn, 0., 5., 0.) == (turn.main_phase == (phase == 0.)), "green and red still enforced")
		pool._physics_process(5.)
		check(pool.active.is_empty() and not chosen.broken and not street.broken and street.model.visible and street.colliders.is_empty(), "restore")
		check_parts(chosen, false)
		check_parts(street, false)
		pool._knock(street, Vector3.RIGHT*9., 2)
		var oldest = pool.active[0].parts[0]
		pool._knock(chosen, Vector3.RIGHT*9., 2)
		pool._knock(streets[0], Vector3.RIGHT*9., 2)
		check(not street.broken and pool.active.size() == 2 and oldest == pool.active.back().parts[0], "FIFO reuse")
		pool._physics_process(5.)
		var outer: int = t.junctions.signal_support(chosen.lanes[0])
		var inner: int = chosen.lanes[0] if chosen.lanes[0] != outer else chosen.lanes[1]
		t.graph.lanes[outer].closed = true
		t.graph.lanes[inner].right = -1
		t.junctions.build(t.graph, t.routes, t._cfg)
		check(t.junctions.signal_support(inner) == outer, "closed lane still counts toward curb")
	game.free()
