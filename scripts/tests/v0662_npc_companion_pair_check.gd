extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const OPTION := "npc_companion_pair"
var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL "+label)


func point(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(bone)).origin


func check_stomp(core: Core, sk: Skeleton3D, foot: String, label: String) -> void:
	var low := INF
	var high := -INF
	var drop := 0.
	for i in 24:
		core._process(core._config.clip.dur/24.)
		var height := sk.to_global(point(sk,foot)).y
		low = minf(low,height)
		high = maxf(high,height)
		drop = maxf(drop,high-height)
	print(label," foot y ",low,"..",high)
	# Clone IK lands on the abdomen, above the standing foot height.
	var travel := .28 if core.stomp else .35
	check(high>.55 and drop>travel,label+" lift and return")


func run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	var hero = game._player
	hero.set_play_mode(1)
	game._hud.close_panels()
	for i in 5:
		await process_frame
	var sp = game.npc_spawner
	sp.graph.load_graph()
	sp.visible = true
	var a: Agent = sp._acquire()
	var kind: String = sp.graph.categories[0]
	var pos: Vector3 = hero.global_position+Vector3.RIGHT
	a.activate(sp.graph,sp.rng,pos,0,"female",kind,sp._factory.build_appearance(646,"female",kind,{}),true)
	sp.agents.append(a)
	a.recruited = true
	var sys = game.companion_system
	var core: Core = sys.pair_interactions()
	var menu = game._hud.pair_menu
	var sk: Skeleton3D = a.character.get_node("Skeleton3D")
	check(game.settings.core_value(OPTION) and game._hud._core_controls[OPTION].text=="路人同伴分身互动","default toggle")
	for key in game.settings.CORE_SETTINGS:
		var row: Array = game.settings.CORE_SETTINGS[key]
		if row[0]=="npc_recruitment" and row.size()>3:
			check(game._hud._core_controls[key].get_meta("numeric_setting",{}).get("key")==key,key)
	menu.refresh(sys)
	check(menu.target==a and menu.visible,"menu target")
	menu.toggle()
	check(menu.choices.get_child_count()==7,"NPC choices")
	for button in menu.choices.get_children():
		check(not button.text.begins_with("拳交"),"hidden")
	for i in range(1,4):
		check(not core.begin("pair_fisting_"+str(i),a),"blocked "+str(i))
	menu.choose("mutual_caress_1")
	for i in 60:
		await process_frame
	check(core.state==Core.State.ACTIVE and a.pair_active,"menu playback")
	core.abort()
	for id in ["mutual_caress_1","pair_finger_navel","pair_dagger_belly","pair_stomp_belly",
			"pair_belly_strike_1","pair_belly_strike_2","pair_belly_strike_3"]:
		for role in ["actor","receiver"]:
			var label: String = id+" "+role
			if not core.begin(id,a,role):
				check(false,label+" start")
				continue
			core._process(.3)
			core._process(1.)
			check(core.state==Core.State.ACTIVE and core.npc_pair!=null,label+" active")
			check(core.surfaces.is_empty() and core.feedback.is_empty() and not core.strike and not core.navel and not core.stomp and not core.fist,label+" no contact or deformation")
			if id=="pair_stomp_belly":
				var kit: bool = role=="receiver"
				check_stomp(core,sk if kit else hero.get_skeleton(),"foot_r" if kit else "R_Foot_a",label)
				var lying: Skeleton3D = hero.get_skeleton() if kit else sk
				check(lying.to_global(point(lying,"C_Hip_a" if kit else "pelvis")).y-hero.global_position.y<.4,label+" lying")
			var spine := point(sk,"neck_01")
			var wrist := point(sk,"hand_r")
			var torso := 0.
			var arm := 0.
			for i in 12:
				core._process(core._config.clip.dur/12.)
				torso = maxf(torso,spine.distance_to(point(sk,"neck_01")))
				arm = maxf(arm,wrist.distance_to(point(sk,"hand_r")))
			check(torso>.0001 and arm>.0001,label+" motion "+str([torso,arm]))
			check(a.player.current_animation.begins_with("pair/"),label+" baked")
			core.finish()
			core._process(1.)
			check(not a.pair_active and not hero.input_locked and a.player.current_animation in ["idle","walk","run"],label+" restore")
	var id := "pair_dagger_belly"
	check(core.begin(id,a),"toggle start")
	game.settings.set_core_value(false,OPTION)
	core._process(.01)
	menu.refresh(sys)
	check(not menu.target and not core.begin(id,a) and not a.pair_active,"disabled")
	game.settings.set_core_value(true,OPTION)
	check(core.begin(id,a),"travel start")
	sys.depart()
	check(not a.pair_active and not hero.input_locked and not sys._partner,"travel abort")
	sys.arrive()
	check(core.begin(id,a),"dismiss start")
	a.recruited = false
	core._process(.01)
	check(not a.pair_active and not sys._partner,"dismissed")
	a.update_lod(3600.)
	check(a.lod!=Agent.LOD.NEAR,"LOD restored")
	a.recruited = true
	a.update_lod(0.)
	check(a.character.get_node("Skeleton3D")==sk,"same near rig")
	check(a.edit_outfit("female:Gown",true) or "female:Gown" in a.appearance.parts,"wardrobe")
	a.start_undress(false)
	check(a.undressing() and not core.begin(id,a),"undress exclusion")
	for i in 100:
		a.advance_animation(.1)
	check("female:Gown" not in a.appearance.parts,"strip")
	check(core.begin(id,a),"ragdoll start")
	core._process(.3)
	core._process(.3)
	a._start_recovery(Vector3.RIGHT,"vehicle")
	core._process(.01)
	check(not a.pair_active and not hero.input_locked and a.ragdoll.sim!=null,"live ragdoll")
	a.reset_damage()
	a.advance_animation(.016)
	check(core.begin(id,a),"death start")
	a.damage_enabled = true
	a.apply_damage(200.,{"kind":"gun"})
	core._process(.01)
	check(not a.pair_active and not hero.input_locked and a.ragdoll.sim!=null,"death ragdoll")
	a.ragdoll.freeze()
	game.spawn_clone(pos)
	for i in 4:
		await process_frame
	var clone = game.get_clones()[0]
	check(sys.set_companion(clone,true) and core.begin(id,clone) and core.navel!=null,"clone start")
	core.abort()
	for role in ["actor","receiver"]:
		var label := "clone stomp "+str(role)
		if not core.begin("pair_stomp_belly",clone,role):
			check(false,label+" start")
			continue
		core._process(.3)
		core._process(1.)
		check(core.stomp!=null and core.npc_pair==null,label+" solver")
		check_stomp(core,core.actor.get_skeleton(),"R_Foot_a",label)
		core.abort()
	print("v0662_npc_companion_pair_check: fails=",fails)
	quit(int(fails>0))
