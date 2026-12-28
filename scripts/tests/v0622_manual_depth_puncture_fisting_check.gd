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
	var hud = game._hud
	var menu = hud.pair_menu
	menu.refresh(sys)
	p.set_first_person(true)
	for id in ["pair_fisting_1","pair_fisting_2","pair_fisting_3","pair_finger_navel","pair_dagger_belly"]:
		c.global_position = p.global_position+Vector3.RIGHT
		check(core.begin(id,c),"begin "+id)
		core._process(.81)
		core._process(.81)
		menu.refresh(sys)
		menu._toggle_control()
		check(core.auto_thrust and menu.thrust_button.is_visible_in_tree(),"default")
		check(not menu.reset_button.get_rect().intersects(menu.thrust_button.get_rect()),"buttons")
		menu.thrust_button.pressed.emit()
		core.control_xy = Vector2(.35,-.2)
		var depths := []
		var last := -1.
		var levels := [0.,.35,.5,.75,1.] if id=="pair_dagger_belly" else [0.,.35,.75,1.]
		for v in levels:
			menu.depth_slider.value = v*2-1
			core.phase = .1
			var pos := sample(core)
			var d: float = core.fist.depth if core.fist else core.navel.depth
			depths.append(snappedf(d*1000,.01))
			check(d>last+.0005,id+" depth "+str(d))
			last = d
			core.phase = .65
			var drift := pos.distance_to(sample(core))
			check(drift<.0001,id+" drift "+str(drift))
			if id=="pair_dagger_belly":
				var n = core.navel
				var hit: Dictionary = core.snapshots[1].navel
				var center: Vector3 = core.surfaces[1].snapshot(["navel"]).navel.p
				print("stab ",v," indent=",n.indent," entry=",n.penetration," pierced=",n.punctured," shift=",center.distance_to(hit.p)," error=",n.tip.distance_to(n.goal))
				check(absf(center.distance_to(hit.p)-core.control_xy.length()*.07)<.0001,"custom")
				check(n.punctured==(v>=.5),"puncture "+str(v))
				if v==.35:
					check(n.indent>0 and n.penetration==0,"press")
				if v>=.5:
					check(n.puncture_point.distance_to(hit.p)<.0001 and (v==.5 or n.penetration>0),"entry")
		print(id," mm=",depths)
		menu._toggle_control()
		check(not core.auto_thrust and core.control_xy.x>0,"retained")
		if id=="pair_finger_navel":
			hold(core)
		if id=="pair_fisting_2":
			var sk: Skeleton3D = c.get_skeleton()
			var h := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Head_a"))
			var belly: Vector3 = core.surfaces[0].snapshot(["navel"]).navel.p
			var angle := rad_to_deg(h.basis.z.angle_to(belly-h.origin))
			var err := belly.distance_to(c.get_secondary().gaze_target)
			print("gaze deg=",angle," target error=",err)
			check(angle<5 and err<.001,"gaze")
		core.reset_control()
		check(core.auto_thrust and core.offset==Vector3.ZERO,"reset")
		if id=="pair_fisting_3":
			clearance(core,p,c)
		if id=="pair_dagger_belly":
			core.control_xy = Vector2(-.35,.2)
			core.phase = .18
			sample(core)
			check(core.navel.indent>0 and not core.navel.punctured,"auto press")
			core.phase = .4
			sample(core)
			check(core.navel.punctured,"auto entry")
		core.abort()
	print("v0622_manual_depth_puncture_fisting_check: fails=",fails)
	quit(int(fails>0))


func sample(core: Core) -> Vector3:
	core._solve(core._config.clip,1./60,1.)
	if core.navel:
		return core.navel.tip
	var sk: Skeleton3D = core.actor.get_skeleton()
	return sk.to_global(Core.Fingers.pad(sk,"R_Hand_a"))


func hold(core: Core) -> void:
	var n = core.navel
	var rig = core.surfaces[1].rig
	var expected_pierced := false
	check(not rig.navel_pierced,"receiver intact before hold")
	for step in [[4.,.35,1.,0.],[2.5,0.,1.,2.5],[.1,.2,1.,0.],
			[2.5,0.,1.,2.5],[.1,0.,.6,0.],[2.5,0.,1.,2.5],[.6,0.,1.,3.1],[.1,0.,0.,0.]]:
		core.control_xy = Vector2.RIGHT*step[1]
		core.control_depth = step[2]
		core._solve(core._config.clip,step[0],1.)
		expected_pierced = expected_pierced or step[3]>=3.
		print("finger dt=",step[0]," timer=",n._navel_hold_sec," pierced=",n.navel_punctured,
			" rig.navel_pierced=",rig.navel_pierced)
		check(rig.navel_pierced==expected_pierced,"receiver puncture at "+str(step))
		check(is_equal_approx(n._navel_hold_sec,step[3]),"timer")
		check(n.navel_punctured==(step[3]>=3.) and n.indent>0,"hold")


func clearance(core: Core,p,c) -> void:
	var gap := INF
	var cam := INF
	var alignment := 1.
	var a: Skeleton3D = p.get_skeleton()
	var b: Skeleton3D = c.get_skeleton()
	for k in 32:
		core.phase = k/32.
		core._process(.001)
		var e := bone(a,"R_Forearm_a")
		var w := bone(a,"R_Hand_a")
		alignment = minf(alignment,(w-e).normalized().dot(core.fist.axis))
		for side in ["L_","R_"]:
			var pts := Geometry3D.get_closest_points_between_segments(e,w,bone(b,side+"Foreleg_a"),bone(b,side+"Foot_a"))
			gap = minf(gap,pts[0].distance_to(pts[1])-.072)
		var eye: Vector3 = p._camera.global_position
		for sk in [a,b]:
			for v in p._pair_capsules(sk):
				cam = minf(cam,eye.distance_to(Geometry3D.get_closest_point_to_segment(eye,v[0],v[1]))-v[2])
	var distance: float = p.global_position.distance_to(c.global_position)
	print("distance=",distance," shin gap=",gap," cam=",cam," axis=",alignment)
	check(distance<.72 and gap>0 and cam>0 and alignment>.999,"clearance")


func bone(sk: Skeleton3D, key: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(sk.find_bone(key)).origin)
