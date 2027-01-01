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
	cfg.apply_quality_preset(2)
	cfg.set_numeric_input_mode(true)
	hud._btn_settings.pressed.emit()
	hud._npc_box.get_parent().get_child(0).button_pressed = true
	hud._core_groups.npc_wanted.get_parent().get_child(0).button_pressed = true
	var edits := {"traffic_pursuers":1., "traffic_backup_time":13., "traffic_pursuit_speed":1.3,
		"traffic_block_distance":95., "traffic_block_cap":2., "traffic_block_gap":3.35}
	for key in edits:
		var tap := (hud._core_controls[key] as HSlider).get_node("NumericInputTap")
		check(tap.is_visible_in_tree(), "numeric " + key)
		tap._open.call()
		if not hud.numeric_input._edit:
			check(false,"assignment dialog")
			continue
		hud.numeric_input._edit.text = str(edits[key])
		hud.numeric_input._confirm()
	cfg.set_core_value(false,"traffic_beacons")
	var saved := Settings.new()
	saved.load_cfg()
	check(not saved.core_value("traffic_beacons"), "police switch saved")
	cfg.set_core_value(true,"traffic_beacons")
	for key in edits:
		check(is_equal_approx(saved.core_value(key),edits[key]), "saved " + key)
		cfg.set_core_value(Settings.CORE_SETTINGS[key][2],key)
	saved.clock.free()
	saved.free()
	hud.close_panels()
	cfg.set_core_value(false,"traffic_spawn")
	cfg.set_npc_auto_spawn(false)


func cruiser(id: int, s: float) -> Traffic.Car:
	var car := t._place_car(t.routes.lanes[id],s,1)
	t.police.on_spawn(car)
	return car


func theft() -> void:
	var sp: Node = game.npc_spawner
	var p: CharacterBody3D = game._player
	var patrol := cruiser(26,10.)
	patrol.pose = Transform3D(Basis.IDENTITY, BASE + Vector3.BACK*9.)
	patrol.previous = patrol.pose
	p.global_position = BASE + Vector3.LEFT*1.8
	t._center = p.global_position
	for mode in ["unseen","disabled","seen"]:
		patrol.pose.basis = Basis(Vector3.UP,PI if mode == "unseen" else 0.)
		t._cfg.report_theft = mode != "disabled"
		var car := t._place_car(t.routes.lanes[27],10.,0)
		car.pose = Transform3D(Basis.IDENTITY,BASE)
		car.previous = car.pose
		t._physics_process(.016)
		check(t.offer(p.global_position,INF) and not t.takeover(p.global_position).is_empty(), "takeover "+mode)
		check((sp.police.remaining > 0.) == (mode == "seen"),"theft witness "+mode)
		if mode == "seen":
			check(sp.police.center == BASE and sp.police.severity == 1,"existing circle")
			p.global_position = BASE + Vector3.RIGHT*2.
			sp.police.tick(.1,p.global_position)
			check(sp.police.center == p.global_position,"vehicle sight update")
			var seen: Vector3 = sp.police.center
			p.global_position = BASE + Vector3.RIGHT*65.
			sp.police.tick(.1,p.global_position)
			check(sp.police.center == seen,"lost sight")
			sp.police.reset()
			p.global_position = BASE
			var victim = sp.agents.back()
			victim.apply_damage(5.,{"attacker":t, "kind":"vehicle"})
			check(sp.police.remaining == 0. and victim.hp < 100.,"AI accident witnessed, no player blame")
		sp.clear_all()
	t._release(patrol)


func dismount() -> void:
	var sp: Node = game.npc_spawner
	var unit := cruiser(27,30.)
	var lane := unit.track
	sp.auto_enabled = true
	sp.police.remaining = sp.police.radius
	sp.police.center = lane.pose(39.).origin
	sp.police.on_foot = true
	t._center = sp.police.center
	t._cfg.dismount = false
	t.police.update(.5)
	check(not unit.parked and sp.agents.is_empty(),"dismount switch")
	t._cfg.dismount = true
	t.police.update(.5)
	check(unit.parked and lane.accidents == 1 and sp.police.count_officers() == 1, "safe stop and officer handoff")
	sp.clear_all()
	sp.auto_enabled = false
	check(lane.accidents == 0 and not unit.pursuing, "remove parked cruiser")
	if unit in t.cars:
		t._release(unit)


func dispatch() -> void:
	var police := t.police
	var wanted := police.wanted
	t._target = 66
	t._center = t.routes.lanes[34].pose(20.).origin
	var first := cruiser(26,12.)
	var second := cruiser(26,4.)
	t.routes.begin_frame(2,128)
	t._plan(first)
	t._advance(first,.1)
	check(first.s > 12. and first.cruiser and not first.pursuing, "rolling patrol")
	wanted.remaining = wanted.radius
	wanted.center = t._center
	wanted.heading = Vector3.RIGHT
	var civilian := t._place_car(first.track,26.,0)
	civilian.speed = 5.
	t.routes.begin_frame(2,128)
	police.update(.5)
	check(first.pursuing and not second.pursuing and first.path == PackedInt64Array([26,34]), "nearest takes graph route")
	t._advance(civilian,.1)
	check(civilian.yielding and civilian.changing == t.routes.lanes[27], "yield to right when clear")
	t._cfg.beacons = false
	police.update(.2)
	check(not civilian.yielding,"silent cruiser")
	t._cfg.beacons = true
	t._cfg.follow = false
	t._cfg.change = false
	t._cfg.ttc_enabled = false
	first.speed = 35.
	t._advance(first,.5)
	check(first.s + first.half < civilian.s - civilian.half,"never cross leader")
	t._release(civilian)
	var ped := CharacterBody3D.new()
	root.add_child(ped)
	ped.global_position = first.pose.origin - first.pose.basis.z*6.
	t._ped_cells[t._ped_cell(ped.global_position)] = [ped]
	first.speed = 25.
	t._advance(first,.5)
	check(first.pose.origin.distance_to(ped.global_position) > first.half and first.s < 26., "hard pedestrian stop")
	t._ped_cells.clear()
	ped.free()
	t._cfg.follow = true
	t._cfg.change = true
	t._cfg.ttc_enabled = true
	wanted.elapsed = 25.
	t.routes.begin_frame(2,128)
	police.update(.5)
	check(first.pursuing and second.pursuing and not second.path.is_empty() and second.path[-1] == 40, "backup heads to next junction")
	t._draw_cars()
	check(t.visuals._beacons[1].mesh.visible_instance_count == 2 and t.visuals._flash[0].emission_enabled,"emissive bars")
	var energy := t.visuals._flash[0].emission_energy_multiplier
	t.junctions.time += .17
	t._draw_cars()
	check(energy != t.visuals._flash[0].emission_energy_multiplier and t.find_children("*","Light3D",true,false).is_empty(), "alternate without lights")
	wanted.center = t.routes.lanes[26].pose(30.).origin
	t._center = wanted.center
	wanted.severity = 2
	t.routes.begin_frame(2,128)
	police.update(.5)
	check(police.blocks.size() == 1 and police.strength == 3, "repeated crime and duration")
	if police.blocks.is_empty():
		return
	var block: Traffic.Car = police.blocks[0]
	var lane := block.track
	var body := block.barrier
	check(lane.lane == 34 and lane.accidents == 1 and block in lane.cars,"ahead on straight, registered")
	check(block.pose.origin.distance_to(wanted.center) >= 80. and block.pose.origin.distance_to(wanted.center) <= 180., "block range")
	check(body.collision_layer == CarController.TRAFFIC_LAYER and is_equal_approx(6.5-body.get_child(1).shape.size.x,3.5), "partial collision width")
	var follower := t._place_car(lane,block.s-10.,0)
	follower.speed = 14.
	t._advance(follower,.4)
	check(follower.obstacle_wait > 0. and follower.s+follower.half < block.s-block.half, "traffic avoids barricade")
	t._release(follower)
	t.set_process(false)
	await physics_frame
	await physics_frame
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = CarController.TRAFFIC_LAYER
	var box := BoxShape3D.new()
	box.size = Vector3(2.2,1.5,12.)
	query.shape = box
	query.transform = block.pose.translated_local(Vector3(0.,.8,0.))
	var space := t.get_world_3d().direct_space_state
	check(not space.intersect_shape(query).is_empty(), "physical blockade")
	query.transform = block.pose.translated_local(Vector3(3.25,.8,0.))
	check(space.intersect_shape(query).is_empty(),"right lane drive-through corridor")
	wanted.reset()
	check(police.blocks.is_empty() and lane.accidents == 0 and body.collision_layer == 0 and not first.pursuing, "clear wanted")
	for reason in ["police","map"]:
		wanted.remaining = wanted.radius
		wanted.center = t._center
		wanted.severity = 3
		t.routes.begin_frame(2,128)
		police.update(.5)
		check(police.blocks.size() == 1,"restore block "+reason)
		if reason == "police":
			game.settings.set_npc_police(false)
			check(not first.cruiser and wanted.remaining == 0., "police disabled")
			game.settings.set_npc_police(true)
		else:
			t.set_city_active(false)
			check(t.cars.is_empty() and police.units.is_empty(),"map drained")
		check(police.blocks.is_empty() and lane.accidents == 0 and police.strength == 0,"cleanup "+reason)


func exercise() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 8:
		await physics_frame
	t = game.traffic
	settings_check()
	await game.switch_map("city",4)
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(120.,1.,120.)
	collider.shape = shape
	floor_body.add_child(collider)
	floor_body.position = BASE - Vector3.UP*.5
	root.add_child(floor_body)
	for i in 15:
		await physics_frame
	game.npc_spawner.set_physics_process(false)
	t.set_physics_process(false)
	game._player.set_physics_process(false)
	game.npc_spawner.clear_all()
	theft()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = BASE
	camera.rotation.x = PI*.5
	camera.current = true
	dismount()
	await dispatch()
	game.free()
	camera.free()
	floor_body.free()


func run() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".traffic_police.%d" % OS.get_process_id()
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "settings backup")
	else:
		await exercise()
		DirAccess.remove_absolute(path)
		if existed:
			check(DirAccess.rename_absolute(backup, path) == OK, "settings restore")
	print("traffic_police_check: fails=", fails)
	quit(int(fails > 0))
