extends "v0629_pose_contact_fix_check.gd"

const VIEW_SHIFT := Vector3(0., .010, .028)
const WINDOW_TOLERANCE := .001

# Sample the submitted pose in the same frame as UniformFlush, after the
# pair solver and before the next physics interpolation step.
class RenderProbe extends Node:
	signal sampled

	func _ready() -> void:
		process_priority = 1000001

	func _process(_delta: float) -> void:
		sampled.emit()

var probe := RenderProbe.new()
var frame_error := 0.
var window_gap := 0.
var screen_gain := 0.
var forward_min := INF
var angle_max := 0.
var neck_clearance := INF
var chest_clearance := INF
var camera_samples := 0


func run():
	change_scene_to_file("res://scenes/main.tscn")
	for i in 12:
		await process_frame
	var main = current_scene
	main.add_child(probe)
	var player = main._player
	main._hud.close_panels()
	main.spawn_clone(player.global_position+Vector3.RIGHT)
	var clone = main.get_clones()[0]
	var clone_rig = clone.get_organs()
	check(not clone_rig.xray_enabled and clone_rig.clone_sleeping, "new clone defaults")
	check(main.companion_system.set_companion(clone, true), "recruit clone")
	var core: Core = main.companion_system.pair_interactions()
	player.get_organs().set_xray_enabled(true)
	clone_rig.set_xray_enabled(true)
	await sample_pair(core, player, clone, "pair_stomp_belly", "receiver", true)
	await sample_pair(core, player, clone, "mutual_caress_1", "actor", false)
	await sample_pair(core, player, clone, "pair_belly_strike_1", "actor", true)
	print("v0636 frame error_mm=", frame_error*1000., " window to navel_mm=", window_gap*1000.)
	print("v0636 camera samples=", camera_samples, " forward_mm=", forward_min*1000.,
		" mean belly gain_viewport=", screen_gain/maxi(camera_samples,1), " max turn_deg/frame=", rad_to_deg(angle_max),
		" neck clearance_mm=", neck_clearance*1000., " chest clearance_mm=", chest_clearance*1000.)
	check(camera_samples >= 80 and forward_min > .026, "supine camera advances toward abdomen")
	check(screen_gain/maxi(camera_samples, 1) > .025, "abdomen gains visible screen margin")
	check(angle_max < .15, "stomp transitions have no camera flip")
	check(neck_clearance > .065 and chest_clearance > .10, "stomp lens clears neck and chest")
	main.queue_free()
	await process_frame
	print("v0636_check: fails=", fails)
	quit(int(fails>0))


func sample_pair(core: Core, player, clone, id: String, role: String, first_person: bool):
	player.set_first_person(first_person)
	clone.global_position = player.global_position+Vector3.RIGHT
	await process_frame
	check(core.begin(id, clone, role), id+" starts")
	if core.state == Core.State.IDLE:
		return
	var rigs := [player.get_organs(),clone.get_organs()]
	var resolvers := [Core.Resolver.new(player.get_skeleton()),Core.Resolver.new(clone.get_skeleton())]
	var meshes: Array[MeshInstance3D] = []
	var arrays := []
	for rig in rigs:
		var mesh: MeshInstance3D = rig.viscera_meshes("small_intestine")[0]
		meshes.append(mesh)
		arrays.append(mesh.mesh.surface_get_arrays(0))
	# A hit window also uses the posed abdominal basis. It remains local to
	# the clone and follows it through root alignment and the release step.
	var sphere_local := Vector3(.035,-.02,.018)
	var clone_frame: Transform3D = rigs[1].abdomen_frame()
	rigs[1].set_xray_sphere_world(clone_frame*sphere_local,.06)
	var positions := [Vector3.ZERO,Vector3.ZERO]
	var posed_organs := [Vector3.ZERO,Vector3.ZERO]
	var motion := [0.,0.]
	var organ_motion := [0.,0.]
	var stages := {}
	var active_frames := 0
	var previous_view := Quaternion.IDENTITY
	for i in 360:
		await probe.sampled
		stages[core.state] = true
		for index in 2:
			var resolver: Core.Resolver = resolvers[index]
			var sk: Skeleton3D = resolver.skeleton
			var world := sk.get_global_transform_interpolated() if sk.is_physics_interpolated_and_enabled() else sk.global_transform
			var belly: Vector3 = world * sk.to_local(resolver.snapshot(["navel"]).navel.p)
			var frame := sample_window(rigs[index],meshes[index],belly,world,core.state)
			var organ := skinned_vertex(meshes[index],resolver.skeleton,arrays[index])
			var local := frame.affine_inverse()*organ
			if core.state != Core.State.IDLE:
				check(player._camera.cull_mask & meshes[index].layers != 0,"paired camera draws visible organs")
			check(local.is_finite() and local.length()<.36, "visible gut stays inside posed torso")
			if i == 0:
				positions[index] = belly
				posed_organs[index] = organ
			else:
				motion[index] = maxf(motion[index],belly.distance_to(positions[index]))
				organ_motion[index] = maxf(organ_motion[index],organ.distance_to(posed_organs[index]))
		var clone_mat: ShaderMaterial = rigs[1].skin_meshes[0].get_active_material(0)
		var player_mat: ShaderMaterial = rigs[0].skin_meshes[0].get_active_material(0)
		var sphere: Vector3 = clone_mat.get_shader_parameter("xray_sphere_ab")
		check(sphere.distance_to(sphere_local)<WINDOW_TOLERANCE
			and is_equal_approx(float(clone_mat.get_shader_parameter("xray_sphere_r")),.06)
			and float(player_mat.get_shader_parameter("xray_sphere_r"))==0., "local sphere follows clone only")
		if id == "pair_stomp_belly":
			var cam: Camera3D = player._camera
			var view := cam.global_basis.get_rotation_quaternion()
			if i > 0:
				angle_max = maxf(angle_max,previous_view.angle_to(view))
			previous_view = view
			if core.state == Core.State.ACTIVE and active_frames > 24:
				sample_camera(cam,core,resolvers[0])
		if core.state == Core.State.IDLE:
			break
		if core.state == Core.State.ACTIVE:
			active_frames += 1
			if active_frames == 120:
				core.finish()
	rigs[1].clear_xray_sphere()
	check(stages.size()==5 and stages.has(Core.State.IDLE) and active_frames==120,id+" completed all stages")
	for i in 2:
		check(motion[i]>.01 and organ_motion[i]>.01,id+" posed body and visible organ both move")
	print(id," ",role," first_person=",first_person," body_m=",motion," organ_m=",organ_motion)


func sample_window(rig, mesh: MeshInstance3D, belly: Vector3, world: Transform3D, stage: int) -> Transform3D:
	var sk := mesh.get_node(mesh.skeleton) as Skeleton3D
	var spine := sk.find_bone("C_Spine_a")
	var posed := world*sk.get_bone_global_pose(spine)*sk.get_bone_global_rest(spine).affine_inverse()
	var rest: Array = rig.meta.navel
	var expected := Transform3D(posed.basis.orthonormalized(),posed*Vector3(rest[0],rest[1],rest[2]))
	var skin: MeshInstance3D = rig.skin_meshes[0]
	var base := skin.get_active_material(0) as ShaderMaterial
	var organ := mesh.get_active_material(0) as ShaderMaterial
	check(skin.is_visible_in_tree() and mesh.is_visible_in_tree() and base.next_pass is ShaderMaterial,
		"visible body, abdominal fade and internal mesh")
	for mat: ShaderMaterial in [base, base.next_pass, organ]:
		if mat == null:
			continue
		var fit := uniform_frame(mat)
		var error: float = max(fit.origin.distance_to(expected.origin), fit.basis.x.distance_to(expected.basis.x),
			fit.basis.y.distance_to(expected.basis.y), fit.basis.z.distance_to(expected.basis.z))
		frame_error = maxf(frame_error,error)
		if error >= WINDOW_TOLERANCE:
			check(false,"posed abdomen error %.6f at stage %d for %s" % [error,stage,sk.get_path()])
	var frame := uniform_frame(base)
	var center: Vector3 = base.get_shader_parameter("hole_center")
	var radius: Vector3 = base.get_shader_parameter("hole_radius")
	window_gap = maxf(window_gap,frame.origin.distance_to(belly))
	check(frame.origin.distance_to(belly)<.075 and (frame*center).distance_to(belly)<.15
		and radius.length()>.05 and float(base.get_shader_parameter("xray"))>.05,"open window at posed belly")
	return frame


func uniform_frame(mat: ShaderMaterial) -> Transform3D:
	return Transform3D(mat.get_shader_parameter("ab_right"),mat.get_shader_parameter("ab_up"),
		mat.get_shader_parameter("ab_fwd"),mat.get_shader_parameter("ab_navel"))


func skinned_vertex(mesh: MeshInstance3D, sk: Skeleton3D, surface: Array) -> Vector3:
	var weights: PackedFloat32Array = surface[Mesh.ARRAY_WEIGHTS]
	var bones: PackedInt32Array = surface[Mesh.ARRAY_BONES]
	var points: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var point := Vector3.ZERO
	for i in weights.size()/points.size():
		if weights[i] <= 0.:
			continue
		var bind := bones[i]
		var bone := sk.find_bone(mesh.skin.get_bind_name(bind))
		point += (sk.get_bone_global_pose(bone)*mesh.skin.get_bind_pose(bind)*points[0])*weights[i]
	var world := mesh.get_global_transform_interpolated() if mesh.is_physics_interpolated_and_enabled() else mesh.global_transform
	return world*point


func sample_camera(cam: Camera3D, core: Core, resolver: Core.Resolver):
	var sk := resolver.skeleton
	var eyes := (joint(sk,"L_Eye")+joint(sk,"R_Eye"))*.5
	var feet := sk.global_basis.z.slide(Vector3.UP).normalized()
	var offset := cam.global_position-eyes
	forward_min = minf(forward_min,offset.dot(feet))
	check(offset.distance_to(feet*VIEW_SHIFT.z+Vector3.UP*VIEW_SHIFT.y)<.003,"camera tracks shifted eye anchor")
	var neck := joint(sk,"C_Neck_a")
	var chest := joint(sk,"C_Spine_d")
	neck_clearance = minf(neck_clearance,cam.global_position.distance_to(neck))
	chest_clearance = minf(chest_clearance,cam.global_position.distance_to(chest))
	var belly: Vector3 = resolver.snapshot(["navel"]).navel.p
	# Compare the actual camera to the 0.4.195 eye and supine aim for the same pose.
	var old_aim := (core.stomp.focus(false)-eyes).normalized()
	var lateral := feet.cross(Vector3.UP)
	old_aim = (feet*maxf(.48,old_aim.dot(feet))+lateral*old_aim.dot(lateral)
		+Vector3.UP*clampf(old_aim.y,.12,.86)).normalized()
	var old_view := Transform3D(Basis.looking_at(old_aim),eyes)
	var old_belly := old_view.affine_inverse()*belly
	var height := cam.get_viewport().get_visible_rect().size.y
	var old_y := .5 + old_belly.y/old_belly.z/(2.*tan(deg_to_rad(cam.fov)*.5))
	var current_y := cam.unproject_position(belly).y/height
	check(not cam.is_position_behind(belly),"belly stays in front of the lens")
	screen_gain += absf(old_y-.5)-absf(current_y-.5)
	camera_samples += 1
