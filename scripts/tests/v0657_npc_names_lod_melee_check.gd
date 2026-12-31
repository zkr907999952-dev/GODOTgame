extends "res://scripts/tests/v0647_npc_damage_check.gd"

const Melee = preload("res://scripts/melee_combat.gd")

func check_settings() -> void:
	var s := preload("res://scripts/game_settings.gd").new()
	check(s.core_value("npc_flee_speed") == 3.2 and s.core_value("npc_punch_combo_window") == 4., "defaults")
	var cfg := ConfigFile.new()
	cfg.set_value("core", "npc_flee_speed", 4.4)
	s._load_core(cfg)
	check(s.core_value("npc_flee_speed") == 3.2, "legacy default")
	cfg.set_value("core", "npc_flee_speed", 4.3)
	s._load_core(cfg)
	check(is_equal_approx(s.core_value("npc_flee_speed"), 4.3), "custom speed")
	cfg.set_value("core", "npc_flee_run_anim", false)
	cfg.set_value("core", "npc_flee_speed", 4.4)
	cfg.set_value("core", "npc_lod_near", 80.)
	cfg.set_value("core", "npc_lod_mid", 30.)
	cfg.set_value("core", "npc_lod_far", 50.)
	s._load_core(cfg)
	check(is_equal_approx(s.core_value("npc_flee_speed"), 4.4), "new explicit 4.4")
	check(s.core_value("npc_lod_mid") == 81. and s.core_value("npc_lod_far") == 82., "ordered saved ranges")
	s.clock.free()
	s.free()


func momentum(a: Agent) -> Vector3:
	var total := Vector3.ZERO
	for bone: PhysicalBone3D in a.ragdoll.sim.get_children():
		var v: Vector3 = PhysicsServer3D.body_get_state(bone.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		total += v * bone.mass
	return total


func swing(m: Melee, at: Vector3, kick: bool) -> void:
	m._targets.clear()
	m.current = "attack"
	m._last_kick = kick
	m._volume.radius = .08
	for i in 2:
		m._sweep_pedestrians(hero, at, at, Vector3.RIGHT)


func check_push(a: Agent) -> void:
	var m := Melee.new()
	var sim := a.ragdoll.sim
	var hp := a.hp
	var pos: Vector3 = sim.get_child(0).global_position
	a.core_options.npc_melee_push = false
	var initial := momentum(a)
	swing(m, pos, true)
	check(momentum(a).is_equal_approx(initial) and a.hp == hp, "melee push off")
	a.core_options.erase("npc_melee_push")
	for kick in [false, true]:
		var before := momentum(a)
		swing(m, pos, kick)
		check(a.hp == hp and a.ragdoll.sim == sim, "push preserves simulation and health")
		check(is_equal_approx((momentum(a) - before).x, 8.4 if kick else 4.2), "one push per swing " + str(kick))


func run() -> void:
	check_settings()
	root.add_child(hero)
	root.add_child(sp)
	root.add_child(gun)
	gun.set_physics_process(false)
	sp.setup(hero)
	sp.set_physics_process(false)
	sp.graph.load_graph()
	sp.graph._boxes.clear() # Flat test floor has no city exclusion zones.
	sp.rng.seed = 657
	box(Vector3(0,-.1,0),Vector3(50,.2,50))
	var a := spawn(Vector3.ZERO)
	await physics_frame
	var label := a.get_node("Label") as Label3D
	check(Agent.names.female.size() == 62 and Agent.names.male.size() == 62, "name pools")
	var first := a.pedestrian_name
	check(first in Agent.names.female and label.text == first, "female name")
	a.core_options.npc_show_model_name = true
	sp._apply_core_setting("npc_show_model_name")
	check(label.text == "F " + a.category, "model label")
	a.core_options.npc_show_model_name = false
	sp._apply_core_setting("npc_show_model_name")
	a.core_options.npc_label_distance = 20.
	a.update_label(17*17)
	check(is_equal_approx(label.modulate.a, .5), "scaled fade")
	a.core_options.npc_labels = false
	a.update_label(0.)
	check(not label.visible, "labels off")
	a.core_options.npc_labels = true
	a.core_options.npc_flee_speed = 2.
	a.flee(Vector3.BACK)
	check(a.think_due(), "immediate steering")
	a.think()
	check(not a._direction.is_zero_approx(), "immediate escape")
	for sample in [[40,0],[41,1],[75,1],[76,2],[110,2],[111,3],[0,0]]:
		a.update_lod(sample[0] ** 2)
		a.advance_animation(.21)
		check(a.lod == sample[1] and label.text == first, "LOD and stable name " + str(sample))
		if a.player:
			check(a.player.current_animation == "run", "run at animated tier")
	a.core_options.erase("npc_flee_speed")
	a._reaction_left = .1
	a.move_tick(DT)
	check(is_equal_approx(a.velocity.slide(Vector3.UP).length(), 3.2), "no slowdown")
	a.core_options.npc_lod_extended = false
	a.update_lod(30*30)
	check(a.lod == Agent.LOD.MID, "legacy ranges")
	a.core_options.npc_lod_extended = true
	a.core_options.npc_lod_near = 35.
	a.update_lod(30*30)
	check(a.lod == Agent.LOD.NEAR, "custom ranges")
	a.core_options.clear()
	sp._release(a)
	check(a.pedestrian_name.is_empty(), "released name")
	a = sp._acquire()
	a.activate(sp.graph, sp.rng, Vector3.ZERO, 0, "male", "office", sp._factory.build_appearance(657,"male","office",{}), true)
	sp.agents.append(a)
	check(a.pedestrian_name in Agent.names.male and a.get_node("Label").text == a.pedestrian_name, "male reuse")
	var m := Melee.new()
	for i in 3:
		var sk := a.character.get_node("Skeleton3D") as Skeleton3D
		swing(m, sk.to_global(Agent.Damage.point(sk, "pelvis")), false)
		check(a.hp == 100. - 12. * (i+1), "distinct punch " + str(i))
		if i < 2:
			a.advance_animation(.05)
			check(a.reaction == "hit_head" and a.player.current_animation == "life/hit_head" and not a.ragdoll.sim, "punch reaction")
	check(a.recovery == Agent.Recovery.SIMULATING, "third punch")
	if a.ragdoll.sim:
		await physics_frame
		check_push(a)
		a.move_tick(3.1)
		check(a.recovery == Agent.Recovery.DOWN, "settled")
		a.move_tick(3.)
		check(a.recovery == Agent.Recovery.GETUP, "getting up")
		a.move_tick(5.)
		check(a.recovery == Agent.Recovery.NONE and a.state == Agent.State.FLEE, "recovered")
	sp.clear_all()
	a = spawn(Vector3.ZERO)
	a.apply_damage(12., {"kind":"punch"})
	a.move_tick(4.1)
	for i in 2:
		a.apply_damage(12., {"kind":"punch"})
	check(not a.ragdoll.sim, "expired punch")
	a.apply_damage(23., {"kind":"kick", "origin":Vector3.LEFT})
	check(a.hp == 41. and a.ragdoll.sim != null and momentum(a).x > 10., "kick away")
	a.apply_damage(100., {"kind":"gun"})
	await physics_frame
	check(a.is_dead() and a.ragdoll.sim != null, "death supersedes recovery")
	if a.ragdoll.sim:
		check_push(a)
	sp.clear_all()
	a = spawn(Vector3.ZERO)
	a.core_options.npc_kick_ragdoll = false
	a.apply_damage(23., {"kind":"kick"})
	check(a.hp == 77. and not a.ragdoll.sim, "kick knockdown off")
	a.core_options.npc_punch_ragdoll_count = 2.
	a.core_options.npc_punch_combo_window = .5
	a.apply_damage(12., {"kind":"punch"})
	a.move_tick(.6)
	a.apply_damage(12., {"kind":"punch"})
	check(not a.ragdoll.sim, "short window")
	a.apply_damage(12., {"kind":"punch"})
	check(a.ragdoll.sim != null, "custom count")
	sp.clear_all()
	check(Agent.Damage.active.is_empty(), "cap cleanup")
	print("v0657_npc_names_lod_melee_check: fails=", fails)
	quit(int(fails > 0))
