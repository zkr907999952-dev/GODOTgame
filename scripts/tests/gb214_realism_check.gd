extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
const SkySystem := preload("res://scripts/dynamic_sky_system.gd")
const Streets := preload("res://scripts/city_streets.gd")
const ORGAN_HASH := "47e410a9fc8eae00de3506df6f98c0f3a25536b6a47151f3d687e5c7f7a337e6"
var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func bound(mat: ShaderMaterial, key: String, filename: String) -> void:
	var texture = mat.get_shader_parameter(key)
	var uniform_found := false
	for item in mat.shader.get_shader_uniform_list():
		if item.name == key:
			uniform_found = true
	check(uniform_found and texture is Texture2D and texture.resource_path.ends_with("/"+filename)
		and texture.get_width() >= 512, mat.shader.resource_path+" "+key)


func check_trees(streets: Streets, settings: Settings) -> void:
	var group: Node3D = streets._groups.street_trees
	var mesh: ArrayMesh = group.get_child(0).multimesh.mesh
	for batch in group.get_children():
		check(batch is MultiMeshInstance3D and batch.multimesh.mesh == mesh
			and batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			and (batch.layers & (1 << 19)) == 0 and batch.visibility_range_end == 115., "tree batch")
	check(mesh.get_surface_count() == 2, "opaque trunk and cutout crown")
	if mesh.get_surface_count() == 2:
		var leaves: ShaderMaterial = mesh.surface_get_material(1)
		bound(leaves,"leaf_tex","hedge.png")
		check("ALPHA_SCISSOR_THRESHOLD" in leaves.shader.code and "cull_disabled" in leaves.shader.code, "two-sided cutouts")
		var vertices: PackedVector3Array = mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX]
		check(vertices.size() == 48*4 and mesh.surface_get_array_index_len(1) == 48*6, "48 indexed leaf quads")
		var crown := AABB(vertices[0],Vector3.ZERO)
		for v in vertices:
			crown = crown.expand(v)
		check(crown.size.x > 5.4 and crown.size.z > 5.4 and crown.end.y > 7.2
			and crown.position.y > 2.5, "broad crown and clear trunk")
		var wood: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var radius := 0.
		var forks := 0
		for v in wood:
			if v.y > .38 and v.y < 3.6 and Vector2(v.x,v.z).length() > .8:
				forks += 1
			if is_equal_approx(v.y,3.26):
				radius = maxf(radius,Vector2(v.x,v.z).length())
		check(radius > .13 and forks >= 9, "tapered trunk and spreading branches")
	check("SphereMesh" not in streets.get_script().source_code, "no sphere canopy")
	settings.set_core_value(false,"graphics_street_trees_enabled")
	check(not group.visible, "disable street trees")
	settings.set_core_value(true,"graphics_street_trees_enabled")
	check(group.visible and group.get_child(0).multimesh.mesh == mesh, "reuse tree mesh")


func run() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".gb214"
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path,backup) != OK):
		push_error("Cannot isolate settings")
		quit(1)
		return
	var city := Node3D.new()
	root.add_child(city)
	var model := Node3D.new()
	model.name = "Model"
	var settings := Settings.new()
	settings.name = "GameSettings"
	var ocean := Ocean.new()
	var sky := SkySystem.new()
	var rig := preload("res://scripts/lighting_rig.gd").new()
	var streets := Streets.new()
	var surfaces := preload("res://scripts/city_surface_system.gd").new()
	var camera := Camera3D.new()
	var hud := preload("res://scripts/hud.gd").new()
	for node in [model, settings, ocean, rig, sky, streets, surfaces, camera, hud]:
		city.add_child(node)
	hud.setup(null)
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://shaders/city_surface.gdshader")
	surfaces.materials["glass"] = glass
	surfaces.setup(model,settings)
	ocean.bind_core_settings(settings)
	sky.setup(rig,ocean)
	rig.set_map("city")
	settings.clock.weather.select(0,true)
	settings.clock.seek(720)
	settings.apply_quality_preset(0)
	streets.setup(settings)
	for mat in [sky.sky,sky.puff]:
		bound(mat,"cloud_tex","cloud.png")
	for mat in [ocean.water,ocean.horizon_mat]:
		bound(mat,"ripple_tex","ripples.png")
	bound(ocean.water,"foam_tex","foam.png")
	for mat in [ocean.sand,ocean.basalt,ocean.light_pass]:
		bound(mat,"caustic_tex","caustic.png")
	for tier in 4:
		settings.apply_quality_preset(tier)
		sky._apply_light(0.)
		for mat in [sky.sky,sky.puff]:
			check(mat.get_shader_parameter("cloud_detail") == [1,1,2,3][tier],"cloud tier")
		check(ocean.water.get_shader_parameter("detail") == tier+1, "ocean tier")
		check(ocean.water.get_shader_parameter("refract_below") == (tier>0),"Snell window tier")
		check(streets._groups.has("street_trees") == (tier>=2), "tree allocation")
	check_trees(streets,settings)
	var mesh := ocean.surface.mesh
	settings.set_numeric_input_mode(true)
	var values := {"graphics_cloud_detail": 2., "graphics_ocean_normal_strength": 1.35,
		"graphics_ocean_foam_amount": .7, "graphics_ocean_caustics_strength": .8,
		"graphics_sky_depth": .65, "graphics_underwater_shaft_strength": .75, "graphics_street_trees": 95.}
	for key in values:
		var slider: HSlider = hud._core_controls[key]
		check(slider.get_meta("numeric_setting").key == key and slider.get_node("NumericInputTap").visible,key)
		hud.numeric_input._apply_range(values[key],slider)
	sky._apply_light(0.)
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode,"numeric mode saved")
	for key in values:
		check(is_equal_approx(saved.core_value(key),values[key]),"saved "+key)
	saved.clock.free()
	saved.free()
	check(sky.sky.get_shader_parameter("cloud_detail") == 2 and sky.puff.get_shader_parameter("cloud_detail") == 2,"manual clouds")
	for mat in [ocean.water,ocean.horizon_mat]:
		check(is_equal_approx(mat.get_shader_parameter("normal_strength"),1.35)
			and is_equal_approx(mat.get_shader_parameter("sky_depth"),.65), "normals and sky")
	check(is_equal_approx(glass.get_shader_parameter("sky_depth"),.65), "glass follows sky")
	settings.set_core_value(false,"graphics_sky_depth_enabled")
	sky._apply_light(0.)
	for mat in [sky.sky,glass,ocean.water,ocean.horizon_mat]:
		check(mat.get_shader_parameter("sky_depth") == 0., "disable sky grade")
	check(is_equal_approx(ocean.water.get_shader_parameter("foam_amount"),.7)
		and is_equal_approx(ocean.basalt.get_shader_parameter("caustics_strength"),.8), "foam and caustics")
	camera.position = Vector3(500,ocean.get_water_level_at(500,100)-1.,100)
	ocean._process(.25)
	check(ocean.light_pass.get_shader_parameter("shaft_strength") > 0.
		and ocean.light_pass.get_shader_parameter("caustics_strength") > 0., "projected underwater lighting")
	settings.set_core_value(false,"graphics_underwater_refraction")
	settings.set_core_value(false,"graphics_underwater_shafts")
	ocean._process(.1)
	check(not ocean.water.get_shader_parameter("refract_below") and ocean.light_pass.get_shader_parameter("shaft_strength") == 0.
		and ocean.surface.mesh == mesh, "underwater toggles without remeshing")
	check(FileAccess.get_sha256("res://shaders/organ.gdshader") == ORGAN_HASH,"organ shader hash")
	city.free()
	check(DirAccess.remove_absolute(path) == OK,"cleanup settings")
	if existed:
		check(DirAccess.rename_absolute(backup,path) == OK,"restore settings")
	print("gb214_realism_check: fails=",fails)
	quit(int(fails>0))
