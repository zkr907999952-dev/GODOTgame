extends RefCounted

const Common := preload("res://scripts/vehicles/vehicle_common.gd")
const CATALOG_PATH := "res://assets/vehicles/fleet/catalog.json"

const MENU_LABELS := {
	"small_hatchback_car": "小型掀背车",
	"saloon_car": "三厢轿车",
	"crew_station_wagon": "旅行车",
	"landside_car": "机场勤务轿车",
	"stretch_limousine": "加长礼宾车",
	"istanbul_yellow_taxi": "伊斯坦布尔黄色出租车",
	"istanbul_yellow_city_bus": "伊斯坦布尔城市公交",
	"small_delivery_van": "小型送货厢车",
	"box_delivery_truck": "厢式货车",
	"los_angeles_taco_truck": "洛杉矶餐车",
	"ranger_pickup_truck": "皮卡",
	"scout_jeep": "侦察吉普",
	"gt3_gymkhana_car": "GT3漂移赛车",
	"wedge_coupe_80s": "八十年代楔形跑车",
	"muscle_car_60s": "六十年代肌肉车",
	"rental_quad_bike": "四轮沙滩车",
	"police_cruiser": "巡逻警车",
	"food_delivery_bicycle": "外卖自行车",
	"parked_bicycle": "自行车",
	"cargo_forklift": "货运叉车",
	"scissor_lift_platform": "剪叉升降车",
	"wheeled_loader": "轮式装载机",
	"aviation_fuel_tanker_truck": "航空加油车",
	"tracked_excavator": "履带挖掘机",
}

# Cumulative percentages, followed by sRGB paint swatches for each group.
const PAINT_GROUPS := [
	[25, ["E8E6E1", "F2F1EB"]],
	[45, ["17181B", "222226"]],
	[70, ["ACAEB2", "76797E", "555960"]],
	[85, ["20364E", "48272E"]],
	[98, ["675346", "4F5B4B", "9A927B"]],
	[100, ["E2AC21", "CC571B", "197DBA"]],
]


static func load_entries() -> Array:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if catalog is Dictionary and catalog.get("schema") == 1 and catalog.get("vehicles") is Array:
		return catalog["vehicles"]
	push_error("Cannot load fleet catalog: " + CATALOG_PATH)
	return []


# The caller owns the returned visual and can pass a seeded RNG for repeatability.
static func instantiate_visual(entry: Dictionary, rng: RandomNumberGenerator = null) -> Node3D:
	var scene := load(entry["model"]) as PackedScene
	if scene == null:
		return null
	var visual := scene.instantiate() as Node3D
	if entry["recolourable"]:
		var roll := rng.randi_range(1, 100) if rng != null else randi_range(1, 100)
		for group in PAINT_GROUPS:
			if roll <= group[0]:
				var swatches: Array = group[1]
				var index := rng.randi_range(0, swatches.size() - 1) if rng != null else randi_range(0, swatches.size() - 1)
				_apply_paint(visual, entry["paint_slot"], Color.html(swatches[index]))
				break
	return visual


static func _apply_paint(visual: Node3D, slot: String, color: Color) -> void:
	var overrides: Dictionary = {}
	for instance in Common.mesh_instances(visual):
		for surface in range(instance.mesh.get_surface_count()):
			var material := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			if material == null or material.resource_name != slot:
				continue
			if not overrides.has(material):
				var paint := material.duplicate() as StandardMaterial3D
				# Paint vertices carry the original hue. Replace it on this
				# slot so a white roll can make a previously dark car white.
				paint.vertex_color_use_as_albedo = false
				paint.albedo_color = color
				overrides[material] = paint
			instance.set_surface_override_material(surface, overrides[material])
