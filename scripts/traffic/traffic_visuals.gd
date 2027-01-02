extends Node3D
## Fleet GLBs use vertex colours. Flatten their static parts once, then submit
## transforms to fixed-size batches. Never instantiate a vehicle controller.
const CITY_BOUNDS := AABB(Vector3(-2500, -100, -2500), Vector3(5000, 400, 5000))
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


const Driver = preload("seated_driver.gd")

class Wheel:
	var batch: Batch
	var center: Vector3
	var front: bool

	func pose(travel: float, steer: float) -> Transform3D:
		# Ground-relative axle height equals tyre radius in the fleet catalog.
		var spin := Basis(Vector3.RIGHT, -travel / maxf(.05, center.y))
		if front:
			spin = Basis(Vector3.UP, steer) * spin
		return Transform3D(spin, center)


var _wheels := []
var _fixed_wheels: Array[Batch] = []
var _seated: Array[Batch] = []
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
	# display() already interpolates and distance sorting can reassign slots.
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.layers = 1
	node.custom_aabb = CITY_BOUNDS
	node.multimesh = batch.mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_batches.append(batch)
	return batch


func build(cap: int, drivers: int, factory: Driver.Factory) -> void:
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
		var wheels: Array[Wheel] = []
		var slots := {}
		for part in parts:
			part.begin(Mesh.PRIMITIVE_TRIANGLES)
		for instance in Common.mesh_instances(scene):
			var xf := instance.transform
			var wheel_node: Node3D = instance
			while wheel_node and String(wheel_node.name) not in entry.wheel_nodes:
				wheel_node = wheel_node.get_parent() as Node3D
			var parent := instance.get_parent() as Node3D
			while parent:
				xf = parent.transform * xf
				parent = parent.get_parent() as Node3D
			if wheel_node and not slots.has(wheel_node):
				var wheel := Wheel.new()
				var pivot := wheel_node.transform
				var ancestor := wheel_node.get_parent() as Node3D
				while ancestor:
					pivot = ancestor.transform * pivot
					ancestor = ancestor.get_parent() as Node3D
				wheel.center = pivot.origin
				wheel.front = wheel_node.name.begins_with("Wheel_F")
				wheels.append(wheel)
				slots[wheel_node] = parts.size()
				var tool := SurfaceTool.new()
				tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				parts.append(tool)
				offsets.append(0)
			for i in instance.mesh.get_surface_count():
				var mat := instance.get_active_material(i) as StandardMaterial3D
				var slot: int = slots.get(wheel_node, int(mat.resource_name == "Glass"))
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
					part.add_vertex(xf * vertices[j] - (wheels[slot-2].center if slot >= 2 else Vector3.ZERO))
				for index in arrays[Mesh.ARRAY_INDEX]:
					part.add_index(base + index)
		scene.free()
		_wheels.append(wheels)
		var fixed := SurfaceTool.new()
		for i in wheels.size():
			var mesh: Mesh = parts[i+2].commit()
			wheels[i].batch = _batch(mesh, cap, paint)
			fixed.append_from(mesh, 0, Transform3D(Basis.IDENTITY, wheels[i].center))
		_fixed_wheels.append(null if wheels.is_empty() else _batch(fixed.commit(), cap, paint))
		var glass: Mesh = parts[1].commit()
		_body.append(_batch(parts[0].commit(), cap, paint))
		_tinted.append(_batch(glass, cap, dark))
		_glass.append(_batch(glass, drivers, clear))
		_eyes.append(EYES[id])
		lengths.append(entry.dimensions_m.length)
	for key in ["male_office_mid", "female_tourist_mid"]:
		_seated.append(_batch(Driver.bake(factory, key), drivers))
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


func driver_count() -> int:
	var total := _drivers[0][0].mesh.visible_instance_count as int
	for batch in _seated:
		total += batch.mesh.visible_instance_count
	return total


func submit(model: int, xf: Transform3D, driver: bool, variant: int, rolling: bool,
		travel: float, steer: float) -> void:
	_body[model].put(xf)
	if rolling:
		for wheel: Wheel in _wheels[model]:
			wheel.batch.put(xf * wheel.pose(travel, steer))
	elif _fixed_wheels[model]:
		_fixed_wheels[model].put(xf)
	if driver:
		_glass[model].put(xf)
		var seat := xf.translated_local(_eyes[model])
		if variant >= 0:
			_seated[variant % _seated.size()].put(seat.rotated_local(Vector3.UP, PI))
		else:
			for part in _drivers:
				part[0].put(seat * part[1])
	else:
		_tinted[model].put(xf)


func flush() -> void:
	for batch in _batches:
		if batch.mesh.visible_instance_count != batch.used:
			batch.mesh.visible_instance_count = batch.used
		batch.used = 0


# Roof bars and striped barricades share immutable unit boxes. Only transforms
# and the two shared emission gains change during play.
var _trim: Batch
var _orange: Batch
var _white: Batch
var _beacons: Array[Batch] = []
var _flash: Array[StandardMaterial3D] = []
var _phase := -1


func _boxes(color: Color, count: int, flash := false) -> Batch:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if flash:
		mat.emission_enabled = true
		mat.emission = color
		_flash.append(mat)
	var box := BoxMesh.new()
	box.material = mat
	return _batch(box, count)


func build_police(cap: int) -> void:
	if _trim:
		return
	_trim = _boxes(Color("172439"), cap)
	_orange = _boxes(Color("ff6214"), 12)
	_white = _boxes(Color.WHITE, 12)
	for color in [Color("ff1428"), Color("166cff")]:
		_beacons.append(_boxes(color.darkened(.75), cap))
		_beacons.append(_boxes(color, cap, true))


func police_car(xf: Transform3D, height: float, active: bool, time: float, barrier_width: float) -> void:
	var phase := int(time * 6.) % 2
	if phase != _phase:
		_phase = phase
		for i in 2:
			_flash[i].emission_energy_multiplier = 5. if phase == i else .12
	var roof := xf.translated_local(Vector3(0.,height,0.))
	_trim.put(roof.scaled_local(Vector3(1.36,.1,.34)))
	for i in 2:
		var lamp := roof.translated_local(Vector3((i-.5)*.65,.115,0.))
		_beacons[i*2 + int(active)].put(lamp.scaled_local(Vector3(.62,.16,.29)))
	if barrier_width <= 0.:
		return
	var bar := xf.translated_local(Vector3((barrier_width-3.25)*.5,.78,3.4))
	for i in 8:
		var stripe := bar.translated_local(Vector3((i-3.5)*barrier_width/8.,0.,0.))
		(_orange if i%2 else _white).put(stripe.scaled_local(Vector3(barrier_width/8.,.35,.16)))
	for side in [-1.,1.]:
		_orange.put(bar.translated_local(Vector3(side*.95,-.47,0.)).scaled_local(Vector3(.13,.62,.14)))
		_white.put(bar.translated_local(Vector3(side*.95,-.735,0.)).scaled_local(Vector3(.37,.09,.6)))
