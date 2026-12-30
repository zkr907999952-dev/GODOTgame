extends SceneTree
## Offline kit check. No project import or character assembly required.
const VERA := "/workspace/notes/wip/npc_mpfb/kit_v5/parts/Vera.glb"
const BASE := "res://assets/npc/anim/npc_loco"
var fails := 0
var rig: Skeleton3D
var player := AnimationPlayer.new()

func check(ok: bool, label: String):
	if not ok:
		fails += 1
		if fails < 6:
			push_error("FAIL " + label)

func _initialize():
	run.call_deferred()

func run():
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(VERA, state) != OK:
		player.free()
		push_error("Cannot read " + VERA)
		quit(1)
		return
	var scene := doc.generate_scene(state)
	rig = scene.find_children("*", "Skeleton3D", true, false)[0]
	rig.get_parent().remove_child(rig)
	scene.free()
	root.add_child(rig)
	root.add_child(player)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var library: AnimationLibrary = load(BASE + ".res")
	var meta = JSON.parse_string(FileAccess.get_file_as_string(BASE + ".json"))
	var ignored = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/retarget_map.json")).ignored_target
	player.add_animation_library("", library)
	check(rig.name == &"Skeleton3D" and rig.get_bone_count() == 53, "Vera rig")
	for key in ["idle", "walk", "run"]:
		var anim := library.get_animation(key)
		var info = meta.clips[key]
		check(anim.loop_mode == Animation.LOOP_LINEAR and is_equal_approx(anim.length, info.duration_s), key)
		check(anim.get_track_count() == 54 and anim.find_track("Skeleton3D:pelvis", Animation.TYPE_POSITION_3D) >= 0, "pelvis")
		for i in rig.get_bone_count():
			var path := NodePath("Skeleton3D:" + rig.get_bone_name(i))
			var track := anim.find_track(path, Animation.TYPE_ROTATION_3D)
			check(track >= 0, str(path))
			if track >= 0 and String(rig.get_bone_name(i)) in ignored:
				var bind := rig.get_bone_rest(i).basis.get_rotation_quaternion()
				for k in anim.track_get_key_count(track):
					check(bind.angle_to(anim.track_get_key_value(track, k)) < 0.002, str(path) + " rest")
		for t in anim.get_track_count():
			var n := anim.track_get_key_count(t)
			var first = anim.track_get_key_value(t, 0)
			var last = anim.track_get_key_value(t, n - 1)
			check(first.is_equal_approx(last), key + " seam " + str(anim.track_get_path(t)))
			for k in n:
				check(anim.track_get_key_value(t, k).is_finite(), key + " finite")
		measure(key, info, info.speed_mps)
		if key == "walk":
			measure(key, info, 1.2)
			measure(key, info, 1.5)
	print("npc_loco_check: fails=", fails)
	quit(int(fails > 0))

func measure(key, info, speed: float):
	player.stop()
	player.speed_scale = speed / info.speed_mps if speed > 0 else 1.0
	player.play(key)
	player.advance(0)
	var count := 480
	var dt: float = info.duration_s / (count * player.speed_scale)
	var previous := {}
	var total := 0.0
	var peak := 0.0
	var samples := 0
	var low := INF
	var high := -INF
	var lift := 0.0
	for i in range(count + 1):
		var u := float(i) / count
		if i > 0:
			player.advance(dt)
		for side in ["l", "r"]:
			var bone := rig.find_bone("foot_" + side)
			var foot := rig.get_bone_global_pose(bone)
			var bind := rig.get_bone_global_rest(bone)
			var sole := foot * (bind.affine_inverse() * Vector3(bind.origin.x, 0, bind.origin.z))
			var d := wrapf(u - info.stance_center_l - (0.5 if side == "r" else 0.0), -0.5, 0.5)
			var stance: bool = absf(d) <= info.stance_fraction * 0.5
			low = minf(low, sole.y)
			lift = maxf(lift, sole.y)
			# Include near-ground transitions even outside authored stance.
			if stance or sole.y <= 0.001:
				high = maxf(high, sole.y)
				if previous.has(side):
					var velocity: Vector3 = (sole - previous[side]) / dt + Vector3.BACK * speed
					var slip := Vector2(velocity.x, velocity.z).length()
					total += slip
					peak = maxf(peak, slip)
					samples += 1
				previous[side] = sole
			else:
				previous.erase(side)
	check(low >= -0.03 and high <= 0.1 and samples > 0, key + " ground")
	check(key == "idle" or lift > 0.02, key + " swing")
	check(total / maxf(samples, 1) < 0.02 and peak < 0.2, key + " slip")
	print("%s %.4f m/s min_y=%.5f contact_max_y=%.5f lift=%.4f n=%d slip mean=%.5f peak=%.5f m/s" % [key, speed, low, high, lift, samples, total / maxf(samples, 1), peak])
