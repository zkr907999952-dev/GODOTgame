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


const GARMENTS := ["outerwear", "full_body", "top", "insert", "bottom", "hosiery", "footwear"]


func accessory(slot: String) -> bool:
	return slot not in GARMENTS and slot not in ["hair", "body", "genitals"]


# Manual combinations may cross preset categories and ignore styling dependencies.
func validate_manual(preset: Dictionary, outfit: Array) -> int:
	if preset.age < 23 or preset.body not in outfit:
		return -1
	var slots := {}
	var seen := {}
	var triangles := 0
	for id in outfit:
		var part: Dictionary = parts.get(id, {})
		if seen.has(id) or part.is_empty() or part.sex != preset.sex or preset.body not in part.bodies:
			return -1
		if slots.has(part.slot) and not accessory(part.slot):
			return -1
		seen[id] = true
		slots[part.slot] = true
		triangles += int(part.tris)
	for slot in data.exclusive_slots:
		if slots.has(slot) and _has_any(slots, data.exclusive_slots[slot]):
			return -1
	if preset.sex == "male" and slots.has("bottom") == slots.has("genitals"):
		return -1
	return triangles


func edited(a: Dictionary, id: String, wear: bool, limit: int) -> Dictionary:
	var part: Dictionary = parts.get(id, {})
	if part.is_empty() or part.sex != a.sex or part.slot in ["body", "genitals"]:
		return {}
	if wear == (id in a.parts) or (not wear and part.slot == "hair"):
		return {}
	var outfit: Array = []
	var accessories := 0
	var covered := false
	for old in a.parts:
		var slot: String = parts[old].slot
		if old == id or slot == "genitals":
			continue
		if wear and ((slot == part.slot and not accessory(slot)) or
				slot in data.exclusive_slots.get(part.slot, []) or part.slot in data.exclusive_slots.get(slot, [])):
			continue
		accessories += int(accessory(slot))
		covered = covered or slot == "bottom"
		outfit.append(old)
	if wear:
		if accessory(part.slot) and accessories >= limit:
			return {}
		outfit.append(id)
		covered = covered or part.slot == "bottom"
	if a.sex == "male" and not covered:
		outfit.append("male:Genitals")
	var preset: Dictionary = presets[a.preset]
	var triangles := validate_manual(preset, outfit)
	if triangles < 0:
		return {}
	var result := a.duplicate(true)
	result.custom = true
	result.parts = outfit
	result.tris = triangles
	result.masks = merged_masks({"mask_parts": outfit, "no_underwear": false}, outfit)
	if part.slot == "footwear" and a.sex == "female":
		result.shape_weights.Heel = 0
		result.shape_weights.ToeFit = 0
		if wear:
			for source in presets.values():
				if id in source.parts:
					result.shape_weights.Heel = source.shape_weights.Heel
					result.shape_weights.ToeFit = source.shape_weights.ToeFit
					break
	return result
