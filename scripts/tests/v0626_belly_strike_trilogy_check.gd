extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
var fails := 0


func _init():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		if fails<16:
			push_error("FAIL "+label)


func joint(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(sk.find_bone(bone)).origin)


func run():
	change_scene_to_file("res://scenes/main.tscn")
	for i in 12: await process_frame
	var g = current_scene
	var p = g._player
	p.set_first_person(true)
	g._hud.close_panels()
	g.spawn_clone(p.global_position+Vector3.RIGHT)
	var c = g.get_clones()[0]
	var sys = g.companion_system
	check(sys.set_companion(c,true),"recruit")
	var core: Core = sys.pair_interactions()
	var menu = g._hud.pair_menu
	menu.refresh(sys)
	menu.toggle()
	check(core.registry.size()==10 and menu.choices.get_child_count()==10,"menu")
	for mode in range(1,4):
		var id := "pair_belly_strike_"+str(mode)
		check(menu.choices.get_child(6+mode).text=="腹击交"+str(mode),id)
		c.global_position = p.global_position+Vector3.RIGHT
		menu.player_role = "actor"
		menu.choose(id)
		for role in ["actor","receiver"]:
			if role=="receiver":
				menu.toggle_role()
				core._process(.8)
			core._process(.8)
			core._process(.8)
			check(core.state==Core.State.ACTIVE and core.interaction_id==id and (core.actor==p)==(role=="actor"),id+role)
			if core.strike:
				exercise(core,p,id+role)
		core.abort()
	g.queue_free()
	await process_frame
	print("v0626_belly_strike_trilogy_check: fails=",fails)
	quit(int(fails>0))


func exercise(core: Core,p,label: String):
	var s := core.strike
	var sk: Skeleton3D = core.surfaces[0].skeleton
	var other: Skeleton3D = core.surfaces[1].skeleton
	var fb = core.feedback[1]
	var gap := INF
	var count := 0
	var error := 0.
	var clinch := 0.
	var crunch := 0.
	var twist := 0.
	core.speed = 0.
	for cycle in 3:
		var fresh := false
		for step in 60:
			core.phase = step/60.
			core._process(1./60)
			var cam: Camera3D = p._camera
			check(is_equal_approx(cam.near,.02),"near")
			for body in [core.partner.get_skeleton()]:
				for v in p._pair_capsules(body):
					var center := Geometry3D.get_closest_point_to_segment(cam.global_position,v[0],v[1])
					gap = minf(gap,center.distance_to(cam.global_position)-v[2])
			if fb.face.pair_wince>.8 and fb.face.pair_gasp>.8 and not fresh:
				var face := (joint(sk,"L_Eye")+joint(sk,"R_Eye"))*.5
				var expected: Vector3 = fb.director.glance_site if fb.director.glancing else face
				check(fb.director.site.distance_to(s.site)<.002 and fb.secondary.gaze_target.distance_to(expected)<.002,"impact and fixation")
				count += 1
				fresh = true
			if step==18:
				check(fb.face.pair_gasp<.2,"recover")
				if s.variant==3:
					check(sk.to_local(s.tip).y<.93 and sk.to_local(joint(sk,"C_Hip_a")).y<.8,"low stance")
			var u := sk.find_bone("R_UpperArm_a")
			var a := sk.get_bone_global_pose(u)
			var axis := (sk.to_local(joint(sk,"R_Forearm_a"))-a.origin).normalized()
			var zero := sk.get_bone_global_pose(sk.get_bone_parent(u))*sk.get_bone_rest(u)
			var rest_dir := (zero.basis*sk.get_bone_rest(sk.find_bone("R_Forearm_a")).origin).normalized()
			var swing := Basis(Quaternion(rest_dir,axis))
			twist = maxf(twist,rad_to_deg((swing*zero.basis).get_rotation_quaternion().angle_to(a.basis.get_rotation_quaternion())))
			if s.press>.9:
				var spine := joint(other,"C_Neck_a")-joint(other,"C_Spine_a")
				crunch = maxf(crunch,rad_to_deg(spine.angle_to(Vector3.UP)))
				check(s.sink>.04 and joint(sk,"R_Middle_c").distance_to(joint(sk,"R_Hand_a"))<.125,"bury and fist")
				clinch = maxf(clinch,s.clinch_error)
	core.phase = .55
	core.control_depth = -1.
	core._process(.5)
	var weak := s.sink
	core.control_depth = 1.
	core._process(.5)
	check(s.sink>weak*2.,"force range")
	var menu = current_scene._hud.pair_menu
	menu.refresh(current_scene.companion_system)
	menu._toggle_control()
	check(menu.thrust_button.text=="自动击打: 开","default")
	menu.thrust_button.pressed.emit()
	check(not core.auto_thrust and menu.thrust_button.text=="自动击打: 关","manual")
	var base := Vector3.ZERO
	var moved := INF
	for xy in [Vector2.ZERO,Vector2.ONE,-Vector2.ONE,Vector2(1,-1),Vector2(-1,1)]:
		core.control_xy = xy
		var last := -INF
		for i in 21:
			core.control_depth = i*.1-1.
			core._process(.016)
			var normal: Vector3 = core.snapshots[1].navel.n.normalized()
			var endpoint := joint(sk,"R_Forearm_a" if s.variant==2 else "R_Middle_a")
			check(endpoint.distance_to(s.tip)<.0001,"contact bone")
			var burial := (s.site-s.tip).dot(normal)
			check(burial>=last-.001,label+" monotonic "+str(i))
			last = burial
			if s.press>0:
				error = maxf(error,s.tip.distance_to(s.site-normal*s.sink))
		var held := s.tip
		var sink := s.sink
		# v0634 adds recoil and breathing. Hold depth relative to the moving surface.
		core._process(.4)
		var normal: Vector3 = core.snapshots[1].navel.n.normalized()
		check(is_equal_approx(sink,s.sink) and s.tip.distance_to(s.site-normal*sink)<.0001,"held")
		if xy==Vector2.ZERO:
			base = held
			if s.variant==2:
				# Separate the transient recoil peak from the sustained elbow fold.
				core._process(.35)
				var settled := rad_to_deg((joint(other,"C_Neck_a")-joint(other,"C_Spine_a")).angle_to(Vector3.UP))
				print(label," settled=",settled)
				check(settled>15. and settled<19. and crunch>settled,"elbow recovery")
		else:
			moved = minf(moved,held.distance_to(base))
	menu._toggle_control()
	check(not core.auto_thrust and core.control_depth==1. and core.control_xy==Vector2(-1,1),"retain")
	core.reset_control()
	check(core.auto_thrust and core.control_depth==0. and core.control_xy==Vector2.ZERO,"reset")
	print(label," error=",error," sink=",s.sink," clinch=",clinch," crunch=",crunch," twist=",twist," gap=",gap," moved=",moved," hits=",count)
	check(count==3 and gap>.06 and error<.003 and moved>.06 and clinch<.025 and (crunch>20 if s.variant!=2 else 15.<crunch and crunch<23.) and twist<65.1,label)
