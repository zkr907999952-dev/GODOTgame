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
	"ok": [[0.76,0.60,0.18,0.12,0.08], [0,0,1,0.85,0.9]],
	"like": [[0,1,1,1,1], [1.3,0,0,0,0]],
	"point": [[0.65,0,1,1,1], [0,0,0,0,0]],
	"orchid": [[0.54,0.14,0.46,0.31,0.08], [0,0.47,0,0.6,1]],
}
const FOOT_LABELS := {"relax":"自然", "point":"踮脚", "flex":"勾脚", "curl":"脚趾蜷缩",
	"spread":"脚趾张开", "invert":"内翻", "evert":"外翻"}
const VISEMES := ["aa","ee","ih","oh","oo","fv","mbp"]
const EXPRESSIONS := {
	"smile":{"cheekSquint":0.65, "eyeSquint":0.24, "browOuterUp":0.15},
	"frown":{"browDown":0.88, "eyeSquint":0.28, "mouthPress":0.32},
	"pain":{"browInnerUp":0.86, "browDown":0.55, "eyeSquint":0.8, "cheekSquint":0.53},
	"pant":{"browInnerUp":0.26, "eyeSquint":0.22, "mouthFunnel":0.27},
	"surprise":{"browInnerUp":0.9, "browOuterUp":0.86, "eyeWide":0.8, "mouthFunnel":0.32},
}

var skeleton: Skeleton3D = null
var secondary: RefCounted = null ## SoftSecondary（可选，用于 blink_now / breath_boost）

var enabled: bool = true
var micro_enabled: bool = true
var hand_locked: bool = false ## 肚脐/专用动作占用手时为 true

var _preset_id: String = "neutral"
var _strength := 1.0
var _mouth_user := 0.0
var _mouth_external := 0.0
var _mouth_applied := 0.0
var _curve := 0.0
var _hand_id := "relax"
var right_locked := false
const HANDS := {"relax": Vector2(0.13, 0), "half": Vector2(0.5, 0), "fist": Vector2(1, 0), "open": Vector2(0, 1)}
var _targets := {"L": HANDS.relax, "R": HANDS.relax}
var _hand_ids := {"L":"relax","R":"relax"}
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


func setup(skel: Skeleton3D, sec: RefCounted = null) -> bool:
	skeleton = skel
	secondary = sec
	_ready = false
	_bindings.clear()
	_applied.clear()
	_brows.clear()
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


func set_mouth_open(amount: float) -> void:
	_mouth_user = clampf(amount, 0, 1)


func set_lip_curve(amount: float) -> void:
	_curve = clampf(amount, -1, 1)


func set_external_mouth(amount: float) -> void:
	_mouth_external = clampf(amount, 0, 1)
	if _ready and _mouth_external > _mouth_applied:
		_mouth_applied = _mouth_external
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
			_targets[key] = Vector2(clampf(curl, 0, 1), clampf(spread, 0, 1))
			for finger in _fingers[key]:
				finger.target = _targets[key]


func clear_hand_pose() -> void:
	set_hand_pose("relax")


func debug_state() -> Dictionary:
	return {"preset": _preset_id, "hand": _hand_id, "mouth": _mouth_applied,
		"mouth_user": _mouth_user, "mouth_external": _mouth_external,
		"ready": _ready, "foot": _foot}


func update(delta: float) -> void:
	if not enabled or not _ready or not is_instance_valid(skeleton):
		return
	var d := clampf(delta, 0, 0.1)
	_time += d
	_next -= d
	if _next <= 0:
		_next = _rng.randf_range(0.65, 2.5)
		_aim = _rng.randf_range(-1, 1)
	_micro = lerpf(_micro, _aim, 1 - exp(-5 * d))
	var life := 0.0
	if micro_enabled and (not secondary or not secondary.corpse_mode):
		life = 0.28 if _preset_id == "neutral" else (_strength if _preset_id == "idle_micro" else 0.0)
	var breath: float = secondary.breath_in if secondary and secondary.breath_enabled else 0.5 + 0.5 * sin(_time * 2.8)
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
	elif _preset_id == "smile":
		opening = 0.045 * _strength
	var want := maxf(_mouth_user, maxf(opening, _mouth_external))
	_mouth_applied = lerpf(_mouth_applied, want, 1 - exp(-8 * d))
	var curve := _curve
	match _preset_id:
		"smile": curve += _strength
		"frown": curve -= 0.46 * _strength
		"pain": curve -= 0.35 * _strength
	var targets: Dictionary = EXPRESSIONS.get(_preset_id, {}).duplicate()
	for key in targets:
		targets[key] *= _strength
	targets.mouthSmile = maxf(0, curve + life * _micro * 0.12)
	targets.mouthFrown = maxf(0, -curve)
	targets.cheekPuff = cadence * 0.12
	targets.browInnerUp = targets.get("browInnerUp", 0.0) + life * absf(_micro) * 0.16
	for key in targets:
		if not _weights.has(key):
			_weights[key] = 0.0
	for key in _weights:
		var speed := 17 if key.begins_with("eye") or key.begins_with("brow") else 9
		_weights[key] = lerpf(_weights[key], targets.get(key, 0.0), 1 - exp(-speed * d))
	_apply_face()
	restore_feet()
	_apply_feet()
	for side in _fingers:
		if hand_locked or (side == "R" and right_locked):
			continue
		for finger in _fingers[side]:
			finger.value = finger.value.lerp(finger.target, 1 - exp(-10 * d))
	for j in _joints:
		if hand_locked or (j.side == "R" and right_locked):
			continue
		var v: Vector2 = _fingers[j.side][j.digit].value
		var spread := v.y * (1 - v.x)
		var q: Quaternion = j.rest * Quaternion(j.fan, spread * j.angle) * Quaternion(j.axis, v.x * j.curl)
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


func clear_visemes() -> void:
	for id in VISEMES:
		_manual.erase("viseme_" + id)
	_apply_face()


func set_viseme(id: String, amount := 1.0) -> void:
	id = id.to_lower().trim_prefix("viseme_")
	id = {"a":"aa","e":"ee","i":"ih","o":"oh","u":"oo","f":"fv","v":"fv",
		"m":"mbp","b":"mbp","p":"mbp"}.get(id, id)
	if id in VISEMES:
		for other in VISEMES:
			_manual.erase("viseme_" + other)
		set_blend_shape("viseme_" + id, amount)


func _apply_face() -> void:
	var values := _manual.duplicate()
	# 每个音素已含下颌弧，按剩余权重混入基础开口。
	var speech := 0.0
	for id in VISEMES:
		speech += values.get("viseme_" + id, 0.0)
	values.jawOpen = maxf(_mouth_applied, values.get("jawOpen", 0.0)) * maxf(0, 1 - speech)
	var pitch: float = secondary.gaze_eye_pitch * secondary.gaze_eye_blend if secondary and not secondary.body_look_on else 0.0
	for side in ["Left","Right"]:
		var close := float(values.get("eyeBlink" + side, 0.0))
		if secondary:
			close = maxf(close, secondary.close_l if side == "Left" else secondary.close_r)
		values["eyeBlink" + side] = close
		for key in _weights:
			var channel: String = key if _bindings.has(key) else key + side
			values[channel] = maxf(values.get(channel, 0.0), _weights[key])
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
		if _foot != "relax":
			var action: String = {"point":"Arch","flex":"ToeUp","curl":"ToeCurl","spread":"ToeSpread"}.get(_foot,"")
			if action != "":
				values["foot" + action + side] = _foot_strength
	for b in _brows:
		var lift: float = values.get("browInnerUp", 0.0) + values.get("browOuterUp" + b[3], 0.0) - values.get("browDown" + b[3], 0.0)
		skeleton.set_bone_pose_position(b[0], b[1] + b[2] * (0.00006 * lift))
	for key in _bindings:
		var value := clampf(values.get(key, 0.0), 0, 1)
		if is_equal_approx(value, get_blend_shape(key)):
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
			if i == 0:
				curl = [0.67,0.47,0.34][j]
			_joints.append({"digit":i, "side": side, "idx": idx, "axis": axis, "fan": fan,
				"rest": skeleton.get_bone_rest(idx).basis.get_rotation_quaternion(),
				"curl": curl, "angle": [0.23,0.14,0.04,-0.07,-0.19][i] if j == 0 else 0.0})
