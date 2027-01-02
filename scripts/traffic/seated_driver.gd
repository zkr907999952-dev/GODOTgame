extends RefCounted
## The NPC LOD kit is already in bind space, facing +Z. Rotate each limb
## segment about its rest joint, carrying the new joint position downstream.
const Factory = preload("res://scripts/npc/npc_factory.gd")


static func _joint(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.get_bone_global_rest(sk.find_bone(bone)).origin


static func _bend(sk: Skeleton3D, poses: Dictionary, bone: String, child: String,
		direction: Vector3, parent := Transform3D.IDENTITY) -> Transform3D:
	var pivot := _joint(sk, bone)
	var segment := _joint(sk, child) - pivot
	var rotation := Basis(Quaternion(segment.normalized(), direction.normalized()))
	var pose := Transform3D(rotation, parent * pivot - rotation * pivot)
	poses[bone] = pose
	return pose


static func bake(factory: Factory, key: String) -> ArrayMesh:
	var scene := factory.lod_scene(key)
	var sk := scene.get_node("GameEngine/Skeleton3D") as Skeleton3D
	var source := sk.get_node(key) as MeshInstance3D
	var poses := {}
	for side in ["_l", "_r"]:
		var sign_x := 1. if side == "_l" else -1.
		var hip := _bend(sk, poses, "thigh"+side, "calf"+side, Vector3(0,.18,1))
		var knee := _bend(sk, poses, "calf"+side, "foot"+side, Vector3(0,-1,.9), hip)
		_bend(sk, poses, "foot"+side, "ball"+side, Vector3(0,.1,1), knee)
		var shoulder := _bend(sk, poses, "upperarm"+side, "lowerarm"+side, Vector3(.16*sign_x,-1,.8))
		_bend(sk, poses, "lowerarm"+side, "hand"+side, Vector3(-.24*sign_x,.38,1), shoulder)
	var transforms: Array[Transform3D] = []
	for i in source.skin.get_bind_count():
		var bone := sk.find_bone(source.skin.get_bind_name(i))
		while bone >= 0 and not poses.has(sk.get_bone_name(bone)):
			bone = sk.get_bone_parent(bone)
		transforms.append(poses[sk.get_bone_name(bone)] if bone >= 0 else Transform3D.IDENTITY)

	var eyes := _joint(sk, "head") + Vector3(0,.045,.07)
	var arrays := source.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var stride := indices.size() / vertices.size()
	for i in vertices.size():
		var p := Vector3.ZERO
		var n := Vector3.ZERO
		for j in range(i * stride, (i + 1) * stride):
			if weights[j] > 0.:
				var pose := transforms[indices[j]]
				p += (pose * vertices[i]) * weights[j]
				n += (pose.basis * normals[i]) * weights[j]
		vertices[i] = p - eyes
		normals[i] = n.normalized()
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_BONES] = null
	arrays[Mesh.ARRAY_WEIGHTS] = null
	arrays[Mesh.ARRAY_TANGENT] = null
	scene.free()
	var mesh := ArrayMesh.new()
	mesh.resource_name = key
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, factory.lod_material(false))
	return mesh
