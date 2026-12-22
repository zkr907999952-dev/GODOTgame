extends SceneTree

const BAYONET := "res://assets/props/bayonet"
const AIRPORT := "res://assets/maps/city_6.png"

var fails := 0


func _initialize() -> void:
	var tifa := "res://assets/characters/tifa"
	var character_images := 0
	for file in DirAccess.get_files_at(tifa):
		if file.match("Tifa_Web_Skinned_Image_*.png"):
			_check_compression(tifa.path_join(file), 0)
			character_images += 1
	_ok(character_images >= 17, "GLB character textures extracted")
	_check_compression(tifa.path_join("scalp_mask.png"), 0)
	_check_organ_textures("res://assets/organs")
	_check_texture("res://assets/organs/colon_albedo.jpg", 0, 1024)
	_check_texture("res://assets/organs/small_albedo.jpg", 0, 1024)
	_check_texture("res://assets/characters/tifa/Tifa_Web_Skinned_Image_6.png", 0, 1024)
	_check_texture("res://assets/characters/tifa/Tifa_Web_Skinned_Image_14.png", 0, 1024)
	_check_texture(AIRPORT, 0, 512)
	_check_texture("res://assets/props/wounds.webp", 0, 1200)
	_check_texture("res://assets/organs/mucosa_micro.png", 0, 128)
	_check_texture("res://assets/vehicles/plane_5.webp", 1, 1024)
	for i in 3:
		_check_texture(BAYONET + "_%d.webp" % i, 1 if i == 0 else 0, 512)

	var city_scene := load("res://assets/maps/city.glb") as PackedScene
	if city_scene:
		var city := city_scene.instantiate()
		var track := city.find_child("AirPort_Track_MAT_Airport_0", true, false) as MeshInstance3D
		var material := track.get_active_material(0) as BaseMaterial3D if track else null
		var texture := material.albedo_texture if material else null
		_ok(texture != null and texture.resource_path == AIRPORT, "runway uses CPU-readable atlas")
		city.free()
	else:
		_ok(false, "city imports")

	print("v0587_check: fails=%d" % fails)
	quit(int(fails > 0))


func _check_organ_textures(directory: String) -> void:
	for file in DirAccess.get_files_at(directory):
		if file.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "bmp", "tga", "svg", "dds", "ktx", "exr", "hdr"]:
			_check_compression(directory.path_join(file), 0)
	for subdirectory in DirAccess.get_directories_at(directory):
		_check_organ_textures(directory.path_join(subdirectory))


func _check_compression(path: String, mode: int) -> void:
	var config := ConfigFile.new()
	var loaded := config.load(path + ".import") == OK
	_ok(loaded and config.get_value("params", "compress/mode", -1) == mode,
		"path and compression mode: " + path)


func _check_texture(path: String, mode: int, width: int) -> void:
	_check_compression(path, mode)
	var texture := load(path) as Texture2D
	var image := texture.get_image() if texture else null
	_ok(image != null and not image.is_compressed() and image.get_width() == width,
		"decoded image and width: " + path)


func _ok(value: bool, label: String) -> void:
	if not value:
		fails += 1
		push_error("v0587_check FAIL " + label)
