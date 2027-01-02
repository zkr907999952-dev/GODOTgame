extends RefCounted

const CATALOG_PATH := "res://assets/vehicles/ships/catalog.json"


# Original GLBs are in waterline coordinates. Stretch only wet vertices,
# sharing the corrected meshes across instances and preserving all deck anchors.
static var wet_meshes := {}


static func _wet_geometry(visual: Node3D, entry: Dictionary) -> void:
	var profile: Dictionary = entry.physics_profile
	var scale_y: float = profile.draft_m / profile.model_submerged_depth_m
	for node in visual.find_children("*", "MeshInstance3D", true, false):
		var source: Mesh = node.mesh
		var xf: Transform3D = node.transform
		var parent: Node = node.get_parent()
		while parent != visual:
			xf = parent.transform * xf
			parent = parent.get_parent()
		var bounds := xf * source.get_aabb()
		if bounds.position.y >= 0.:
			continue
		var key := [entry.id, visual.get_path_to(node), scale_y]
		if not wet_meshes.has(key):
			var mesh := ArrayMesh.new()
			var inverse := xf.affine_inverse()
			for i in source.get_surface_count():
				var arrays := source.surface_get_arrays(i)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				for j in vertices.size():
					var p := xf * vertices[j]
					if p.y < 0.:
						p.y *= scale_y
						vertices[j] = inverse * p
						var n := xf.basis * normals[j]
						n.y /= scale_y
						normals[j] = (inverse.basis * n).normalized()
				arrays[Mesh.ARRAY_VERTEX] = vertices
				arrays[Mesh.ARRAY_NORMAL] = normals
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				mesh.surface_set_material(i, source.surface_get_material(i))
			wet_meshes[key] = mesh
		node.mesh = wet_meshes[key]


static func load_entries() -> Array:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if catalog is Dictionary and catalog.get("schema") == 1 and catalog.get("ships") is Array:
		return catalog["ships"]
	push_error("Cannot load ship catalog: " + CATALOG_PATH)
	return []


# The caller owns the returned visual. Its transforms are in ship-local metres.
static func instantiate_visual(entry: Dictionary) -> Node3D:
	var model: String = entry.get("model", "")
	if model.is_empty():
		return null
	var scene := load(model) as PackedScene
	if scene == null:
		return null
	var visual := scene.instantiate()
	if visual is Node3D:
		_wet_geometry(visual, entry)
		return visual
	visual.free()
	return null


const MENU_LABELS := {
	"feeder_container_ship": "支线集装箱船",
	"amsterdam_canal_tour_boat": "阿姆斯特丹运河游船",
	"huangpu_sightseeing_boat": "黄浦江游览船",
	"motor_cruiser": "摩托游艇",
	"harbour_tug": "港口拖船",
	"painted_rowing_boat": "彩色划艇",
	"hanga_roa_fishing_boat": "汉加罗阿渔船",
	"ships_longboat": "长艇",
	"hms_belfast": "贝尔法斯特号巡洋舰",
	"transatlantic_ocean_liner": "跨洋邮轮",
}
