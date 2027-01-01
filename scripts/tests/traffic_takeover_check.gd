extends SceneTree

const Traffic = preload("res://scripts/traffic/city_traffic_system.gd")
const Settings = preload("res://scripts/game_settings.gd")
const Agent = preload("res://scripts/npc/npc_agent.gd")
const BASE := Vector3(0, 100, 0)
const DT := 1./60.
var fails := 0
var game: Node
var t: Traffic
var vs: VehicleSystem
var p: CharacterBody3D
var sp: Node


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
	hud._core_groups.traffic.get_parent().get_child(0).button_pressed = true
	for tier in [0, 1, 3, 2]:
		cfg.apply_quality_preset(tier)
		check(t._cfg.physics_cap == [2,3,4,6][tier] and t._cfg.driver_cap == t._cfg.physics_cap, "tier %d" % tier)
	var edits := {"traffic_takeover_speed": 1.7, "traffic_damage": .65, "traffic_impulse": 1.25,
		"traffic_accident_time": 28., "traffic_abandon_time": 95., "traffic_physics_cap": 3.,
		"traffic_physics_radius": 18., "traffic_driver_cap": 2.}
	for key in edits:
		var tap := (hud._core_controls[key] as HSlider).get_node("NumericInputTap")
		check(tap.visible, "numeric " + key)
		tap._open.call()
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
	check(t._cfg.takeover_speed == 2. and t._cfg.accident_time == 45., "speed and timeout defaults")
	cfg.set_core_value(false, "traffic_spawn")
	cfg.set_core_value(false, "car_doors")


func car(pos: Vector3, speed := 0., model := 0, distance := 35.) -> Traffic.Car:
	var c := Traffic.Car.new()
	c.track = t.routes.lanes[26]
	c.path = PackedInt64Array([26,34])
	c.model = model
	c.half = t.visuals.lengths[model]*.5
	c.s = c.track.length - distance
	c.pose.origin = pos
	c.previous = c.pose
	c.speed = speed
	c.lod = 0
	t._insert(c,c.track)
	t.cars.append(c)
	return c


func clear() -> void:
	while not t.cars.is_empty():
		t._release(t.cars.back())
	sp.clear_all()
	t._index_people()


func impact() -> void:
	t.set_process(false) # Hold the lane targets still. Run real Jolt steps.
	var c := car(BASE)
	var far := car(BASE + Vector3.LEFT * 60.)
	var sports := vs._spawn_car(BASE + Vector3.BACK * 9., 0., false, "city") as CarController
	vs.nearest = sports
	check(vs.try_enter(), "sports car")
	for i in 4:
		await physics_frame
	check(c.body is RigidBody3D and not c.crashed and not far.body, "near only, no scripted accidents")
	sports.linear_velocity = Vector3.FORWARD * 14.
	for i in 50:
		await physics_frame
		if c.crashed:
			break
	print("impact speed ",sports.linear_velocity," AI ", c.body.linear_velocity if c.body else null)
	check(c.crashed and c.speed == 0. and c.track.accidents == 1, "road obstacle from real contact")
	check(c.body and c.body.linear_velocity.length() > .1 and sports.linear_velocity.length() < 12., "momentum exchange")
	t._release(far)
	var follower := car(BASE + Vector3.BACK * 10., 9., 0, 45.)
	t._center = Vector3.ZERO
	t._advance(follower,.1)
	check(follower.speed < 9. and follower.obstacle_wait > 0., "brake for wreck")
	check(follower.changing != null, "bypass into clear lane")
	t._release(follower)
	vs.release_occupancy()
	t.junctions.time = c.crash_time + 44.
	t._process(.05)
	check(c in t.cars, "preserve until timeout")
	t.junctions.time += 6.
	t._process(.05)
	check(c not in t.cars and t.routes.lanes[26].accidents == 0, "clear obstacle and route cost")
	clear()
	t.set_process(true)


func pedestrian() -> void:
	p.global_position = BASE + Vector3.RIGHT*15.
	var c := car(BASE, 1.9)
	var a: Agent = sp._acquire()
	a.activate(sp.graph, sp.rng, BASE, 0, "female", "tourist", sp._factory.build_appearance(202,"female","tourist",{}), true)
	a.update_lod(225.)
	sp.agents.append(a)
	var attacks := []
	a.assault.connect(func(_victim, attacker): attacks.append(attacker))
	t._index_people()
	t._physics_process(DT)
	sp._vehicle_tick(DT, false)
	check(a.hp == 100. and not c.crashed, "low relative speed")
	c.speed = 8.
	c.pose.origin = BASE + Vector3.FORWARD * 4.
	c.last_sweep = BASE + Vector3.BACK * 4.
	sp._vehicle_tick(1., false)
	check(a.hp < 100. and a.vehicle_cooldown == 1.25 and a.ragdoll.sim != null, "sweep, cooldown and ragdoll")
	check(c.crashed and attacks == [c.body] and sp.police.remaining == 0., "AI attribution")
	clear()


func walking() -> void:
	p.global_position = BASE + Vector3.RIGHT * 18.
	p.velocity = Vector3.ZERO
	var c := car(p.global_position, 5.)
	t._physics_process(DT)
	var hp: float = p.get_hp()
	t._cfg.player_hits = false
	sp._vehicle_tick(DT, false)
	check(not c.crashed and p.get_hp() == hp, "walking damage disabled")
	t._cfg.player_hits = true
	sp._vehicle_tick(DT, false)
	check(c.crashed and p.get_hp() < hp and p.velocity.z < 0., "walking damage and push")
	clear()
	for i in 7:
		car(p.global_position + Vector3.RIGHT * i * 2.)
	t._center = p.global_position
	t._physics_process(DT)
	t._draw_cars()
	check(t._physical.size() == 4 and t.visuals._drivers[0][0].mesh.visible_instance_count == 4, "high preset limits")
	p.global_position += Vector3.RIGHT * 50.
	t._physics_process(DT)
	check(t._physical.is_empty(), "drop distant bodies")
	clear()


func boarding() -> void:
	var pos := BASE + Vector3.RIGHT * 28.
	for i in 7:
		var c := car(pos, 2.1, i)
		var entry := t.visuals.models[i]
		p.global_position = pos + Vector3(-2., .05, Traffic.Visuals.EYES[entry.id].z)
		t._center = p.global_position
		t._physics_process(DT)
		t._draw_cars()
		check(t.visuals._drivers[0][0].mesh.visible_instance_count == 1, "visible driver")
		vs._update_nearest()
		check(vs.nearest != t, "reject speeding car")
		c.speed = 2. if i == 0 else 0.
		vs._update_nearest()
		t._cfg.carjack = false
		check(not vs.try_enter() and c in t.cars, "recheck ownership")
		t._cfg.carjack = true
		vs._update_nearest()
		var count := vs.vehicles.size()
		var speed := c.speed
		if not vs.try_enter():
			check(false,"enter " + entry.id)
			clear()
			continue
		var v := vs.occupied as CarController
		check(v and v.fleet_entry.id == entry.id and not v.fleet_entry.recolourable and v.mass == entry.physics_profile.mass_kg, "model, paint and mass " + entry.id)
		check(v.global_position.is_equal_approx(pos) and is_equal_approx(v.linear_velocity.length(), speed), "pose and speed")
		check(v.passenger_seat_count() == (0 if i == 6 else 1), "passenger capacity")
		check(vs.vehicles.size() == count+1 and t.cars.is_empty() and not c.body and t._physical.is_empty(), "single owner")
		check(t.visuals._body[i].mesh.visible_instance_count == 0 and t.visuals._drivers[0][0].mesh.visible_instance_count == 0, "no ghost batch")
		check(sp.agents.size() == 1 and sp.agents[0].state == Agent.State.FLEE, "ejected pedestrian")
		check(vs.try_exit(), "exit")
		vs._update_nearest()
		check(vs.nearest == v and vs.try_enter() and vs.occupied == v and sp.agents.size() == 1, "same vehicle re-entry")
		vs.release_occupancy()
		clear()
		vs.vehicles.erase(v)
		v.free()


func exercise() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 8:
		await physics_frame
	t = game.traffic
	vs = game.vehicle_system
	p = game._player
	sp = game.npc_spawner
	settings_check()
	await game.switch_map("city", 4)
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
	sp.set_auto_spawn(false)
	clear()
	p.global_position = BASE + Vector3.RIGHT*2.
	await impact()
	pedestrian()
	walking()
	boarding()
	t.set_city_active(false)
	check(t._nearby.is_empty() and t._physical.is_empty(), "drained")
	game.free()


func run() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".traffic_takeover.%d" % OS.get_process_id()
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "settings backup")
	else:
		await exercise()
		DirAccess.remove_absolute(path)
		if existed:
			check(DirAccess.rename_absolute(backup, path) == OK, "settings restore")
	print("traffic_takeover_check: fails=", fails)
	quit(int(fails > 0))
