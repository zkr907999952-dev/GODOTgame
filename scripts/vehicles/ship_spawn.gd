extends RefCounted

# GB-201 ocean-connected raster, excluding bridges. Rows encode [zone, run length].
const ORIGIN := Vector2(-1769, -1471)
const STEP := 5.0
# Preserve the original navigation margin. Swash fades as swell gains
# strength, so their separate maxima cannot coincide. The hull profile
# already includes .9 m above draft. Keep .5 m residual keel clearance.
const RESERVE := .354 * 2. * 2.45 + .6 + .5 - .9
const ZONES := ["", "harbor", "near_shore", "shallow_sea", "far_sea"]
static var cells := PackedByteArray()
static var runs: Array[Vector3i] = []


static func load_grid() -> void:
	if not cells.is_empty():
		return
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/vehicles/ships/navigation/sea_zones.json"))
	for row in rows:
		var x := 0
		for pair in row:
			var n := int(pair[1])
			var id := int(pair[0])
			if id:
				runs.append(Vector3i(x, cells.size() / 600, n))
			for i in n:
				cells.append(id)
			x += n


static func zone_at(p: Vector3) -> int:
	var grid := ((Vector2(p.x, p.z) - ORIGIN) / STEP).floor()
	if grid.x < 0 or grid.y < 0 or grid.x >= 600 or grid.y >= 600:
		return 0
	return cells[int(grid.y)*600 + int(grid.x)]


static func find_spawn(ocean: Node3D, profile: Dictionary, aim: Vector3, yaw: float, exact := false, dock := false) -> Variant:
	load_grid()
	if not ocean.deep_bed and profile.minimum_spawn_depth_m + RESERVE > 7.45 + ocean.tide_offset:
		return null
	var zone := ZONES.find(profile.spawn_zone)
	var box := BoxShape3D.new()
	box.size = Vector3(profile.beam_m, profile.height_m - profile.model_submerged_depth_m + profile.draft_m, profile.length_m)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = 1
	var basis := Basis(Vector3.UP, yaw)
	var samples: Array[Vector3] = [Vector3.ZERO]
	var nx := ceili(profile.beam_m / 1.25)
	var nz := ceili(profile.length_m / 1.25)
	for x in nx + 1:
		for z in nz + 1:
			var offset := Vector3((float(x)/nx-.5)*profile.beam_m, 0, (float(z)/nz-.5)*profile.length_m)
			samples.append(basis * offset)
	# Test extremities first so most unsuitable cells fail quickly.
	samples.sort_custom(func(a, b): return a.length_squared() > b.length_squared())
	query.transform = Transform3D(basis, Vector3.ZERO)
	if _fits(ocean, profile, aim, samples, query, -1 if dock else zone):
		aim.y = ocean.get_water_height_at(aim)
		return aim
	if exact:
		return null
	# Visit each row span from its closest cell outwards, pruning by best distance.
	var target := (Vector2(aim.x, aim.z) - ORIGIN) / STEP - Vector2(.5, .5)
	var spans := []
	for run in runs:
		if cells[run.y*600 + run.x] != zone:
			continue
		var x := clampi(roundi(target.x), run.x, run.x + run.z - 1)
		spans.append([target.distance_squared_to(Vector2(x, run.y)), run, x])
	spans.sort_custom(func(a, b): return a[0] < b[0])
	var best := INF
	var result: Variant = null
	for span in spans:
		if span[0] >= best:
			break
		var run: Vector3i = span[1]
		for direction in [-1, 1]:
			var x: int = span[2] + (1 if direction == 1 else 0)
			while x >= run.x and x < run.x + run.z:
				var distance := target.distance_squared_to(Vector2(x, run.y))
				if distance >= best:
					break
				var cell := ORIGIN + Vector2(x + .5, run.y + .5) * STEP
				var p := Vector3(cell.x, 0, cell.y)
				if _fits(ocean, profile, p, samples, query, zone):
					best = distance
					p.y = ocean.get_water_height_at(p)
					result = p
					break
				x += direction
	return result


static func _fits(ocean: Node3D, ph: Dictionary, p: Vector3, samples: Array[Vector3], query: PhysicsShapeQueryParameters3D, zone: int) -> bool:
	# Reject shallow candidates before checking a large ocean hull.
	if ocean.live_sea_level - ocean.get_seabed_height_at(p.x,p.z) < ph.minimum_spawn_depth_m + RESERVE:
		return false
	for offset in samples:
		var cell := zone_at(p + offset)
		if cell == 0 or (zone != -1 and cell != zone):
			return false
	for offset in samples:
		var q := p + offset
		var bed: float = ocean.get_seabed_height_at(q.x, q.z)
		if ocean.city_pools.at(q.x, q.z) or ocean.live_sea_level - bed < ph.minimum_spawn_depth_m + RESERVE or ocean.get_water_height_at(q) - bed < ph.minimum_spawn_depth_m:
			return false
	p.y = ocean.get_water_height_at(p) + query.shape.size.y*.5 - ph.draft_m
	query.transform = Transform3D(query.transform.basis, p)
	return ocean.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
