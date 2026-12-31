extends RefCounted

const CATALOG_PATH := "res://assets/vehicles/ships/catalog.json"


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
		return visual
	visual.free()
	return null
