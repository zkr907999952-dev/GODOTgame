extends "res://scripts/tests/v0647_npc_damage_check.gd"

func motion(bone: PhysicalBone3D) -> Vector3:
	return PhysicsServer3D.body_get_state(bone.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)

func settings_check() -> void:
	var settings := preload("res://scripts/game_settings.gd").new()
	var hud := preload("res://scripts/hud.gd").new()
	hud.add_child(hud.pair_menu)
	hud.pair_menu.setup(hud)
	var panel := VBoxContainer.new()
	for definition in settings.CORE_SETTINGS.values():
		hud._core_groups[definition[0]] = panel
	hud._build_core_controls(settings)
	for key in ["npc_bullet_push","npc_player_push"]:
		check(settings.core_value(key) == true and hud._core_controls[key] is BaseButton, key)
	for key in ["npc_bullet_force","npc_player_force"]:
		var slider: HSlider = hud._core_controls[key]
		check(slider.value == 1. and slider.get_meta("numeric_setting").key == key, key)
	panel.free()
	hud.free()
	settings.clock.free()
	settings.free()

func run() -> void:
	settings_check()
	root.add_child(hero)
	root.add_child(sp)
	sp.setup(hero)
	sp.set_physics_process(false)
	sp.graph.load_graph()
	sp.rng.seed = 655
	root.add_child(gun)
	gun.set_physics_process(false)
	gun._host = hero
	box(Vector3(0,-.1,0),Vector3(50,.2,50))
	var player = load("res://scenes/characters/tifa.tscn").instantiate()
	player.position = Vector3(8,0,8)
	var main := Node3D.new()
	main.add_child(player)
	root.add_child(main)
	player.set_physics_process(false)
	var a := spawn(Vector3.ZERO)
	await physics_frame
	var sk := a.character.get_node("Skeleton3D") as Skeleton3D
	var target := sk.to_global(Agent.Damage.point(sk,"head")+Vector3.UP*.07)
	var shot := gun.fire_projectile(target + Vector3.BACK*2.,Vector3.FORWARD,"pistol")
	gun._step(shot, DT)
	check(a.is_dead() and a.ragdoll.sim != null, "lethal round")
	if a.ragdoll.sim:
		var head := a.ragdoll.sim.get_child(3) as PhysicalBone3D
		check(is_equal_approx(-motion(head).z * head.mass, 7.), "single head impulse "+str(motion(head)))
		for bone in a.ragdoll.sim.get_children():
			check(bone.get_rid() in shot.skip, "penetration excludes "+str(bone.bone_name))
			if bone != head:
				check(motion(bone).is_zero_approx(), "no secondary impulse")
		await physics_frame
		await physics_frame
		a.corpse_tick(6.)
		check(a.ragdoll.sim != null, "nearby corpse remains interactive")
		var arm := a.ragdoll.sim.get_child(5) as PhysicalBone3D
		var before := motion(arm)
		a.core_options.npc_bullet_force = 2.
		fire(arm.global_position)
		check(gun.last_body.collider == arm and gun.last_body.bone == arm.bone_name, "actual corpse bone")
		check(is_equal_approx((before.z-motion(arm).z)*arm.mass,14.), "scaled corpse impulse "+str(motion(arm)-before))
		a.core_options.npc_bullet_push = false
		before = motion(arm)
		fire(arm.global_position)
		check(motion(arm) == before, "disabled corpse impulse")
		player._core_options.npc_player_push = false
		player._apply_core_setting("npc_player_push")
		check(not (player.collision_mask & Agent.Damage.PUSH_LAYER), "player off")
		player.collision_mask = 3 | Agent.Damage.PUSH_LAYER
		player._restore_npc_push_layer()
		check(player.collision_mask == 3, "stale vehicle mask restored without changing other layers")
		player._core_options.npc_player_push = true
		player._apply_core_setting("npc_player_push")
		player.global_position = Vector3(0,0,.65)
		var incoming := Vector3.FORWARD * 30.
		player.velocity = incoming
		player.move_and_slide()
		var touched: PhysicalBone3D
		for i in player.get_slide_collision_count():
			touched = player.get_slide_collision(i).get_collider() as PhysicalBone3D
			if touched:
				break
		check(touched != null, "player capsule contacts corpse")
		if touched:
			before = motion(touched)
			player._push_npc_bones(Vector3.ZERO,DT)
			check(motion(touched) == before, "idle contact")
			player._core_options.npc_player_force = .5
			player._push_npc_bones(incoming,DT)
			check(is_equal_approx(before.distance_to(motion(touched))*touched.mass,1.2), "scaled player push")
	# Force the entry point closer to the pelvis than the named bone.
	var named := spawn(Vector3(-2,0,0))
	named.core_options.npc_bullet_push = true
	named.core_options.npc_bullet_force = 1.
	named.apply_damage(100.,{"bone":"head","entry":named.global_position + Vector3.UP})
	check(motion(named.ragdoll.sim.get_child(3)).z < -4., "named bone wins over proximity")
	named.ragdoll.freeze()
	var off := spawn(Vector3(2,0,0))
	off.core_options.npc_bullet_push = false
	off.apply_damage(100.,{"bone":"head"})
	check(motion(off.ragdoll.sim.get_child(3)).is_zero_approx(), "disabled killing shot")
	for kind in ["kick","vehicle"]:
		var victim := spawn(Vector3(sp.agents.size()*2,0,0))
		victim.apply_damage(100.,{"kind":kind,"impulse":Vector3.RIGHT*8.})
		var total := 0.
		for bone in victim.ragdoll.sim.get_children():
			total += motion(bone).x * bone.mass
		check(is_equal_approx(total,8.), kind+" preserved")
	spawn(Vector3(10,0,0)).vehicle_hit(Vector3.RIGHT*5.)
	check(Agent.Damage.active.size() == 4 and not a.ragdoll.sim, "shared cap")
	sp.clear_all()
	check(Agent.Damage.active.is_empty(), "pool cleanup")
	print("v0655_npc_ragdoll_push_check: fails=",fails)
	quit(int(fails > 0))
