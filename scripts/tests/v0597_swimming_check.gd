extends SceneTree

var fails := 0
var p
var c
var o
var strokes := {}


func record_entry(actor, side: String, point: Vector3):
	var sk: Skeleton3D = actor.get_skeleton()
	var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(side+"_Hand_a")).origin
	hand.y = o.get_water_height_at(hand)
	var lateral := sk.to_local(point).x
	print("stroke ", "player" if actor == p else "companion", side, " x=", lateral, " error=", point.distance_to(hand))
	check(point.distance_to(hand) < .001 and o.pool[o.cursor-1].get_meta("kind") == "stroke", "contact")
	check(lateral * (1 if side == "L" else -1) > .01, "stroke side")
	strokes[actor] += side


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
	check(preload("res://scripts/tests/v0599_check.gd").unchanged(raw, clips), "untouched clips byte-identical")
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


func fp_cycle(name: String, dive := false):
	var cam: Camera3D = p.get_camera()
	var sk: Skeleton3D = p.get_skeleton()
	var size := cam.get_viewport().get_visible_rect().size
	print("FP viewport ", size, " fov ", cam.fov)
	var hits := 0
	var low := Vector2.ONE
	var high := Vector2.ZERO
	var gap := INF
	var body_gap := INF
	for i in 40:
		p.get_loco().phase = i / 40.
		await physics_frame
		check(p.first_person and p.is_underwater_diving() == dive and p.get_loco().current_clip == name, name + " FP state")
		var visible := false
		var eye := cam.global_position
		for key in ["C_Head_a", "C_Neck_a", "C_Spine_c"]:
			var joint := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(key)).origin
			body_gap = minf(body_gap, eye.distance_to(joint))
			check(not cam.is_position_in_frustum(joint), name + key)
		for side in ["L_", "R_"]:
			var elbow := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(side+"Forearm_a")).origin
			var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(side+"Hand_a")).origin
			gap = minf(gap, eye.distance_to(Geometry3D.get_closest_point_to_segment(eye, elbow, hand)))
			for point in [hand, elbow]:
				if cam.is_position_behind(point) or not cam.is_position_in_frustum(point):
					continue
				var uv := cam.unproject_position(point) / size
				if uv.x >= .05 and uv.x <= .95 and uv.y >= .08 and uv.y <= .98:
					visible = true
					low = low.min(uv)
					high = high.max(uv)
		hits += int(visible)
	print("FPswim %s dive=%s %.1f%% viewport %s..%s arm=%.5f body=%.5f" % [name, dive, hits*2.5, low, high, gap, body_gap])
	check(hits >= 16 and gap >= .15 and body_gap >= p.FP_HEAD_CLEAR - .00005, name + " visibility/clearance")


func report(label: String):
	print(label, " ", p.global_position, " ", p.get_loco().current_clip, " companion ", c.global_position, " ", c.loco.current_clip)


func controls_check(game):
	var ui = preload("res://scripts/ui/touch_controls.gd").new()
	ui.setup(p, game._hud, game)
	p.touch_sprint = false
	p.velocity = Vector3.ZERO
	p.global_position = Vector3(500, -5.8, 100)
	await ticks(12)
	var y: float = p.position.y
	ui._button("crouch", true)
	await ticks(55)
	ui._button("crouch", false)
	check(p.is_underwater_diving() and p.position.y < y - 1.3, "held touch descent at rest")
	y = p.position.y
	ui._button("jump", true)
	ui._button("jump", false)
	await ticks(18)
	check(p.position.y > y + .22, "touch ascent at rest")
	await ticks(65)
	check(p.is_swimming() and not p.is_underwater_diving(), "ascent ends at surface")
	p.touch_move = Vector2.UP
	y = p.position.y
	Input.action_press("crouch")
	await ticks(44)
	Input.action_release("crouch")
	check(p.position.y < y - .7, "moving keyboard descent")
	Input.action_press("jump")
	await ticks(80)
	Input.action_release("jump")
	check(p.is_swimming() and not p.is_underwater_diving(), "held jump ascends without leap")
	p.touch_move = Vector2.ZERO
	Input.action_press("jump")
	await ticks(3)
	Input.action_release("jump")
	check(not p.is_swimming() and p.velocity.y > 7., "keyboard leap")
	var leap := false
	for fx in o.pool:
		if fx.visible and fx.get_meta("kind") == "leap":
			leap = true
	check(leap, "leap burst")
	await ticks(20)
	check(p.position.y > o.get_water_level_at(p.position.x, p.position.z) + .5, "clear water")
	ui._button("jump", true)
	ui._button("jump", false)
	await ticks(3)
	check(p.velocity.y < 2., "no air jump")
	await ticks(65)
	check(p.is_swimming(), "water reentry")
	p.global_position = Vector3(312.9, -5.8, 100)
	p._yaw = PI/2
	await ticks(8)
	p.touch_move = Vector2.UP
	ui._button("jump", true)
	ui._button("jump", false)
	await ticks(4)
	check(p.velocity.y > 7. and p.velocity.x < -2., "touch leap with forward assist")
	await ticks(100)
	p.touch_move = Vector2.ZERO
	check(not p.is_swimming() and p.is_on_floor() and p.position.x < 310., "leap onto beach")
	ui.free()


func run():
	root.size = Vector2i(1280, 720)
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
	var followers = game.companion_system
	check(followers.SWIM_START >= 5. and followers.SWIM_STOP >= 3.4
		and followers.DIVE_STOP >= 3.2 and followers.SWIM_SPRINT >= 8.
		and followers.SWIM_SEPARATION >= 1.8, "wide swim spacing")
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
	check(o.pool[o.cursor - 1].get_meta("kind") == "swim", "stroke burst")
	check(p.get_loco().current_clip == "swimBreast" and o.cursor != cursor, "breast wake")
	p.touch_sprint = true
	strokes = {p:"", c:""}
	o.stroke_entry.connect(record_entry)
	# Allow the follower to exceed SWIM_SPRINT and complete two cycles.
	await ticks(310)
	for i in 120:
		if strokes[c].length() >= 3:
			break
		await physics_frame
	o.stroke_entry.disconnect(record_entry)
	for actor in strokes:
		var sequence: String = strokes[actor]
		print("strokes ", sequence)
		check(sequence.length() >= 3 and not sequence.contains("LL") and not sequence.contains("RR"), "alternate")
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
	var gap: float = c.position.distance_to(p.position)
	check(gap >= 3. and gap <= 3.8, "settled swim gap including braking")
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
	# On the GB-215 shelf the swimmer reaches the floor before tick 95.
	# Check downward pitch during descent, before clearance limits velocity.
	await ticks(20)
	check(p.is_underwater_diving() and p.get_loco().swim_pitch < -.2, "dive pitch")
	await ticks(75)
	report("dive")
	check(local_head.is_equal_approx(p.get_skeleton().get_bone_pose(head)), "swimming preserves local head")
	check(o.is_point_underwater(p.get_camera().global_position), "underwater FP eye")
	check(p.is_underwater_diving() and p.get_loco().current_clip == "swimBreast", "dive sprint")
	check(p.global_position.y < start.y - .5 and p.global_position.x > start.x + .6, "3D forward")
	# A resting follower starts again only beyond SWIM_START (5.2 m).
	# Sample midway through the existing dive hold after it has resumed pursuit.
	await ticks(45)
	report("companion dive")
	check(c.is_underwater_diving() and c.loco.current_clip == "swimBreast" and c.global_position.y < -5.9, "companion dive")
	await ticks(45)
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
	await controls_check(game)
	p.global_position = Vector3(500,-6,100)
	p._pitch = 0.
	p.velocity = Vector3.ZERO
	await ticks(45)
	await fp_cycle("swimTread")
	p.touch_move = Vector2.UP
	await ticks(45)
	await fp_cycle("swimBreast")
	p.touch_sprint = true
	await ticks(45)
	await fp_cycle("swimFreestyle")
	p.touch_sprint = false
	p._pitch = -.65
	await ticks(65)
	await fp_cycle("swimBreast", true)
	p.touch_move = Vector2.ZERO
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
