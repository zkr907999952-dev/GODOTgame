extends Node3D

const Spawn := preload("res://scripts/vehicles/ship_spawn.gd")
const TYPES := ["anemone", "branch", "brain", "fan", "grass", "kelp", "rock"]
# Depth min/max, slope min/max (degrees).
const LIMITS := [Vector4(3,10,0,24), Vector4(3,15,8,38), Vector4(4,18,0,32),
	Vector4(7,25,28,65), Vector4(2,9,0,18), Vector4(9,22,0,18), Vector4(12,32,9,65)]
const HEIGHT := [.5,.9,.55,1.2,.8,1.8,.55]
const RADIUS := [.43,.53,.54,.6,.39,.41,.76]
const CORALS := [1,0,2,1,3,1,2,0,1,2]
const CLEARANCE := .355 + .354*2.*2.45 + .245 + .4
const CHUNK := 32
# Best 64 m shelf in the zone 2–3 survey with a steep fan habitat.
const SHOWCASE := Rect2(-192,320,64,64)
var corridors: Array[Transform2D] = []
var batches := {}
var materials := []
var anchors := {}
var population := []
var _occupied := {}


func reserve(center: Vector2, half: Vector2, yaw: float) -> void:
	corridors.append(Transform2D(-yaw, center).scaled_local(half).affine_inverse())


func reserve_routes(moorings: Array, profiles: Dictionary) -> void:
	for spec in load("res://scripts/vehicles/ship_routes.gd").SERVICES:
		var yaw := deg_to_rad(spec[1])
		var direction := Vector2.RIGHT.rotated(yaw)
		var best := -INF
		var origin := Vector2.ZERO
		for berth in moorings:
			var p := Vector2(berth.position[0], berth.position[2])
			if berth.dock == spec[0] and p.dot(direction) > best:
				origin = p
				best = p.dot(direction)
		var radius: float = profiles[spec[4]].length_m*.5 + 5.
		var reach: float = spec[3]*.5
		reserve(origin + direction*reach, Vector2(reach+radius,radius), -yaw)


func reserved(p: Vector2) -> bool:
	for frame in corridors:
		var local := (frame*p).abs()
		if maxf(local.x,local.y) <= 1.:
			return true
	return false


func normal_at(water: Node3D, p: Vector2) -> Vector3:
	return Vector3(water._bed_height(p.x-.5,p.y)-water._bed_height(p.x+.5,p.y),
		1.,water._bed_height(p.x,p.y-.5)-water._bed_height(p.x,p.y+.5)).normalized()


func _spaced(p: Vector2, radius: float) -> bool:
	var cell := Vector2i(p.floor())
	for x in range(cell.x-2,cell.x+3):
		for z in range(cell.y-2,cell.y+3):
			for other: Vector3 in _occupied.get(Vector2i(x,z),[]):
				if p.distance_squared_to(Vector2(other.x,other.y)) < pow(radius+other.z,2):
					return false
	if not _occupied.has(cell):
		_occupied[cell] = []
	_occupied[cell].append(Vector3(p.x,p.y,radius))
	return true


# Sample the baked grid at 10 m intervals to find eligible shelf patches.
# Keep a single world-space spacing index across all chunks and species.
func generate(water: Node3D, world_seed: int) -> Array:
	Spawn.load_grid()
	var patches := []
	var result := []
	for kind in TYPES.size():
		patches.append({})
		result.append([])
	for j in range(water.BORDER,water.ROWS-water.BORDER,4):
		for i in range(water.BORDER,water.WIDTH-water.BORDER,4):
			var depth: float = water.SEA-water.heights[j*water.WIDTH+i]
			if depth < 3. or depth > 32.:
				continue
			var p := Vector2(water.xs[i],water.zs[j])
			var zone := Spawn.zone_at(Vector3(p.x,0,p.y))
			if zone < 2 or reserved(p):
				continue
			var slope := rad_to_deg(acos(normal_at(water,p).y))
			var cell := Vector2i((p/CHUNK).floor())
			for kind in TYPES.size():
				var bounds: Vector4 = LIMITS[kind]
				if depth >= bounds.x and depth <= bounds.y and slope >= bounds.z and slope <= bounds.w:
					if not patches[kind].has(cell):
						patches[kind][cell] = []
					patches[kind][cell].append(p)
	var rng := RandomNumberGenerator.new()
	for kind in TYPES.size():
		var cells: Array = patches[kind].keys()
		cells.sort_custom(func(a,b):
			var left := SHOWCASE.has_point(Vector2(a)*CHUNK)
			var right := SHOWCASE.has_point(Vector2(b)*CHUNK)
			return left if left != right else hash([world_seed,a]) < hash([world_seed,b]))
		var target: int = CORALS.count(kind)*60 if kind < 4 else [150,50,96][kind-4]
		for cell: Vector2i in cells:
			if result[kind].size() >= target:
				break
			rng.seed = hash([world_seed,cell,kind])
			var centers: Array = patches[kind][cell]
			var accepted := 0
			for attempt in 36:
				var p: Vector2 = centers[rng.randi_range(0,centers.size()-1)] + Vector2(rng.randf_range(-5,5),rng.randf_range(-5,5))
				if SHOWCASE.has_point(p) and absf(p.x-SHOWCASE.get_center().x) < 11.2:
					continue
				if Vector2i((p/CHUNK).floor()) != cell or reserved(p) or water.city_pools.at(p.x,p.y):
					continue
				var pos := Vector3(p.x,water._bed_height(p.x,p.y),p.y)
				if Spawn.zone_at(pos)<2:
					continue
				var depth: float = water.SEA-pos.y
				var scale_factor := rng.randf_range(.7,1.3)
				var bounds: Vector4 = LIMITS[kind]
				if depth < maxf(bounds.x,CLEARANCE+HEIGHT[kind]*scale_factor) or depth > bounds.y:
					continue
				var normal := normal_at(water,p)
				var slope := rad_to_deg(acos(normal.y))
				if slope < bounds.z or slope > bounds.w or not _spaced(p,RADIUS[kind]*scale_factor):
					continue
				var up := Vector3.UP.slerp(normal,minf(1.,25./maxf(.001,slope)))
				var angle := rng.randf_range(-.35,.35) if kind == 3 else rng.randf()*TAU
				var basis := Basis(Quaternion(Vector3.UP,up))*Basis(Vector3.UP,angle)
				result[kind].append([cell,Transform3D(basis.scaled(Vector3.ONE*scale_factor),pos),rng.randf()])
				accepted += 1
				if accepted >= 10 or result[kind].size() >= target:
					break
	_occupied.clear()
	return result


func _build(water: Node3D) -> void:
	population = generate(water,215)
	for kind in TYPES.size():
		var mat := ShaderMaterial.new()
		if kind == 6:
			mat = water.basalt
		else:
			mat.shader = preload("res://shaders/reef_fan.gdshader") if kind == 3 else preload("res://shaders/reef_flora.gdshader")
			mat.set_shader_parameter("atlas",preload("res://assets/ocean/reef/atlas.png"))
			mat.set_shader_parameter("caustic_tex",water.CAUSTIC)
			if kind != 3:
				mat.set_shader_parameter("arms",preload("res://assets/ocean/reef/arms.png"))
				mat.set_shader_parameter("kind",kind)
		materials.append(mat)
		var mesh: Mesh = load("res://assets/ocean/reef/%s.obj" % TYPES[kind])
		var first := 0
		while first < population[kind].size():
			var cell: Vector2i = population[kind][first][0]
			var end := first+1
			while end < population[kind].size() and population[kind][end][0] == cell:
				end += 1
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = mesh
			mm.instance_count = end-first
			for i in range(first,end):
				mm.set_instance_transform(i-first,population[kind][i][1])
				mm.set_instance_custom_data(i-first,Color(population[kind][i][2],0,0))
			var node := MultiMeshInstance3D.new()
			node.multimesh = mm
			node.layers = 1
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.material_override = mat
			node.extra_cull_margin = .4
			add_child(node)
			batches[node] = Vector2i(kind,first)
			first = end


func configure(water: Node3D, options: Dictionary) -> void:
	visible = options.get("graphics_reef_enabled",true)
	anchors = {"anemone":PackedVector3Array(),"coral":PackedVector3Array()}
	if not visible:
		return
	if population.is_empty():
		_build(water)
	var count := int(options.get("graphics_reef_count",360))
	var tier := int(options.get("graphics_ocean_detail",3))
	var limits := [0,0,0,0,0,0,[24,48,72,96][tier-1]]
	for i in count:
		limits[CORALS[i%10]] += 1
	for i in floori(count/3.):
		limits[5 if i%4 == 3 else 4] += 1
	for kind in 6:
		materials[kind].set_shader_parameter("sway",options.get("graphics_reef_sway",1.))
		if kind < 3:
			for i in mini(limits[kind],population[kind].size()):
				var t: Transform3D = population[kind][i][1]
				anchors["anemone" if kind == 0 else "coral"].append(t.origin + t.basis.y*HEIGHT[kind]*.8)
	for node: MultiMeshInstance3D in batches:
		var batch: Vector2i = batches[node]
		var mm := node.multimesh
		mm.visible_instance_count = clampi(limits[batch.x]-batch.y,0,mm.instance_count)
		node.visible = mm.visible_instance_count > 0
		node.lod_bias = [.35,.55,.8,1.][tier-1]
		node.visibility_range_end = [24.,32.,45.,55.][tier-1]
