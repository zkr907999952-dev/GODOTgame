extends RefCounted

const Common := preload("vehicle_common.gd")
const SIZE := 32
const STRENGTH := {"paint": 0.55, "glass": 0.12, "rubber": 1.0, "metal": 0.4, "plastic": 0.8}
static var _tile: ImageTexture
static var _variation := -1.0

# Keep the imported material (or the catalog's recoloured paint) intact.
var _materials := {}


static func classify(slot: String, running_gear: bool) -> String:
	match slot:
		"Paint": return "paint"
		"Glass": return "glass"
		"Tyre": return "rubber"
		"Rim": return "metal"
		"Trim": return "rubber" if running_gear else "plastic"
	return ""


# Original CC0-equivalent data. Wrapped height differences in RG, roughness
# multiplier in B. Godot reconstructs normal Z from RG.
static func _texture(variation: float) -> ImageTexture:
	if _tile and is_equal_approx(variation, _variation):
		return _tile
	var rng := RandomNumberGenerator.new()
	rng.seed = 205
	var heights := PackedFloat32Array()
	for i in SIZE * SIZE:
		heights.append(rng.randf())
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var i := y * SIZE + x
			var dx := heights[y * SIZE + (x + 1) % SIZE] - heights[y * SIZE + posmod(x - 1, SIZE)]
			var dy := heights[(i + SIZE) % heights.size()] - heights[posmod(i - SIZE, heights.size())]
			image.set_pixel(x, y, Color(0.5 - dx * 0.32, 0.5 - dy * 0.32, 1.0 - heights[i] * variation))
	image.generate_mipmaps()
	_tile = ImageTexture.create_from_image(image)
	_variation = variation
	return _tile


func bind(visual: Node3D) -> void:
	if not visual.scene_file_path.begins_with("res://assets/vehicles/fleet/"):
		return
	var copies := {}
	for instance in Common.mesh_instances(visual):
		var track := instance.find_parent("Track_*")
		var gear := instance.find_parent("Wheel_*") != null or track == instance.get_parent()
		for surface in instance.mesh.get_surface_count():
			var source := instance.get_active_material(surface) as StandardMaterial3D
			if not source:
				continue
			var slot := instance.mesh.surface_get_material(surface).resource_name
			var kind := classify(slot, gear)
			if slot == "Trim" and track and track != instance.get_parent():
				kind = "metal"  # Rollers and sprockets inside the belt.
			if kind.is_empty():
				continue
			if not copies.has(kind):
				copies[kind] = {}
			if not copies[kind].has(source):
				var copy := source.duplicate() as StandardMaterial3D
				copy.resource_name = slot
				copy.set_meta("fleet_detail", kind)
				copies[kind][source] = copy
				_materials[copy] = source
			instance.set_surface_override_material(surface, copies[kind][source])


func apply(options: Dictionary) -> void:
	if _materials.is_empty():
		return
	var enabled: bool = options.get("fleet_detail", true)
	var strength: float = options.get("fleet_detail_normal", 0.25) if enabled else 0.0
	var variation: float = options.get("fleet_detail_roughness", 0.2) if enabled else 0.0
	var tile := _texture(variation) if strength > 0 or variation > 0 else null
	for mat: StandardMaterial3D in _materials:
		var source: StandardMaterial3D = _materials[mat]
		var kind: String = mat.get_meta("fleet_detail")
		# Fleet GLBs have vertex colours but no UVs. Local projection follows moving parts.
		mat.uv1_triplanar = tile != null
		mat.uv1_scale = Vector3.ONE * 3.0 if tile else source.uv1_scale
		mat.normal_enabled = strength > 0
		mat.normal_texture = tile if strength > 0 else null
		mat.normal_scale = strength * STRENGTH[kind]
		mat.roughness_texture = tile if variation > 0 else null
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		var base := 0.85 if enabled and kind == "rubber" else source.roughness
		mat.roughness = minf(1.0, base / (1.0 - variation * 0.5))
