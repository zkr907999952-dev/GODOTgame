extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Settings = preload("res://scripts/game_settings.gd")
const HUD = preload("res://scripts/hud.gd")
const FX = preload("res://scripts/coast_weather_fx.gd")
const FIXTURE := "res://scripts/tests/v0661_city_seams_fixture.json"
const CLOSED := ["H11", "H12", "H40", "H42", "H44", "H45", "H46", "H49", "H50", "H53", "H57", "H58"]
const PAVED := ["G11", "G98", "G122"]
const CELL := 4.
# Opposite rims of the narrow RichAreaB_Ground / Villa_Big_2_Garden join.
const VILLA_HEIGHT_BREAK_RIMS := [
	[-296.9249536, -134.2866, .0343111, 0., -1.],
	[-296.9702038, -134.2833, .0822071, 0., 1.],
]
const VILLA_RIM_REACHES := [.0017, .0035, .006]
var fails := 0
var floor_grid := {}
var skirt_grid := {}
var floor_heights := {}
var floor_vertices := 0
var shared_vertices := 0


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
	for sync in [true, false]:
		a.core_options["npc_walk_phase_sync"] = sync
		a.state = Agent.State.FLEE
		for frame in 24:
			a.advance_animation(1. / 60.)
		check(a._clip == "run" and a.player.current_animation == "run",
			"stationary flee keeps run, phase sync=%s" % sync)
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
			check((b - a).cross(c - a).length() > 1e-10, "nondegenerate repair triangle")
			if not skirt:
				floor_vertices += 3
				for v in [a, b, c]:
					var xz := Vector2(v.x, v.z)
					if floor_heights.has(xz):
						shared_vertices += 1
						check(absf(floor_heights[xz] - v.y) < .0001, "continuous floor at %s" % xz)
					floor_heights[xz] = v.y
			add_to_grid(grid, a, b, c)


func add_to_grid(grid: Dictionary, a: Vector3, b: Vector3, c: Vector3, selected := false) -> void:
	var low := cell(a.min(b).min(c))
	var high := cell(a.max(b).max(c))
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var key := Vector2i(x, z)
			if not grid.has(key):
				if selected:
					continue
				grid[key] = []
			grid[key].append([a, b, c])


func add_original(grid: Dictionary, node: MeshInstance3D) -> void:
	var transform := node.global_transform
	var bounds := transform * node.get_aabb()
	var low := cell(bounds.position)
	var high := cell(bounds.end)
	var relevant := false
	for key: Vector2i in grid:
		if key.x >= low.x and key.x <= high.x and key.y >= low.y and key.y <= high.y:
			relevant = true
			break
	if not relevant or not node.mesh:
		return
	var faces := node.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		add_to_grid(grid, transform * faces[i], transform * faces[i + 1], transform * faces[i + 2], true)


func patch_hits(grid: Dictionary, a: Vector3, b: Vector3) -> bool:
	var low := cell(a.min(b))
	var high := cell(a.max(b))
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			for t: Array in grid.get(Vector2i(x, z), []):
				var normal := ((t[1] - t[0]) as Vector3).cross(t[2] - t[0]).normalized()
				var slope := normal.dot(b - a)
				if absf(slope) < 1e-9:
					continue
				var fraction := normal.dot(t[0] - a) / slope
				if fraction >= 0. and fraction <= 1. and inside_triangle(a.lerp(b, fraction), t, normal):
					return true
	return false


func inside_triangle(p: Vector3, t: Array, normal: Vector3) -> bool:
	for i in 3:
		var edge: Vector3 = t[(i + 1) % 3] - t[i]
		if edge.cross(p - t[i]).dot(normal) < -.00008 * edge.length():
			return false
	return true


func floor_covers(p: Vector3) -> bool:
	for t: Array in floor_grid.get(cell(p), []):
		var normal := ((t[1] - t[0]) as Vector3).cross(t[2] - t[0]).normalized()
		var distance := normal.dot(p - t[0])
		if absf(distance) <= .00013 and inside_triangle(p - normal * distance, t, normal):
			return true
	return false


func rim_check(rims: Array, original: Dictionary) -> Vector2i:
	var tested := 0
	var missed := 0
	for rim: Array in rims:
		var p := point(rim)
		var outward := Vector3(rim[3], 0., -rim[4])
		var source := p + outward * .0017 + Vector3.UP * .004
		# Qualify the existing ground on the outer side of the lip. Some
		# polygon edges close tiny ends of strips or join preexisting walls.
		if not patch_hits(original, source + Vector3.UP * .0015, source - Vector3.UP * .0015):
			continue
		var start := p - outward * .004 + Vector3.UP * .003
		var end := source + outward * .003 - Vector3.UP * .002
		if patch_hits(original, start, end):
			continue
		tested += 1
		for depth in [0., 10.]:
			var offset := Vector3.UP * float(depth) * .001
			if not patch_hits(skirt_grid, start + offset, end + offset):
				missed += 1
	return Vector2i(tested, missed)


func nearby_surface_height(grid: Dictionary, p: Vector3, reach: float) -> float:
	var closest := INF
	for t: Array in grid.get(cell(p), []):
		var normal := ((t[1] - t[0]) as Vector3).cross(t[2] - t[0]).normalized()
		if absf(normal.y) < .1:
			continue
		var delta := normal.dot(t[0] - p) / normal.y
		if absf(delta) <= reach and absf(delta) < absf(closest):
			if inside_triangle(p + Vector3.UP * delta, t, normal):
				closest = delta
	return p.y + closest


func villa_rim_check(rims: Array, ground: Dictionary, original: Dictionary) -> int:
	var needs_repair := Vector2i.ZERO
	var tested := 0
	var missed := 0
	for rim: Array in rims:
		var p := point(rim)
		var outward := Vector3(rim[3], 0., -rim[4])
		var start := p - outward * .001
		var reach: float = VILLA_RIM_REACHES.back()
		var end := p + outward * reach
		var ground_height := INF
		# Imported edge positions can differ from the baked rim by millimeters.
		for distance: float in VILLA_RIM_REACHES:
			var neighbour := p + outward * distance + Vector3.UP * .004
			ground_height = nearby_surface_height(ground, neighbour, .20)
			if not is_inf(ground_height):
				break
		if rim in VILLA_HEIGHT_BREAK_RIMS:
			check(not is_inf(ground_height), "VillaStrip diagnostic rim has neighbouring ground at %s" % p)
		if is_inf(ground_height):
			continue
		tested += 1
		for depth in 2:
			var offset := Vector3.UP * depth * .010
			var edge_height := p.y - offset.y
			var gap := ground_height - edge_height
			var midpoint := edge_height + gap * .5
			# Cross between the measured heights and extend the segment past
			# the skirt overlap even when the first ground probe finds a hit.
			var slope := clampf(gap * .25 / reach, -.5, .5)
			start.y = midpoint - slope * .001
			end.y = midpoint + slope * reach
			if patch_hits(original, start, end):
				continue
			needs_repair[depth] += 1
			if not patch_hits(skirt_grid, start + offset, end + offset) and not patch_hits(floor_grid, start + offset, end + offset):
				missed += 1
				print("VillaStrip uncovered at %s, sink %d mm, neighbouring height %.6f" % [p, depth * 10, ground_height])
	check(missed == 0, "VillaStrip oblique rays missed=%d/%d" % [missed, tested * 2])
	check(needs_repair.x >= 4 and needs_repair.y >= 4,
		"VillaStrip original ground joins tested obliquely (repair needed at 0/10 mm: %s)" % needs_repair)
	print("VillaStrip oblique joins=%d repair-dependent at 0/10 mm=%s" % [tested, needs_repair])
	return tested


func city_check() -> void:
	var fixture = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	check(fixture is Dictionary and fixture.size() == 193, "192 diagnosed seams and villa fixture")
	if not fixture is Dictionary:
		return
	var city := preload("res://scenes/maps/city.tscn").instantiate()
	root.add_child(city)
	await physics_frame
	var space := (city as Node3D).get_world_3d().direct_space_state
	var repairs := city.get_node("SeamRepairs") as MeshInstance3D
	var shape := repairs.get_node("GroundCollision/Shape") as CollisionShape3D
	var body := shape.get_parent() as StaticBody3D
	index_mesh(repairs.mesh)
	check(shared_vertices > 10000, "continuity exercised across floor triangles and material surfaces")
	check(shape.shape.get_faces().size() == floor_vertices, "all floor vertices have collision")
	var paving := city.get_node("PavingRepairs") as MeshInstance3D
	check(paving.mesh == preload("res://assets/maps/city_paving.res"), "original paving resource")
	var original_grid := {}
	var paving_grid := {}
	var villa_ground_grid := {}
	for id: String in fixture:
		var row: Dictionary = fixture[id]
		if id in CLOSED:
			for probe in row.probes:
				original_grid[cell(point(probe[0]))] = []
				original_grid[cell(point(probe[1]))] = []
		elif id in PAVED:
			for probe in row.probes:
				paving_grid[cell(Vector3(probe[0], 0., -probe[1]))] = []
		var rims: Array = row.get("rims", [])
		if id == "VillaStrip":
			rims = rims + VILLA_HEIGHT_BREAK_RIMS
		for rim in rims:
			var p := point(rim)
			var outward := Vector3(rim[3], 0., -rim[4])
			if id == "VillaStrip":
				var inner := p - outward * .001
				var outer := p + outward * float(VILLA_RIM_REACHES.back())
				var low := cell(inner.min(outer))
				var high := cell(inner.max(outer))
				for x in range(low.x, high.x + 1):
					for z in range(low.y, high.y + 1):
						var key := Vector2i(x, z)
						villa_ground_grid[key] = []
						original_grid[key] = []
				continue
			original_grid[cell(p - outward * .004)] = []
			original_grid[cell(p + outward * .0017)] = []
	add_original(paving_grid, paving)
	add_original(original_grid, paving)
	for node in city.get_node("Model").find_children("*", "MeshInstance3D", true, false):
		if not String(node.name).begins_with("Sea"):
			add_original(original_grid, node)
		if String(node.name).begins_with("RichAreaB_Ground") or String(node.name).begins_with("Villa_Big_2_Garden"):
			add_original(villa_ground_grid, node)

	var rim_samples := 0
	for id: String in fixture:
		var row: Dictionary = fixture[id]
		var probes: Array = row.probes
		check(not probes.is_empty(), id + " sampled")
		var misses := 0
		for probe in probes:
			if id in PAVED:
				var p := Vector3(probe[0], 0., -probe[1])
				misses += int(not patch_hits(paving_grid, p + Vector3.UP * 3., p - Vector3.UP * 2.))
			elif id in CLOSED:
				misses += int(not patch_hits(original_grid, point(probe[0]), point(probe[1])))
			elif id.begins_with("H"):
				misses += int(not patch_hits(skirt_grid, point(probe[0]), point(probe[1])))
			else:
				misses += int(not floor_covers(point(probe)))
		check(misses == 0, "%s missed=%d/%d" % [id, misses, probes.size()])
		if id == "VillaStrip":
			rim_samples += villa_rim_check(row.rims + VILLA_HEIGHT_BREAK_RIMS, villa_ground_grid, original_grid)
			continue
		if row.has("rims"):
			var result := rim_check(row.rims, original_grid)
			rim_samples += result.x
			check(result.y == 0, "%s oblique rays missed=%d/%d" % [id, result.y, result.x * 2])
			if id in ["G1", "G13"]:
				check(result.x >= 4, id + " original ground joins tested obliquely")
	check(rim_samples > 150, "oblique joins sampled across the city (%d)" % rim_samples)
	var ocean = city.get_node("OceanWaterSystem")
	check(ocean.city_pools.basins.size() == 17, "existing pools")
	for basin in ocean.city_pools.basins:
		var p: Vector3 = basin.frame.origin
		check(not patch_hits(floor_grid, p + Vector3.UP * 4., p + Vector3.DOWN * 4.), "pool opening " + str(basin.body.name))
	for p in [Vector3(-1000, 0, 0), Vector3(-500, 0, 500), Vector3(370, 0, 60)]:
		check(not patch_hits(floor_grid, p + Vector3.UP * 4., p + Vector3.DOWN * 5.), "open coast " + str(p))
	var sample := point(fixture.G1.probes[fixture.G1.probes.size() / 2])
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
	var fx := FX.new()
	city.add_child(fx)
	fx.setup(city.get_node("Model"), null, repairs)
	var relief_vertices := 0
	var pinned_vertices := 0
	for surface in fx.surfaces:
		if surface[0] == repairs:
			continue
		var arrays: Array = surface[0].mesh.surface_get_arrays(surface[1])
		var mask: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		relief_vertices += mask.count(1.)
		pinned_vertices += mask.count(0.)
	check(relief_vertices > 100 and pinned_vertices > 100, "terrain relief and pinned boundaries")
	city.free()


func run() -> void:
	npc_check()
	settings_check()
	await city_check()
	print("v0661_npc_walk_city_seams_check: fails=", fails)
	quit(int(fails > 0))
