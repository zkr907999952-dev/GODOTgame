extends SceneTree

var fails := 0


func _ok(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await process_frame
	var player = main.get_node("Player")
	main.spawn_clone(player.global_position + Vector3(1.2, 0, 0))
	for i in 40:
		await process_frame
	var first := _check_body(player)
	var clones: Array = main.get_clones()
	_ok(not clones.is_empty(), "clone")
	for clone in clones:
		var second := _check_body(clone)
		for key in first:
			_ok(second.get(key) != first[key], key + " independent")
	var hashes := {
		"skin_xray.gdshader": "20738526051f98634db52c34b107fad6d44387160446dba386bb91c7b9102784",
		"skin_xray_fade.gdshader": "ce429e04a8c8129301cfa39465cf72a80c77b8ddde1675f1e7e223b619d4d1a5",
		"skin_common.gdshaderinc": "bcb438921b52d289970f1e1d4950ed5405ac07411d9f2cb9e941dcb3eaab5be6",
	}
	for file in hashes:
		_ok(FileAccess.get_sha256("res://shaders/" + file) == hashes[file], file)
	print("v0561_check: fails=", fails)
	quit(int(fails > 0))


func _check_body(body: Node) -> Dictionary:
	var found := {}
	var skins := 0
	for n in body.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not mi.mesh or not mi.mesh.get_surface_count() or mi.name.ends_with("_ShadowProxy"):
			continue
		var mat := mi.get_active_material(0) as ShaderMaterial
		if not mat or not mat.shader:
			continue
		var file := mat.shader.resource_path.get_file()
		if file == "skin_xray.gdshader":
			skins += 1
		var key := ""
		if CharacterLook.is_head_mesh(mi):
			key = "face"
		elif CharacterLook.is_eye_mesh(mi):
			key = "eye"
		elif CharacterLook.is_hair_mesh(mi):
			key = "hair"
		else:
			continue
		found[key] = mat
		_ok(file == key + "_lifelike.gdshader" and not mat.shader.get_shader_uniform_list().is_empty(), key)
		var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
		_ok(mat.get_shader_parameter("base_tex") == src.albedo_texture, key + " albedo")
		var code := mat.shader.code
		# Exercise disabled path on a fresh instance sharing the imported mesh.
		var copy := MeshInstance3D.new()
		copy.mesh = mi.mesh
		match key:
			"eye":
				_ok("AO = 1.0" in code and "vec2(0.21, 0.26)" in code, "eye AO and iris")
				var im := src.albedo_texture.get_image()
				if im.is_compressed():
					im.decompress()
				_ok(im.get_pixel(256,256).g < 0.2 and im.get_pixel(100,256).g > 0.45, "pupil / sclera")
				_ok(CharacterLook._upgrade(src, "res://shaders/missing_eye.gdshader") == null, "missing shader")
				copy.set_surface_override_material(0, ShaderMaterial.new())
				CharacterLook._polish_eyes(copy)
				_ok(copy.get_active_material(0) is StandardMaterial3D, "non-base override")
				copy.set_surface_override_material(0, null)
				CharacterLook._polish_eyes(copy, false)
				var eye := copy.get_active_material(0) as BaseMaterial3D
				_ok(eye and not eye.ao_enabled and is_equal_approx(eye.roughness, 0.42), "eye fallback")
			"face":
				_ok(mat.get_shader_parameter("scalp_mask") == CharacterLook.SCALP_MASK, "scalp")
				_ok(mat.get_shader_parameter("scalp_color") == CharacterLook.SCALP_COLOR, "scalp tint")
				_ok(mat.get_shader_parameter("normal_tex") == src.normal_texture and mat.get_shader_parameter("orm_tex") == src.roughness_texture, "face textures")
				_check_uv(mi, code)
				CharacterLook._tint_scalp(copy, false)
				var face := copy.get_active_material(0) as BaseMaterial3D
				_ok(face and face.detail_enabled and face.detail_mask == CharacterLook.SCALP_MASK and not face.ao_enabled, "face fallback")
			"hair":
				_ok(is_equal_approx(mat.get_shader_parameter("alpha_cut"), 0.38) and "ALPHA_SCISSOR_THRESHOLD = alpha_cut" in code, "scissor")
				_ok("cull_disabled" in code and "alpha_to_coverage" in code and "depth_draw_opaque" in code, "hair modes")
				var edge := mat.next_pass as StandardMaterial3D
				_ok(edge and not edge.next_pass and edge.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_DISABLED and edge.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "edge")
				_ok(mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "hair shadows")
				CharacterLook._polish_hair(copy, false)
				var hair := copy.get_active_material(0) as BaseMaterial3D
				_ok(hair and hair.next_pass and is_equal_approx(hair.roughness, 0.58), "hair fallback")
		copy.set_surface_override_material(0, null)
		copy.mesh = null
		copy.free()
	print(body.name, " materials ", found.keys(), " xray ", skins)
	_ok(found.size() == 3 and skins >= 2, "head and torso materials")
	return found


func _check_uv(mi: MeshInstance3D, code: String) -> void:
	var arrays := mi.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var neck_max := 0.0
	var hits := [0, 0, 0, 0]
	var regions: Array[Vector4] = []
	for key in ["socket", "ala", "seam", "chin"]:
		var marker: String = "uniform vec4 " + key + " = vec4("
		_ok(marker in code and ("spot(p, " + key + ")") in code, key)
		if not marker in code:
			return
		var values := code.split(marker)[1].get_slice(")", 0).split_floats(",")
		regions.append(Vector4(values[0], values[1], values[2], values[3]))
	var heights := [1.54, 1.502, 1.483, 1.452]
	for i in points.size():
		var p := points[i]
		if p.y < 1.446 and p.z < 0.08:
			neck_max = maxf(neck_max, uv[i].y)
		if p.z < 0.10:
			continue
		for j in regions.size():
			var r: Vector4 = regions[j]
			var d := Vector2((absf(uv[i].x-0.5)-r.x)/r.z, (uv[i].y-r.y)/r.w)
			if absf(p.y-heights[j]) < 0.006 and d.length_squared() < 0.5:
				hits[j] += 1
	print("neck max V ", neck_max, " socket/ala/seam/chin ", hits)
	_ok(neck_max > 0 and neck_max <= 0.28 and "vec2(0.28, 0.30)" in code, "neck fade")
	_ok(hits.min() > 0, "landmarks")
