extends SceneTree

const Combat := preload("res://scripts/melee_combat.gd")
const LOOPS := ["walk", "standIdle", "crouchWalk", "crouchIdle", "proneIdle", "proneWalk", "crawl"]
var fails := 0
var loco := SoftLoco.new()


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error("FAIL " + label)
		fails += 1


func audit(id: String, c: Dictionary, loop: bool) -> void:
	var n := int(c.n)
	check(not loop or (n >= 24 and n <= 40), id + " density")
	check(c.bones.size() == 19 and not c.bones.has("C_Head_a") and c.hipY.size() == n, id)
	var norm_error := 0.0
	var seam := 0.0
	var movement := {}
	for bone in loco.clips.dance1.bones:
		var track: Array = c.bones.get(bone, [])
		check(track.size() == n, id + bone)
		if track.size() != n:
			return
		var start := Quaternion.IDENTITY
		movement[bone] = 0.0
		for i in n:
			var a: Array = track[i]
			var q := Quaternion(a[0], a[1], a[2], a[3])
			norm_error = maxf(norm_error, absf(q.length()-1))
			check(q.is_finite() and absf(q.length()-1) < 0.00001, id + bone)
			if i == 0:
				start = q
			movement[bone] = maxf(movement[bone], start.angle_to(q))
			if loop and i == n-1:
				seam = maxf(seam, start.angle_to(q))
	if loop:
		check(seam < deg_to_rad(10) and absf(c.hipY[0]-c.hipY[-1]) < 0.035, id + " seam")
		check(loco.sample_clip(c, 1.0, true) == loco.sample_clip(c, 0.0, true), id + " wrap")
		for k in ["C_Hip_a", "L_Shoulder_a", "R_Shoulder_a", "L_Hand_a", "R_Hand_a"]:
			check(movement[k] > 0.003, id + k + " motion")
	var floor_gap := INF
	var eye_gap := INF
	var torso_gap := INF
	var sk := loco.skeleton
	for i in n*2:
		var pose := loco.sample_clip(c, i/(2.0*n), loop)
		check(is_finite(pose.hipY), id + " height")
		for k in pose.poseQ:
			sk.set_bone_pose_rotation(loco.bone_idx[k], loco._soft_to_godot_pose(k, pose.poseQ[k]))
		sk.set_bone_pose_position(loco.bone_idx.C_Hip_a, loco.rest_origin.C_Hip_a + Vector3.UP*pose.hipY)
		sk.force_update_all_bone_transforms()
		var joints := {}
		for k in loco.bone_idx:
			var point := sk.get_bone_global_pose(loco.bone_idx[k]).origin
			joints[k] = point
			floor_gap = minf(floor_gap, point.y)
			if "Hand" in k:
				eye_gap = minf(eye_gap, point.distance_to(Vector3(0, 1.54, 0.248)))
		for side in ["L_", "R_"]:
			var arm: Vector3 = joints[side+"UpperArm_a"]
			var elbow: Vector3 = joints[side+"Forearm_a"]
			for pair in [[arm.lerp(elbow, 0.45), elbow], [elbow, joints[side+"Hand_a"]]]:
				var near := Geometry3D.get_closest_points_between_segments(
					pair[0], pair[1], joints.C_Hip_a, joints.C_Neck_a)
				torso_gap = minf(torso_gap, near[0].distance_to(near[1]))
	check(torso_gap > 0.115, id + " torso")
	if loop and id not in ["walk", "standIdle"]:
		check(n == 40 and c.fmt == "quat" and floor_gap > 0., id + " density/format/ground")
	print("%s seam %.5f hip/shoulder/wrist %.2f/%.2f/%.2f deg floor %.6f eye %.3f torso %.3f norm %.9f" % [
		id, rad_to_deg(seam), rad_to_deg(movement.C_Hip_a), rad_to_deg(movement.L_Shoulder_a),
		rad_to_deg(movement.L_Hand_a), floor_gap, eye_gap, torso_gap, norm_error])
	check(floor_gap >= 0 and (not loop or floor_gap < 0.2), id + " floor")
	check(eye_gap > 0.15, id + " eye")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var body := preload("res://assets/characters/tifa/Tifa_Web_Skinned.glb").instantiate()
	root.add_child(body)
	loco.setup(body.find_children("*", "Skeleton3D", true, false)[0])
	var combat := Combat.new()
	for id in LOOPS:
		audit(id, loco.clips[id], true)
	for id in Combat.PUNCH + Combat.KICK:
		audit(id, combat.clips[id], false)
	loco.free()
	body.free()
	print("v0594_mixamo_anim_check: fails=", fails)
	quit(int(fails > 0))
