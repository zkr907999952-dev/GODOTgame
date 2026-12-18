extends RefCounted
class_name FaceExpression
## SoftLoco → SoftSecondary → 表情层。位移表以骨架空间毫米标定。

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
	"open": "张开",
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
var _poses := {"L": Vector2.ZERO, "R": Vector2.ZERO}
var _joints := []
var _bones := {}
var _weights := {}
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
	_bones.clear()
	_joints.clear()
	if not skel or skel.find_bone("C_FaceBase_a") < 0:
		return false
	_rng.randomize()
	_build_face()
	for side in ["L", "R"]:
		_build_hand(side)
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
	if side == "both" and _targets.L != _targets.R:
		return "custom"
	var values := hand_values(side)
	for id in HANDS:
		if values.is_equal_approx(HANDS[id]):
			return id
	return "custom"


func set_hand_pose(id: String, strength := 1.0, side := "both") -> void:
	if id in HAND_LABELS.values():
		id = HAND_LABELS.find_key(id)
	if id not in HANDS:
		return
	var values: Vector2 = HANDS.relax.lerp(HANDS[id], clampf(strength, 0, 1))
	set_hand_controls(values.x, values.y, side)
	_hand_id = id


func set_hand_controls(curl: float, spread: float, side := "both") -> void:
	_hand_id = "custom"
	for key in _targets:
		if side == "both" or side == key:
			_targets[key] = Vector2(clampf(curl, 0, 1), clampf(spread, 0, 1))


func clear_hand_pose() -> void:
	set_hand_pose("relax")


func debug_state() -> Dictionary:
	return {"preset": _preset_id, "hand": _hand_id, "mouth": _mouth_applied,
		"mouth_user": _mouth_user, "mouth_external": _mouth_external,
		"ready": _ready, "face_bones": _bones.size()}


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
	var targets := {"curve": clampf(curve, -1, 1), "micro": life * _micro, "breath": cadence,
		"blink_relax": secondary.blink_amt if secondary else 0.0}
	var rates := Vector2(1 - exp(-17 * d), 1 - exp(-9 * d))
	for channel in _weights:
		var target: float = targets.get(channel, _strength if channel == _preset_id else 0.0)
		_weights[channel] += (Vector2.ONE * target - _weights[channel]) * rates
	_apply_face()
	for side in _poses:
		if hand_locked or (side == "R" and right_locked):
			continue
		_poses[side] = (_poses[side] as Vector2).lerp(_targets[side], 1 - exp(-10 * d))
	for j in _joints:
		if hand_locked or (j.side == "R" and right_locked):
			continue
		var v: Vector2 = _poses[j.side]
		var spread := v.y * (1 - v.x)
		var q: Quaternion = j.rest * Quaternion(j.fan, spread * j.angle) * Quaternion(j.axis, v.x * j.curl)
		skeleton.set_bone_pose_rotation(j.idx, q.normalized())


func _add(name: String, channel: String, mm: Vector3) -> void:
	var idx := skeleton.find_bone(name)
	if idx < 0:
		return
	if not _bones.has(name):
		var parent := skeleton.get_bone_parent(idx)
		_bones[name] = {"idx": idx, "rest": skeleton.get_bone_rest(idx).origin,
			"basis": skeleton.get_bone_global_rest(parent).basis.inverse(),
			"lid": "lid_" in name, "left": name.begins_with("L"),
			"fast": "lid_" in name or "Brow" in name or "Glabella" in name, "moves": {}}
	var b: Dictionary = _bones[name]
	b.moves[channel] = b.basis * (mm * 0.001)
	_weights[channel] = Vector2.ZERO


func _apply_face() -> void:
	var jaw := _mouth_applied
	for name in _bones:
		var b: Dictionary = _bones[name]
		var offset := Vector3.ZERO
		for channel in b.moves:
			var pair: Vector2 = _weights[channel]
			var w := pair.x if b.fast else pair.y
			match channel:
				"drop": w = jaw
				"arc": w = jaw * jaw
				"curve": w *= 1 - 0.4 * jaw
			offset += b.moves[channel] * w
		var base: Vector3 = b.rest
		if b.lid and secondary:
			base = secondary.lid_base.get(b.idx, base)
			offset *= 1.0 - (secondary.close_l if b.left else secondary.close_r)
		skeleton.set_bone_pose_position(b.idx, base + offset)


func _build_face() -> void:
	# 下颌各骨都是 FaceBase 的直接子骨。用二次后移近似短弧，门牙上排固定。
	var drops := {"Chin": 13, "Dteeth": 12, "Tongtip": 10, "Tongroot": 5, "Dlipout": 13}
	for part in drops:
		var drop: float = drops[part]
		_add("C_" + part, "drop", Vector3.DOWN * drop)
		_add("C_" + part, "arc", Vector3.FORWARD * drop * 0.24)
	_add("C_Ulipout", "drop", Vector3.UP * 1.4)
	_add("C_Glabella", "frown", Vector3(0,-1.4,0.8))
	_add("C_Glabella", "pain", Vector3(0,0.7,1))
	_add("C_Forehead", "surprise", Vector3.UP * 1.4)
	for prefix in ["C_", "L_", "R_"]:
		var sign_x := 1.0 if prefix == "L_" else -1.0
		for suffix in ([""] if prefix == "C_" else ["_A","_B"]):
			var k := 0.54 if suffix == "_B" else (0.92 if suffix == "_A" else 1.0)
			for lip in ["Dlip","Dlipin","Ulip","Ulipin"]:
				var name: String = prefix + lip + suffix
				var upper: bool = lip.begins_with("U")
				_add(name, "drop", Vector3.UP * (3.0 if upper else -13.0) * k)
				if upper:
					_add(name, "pain", Vector3.UP * 1.45 * k)
				else:
					_add(name, "arc", Vector3.FORWARD * 2.7 * k)
					_add(name, "breath", Vector3.DOWN * 0.55 * k)
				_add(name, "surprise", Vector3.BACK * 1.25 * k)
				if suffix != "":
					_add(name, "curve", Vector3(sign_x * 1.2, 2.4, -0.5) * (1 - k))
		if prefix == "C_":
			continue
		var out := Vector3.RIGHT * sign_x
		var up := Vector3.UP
		for corner in ["Ucor","Dcor","Ucorin","Dcorin"]:
			var name: String = prefix + corner
			_add(name, "curve", out * 1.75 + up * 3.45 + Vector3.FORWARD * 0.85)
			_add(name, "drop", up * (-2.1 if corner.begins_with("U") else -3.2))
			_add(name, "surprise", -out * 2.15 + Vector3.BACK)
			_add(name, "pain", out * 1.8)
			_add(name, "micro", up * (0.46 if sign_x > 0 else 0.26))
		for suffix in ["A","B"]:
			_add(prefix+"Dlipout_"+suffix, "drop", -up * (9 if suffix == "A" else 4))
			_add(prefix+"Laughline_"+suffix, "smile", up * 1.7 + out * 0.65)
			var cheek: String = prefix+"Cheek_"+suffix
			_add(cheek, "smile", up * 2.1 + out * 0.9 + Vector3.BACK * 0.6)
			_add(cheek, "pain", up * 1.7)
			_add(cheek, "breath", up * 0.65)
			_add(cheek, "blink_relax", -up * 0.22)
		_add(prefix+"Zygoma", "smile", up * 0.85)
		_add(prefix+"Glabella", "frown", -out * 0.85 - up)
		_add(prefix+"Nose_B", "frown", -out * 0.45 + up * 0.48)
		_add(prefix+"Nose_A", "breath", out * 0.88 + up * 0.36)
		for i in 3:
			var brow: String = prefix+"Brow_"+ "ABC"[i]
			_add(brow, "frown", (-up * 3 - out * 1.8) * (1 - i * 0.43))
			_add(brow, "pain", up * (2.4 - i * 1.9) - out * (1.8 - i * 0.75))
			_add(brow, "surprise", up * (4.5 - i * 0.78))
			_add(brow, "smile", up * 0.42)
			_add(brow, "blink_relax", -up * 0.36)
			_add(brow, "micro", up * (0.48 + sign_x * 0.21))
			_add(brow, "breath", up * 0.74)
			var lower: String = prefix+"Dlid_"+"ABC"[i]
			_add(lower, "smile", up * (0.9 if i == 1 else 0.57))
			_add(lower, "pain", up * 1.35)
		for i in 5:
			var lid: String = prefix+"Ulid_"+"ABCDE"[i]
			var lift: Vector3 = up * [0.26,0.78,1,0.74,0.31][i]
			_add(lid, "pain", -lift * 5.4)
			_add(lid, "frown", -lift * 1.05)
			_add(lid, "surprise", lift * 1.65)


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
			_joints.append({"side": side, "idx": idx, "axis": axis, "fan": fan,
				"rest": skeleton.get_bone_rest(idx).basis.get_rotation_quaternion(),
				"curl": curl, "angle": [0.23,0.14,0.04,-0.07,-0.19][i] if j == 0 else 0.0})
