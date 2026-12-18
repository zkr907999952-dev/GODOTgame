extends SceneTree
## 0.4.111 / t254u：表情预设、张嘴边界、手部姿态，以及眨眼/注视回归。
var main: Node
var player: Node
var fails := 0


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

	# Source / UI presence
	var hud_src := FileAccess.get_file_as_string("res://scripts/hud.gd")
	_ok(hud_src.find("表情测试") >= 0 and hud_src.find("_build_expression_test_box") >= 0, "HUD expression test section")
	_ok(FileAccess.file_exists("res://scripts/face_expression.gd"), "face_expression.gd exists")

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
	fe.call("set_expression", "smile", 1.0)
	for i in 20:
		fe.call("update", 0.05)
	var chin := sk.find_bone("L_Ucor")
	_ok(chin >= 0, "L_Ucor exists")
	if chin >= 0:
		var rest: Vector3 = sk.get_bone_rest(chin).origin
		var pose: Vector3 = sk.get_bone_pose_position(chin)
		var dist := rest.distance_to(pose)
		print("v0554: smile L_Ucor delta=", dist)
		_ok(dist > 0.0002 and dist < 0.02, "smile bone delta in range")

	# Mouth open bounds
	fe.call("clear_expression")
	fe.call("set_mouth_open", 1.0)
	for i in 30:
		fe.call("update", 0.05)
	var m := float(fe.call("mouth_open_amount"))
	_ok(m >= 0.95 and m <= 1.0001, "mouth reaches ~1")
	var cchin := sk.find_bone("C_Chin")
	if cchin >= 0:
		var r0: Vector3 = sk.get_bone_rest(cchin).origin
		var p0: Vector3 = sk.get_bone_pose_position(cchin)
		var md := r0.distance_to(p0)
		print("v0554: mouth C_Chin delta=", md)
		_ok(md > 0.002 and md < 0.05, "mouth chin displacement bounded")
		_ok(not (is_nan(p0.x) or is_inf(p0.x)), "mouth pose finite")
	fe.call("set_mouth_open", 0.0)
	for i in 30:
		fe.call("update", 0.05)
	_ok(float(fe.call("mouth_open_amount")) <= 0.05, "mouth closes")

	# Hand pose changes finger rotation
	fe.call("set_hand_pose", "fist", 1.0)
	for i in 20:
		fe.call("update", 0.05)
	var mid := sk.find_bone("L_Middle_b")
	_ok(mid >= 0, "L_Middle_b exists")
	if mid >= 0:
		var rq := sk.get_bone_rest(mid).basis.get_rotation_quaternion()
		var pq := sk.get_bone_pose_rotation(mid)
		var ang := rq.angle_to(pq)
		print("v0554: fist L_Middle_b ang=", ang)
		_ok(ang > 0.15 and ang < 2.5, "fist curls finger")
	fe.call("clear_hand_pose")
	for i in 20:
		fe.call("update", 0.05)

	# Blink / gaze still work
	_ok(sec.has_method("blink_now"), "blink_now exists")
	sec.call("blink_now")
	_ok(float(sec.get("blink_t")) >= 0.0, "blink started")
	_ok(sec.has_method("set_gaze_target"), "gaze API exists")
	var gaze_pt := Vector3(0.4, 1.5, 0.8)
	if player.has_method("get_camera"):
		var c = player.call("get_camera")
		if c is Camera3D:
			gaze_pt = (c as Camera3D).global_position + Vector3(0.3, 0.05, 0.2)
	elif player.has_node("Pivot/Camera"):
		gaze_pt = (player.get_node("Pivot/Camera") as Camera3D).global_position + Vector3(0.3, 0.05, 0.2)
	sec.call("set_gaze_target", gaze_pt)
	for i in 10:
		sec.call("update", 0.05)
	_ok(float(sec.get("gaze_blend")) > 0.01 or float(sec.get("gaze_eye_blend")) > 0.01 or bool(sec.get("gaze_want")), "gaze engaged")
	sec.call("clear_gaze")

	# Endoscope external mouth path still present
	var em_src := FileAccess.get_file_as_string("res://scripts/interact/endoscope_mode.gd")
	_ok(em_src.find("set_external_mouth") >= 0, "endoscope defers mouth to FaceExpression")

	print("v0554_check: fails=", fails)
	quit(1 if fails else 0)
