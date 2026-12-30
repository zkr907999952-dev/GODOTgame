extends SceneTree

const Spawner = preload("res://scripts/npc/npc_spawner.gd")
const Agent = preload("res://scripts/npc/npc_agent.gd")
const Factory = preload("res://scripts/npc/npc_factory.gd")
const CATEGORIES := ["office", "student", "worker", "police", "tourist", "nude_bikini"]
var fails := 0
var fallbacks := 0
var factory := Factory.new()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails <= 15:
			push_error("FAIL " + label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for sex in ["female", "male"]:
		for category in CATEGORIES:
			var a := factory.build_appearance(41, sex, category, {})
			check(a.category == category and a.age >= 23, sex + " " + category)
			check(a.skin_tone >= 0 and a.skin_tone <= 1, "light to wheat")
			check_model(a)
		check_pool(sex)
	for id in factory.catalog.presets:
		var preset: Dictionary = factory.catalog.presets[id]
		if id not in Factory.NUDE:
			# A bad authored weight must not leak into a clothed preset.
			preset.shape_weights["NudeCurvy" if preset.sex == "female" else "NudeAthletic"] = 1
		var a := preset.duplicate(true)
		a.preset = id
		a.masks = factory.catalog.merged_masks(preset, preset.parts)
		check_model(a)
	var bad := factory.build_appearance(12, "female", "office", {})
	bad.parts.append("female:missing")
	var fallback := factory.build_character(bad)
	check(fallback != null and fallback.get_meta("fallback", false) and
		fallback.get_meta("preset").begins_with("female:"), "same-sex fallback")
	if fallback:
		fallback.free()
	var missing := factory.build_appearance(9, "male", "worker", {})
	factory.catalog.parts[missing.body].path = "res://assets/npc/missing.glb"
	check(factory.build_character(missing) == null, "missing body keeps capsule")
	print("unexpected fallbacks=", fallbacks, " mask builds=", factory.mask_builds)
	print("v0642_npc_assembly_check: fails=", fails)
	quit(int(fails > 0))


func check_model(a: Dictionary) -> void:
	var model := factory.build_character(a)
	if not model or model.get_meta("fallback", false):
		fallbacks += 1
		check(false, "fallback " + a.preset)
		if model:
			model.free()
		return
	var sk := model.get_node("Skeleton3D") as Skeleton3D
	check(sk.get_bone_count() == 53 and model.find_children("*", "Skeleton3D", true, false).size() == 1, "one rig")
	var parts := {}
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var part: Dictionary = factory.catalog.parts[mesh.get_meta("part")]
		parts[mesh.get_meta("part")] = true
		if part.slot in ["top", "bottom", "footwear"] and not part.tints.is_empty():
			var cloth := mesh.get_surface_override_material(0) as StandardMaterial3D
			check(cloth != null and cloth.albedo_color in Agent.PALETTES[a.get("palette_id", 0)], "fabric tint")
		check(mesh.get_node(mesh.skeleton) == sk and mesh.skin != null, "shared rig")
		for i in mesh.get_blend_shape_count():
			var key: String = mesh.mesh.get_blend_shape_name(i)
			var weight: float = a.shape_weights.get(key, 0.0)
			if key in ["NudeCurvy", "NudeAthletic"] and a.preset not in Factory.NUDE:
				weight = 0
			check(is_equal_approx(mesh.get_blend_shape_value(i), weight), a.preset + " " + key)
	check(parts.size() == a.parts.size(), "all parts")
	var path := "Skeleton3D/" + str(a.body).get_slice(":", 1)
	var body := model.get_node(path) as MeshInstance3D
	var data: Dictionary = factory._bodies[a.sex]
	var hidden := {}
	for mask in a.masks:
		for ordinal in data.masks[mask]:
			hidden[ordinal] = true
	check(body.mesh.surface_get_array_index_len(0) == (data.offsets.size()-hidden.size())*3, "triangle union " + a.preset)
	if not hidden.is_empty():
		var builds := factory.mask_builds
		a.skin_tone = 1.0 if a.get("skin_tone", 0.0) < .5 else 0.0
		var copy := factory.build_character(a)
		var other := copy.get_node(path) as MeshInstance3D
		check(builds == factory.mask_builds and other.mesh == body.mesh, "reuse masked mesh")
		check(other.get_active_material(0) == body.get_active_material(0) and
			other.get_instance_shader_parameter("skin_tint") != body.get_instance_shader_parameter("skin_tint"), "isolated skin")
		copy.free()
	model.free()


func check_pool(sex: String) -> void:
	var spawner := Spawner.new()
	root.add_child(spawner)
	var agent := spawner._acquire()
	spawner.agents.append(agent)
	var a := factory.build_appearance(14, sex, "office", {})
	agent.activate(spawner.graph, spawner.rng, Vector3.ZERO, 0, sex, "office", a, true)
	check(not agent.get_node("Body").visible and agent.player.current_animation == "idle", "standing idle")
	var sk := agent.character.get_node("Skeleton3D") as Skeleton3D
	for clip in Agent.LOCO.get_animation_list():
		var anim: Animation = Agent.LOCO.get_animation(clip)
		var bones := {}
		for i in anim.get_track_count():
			if anim.track_get_type(i) == Animation.TYPE_ROTATION_3D:
				var bone := sk.find_bone(anim.track_get_path(i).get_subname(0))
				check(bone >= 0, "joint")
				bones[bone] = true
			for j in anim.track_get_key_count(i):
				check(anim.track_get_key_value(i, j).is_finite(), "finite " + clip)
		check(bones.size() == 53, "rotations " + clip)
		agent.player.play(clip)
		var lowest := INF
		for i in 24:
			agent.player.advance(anim.length / 24)
			for side in ["l", "r"]:
				var y := sk.get_bone_global_pose(sk.find_bone("foot_" + side)).origin.y
				lowest = minf(y, lowest)
				check(y >= -.1 and y < .9, "foot " + clip + " " + str(y))
		check(lowest < .24, "ground contact")
	agent.state = Agent.State.WALK
	agent.velocity = Vector3(1.32, 0, 0)
	agent.advance_animation(.04)
	check(agent.player.current_animation == "walk" and is_equal_approx(agent.player.speed_scale, 1.32 / Agent.walk_mps), "walk speed")
	agent.state = Agent.State.WAIT
	agent.advance_animation(.04)
	check(agent.player.current_animation == "idle", "wait idle")
	spawner._release(agent)
	check(agent.character == null and agent.player == null and agent.appearance.is_empty(), "pool clear")
	check(spawner._acquire() == agent, "pool reuse")
	var next := factory.build_appearance(2, sex, "police", {})
	agent.activate(spawner.graph, spawner.rng, Vector3.ZERO, 0, sex, "police", next, true)
	check(agent.character.get_meta("preset") == next.preset and agent.skin_tone == next.skin_tone, "fresh appearance")
	spawner.free()
