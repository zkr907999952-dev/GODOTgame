extends RefCounted
class_name FaceExpression
## 0.4.111 / t254u：面部骨骼表情层 + 张嘴 + 手部姿态（不改 GLB / 无形态键）。
## 叠加顺序：SoftLoco 身体 → SoftSecondary（呼吸/注视/眨眼）→ FaceExpression → 内窥镜张嘴（需要时覆盖）。

const SoftSecondaryScript = preload("res://scripts/soft_secondary.gd")

## 与 endoscope_mode 对齐的张嘴幅度（米）。
const MOUTH_DOWN := 0.013
const MOUTH_UP := 0.003
const MOUTH_SPEED := 2.8
const MOUTH_LOWER := [
	"C_Chin", "C_Dlip", "L_Dlip_A", "L_Dlip_B", "R_Dlip_A", "R_Dlip_B",
	"C_Dlipin", "L_Dlipin_A", "L_Dlipin_B", "R_Dlipin_A", "R_Dlipin_B",
	"C_Dlipout", "L_Dlipout_A", "L_Dlipout_B", "R_Dlipout_A", "R_Dlipout_B",
]
const MOUTH_UPPER := [
	"C_Ulip", "L_Ulip_A", "L_Ulip_B", "R_Ulip_A", "R_Ulip_B",
	"C_Ulipin", "L_Ulipin_A", "L_Ulipin_B", "R_Ulipin_A", "R_Ulipin_B", "C_Ulipout",
]
const MOUTH_LOWER_INNER := {"C_Dteeth": 1.0, "C_Tongtip": 0.8, "C_Tongroot": 0.4}
const MOUTH_UPPER_INNER := {"C_Uteeth": 1.0}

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
var _preset_w: float = 1.0
var _blend: float = 0.0
var _target_blend: float = 0.0
var _mouth_user: float = 0.0 ## UI / API 张嘴 0..1
var _mouth_expr: float = 0.0 ## 当前表情自带张嘴
var _mouth_external: float = 0.0 ## 内窥镜等外部要求
var _mouth_applied: float = 0.0
var _hand_id: String = "relax"
var _hand_w: float = 0.0
var _hand_target: float = 0.0

var _rng := RandomNumberGenerator.new()
var _micro_t: float = 0.0
var _micro_next: float = 1.2
var _micro_amt: float = 0.0
var _micro_kind: int = 0

## bone -> rest origin / delta parent-space
var _face_bones: Dictionary = {} ## name -> {idx, rest:Vector3, deltas:Dictionary[preset]->Vector3}
var _mouth_bones: Array = [] ## [idx, rest, delta]
var _hand_rest_q: Dictionary = {} ## name -> Quaternion rest local
var _up_s: Vector3 = Vector3.UP
var _right_s: Vector3 = Vector3.RIGHT
var _fwd_s: Vector3 = Vector3.FORWARD
var _unit: float = 1.0
var _ready: bool = false


func setup(skel: Skeleton3D, sec: RefCounted = null) -> bool:
	skeleton = skel
	secondary = sec
	_ready = false
	_face_bones.clear()
	_mouth_bones.clear()
	_hand_rest_q.clear()
	if skel == null:
		return false
	_rng.randomize()
	if not _compute_head_axes():
		return false
	_build_mouth_bones()
	_build_face_deltas()
	_cache_hand_rest()
	_ready = not _face_bones.is_empty() or not _mouth_bones.is_empty()
	return _ready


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
	return str(HAND_LABELS.get(id, id))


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
	_preset_id = id
	_preset_w = clampf(strength, 0.0, 1.0)
	_target_blend = 0.0 if id == "neutral" else _preset_w
	if id == "blink" and secondary != null and secondary.has_method("blink_now"):
		secondary.call("blink_now")
		_target_blend = 0.0
		_preset_id = "neutral"
	_mouth_expr = _preset_mouth(id) * _preset_w
	if id == "pant" and secondary != null and secondary.has_method("set_breath_boost"):
		secondary.call("set_breath_boost", maxf(float(secondary.get("breath_boost")), 0.55 * _preset_w))


func clear_expression() -> void:
	set_expression("neutral", 1.0)
	_mouth_user = 0.0
	_mouth_expr = 0.0


func set_mouth_open(amount: float) -> void:
	_mouth_user = clampf(amount, 0.0, 1.0)


func set_external_mouth(amount: float) -> void:
	## 内窥镜等：与用户/表情取 max；升高时立即写入，降低时留给 update 平滑。
	_mouth_external = clampf(amount, 0.0, 1.0)
	var want := maxf(_mouth_user, maxf(_mouth_expr, _mouth_external))
	if want >= _mouth_applied:
		_mouth_applied = want
	if _ready and skeleton != null and is_instance_valid(skeleton):
		_apply_mouth(_mouth_applied)


func set_hand_pose(id_or_name: String, strength: float = 1.0) -> void:
	var id := _resolve_hand(id_or_name)
	if id.is_empty():
		return
	_hand_id = id
	_hand_target = 0.0 if id == "relax" else clampf(strength, 0.0, 1.0)


func clear_hand_pose() -> void:
	set_hand_pose("relax", 1.0)


func update(delta: float) -> void:
	if not enabled or not _ready or skeleton == null or not is_instance_valid(skeleton):
		return
	var d := clampf(delta, 0.0, 0.1)
	_blend = move_toward(_blend, _target_blend, d * 3.2)
	_update_micro(d)
	_apply_face(_blend, _micro_amt)
	var want_mouth := maxf(_mouth_user, maxf(_mouth_expr, _mouth_external))
	_mouth_applied = move_toward(_mouth_applied, want_mouth, MOUTH_SPEED * d)
	_apply_mouth(_mouth_applied)
	if not hand_locked:
		_hand_w = move_toward(_hand_w, _hand_target, d * 4.0)
		_apply_hand(_hand_id, _hand_w)


func debug_state() -> Dictionary:
	return {
		"preset": _preset_id,
		"blend": _blend,
		"mouth": _mouth_applied,
		"mouth_user": _mouth_user,
		"mouth_expr": _mouth_expr,
		"mouth_external": _mouth_external,
		"hand": _hand_id,
		"hand_w": _hand_w,
		"ready": _ready,
		"face_bones": _face_bones.size(),
		"mouth_bones": _mouth_bones.size(),
	}


# ------------------------------------------------------------------ internals

func _resolve_preset(s: String) -> String:
	var t := s.strip_edges()
	if PRESET_LABELS.has(t):
		return t
	for k in PRESET_LABELS.keys():
		if str(PRESET_LABELS[k]) == t:
			return str(k)
	return ""


func _resolve_hand(s: String) -> String:
	var t := s.strip_edges()
	if HAND_LABELS.has(t):
		return t
	for k in HAND_LABELS.keys():
		if str(HAND_LABELS[k]) == t:
			return str(k)
	return ""


func _preset_mouth(id: String) -> float:
	match id:
		"pant":
			return 0.28
		"surprise":
			return 0.22
		"pain":
			return 0.08
		"smile":
			return 0.04
		_:
			return 0.0


func _compute_head_axes() -> bool:
	var head := skeleton.find_bone("C_Head_a")
	var neck := skeleton.find_bone("C_Neck_a")
	if head < 0 or neck < 0:
		return false
	var up := skeleton.get_bone_global_rest(head).origin - skeleton.get_bone_global_rest(neck).origin
	if up.length_squared() < 1e-12:
		return false
	_up_s = up.normalized()
	# 头 rest 的右/前：用全局 basis。
	var hb: Basis = skeleton.get_bone_global_rest(head).basis
	_right_s = hb.x.normalized()
	_fwd_s = hb.z.normalized()
	var sc := skeleton.global_transform.basis.get_scale()
	_unit = 1.0 / maxf(absf(sc.y), 1e-6)
	return true


func _parent_delta(bone_name: String, world_delta_m: Vector3) -> Vector3:
	var b := skeleton.find_bone(bone_name)
	if b < 0:
		return Vector3.ZERO
	var par := skeleton.get_bone_parent(b)
	var pb: Basis = skeleton.get_bone_global_rest(par).basis if par >= 0 else Basis.IDENTITY
	return pb.inverse() * (world_delta_m * _unit)


func _ensure_face_bone(name: String) -> void:
	if _face_bones.has(name):
		return
	var b := skeleton.find_bone(name)
	if b < 0:
		return
	_face_bones[name] = {
		"idx": b,
		"rest": skeleton.get_bone_rest(b).origin,
		"deltas": {},
	}


func _set_delta(preset: String, name: String, world_delta_m: Vector3) -> void:
	_ensure_face_bone(name)
	if not _face_bones.has(name):
		return
	(_face_bones[name]["deltas"] as Dictionary)[preset] = _parent_delta(name, world_delta_m)


func _build_face_deltas() -> void:
	# 幅度保守（毫米级），避免恐怖谷；可按真机再调。
	# 微笑
	_set_delta("smile", "L_Ucor", _up_s * 0.0035 + _right_s * -0.0015 + _fwd_s * -0.0008)
	_set_delta("smile", "R_Ucor", _up_s * 0.0035 + _right_s * 0.0015 + _fwd_s * -0.0008)
	_set_delta("smile", "L_Dcor", _up_s * 0.0020 + _right_s * -0.0010)
	_set_delta("smile", "R_Dcor", _up_s * 0.0020 + _right_s * 0.0010)
	_set_delta("smile", "L_Cheek_A", _right_s * -0.0022 + _fwd_s * 0.0012 + _up_s * 0.0010)
	_set_delta("smile", "R_Cheek_A", _right_s * 0.0022 + _fwd_s * 0.0012 + _up_s * 0.0010)
	_set_delta("smile", "L_Cheek_B", _right_s * -0.0016 + _up_s * 0.0008)
	_set_delta("smile", "R_Cheek_B", _right_s * 0.0016 + _up_s * 0.0008)
	_set_delta("smile", "L_Laughline_A", _up_s * 0.0012 + _fwd_s * 0.0006)
	_set_delta("smile", "R_Laughline_A", _up_s * 0.0012 + _fwd_s * 0.0006)
	_set_delta("smile", "L_Dlid_A", _up_s * 0.0006)
	_set_delta("smile", "R_Dlid_A", _up_s * 0.0006)
	# 皱眉
	_set_delta("frown", "L_Brow_A", _up_s * -0.0028 + _right_s * 0.0018)
	_set_delta("frown", "R_Brow_A", _up_s * -0.0028 + _right_s * -0.0018)
	_set_delta("frown", "L_Brow_B", _up_s * -0.0022 + _right_s * 0.0010)
	_set_delta("frown", "R_Brow_B", _up_s * -0.0022 + _right_s * -0.0010)
	_set_delta("frown", "C_Glabella", _fwd_s * 0.0010 + _up_s * -0.0012)
	_set_delta("frown", "L_Glabella", _right_s * 0.0008 + _up_s * -0.0010)
	_set_delta("frown", "R_Glabella", _right_s * -0.0008 + _up_s * -0.0010)
	# 疼痛
	_set_delta("pain", "L_Brow_A", _up_s * -0.0032 + _right_s * 0.0012)
	_set_delta("pain", "R_Brow_A", _up_s * -0.0032 + _right_s * -0.0012)
	_set_delta("pain", "L_Brow_B", _up_s * -0.0024)
	_set_delta("pain", "R_Brow_B", _up_s * -0.0024)
	_set_delta("pain", "L_Ucor", _up_s * -0.0020 + _right_s * -0.0006)
	_set_delta("pain", "R_Ucor", _up_s * -0.0020 + _right_s * 0.0006)
	_set_delta("pain", "L_Dcor", _up_s * -0.0014)
	_set_delta("pain", "R_Dcor", _up_s * -0.0014)
	_set_delta("pain", "C_Glabella", _fwd_s * 0.0012 + _up_s * -0.0015)
	_set_delta("pain", "L_Ulid_A", _up_s * -0.0009) # 微眯：上睑略下（眨眼系统仍占主导）
	_set_delta("pain", "R_Ulid_A", _up_s * -0.0009)
	# 喘息：轻微鼻翼/唇放松，张嘴另计
	_set_delta("pant", "L_Nose_A", _right_s * -0.0006 + _fwd_s * 0.0005)
	_set_delta("pant", "R_Nose_A", _right_s * 0.0006 + _fwd_s * 0.0005)
	_set_delta("pant", "C_Dlip", _up_s * -0.0010)
	_set_delta("pant", "L_Dlip_A", _up_s * -0.0008)
	_set_delta("pant", "R_Dlip_A", _up_s * -0.0008)
	# 惊讶
	_set_delta("surprise", "L_Brow_A", _up_s * 0.0036 + _right_s * -0.0006)
	_set_delta("surprise", "R_Brow_A", _up_s * 0.0036 + _right_s * 0.0006)
	_set_delta("surprise", "L_Brow_B", _up_s * 0.0028)
	_set_delta("surprise", "R_Brow_B", _up_s * 0.0028)
	_set_delta("surprise", "L_Brow_C", _up_s * 0.0020)
	_set_delta("surprise", "R_Brow_C", _up_s * 0.0020)
	_set_delta("surprise", "C_Forehead", _up_s * 0.0010)
	_set_delta("surprise", "L_Ulid_B", _up_s * 0.0008)
	_set_delta("surprise", "R_Ulid_B", _up_s * 0.0008)
	# 待机微表情：复用微笑/皱眉的弱混合，不单独建大表
	for n in ["L_Ucor", "R_Ucor", "L_Brow_B", "R_Brow_B", "L_Cheek_A", "R_Cheek_A"]:
		_ensure_face_bone(n)


func _build_mouth_bones() -> void:
	_mouth_bones.clear()
	var groups: Array = []
	for nm in MOUTH_LOWER:
		groups.append([nm, -MOUTH_DOWN])
	for nm in MOUTH_UPPER:
		groups.append([nm, MOUTH_UP])
	for nm in MOUTH_LOWER_INNER.keys():
		groups.append([nm, -MOUTH_DOWN * float(MOUTH_LOWER_INNER[nm])])
	for nm in MOUTH_UPPER_INNER.keys():
		groups.append([nm, MOUTH_UP * float(MOUTH_UPPER_INNER[nm])])
	for grp in groups:
		var b := skeleton.find_bone(str(grp[0]))
		if b < 0:
			continue
		var par := skeleton.get_bone_parent(b)
		var pb: Basis = skeleton.get_bone_global_rest(par).basis if par >= 0 else Basis.IDENTITY
		var d_s: Vector3 = _up_s * float(grp[1]) * _unit
		_mouth_bones.append([b, skeleton.get_bone_rest(b).origin, pb.inverse() * d_s])


func _cache_hand_rest() -> void:
	_hand_rest_q.clear()
	for side in ["L", "R"]:
		for digit in ["Thumb", "Index", "Middle", "Ring", "Pinky"]:
			for joint in ["a", "b", "c"]:
				var nm := "%s_%s_%s" % [side, digit, joint]
				var bi := skeleton.find_bone(nm)
				if bi < 0:
					continue
				_hand_rest_q[nm] = skeleton.get_bone_rest(bi).basis.get_rotation_quaternion()


func _update_micro(d: float) -> void:
	if not micro_enabled or _target_blend > 0.05:
		_micro_amt = move_toward(_micro_amt, 0.0, d * 2.0)
		return
	_micro_t += d
	if _micro_t >= _micro_next:
		_micro_t = 0.0
		_micro_next = 1.4 + _rng.randf() * 2.8
		_micro_kind = _rng.randi_range(0, 2)
		_micro_amt = 0.18 + _rng.randf() * 0.22
	else:
		_micro_amt = move_toward(_micro_amt, 0.0, d * 0.35)


func _apply_face(w: float, micro: float) -> void:
	# 先回到 rest，再叠加当前预设与微表情，避免残留。
	for name in _face_bones.keys():
		var info: Dictionary = _face_bones[name]
		var idx: int = int(info["idx"])
		var rest: Vector3 = info["rest"]
		var delta := Vector3.ZERO
		var deltas: Dictionary = info["deltas"]
		if w > 0.001 and deltas.has(_preset_id):
			delta += (deltas[_preset_id] as Vector3) * w
		if micro > 0.001 and _preset_id == "neutral":
			# 微表情：交替轻微笑 / 轻皱眉
			var mid := "smile" if (_micro_kind % 2) == 0 else "frown"
			if deltas.has(mid):
				delta += (deltas[mid] as Vector3) * micro * 0.55
			elif _face_bones.has(name):
				# 对未标定骨，用微笑表里同名弱推
				pass
		# idle_micro 预设：持续弱微笑
		if _preset_id == "idle_micro" and w > 0.001:
			if deltas.has("smile"):
				delta += (deltas["smile"] as Vector3) * w * 0.45
			elif name.begins_with("L_Ucor") or name.begins_with("R_Ucor"):
				pass
		skeleton.set_bone_pose_position(idx, rest + delta)


func _apply_mouth(amt: float) -> void:
	var k := smoothstep(0.0, 1.0, clampf(amt, 0.0, 1.0))
	for e in _mouth_bones:
		var idx: int = int(e[0])
		var rest: Vector3 = e[1]
		var delta: Vector3 = e[2]
		skeleton.set_bone_pose_position(idx, rest + delta * k)


func _apply_hand(pose_id: String, w: float) -> void:
	if _hand_rest_q.is_empty():
		return
	var curls: Dictionary = _hand_curl_table(pose_id)
	for side in ["L", "R"]:
		for digit in curls.keys():
			var curl: float = float(curls[digit]) * w
			var joints := [
				["a", 0.08 + 1.15 * curl],
				["b", 0.10 + 1.35 * curl],
				["c", 0.06 + 1.05 * curl],
			]
			for j in joints:
				var nm := "%s_%s_%s" % [side, digit, j[0]]
				if not _hand_rest_q.has(nm):
					continue
				var bi := skeleton.find_bone(nm)
				if bi < 0:
					continue
				var rest_q: Quaternion = _hand_rest_q[nm]
				var axis := _finger_curl_axis(side, digit, str(j[0]))
				var q := rest_q
				if axis.length_squared() > 1e-10 and float(j[1]) > 0.001:
					q = rest_q * Quaternion(axis.normalized(), float(j[1]))
				var rest_xf := skeleton.get_bone_rest(bi)
				skeleton.set_bone_pose_rotation(bi, q)
				# keep pose position/scale at rest
				skeleton.set_bone_pose_position(bi, rest_xf.origin)
				skeleton.set_bone_pose_scale(bi, rest_xf.basis.get_scale())


func _hand_curl_table(pose_id: String) -> Dictionary:
	match pose_id:
		"fist":
			return {"Thumb": 0.55, "Index": 1.0, "Middle": 1.05, "Ring": 1.08, "Pinky": 1.1}
		"half":
			return {"Thumb": 0.28, "Index": 0.45, "Middle": 0.55, "Ring": 0.58, "Pinky": 0.6}
		"open":
			return {"Thumb": -0.08, "Index": -0.05, "Middle": -0.05, "Ring": -0.05, "Pinky": -0.05}
		_:
			return {"Thumb": 0.12, "Index": 0.08, "Middle": 0.16, "Ring": 0.18, "Pinky": 0.2}


func _finger_curl_axis(side: String, digit: String, joint: String) -> Vector3:
	# 用 rest 链方向 × 手掌大致法线，得到弯曲轴；失败则用局部 X。
	var nm := "%s_%s_%s" % [side, digit, joint]
	var bi := skeleton.find_bone(nm)
	if bi < 0:
		return Vector3.RIGHT
	var child := -1
	for c in skeleton.get_bone_children(bi):
		child = c
		break
	var origin := skeleton.get_bone_global_rest(bi).origin
	var tip: Vector3
	if child >= 0:
		tip = skeleton.get_bone_global_rest(child).origin
	else:
		var par := skeleton.get_bone_parent(bi)
		tip = origin + (origin - skeleton.get_bone_global_rest(par).origin)
	var bone_dir := tip - origin
	if bone_dir.length_squared() < 1e-12:
		return Vector3.RIGHT
	var hand_bi := skeleton.find_bone("%s_Hand_a" % side)
	var palm := Vector3.FORWARD
	if hand_bi >= 0:
		palm = skeleton.get_bone_global_rest(hand_bi).basis.z
	var ax := bone_dir.normalized().cross(palm.normalized())
	if ax.length_squared() < 1e-10:
		ax = bone_dir.normalized().cross(_up_s)
	if ax.length_squared() < 1e-10:
		return Vector3.RIGHT
	# 转到父空间
	var par := skeleton.get_bone_parent(bi)
	var pb: Basis = skeleton.get_bone_global_rest(par).basis if par >= 0 else Basis.IDENTITY
	return (pb.inverse() * ax).normalized()
