extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const Pads = preload("res://scripts/interaction/finger_pose_solver.gd")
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
	for role in ["actor","receiver"]:
		for id in core.registry:
			if not core.begin(id,c,role):
				check(false,id+" begin")
				continue
			# ALIGN resets the companion spring after scripted root displacement.
			core._process(.8)
			var baseline := []
			if id=="mutual_caress_1":
				for i in 2:
					baseline.append(breast_position(core.actors[i],SIDES[i]))
			core._process(.8)
			check(core.state==Core.State.ACTIVE,id+" active")
			metrics.clear()
			for k in 64:
				core.phase = k/64.
				core._solve(core._config.clip,1./60,1.)
				measure(core)
				for i in baseline.size():
					var travel := breast_position(core.actors[i],SIDES[i]).distance_to(baseline[i])
					record("bone"+str(i),travel,0,.019)
			if id=="mutual_caress_1":
				for i in 2:
					var span: Vector2 = metrics["knead"+str(i)]
					check(span.y-span.x>.008,"knead excursion")
					var bone_span: Vector2 = metrics["bone"+str(i)]
					check(bone_span.y-bone_span.x>.008,"breast bone excursion")
			if id=="pair_fisting_2":
				check(metrics.depth.y-metrics.depth.x>.10,"stroke range")
			var participants := core.actors.duplicate()
			core.finish()
			core._process(.8)
			if id=="mutual_caress_1":
				for i in 2:
					record("bone_reset",breast_position(participants[i],SIDES[i]).distance_to(baseline[i]),0,.00001)
				for actor in [p,c]:
					for side in actor.get_secondary().breasts.debug_state().values():
						record("reset",side.knead.length(),0,.00001)
			print(role," ",id," ",metrics)
	print("v0616_pair_pose_polish_check: fails=",fails)
	quit(int(fails>0))


var metrics := {}
const SIDES = ["L_","R_"]


func record(key: String, value: float, low: float, high: float = INF) -> void:
	var span: Vector2 = metrics.get(key,Vector2(INF,-INF))
	metrics[key] = Vector2(minf(span.x,value),maxf(span.y,value))
	check(value>=low and value<=high,key+" "+str(value))


func breast_position(actor, side: String) -> Vector3:
	var sk: Skeleton3D = actor.get_skeleton()
	return sk.get_bone_pose_position(sk.find_bone(side+"Breast_a_Phy"))


func bone(s, name: String) -> Vector3:
	return s.coarse(name,Vector3.ZERO)


func pad(s, name: String) -> Vector3:
	return s.skeleton.to_global(Pads.pad(s.skeleton,name))


func gap(a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> float:
	var pts := Geometry3D.get_closest_points_between_segments(a,b,c,d)
	return pts[0].distance_to(pts[1])


func curl(sk: Skeleton3D, side: String, fist: bool) -> void:
	for digit in Pads.DIGITS:
		for link in ["a","b","c"]:
			var i := sk.find_bone(side+digit+"_"+link)
			var angle := sk.get_bone_pose_rotation(i).angle_to(sk.get_bone_rest(i).basis.get_rotation_quaternion())
			if digit=="Thumb" and link=="a":
				record("opposition",angle,.85 if fist else .46)
			else:
				record("curl",angle,(.78 if digit=="Thumb" else 1.1) if fist else .29,1.7 if fist else .94)


func measure(core: Core) -> void:
	var a = core.surfaces[0]
	var b = core.surfaces[1]
	if core.stomp:
		if core.stomp.press>.95:
			record("ball",core.stomp.ball.distance_to(core.snapshots[1].navel.p),0,.025)
		return
	if core.navel:
		for side in SIDES:
			curl(b.skeleton,side,false)
		return
	if core.fist:
		curl(b.skeleton,"R_",true)
		var knuckles := (bone(b,"R_Index_b")+bone(b,"R_Middle_b"))*.5
		record("thumb",pad(b,"R_Thumb_c").distance_to(knuckles),0,.021)
		match core.fist.variant:
			1:
				for side in SIDES:
					record("knee",pad(a,side+"Hand_a").distance_to(bone(a,side+"Foreleg_a")),.047,.066)
			2:
				var origin: Vector3 = a.rig.anus_world()
				var axis: Vector3 = a.rig.anus_axis_world()
				var hand := pad(b,"R_Hand_a")
				record("lateral",(hand-origin).slide(axis).length(),0,.008)
				record("depth",(hand-origin).dot(axis),0,.24)
				var elbow := bone(b,"R_Forearm_a")
				var wrist := bone(b,"R_Hand_a")
				record("entry",Geometry3D.get_closest_point_to_segment(origin,elbow,hand).distance_to(origin),0,.03)
				record("alignment",(wrist-elbow).normalized().dot(axis),.85)
				for side in SIDES:
					var hip := bone(a,side+"UpperLeg_a")
					var glute: Vector3 = hip - a.rig._anal_pose().basis.z*.049
					record("glute",glute.distance_to(Geometry3D.get_closest_point_to_segment(glute,elbow,wrist))-.071,.001)
					record("thigh",gap(elbow,wrist,bone(a,side+"UpperLeg_a"),bone(a,side+"Foreleg_a"))-.072,.001)
			3:
				for x in SIDES:
					for y in SIDES:
						record("shin",gap(bone(a,x+"Foreleg_a"),bone(a,x+"Foot_a"),bone(b,y+"Foreleg_a"),bone(b,y+"Foot_a"))-.087,.001)
				arms(core)
		return
	for i in 2:
		var s = core.surfaces[i]
		var other = core.surfaces[1-i]
		var side: String = SIDES[i]
		var key := "nipple_r" if i==0 else "nipple_l"
		var hit: Dictionary = other.snapshot([key])[key]
		var center: Vector3 = hit.p-hit.n*.082
		for name in ["Hand_a","Index_c","Middle_c","Ring_c","Pinky_c"]:
			record("surface_"+name,absf(pad(s,side+name).distance_to(center)-.082),0,.016)
		var state: Dictionary = core.feedback[1-i].secondary.breasts.debug_state()
		record("knead"+str(i),state["R" if i==0 else "L"].knead.length(),0,.018)
		var hip: Transform3D = other.rig._anal_pose()
		var mouth: Vector3 = hip*other.rig.introitus_rest()
		var axis: Vector3 = (hip.basis*other.rig._canal_rest.axis_ab).normalized()
		for digit in ["Index_c","Middle_c"]:
			var delta := pad(s,SIDES[1-i]+digit)-mouth
			record("external",delta.dot(axis),-.026,.001)
			record("radial",delta.slide(axis).length(),0,.04)
	arms(core)


func arms(core: Core) -> void:
	var segments := []
	for s in core.surfaces:
		for side in SIDES:
			var shoulder := bone(s,side+"UpperArm_a")
			var elbow := bone(s,side+"Forearm_a")
			var wrist := bone(s,side+"Hand_a")
			for limb in [[shoulder,elbow],[elbow,wrist]]:
				for body in core.surfaces:
					if core.fist:
						for breast in SIDES:
							var tip := bone(body,breast+"Breast_b_Phy")
							record("chest",tip.distance_to(Geometry3D.get_closest_point_to_segment(tip,limb[0],limb[1]))-.077,.001)
					record("torso",gap(limb[0],limb[1],bone(body,"C_Spine_b" if core.fist else "C_Hip_a"),bone(body,"C_Spine_d"))-.108,.001)
				if not core.fist:
					for prev in segments:
						if prev[1]!=limb[0]:
							record("arms",gap(prev[0],prev[1],limb[0],limb[1])-.062,.001)
				segments.append(limb)
