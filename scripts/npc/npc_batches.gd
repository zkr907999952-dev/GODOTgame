extends RefCounted

const Factory = preload("res://scripts/npc/npc_factory.gd")

var groups := {}
var parent: Node3D
var factory: Factory


func _init(owner_node: Node3D, source: Factory) -> void:
	parent = owner_node
	factory = source


func join(agent: Node3D, key: String) -> bool:
	if not groups.has(key):
		var scene := factory.lod_scene(key)
		if not scene:
			return false
		var batch := MultiMeshInstance3D.new()
		batch.name = key
		batch.material_override = factory.lod_material(true)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = scene.get_node(key).mesh
		scene.free()
		batch.multimesh = mm
		parent.add_child(batch)
		groups[key] = {"mesh": mm, "members": [], "ground_offset": factory.lod_ground_offset(key)}
	var members: Array = groups[key].members
	var mesh: MultiMesh = groups[key].mesh
	members.append(agent)
	# Resizing clears all data. Keep spare slots across departures.
	if mesh.instance_count < members.size():
		mesh.instance_count = maxi(2, mesh.instance_count * 2)
		for i in members.size():
			_write(mesh, i, members[i], groups[key].ground_offset)
	else:
		_write(mesh, members.size()-1, agent, groups[key].ground_offset)
	mesh.visible_instance_count = members.size()
	return true


func leave(agent: Node3D, key: String) -> void:
	var members: Array = groups[key].members
	var mesh: MultiMesh = groups[key].mesh
	var slot := members.find(agent)
	var last: Node3D = members.pop_back()
	if last != agent:
		members[slot] = last
		_write(mesh, slot, last, groups[key].ground_offset)
	mesh.visible_instance_count = members.size()


func move(agent: Node3D, key: String) -> void:
	var group: Dictionary = groups[key]
	group.mesh.set_instance_transform(group.members.find(agent), _pose(agent, group.ground_offset))


func _write(mesh: MultiMesh, slot: int, agent, ground_offset: float) -> void:
	mesh.set_instance_transform(slot, _pose(agent, ground_offset))
	mesh.set_instance_custom_data(slot, Color(agent.palette_id, agent.appearance.skin_id, 0))


func _pose(agent: Node3D, ground_offset: float) -> Transform3D:
	var pose := agent.transform.rotated_local(Vector3.UP, PI)
	pose.origin.y += ground_offset
	return pose
