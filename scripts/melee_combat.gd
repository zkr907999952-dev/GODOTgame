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
var _drive := 0.0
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


func apply(loco, pitch := 0.0, _delta := 0.0) -> void:
	if current == "":
		return
	var clip: Dictionary = clips[current]
	var cock := 0.0
	var phase: float = elapsed / clip.dur
	if not kicking:
		var apex: float = clip.events.apex
		var contact: float = clip.events.contact
		var load := smoothstep(apex - 0.095, apex, elapsed)
		cock = smoothstep(0, apex - 0.08, elapsed) * (1.0 - load)
		load *= load
		var retract := smoothstep(apex + 0.033, clip.dur - 0.045, elapsed)
		phase = contact * load + (1.0 - contact) * retract
		_drive = load * (1.0 - retract)
	# Non-loop SoftLoco uses u*n. Our last sample is exactly at dur.
	var u: float = phase * (clip.n - 1) / clip.n
	var sample: Dictionary = loco.sample_clip(clip, u, false)
	var pose: Dictionary = sample.poseQ
	var sk: Skeleton3D = loco.skeleton
	var blend := smoothstep(0, FADE if kicking else 0.06, elapsed)
	var release := smoothstep(0, FADE if kicking else 0.06, clip.dur - elapsed)
	for bone in pose:
		if not kicking and (bone == "C_Hip_a" or "Leg" in bone or "Foreleg" in bone or "Foot" in bone):
			continue
		var idx: int = loco.bone_idx[bone]
		var base := sk.get_bone_pose_rotation(idx)
		var local: Quaternion = pose[bone]
		# Source torso yaw winds the striking shoulder forward. Add a short
		# lean from the lower spine, easing off when looking upward.
		if not kicking and bone == "C_Spine_a":
			var lean := 0.245 if current == "punch_cross_r" else 0.205
			local = Quaternion(Vector3.RIGHT, (lean - pitch * 0.12) * _drive) * local
		if not kicking and bone == clip.events.limb.left(2) + "Shoulder_a":
			local = Quaternion(Vector3.UP, (0.42 if bone.begins_with("L") else -0.42) * cock) * local
		var target: Quaternion = loco._soft_to_godot_pose(bone, local)
		var start: Quaternion = _entry.get(bone, base)
		sk.set_bone_pose_rotation(idx, base.slerp(start.slerp(target, blend), release))
		if bone == "C_Hip_a":
			var origin: Vector3 = loco.rest_origin[bone]
			origin.y += sample.hipY
			sk.set_bone_pose_position(idx, sk.get_bone_pose_position(idx).lerp(origin, blend * release))


# Work in chest space so nonuniform breathing scale cannot shear the IK chain.
func _point(sk: Skeleton3D, parent: Basis, joint: int, child: int, direction: Vector3, weight: float) -> Basis:
	var q := sk.get_bone_pose_rotation(joint)
	var link := q * sk.get_bone_pose_position(child)
	var turn := Quaternion(link.normalized(), (parent.inverse() * direction).normalized())
	q = (Quaternion.IDENTITY.slerp(turn, weight) * q).normalized()
	sk.set_bone_pose_rotation(joint, q)
	return parent * Basis(q)


func _strike(sk: Skeleton3D, cam: Camera3D, side: String) -> void:
	if _drive <= 0:
		return
	var shoulder := sk.find_bone(side+"Shoulder_a")
	var chest := sk.global_transform * sk.get_bone_global_pose(sk.get_bone_parent(shoulder))
	var view := chest.affine_inverse() * cam.global_transform
	var ray := -view.basis.z.normalized()
	var sign_x := -1.0 if side == "L_" else 1.0
	var arm := sk.find_bone(side+"UpperArm_a")
	var elbow := sk.find_bone(side+"Forearm_a")
	var hand := sk.find_bone(side+"Hand_a")
	# Scapular protraction. SoftLoco restores rest positions before each pass.
	var socket := sk.get_bone_pose_position(shoulder)
	socket += ray * _drive * (0.065 if current == "punch_jab_l" else 0.05 if current == "punch_cross_r" else 0.033)
	sk.set_bone_pose_position(shoulder, socket)
	var desired := view.origin + ray * 0.40
	var basis := _point(sk, Basis.IDENTITY, shoulder, arm, desired - socket, _drive * 0.85)
	var root := socket + basis * sk.get_bone_pose_position(arm)
	var a := sk.get_bone_pose_position(elbow).length()
	var b := sk.get_bone_pose_position(hand).length()
	# Intersect the view ray with the arm's reach sphere, reserving slight flex.
	var offset := root - view.origin
	var radius := a + b - 0.002
	var reach := offset.dot(ray) + sqrt(maxf(0, radius*radius - offset.cross(ray).length_squared()))
	var goal := view.origin + ray * clampf(reach, 0.18, 0.44)
	var axis := (goal - root).normalized()
	var d := clampf(root.distance_to(goal), absf(a-b)+0.001, radius)
	var along := (a*a - b*b + d*d) / (2*d)
	var lateral := 2.2 if current == "punch_hook_l" else 0.55
	var pole := view.basis * Vector3(sign_x*lateral, -1, 0.3)
	var bend := axis * along + pole.slide(axis).normalized() * sqrt(maxf(0, a*a - along*along))
	basis = _point(sk, basis, arm, elbow, bend, _drive)
	basis = _point(sk, basis, elbow, hand, axis*d - bend, _drive)
	_point(sk, basis, hand, sk.find_bone(side+"Middle_a"), ray, _drive)


func fov_impulse() -> float:
	if current == "" or kicking:
		return 0.0
	var age: float = elapsed - clips[current].events.apex
	return 1.25 * smoothstep(-0.017, 0, age) * (1.0 - smoothstep(0, 0.10, age))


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
	if not kicking:
		_strike(sk, player._camera, limb.left(2))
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
