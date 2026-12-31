extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Spawner = preload("res://scripts/npc/npc_spawner.gd")
const DT := 1. / 60.
var fails := 0
var sp := Spawner.new()
var hero := CharacterBody3D.new()

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)

func box(pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	body.position = pos
	root.add_child(body)
	return body

func spawn(pos: Vector3, model := true) -> Agent:
	var a := sp._acquire()
	var kind: String = sp.graph.categories[0]
	var desc := sp._factory.build_appearance(646, "female", kind, {}) if model else {}
	a.activate(sp.graph, sp.rng, pos, 0, "female", kind, desc, true)
	sp.agents.append(a)
	return a

const Ballistics = preload("res://scripts/weapons/ballistics.gd")
var gun := Ballistics.new()

func fire(at: Vector3) -> void:
	var shot := gun.fire_projectile(at + Vector3.BACK*2.,Vector3.FORWARD,"pistol")
	if gun._step(shot,DT) and not shot.hit_body:
		gun._step(shot,DT)

func run() -> void:
	root.add_child(hero)
	root.add_child(sp)
	sp.setup(hero)
	sp.set_physics_process(false)
	sp.graph.load_graph()
	sp.rng.seed = 647
	root.add_child(gun)
	gun.set_physics_process(false)
	gun._host = hero
	box(Vector3(0,-.1,0),Vector3(50,.2,50))
	box(Vector3(0,1,-3),Vector3(50,3,.2))
	var a := spawn(Vector3.ZERO)
	await physics_frame
	check(a.hp == 100., "fresh")
	var sk := a.character.get_node("Skeleton3D") as Skeleton3D
	for key in ["neck_01","spine_03","lowerarm_l","calf_r","foot_l"]:
		var pos := sk.to_global(Agent.Damage.point(sk,key))
		if key == "neck_01":
			pos = pos.lerp(sk.to_global(Agent.Damage.point(sk,"head")),.45)
		var part: String = {"neck_01":"neck","spine_03":"body","lowerarm_l":"arm","calf_r":"leg","foot_l":"foot"}[key]
		fire(pos)
		check(a.hp < 100. and a.injury == part and a.reaction == "hit_chest",key+" gun "+a.injury)
		if part == "neck":
			check(a.hp < 35.,"neck bonus")
		if part == "leg":
			a.hit_left = 0.
			a.advance_animation(.05)
			check(a.player.current_animation == "life/limp_walk","limp gait")
			a.player.play("idle")
			a.player.seek(0.,true)
			fire(pos)
			check(a.injury == "crawl","accumulated leg damage")
		a.advance_animation(.05)
		a.hit_left = 0.
		a.advance_animation(.05)
		check(a.state == Agent.State.FLEE,"escape")
		if part == "leg":
			check(a.player.current_animation == "life/getup","fall transition "+a.player.current_animation+" "+str(a._fall_left))
			a._fall_left = 0.
			a.advance_animation(.05)
			check(a.player.current_animation == "life/crawl","crawl clip")
		if part == "foot":
			check(a.player.current_animation == "walk" and a.wound_bone == key,"drag left foot")
		if part == "body":
			check(a.player.current_animation == "life/hurt_walk","clutch")
		a.reset_damage()
		a.player.play("idle")
		a.player.seek(0.,true)
	check(gun.decal_count() >= 5 and gun._decals[0].get_parent() is BoneAttachment3D and gun._decals[0].has_node("Blood"),"attached decal")
	var hole := gun._decals[0] as MeshInstance3D
	var initial := hole.global_position
	var neck := sk.find_bone("neck_01")
	sk.set_bone_pose_position(neck,sk.get_bone_pose_position(neck)+Vector3.UP*.15)
	await process_frame
	await process_frame
	check(initial.distance_to(hole.global_position) > .12,"decal tracks moving bone")
	a.player.seek(0.,true)
	a.apply_damage(4.,{"part":"arm"})
	a.end_reaction()
	a.move_tick(.5)
	check(a.hp == 98.,"gradual healing")
	a.move_tick(.5)
	check(a.injury == "","recovered")
	fire(sk.to_global(Agent.Damage.point(sk,"head")+Vector3.UP*.07))
	check(a.is_dead() and a.collision_layer == 0 and a.ragdoll.sim != null,"head kill")
	if a.ragdoll.sim:
		check(a.ragdoll.sim.get_child_count() == 12 and a.ragdoll.sim.is_simulating_physics(),"physical bones")
	await physics_frame
	await physics_frame
	var head := a.ragdoll.sim.get_child(3) as PhysicalBone3D
	var before := head.global_position
	for i in 10:
		await physics_frame
	check(before.distance_to(head.global_position) > .02,"ragdoll moves")
	for i in 120:
		await physics_frame
	check(head.global_position.y > 0. and head.global_position.y < .65,"settled head "+str(head.global_position))
	for i in 4:
		var next := spawn(Vector3(i+1,0,0))
		next.apply_damage(100.,{"dir":Vector3.RIGHT})
	check(Agent.Damage.active.size() == 4 and not a.ragdoll.sim,"oldest frozen")
	var distant := sp.agents.back() as Agent
	distant.update_lod(80*80)
	check(distant.lod == Agent.LOD.FAR and not distant.ragdoll.sim and Agent.Damage.active.size() == 3,"LOD freezes physics")
	distant.update_lod(0.)
	check(not distant.ragdoll.sim and distant.is_dead(),"no resurrection")
	sp._tick_agents(19.,Vector3.ZERO)
	check(a.state == Agent.State.DEAD and a.velocity == Vector3.ZERO and a._fade_meshes[0].transparency > .4,"corpse fade")
	sp._tick_agents(1.1,Vector3.ZERO)
	check(sp.agents.is_empty() and Agent.Damage.active.is_empty(),"recycled")
	var reused := spawn(Vector3.ZERO)
	check(reused == a and a.visible and a.hp == 100. and a.collision_layer == 2 and not a.ragdoll.sim and a.injury == "","pool reset")
	a.update_lod(45*45)
	a.apply_damage(100.,{})
	check(not a.ragdoll.sim and a.player.current_animation == "life/death","cheap death")
	sp.set_damage(false,false)
	check(sp.agents.is_empty(),"disable clears corpses")
	a = spawn(Vector3.ZERO)
	a.apply_damage(100.,{})
	check(a.hp == 100.,"disabled")
	sp.clear_all()
	gun.clear_decals()
	for i in 70:
		fire(Vector3(6,1,0))
	check(gun.decal_count() == 64,"world FIFO")
	gun.decals_enabled = false
	fire(Vector3(6,1,0))
	check(gun.decal_count() == 0,"decals disabled")
	sp.set_damage(true,true)
	await melee()
	print("v0647_npc_damage_check: fails=",fails)
	quit(int(fails > 0))

func melee() -> void:
	var main := Node3D.new()
	var player = load("res://scenes/characters/tifa.tscn").instantiate()
	main.add_child(player)
	player.position = Vector3(8,0,8)
	root.add_child(main)
	for i in 24:
		await process_frame
	player.set_play_mode(1)
	for i in 12:
		await physics_frame
	sp.setup(player)
	sp.set_damage(false,false)
	check(not player.get_weapons().ballistics.decals_enabled and not sp.damage_enabled,"settings off")
	sp.set_damage(true,true)
	check(player.get_weapons().ballistics.decals_enabled and sp.damage_enabled,"settings on")
	player._pitch = -.36
	var forward := Basis(Vector3.UP,player._yaw)*Vector3.FORWARD
	for kick in [false,true]:
		var a := spawn(player.global_position + forward*.68)
		check(player.attack(kick),"attack")
		while player.melee.current != "":
			await physics_frame
		check(a.hp == (77. if kick else 88.) and a.reaction == ("hit_knockback" if kick else "hit_head"),"melee "+str(kick)+" hp "+str(a.hp))
		sp._release(a)
	main.queue_free()
	await process_frame
