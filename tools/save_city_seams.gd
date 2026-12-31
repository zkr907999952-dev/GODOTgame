extends SceneTree
## After build_city_seams.py, run headless with --script tools/save_city_seams.gd -- <bake.json>.

const ATLASES := {0: 0, 6: 5, 7: 6, 10: 9}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--export-paving":
		var file := FileAccess.open(args[1], FileAccess.WRITE)
		if not file:
			push_error("Cannot write the paving face export")
			quit(1)
			return
		var paving := preload("res://assets/maps/city_paving.res")
		file.store_buffer(paving.get_faces().to_byte_array())
		file.close()
		quit()
		return
	if args.size() != 1:
		push_error("Expected the path to the generated city seam bake JSON")
		quit(1)
		return
	var bake = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not bake is Dictionary:
		push_error("Invalid city seam bake")
		quit(1)
		return
	var result := ArrayMesh.new()
	var floor_faces := PackedVector3Array()
	for key: String in bake.surfaces:
		var skirt := key.begins_with("skirt:")
		var atlas_id: int = ATLASES[int(key.get_slice(":", 1))]
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uv := PackedVector2Array()
		for v: Array in bake.surfaces[key]:
			vertices.append(Vector3(v[0], v[2], -v[1]))
			uv.append(Vector2(v[3], v[4]))
		for i in range(0, vertices.size(), 3):
			var normal := (vertices[i + 2] - vertices[i]).cross(vertices[i + 1] - vertices[i]).normalized()
			for j in 3:
				normals.append(normal)
				if not skirt:
					floor_faces.append(vertices[i + j])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uv
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var material := StandardMaterial3D.new()
		material.albedo_texture = load("res://assets/maps/city_%d.png" % atlas_id)
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if skirt:
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		result.surface_set_material(result.get_surface_count() - 1, material)
		result.surface_set_name(result.get_surface_count() - 1, key)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(floor_faces)
	var mesh_error := ResourceSaver.save(result, "res://assets/maps/city_seams.res", ResourceSaver.FLAG_COMPRESS)
	var collision_error := ResourceSaver.save(shape, "res://assets/maps/city_seams_collision.res", ResourceSaver.FLAG_COMPRESS)
	print("city seam mesh surfaces=", result.get_surface_count(), " collision faces=", floor_faces.size() / 3)
	quit(int(mesh_error != OK or collision_error != OK))
