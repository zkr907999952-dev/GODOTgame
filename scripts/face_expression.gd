extends RefCounted
class_name FaceExpression
## SoftLoco → SoftSecondary → 表情层。同名形态键共享权重。

## id -> 中文名
const PRESET_LABELS := {
	"neutral": "平静",
	"idle_micro": "待机微表情",
	"smile": "微笑",
	"frown": "皱眉",
	"pain": "疼痛",
	"panic": "惊慌",
	"pant": "喘息",
	"surprise": "惊讶",
	"blink": "眨眼",
}

## 手部姿态
const HAND_LABELS := {
	"relax": "自然",
	"half": "半握",
	"fist": "握拳",
	"open": "张开", "peace": "比耶", "ok": "OK", "like": "点赞",
	"point": "指点", "orchid": "兰花指",
}

# 拇指至小指，分别为弯曲和指根张开比例。
const GESTURES := {
	"peace": [[0.88,0,0,1,1], [0,1.35,-2,0,0]],
	"ok": [[0.76,0.58,0.18,0.12,0.08], [0,0,1,0.85,0.9]],
	"like": [[0,1,1,1,1], [1.3,0,0,0,0]],
	"point": [[0.65,0,1,1,1], [0,0,0,0,0]],
	"orchid": [[0.54,0.14,0.46,0.31,0.08], [0,0.47,0,0.6,1]],
}
const FOOT_LABELS := {"relax":"自然", "point":"踮脚", "flex":"勾脚", "curl":"脚趾蜷缩",
	"spread":"脚趾张开", "invert":"内翻", "evert":"外翻"}
const VISEMES := ["aa","ee","ih","oh","oo","fv","mbp"]
const ROUND_PEAK := 0.60
const VISEME_PEAK := {"aa":0.94, "ee":0.94, "ih":0.81, "oh":ROUND_PEAK, "oo":ROUND_PEAK, "fv":1.0, "mbp":1.0}
# 附加量（提颊、抬上唇、收唇）。唇齿音和闭唇预览只取提颊。
const SPEECH_DETAIL := {
	"aa":Vector3(0.10,0.045,0.012), "ee":Vector3(0.17,0.078,0.018),
	"ih":Vector3(0.12,0.052,0.040), "oh":Vector3(0.025,0,0),
	"oo":Vector3(0.020,0,0), "fv":Vector3(0.14,0,0), "mbp":Vector3(0.11,0,0),
}
# 下颌和嘴角走独立平滑通道，其余键由预设表驱动。
const SMILE_JAW := 0.045
const SMILE_CURVE := 0.88
const EXPRESSIONS := {
	"smile":{"mouthUpperUp":0.10, "cheekSquint":0.65, "eyeSquint":0.24, "browOuterUp":0.15},
	"frown":{"browDown":0.88, "eyeSquint":0.28, "mouthPress":0.32},
	"panic":{"browInnerUp":0.78, "eyeWide":0.66, "mouthUpperUp":0.22, "mouthFunnel":0.16},
	"pain":{"mouthUpperUp":0.18, "browInnerUp":0.86, "browDown":0.55, "eyeSquint":0.8, "cheekSquint":0.53},
	"pant":{"browInnerUp":0.26, "eyeSquint":0.22, "mouthFunnel":0.27},
	"surprise":{"mouthUpperUp":0.12, "browInnerUp":0.9, "browOuterUp":0.86, "eyeWide":0.8, "mouthFunnel":0.32},
}

const SENTENCE := "我是蒂法·洛克哈特，请多指教"
# 毫秒、字序、字音、形态键、峰值。相邻峰之间交叉淡化，逗号和句末回到自然。
const SPEECH := [
	[0,0,"","","",0.0],
	[85,1,"我","wǒ","oo",0.5327], [220,1,"我","wǒ","oh",0.6000],
	[330,2,"是","shì","ih",0.7290], [435,2,"是","shì","ee",0.5198],
	[545,3,"蒂","dì","ih",0.6249], [655,3,"蒂","dì","ee",0.9289],
	[755,4,"法","fǎ","fv",1.0], [915,4,"法","fǎ","aa",0.8958],
	[1090,5,"洛","luò","oo",0.6000], [1220,5,"洛","luò","oh",0.6000],
	[1330,6,"克","kè","ih",0.4976], [1435,6,"克","kè","aa",0.5308],
	[1610,7,"哈","hā","aa",0.9400],
	[1750,8,"特","tè","ih",0.7174], [1855,8,"特","tè","ee",0.4645],
	[1970,8,"，","停顿","",0.0], [2140,8,"，","停顿","",0.0],
	[2250,9,"请","qǐng","ee",0.9068], [2410,9,"请","qǐng","ih",0.7174],
	[2540,10,"多","duō","oo",0.6000], [2680,10,"多","duō","oh",0.6000],
	[2800,11,"指","zhǐ","ih",0.7753],
	[2940,12,"教","jiào","ee",0.8515], [3070,12,"教","jiào","aa",0.9289],
	[3230,12,"教","jiào","oo",0.4224], [3390,12,"","","",0.0],
]

var speech_loop := false
var speech_ms := -1.0
var speech_label := "自然"
var _speech_gain := 1.0
var _speech_frame := 0
var _speech_weights := {}
var _jaw_follow := 0.0
var _accent := 0.0
var _upper_lip := 0.0

var skeleton: Skeleton3D = null
var secondary: RefCounted = null ## SoftSecondary（可选，用于 blink_now / breath_boost）

var enabled: bool = true
var micro_enabled: bool = true
var gesture_preview := false
var relaxed_motion := false
var hand_wave := Vector2.ZERO
var hand_locked: bool = false ## 肚脐/专用动作占用手时为 true

var _preset_id: String = "neutral"
var _strength := 1.0
var _mouth_user := 0.0
var _mouth_external := 0.0
var _mouth_applied := 0.0
var pair_wince := 0.
var pair_gasp := 0.
var pair_response := 0.0
var _curve := 0.0
var _hand_id := "relax"
var right_locked := false
const HANDS := {"relax": Vector2(0.13, 0), "half": Vector2(0.5, 0), "fist": Vector2(1, 0), "open": Vector2(0, 1)}
var _targets := {"L": HANDS.relax, "R": HANDS.relax}
var _hand_ids := {"L":"relax","R":"relax"}
# OK 需要指腹相对，单独混入捏合轴。
var _pinch := {"L":0.0, "R":0.0}
var _pinch_target := {"L":0.0, "R":0.0}
var _fingers := {"L":[], "R":[]}
var _joints := []
var _brows := []
var _bindings := {}
var _manual := {}
var _applied := {}
var _weights := {}
var _foot := "relax"
var _foot_strength := 0.0
var _foot_joints := []
var _foot_base := {}
var _rng := RandomNumberGenerator.new()
var _next := 0.0
var _micro := 0.0
var _aim := 0.0
var _time := 0.0
var _ready := false
var reactions_enabled := true
var attention := 0.0
var curiosity := 0.0
var sensation: RefCounted = null
const State := preload("res://scripts/character/character_sensation.gd").State
# 眉压、眯眼、抿唇、喘息。中痛抿紧，重痛转为抬唇张口。
const PAIN_POSES := [
	Vector4.ZERO, Vector4(0.18, 0.06, 0.08, 0),
	Vector4(0.39, 0.26, 0.43, 0.04), Vector4(0.62, 0.49, 0.24, 0.55),
	Vector4(0.83, 0.68, 0.12, 1.0),
]
var _face_targets := {}
var _lifeless := false
var _alertness := 1.0
var _surgical_flags := 0
var _surgical_spike := 0.0
var tension := 0.0
var fatigue := 0.0
var soreness := 0.0
var _contact_reaction := 0.0
var _startle_age := 10.0
var _touch := 0.0
var _touch_left := false
var _repeat := 0.0
const NEAR_ENTER := 0.76
const NEAR_EXIT := 0.94
const STARTLE_SPEED := 1.65
const DWELL_SECONDS := 4.2
var _near := false
var _distance := -1.0
var _dwell := 0.0
var _shy := 0.0
var _surprise_wait := 0.0
var _nose := []
var _auto := {}
var _face_frame := -1
var _render_frame := -1
var _pending_delta := 0.0
var _face_only := false


func setup(skel: Skeleton3D, sec: RefCounted = null) -> bool:
	skeleton = skel
	secondary = sec
	_ready = false
	_bindings.clear()
	_applied.clear()
	_brows.clear()
	_nose.clear()
	_foot_joints.clear()
	_foot_base.clear()
	_joints.clear()
	if not skel or skel.find_bone("C_FaceBase_a") < 0:
		return false
	_rng.randomize()
	for mesh in skel.get_parent().find_children("*", "MeshInstance3D", true, false):
		bind_mesh(mesh)
	if secondary:
		secondary.morph_lids = _bindings.has("eyeBlinkLeft")
	for side in ["L", "R"]:
		_build_hand(side)
		for letter in ["A","B"]:
			var i := skel.find_bone(side + "_Nose_" + letter)
			if i >= 0:
				var axis := skel.get_bone_global_rest(skel.get_bone_parent(i)).basis.inverse() * Vector3.RIGHT
				_nose.append([i, skel.get_bone_rest(i).origin, axis * (1 if side == "L" else -1)])
		_fingers[side] = []
		for digit in 5:
			_fingers[side].append({"value":Vector2.ZERO, "target":HANDS.relax})
		for letter in ["A","B","C"]:
			var idx := skel.find_bone(side + "_Brow_" + letter)
			if idx >= 0:
				var up := skel.get_bone_global_rest(skel.get_bone_parent(idx)).basis.inverse() * Vector3.UP
				_brows.append([idx, skel.get_bone_rest(idx).origin, up, "Left" if side == "L" else "Right"])
		for part in ["Foot","Toe"]:
			var idx := skel.find_bone(side + "_" + part + "_a")
			if idx >= 0:
				_foot_joints.append([idx, part == "Toe", 1 if side == "L" else -1,
					skel.get_bone_global_rest(idx).basis.orthonormalized().inverse()])
	_ready = true
	return true


func list_presets() -> PackedStringArray:
	var out: PackedStringArray = []
	for k in PRESET_LABELS.keys():
		out.append(String(k))
	return out


func preset_label(id: String) -> String:
	return str(PRESET_LABELS.get(id, id))


func list_hand_poses() -> PackedStringArray:
	var out: PackedStringArray = []
	for k in HAND_LABELS.keys():
		out.append(String(k))
	return out


func hand_label(id: String) -> String:
	return str(HAND_LABELS.get(id, "自定义"))


func current_preset() -> String:
	return _preset_id


func current_hand() -> String:
	return _hand_id


func mouth_open_amount() -> float:
	return _mouth_applied


func set_expression(id_or_name: String, strength: float = 1.0) -> void:
	var id := _resolve_preset(id_or_name)
	if id.is_empty():
		return
	if id == "blink":
		if secondary:
			secondary.blink_now()
		return
	_preset_id = id
	_strength = clampf(strength, 0, 1)


func _resolve_preset(label: String) -> String:
	return label if label in PRESET_LABELS else str(PRESET_LABELS.find_key(label) if label in PRESET_LABELS.values() else "")


func clear_expression() -> void:
	set_expression("neutral")
	_mouth_user = 0
	_curve = 0
	_manual.clear()
	_upper_lip = 0
	clear_visemes()


func set_mouth_open(amount: float) -> void:
	_mouth_user = clampf(amount, 0, 1)


func set_lip_curve(amount: float) -> void:
	_curve = clampf(amount, -1, 1)


func set_external_mouth(amount: float) -> void:
	_mouth_external = clampf(amount, 0, 1)
	if _ready and (_mouth_external > _mouth_applied or _mouth_external > get_blend_shape("jawOpen")):
		_mouth_applied = maxf(_mouth_applied, _mouth_external)
		_apply_face()


func hand_values(side: String) -> Vector2:
	return _targets.get(side, (_targets.L + _targets.R) * 0.5)


func pose_for_side(side: String) -> String:
	if side == "both":
		return _hand_ids.L if _hand_ids.L == _hand_ids.R and _targets.L == _targets.R else "custom"
	return _hand_ids.get(side, "custom")


func set_hand_pose(id: String, strength := 1.0, side := "both") -> void:
	if id in HAND_LABELS.values():
		id = HAND_LABELS.find_key(id)
	if id not in HAND_LABELS:
		return
	_hand_id = id
	for key in _targets:
		if side != "both" and side != key:
			continue
		_hand_ids[key] = id
		_pinch_target[key] = clampf(strength,0,1) if id == "ok" else 0.0
		var total := Vector2.ZERO
		for i in 5:
			var v: Vector2 = HANDS.get(id, Vector2.ZERO)
			if id in GESTURES:
				v = Vector2(GESTURES[id][0][i], GESTURES[id][1][i])
			v = HANDS.relax.lerp(v, clampf(strength, 0, 1))
			_fingers[key][i].target = v
			total += Vector2(v.x, absf(v.y))
		_targets[key] = (total / 5).min(Vector2.ONE)


func set_hand_controls(curl: float, spread: float, side := "both") -> void:
	_hand_id = "custom"
	for key in _targets:
		if side == "both" or side == key:
			_hand_ids[key] = "custom"
			_pinch_target[key] = 0.0
			_targets[key] = Vector2(clampf(curl, 0, 1), clampf(spread, 0, 1))
			for finger in _fingers[key]:
				finger.target = _targets[key]


func clear_hand_pose() -> void:
	set_hand_pose("relax")


func debug_state() -> Dictionary:
	return {"preset": _preset_id, "hand": _hand_id, "mouth": _mouth_applied,
		"mouth_user": _mouth_user, "mouth_external": _mouth_external,
		"ready": _ready, "foot": _foot}


func automatic() -> bool:
	return _mouth_external <= 0 and _can_react()


func _can_react() -> bool:
	return enabled and reactions_enabled and (_preset_id == "neutral" or _preset_id == "idle_micro") and _manual.is_empty() \
		and speech_ms < 0 and _speech_weights.is_empty() and _mouth_user <= 0 \
		and _curve == 0 and _upper_lip == 0 and (not secondary or not secondary.corpse_mode)


func react_hit(amount: float, continuous_contact: bool = false) -> void:
	if continuous_contact:
		# The contact spring supplies a smoothed envelope for the automatic recovery expression.
		_contact_reaction = clampf(amount, 0.0, 1.0)
		return
	if not automatic():
		return
	soreness = maxf(soreness, clampf(amount,0,1))
	_startle(soreness)


func _startle(amount: float) -> void:
	tension = maxf(tension, amount)
	if _surprise_wait <= 0:
		_startle_age = 0
		_surprise_wait = 2.5
		if secondary:
			secondary.speech_pause_blink()


func tap_face(left: bool, forehead: bool) -> bool:
	if not automatic() or _touch > 0:
		return false
	var accept := _rng.randf() >= _repeat * 0.8
	_repeat = minf(1, _repeat + 0.45)
	if not accept:
		return false
	_touch_left = left
	_touch = 0.8
	attention = 1
	if forehead:
		_startle(0.42)
	return true


func observe(distance: float, delta: float) -> void:
	if distance < 0 or not automatic():
		_distance = -1
		_near = false
		_dwell = 0
		_shy = 0
		return
	var speed := (_distance-distance)/maxf(delta,0.001) if _distance >= 0 else 0.0
	_distance = distance
	_near = distance < (NEAR_EXIT if _near else NEAR_ENTER)
	if not _near:
		_dwell = 0
		return
	attention = minf(1, attention + delta*2)
	curiosity = minf(1, curiosity + delta*(1.6 if speed > 0.03 else 0.55))
	if speed > STARTLE_SPEED and _surprise_wait <= 0:
		_startle(0.85)
	_dwell = _dwell + delta if absf(speed)<0.14 else 0.0
	if _dwell > DWELL_SECONDS:
		_shy = 0.7
		_dwell = -3.0


func _update_reactions(d: float, sprint: bool, life: float, breath: float) -> void:
	var active := automatic()
	_auto.clear()
	_touch = maxf(0,_touch-d)
	_repeat = maxf(0,_repeat-d*0.13)
	_surprise_wait -= d
	_startle_age += d
	_shy = maxf(0,_shy-d)
	attention = move_toward(attention,0,d/2)
	curiosity = move_toward(curiosity,0,d/4)
	tension = move_toward(tension,0,d/5)
	fatigue = move_toward(fatigue,1 if sprint else 0,d/(6 if sprint else 12))
	soreness = move_toward(soreness,0,d/9)
	if not active:
		observe(-1,d)
		attention = 0
		curiosity = 0
		tension = 0
		fatigue = 0
		soreness = 0
		_touch = 0
	var alarm := tension * (1-smoothstep(0.28,1.8,_startle_age))
	var recovery := maxf(soreness,tension)*smoothstep(0.14,0.65,_startle_age)
	if active:
		recovery = maxf(recovery, _contact_reaction)
	if secondary:
		secondary.face_focus = attention if _distance>=0 else 0.0
		# Camera alignment can fail for a single frame at the focus cone edge.
		var tilt := curiosity*0.047 if _distance >= 0 else 0.0
		secondary.face_tilt = move_toward(secondary.face_tilt, tilt, 0.08*d)
		secondary.face_aversion = sin(PI*_shy/0.7)*0.14
		secondary.face_breath = recovery*0.28 + fatigue*0.16
	for n in _nose:
		skeleton.set_bone_pose_position(n[0],n[1]+n[2]*(0.00012*breath*life if active else 0.0))
	if not active:
		return
	_auto.browInnerUp = alarm*0.38 + soreness*soreness*0.16
	_auto.eyeWide = alarm*smoothstep(0.12,0.3,_startle_age)*0.32
	_auto.mouthFrown = recovery*0.09
	for side in ["Left","Right"]:
		var left: bool = side == "Left"
		var blink: float = (secondary.close_l if left else secondary.close_r) if secondary else 0.0
		var brow := sin(_time*(1.18 if left else 0.89)+(0.0 if left else 2.2))
		var press := sin(_time*(0.81 if left else 0.75)+(0.0 if left else 0.35))
		_auto["browOuterUp"+side] = life*0.096*smoothstep(0.83,1,brow)+attention*0.025
		_auto["cheekSquint"+side] = life*(0.11*blink+0.025*(1+brow))
		_auto["mouthPress"+side] = life*0.055*smoothstep(0.87,1,press)
		_auto["eyeSquint"+side] = soreness*soreness*0.15+fatigue*0.06
		if left == _touch_left:
			_auto["eyeSquint"+side] += 0.22*sin(PI*_touch/0.8)


func update_face_only(delta: float, seated := false) -> void:
	if not enabled or not _ready or _face_frame == Engine.get_physics_frames():
		return
	_face_only = true
	update(delta, false, seated)
	_face_only = false


# 只写本实例的形态键目标，沿用 update 的指数滤波，不触发骨骼惊跳或重复眨眼。
func _sense_pose(t: Dictionary, breath: float) -> float:
	var s := sensation
	var pose: Vector4 = PAIN_POSES[s.pain_tier]
	var pain: float = s.pain_value
	var spike := maxf(s.acute_spike, _surgical_spike)
	var full: float = s.distension
	var tired: float = s.fatigue
	var brace := 0.0
	var wince := 0.0
	var gasp := 0.0
	if s.has_state(State.CONTACT):
		brace += 0.20 * pain
	if s.has_state(State.AROUSAL):
		gasp += 0.035
	if s.has_state(State.SCOPE):
		brace += 0.04
	if s.has_state(State.GAS | State.PRESSURE):
		gasp += 0.06
	if s.has_state(State.FLUID | State.STRETCH):
		brace += 0.08
	if s.has_state(State.SPASM):
		brace += 0.14
		wince += 0.08
	if s.has_state(State.WOUND | State.PUNCTURE):
		wince += 0.07
	if s.has_state(State.EXTRACTED | State.PROLAPSE | State.LEAK):
		gasp += 0.08
	if s.has_state(State.PULL):
		brace += 0.26 * pain
		wince += 0.15 * pain
	if s.has_state(State.PERFORATION | State.RUPTURE):
		gasp += 0.17 if s.has_state(State.RUPTURE) else 0.12
		wince += 0.11
	if s.has_state(State.LASER):
		wince += 0.12
	if s.has_state(State.DRILL):
		brace += 0.18
	if s.has_state(State.SHOCK | State.IMPACT):
		gasp += 0.13
	if s.has_state(State.INJURED):
		tired = maxf(tired, pain * 0.32)
	if s.has_state(State.CRITICAL):
		tired = maxf(tired, 0.72)
		gasp += 0.12
	# FULL / EXERTION 和 TENSE / SORE 分别已计入连续量和旧自动反应。
	var gain := _alertness
	var slack := 1.0 - gain
	var strain := minf(1, pose.x + pain * 0.12)
	var pant := pose.w * (0.18 + 0.13 * breath)
	t.browDown = gain * minf(1, strain + brace * 0.35)
	t.browInnerUp += gain * minf(0.92, strain * 0.68 + gasp + spike * 0.19)
	t.eyeSquint = gain * minf(0.88, pose.y + wince + full * 0.12)
	t.cheekSquint = t.get("cheekSquint", 0.0) + gain * (strain * 0.29 + wince * 0.25)
	t.eyeBlink = minf(1, gain * (0.72 * spike + 0.30 * tired) + slack * (0.65 + 0.35 * s.unconscious))
	t.mouthPress = gain * minf(0.75, pose.z + brace)
	t.mouthUpperUp = gain * minf(0.75, pose.w * 0.40 + wince + 0.11 * spike)
	t.mouthFrown = gain * (strain * 0.38 + tired * 0.12)
	t.mouthFunnel = gain * minf(0.48, full * 0.14 + pant * 0.55 + gasp * 0.4)
	t.mouthSmile *= 1.0 - strain
	return slack * 0.10 + gain * minf(0.68, pant + gasp + spike * 0.17
		+ full * (0.055 + 0.065 * breath) + tired * 0.06)


func update(delta: float, sprint := false, seated := false) -> void:
	if not enabled or not _ready or not is_instance_valid(skeleton):
		return
	if Engine.is_in_physics_frame():
		if _render_frame == Engine.get_process_frames():
			_pending_delta += delta
			return
		_render_frame = Engine.get_process_frames()
		delta += _pending_delta
		_pending_delta = 0.0
	if seated and secondary:
		secondary.update_lids(delta)
		secondary.update_exertion(delta, false)
	var d := clampf(delta, 0, 0.1)
	_face_frame = Engine.get_physics_frames()
	_lifeless = sensation != null and (sensation.death >= 0.5 or sensation.has_state(State.DEAD | State.RAGDOLL)
		or (secondary and secondary.corpse_mode))
	var sensing := sensation != null and not _lifeless and _can_react()
	_alertness = 0.0 if _lifeless else 1.0
	# 第 1 批手术信号只有持续位，切开和起拉仅在上升沿补一次短促反应。
	var flags: int = sensation.active_special_states & (State.WOUND | State.PULL) if sensation else 0
	_surgical_spike *= exp(-d / 0.28)
	if not sensing:
		_surgical_spike = 0.0
	elif flags & ~_surgical_flags:
		_surgical_spike = maxf(_surgical_spike, 0.55)
	_surgical_flags = flags
	var micro_rate := 1.0
	if sensing:
		_alertness = (1.0 - sensation.sedation) * (1.0 - sensation.unconscious)
		micro_rate = _alertness * (1.0 - 0.65 * sensation.fatigue)
	_time += d * micro_rate
	if speech_ms >= 0:
		_advance_speech(delta * 1000)
	_next -= d * micro_rate
	if _next <= 0:
		_next = _rng.randf_range(0.65, 2.5)
		_aim = _rng.randf_range(-1, 1)
	_micro = lerpf(_micro, _aim, 1 - exp(-5 * d * micro_rate))
	var life := 0.0
	if micro_enabled and automatic():
		life = 0.28 if _preset_id == "neutral" else (_strength if _preset_id == "idle_micro" else 0.0)
	life *= micro_rate
	var breath: float = secondary.breath_in if secondary and secondary.breath_enabled else 0.5 + 0.5 * sin(_time * 2.8)
	_update_reactions(d,sprint,life,breath)
	var pant := _strength if _preset_id == "pant" else 0.0
	var pain := _strength if _preset_id == "pain" else 0.0
	if secondary:
		secondary.idle_eye_yaw = lerpf(secondary.idle_eye_yaw, _aim * life * 0.024, 1 - exp(-26 * d))
		var boost := maxf(pant * 0.6, pain * 0.3)
		if boost > secondary.breath_boost:
			secondary.set_breath_boost(boost)
	var cadence := breath * (pant + pain * 0.4 + life * 0.3)
	var opening := pant * (0.28 + breath * 0.31) + pain * (0.13 + breath * 0.08)
	if _preset_id == "surprise":
		opening = 0.74 * _strength
	elif _preset_id == "panic":
		opening = (0.38 + breath * 0.17) * _strength
	elif _preset_id == "smile":
		opening = SMILE_JAW * _strength
	var curve := _curve
	match _preset_id:
		"smile": curve += SMILE_CURVE * _strength
		"frown": curve -= 0.46 * _strength
		"pain": curve -= 0.35 * _strength
	var targets := _face_targets
	targets.clear()
	if EXPRESSIONS.has(_preset_id):
		for key in EXPRESSIONS[_preset_id]:
			targets[key] = EXPRESSIONS[_preset_id][key] * _strength
	targets.mouthSmile = clampf(curve + life * _micro * 0.12, 0, 1)
	targets.mouthFrown = clampf(-curve, 0, 1)
	targets.cheekPuff = cadence * 0.12
	targets.browInnerUp = targets.get("browInnerUp", 0.0) + life * absf(_micro) * 0.16
	if secondary and not secondary.corpse_mode and secondary.debug_blink < 0:
		var blink: float = secondary.blink_amt
		targets.browInnerUp += 0.045 * blink * _alertness
		targets.cheekSquint = targets.get("cheekSquint", 0.0) + 0.08 * blink * _alertness
	if pair_response>0.:
		targets.browInnerUp += .21*pair_response
		targets.cheekSquint = targets.get("cheekSquint",0.)+.18*pair_response
		opening += pair_response*(.12+.09*breath)
	if sensing:
		opening = _sense_pose(targets, breath)
	if pair_gasp>0. or pair_wince>0.:
		targets.browDown = maxf(targets.get("browDown",0.),.87*pair_wince)
		targets.eyeSquint = maxf(targets.get("eyeSquint",0.),.94*pair_wince)
		targets.mouthFunnel = maxf(targets.get("mouthFunnel",0.),.33*pair_gasp)
		opening = minf(1.,opening+.49*pair_gasp)
	var want := maxf(_mouth_user, maxf(opening, _mouth_external))
	if _lifeless:
		targets.clear()
		targets.eyeBlink = 0.58
		want = 0.10
	_mouth_applied = lerpf(_mouth_applied, want, 1 - exp(-8 * d))
	for key in targets:
		if not _weights.has(key):
			_weights[key] = 0.0
	for key in _weights:
		var speed := 17 if key.begins_with("eye") or key.begins_with("brow") else 9
		_weights[key] = lerpf(_weights[key], targets.get(key, 0.0), 1 - exp(-speed * d))
	_apply_face(d)
	hand_wave = Vector2.ZERO
	if _face_only:
		return
	if relaxed_motion and micro_enabled and not hand_locked and not right_locked and not gesture_preview and pose_for_side("both") == "relax":
		hand_wave = Vector2(sin(_time * 1.13), sin(_time * 0.87 + 1.9))
	restore_feet()
	_apply_feet()
	for side in _fingers:
		if hand_locked or (side == "R" and right_locked):
			continue
		_pinch[side] = lerpf(_pinch[side], _pinch_target[side], 1 - exp(-10 * d))
		for finger in _fingers[side]:
			finger.value = finger.value.lerp(finger.target, 1 - exp(-10 * d))
	for j in _joints:
		if hand_locked or (j.side == "R" and right_locked):
			continue
		var v: Vector2 = _fingers[j.side][j.digit].value
		if j.digit in [0, 3, 4]:
			var wave := hand_wave.x if j.side == "L" else hand_wave.y
			v.x = clampf(v.x + wave * (0.006 if j.digit == 0 else 0.012), 0, 1)
		# 拳与捏合的指腹落点在食指两侧。切换时先松开食指和中指，绕过指节。
		var pinch: float = _pinch[j.side]
		if j.digit <= 2:
			var release := 2.2 * pinch * (1 - pinch)
			if j.digit == 0:
				release *= 1 - smoothstep(0.35,0.8,pinch)
			v.x *= 1 - release
		var spread := v.y * (1 - v.x)
		var bend := Quaternion(j.axis, v.x * j.curl)
		if j.digit == 0:
			bend = bend.slerp(Quaternion(j.pinch_axis, v.x * j.pinch), smoothstep(0.18,0.82,pinch))
		var q: Quaternion = j.rest * Quaternion(j.fan, spread * j.angle) * bend
		skeleton.set_bone_pose_rotation(j.idx, q.normalized())


func bind_mesh(mesh: MeshInstance3D) -> void:
	for i in mesh.get_blend_shape_count():
		var key := String(mesh.mesh.get_blend_shape_name(i))
		if not _bindings.has(key):
			_bindings[key] = []
		_bindings[key].append([mesh, i])
		mesh.set_blend_shape_value(i, get_blend_shape(key))


func set_blend_shape(key: String, value: float) -> void:
	if _bindings.has(key):
		_manual[key] = clampf(value, 0, 1)
		_apply_face()


func get_blend_shape(key: String) -> float:
	return _applied.get(key, 0.0)


func list_visemes() -> PackedStringArray:
	return PackedStringArray(VISEMES)


func set_upper_lip(amount: float) -> void:
	_upper_lip = clampf(amount, 0, 1)
	_apply_face()


func set_speech_gain(amount: float) -> void:
	_speech_gain = clampf(amount, 0, 1)
	_apply_face()


func _reset_speech() -> void:
	speech_ms = -1
	_speech_frame = 0
	speech_label = "自然"
	_speech_weights.clear()
	_accent = 0
	_jaw_follow = 0
	if secondary:
		secondary.speech_active = false
		secondary.speech_head = Vector2.ZERO
	for id in VISEMES:
		_manual.erase("viseme_" + id)


func clear_visemes() -> void:
	_reset_speech()
	_apply_face()


func play_sentence() -> void:
	_reset_speech()
	speech_ms = 0
	_advance_speech(0)
	_apply_face()


func _pulse(start: float, peak: float, end: float) -> float:
	return smoothstep(start, peak, speech_ms) * (1 - smoothstep(peak, end, speech_ms))


# 向下一个圆唇或唇齿音稍早过渡，峰点仍精确到达，端点速度为零。
func _blend(a: Array, b: Array, t: float) -> float:
	var u := smoothstep(a[0], b[0], t)
	if a[4] != "" and b[4] in ["oo","fv","mbp"]:
		u += 0.26 * u * (1 - u)
	return u


func _advance_speech(ms: float) -> void:
	var previous := speech_ms
	speech_ms += ms
	if speech_ms >= SPEECH[-1][0]:
		if not speech_loop:
			_reset_speech()
			return
		speech_ms = fmod(speech_ms, SPEECH[-1][0])
		_speech_frame = 0
		previous = 0
	while speech_ms >= SPEECH[_speech_frame+1][0]:
		_speech_frame += 1
	var a: Array = SPEECH[_speech_frame]
	var b: Array = SPEECH[_speech_frame+1]
	var u := _blend(a, b, speech_ms)
	_speech_weights.clear()
	for pair in [[a,1-u],[b,u]]:
		var key: String = pair[0][4]
		if key != "":
			_speech_weights[key] = _speech_weights.get(key,0.0) + pair[0][5] * pair[1]
	# 收口时留一点下颌惯性。直接采样 38 ms 前的大开口，避免帧率依赖和循环残留。
	var delay := speech_ms - 38
	var i := _speech_frame
	while i > 0 and delay < SPEECH[i][0]:
		i -= 1
	var past: Array = SPEECH[i]
	var next: Array = SPEECH[i+1]
	var lag := _blend(past, next, delay)
	var before := lerpf(past[5] if past[4] in ["aa","oh"] else 0.0,
		next[5] if next[4] in ["aa","oh"] else 0.0, lag)
	_jaw_follow = 0.12 * maxf(0, before - _speech_weights.get("aa",0.0) - _speech_weights.get("oh",0.0))
	var name_beat := _pulse(410,655,1090)
	var request := _pulse(2090,2280,2630)
	var finish := _pulse(2730,2990,3300)
	_accent = 0.16 * name_beat + 0.19 * request + 0.12 * finish
	if secondary:
		secondary.speech_active = true
		if previous < 1970 and speech_ms >= 1970 and speech_ms < 2140:
			secondary.speech_pause_blink()
		var nod := 0.032 * _pulse(620,890,1220) + 0.038 * _pulse(2820,3080,3380)
		secondary.speech_head = Vector2(nod - 0.014 * request, 0.019 * (name_beat - request))
	var active := a if a[5]*(1-u) >= b[5]*u else b
	if active[2] == "":
		active = b if a[1] == 0 else a
	speech_label = "%d/12  %s %s · %s" % [active[1],active[2],active[3],active[4] if active[4] else "自然"]


func set_viseme(id: String, amount := 1.0) -> void:
	id = id.to_lower().trim_prefix("viseme_")
	id = {"a":"aa","e":"ee","i":"ih","o":"oh","u":"oo","f":"fv","v":"fv",
		"m":"mbp","b":"mbp","p":"mbp"}.get(id, id)
	if id in VISEMES:
		_reset_speech()
		speech_label = id
		_speech_weights[id] = VISEME_PEAK[id] * clampf(amount,0,1)
		_apply_face()


func _apply_face(d := 0.0) -> void:
	var values := _manual.duplicate()
	# 每个音素已含下颌弧，按剩余权重混入基础开口。
	var speech := 0.0
	for id in VISEMES:
		var key: String = "viseme_" + id
		values[key] = values.get(key, _speech_weights.get(id,0.0) * _speech_gain)
		speech += values[key]
	# 内窥镜开口优先，多音素合计不超过剩余权重。
	var scale := (1 - _mouth_external) / maxf(1, speech)
	for id in VISEMES:
		values["viseme_" + id] *= scale
	speech *= scale
	# 预览按标定峰值独立取样，不能把 1 - 峰值误当作允许叠加的开口。
	var preview := speech_ms < 0 and not _speech_weights.is_empty()
	var rounded: float = values.viseme_oo + values.viseme_oh
	# 圆唇降权后，按峰值占比保留原来的嘴角与上唇保护。
	var round_protection := rounded * (0.98 / ROUND_PEAK)
	var protected_weight: float = round_protection + values.viseme_fv + values.viseme_mbp
	var lip_freedom := 1 - smoothstep(0.08, 0.80, protected_weight)
	var remaining := maxf(0,1 - speech)
	var room := 0.0 if preview else remaining * lip_freedom
	# 手动形态键与预设共用剩余权重，不能绕过圆唇、唇齿音和闭唇保护。
	for key in _manual:
		if key.begins_with("mouth"):
			values[key] *= room
	var detail := Vector3.ZERO
	var warmth := 0.0
	var follow := 0.0
	if speech_ms >= 0:
		for id in _speech_weights:
			detail += SPEECH_DETAIL[id] * values["viseme_" + id]
		warmth = (0.10 + _accent * 0.22) * speech * lip_freedom
		follow = _jaw_follow * _speech_gain * lip_freedom
		values.mouthPucker = maxf(values.get("mouthPucker",0.0), detail.z * lip_freedom)
		values.browInnerUp = maxf(values.get("browInnerUp",0.0), 0.55 * _accent)
	elif preview:
		detail.x = SPEECH_DETAIL.fv.x * values.viseme_fv + SPEECH_DETAIL.mbp.x * values.viseme_mbp
	var base_jaw := maxf(_mouth_applied, values.get("jawOpen", 0.0))
	if automatic():
		var inhale: float = secondary.breath_in if secondary else 0.5
		base_jaw = maxf(base_jaw, smoothstep(0.35, 0.95, fatigue) * _alertness * (0.045 + 0.035 * inhale))
	values.jawOpen = maxf(_mouth_external, minf(remaining, base_jaw * room + follow))
	# 接近完全张口时，下颌弧已占满嘴角的拉伸余量。
	var lip_room := 1 - smoothstep(0.74, 1.0, base_jaw)
	# 圆唇峰值已包含上唇轮廓，滑条随圆唇淡出。
	var upper_lift := _upper_lip * (1 - smoothstep(0.08, 0.80, round_protection))
	upper_lift *= (1 - 0.78 * speech) * (1 - 0.9 * smoothstep(0.18, 1.0, base_jaw))
	# 单侧通道只写一次，随后双眼各自按剩余开度限幅。
	if automatic():
		for key in _auto:
			var weight: float = _auto[key] * _alertness
			if key.begins_with("mouth"):
				weight *= room * lip_room
			if _bindings.has(key):
				values[key] = maxf(values.get(key,0.0),weight)
			else:
				for suffix in ["Left","Right"]:
					values[key+suffix] = maxf(values.get(key+suffix,0.0),weight)
	var pitch: float = secondary.gaze_eye_pitch * secondary.gaze_eye_blend if secondary and not secondary.body_look_on else 0.0
	for side in ["Left","Right"]:
		var close := float(values.get("eyeBlink" + side, 0.0))
		if secondary:
			close = maxf(close, secondary.close_l if side == "Left" else secondary.close_r)
		close = maxf(close, _weights.get("eyeBlink", 0.0))
		values["eyeBlink" + side] = close
		for key in _weights:
			var channel: String = key if _bindings.has(key) else key + side
			var weight: float = _weights[key]
			if key.begins_with("mouth"):
				weight *= room * lip_room
			values[channel] = maxf(values.get(channel, 0.0), weight)
		if speech_ms >= 0:
			values["mouthSmile"+side] = maxf(values.get("mouthSmile"+side,0.0), warmth)
			values["browOuterUp"+side] = maxf(values.get("browOuterUp"+side,0.0), _accent)
			values["mouthUpperUp"+side] = maxf(values.get("mouthUpperUp"+side,0.0), detail.y * lip_freedom)
		values["cheekSquint"+side] = maxf(values.get("cheekSquint"+side,0.0), detail.x)
		var upper: String = "mouthUpperUp" + side
		values[upper] = maxf(values.get(upper,0.0), upper_lift)
		# 同侧眼睑形态在剩余开度内做凸组合，避免注视、挤眼和抬颊重复推挤。
		var lid_keys := ["eyeLookDown","eyeLookUp","eyeSquint","eyeWide","cheekSquint"]
		var total := 0.0
		for key in lid_keys:
			var gaze := 0.0
			if key == "eyeLookDown":
				gaze = pitch / 0.2
			elif key == "eyeLookUp":
				gaze = -pitch / 0.2
			values[key + side] = minf(1, maxf(gaze, values.get(key + side, 0.0)))
			total += values[key + side]
		for key in lid_keys:
			values[key + side] *= (1 - close) / maxf(1, total)
		if not _face_only and _foot != "relax":
			var action: String = {"point":"Arch","flex":"ToeUp","curl":"ToeCurl","spread":"ToeSpread"}.get(_foot,"")
			if action != "":
				values["foot" + action + side] = _foot_strength
	# 双侧微笑是同一个动作，按较强侧与漏斗唇、噘嘴共享音素之外的余量。
	var corners := maxf(values.get("mouthSmileLeft",0.0), values.get("mouthSmileRight",0.0))
	var total_lip: float = corners + values.get("mouthFunnel",0.0) + values.get("mouthPucker",0.0)
	if total_lip > remaining:
		for key in ["mouthSmileLeft","mouthSmileRight","mouthFunnel","mouthPucker"]:
			values[key] = values.get(key,0.0) * remaining / total_lip
	# 死亡时只从上次实际输出向固定静息姿态收敛，隔离旧眨眼、预设和急性输入。
	if _lifeless:
		var blend := 1.0 - exp(-8.0 * d)
		for key in _bindings:
			if key.begins_with("foot"):
				continue
			var rest := 0.0
			if key.begins_with("eyeBlink"):
				rest = 0.58
			elif key == "jawOpen":
				rest = maxf(0.10, _mouth_external)
			var next := lerpf(get_blend_shape(key), rest, blend)
			values[key] = rest if absf(next - rest) < 0.00001 else next
	# 在特殊状态的平滑之后仍保留器械所需的开度。
	values.jawOpen = maxf(values.jawOpen, _mouth_external)
	for b in _brows:
		var lift: float = values.get("browInnerUp", 0.0) + values.get("browOuterUp" + b[3], 0.0) - values.get("browDown" + b[3], 0.0)
		skeleton.set_bone_pose_position(b[0], b[1] + b[2] * (0.00006 * lift))
	for key in _bindings:
		if _face_only and key.begins_with("foot"):
			continue
		var value := clampf(values.get(key, 0.0), 0, 1)
		if value == get_blend_shape(key) or (not _lifeless and is_equal_approx(value, get_blend_shape(key))):
			continue
		_applied[key] = value
		for binding in _bindings[key]:
			if is_instance_valid(binding[0]):
				binding[0].set_blend_shape_value(binding[1], value)


func list_foot_poses() -> PackedStringArray:
	return PackedStringArray(FOOT_LABELS.keys())


func foot_label(id: String) -> String:
	return FOOT_LABELS.get(id, id)


func set_foot_pose(id: String, strength := 1.0) -> void:
	if id in FOOT_LABELS.values():
		id = FOOT_LABELS.find_key(id)
	if id not in FOOT_LABELS:
		return
	restore_feet()
	_foot = id if strength > 0 else "relax"
	_foot_strength = clampf(strength, 0, 1)
	_apply_face()
	_apply_feet()


func clear_foot_pose() -> void:
	set_foot_pose("relax")


# 在 SoftLoco 采样前撤销上一帧测试层，Toe 未必在剪辑里。
func restore_feet() -> void:
	for idx in _foot_base:
		skeleton.set_bone_pose_rotation(idx, _foot_base[idx])
	_foot_base.clear()


func _apply_feet() -> void:
	if _foot == "relax":
		return
	for joint in _foot_joints:
		var angle := Vector3.ZERO
		match _foot:
			"point": angle.x = -8 if joint[1] else 26
			"flex": angle.x = -5 if joint[1] else -17
			"curl": angle.x = 6 if joint[1] else 0
			"invert","evert":
				if not joint[1]:
					angle.z = joint[2] * (-14 if _foot == "invert" else 11)
		if angle.is_zero_approx():
			continue
		var base := skeleton.get_bone_pose_rotation(joint[0])
		_foot_base[joint[0]] = base
		var axis: Vector3 = joint[3] * angle.normalized()
		skeleton.set_bone_pose_rotation(joint[0], base * Quaternion(axis, deg_to_rad(angle.length()) * _foot_strength))


func _rest(name: String) -> Vector3:
	return skeleton.get_bone_global_rest(skeleton.find_bone(name)).origin


func _build_hand(side: String) -> void:
	var prefix := side + "_"
	if skeleton.find_bone(prefix+"Hand_a") < 0:
		return
	var forward := (_rest(prefix+"Middle_a") - _rest(prefix+"Hand_a")).normalized()
	var across := (_rest(prefix+"Index_a") - _rest(prefix+"Pinky_a")).normalized()
	var palm := forward.cross(across).normalized() * (1 if side == "L" else -1)
	for i in 5:
		var digit: String = ["Thumb","Index","Middle","Ring","Pinky"][i]
		for j in 3:
			var idx := skeleton.find_bone(prefix+digit+"_"+"abc"[j])
			if idx < 0:
				continue
			# rest * delta 需要骨自身坐标轴。该模型的指骨 +Y 指向远端。
			var basis := skeleton.get_bone_global_rest(idx).basis.orthonormalized()
			var direction := basis.y
			var target := palm
			if i == 0:
				target = (palm * 0.62 - across + forward * 0.45).normalized()
			var axis := (basis.inverse() * direction.cross(target)).normalized()
			var fan := (basis.inverse() * direction.cross(across)).normalized()
			var curl: float = [1.22,1.51,1.04][j] * (0.95 + i * 0.018)
			var pinch_axis := axis
			if i == 0:
				# 握拳时掌指关节外展，远节再收向食指。右手镜像局部 Z。
				axis = [Vector3(-0.374607,0,0.927184), Vector3(0.374607,0,0.927184),
					Vector3(0.866025,0,0.5)][j]
				if side == "R":
					axis.z = -axis.z
				axis = axis.normalized()
				curl = deg_to_rad([17,47,33][j])
			_joints.append({"digit":i, "side": side, "idx": idx, "axis": axis, "fan": fan,
				"rest": skeleton.get_bone_rest(idx).basis.get_rotation_quaternion(),
				"pinch_axis":pinch_axis, "pinch":[0.67,0.47,0.34][j],
				"curl": curl, "angle": [0.23,0.14,0.04,-0.07,-0.19][i] if j == 0 else 0.0})


# Preserve partial-strength, asymmetric and custom gestures across a forced fist.
func capture_hand_targets() -> Dictionary:
	var state := {"id": _hand_id, "sides": {}}
	for side in _targets:
		var values := []
		for finger in _fingers[side]:
			values.append(finger.target)
		state.sides[side] = [_hand_ids[side], _targets[side], _pinch_target[side], values]
	return state


func restore_hand_targets(state: Dictionary) -> void:
	_hand_id = state.id
	for side in state.sides:
		var data: Array = state.sides[side]
		_hand_ids[side] = data[0]
		_targets[side] = data[1]
		_pinch_target[side] = data[2]
		for i in 5:
			_fingers[side][i].target = data[3][i]
