extends SceneTree

const Factory = preload("res://scripts/npc/npc_factory.gd")
const Spawner = preload("res://scripts/npc/npc_spawner.gd")
const Agent = preload("res://scripts/npc/npc_agent.gd")
const Loco = preload("res://scripts/soft_loco.gd")
const CATEGORIES := ["office", "student", "worker", "police", "tourist", "nude_bikini"]

var fails := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails <= 20:
			push_error("FAIL " + label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var spawner := Spawner.new()
	root.add_child(spawner)
	spawner.set_physics_process(false)
	var factory := spawner._factory
	check(factory.catalog.parts.size() >= 135 and factory.catalog.presets.size() >= 56, "catalog counts without asset loads")
	for id in factory.catalog.presets:
		var preset: Dictionary = factory.catalog.presets[id]
		check(factory.catalog.validate(preset, preset.parts) >= 0, "authored preset " + id)
	check_samples(spawner)
	check_pool_and_lod(spawner)
	check_retarget()
	spawner.free()
	print("v0641_npc_catalog_check: fails=", fails)
	quit(int(fails > 0))


func check_samples(spawner: Spawner) -> void:
	var factory := spawner._factory
	spawner.rng.seed = 246
	var male := 0
	var light := 0
	var varied := 0
	var underwear_free := {}
	for i in 10000:
		var sex := spawner.sample_sex()
		male += int(sex == "male")
		var category: String = CATEGORIES[i % CATEGORIES.size()]
		var zone := {"id": i % 7}
		var appearance := factory.build_appearance(i, sex, category, zone)
		check(not appearance.is_empty(), "appearance returned")
		if appearance.is_empty():
			continue
		var preset: Dictionary = factory.catalog.presets[appearance.preset]
		var slots := {}
		var triangles := 0
		for id in appearance.parts:
			var part: Dictionary = factory.catalog.parts[id]
			check(id.begins_with(sex + ":") and appearance.body in part.bodies, "body compatibility")
			check(not slots.has(part.slot), "duplicate slot " + part.slot)
			slots[part.slot] = true
			triangles += int(part.tris)
			if appearance.no_underwear:
				check("underwear" not in part.tags, "underwear-free clothing")
			if category != "nude_bikini":
				check("swimwear" not in part.tags and part.slot != "genitals", "explicit beach category")
		if slots.has("full_body"):
			check(not (slots.has("top") or slots.has("bottom") or slots.has("insert")), "full-body exclusivity")
		check(slots.has("body") and triangles == appearance.tris and triangles <= 20000, "gross budget")
		check(appearance.sex == sex and appearance.age >= 23, "adult same-sex appearance")
		if sex == "male":
			check(appearance.build == "Fit" and appearance.body == "male:Atlas", "single male build")
		if appearance.no_underwear:
			underwear_free[appearance.preset] = true
			var expected := PackedStringArray()
			for id in preset.mask_parts:
				expected.append_array(PackedStringArray(factory.catalog.parts[id].masks))
			expected.sort()
			check(appearance.masks == expected, "preserve authored no-underwear masks")
		varied += int(appearance.parts != preset.parts)
		check(appearance.skin_tone >= 0 and appearance.skin_tone <= 1 and appearance.skin_id in range(9), "light to wheat range")
		light += int(appearance.skin_tone < .5)
		if i < 120:
			check(appearance == factory.build_appearance(i, sex, category, zone), "seeded palette and outfit")
	check(male in range(1000, 1230), "default 1:8 ratio")
	check(light in range(6700, 7500), "mostly light")
	check(varied > 1000 and underwear_free.size() == 6, "random and authored variants covered")


func check_pool_and_lod(spawner: Spawner) -> void:
	var a := spawner._acquire()
	var outfit := spawner._factory.build_appearance(1, "female", "office", {})
	a.activate(spawner.graph, spawner.rng, Vector3.ZERO, 0, "female", "office", outfit, true)
	spawner.agents.append(a)
	for example in [[0, Agent.LOD.NEAR], [25, Agent.LOD.NEAR], [26, Agent.LOD.MID],
			[55, Agent.LOD.MID], [56, Agent.LOD.FAR]]:
		a.update_lod(example[0] * example[0])
		check(a.lod == example[1], "LOD boundary")
		var ticks: Array[int] = [0]
		var count := func(_delta: float) -> void: ticks[0] += 1
		a.animation_tick.connect(count)
		for i in 60:
			a.advance_animation(1.0 / 60.0)
		check(ticks[0] == int(Agent.LOD_HZ[a.lod]), "animation tick rate")
		a.animation_tick.disconnect(count)
	var b := spawner._acquire()
	b.activate(spawner.graph, spawner.rng, Vector3.ZERO, 0, "female", "office", outfit.duplicate(true), true)
	spawner.agents.append(b)
	check(a.get_node("Head").mesh == b.get_node("Head").mesh and
		a.get_node("Head").material_override == b.get_node("Head").material_override, "shared sphere and skin material")
	a.outfit_colors[0] = Color.BLACK
	check(b.outfit_colors[0] != Color.BLACK, "instance colors isolated")
	spawner._release(a)
	spawner._release(a)
	check(spawner._pool.size() == 1 and a.appearance.is_empty() and a.lod == Agent.LOD.NEAR
		and a.get_node("Head").material_override == null and not a.visible, "idempotent release clears state")
	check(spawner._acquire() == a, "reuse same agent")
	spawner.agents.append(a)
	spawner.clear_all()
	for i in Spawner.POOL_CAP + 1:
		var agent := spawner._acquire()
		var distance := 70.0 if i == 0 else 0.0
		agent.global_position = Vector3(distance, 0, i * 0.001)
		agent._timer = 100.0
		spawner.agents.append(agent)
	var far := spawner.agents[0]
	for i in 60:
		spawner._tick_agents(1.0 / 60.0, Vector3.ZERO)
	check(far.lod == Agent.LOD.FAR and far._timer < 99.5, "far AI receives turns under load")
	spawner.clear_all()
	check(spawner._pool.size() == Spawner.POOL_CAP, "bounded pool")


func check_retarget() -> void:
	var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/retarget_map.json"))
	var assigned := {}
	for source in map.source_to_target:
		var target: String = map.source_to_target[source]
		check(target in map.joints and not assigned.has(target), "valid unique target")
		assigned[target] = true
	for target in map.ignored_target:
		check(target in map.joints and not assigned.has(target), "valid ignored target")
		assigned[target] = true
	check(map.joints.size() == 53 and assigned.size() == 53, "all MPFB joints accounted for")
	var covered: Array = map.source_to_target.keys() + map.ignored_source
	check(covered.size() == Loco.LOCO_BONES.size() and "C_Head_a" not in covered, "source coverage and head excluded")
	for source in Loco.LOCO_BONES:
		check(source in covered, "LOCO_BONES coverage")
	for name in ["loco", "pair", "parkour"]:
		var raw := FileAccess.get_file_as_string("res://assets/characters/tifa/" + name + "-clips.json")
		check(not raw.contains('"C_Head_a"'), name + " head track excluded")
		if name == "loco":
			var data: Dictionary = JSON.parse_string(raw)
			for clip in data.clips.values():
				for source in clip.bones:
					check(source in covered, "locomotion clip coverage")
