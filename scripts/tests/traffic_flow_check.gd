extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const Traffic = preload("res://scripts/traffic/city_traffic_system.gd")
var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails <= 15:
			print("FAIL ", label)


func settings_check(game: Node) -> void:
	var cfg: Node = game.settings
	var hud: Node = game._hud
	cfg.set_numeric_input_mode(true)
	hud._btn_settings.pressed.emit()
	hud._core_groups.traffic.get_parent().get_child(0).button_pressed = true
	for key: String in Settings.CORE_SETTINGS:
		var spec: Array = Settings.CORE_SETTINGS[key]
		if spec[0] != "traffic" or spec.size() == 3:
			continue
		var slider: HSlider = hud._core_controls[key]
		var tap := slider.get_node("NumericInputTap")
		check(slider.get_meta("numeric_setting").key == key and tap.visible, "numeric " + key)
	var edits := {
		"traffic_cap": 53., "traffic_distance": 213., "traffic_density": .75, "traffic_far_hz": 5.,
		"traffic_main_green": 20., "traffic_side_green": 15., "traffic_yellow": 4.5,
		"traffic_all_red": 1.5, "traffic_stop_wait": 1.3, "traffic_walk_ahead": 3.,
		"traffic_deadlock_wait": 8., "traffic_reservation": 6., "traffic_ttc": 1.8,
		"traffic_horn_wait": 2.5, "traffic_detour_wait": 6.,
	}
	for key in edits:
		cfg.apply_quality_preset(2)
		var value: float = edits[key]
		hud._core_controls[key].get_node("NumericInputTap")._open.call()
		if hud.numeric_input._dialog and hud.numeric_input._dialog.visible:
			hud.numeric_input._edit.text = str(value)
			hud.numeric_input._confirm()
		var saved := Settings.new()
		saved.load_cfg()
		var tier := 4 if key in Settings.QUALITY_VALUES else 2
		check(saved.quality_preset == tier and hud._quality_option.selected == tier, "custom " + key)
		check(saved.numeric_input_mode and is_equal_approx(saved.core_value(key), value), "saved " + key)
		saved.clock.free()
		saved.free()
		cfg.set_core_value(Settings.CORE_SETTINGS[key][2], key)
	# A pre-traffic save must keep its selected tier when loading the new keys.
	cfg.apply_quality_preset(0)
	var legacy := ConfigFile.new()
	check(legacy.load(Settings.PATH) == OK, "load low preset")
	for key in ["traffic_cap", "traffic_distance"]:
		legacy.erase_section_key("core", key)
	check(legacy.save(Settings.PATH) == OK, "save legacy preset")
	var migrated := Settings.new()
	migrated.load_cfg()
	check(migrated.quality_preset == 0 and migrated.core_value("traffic_cap") == 24.
			and migrated.core_value("traffic_distance") == 160., "migrate low preset")
	migrated.clock.free()
	migrated.free()
	cfg.apply_quality_preset(2)
	hud.close_panels()


func routing(t: Traffic) -> void:
	var r := t.routes
	r.cache.clear()
	r.begin_frame(1, 1)
	var path := r.route(26, 78)
	check(path.size() >= 2 and path[0] == 26 and path[-1] == 78, "A* reachable")
	check(r.route(106, 88).is_empty(), "path budget")
	var hits := r.cache_hits
	check(r.route(26, 78) == path and r.cache_hits == hits + 1, "cache hit at zero budget")
	r.begin_frame(1, 1)
	check(not r.route(106, 88).is_empty() and r.cache.size() == 1 and not r.cache.has(Vector2i(26,78)), "bounded")
	r.begin_frame(1, 2)
	r.route(26, 78)
	var speed: float = t.graph.lanes[26].speed
	var count := t.cars.size()
	t.graph.lanes[26].speed = speed * .5
	t.graph.rebuilt.emit()
	check(r.cache.has(Vector2i(106,88)) and not r.cache.has(Vector2i(26,78)), "local edit invalidation")
	check(t.cars.size() == count and r.lanes[26].limit == speed * .5, "live edit retains cars")
	t.graph.lanes[26].speed = speed
	t.graph.rebuilt.emit()
	r.begin_frame(1, 0)
	check(r.cache.is_empty(), "cache disabled")


func simulate(game: Node) -> void:
	var t: Traffic = game.traffic
	var cfg: Node = game.settings
	var types := {}
	var changes := 0
	var overlaps := 0
	var moving := 0
	var far := 0
	var drivers := 0
	for tier in [0, 1, 3, 2]:
		cfg.apply_quality_preset(tier)
		var cap := roundi([24, 40, 66, 90][tier] * cfg.core_value("traffic_local_density"))
		var maximum := 0
		var camera := root.get_camera_3d()
		check(cfg.core_value("traffic_distance") == [160., 195., 230., 300.][tier], "range")
		var allocated := t.pool.size() + t.cars.size()
		for frame in (2400 if tier == 2 else 480):
			var previous := t.cars.duplicate() if frame < 40 else []
			t._process(1./60.)
			if frame < 40:
				for car in t.cars:
					if not previous.has(car):
						var p := car.previous.origin
						check(car.track.target < 0 and p.distance_to(t._center) >= 45., "spawn on lane outside minimum")
						check(camera != null and not camera.is_position_in_frustum(p+Vector3.UP), "off-screen spawn")
			maximum = maxi(maximum, t.cars.size())
			allocated = maxi(allocated, maximum)
			check(t.pool.size() + t.cars.size() == allocated, "pool matches peak allocation")
			if frame % 6:
				continue
			for car in t.cars:
				var track := car.track
				check(car.path.is_empty() or car.path[0] == track.lane, "route starts on current lane")
				var i := track.cars.find(car)
				if i > 0:
					var before: Traffic.Car = track.cars[i-1]
					if car.s - before.at(track) < car.half + before.half:
						overlaps += 1
				if car.speed > 1.:
					moving += 1
				if car.changing:
					changes += 1
				if car.lod == 2:
					far += 1
				types[Traffic.TRAITS[car.personality]] = true
			var shown: int = t.visuals._drivers[0][0].mesh.visible_instance_count
			check(shown <= cfg.core_value("traffic_driver_cap"), "driver cap")
			drivers = maxi(drivers, shown)
		print("tier ", tier, " peak ", maximum, " allocated ", t.cars.size()+t.pool.size())
		check(maximum == cap, "reach adjusted day target %d" % cap)
		check(t.cars.size()+t.pool.size() <= 90, "bounded pool")
	print("overlaps ", overlaps, " changes ", changes, " drivers ", drivers, " styles ", types)
	check(moving > 100 and changes > 0 and overlaps == 0, "moving, changing and separated")
	check(types.size() == 5 and drivers > 0, "driver assignment and display")
	check(far > 0 and t.find_children("*", "RayCast3D", true, false).is_empty(), "no traffic rays")
	check(t._physical.size() <= cfg.core_value("traffic_physics_cap"), "bounded near physics")
	check(t.cars.size() > 0, "traffic active")
	if t.cars.is_empty():
		return
	var first := t.cars[0]
	first.interacted = true
	var original: Vector3 = game._player.global_position
	game._player.global_position = Vector3(2000, 0, 2000)
	for frame in 10:
		t._process(.05)
		check(t.cars == [first] and first not in t.pool and not t.pool.is_empty(), "keep interacted only")
	first.interacted = false
	for i in 6:
		t._process(.05)
	check(t.cars.is_empty() and first in t.pool, "recycle far")
	var pool_total := t.pool.size()
	game._player.global_position = original
	cfg.clock.seconds = 3600.
	# The final sample may be between a far departure and a rate-limited refill.
	var peak := 0
	var departure := -1
	var refill_frames := ceili(60. / cfg.core_value("traffic_spawn_rate"))
	for frame in 300:
		var previous := t.cars.size()
		t._process(1./60.)
		peak = maxi(peak, t.cars.size())
		check(t.pool.size() + t.cars.size() == pool_total, "overnight pool reuse")
		if previous == t._target and t.cars.size() < previous:
			departure = frame
	print("night target ", t._target, " peak ", peak, " final ", t.cars.size(), " pool ", t.pool.size(),
			" allocated ", pool_total, " last departure frame ", departure)
	check(t._target == 17 and peak == 17, "overnight density")
	if t.cars.size() < t._target:
		check(departure >= 0, "night deficit follows a departure")
		var count := t.cars.size()
		for frame in refill_frames:
			t._process(1./60.)
			check(t.pool.size() + t.cars.size() == pool_total, "refill reuses pool")
			if t.cars.size() > count:
				print("night refill frame ", 300 + frame, " count ", t.cars.size())
				break
		check(t.cars.size() > count and t.cars.size() <= t._target, "refill within spawn interval")
	cfg.clock.seconds = 17.*3600.
	for frame in 480:
		t._process(1./60.)
		check(t.pool.size() + t.cars.size() == pool_total, "rush hour pool reuse")
	check(t.cars.size() <= 66 and t.cars.size() > 55, "rush hour capped")
	if not t.cars.is_empty():
		var near_car := t.cars[0]
		game._player.global_position = near_car.pose.origin
		cfg.set_core_value(0., "traffic_density")
		t._process(.05)
		check(t._target == 0 and near_car in t.cars, "density drop protects nearby cars")
		game._player.global_position = original
		cfg.set_core_value(1., "traffic_density")


func clean(t: Traffic) -> void:
	check(not t.is_processing() and not t.visible and t.cars.is_empty() and t.pool.is_empty(), "inactive")
	check(t.routes.cache.is_empty(), "routes drained")
	for track in t.routes.lanes + t.routes.turns.values():
		check(track.cars.is_empty(), "lane reservations drained")
	for batch in t.visuals._batches:
		check(batch.mesh.visible_instance_count == 0, "no visible instances")


func run() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".traffic_flow.%d" % OS.get_process_id()
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "settings backup")
	else:
		var game: Node = load("res://scenes/main.tscn").instantiate()
		root.add_child(game)
		for i in 6:
			await physics_frame
		var t: Traffic = game.traffic
		clean(t)
		settings_check(game)
		await game.switch_map("city", 0)
		for i in 10:
			await process_frame
		check(t.is_processing() and not t.cars.is_empty() and t.graph == game.lane_editor.graph, "live city traffic")
		routing(t)
		t.rng.seed = 202
		game.settings.set_core_value(false, "traffic_enabled")
		clean(t)
		game.settings.set_core_value(true, "traffic_enabled")
		simulate(game)
		await game.switch_map("room")
		clean(t)
		game.free()
		DirAccess.remove_absolute(path)
		if existed:
			check(DirAccess.rename_absolute(backup, path) == OK, "settings restore")
	print("traffic_flow_check: fails=", fails)
	quit(int(fails > 0))
