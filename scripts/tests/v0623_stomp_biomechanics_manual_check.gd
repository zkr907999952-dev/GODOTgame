extends "v0617_pair_stomp_belly_check.gd"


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
	var menu = game._hud.pair_menu
	menu.refresh(sys)
	menu.toggle()
	await process_frame
	check(menu.choices.get_child_count()==10 and menu.choices.get_child(6).text=="踩腹","menu")
	if not p.first_person:
		p.toggle_control_view()
	menu.choices.get_child(6).pressed.emit()
	for acting in [true,false]:
		if not acting:
			menu.role_button.pressed.emit()
			core._process(.8)
			zero(c)
		core._process(.8)
		core._process(.8)
		check(core.state==Core.State.ACTIVE and core.interaction_id=="pair_stomp_belly","start")
		check(core.actor==(p if acting else c) and core.receiver==(c if acting else p),"roles")
		var a: Skeleton3D = core.actor.get_skeleton()
		var eye: Skeleton3D = p.get_skeleton()
		for tick in 6:
			await physics_frame
		core._solve(core._config.clip,1./60,1.)
		var anchor := bone(a,"L_Foot_a")
		menu._toggle_control()
		check(core.auto_thrust and menu.thrust_button.visible and menu.thrust_button.text=="自动踩踏: 开","default")
		for automatic in [true,false]:
			metrics.clear()
			if not automatic:
				menu.thrust_button.pressed.emit()
				check(not core.auto_thrust and menu.thrust_button.text=="自动踩踏: 关","toggle")
			var last := INF
			var high := Vector3.ZERO
			var lean := 0.
			var samples := []
			for i in 101:
				var u := i*.01
				if automatic:
					core.phase = u
				else:
					menu.depth_slider.value = 2*u-1
				core._solve(core._config.clip,1./60,1.)
				var ankle := bone(a,"L_Foot_a")
				var knee := bone(a,"L_Foreleg_a")
				record("floor",ankle.y-p.global_position.y-.11655,-.002,.002)
				record("slide",(ankle-anchor).slide(Vector3.UP).length(),0,.001)
				record("bend",rad_to_deg((knee-bone(a,"L_UpperLeg_a")).angle_to(ankle-knee)),8,44)
				var cam: Camera3D = p._camera
				check_lens(p,eye,cam,"clearance")
				check(is_equal_approx(cam.near,.02),"near")
				if automatic:
					continue
				var ball := core.stomp.ball
				var pelvis := a.to_local(bone(a,"C_Hip_a"))
				var forward := a.to_local(bone(a,"C_Neck_a")).z-pelvis.z
				check(ball.y<last,"descending "+str(i))
				last = ball.y
				if i==0:
					high = pelvis
					lean = forward
					var thigh := bone(a,"R_Foreleg_a")-bone(a,"R_UpperLeg_a")
					var shin := bone(a,"R_Foot_a")-bone(a,"R_Foreleg_a")
					record("chamber",rad_to_deg(thigh.angle_to(shin)),117,127)
					record("hip_flex",rad_to_deg(thigh.angle_to(Vector3.DOWN)),104,112)
					record("shin",rad_to_deg(shin.angle_to(Vector3.DOWN)),0,18)
					record("alignment",(bone(a,"R_Foreleg_a")-core.stomp.navel).slide(Vector3.UP).length(),0,.105)
				if i==100:
					record("shift",high.x-pelvis.x,.04,.1)
					record("drop",high.y-pelvis.y,.05,.1)
					record("lean",forward-lean,.16,.27)
				if i in [0,35,62,70,100]:
					core.feedback[1].flush.flush_contacts()
					var force: float = core.receiver.get_organs()._skin_mats[0].get_shader_parameter("contact_dir_strength")[0].w
					samples.append(Vector2(ball.y-core.stomp.navel.y,force))
					check(absf(force-.031*maxf(0.,(u-.62)/.38))<.0001,"compression")
					for tick in 5:
						core._process(.11)
						record("drift",core.stomp.ball.distance_to(ball),0,.00001)
						record("drift",pelvis.distance_to(a.to_local(bone(a,"C_Hip_a"))),0,.00001)
			if automatic:
				core.phase = .6
				core.control_xy = Vector2.RIGHT
				var weak := 0.
				for force in [-1.,1.]:
					menu.depth_slider.value = force
					core._solve(core._config.clip,1.,1.)
					var base: Vector3 = core.surfaces[1].snapshot(["navel"]).navel.p
					record("auto_pad",(core.stomp.ball-base-a.global_basis.x*.08).slide(Vector3.UP).length(),0,.001)
					if force<0:
						weak = core.stomp.ball.y
					else:
						record("force_delta",weak-core.stomp.ball.y,.018,.020)
				core.control_xy = Vector2.ZERO
			else:
				var center := core.stomp.ball
				for xy in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
					core.control_xy = xy
					core._process(.02)
					var view: Camera3D = p._camera
					check_lens(p,eye,view,"offset_clear")
					var desired := center+a.global_basis*Vector3(xy.x,0,-xy.y)*.08
					record("offset",core.stomp.ball.distance_to(desired),0,.001)
					record("landing",(core.stomp.ball-core.stomp.navel).slide(Vector3.UP).length(),0,.001)
					record("slide",(bone(a,"L_Foot_a")-anchor).slide(Vector3.UP).length(),0,.001)
				menu._toggle_control()
				check(not core.interaction_control_mode and not core.auto_thrust and core.control_depth==1.,"retain")
				menu._toggle_control()
				menu.reset_button.pressed.emit()
				check(core.auto_thrust and core.control_xy==Vector2.ZERO and core.control_depth==0.,"reset")
				menu._toggle_control()
			print("metrics acting=",acting," automatic=",automatic," ",metrics," height/pressure=",samples)
	core.finish()
	core._process(.8)
	print("v0623_stomp_biomechanics_manual_check: fails=",fails)
	quit(int(fails>0))

# As in v0634, the lens is inside the hidden face. Check the actual skin
# discard sphere and clearance from visible torso geometry in either pose.
func check_lens(p,sk: Skeleton3D,cam: Camera3D,label: String):
	var pos := cam.global_position
	var aspect := root.get_visible_rect().size.aspect()
	var radius := cam.near*tan(deg_to_rad(cam.fov)*.5)*sqrt(1.+aspect*aspect)
	var center := pos-cam.global_basis.z*cam.near
	check(not cam.get_cull_mask_value(19),"hidden face")
	for mat in p.get_organs()._skin_mats:
		check(mat.get_shader_parameter("fp_eye_w").distance_to(pos)<.001 and
			mat.get_shader_parameter("fp_clip_r")>sqrt(radius*radius+cam.near*cam.near),"neck coverage")
	record("eye_error",pos.distance_to((bone(sk,"L_Eye")+bone(sk,"R_Eye"))*.5),0.,.0015)
	for v in p._pair_capsules(sk).slice(2):
		var point := Geometry3D.get_closest_point_to_segment(center,v[0],v[1])
		record(label,center.distance_to(point)-v[2]-radius,0.,INF)
