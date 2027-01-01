extends RefCounted

const DATA := "res://assets/maps/city_population.json"
const CELL := 20.0
var categories: Array
var zones: Array
var positions := PackedVector3Array()
var _links: Array[PackedInt32Array] = []
var _kinds := PackedStringArray()
var _costs := {}
var _crossings := {}
var crossing_gate: Callable
var _cells := {}
var _boxes := {}
var _polygons: Array[PackedVector2Array] = []


func load_graph() -> bool:
	if not positions.is_empty():
		return true
	var data = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	if not data is Dictionary:
		return false
	categories = data.categories
	zones = data.zones
	for zone in zones:
		var polygon := PackedVector2Array()
		for p in zone.polygon:
			polygon.append(Vector2(p[0], p[1]))
		_polygons.append(polygon)
	for node in data.nodes:
		var pos := Vector3(node.pos[0], node.pos[1], node.pos[2])
		_cells.get_or_add(_cell(pos), []).append(positions.size())
		positions.append(pos)
		_links.append(PackedInt32Array(node.links))
		_kinds.append(node.kind)
	for pair in data.crossings:
		_crossings[_edge(pair[0], pair[1])] = true
	for link in data.shortcuts:
		_costs[_edge(link[0], link[1])] = link[2]
	for box in data.forbidden:
		var rect := Rect2(box[0], box[1], box[2]-box[0], box[3]-box[1])
		for x in range(floori(rect.position.x/CELL), floori(rect.end.x/CELL)+1):
			for z in range(floori(rect.position.y/CELL), floori(rect.end.y/CELL)+1):
				_boxes.get_or_add(Vector2i(x, z), []).append(rect)
	return not positions.is_empty()


func _cell(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x/CELL), floori(pos.z/CELL))


func is_forbidden(pos: Vector3) -> bool:
	for rect: Rect2 in _boxes.get(_cell(pos), []):
		if rect.has_point(Vector2(pos.x, pos.z)):
			return true
	return false


func zone_at(pos: Vector3) -> Dictionary:
	for i in zones.size():
		if Geometry2D.is_point_in_polygon(Vector2(pos.x, pos.z), _polygons[i]):
			return zones[i]
	return {}


func nearby(pos: Vector3, radius: float) -> Array[int]:
	var result: Array[int] = []
	var center := _cell(pos)
	var reach := ceili(radius/CELL)
	for x in range(center.x-reach, center.x+reach+1):
		for z in range(center.y-reach, center.y+reach+1):
			for id: int in _cells.get(Vector2i(x, z), []):
				var d := positions[id]-pos
				if d.x*d.x+d.z*d.z <= radius*radius:
					result.append(id)
	return result


func nearest_node(pos: Vector3, radius := 20.0) -> int:
	var best := -1
	var distance := INF
	for id in nearby(pos, radius):
		var d := positions[id].distance_squared_to(pos)
		if d < distance:
			best = id
			distance = d
	return best


func neighbours(id: int) -> PackedInt32Array:
	return _links[id]


func _edge(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


func edge_cost(a: int, b: int) -> float:
	return _costs.get(_edge(a, b), 1.0)


func is_crossing(a: int, b: int) -> bool:
	return _crossings.has(_edge(a, b))


# The population baker assigns cost 4 if ANY raster sample touches a
# road, including shortcuts whose two endpoints are both on pavement.
func walkable_edge(a: int, b: int) -> bool:
	return is_crossing(a, b) or (edge_cost(a, b) < 4. and _kinds[a] != "road" and _kinds[b] != "road")


func spawn_edge(a: int, b: int) -> bool:
	return not is_crossing(a, b) and walkable_edge(a, b)


# Project onto a safe segment, never onto a zebra stripe. Used only on
# placement or recovery, not during regular route following.
func nearest_walk(pos: Vector3, radius: float) -> Dictionary:
	var best := radius * radius
	var result := {}
	for a in nearby(pos, radius + 16.):
		for b in _links[a]:
			if b < a or not spawn_edge(a, b):
				continue
			var point := Geometry3D.get_closest_point_to_segment(pos, positions[a], positions[b])
			var d := point.distance_squared_to(pos)
			if d < best:
				best = d
				var node := a if point.distance_squared_to(positions[a]) < point.distance_squared_to(positions[b]) else b
				result = {"point": point, "node": node}
	return result


func crossing_count() -> int:
	return _crossings.size()


func node_kind(id: int) -> String:
	return _kinds[id]


func zone_polygon(index: int) -> PackedVector2Array:
	return _polygons[index]


func random_destination(start: int, previous: int, rng: RandomNumberGenerator, strict := false) -> int:
	var cursor := start
	var visited := [start]
	for step in rng.randi_range(3, 7):
		var choices := _links[cursor].duplicate()
		if strict:
			for i in range(choices.size() - 1, -1, -1):
				if not walkable_edge(cursor, choices[i]):
					choices.remove_at(i)
		for id in visited:
			if choices.has(id):
				choices.remove_at(choices.find(id))
		if choices.is_empty():
			break
		if step == 0 and choices.size() > 1 and choices.has(previous) and rng.randf() < .92:
			choices.remove_at(choices.find(previous))
		var weights := PackedFloat32Array()
		for id in choices:
			weights.append(1.0 / edge_cost(cursor, id))
		cursor = choices[rng.rand_weighted(weights)]
		visited.append(cursor)
	return cursor


# Dijkstra with a hop budget. A more expensive arrival can still be useful
# if it leaves more hops. Keep the cheapest pending entry at the back.
func path(start: int, goal: int, limit := 16, strict := false) -> Array[int]:
	var empty: Array[int] = []
	var frontier := [[0.0, start, empty]]
	var settled_hops := {}
	var descending := func(a, b): return a[0] > b[0]
	while not frontier.is_empty():
		var entry: Array = frontier.pop_back()
		var id: int = entry[1]
		var route: Array[int] = entry[2]
		if id == goal:
			return route
		if route.size() >= settled_hops.get(id, limit):
			continue
		settled_hops[id] = route.size()
		for other in _links[id]:
			if strict and not walkable_edge(id, other):
				continue
			if route.size() + 1 >= settled_hops.get(other, limit + 1):
				continue
			var d := positions[other] - positions[id]
			var cost: float = entry[0] + Vector2(d.x, d.z).length() * edge_cost(id, other)
			var next_route := route.duplicate()
			next_route.append(other)
			var next := [cost, other, next_route]
			frontier.insert(frontier.bsearch_custom(next, descending), next)
	return empty
