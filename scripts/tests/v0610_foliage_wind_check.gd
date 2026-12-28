extends SceneTree

var fails := 0
var meshes := {}
var checked := {}


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func verify_texture(tex: Texture2D) -> void:
	if checked.has(tex):
		return
	checked[tex] = true
	var img := tex.get_image()
	check(img.get_format() == Image.FORMAT_RGBA8 and img.has_mipmaps(), "RGBA8 + mipmaps")
	if tex.resource_path.ends_with("/palm.png"):
		for u in [.745, .758]:
			for v in [.002, .021]:
				var root_x := int(((u - .75) * 2.18 + .5) * img.get_width())
				check(img.get_pixel(root_x, int(v * img.get_height())).a > .8, "anchored rachis")
	var clear := 0
	var solid := 0
	var pixels := img.get_data()
	var size := img.get_width() * img.get_height()
	for i in range(3, size * 4, 4):
		if pixels[i] == 0:
			clear += 1
		elif pixels[i] == 255:
			solid += 1
	print(tex.resource_path, " size=", img.get_size(), " transparent=", float(clear)/size, " opaque=", float(solid)/size)
	check(clear > size * .25 and solid > size * .20, "cutout coverage")


func run() -> void:
	var city = preload("res://scenes/maps/city.tscn").instantiate()
	var rig = preload("res://scripts/lighting_rig.gd").new()
	var sky = preload("res://scripts/dynamic_sky_system.gd").new()
	var cam := Camera3D.new()
	for node in [city, rig, sky, cam]:
		root.add_child(node)
	sky.setup(rig, city.get_node("OceanWaterSystem"))
	rig.set_map("city")
	cam.position = Vector3(0, 40, 0)
	var counts := {}
	# Independent atlas scan, including mixed hotel/pool and airport surfaces.
	for mi in city.get_node("Model").find_children("*", "MeshInstance3D", true, false):
		if not mi.mesh:
			continue
		var src = mi.mesh.surface_get_material(0)
		if not src:
			continue
		var name: String = src.resource_name
		var bounds: Rect2
		match name:
			"MAT_Trees": bounds = Rect2(.5, 0., .51, 1.01)
			"MAT_Airport": bounds = Rect2(0, .5, .125, .125)
			"MAT_Boulevard_Havana": bounds = Rect2(.5, .25, .125, .074)
			_: continue
		var a: Array = mi.mesh.surface_get_arrays(0)
		var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var lo_uv := Vector2.INF
		var hi_uv := -Vector2.INF
		var low := INF
		var high := -INF
		for j in uv.size():
			if bounds.has_point(uv[j]):
				lo_uv = lo_uv.min(uv[j])
				hi_uv = hi_uv.max(uv[j])
				var pos: Vector3 = mi.global_transform * a[Mesh.ARRAY_VERTEX][j]
				low = minf(low, pos.y)
				high = maxf(high, pos.y)
		var mat := mi.get_active_material(0) as ShaderMaterial
		if high - low < .1:
			check(not mat, "non-foliage " + str(mi.name))
			continue
		counts[name] = counts.get(name, 0) + 1
		meshes[mi] = mi.mesh
		check(mat != null and mat.shader == preload("res://shaders/foliage_wind.gdshader"), str(mi.name))
		if mat:
			var region: Vector4 = mat.get_shader_parameter("leaf_region")
			check(lo_uv.x >= region.x and lo_uv.y >= region.y and hi_uv.x <= region.z and hi_uv.y <= region.w, "all leaf vertices " + str(mi.name))
			check(mat.get_shader_parameter("palm") == (name == "MAT_Trees"), "projection")
			var tex := mat.get_shader_parameter("leaf_tex") as Texture2D
			check(tex != null and mat.get_shader_parameter("atlas") == src.albedo_texture, "maps")
			if tex:
				verify_texture(tex)
	print("surfaces=", counts)
	check(counts == {"MAT_Trees":99,"MAT_Airport":17,"MAT_Boulevard_Havana":3} and checked.size() == 2, "inventory")
	var sun: DirectionalLight3D = sky.sun
	var min_dot := 1.
	var rebuilds := 0
	var prev := -1.
	sky.set_process(false)
	for tick in 60:
		if tick == 20:
			sun.rotate_y(.4)
			sun.light_energy *= .7
		sky._process(1./60.)
		var color := sun.light_color.srgb_to_linear()
		var solar := Vector3(color.r,color.g,color.b) * sun.light_energy
		for mat in city.get_node("CityFoliageSystem").materials.values():
			var t: float = mat.get_shader_parameter("wind_time")
			check(t == sky.wind_time and (prev < 0. or is_equal_approx(t - prev, 1./60.)), "clock")
			min_dot = minf(min_dot, sun.global_basis.z.normalized().dot(mat.get_shader_parameter("sun_dir")))
			check(solar.length() > 0. and solar.is_equal_approx(mat.get_shader_parameter("solar")), "sun color")
			check(sky.WIND.normalized().dot(mat.get_shader_parameter("wind_dir")) > .999, "wind")
			for param in ["sway", "flutter", "transmission"]:
				var value = mat.get_shader_parameter(param)
				check(value != null and value > 0. and value <= 1., param)
		prev = sky.wind_time
		await process_frame
		for mi in meshes:
			if mi.mesh != meshes[mi]:
				rebuilds += 1
	check(root.find_children("*","SpotLight3D",true,false).is_empty(), "spot lights")
	print("sun dot=", min_dot, " wind_time=", prev, " rebuilds=", rebuilds)
	check(min_dot > .999 and rebuilds == 0, "sun or mesh")
	print("v0610_foliage_wind_check: fails=", fails)
	quit(int(fails > 0))
