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
	for id in ["pair_finger_navel","pair_stomp_belly","pair_belly_strike_1","pair_belly_strike_2","pair_belly_strike_3"]:
		c.global_position = p.global_position+Vector3.RIGHT
		check(core.begin(id,c),id)
		for i in 3:
			core._process(.8)
		core.speed = 0.
		check(core.state==Core.State.ACTIVE,"active")
		if core.navel:
			finger(core)
		elif core.stomp:
			stomp(core,false)
			core.auto_thrust = false
			stomp(core,true)
		else:
			strike(core)
		core.reset_control()
		core.abort()
	g.queue_free()
	await process_frame
	print("v0629_pose_contact_fix_check: fails=",fails)
	quit(int(fails>0))


func pad(sk: Skeleton3D, side: String) -> Vector3:
	return sk.to_global(Core.Fingers.pad(sk,side+"Hand_a"))


func finger(core: Core):
	var a: Skeleton3D = core.surfaces[0].skeleton
	var gaps := [INF,INF]
	var error := 0.
	var wrist := 0.
	for i in 41:
		core.phase = i/41.
		core._process(.016)
		error = maxf(error,core.navel.tip.distance_to(core.navel.goal))
		var links := [joint(a,"R_UpperArm_a"),joint(a,"R_Forearm_a"),joint(a,"R_Hand_a")]
		wrist = maxf(wrist,rad_to_deg((links[2]-links[1]).angle_to(joint(a,"R_Middle_a")-links[2])))
		for j in 2:
			var body: Skeleton3D = core.surfaces[j].skeleton
			var hip := joint(body,"C_Hip_a")
			var chest := joint(body,"C_Spine_d")
			for k in 2:
				for step in 21:
					var q: Vector3 = links[k].lerp(links[k+1],step*.05)
					var center := Geometry3D.get_closest_point_to_segment(q,hip,chest)
					gaps[j] = minf(gaps[j],q.distance_to(center)-.123)
	print("METRIC arm clearance_m=",gaps," tip_m=",error," wrist_deg=",wrist)
	check(gaps.min()>=0. and error<.00002 and wrist<52.,"insertion")


func strike(core: Core):
	var a: Skeleton3D = core.surfaces[0].skeleton
	var b: Skeleton3D = core.surfaces[1].skeleton
	var gaps := [0.,0.,0.]
	var signed := INF
	for i in 185:
		if i>=101:
			core.auto_thrust = false
			core.control_xy = [Vector2.ONE,-Vector2.ONE,Vector2(1,-1),Vector2(-1,1)][(i-101)/21]
			core.control_depth = ((i-101)%21)*.1-1.
		core.phase = (i%101)/101.
		core._process(.016)
		var skin: Dictionary = core.snapshots[1]
		var palms := [pad(a,"L_"),pad(b,"L_"),pad(b,"R_")]
		for j in 3:
			var hit: Dictionary = [skin.shoulder_r,skin.waist_l,skin.waist_r][j]
			var d: Vector3 = palms[j]-hit.p
			gaps[j] = maxf(gaps[j],d.length())
			signed = minf(signed,d.dot(hit.n))
	print("METRIC strike=",core.strike.variant," grab/hips_m=",gaps," min_signed=",signed)
	check(gaps.max()<.03 and signed>=0.,"surface contact")


func stomp(core: Core, manual: bool):
	var a: Skeleton3D = core.surfaces[0].skeleton
	var b: Skeleton3D = core.surfaces[1].skeleton
	var angle := 0.
	var high := 0.
	var hand := -INF
	var margin := INF
	var rest := [0.,0.]
	var nearest := [INF,INF]
	var end := [0.,0.]
	core.phase = 0.
	for frame in 80:
		core._process(.016)
	var onset := -1
	var peak := 0
	var release := 0
	for i in 131:
		core.phase = minf(i/100.,.99)
		if manual:
			core.control_depth = 2.*smoothstep(25.,55.,i)-1.
		core._process(.016)
		var s := core.stomp
		if s.press>0 and onset<0:
			onset = i
		angle = maxf(angle,rad_to_deg((joint(a,"R_Foreleg_a")-joint(a,"R_UpperLeg_a")).angle_to(Vector3.DOWN)))
		high = maxf(high,a.to_local(s.ball).y)
		for j in 2:
			var side: String = ["L_","R_"][j]
			hand = maxf(hand,joint(a,side+"Hand_a").y-joint(a,"C_Spine_d").y)
			var dist := pad(b,side).distance_to(s.navel)
			if i==0:
				rest[j] = dist
			if dist<nearest[j]:
				nearest[j] = dist
				peak = i
			end[j] = dist
			for pt in [pad(b,side),joint(b,side+"Middle_c"),joint(b,side+"Hand_a")]:
				margin = minf(margin,(pt-s.ball).slide(Vector3.UP).length())
		if release==0 and nearest.max()<.46 and end.min()>rest.min()-.025:
			release = i
	print("METRIC manual=",manual," thigh=",angle," ball_m=",high," wrist_chest_m=",hand," clear_m=",margin," belly_m=",rest,nearest,end," frames=",[onset,peak,release])
	check(angle>104 and high>.49 and hand<=0.,"lift")
	check(onset>0 and peak>onset and release>peak and release<130 and margin>.12,"reflex")
	for j in 2:
		check(nearest[j]<rest[j]*.75 and end[j]>rest[j]-.025,"release")
