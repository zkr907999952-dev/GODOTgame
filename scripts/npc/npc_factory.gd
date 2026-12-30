extends RefCounted

const Catalog = preload("res://scripts/npc/npc_catalog.gd")
const Palettes = preload("res://scripts/npc/npc_palettes.gd")
const ADULT_CATEGORY := "nude_bikini"

var catalog := Catalog.new()
var _groups: Dictionary = {}
var _hair: Dictionary = {}
var _accessories: Dictionary = {}


func _init() -> void:
	if not catalog.load_catalog():
		push_error("Cannot load the pedestrian catalog")
		return
	for id in catalog.presets:
		var preset: Dictionary = catalog.presets[id]
		if catalog.validate(preset, preset.parts) >= 0:
			var key := _group_key(preset.sex, preset.category)
			if not _groups.has(key):
				_groups[key] = []
			_groups[key].append(id)
	for id in catalog.parts:
		var part: Dictionary = catalog.parts[id]
		if part.slot == "hair":
			_add_option(_hair, part.sex, id)
		if part.slot in catalog.data.accessory_slots[part.sex]:
			_add_option(_accessories, part.sex, id)


func build_appearance(seed_value: int, sex: String, category: String, zone: Dictionary) -> Dictionary:
	var choices: Array = _groups.get(_group_key(sex, category), [])
	if choices.is_empty() and category != ADULT_CATEGORY:
		if category == "police":
			choices = _groups.get(_group_key(sex, "worker"), [])
		if choices.is_empty():
			choices = _groups.get(_group_key(sex, "tourist"), [])
	if choices.is_empty():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ str(zone.get("id", "")).hash()
	var preset_id: String = choices[rng.randi_range(0, choices.size() - 1)]
	var preset: Dictionary = catalog.presets[preset_id]
	var outfit: Array = preset.parts.duplicate()
	# Keep the authored clothing and mask selections, including underwear-free outfits.
	if rng.randf() < .65:
		_vary_outfit(rng, preset, outfit)
	var triangles := catalog.validate(preset, outfit)
	if triangles < 0:
		outfit = preset.parts.duplicate()
		triangles = catalog.validate(preset, outfit)
	var appearance := Palettes.sample(rng, category)
	var masks := catalog.merged_masks(preset, outfit)
	var sorted_parts := PackedStringArray(outfit)
	sorted_parts.sort()
	appearance.merge({
		"preset": preset_id, "sex": sex, "category": preset.category, "age": preset.age,
		"body": preset.body, "build": preset.get("build", ""), "parts": outfit, "masks": masks,
		"no_underwear": preset.no_underwear, "tris": triangles,
		"shape_weights": preset.shape_weights.duplicate(),
	})
	appearance.signature = JSON.stringify([sorted_parts, masks, appearance.shape_weights,
		appearance.no_underwear, appearance.palette_id, appearance.skin_id], "", true)
	return appearance


func _vary_outfit(rng: RandomNumberGenerator, preset: Dictionary, outfit: Array) -> void:
	var hair: Array = _hair[preset.sex]
	for i in outfit.size():
		if catalog.parts[outfit[i]].slot == "hair":
			var previous: String = outfit[i]
			outfit[i] = hair[rng.randi_range(0, hair.size() - 1)]
			if catalog.validate(preset, outfit) < 0:
				outfit[i] = previous
			break
	if preset.no_underwear or preset.category == ADULT_CATEGORY:
		return
	var accessories: Array = _accessories.get(preset.sex, [])
	if not accessories.is_empty() and rng.randf() < .55:
		var choice: String = accessories[rng.randi_range(0, accessories.size() - 1)]
		outfit.append(choice)
		if catalog.validate(preset, outfit) < 0:
			outfit.pop_back()


func _group_key(sex: String, category: String) -> String:
	return sex + ":" + category


func _add_option(groups: Dictionary, sex: String, id: String) -> void:
	if not groups.has(sex):
		groups[sex] = []
	groups[sex].append(id)
