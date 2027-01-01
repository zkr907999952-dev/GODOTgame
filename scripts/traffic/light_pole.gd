extends RefCounted
## All transforms are in city metres. Keep originals because headless MultiMesh
## and renderer readback need not retain CPU-side transforms.
var base: Vector3
var tip: Vector3
var height: float
var model: Node3D
var instances := []
var changed: Callable
var broken := false
var lanes := []
var colliders := []


func _init(origin: Vector3, end: Vector3) -> void:
	base = origin
	tip = end
	height = end.y - origin.y


func put(batch: MultiMesh, index: int, pose: Transform3D) -> void:
	instances.append([batch, index, pose])
	batch.set_instance_transform(index, pose)


func instance_pose(item: Array) -> Transform3D:
	if broken:
		return Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.DOWN * 100.)
	return item[2]


func set_broken(value: bool) -> void:
	broken = value
	for item in instances:
		item[0].set_instance_transform(item[1], instance_pose(item))
	if model:
		model.visible = not value
		if value:
			for body in model.find_children("*", "StaticBody3D", true, false):
				colliders.append([body, body.collision_layer, body.collision_mask])
				body.collision_layer = 0
				body.collision_mask = 0
		else:
			for item in colliders:
				item[0].collision_layer = item[1]
				item[0].collision_mask = item[2]
			colliders.clear()
	if changed.is_valid():
		changed.call(value)
