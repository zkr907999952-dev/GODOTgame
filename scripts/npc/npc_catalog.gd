extends RefCounted

const PATH := "res://assets/npc/npc_catalog.json"

var data: Dictionary = {}
var parts: Dictionary = {}
var presets: Dictionary = {}


func load_catalog(path: String = PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or parsed.get("version") != 1:
		return false
	data = parsed
	parts = data.parts
	presets = data.presets
	return true


# Returns the gross triangle count for a legal outfit, or -1.
func validate(preset: Dictionary, outfit: Array) -> int:
	if preset.age < 23 or preset.get("build", "Fit") != "Fit":
		return -1
	var slots := {}
	var selected := {}
	var triangles := 0
	var accessories := 0
	for id in outfit:
		var part: Dictionary = parts.get(id, {})
		if part.is_empty() or part.sex != preset.sex or preset.body not in part.bodies:
			return -1
		if slots.has(part.slot):
			return -1
		if preset.no_underwear and "underwear" in part.tags:
			return -1
		if preset.category != "nude_bikini" and ("swimwear" in part.tags or part.slot == "genitals"):
			return -1
		slots[part.slot] = id
		selected[id] = true
		triangles += int(part.tris)
		accessories += int(part.slot in data.accessory_slots[preset.sex])
	if slots.get("body") != preset.body or triangles > data.triangle_limit or accessories > data.max_accessories:
		return -1
	for slot in data.exclusive_slots:
		if slots.has(slot) and _has_any(slots, data.exclusive_slots[slot]):
			return -1
	for id in outfit:
		var part: Dictionary = parts[id]
		if _has_any(selected, part.get("excludes", [])):
			return -1
		if id not in preset.get("requirement_exceptions", []):
			var any_of: Array = part.get("requires_any", [])
			if not any_of.is_empty() and not _has_any(selected, any_of):
				return -1
			for required in part.get("requires_all", []):
				if not selected.has(required):
					return -1
		var shoes: Array = part.get("shoe_options", [])
		if not shoes.is_empty() and slots.get("footwear") not in shoes:
			return -1
	return triangles


func merged_masks(preset: Dictionary, outfit: Array) -> PackedStringArray:
	var mask_set := {}
	for id in preset.mask_parts:
		if id not in outfit:
			continue
		for mask in parts[id].masks:
			if not preset.no_underwear or mask.to_lower() not in ["crotch", "genitals", "underwear"]:
				mask_set[mask] = true
	var masks := PackedStringArray(mask_set.keys())
	masks.sort()
	return masks


func _has_any(selected: Dictionary, options: Array) -> bool:
	for option in options:
		if selected.has(option):
			return true
	return false
