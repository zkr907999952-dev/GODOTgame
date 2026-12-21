extends "res://tools/verify_tifa_rig.gd"

const DT := 1.0 / 60
var loco: SoftLoco
var sk: Skeleton3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	var player = main.get_node("Player")
	loco = player.get_loco()
	sk = loco.skeleton
	var vs = main.vehicle_system
	var pos: Vector3 = player.global_position
	var mask: int = player.collision_mask
	var vel: Vector3 = player.velocity
	var m = loco.motion
	var yaw: float = player.get_node("Body").rotation.y
	var forward := Basis(Vector3.UP,yaw).z
	for i in 8:
		m.sample(player,forward*(i+1)*0.45,yaw,true,DT,true)
	_check(m.lead > 0.01 and m.pitch > 0.04,"start")
	m.sample(player,Vector3.ZERO,yaw,true,DT,true)
	_check(m.brake > 0.01,"stop follow")
	for i in 17:
		m.sample(player,Vector3.ZERO,yaw,true,DT,true)
	_check(m.brake < -0.002,"rebound")
	m.sample(player,-forward*3,yaw,true,DT,true)
	m.sample(player,Vector3.ZERO,yaw,true,DT,true)
	_check(m.brake < 0,"reverse stop")
	for i in 10:
		yaw += 0.04
		m.sample(player,Basis(Vector3.UP,yaw).z*3,yaw,true,DT,true)
	_check(m.roll < -0.03,"bank")
	m.sample(player,Vector3.DOWN*6,yaw,false,DT,true)
	for i in 4:
		m.sample(player,Vector3.ZERO,yaw,true,DT,true)
	_check(m.compression > 0.4 and m.head < m.compression,"landing")
	for i in 20:
		m.sample(player,Vector3.ZERO,yaw,true,DT,true)
	_check(m.head > m.compression,"head lag")
	var steps := [false,false]
	for i in 40:
		yaw += 0.045
		m.sample(player,Vector3.ZERO,yaw,true,DT,true)
		loco.apply_pose(0,0,0,false,false,DT,0)
		if m.lift > 0.024:
			steps[m.side] = _bone("L_Foot_a" if m.side == 0 else "R_Foot_a").y > 0.137
	# Isolate the overlay from automatic gaze, balance and breathing.
	var before: Array[Basis] = [Basis.IDENTITY,Basis.IDENTITY,Basis.IDENTITY]
	var bones := ["C_Hip_a","C_Spine_b","C_Head_a"]
	for i in 3:
		before[i] = sk.get_bone_global_pose(sk.find_bone(bones[i])).basis
	m.sample(player,Vector3.ZERO,yaw+0.045,true,DT,true)
	m.apply(sk,loco.bone_idx,DT,false)
	var angles := Vector3.ZERO
	for i in 3:
		angles[i] = (sk.get_bone_global_pose(sk.find_bone(bones[i])).basis*before[i].inverse()).get_euler().y
	_check(angles.x < 0 and angles.y > 0 and angles.z > angles.y,"pelvis lags chest and head")
	_check(steps.all(func(x): return x) and m.twist > 0.09,"alternating pivot")
	for i in 24:
		yaw += 0.045
		m.sample(player,Vector3.ZERO,yaw,true,DT,false)
	_check(m.weight < 0.001 and m.lift < 0.001,"aim gate")
	_check(player.global_position == pos and player.velocity == vel and mask == player.collision_mask,"visual only")
	var slope := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(4,0.2,4)
	slope.add_child(shape)
	main.add_child(slope)
	slope.rotation.z = 0.26
	slope.position.y = 10-0.1/cos(0.26)
	await physics_frame
	await physics_frame
	player.global_position = Vector3(0,10,0)
	player.get_node("Body").rotation.y = 0
	loco.apply_pose(0,0,0,false,false,DT,0)
	var flat := _bone("L_Foot_a")
	var base := sk.get_bone_global_pose(sk.find_bone("L_Foot_a")).basis
	for i in 36:
		m.sample(player,Vector3.ZERO,0,true,DT,true)
		loco.apply_pose(0,0,0,false,false,DT,0)
	var up := sk.get_bone_global_pose(sk.find_bone("L_Foot_a")).basis*base.inverse()*Vector3.UP
	_check(up.dot(slope.global_basis.y)>0.999 and m.drop>0.025,"normal and drop")
	for prefix in ["L","R"]:
		var foot := _bone(prefix+"_Foot_a")
		var thigh := _bone(prefix+"_UpperLeg_a")
		var knee := _bone(prefix+"_Foreleg_a")
		_check(absf(foot.y-0.12-foot.x*tan(0.26))<0.01,"ankle "+prefix)
		_check((knee-thigh).slide((foot-thigh).normalized()).z>0,"pole "+prefix)
	for i in 28:
		m.sample(player,Vector3.ZERO,0,false,DT,true)
		loco.apply_pose(0,0,0,true,false,DT,0)
	_check(m.drop<0.001 and m.lift<0.001,"air")
	loco.face_expression.set_foot_pose("point")
	for i in 30:
		m.sample(player,Vector3.ZERO,i*0.05,true,DT,true)
		loco.apply_pose(0,0,0,false,false,DT,0)
	_check(m.drop==0 and m.lift==0 and absf(_bone("L_Foot_a").y-flat.y)<0.01,"manual feet")
	loco.face_expression.clear_foot_pose()
	player.global_position = pos
	slope.queue_free()
	for bed in vs.vehicles:
		if vs.kind_of(bed) == "exam_bed":
			await _round_trip(vs,player,bed,true)
			break
	var car = vs._spawn_car(player.global_position+Vector3(2,0,0),0,false,"room")
	await _round_trip(vs,player,car,false)
	player.set_play_mode(player.GameMode.CONTROL)
	player.global_position = pos
	for stance in ["crouch","prone"]:
		player.force_stance(stance)
		for i in 22:
			player._yaw += 0.09
			await physics_frame
		_check(player._stance == stance and loco.motion.weight<0.001 and loco.motion.lift==0,stance+" gate "+str([player._stance,loco.motion.weight,loco.motion.lift]))
	player.force_stance("stand")
	for i in 18:
		await physics_frame
	_check(loco.motion.weight>0.95,"standing resumes")
	var ws = player.get_weapons()
	ws.select("rifle")
	for i in 4:
		ws.debug_finish_state()
		await physics_frame
	ws.set_ads(true)
	for i in 24:
		player._yaw += 0.06
		await physics_frame
	_check(ws.ads and loco.motion.weight<0.001 and loco.motion.lift==0,"rifle ADS gate "+str([ws.ads,loco.motion.weight,loco.motion.lift]))
	print("v0562_check: fails=",fails)
	quit(int(fails>0))

func _bone(n: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(n)).origin

func _hip() -> Vector3:
	return sk.global_transform*_bone("C_Hip_a")

func _round_trip(vs, player, v, bed: bool) -> void:
	player.global_position = v.global_position + Vector3(1.2 if bed else 2.0,0.1,0)
	vs._update_nearest()
	var mask: int = player.collision_mask
	var start := _hip()
	_check(vs.try_enter(),"enter")
	var goal := _hip()
	var xf: Transform3D = player.get_node("Body").global_transform
	var tr = player.pose_transition
	var cam: Camera3D = player.get_camera()
	var initial: Vector3 = tr.start_camera.origin
	cam.global_position += Vector3.UP
	var camera_goal := cam.global_transform
	tr.render(tr.duration*0.5)
	tr.render_camera()
	_check(cam.global_position.distance_to(initial.lerp(camera_goal.origin,0.5))<0.001,"camera midpoint")
	_check(_hip().distance_to(start.lerp(goal,0.5))<0.001,"enter midpoint")
	_check(player.collision_mask==0 and loco.motion.lift==0,"occupied")
	tr.restore()
	_check(cam.global_transform.is_equal_approx(camera_goal),"camera restore")
	cam.global_position -= Vector3.UP
	tr.render(tr.duration*0.5)
	_check(_hip().distance_to(goal)<0.0001 and player.get_node("Body").global_transform==xf,"exact seat")
	if bed:
		# Repeat entry and interrupt it at the midpoint, before baking.
		_check(vs.try_exit(),"reset for interrupt")
		player.finish_pose_transition()
		vs.nearest = v
		_check(vs.try_enter(),"repeat bed entry")
		goal = _hip()
		tr.render(tr.duration*0.5)
		var surgery = player.get_surgery()
		_check(surgery.enter_surgery(),"surgery during entry")
		_check(tr.source.is_empty() and _hip().distance_to(goal)<0.0001,"surgery restores exact target")
		surgery.exit_surgery()
	var dest: Vector3 = vs._exit_stand_dest(v)
	_check(vs.try_exit(),"exit")
	if not bed:
		vs._tick_board_anim(0.6)
	var end := _hip()
	tr.render(tr.duration*0.5)
	_check(_hip().distance_to(goal.lerp(end,0.5))<0.001,"exit midpoint")
	player.finish_pose_transition()
	_check(_hip().distance_to(end)<0.0001 and player.global_position.distance_to(dest)<0.001 and player.collision_mask==mask,"exact exit")
