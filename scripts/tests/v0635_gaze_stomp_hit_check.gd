extends "v0629_pose_contact_fix_check.gd"

const DT := 1./60.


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
	print("0.4.194 peak switches=22 min dwell=.25 reversals=38 eye_mm=[17.25,56.80,35.94] rest_m=.605 dent=0 waves=0")
	for role in ["actor","receiver"]:
		for manual in [false,true]:
			sample(core,p,c,"pair_stomp_belly",role,manual)
	for id in ["pair_belly_strike_1","pair_belly_strike_2","pair_belly_strike_3","mutual_caress_1"]:
		sample(core,p,c,id,"actor",false)
	g.queue_free()
	await process_frame
	print("v0635_gaze_stomp_hit_check: fails=",fails)
	quit(int(fails>0))


func sample(core: Core,p,c,id: String,role: String,manual: bool):
	c.global_position = p.global_position+Vector3.RIGHT
	check(core.begin(id,c,role),id)
	core.auto_thrust = not manual
	var sk: Skeleton3D = p.get_skeleton()
	var body: Skeleton3D = core.receiver.get_skeleton()
	var rig = core.receiver.get_organs()
	var error := [0.,0.,0.]
	var neck := [INF,INF,INF]
	var rest := 0.
	var dent := 0.
	var mismatch := 0.
	var waves := 0
	var actor_rig = core.actor.get_organs()
	var initial_wave = actor_rig._waves.back() if actor_rig.active_waves() else null
	var switches := [0,0]
	var dwell := [INF,INF]
	var last := [0,0]
	var site := [false,false]
	var flips := [0,0]
	var direction := [0,0]
	var extreme := [0.,0.]
	var frames := 0
	var elapsed := 0
	for step in 900:
		if manual: core.control_depth = -cos(frames*TAU/150.)
		for fb in core.feedback:
			# Supply a fresh neck pose as locomotion does before additive gaze.
			var skeleton: Skeleton3D = fb.secondary.skeleton
			skeleton.reset_bone_pose(skeleton.find_bone("C_Neck_a"))
			fb.secondary._update_gaze(DT)
			fb.secondary._apply_gaze()
		var previous_wave = rig._waves.back() if rig.active_waves() else null
		core._process(DT)
		if core.state==Core.State.IDLE: break
		if core.state==Core.State.ALIGN: continue
		elapsed += 1
		if core.stomp:
			var pos: Vector3 = p._camera.global_position
			var stage := [Core.State.ENTER,Core.State.ACTIVE,Core.State.EXIT].find(core.state)
			var anchor := (joint(sk,"L_Eye")+joint(sk,"R_Eye"))*.5
			if role=="receiver":
				var feet := sk.global_basis.z.slide(Vector3.UP).normalized()
				anchor += (feet*.028+Vector3.UP*.010)*core.weight
			error[stage] = maxf(error[stage],pos.distance_to(anchor)*1000.)
			neck[stage] = minf(neck[stage],pos.y-joint(sk,"C_Neck_a").y)
		if core.state!=Core.State.ACTIVE: continue
		frames += 1
		for i in 2:
			var fb = core.feedback[i]
			var d = fb.director
			var other: Skeleton3D = core.surfaces[1-i].skeleton
			var face := (joint(other,"L_Eye")+joint(other,"R_Eye"))*.5
			var at_site: bool = d.target.distance_to(face)>.18
			check(at_site==d.glancing,"focus changed without stimulus")
			if not at_site: check(d.target.distance_to(face)<.002,"partner eyes")
			if at_site!=site[i]:
				switches[i] += 1
				dwell[i] = minf(dwell[i],(elapsed-last[i])*DT)
				last[i] = elapsed
				site[i] = at_site
			# Count excursions over 3.4 degrees, ignoring fixation noise.
			var pitch: float = fb.secondary.gaze_eye_pitch
			var diff: float = pitch-extreme[i]
			if absf(diff)>.06 and signf(diff)!=direction[i]:
				if direction[i]!=0: flips[i] += 1
				direction[i] = signf(diff)
			if diff*direction[i]>0: extreme[i] = pitch
		if core.stomp:
			if core.stomp.cover_age>1.15:
				for side in ["L_","R_"]:
					var palm := pad(body,side)
					rest = maxf(rest,palm.distance_to(Geometry3D.get_closest_point_to_segment(palm,joint(body,"C_Hip_a"),joint(body,"C_Spine_d"))))
			rig.flush_uniforms()
			var mat = rig._skin_mats[0]
			var depth := 0.
			if mat.get_shader_parameter("dent").w>0.:
				depth = mat.get_shader_parameter("dent_off").length()
			dent = maxf(dent,depth)
			mismatch = maxf(mismatch,absf(depth-.021*core.stomp.press))
		if core.stomp or core.strike:
			var wave = rig._waves.back() if rig.active_waves() else null
			var impact: bool = core.feedback[1].director.age<=DT+.00001
			check(impact==(not is_same(previous_wave,wave)),"one wave per contact")
			check(is_same(initial_wave,actor_rig._waves.back() if actor_rig.active_waves() else null),"actor isolation")
			if impact and wave!=null:
				var hit: Vector3 = core.stomp.navel if core.stomp else core.strike.site
				check((rig._frame*wave.p).distance_to(hit)<.002,"wave center")
				waves += 1
		if frames==600: core.finish()
	print(id," ",role," manual=",manual," switches=",switches," dwell=",dwell," reversals=",flips," eye_mm=",error," neck=",neck," rest=",rest," dent=",dent," mismatch=",mismatch," waves=",waves)
	check(frames==600 and core.state==Core.State.IDLE,"cycle")
	check(dwell.min()>=.98 and switches.max()<=6 and flips.max()<=20,"stable gaze")
	if id!="mutual_caress_1": check(waves>0 and switches[1]>=2,"impact and return")
	if id=="pair_stomp_belly":
		check(error.max()<3. and neck.min()>0.,"lens")
		check(rest>0. and rest<.25,"rest")
		check(dent>.018 and mismatch<.001,"dent")
	core.reset_control()
