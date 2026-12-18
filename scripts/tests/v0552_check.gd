extends SceneTree
## t250u 同帧渲染姿态及观察相机惯性
const Rig = preload("res://scripts/organs/organ_rig.gd")
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + msg)


func _orbit(player, org) -> void:
	player.set_play_mode(0)
	org.belly_snap()
	var br = player.get_secondary().breasts
	var jig = org.belly_jiggle_state()
	var prev := Vector3.ZERO
	var low := 0.0
	var high := 0.0
	var speed := 0.0
	var shared := true
	var bounded := true
	for i in 210:
		if i >= 20 and i < 90:
			player._tp_orbit_pixels(Vector2(7, 2) * (1 if i < 55 else -1))
		await process_frame
		await create_timer(0.0).timeout
		var d: Vector3 = org.belly_jig
		shared = shared and jig._yaw_vel == br._yaw_vel and jig._pitch_vel == br._pitch_vel
		bounded = bounded and d.is_finite() and (d / jig.LIM).length() <= 1.001
		speed = maxf(speed, prev.distance_to(d) * 60.0)
		prev = d
		if i >= 20 and i < 110:
			low = minf(low, d.x)
			high = maxf(high, d.x)
	print("probe552 orbit ", low, " ", high, " speed ", speed, " stop ", prev)
	_ok(shared and low < -0.008 and high > 0.008, "orbit drives both springs in both directions")
	_ok(bounded and speed <= 0.121 and prev.length() < 0.002, "bounded smooth return")


# 膨腹同时横向展开并下垂。先反求体表原坐标，再比较相同 x、y 处的深度。
func _front_z(org, ab: Vector3) -> float:
	var y := ab.y
	var front := Vector3.ZERO
	for pass_i in 3:
		var profile: Vector3 = org.torso_profile_at_ab(y)
		var lo := -profile.x
		var hi := profile.x
		for j in 12:
			var x := (lo + hi) * 0.5
			front = Vector3(x, y, profile.y)
			front += org.belly_skin_offset_ab(front, profile.x)
			if front.x < ab.x:
				lo = x
			else:
				hi = x
		y += ab.y - front.y
	return front.z


func _scope(player, org) -> void:
	var em = player.get_endoscope()
	if not em.enter("anus"):
		_ok(false, "scope entry")
		return
	var path = em.path
	em.set_depth_now(path.entry_s + 0.65)
	em.exit()
	player.set_play_mode(1)
	var skel: Skeleton3D = player.get_skeleton()
	var start := skel.global_position
	var moved := 0.0
	var worst := 0.0
	var clearance := INF
	var count := 0
	var skin_gap := INF
	Input.action_press("move_forward")
	Input.action_press("sprint")
	for i in 75:
		if i in [22, 46]:
			player._yaw += 1.3
		await process_frame
		# 模拟输入在 Player、动画、腹部更新前提前读取世界坐标。
		path.posed()
		path.route.posed_points()
		await create_timer(0.0).timeout
		moved = maxf(moved, start.distance_to(skel.global_position))
		_ok(path.route.interp_xf(skel).is_equal_approx(skel.global_transform), "live body transform")
		var fresh: PackedVector3Array = path.route.skin_indices(path.idx)
		var cached: PackedVector3Array = path.route.posed_points()
		for j in fresh.size():
			worst = maxf(worst, fresh[j].distance_to(cached[path.idx[j]]))
			worst = maxf(worst, fresh[j].distance_to(path.posed()[j + 2]))
		worst = maxf(worst, path.posed()[1].distance_to(org.anus_world()))
		var tip: Vector3 = path.position_at(em.depth)
		var cam: Camera3D = em.probe_camera()
		worst = maxf(worst, tip.distance_to(em._tip.global_position))
		worst = maxf(worst, cam.global_position.distance_to(path.position_at(em.camera_s()) - em._tip.global_basis.z * 0.0006))
		clearance = minf(clearance, path.lumen_radius_at(em.depth) - em.TIP_R)
		clearance = minf(clearance, path.lumen_radius_at(em.camera_s()) - 0.0006 - cam.near)
		var to_ab: Transform3D = org._frame.affine_inverse()
		var pts: PackedVector4Array = em._tube_mat.get_shader_parameter("pts")
		var near_len := minf(em.depth, em.BEND_LEN + 0.02)
		for k in em.NPTS_PATH:
			var s: float = em.depth - near_len * k / em.NPTS_BEND
			if k >= em.NPTS_BEND:
				s = (em.depth - near_len) * (em.NPTS_PATH - 1 - k) / (em.NPTS_PATH - 1 - em.NPTS_BEND)
			if s <= path.entry_s + 0.002:
				continue
			var v := pts[k]
			var p := Vector3(v.x, v.y, v.z)
			var err := p.distance_to(path.position_at(s))
			worst = maxf(worst, err)
			clearance = minf(clearance, path.lumen_radius_at(s) - err - em.TUBE_R)
			# 腹段额外对照同帧 CPU 腹壁前缘；入口下方属于盆腔。
			var ab := to_ab * p
			if ab.y > -0.17:
				skin_gap = minf(skin_gap, _front_z(org, ab) - ab.z - em.TUBE_R)
			count += 1
	Input.action_release("move_forward")
	Input.action_release("sprint")
	print("probe552 scope ", worst, " clearance ", clearance, " count ", count, " moved ", moved, " skin ", skin_gap)
	_ok(em.held and moved > 0.5 and count > 14000, "running with inserted scope")
	_ok(worst < 0.0001 and clearance > 0.0 and is_finite(skin_gap) and skin_gap > 0.0, "same-frame lumen clearance")
	em.force_off()


func _run() -> void:
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	var player = main.get_node("Player")
	Rig.belly_test_ratio = 1.0
	await _orbit(player, player.get_organs())
	await _scope(player, player.get_organs())
	Rig.belly_test_ratio = 0.0
	print("v0552_check: fails=", fails)
	quit(int(fails > 0))
