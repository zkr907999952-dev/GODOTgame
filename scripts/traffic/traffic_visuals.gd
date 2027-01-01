extends Node3D
## Fleet GLBs use vertex colours. Flatten their static parts once, then submit
## transforms to fixed-size batches. Never instantiate a vehicle controller.
const Catalog = preload("res://scripts/vehicles/fleet_catalog.gd")
const Common = preload("res://scripts/vehicles/vehicle_common.gd")
# Approximate seated eye positions, in the fleet's ground-relative -Z frame.
const EYES := {
	"small_hatchback_car": Vector3(-.38, 1.19, .04),
	"saloon_car": Vector3(-.4, 1.18, .08),
	"crew_station_wagon": Vector3(-.43, 1.48, -.15),
	"istanbul_yellow_taxi": Vector3(-.4, 1.25, .04),
	"small_delivery_van": Vector3(-.44, 1.51, -.76),
	"ranger_pickup_truck": Vector3(-.42, 1.53, -.28),
	"istanbul_yellow_city_bus": Vector3(-.71, 1.91, -5.15),
}
const MIX := [0,0,0,0,1,1,1,1,2,2,3,3,3,4,4,5,5,6]

class Batch:
	var mesh := MultiMesh.new()
	var used := 0

	func put(xf: Transform3D) -> void:
		mesh.set_instance_transform(used, xf)
		used += 1


var models: Array[Dictionary] = []
var lengths := PackedFloat32Array()
var _body: Array[Batch] = []
var _glass: Array[Batch] = []
var _tinted: Array[Batch] = []
var _eyes: Array[Vector3] = []
var _drivers := []
var _batches: Array[Batch] = []


func _batch(source: Mesh, limit: int, material: Material = null) -> Batch:
	var batch := Batch.new()
	batch.mesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh.mesh = source
	batch.mesh.instance_count = limit
	batch.mesh.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch.mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_batches.append(batch)
	return batch


func build(cap: int, drivers: int) -> void:
	if not _body.is_empty():
		return
	var entries := {}
	for entry in Catalog.load_entries():
		entries[entry.id] = entry
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("243341")
	dark.roughness = .22
	dark.cull_mode = BaseMaterial3D.CULL_DISABLED
	var clear := dark.duplicate() as StandardMaterial3D
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.albedo_color.a = .25
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = .55
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	for id in EYES:
		var entry: Dictionary = entries[id]
		# The traffic batches use the imported paint. Keep it on handover.
		entry.recolourable = false
		entry.traffic_passenger = id != "istanbul_yellow_city_bus"
		models.append(entry)
		var scene: Node3D = load(entry.model).instantiate()
		var parts := [SurfaceTool.new(), SurfaceTool.new()]
		var offsets := [0, 0]
		for part in parts:
			part.begin(Mesh.PRIMITIVE_TRIANGLES)
		for instance in Common.mesh_instances(scene):
			var xf := instance.transform
			var parent := instance.get_parent() as Node3D
			while parent:
				xf = parent.transform * xf
				parent = parent.get_parent() as Node3D
			for i in instance.mesh.get_surface_count():
				var mat := instance.get_active_material(i) as StandardMaterial3D
				var slot := int(mat.resource_name == "Glass")
				var part: SurfaceTool = parts[slot]
				var arrays := instance.mesh.surface_get_arrays(i)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				var colors = arrays[Mesh.ARRAY_COLOR]
				var base: int = offsets[slot]
				offsets[slot] += vertices.size()
				for j in vertices.size():
					var color := mat.albedo_color
					if colors != null:
						color *= colors[j]
					part.set_color(color)
					part.set_normal((xf.basis * normals[j]).normalized())
					part.add_vertex(xf * vertices[j])
				for index in arrays[Mesh.ARRAY_INDEX]:
					part.add_index(base + index)
		scene.free()
		var glass: Mesh = parts[1].commit()
		_body.append(_batch(parts[0].commit(), cap, paint))
		_tinted.append(_batch(glass, cap, dark))
		_glass.append(_batch(glass, drivers, clear))
		_eyes.append(EYES[id])
		lengths.append(entry.dimensions_m.length)
	# A seated bust with shoulders, face and hair. No skeleton, physics or NPC ticks.
	for spec in [[Vector3(0,-.34,0), Vector3(.48,.58,.29), "384961"],
			[Vector3.ZERO, Vector3(.20,.26,.22), "daa883"],
			[Vector3(0,.075,.025), Vector3(.22,.16,.235), "352923"]]:
		var sphere := SphereMesh.new()
		sphere.radial_segments = 10
		sphere.rings = 5
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(spec[2])
		_drivers.append([_batch(sphere, drivers, mat), Transform3D(Basis.from_scale(spec[1]), spec[0])])


func submit(model: int, xf: Transform3D, driver: bool) -> void:
	_body[model].put(xf)
	if driver:
		_glass[model].put(xf)
		var seat := xf.translated_local(_eyes[model])
		for part in _drivers:
			part[0].put(seat * part[1])
	else:
		_tinted[model].put(xf)


func flush() -> void:
	for batch in _batches:
		if batch.mesh.visible_instance_count != batch.used:
			batch.mesh.visible_instance_count = batch.used
		batch.used = 0
