extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const Pads = preload("res://scripts/interaction/finger_pose_solver.gd")
var fails := 0
var rebuilds := 0
var errors := []
var history := []
var flips := 0
var last := {}
var jitter := 0.0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails<12:
			push_error("FAIL "+label)


func run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	var p = game._player
	p.set_play_mode(1)
	game._hud.close_panels()
	for i in 5:
		await process_frame
	game.spawn_clone(p.global_position+Vector3.RIGHT)
	for i in 4:
		await process_frame
	var c = game.get_clones()[0]
	var sys = game.companion_system
	check(sys.set_companion(c,true),"recruit")
	var core: Core = sys.pair_interactions()
	core.changed.connect(func(state): history.append(state))
	var mats := []
	var meshes := {}
	for actor in [p,c]:
		var rig = actor.get_organs()
		for mi in rig.skin_meshes:
			meshes[mi] = mi.mesh
			mi.mesh.changed.connect(func(): rebuilds+=1)
		mats.append(rig._skin_mats[0])
	var menu = game._hud.pair_menu
	menu.refresh(sys)
	check(menu.open_button.is_visible_in_tree(),"near")
	var start: Vector3 = c.global_position
	c.global_position += Vector3.RIGHT*4
	menu.refresh(sys)
	check(not menu.open_button.is_visible_in_tree(),"far")
	c.global_position = start
	menu.refresh(sys)
	var touch = game._hud._touch
	var center: Vector2 = menu.open_button.get_global_rect().get_center()
	touch._on_down(42,center)
	check(touch.fingers[42].role=="ui","touch capture")
	touch._on_up(42,center)
	menu.open_button.pressed.emit()
	check(menu.panel.visible and menu.choices.get_child_count()>0,"open")
	if not menu.panel.visible:
		quit(1)
		return
	var entry = menu.choices.get_child(0)
	check(entry.text=="手淫1" and core.list_interactions()[0].id=="mutual_caress_1","registry")
	check(FileAccess.get_file_as_string("res://assets/characters/tifa/pair-clips.json").find("C_Head_a")==-1,"head")
	game.run_action("escape")
	check(not menu.panel.visible and not p.input_locked,"cancel")
	game.run_action("pair_menu")
	menu.choices.get_child(0).pressed.emit()
	for i in 55:
		await process_frame
	check(history==[1,2,3],"active "+str(history))
	if core.state!=Core.State.ACTIVE:
		quit(1)
		return
	var origin: Vector3 = p.global_position
	for frame in 400:
		if frame==200:
			p.toggle_control_view()
		# Before physics overwrites the previous rendered pose with locomotion.
		await physics_frame
		check(p._camera.global_transform.is_finite() and p.pair_framing==1.,"framing")
		for i in 2:
			var sk: Skeleton3D = core.surfaces[i].skeleton
			for side in ["L_","R_"]:
				var chest: bool = (side=="L_") == (i==0)
				var region := ("nipple_r" if i==0 else "nipple_l") if chest else "pelvis_front"
				var hit: Dictionary = core.snapshots[1-i][region]
				var tip := sk.to_global(Pads.pad(sk,side+"Middle_c"))
				var elbow := sk.get_bone_global_pose(sk.find_bone(side+"Forearm_a")).origin
				var twist := sk.get_bone_pose_rotation(sk.find_bone(side+"ForearmTwist"))
				check(tip.is_finite() and elbow.is_finite() and twist.is_finite(),"finite")
				var error := tip.distance_to(hit.p)*1000
				if frame==0 or error>8:
					print(i,side," ",region," mm=",error," target=",sk.to_local(hit.p)," tip=",sk.to_local(tip))
				errors.append(error)
				var key: String = str(i)+side
				if last.has(key):
					if elbow.distance_to(last[key].elbow)>.08 or twist.angle_to(last[key].twist)>.25:
						flips+=1
					jitter = maxf(jitter,tip.distance_to(last[key].tip))
				last[key] = {"tip":tip,"elbow":elbow,"twist":twist}
			var forces: PackedVector4Array = mats[i].get_shader_parameter("contact_dir_strength")
			check(forces[0].w>0 and forces[1].w>0,"compression "+str([frame,i,forces]))
	check(origin.distance_to(p.global_position)<.02,"capsule drift")
	menu.finish_button.pressed.emit()
	core._process(.5)
	check(history==[1,2,3,4,0] and sys.companion_can_follow(c) and not p.input_locked and p.pair_framing==0.,"exit")
	for mat in mats:
		for param in ["contact_pos_rad","contact_dir_strength"]:
			for v in mat.get_shader_parameter(param):
				check(v==Vector4.ZERO,"normal exit")
	check(core.register("extra","extra",{}),"future registration")
	check(core.begin("mutual_caress_1",c),"switch start")
	core._process(.25)
	core._process(.5)
	menu.refresh(sys)
	menu.toggle()
	menu.choices.get_child(-1).pressed.emit()
	core._process(.5)
	await process_frame
	await process_frame
	check(sys._kind=="extra","switch")
	game.run_action("escape")
	core._process(.5)
	check(core.state==0 and not p.input_locked,"escape")
	check(core.begin("extra",c),"move start")
	p.touch_move = Vector2.RIGHT
	menu.refresh(sys)
	core._process(.5)
	p.touch_move = Vector2.ZERO
	check(core.state==0 and not p.input_locked,"move")
	for reason in ["distance","death"]:
		check(core.begin("mutual_caress_1",c),"restart")
		core._process(.25)
		core._process(.5)
		if reason=="distance":
			c.global_position += Vector3.RIGHT*4
			core._process(.02)
			c.global_position = start
		else:
			c.apply_damage(500,{})
		check(core.state==0 and not p.input_locked and not sys.interacting_with(c),"release")
		for mat in mats:
			for param in ["contact_pos_rad","contact_dir_strength"]:
				for v in mat.get_shader_parameter(param):
					check(v==Vector4.ZERO,"residual")
	for mi in meshes:
		check(mi.mesh==meshes[mi],"mesh identity")
	errors.sort()
	print("samples=",errors.size()," p95_mm=",errors[1520]," max_mm=",errors.max()," flips=",flips," max_step_mm=",jitter*1000," rebuilds=",rebuilds)
	check(errors[1520]<=8 and flips==0 and rebuilds==0 and jitter<.008,"contact")
	print("v0612_pair_interaction_menu_check: fails=",fails)
	for i in 6:
		await process_frame
	quit(int(fails>0))
