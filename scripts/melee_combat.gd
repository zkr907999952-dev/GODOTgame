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
var swing_id := 0
var _targets := {}
var _previous := Vector3.INF
var _previous_time := 0.0
var _aim := 0.0
var _volume := CapsuleShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


func _init() -> void:
	_query.shape = _volume
	_query.collision_mask = preload("res://scripts/character_hitboxes.gd").HITBOX_LAYER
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
	swing_id += 1
	_targets.clear()
	_previous = Vector3.INF
	_previous_time = 0.0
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


func apply(loco, pitch := 0.0, delta := 0.0) -> void:
	if current == "":
		return
	var desired := clampf(pitch, -0.38, 0.38)
	_aim = desired if elapsed <= delta else lerpf(_aim, desired, 1.0 - exp(-24.0 * delta))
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
		var local: Quaternion = pose[bone]
		# Soft rig faces +Z. Pitch the chest slightly and let the arms follow
		# from their sockets. The existing entry/release blend includes aim.
		if not kicking:
			if bone == "C_Spine_a":
				local = Quaternion(Vector3.RIGHT, -_aim * 0.25) * local
			elif "Shoulder" in bone:
				local = Quaternion(Vector3.RIGHT, -_aim * 0.75) * local
		var target: Quaternion = loco._soft_to_godot_pose(bone, local)
		var start: Quaternion = _entry.get(bone, base)
		sk.set_bone_pose_rotation(idx, base.slerp(start.slerp(target, blend), release))
		if bone == "C_Hip_a":
			var origin: Vector3 = loco.rest_origin[bone]
			sk.set_bone_pose_position(idx, sk.get_bone_pose_position(idx).lerp(origin, blend * release))


# Sprint and jump move the eye relative to the rig. Keep the whole wrist-to-
# knuckle segment clear by opening the arm at its socket, preserving elbow flexion.
func _clear_guard(sk: Skeleton3D, eye: Vector3) -> void:
	for side in ["L_", "R_"]:
		var wrist := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(side+"Hand_a")).origin
		var fist := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(side+"Middle_a")).origin
		var near := Geometry3D.get_closest_point_to_segment(eye, wrist, fist)
		const GAP := 0.17
		if near.distance_squared_to(eye) >= GAP * GAP:
			continue
		var arm := sk.find_bone(side+"UpperArm_a")
		var socket := sk.global_transform * sk.get_bone_global_pose(arm).origin
		var u := eye - socket
		var v := near - socket
		var cosine := (u.length_squared() + v.length_squared() - GAP * GAP) / (2 * u.length() * v.length())
		var extra := acos(clampf(cosine, -1, 1)) - u.angle_to(v)
		var parent := sk.global_transform * sk.get_bone_global_pose(sk.get_bone_parent(arm))
		var axis := (parent.basis.inverse() * u.cross(v)).normalized()
		if axis.is_normalized():
			sk.set_bone_pose_rotation(arm, Quaternion(axis, extra) * sk.get_bone_pose_rotation(arm))


func sweep(player, loco) -> void:
	if current == "":
		return
	var events: Dictionary = clips[current].events
	var limb: String = events.limb + "_a"
	var sk: Skeleton3D = loco.skeleton
	_clear_guard(sk, player._camera.global_position)
	var point := sk.global_transform * sk.get_bone_global_pose(loco.bone_idx[limb]).origin
	var start := _previous if _previous.is_finite() else point
	var since := _previous_time
	_previous = point
	_previous_time = elapsed
	if elapsed < events.hit[0] or elapsed > events.hit[1] or elapsed <= since:
		return
	# A sphere swept over the active fraction of this physics step is a capsule.
	# Include initial overlaps and collect all targets, even on the same frame.
	var a := start.lerp(point, clampf((events.hit[0] - since) / (elapsed - since), 0, 1))
	var b := point
	var motion := b - a
	var dir := motion.normalized()
	var axis := Basis.IDENTITY
	if motion.length_squared() > 1e-10:
		axis = Basis(Quaternion(Vector3.UP, dir))
	else:
		dir = Basis(Vector3.UP, player._yaw) * Vector3.FORWARD
	_volume.radius = 0.095 if kicking else 0.08
	_volume.height = 2 * _volume.radius + motion.length()
	_query.transform = Transform3D(axis, (a + b) * 0.5)
	var own = player.get_hitboxes()
	if own:
		_query.exclude = own.rids()
	var space := sk.get_world_3d().direct_space_state
	for result in space.intersect_shape(_query, 128):
		var col: StaticBody3D = result.collider as StaticBody3D
		if not col or not col.has_meta("hitbox_host"):
			continue
		var target: Node = col.get_meta("hitbox_host")
		if not is_instance_valid(target) or target == player or not target.is_in_group("clone_dolls"):
			continue
		var id := target.get_instance_id()
		if _targets.has(id):
			continue
		_targets[id] = true
		var bone: String = col.get_meta("hitbox_bone")
		var zone := preload("res://scripts/combat_damage.gd").zone_from_bone(bone)
		var hit := Geometry3D.get_closest_point_to_segment(col.global_position, a, b) if a != b else a
		player.melee_hit.emit({"target": target, "collider": col, "bone": bone, "zone": zone,
			"limb": limb, "hit": hit, "dir": dir, "clip": current, "swing_id": swing_id})
