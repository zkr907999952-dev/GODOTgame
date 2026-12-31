extends RefCounted

const Catalog = preload("res://scripts/npc/npc_catalog.gd")
const Palettes = preload("res://scripts/npc/npc_palettes.gd")
const ADULT_CATEGORY := "nude_bikini"

const SKIN_SHADER = preload("res://shaders/npc_skin.gdshader")
const NUDE := ["female:nude", "female:nude_heels", "male:nude_fit"]

var mask_builds := 0
var _scenes := {}
var _materials := {}
var _bodies := {}
var _masked := {}
var catalog := Catalog.new()
var _groups: Dictionary = {}
var _hair: Dictionary = {}
var _accessories: Dictionary = {}
var _lod_offsets: Dictionary = {}


func _init() -> void:
	var manifest = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/lod/manifest.json"))
	for entry in manifest.files:
		_lod_offsets[entry.path.get_basename()] = maxf(0.0, -entry.min_y)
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


func build_character(appearance: Dictionary) -> Node3D:
	var sex: String = appearance.get("sex", "")
	var preset: Dictionary = catalog.presets.get(appearance.get("preset", ""), {})
	if not preset.is_empty() and preset.sex == sex and appearance.get("parts") is Array:
		var model := _assemble(appearance, appearance.preset, appearance.parts)
		if model:
			return model
	# Prefer the requested category. Never substitute an unclothed fallback.
	for category in [appearance.get("category", ""), "tourist", "office"]:
		for id in _groups.get(_group_key(sex, category), []):
			if id in NUDE:
				continue
			var model := _assemble(appearance, id, catalog.presets[id].parts)
			if model:
				model.set_meta("fallback", true)
				return model
	return null


func _instance(id: String) -> Node3D:
	return _scene_instance(catalog.parts[id].path)


func _scene_instance(path: String) -> Node3D:
	if not _scenes.has(path):
		if not ResourceLoader.exists(path):
			return null
		var scene := load(path) as PackedScene
		if not scene or not scene.can_instantiate():
			return null
		_scenes[path] = scene
	return _scenes[path].instantiate()


func _assemble(a: Dictionary, id: String, outfit: Array) -> Node3D:
	var preset: Dictionary = catalog.presets[id]
	var custom: bool = a.get("custom", false)
	var triangles := catalog.validate_manual(preset, outfit) if custom else catalog.validate(preset, outfit)
	if triangles < 0:
		return null
	var root := _instance(preset.body)
	if not root:
		return null
	var sk := root.find_child("Skeleton3D", true, false) as Skeleton3D
	if not sk or sk.get_bone_count() != 53:
		root.free()
		return null
	sk.get_parent().remove_child(sk)
	root.free()
	var model := Node3D.new()
	model.name = "Character"
	model.set_meta("preset", id)
	model.add_child(sk)
	var body := sk.get_node_or_null(NodePath(preset.body.get_slice(":", 1))) as MeshInstance3D
	var masks: PackedStringArray = a.masks if custom else catalog.merged_masks(preset, outfit)
	if not body or not _mask_body(body, preset.sex, masks):
		model.free()
		return null
	var weights: Dictionary = a.shape_weights.duplicate() if custom else preset.shape_weights.duplicate()
	if id not in NUDE:
		weights.erase("NudeCurvy")
		weights.erase("NudeAthletic")
	# Bind body meshes first, before adding any part children to this rig.
	var ordered := outfit.duplicate()
	ordered.erase(preset.body)
	ordered.push_front(preset.body)
	var lowest := 0.0
	for part in ordered:
		lowest = minf(lowest, catalog.parts[part].min_y)
		var source := sk if part == preset.body else _instance(part)
		if not source:
			model.free()
			return null
		var meshes := source.find_children("*", "MeshInstance3D", true, false)
		var valid := not meshes.is_empty()
		for mesh in meshes:
			if not _bind(mesh, sk):
				valid = false
				break
			mesh.set_meta("part", part)
			for i in mesh.get_blend_shape_count():
				mesh.set_blend_shape_value(i, weights.get(mesh.mesh.get_blend_shape_name(i), 0.0))
			_tint(mesh, catalog.parts[part], a, mesh == body)
		if source != sk:
			source.free()
		if not valid:
			model.free()
			return null
	model.position.y = -lowest
	return model


func _bind(mesh: MeshInstance3D, sk: Skeleton3D) -> bool:
	if not mesh.mesh or not mesh.skin or not mesh.skin.get_bind_count():
		return false
	# Named Skin binds are resolved against the destination skeleton by Godot.
	for i in mesh.skin.get_bind_count():
		if sk.find_bone(mesh.skin.get_bind_name(i)) < 0:
			return false
	if mesh.get_parent() != sk:
		mesh.owner = null
		mesh.reparent(sk, false)
	mesh.skeleton = NodePath("..")
	return true


func _tint(mesh: MeshInstance3D, part: Dictionary, a: Dictionary, body: bool) -> void:
	var palette: Array = Palettes.outfits[clampi(a.get("palette_id", 0), 0, Palettes.outfits.size()-1)]
	for i in mesh.mesh.get_surface_count():
		var mat := mesh.mesh.surface_get_material(i) as StandardMaterial3D
		if not mat:
			continue
		if body or part.slot == "genitals":
			if not _materials.has(mat):
				var skin := ShaderMaterial.new()
				skin.shader = SKIN_SHADER
				skin.set_shader_parameter("complexion", mat.albedo_texture)
				skin.set_shader_parameter("base_color", mat.albedo_color)
				_materials[mat] = skin
			mesh.set_surface_override_material(i, _materials[mat])
			var tone := clampf(a.get("skin_tone", 0.0), 0, 1)
			var shade := roundi(tone * (Palettes._data.skin.size() - 1))
			# Textures already include the lightest complexion.
			var tint := Palettes.skin_material(shade).albedo_color / Palettes.skin_material(0).albedo_color
			mesh.set_instance_shader_parameter("skin_tint", tint)
		elif a.get("colors", {}).has(mesh.get_meta("part")) or (part.slot != "hair" and mat.resource_name in part.tints):
			var channel := 1 if part.slot == "bottom" else (2 if part.slot == "footwear" else i % 3)
			var color: Color = a.get("colors", {}).get(mesh.get_meta("part"), palette[channel])
			var key := [mat, color]
			if not _materials.has(key):
				var cloth := mat.duplicate() as StandardMaterial3D
				cloth.albedo_color = color
				_materials[key] = cloth
			mesh.set_surface_override_material(i, _materials[key])


# Match tools/import_npc_kits.py. The importer reorders triangles and reverses winding.
func _body_data(mesh: ArrayMesh, sex: String) -> Dictionary:
	var path := "res://assets/npc/masks/" + sex + ".json"
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.has_all(["triangles", "keys", "masks"]) or mesh.get_surface_count() != 1:
		return {}
	var arrays := mesh.surface_get_arrays(0)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var keys := Marshalls.base64_to_raw(data.keys)
	if indices.size() != data.triangles * 3 or keys.size() != data.triangles * 4:
		return {}
	var bits: PackedByteArray = arrays[Mesh.ARRAY_VERTEX].to_byte_array()
	var hashes := PackedInt64Array()
	for i in range(0, bits.size(), 12):
		var x := bits.decode_u32(i)
		var y := bits.decode_u32(i+4)
		var z := bits.decode_u32(i+8)
		hashes.append(((x ^ (x >> 16))*73856093 ^ (y ^ (y >> 16))*19349663 ^ (z ^ (z >> 16))*83492791) & 0xffffffff)
	var imported := {}
	for i in range(0, indices.size(), 3):
		var key := (hashes[indices[i]] + hashes[indices[i+1]] + hashes[indices[i+2]]) & 0xffffffff
		imported[key] = i
	var offsets := PackedInt32Array()
	for i in range(0, keys.size(), 4):
		var key := keys.decode_u32(i)
		if not imported.has(key):
			return {}
		offsets.append(imported[key])
		imported.erase(key)
	return {"arrays": arrays, "offsets": offsets, "masks": data.masks,
		"shapes": mesh.surface_get_blend_shape_arrays(0)}


func _mask_body(body: MeshInstance3D, sex: String, masks: PackedStringArray) -> bool:
	var original := body.mesh as ArrayMesh
	if not original:
		return false
	if not _bodies.has(sex):
		_bodies[sex] = _body_data(original, sex)
	var data: Dictionary = _bodies[sex]
	if data.is_empty():
		return false
	if masks.is_empty():
		return true
	var signature := sex + ":" + ",".join(masks)
	if not _masked.has(signature):
		var hidden := {}
		for mask in masks:
			if not data.masks.has(mask):
				return false
			for ordinal in data.masks[mask]:
				if ordinal < 0 or ordinal >= data.offsets.size():
					return false
				hidden[data.offsets[int(ordinal)]] = true
		var arrays: Array = data.arrays.duplicate()
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			if not hidden.has(i):
				kept.append(indices[i])
				kept.append(indices[i+1])
				kept.append(indices[i+2])
		if kept.is_empty():
			return false
		arrays[Mesh.ARRAY_INDEX] = kept
		var result := ArrayMesh.new()
		result.blend_shape_mode = original.blend_shape_mode
		for i in original.get_blend_shape_count():
			result.add_blend_shape(original.get_blend_shape_name(i))
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, data.shapes)
		result.surface_set_material(0, original.surface_get_material(0))
		if _masked.size() >= 96:
			_masked.erase(_masked.keys()[0])
		_masked[signature] = result
		mask_builds += 1
	body.mesh = _masked[signature]
	return true


func lod_material(batched: bool) -> ShaderMaterial:
	if not _materials.has(batched):
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/npc_lod.gdshader")
		mat.set_shader_parameter("batched", batched)
		var upper := PackedVector3Array()
		var lower := PackedVector3Array()
		var skin := PackedVector3Array()
		for outfit in Palettes.outfits:
			upper.append(_linear(outfit[0]))
			lower.append(_linear(outfit[1]))
		for shade in Palettes._data.skin:
			skin.append(_linear(Color(shade)) / _linear(Color(Palettes._data.skin[0])))
		mat.set_shader_parameter("upper", upper)
		mat.set_shader_parameter("lower", lower)
		mat.set_shader_parameter("skin", skin)
		_materials[batched] = mat
	return _materials[batched]


func _linear(color: Color) -> Vector3:
	var c := color.srgb_to_linear()
	return Vector3(c.r, c.g, c.b)


func lod_ground_offset(key: String) -> float:
	return _lod_offsets.get(key, 0.0)


func lod_scene(key: String) -> Node3D:
	return _scene_instance("res://assets/npc/lod/" + key + ".glb")


func build_standin(key: String, a: Dictionary) -> Node3D:
	var scene := lod_scene(key)
	if not scene:
		return null
	# Keep the same Skeleton3D track paths as the assembled kit.
	var rig := scene.get_node("GameEngine") as Node3D
	scene.remove_child(rig)
	scene.free()
	var mesh := rig.get_node("Skeleton3D/" + key) as MeshInstance3D
	mesh.material_override = lod_material(false)
	mesh.set_instance_shader_parameter("tint_ids", Vector2(a.palette_id, a.skin_id))
	rig.position.y += lod_ground_offset(key)
	return rig
