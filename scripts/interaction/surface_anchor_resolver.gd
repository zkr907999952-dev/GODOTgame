extends RefCounted

const Data = preload("contact_data.gd")
var skeleton: Skeleton3D
var triangles := {}
var rig: Node


func _init(sk: Skeleton3D, organs: Node = null) -> void:
	skeleton = sk
	rig = organs
	for key in Data.TRIANGLES:
		var tri := []
		for vertex in Data.TRIANGLES[key]:
			var p := Vector3(vertex[0][0], vertex[0][1], vertex[0][2])
			var influences := []
			for bone in vertex[1]:
				var i := sk.find_bone(bone)
				influences.append([i, sk.get_bone_global_rest(i).affine_inverse() * p, vertex[1][bone]])
			tri.append(influences)
		triangles[key] = tri


func coarse(bone: String, offset: Vector3) -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone)) * offset


static func outside_capsule(p: Vector3, a: Vector3, b: Vector3, radius: float) -> Vector3:
	var axis := b-a
	var center := a + axis * clampf((p-a).dot(axis)/maxf(axis.length_squared(),1e-10),0,1)
	var delta := p-center
	if delta.length() >= radius:
		return p
	var n := delta.normalized()
	if n.is_zero_approx():
		n = axis.normalized().cross(Vector3.UP).normalized()
		if n.is_zero_approx():
			n = Vector3.RIGHT
	return center + radius*n


func snapshot(keys: Array, bary := Vector3.ONE / 3.0) -> Dictionary:
	var poses := {}
	var result := {}
	for key in keys:
		var t := PackedVector3Array()
		for vertex in triangles[key]:
			var p := Vector3.ZERO
			for influence in vertex:
				var i: int = influence[0]
				if not poses.has(i):
					poses[i] = skeleton.global_transform * skeleton.get_bone_global_pose(i)
				p += (poses[i] * influence[1]) * influence[2]
			t.append(p)
		if rig and rig.belly_active():
			t = rig.belly_skin_displace_world(t)
		# glTF winding, before Godot's index reversal. Keep normals attached through turns.
		var n := (t[1]-t[0]).cross(t[2]-t[0]).normalized()
		if key=="navel":
			# Vertex zero is organs_meta.navel. The tiny dimple walls have
			# opposite slopes. Skin their common outward axis at the seam.
			n = Vector3.ZERO
			for influence in triangles[key][0]:
				var bone: int = influence[0]
				n += poses[bone].basis * skeleton.get_bone_global_rest(bone).basis.inverse().z * influence[2]
			result[key] = {"p":t[0],"n":n.normalized()}
			continue
		result[key] = {"p":t[0]*bary.x+t[1]*bary.y+t[2]*bary.z, "n":n}
	return result
