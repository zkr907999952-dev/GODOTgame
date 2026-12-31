extends "res://tools/bake_npc_loco.gd"

func run() -> void:
	var config = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/retarget_map.json"))
	rest = read_rest(KIT + "kit_v5/parts/Vera.glb", parents)
	configure_retarget(config, read_rest("res://assets/characters/tifa/Tifa_Web_Skinned.glb", {}))
	var pairs := preload("res://scripts/interaction/pair_clip_player.gd").load_pairs("res://assets/characters/tifa/pair-clips.json")
	var library := AnimationLibrary.new()
	for key in pairs:
		if key.begins_with("pair_fisting_"):
			continue
		for role in ["A","B"]:
			var pair: Dictionary = pairs[key]
			var clip: Dictionary = pair[role]
			var anim := Animation.new()
			anim.length = pair.dur
			var loop: bool = key.ends_with("_loop")
			if loop:
				anim.loop_mode = Animation.LOOP_LINEAR
			var tracks := {}
			for joint in mapping:
				tracks[joint] = anim.add_track(Animation.TYPE_ROTATION_3D)
				anim.track_set_path(tracks[joint], "Skeleton3D:" + joint)
			var hip := anim.add_track(Animation.TYPE_POSITION_3D)
			anim.track_set_path(hip, "Skeleton3D:pelvis")
			var count := int(clip.n) if loop else int(clip.n)-1
			for i in count+1:
				var pose := sample_pose(config.joints, clip, float(i)/clip.n)
				var time := anim.length*i/count
				for joint in mapping:
					var local: Basis = pose[parents[joint]].basis.inverse() * pose[joint].basis
					anim.rotation_track_insert_key(tracks[joint], time, local.get_rotation_quaternion())
				anim.position_track_insert_key(hip, time, pose.Root.affine_inverse() * pose.pelvis.origin)
			library.add_animation(key+"_"+role, anim)
	sampler.free()
	if library.get_animation_list().size() != 36:
		quit(1)
		return
	quit(ResourceSaver.save(library, OUT+"npc_pair.res", ResourceSaver.FLAG_COMPRESS))
