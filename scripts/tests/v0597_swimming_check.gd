extends SceneTree

var fails := 0
var p
var c
var o


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func ticks(n: int):
	for i in n:
		await physics_frame


func quat(a: Array) -> Quaternion:
	return Quaternion(a[0], a[1], a[2], a[3])


func clips_check():
	var raw := FileAccess.get_file_as_string(SoftLoco.CLIPS_PATH)
	var clips: Dictionary = JSON.parse_string(raw).clips
	var old := raw.get_slice(',"swimTread":', 0) + "}}\n"
	check(old.sha256_text() == "eee7dc4a5a9490f896a486ea84608b143c6d7d812a7c3665712740db7a15e1ec", "all legacy clips byte-identical")
	for name in clips:
		check(not clips[name].bones.has("C_Head_a"), name + " no head")
	for name in ["swimTread", "swimBreast", "swimFreestyle"]:
		check(clips.has(name), name)
		if not clips.has(name):
			continue
		var clip: Dictionary = clips[name]
		check(clip.fmt == "quat" and clip.n == 40 and clip.hipY.size() == 40 and clip.bones.size() == 19, name + " schema")
		var error := 0.
		var wrap := 0.
		for key in clips.walk.bones:
			var track: Array = clip.bones[key]
			check(track.size() == 40, key)
			for q in track:
				error = maxf(error, absf(quat(q).length() - 1.))
			wrap = maxf(wrap, quat(track[0]).angle_to(quat(track[-1])))
		check(error < 1e-5 and wrap < .24, name + " loop")
		var arm := 0.
		var leg := 0.
		var rise := 0.
		for i in 40:
			var b: Dictionary = clip.bones
			var l := quat(b.L_UpperArm_a[i])
			var r := quat(b.R_UpperArm_a[i])
			arm += l.angle_to(Quaternion(r.x, -r.y, -r.z, r.w))
			leg += quat(b.L_UpperLeg_a[i]).angle_to(quat(b.L_UpperLeg_a[(i+7)%40]))
			rise += (quat(b.C_Hip_a[i]) * Vector3.UP).y
		print(name, " error=", error, " wrap=", wrap, " arm=", arm, " leg=", leg, " rise=", rise)
		if name == "swimTread":
			check(leg > 13., "tread kick")
		elif name == "swimBreast":
			check(leg > 4. and leg < 7., "frog kick")
		else:
			check(leg > 8. and leg < 11., "flutter kick")
		if name == "swimTread":
			check(rise > 25 and arm > 1., "upright sculling")
		else:
			check(rise < 23 and (arm < 1. if name == "swimBreast" else arm > 40.), name + " horizontal arm symmetry")


func report(label: String):
	print(label, " ", p.global_position, " ", p.get_loco().current_clip, " companion ", c.global_position, " ", c.loco.current_clip)


func run():
	clips_check()
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await ticks(25)
	await game.switch_map("city")
	await ticks(6)
	p = game._player
	o = get_first_node_in_group("ocean_water")
	p.set_play_mode(1)
	game._hud.close_panels()
	p._yaw = -PI/2
	p._pitch = 0.
	p.global_position = Vector3(307, o.get_seabed_height_at(307, 100) + .06, 100)
	p.velocity = Vector3.ZERO
	game.spawn_clone(p.global_position + Vector3(-2, .55, 0))
	c = game.get_clones()[0]
	game.companion_system.set_companion(c, true)
	var ws = p.get_weapons()
	ws.select("pistol")
	await ticks(12)
	report("start")
	check(not p.is_swimming(), "wade")
	p.touch_move = Vector2.UP
	for i in 360:
		await physics_frame
		if p.is_swimming():
			break
	report("entry")
	check(p.is_swimming() and not ws.is_armed() and not p.can_melee(), "auto swim stow")
	ws.select("pistol")
	ws.set_trigger(true)
	check(not ws.is_armed() and not ws.trigger, "swim blocks draw and trigger")
	ws.set_trigger(false)
	p.touch_move = Vector2.ZERO
	await ticks(25)
	check(p.get_loco().current_clip == "swimTread", "tread")
	var cursor: int = o.cursor
	p.touch_move = Vector2.UP
	await ticks(55)
	check(p.get_loco().current_clip == "swimBreast" and o.cursor != cursor, "breast wake")
	p.touch_sprint = true
	await ticks(160)
	report("fast")
	check(p.get_loco().current_clip == "swimFreestyle" and absf(o.get_submersion_depth(p.global_position)-1.18)<.23, "fast float")
	check(c.is_swimming() and c.loco.current_clip == "swimFreestyle", "fast follow")
	p.touch_move = Vector2.ZERO
	var followed := false
	for i in 180:
		await physics_frame
		followed = followed or c.loco.current_clip == "swimBreast"
	check(followed, "normal companion follow")
	report("rest")
	check(c.loco.current_clip == "swimTread", "idle companion")
	var head: int = p.get_skeleton().find_bone("C_Head_a")
	var local_head: Transform3D = p.get_skeleton().get_bone_pose(head)
	check(p.get_camera().global_position.y > o.get_water_level_at(p.position.x,p.position.z), "surface FP eye")
	p.set_play_mode(0)
	await ticks(12)
	check(p.get_camera().global_position.is_finite() and p.is_swimming(), "TP orbit")
	p.set_play_mode(1)
	p.touch_crouch_tap()
	await ticks(36)
	check(p.is_underwater_diving(), "touch dive")
	p._pitch = -.85
	p.touch_move = Vector2.UP
	var start: Vector3 = p.global_position
	await ticks(70)
	report("dive")
	check(local_head.is_equal_approx(p.get_skeleton().get_bone_pose(head)), "swimming preserves local head")
	check(o.is_point_underwater(p.get_camera().global_position), "underwater FP eye")
	check(p.is_underwater_diving() and p.get_loco().current_clip == "swimBreast" and p.get_loco().swim_pitch < -.2, "dive sprint")
	check(p.global_position.y < start.y - .5 and p.global_position.x > start.x + .6, "3D forward")
	check(c.is_underwater_diving() and c.loco.current_clip == "swimBreast" and c.global_position.y < -5.9, "companion dive")
	await ticks(90)
	check(p.global_position.y >= o.get_seabed_height_at(p.position.x,p.position.z), "clearance")
	p._pitch = .95
	await ticks(240)
	report("surface")
	check(not p.is_underwater_diving() and p.is_swimming(), "look up")
	p._pitch = -.8
	await ticks(25)
	check(p.is_underwater_diving(), "look down")
	p._yaw = PI/2
	p._pitch = 0.
	Input.action_press("jump")
	await ticks(65)
	Input.action_release("jump")
	check(not p.is_underwater_diving(), "ascend")
	for i in 800:
		await physics_frame
		if p.position.x < 305.:
			break
	p.touch_move = Vector2.ZERO
	await ticks(125)
	report("shore")
	check(p.position.x < 305. and not p.is_swimming() and ws.is_armed(), "land weapon restore")
	check(not c.is_swimming(), "companion land")
	p.touch_move = Vector2.ZERO
	p.global_position = Vector3(500,-6,100)
	await ticks(4)
	Input.action_press("crouch")
	await ticks(5)
	Input.action_release("crouch")
	check(p.is_underwater_diving(), "dive before switch")
	await game.switch_map("room")
	check(not p.is_swimming() and not c.is_swimming() and p.get_loco().swim_pitch == 0., "room reset")
	await game.switch_map("city")
	check(not p.is_swimming() and not c.is_swimming(), "city reset")
	game.clear_clones()
	await ticks(4)
	print("v0597_swimming_check: fails=", fails)
	quit(int(fails > 0))
