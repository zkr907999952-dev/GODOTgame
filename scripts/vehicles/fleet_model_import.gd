@tool
extends EditorScenePostImport

const Common := preload("res://scripts/vehicles/vehicle_common.gd")


func _post_import(scene: Node) -> Object:
	for instance in Common.mesh_instances(scene):
		for surface in range(instance.mesh.get_surface_count()):
			var material := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			if material == null:
				continue
			material.vertex_color_use_as_albedo = true
			match material.resource_name:
				"Paint":
					material.roughness = 0.30
					material.metallic = 0.40
				"Trim":
					material.roughness = 0.60
					material.metallic = 0.05
				"Glass":
					material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					material.albedo_color.a = 0.45
					material.roughness = 0.12
				"Rim":
					material.roughness = 0.35
					material.metallic = 0.80
				"Tyre":
					material.roughness = 0.85
					material.metallic = 0.0
				_:
					if material.resource_name.begins_with("Lamp_") or material.resource_name == "Screen":
						material.emission_enabled = false
	return scene
