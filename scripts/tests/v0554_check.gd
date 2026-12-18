extends SceneTree
## 0.4.112 / t254u：表情预设、张嘴边界、手部姿态，以及眨眼/注视回归。
var main: Node
var player: Node
var fails := 0
var rig: Skeleton3D
var face: RefCounted


func _initialize() -> void:
	call_deferred("_run")


func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("v0554: OK   ", msg)
	else:
		fails += 1
		push_error("v0554: FAIL " + msg)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	player = main.get_node("Player")
	_ok(player != null, "player booted")
	var fe: RefCounted = player.call("get_face_expression") if player.has_method("get_face_expression") else null
	_ok(fe != null, "FaceExpression attached")
	var sec: RefCounted = player.call("get_secondary") if player.has_method("get_secondary") else null
	_ok(sec != null, "SoftSecondary attached")
	if fe == null or sec == null:
		print("v0554_check: fails=", fails)
		quit(1 if fails else 0)
		return

	var presets: PackedStringArray = fe.call("list_presets")
	for need in ["neutral", "idle_micro", "smile", "frown", "pain", "pant", "surprise", "blink"]:
		_ok(need in presets, "preset " + need)
	_ok(str(fe.call("preset_label", "smile")) == "微笑", "chinese label smile")

	# Exercise actual HUD signal wiring, including side selection and reset.
	var hud := main.get_node("HUD")
	var selector: OptionButton = hud.get("_expr_side")
	selector.select(2)
	selector.item_selected.emit(2)
	hud.get("_expr_spread").value = 0.72
	hud.get("_expr_curve").value = -0.65
	_ok(is_equal_approx(fe.hand_values("R").y, 0.72) and fe.hand_values("L").y == 0, "HUD right spread isolated")
	_ok(is_equal_approx(fe._curve, -0.65), "HUD curve")
	for control in selector.get_parent().get_children():
		if control is Button and control.text == "重置表情和双手":
			control.pressed.emit()
	_ok(selector.selected == 0 and fe._curve == 0 and fe.pose_for_side("both") == "relax", "HUD reset")

	# GLB untouched
	var f := FileAccess.open("res://assets/characters/tifa/Tifa_Web_Skinned.glb", FileAccess.READ)
	_ok(f != null, "glb readable")
	if f:
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		while f.get_position() < f.get_length():
			ctx.update(f.get_buffer(mini(1024 * 1024, f.get_length() - f.get_position())))
		f.close()
		var dig := ctx.finish()
		var hex := ""
		for b in dig:
			hex += "%02x" % b
		_ok(hex == "65e0a8ec0ccb0d86de735c183f36bde2840b63595def0327130502b20138c839", "glb sha256 unchanged")

	# Expression apply moves face bones within bounds
	var sk: Skeleton3D = fe.get("skeleton")
	_ok(sk != null, "expression skeleton")
	rig = sk
	face = fe
	fe.micro_enabled = false
	fe.set_expression("smile")
	_settle()
	var l := _delta("L_Ucor")
	var r := _delta("R_Ucor")
	_ok(l.x > 0.001 and r.x < -0.001 and minf(l.y,r.y) > 0.002 and absf(l.x+r.x)+absf(l.y-r.y)<0.0002, "symmetric smile up/out")
	fe.set_expression("frown")
	fe.update(0.016)
	_ok(_delta("L_Ucor").y > 0.002, "crossfade retains previous smile")
	_settle()
	for side in ["L","R"]:
		var brow := _delta(side+"_Brow_A")
		_ok(brow.y < -0.002 and brow.x * (1 if side=="L" else -1) < -0.001, side+" inner brow down/in")
	fe.clear_expression()
	fe.set_lip_curve(-2)
	_settle()
	var corner := _delta("L_Ucor")
	_ok(corner.is_finite() and corner.y < -0.002 and corner.length()<0.005, "bounded lip curve")
	fe.clear_expression()
	fe.set_mouth_open(2)
	_settle()
	var chin := _delta("C_Chin")
	_ok(chin.y < -0.01 and chin.z < -0.001 and chin.length()<0.018 and chin.is_finite(), "chin down/back")
	_ok(_delta("C_Ulip").y - _delta("C_Dlip").y > 0.014, "lip separation")
	fe.set_mouth_open(0.25)
	_settle()
	fe.set_external_mouth(1)
	_ok(_delta("C_Chin").y < -0.012, "external opening immediate")
	player.get_endoscope()._update_mouth(0)
	_settle()
	_ok(absf(fe.mouth_open_amount()-0.25)<0.002, "inactive scope releases to slider")
	fe.clear_expression()
	fe.set_expression("surprise")
	_settle()
	_ok(_delta("L_Brow_A").y > 0.003 and _delta("C_Chin").y < -0.008 and _delta("L_Ucor").x < -0.001, "surprise brow lift and rounding")
	fe.set_expression("pain")
	_settle()
	_ok(_delta("L_Brow_A").y > 0.001, "pain inner lift")
	fe.set_expression("blink")
	_ok(sec.blink_t == 0, "blink trigger")
	for i in 5:
		sec.update(0.016)
	var lid := sk.find_bone("L_Ulid_C")
	var closed := sk.get_bone_pose_position(lid)
	fe.update(0.016)
	_ok(sec.blink_amt > 0.95 and closed.distance_to(sk.get_bone_pose_position(lid))<0.0003, "blink overrides squeeze")
	sec.set_gaze_target(player.get_camera().global_position)
	sec.update(0.05)
	var eye := sk.find_bone("L_Eye")
	var gaze := sk.get_bone_pose_rotation(eye)
	fe.update(0.05)
	_ok(sec.gaze_want and gaze.is_equal_approx(sk.get_bone_pose_rotation(eye)), "gaze preserved")
	sec.clear_gaze()
	fe.set_expression("pant")
	sec.breath_in = 0
	_settle()
	var low: float = fe.mouth_open_amount()
	sec.breath_in = 1
	_settle()
	_ok(fe.mouth_open_amount()>low+0.2, "breath cadence")
	fe.micro_enabled = true
	fe.set_expression("idle_micro")
	fe._rng.seed = 74
	fe._next = 0
	_settle()
	var initial := _delta("L_Brow_B")
	var peak := 0.0
	for i in 100:
		fe.update(0.05)
		peak = maxf(peak,initial.distance_to(_delta("L_Brow_B")))
	_ok(peak>0.00005 and peak<0.002 and fe.mouth_open_amount()<0.01, "idle variation and mouth release")
	for side in ["L_", "R_"]:
		_check_hand(side)
	fe.set_hand_pose("open")
	_settle()
	var right := _tip("R_Index")
	var left := _tip("L_Index")
	fe.set_hand_controls(0.7,0.2,"L")
	_settle()
	var travel := left.distance_to(_tip("L_Index"))
	_ok(travel>0.03 and travel<0.16 and right.is_equal_approx(_tip("R_Index")), "left fine control isolated")
	fe.right_locked = true
	fe.set_hand_pose("fist")
	_settle()
	_ok(right.is_equal_approx(_tip("R_Index")) and left.distance_to(_tip("L_Index"))>travel, "right lock permits left")
	fe.hand_locked = true
	left = _tip("L_Index")
	fe.clear_hand_pose()
	_settle()
	_ok(left.is_equal_approx(_tip("L_Index")), "full lock")
	print("v0554_check: fails=", fails)
	quit(1 if fails else 0)


func _settle() -> void:
	for i in 25:
		face.update(0.05)


# Remove live locomotion/gaze from the measurement, keeping skeleton rest axes.
func _pose(name: String, anchor: String) -> Transform3D:
	var a := rig.find_bone(anchor)
	return rig.get_bone_global_rest(a) * rig.get_bone_global_pose(a).affine_inverse() * rig.get_bone_global_pose(rig.find_bone(name))


func _delta(name: String) -> Vector3:
	return _pose(name,"C_Head_a").origin - rig.get_bone_global_rest(rig.find_bone(name)).origin


# No end marker. Estimate the pad 17 mm along the last phalanx.
func _tip(name: String) -> Vector3:
	return _pose(name+"_c",name.left(2)+"Hand_a") * (Vector3.UP * 0.017)


func _check_hand(side: String) -> void:
	face.set_hand_controls(0,0)
	_settle()
	var wrist := _pose(side+"Hand_a",side+"Hand_a").origin
	var center := wrist.lerp(_pose(side+"Middle_a",side+"Hand_a").origin,0.7)
	var palm := Vector3(-0.67 if side=="L_" else 0.67,-0.74,0).normalized()
	var digits := ["Index","Middle","Ring","Pinky","Thumb"]
	var start := {}
	for digit in digits:
		start[digit] = _tip(side+digit)
	face.set_hand_pose("fist")
	_settle()
	for digit in digits:
		var tip := _tip(side+digit)
		var before: Vector3 = start[digit]
		if digit == "Thumb":
			_ok(before.z - tip.z > 0.04, side+" thumb opposes across palm")
		_ok(tip.is_finite() and tip.distance_to(center)<before.distance_to(center) and (tip-before).dot(palm)>0.009,side+digit+" curls into palm")
	face.set_hand_pose("open")
	_settle()
	for i in 3:
		var a: String = digits[i]
		var b: String = digits[i+1]
		_ok(_tip(side+a).z-_tip(side+b).z > start[a].z-start[b].z+0.002,side+a+" spreads")
