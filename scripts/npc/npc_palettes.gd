extends RefCounted

const PATH := "res://assets/npc/npc_palettes.json"

static var _data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
static var outfits := _load_outfits()
static var _outfit_materials: Dictionary = {}
static var _skin_materials: Dictionary = {}


static func _load_outfits() -> Array:
	var result := []
	for row in _data.outfits:
		result.append([Color(row[0]), Color(row[1]), Color(row[2])])
	return result


static func sample(rng: RandomNumberGenerator, category: String) -> Dictionary:
	var choices: Array = _data.categories.get(category, [])
	var palette := rng.randi_range(0, outfits.size() - 1)
	if not choices.is_empty():
		palette = int(choices[rng.randi_range(0, choices.size() - 1)])
	var shade := rng.randf()
	var tone := shade * shade
	return {"palette_id": palette, "skin_tone": tone,
		"skin_id": roundi(tone * (_data.skin.size() - 1))}


static func outfit_material(id: int) -> StandardMaterial3D:
	if not _outfit_materials.has(id):
		_outfit_materials[id] = _make_material(outfits[id][0])
	return _outfit_materials[id]


static func skin_material(id: int) -> StandardMaterial3D:
	if not _skin_materials.has(id):
		_skin_materials[id] = _make_material(Color(_data.skin[id]))
	return _skin_materials[id]


static func _make_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material
