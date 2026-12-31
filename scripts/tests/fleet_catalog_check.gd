extends SceneTree

const Catalog := preload("res://scripts/vehicles/fleet_catalog.gd")
const Common := preload("res://scripts/vehicles/vehicle_common.gd")
const MENU_COUNTS := {
	"轿车": 5, "出租车与公交": 2, "厢式车与卡车": 4, "越野与运动": 5,
	"警用": 1, "两轮": 2, "工程与机场": 5,
}

var _fails := 0


func _initialize() -> void:
	var entries := Catalog.load_entries()
	var readme := FileAccess.get_file_as_string("res://README.md")
	var ids := {}
	var counts := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 198
	_check(entries.size() == 24, "catalog contains 24 vehicles")
	for entry: Dictionary in entries:
		var id: String = entry["id"]
		_check(not ids.has(id), id + " unique ID")
		ids[id] = true
		var menu: String = entry["menu_category"]
		counts[menu] = counts.get(menu, 0) + 1
		var expected_credit := "%s by Polyfork (%s), CC BY 4.0" % [entry["display_name"], entry["source_url"]]
		_check(entry["author"] == "Polyfork" and entry["license"] == "CC BY 4.0"
			and entry["source_url"].begins_with("https://polyfork.dev/asset/")
			and entry["attribution"] == expected_credit and readme.contains(expected_credit),
			id + " CC BY attribution")
		_check(not entry["category"].is_empty() and not entry["controller_type"].is_empty()
			and not entry["spawn_zone_hints"].is_empty(), id + " category, controller and zones")
		var dimensions: Dictionary = entry["dimensions_m"]
		_check(dimensions["length"] > 0 and dimensions["width"] > 0 and dimensions["height"] > 0,
			id + " dimensions")
		var profile: Dictionary = entry["physics_profile"]
		for key in ["mass_kg", "top_speed_kmh", "grip", "braking_m_s2"]:
			_check(profile[key] > 0, id + " positive " + key)
		var accel: Dictionary = profile["acceleration"]
		_check(accel.get("m_s2", 0) > 0 or (accel.get("target_kmh", 0) > 0 and accel.get("seconds", 0) > 0),
			id + " acceleration")
		_check(not profile["drive"].is_empty() and (profile["steer_angle_deg"] == null
			if id == "tracked_excavator" else profile["steer_angle_deg"] > 0), id + " drive and steering")
		_check(ResourceLoader.exists(entry["collision_model"]) and FileAccess.file_exists(entry["collision_data"]),
			id + " collision sources")
		var visual := Catalog.instantiate_visual(entry, rng)
		_check(visual != null, id + " model instantiates")
		if visual != null:
			_check_visual(entry, visual)
			visual.free()
	_check(counts == MENU_COUNTS, "expected menu counts")
	print("fleet_catalog_check: fails=%d" % _fails)
	quit(int(_fails > 0))


func _check_visual(entry: Dictionary, visual: Node3D) -> void:
	var id: String = entry["id"]
	var expected_wheels := ["Wheel_BL", "Wheel_BR", "Wheel_FL", "Wheel_FR"]
	var expected_tracks := []
	match id:
		"food_delivery_bicycle", "parked_bicycle":
			expected_wheels = ["Wheel_B", "Wheel_F"]
		"aviation_fuel_tanker_truck":
			expected_wheels.append_array(["Wheel_BL2", "Wheel_BR2"])
		"tracked_excavator":
			expected_wheels.clear()
			expected_tracks = ["Track_L", "Track_R"]
	var catalog_wheels: Array = entry["wheel_nodes"].duplicate()
	catalog_wheels.sort()
	expected_wheels.sort()
	_check(catalog_wheels == expected_wheels and entry["track_nodes"] == expected_tracks,
		id + " catalog wheel/track names")
	for part: String in expected_wheels + expected_tracks + entry["steer_nodes"]:
		var nodes := visual.find_children(part, "Node3D", true, false)
		_check(nodes.size() == 1 and not Common.mesh_instances(nodes[0]).is_empty(),
			id + " separate pivot with mesh " + part)
	_check(visual.find_children("*", "SpotLight3D", true, false).is_empty(), id + " no spotlights")

	var lamps := {}
	var paint_surfaces := 0
	var replacement: StandardMaterial3D
	for instance in Common.mesh_instances(visual):
		for surface in range(instance.mesh.get_surface_count()):
			var source := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			_check(source != null and source.vertex_color_use_as_albedo, id + " imported vertex colours")
			if source == null:
				continue
			var slot := source.resource_name
			var override := instance.get_surface_override_material(surface) as StandardMaterial3D
			if slot.begins_with("Lamp_") or slot == "Screen":
				lamps[slot] = true
				_check(not source.emission_enabled, id + " lamp off " + slot)
			if slot == "Glass":
				_check(is_equal_approx(source.albedo_color.a, 0.45)
					and source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, id + " translucent glass")
			if slot == entry["paint_slot"]:
				paint_surfaces += 1
				_check(is_equal_approx(source.roughness, 0.30) and is_equal_approx(source.metallic, 0.40),
					id + " paint PBR")
				if entry["recolourable"]:
					_check(override != null and override != source and not override.vertex_color_use_as_albedo,
						id + " isolated paint override")
					if replacement != null:
						_check(override == replacement, id + " shared paint within instance")
					replacement = override
					continue
			_check(override == null, id + " retains authored " + slot)
	var lamp_slots := lamps.keys()
	lamp_slots.sort()
	_check(lamp_slots == entry["lamp_slots"], id + " correct lamp slots")
	_check((paint_surfaces > 0) == (entry["paint_slot"] != null), id + " correct Paint slot")
	_check((replacement != null) == entry["recolourable"], id + " recolour policy applied")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_fails += 1
		print("FAIL: " + message)
