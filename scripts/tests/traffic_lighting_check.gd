extends SceneTree

const Traffic = preload("res://scripts/traffic/city_traffic_system.gd")
const Settings = preload("res://scripts/game_settings.gd")
const BASE := Vector3(0, 100, 0)
var fails := 0
var game: Node
var t: Traffic


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)


func settings_check() -> void:
	var cfg: Node = game.settings
	var hud: Node = game._hud
	cfg.set_numeric_input_mode(true)
	hud._btn_settings.pressed.emit()
	hud._weather_box.get_parent().get_child(0).button_pressed = true
	for group in ["traffic_light", "traffic_sound"]:
		hud._core_groups[group].get_parent().get_child(0).button_pressed = true
	for tier in [0, 1, 3, 2]:
		cfg.apply_quality_preset(tier)
		check(t._cfg.patch_cap == [0,2,4,6][tier] and t._cfg.loop_cap == [2,4,6,8][tier], "preset %d" % tier)
	var edits := {}
	for key in Settings.CORE_SETTINGS:
		var row: Array = Settings.CORE_SETTINGS[key]
		if row[0] in ["traffic_light","traffic_sound"] and row.size() > 3:
			edits[key] = row[2] + row[5]
	for key in edits:
		var tap := (hud._core_controls[key] as HSlider).get_node("NumericInputTap")
		check(tap.visible, "numeric " + key)
		tap._open.call()
		if not hud.numeric_input._edit or not tap.is_visible_in_tree():
			check(false, "input dialog " + key)
			continue
		hud.numeric_input._edit.text = str(edits[key])
		hud.numeric_input._confirm()
	var saved := Settings.new()
	saved.load_cfg()
	for key in edits:
		check(is_equal_approx(saved.core_value(key), edits[key]), "saved " + key)
		cfg.set_core_value(Settings.CORE_SETTINGS[key][2], key)
	saved.clock.free()
	saved.free()
	cfg.apply_quality_preset(2)
	hud.close_panels()
	cfg.set_core_value(false, "traffic_spawn")


func exercise() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 8:
		await physics_frame
	t = game.traffic
	settings_check()
	await game.switch_map("city", 4)
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(120.,1.,120.)
	collider.shape = shape
	floor_body.add_child(collider)
	floor_body.position = BASE - Vector3.UP*.5
	var wall := CollisionShape3D.new()
	var block := BoxShape3D.new()
	block.size = Vector3(2.,3.,.5)
	wall.shape = block
	wall.position = Vector3(3.,1.,-8.)
	floor_body.add_child(wall)
	root.add_child(floor_body)
	for i in 15:
		await physics_frame
	t.set_process(false)
	t.set_physics_process(false)
	t._center = BASE
	game.settings.clock.seek(0)
	var lights := t.lights
	var sound := t.sounds
	for group in [t.visuals, lights]:
		var batches: Array[Node] = group.find_children("*", "MultiMeshInstance3D", true, false)
		check(not batches.is_empty(), "traffic batches")
		for batch in batches:
			check(batch.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "manual interpolation")
			check(batch.custom_aabb == Traffic.Visuals.CITY_BOUNDS, "shared city bounds")
	check(t.light_level.call() == 1., "midnight")
	check(t.find_children("*","Light3D",true,false).is_empty(), "no dynamic lights")
	for i in range(8,0,-1):
		var car := Traffic.Car.new()
		car.track = t.routes.lanes[26]
		car.pose.origin = BASE + Vector3.RIGHT*i*3.
		car.half = 2.
		car.braking = i == 1
		t.cars.append(car)
		t._insert(car,car.track)
	t.junctions.time = 0.
	t._draw_cars()
	check(lights.patches.visible_instance_count == 4 and sound.loops.size() == 6, "caps")
	check(lights._probes[0].start.x == 3., "nearest first")
	check(lights._probes[0].length < 6. and lights._probes[1].length == 12., "wall clips nearest only")
	check(lights.lamps.visible_instance_count == 8, "night lamps")
	check(lights._tail == 1. and lights._head == 1., "night intensity")
	var mesh := lights.patches.mesh
	var turn = lights.approaches[39]
	check(lights.signs.visible and lights._phase.y == 0 and not t.junctions.permits(turn,5.,10.,0.), "red")
	t.junctions.time = 29.
	t._draw_cars()
	check(lights._phase.y == 2 and t.junctions.permits(turn,5.,10.,0.), "green")
	t.junctions.time = 0.
	game.settings.set_core_value(false,"traffic_signals")
	t._draw_cars()
	check(not lights.signs.visible and t.junctions.permits(turn,5.,10.,0.), "hidden signals release phase gate")
	t.horn_requested.emit(BASE)
	sound.effect("impact",BASE)
	sound.effect("squeal",BASE)
	check(sound.effects.size() == 3 and sound.samples.engine.loop_end == 11025, "sound samples")
	t.horn_requested.emit(BASE+Vector3.RIGHT)
	check(sound.effects.honk.position == BASE, "horn cooldown")
	check(lights._clearance(BASE+Vector3.RIGHT*58.,Vector3.RIGHT,12.) < 3., "bridge edge")
	var c := t.cars.front() as Traffic.Car
	var entering := Traffic.Car.new()
	entering.track = t.routes.lanes[39]
	entering.s = entering.track.length - 5.
	entering.path = PackedInt64Array([39,34])
	check(lights._indicator(entering) == 2, "right turn")
	c.crashed = true
	check(lights._indicator(c) == 3, "hazards")
	t.junctions.time = .5
	lights.begin(0.)
	check(lights._indicator(c) == 0, "blink off")
	c.crashed = false
	lights.submit(c,c.pose,2.)
	lights.submit(t.cars.back(),c.pose,2.)
	check(lights._used == 1 and lights._lit == 0, "independent daytime brake, no indicators")
	lights._put(c.pose, 2.6, 6., false, 1, false)
	check(lights._lit == 2 and lights._used == 1, "front and rear indicators only")
	lights._put(c.pose, 1.6, 2., false, 3, false)
	check(lights._lit == 6, "four hazard lenses")
	lights._put(c.pose,2.,2.,false,0,true)
	check(lights._used == 2, "reverse alone")
	t._cfg.reverse_lights = false
	lights._put(c.pose,2.,2.,false,0,true)
	check(lights._used == 2, "reverse switch")
	game.settings.set_core_value(false,"traffic_sound")
	game.settings.set_core_value(false,"traffic_auto_lights")
	t._draw_cars()
	check(lights.patches.mesh == mesh and lights.patches.visible_instance_count == 0, "reuse and hide")
	for emitter in sound.loops:
		check(not emitter.playing, "mute engines")
	t.set_city_active(false)
	check(lights.lamps.visible_instance_count == 0 and lights.indicators.visible_instance_count == 0 and not lights.signs.visible,"cleanup")
	game.queue_free()
	floor_body.queue_free()
	await process_frame


func run() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".traffic_lighting.%d" % OS.get_process_id()
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "settings backup")
	else:
		await exercise()
		DirAccess.remove_absolute(path)
		if existed:
			check(DirAccess.rename_absolute(backup, path) == OK, "settings restore")
	print("traffic_lighting_check: fails=", fails)
	quit(int(fails > 0))
