extends Node3D

const WIND_SHADER := preload("res://shaders/foliage_wind.gdshader")
const PALM := preload("res://assets/textures/foliage/palm.png")
const HEDGE := preload("res://assets/textures/foliage/hedge.png")
# The same atlas is used on hundreds of unrelated props. Only these surfaces
# contain hedge islands. Hotel_E uses one collapsed UV row on its roof.
const AIRPORT := ["House_1A", "House_1C", "House_5A", "Hedge", "Airport_Front"]
const HOTEL := ["Hotel_A_SwimmingPool", "Hotel_D_Extra", "Hotel_D_HedgesFront"]

var materials: Dictionary = {}


func _ready() -> void:
	for node in get_node("../Model").find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if not mi.mesh:
			continue
		var source := mi.get_active_material(0) as BaseMaterial3D
		if not source:
			continue
		var atlas := source.resource_name
		var site := mi.mesh.resource_name.trim_prefix("Sketchfab_Scene_").get_slice("_MAT_", 0)
		# Pool excavation can replace a surface with an unnamed ArrayMesh.
		if site.is_empty():
			site = String(mi.name).get_slice("_MAT_", 0)
		var region: Vector4
		match atlas:
			"MAT_Trees":
				region = Vector4(.5, 0, 1, 1.01) # Imported tip V reaches 1.0003.
			"MAT_Airport":
				if site not in AIRPORT:
					continue
				region = Vector4(0, 256, 64, 320) / 512.
			"MAT_Boulevard_Havana":
				if site not in HOTEL:
					continue
				region = Vector4(256, 128, 320, 166) / 512.
			_:
				continue
		if not materials.has(atlas):
			var mat := ShaderMaterial.new()
			mat.shader = WIND_SHADER
			mat.set_shader_parameter("sway", .155)
			mat.set_shader_parameter("flutter", .019)
			mat.set_shader_parameter("transmission", .58)
			mat.set_shader_parameter("atlas", source.albedo_texture)
			mat.set_shader_parameter("leaf_tex", PALM if atlas == "MAT_Trees" else HEDGE)
			mat.set_shader_parameter("leaf_region", region)
			mat.set_shader_parameter("palm", atlas == "MAT_Trees")
			materials[atlas] = mat
		mi.set_surface_override_material(0, materials[atlas])


func sync_sky(time: float, wind: Vector2, sun: Vector3, solar: Vector3, amplitude := 1.) -> void:
	for mat: ShaderMaterial in materials.values():
		mat.set_shader_parameter("wind_time", time)
		mat.set_shader_parameter("wind_gain", amplitude)
		mat.set_shader_parameter("wind_dir", wind)
		mat.set_shader_parameter("sun_dir", sun)
		mat.set_shader_parameter("solar", solar)
