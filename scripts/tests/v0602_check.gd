extends "res://scripts/tests/v0597_swimming_check.gd"


func joint(sk: Skeleton3D, key: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(key)).origin


func audit_pose(loco: SoftLoco, name: String):
	var sk := loco.skeleton
	var clip: Dictionary = loco.clips[name]
	check(not clip.bones.has("C_Head_a"), name + " head")
	var idle := name == "standIdle"
	var gap := INF
	var min_side := INF
	var z_range := Vector2(INF, -INF)
	var phases := 0
	var bends := Vector2(INF, -INF)
	for i in 80:
		var pose: Dictionary = loco.sample_clip(clip, i/80., true).poseQ
		if idle:
			loco._nudge_idle_upright(pose)
		for key in pose:
			sk.set_bone_pose_rotation(loco.bone_idx[key], loco._soft_to_godot_pose(key, pose[key]))
		sk.force_update_all_bone_transforms()
		gap = minf(gap, joint(sk,"L_Hand_a").distance_to(joint(sk,"R_Hand_a")))
		var hip := joint(sk,"C_Hip_a")
		for side in ["L_", "R_"]:
			var sign_x := 1. if side == "L_" else -1.
			var arm := joint(sk,side+"UpperArm_a")
			var elbow := joint(sk,side+"Forearm_a")
			var hand := joint(sk,side+"Hand_a")
			var finger := joint(sk,side+"Middle_a") - hand
			var across := joint(sk,side+"Index_a") - joint(sk,side+"Pinky_a")
			var palm := sign_x * finger.cross(across).normalized()
			var bend := rad_to_deg((elbow-arm).angle_to(hand-elbow))
			bends = Vector2(minf(bends.x,bend),maxf(bends.y,bend))
			check(finger.angle_to(hand-elbow) < .28 and bend < 140., name+" wrist/elbow")
			min_side = minf(min_side, sign_x * hand.x)
			var z := hand.z - hip.z
			z_range = Vector2(minf(z_range.x,z),maxf(z_range.y,z))
			if idle:
				check(absf(z) < .09 and bend > 9 and bend < 35 and palm.x*sign_x < -.75, "idle pose")
				check(sign_x*(hand.x-joint(sk,side+"UpperLeg_a").x) > .105, "thigh margin")
			else:
				check(sign_x*elbow.x > .09 and sign_x*(hand+finger).x > .04, "own side")
				if z > .8 and bend < 20 and palm.y < -.75 and absf(hand.x) < .16:
					phases |= 1
				if absf(hand.x) > .31 and elbow.y-hand.y > .08 and palm.z < -.45:
					phases |= 2
				if z < .62 and absf(hand.x) < .2 and absf(elbow.x) > absf(hand.x) and bend > 60:
					phases |= 4
	print(name," gap=",gap," side=",min_side," Z=",z_range," bend=",bends," phases=",phases)
	check(gap >= .18 and min_side > (.19 if idle else .09), name+" clearance")
	check(idle or phases == 7, "stroke phases")


func run():
	root.size = Vector2i(1280,720)
	var shader := FileAccess.get_file_as_string("res://shaders/ocean_water.gdshader")
	check("fog_disabled" in shader and "1.-exp(-.49*max(0.,path-.6))" in shader, "ocean gradient")
	var colors := shader.get_slice("vec3 sea = mix(",1).split("vec3(")
	var shallow := colors[1].get_slice(")",0).split_floats(",")
	var deep := colors[2].get_slice(")",0).split_floats(",")
	check(deep[2] > .2 and deep[2] < .35 and deep[2] > 3*maxf(deep[0],deep[1]) and shallow[1] > deep[1]+.5, "sapphire")
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await ticks(25)
	await game.switch_map("city")
	await ticks(6)
	p = game._player
	o = get_first_node_in_group("ocean_water")
	p.set_play_mode(1)
	game._hud.close_panels()
	audit_pose(p.get_loco(),"standIdle")
	audit_pose(p.get_loco(),"swimBreast")
	p.global_position = Vector3(500,-5.8,100)
	p.velocity = Vector3.ZERO
	p._pitch = 0.
	p.touch_move = Vector2.UP
	await ticks(60)
	await fp_cycle("swimBreast")
	p.touch_move = Vector2.ZERO
	var cam: Camera3D = p.get_camera()
	for pitch in [-30,-60,-80]:
		p._pitch = deg_to_rad(pitch)
		var margin := INF
		for i in 120:
			await physics_frame
			check(p.is_swimming() and not p.is_underwater_diving(), "surface")
			for point in [cam.global_position, cam.project_position(Vector2(0,720),cam.near),
					cam.project_position(Vector2(1280,720),cam.near)]:
				margin = minf(margin, point.y-o.get_water_height_at(point))
		print("pitch=",pitch," margin=",margin)
		check(margin > 0., "near plane")
	p.global_position = Vector3(620,-5.8,100)
	await ticks(40)
	for i in 90:
		await physics_frame
		var eye := cam.global_position
		check(eye.y > o.outer_mesh_height(eye) + cam.near and eye.y > o.get_water_height_at(eye), "outer grid")
	Input.action_press("crouch")
	await ticks(60)
	Input.action_release("crouch")
	check(p.is_underwater_diving() and o.is_camera_underwater() and o.get_submersion_depth(cam.global_position) > .3,"dive")
	print("v0602_check: fails=",fails)
	quit(int(fails > 0))
