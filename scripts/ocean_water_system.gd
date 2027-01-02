extends Node3D
var city_pools := preload("res://scripts/city_pool_system.gd").new()

const CAUSTIC := preload("res://assets/textures/coast/caustic.png")
const RIPPLE := preload("res://assets/textures/coast/ripples.png")
const FOAM := preload("res://assets/textures/coast/foam.png")
const SEA := -4.6
const DREDGE_MIN_DEPTH := 2.4
const BOUNDS := Rect2(-1769, -1471, 3000, 3000)
const TIDE_HOURS := 12.42
var game_clock: Node
var live_sea_level: float:
	get:
		return SEA + tide_offset
var tide_offset := 0.0
var swash_high_water := SEA
var sand := ShaderMaterial.new()
var horizon_mat := ShaderMaterial.new()
var horizon: MeshInstance3D
var clock := 0.0:
	set(value):
		# Integrate speed. Multiplying absolute time by a changing speed jumps phase.
		var dt := value - clock
		clock = value
		if sea_state != weather_target and dt > 0.:
			sea_state = lerpf(sea_state, weather_target, 1. - exp(-dt * .65))
			if absf(sea_state - weather_target) < .0001:
				sea_state = weather_target
			_sync_swell()
		elif dt <= 0.:
			# Explicit clock seeks also resample the current overrides.
			_sync_swell()
		wave_time += dt * wave_speed
		water.set_shader_parameter("wave_time", wave_time)
		_sync_tide()


func _sync_tide() -> void:
	tide_offset = 0.
	if core_options.get("graphics_ocean_tide", true):
		if core_options.get("graphics_ocean_tide_manual", false):
			tide_offset = core_options.get("graphics_ocean_tide_level", 0.)
		elif game_clock:
			var hours: float = (game_clock.day - 1) * 24. + game_clock.seconds / 3600.
			var cycles: float = hours * core_options.get("graphics_ocean_tide_speed", 1.) / TIDE_HOURS
			tide_offset = core_options.get("graphics_ocean_tide_range", .55) * .5 * (1. - cos(TAU * cycles))
	var high := SEA + tide_offset
	for i in 17:
		high = maxf(high, SEA + tide_offset + _swash(0., clock-i*.5) - i*.012)
	swash_high_water = high
	for mat in [water, sand, horizon_mat, basalt]:
		if not mat:
			continue
		mat.set_shader_parameter("clock", clock)
		mat.set_shader_parameter("tide_offset", tide_offset)
		mat.set_shader_parameter("sea_level", SEA)
	sand.set_shader_parameter("swash_high_water", high)
	if basalt:
		basalt.set_shader_parameter("swash_high_water", high)


func _swash(depth: float, t: float) -> float:
	return runup_height * sin(.93*t + .85*depth) * (1.-smoothstep(runup_height,shore_depth,absf(depth)))
var water := ShaderMaterial.new()
var waterline := MeshInstance3D.new()
var split_mat := ShaderMaterial.new()
var overlay := ColorRect.new()
var beams := MultiMeshInstance3D.new()
var beam_mat := ShaderMaterial.new()
var shafts := MeshInstance3D.new()
var camera: Camera3D
var original: Environment
var submerged := false
var fade := 0.0
var water_light := Vector3.ONE
var daylight := 1.
var surface_caustics := 0.
var underwater_caustics := 0.
var light_pass := ShaderMaterial.new()
var tracks := {}
var pool: Array[Node3D] = []
var active_splash_count := 0
var cursor := 0


var fish := preload("res://scripts/reef_fish_system.gd").new()
var octopus := preload("res://scripts/octopus_system.gd").new()
var reef := preload("res://scripts/reef_scatter.gd").new()


func _ready():
	_build_basin()
	city_pools.build(self,get_node("../Model"))
	add_child(reef)
	add_child(fish)
	add_child(octopus)
	if deep_bed:
		fish.material.set_shader_parameter("caustic_tex",CAUSTIC)
		reef.configure(self, core_options)
		fish.dirty = true
	_build_effects()
	_build_splashes()
	process_physics_priority = 10
	visibility_changed.connect(_visibility)
	_visibility()


func is_in_water_bounds(x: float, z: float) -> bool:
	return get_seabed_height_at(x, z) < get_water_level_at(x, z)


# Gerstner wave vector (rad/m), angular speed (rad/s), amplitude (m).
const WAVES := [Vector4(.19,.09,1.3,.19), Vector4(-.12,.31,1.86,.085),
	Vector4(.43,-.21,2.14,.045), Vector4(.32,.52,2.46,.02)]
const ULTRA_WAVE := Vector4(-.65,.27,2.63,.014)
const SWELL := .34
const CHOP := .8
var waves := WAVES.duplicate()
var wave_time := 0.
var wave_speed := 1.
var amplitude := 1.
var chop_ratio := CHOP
var sea_state := 0.
var weather_target := 0.
var wind_power := 0.
var rain_power := 0.
var foam_amount := 1.
var detail := 3
var surface: MeshInstance3D
var basalt: ShaderMaterial
var shore_depth := 12. * GRADE
var runup_height := 1.5 * GRADE
signal stroke_entry(actor, side, point)


# Slow horizontal transport from the prevailing swell and its orbital motion.
func surface_current(point: Vector3) -> Vector3:
	if city_pools.at(point.x,point.z):
		return Vector3.ZERO
	var velocity := Vector2.ZERO
	for i in 2:
		var w: Vector4 = waves[i]
		var k := Vector2(w.x,w.y)
		var phase := k.dot(Vector2(point.x,point.z)) + w.z*wave_time
		velocity -= k.normalized()*w.w*(.24+.13*sin(phase))
	velocity *= minf(2.,amplitude*wave_speed)
	return Vector3(velocity.x,0.,velocity.y)


func get_water_height_at(point: Vector3) -> float:
	return get_water_level_at(point.x, point.z)


func get_water_level_at(x: float, z: float) -> float:
	var basin := city_pools.at(x,z)
	if basin:
		return basin.frame.origin.y
	return _sea_level(x,z)


func _sea_level(x: float,z: float) -> float:
	return _mesh_height(Vector2(x,z))


const STEP := 2.5
const ORIGIN := Vector2(-1000, -560)
const CITY := Vector2i(608, 428)
const BORDER := 76
const WIDTH := CITY.x + BORDER * 2 + 1
const ROWS := CITY.y + BORDER * 2 + 1
const GRADE := .36
var heights := PackedFloat32Array()
var banks := {}


# City cells remain 2.5 m. The outer 100/200 m bands use 5/10 m,
# then divide the remaining distance into equal cells no wider than 20 m.
func _outer_distance(i: int, extent: float) -> float:
	if i <= 20:
		return i * 5.
	if i <= 40:
		return 100. + (i - 20) * 10.
	return 300. + (i - 40) * (extent - 300.) / (BORDER - 40)


func _outer_index(d: float, extent: float) -> float:
	if d <= 100.:
		return d / 5.
	if d <= 300.:
		return 20. + (d - 100.) / 10.
	return 40. + (d - 300.) * (BORDER - 40) / (extent - 300.)


func _axis(i: int, count: int, start: float, low: float, high: float) -> float:
	var last := start + count * STEP
	if i < 0:
		return start - _outer_distance(-i, start - low)
	if i > count:
		return last + _outer_distance(i - count, high - last)
	return start + i * STEP


func _index(x: float, count: int, start: float, low: float, high: float) -> float:
	var last := start + count * STEP
	if x < start:
		return BORDER - _outer_index(start - maxf(low, x), start - low)
	if x > last:
		return BORDER + count + _outer_index(minf(high, x) - last, high - last)
	return BORDER + (x - start) / STEP


# The collision bed is fixed. Only the visible grid changes with quality.
# Cache its undisplaced vertices so physics samples the very same triangles.
var surface_points := PackedVector3Array()
var cells := CITY
var margin := BORDER
var spacing := STEP


func _grid_axis(x: float, count: int, low: float, high: float) -> float:
	if x < 0.:
		return x * margin / -low
	if x > count * spacing:
		return count + (x - count * spacing) * margin / (high - count * spacing)
	return x / spacing


func _surface_vertex(cell: Vector2i) -> Vector3:
	var index := (cell.y + margin) * (cells.x + 2 * margin + 1) + cell.x + margin
	var point: Vector2
	var bed_y: float
	if surface_points.is_empty():
		# Standalone queries before a render mesh is attached.
		point = Vector2(_axis(cell.x, CITY.x, ORIGIN.x, BOUNDS.position.x, BOUNDS.end.x),
			_axis(cell.y, CITY.y, ORIGIN.y, BOUNDS.position.y, BOUNDS.end.y))
		bed_y = _bed_height(point.x, point.y)
	else:
		var v := surface_points[index]
		point = Vector2(v.x, v.z)
		bed_y = v.y
	var offset := Vector2.ZERO
	var depth := SEA + tide_offset - bed_y
	var edge := 1.-smoothstep(1050.,1340.,point.distance_to(BOUNDS.get_center()))
	var y := live_sea_level + edge * _swash(depth,clock)
	var scale := smoothstep(0., shore_depth, depth) * edge
	scale *= amplitude
	for wave: Vector4 in waves:
		var k := Vector2(wave.x,wave.y)
		var phase := k.dot(point) + wave.z * wave_time
		y += scale * wave.w * sin(phase)
		offset += k.normalized() * (scale * chop_ratio * wave.w * cos(phase))
	return Vector3(point.x+offset.x,y,point.y+offset.y)


func outer_mesh_height(eye: Vector3) -> float:
	return get_water_height_at(eye)


const SURFACE_NEIGHBORS := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN,
	Vector2i(1,1),Vector2i(-1,1),Vector2i(1,-1),Vector2i(-1,-1)]


func _mesh_height(point: Vector2) -> float:
	if point.distance_to(BOUNDS.get_center()) >= 1440.:
		return SEA + tide_offset
	var p := point - ORIGIN
	var grid := Vector2(_grid_axis(p.x,cells.x,BOUNDS.position.x-ORIGIN.x,BOUNDS.end.x-ORIGIN.x),
		_grid_axis(p.y,cells.y,BOUNDS.position.y-ORIGIN.y,BOUNDS.end.y-ORIGIN.y))
	var cell := Vector2i(grid.floor()).clamp(Vector2i.ONE * -margin, cells+Vector2i.ONE*(margin-1))
	# Horizontal chop can move the containing triangle across a cell edge.
	for shift in SURFACE_NEIGHBORS:
		var k: Vector2i = cell + shift
		if k.x < -margin or k.y < -margin or k.x >= cells.x+margin or k.y >= cells.y+margin:
			continue
		var b := _surface_vertex(k+Vector2i.RIGHT)
		var c := _surface_vertex(k+Vector2i.DOWN)
		var q := Vector3(point.x,0,point.y)
		var a := _surface_vertex(k+Vector2i.ONE if (c-b).cross(q-b).y > 0. else k)
		var weights := Geometry3D.get_triangle_barycentric_coords(q, Vector3(a.x,0,a.z),
			Vector3(b.x,0,b.z),Vector3(c.x,0,c.z))
		if weights[weights.min_axis_index()] >= -.00001:
			return weights.dot(Vector3(a.y,b.y,c.y))
	return SEA + tide_offset


func _seed_edge(a: Vector3, b: Vector3):
	var count := maxi(1, ceili(a.distance_to(b)))
	for i in count + 1:
		var p := a.lerp(b, float(i) / count)
		var cell := (Vector2(p.x, p.z) - ORIGIN) / STEP
		var x := floori(cell.x)
		var z := floori(cell.y)
		for dz in 2:
			for dx in 2:
				var k := (z + dz + BORDER) * WIDTH + x + dx + BORDER
				var distance := cell.distance_to(Vector2(x + dx, z + dz)) * STEP
				# Overlap the submerged lip, but never raise a crest above the bank.
				var h := p.y - GRADE * maxf(0., distance - 1.6)
				heights[k] = maxf(heights[k], h)


func _seed_triangle(a: Vector3, b: Vector3, c: Vector3):
	var slices := maxi(1, ceili(maxf(a.distance_to(b), a.distance_to(c))))
	for j in slices + 1:
		var f := float(j) / slices
		_seed_edge(a.lerp(b, f), a.lerp(c, f))


func _build_banks():
	# The atlas also covers concrete. Only sloping ground faces crossing
	# mean sea level qualify. Vertical quay walls and pier meshes stay intact.
	for node in get_node("../Model").find_children("*MAT_Miami_Ground_0", "MeshInstance3D", true, false):
		if not ("Ground" in str(node.name).get_slice("_MAT", 0) or "Little_Havana" in str(node.name)):
			continue
		var transform_to_sea: Transform3D = global_transform.affine_inverse() * node.global_transform
		var faces: PackedVector3Array = node.mesh.get_faces()
		var rim := {}
		var upper := PackedVector3Array()
		for i in range(0, faces.size(), 3):
			var a: Vector3 = transform_to_sea * faces[i]
			var b: Vector3 = transform_to_sea * faces[i + 1]
			var c: Vector3 = transform_to_sea * faces[i + 2]
			var low := minf(a.y, minf(b.y, c.y))
			if low > -.4 or maxf(a.y, maxf(b.y, c.y)) < SEA:
				continue
			var up := absf((b - a).cross(c - a).normalized().y)
			if up < .01:
				# Give vertical waterfronts a submerged toe, never a ramp.
				if low <= SEA:
					for edge in [[a,b],[b,c],[c,a]]:
						_seed_edge(Vector3(edge[0].x, SEA-6.65, edge[0].z),
							Vector3(edge[1].x, SEA-6.65, edge[1].z))
				continue
			if low > SEA:
				if up < .82:
					upper.append(a)
					upper.append(b)
					upper.append(c)
				continue
			banks[node.name] = banks.get(node.name, 0) + 1
			rim[a] = true
			rim[b] = true
			rim[c] = true
			_seed_triangle(a, b, c)
		# Some banks have a second steep face between the lip and grass.
		for i in range(0, upper.size(), 3):
			if rim.has(upper[i]) or rim.has(upper[i + 1]) or rim.has(upper[i + 2]):
				_seed_triangle(upper[i], upper[i + 1], upper[i + 2])
	# Keep the sea below the pool floor and above high tide under the deck.
	var hotel := get_node("../Model").find_child(city_pools.HOTEL_D, true, false) as MeshInstance3D
	if hotel and hotel.mesh:
		var bounds := (global_transform.affine_inverse() * hotel.global_transform * hotel.mesh.get_aabb()).grow(6.)
		var a := Vector3(bounds.position.x,-2.7,bounds.position.z)
		var c := Vector3(bounds.end.x,-2.7,bounds.end.z)
		_seed_triangle(a,Vector3(c.x,a.y,a.z),c)
		_seed_triangle(a,Vector3(a.x,a.y,c.z),c)
	# Propagate bank heights without the old deep floor as a cutoff.
	# Below sea level the height deficit / grade estimates distance from shore.
	for step in [1, -1]:
		var row: int = WIDTH * step
		for j in range(1, ROWS):
			var z := j if step == 1 else ROWS - 1 - j
			var dz := absf(zs[z] - zs[z-step]) * GRADE
			for i in WIDTH:
				var x := i if step == 1 else WIDTH - 1 - i
				var k := z * WIDTH + x
				var h := maxf(heights[k], heights[k-row] - dz)
				if i > 0:
					var dx := absf(xs[x] - xs[x-step]) * GRADE
					h = maxf(h, heights[k-step] - dx)
					h = maxf(h, heights[k-row-step] - sqrt(dx*dx + dz*dz))
				if i < WIDTH-1:
					var dx := absf(xs[x] - xs[x+step]) * GRADE
					h = maxf(h, heights[k-row+step] - sqrt(dx*dx + dz*dz))
				heights[k] = h


var xs := PackedFloat32Array()
var zs := PackedFloat32Array()
var deep_bed := true
var max_depth := 160.


func _profile(d: float, x: float, z: float) -> float:
	if d <= 12.:
		return minf(3., d * GRADE)
	if d < 96.:
		var t := (d - 12.) / 84.
		var ripple := .4*sin(TAU*x/14.) + .8*cos(TAU*z/37.)
		return 3. + 12.*t*t*(2.-t) + ripple*sin(PI*t)*sin(PI*t)
	if d < 144.:
		var t := (d - 96.) / 48.
		return 15. + t * (7. + t * (51.4 - 33.4*t))
	var t := clampf((d - 144.) / 600., 0., 1.)
	return 40. + (max_depth - 40.) * t + 4.*sin(PI*t)*sin(.018*x+.012*z)


# Swept berth and approach corridors only. Preserve the swash and the
# walkable bank envelope even when the requested clearance cannot fit.
func _dredge() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/vehicles/ships/navigation/placements.json"))
	var profiles := {}
	for entry in preload("res://scripts/vehicles/ship_catalog.gd").load_entries():
		profiles[entry.id] = entry.physics_profile
	reef.reserve_routes(data.moorings, profiles)
	for point in data.spawns + data.moorings:
		var ph: Dictionary = profiles[point.ship]
		var center := Vector2(point.position[0], point.position[2])
		var half := Vector2(ph.beam_m*.5 + 5., ph.length_m*.5 + 65.)
		reef.reserve(center, half + Vector2.ONE * 12., point.yaw_rad)
		var reach := half.length() + 10.
		var depth: float = ph.draft_m + 3.2
		for z in range(zs.bsearch(center.y-reach), zs.bsearch(center.y+reach)):
			for x in range(xs.bsearch(center.x-reach), xs.bsearch(center.x+reach)):
				var k := z*WIDTH+x
				var old := SEA - heights[k]
				if old >= depth or old <= DREDGE_MIN_DEPTH:
					continue
				var local := Vector2(xs[x],zs[z]) - center
				var gap := (local.rotated(point.yaw_rad).abs() - half).max(Vector2.ZERO).length()
				var weight := 1.-smoothstep(0.,10.,gap)
				heights[k] = SEA - lerpf(old, minf(depth, bank_limit[k]), weight)


var bank_limit := PackedFloat32Array()


func get_seabed_height_at(x: float, z: float) -> float:
	var basin := city_pools.at(x,z)
	if basin:
		return basin.frame.origin.y-basin.depth
	return _bed_height(x, z)


func _bed_height(x: float, z: float) -> float:
	var grid := Vector2(_index(x, CITY.x, ORIGIN.x, BOUNDS.position.x, BOUNDS.end.x),
		_index(z, CITY.y, ORIGIN.y, BOUNDS.position.y, BOUNDS.end.y))
	var cell := Vector2i(grid).clamp(Vector2i.ZERO, Vector2i(WIDTH-2, ROWS-2))
	var k := cell.y * WIDTH + cell.x
	var f := grid - Vector2(cell)
	# PlaneMesh splits each cell from top right to bottom left.
	var right := heights[k + 1]
	var down := heights[k + WIDTH]
	if f.x + f.y <= 1.:
		return heights[k] * (1. - f.x - f.y) + right * f.x + down * f.y
	return heights[k + WIDTH + 1] * (f.x + f.y - 1.) + right * (1. - f.y) + down * (1. - f.x)


func _deep(x: float, z: float) -> float:
	return SEA - 6.65 + .48 * sin(x * .055 + z * .028) + .32 * cos(z * .082 - x * .021)


func get_submersion_depth(world_pos: Vector3) -> float:
	var basin := city_pools.at(world_pos.x,world_pos.z)
	if basin and world_pos.y < basin.frame.origin.y-basin.depth-.05:
		return 0.
	if not is_in_water_bounds(world_pos.x, world_pos.z):
		return 0.
	return maxf(0., get_water_level_at(world_pos.x, world_pos.z) - world_pos.y)


func is_point_underwater(world_pos: Vector3) -> bool:
	return get_submersion_depth(world_pos) > 0.


func is_camera_underwater() -> bool:
	return submerged


func raycast_water_surface(from: Vector3, to: Vector3) -> Dictionary:
	var dir := from.direction_to(to)
	var best := _raycast_sea(from,to)
	if absf(dir.y) > .000001:
		for basin in city_pools.basins:
			var distance := (basin.frame.origin.y-from.y)/dir.y
			if distance < 0. or distance > best.get("distance",from.distance_to(to)):
				continue
			var p := from+dir*distance
			if basin.contains(p.x,p.z):
				best = {"hit":true,"position":p,"normal":Vector3.UP,"distance":distance}
	return best


func _raycast_sea(from: Vector3, to: Vector3) -> Dictionary:
	var dir := from.direction_to(to)
	var start := 0.
	var end := from.distance_to(to)
	# Include swash even with waves disabled, and storm peaks at maximum gain.
	var reach := runup_height + amplitude * (SWELL + ULTRA_WAVE.w)
	if absf(dir.y) > .000001:
		var mid := (SEA + tide_offset - from.y) / dir.y
		var radius := reach / absf(dir.y)
		start = maxf(start, mid - radius)
		end = minf(end, mid + radius)
	elif absf(from.y - SEA - tide_offset) > reach:
		return {"hit": false}
	while start < end:
		var next := minf(start + .5, end)
		var p := from + dir * start
		var q := from + dir * next
		var high := p.y >= _sea_level(p.x, p.z)
		if high != (q.y >= _sea_level(q.x, q.z)):
			for j in 15:
				var m := (p + q) * .5
				if high == (m.y >= _sea_level(m.x, m.z)):
					p = m
				else:
					q = m
			if BOUNDS.has_point(Vector2(p.x,p.z)) and not city_pools.at(p.x,p.z) and is_in_water_bounds(p.x, p.z):
				var dx := _sea_level(p.x - .05, p.z) - _sea_level(p.x + .05, p.z)
				var dz := _sea_level(p.x, p.z - .05) - _sea_level(p.x, p.z + .05)
				return {
					"hit": true,
					"position": p,
					"normal": Vector3(dx, .1, dz).normalized(),
					"distance": from.distance_to(p)
				}
		start = next
	return {"hit": false}


func _mesh(label: String, geometry: Mesh, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = geometry
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _chunk_collision(parent: Node3D, points: PackedVector3Array, indices: PackedInt32Array) -> void:
	# Use the render indices verbatim, including partial blocks along the rim.
	const CHUNK := 32
	const GROUP := CHUNK * 4
	for gz in range(0, ROWS-1, GROUP):
		for gx in range(0, WIDTH-1, GROUP):
			var body := StaticBody3D.new()
			parent.add_child(body)
			for z in range(gz, mini(gz+GROUP, ROWS-1), CHUNK):
				for x in range(gx, mini(gx+GROUP, WIDTH-1), CHUNK):
					var faces := PackedVector3Array()
					var width := mini(CHUNK, WIDTH-1-x)*6
					for row in range(z, mini(z+CHUNK, ROWS-1)):
						var first := (row*(WIDTH-1)+x)*6
						for i in range(first,first+width):
							faces.append(points[indices[i]])
					var shape := ConcavePolygonShape3D.new()
					shape.set_faces(faces)
					var collider := CollisionShape3D.new()
					collider.shape = shape
					body.add_child(collider)


# Continue the clamped height field beyond the collision rim. Only the
# outside strip is visual, so the original mesh and all colliders stay intact.
func _bed_apron(points: PackedVector3Array):
	var ring := PackedInt32Array()
	for x in WIDTH-1:
		ring.append(x)
	for z in ROWS-1:
		ring.append(z*WIDTH+WIDTH-1)
	for x in range(WIDTH-1,0,-1):
		ring.append((ROWS-1)*WIDTH+x)
	for z in range(ROWS-1,0,-1):
		ring.append(z*WIDTH)
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for index in ring:
		var p := points[index]
		var q := p
		if p.x == BOUNDS.position.x or p.x == BOUNDS.end.x:
			q.x += signf(p.x)*1200.
		if p.z == BOUNDS.position.y or p.z == BOUNDS.end.y:
			q.z += signf(p.z)*1200.
		var a := vertices.size()
		var b := (a+2)%(ring.size()*2)
		vertices.append(p)
		vertices.append(q)
		indices.append_array(PackedInt32Array([a,a+1,b,b,a+1,b+1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_mesh("SeabedApron",mesh,sand)


func _build_basin():
	# Build collision and bathymetry once.
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	plane.subdivide_width = WIDTH - 2
	plane.subdivide_depth = ROWS - 2
	var arrays := plane.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for x in WIDTH:
		xs.append(_axis(x - BORDER, CITY.x, ORIGIN.x, BOUNDS.position.x, BOUNDS.end.x))
	for z in ROWS:
		zs.append(_axis(z - BORDER, CITY.y, ORIGIN.y, BOUNDS.position.y, BOUNDS.end.y))
	heights.resize(points.size())
	heights.fill(-1000.)
	_build_banks()
	deep_bed = core_options.get("graphics_ocean_deep_bed", true)
	max_depth = core_options.get("graphics_ocean_max_depth", 160.)
	bank_limit = heights.duplicate()
	for i in points.size():
		var x := xs[i % WIDTH]
		var z := zs[floori(float(i) / WIDTH)]
		bank_limit[i] = SEA - heights[i]
		if deep_bed:
			heights[i] = SEA - _profile(bank_limit[i]/GRADE, x, z)
		else:
			heights[i] = maxf(heights[i], _deep(x,z))
	if deep_bed:
		_dredge()
	bank_limit.clear()
	for i in points.size():
		var x := i % WIDTH
		var z := floori(float(i) / WIDTH)
		points[i] = Vector3(xs[x], heights[i], zs[z])
		uv[i] = Vector2(-heights[i], 0)
		if z > 0 and z < ROWS-1 and x > 0 and x < WIDTH-1:
			normals[i] = Vector3((heights[i-1] - heights[i+1])/(xs[x+1]-xs[x-1]), 1.,
				(heights[i-WIDTH] - heights[i+WIDTH])/(zs[z+1]-zs[z-1])).normalized()
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var bed := ArrayMesh.new()
	bed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	sand.shader = preload("res://shaders/underwater_seabed.gdshader")
	sand.set_shader_parameter("caustic_tex", CAUSTIC)
	sand.set_shader_parameter("coast_sand", preload("res://assets/ocean/reef/sand.png"))
	sand.set_shader_parameter("reef_rock", preload("res://assets/ocean/reef/reef.png"))
	for channel in ["normal", "roughness"]:
		sand.set_shader_parameter("sand_" + channel, load("res://assets/maps/pbr/sand_%s.png" % channel))
	_chunk_collision(_mesh("Seabed", bed, sand), points, arrays[Mesh.ARRAY_INDEX])
	_bed_apron(points)
	water.shader = preload("res://shaders/ocean_water.gdshader")
	water.set_shader_parameter("foam_tex", FOAM)
	surface = _mesh("Surface", null, water)
	surface.custom_aabb = AABB(Vector3(BOUNDS.position.x-3., SEA-3., BOUNDS.position.y-3.), Vector3(3006.,9.,3006.))
	var disc := CylinderMesh.new()
	disc.top_radius = 23000.
	disc.bottom_radius = 23000.
	disc.radial_segments = 128
	disc.cap_bottom = false
	disc.height = .01
	horizon_mat.shader = preload("res://shaders/ocean_horizon.gdshader")
	for mat in [water, horizon_mat]:
		mat.set_shader_parameter("ripple_tex", RIPPLE)
	horizon = _mesh("OceanHorizon",disc,horizon_mat)
	horizon.extra_cull_margin = 6.
	clock = 0.
	basalt = sand.duplicate() as ShaderMaterial
	basalt.set_shader_parameter("outcrop", true)
	_sync_surface_settings()


func _surface_axis(count: int, start: float, low: float, high: float) -> PackedFloat32Array:
	var axis := PackedFloat32Array()
	for i in range(-margin, count + margin + 1):
		if i < 0:
			axis.append(lerpf(start, low, -float(i) / margin))
		elif i > count:
			axis.append(lerpf(start + count * spacing, high, float(i - count) / margin))
		else:
			axis.append(start + i * spacing)
	return axis


func _build_surface_grid() -> void:
	# The city spans 1520 x 1070 m. All tiers land exactly on its boundary.
	var density := float(detail + 1) * .25
	cells = Vector2i(Vector2(CITY) * density)
	spacing = STEP / density
	margin = [40, 64, 96, 128][detail - 1]
	var xs := _surface_axis(cells.x, ORIGIN.x, BOUNDS.position.x, BOUNDS.end.x)
	var zs := _surface_axis(cells.y, ORIGIN.y, BOUNDS.position.y, BOUNDS.end.y)
	var plane := PlaneMesh.new()
	plane.subdivide_width = xs.size() - 2
	plane.subdivide_depth = zs.size() - 2
	var arrays := plane.get_mesh_arrays()
	surface_points = arrays[Mesh.ARRAY_VERTEX]
	var i := 0
	for z in zs:
		for x in xs:
			surface_points[i] = Vector3(x, _bed_height(x, z), z)
			i += 1
	# Retain only the attributes consumed by the surface shader.
	var mesh := ArrayMesh.new()
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = surface_points
	data[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	surface.mesh = mesh


var particles := MultiMeshInstance3D.new()
var particle_mat := ShaderMaterial.new()


func _build_particles() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	mm.mesh.size = Vector2.ONE
	mm.instance_count = 240
	mm.visible_instance_count = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 215
	for i in mm.instance_count:
		var seed_pos := Vector3(rng.randf(),rng.randf(),rng.randf()) * 16.
		mm.set_instance_transform(i,Transform3D(Basis.IDENTITY,seed_pos))
		mm.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),0.,1.))
	particle_mat.shader = preload("res://shaders/reef_particles.gdshader")
	particles.multimesh = mm
	particles.material_override = particle_mat
	particles.custom_aabb = AABB(-Vector3.ONE*9.,Vector3.ONE*18.)
	particles.layers = 1
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.hide()
	add_child(particles)


func _sync_particles(active: bool, eye := Vector3.ZERO) -> void:
	var mm := particles.multimesh
	if not mm:
		return
	var enabled := active and bool(core_options.get("graphics_marine_particles",true))
	var snow := int(core_options.get("graphics_marine_snow_count",112)) if enabled else 0
	var bubbles := int(core_options.get("graphics_marine_bubble_count",24)) if enabled else 0
	if mm.visible_instance_count != snow + bubbles:
		mm.visible_instance_count = snow + bubbles
	particles.visible = snow + bubbles > 0
	if particles.visible:
		particles.global_position = eye
		particle_mat.set_shader_parameter("snow_count",snow)
		particle_mat.set_shader_parameter("clock",clock)
		particle_mat.set_shader_parameter("surface_y",SEA+tide_offset)
		particle_mat.set_shader_parameter("water_light",water_light)


func _build_effects():
	_build_particles()
	var layer := CanvasLayer.new()
	layer.layer = 0
	add_child(layer)
	overlay.name = "Refraction"
	layer.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.material = ShaderMaterial.new()
	overlay.material.shader = preload("res://shaders/underwater_screen.gdshader")
	overlay.hide()
	# Only projected caustics need the full-screen depth pass.
	shafts.name = "LightShafts"
	var card := QuadMesh.new()
	card.size = Vector2(2, 2)
	waterline.name = "Waterline"
	waterline.mesh = card
	split_mat.shader = preload("res://shaders/waterline_split.gdshader")
	split_mat.render_priority = 100
	waterline.material_override = split_mat
	waterline.ignore_occlusion_culling = true
	waterline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	waterline.hide()
	add_child(waterline)
	shafts.mesh = card
	light_pass.shader = preload("res://shaders/underwater_shafts.gdshader")
	light_pass.set_shader_parameter("caustic_tex", CAUSTIC)
	light_pass.render_priority = 1
	shafts.material_override = light_pass
	shafts.ignore_occlusion_culling = true
	shafts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shafts)
	shafts.hide()
	beams.hide()

	beams.name = "GodRays"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = QuadMesh.new()
	mm.instance_count = 81
	# Vertex shader places the ribbons relative to the eye, including at 80 m depth.
	mm.custom_aabb = AABB(Vector3(-64,-64,-64), Vector3(128,160,128))
	beams.multimesh = mm
	beam_mat.shader = preload("res://shaders/underwater_beams.gdshader")
	beam_mat.set_shader_parameter("wave_k", Vector4(WAVES[0].x,WAVES[0].y,WAVES[1].x,WAVES[1].y))
	beam_mat.render_priority = 1
	beams.material_override = beam_mat
	beams.ignore_occlusion_culling = true
	beams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beams)


func _restore():
	_sync_particles(false)
	if is_instance_valid(camera):
		camera.environment = original
	camera = null
	original = null
	submerged = false
	fade = 0.
	_set_bed_caustics(surface_caustics)
	water.set_shader_parameter("underwater_density", 0.)
	horizon_mat.set_shader_parameter("underwater_density", 0.)
	horizon_mat.set_shader_parameter("submerged", false)
	water.set_shader_parameter("submerged", false)
	overlay.hide()
	waterline.hide()
	shafts.hide()
	beams.hide()


func _exit_tree():
	_restore()


func _visibility():
	set_process(is_visible_in_tree())
	set_physics_process(is_visible_in_tree())
	if not is_visible_in_tree():
		_restore()
		tracks.clear()
		_step_contacts.clear()
		for fx in pool:
			fx.hide()
		active_splash_count = 0


func _process(delta):
	_update_view(delta)
	if deep_bed:
		var optics := Vector4(clock,SEA+tide_offset,bed_strength,detail)
		fish.material.set_shader_parameter("reef_optics",optics)
		for mat in reef.materials:
			if mat != basalt:
				mat.set_shader_parameter("reef_optics",optics)


# Sample the displaced triangles with the same swell, chop, tide and swash
# as Surface. Interpolate across the tiny near plane instead of evaluating
# five analytic waves per fragment (which also misses mesh discretization).
func _split_fade(cam: Camera3D) -> float:
	var size := cam.get_viewport().get_visible_rect().size
	var levels := Vector4.ZERO
	var clearance := INF
	for i in 4:
		var point := cam.project_position(size * Vector2(i % 2, i / 2), cam.near)
		levels[i] = get_water_height_at(point)
		clearance = minf(clearance, levels[i] - point.y)
	waterline.global_position = cam.global_position - cam.global_basis.z
	split_mat.set_shader_parameter("corner_levels", levels)
	split_mat.set_shader_parameter("clock", clock)
	return smoothstep(0., .16, clearance)


func _update_view(delta):
	clock += delta
	_update_splashes(delta)
	var cam := get_viewport().get_camera_3d()
	if (camera != cam or not is_instance_valid(camera)) and camera != null:
		_restore()
	if not cam:
		waterline.hide()
		fish.hide()
		octopus.hide()
		return
	if deep_bed:
		fish.tick(self, cam, delta)
	octopus.tick(self, cam, delta)
	var p := cam.global_position
	horizon.global_position = Vector3(p.x,0,p.z)
	if cam.far >= 1000. and cam.far < 25000. and cam.projection == Camera3D.PROJECTION_PERSPECTIVE:
		cam.far = 25000.
	var basin := city_pools.at(p.x,p.z)
	var level := get_water_height_at(p)
	var bed := get_seabed_height_at(p.x,p.z)
	var wet := bed < level and (not basin or p.y >= bed-.05)
	var immersion := level - p.y
	var depth := maxf(0., immersion) if wet else 0.
	submerged = wet and immersion > (-.015 if submerged else .015)
	if not core_options.get("graphics_underwater", true):
		water.set_shader_parameter("submerged", submerged and not basin)
		return
	waterline.visible = wet and not basin and absf(immersion) <= .6 and core_options.get("graphics_ocean_waterline", true)
	if waterline.visible:
		fade = _split_fade(cam)
	else:
		fade = move_toward(fade, clampf(depth * 5., 0., 1.), delta * 6.)
	if (submerged or fade > 0.) and not camera:
		camera = cam
		original = cam.environment
		var base := original if original else get_world_3d().environment
		var env := base.duplicate() as Environment if base else Environment.new()
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		env.volumetric_fog_enabled = false
		env.fog_height_density = 0.
		env.fog_aerial_perspective = 0.
		cam.environment = env
	if camera and not submerged and fade <= 0.:
		var split := waterline.visible
		_restore()
		waterline.visible = split
	overlay.visible = fade > 0.
	if camera or waterline.visible:
		_update_underwater(cam, depth)


var bed_strength := -1.


func _set_bed_caustics(strength: float) -> void:
	if bed_strength == strength:
		return
	bed_strength = strength
	for mat in [sand, basalt]:
		if mat:
			mat.set_shader_parameter("caustics_strength", strength)


const DEPTH_STOPS := [0.,10.,40.,80.,160.]
const CLEAR_RANGE := [60.,48.,28.,18.,12.]
const FOG_RGB := [Vector3(.004,.195,.48),Vector3(.003,.125,.36),Vector3(.002,.045,.175),
	Vector3(.001,.018,.075),Vector3(.001,.006,.026)]
const NEAR_RGB := [Vector3(.94,.99,1.),Vector3(.88,.96,1.),Vector3(.60,.82,.96),
	Vector3(.42,.68,.88),Vector3(.30,.52,.74)]


func _update_underwater(cam: Camera3D, depth: float) -> void:
	var p := cam.global_position
	var pool_view := city_pools.at(p.x,p.z) != null
	_sync_particles(submerged and not pool_view,p)
	var murk := clampf(.38 * wind_power + .75 * rain_power, 0., 1.)
	var visibility: float = core_options.get("graphics_underwater_visibility", 60.)
	var blue: Vector3
	var tint: Vector3
	if pool_view:
		var deep := smoothstep(0.,9.,depth)
		visibility /= 1. + .9 * deep + 1.35 * murk
		blue = Vector3(.004,.195,.48).lerp(Vector3(.001,.032,.145),deep)
		tint = Vector3(.81,.97,1.).lerp(Vector3(.38,.73,.94),deep)
	else:
		var i := 0
		while i < DEPTH_STOPS.size()-2 and depth > DEPTH_STOPS[i+1]:
			i += 1
		var t := smoothstep(DEPTH_STOPS[i],DEPTH_STOPS[i+1],depth)
		visibility *= lerpf(CLEAR_RANGE[i],CLEAR_RANGE[i+1],t) / (60. * (1. + 1.35 * murk))
		blue = FOG_RGB[i].lerp(FOG_RGB[i+1],t)
		var amount: float = core_options.get("graphics_underwater_depth_tint",1.)
		tint = Vector3.ONE.lerp(NEAR_RGB[i].lerp(NEAR_RGB[i+1],t),amount).max(Vector3.ZERO)
	blue *= water_light
	# Visibility is the clear-water distance at which about 10% remains.
	var density := 2.303 * float(core_options.get("graphics_underwater_fog_density", 1.)) / visibility
	if waterline.visible:
		split_mat.set_shader_parameter("underwater_blue", blue)
		split_mat.set_shader_parameter("density", density)
		split_mat.set_shader_parameter("global_fade", fade)
		split_mat.set_shader_parameter("depth_tint", core_options.get("graphics_underwater_depth_tint", 1.))
	if not camera:
		return
	var fog := Color(blue.x, blue.y, blue.z).linear_to_srgb()
	var base := original if original else get_world_3d().environment
	var env := cam.environment
	env.fog_light_color = base.fog_light_color.lerp(fog, fade) if base else fog
	env.fog_density = fade * density
	env.fog_sky_affect = fade
	env.fog_sun_scatter = 0.
	env.fog_light_energy = 1.
	horizon_mat.set_shader_parameter("underwater_density", env.fog_density)
	horizon_mat.set_shader_parameter("underwater_blue", blue)
	horizon_mat.set_shader_parameter("submerged", submerged and not pool_view)
	water.set_shader_parameter("submerged", submerged and not pool_view)
	water.set_shader_parameter("underwater_density", env.fog_density)
	water.set_shader_parameter("underwater_blue", blue)
	overlay.material.set_shader_parameter("transmission", Vector3.ONE.lerp(tint, fade))

	var sun := daylight * clampf(sun_light.x, 0., 1.) * (1. - .65 * murk)
	var rays := 0.
	if not pool_view and detail > 1 and core_options.get("graphics_underwater_shafts", true):
		rays = fade * sun * exp(-depth * .07) * float(core_options.get("graphics_underwater_shaft_strength", 1.))
		rays *= 1. - smoothstep(60.,80.,depth)
	var caustics := underwater_caustics * sun
	# Crossfade to the same pattern on all depth-writing surfaces at high detail.
	# The projection ends at 30 m and the lit layer ends at 24 m.
	var projected := caustics if detail >= 3 and (pool_view or SEA+tide_offset-p.y < 54.) else 0.
	_set_bed_caustics(lerpf(surface_caustics, caustics - projected, fade))
	var quality := clampi(int(core_options.get("graphics_underwater_shaft_quality", 2)),1,3)
	var side := 3 + 2 * quality
	if beams.multimesh.visible_instance_count != side * side:
		beams.multimesh.visible_instance_count = side * side
		beam_mat.set_shader_parameter("grid_side", side)
	beams.visible = rays > .0001
	beam_mat.set_shader_parameter("shaft_strength", rays)
	if beams.visible:
		beams.global_position = p
		beam_mat.set_shader_parameter("surface_y", SEA + tide_offset)
		beam_mat.set_shader_parameter("to_sun", sun_dir)
		beam_mat.set_shader_parameter("wave_phase", Vector2(waves[0].z,waves[1].z)*wave_time)
		beam_mat.set_shader_parameter("swell_gain", minf(amplitude,2.))
		beam_mat.set_shader_parameter("clock", clock)
	shafts.visible = projected * fade > .0001
	light_pass.set_shader_parameter("caustics_strength", projected * fade)
	if shafts.visible:
		shafts.global_position = p - cam.global_basis.z
		var level := get_water_height_at(p) if pool_view else SEA + tide_offset
		light_pass.set_shader_parameter("pool_view",pool_view)
		light_pass.set_shader_parameter("surface_y", level)
		light_pass.set_shader_parameter("clock", clock)
		light_pass.set_shader_parameter("detail", detail)


const SPRITES := {
	"ring_a": preload("res://assets/vfx/water/circle_01.png"),
	"ring_b": preload("res://assets/vfx/water/circle_02.png"),
	"mist": preload("res://assets/vfx/water/smoke_04.png"),
	"foam": preload("res://assets/vfx/water/smoke_07.png"),
	"crown": preload("res://assets/vfx/water/muzzle_02.png"),
	"drops": preload("res://assets/vfx/water/dirt_01.png"),
	"sparks": preload("res://assets/vfx/water/spark_05.png")
}
# Scale, plume height, lifetime.
const BURSTS := {
	"step": Vector3(.62, .85, .43),
	"stroke": Vector3(.76, .82, .46),
	"gunshot": Vector3(.72, 2.8, .52),
	"entry": Vector3(1.28, 1.05, 1.08),
	"leap": Vector3(1.05, 1.45, .86),
	"swim": Vector3(.68, .38, .74)
}


func _build_splashes():
	# One shared draw surface per burst. UV2 selects the sprite and fan offset.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for layer in 7:
		var count := 3 if layer >= 4 else 1
		for i in count:
			var side := float(i - 1) if count == 3 else sin(layer * 2.)
			for uv in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ONE, Vector2.DOWN, Vector2.ZERO]:
				st.set_uv(uv)
				st.set_uv2(Vector2(layer, side))
				st.add_vertex(Vector3(uv.x - .5, .0, uv.y - .5))
	var mesh := st.commit()
	for i in 16:
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/water_splash.gdshader")
		for key in SPRITES:
			mat.set_shader_parameter(key, SPRITES[key])
		mat.render_priority = 1
		var fx := _mesh("Splash", mesh, mat)
		fx.extra_cull_margin = 4.
		fx.hide()
		pool.append(fx)


var core_options: Dictionary = {}


func bind_core_settings(settings: Node) -> void:
	game_clock = settings.clock
	core_options = settings.core_overrides()
	settings.core_setting_changed.connect(_apply_core_setting)
	if deep_bed and reef.is_inside_tree():
		reef.configure(self, core_options)
		fish.dirty = true
	_sync_surface_settings()


func _sync_surface_settings() -> void:
	if not surface:
		return
	split_mat.set_shader_parameter("meniscus_strength", core_options.get("graphics_ocean_meniscus", 1.))
	# Convert nominal horizontal distances using the same grade as the bank grid.
	shore_depth = GRADE * core_options.get("graphics_ocean_surf_width", 12.)
	runup_height = GRADE * core_options.get("graphics_ocean_runup", 1.5)
	water.set_shader_parameter("shore_depth", shore_depth)
	water.set_shader_parameter("runup_height", runup_height)
	water.set_shader_parameter("contact_foam", core_options.get("graphics_ocean_contact_foam", true))
	water.set_shader_parameter("foam_width", core_options.get("graphics_ocean_foam_width", .45))
	_sync_tide()
	var tier := int(core_options.get("graphics_ocean_detail", 3))
	if not surface.mesh or tier != detail:
		detail = tier
		_build_surface_grid()
		waves = WAVES.slice(0, detail + 1)
		if detail == 4:
			waves.append(ULTRA_WAVE)
		for i in waves.size():
			water.set_shader_parameter("wave%d" % i, waves[i])
		water.set_shader_parameter("wave_count", waves.size())
		water.set_shader_parameter("detail", detail)
	var sky_depth: float = core_options.get("graphics_sky_depth", 1.) if core_options.get("graphics_sky_depth_enabled", true) else 0.
	for mat in [water, horizon_mat]:
		mat.set_shader_parameter("sky_depth", sky_depth)
		mat.set_shader_parameter("normal_strength", core_options.get("graphics_ocean_normal_strength", 1.))
	water.set_shader_parameter("clear_depth", core_options.get("graphics_ocean_shallow", .6))
	water.set_shader_parameter("opaque_depth", core_options.get("graphics_ocean_deep", 12.))
	var refraction: float = core_options.get("graphics_ocean_refraction_strength", 1.)
	if detail == 1 or not core_options.get("graphics_ocean_refraction", true):
		refraction = 0.
	water.set_shader_parameter("refraction_strength", refraction)
	var strength: float = core_options.get("graphics_ocean_caustics_strength", 1.) if detail > 1 else 0.
	surface_caustics = strength if core_options.get("graphics_ocean_caustics", true) else 0.
	underwater_caustics = strength if core_options.get("graphics_underwater_caustics", true) else 0.
	var refract_below := detail > 1 and bool(core_options.get("graphics_underwater_refraction", true))
	water.set_shader_parameter("refract_below", refract_below and core_options.get("graphics_underwater", true))
	if not camera:
		_set_bed_caustics(surface_caustics)
	for mat in [sand, basalt]:
		mat.set_shader_parameter("detail", detail)
	_update_weather_target()
	if not core_options.get("graphics_ocean_weather", true):
		sea_state = 0.
	_sync_swell()


func _update_weather_target() -> void:
	var wind := wind_power if core_options.get("graphics_water_wind", true) else 0.
	weather_target = minf(1., .68 * wind + .55 * rain_power) if core_options.get("graphics_ocean_weather", true) else 0.


func _sync_swell() -> void:
	amplitude = float(core_options.get("graphics_ocean_swell", 1.)) * (1. + 1.45 * sea_state)
	wave_speed = float(core_options.get("graphics_ocean_speed", 1.)) * (1. + .45 * sea_state)
	chop_ratio = CHOP + .48 * sea_state
	foam_amount = float(core_options.get("graphics_ocean_foam_amount", 1.)) * (1. + .85 * sea_state)
	if not core_options.get("graphics_ocean_foam", true):
		foam_amount = 0.
	water.set_shader_parameter("amplitude", amplitude)
	water.set_shader_parameter("chop_ratio", chop_ratio)
	water.set_shader_parameter("foam_amount", foam_amount)


func _apply_core_setting(key: String) -> void:
	if key == "graphics_ocean_meniscus":
		split_mat.set_shader_parameter("meniscus_strength", core_options[key])
		return
	if key == "graphics_underwater_depth_tint":
		return # Sampled in the next view update.
	if key in ["graphics_reef_fish", "graphics_reef_fish_count", "graphics_school_count", "graphics_fish_range"]:
		fish.dirty = true
	if deep_bed and reef.is_inside_tree() and key in ["graphics_reef_enabled", "graphics_reef_count", "graphics_reef_sway", "graphics_ocean_detail"]:
		reef.configure(self, core_options)
		fish.dirty = true
	if key.begins_with("graphics_sky_depth") or key.begins_with("graphics_ocean_") or key.begins_with("graphics_underwater") or key == "graphics_water_wind":
		_sync_surface_settings()
	if key == "graphics_water_glint":
		set_sun(sun_dir, sun_light)
	if key == "graphics_underwater" and not core_options.get(key, true):
		_restore()
	if key == "graphics_water_splashes" and not core_options.get(key, true):
		for fx in pool:
			fx.hide()
		active_splash_count = 0


func spawn_splash(world_pos: Vector3, intensity: float = 1., kind: String = "generic", wake := Vector2.ZERO) -> void:
	if not core_options.get("graphics_water_splashes", true) or not is_visible_in_tree() or not is_in_water_bounds(world_pos.x, world_pos.z):
		return
	var fx := pool[cursor]
	cursor = (cursor + 1) % pool.size()
	if not fx.visible:
		active_splash_count += 1
	fx.show()
	fx.position = Vector3(world_pos.x, get_water_level_at(world_pos.x, world_pos.z), world_pos.z)
	var tune: Vector3 = BURSTS.get(kind, Vector3.ONE)
	fx.scale = Vector3.ONE * tune.x * clampf(intensity, .15, 2.) * float(core_options.get("graphics_water_splash_scale", 1.))
	fx.set_meta("kind", kind)
	fx.set_meta("age", 0.)
	fx.set_meta("duration", tune.z)
	fx.material_override.set_shader_parameter("age", 0.)
	fx.material_override.set_shader_parameter("height", tune.y)
	fx.material_override.set_shader_parameter("wake", wake)


func _update_splashes(delta: float):
	for fx in pool:
		if not fx.visible:
			continue
		var age: float = fx.get_meta("age") + delta / fx.get_meta("duration")
		fx.set_meta("age", age)
		fx.material_override.set_shader_parameter("age", age)
		var x := fx.position.x
		var z := fx.position.z
		fx.position.y = get_water_level_at(x, z)
		fx.rotation = Vector3.ZERO
		if not city_pools.at(x,z):
			fx.rotation.z = _sea_level(x+.5,z)-_sea_level(x-.5,z)
			fx.rotation.x = _sea_level(x,z-.5)-_sea_level(x,z+.5)
		if age >= 1:
			fx.hide()
			active_splash_count -= 1
	var game = get_parent().get_parent()
	if not game or not game.has_method("get_clones"):
		return
	_track_actor(game._player)
	if game.companion_system:
		for actor in game.companion_system.members:
			_track_actor(actor)


func _track_actor(actor):
	if not is_instance_valid(actor) or not actor.is_visible_in_tree():
		return
	var p: Vector3 = actor.global_position
	var depth := get_submersion_depth(p)
	var id: int = actor.get_instance_id()
	if not tracks.has(id):
		tracks[id] = {"wet": false, "time": -1., "pos": p}
	var prev: Dictionary = tracks[id]
	var wet := depth > .04
	if wet and actor.is_swimming() and not actor.is_underwater_diving() and actor.get_loco().current_clip == "swimFreestyle":
		_track_hands(actor, prev)
	else:
		prev.erase("arms")
		prev.erase("last_side")
	if clock - prev.time > .32:
		if wet and not prev.wet and (prev.has("sampled") or actor.is_swimming()) and absf(p.y - get_water_height_at(p)) < 2.:
			spawn_splash(p, 1., "entry")
			prev.time = clock
		elif wet and actor.is_swimming() and depth < 1.85 and not actor.is_underwater_diving() and p.distance_to(prev.pos) > .42:
			var drift: Vector3 = prev.pos - p
			spawn_splash(p, 1., "swim", Vector2(drift.x, drift.z).normalized())
			prev.time = clock
	prev.sampled = true
	prev.wet = wet
	if not wet or prev.time == clock:
		prev.pos = p


# Run after PlayerController applies SoftLoco. Read that pose once
# per physics tick, before render interpolation can move the body.
var _step_contacts := {}


func _physics_process(_delta: float):
	var game = get_parent().get_parent()
	if not game or not game.has_method("get_clones"):
		return
	_track_steps(game._player)
	if game.companion_system:
		for actor in game.companion_system.members:
			_track_steps(actor)


func _track_steps(actor):
	if not is_instance_valid(actor):
		return
	var id: int = actor.get_instance_id()
	var loco = actor.get_loco()
	var speed := Vector2(actor.velocity.x, actor.velocity.z).length()
	if (not actor.is_visible_in_tree() or actor.is_swimming() or not actor.is_on_floor()
			or speed < .15 or not loco or not loco.SWING_PHASE.has(loco.current_clip)):
		_step_contacts.erase(id)
		return

	# SoftLoco keeps phase unwrapped on the primary clip's timeline,
	# including when the lateral clip dominates a directional blend.
	var swing: float = loco.phase + loco.SWING_PHASE[loco.blend_primary] / TAU
	var contact := floori((swing - .28) * 2.)
	var running: bool = loco.current_clip.begins_with("run")
	if not _step_contacts.has(id):
		# Walking out of idle also lowers the initial support toe.
		# On a sprint start wait for the first swinging foot.
		_step_contacts[id] = {"last": contact if running else contact - 1, "initial": contact}
	var state: Dictionary = _step_contacts[id]
	if contact <= state.last:
		return
	var sk: Skeleton3D = actor.get_skeleton()
	if not sk:
		return
	var toe := sk.find_bone("L_Toe_a" if contact % 2 == 0 else "R_Toe_a")
	if toe < 0:
		return
	var point := sk.to_global(sk.get_bone_global_pose(toe).origin)
	# Within each landing window prefer actual ground contact. Blends
	# can keep a toe high, so close the window at the end of the swing.
	var height: float = point.y - actor.global_position.y
	if height > (.09 if running else .07) and (contact == state.initial or swing - contact * .5 < .46):
		return
	state.last = contact
	if get_submersion_depth(actor.global_position) > 0 and point.y - .042 < get_water_height_at(point):
		spawn_splash(point, clampf(.42 + .23 * speed, .48, 1.85), "step")


func _track_hands(actor, state: Dictionary):
	var sk: Skeleton3D = actor.get_skeleton()
	if not state.has("arms"):
		state.arms = {}
	for side in ["L", "R"]:
		if not state.arms.has(side):
			state.arms[side] = {"bone": sk.find_bone(side + "_Hand_a"), "armed": false,
				"gap": 0., "y": 0., "until": -1.}
		var arm: Dictionary = state.arms[side]
		if arm.bone < 0:
			continue
		var hand := sk.global_transform * sk.get_bone_global_pose(arm.bone).origin
		var level := get_water_height_at(hand)
		var gap := hand.y - level
		if gap > .005:
			arm.armed = true
		elif gap <= 0. and arm.gap > 0.:
			if arm.armed and state.get("last_side","") != side and hand.y < arm.y and clock >= arm.until and is_in_water_bounds(hand.x, hand.z):
				spawn_splash(hand, 1., "stroke")
				state.last_side = side
				arm.until = clock + .4
				stroke_entry.emit(actor, side, pool[cursor - 1].global_position)
			arm.armed = false
		arm.gap = gap
		arm.y = hand.y


var sun_dir := Vector3(4,7,2).normalized()
var sun_light := Vector3.ONE


func set_sun(direction: Vector3, solar: Vector3):
	sun_dir = direction
	sun_light = solar
	if not core_options.get("graphics_water_glint", true):
		solar = Vector3.ZERO
	city_pools.water.set_shader_parameter("sun_dir",direction)
	city_pools.water.set_shader_parameter("solar",solar)
	water.set_shader_parameter("sun_dir", direction)
	water.set_shader_parameter("solar", solar)
	horizon_mat.set_shader_parameter("sun_dir", direction)
	horizon_mat.set_shader_parameter("solar", solar)


func apply_environment(state):
	set_sun(state.key_dir, state.solar)
	water_light = state.water
	daylight = state.daylight
	wind_power = smoothstep(5., 18., state.weather.wind.length() * state.weather.gust)
	rain_power = state.weather.precipitation * (1. - state.weather.snow_fraction)
	_update_weather_target()
	for mat in [water,horizon_mat]:
		mat.set_shader_parameter("air_zenith", state.zenith)
		mat.set_shader_parameter("clear_day", smoothstep(-.06,.28,state.sun_dir.y)*smoothstep(.12,.84,state.solar.x))
	for mat in [water,horizon_mat,city_pools.water]:
		mat.set_shader_parameter("water_light",state.water)
		mat.set_shader_parameter("air_horizon",state.horizon)
		mat.set_shader_parameter("air_glow",state.glow)
		mat.set_shader_parameter("day_dir",state.sun_dir)
