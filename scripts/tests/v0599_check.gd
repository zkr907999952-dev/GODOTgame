extends SceneTree

# Compact 0.4.160 library excluding only the two updated clips.
const KEEP_HASH := "88bed1b8d12fcd9a399f3ac6109867d263d81be0e88e3e65b61b8177314379af"
const SWIM_CLIPS := ["swimTread", "swimBreast", "swimFreestyle"]


static func unchanged(raw: String, clips: Dictionary) -> bool:
	var start := raw.find('"clips":{') + 9
	var kept := PackedStringArray()
	var keys := clips.keys()
	for i in keys.size():
		var end := raw.find(',"' + keys[i+1] + '":', start) if i+1 < keys.size() else raw.length()-3
		if end < start:
			return false
		if keys[i] not in ["standIdle", "swimBreast"]:
			kept.append(raw.substr(start, end-start))
		start = end+1
	return (raw.get_slice('"clips":{', 0) + '"clips":{' + ",".join(kept) + "}}").sha256_text() == KEEP_HASH


static func audit_swimming(loco: SoftLoco) -> int:
	var raw := FileAccess.get_file_as_string(SoftLoco.CLIPS_PATH)
	var clips: Dictionary = JSON.parse_string(raw).clips
	var fails := int(clips.size() != 29 or not unchanged(raw, clips))
	var sk := loco.skeleton
	for key in SWIM_CLIPS:
		var clip: Dictionary = clips[key]
		fails += int(clip.n != 40 or clip.fmt != "quat" or clip.bones.size() != 19 or clip.bones.has("C_Head_a"))
		for track in clip.bones.values():
			if track.size() != 40:
				return fails + 1
			var a: Array = track[0]
			var b: Array = track[-1]
			var first := Quaternion(a[0], a[1], a[2], a[3])
			var last := Quaternion(b[0], b[1], b[2], b[3])
			fails += int(first.angle_to(last) >= .24)
		if key == "swimFreestyle":
			continue
		var gap := INF
		var margin := INF
		var widest := 0.
		for i in 80:
			var pose := loco.sample_clip(clip, i/80., true)
			for k in pose.poseQ:
				sk.set_bone_pose_rotation(loco.bone_idx[k], loco._soft_to_godot_pose(k, pose.poseQ[k]))
			sk.force_update_all_bone_transforms()
			for link in ["Hand_a", "Forearm_a", "UpperArm_a"]:
				var left := sk.get_bone_global_pose(sk.find_bone("L_"+link)).origin
				var right := sk.get_bone_global_pose(sk.find_bone("R_"+link)).origin
				margin = minf(margin, minf(left.x, -right.x))
				if link == "Hand_a":
					widest = maxf(widest, left.distance_to(right))
					gap = minf(gap, left.distance_to(right))
		print(key, " separation=", gap, " margin=", margin, " widest=", widest)
		fails += int(widest - gap < .1)
		fails += int(margin <= .06 or gap < (.26 if key == "swimTread" else .18))
	return fails


func _initialize():
	run.call_deferred()


func run():
	var body := preload("res://assets/characters/tifa/Tifa_Web_Skinned.glb").instantiate()
	root.add_child(body)
	var loco := SoftLoco.new()
	loco.setup(body.find_children("*", "Skeleton3D", true, false)[0])
	var fails := audit_swimming(loco)
	loco.free()
	body.free()
	print("v0599_check: fails=", fails)
	quit(int(fails > 0))
