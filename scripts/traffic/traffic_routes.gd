extends AStar3D
## A point is the entrance to a lane. Each edge includes its outgoing connector.
const Graph = preload("road_graph.gd")

class Track:
	var lane: int
	var target: int
	var points: PackedVector3Array
	var directions := PackedVector3Array()
	var distances := PackedFloat32Array([0.])
	var length := 0.
	var limit: float
	var cars := [] # Increasing longitudinal position, including lane-change reservations.
	var blocked_spawns := []
	var accidents := 0
	var clearance := 0. # Longest vehicle that can continue beyond this lane.
	var walks := {} # Sidewalk edge -> distance along this track.
	var junction := -1
	var main_phase := false
	var curve_id := -1
	var conflicts := {}
	var priority := 0

	func _init(id: int, end: int, geometry: PackedVector3Array, speed: float) -> void:
		lane = id
		target = end
		points = geometry
		limit = speed
		for i in range(1, points.size()):
			length += points[i-1].distance_to(points[i])
			distances.append(length)
		for i in points.size():
			var incoming := points[maxi(0, i-1)].direction_to(points[i])
			var outgoing := points[i].direction_to(points[mini(i+1, points.size()-1)])
			directions.append((incoming + outgoing).normalized())

	# Cubic Hermite in baked distance coordinates. Keep the original stop
	# lines and lane occupancy distances, with a shared tangent at each knot.
	func pose(s: float) -> Transform3D:
		var i := clampi(distances.bsearch(s), 1, points.size()-1)
		var span := distances[i] - distances[i-1]
		var u := clampf((s - distances[i-1]) / span, 0., 1.)
		var chord := points[i] - points[i-1]
		var a := directions[i-1] * span
		var b := 3. * chord - 2. * a - directions[i] * span
		var c := a + directions[i] * span - 2. * chord
		var p := points[i-1] + u * (a + u * (b + u * c))
		var tangent := a + u * (2. * b + 3. * u * c)
		return Transform3D(Basis.looking_at(tangent), p)


var lanes: Array[Track] = []
var turns := {}
var cache := {}
var cache_hits := 0
var remaining := 0
var capacity := 0
var _signature := {}
var _cost := {}
var _max_speed := 1.


func build(graph: Graph) -> Dictionary:
	var changed := {}
	clear()
	lanes.clear()
	turns.clear()
	_cost.clear()
	_max_speed = 1.
	for lane in graph.lanes:
		var signature := [lane.closed, lane.reversed, lane.speed, lane.next]
		if _signature.get(lane.id, []) != signature:
			changed[lane.id] = true
			_signature[lane.id] = signature
		var track := Track.new(lane.id, -1, lane.points, lane.speed)
		lanes.append(track)
		if not lane.closed:
			add_point(lane.id, track.points[0])
			_max_speed = maxf(_max_speed, lane.speed)
	for walk in graph.crosswalks:
		for i in walk.lanes.size():
			lanes[int(walk.lanes[i])].blocked_spawns.append(Graph.vec(walk.stops[i]))
	for key: Vector2i in graph.connectors:
		var curve: Dictionary = graph.connectors[key]
		var speed := minf(lanes[key.x].limit, lanes[key.y].limit)
		speed = minf(speed, sqrt(2.5 / maxf(.001, curve.curvature)))
		var turn := Track.new(key.x, key.y, curve.points, speed)
		turn.directions[0] = lanes[key.x].directions[-1]
		turn.directions[-1] = lanes[key.y].directions[0]
		turns[key] = turn
		connect_points(key.x, key.y, false)
		var penalty := 0. if curve.turn == "straight" else 1.5
		if graph.lanes[key.x].road == graph.lanes[key.y].road:
			penalty += 8.
		_cost[key] = lanes[key.x].length / lanes[key.x].limit + turn.length / speed + penalty
	for key in cache.keys():
		for id in cache[key]:
			if changed.has(id):
				cache.erase(key)
				break
	return changed


func _compute_cost(from_id: int, to_id: int) -> float:
	var edge := Vector2i(from_id, to_id)
	var blocked: int = turns[edge].accidents + lanes[to_id].accidents
	return _cost[edge] + .5 * lanes[from_id].cars.size() + 60. * blocked


func _estimate_cost(from_id: int, to_id: int) -> float:
	return get_point_position(from_id).distance_to(get_point_position(to_id)) / _max_speed


func begin_frame(budget: int, size: int) -> void:
	remaining = budget
	capacity = size
	while cache.size() > capacity:
		cache.erase(cache.keys()[0])


func route(start: int, goal: int, allow_partial := false) -> PackedInt64Array:
	var key := Vector2i(start, goal)
	if cache.has(key):
		cache_hits += 1
		return cache[key]
	if remaining <= 0 or not has_point(start) or not has_point(goal):
		return PackedInt64Array()
	remaining -= 1
	var path := get_id_path(start, goal, allow_partial)
	if capacity and path.size() > 1 and path[-1] == goal:
		if cache.size() >= capacity:
			cache.erase(cache.keys()[0])
		cache[key] = path
	return path
