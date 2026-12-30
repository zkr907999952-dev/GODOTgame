extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Batches = preload("res://scripts/npc/npc_batches.gd")
const Factory = preload("res://scripts/npc/npc_factory.gd")
const PEDESTRIAN = preload("res://scenes/npc/pedestrian.tscn")
var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + message)


func check_contact(y: float, key: String) -> void:
	check(y >= -0.005 and y <= 0.025, "%s sole Y %.6f" % [key, y])


func run() -> void:
	var factory := Factory.new()
	var manifest: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/npc/lod/manifest.json"))
	var agent := PEDESTRIAN.instantiate() as Agent
	root.add_child(agent)
	var rng := RandomNumberGenerator.new()
	agent.factory = factory
	for id in factory.catalog.presets:
		var a: Dictionary = factory.catalog.presets[id].duplicate(true)
		a.merge({"preset": id, "palette_id": 0, "skin_id": 0, "skin_tone": 0.0})
		agent.activate(null, rng, Vector3.ZERO, 0, a.sex, a.category, a, false)
		check(agent.character != null and agent.character.get_meta("preset", "") == id, id + " assembled")
		if not agent.character:
			continue
		var min_y := INF
		for part in a.parts:
			min_y = minf(min_y, factory.catalog.parts[part].min_y)
		check_contact(min_y + agent.character.position.y, id)
		check_animation(agent.character, agent.player, id)

	var batch_root := Node3D.new()
	root.add_child(batch_root)
	var batches := Batches.new(batch_root, factory)
	for entry in manifest.files:
		var key: String = entry.path.get_basename()
		if entry.skinned:
			var model := factory.build_standin(key, agent.appearance)
			check_contact(entry.min_y + model.position.y, key)
			model.free()
		elif batches.join(agent, key):
			var group: Dictionary = batches.groups[key]
			# Unit-test the transform used by both join and move. The dummy
			# renderer does not expose MultiMesh transform readback.
			var pose := batches._pose(agent, group.ground_offset)
			check_contact(entry.min_y + pose.origin.y - agent.position.y, key)
			batches.leave(agent, key)
		else:
			check(false, key + " batch join")

	agent.activate(null, rng, Vector3.ZERO, 0, "female", "office", {}, false)
	check_label(agent)
	await check_floor(agent)
	agent.free()
	batch_root.free()
	print("v0644_npc_ground_label_check: fails=", fails)
	quit(int(fails > 0))


func check_animation(model: Node3D, player: AnimationPlayer, key: String) -> void:
	var rig := model.get_node("Skeleton3D") as Skeleton3D
	# Gather skin inputs once. Probe the actual near-ground vertices of all
	# parts, including the body, footwear and hosiery.
	var probes := []
	for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", false, false):
		var skin := mesh.skin
		var bones := PackedInt32Array()
		for i in skin.get_bind_count():
			bones.append(rig.find_bone(skin.get_bind_name(i)))
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var stride := int(float(joints.size()) / vertices.size())
			var used := {}
			for index in arrays[Mesh.ARRAY_INDEX]:
				used[index] = true
			var shapes: Array = mesh.mesh.surface_get_blend_shape_arrays(surface)
			var active_shapes := []
			for j in shapes.size():
				var weight := mesh.get_blend_shape_value(j)
				if not is_zero_approx(weight):
					active_shapes.append([shapes[j][Mesh.ARRAY_VERTEX], weight])
			for i: int in used:
				if vertices[i].y > 0.12:
					continue
				var vertex := vertices[i]
				for shape in active_shapes:
					var delta: Vector3 = shape[0][i]
					if mesh.mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
						delta -= vertices[i]
					vertex += delta * shape[1]
				if vertex.y > 0.04:
					continue
				var binds := PackedInt32Array()
				var points := PackedVector3Array()
				var influences := PackedFloat32Array()
				for j in stride:
					var index := i * stride + j
					if weights[index] > 0.0:
						var bind := joints[index]
						binds.append(bones[bind])
						points.append(skin.get_bind_pose(bind) * vertex)
						influences.append(weights[index])
				probes.append([binds, points, influences])
	check(not probes.is_empty(), key + " sole probes")
	for clip in ["idle", "walk", "run"]:
		player.play(clip)
		var duration := player.get_animation(clip).length
		var lowest := INF
		var highest := -INF
		for i in 120:
			player.seek(duration * (i + 0.37) / 120.0, true)
			var bones := []
			for j in rig.get_bone_count():
				bones.append(rig.get_bone_global_pose(j))
			var y := INF
			for probe in probes:
				var vertex_y := 0.0
				for j in probe[0].size():
					var point: Vector3 = bones[probe[0][j]] * probe[1][j]
					vertex_y += point.y * probe[2][j]
				y = minf(y, vertex_y + model.position.y)
			lowest = minf(lowest, y)
			highest = maxf(highest, y)
		check(lowest >= -0.0005, "%s %s sunk to %.6f" % [key, clip, lowest])
		check(lowest <= 0.025 and (clip == "run" or highest <= 0.025),
			"%s %s lifted to %.6f (lowest %.6f)" % [key, clip, highest, lowest])


func check_label(agent: Agent) -> void:
	var label := agent.get_node("Label") as Label3D
	check(not label.visible, "hidden on activate")
	for sample in [[0.0, 1.0], [5.0, 1.0], [7.0, 1.0], [8.5, 0.5],
			[10.0, 0.0], [10.5, 0.0], [20.0, 0.0]]:
		agent.update_label(sample[0] * sample[0])
		check(label.visible == (sample[1] > 0.0), "label visibility at %s m" % sample[0])
		check(is_equal_approx(label.modulate.a, sample[1]) and
			is_equal_approx(label.outline_modulate.a, sample[1]), "label alpha at %s m" % sample[0])
	agent.update_label(0.0)
	agent.deactivate()
	check(not label.visible, "hidden on deactivate")


func check_floor(agent: Agent) -> void:
	var floor_body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 1, 4)
	collision.shape = box
	collision.position.y = 2.5
	floor_body.add_child(collision)
	root.add_child(floor_body)
	agent.activate(null, RandomNumberGenerator.new(), Vector3.UP * 3.1,
		0, "female", "office", {}, false)
	for i in 30:
		await physics_frame
		agent.move_tick(1.0 / 60.0)
	check(agent.is_on_floor(), "agent seated on physics floor")
	check_contact(agent.global_position.y - 3.0, "agent root")
	floor_body.free()
