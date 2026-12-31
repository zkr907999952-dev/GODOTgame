extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Settings = preload("res://scripts/game_settings.gd")
const HUD = preload("res://scripts/hud.gd")
const CSV := "/workspace/notes/wip/gb200/SEAMS.csv"
const BAKE := "/workspace/notes/wip/gb199_200/bake.json"
const CLOSED := ["H11", "H12", "H40", "H42", "H44", "H45", "H46", "H49", "H50", "H53", "H57", "H58"]
const PAVED := ["G11", "G98", "G122"]
const CELL := 4.
var fails := 0
var floor_grid := {}
var skirt_grid := {}


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails <= 24:
			push_error("FAIL " + label)


func npc_check() -> void:
	var a: Agent = preload("res://scenes/npc/pedestrian.tscn").instantiate()
	a.factory = Agent.Factory.new()
	root.add_child(a)
	var rng := RandomNumberGenerator.new()
	rng.seed = 661
	var kind := "tourist"
	var desc := a.factory.build_appearance(661, "female", kind, {})
	a.activate(Agent.Graph.new(), rng, Vector3.ZERO, 0, "female", kind, desc, true)
	a.state = Agent.State.WALK
	a.velocity = Vector3.FORWARD * 1.4
	for tier in [Agent.LOD.NEAR, Agent.LOD.MID, Agent.LOD.FAR]:
		a._switch(tier)
		check(a.lod == tier and a.character == a._models.get(tier), "actual rig for LOD %s" % tier)
		var sk := a.character.get_node("Skeleton3D") as Skeleton3D
		check(sk.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_INHERIT, "interpolated root/rig")
		var meshes := sk.find_children("*", "MeshInstance3D", true, false)
		check(not meshes.is_empty(), "skinned LOD mesh present")
		for m in meshes:
			check(m.skin != null and m.get_node_or_null(m.skeleton) == sk, "in-tree LOD skeleton binding")
		a.advance_animation(.21)
		var foot := sk.find_bone("foot_l")
		var previous := sk.get_bone_global_pose(foot).origin
		var phase := a._phase
		a.advance_animation(.21)
		check(a._clip == "walk" and not is_equal_approx(a._phase, phase)
			and previous.distance_to(sk.get_bone_global_pose(foot).origin) > .005, "LOD walk sampled %s" % tier)
	a._switch(Agent.LOD.NEAR)
	a.recruited = true
	a.velocity = Vector3.FORWARD * 3.3
	a.advance_animation(.07)
	check(a._clip == "run" and is_equal_approx(a._phase, .07 * a._rate), "run rate applied once")
	var length := a.player.get_animation("run").length
	a._phase = length - .01
	var phase := fposmod(a._phase + .08 * a._rate, length)
	a.advance_animation(.08)
	check(is_equal_approx(a._phase, phase) and is_equal_approx(a.player.current_animation_position, phase), "run phase wraps")
	a.velocity = Vector3.ZERO
	a.advance_animation(1. / 60.)
	check(a._clip == "run" and not is_equal_approx(a._phase, phase), "one-frame velocity drop holds stride")
	for i in 14:
		a.advance_animation(1. / 60.)
	check(a._clip == "idle", "genuine stop returns to idle")
	phase = a._phase
	a.advance_animation(.06)
	check(a._phase > phase, "idle progresses")
	a.player.stop()
	phase = a._phase
	a.advance_animation(.06)
	check(a.player.is_playing() and a._phase > phase, "stopped idle player resumes")
	a._begin("hit_knockback")
	a.advance_animation(.05)
	a.player.advance(1.)
	check(not a.player.is_playing(), "non-looping life clip finished")
	a._finish_activity()
	a.velocity = Vector3.FORWARD * 1.4
	a.advance_animation(.06)
	check(a.player.current_animation == "walk" and a._phase > 0., "finished life clip returns to walk")
	a.core_options = {"npc_walk_phase_sync": false, "npc_skin_pose_sync": false}
	a.velocity = Vector3.ZERO
	a.advance_animation(.06)
	check(a._clip == "idle" and a.player.is_playing(), "phase and bone options can be disabled")
	a.free()


func settings_check() -> void:
	var backup := ConfigFile.new()
	var had_settings := backup.load(Settings.PATH) == OK
	if had_settings:
		DirAccess.remove_absolute(Settings.PATH)
	var harness := Node.new()
	root.add_child(harness)
	var defaults := Settings.new()
	defaults.name = "GameSettings"
	harness.add_child(defaults)
	var hud := HUD.new()
	harness.add_child(hud)
	var panel := VBoxContainer.new()
	hud.add_child(panel)
	for definition in defaults.CORE_SETTINGS.values():
		hud._core_groups[definition[0]] = panel
	hud._build_core_controls(defaults)
	var cfg := ConfigFile.new()
	for key in ["npc_walk_phase_sync", "npc_skin_pose_sync", "city_seam_repairs"]:
		check(defaults.core_value(key) and hud._core_controls[key] is BaseButton, key)
		defaults.set_core_value(false, key)
	for key in ["npc_walk_stop_grace", "city_seam_sink_mm"]:
		var slider: HSlider = hud._core_controls[key]
		var expected := .2 if key == "npc_walk_stop_grace" else 0.
		check(is_equal_approx(slider.value, expected) and slider.get_meta("numeric_setting").key == key, key)
		hud.numeric_input._apply_range(.3 if key == "npc_walk_stop_grace" else 4., slider)
	check(cfg.load(Settings.PATH) == OK, "settings saved")
	var loaded := Settings.new()
	loaded._load_core(cfg)
	for key in ["npc_walk_phase_sync", "npc_skin_pose_sync", "npc_walk_stop_grace",
			"city_seam_repairs", "city_seam_sink_mm"]:
		check(loaded.core_value(key) == defaults.core_value(key), "settings reload " + key)
	check(is_equal_approx(loaded.core_value("npc_walk_stop_grace"), .3)
		and loaded.core_value("city_seam_sink_mm") == 4., "numeric input applied")
	harness.free()
	if had_settings:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(Settings.PATH)
	loaded.clock.free()
	loaded.free()


func cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


func point(v: Array) -> Vector3:
	return Vector3(v[0], v[2], -v[1])


func index_mesh(mesh: ArrayMesh) -> void:
	for surface in mesh.get_surface_count():
		var skirt := mesh.surface_get_name(surface).begins_with("skirt:")
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		check(material.albedo_texture != null, "atlas for surface %d" % surface)
		check(not skirt or material.cull_mode == BaseMaterial3D.CULL_DISABLED, "two-sided skirt")
		var grid := skirt_grid if skirt else floor_grid
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in range(0, vertices.size(), 3):
			var a := vertices[i]
			var b := vertices[i + 1]
			var c := vertices[i + 2]
			var low := cell(a.min(b).min(c))
			var high := cell(a.max(b).max(c))
			for x in range(low.x, high.x + 1):
				for z in range(low.y, high.y + 1):
					var key := Vector2i(x, z)
					if not grid.has(key):
						grid[key] = []
					grid[key].append([a, b, c])


func patch_hits(grid: Dictionary, a: Vector3, b: Vector3) -> bool:
	var low := cell(a.min(b))
	var high := cell(a.max(b))
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			for t: Array in grid.get(Vector2i(x, z), []):
				if Geometry3D.segment_intersects_triangle(a, b, t[0], t[1], t[2]) != null:
					return true
	return false


func floor_covers(p: Vector3) -> bool:
	var xz := Vector2(p.x, p.z)
	for t: Array in floor_grid.get(cell(p), []):
		var a := Vector2(t[0].x, t[0].z)
		var b := Vector2(t[1].x, t[1].z) - a
		var c := Vector2(t[2].x, t[2].z) - a
		var delta := xz - a
		var winding := b.cross(c)
		if absf(winding) < 1e-10:
			continue
		var u := delta.cross(c) / winding
		var v := b.cross(delta) / winding
		var height: float = t[0].y * (1. - u - v) + t[1].y * u + t[2].y * v
		# World coordinates are 32-bit vectors in the replay. At 900 m the
		# rounding grid is 0.061 mm, similar to the polygon union grid.
		var tolerance := .00013
		if u * absf(winding) >= -tolerance * c.length() and v * absf(winding) >= -tolerance * b.length() \
				and (1. - u - v) * absf(winding) >= -tolerance * (b - c).length() and absf(height - p.y) < .02:
			return true
	return false


func city_check() -> void:
	var csv := FileAccess.open(CSV, FileAccess.READ)
	var bake = JSON.parse_string(FileAccess.get_file_as_string(BAKE))
	check(csv != null and bake is Dictionary, "GB-200 CSV and generated bake fixture")
	if not csv or not bake is Dictionary:
		return
	var city := preload("res://scenes/maps/city.tscn").instantiate()
	root.add_child(city)
	await physics_frame
	var space := (city as Node3D).get_world_3d().direct_space_state
	var repairs := city.get_node("SeamRepairs") as MeshInstance3D
	var shape := repairs.get_node("GroundCollision/Shape") as CollisionShape3D
	var body := shape.get_parent() as StaticBody3D
	index_mesh(repairs.mesh)
	check(city.get_node("PavingRepairs").mesh == preload("res://assets/maps/city_paving.res"), "original paving resource")
	var inventory := {"skirt": 0, "already_closed": 0, "floor": 0, "existing_paving": 0}
	csv.get_csv_line()
	while csv.get_position() < csv.get_length():
		var columns := csv.get_csv_line()
		if columns.size() < 9:
			continue
		var id := columns[0]
		var row: Dictionary = bake.coverage.get(id, {})
		var expected := "already_closed" if id in CLOSED else "skirt"
		if columns[1] == "gap":
			expected = "existing_paving" if id in PAVED else "floor"
		check(row.get("status", "") == expected, id + " classification")
		inventory[expected] += 1
		var probes: Array = row.get("closed_probes" if expected == "already_closed" else "probes", [])
		if expected == "existing_paving":
			check(probes.is_empty() and row.get("existing_paving_area", 0.0) > 0.0,
				id + " entirely covered by existing paving")
			continue
		check(not probes.is_empty(), id + " sampled")
		var misses := 0
		for probe in probes:
			if expected == "floor":
				var p := point(probe)
				misses += int(not floor_covers(p))
			elif expected == "skirt":
				misses += int(not patch_hits(skirt_grid, point(probe[0]), point(probe[1])))
			else:
				misses += int(patch_hits(skirt_grid, point(probe[0]), point(probe[1])))
		check(misses == 0, "%s %s missed=%d/%d" % [id, expected, misses, probes.size()])
		if expected == "floor":
			check(row.get("overlap_area", INF) < 1e-8, id + " projected overlap with original ground")

	check(inventory == {"skirt": 47, "already_closed": 12, "floor": 130, "existing_paving": 3}, "all 192 CSV entries")
	var villa: Dictionary = bake.coverage.VillaStrip
	check(villa.repair_area > 0. and villa.excluded_area > 0., "villa strip and protected perimeter")
	var villa_misses := 0
	for probe in villa.probes:
		var p := point(probe)
		villa_misses += int(not floor_covers(p))
	check(villa_misses == 0, "villa strip misses=%d" % villa_misses)
	var ocean = city.get_node("OceanWaterSystem")
	check(ocean.city_pools.basins.size() == 17, "existing pools")
	for basin in ocean.city_pools.basins:
		var p: Vector3 = basin.frame.origin
		check(not patch_hits(floor_grid, p + Vector3.UP * 4., p + Vector3.DOWN * 4.), "pool opening " + str(basin.body.name))
	for p in [Vector3(-1000, 0, 0), Vector3(-500, 0, 500), Vector3(370, 0, 60)]:
		check(not patch_hits(floor_grid, p + Vector3.UP * 4., p + Vector3.DOWN * 5.), "open coast " + str(p))
	var sample := point(bake.coverage.G1.probes[bake.coverage.G1.probes.size() / 2])
	var sample_ray := PhysicsRayQueryParameters3D.create(sample + Vector3.UP * .01, sample + Vector3.DOWN * .04)
	check(space.intersect_ray(sample_ray).get("collider") == body, "enabled seam collision")
	city.set_seam_repairs(false, 4.)
	await physics_frame
	await physics_frame
	check(not repairs.visible and shape.disabled and space.intersect_ray(sample_ray).get("collider") != body,
		"visibility and collision disabled together")
	city.set_seam_repairs(true, 4.)
	await physics_frame
	await physics_frame
	check(repairs.visible and not shape.disabled and is_equal_approx(repairs.position.y, -.004)
		and space.intersect_ray(sample_ray).get("collider") == body, "visibility, depth and collision restored")
	city.set_seam_repairs(true, 4., false)
	await physics_frame
	await physics_frame
	check(shape.disabled, "room keeps city seam collision inactive")
	city.free()


func run() -> void:
	npc_check()
	settings_check()
	await city_check()
	print("v0661_npc_walk_city_seams_check: fails=", fails)
	quit(int(fails > 0))
