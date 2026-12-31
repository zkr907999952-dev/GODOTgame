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
