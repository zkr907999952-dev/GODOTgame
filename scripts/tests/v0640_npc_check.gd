extends SceneTree

var fails := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func _initialize():
	run.call_deferred()


func check_graph(g):
	check(g.load_graph() and g.positions.size() == 4929, "graph loaded")
	var seen := {}
	var largest := 0
	var crossings := 0
	var costs := {}
	var kinds := {}
	var zones := {}
	var links := 0
	for i in g.positions.size():
		if seen.has(i):
			continue
		var queue := [i]
		seen[i] = true
		var cursor := 0
		while cursor < queue.size():
			var id = queue[cursor]
			cursor += 1
			check(not g.is_forbidden(g.positions[id]), "node outside forbidden rectangles")
			kinds[g.node_kind(id)] = true
			var zone = g.zone_at(g.positions[id])
			if not zone.is_empty():
				zones["normal_street" if zone.id.begins_with("normal_street") else zone.id.get_slice("_", 0)] = true
			for j in g.neighbours(id):
				costs[g.edge_cost(id, j)] = true
				check(g.edge_cost(id, j) == g.edge_cost(j, id), "symmetric cost")
				if g.is_crossing(id, j):
					crossings += 1
					check(g.is_crossing(j, id) and g.edge_cost(id, j) == 1.0
							and g.node_kind(id) == "sidewalk" and g.node_kind(j) == "sidewalk"
							and g.path(id, j, 1) == [j], "bidirectional crossing")
				links += 1
				check(id in g.neighbours(j), "symmetric edge")
				if not seen.has(j):
					seen[j] = true
					queue.append(j)
		largest = maxi(largest, queue.size())
	check(links == 13428 and largest >= .95 * g.positions.size(), "connectivity")
	check(crossings == 2 * g.crossing_count() and g.crossing_count() >= 50, "crossings")
	check(kinds.has_all(["sidewalk", "open", "beach", "road"]) and costs.has_all([1.0, 1.2, 1.8, 4.0]), "terrain")
	check(zones.has_all(["beach", "commercial", "residential", "industrial", "normal_street"])
			and g.zone_at(Vector3(1100, 0, 1100)).id == "wilderness", "zone coverage")
	var fixture := preload("res://scripts/npc/sidewalk_graph.gd").new()
	fixture.positions = PackedVector3Array([Vector3.ZERO, Vector3(1, 10, .2), Vector3(2, 0, 0)])
	fixture._links.assign([PackedInt32Array([2, 1]), PackedInt32Array([0, 2]), PackedInt32Array([0, 1])])
	fixture._costs[Vector2i(0, 2)] = 4.0
	check(fixture.path(0, 2) == [1, 2] and fixture.path(2, 0) == [1, 0]
			and fixture.path(0, 2, 1) == [2], "prefer horizontal sidewalk detour within budget")
	fixture._links[1] = PackedInt32Array([0])
	fixture._links[2] = PackedInt32Array([0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 184
	var sidewalk := 0
	for i in 1000:
		sidewalk += int(fixture.random_destination(0, -1, rng) == 1)
	check(abs(sidewalk - 800) < 60, "inverse cost sampling")


func check_heatmap(game):
	var mv = game.map_view
	var cfg = game.settings
	cfg.set_npc_heatmap(false)
	game.open_overhead()
	check(not mv._heat_root, "disabled by setting")
	cfg.set_npc_heatmap(true)
	check(mv._heat_root.visible and mv._legend.visible and mv._heat_root.get_child_count() == 69, "zone meshes")
	var mesh = mv._heat_root.get_child(0).mesh
	var mat = mv._heat_materials[0]
	var before = mat.albedo_color
	var buttons = mv._legend.find_children("*", "Button", true, false)
	check(buttons.size() == 7 and mv._legend.get_child(0).mouse_filter == Control.MOUSE_FILTER_IGNORE, "legend")
	for button in buttons.slice(1):
		button.pressed.emit()
		check(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED, "map mouse free")
		if button.text == "白领":
			check(mat.albedo_color != before, "filter recolor")
	check(mv._filter == 6 and mv.find_children("*", "SpotLight3D", true, false).is_empty(), "filters and lighting")
	cfg.set_npc_heatmap(false)
	check(not mv._heat_root.visible and not mv._legend.visible, "live hide")
	cfg.set_npc_heatmap(true)
	game.close_overhead()
	check(not mv._heat_root.visible and not mv._legend.visible, "closed")
	game.open_overhead()
	check(mv._heat_root.visible and mesh == mv._heat_root.get_child(0).mesh, "static mesh reuse")
	game.close_overhead()


func check_sampling(s):
	s.rng.seed = 184
	s.set_ratio(1, 8)
	var beach = s.graph.zones.filter(func(z): return z.id.begins_with("beach_"))[0]
	var males := 0
	var swim := 0
	for i in 10000:
		males += int(s.sample_sex() == "male")
		swim += int(s.sample_category(beach) == "nude_bikini")
	check(abs(males - 1111) < 120 and abs(swim - 5500) < 200, "ratio and beach weights")
	s.set_tendencies(PackedFloat32Array([0, 0, 0, 0, 0, 0]))
	check(s.sample_category(beach) == "", "zero weights")
	s.set_tendencies(PackedFloat32Array([1, 1, 1, 1, 1, 1]))


func check_settings(cfg, s):
	cfg.set_npc_auto_spawn(false)
	cfg.set_npc_ratio(3, 5)
	cfg.set_npc_population_cap(100)
	check(s.population_cap == 60 and not s.auto_enabled and s.male_probability == .375, "live settings")
	cfg.set_npc_population_cap(4)
	cfg.set_npc_heatmap(true)
	cfg.save_cfg()
	cfg.npc_heatmap = false
	cfg.npc_auto_spawn = true
	cfg.npc_male_ratio = 0
	cfg.npc_female_ratio = 0
	cfg.npc_population_cap = 0
	cfg.load_cfg()
	check(cfg.npc_heatmap and not cfg.npc_auto_spawn and cfg.npc_male_ratio == 3 and cfg.npc_female_ratio == 5
			and cfg.npc_population_cap == 4, "settings round trip")


func check_placement(s):
	var g = s.graph
	var data = JSON.parse_string(FileAccess.get_file_as_string(g.DATA))
	for i in range(0, data.forbidden.size(), 137):
		var r = data.forbidden[i]
		var center := Vector3((r[0]+r[2])*.5, 0, (r[1]+r[3])*.5)
		check(s.spawn_manual("male", center).reason == "建筑禁区", "forbidden")
	check(s.spawn_manual("male", Vector3(1100, 0, 1100)).reason == "距离步行路线太远", "remote")
	var pos: Vector3 = g.positions[0]
	check(s.spawn_manual("male", pos + Vector3.UP*10).reason == "没有可站立的地面", "air")
	var slope := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1, .04, 1)
	collision.shape = box
	slope.add_child(collision)
	slope.rotation.x = .65
	slope.position = pos + Vector3.UP*.22
	root.add_child(slope)
	await physics_frame
	check(s.spawn_manual("male", pos).reason == "坡度过大", "steep slope")
	slope.free()


func check_recovery(a):
	a.state = a.State.WALK
	a._route.assign([a._graph.neighbours(a._route[0])[0]])
	for i in 5:
		# Hold position fixed while steering continues to run.
		a._elapsed = 1
		a.think()
	check(a.state == a.State.RECOVER, "blocked")
	a.think()
	a.think()
	check(a.state == a.State.WALK and not a._route.is_empty(), "route resumed")


func check_appearance():
	var a := preload("res://scripts/npc/npc_agent.gd").new()
	var rng := RandomNumberGenerator.new()
	var samples := []
	var palettes := {}
	var light := 0
	rng.seed = 184
	for i in 4096:
		a.sample_appearance(rng)
		check(a.palette_id >= 0 and a.palette_id < a.PALETTES.size(), "palette index")
		check(a.outfit_colors == a.PALETTES[a.palette_id] and a.outfit_colors.size() == 3, "matched outfit")
		check(a.skin_tone >= 0 and a.skin_tone <= 1, "light to wheat")
		light += int(a.skin_tone < .5)
		palettes[a.palette_id] = true
		samples.append([a.palette_id, a.skin_tone])
	check(light > 2600 and light < 3200 and palettes.size() == a.PALETTES.size(), "light bias and variety")
	rng.seed = 184
	for sample in samples:
		a.sample_appearance(rng)
		check(sample == [a.palette_id, a.skin_tone], "repeatable appearance")
	a.free()


func check_population(s):
	s.rng.seed = 184
	s._player.global_position = Vector3(-620, 0, 200)
	s.set_auto_spawn(true)
	for i in 20:
		s._cooldown = 0
		s._physics_process(1.0/60)
		check(s.agents.size() <= 4, "auto cap")
	check(s.agents.size() == 4, "filled cap")
	s.set_cap(2)
	check(s.agents.size() == 2, "trim on lowering")
	if not s.agents.is_empty():
		s.agents[0].global_position = s._player.global_position + Vector3.RIGHT * 111
		s._trim()
		check(s.agents.size() == 1, "despawn beyond 110 m")
	s.set_auto_spawn(false)
	check(s.agents.is_empty(), "auto off")


func check_crosshair(game, s):
	var hud = game._hud
	var cam = game._player.get_camera()
	var pos: Vector3 = s.graph.positions[0]
	cam.global_position = pos + Vector3.UP * 4
	cam.look_at(pos, Vector3.FORWARD)
	hud._toggle_panel(hud.PanelId.SETTINGS)
	cam.look_at(pos + Vector3.UP * 8, Vector3.FORWARD)
	var result = hud._spawn_npc("female")
	check(result.ok and s.agents.size() == 1, "saved ray " + result.reason)
	if result.ok:
		var a = s.agents[0]
		check(a.manual and a.sex == "female" and a.global_position.distance_to(pos) < .4, "manual target")
		check(a.outfit_colors == a.PALETTES[a.palette_id], "manual outfit")
		check_recovery(a)
	hud._close_all_panels()
	hud._toggle_panel(hud.PanelId.SETTINGS)
	result = hud._spawn_npc("male")
	check(not result.ok and result.reason == "准星未命中地面" and hud._npc_hint.text == result.reason, "miss hint")
	hud._close_all_panels()
	for i in range(1, 60):
		if s.agents.size() == 12:
			break
		s.spawn_manual("male", s.graph.positions[i])
	s.set_cap(0)
	s.set_city_active(false)
	s.set_city_active(true)
	check(s.agents.size() == 12 and s.spawn_manual("male", pos).reason == "手动路人已达上限", "manual cap and retention")
	check(s.find_children("*", "SpotLight3D", true, false).is_empty(), "no spotlights")
	s.clear_all()
	check(s.agents.is_empty(), "clear all")
	for a in s._pool:
		check(not a.visible and a.collision_layer == 0, "inactive pool")


func run():
	const PATH = preload("res://scripts/game_settings.gd").PATH
	var existed := FileAccess.file_exists(PATH)
	var backup := PackedByteArray()
	if existed:
		var file := FileAccess.open(PATH, FileAccess.READ)
		if not file:
			quit(1)
			return
		backup = file.get_buffer(file.get_length())
		if backup.size() != file.get_length():
			quit(1)
			return
		file.close()
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	var s = game.npc_spawner
	check_graph(s.graph)
	check_sampling(s)
	check_appearance()
	check_settings(game.settings, s)
	await game.switch_map("city")
	await physics_frame
	await physics_frame
	check_heatmap(game)
	await check_placement(s)
	check_population(s)
	check_crosshair(game, s)
	game.free()  # GameSettings writes the clock on exit.
	if existed:
		var file := FileAccess.open(PATH, FileAccess.WRITE)
		check(file != null and file.store_buffer(backup), "restore settings")
		if file:
			file.close()
		check(FileAccess.get_file_as_bytes(PATH) == backup, "settings bytes")
	elif FileAccess.file_exists(PATH):
		check(DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH)) == OK, "remove test config")
	print("v0640_npc_check: fails=", fails)
	quit(int(fails > 0))
