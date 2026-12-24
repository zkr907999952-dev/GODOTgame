extends "res://tools/verify_tifa_rig.gd"

const Seat := preload("res://scripts/vehicles/seat_pose.gd")
const Exam := preload("res://scripts/vehicles/exam_pose.gd")
var loco := SoftLoco.new()
var sk: Skeleton3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var model := (load("res://assets/characters/tifa/Tifa_Web_Skinned.glb") as PackedScene).instantiate()
	root.add_child(model)
	root.add_child(loco)
	sk = model.find_children("*", "Skeleton3D", true, false)[0]
	_check(loco.setup(sk), "setup")
	var expected := ["standIdle", "walk", "walkBack", "walkLeft", "walkRight",
		"run", "runBack", "runLeft", "runRight", "jump", "crouchIdle",
		"crouchWalk", "crouchBack", "crouchLeft", "crouchRight", "crawl", "proneIdle", "proneWalk",
		"swimTread", "swimBreast", "swimFreestyle"]
	for i in range(1, 9):
		expected.append("dance%d" % i)
	_check(loco.clips.size() == expected.size(), "clip set")
	for key in expected:
		_check(loco.clips.has(key), "missing " + key)
	for key in loco.clips:
		_clip(key, loco.clips[key])
	_motion()
	_occupied()
	print("v0563_check: fails=", fails)
	quit(int(fails > 0))


func _clip(key: String, c: Dictionary) -> void:
	_check(not c.bones.has("C_Head_a"), key+" head track")
	var n := int(c.n)
	_check(c.hipY.size() == n and c.dur > 0, key)
	for bone in c.bones:
		var track: Array = c.bones[bone]
		_check(track.size() == n and loco.bone_idx.has(bone), key + bone)
		for v in track:
			var q := loco._frame_to_quat(v)
			if v.size() == 4:
				q = Quaternion(v[0], v[1], v[2], v[3])
			_check(q.is_finite() and absf(q.length() - 1) < 0.00001, key + bone)
	for i in n:
		var sample := loco.sample_clip(c, (i + 0.5) / n, key != "jump")
		for q: Quaternion in sample.poseQ.values():
			_check(q.is_finite() and q.is_normalized(), key + " interpolation")
	if key == "jump":
		return
	# Compare one-sided velocities in the same tangent plane (rad/key).
	var h := 0.002
	var a := loco.sample_clip(c, -h/n, true)
	var b := loco.sample_clip(c, 0, true)
	var d := loco.sample_clip(c, h/n, true)
	var error := 0.0
	for bone in b.poseQ:
		var q: Quaternion = b.poseQ[bone]
		var left: Quaternion = q.inverse() * a.poseQ[bone]
		var right: Quaternion = q.inverse() * d.poseQ[bone]
		_check(absf(left.w) > 0.9999 and absf(right.w) > 0.9999, key + " seam")
		var diff := Vector3(left.x,left.y,left.z)*signf(left.w) + Vector3(right.x,right.y,right.z)*signf(right.w)
		error = maxf(error, diff.length()*2/h)
	_check(error < 0.025 and absf(a.hipY+d.hipY-2*b.hipY)/h < 0.002, "%s seam %f hip %f" % [key,error,absf(a.hipY+d.hipY-2*b.hipY)/h])


func _width(part: String) -> float:
	return sk.get_bone_global_pose(loco.bone_idx["L_"+part+"_a"]).origin.x - sk.get_bone_global_pose(loco.bone_idx["R_"+part+"_a"]).origin.x


func _motion() -> void:
	loco.apply_pose(0,0,0,false,false,0.016)
	print("metric idle ", _width("Foot"), " ", _width("Foreleg"), " ", _width("Forearm"))
	_check(_width("Foot") > 0.16 and _width("Foot") < 0.24 and _width("Foreleg") < 0.24, "idle stance")
	# 0.4.161 standIdle uses captured arms. Match the bilateral v0602 idle limits.
	for side in ["L_", "R_"]:
		var upper := sk.get_bone_global_pose(loco.bone_idx[side+"UpperArm_a"]).origin
		var elbow := sk.get_bone_global_pose(loco.bone_idx[side+"Forearm_a"]).origin
		var hand := sk.get_bone_global_pose(loco.bone_idx[side+"Hand_a"]).origin
		var bend := rad_to_deg((elbow-upper).angle_to(hand-elbow))
		_check(bend > 9 and bend < 35 and absf(hand.z-sk.get_bone_global_pose(loco.bone_idx.C_Hip_a).origin.z) < 0.09,side+" idle elbow")
	for side in ["L_Shoulder_a", "R_Shoulder_a"]:
		var q := Quaternion(Vector3.BACK, -0.016 if side == "L_Shoulder_a" else 0.016)
		_check(sk.get_bone_pose_rotation(loco.bone_idx[side]).angle_to(loco._soft_to_godot_pose(side,q)) < 0.002, "shoulder release")
	for sprint in [false,true]:
		loco._reset_blend_for_debug()
		var peak := 0.0
		var feet := 0.0
		var anchor_error := 0.0
		var yaw_peak := 0.0
		var counter := 0.0
		for i in 48:
			loco.phase = i/48.0
			loco.apply_pose(1,0,1,false,sprint,0.016,0)
			peak = maxf(peak, absf(sk.get_bone_pose_position(loco.bone_idx.C_Hip_a).x))
			feet += absf(_width("Foot"))/48
			var foot := sk.get_bone_global_pose(loco.bone_idx.L_Foot_a)
			var thigh := sk.get_bone_global_pose(loco.bone_idx.L_UpperLeg_a)
			var pose := loco.last_soft_q
			var leg: Quaternion = pose.C_Hip_a * pose.L_UpperLeg_a
			var original := thigh.origin - Vector3.RIGHT * loco._hip_x
			original += leg * (loco.rest_pos.L_Foreleg_a - loco.rest_pos.L_UpperLeg_a)
			original += (leg * pose.L_Foreleg_a) * (loco.rest_pos.L_Foot_a - loco.rest_pos.L_Foreleg_a)
			var hip_yaw := Basis(Quaternion(pose.C_Hip_a)).get_euler(EULER_ORDER_XYZ).y
			var chest_yaw := Basis(Quaternion(pose.C_Spine_a * pose.C_Spine_b * pose.C_Spine_c)).get_euler(EULER_ORDER_XYZ).y
			yaw_peak = maxf(yaw_peak, absf(hip_yaw))
			counter += hip_yaw * chest_yaw
			anchor_error = maxf(anchor_error, original.distance_to(foot.origin))
		_check(anchor_error < 0.0001,"gait keeps ankle anchor %f" % anchor_error)
		print("metric gait ", peak, " ", feet, " yaw ", yaw_peak, " counter ", counter)
		_check(yaw_peak > 0.025 and counter < 0, "hip and chest counter-rotation")
		_check(peak > 0.007 and peak < 0.014 and feet < 0.14, "gait")
		# Mixamo walk supplies wrist tracks. Run still uses the procedural fallback.
		var sample := loco.sample_clip(loco.clips[loco.current_clip],loco.phase,true)
		for side in ["L_Hand_a","R_Hand_a"]:
			var expected: Quaternion = sample.poseQ.get(side,Quaternion(Vector3.RIGHT,0.067))
			_check(loco.last_soft_q[side].angle_to(expected) < 0.001, loco.current_clip+" "+side)
	loco.weapon_ik = true
	loco.apply_pose(1,0,1,false,true,0.016)
	_check(loco._hip_x == 0 and loco.last_soft_q.L_Hand_a.angle_to(Quaternion(Vector3.RIGHT,0.067)) > 0.01, "weapon gate")
	var body := CharacterBody3D.new()
	root.add_child(body)
	for i in 8:
		loco.motion.sample(body, Vector3.BACK*i*0.45,0,true,0.016,true)
	_check(loco.motion.lead > 0.01 and body.position == Vector3.ZERO, "inertia")


func _occupied() -> void:
	for kind in ["car","plane"]:
		Seat.apply_body(sk,kind)
		print("metric ", kind, " ", _width("Foreleg"))
		_check(_width("Foreleg") > 0.14 and _width("Foreleg") < 0.16, kind)
		var l := Seat.bone_world(sk,"L_UpperArm_a")+Vector3(0,-0.12,0.27)
		var r := Seat.bone_world(sk,"R_UpperArm_a")+Vector3(0,-0.12,0.27)
		Seat.apply_hands(sk,l,r)
		var left := Seat.bone_world(sk,"L_Hand_a")
		var right := Seat.bone_world(sk,"R_Hand_a")
		# Reconstruct 0.4.121 thighs and rerun the same two-bone solver.
		Seat.apply_body(sk,kind)
		for side in ["L","R"]:
			var bone: String = side + "_UpperLeg_a"
			var idx := sk.find_bone(bone)
			var e: Vector3 = Seat.def_of(kind).fk[bone]
			e.z = signf(e.z) * (0.07 if kind == "car" else 0.10)
			sk.set_bone_pose_rotation(idx,sk.get_bone_rest(idx).basis.get_rotation_quaternion()*Quaternion.from_euler(e))
		print("metric old knees ",kind," ",_width("Foreleg"))
		Seat.apply_hands(sk,l,r)
		_check(left.distance_to(Seat.bone_world(sk,"L_Hand_a")) < 0.00001 and right.distance_to(Seat.bone_world(sk,"R_Hand_a")) < 0.00001, "unchanged grips")
		_check(left.distance_to(l)<0.006 and right.distance_to(r)<0.006, "grip reach")
	Seat.clear(sk)
	var hip := Seat.bone_world(sk,"C_Hip_a")
	Exam.apply(sk,hip+Vector3(0.3,-0.6,0.25),hip+Vector3(-0.3,-0.6,0.25))
	_check(hip.distance_to(Seat.bone_world(sk,"C_Hip_a"))<0.0001 and Exam.head_world(sk).is_finite(), "exam anchor")
