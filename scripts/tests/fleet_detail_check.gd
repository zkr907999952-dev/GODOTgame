extends SceneTree

const Catalog := preload("res://scripts/vehicles/fleet_catalog.gd")
const Common := preload("res://scripts/vehicles/vehicle_common.gd")
const Detail := preload("res://scripts/vehicles/fleet_detail.gd")
var fails := 0
var tile: Texture2D
var kinds := {}


func check(ok: bool, message: String) -> void:
	if not ok:
		print("FAIL ", message)
		fails += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var entries := Catalog.load_entries()
	check(entries.size() == 24, "24 fleet models")
	for entry in entries:
		var rig := CarController.FleetVisuals.new(entry)
		root.add_child(rig)
		check(rig.setup(), entry.id + " setup")
		var visual := rig.wrap
		var detail := rig.detail
		var count := 0
		var paint: StandardMaterial3D
		var sample: StandardMaterial3D
		for mesh in Common.mesh_instances(visual):
			for i in mesh.mesh.get_surface_count():
				var src := mesh.mesh.surface_get_material(i) as StandardMaterial3D
				var mat := mesh.get_active_material(i) as StandardMaterial3D
				var slot := src.resource_name
				if slot.begins_with("Lamp_") or slot == "Screen":
					check(mat == src and not mat.normal_enabled, slot)
					continue
				var kind: String = mat.get_meta("fleet_detail", "")
				var expected := {"Paint":"paint", "Glass":"glass", "Rim":"metal", "Trim":"plastic", "Tyre":"rubber"}
				if mesh.get_parent().name in entry.wheel_nodes + entry.track_nodes:
					expected.Trim = "rubber"
				elif mesh.get_parent().get_parent().name in entry.track_nodes:
					expected.Trim = "metal"
				check(kind == expected.get(slot), entry.id + " " + slot + " " + kind)
				kinds[kind] = true
				if not tile:
					tile = mat.normal_texture
				check(mat.normal_enabled and mat.uv1_triplanar and mat.normal_texture == tile
					and tile != null and mat.roughness_texture == tile, entry.id + " shared tile")
				check(mat.vertex_color_use_as_albedo == (slot != "Paint" or not entry.recolourable), slot)
				if slot == "Paint":
					paint = mat
				sample = mat
				count += 1
		check(count > 0, entry.id)
		detail.apply({"fleet_detail":false})
		if paint:
			check(not paint.normal_enabled and not paint.roughness_texture and is_equal_approx(paint.roughness, .3), "off")
			detail.apply({"fleet_detail_normal":.5, "fleet_detail_roughness":0.2})
			check(is_equal_approx(paint.normal_scale, .275) and paint.roughness_texture == tile, "strength")
		if entry == entries.back():
			detail.apply({"fleet_detail_normal":0.0, "fleet_detail_roughness":0.4})
			check(not sample.normal_enabled and sample.roughness_texture != null and sample.roughness_texture != tile, "roughness only")
		rig.free()
	check(kinds.size() == 5, str(kinds))
	var car := (load("res://assets/vehicles/car.glb") as PackedScene).instantiate() as Node3D
	var original := []
	for mesh in Common.mesh_instances(car):
		for i in mesh.mesh.get_surface_count():
			original.append(mesh.get_active_material(i))
	var detail := Detail.new()
	detail.bind(car)
	detail.apply({})
	check(not original.is_empty(), "sports car surfaces")
	for mesh in Common.mesh_instances(car):
		for i in mesh.mesh.get_surface_count():
			var mat := mesh.get_active_material(i)
			check(mat == original.pop_front() and not mat.has_meta("fleet_detail"), "sports car untouched")
	car.free()
	print("fleet_detail_check: fails=%d" % fails)
	quit(int(fails > 0))
