extends SceneTree
## 0.4.108 移动膨腹与第一人称急停
const Rig = preload("res://scripts/organs/organ_rig.gd")
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + msg)


func _motion(org: Node, dt: float) -> void:
	org.belly_snap()
	var pos := Vector3.ZERO
	var prev := Vector3.ZERO
	var peak := 0.0
	var speed := 0.0
	var flips := 0
	var last := Vector3.ZERO
	var t := 0.0
	while t < 3.0:
		var basis := Basis(Vector3.UP, clampf((t - 0.7) * 24.0, 0.0, PI))
		if t >= 0.2 and t < 1.25:
			pos += basis.z * 5.0 * dt
		org._frame = Transform3D(basis, pos)
		org._step_belly_jiggle(dt)
		var d: Vector3 = org.belly_jig
		var skin: Vector3 = basis.inverse() * org.belly_skin_offset_world(pos, 0.15)
		var rest: Vector3 = org.belly_skin_offset_ab(Vector3.ZERO, 0.15, 0.0, false)
		_ok(d.is_finite() and skin.is_finite() and rest.z > 0.06 and (skin - rest).distance_to(d) < 0.0001, "skin follows jiggle")
		peak = maxf(peak, d.length())
		speed = maxf(speed, (skin - rest - prev).length() / dt)
		if d.dot(prev) < -1e-6 and prev.dot(last) < -1e-6:
			flips += 1
		last = prev
		prev = d
		t += dt
	print("v0551 probe551 dt=", dt, " speed=", speed, " peak=", peak, " flips=", flips)
	_ok(peak > 0.002 and peak <= 0.0161 and speed <= 0.121 and flips == 0 and prev.length() < 0.0001, "motion dt=%f" % dt)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 24:
		await process_frame
	var player := main.get_node("Player")
	var org: Node = player.get_organs()
	Rig.belly_test_ratio = 1.0
	for dt in [1.0 / 120, 1.0 / 30, 0.035, 0.04, 0.045, 0.05, 1.0 / 15]:
		_motion(org, dt)
	org._update_frame()
	player.set_play_mode(1)
	var skel: Skeleton3D = player.get_skeleton()
	var cam: Camera3D = player.get_camera()
	var worst := INF
	var ran := false
	var mat: ShaderMaterial = org._skin_mats[0]
	Input.action_press("move_forward")
	Input.action_press("sprint")
	for i in 105:
		if i == 50:
			Input.action_release("move_forward")
			Input.action_release("sprint")
		player._pitch = -1.5 if i >= 45 else -0.6
		if i in [40, 56]:
			player._yaw += 0.85
		await process_frame
		await create_timer(0.0).timeout
		_ok(mat.get_shader_parameter("belly_jig") == org.belly_jig and
			mat.get_shader_parameter("ab_navel") == org._frame.origin and
			mat.get_shader_parameter("belly_b").w > 0.99, "same-frame skin uniforms")
		ran = ran or player._loco_back > 0.14
		var neck := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("C_Neck_a")).origin
		var head := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("C_Head_a")).origin
		var gap := -INF
		for plane in cam.get_frustum():
			gap = maxf(gap, minf(plane.distance_to(neck), plane.distance_to(head)))
		worst = minf(worst, gap)
	print("v0551 probe551 worst=", worst)
	_ok(ran and player._loco_back < 0.03 and worst >= 0.070, "neck capsule outside frustum")
	Rig.belly_test_ratio = 0.0
	print("v0551_check: fails=", fails)
	quit(int(fails > 0))
