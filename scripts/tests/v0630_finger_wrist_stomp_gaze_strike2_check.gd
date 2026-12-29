extends "v0629_pose_contact_fix_check.gd"

const DT := 1./60.
const CHAIN := ["C_Spine_a","C_Spine_b","C_Spine_c","C_Spine_d","C_Neck_a","C_Head_a"]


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
	# Measured on b74f400 with the same eye, joint and torso proxies.
	print("METRIC before finger_deg=45.19 eye_mm=[46.66,12.30] joint_deg=[22.06,2.29,4.01,.74,71.14,10.13] cover_s=.133 belly_m=.171 strike2_m=-.14542")
	for action in [["pair_finger_navel","actor"],["pair_stomp_belly","actor"],
			["pair_stomp_belly","receiver"],["pair_belly_strike_2","actor"]]:
		var id: String = action[0]
		c.global_position = p.global_position+Vector3.RIGHT
		check(core.begin(id,c,action[1]),id)
		for i in 3: core._process(.8)
		core.speed = 0.
		if core.navel:
			finger(core)
			var angle := 0.
			var depth := 0.
			var gap := INF
			var sk: Skeleton3D = p.get_skeleton()
			for i in 62:
				core.phase = i/62.
				core._process(DT)
				var axis := core.navel.tip-joint(sk,"R_Hand_a")
				angle = maxf(angle,rad_to_deg(axis.angle_to(-core.snapshots[1].navel.n)))
				var hit: Dictionary = core.snapshots[1].navel
				depth = maxf(depth,core.navel.depth)
				for bone in ["Hand","Index","Middle","Ring","Pinky","Thumb"]:
					gap = minf(gap,(joint(sk,"R_"+bone+"_a")-hit.p).dot(hit.n))
				for digit in ["Ring","Pinky","Thumb"]:
					for link in ["_b","_c"]:
						gap = minf(gap,(joint(sk,"R_"+digit+link)-hit.p).dot(hit.n))
			print("METRIC finger_deg=",angle," auto_mm=",depth*1000," gap_mm=",gap*1000)
			check(absf(depth-.036)<.0001 and gap>.01,"auto depth and knuckle clearance")
			check(angle<=20.,"normal")
		elif core.stomp:
			observe(core,p,false)
			observe(core,p,true)
		else:
			clearance(core,p)
		core.reset_control()
		core.abort()
	await running_jump(g,p)
	g.queue_free()
	await process_frame
	print("v0630_finger_wrist_stomp_gaze_strike2_check: fails=",fails)
	quit(int(fails>0))


func clearance(core: Core,p):
	var gap := INF
	var worst := []
	for frame in 241:
		core.phase = frame/241.
		for fb in core.feedback:
			fb.secondary._update_gaze(DT)
			fb.secondary._apply_gaze()
		core._process(DT)
		var a: Array = p._pair_capsules(core.actor.get_skeleton())
		var b: Array = p._pair_capsules(core.receiver.get_skeleton())
		# Head, neck, trunk, chest and shoulder girdle. Exclude intentional arm contacts.
		for i in [0,1,2,3,7,8,15,16]:
			for j in [0,1,2,3,7,8,15,16]:
				var pts := Geometry3D.get_closest_points_between_segments(a[i][0],a[i][1],b[j][0],b[j][1])
				var d: float = pts[0].distance_to(pts[1])-a[i][2]-b[j][2]
				if d<gap:
					gap = d
					worst = [i,j,frame]
	print("METRIC strike2_m=",gap," worst=",worst)
	check(gap>=0,"body overlap")


func observe(core: Core,p,manual: bool):
	var sk: Skeleton3D = p.get_skeleton()
	var b: Skeleton3D = core.receiver.get_skeleton()
	var error := 0.
	var gaps := [INF,INF]
	var peak := [0.,0.,0.,0.,0.,0.]
	var skin_gap := [INF,INF]
	var nearest := [INF,INF]
	var age := [0.,0.]
	var arrival := [INF,INF]
	var foot := INF
	core.auto_thrust = not manual
	for i in range(-90,125):
		core.phase = clampf(i/95.,0.,.99)
		if manual:
			core.control_depth = 2.*smoothstep(24.,49.,i)-1.
		for fb in core.feedback:
			fb.secondary._update_gaze(DT)
			fb.secondary._apply_gaze()
		core._process(DT)
		if i<0: continue
		if i==0:
			check_support(core.feedback[0].secondary)
		var eye: Vector3 = p._camera.global_position
		error = maxf(error,eye.distance_to((joint(sk,"L_Eye")+joint(sk,"R_Eye"))*.5))
		for k in 2:
			var body: Skeleton3D = [sk,core.partner.get_skeleton()][k]
			var volumes: Array = p._pair_capsules(body)
			for j in range(2 if k==0 else 0,volumes.size()):
				var v = volumes[j]
				gaps[k] = minf(gaps[k],eye.distance_to(Geometry3D.get_closest_point_to_segment(eye,v[0],v[1]))-v[2])
			for j in CHAIN.size():
				var idx := body.find_bone(CHAIN[j])
				peak[j] = maxf(peak[j],rad_to_deg(body.get_bone_pose_rotation(idx).angle_to(body.get_bone_rest(idx).basis.get_rotation_quaternion())))
			var side: String = ["L_","R_"][k]
			var palm := pad(b,side)
			var belly := core.stomp.navel+b.global_basis.x*(.14 if k==0 else -.14)
			var dist := palm.distance_to(belly)
			if dist<.05:
				arrival[k] = minf(arrival[k],core.stomp.cover_age)
			if dist<nearest[k]:
				nearest[k] = dist
				age[k] = core.stomp.cover_age
				var axis := Geometry3D.get_closest_point_to_segment(palm,joint(b,"C_Hip_a"),joint(b,"C_Spine_d"))
				skin_gap[k] = palm.distance_to(axis)-.145
			for pt in [palm,joint(b,side+"Middle_c"),joint(b,side+"Hand_a")]:
				foot = minf(foot,(pt-core.stomp.ball).slide(Vector3.UP).length())
	print("METRIC receiver=",core.receiver==p," manual=",manual," eye_m=",error," gaps=",gaps," joint_deg=",peak," belly_m=",nearest," trunk_gap_m=",skin_gap," arrival_s=",arrival," peak_s=",age," foot=",foot)
	for j in CHAIN.size():
		check(peak[j]<[13.,13.,15.,10.,39.,30.][j],CHAIN[j])
	check(peak[3]>2.,"chest participation")
	check(skin_gap.min()>-.005 and skin_gap.max()<.04,"palm to torso")
	check(arrival.min()>=.35 and arrival[1]-arrival[0]>.01 and arrival.max()<=.6,"staggered cover")
	check(error<.01 and gaps.min()>.025,"eye")
	check(nearest.max()<.05 and age.min()>=.35 and age.max()<=.6 and foot>.12,"cover")


# Isolate the additive look from the authored bend and breath.
func check_support(sec):
	var sk: Skeleton3D = sec.skeleton
	var rotations := []
	for name in CHAIN:
		rotations.append(sk.get_bone_pose_rotation(sk.find_bone(name)))
	sec.apply_pair_support(1.)
	var angles := []
	for j in CHAIN.size():
		var idx := sk.find_bone(CHAIN[j])
		var angle := rad_to_deg(sk.get_bone_pose_rotation(idx).angle_to(rotations[j]))
		angles.append(angle)
		sk.set_bone_pose_rotation(idx,rotations[j])
		if j<5:
			check(angle>.25 and angle<[2.,3.,5.,6.,19.][j],"support "+CHAIN[j])
	print("METRIC spine_neck_support_deg=",angles.slice(0,5))


func running_jump(g,p):
	# Isolate the sprint from furniture and camera wall avoidance.
	var runway := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(50,1,50)
	collider.shape = box
	runway.add_child(collider)
	g.add_child(runway)
	runway.global_position = Vector3(0,49.5,0)
	p.global_position = Vector3(0,50.01,0)
	p.set_first_person(true)
	# move_and_slide uses the engine's physics delta. Step both paths here.
	await physics_frame
	var peak := [0.,0.,0.,0.,0.]
	var samples := [0,0,0,0,0]
	var landed := -1
	var normal := Vector3.ZERO
	var residual := 0.
	var clearance_min := INF
	var clips := 0
	for i in 260:
		p.touch_move = Vector2.UP if i>=90 else Vector2.ZERO
		p.touch_sprint = true
		p.touch_jump_req = i==145
		p._physics_process(DT)
		# One slow render frame spans four physics ticks at takeoff.
		if i>=145 and i<148:
			continue
		p._process(4.*DT if i==148 else DT)
		if i<130:
			continue
		var phase := 0
		if i>=145:
			if p.is_on_floor() and landed<0:
				landed = i
			if landed<0:
				phase = 1 if p.velocity.y>0. else 2
			else:
				phase = 3 if i-landed<36 else 4
		var eye: Vector3 = p._camera.global_position
		var offset: Vector3 = eye-p._base_origin()
		var anchor: Vector3 = p._fp_eye_pivot_pos()-Vector3.UP*p._step_smooth
		peak[phase] = maxf(peak[phase],100.*offset.distance_to(anchor))
		samples[phase] += 1
		if i==144:
			normal = offset
			check(p.velocity.length()>5. and not p._view_active,"settled sprint")
		if phase==4:
			residual = maxf(residual,100.*offset.distance_to(normal))
		for v in p._pair_capsules(p.get_skeleton()).slice(0,4):
			var nearest := Geometry3D.get_closest_point_to_segment(eye,v[0],v[1])
			var gap: float = eye.distance_to(nearest)-v[2]
			clearance_min = minf(clearance_min,gap)
			if gap<0.:
				clips += 1
	print("METRIC sprint_jump run/rise/fall/land/run peak_cm=",peak," samples=",samples,
			" clearance_cm=",100.*clearance_min," clips=",clips," residual_cm=",residual)
	check(samples.min()>0 and peak.max()<3.,"sprint jump eye tracking")
	check(clips==0,"sprint jump head neck chest clearance")
	check(residual<1. and p.velocity.length()>5. and p._jump_eye_u==0. and not p._view_active,
			"sprint restored after landing")
