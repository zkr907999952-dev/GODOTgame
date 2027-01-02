extends Node

# Atlas name -> tile, repeats per metre, roughness limits, slope strength.
const PROFILES := {
	"MAT_Boulevard_Havana": ["facade", .18, Vector2(.55, .85), .65],
	"MAT_Villas": ["facade", .18, Vector2(.55, .85), .65],
	"MAT_Airport": ["concrete", .15, Vector2(.75, .92), .8],
	"MAT_Fence": ["metal", .45, Vector2(.35, .65), .75],
	"MAT_Fence_Boulevard_1": ["metal", .45, Vector2(.35, .65), .75],
	"MAT_Crane": ["metal", .45, Vector2(.35, .65), .75],
	"MAT_Water_reflection_hotel": ["facade", .18, Vector2(.18, .42), .12],
	"MAT_Miami_Ground": ["concrete", .32, Vector2(.75, .92), .8],
}

var materials := {}
var surfaces := []
var settings: Node
var active := false


func setup(model: Node, options: Node) -> void:
	settings = options
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		if not mesh.mesh or mesh.material_override:
			continue
		for i in mesh.mesh.get_surface_count():
			var src := mesh.get_active_material(i) as StandardMaterial3D
			if not src or not PROFILES.has(src.resource_name):
				continue
			if preload("res://scripts/coast_weather_fx.gd").owns(mesh, src):
				continue
			if not materials.has(src):
				materials[src] = _material(src, PROFILES[src.resource_name])
			surfaces.append([mesh, i, mesh.get_surface_override_material(i), materials[src]])
	settings.core_setting_changed.connect(_on_material_setting)
	settings.changed.connect(_refresh)
	_refresh()


func _material(src: StandardMaterial3D, profile: Array) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/city_surface.gdshader")
	mat.set_shader_parameter("tower_atlas", src.resource_name == "MAT_Villas")
	mat.set_shader_parameter("atlas", src.albedo_texture)
	mat.set_shader_parameter("tint", src.albedo_color)
	mat.set_shader_parameter("base_roughness", src.roughness)
	for channel in ["normal", "roughness"]:
		mat.set_shader_parameter(channel + "_map",
			load("res://assets/maps/pbr/%s_%s.png" % [profile[0], channel]))
	mat.set_shader_parameter("tile_scale", profile[1])
	mat.set_shader_parameter("roughness_range", profile[2])
	mat.set_shader_parameter("normal_strength", profile[3])
	return mat


func _on_material_setting(key: String) -> void:
	if key.begins_with("graphics_tower_glass") or key.begins_with("graphics_sky_depth"):
		_refresh()


func _refresh() -> void:
	for mat in materials.values():
		mat.set_shader_parameter("sky_depth",settings.night_value("sky_depth"))
	var enabled: bool = settings.surface_pbr_enabled or settings.city_ao_enabled or settings.night_value("tower_glass") > 0.
	if active == enabled:
		return
	active = enabled
	for surface in surfaces:
		surface[0].set_surface_override_material(surface[1], surface[3] if active else surface[2])
