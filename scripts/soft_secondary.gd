extends RefCounted
class_name SoftSecondary
## Hair Verlet + eyelid blink + chest/belly breath (from soft-skeleton.ts).
## Call update() AFTER SoftLoco.apply_pose each frame.

const RIG_PATH := "res://assets/characters/tifa/soft_rig_bones.json"
const LID_RE := "^(L|R)_(U|D)lid_([A-E])$"
## Web stepHair: indices 0..HAIR_PIN_MAX (HairRoot + next) stay rigid to FK; Verlet only for k > pin.
const HAIR_PIN_MAX := 1
const BreastPhysicsScript = preload("res://scripts/breast_physics.gd")

var corpse_mode: bool = false  # 尸体：只让头发跟随头部，停止呼吸 / 眨眼 / 注视
var _corpse_hair_snapped: bool = false
var hair_enabled: bool = true
var hair_damp: float = 0.01
var hair_inertia: float = 0.55
## 重力（加大：抬头时发尾要往下 / 往背后垂，而不是跟着头转到胸前）。
var hair_gravity: float = -3.0
var hair_wind: float = 0.0

var blink_enabled: bool = true
var blink_rate: float = 21.0
var blink_speed: float = 1.0
var eye_open_l: float = 1.0
var eye_open_r: float = 1.0
var debug_blink: float = -1.0

var breath_enabled: bool = true
var breath_amp: float = 0.28  # quieter; peak scale ~1–2%
var breath_speed: float = 0.3
var breath_boost: float = 0.0

var skeleton: Skeleton3D
## 物理乳摇（scripts/breast_physics.gd）
var breasts: RefCounted = null

var bone_i: Dictionary = {}
var rest_pos: Dictionary = {}
var rest_world_q: Dictionary = {}
var rest_local_q: Dictionary = {}
var rest_origin: Dictionary = {}
var rest_scale: Dictionary = {}
var bone_parent: Dictionary = {}

var hair_names: PackedStringArray = []
var hair_p: Array = []
var hair_prev: Array = []
var hair_len: PackedFloat32Array = []
var hair_root_prev: Vector3 = Vector3.ZERO
var hair_root_rot_prev: Quaternion = Quaternion.IDENTITY
var hair_root_init: bool = false
var yaw_f: float = 0.0
var pitch_f: float = 0.0
var _yaw_vel: float = 0.0
var _pitch_vel: float = 0.0

var lid_base := {} # 当前帧眨眼后的局部位置，供表情层无累积叠加
var idle_eye_yaw := 0.0
var lid_names: PackedStringArray = []
var lid_w: Dictionary = {}
var lid_kind: Dictionary = {}
var blink_t: float = -1.0
var blink_dur := 0.22
var _closing := 0.075
var _blink_hold := 0.022
var _lag := 0.006
var _depth := 1.0
var _double := false
var _blink_pair := Vector2.ZERO
var morph_lids := false
var next_blink: float = 1.5
var blink_amt: float = 0.0
var close_l: float = 0.0
var close_r: float = 0.0
var eye_l: String = "L_Eye"
var eye_r: String = "R_Eye"

const VARIABLE_BREATH := true
var exertion := 0.0
var cycle_rate := 1.0
var cycle_depth := 1.0
var _breath_depth := 1.0
var _cycle := 0
var shoulder_lift := 0.0
var breath_t: float = 0.0
var breath_in: float = 0.0
var breath_chest: float = 0.0

## FP setBodyLook (web soft-skeleton): neck/head follow camera pitch + residual yaw.
var swimming := false
var body_look_on: bool = false
var body_look_yaw: float = 0.0
var body_look_pitch: float = 0.0
var body_look_solved: Vector2 = Vector2.ZERO
## 0..1：持长枪时脖子/头微微下弓，脸颊贴枪托。
var cheek_weld: float = 0.0
## 开火身体后坐：胸椎/肩的后仰与微转（弧度），指数回正。不驱动相机，以免破坏开镜基线。
var fire_recoil_pitch: float = 0.0
var fire_recoil_yaw: float = 0.0

## Display-mode gaze: head + eyes look at a world-space point (usually the active Camera3D).
var pair_tracking := false
var pair_breath_target := -1.
var pair_spine_weight := 0.
var gaze_want: bool = false
const MAX_VERGENCE := 0.065 # 单眼约 3.7°
var face_focus := 0.0
var face_tilt := 0.0
var face_aversion := 0.0
var face_breath := 0.0
var gaze_target: Vector3 = Vector3.ZERO
var gaze_blend: float = 0.0
var gaze_eye_blend: float = 0.0
var gaze_neck_blend: float = 0.0
var gaze_neck_yaw: float = 0.0
var gaze_neck_pitch: float = 0.0
var gaze_head_yaw: float = 0.0
var gaze_head_pitch: float = 0.0
var gaze_eye_yaw: float = 0.0
var gaze_eye_pitch: float = 0.0

# FaceExpression 给出点头和侧倾的目标弧度，和注视合成后只写一次头骨。
var speech_active := false
var speech_head := Vector2.ZERO
var _speech_offset := Vector2.ZERO
var _look_request := Vector2.ZERO
var _head_velocity := Vector2.ZERO
var _neck_velocity := Vector2.ZERO
var _fixation := Vector2.ZERO
var _next_fixation := 0.0
var _aversion := Vector2.ZERO
var _next_aversion := 5.0
var _gaze_clock := 0.0
var _shift_origin := Vector2.INF
var _blink_cooldown := 0.0
var _rng := RandomNumberGenerator.new()


func setup(skel: Skeleton3D) -> bool:
	skeleton = skel
	if skeleton == null:
		return false
	_rng.randomize()
	bone_i.clear()
	rest_pos.clear()
	rest_world_q.clear()
	rest_local_q.clear()
	rest_origin.clear()
	rest_scale.clear()
	bone_parent.clear()

	var n := skeleton.get_bone_count()
	var world_xf: Array = []
	world_xf.resize(n)
	for i in n:
		var rest := skeleton.get_bone_rest(i)
		var nm := skeleton.get_bone_name(i)
		bone_i[nm] = i
		rest_local_q[nm] = rest.basis.get_rotation_quaternion()
		rest_origin[nm] = rest.origin
		rest_scale[nm] = rest.basis.get_scale()
		var p := skeleton.get_bone_parent(i)
		if p < 0:
			world_xf[i] = rest
			bone_parent[nm] = ""
		else:
			world_xf[i] = world_xf[p] * rest
			bone_parent[nm] = skeleton.get_bone_name(p)
		var xf: Transform3D = world_xf[i]
		rest_pos[nm] = xf.origin
		rest_world_q[nm] = xf.basis.get_rotation_quaternion()

	hair_names = PackedStringArray()
	var f := FileAccess.open(RIG_PATH, FileAccess.READ)
	if f:
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			for b in parsed.get("bones", []):
				if str(b.get("group", "")) == "hair" and bone_i.has(str(b["name"])):
					hair_names.append(str(b["name"]))
	if hair_names.is_empty():
		var ordered := PackedStringArray()
		if bone_i.has("HairRoot"):
			ordered.append("HairRoot")
		for k in range(1, 16):
			var hn := "Hair_%d" % k
			if bone_i.has(hn):
				ordered.append(hn)
		hair_names = ordered

	hair_p.clear()
	hair_prev.clear()
	hair_len = PackedFloat32Array()
	hair_len.resize(hair_names.size())
	for k in hair_names.size():
		var nm2: String = hair_names[k]
		var rp: Vector3 = rest_pos[nm2]
		hair_p.append(rp)
		hair_prev.append(rp)
		if k == 0:
			hair_len[k] = 0.0
		else:
			hair_len[k] = rp.distance_to(rest_pos[hair_names[k - 1]])
	hair_root_init = false

	lid_names = PackedStringArray()
	lid_w.clear()
	lid_kind.clear()
	var cre := RegEx.new()
	cre.compile(LID_RE)
	for nm3 in bone_i.keys():
		var m := cre.search(str(nm3))
		if m == null:
			continue
		var sname := str(nm3)
		lid_names.append(sname)
		var letter := m.get_string(3)
		var w := 0.52
		match letter:
			"C":
				w = 1.0
			"B":
				w = 0.92
			"D":
				w = 0.8
			"A":
				w = 0.66
			"E":
				w = 0.52
		lid_w[sname] = w
		lid_kind[sname] = 1 if m.get_string(2) == "U" else -1

	breasts = BreastPhysicsScript.new()
	if not breasts.setup(skeleton):
		breasts = null
	next_blink = 0.8 + _rng.randf() * 1.4
	blink_t = -1.0
	blink_amt = 0.0
	print(
		"SoftSecondary: hair=%d lids=%d (hair+blink+breath enabled)"
		% [hair_names.size(), lid_names.size()]
	)
	return true


func set_breath_boost(v: float) -> void:
	breath_boost = clampf(v, 0.0, 1.0)


func set_cheek_weld(k: float) -> void:
	cheek_weld = clampf(k, 0.0, 1.0)


func apply_fire_recoil(pitch: float, yaw: float = 0.0) -> void:
	# 累加胸椎后坐并限幅，避免全自动连射把身子折到极限。
	fire_recoil_pitch = clampf(fire_recoil_pitch + pitch, -deg_to_rad(14.0), deg_to_rad(14.0))
	fire_recoil_yaw = clampf(fire_recoil_yaw + yaw, -deg_to_rad(6.0), deg_to_rad(6.0))


func debug_fire_recoil() -> Vector2:
	return Vector2(fire_recoil_pitch, fire_recoil_yaw)


func _step_fire_recoil(d: float) -> void:
	var rr := 9.0
	fire_recoil_pitch *= exp(-rr * d)
	fire_recoil_yaw *= exp(-rr * d)
	if absf(fire_recoil_pitch) < 1e-5:
		fire_recoil_pitch = 0.0
	if absf(fire_recoil_yaw) < 1e-5:
		fire_recoil_yaw = 0.0


func _apply_fire_recoil() -> void:
	if skeleton == null:
		return
	if absf(fire_recoil_pitch) < 1e-5 and absf(fire_recoil_yaw) < 1e-5:
		return
	# 软骨架 +Z 向前：绕 X 正转 = 上身向后仰。权重沿胸椎分配，肩头略带一点。
	_rotate_bone_local("C_Spine_b", fire_recoil_pitch * 0.22, fire_recoil_yaw * 0.20)
	_rotate_bone_local("C_Spine_c", fire_recoil_pitch * 0.40, fire_recoil_yaw * 0.45)
	_rotate_bone_local("C_Spine_d", fire_recoil_pitch * 0.38, fire_recoil_yaw * 0.35)
	_rotate_bone_local("L_Shoulder_a", fire_recoil_pitch * 0.10, 0.0)
	_rotate_bone_local("R_Shoulder_a", fire_recoil_pitch * 0.10, 0.0)


func _rotate_bone_local(name: String, pitch: float, yaw: float) -> void:
	if not bone_i.has(name):
		return
	if absf(pitch) < 1e-6 and absf(yaw) < 1e-6:
		return
	var i: int = bone_i[name]
	# 在本帧 loco + 呼吸姿势上叠加，SoftLoco 每帧重置，不会积分漂移。
	var base_q := skeleton.get_bone_pose_rotation(i)
	var add := _quat_euler_yxz(pitch, yaw, 0.0)
	skeleton.set_bone_pose_rotation(i, (_soft_delta(name, add) * base_q).normalized())


func set_body_look(yaw: float, pitch: float = 0.0) -> void:
	body_look_on = true
	body_look_yaw = yaw
	body_look_pitch = pitch


func clear_body_look() -> void:
	body_look_on = false
	body_look_yaw = 0.0
	body_look_pitch = 0.0


func set_gaze_target(point: Vector3) -> void:
	gaze_want = true
	gaze_target = point


func clear_gaze() -> void:
	clear_gaze_intent()
	_reset_look_bones_to_rest()


func clear_gaze_intent() -> void:
	## Drop the display-mode gaze target without resetting head / eye bones.
	## Used on the exam bed so first-person apply_look is not wiped.
	gaze_want = false
	gaze_blend = 0.0
	gaze_eye_blend = 0.0
	gaze_neck_blend = 0.0
	gaze_neck_yaw = 0.0
	gaze_neck_pitch = 0.0
	gaze_head_yaw = 0.0
	gaze_head_pitch = 0.0
	gaze_eye_yaw = 0.0
	gaze_eye_pitch = 0.0
	_look_request = Vector2.ZERO
	_head_velocity = Vector2.ZERO
	_neck_velocity = Vector2.ZERO
	_shift_origin = Vector2.INF
	_aversion = Vector2.ZERO
	_next_aversion = 5.0
	_next_fixation = 0.0


func blink_now() -> void:
	debug_blink = -1.0
	_start_blink(true)


func speech_pause_blink() -> void:
	if blink_enabled and not corpse_mode and debug_blink < 0 and blink_t < 0 and _blink_cooldown <= 0:
		_start_blink(true)
		_depth = 0.86


func _start_blink(forced: bool) -> void:
	blink_t = 0.0
	_blink_cooldown = 0.85
	if forced:
		_double = false
	var scale := 1.0 / maxf(blink_speed, 0.01)
	_closing = _rng.randf_range(0.065, 0.085) * scale
	_blink_hold = 0.022 * scale
	blink_dur = _closing + _blink_hold + _rng.randf_range(0.13, 0.18) * scale
	_lag = _rng.randf_range(0.004, 0.009) * scale * (-1 if _rng.randf() < 0.5 else 1)
	_depth = 1.0
	if not forced and not _double and _rng.randf() < 0.12:
		_depth = _rng.randf_range(0.18, 0.36)
		_closing *= 0.55
		blink_dur *= 0.55


func update(delta: float, sprint: bool = false, free_shoulders := false, on_bed := false) -> void:
	var perf_start := Time.get_ticks_usec() if PerfMetrics.enabled else -1
	if skeleton == null:
		if perf_start >= 0:
			PerfMetrics.finish_timing("soft_secondary", perf_start)
		return
	var d := minf(delta, 0.04)
	shoulder_lift = 0
	if not on_bed:
		_bed_id = 0
	if corpse_mode:
		if not _corpse_hair_snapped:
			snap_hair_to_pose()
			_corpse_hair_snapped = true
		if hair_enabled and hair_names.size() >= 2:
			var old_damp := hair_damp
			var old_in := hair_inertia
			hair_damp = maxf(hair_damp, 0.22)
			hair_inertia = minf(hair_inertia, 0.28)
			_step_hair(d)
			hair_damp = old_damp
			hair_inertia = old_in
		if breasts != null:
			breasts.update(delta)
		if perf_start >= 0:
			PerfMetrics.finish_timing("soft_secondary", perf_start)
		return
	_corpse_hair_snapped = false
	update_exertion(delta, sprint)
	# Pair contact supplies a continuous target. Decaying a newly assigned
	# boost by this frame's delta made spine scale oscillate on short/long frames.
	if pair_breath_target >= 0.:
		breath_boost = lerpf(breath_boost,pair_breath_target,1.-exp(-10.*d))
	else:
		breath_boost = maxf(0.0, breath_boost - d * 1.2)

	_update_breath(d)
	_apply_breath()
	if free_shoulders and breath_enabled and not on_bed and cheek_weld <= 0.01:
		shoulder_lift = deg_to_rad(0.32 + 0.23 * exertion) * smoothstep(0.5, 1, breath_in)
		for side in ["L", "R"]:
			var nm: String = side + "_Shoulder_a"
			if bone_i.has(nm):
				var i: int = bone_i[nm]
				var q := Quaternion(Vector3.BACK, shoulder_lift if side == "L" else -shoulder_lift)
				skeleton.set_bone_pose_rotation(i, _soft_delta(nm, q) * skeleton.get_bone_pose_rotation(i))
	var had_offset := not _speech_offset.is_zero_approx()
	if body_look_on or cheek_weld > 0.01:
		_speech_offset = Vector2.ZERO
	else:
		_speech_offset = _speech_offset.lerp(speech_head, 1 - exp(-24 * d))
		if _speech_offset.is_zero_approx():
			_speech_offset = Vector2.ZERO
	var speech_motion := had_offset or not _speech_offset.is_zero_approx()
	_update_gaze(d)
	if not corpse_mode and not body_look_on and not gaze_want and gaze_eye_blend <= 0.01:
		_nudge_look_bone(eye_l, 0.0, idle_eye_yaw)
		_nudge_look_bone(eye_r, 0.0, idle_eye_yaw)
	# FP body-look takes priority over display gaze.
	if swimming:
		clear_gaze_intent()
	elif body_look_on:
		_apply_body_look()
	elif gaze_blend > 0.01 or gaze_eye_blend > 0.01 or gaze_neck_blend > 0.01 or speech_motion:
		_apply_gaze(speech_motion, on_bed)
	elif cheek_weld > 0.01:
		_apply_cheek_weld_only()

	# 开火身体后坐要在乳摇积分之前写入胸椎，锚点加速度才能带动乳房。
	_step_fire_recoil(d)
	_apply_fire_recoil()

	update_lids(d)

	if not pair_hair and not on_bed and hair_enabled and hair_names.size() >= 2:
		_step_hair(d)
	# 乳摇用原始 delta（内部子步最长 1/240 秒），低帧率不发散。
	if breasts != null:
		breasts.update(delta)
	if perf_start >= 0:
		PerfMetrics.finish_timing("soft_secondary", perf_start)


func update_lids(d: float) -> void:
	if corpse_mode:
		return
	_update_blink(d)
	close_l = clampf(maxf(1.0 - eye_open_l, _blink_pair.x), 0.0, 1.0)
	close_r = clampf(maxf(1.0 - eye_open_r, _blink_pair.y), 0.0, 1.0)
	_apply_blink()


func update_exertion(delta: float, sprint: bool) -> void:
	exertion = move_toward(exertion, 1 if sprint else 0, delta / (4 if sprint else 9))


func _update_breath(d: float) -> void:
	var boost := clampf(maxf(maxf(breath_boost,face_breath), exertion * 0.82), 0.0, 1.0)
	var freq := (0.72 + breath_speed * 1.65) * (1.0 + boost * 0.5)
	breath_t += d * freq * cycle_rate
	if breath_t >= TAU:
		breath_t -= TAU
		_cycle += 1
		if VARIABLE_BREATH:
			var deep := _cycle % 9 == 0
			cycle_rate = 0.92 if deep else 1 + 0.055 * sin(_cycle * 2.4)
			cycle_depth = 1.18 if deep else 1 + 0.065 * sin(_cycle * 1.73)
	_breath_depth = lerpf(_breath_depth, cycle_depth, 1 - exp(-4 * d))
	var follow := 1.0 - exp(-10.0 * d)
	if not breath_enabled:
		breath_in += (0.0 - breath_in) * follow
		breath_chest += (0.0 - breath_chest) * follow
		return
	breath_in += (_breath_wave(breath_t) - breath_in) * follow
	breath_chest += (_breath_wave(breath_t - 0.72) - breath_chest) * (1.0 - exp(-8.0 * d))


func _breath_wave(phase: float) -> float:
	var p := phase / (PI * 2.0)
	p -= floor(p)
	if p < 0.0:
		p += 1.0
	if p < 0.36:
		var u := p / 0.36
		return u * u * (3.0 - 2.0 * u)
	if p < 0.44:
		return 1.0
	var u2 := (p - 0.44) / 0.56
	return 1.0 - u2 * u2 * (3.0 - 2.0 * u2)


func _breath_amp_now() -> float:
	return (0.007 + breath_amp * 0.015) * _breath_depth * (1.0 + maxf(breath_boost, exertion * 0.82) * 0.4)


func _apply_breath() -> void:
	# Web stepTissue expands soft vertices (tz inflate) — NOT spine pitch lean.
	# Bone approx: rest-relative X/Z scale expand on spine (+ optional tiny Y lift).
	if not breath_enabled and breath_in < 0.001 and breath_chest < 0.001:
		# Spine scales are reset by SoftLoco; breast bones are not — clear leftover expand.
		for bn in ["L_Breast_Spo", "R_Breast_Spo"]:
			if bone_i.has(bn):
				skeleton.set_bone_pose_scale(bone_i[bn], rest_scale.get(bn, Vector3.ONE))
		return
	var amp := _breath_amp_now()
	var belly_w := amp * (0.12 + 0.88 * breath_in)
	var chest_w := amp * (0.12 + 0.88 * breath_chest)
	# pitch arg always 0 — never rotate spine X for breath.
	# Belly weighted a bit more than upper chest so torso doesn't dominate.
	_nudge_spine("C_Spine_a", belly_w * 0.12, 0.0, belly_w * 1.55)
	_nudge_spine("C_Spine_b", belly_w * 0.07 + chest_w * 0.03, 0.0, belly_w * 0.55 + chest_w * 0.28)
	_nudge_spine("C_Spine_c", chest_w * 0.05, 0.0, chest_w * 0.7)
	_nudge_spine("C_Spine_d", chest_w * 0.025, 0.0, chest_w * 0.35)
	# Soft breast widen on inhale (if bones exist).
	_nudge_spine("L_Breast_Spo", 0.0, 0.0, chest_w * 0.3)
	_nudge_spine("R_Breast_Spo", 0.0, 0.0, chest_w * 0.3)


func _nudge_spine(name: String, y_off: float, pitch: float, scale_xz: float) -> void:
	if not bone_i.has(name):
		return
	var i: int = bone_i[name]
	# Start from post-loco pose (SoftLoco resets loco bones each frame).
	# Scale MUST be relative to rest — never multiply accumulated pose scale.
	var cur_q := skeleton.get_bone_pose_rotation(i)
	var cur_p := skeleton.get_bone_pose_position(i)
	var base_s: Vector3 = rest_scale.get(name, Vector3.ONE)
	# pitch intentionally unused for breath (kept for API); never lean spine.
	if absf(pitch) > 1e-6:
		pass
	# Tiny local Y lift only (inflate feel); no Z push that bows the torso.
	if absf(y_off) > 1e-7:
		cur_p.y += y_off
	# Was *5.5/*3.2 (~10% expand); cut ~6–7× for subtle ~1–2% like web ~1cm inflate.
	var sx := 1.0 + maxf(0.0, scale_xz) * 0.85
	var sz := 1.0 + maxf(0.0, scale_xz) * 0.55
	var sy := 1.0 + maxf(0.0, scale_xz) * 0.06
	var cur_s := Vector3(base_s.x * sx, base_s.y * sy, base_s.z * sz)
	skeleton.set_bone_pose_rotation(i, cur_q)
	skeleton.set_bone_pose_position(i, cur_p)
	skeleton.set_bone_pose_scale(i, cur_s)



func _reset_look_bones_to_rest() -> void:
	if skeleton == null:
		return
	for nm in ["C_Head_a", eye_l, eye_r]:
		if swimming and nm == "C_Head_a":
			continue
		if not bone_i.has(nm):
			continue
		var i: int = bone_i[nm]
		skeleton.set_bone_pose_rotation(i, rest_local_q.get(nm, Quaternion.IDENTITY))
		if rest_origin.has(nm):
			skeleton.set_bone_pose_position(i, rest_origin[nm])
		if rest_scale.has(nm):
			skeleton.set_bone_pose_scale(i, rest_scale[nm])


func _bone_world_xform(bone_name: String) -> Transform3D:
	if skeleton == null or not bone_i.has(bone_name):
		return Transform3D.IDENTITY
	var i: int = bone_i[bone_name]
	return skeleton.global_transform * skeleton.get_bone_global_pose(i)


# Exact critically damped spring over one frame. X is yaw and Y is pitch.
func _follow_look(current: Vector2, target: Vector2, d: float, neck: bool) -> Vector2:
	var omega := 11.0 if neck else 16.0
	var offset := current - target
	var slope := (_neck_velocity if neck else _head_velocity) + omega * offset
	var decay := exp(-omega*d)
	var velocity := (slope*(1-omega*d) - omega*offset)*decay
	if neck:
		_neck_velocity = velocity
	else:
		_head_velocity = velocity
	return target + (offset + slope*d)*decay


func _fixate(target: Vector2, d: float) -> Vector2:
	_gaze_clock += d
	_next_fixation -= d
	_next_aversion -= d
	if _next_fixation <= 0:
		_next_fixation = _rng.randf_range(0.22,0.71)
		_fixation = Vector2(_rng.randf_range(-0.009,0.009),_rng.randf_range(-0.005,0.005))
	if _next_aversion <= 0:
		if _aversion.is_zero_approx():
			_aversion = Vector2(_rng.randf_range(0.055,0.105) * (-1 if _rng.randf() < 0.5 else 1),
				_rng.randf_range(0.015,0.06))
			_next_aversion = _rng.randf_range(0.21,0.42)
		else:
			_aversion = Vector2.ZERO
			_next_aversion = _rng.randf_range(4.5,9.5)
	# Compare with a short trailing baseline so a quick pan can trigger one blink.
	if not _shift_origin.is_finite():
		_shift_origin = target
	elif _shift_origin.distance_to(target) > 0.38:
		_shift_origin = target
		if not speech_active and blink_enabled and debug_blink < 0 and blink_t < 0 and _blink_cooldown <= 0 and _rng.randf() < 0.55:
			_start_blink(false)
	else:
		_shift_origin = _shift_origin.lerp(target,1-exp(-7*d))
	if pair_tracking:
		return target + _fixation*.4
	return target + (_fixation + _aversion)*(1-0.65*face_focus) + Vector2(face_aversion,face_aversion*0.38)


func _update_gaze(d: float) -> void:
	if skeleton == null or not bone_i.has("C_Head_a") or not bone_i.has("C_Spine_c"):
		gaze_blend += (0.0 - gaze_blend) * (1.0 - exp(-8.0 * d))
		gaze_eye_blend += (0.0 - gaze_eye_blend) * (1.0 - exp(-8.0 * d))
		gaze_neck_blend += (0.0 - gaze_neck_blend) * (1.0 - exp(-8.0 * d))
		return
	# Use spine for facing; head tip only for origin. Prefer neck/spine rest so prior
	# gaze on C_Head_a (not a loco bone) cannot feed back into the look vector.
	var head_xf := _bone_world_xform("C_Head_a")
	var spine_xf := _bone_world_xform("C_Spine_c")
	var look_origin := head_xf.origin
	if bone_i.has("C_Neck_a"):
		var neck_xf := _bone_world_xform("C_Neck_a")
		# Slightly above neck toward head — stable even if head pose was wrong last frame.
		look_origin = neck_xf.origin + spine_xf.basis.y.normalized() * 0.12
	var to := gaze_target - look_origin
	var dist := to.length()
	to /= maxf(dist, 0.02)
	# Soft skeleton: +Z forward, +X right, +Y up (matches web wrot). Orthonormalize
	# in case breath scale dirtied the spine basis.
	var basis := spine_xf.basis.orthonormalized()
	var fwd := basis.z
	var right := basis.x
	var up := basis.y
	var yaw := atan2(to.dot(right), to.dot(fwd))
	var pitch := -atan2(to.dot(up), maxf(1e-6, Vector2(to.dot(right), to.dot(fwd)).length()))
	# Own-body targets can be directly below or behind the chin. Aim at
	# the reachable limit, suppressing ambiguous yaw near the vertical.
	if pair_tracking:
		yaw = atan2(to.dot(right),maxf(.2,to.dot(fwd)))
		# Full torso support already bends the standing player over the foot.
		# Reserve the final downward rotation for the eyes.
		if pair_spine_weight==1.:
			yaw = clampf(yaw,-.36,.36)
			pitch = minf(pitch,.50)
		pitch = clampf(pitch,-.78,1.10)
	var in_range := gaze_want and not body_look_on and dist >= 0.02 and absf(yaw) < 1.78 and pitch > -1.32 and pitch < 1.12
	# Eyes respond immediately. Send loss of tracking through the same
	# springs as pursuit, rather than cutting the final bone angles.
	var target := Vector2(yaw,pitch) if in_range else Vector2.ZERO
	_look_request = _look_request.move_toward(target, 2.65*d)
	var returning := Vector2(gaze_neck_yaw, gaze_neck_pitch).length() > 0.025
	var want := float(in_range or returning)
	gaze_blend = lerpf(gaze_blend,want,1-exp(-6.5*d))
	gaze_neck_blend = lerpf(gaze_neck_blend,want,1-exp(-3.4*d))
	gaze_eye_blend = lerpf(gaze_eye_blend,float(in_range),1-exp(-38*d))
	if not in_range:
		_shift_origin = Vector2.INF
	var neck_goal := Vector2(_look_request.x*0.64,clampf(_look_request.y*0.72,-0.88,1.18))
	var head_goal := (_look_request-neck_goal)*0.55
	if pair_tracking and pair_spine_weight>0.:
		neck_goal = (_look_request*.28).limit_length(.32)
		head_goal = (_look_request*.36).limit_length(.41)
	head_goal += Vector2(0.008*sin(_gaze_clock*1.19),0.006*sin(_gaze_clock*1.63) + 0.012*(breath_in-0.5))
	var neck := _follow_look(Vector2(gaze_neck_yaw,gaze_neck_pitch),neck_goal,d,true)
	var head := _follow_look(Vector2(gaze_head_yaw,gaze_head_pitch),head_goal,d,false)
	gaze_neck_yaw = neck.x
	gaze_neck_pitch = neck.y
	gaze_head_yaw = head.x
	gaze_head_pitch = head.y
	if not in_range:
		return
	var aim := _fixate(_look_request if pair_tracking else target,d)
	# Eyes cover the remaining angle while the head is still catching up.
	var residual := aim - neck*gaze_neck_blend - head*gaze_blend
	if pair_tracking:
		residual -= _pair_spine_support()*pair_spine_weight
	residual.y -= _speech_offset.x
	var follow := 1.0 - exp((-4. if pair_tracking else -48.)*d)
	gaze_eye_yaw = lerpf(gaze_eye_yaw,clampf(residual.x,-0.52,0.52),follow)
	gaze_eye_pitch = lerpf(gaze_eye_pitch,clampf(residual.y,-0.42,0.48),follow)


# Follow the damped neck spring. Small glances stay in the eyes and head.
func _pair_spine_support() -> Vector2:
	var neck := Vector2(gaze_neck_yaw,gaze_neck_pitch)*gaze_neck_blend
	return neck.limit_length(.30)*smoothstep(.07,.26,neck.length())*.85


# Pair clips replace the neck and spine after secondary animation. Reapply
# their share on the fresh clip pose, before sampling skin or solving arms.
func apply_pair_support(weight: float) -> void:
	if not pair_tracking:
		return
	var support := _pair_spine_support()*weight*pair_spine_weight
	for j in 4:
		var part: Vector2 = support*[.12,.18,.31,.39][j]
		_nudge_look_bone(["C_Spine_a","C_Spine_b","C_Spine_c","C_Spine_d"][j],part.y,part.x)
	var neck := (Vector2(gaze_neck_yaw,gaze_neck_pitch)*gaze_neck_blend).limit_length(.32)*weight
	_nudge_look_bone("C_Neck_a",neck.y,neck.x)


func _apply_gaze(speech_motion := false, on_bed := false) -> void:
	if skeleton == null:
		return
	var weld := cheek_weld * 0.22
	if gaze_neck_blend > 0.01 or weld > 0.002:
		_nudge_look_bone("C_Neck_a", gaze_neck_pitch * gaze_neck_blend + weld * 0.55, gaze_neck_yaw * gaze_neck_blend,
			-0.035 * gaze_neck_yaw * gaze_neck_blend)
	if gaze_blend > 0.01 or weld > 0.002 or speech_motion:
		_nudge_look_bone("C_Head_a", gaze_head_pitch * gaze_blend + weld * 0.45 + _speech_offset.x,
			gaze_head_yaw * gaze_blend, -0.10 * gaze_head_yaw * gaze_blend + _speech_offset.y + face_tilt*gaze_blend, on_bed)
	if gaze_eye_blend > 0.01:
		var offset := convergence(gaze_target) if gaze_want else Vector2.ZERO
		_nudge_look_bone(eye_l, (gaze_eye_pitch+offset.y)*gaze_eye_blend, (gaze_eye_yaw+offset.x)*gaze_eye_blend)
		_nudge_look_bone(eye_r, (gaze_eye_pitch-offset.y)*gaze_eye_blend, (gaze_eye_yaw-offset.x)*gaze_eye_blend)


func face_frame() -> Transform3D:
	var head := _bone_world_xform("C_Head_a")
	var rest := skeleton.get_bone_global_rest(bone_i["C_Head_a"])
	head.basis = (head.basis * rest.basis.inverse()).orthonormalized()
	head.origin = (_bone_world_xform(eye_l).origin + _bone_world_xform(eye_r).origin)*0.5
	return head


func _eye_angles(v: Vector3) -> Vector2:
	return Vector2(atan2(v.x,v.z),-atan2(v.y,Vector2(v.x,v.z).length()))


func convergence(target: Vector3) -> Vector2:
	if not bone_i.has(eye_l) or not bone_i.has(eye_r):
		return Vector2.ZERO
	var frame := face_frame()
	var local := frame.inverse()*target
	var dist := local.length()
	if local.z <= 0.04 or dist >= 2.4:
		return Vector2.ZERO
	var fade := smoothstep(0.04,0.15,local.z)*(1-smoothstep(0.85,2.4,dist))
	var safe := frame * (local.normalized()*maxf(0.32,dist))
	var inv := frame.basis.transposed()
	# +X 是角色左侧。取半差叠到共用眼跳上，_soft_delta 转入各眼父骨空间。
	var left := _eye_angles(inv*(safe-_bone_world_xform(eye_l).origin))
	var right := _eye_angles(inv*(safe-_bone_world_xform(eye_r).origin))
	return ((left-right)*0.5).limit_length(MAX_VERGENCE)*fade


func _apply_aim_waist(cam_pitch: float) -> void:
	# 不再弯腰：俯视时不转动腰/胸/锁骨，避免第一人称穿模看见自己的身体。
	# 武器俯仰仍由 weapon_system._shoulder_pivot_xf（枪托/肩为轴）跟随视线，与躯干姿态无关。
	return


func debug_aim_waist() -> Dictionary:
	# 测试：胸/肩相对髋的前后位置。腰部整体俯身后，低头时胸会随上半身前移，但不应再被多节折弯。
	var out := {"pitch": body_look_pitch, "chest_fwd": 0.0, "ok": skeleton != null}
	if skeleton == null:
		return out
	var sk := skeleton.global_transform
	var hip_i := skeleton.find_bone("C_Hip_a")
	var chest_i := skeleton.find_bone("C_Spine_c")
	if chest_i < 0:
		chest_i = skeleton.find_bone("C_Spine_d")
	if hip_i < 0 or chest_i < 0:
		return out
	var hip: Vector3 = (sk * skeleton.get_bone_global_pose(hip_i)).origin
	var chest: Vector3 = (sk * skeleton.get_bone_global_pose(chest_i)).origin
	var body := skeleton.get_parent()
	var fwd := Vector3.FORWARD
	if body is Node3D:
		fwd = (body as Node3D).global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 1e-8:
		fwd = fwd.normalized()
	out["chest_fwd"] = (chest - hip).dot(fwd)
	out["chest"] = chest
	out["hip"] = hip
	return out


func _apply_body_look() -> void:
	if not body_look_on or skeleton == null:
		return
	# 只在腰部整体俯身（不弯折胸腹多节，避免穿模）。头颈仍按镜头转向。不旋转锁骨，避免 0.2.10 的肩扭转回归。
	_apply_aim_waist(body_look_pitch)
	# Web setBodyLook splits (-pitch, yaw) between neck/head as local deltas. That
	# only matches the camera while the neck chain is at its standing rest; crouch /
	# prone poses lean the spine + bend the neck, so a fixed delta looked at the floor.
	# Re-express the wanted view dir in the neck's *current* posed frame (relative to
	# its rest frame) and split that look instead.
	var yaw := body_look_yaw
	var pitch := body_look_pitch
	if bone_i.has("C_Neck_a"):
		var ni: int = bone_i["C_Neck_a"]
		var now_b := skeleton.get_bone_global_pose(ni).basis.orthonormalized()
		var rest_b := skeleton.get_bone_global_rest(ni).basis.orthonormalized()
		var corr := now_b * rest_b.inverse()
		var cp := cos(pitch)
		var d := Vector3(sin(yaw) * cp, sin(pitch), cos(yaw) * cp)
		var db := corr.inverse() * d
		yaw = atan2(db.x, db.z)
		pitch = atan2(db.y, Vector2(db.x, db.z).length())
	yaw = clampf(yaw, -1.6, 1.6)
	pitch = clampf(pitch, -1.25, 1.65)
	body_look_solved = Vector2(yaw, pitch)
	var weld := cheek_weld * 0.22
	_nudge_look_bone("C_Neck_a", -pitch * 0.5 + weld * 0.55, yaw * 0.52)
	_nudge_look_bone("C_Head_a", -pitch * 0.5 + weld * 0.45, yaw * 0.48)


func _apply_cheek_weld_only() -> void:
	var weld := cheek_weld * 0.22
	_nudge_look_bone("C_Neck_a", weld * 0.55, 0.0)
	_nudge_look_bone("C_Head_a", weld * 0.45, 0.0)


func _nudge_look_bone(name: String, pitch: float, yaw: float, roll := 0.0, posed := false) -> void:
	if not bone_i.has(name):
		return
	var i: int = bone_i[name]
	# C_Head_a / eyes are NOT SoftLoco bones — multiplying onto last frame's pose
	# accumulates and the head spins. Always apply look as an absolute delta from
	# rest, except when SoftLoco or ExamPose has just supplied a fresh base.
	var base_q: Quaternion
	if (name == "C_Head_a" and not posed) or name == eye_l or name == eye_r:
		base_q = rest_local_q.get(name, Quaternion.IDENTITY)
	else:
		base_q = skeleton.get_bone_pose_rotation(i)
	var soft_q := _quat_euler_yxz(pitch, yaw, roll)
	skeleton.set_bone_pose_rotation(i, (_soft_delta(name, soft_q) * base_q).normalized())


func _blink_curve(t: float) -> float:
	var opening := clampf((t - _closing - _blink_hold) / (blink_dur - _closing - _blink_hold),0,1)
	return _depth * smoothstep(0, _closing, t) * (1-opening) * (1-opening)


func _update_blink(d: float) -> void:
	_blink_cooldown = maxf(0,_blink_cooldown-d)
	if debug_blink >= 0:
		_blink_pair = Vector2.ONE * clampf(debug_blink, 0, 1)
	elif not blink_enabled:
		_blink_pair = _blink_pair.move_toward(Vector2.ZERO, d * 14)
		blink_t = -1
	else:
		if blink_t < 0:
			_blink_pair = Vector2.ZERO
			if not speech_active:
				next_blink -= d
				if next_blink <= 0:
					_start_blink(false)
		if blink_t >= 0:
			blink_t += d
			_blink_pair = Vector2(_blink_curve(blink_t - maxf(_lag, 0)), _blink_curve(blink_t + minf(_lag, 0)))
			if blink_t >= blink_dur + absf(_lag):
				blink_t = -1
				_double = not _double and _depth == 1 and _rng.randf() < 0.11
				next_blink = _rng.randf_range(0.12, 0.23) if _double else 60 / maxf(4, blink_rate) * _rng.randf_range(0.52, 1.55)
	blink_amt = maxf(_blink_pair.x, _blink_pair.y)


func _close_lid_pos(x: float, y: float, z: float, upper: bool, t: float) -> Vector3:
	var ei_name := eye_l if x >= 0.0 else eye_r
	if t <= 0.0 or not rest_pos.has(ei_name):
		return Vector3(x, y, z)
	var er: Vector3 = rest_pos[ei_name]
	var dx := x - er.x
	var dy := y - er.y
	var dz := z - er.z
	var r: float = sqrt((dy) * (dy) + (dz) * (dz))
	if r < 0.002:
		return Vector3(x, y, z)
	var phi := atan2(dy, dz)
	var nx := dx / 0.018
	var t_corner := clampf(absf(nx), 0.0, 1.0)
	var t_use := (minf(1.0, t) if upper else t * 0.2) * (1.0 - 0.48 * t_corner * t_corner)
	var slit := -0.62 if upper else -0.4
	var phi2 := phi + (slit - phi) * t_use
	var wrap: float = r + 0.0024 * t_use
	return Vector3(er.x + dx, er.y + wrap * sin(phi2), er.z + wrap * cos(phi2) + 0.002 * t_use)


func _apply_blink() -> void:
	if lid_names.is_empty():
		return
	if close_l < 0.001 and close_r < 0.001:
		for nm in lid_names:
			var i: int = bone_i[nm]
			skeleton.set_bone_pose_rotation(i, rest_local_q[nm])
			skeleton.set_bone_pose_position(i, rest_origin[nm])
			lid_base[i] = rest_origin[nm]
		return
	for nm2 in lid_names:
		var i2: int = bone_i[nm2]
		var rp: Vector3 = rest_pos[nm2]
		var kind: int = lid_kind[nm2]
		var w: float = lid_w[nm2]
		var close := (close_l if rp.x >= 0.0 else close_r) * w
		var closed := _close_lid_pos(rp.x, rp.y, rp.z, kind > 0, close)
		# 形态键已走完整闭合弧，骨骼只向前托起眼睑，避免重复下压。
		if morph_lids:
			closed = rp + Vector3(0, 0, 0.00008 * close)
		var soft_off := closed - rp
		var soft_q := Quaternion.IDENTITY
		var ei_name := eye_l if rp.x >= 0.0 else eye_r
		if not morph_lids and rest_pos.has(ei_name):
			var er: Vector3 = rest_pos[ei_name]
			var phi0 := atan2(rp.y - er.y, rp.z - er.z)
			var phi1 := atan2(closed.y - er.y, closed.z - er.z)
			soft_q = _quat_euler_yxz(phi1 - phi0, 0.0, 0.0)
		skeleton.set_bone_pose_rotation(i2, _soft_to_godot(nm2, soft_q))
		var parent: String = bone_parent.get(nm2, "")
		var local_pos: Vector3 = rest_origin[nm2]
		if parent != "" and rest_world_q.has(parent):
			local_pos = rest_origin[nm2] + (rest_world_q[parent] as Quaternion).inverse() * soft_off
		skeleton.set_bone_pose_position(i2, local_pos)
		lid_base[i2] = local_pos


func _soft_pose(name: String) -> Array:
	var i: int = bone_i[name]
	var g := skeleton.get_bone_global_pose(i)
	var soft_pos := g.origin
	var soft_rot := g.basis.get_rotation_quaternion() * (rest_world_q[name] as Quaternion).inverse()
	return [soft_pos, soft_rot]


## 长发 vs 上身：在 C_Spine_d 参考系里，发段不能跑到背面以外（肩宽范围内不许到身体前方），
## 也不能钻进躯干（背部 / 胸腔椭圆柱）。乳房骨骼附近再加两个球（跟随乳摇）。
const HAIR_BACK_MARGIN := 0.035
const HAIR_TORSO_HALF_X := 0.17

# Pair poses are applied after locomotion. Solve in skeleton space once the
# shoulders and elbows are final, including on the companion.
var pair_hair := false


func end_pair_hair() -> void:
	if not pair_hair:
		return
	pair_hair = false
	for nm in hair_names:
		skeleton.set_bone_pose_position(bone_i[nm],rest_origin[nm])
		skeleton.set_bone_pose_rotation(bone_i[nm],rest_local_q[nm])
	snap_hair_to_pose()


func _hair_joint(key: String) -> Vector3:
	return skeleton.get_bone_global_pose(skeleton.find_bone(key)).origin


func _pair_capsules() -> Array:
	var chest := _hair_joint("C_Spine_d")
	var neck := _hair_joint("C_Neck_a")
	var capsules := [[_hair_joint("C_Hip_a"),chest,.153],[chest,neck,.119]]
	for side in ["L_","R_"]:
		var shoulder := _hair_joint(side+"UpperArm_a")
		var elbow := _hair_joint(side+"Forearm_a")
		var breast := _hair_joint(side+"Breast_b_Phy")
		capsules.append_array([[neck,shoulder,.094],[shoulder,elbow,.082],
			[elbow,_hair_joint(side+"Hand_a"),.067],[chest,breast,.102]])
	return capsules


func drape_pair_hair(floor_y: float, supine: bool, dt: float, partner: SoftSecondary, lens: Camera3D = null) -> void:
	if not hair_enabled or hair_names.size()<2:
		return
	var capsules := _pair_capsules()
	if partner:
		var xf := skeleton.global_transform.affine_inverse()*partner.skeleton.global_transform
		for cap in partner._pair_capsules():
			capsules.append([xf*cap[0],xf*cap[1],cap[2]])
		var head := xf*partner._hair_joint("C_Head_a")
		capsules.append([head,head+Vector3.UP*.055,.155])
		if lens:
			# Continue the crown volume along the gaze, so strands slide
			# around the temples instead of falling across the lens.
			var eye := skeleton.to_local(lens.global_position)
			var ahead := skeleton.to_local(lens.to_global(Vector3.FORWARD*.23))
			capsules.append([eye,ahead,.132])
	var up := (_hair_joint("C_Neck_a")-_hair_joint("C_Spine_d")).normalized()
	var back := up.cross(Vector3.RIGHT).normalized()
	var floor_limit := skeleton.to_local(Vector3(0,floor_y,0)).y+.027
	var root := _hair_joint(hair_names[0])
	var shift: Vector3 = root-hair_p[0]
	hair_p[0] = root
	for k in range(1,hair_names.size()):
		var prev: Vector3 = hair_p[k-1]
		# Fan out past the crown on the floor. Otherwise clear the shoulders
		# before following the spine under gravity.
		var dir := back.lerp(-up,smoothstep(1.,3.,k))
		if supine and back.y<-.45:
			dir = up.slide(Vector3.UP).normalized()+Vector3.DOWN*.19
		var target := prev+dir.normalized()*float(hair_len[k])
		var p := target
		if pair_hair:
			var velocity: Vector3 = (hair_p[k]-hair_prev[k]).limit_length(.012)
			p = target.lerp(hair_p[k]+shift+velocity*.65,.35*exp(-10.*dt))
		for pass_i in 3:
			p.y = maxf(p.y,floor_limit)
			for cap in capsules:
				var center := Geometry3D.get_closest_point_to_segment(p,cap[0],cap[1])
				p = _hair_sphere_push(p,center,cap[2])
		p.y = maxf(p.y,floor_limit)
		hair_prev[k] = hair_p[k]+shift if pair_hair else p
		hair_p[k] = p
	# Orient each link toward its solved child before converting that child's
	# position to local space. Keep the root attached to the head.
	for k in range(1,hair_names.size()):
		var p: Vector3 = hair_p[k]
		var nm: String = hair_names[k]
		var id: int = bone_i[nm]
		var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(id))
		skeleton.set_bone_pose_position(id,parent.affine_inverse()*p)
		var q: Quaternion = rest_local_q[nm]
		if k+1<hair_names.size():
			var child: Vector3 = rest_origin[hair_names[k+1]]
			var direction: Vector3 = parent.basis.inverse()*(hair_p[k+1]-p)
			q = Quaternion((q*child).normalized(),direction.normalized())*q
		skeleton.set_bone_pose_rotation(id,q)
	pair_hair = true


func _hair_sphere_push(p: Vector3, center: Vector3, radius: float) -> Vector3:
	var dv := p - center
	var d := dv.length()
	if d < radius and radius > 1e-5:
		if d < 1e-6:
			dv = Vector3.UP
			d = 1.0
		return center + dv * (radius / d)
	return p


func _hair_body_collide(p: Vector3, nm: String, ref: String, bp: Vector3, bq: Quaternion) -> Vector3:
	# 头颅 / 颈部：布娃娃躺下后世界轴约束会失效，必须用当前头骨球把头发顶出头皮。
	if skeleton:
		var sk_xf := Transform3D.IDENTITY if _bed_id != 0 else skeleton.global_transform
		for rec in [["C_Head_a", 0.115], ["C_Neck_a", 0.075]]:
			var bi := int(bone_i.get(str(rec[0]), -1)) if bone_i.has(str(rec[0])) else skeleton.find_bone(str(rec[0]))
			if bi < 0:
				continue
			var c: Vector3 = (sk_xf * skeleton.get_bone_global_pose(bi)).origin
			p = _hair_sphere_push(p, c, float(rec[1]))
		# 胸腔椭圆柱（当前脊柱姿态），防止发丝钻进躯干。
		for bn in ["C_Spine_d", "C_Spine_c", "C_Spine_a"]:
			if not bone_i.has(bn):
				continue
			var g := sk_xf * skeleton.get_bone_global_pose(int(bone_i[bn]))
			var local: Vector3 = g.affine_inverse() * p
			var hx := 0.15 if corpse_mode else HAIR_TORSO_HALF_X
			var hz := 0.11 if corpse_mode else 0.10
			var q := Vector3(local.x / hx, 0.0, local.z / hz)
			# 只推开钻进躯干中段的点，不要把垂在背后的长发整体弹开。
			if q.length_squared() < 1.0 and absf(local.y) < 0.16:
				var n := q if q.length_squared() > 1e-8 else Vector3(0, 0, -1)
				n = n.normalized()
				local.x = n.x * hx
				local.z = n.z * hz
				p = g * local
			break
	var l := bq.inverse() * (p - bp)
	var lr: Vector3 = (rest_pos[nm] as Vector3) - (rest_pos[ref] as Vector3) if rest_pos.has(nm) and rest_pos.has(ref) else Vector3(0, 0, -0.1)
	# 活体：垂在背后的发段不要绕到胸前。布娃娃则始终做躯干碰撞（上面已做）。
	if not corpse_mode and lr.z <= -0.02:
		var back_z := lr.z + HAIR_BACK_MARGIN
		if absf(l.x) < HAIR_TORSO_HALF_X and l.z > back_z:
			var edge := smoothstep(HAIR_TORSO_HALF_X * 0.7, HAIR_TORSO_HALF_X, absf(l.x))
			l.z = lerpf(back_z, l.z, edge)
			p = bp + bq * l
	# 乳房球：*_Breast_b_Phy 在乳头附近（跟随乳摇），球心往胸腔里收 4.5cm。
	for bn in ["L_Breast_b_Phy", "R_Breast_b_Phy"]:
		if not bone_i.has(bn):
			continue
		var c2 := skeleton.get_bone_global_pose(bone_i[bn]).origin - (bq * Vector3(0.0, 0.0, 0.045))
		p = _hair_sphere_push(p, c2, 0.072 if corpse_mode else 0.068)
	return p


func _hair_pinned(k: int) -> bool:
	return k <= HAIR_PIN_MAX


const BED_SNAP_DISTANCE := 0.22
const BED_SNAP_ANGLE := 0.78
var _bed_id := 0
var _bed_root := Transform3D.IDENTITY
var _bed_plane := Plane()
var bed_snaps := 0


func update_bed_hair(delta: float, bed: Node3D, support: Plane) -> void:
	var perf_start := Time.get_ticks_usec() if PerfMetrics.enabled else -1
	if not hair_enabled or hair_names.size() < 2:
		_bed_id = 0
		if perf_start >= 0:
			PerfMetrics.finish_timing("soft_secondary", perf_start)
		return
	var root := skeleton.global_transform * skeleton.get_bone_global_pose(bone_i[hair_names[0]])
	var turn := root.basis.get_rotation_quaternion().angle_to(_bed_root.basis.get_rotation_quaternion())
	if _bed_id != bed.get_instance_id() or root.origin.distance_to(_bed_root.origin) > BED_SNAP_DISTANCE or turn > BED_SNAP_ANGLE:
		snap_hair_to_pose()
		bed_snaps += 1
		_yaw_vel = 0
		_pitch_vel = 0
		yaw_f = 0
		pitch_f = 0
	_bed_id = bed.get_instance_id()
	_bed_root = root
	_bed_plane = skeleton.global_transform.affine_inverse() * support
	_step_hair(minf(delta, 0.04))
	if perf_start >= 0:
		PerfMetrics.finish_timing("soft_secondary", perf_start)


func snap_hair_to_pose() -> void:
	# 布娃娃启动时头骨会突然进入物理，把 Verlet 头发重钉到当前骨骼，避免炸开。
	if skeleton == null or hair_names.size() < 2:
		return
	for k in hair_names.size():
		var gp: Array = _soft_pose(hair_names[k])
		hair_p[k] = gp[0]
		hair_prev[k] = gp[0]
	hair_root_init = false
	hair_root_prev = Vector3.ZERO
	hair_root_rot_prev = Quaternion.IDENTITY


func _step_hair(d: float) -> void:
	var n := hair_names.size()
	var root_name: String = hair_names[0]
	var root_pose := _soft_pose(root_name)
	var rp: Vector3 = root_pose[0]
	var rq: Quaternion = root_pose[1]

	if hair_root_init:
		var dq := rq * hair_root_rot_prev.inverse()
		var e := _quat_to_euler_yxz(dq)
		_yaw_vel = e.y / maxf(d, 1e-4)
		_pitch_vel = e.x / maxf(d, 1e-4)
	var follow := 1.0 - exp(-7.0 * d)
	yaw_f += (_yaw_vel - yaw_f) * follow
	pitch_f += (_pitch_vel - pitch_f) * follow
	_yaw_vel *= exp(-4.0 * d)
	_pitch_vel *= exp(-4.0 * d)

	if not hair_root_init:
		hair_root_prev = rp
		hair_root_rot_prev = rq
		hair_root_init = true
		for k in n:
			var gp: Array = _soft_pose(hair_names[k])
			hair_p[k] = gp[0]
			hair_prev[k] = gp[0]
	else:
		var dq2 := rq * hair_root_rot_prev.inverse()
		if _bed_id != 0:
			# Pillow friction reduces rotation transfer to the free ends.
			dq2 = Quaternion.IDENTITY.slerp(dq2, 0.16)
		for k2 in range(1, n):
			hair_p[k2] = rp + dq2 * ((hair_p[k2] as Vector3) - hair_root_prev)
			hair_prev[k2] = rp + dq2 * ((hair_prev[k2] as Vector3) - hair_root_prev)

	hair_root_prev = rp
	hair_root_rot_prev = rq

	var neck_cut := 1.38
	if bone_i.has("C_Neck_a"):
		neck_cut = skeleton.get_bone_global_pose(bone_i["C_Neck_a"]).origin.y - 0.02
	elif rest_pos.has("C_Neck_a"):
		neck_cut = (rest_pos["C_Neck_a"] as Vector3).y - 0.02

	hair_p[0] = rp
	hair_prev[0] = rp
	# 上身参考系（C_Spine_d）：发尾目标形状 + 背部碰撞都在这个坐标系里算。
	var body_ref := "C_Spine_d" if bone_i.has("C_Spine_d") else ""
	var has_body_frame := body_ref != "" and rest_pos.has(body_ref)
	var body_p := Vector3.ZERO
	var body_q := Quaternion.IDENTITY
	if has_body_frame:
		var bp: Array = _soft_pose(body_ref)
		body_p = bp[0]
		body_q = bp[1]
	var dt2 := d * d
	var g := hair_gravity * 1.8
	var hd := clampf(hair_damp, 0.0, 1.0)
	var hi := clampf(hair_inertia, 0.0, 1.0)
	var keep := 0.92 + hi * 0.07 - hd * 0.16
	var shape := 0.05 + hd * 0.07 - hi * 0.035
	var max_step := 0.02 + hi * 0.04
	if _bed_id != 0:
		keep = 0.82
		max_step = 0.012

	for k3 in range(1, n):
		if _hair_pinned(k3):
			var gp2: Array = _soft_pose(hair_names[k3])
			hair_p[k3] = gp2[0]
			hair_prev[k3] = gp2[0]
			continue
		var p: Vector3 = hair_p[k3]
		var prev: Vector3 = hair_prev[k3]
		var vel := (p - prev) * keep
		var spd := vel.length()
		if spd > max_step:
			vel *= max_step / spd
		if spd < 0.00018:
			vel = Vector3.ZERO
		var u := maxf(0.0, float(k3 - 1) / maxf(1.0, float(n - 2)))
		hair_prev[k3] = p
		p += vel
		p.x += (-yaw_f * 0.22 * u * hi + hair_wind * 0.5 * u) * dt2 * 60.0
		p.y += g * dt2
		p.z += pitch_f * 0.12 * u * hi * dt2 * 60.0
		var i_nm: String = hair_names[k3]
		var to: Vector3 = rq * ((rest_pos[i_nm] as Vector3) - (rest_pos[root_name] as Vector3)) + rp
		# 发尾的目标形状跟「上身」而不是跟头：抬头（下巴上扬）时，头部旋转会把垂在背后的发尾
		# 目标转到身体前方，形状拉力 + 颈部圆柱碰撞就把整束长发从侧面绕到胸前（穿过胸 / 乳房）。
		if has_body_frame:
			var to_body: Vector3 = body_q * ((rest_pos[i_nm] as Vector3) - (rest_pos[body_ref] as Vector3)) + body_p
			to = to.lerp(to_body, smoothstep(0.0, 0.45, u))
		# 根部更硬、发梢更软：靠近头皮的发段几乎贴着头型，只有垂下的发尾甩动。
		var sh := minf(shape * (1.0 + 2.5 * (1.0 - u) * (1.0 - u)), 0.5)
		p.x += (to.x - p.x) * sh
		p.y += (to.y - p.y) * sh * 0.75
		p.z += (to.z - p.z) * sh
		if p.y < to.y - 0.1:
			p.y = to.y - 0.1
		if p.z > to.z + 0.03:
			p.z = to.z + 0.03
		# 世界轴颈部圆柱只适用于站立活体；布娃娃改走头骨/颈椎球碰撞。
		if (not corpse_mode) and p.y < neck_cut:
			var cx := p.x
			var cz := p.z - 0.03
			var rad: float = sqrt((cx) * (cx) + (cz) * (cz))
			if rad < 0.118:
				var s2 := 0.118 / maxf(rad, 1e-6)
				p.x = cx * s2
				p.z = 0.03 + cz * s2
				if p.z > to.z:
					p.z = to.z
		if has_body_frame:
			p = _hair_body_collide(p, i_nm, body_ref, body_p, body_q)
		elif corpse_mode:
			p = _hair_body_collide(p, i_nm, root_name, rp, rq)
		hair_p[k3] = p

	var iters := 5 if corpse_mode else 3
	for _iter in iters:
		hair_p[0] = rp
		for k4 in range(1, n):
			if _hair_pinned(k4):
				hair_p[k4] = _soft_pose(hair_names[k4])[0]
				continue
			var a: Vector3 = hair_p[k4 - 1]
			var b: Vector3 = hair_p[k4]
			var from := b - a
			var lenv := maxf(from.length(), 1e-8)
			var rest_l: float = hair_len[k4] if hair_len[k4] > 0.0 else lenv
			hair_p[k4] = b - from * (((lenv - rest_l) / lenv) * 0.85)
			if (has_body_frame and k4 >= 3) or (corpse_mode and k4 >= 2):
				var cref := body_ref if has_body_frame else root_name
				var cp := body_p if has_body_frame else rp
				var cq := body_q if has_body_frame else rq
				hair_p[k4] = _hair_body_collide(hair_p[k4], hair_names[k4], cref, cp, cq)

			if _bed_id != 0 and _bed_plane.distance_to(hair_p[k4]) < 0:
				hair_p[k4] = _bed_plane.project(hair_p[k4])

	for k5 in n:
		var nm: String = hair_names[k5]
		var bi: int = bone_i[nm]
		if _hair_pinned(k5):
			# Match web: q=identity, off=0 → Godot rest local (rigid follow head FK).
			skeleton.set_bone_pose_rotation(bi, rest_local_q[nm])
			if _bed_id == 0 or k5 != 0:
				skeleton.set_bone_pose_position(bi, rest_origin[nm])
			skeleton.set_bone_pose_scale(bi, rest_scale.get(nm, Vector3.ONE))
			continue

		var soft_off := Vector3.ZERO
		var par_name: String = bone_parent.get(nm, "")
		if k5 > 0 and _hair_pinned(k5 - 1) and par_name != "":
			var par_pose: Array = _soft_pose(par_name)
			var rest_delta: Vector3 = rest_pos[nm] - rest_pos[par_name]
			var to2: Vector3 = (par_pose[1] as Quaternion).inverse() * (
				(hair_p[k5] as Vector3) - (par_pose[0] as Vector3)
			)
			soft_off = to2 - rest_delta

		var soft_q := Quaternion.IDENTITY
		if k5 < n - 1:
			var c_nm: String = hair_names[k5 + 1]
			var from3: Vector3 = (rest_pos[c_nm] as Vector3) - (rest_pos[nm] as Vector3)
			var to3: Vector3 = (hair_p[k5 + 1] as Vector3) - (hair_p[k5] as Vector3)
			if from3.length_squared() > 1e-10 and to3.length_squared() > 1e-10:
				from3 = from3.normalized()
				to3 = to3.normalized()
				if par_name != "":
					to3 = (_soft_pose(par_name)[1] as Quaternion).inverse() * to3
				if from3.dot(to3) > 0.9995:
					soft_q = soft_q.slerp(Quaternion.IDENTITY, 0.22)
				else:
					soft_q = Quaternion.IDENTITY.slerp(_quat_from_unit_vectors(from3, to3), 1.0 if _bed_id != 0 else 0.4)
			else:
				soft_q = soft_q.slerp(Quaternion.IDENTITY, 0.3)
		else:
			soft_q = soft_q.slerp(Quaternion.IDENTITY, 0.3)

		skeleton.set_bone_pose_rotation(bi, _soft_to_godot(nm, soft_q))
		if soft_off.length_squared() > 1e-12 and par_name != "":
			skeleton.set_bone_pose_position(
				bi, rest_origin[nm] + (rest_world_q[par_name] as Quaternion).inverse() * soft_off
			)
		else:
			skeleton.set_bone_pose_position(bi, rest_origin[nm])

		if _bed_id != 0:
			# FK segment lengths differ slightly from the relaxed Verlet constraints.
			var actual := skeleton.get_bone_global_pose(bi)
			if _bed_plane.distance_to(actual.origin) < 0:
				actual.origin = _bed_plane.project(actual.origin)
				skeleton.set_bone_global_pose(bi, actual)


func debug_jerk_root(offset: Vector3) -> void:
	if not hair_root_init:
		return
	hair_root_prev += offset
	for k in hair_p.size():
		hair_p[k] = (hair_p[k] as Vector3) + offset
		hair_prev[k] = (hair_prev[k] as Vector3) + offset


func debug_snapshot() -> Dictionary:
	var tip := Vector3.ZERO
	var tip_rest := Vector3.ZERO
	var tip_p := Vector3.ZERO
	if hair_names.size() > 0:
		var tn: String = hair_names[hair_names.size() - 1]
		tip_rest = rest_pos.get(tn, Vector3.ZERO)
		if bone_i.has(tn):
			tip = skeleton.get_bone_global_pose(bone_i[tn]).origin
		if hair_p.size() > 0:
			tip_p = hair_p[hair_p.size() - 1]
	var spine_scales := {}
	var spine_euler_x := {}
	for sn in ["C_Spine_a", "C_Spine_b", "C_Spine_c", "C_Spine_d"]:
		if bone_i.has(sn):
			var bi: int = bone_i[sn]
			var ss := skeleton.get_bone_pose_scale(bi)
			spine_scales[sn] = [ss.x, ss.y, ss.z]
			var pq := skeleton.get_bone_pose_rotation(bi)
			var rq: Quaternion = rest_local_q[sn]
			var dq := (rq.inverse() * pq).normalized()
			# Extract approximate local X (pitch) from delta quat.
			var sinr := 2.0 * (dq.w * dq.x + dq.y * dq.z)
			var cosr := 1.0 - 2.0 * (dq.x * dq.x + dq.y * dq.y)
			spine_euler_x[sn] = atan2(sinr, cosr)
	var pin_deltas := {}
	for pk in range(mini(HAIR_PIN_MAX + 1, hair_names.size())):
		var pn: String = hair_names[pk]
		if not bone_i.has(pn):
			continue
		var pi: int = bone_i[pn]
		var pq := skeleton.get_bone_pose_rotation(pi)
		var rq: Quaternion = rest_local_q[pn]
		var dq := rq.inverse() * pq
		var dang := 2.0 * acos(clampf(absf(dq.w), 0.0, 1.0))
		var dpos := (skeleton.get_bone_pose_position(pi) - (rest_origin[pn] as Vector3)).length()
		pin_deltas[pn] = {"angle": dang, "pos": dpos}
	return {
		"blink_amt": blink_amt,
		"blink_t": blink_t,
		"next_blink": next_blink,
		"close_l": close_l,
		"close_r": close_r,
		"breath_in": breath_in,
		"breath_chest": breath_chest,
		"hair_count": hair_names.size(),
		"hair_pin_max": HAIR_PIN_MAX,
		"lid_count": lid_names.size(),
		"hair_tip": [tip.x, tip.y, tip.z],
		"hair_tip_rest": [tip_rest.x, tip_rest.y, tip_rest.z],
		"hair_p_tip": [tip_p.x, tip_p.y, tip_p.z],
		"hair_pin_deltas": pin_deltas,
		"spine_scales": spine_scales,
		"spine_euler_x": spine_euler_x,
	}


func _quat_euler_xyz(ex: float, ey: float, ez: float) -> Quaternion:
	var c1 := cos(ex * 0.5)
	var c2 := cos(ey * 0.5)
	var c3 := cos(ez * 0.5)
	var s1 := sin(ex * 0.5)
	var s2 := sin(ey * 0.5)
	var s3 := sin(ez * 0.5)
	return Quaternion(
		s1 * c2 * c3 + c1 * s2 * s3,
		c1 * s2 * c3 - s1 * c2 * s3,
		c1 * c2 * s3 + s1 * s2 * c3,
		c1 * c2 * c3 - s1 * s2 * s3
	)


func _quat_euler_yxz(ex: float, ey: float, ez: float) -> Quaternion:
	var c1 := cos(ey * 0.5)
	var c2 := cos(ex * 0.5)
	var c3 := cos(ez * 0.5)
	var s1 := sin(ey * 0.5)
	var s2 := sin(ex * 0.5)
	var s3 := sin(ez * 0.5)
	return Quaternion(
		s2 * c1 * c3 + c2 * s1 * s3,
		c2 * s1 * c3 - s2 * c1 * s3,
		c2 * c1 * s3 - s2 * s1 * c3,
		c2 * c1 * c3 + s2 * s1 * s3
	)


func _quat_to_euler_yxz(q: Quaternion) -> Vector3:
	var sinp := 2.0 * (q.w * q.x - q.y * q.z)
	var pitch: float
	if absf(sinp) >= 1.0:
		pitch = signf(sinp) * PI * 0.5
	else:
		pitch = asin(sinp)
	var yaw := atan2(2.0 * (q.w * q.y + q.z * q.x), 1.0 - 2.0 * (q.x * q.x + q.y * q.y))
	return Vector3(pitch, yaw, 0.0)


func _quat_from_unit_vectors(from: Vector3, to: Vector3) -> Quaternion:
	var v_from := from.normalized()
	var v_to := to.normalized()
	var r := v_from.dot(v_to) + 1.0
	var qx: float
	var qy: float
	var qz: float
	var qw: float
	if r < 1e-6:
		r = 0.0
		if absf(v_from.x) > absf(v_from.z):
			qx = -v_from.y
			qy = v_from.x
			qz = 0.0
			qw = r
		else:
			qx = 0.0
			qy = -v_from.z
			qz = v_from.y
			qw = r
	else:
		var c := v_from.cross(v_to)
		qx = c.x
		qy = c.y
		qz = c.z
		qw = r
	return Quaternion(qx, qy, qz, qw).normalized()


func _soft_to_godot(bone_name: String, soft_q: Quaternion) -> Quaternion:
	var rest_q: Quaternion = rest_local_q.get(bone_name, Quaternion.IDENTITY)
	var parent: String = bone_parent.get(bone_name, "")
	var rest_w_p := Quaternion.IDENTITY
	if parent != "" and rest_world_q.has(parent):
		rest_w_p = rest_world_q[parent]
	return (rest_w_p.inverse() * soft_q * rest_w_p) * rest_q


func _soft_delta(bone_name: String, soft_q: Quaternion) -> Quaternion:
	var parent: String = bone_parent.get(bone_name, "")
	var rest_w_p := Quaternion.IDENTITY
	if parent != "" and rest_world_q.has(parent):
		rest_w_p = rest_world_q[parent]
	return rest_w_p.inverse() * soft_q * rest_w_p
