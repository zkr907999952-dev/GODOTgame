extends RefCounted

const PUNCH := ["punch_jab_l", "punch_cross_r", "punch_hook_l", "punch_uppercut_r"]
const KICK := ["kick_roundhouse_r", "kick_front_l", "kick_spin_axe"]
const FADE := 0.10
const RESET := 0.9
static var clips: Dictionary = {}
var current := ""
var elapsed := 0.0
var kicking: bool:
	get:
		return current != "" and _last_kick
var _last_kick := false
var _next := 0
var _remaining := 0.0
var _hands := {}
var _entry := {}


func _init() -> void:
	if clips.is_empty():
		var data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/tifa/melee-clips.json"))
		if data is Dictionary:
			clips = data.clips


func press(loco, kick: bool) -> bool:
	if clips.is_empty():
		return false
	var sequence := KICK if kick else PUNCH
	if current != "":
		var window: Array = clips[current].events.cancel
		if kick != _last_kick or elapsed < window[0] or elapsed > window[1]:
			return false
		# Continue from the actual blended pose, including partial fade-out.
		var sk: Skeleton3D = loco.skeleton
		for bone in clips[current].bones:
			_entry[bone] = sk.get_bone_pose_rotation(loco.bone_idx[bone])
	else:
		if _remaining <= 0 or kick != _last_kick:
			_next = 0
		if loco.face_expression:
			_hands = loco.face_expression.capture_hand_targets()
			loco.face_expression.set_hand_pose("fist")
	current = sequence[_next]
	_next = (_next + 1) % sequence.size()
	_last_kick = kick
	elapsed = 0
	loco.clear_dance()
	return true


func tick(loco, delta: float, allowed: bool) -> void:
	if current == "":
		_remaining -= delta
		if not allowed:
			_remaining = 0
		return
	elapsed += delta
	if allowed and elapsed < clips[current].dur:
		loco.clear_dance()
		return
	if not _hands.is_empty() and loco.face_expression:
		loco.face_expression.restore_hand_targets(_hands)
	_hands = {}
	_entry.clear()
	current = ""
	_remaining = RESET if allowed else 0.0


func apply(loco) -> void:
	if current == "":
		return
	var clip: Dictionary = clips[current]
	# Non-loop SoftLoco uses u*n. Our last sample is exactly at dur.
	var u: float = elapsed / clip.dur * (clip.n - 1) / clip.n
	var pose: Dictionary = loco.sample_clip(clip, u, false).poseQ
	var sk: Skeleton3D = loco.skeleton
	var blend := smoothstep(0, FADE, elapsed)
	var release := smoothstep(0, FADE, clip.dur - elapsed)
	for bone in pose:
		if not kicking and (bone == "C_Hip_a" or "Leg" in bone or "Foreleg" in bone or "Foot" in bone):
			continue
		var idx: int = loco.bone_idx[bone]
		var base := sk.get_bone_pose_rotation(idx)
		var target: Quaternion = loco._soft_to_godot_pose(bone, pose[bone])
		var start: Quaternion = _entry.get(bone, base)
		sk.set_bone_pose_rotation(idx, base.slerp(start.slerp(target, blend), release))
		if bone == "C_Hip_a":
			var origin: Vector3 = loco.rest_origin[bone]
			sk.set_bone_pose_position(idx, sk.get_bone_pose_position(idx).lerp(origin, blend * release))
