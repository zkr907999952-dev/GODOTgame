extends "res://tools/verify_tifa_rig.gd"

const DT := 1.0 / 60
var loco: SoftLoco
var sec: SoftSecondary
var face: FaceExpression
var sk: Skeleton3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await process_frame
	var player = main.get_node("Player")
	loco = player.get_loco()
	sec = player.get_secondary()
	face = player.get_face_expression()
	sk = loco.skeleton
	face.clear_expression()
	loco.idle_locked = false
	loco.weapon_ik = false
	_check_breath(player)
	_check_idle()
	var vs = main.vehicle_system
	for bed in vs.vehicles:
		if vs.kind_of(bed) != "exam_bed":
			continue
		player.global_position = bed.global_position + Vector3(1.2,0.1,0)
		vs._update_nearest()
		_check(vs.try_enter(), "enter bed")
		break
	_check(player.occupancy == "exam_bed" and sec.bed_snaps == 1, "initial snap")
	if player.occupancy == "exam_bed":
		for i in 12:
			await physics_frame
		_check(sec.bed_snaps == 1 and sec.hair_root_init, "continuous bed Verlet")
		_check(sec.shoulder_lift == 0 and face.hand_wave == Vector2.ZERO and loco.balance == 0, "bed locks")
		for i in 60:
			vs._apply_exam_pose(DT)
		# Push the free section together. Moving only the last particle along the
		# strand would be cancelled by the segment-length constraint.
		var points := sec.hair_p.duplicate()
		var prev := sec.hair_prev.duplicate()
		var positive := _impulse(points, prev, 0.01)
		var negative := _impulse(points, prev, -0.01)
		print("tip after opposite impulses ",positive," / ",negative)
		_check(positive.x > negative.x + 0.001, "tip inertia")
		player.set_play_mode(player.GameMode.CONTROL)
		vs._apply_exam_pose(DT)
		var snaps := sec.bed_snaps
		for i in 12:
			player._yaw += 0.012
			vs._apply_exam_pose(DT)
		_check(sec.bed_snaps == snaps and sec.hair_root_init, "small FP turns keep history")
		for k in range(2, sec.hair_p.size()):
			_check(sec._bed_plane.distance_to(_pos(sec.hair_names[k])) >= -0.00001, "bone support")
			_check(sec._bed_plane.distance_to(sec.hair_p[k]) >= -0.00001, "support")
		vs.occupied.global_position.x += 0.5
		vs._apply_exam_pose(DT)
		_check(sec.bed_snaps == snaps + 1, "teleport")
		sec._bed_root.basis = sec._bed_root.basis.rotated(Vector3.UP,1.1)
		vs._apply_exam_pose(DT)
		_check(sec.bed_snaps == snaps + 2, "large rotation")
		var bed_node: Node = vs.occupied
		vs._finish_exit(player.global_position + Vector3(1.2,0,0), true)
		player.set_play_mode(player.GameMode.DISPLAY)
		main.spawn_clone(player.global_position + Vector3(1.1,0,0.35))
		for i in 6:
			await physics_frame
		var clones: Array = main.get_clones()
		_check(not clones.is_empty(), "clone created")
		if not clones.is_empty():
			_check(clones[0].place_on_exam_bed(bed_node), "clone on bed")
			for i in 6:
				await physics_frame
			var other: SoftSecondary = clones[0].get_secondary()
			_check(other.bed_snaps == 1 and other.hair_root_init, "clone retains independent history")
	print("v0560_check: fails=",fails)
	quit(int(fails>0))


func _impulse(points: Array, prev: Array, dx: float) -> Vector3:
	sec.hair_p = points.duplicate()
	sec.hair_prev = prev.duplicate()
	sec.yaw_f = 0
	sec.pitch_f = 0
	for k in range(2, points.size()):
		sec.hair_prev[k] = points[k] - Vector3(dx,0,0)
	sec._step_hair(DT)
	return sec.hair_p[-1]


func _check_breath(player: Node) -> void:
	var head := _surface(player.find_child("*Head_0",true,false))
	var mouth := _surface(player.find_child("*Mouth_0",true,false),head.rest)
	for i in 360:
		sec.update(DT,true)
		face.update(DT,true)
		if i == 90:
			_check(sec.exertion > 0.3 and sec.exertion < 0.45, "gradual exertion")
		if i > 120 and i % 30 == 0:
			_collision(head,mouth,_pose(head,face._applied),_pose(mouth,face._applied),"pant "+str(i))
	_check(sec.exertion > 0.99 and face.get_blend_shape("jawOpen") > 0.04, "pant")
	face.set_blend_shape("jawOpen",0)
	_check(face.get_blend_shape("jawOpen") == 0, "manual override")
	face.clear_expression()
	face.fatigue = 1
	face.set_viseme("mbp")
	_check(face.get_blend_shape("jawOpen") == 0, "closed lips override")
	face.clear_expression()
	for i in 600:
		sec.update(DT)
		face.update(DT)
		if i == 180:
			_check(sec.exertion > 0.6 and sec.exertion < 0.7, "3s recovery")
	_check(sec.exertion == 0, "full recovery")
	var rates := {}
	var deep := 0
	for i in 9:
		sec.breath_t = TAU - 0.001
		sec._update_breath(DT)
		rates[sec.cycle_rate] = true
		_check(absf(sec.cycle_rate-1) <= 0.081 and absf(sec.cycle_depth-1) <= 0.181, "cycle bounds")
		if sec.cycle_depth > 1.1:
			deep += 1
	_check(rates.size() == 9 and deep == 1, "variable cycles")


func _idle(d := 0.0) -> void:
	loco.apply_pose(0,0,0,false,false,d,0)


func _pos(bone: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(bone)).origin


func _check_idle() -> void:
	loco._balance_rng.seed = 119
	loco.idle_locked = true
	sec.breath_in = 1
	_idle()
	var left := _pos("L_UpperArm_a")
	var right := _pos("R_UpperArm_a")
	var feet := [_pos("L_Foot_a"),_pos("R_Foot_a")]
	var hip := _pos("C_Hip_a")
	var wrist := sk.get_bone_pose_rotation(loco.bone_idx.L_Hand_a)
	var finger := sk.get_bone_pose_rotation(sk.find_bone("L_Pinky_a"))
	loco.idle_locked = false
	face._time = 1
	_idle()
	_check(_pos("L_UpperArm_a").y > left.y and _pos("R_UpperArm_a").y > right.y, "both shoulders rise")
	_check(rad_to_deg(sec.shoulder_lift) >= 0.2 and rad_to_deg(sec.shoulder_lift) <= 0.6, "shoulder range")
	_check(absf(face.hand_wave.x-face.hand_wave.y)>0.1 and not wrist.is_equal_approx(sk.get_bone_pose_rotation(loco.bone_idx.L_Hand_a)), "async wrists")
	_check(not finger.is_equal_approx(sk.get_bone_pose_rotation(sk.find_bone("L_Pinky_a"))), "finger motion")
	sec.breath_in = 0.4
	_idle()
	_check(sec.shoulder_lift == 0, "early inhale")
	sec.breath_in = 1
	for lock in ["weapon_ik","idle_locked","navel_t","gesture_preview"]:
		if lock == "gesture_preview":
			face.gesture_preview = true
		else:
			loco.set(lock, 0.5 if lock == "navel_t" else true)
		_idle()
		_check(face.hand_wave == Vector2.ZERO,lock+" still hands")
		if lock != "gesture_preview":
			_check(sec.shoulder_lift == 0 and loco.balance == 0,lock+" locked")
			loco.set(lock, -1.0 if lock == "navel_t" else false)
		face.gesture_preview = false
	face.set_hand_pose("fist")
	_idle()
	_check(face.hand_wave == Vector2.ZERO, "non-relaxed gesture")
	face.clear_hand_pose()
	var extremes := Vector2.ZERO
	var smooth := true
	for i in 3600:
		var before := loco.balance
		loco._update_balance(DT,true)
		smooth = smooth and absf(loco.balance-before) <= 0.026
		extremes.x = minf(extremes.x,loco.balance)
		extremes.y = maxf(extremes.y,loco.balance)
	_check(smooth and extremes == Vector2(-1,1), "smooth left and right")
	loco.balance = 1
	var head_x := _pos("C_Head_a").x
	loco._apply_balance()
	_check(absf(_pos("C_Head_a").x-head_x)<0.006, "upper body counterbalance")
	_check(absf(_pos("C_Hip_a").x-hip.x-0.009)<0.0001, "hip shift")
	_check(_pos("L_Foot_a").distance_to(feet[0])<0.0001 and _pos("R_Foot_a").distance_to(feet[1])<0.0001, "feet fixed")
	loco.apply_pose(1,0,1,false,false,DT)
	_check(loco.balance == 0 and face.hand_wave == Vector2.ZERO, "moving")
