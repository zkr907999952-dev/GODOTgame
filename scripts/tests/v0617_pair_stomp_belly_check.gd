extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
var fails := 0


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
		var b: Skeleton3D = core.receiver.get_skeleton()
		var floor_y: float = p.global_position.y
		# Exercise the late overlay with locomotion and secondary motion running.
		for tick in 6:
			await physics_frame
			check(core.state==Core.State.ACTIVE and core.snapshots[1].navel.n.y>.97,"live pose")
		var support := bone(a,"L_Foot_a")
		var cam: Camera3D = p._camera
		var eye_sk := a if acting else b
		metrics.clear()
		for frame in 100:
			core.phase = frame*.01
			core._solve(core._config.clip,1./60,1.)
			core.feedback[1].flush.flush_contacts()
			var hit: Dictionary = core.snapshots[1].navel
			var ball := core.stomp.ball
			var foot := bone(a,"R_Foot_a")
			var toe := bone(a,"R_Toe_a")
			var ankle := bone(a,"L_Foot_a")
			record("up",hit.n.y,.97,1.01)
			record("hip",bone(b,"C_Hip_a").y-floor_y,.10,.13)
			record("back",bone(b,"C_Spine_d").y-floor_y,.075,.12)
			for side in ["R_","L_"]:
				record("wrist",bone(b,side+"Hand_a").y-floor_y,.02,.09)
				record("ankle",bone(b,side+"Foot_a").y-floor_y,.049,.052)
			record("arms",bone(b,"L_Hand_a").distance_to(bone(b,"R_Hand_a")),1.,1.2)
			record("legs",bone(b,"L_Foot_a").distance_to(bone(b,"R_Foot_a")),.80,1.15)
			record("sole",ankle.y-floor_y-.11655,-.01,.01)
			record("slide",ankle.distance_to(support),0,.005)
			record("lift",ball.y-hit.p.y,-.025,.75)
			record("knee",bone(a,"R_Foreleg_a").y-hit.p.y,.1,1.2)
			var axis := (bone(b,"C_Head_a")-bone(b,"C_Hip_a")).slide(Vector3.UP).normalized()
			for side in ["L_","R_"]:
				var arm := bone(b,side+"Hand_a")-bone(b,side+"UpperArm_a")
				var leg := bone(b,side+"Foot_a")-bone(b,side+"UpperLeg_a")
				record("arm_deg",rad_to_deg(arm.angle_to(-axis)),90,110)
				record("leg_deg",rad_to_deg(leg.angle_to(-axis)),22,35)
			# Bound the planted foot from heel to toe tip, including its sole.
			var forward := (bone(a,"L_Toe_a")-ankle).slide(Vector3.UP).normalized()
			var center := ankle-Vector3.UP*.055
			var heel_pos := center-forward*.04
			var tip := center+forward*.18
			var knee := bone(a,"L_Foreleg_a")
			var left := bone(a,"L_UpperLeg_a")
			var right := bone(a,"R_UpperLeg_a")
			record("pelvis_tilt",absf(left.y-right.y),0,.016)
			record("support_bend",rad_to_deg((knee-left).angle_to(ankle-knee)),2,44)
			record("support_forward",forward.dot(a.global_basis.z.normalized()),.98,1.001)
			var strike := (toe-foot).slide(Vector3.UP).normalized()
			record("strike_forward",strike.dot(a.global_basis.z.normalized()),.98,1.001)
			record("foot_gap",limb_gap(b,heel_pos,tip),.001,INF)
			record("shin_gap",limb_gap(b,ankle,knee),.001,INF)
			record("arm_gap",minf(limb_gap(b,heel_pos,tip,true),limb_gap(b,ankle,knee,true)),.001,INF)
			if frame==32:
				check(ball.y-hit.p.y>.08 and bone(a,"R_Foreleg_a").y-hit.p.y>.55,"lift")
			if frame in range(51,73):
				record("error",ball.distance_to(hit.p),0,.024)
				# Estimate the underside of the heel in the rest foot frame.
				var end := a.find_bone("R_Foot_a")
				var rot := a.get_bone_global_pose(end).basis*a.get_bone_global_rest(end).basis.inverse()
				var heel := foot+a.global_basis*rot*Vector3(0,-.11655,-.035)
				record("heel",heel.y-ball.y,.07,.14)
				record("pitch",rad_to_deg(asin((foot-toe).normalized().y)-atan2(.07418,.0993)),24,50)
				var idx := a.find_bone("R_Toe_a")
				record("toe",rad_to_deg(a.get_bone_pose_rotation(idx).angle_to(a.get_bone_rest(idx).basis.get_rotation_quaternion())),24,50)
			var forces = core.receiver.get_organs()._skin_mats[0].get_shader_parameter("contact_dir_strength")
			if frame in range(54,69):
				record("pressure",forces[0].w,.02,.032)
				record("pad",forces[1].w,.009,.02)
			var pos := cam.global_position
			var eyes := (bone(eye_sk,"L_Eye")+bone(eye_sk,"R_Eye"))*.5
			var head := eye_sk.global_transform*eye_sk.get_bone_global_pose(eye_sk.find_bone("C_Head_a"))
			if acting:
				record("eye",pos.y-eyes.y,-.001,.001)
			else:
				record("eye",(pos-eyes).dot(head.basis.z.normalized()),.035,.075)
			record("height",pos.y-floor_y,.19,2)
			record("aim",-cam.global_basis.z.dot((ball-pos).normalized()),.74,1.01)
			record("navel",-cam.global_basis.z.dot((hit.p-pos).normalized()),.6,1.01)
			var neck := bone(eye_sk,"C_Neck_a")
			var chest := bone(eye_sk,"C_Spine_d")
			var near_depth := maxf(-cam.global_basis.z.dot(head.origin-pos),-cam.global_basis.z.dot(neck-pos))
			check(cam.near+.001>=near_depth+p.FP_HEAD_CLEAR,"neck clip")
			record("airway",pos.distance_to(Geometry3D.get_closest_point_to_segment(pos,neck,chest)),.09,.4)
			check(not cam.get_cull_mask_value(20) and (cam.cull_mask & p.FP_HEAD_LAYER)==0,"layers")
		print("actor" if acting else "receiver",metrics)
		p.toggle_control_view()
		var start_yaw: float = p._pair_angles.y
		for step in 8:
			p._pair_look(Vector2(PI/4,0),1.)
			check(is_equal_approx(p._pair_angles.y,start_yaw-(step+1)*PI/4),"orbit")
		p.toggle_control_view()
		core.phase = .6
		core._solve(core._config.clip,1./60,1.)
		core.feedback[1].flush.flush_contacts()
	core.finish()
	core._process(.8)
	zero(p)
	check(core.begin("pair_stomp_belly",c),"restart")
	core._process(.8)
	core._process(.8)
	core._process(.94)
	core.abort()
	zero(c)
	check(core.state==0 and not core.stomp,"abort")
	print("v0617_pair_stomp_belly_check: fails=",fails)
	quit(int(fails>0))


var metrics := {}


# Minimum surface clearance between capsule proxies, in metres.
func limb_gap(sk: Skeleton3D, start: Vector3, end: Vector3, arm := false) -> float:
	var gap := INF
	for side in ["L_","R_"]:
		var joint := bone(sk,side+("Forearm_a" if arm else "Foreleg_a"))
		for part in (["UpperArm_a","Hand_a"] if arm else ["UpperLeg_a","Foot_a"]):
			var points := Geometry3D.get_closest_points_between_segments(start,end,joint,bone(sk,side+part))
			var other_radius := .10 if part=="UpperLeg_a" else .07
			gap = minf(gap,points[0].distance_to(points[1])-.065-other_radius)
	return gap


func record(key: String, value: float, low: float, high: float) -> void:
	var span: Vector2 = metrics.get(key,Vector2(INF,-INF))
	metrics[key] = Vector2(minf(span.x,value),maxf(span.y,value))
	check(value>=low and value<=high,key+" "+str(value))


func bone(sk: Skeleton3D, key: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(sk.find_bone(key)).origin)


func zero(actor) -> void:
	for mat in actor.get_organs()._skin_mats:
		for key in ["contact_pos_rad","contact_dir_strength"]:
			for v in mat.get_shader_parameter(key):
				check(v==Vector4.ZERO,"reset")
