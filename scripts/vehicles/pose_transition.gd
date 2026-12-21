extends RefCounted
## Render-only overlay. Restore exact local poses before the next solver runs.
const Blend = preload("res://scripts/getup_blend.gd")
const BED_TIME := 0.62
const SEAT_TIME := 0.48
var source: Array[Transform3D] = []
var target: Array[Transform3D] = []
var sk: Skeleton3D
var cam: Camera3D
var start_camera: Transform3D
var target_camera: Transform3D
var camera_applied := false
var elapsed := 0.0
var duration := 0.0

func begin(player: Node, bed: bool) -> void:
	var skeleton: Skeleton3D = player.get_skeleton()
	var camera: Camera3D = player.get_camera()
	if not skeleton or not camera:
		finish()
		return
	# A rapid reversal starts at the last visible pose.
	var snapshot := Blend.capture_world(skeleton)
	var view := camera.global_transform
	finish()
	sk = skeleton
	cam = camera
	source = snapshot
	start_camera = view
	duration = BED_TIME if bed else SEAT_TIME
	elapsed = 0

func restore() -> void:
	if camera_applied and is_instance_valid(cam):
		cam.transform = target_camera
	camera_applied = false
	if is_instance_valid(sk):
		for i in target.size():
			sk.set_bone_pose(i,target[i])
	target.clear()

func finish() -> void:
	restore()
	source.clear()

func render(dt: float) -> void:
	if source.is_empty():
		return
	elapsed += dt
	if elapsed >= duration or not is_instance_valid(sk) or sk.get_bone_count() != source.size():
		finish()
		return
	var u := smoothstep(0,duration,elapsed)
	var inv := sk.global_transform.affine_inverse()
	var hip := sk.find_bone("C_Hip_a")
	var end_hip := sk.get_bone_global_pose(hip)
	for i in source.size():
		var local := sk.get_bone_pose(i)
		target.append(local)
		var parent := sk.get_bone_parent(i)
		var from := (source[parent].affine_inverse() if parent >= 0 else inv)*source[i]
		sk.set_bone_pose(i,from.interpolate_with(local,u))
	# Keep the pelvis on a continuous world path when the Body root tilts.
	sk.set_bone_global_pose(hip,(inv*source[hip]).interpolate_with(end_hip,u))

func render_camera() -> void:
	if target.is_empty() or not is_instance_valid(cam) or not cam.current:
		return
	target_camera = cam.transform
	camera_applied = true
	cam.global_transform = start_camera.interpolate_with(cam.global_transform,smoothstep(0,duration,elapsed))
