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
	if p.first_person:
		p.toggle_control_view()
	var look = p.get_secondary()
	var sk: Skeleton3D = p.get_skeleton()
	var head := sk.find_bone("C_Head_a")
	var neck := sk.find_bone("C_Neck_a")
	var base := sk.get_bone_pose(neck)
	for angle in [25.,120.,180.]:
		var last: float = p._third_look.x
		for step in 60:
			var aim: Vector2 = p._control_look(deg_to_rad(angle),.12,1./60)
			check(absf(aim.x-last)<.10,"look jump")
			last = aim.x
		check(absf(last-(deg_to_rad(25.) if angle==25. else 0.))<.001,"look target")
		sk.set_bone_pose(neck,base)
		look.clear_gaze()
		look.set_body_look(last)
		look._apply_body_look()
		var turn := sk.get_bone_pose_rotation(head).angle_to(sk.get_bone_rest(head).basis.get_rotation_quaternion())
		check(turn>.14 if angle==25. else turn<.06,"head rotation "+str(turn))
	sk.set_bone_pose(neck,base)
	look.clear_body_look()
	look.clear_gaze()
	for role in ["actor","receiver"]:
		for id in ["pair_fisting_1","pair_fisting_2","pair_fisting_3","pair_stomp_belly"]:
			check(core.begin(id,c,role),"begin")
			core._process(.81)
			core._process(.81)
			var a: Skeleton3D = core.actor.get_skeleton()
			var b: Skeleton3D = core.receiver.get_skeleton()
			var rig = core.receiver.get_organs()
			var sec = core.receiver.get_secondary()
			metrics.clear()
			for tick in 64:
				core.phase = tick/64.
				core._solve(core._config.clip,1./60,1.)
				if id!="pair_fisting_2":
					hair(sec,core.receiver.global_position.y)
					if core.fist:
						hair(core.actor.get_secondary(),core.actor.global_position.y)
				if core.stomp:
					stance(core,a,b)
				elif core.fist.variant==2:
					for link in ["C_Spine_a","C_Spine_b","C_Spine_c","C_Spine_d"]:
						var index := b.find_bone(link)
						record("bend",b.get_bone_pose_rotation(index).angle_to(b.get_bone_rest(index).basis.get_rotation_quaternion()),0,.24)
					rig.flush_uniforms()
					var fb: Vector4 = rig._skin_mats[0].get_shader_parameter("fist_bulge")
					record("depth",rig.tools.fist_depth,.05,.28)
					record("bulge",fb.z,0,.09)
					check(rig.tools.fist_enabled and fb.w>0 and absf(fb.z-.063*core.fist.pulse)<.012,"phase")
				elif core.fist.variant==3:
					var axis: Vector3 = rig.anus_axis_world()
					var elbow := bone(a,"R_Forearm_a")
					var wrist := bone(a,"R_Hand_a")
					record("axis",(wrist-elbow).normalized().dot(axis),.999,1.001)
					record("offset",(elbow-rig.anus_world()).slide(axis).length(),0,.004)
					for side in ["L_","R_"]:
						var hip := bone(b,side+"UpperLeg_a")
						var points := Geometry3D.get_closest_points_between_segments(elbow,wrist,hip,bone(b,side+"Foreleg_a"))
						record("thigh",points[0].distance_to(points[1]),.072,INF)
						var glute: Vector3 = hip-rig._anal_pose().basis.z*.049
						record("glute",glute.distance_to(Geometry3D.get_closest_point_to_segment(glute,elbow,wrist)),.072,INF)
			print(role,id,metrics)
			core.finish()
			core._process(.81)
			check(not sec.pair_hair,"hair restored")
			if id=="pair_fisting_2":
				var fb: Vector4 = rig._skin_mats[0].get_shader_parameter("fist_bulge")
				check(rig.tools.fist_depth==0 and fb.z==0 and not rig._paired_fist,"pressure reset")
	print("v0619_pair_fisting_stomp_head_check: fails=",fails)
	quit(int(fails>0))


func hair(sec, floor_y: float) -> void:
	check(sec.pair_hair and sec.hair_names.size()>2,"hair active")
	var sk: Skeleton3D = sec.skeleton
	for k in range(1,sec.hair_names.size()):
		var p := bone(sk,sec.hair_names[k])
		record("floor",p.y-floor_y,.02,INF)
		for pair in [["C_Hip_a","C_Spine_d",.14],["C_Spine_d","C_Neck_a",.105]]:
			var c := Geometry3D.get_closest_point_to_segment(p,bone(sk,pair[0]),bone(sk,pair[1]))
			record("body",p.distance_to(c)-pair[2],.001,INF)


func stance(core: Core, a: Skeleton3D, b: Skeleton3D) -> void:
	var axis := (bone(b,"C_Hip_a")-bone(b,"C_Head_a")).slide(Vector3.UP)
	for side in ["L_","R_"]:
		record("spread",rad_to_deg(axis.angle_to(bone(b,side+"Foot_a")-bone(b,side+"UpperLeg_a"))),22,35)
		var foot := a.find_bone(side+"Foot_a")
		var rot := a.get_bone_global_pose(foot).basis*a.get_bone_global_rest(foot).basis.inverse()
		record("forward",rot.z.normalized().dot(Vector3.BACK),.74,1.)
		if side=="L_":
			record("flat",rot.y.y,.999,1.001)
	var ankle := bone(a,"L_Foot_a")
	var knee := bone(a,"L_Foreleg_a")
	record("ground",ankle.y-core.actor.global_position.y,.112,.122)
	record("knee",rad_to_deg((knee-bone(a,"L_UpperLeg_a")).angle_to(ankle-knee)),8,44)
	if core.phase>.54 and core.phase<.69:
		record("press",core.stomp.navel.y-core.stomp.ball.y,.0205,.0215)
		record("target",(core.stomp.ball-core.snapshots[1].navel.p).slide(Vector3.UP).length(),0,.001)


var metrics := {}


func record(key: String, value: float, low: float, high: float) -> void:
	var span: Vector2 = metrics.get(key,Vector2(INF,-INF))
	metrics[key] = Vector2(minf(span.x,value),maxf(span.y,value))
	check(value>=low and value<=high,key+" "+str(value))


func bone(sk: Skeleton3D, key: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(sk.find_bone(key)).origin)
