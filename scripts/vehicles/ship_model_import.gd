@tool
extends EditorScenePostImport

const Common := preload("res://scripts/vehicles/vehicle_common.gd")


func _post_import(scene: Node) -> Object:
	for instance in Common.mesh_instances(scene):
		for surface in range(instance.mesh.get_surface_count()):
			var material := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			if material != null:
				material.vertex_color_use_as_albedo = true
	return scene
