extends SceneTree

const Catalog := preload("res://scripts/vehicles/ship_catalog.gd")
const Common := preload("res://scripts/vehicles/vehicle_common.gd")
const ZONES := {
	"feeder_container_ship": "far_sea",
	"amsterdam_canal_tour_boat": "harbor",
	"huangpu_sightseeing_boat": "harbor",
	"motor_cruiser": "harbor",
	"harbour_tug": "harbor",
	"painted_rowing_boat": "near_shore",
	"hanga_roa_fishing_boat": "harbor",
	"ships_longboat": "near_shore",
	"hms_belfast": "shallow_sea",
	"transatlantic_ocean_liner": "far_sea",
}
const PARTS := {
	"feeder_container_ship": ["Door_Port", "Door_Starboard", "radar_main", "radar_top", "lifeboat"],
	"amsterdam_canal_tour_boat": ["door_entry", "door_rear", "lifebuoy_port", "lifebuoy_starboard"],
	"huangpu_sightseeing_boat": ["radar"],
	"motor_cruiser": ["Drive", "drive_tilt", "Propeller", "SteeringWheel", "hatch"],
	"harbour_tug": ["drum_bow", "drum_aft", "mast", "radar", "lifebuoy_port", "lifebuoy_starboard"],
	"painted_rowing_boat": ["oar_port", "oar_starboard"],
	"hanga_roa_fishing_boat": ["net", "Outboard", "Propeller"],
	"ships_longboat": ["Rudder", "mast", "oars"],
	"hms_belfast": ["turret_a", "turret_b", "turret_x", "turret_y", "Rudder"],
	"transatlantic_ocean_liner": [],
}

var _fails := 0


func _initialize() -> void:
	var entries := Catalog.load_entries()
	var readme := FileAccess.get_file_as_string("res://README.md")
	var seen := {}
	_check(entries.size() == ZONES.size(), "catalog contains ten ships")
	for entry: Dictionary in entries:
		var id: String = entry.get("id", "")
		_check(ZONES.has(id) and not seen.has(id), id + " unique expected ID")
		seen[id] = true
		_check_entry(entry, readme)
	_check(seen.size() == ZONES.size(), "all expected ship IDs represented")
	print("ship_catalog_check: fails=%d" % _fails)
	quit(int(_fails > 0))


func _check_entry(entry: Dictionary, readme: String) -> void:
	var id: String = entry.get("id", "")
	var base := "res://assets/vehicles/ships/" + id + "/"
	var model_valid: bool = entry.get("model") == base + "model.glb"
	_check(model_valid, id + " model path")
	var metadata := {}
	for pair in [["ship_data", "ship.json"], ["collision_data", "collision.json"],
			["buoyancy_data", "buoyancy.json"], ["walkable_grid", "walkable_grid.json"]]:
		var path: String = entry.get(pair[0], "")
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		_check(path == base + pair[1] and data is Dictionary and not data.is_empty(),
			id + " metadata " + pair[0])
		metadata[pair[0]] = data if data is Dictionary else {}

	var ship: Dictionary = metadata["ship_data"]
	var display_name: String = entry.get("display_name", "")
	_check(ship.get("id") == id and ship.get("name") == display_name and not display_name.is_empty(),
		id + " display name and source identity")
	var profile: Dictionary = ship.get("physics", {})
	_check(not profile.is_empty() and entry.get("physics_profile") == profile, id + " physics profile")
	var zone: String = ZONES.get(id, "")
	_check(not zone.is_empty() and entry.get("spawn_zone") == zone and entry.get("sailing_zone") == zone
		and profile.get("spawn_zone") == zone, id + " spawn and sailing zones")
	var dimensions: Dictionary = entry.get("dimensions_m", {})
	for axis in ["length", "beam", "height"]:
		_check(dimensions.get(axis, 0) > 0 and dimensions.get(axis) == profile.get(axis + "_m"),
			id + " " + axis)
	var helm: Dictionary = ship.get("helm", {}).duplicate()
	var exits: Array = [helm.get("exit")] + helm.get("exit_alternatives", [])
	helm.erase("exit")
	helm.erase("exit_alternatives")
	var facing_z := 1.0 if id == "painted_rowing_boat" else -1.0
	_check(helm.get("facing") == [0.0, 0.0, facing_z] and entry.get("helm") == helm
		and exits[0] != null and entry.get("exit_points") == exits, id + " helm and exits")
	var probes: Array = metadata["buoyancy_data"].get("probes", [])
	_check(probes.size() >= 6 and probes.size() <= 12 and entry.get("buoyancy_probe_count") == probes.size(),
		id + " buoyancy probe count")
	_check(not metadata["collision_data"].get("shapes", []).is_empty()
		and not metadata["walkable_grid"].get("points", []).is_empty(), id + " collision and deck data")
	var source_url: String = entry.get("source_url", "")
	var credit := "%s by Polyfork (%s), CC BY 4.0" % [display_name, source_url]
	_check(entry.get("license") == "CC BY 4.0" and entry.get("author") == "Polyfork"
		and source_url.begins_with("https://polyfork.dev/asset/") and entry.get("attribution") == credit
		and readme.contains("\n- " + credit + "\n"), id + " CC BY attribution")

	var visual := Catalog.instantiate_visual(entry) if model_valid else null
	_check(visual != null, id + " model instantiates")
	if visual != null:
		_check_visual(visual, id, ship, exits.size())
		visual.free()


func _check_visual(visual: Node3D, id: String, ship: Dictionary, exit_count: int) -> void:
	var anchors := ["Helm_DriverSeat", "Helm_Floor", "Helm_Exit"]
	for index in range(1, exit_count):
		anchors.append("Helm_Exit_Alt_%d" % index)
	for boarding: Dictionary in ship.get("boarding", []):
		anchors.append("Board_Water_" + boarding["side"])
		anchors.append("Board_Deck_" + boarding["side"])
	for key in ["propellers", "rudders", "oars", "bow_splash_emitters", "stern_wake_emitters",
			"proposed_navigation_lights"]:
		for marker: Dictionary in ship.get(key, []):
			anchors.append(marker["name"])
	for anchor: String in anchors:
		_check(visual.find_children("Anchor_" + anchor, "Node3D", true, false).size() == 1,
			id + " anchor " + anchor)
	for part: String in ["Body"] + PARTS.get(id, []):
		var nodes := visual.find_children(part, "Node3D", true, false)
		_check(nodes.size() == 1 and (nodes[0] is MeshInstance3D or not Common.mesh_instances(nodes[0]).is_empty()),
			id + " separate mesh node " + part)
	_check(visual.find_children("*", "SpotLight3D", true, false).is_empty(), id + " no spotlights")
	for instance in Common.mesh_instances(visual):
		for surface in range(instance.mesh.get_surface_count()):
			var material := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			_check(material != null and material.vertex_color_use_as_albedo
				and (instance.mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0,
				id + " vertex colours on " + str(instance.name))


func _check(ok: bool, label: String) -> void:
	if not ok:
		_fails += 1
		print("FAIL: " + label)
