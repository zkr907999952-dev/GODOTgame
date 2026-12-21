extends "res://tools/verify_tifa_rig.gd"

const DT := 1.0 / 60
var sk: Skeleton3D
var loco: SoftLoco
var player
var sec
var previous := []
var velocity := []
var last_dt := DT
var peak := Vector4.ZERO
var accel := Vector4.ZERO
var frame := Vector4.ZERO
var reversal := 0.0

func _initialize() -> void:
	_run.call_deferred()

# World and parent-local axes for each bone. Quaternion log avoids the
# precision loss of acos(dot) near zero and is invariant to q -> -q.
func _measure(i: int, dt: float) -> void:
	var poses := []
	for bone in ["C_Head_a","C_Neck_a"]:
		var idx := sk.find_bone(bone)
		poses.append((sk.global_basis * sk.get_bone_global_pose(idx).basis).get_rotation_quaternion())
		poses.append(sk.get_bone_pose_rotation(idx))
	var rates := []
	if previous:
		for j in 4:
			var q: Quaternion = (poses[j]*previous[j].inverse()).normalized()
			if q.w < 0:
				q = -q
			var axis := Vector3(q.x,q.y,q.z)
			var rate := axis.normalized()*rad_to_deg(2*atan2(axis.length(),q.w))/dt
			rates.append(rate)
			if rate.length()*dt > peak[j]:
				peak[j] = rate.length()*dt
				frame[j] = i
			if velocity:
				# A single bad pose produces opposite rotations on adjacent frames.
				var prior: Vector3 = velocity[j]
				var backtrack := -rate.dot(prior.normalized())*dt
				reversal = maxf(reversal,minf(prior.length()*last_dt,backtrack))
				accel[j] = maxf(accel[j],rate.distance_to(velocity[j])*2/(dt+last_dt))
	previous = poses
	velocity = rates
	last_dt = dt

func _finish(label: String, step: float, limit: float) -> void:
	print("PEAK ",label," degrees ",peak," frame ",frame," deg/s² ",accel," reversal ",reversal)
	_check(peak[peak.max_axis_index()] < step and accel[accel.max_axis_index()] < limit and reversal < 0.5,label)
	previous.clear()
	velocity.clear()
	peak = Vector4.ZERO
	accel = Vector4.ZERO
	frame = Vector4.ZERO
	reversal = 0.0

func _target(yaw: float, dist: float) -> void:
	var spine: Transform3D = sec._bone_world_xform("C_Spine_c")
	var origin: Vector3 = sec._bone_world_xform("C_Neck_a").origin + spine.basis.y.normalized()*0.12
	sec.set_gaze_target(origin + spine.basis.orthonormalized()*Vector3(sin(yaw),0,cos(yaw))*dist)


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	player = main.get_node("Player")
	loco = player.get_loco()
	sk = loco.skeleton
	sec = loco.secondary
	sec._rng.seed = 88
	loco._balance_rng.seed = 88
	sec.clear_gaze()
	for scenario in ["idle","focus","edge","orbit","zoom","teleport"]:
		var count := 1300 if scenario == "idle" else 480
		for i in count:
			var dt := DT
			var angle := 0.4
			var dist := 0.45
			match scenario:
				"edge": angle = 1.81 if i%90 == 80 else 1.75
				"orbit": angle = 1.75 + i*TAU/210
				"zoom":
					dist = 0.7 + 0.55*sin(i*0.085)
					if i%60 == 42:
						dt = 0.08
				"teleport":
					angle = -1.4 if i == 240 else 1.4
					if i == 240:
						dt = 0.12
			_target(angle,dist)
			loco.face_expression.observe(-1 if scenario == "focus" and i == 320 else dist,dt)
			loco.apply_pose(0,0,0,false,false,dt,0)
			if i >= 60 or scenario == "orbit":
				_measure(i,dt)
		if scenario == "edge":
			_check(sec.gaze_neck_yaw > 1 and sec.gaze_head_yaw > 0.25,"tracking remains responsive")
		_finish(scenario,3 if scenario=="orbit" else 1,2000)
	sec.clear_gaze()
	for i in 240:
		loco.apply_pose(0,0,0,false,false,DT,0)
	loco.balance = 1
	loco._from = 1
	loco._to = 1
	for i in 60:
		var mag := 1.0 if i == 35 else 0.0
		loco.apply_pose(mag,0,mag,false,false,DT,mag)
		_measure(i,DT)
	_finish("shift",0.5,1200)
	var body: Node3D = player.get_node("Body")
	var saved := body.rotation
	for i in 600:
		var dt := 0.08 if i in [155,275,505] else DT
		var run := i>=180 and i<360
		var air := (i>=410 and i<430) or i==570
		var speed := 4.5 if run else (1.65 if i<180 else 0.0)
		var yaw := wrapf(3.0+2.0*smoothstep(470,550,i),-PI,PI)
		body.rotation.y = yaw
		var v := Basis(Vector3.UP,yaw).z*speed if not air else Vector3.DOWN*6
		loco.motion.sample(player,v,yaw,not air,dt,true)
		var mag := float(speed>0)
		loco.apply_pose(mag,0,mag,air,run,dt,speed)
		_measure(i,dt)
		if i in [410,430,570,571]:
			print("PEAK event ",i," ",velocity[0].length()*dt," ",velocity[3].length()*dt)
			_check(velocity[3].length()*dt < 0.5,"neck track "+str(i))
	_finish("walk run stop landing pivot",12,10000)
	body.rotation = saved
	for n in range(1,9):
		var clip := "dance"+str(n)
		loco.set_dance(clip)
		loco.phase = 1.0 - 50*DT/float(loco.clips[clip].dur)
		for i in 65:
			loco.apply_pose(0,0,0,false,false,DT,0)
			if i>=35:
				_measure(i,DT)
		_finish(clip,12,10000)
	loco.clear_dance()
	for i in 60:
		loco.apply_pose(0,0,0,false,false,DT,0)
	var vs = main.vehicle_system
	var visited := false
	for bed in vs.vehicles:
		if vs.kind_of(bed) == "exam_bed":
			visited = true
			_visit(vs,bed,true)
			break
	_check(visited,"exam bed available")
	_visit(vs,vs._spawn_car(player.global_position+Vector3(2,0,0),0,false,"room"),false)
	print("v0564_check: fails=",fails)
	quit(int(fails>0))

func _visit(vs, vehicle, bed: bool) -> void:
	player.global_position = vehicle.global_position + Vector3(1.2 if bed else 2.0,0.1,0)
	vs._update_nearest()
	_check(vs.try_enter(),"enter")
	var tr = player.pose_transition
	for i in 150:
		tr.restore()
		vs._process_occupied(DT)
		tr.render(DT)
		_measure(i,DT)
	_finish("bed" if bed else "seat",12,10000)
	if bed:
		_check(player.is_display_mode(),"bed observation")
		for i in 240:
			_target(0.6 if i < 110 else 2.6,1.5)
			player.get_camera().global_position = sec.gaze_target
			vs._apply_exam_pose(DT)
			if i>70:
				_measure(i,DT)
		_finish("bed orbit",3,4000)
	_check(vs.try_exit(),"exit")
	if not bed:
		vs._tick_board_anim(0.6)
	for i in 60:
		tr.restore()
		loco.apply_pose(0,0,0,false,false,DT,0)
		tr.render(DT)
		_measure(i,DT)
	_finish("exit",12,10000)
