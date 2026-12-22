extends "res://scripts/tests/v0472_endoscope_check.gd"

const Rig := preload("res://scripts/organs/organ_rig.gd")
const DT := 1.0 / 60.0


func _ok(condition: bool, label: String) -> void:
	if not condition:
		fails += 1
		push_error("v0585 FAIL " + label)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	await _render_frames(player.get_secondary().breasts)
	_spring(player.get_secondary().breasts)
	_belly(player.get_organs())
	_shuffle(player.get_loco())
	var rope := preload("res://scripts/surgery/gut_rope.gd").new()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/organ.gdshader")
	var extra := PackedVector4Array()
	extra.resize(10)
	extra.fill(Vector4.ONE)
	mat.set_shader_parameter("gut_pull_extra", extra)
	var copy := mat.duplicate() as ShaderMaterial
	rope.use_organ_material(copy)
	var zeros := PackedVector4Array()
	zeros.resize(10)
	_ok(copy.get_shader_parameter("gut_eat").size() == 4, "eat slots")
	_ok(copy.get_shader_parameter("gut_pull_extra") == zeros and mat.get_shader_parameter("gut_pull_extra")[0] == Vector4.ONE, "external pull slots")
	rope.free()
	print("v0585_breast_belly_shuffle_check: fails=", fails)
	quit(int(fails > 0))


# 固定 120 fps 运行时，一半采样之间没有物理 tick，仍应读到新骨姿。
func _render_frames(br: BreastPhysics) -> void:
	var bone := br.skeleton.find_bone("L_Breast_a_Phy")
	br.apply_impulse(Vector3(0.13, 0.18, 0))
	await _frames(4)
	var last := br.skeleton.get_bone_pose_position(bone)
	var changed := 0
	for i in 24:
		await process_frame
		var pos := br.skeleton.get_bone_pose_position(bone)
		if pos.distance_to(last) > 1e-6:
			changed += 1
		last = pos
	print("moving frames ", changed, "/24")
	_ok(changed >= 23, "render cadence")


func _spring(br: BreastPhysics) -> void:
	br.reset()
	br.update(DT)
	br.apply_impulse(Vector3(0.13, 0.18, 0))
	var sk := br.skeleton
	var bone := sk.find_bone("L_Breast_a_Phy")
	var start := sk.get_bone_pose_position(bone)
	var neck := sk.find_bone("C_Neck_a")
	var neck_pose := sk.get_bone_pose(neck)
	var moving := 0
	for tick in 120:
		br.update(DT)
		var end := sk.get_bone_pose_position(bone)
		br.render_pose(0.5)
		var mid := sk.get_bone_pose_position(bone)
		_ok(mid.is_finite() and mid.distance_to(start.lerp(end, 0.5)) < 1e-6, "120 Hz midpoint")
		if tick < 20 and mid.distance_to(start) > 1e-6 and mid.distance_to(end) > 1e-6:
			moving += 1
		var state: Dictionary = br.debug_state().L
		_ok(state.disp < 0.042 and state.speed < 1.0 and sk.get_bone_pose_rotation(bone).is_finite(), "bounded")
		start = end
	_ok(sk.get_bone_pose(neck) == neck_pose, "neck unchanged")
	_ok(moving >= 19 and br.debug_state().L.speed < 0.02, "continuous and damped")
	br.apply_impulse(Vector3.UP * 0.1)
	br.update(0.001)
	_ok(sk.get_bone_pose_position(bone).distance_to(start) > 1e-5, "fractional substep")


func _belly(rig) -> void:
	var rest: Dictionary = rig.belly_params(0)
	_ok(rest.rx == 0.10 and rest.ry_up == 0.125 and rest.ry_lo == 0.09 and rest.skin_on == 0, "rest")
	var low: Dictionary = rig.belly_params(0.2)
	_ok(low.round == 0 and is_equal_approx(low.rx, 0.117) and is_equal_approx(low.ry_lo, 0.105), "low inflation")
	Rig.belly_test_ratio = 1.0
	rig.belly_snap()
	var p: Dictionary = rig._belly_params
	var up: float = (1 - rig._belly_f(p.cy + 0.01)) * p.rz_f * 20000
	var down: float = (1 - rig._belly_f(p.cy - 0.01)) * p.rz_f * 20000
	_ok(absf(up-down) < 0.1 and up > 4 and up < 6 and absf(p.rx-p.rz_f) < 0.01 and p.cy < 0, "rounded apex")
	var last := -INF
	for i in range(-220, 211, 2):
		var y := i * 0.001
		var v := Vector3(0, y, rig._profile_at(y).y)
		var q: Vector3 = v + rig.belly_skin_offset_ab(v)
		_ok(q.is_finite() and q.y > last, "ordered skin rings " + str(i))
		last = q.y
	var env = rig.belly_envelope()
	for h in env.HEIGHTS.size():
		var y: float = env.HEIGHTS[h]
		var front: Vector3 = env._surface(rig, y, 0)
		_ok(absf(front.z - env._center[h] - env.sample(h, 0).x) < 0.0002 and absf(front.y-y) < 0.001, "envelope")
	Rig.belly_test_ratio = 0.0


func _shuffle(loco) -> void:
	var motion := preload("res://scripts/visual_motion.gd").new()
	var sk: Skeleton3D = loco.skeleton
	var foot := sk.find_bone("R_Foot_a")
	var peak := 0.0
	var prev := 0.0
	var angle := 0.0
	var body := player as CharacterBody3D
	for i in 120:
		motion.sample(body, Vector3.ZERO, minf(i, 60)*0.04, true, DT, true)
		loco.apply_pose(0,0,0,false,false,DT,0)
		var base := sk.get_bone_global_pose(foot)
		motion.apply(sk, loco.bone_idx, DT, false)
		var yaw := (sk.get_bone_global_pose(foot).basis * base.basis.inverse()).get_euler().y
		_ok(absf(yaw-prev) < 0.03, "smooth swivel")
		prev = yaw
		angle = maxf(angle, absf(yaw))
		peak = maxf(peak, motion.lift)
	_ok(peak > 0.003 and peak <= 0.006 and angle > 0.04 and angle < 0.10, "low shuffle")
	_ok(motion.lift == 0 and absf(prev) < 0.001 and absf(motion.twist) < 0.001, "settled")
