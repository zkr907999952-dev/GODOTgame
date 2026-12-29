extends Node
## Drive Skeleton3D from web loco-clips.json (same pick/sample/apply as soft-skeleton.ts).
class_name SoftLoco

const CLIPS_PATH := "res://assets/characters/tifa/loco-clips.json"
const LOCO_BONES: PackedStringArray = [
	"C_Hip_a", "C_Spine_a", "C_Spine_b", "C_Spine_c", "C_Spine_d", "C_Neck_a",
	"L_UpperLeg_a", "R_UpperLeg_a", "L_Foreleg_a", "R_Foreleg_a", "L_Foot_a", "R_Foot_a",
	"L_Shoulder_a", "R_Shoulder_a", "L_UpperArm_a", "R_UpperArm_a",
	"L_Forearm_a", "R_Forearm_a", "L_Hand_a", "R_Hand_a",
]

const STAND_IDLE_MOTION := 0.18
const CROUCH_ARM_MOTION := 0.3
## User-requested 0.5s recover from last evaluated pose (web LOCO_STOP_DUR is 0.7).
const LOCO_STOP_DUR := 0.5
const CLIP_BLEND_DUR := 0.5

var skeleton: Skeleton3D
static var _clips_cache: Dictionary = {}
var clips: Dictionary = {} # name -> {dur,n,hipY,bones,stride,fmt}
var bone_idx: Dictionary = {} # name -> int
var rest_local_q: Dictionary = {} # name -> Quaternion
var rest_world_q: Dictionary = {} # name -> Quaternion (bind)
var rest_origin: Dictionary = {} # name -> Vector3
var rest_scale: Dictionary = {} # name -> Vector3
var rest_pos: Dictionary = {} # name -> Vector3 (bind world origin, soft-rig space)

var mode: String = "stand" # stand | crouch | prone
var phase: float = 0.0
var was_air: bool = false
var current_clip: String = "standIdle"
var dance_override: String = "" # dance1..dance8 while set
var breath_t: float = 0.0
var breath_in: float = 0.0
var breath_chest: float = 0.0
var breath_enabled: bool = false  # SoftSecondary owns breath now

var secondary: RefCounted = null  # SoftSecondary
var face_expression: RefCounted = null  # FaceExpression (0.4.111)
const Motion = preload("res://scripts/visual_motion.gd")
var motion := Motion.new()
var frozen: bool = false:
	set(value):
		if value and not frozen:
			motion = Motion.new()
		frozen = value
		if value:
			_update_balance(0, false)
			_visual_balance = 0.0
			if face_expression:
				face_expression.relaxed_motion = false
				face_expression.hand_wave = Vector2.ZERO
			if secondary:
				secondary.shoulder_lift = 0

var loco_was_moving: bool = false
var loco_settle: float = 1.0
var clip_blend: float = 1.0
var hold_q: Dictionary = {}
var hold_hip_y: float = 0.0
var last_soft_q: Dictionary = {}
var last_hip_y: float = 0.0
var last_clip_name: String = ""
## 武器 IK 是否生效（外部查询）。走跑仍写肩臂，IK 在同一物理帧覆写前臂/手。
var weapon_ik: bool = false

var _qa := Quaternion.IDENTITY
var _qb := Quaternion.IDENTITY

const SoftSecondaryScript = preload("res://scripts/soft_secondary.gd")
const FaceExpressionScript = preload("res://scripts/face_expression.gd")


func setup(skel: Skeleton3D) -> bool:
	skeleton = skel
	if skeleton == null:
		push_error("SoftLoco: no skeleton")
		return false
	# 动画 JSON 只解析一次（本体 + 分身共用，只读）
	if _clips_cache.is_empty():
		var f := FileAccess.open(CLIPS_PATH, FileAccess.READ)
		if f == null:
			push_error("SoftLoco: cannot open %s" % CLIPS_PATH)
			return false
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("clips"):
			push_error("SoftLoco: bad clips JSON")
			return false
		_clips_cache = parsed["clips"]
	# Metres/cycle fitted to low-ankle travel on the game skeleton.
	# Only copy the metadata. The imported tracks stay shared and read-only.
	clips = _clips_cache.duplicate()
	for key in RUN_STRIDES:
		if clips.has(key):
			clips[key] = clips[key].duplicate()
			clips[key].stride = RUN_STRIDES[key]
	bone_idx.clear()
	rest_local_q.clear()
	rest_world_q.clear()
	rest_origin.clear()
	rest_scale.clear()
	rest_pos.clear()
	# Cache rest local + rest-world for every bone (parents of loco bones may be non-loco).
	var n := skeleton.get_bone_count()
	var world_by_idx: Array = []
	world_by_idx.resize(n)
	var world_xf: Array = []
	world_xf.resize(n)
	for i in n:
		var rest := skeleton.get_bone_rest(i)
		var pname := skeleton.get_bone_name(i)
		rest_local_q[pname] = rest.basis.get_rotation_quaternion()
		rest_origin[pname] = rest.origin
		rest_scale[pname] = rest.basis.get_scale()
		var parent := skeleton.get_bone_parent(i)
		if parent < 0:
			world_by_idx[i] = rest.basis.get_rotation_quaternion()
			world_xf[i] = rest
		else:
			world_by_idx[i] = world_by_idx[parent] * rest.basis.get_rotation_quaternion()
			world_xf[i] = world_xf[parent] * rest
		rest_world_q[pname] = world_by_idx[i]
		rest_pos[pname] = (world_xf[i] as Transform3D).origin
	for name in LOCO_BONES:
		var i := skeleton.find_bone(name)
		if i >= 0:
			bone_idx[name] = i
	print("SoftLoco: loaded %d clips, mapped %d/%d loco bones" % [clips.size(), bone_idx.size(), LOCO_BONES.size()])
	secondary = SoftSecondaryScript.new()
	if secondary.setup(skeleton):
		print("SoftLoco: SoftSecondary attached")
	else:
		push_warning("SoftLoco: SoftSecondary.setup failed")
		secondary = null
	face_expression = FaceExpressionScript.new()
	if face_expression.setup(skeleton, secondary):
		print("SoftLoco: FaceExpression attached")
	else:
		push_warning("SoftLoco: FaceExpression.setup failed")
		face_expression = null
	return true


var swim_clip_name := ""
var swim_pitch := 0.0


func get_active_swim_clip() -> String:
	return swim_clip_name


func set_swim(clip: String, pitch: float) -> void:
	swim_clip_name = clip
	swim_pitch = pitch
	if secondary:
		secondary.swimming = clip != ""


func set_mode(m: String) -> void:
	if m == "stand" or m == "crouch" or m == "prone":
		mode = m


func set_dance(clip_name: String) -> void:
	dance_override = clip_name


func clear_dance() -> void:
	dance_override = ""


func pick_clip(fwd: float, side: float, mag: float, airborne: bool, sprint: bool) -> String:
	if dance_override != "" and clips.has(dance_override):
		return dance_override
	if airborne:
		return "jump"
	var moving := mag > 0.07
	var af := absf(fwd)
	var as_ := absf(side)
	if mode == "prone":
		return "proneWalk" if moving else "proneIdle"
	if mode == "crouch":
		if not moving:
			return "crouchIdle"
		if af >= as_:
			return "crouchWalk" if fwd >= 0.0 else "crouchBack"
		return "crouchRight" if side >= 0.0 else "crouchLeft"
	if not moving:
		return "standIdle"
	var run := sprint and clips.has("run")
	# Hysteresis keeps diagonal stick noise from alternating gait every frame.
	var lateral_last := current_clip in ["runRight", "runLeft", "walkRight", "walkLeft"]
	if af >= as_ + (.04 if lateral_last else -.04):
		if fwd >= 0.0:
			return "run" if run else "walk"
		return "runBack" if run and clips.has("runBack") else "walkBack"
	var lateral := "runRight" if side >= 0. else "runLeft"
	if run and clips.has(lateral):
		return lateral
	return "walkRight" if side >= 0.0 else "walkLeft"


func _quat_from_euler_xyz(ex: float, ey: float, ez: float) -> Quaternion:
	# Match THREE.Euler order "XYZ" → Quaternion (same formulas as Three.js).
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


func _frame_to_quat(frame: Array) -> Quaternion:
	if frame.size() >= 4:
		return Quaternion(float(frame[0]), float(frame[1]), float(frame[2]), float(frame[3])).normalized()
	return _quat_from_euler_xyz(float(frame[0]), float(frame[1]), float(frame[2]))


func sample_clip(clip: Dictionary, u: float, loop: bool) -> Dictionary:
	var n: int = int(clip["n"])
	var wrapped: float
	if loop:
		wrapped = fposmod(u, 1.0)
	else:
		wrapped = clampf(u, 0.0, 0.999)
	var x: float = wrapped * float(n)
	var i: int = int(floor(x)) % n
	var j: int
	if loop:
		j = (i + 1) % n
	else:
		j = mini(n - 1, i + 1)
	var t: float = x - floor(x)
	var hip_arr: Array = clip["hipY"]
	var hip_y: float = float(hip_arr[i]) + (float(hip_arr[j]) - float(hip_arr[i])) * t
	var prev := (i + n - 1) % n
	var following := (j + 1) % n
	if loop:
		hip_y = cubic_interpolate(hip_arr[i], hip_arr[j], hip_arr[prev], hip_arr[following], t)
	var pose_q: Dictionary = {}
	var bones: Dictionary = clip["bones"]
	for name in bones.keys():
		var frames: Array = bones[name]
		var a: Array = frames[i]
		var b: Array = frames[j]
		var qa := _frame_to_quat(a)
		var qb := _frame_to_quat(b)
		if qa.dot(qb) < 0.0:
			qb = Quaternion(-qb.x, -qb.y, -qb.z, -qb.w)
		if loop:
			# Wrapped neighbours give the seam the same tangent on both sides.
			pose_q[name] = qa.spherical_cubic_interpolate(qb, _frame_to_quat(frames[prev]), _frame_to_quat(frames[following]), t).normalized()
		else:
			pose_q[name] = qa.slerp(qb, t)
	return {"hipY": hip_y, "poseQ": pose_q}


func _dampen_toward(live: Dictionary, still: Dictionary, k: float, arm_only: bool) -> void:
	live["hipY"] = float(still["hipY"]) + (float(live["hipY"]) - float(still["hipY"])) * k
	var live_q: Dictionary = live["poseQ"]
	var still_q: Dictionary = still["poseQ"]
	for name in live_q.keys():
		if arm_only and not _is_arm_bone(name):
			continue
		if not still_q.has(name):
			continue
		var a: Quaternion = still_q[name]
		var b: Quaternion = live_q[name]
		var bb := b
		if a.dot(bb) < 0.0:
			bb = Quaternion(-bb.x, -bb.y, -bb.z, -bb.w)
		live_q[name] = a.slerp(bb, k)


func _is_arm_bone(name: String) -> bool:
	return name.contains("UpperArm") or name.contains("Forearm") or name.contains("Hand") or name.contains("Shoulder")


func _nudge_idle_upright(pose_q: Dictionary) -> void:
	var keep := {
		"C_Hip_a": 0.06, "C_Spine_a": 0.4, "C_Spine_b": 0.28, "C_Spine_c": 0.16, "C_Neck_a": 0.2,
		"L_UpperLeg_a": 0.35, "R_UpperLeg_a": 0.35, "L_Foreleg_a": 0.1, "R_Foreleg_a": 0.1,
		"L_Foot_a": 0.22, "R_Foot_a": 0.22,
	}
	for name in keep.keys():
		if not pose_q.has(name):
			continue
		var q: Quaternion = pose_q[name]
		var e := _quat_to_euler_xyz(q)
		e.x *= float(keep[name])
		pose_q[name] = _quat_from_euler_xyz(e.x, e.y, e.z)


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


func _quat_to_euler_xyz(q: Quaternion) -> Vector3:
	# THREE.js Quaternion → Euler XYZ
	var sinr_cosp := 2.0 * (q.w * q.x + q.y * q.z)
	var cosr_cosp := 1.0 - 2.0 * (q.x * q.x + q.y * q.y)
	var x := atan2(sinr_cosp, cosr_cosp)
	var sinp := 2.0 * (q.w * q.y - q.z * q.x)
	var y: float
	if absf(sinp) >= 1.0:
		y = signf(sinp) * PI * 0.5
	else:
		y = asin(sinp)
	var siny_cosp := 2.0 * (q.w * q.z + q.x * q.y)
	var cosy_cosp := 1.0 - 2.0 * (q.y * q.y + q.z * q.z)
	var z := atan2(siny_cosp, cosy_cosp)
	return Vector3(x, y, z)


func _soft_to_godot_pose(bone_name: String, soft_q: Quaternion) -> Quaternion:
	# Godot4 pose = full local transform (defaults to rest).
	# soft_q is soft-rig parent-local (identity rest). Convert:
	# pose = R_rest_world_parent^{-1} * soft_q * R_rest_world_parent * rest_local
	var rest_q: Quaternion = rest_local_q.get(bone_name, Quaternion.IDENTITY)
	var i: int = bone_idx[bone_name]
	var parent := skeleton.get_bone_parent(i)
	var rest_w_p := Quaternion.IDENTITY
	if parent >= 0:
		var pname := skeleton.get_bone_name(parent)
		rest_w_p = rest_world_q.get(pname, Quaternion.IDENTITY)
	return (rest_w_p.inverse() * soft_q * rest_w_p) * rest_q


const IDLE_BODY := true
const HIP_SHIFT := 0.009
var idle_locked := false
var balance := 0.0
var _visual_balance := 0.0
var _elapsed_shift := 0.0
var _hold := 0.0
var _transition := 0.0
var _from := 0.0
var _to := 0.0
var _next_side := 1.0
var _balance_rng := RandomNumberGenerator.new()


func _update_balance(delta: float, available: bool) -> void:
	if not available:
		balance = 0
		_to = 0
		_hold = 0
		return
	_hold -= delta
	if _hold <= 0:
		_from = balance
		if _to == 0:
			_to = _next_side
			_next_side *= -1
		else:
			_to = 0
		_hold = _balance_rng.randf_range(6, 18)
		_transition = _balance_rng.randf_range(1, 3)
		_elapsed_shift = 0
	_elapsed_shift += delta
	balance = lerpf(_from, _to, smoothstep(0, _transition, _elapsed_shift))



func _apply_balance(gait_shift := 0.0, lean: float = balance) -> void:
	# Save the animated ankle frames. Swing each leg toward its anchor and
	# correct the small remaining length error without rotating the sole.
	var feet := [skeleton.get_bone_global_pose(bone_idx.L_Foot_a), skeleton.get_bone_global_pose(bone_idx.R_Foot_a)]
	var hip := skeleton.get_bone_global_pose(bone_idx.C_Hip_a)
	hip.origin.x += HIP_SHIFT * lean + gait_shift
	hip.basis = Basis(Vector3.BACK, -0.006 * lean) * hip.basis
	skeleton.set_bone_global_pose(bone_idx.C_Hip_a, hip)
	var spine := skeleton.get_bone_global_pose(bone_idx.C_Spine_b)
	spine.basis = Basis(Vector3.BACK, 0.025 * lean) * spine.basis
	skeleton.set_bone_global_pose(bone_idx.C_Spine_b, spine)
	for k in 2:
		var side := "L" if k == 0 else "R"
		var leg: int = bone_idx[side + "_UpperLeg_a"]
		var foot: int = bone_idx[side + "_Foot_a"]
		var thigh := skeleton.get_bone_global_pose(leg)
		var axis := skeleton.get_bone_global_pose(foot).origin - thigh.origin
		var target: Vector3 = feet[k].origin - thigh.origin
		thigh.basis = Basis(Quaternion(axis.normalized(), target.normalized())) * thigh.basis
		skeleton.set_bone_global_pose(leg, thigh)
		skeleton.set_bone_global_pose(foot, feet[k])


const RUN_STRIDES := {"run": 2.65, "runBack": 1.76, "runLeft": 2.56, "runRight": 1.98}

# First harmonic of left-minus-right ankle height in the source cycles.
const SWING_PHASE := {"walk": 0.400, "walkBack": -0.009, "walkLeft": 0.294, "walkRight": 0.291,
	"run": 0.540, "runBack": -0.856, "runLeft": 0.297, "runRight": 0.143}
var _hip_x := 0.0
var _hold_x := 0.0

## 0.4.169 八向 2D 同步相位混合（站姿走/跑，地面）。blend_lat_w：侧向片段权重 0..1。
const DIR_BLEND_CLIPS := ["walk", "walkBack", "walkLeft", "walkRight", "run", "runBack", "runLeft", "runRight"]
const DIR_EASE := 0.10
var blend_primary: String = ""
var blend_secondary: String = ""
var blend_lat_w: float = 0.0
var effective_stride: float = 0.0
var blend_secondary_u: float = 0.0
var _phase_reference := ""


## 返回 [long_clip, lat_clip, lat_w]；不适用时返回空数组。
func directional_blend(fwd: float, side: float, mag: float, airborne: bool, sprint: bool) -> Array:
	if mode != "stand" or airborne or mag <= 0.07 or dance_override != "" or swim_clip_name != "":
		return []
	var af := absf(fwd)
	var as_ := absf(side)
	if af + as_ < 1e-4:
		return []
	var run := sprint and clips.has("run")
	var lon := ("run" if run else "walk") if fwd >= 0.0 else ("runBack" if run and clips.has("runBack") else "walkBack")
	var lat := ("runRight" if side >= 0.0 else "runLeft") if run else ("walkRight" if side >= 0.0 else "walkLeft")
	if not clips.has(lat):
		lat = "walkRight" if side >= 0.0 else "walkLeft"
	if not clips.has(lon) or not clips.has(lat):
		return []
	var ang := atan2(as_, af) / (PI * 0.5)
	# Keep intermediate travel angles true to the stick. Ease only near
	# the axes, with zero slope at clip sign changes.
	var edge := minf(ang, 1. - ang)
	var t := minf(1., edge / DIR_EASE)
	var eased := edge * t * (2. - t)
	var w := eased if ang < .5 else 1. - eased
	return [lon, lat, w]


# Only sleeping clones may coalesce ticks. Never carry idle time into interaction.
var idle_throttle := false:
	set(value):
		if idle_throttle != value:
			_pose_delta = 0.0
			_pose_frame = -1
		idle_throttle = value
var pair_render_pose := false
var pose_interval := 0.0
var pose_paused := false
var _pose_frame := -1
var _pose_delta := 0.0


func apply_pose(fwd: float, side: float, mag: float, airborne: bool, sprint: bool, delta: float, speed_mps: float = 1.65) -> void:
	# 多个追帧物理步只采样一次。显式摆姿（非物理步）仍立即执行。
	if idle_throttle and Engine.is_in_physics_frame():
		if pose_paused:
			_pose_delta = 0.0
			return
		_pose_delta += delta
		var frame := Engine.get_process_frames()
		if frame == _pose_frame or _pose_delta + 1e-6 < pose_interval:
			return
		_pose_frame = frame
		delta = _pose_delta
		_pose_delta = 0.0
	var perf_start := Time.get_ticks_usec() if PerfMetrics.enabled else -1
	if face_expression:
		face_expression.restore_feet()
	if frozen:
		if secondary and secondary.has_method("update"):
			secondary.set("corpse_mode", true)
			secondary.update(delta, false)
		if face_expression and face_expression.has_method("update"):
			face_expression.set("hand_locked", true)
			face_expression.update(delta)
		if perf_start >= 0:
			PerfMetrics.finish_timing("soft_loco", perf_start)
		return
	if skeleton == null or clips.is_empty():
		if perf_start >= 0:
			PerfMetrics.finish_timing("soft_loco", perf_start)
		return
	var swimming := swim_clip_name != ""
	if swimming:
		airborne = false
	var clip_name := swim_clip_name if swimming else pick_clip(fwd, side, mag, airborne, sprint)
	var dir_blend: Array = [] if swimming else directional_blend(fwd, side, mag, airborne, sprint)
	var lat_w := 0.0
	if not dir_blend.is_empty():
		lat_w = float(dir_blend[2])
		clip_name = str(dir_blend[1]) if lat_w > 0.5 else str(dir_blend[0])
	blend_lat_w = lat_w
	blend_primary = str(dir_blend[0]) if not dir_blend.is_empty() else clip_name
	blend_secondary = str(dir_blend[1]) if not dir_blend.is_empty() else ""
	# Change coordinates without changing the swing clock when crossing
	# pure strafe, or changing gait (e.g. entering ADS mid-sprint).
	var reference := blend_primary if not dir_blend.is_empty() else ""
	if reference != "" and _phase_reference != "" and reference != _phase_reference:
		phase += (float(SWING_PHASE[_phase_reference]) - float(SWING_PHASE[reference])) / TAU
	_phase_reference = reference
	var clip: Dictionary = clips.get(clip_name, {})
	var dance := dance_override != "" and clip_name.begins_with("dance")
	var active := swimming or dance or airborne or mag > 0.07
	var clip_changed := last_clip_name != "" and clip_name != last_clip_name
	var stopped := loco_was_moving and not active
	if clip_changed and clip_name in DIR_BLEND_CLIPS and last_clip_name in DIR_BLEND_CLIPS:
		# Keep the original crossfade source when passing the 45-degree boundary.
		clip_changed = clip_name.begins_with("run") != last_clip_name.begins_with("run")
	if (stopped or clip_changed) and not last_soft_q.is_empty():
		_capture_loco_hold()
		if stopped:
			loco_settle = 0.0
			clip_blend = 1.0
		else:
			clip_blend = 0.0
	if active:
		loco_settle = 1.0
	current_clip = clip_name

	# Phase advance (mirrors soft-skeleton tickLocomotion).
	if dance or swimming:
		var dur: float = float(clip.get("dur", 4.0))
		phase += delta / maxf(0.8, dur)
	elif airborne:
		# Approximate jump phase from air time handled by caller via mag; keep climbing phase.
		phase = clampf(phase + delta * 0.4, 0.0, 0.999)
		if not was_air:
			phase = 0.28
	else:
		if was_air:
			phase = 0.0
		if mag > 0.05:
			var stride: float = float(clip.get("stride", 1.45))
			if mode == "prone":
				stride = float(clip.get("stride", 0.55))
			elif mode == "crouch":
				stride = float(clip.get("stride", 0.72))
			if not dir_blend.is_empty():
				var lon_stride := float(clips[str(dir_blend[0])].get("stride", stride))
				var lat_stride := float(clips[str(dir_blend[1])].get("stride", stride))
				stride = lerpf(lon_stride, lat_stride, lat_w)
			effective_stride = stride
			# speed_mps = 实际水平速度（米/秒），不要再乘输入幅度，否则加速阶段会滑步。
			var dist := maxf(0.0, speed_mps) * delta
			phase += dist / maxf(0.28, stride)
		elif loco_settle >= 1.0:
			var idle_slow := 2.4 if clip_name == "standIdle" else 1.0
			phase += delta / maxf(0.8, float(clip.get("dur", 4.0)) * idle_slow)
	was_air = airborne

	var stance_name := ""
	if not airborne and not dance and not swimming:
		if mode == "crouch":
			stance_name = "crouchIdle"
		elif mode == "prone":
			stance_name = "proneIdle"
		else:
			stance_name = "standIdle"

	var loop := clip_name != "jump"
	var u: float = fposmod(phase, 1.0) if loop else clampf(phase, 0.0, 0.999)
	var move: Variant = null
	if not dir_blend.is_empty():
		# phase 始终是纵向片段的时间轴；侧向片段按摆腿相位对齐后采样。
		var lon_move: Dictionary = sample_clip(clips[str(dir_blend[0])], u, true)
		move = lon_move if lat_w <= 0.0 else _blend_directional(lon_move, dir_blend, lat_w, u)
	elif not clip.is_empty():
		move = sample_clip(clip, u, loop)
	var rest_s: Variant = null
	if stance_name != "" and clips.has(stance_name):
		rest_s = sample_clip(clips[stance_name], u, true)

	if clips.has("standIdle"):
		var still = sample_clip(clips["standIdle"], 0.0, true)
		if move != null and clip_name == "standIdle":
			_dampen_toward(move, still, STAND_IDLE_MOTION, false)
		if rest_s != null and stance_name == "standIdle":
			_dampen_toward(rest_s, still, STAND_IDLE_MOTION, false)
	if move != null and rest_s != null and mode == "crouch" and clip_name != "crouchIdle":
		_dampen_toward(move, rest_s, CROUCH_ARM_MOTION, true)

	var k: float = smoothstep(0.04, 0.22, clampf(mag, 0.0, 1.0))
	var t_blend: float = 0.0
	if move != null and rest_s != null and clip_name != stance_name:
		t_blend = k
	elif move != null:
		t_blend = 1.0
	elif rest_s != null:
		t_blend = 1.0

	var names: Dictionary = {}
	if move != null:
		for n in move["poseQ"].keys():
			names[n] = true
	if rest_s != null:
		for n in rest_s["poseQ"].keys():
			names[n] = true

	var final_q: Dictionary = {}
	for name in names.keys():
		var q_move = move["poseQ"].get(name) if move != null else null
		var q_rest = rest_s["poseQ"].get(name) if rest_s != null else null
		if q_move != null and q_rest != null and t_blend < 1.0:
			var a: Quaternion = q_rest
			var b: Quaternion = q_move
			if a.dot(b) < 0.0:
				b = Quaternion(-b.x, -b.y, -b.z, -b.w)
			final_q[name] = a.slerp(b, t_blend)
		elif q_move != null:
			final_q[name] = q_move
		elif q_rest != null:
			final_q[name] = q_rest

	# Jump has no neck track. Blend both ways through soft-rig rest.
	if not final_q.has("C_Neck_a"):
		final_q["C_Neck_a"] = Quaternion.IDENTITY
	if clip_name == "standIdle":
		_nudge_idle_upright(final_q)

	var hip_y0: float = float(rest_s["hipY"]) if rest_s != null else 0.0
	var hip_y1: float = float(move["hipY"]) if move != null else hip_y0
	var hip_y: float = hip_y0 + (hip_y1 - hip_y0) * t_blend
	if mode == "crouch":
		hip_y += 0.04
	if airborne or clip_name == "jump":
		hip_y *= 0.18

	if swimming:
		final_q["C_Hip_a"] = Quaternion(Vector3.RIGHT, -swim_pitch) * final_q["C_Hip_a"]

	var free_limbs: bool = not pair_render_pose and not swimming and not weapon_ik and not idle_locked and navel_t < 0 and not dance and (not face_expression or not face_expression.gesture_preview)
	var shift := 0.0
	if free_limbs and SWING_PHASE.has(clip_name):
		var swing := TAU * u + float(SWING_PHASE[clip_name])
		if not dir_blend.is_empty():
			swing = TAU * u + float(SWING_PHASE[str(dir_blend[0])])
		shift = -cos(swing) * (0.008 if clip_name.begins_with("run") else 0.013) * k
	var wrist_weight := 0. if clip.get("bones", {}).has("L_Hand_a") else 1.
	if not dir_blend.is_empty():
		wrist_weight = lat_w if clips[blend_primary].bones.has("L_Hand_a") else 1.
	if free_limbs and wrist_weight > 0. and (not face_expression or face_expression.pose_for_side("both") == "relax"):
		for prefix in ["L_", "R_"]:
			var wrist := Quaternion(Vector3.RIGHT, 0.036 if mode == "prone" else 0.067)
			var base: Quaternion = final_q.get(prefix + "Hand_a", wrist)
			final_q[prefix + "Hand_a"] = base.slerp(wrist, k * wrist_weight)

	# Crossfade last evaluated pose → target (loco→idle 0.5s; other clip changes 0.5s).
	var blend_u := 1.0
	if clip_blend < 1.0:
		clip_blend = minf(1.0, clip_blend + delta / CLIP_BLEND_DUR)
		blend_u = clip_blend * clip_blend * (3.0 - 2.0 * clip_blend)
	elif not active and loco_settle < 1.0:
		loco_settle = minf(1.0, loco_settle + delta / LOCO_STOP_DUR)
		blend_u = loco_settle * loco_settle * (3.0 - 2.0 * loco_settle)
	if blend_u < 1.0 and not hold_q.is_empty():
		hip_y = _apply_loco_settle(final_q, hip_y, blend_u)

	_hip_x = lerpf(_hold_x, shift, blend_u) if free_limbs else 0.0

	# Reset loco bones to rest (incl. scale), then apply — prevents dirty scale from breath.
	# 持枪时也先写完整走跑姿势（含肩/臂），再由 player_controller 在同一物理帧
	# 调用 weapon_system.apply_ik_after_loco：这样锁骨每帧都从解剖/走跑底姿势出发，
	# 不再把上一帧 IK 的肩旋转累积进去（那会把肩膀拧变形）。
	# weapon_ik 仍作为标志位保留，供外部查询。
	for name in bone_idx.keys():
		var i: int = bone_idx[name]
		skeleton.set_bone_pose_rotation(i, rest_local_q[name])
		skeleton.set_bone_pose_position(i, rest_origin[name])
		skeleton.set_bone_pose_scale(i, rest_scale.get(name, Vector3.ONE))

	for name in final_q.keys():
		if not bone_idx.has(name):
			continue
		var soft_q: Quaternion = final_q[name]
		var pose_q := _soft_to_godot_pose(name, soft_q)
		skeleton.set_bone_pose_rotation(bone_idx[name], pose_q)

	if bone_idx.has("C_Hip_a"):
		var hip_i: int = bone_idx["C_Hip_a"]
		var o: Vector3 = rest_origin["C_Hip_a"]
		# hipY is character-space Y offset (same as web poseOff.y)
		skeleton.set_bone_pose_position(hip_i, o + Vector3(0.0, hip_y, 0.0))

	last_soft_q.clear()
	for name in final_q.keys():
		last_soft_q[name] = final_q[name]
	last_hip_y = hip_y
	last_clip_name = clip_name
	loco_was_moving = active

	if not swimming:
		_apply_navel_pose()

	# Secondary: hair Verlet + blink + full breath (after loco pose)
	if secondary != null:
		var free: bool = not pair_render_pose and not swimming and IDLE_BODY and secondary.cheek_weld <= 0.01 and not idle_locked and not weapon_ik and navel_t < 0 and not dance
		var idle := free and mode == "stand" and clip_name == "standIdle" and not airborne and mag < 0.01 and not sprint
		_update_balance(delta, idle)
		# Release the visible lean across clip changes even when idle ownership ends.
		_visual_balance = move_toward(_visual_balance, balance, 5.0*delta) if free else 0.0
		if _visual_balance != 0 or _hip_x != 0:
			_apply_balance(_hip_x, _visual_balance)
		# Keep breathing out of hold_q so the last exhale cannot mask an inhale.
		if free and free_limbs and secondary.breath_enabled:
			var release: float = 0.016 * (1.0 - secondary.breath_in)
			for shoulder in ["L_Shoulder_a", "R_Shoulder_a"]:
				var q := Quaternion(Vector3.BACK, -release if shoulder == "L_Shoulder_a" else release)
				skeleton.set_bone_pose_rotation(bone_idx[shoulder], _soft_to_godot_pose(shoulder, q))
		secondary.update(delta, sprint, free)
		if not swimming:
			motion.apply(skeleton, bone_idx, delta, face_expression != null and face_expression._foot != "relax")
		if face_expression:
			face_expression.relaxed_motion = idle
	# FaceExpression after SoftSecondary; navel pose owns the right hand while active.
	if face_expression != null and face_expression.has_method("update"):
		face_expression.set("hand_locked", swimming)
		face_expression.set("right_locked", navel_t >= 0.0)
		face_expression.update(delta, sprint)
		if face_expression.hand_wave != Vector2.ZERO:
			for hand_index in 2:
				var i: int = bone_idx.L_Hand_a if hand_index == 0 else bone_idx.R_Hand_a
				var angle: float = 0.005 * face_expression.hand_wave[hand_index] + 0.003 * (secondary.breath_in - 0.5)
				skeleton.set_bone_pose_rotation(i, skeleton.get_bone_pose_rotation(i) * Quaternion(Vector3.RIGHT, angle))
	if perf_start >= 0:
		PerfMetrics.finish_timing("soft_loco", perf_start)


# ------------------------------------------------------------------ 插肚脐（网页 pose "navelPoke"）
## 网页 soft-skeleton setPose("navelPoke") + applyNavelFingerInsert：右手食指从肚脐前 ~5cm（park）
## 插到 ~5cm 深（ins），只用肩 / 肘 / 腕 / 指根 FK；手势 "point"（中 / 无名 / 小指弯曲）。
const NAVEL_PARK := {
	"R_Shoulder_a": Vector3(-0.232, 0.327, -0.098),
	"R_UpperArm_a": Vector3(-1.12, -0.726, 0.367),
	"R_Forearm_a": Vector3(1.07, -0.431, 0.617),
	"R_Hand_a": Vector3(1.096, -0.72, 0.438),
	"R_Index_a": Vector3(0.413, -0.363, -0.009),
}
const NAVEL_INS := {
	"R_Shoulder_a": Vector3(-0.232, 0.328, -0.108),
	"R_UpperArm_a": Vector3(-0.989, -0.732, 0.443),
	"R_Forearm_a": Vector3(1.415, -0.438, 0.791),
	"R_Hand_a": Vector3(0.792, -0.614, 0.244),
	"R_Index_a": Vector3(0.306, -0.281, -0.044),
}
const NAVEL_TORSO := ["C_Spine_a", "C_Spine_b", "C_Spine_c", "C_Spine_d"]
const NAVEL_HEAD := {"C_Neck_a": Vector3(0.2, 0.03, 0.0), "C_Head_a": Vector3(0.14, 0.05, 0.0)}
## 插入量 0..1（< 0 = 关闭姿势）与搅动偏移（网页 stirX / stirY）
var navel_t: float = -1.0
var navel_stir: Vector2 = Vector2.ZERO
var _navel_was_on: bool = false
var _point_q: Dictionary = {}  # bone → soft-space quat（右手 point 手势）


## 纵向片段在纵向时间轴 u 上采样；侧向片段按其 SWING_PHASE 对齐到同一摆腿相位后采样，再按 lat_w 球面插值。
func _blend_directional(lon_move: Dictionary, dir_blend: Array, lat_w: float, u: float) -> Dictionary:
	var lon := str(dir_blend[0])
	var lat := str(dir_blend[1])
	var base: Dictionary = lon_move
	var u_lat := fposmod(u + (float(SWING_PHASE.get(lon, 0.0)) - float(SWING_PHASE.get(lat, 0.0))) / TAU, 1.0)
	blend_secondary_u = u_lat
	var lat_move: Dictionary = sample_clip(clips[lat], u_lat, true)
	var out_q: Dictionary = {}
	var a_q: Dictionary = base["poseQ"]
	var b_q: Dictionary = lat_move["poseQ"]
	var keys: Dictionary = {}
	for n in a_q.keys():
		keys[n] = true
	for n in b_q.keys():
		keys[n] = true
	for n in keys.keys():
		var qa = a_q.get(n)
		var qb = b_q.get(n)
		if qa == null:
			# 片段缺失的轨道（如侧向片段没有手腕/颈部）回到软骨架中性。
			qa = Quaternion.IDENTITY
		if qb == null:
			qb = Quaternion.IDENTITY
		var a: Quaternion = qa
		var b: Quaternion = qb
		if a.dot(b) < 0.0:
			b = Quaternion(-b.x, -b.y, -b.z, -b.w)
		out_q[n] = a.slerp(b, lat_w).normalized()
	_orient_stride(a_q, b_q, out_q, lon, lat, lat_w)
	return {"hipY": lerpf(float(base["hipY"]), float(lat_move["hipY"]), lat_w), "poseQ": out_q}


# Soft-space ankle vector measured from the hip, before secondary motion.
func _ankle(q: Dictionary, leg: String, knee: String, foot: String) -> Vector3:
	return q.C_Hip_a * ((rest_pos[leg] - rest_pos.C_Hip_a) + q[leg] * (
		(rest_pos[knee] - rest_pos[leg]) + q[knee] * (rest_pos[foot] - rest_pos[knee])))


func _orient_stride(a: Dictionary, b: Dictionary, pose: Dictionary, lon: String, lat: String, w: float) -> void:
	# The lateral clips' planted ankles actually travel mostly along Z.
	# Rotate both trajectories into the travel plane BEFORE interpolating
	# them, so back-diagonal strides don't cancel. Retain segment lengths.
	var side := 1. if lat.ends_with("Left") else -1.
	var back := lon.ends_with("Back")
	var running := lon.begins_with("run")
	var angle := side * (PI * .5) * w
	var long_rot := Basis(Vector3.UP, -angle if back else angle)
	# atan2(|dx|, |dz|) of the low-ankle travel on the lateral clips.
	var source_yaw := .216 if running else .99
	var lat_rot := Basis(Vector3.UP, (PI * side - angle if back else angle) - side * source_yaw)
	var turn := Quaternion(Vector3.UP, angle * (.56 if running else .25))
	var hip: Quaternion = pose.C_Hip_a
	var pelvis := turn * hip
	pose.C_Hip_a = pelvis
	# Distribute the counter-turn. Chest, arms and aim keep the sampled frame.
	var spine: Quaternion = hip * pose.C_Spine_a
	var waist := turn.slerp(Quaternion.IDENTITY, .5) * spine
	pose.C_Spine_a = pelvis.inverse() * waist
	pose.C_Spine_b = waist.inverse() * spine * pose.C_Spine_b
	for prefix in ["L_", "R_"]:
		var leg: String = prefix + "UpperLeg_a"
		var knee: String = prefix + "Foreleg_a"
		var foot: String = prefix + "Foot_a"
		var pivot: Vector3 = rest_pos[leg] - rest_pos.C_Hip_a
		var x := long_rot * (_ankle(a, leg, knee, foot) - pivot)
		var y := lat_rot * (_ankle(b, leg, knee, foot) - pivot)
		var target := x.lerp(y, w) + (turn * pivot - pelvis * pivot)
		var axis := _ankle(pose, leg, knee, foot) - pelvis * pivot
		var adjust := Quaternion(axis.normalized(), target.normalized())
		# Preserve sole pitch and roll while steering the thigh.
		var shin: Quaternion = pelvis * pose[leg] * pose[knee]
		pose[foot] = ((adjust * shin).inverse() * shin * pose[foot]).normalized()
		pose[leg] = (pelvis.inverse() * adjust * pelvis * pose[leg]).normalized()


func _set_soft_any(name: String, soft_q: Quaternion) -> void:
	var i := skeleton.find_bone(name)
	if i < 0:
		return
	var rest_q: Quaternion = rest_local_q.get(name, Quaternion.IDENTITY)
	var parent := skeleton.get_bone_parent(i)
	var rest_w_p := Quaternion.IDENTITY
	if parent >= 0:
		rest_w_p = rest_world_q.get(skeleton.get_bone_name(parent), Quaternion.IDENTITY)
	skeleton.set_bone_pose_rotation(i, (rest_w_p.inverse() * soft_q * rest_w_p) * rest_q)


func _reset_bone(name: String) -> void:
	var i := skeleton.find_bone(name)
	if i >= 0:
		skeleton.set_bone_pose_rotation(i, rest_local_q.get(name, Quaternion.IDENTITY))


func _apply_navel_pose() -> void:
	if navel_t < 0.0:
		if _navel_was_on:
			_navel_was_on = false
			for n in ["C_Head_a", "R_Index_a"] + _point_q.keys():
				_reset_bone(n)
		return
	_navel_was_on = true
	if _point_q.is_empty():
		_point_q = _build_point_gesture()
	var k := clampf(navel_t, 0.0, 1.0)
	# 网页 navelPoke 其余骨骼为静止姿势：躯干摆正，手臂相对肚脐的位置才与网页一致
	for n in NAVEL_TORSO:
		_set_soft_any(n, Quaternion.IDENTITY)
	for n in NAVEL_HEAD.keys():
		var e: Vector3 = NAVEL_HEAD[n]
		_set_soft_any(n, _quat_from_euler_xyz(e.x, e.y, e.z))
	for n in NAVEL_PARK.keys():
		var a: Vector3 = NAVEL_PARK[n]
		var b: Vector3 = NAVEL_INS[n]
		var q := _quat_from_euler_xyz(a.x, a.y, a.z).slerp(_quat_from_euler_xyz(b.x, b.y, b.z), k)
		if navel_stir.length() > 1e-5:
			var sx := navel_stir.x
			var sy := navel_stir.y
			if n == "R_Forearm_a":
				q = q * _quat_from_euler_xyz(sy * 5.5, sx * 4.2, 0.0)
			elif n == "R_Hand_a":
				q = q * _quat_from_euler_xyz(sy * 9.5, sx * 7.5, sx * 2.2)
			elif n == "R_Index_a":
				q = q * _quat_from_euler_xyz(sy * 3.5, sx * 2.8, 0.0)
		_set_soft_any(n, q * (_point_q.get(n, Quaternion.IDENTITY) as Quaternion))
	for n in _point_q.keys():
		if not NAVEL_PARK.has(n):
			_set_soft_any(n, _point_q[n])


## 网页 initHandAxes + setHandGesture("point")：用左手静止骨位算弯曲轴，再镜像到右手 (x, -y, -z, w)。
func _build_point_gesture() -> Dictionary:
	var out := {}
	var rp := func(n: String) -> Vector3:
		return rest_pos.get(n, Vector3.ZERO)
	if not (rest_pos.has("L_Hand_a") and rest_pos.has("L_Middle_a") and rest_pos.has("L_Index_a") and rest_pos.has("L_Pinky_a")):
		return out
	var f: Vector3 = ((rp.call("L_Middle_a") as Vector3) - rp.call("L_Hand_a")).normalized()
	var t: Vector3 = (rp.call("L_Index_a") as Vector3) - rp.call("L_Pinky_a")
	var palm := f.cross(t).normalized()
	if palm.x > 0.0:
		palm = -palm
	var curls := {"Index": 0.0, "Middle": 1.0, "Ring": 1.05, "Pinky": 1.1}
	var spread_g := 0.02
	for d in curls.keys():
		var curl: float = curls[d]
		var spread := spread_g if d == "Index" else (-spread_g * 0.9 if d == "Middle" else (-spread_g * 0.12 if d == "Pinky" else 0.0))
		var joints := [["a", 0.1 if curl == 0.0 else 1.32 * curl, spread], ["b", 0.14 if curl == 0.0 else 1.62 * curl, spread * 0.1], ["c", 0.08 if curl == 0.0 else 1.18 * curl, 0.0]]
		for j in joints:
			var nm := "L_%s_%s" % [d, j[0]]
			var bi := skeleton.find_bone(nm)
			if bi < 0:
				continue
			var child := -1
			for c in skeleton.get_bone_children(bi):
				child = c
				break
			var v: Vector3
			if child >= 0:
				v = (rp.call(skeleton.get_bone_name(child)) as Vector3) - rp.call(nm)
			else:
				var par := skeleton.get_bone_parent(bi)
				v = (rp.call(nm) as Vector3) - rp.call(skeleton.get_bone_name(par))
			if v.length_squared() < 1e-10:
				continue
			var curl_ax := v.normalized().cross(palm)
			if curl_ax.length_squared() < 1e-10:
				continue
			curl_ax = curl_ax.normalized()
			var q := Quaternion.IDENTITY
			if absf(float(j[1])) > 0.001:
				q = q * Quaternion(curl_ax, float(j[1]))
			if absf(float(j[2])) > 0.001:
				q = q * Quaternion(palm, float(j[2]))
			out["%s_%s" % [d, j[0]]] = q
	# 拇指（point：flip 0.68，a/b/c 欧拉）
	var th := {"Thumb_a": [Vector3(-0.28, 0.24, 0.1), 0.68], "Thumb_b": [Vector3(0.82, 0.08, 0.0), 0.0], "Thumb_c": [Vector3(0.66, 0.0, 0.0), 0.0]}
	for sfx in th.keys():
		var e: Vector3 = th[sfx][0]
		var flip: float = th[sfx][1]
		var q2 := Quaternion.IDENTITY
		if flip > 0.001:
			q2 = q2 * Quaternion(f, flip)
		q2 = q2 * _quat_from_euler_xyz(e.x, e.y, e.z)
		out[sfx] = q2
	var r := {}
	for sfx in out.keys():
		var q3: Quaternion = out[sfx]
		if skeleton.find_bone("R_" + sfx) >= 0:
			r["R_" + sfx] = Quaternion(q3.x, -q3.y, -q3.z, q3.w)
	return r


func _capture_loco_hold() -> void:
	hold_q.clear()
	for name in last_soft_q.keys():
		hold_q[name] = last_soft_q[name]
	hold_hip_y = last_hip_y
	_hold_x = _hip_x


func _apply_loco_settle(pose_q: Dictionary, hip_y: float, u: float) -> float:
	for name in pose_q.keys():
		if not hold_q.has(name):
			continue
		var a: Quaternion = hold_q[name]
		var b: Quaternion = pose_q[name]
		if a.dot(b) < 0.0:
			b = Quaternion(-b.x, -b.y, -b.z, -b.w)
		pose_q[name] = a.slerp(b, u)
	return lerpf(hold_hip_y, hip_y, u)


func _reset_blend_for_debug() -> void:
	_phase_reference = ""
	loco_was_moving = false
	loco_settle = 1.0
	clip_blend = 1.0
	hold_q.clear()
	last_soft_q.clear()
	last_hip_y = 0.0
	last_clip_name = ""


func _update_breath(delta: float, sprint: bool) -> void:
	var boost := 0.35 if sprint else 0.0
	var freq := (0.72 + 0.55) * (1.0 + boost * 0.5)
	breath_t += delta * freq
	var follow := 1.0 - exp(-10.0 * delta)
	if not breath_enabled:
		breath_in = lerpf(breath_in, 0.0, follow)
		breath_chest = lerpf(breath_chest, 0.0, follow)
		return
	var wave := _breath_wave(breath_t)
	breath_in = lerpf(breath_in, wave, follow)
	breath_chest = lerpf(breath_chest, _breath_wave(breath_t - 0.72), 1.0 - exp(-8.0 * delta))


func _breath_wave(t: float) -> float:
	var p := fposmod(t, 1.0)
	if p < 0.44:
		if p < 0.2:
			var u := p / 0.2
			return u * u * (3.0 - 2.0 * u)
		return 1.0
	var u2 := (p - 0.44) / 0.56
	return 1.0 - u2 * u2 * (3.0 - 2.0 * u2)


## Sample standIdle after upright correction; returns soft quats for arm bones.
func debug_sample_idle_arms() -> Dictionary:
	if not clips.has("standIdle"):
		return {"ok": false}
	phase = 0.0
	mode = "stand"
	dance_override = ""
	_reset_blend_for_debug()
	apply_pose(0.0, 0.0, 0.0, false, false, 0.016, 1.65)
	var out := {"ok": true, "clip": current_clip, "arms": {}}
	for name in ["L_UpperArm_a", "R_UpperArm_a", "L_Forearm_a", "R_Forearm_a"]:
		if not bone_idx.has(name):
			continue
		var i: int = bone_idx[name]
		var q := skeleton.get_bone_pose_rotation(i)
		var rest_q: Quaternion = rest_local_q[name]
		var delta_q := rest_q.inverse() * q
		out["arms"][name] = {
			"pose": [q.x, q.y, q.z, q.w],
			"delta_angle": 2.0 * acos(clampf(absf(delta_q.w), 0.0, 1.0)),
		}
	# Also report soft-space upper-arm z pull via rest child direction
	for arm_child in [["L_UpperArm_a", "L_Forearm_a"], ["R_UpperArm_a", "R_Forearm_a"]]:
		var arm: String = arm_child[0]
		var child: String = arm_child[1]
		if not rest_pos.has(arm) or not rest_pos.has(child) or not bone_idx.has(arm):
			continue
		var from: Vector3 = (rest_pos[child] as Vector3) - (rest_pos[arm] as Vector3)
		if from.length_squared() < 1e-8:
			continue
		from = from.normalized()
		# Reconstruct soft_q from godot pose: soft = R_wp * pose * rest^{-1} * R_wp^{-1}
		var pose_q := skeleton.get_bone_pose_rotation(bone_idx[arm])
		var rest_q2: Quaternion = rest_local_q[arm]
		var i2: int = bone_idx[arm]
		var parent := skeleton.get_bone_parent(i2)
		var rest_w_p := Quaternion.IDENTITY
		if parent >= 0:
			rest_w_p = rest_world_q.get(skeleton.get_bone_name(parent), Quaternion.IDENTITY)
		var soft_q := rest_w_p * pose_q * rest_q2.inverse() * rest_w_p.inverse()
		var to := soft_q * from
		out["arms"][arm]["child_dir_z"] = to.z
	return out


## Apply one walk frame for headless validation; returns diagnostic dict.
func debug_sample_walk() -> Dictionary:
	if not clips.has("walk"):
		return {"ok": false}
	phase = 0.25
	mode = "stand"
	dance_override = ""
	_reset_blend_for_debug()
	apply_pose(1.0, 0.0, 1.0, false, false, 0.016, 1.65)
	var out := {"ok": true, "clip": current_clip, "bones": {}}
	for name in ["C_Hip_a", "L_UpperLeg_a", "R_UpperLeg_a", "L_Foreleg_a", "C_Spine_c"]:
		if not bone_idx.has(name):
			continue
		var i: int = bone_idx[name]
		var q := skeleton.get_bone_pose_rotation(i)
		var rest_q: Quaternion = rest_local_q[name]
		var delta_q := rest_q.inverse() * q
		out["bones"][name] = {
			"pose": [q.x, q.y, q.z, q.w],
			"delta_angle": 2.0 * acos(clampf(absf(delta_q.w), 0.0, 1.0)),
		}
	if secondary != null:
		out["secondary"] = secondary.debug_snapshot()
	return out


## Sample walkLeft / walkRight at the same phase (Mixamo strafe clips already in loco-clips.json).
func debug_sample_strafe() -> Dictionary:
	var out := {"ok": false, "left": "", "right": "", "distinct": false, "hip_ang": 0.0}
	if not clips.has("walkLeft") or not clips.has("walkRight"):
		return out
	if pick_clip(0.0, -1.0, 1.0, false, false) != "walkLeft":
		return out
	if pick_clip(0.0, 1.0, 1.0, false, false) != "walkRight":
		return out
	mode = "stand"
	dance_override = ""
	phase = 0.28
	_reset_blend_for_debug()
	apply_pose(0.0, -1.0, 1.0, false, false, 0.016, 1.06)
	out["left"] = current_clip
	var left: Dictionary = {}
	for name in ["C_Hip_a", "L_UpperLeg_a", "R_UpperLeg_a", "C_Spine_c"]:
		if not bone_idx.has(name):
			continue
		var q := skeleton.get_bone_pose_rotation(bone_idx[name])
		left[name] = [q.x, q.y, q.z, q.w]
	out["left_bones"] = left
	phase = 0.28
	_reset_blend_for_debug()
	apply_pose(0.0, 1.0, 1.0, false, false, 0.016, 1.06)
	out["right"] = current_clip
	var right: Dictionary = {}
	for name in ["C_Hip_a", "L_UpperLeg_a", "R_UpperLeg_a", "C_Spine_c"]:
		if not bone_idx.has(name):
			continue
		var q := skeleton.get_bone_pose_rotation(bone_idx[name])
		right[name] = [q.x, q.y, q.z, q.w]
	out["right_bones"] = right
	var hip_ang := 0.0
	if left.has("C_Hip_a") and right.has("C_Hip_a"):
		var a: Array = left["C_Hip_a"]
		var b: Array = right["C_Hip_a"]
		var qa := Quaternion(a[0], a[1], a[2], a[3])
		var qb := Quaternion(b[0], b[1], b[2], b[3])
		var d := qa.inverse() * qb
		hip_ang = 2.0 * acos(clampf(absf(d.w), 0.0, 1.0))
	out["hip_ang"] = hip_ang
	var distinct := hip_ang > 0.08
	if left.has("L_UpperLeg_a") and right.has("L_UpperLeg_a"):
		var la: Array = left["L_UpperLeg_a"]
		var ra: Array = right["L_UpperLeg_a"]
		var ql := Quaternion(la[0], la[1], la[2], la[3])
		var qr := Quaternion(ra[0], ra[1], ra[2], ra[3])
		var ld := ql.inverse() * qr
		distinct = distinct or (2.0 * acos(clampf(absf(ld.w), 0.0, 1.0)) > 0.08)
	out["distinct"] = distinct
	out["ok"] = out["left"] == "walkLeft" and out["right"] == "walkRight" and distinct
	out["run_left"] = pick_clip(0.0, -1.0, 1.0, false, true)
	out["run_right"] = pick_clip(0.0, 1.0, 1.0, false, true)
	out["crouch_left"] = ""
	out["crouch_right"] = ""
	var prev := mode
	mode = "crouch"
	out["crouch_left"] = pick_clip(0.0, -1.0, 1.0, false, false)
	out["crouch_right"] = pick_clip(0.0, 1.0, 1.0, false, false)
	mode = prev
	return out


## Walk mid-swing then release: first idle frame stays near walk; 0.5s later near idle.
func debug_sample_stop_blend() -> Dictionary:
	if not clips.has("walk") or not bone_idx.has("L_UpperArm_a"):
		return {"ok": false}
	_reset_blend_for_debug()
	phase = 0.25
	mode = "stand"
	dance_override = ""
	apply_pose(1.0, 0.0, 1.0, false, false, 0.016, 1.65)
	var arm_i: int = bone_idx["L_UpperArm_a"]
	var walk_q := skeleton.get_bone_pose_rotation(arm_i)
	apply_pose(0.0, 0.0, 0.0, false, false, 0.016, 1.65)
	var first_q := skeleton.get_bone_pose_rotation(arm_i)
	var first_from_walk := walk_q.inverse() * first_q
	var first_ang := 2.0 * acos(clampf(absf(first_from_walk.w), 0.0, 1.0))
	var tsec := 0.016
	while tsec < LOCO_STOP_DUR + 0.02:
		apply_pose(0.0, 0.0, 0.0, false, false, 0.016, 1.65)
		tsec += 0.016
	var end_q := skeleton.get_bone_pose_rotation(arm_i)
	var end_from_walk := walk_q.inverse() * end_q
	var end_ang := 2.0 * acos(clampf(absf(end_from_walk.w), 0.0, 1.0))
	return {
		"ok": true,
		"clip": current_clip,
		"first_ang_from_walk": first_ang,
		"end_ang_from_walk": end_ang,
		"settle": loco_settle,
		"dur": LOCO_STOP_DUR,
	}
