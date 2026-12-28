extends RefCounted


static func load_pairs(path: String) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return {}
	for id in data:
		if not data[id] is Dictionary or not valid(data[id]):
			return {}
	return data


static func valid(pair: Dictionary) -> bool:
	for role in ["A","B"]:
		if not pair.get(role) is Dictionary:
			return false
		var clip: Dictionary = pair[role]
		var n := int(clip.get("n",0))
		var tracks: Dictionary = clip.get("bones",{})
		if n < 1 or clip.get("hipY",[]).size()!=n or tracks.size()!=19 or tracks.has("C_Head_a"):
			return false
		for bone in tracks:
			if bone not in SoftLoco.LOCO_BONES:
				return false
			var frames: Array = tracks[bone]
			if frames.size()!=n:
				return false
			for frame in frames:
				if frame.size() not in [3,4]:
					return false
	return true


static func apply(actor: Node, clip: Dictionary, phase: float, weight: float, loop := true) -> void:
	var sk: Skeleton3D = actor.get_skeleton()
	var loco = actor.get_loco()
	var sample: Dictionary = loco.sample_clip(clip,phase if loop else phase*(clip.n-1)/clip.n,loop)
	for bone in sample.poseQ:
		var i := sk.find_bone(bone)
		var q: Quaternion = loco._soft_to_godot_pose(bone,sample.poseQ[bone])
		sk.set_bone_pose_rotation(i,sk.get_bone_pose_rotation(i).slerp(q,weight))
	var hip := sk.find_bone("C_Hip_a")
	var pos: Vector3 = sk.get_bone_rest(hip).origin + Vector3.UP*sample.hipY
	sk.set_bone_pose_position(hip,sk.get_bone_pose_position(hip).lerp(pos,weight))
