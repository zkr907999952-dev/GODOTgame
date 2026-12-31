extends Node3D

const GROUP := &"npc_clothing_drops"
var remaining := 10.


func place(agent: CharacterBody3D, rig: Skeleton3D, id: String, options: Dictionary) -> void:
	var cap := int(options.get("npc_drop_max", 12))
	if not options.get("npc_drops", true) or cap <= 0:
		queue_free()
		return
	var point := agent.global_position + Vector3(randf_range(-.45,.45), 0, randf_range(-.45,.45))
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * .6, point + Vector3.DOWN * 3., 1, [agent.get_rid()])
	var hit := agent.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		queue_free()
		return
	var bounds := AABB()
	for source in rig.get_children():
		if not source is MeshInstance3D or source.get_meta("part", "") != id:
			continue
		# Shared rest geometry, no skeleton or skin on the drop instance.
		var piece := MeshInstance3D.new()
		piece.mesh = source.mesh
		piece.skeleton = NodePath()
		piece.transform = source.transform
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in piece.mesh.get_surface_count():
			piece.set_surface_override_material(i, source.get_surface_override_material(i))
		var box := piece.transform * piece.get_aabb()
		bounds = box if get_child_count() == 0 else bounds.merge(box)
		add_child(piece)
	if not get_child_count():
		queue_free()
		return
	var drops := agent.get_tree().get_nodes_in_group(GROUP)
	while drops.size() >= cap:
		var oldest: Node = drops.pop_front()
		oldest.remove_from_group(GROUP)
		oldest.queue_free()
	agent.get_parent().add_child(self)
	add_to_group(GROUP)
	remaining = options.get("npc_drop_lifetime", 10.)
	var flat := Basis(Vector3.RIGHT, -PI/2).scaled(Vector3(1, options.get("npc_drop_flatten", .05), 1))
	flat = flat.rotated(Vector3.UP, randf() * TAU)
	var box := Transform3D(flat, Vector3.ZERO) * bounds
	var origin: Vector3 = hit.position - box.get_center() + Vector3.UP * (.01 + box.size.y * .5)
	global_transform = Transform3D(flat, origin)


func _process(delta: float) -> void:
	remaining -= delta
	if remaining <= 0.:
		queue_free()
