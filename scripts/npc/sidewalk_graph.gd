extends RefCounted

const DATA := "res://assets/maps/city_population.json"
const CELL := 20.0
var categories: Array
var zones: Array
var positions := PackedVector3Array()
var _links: Array[PackedInt32Array] = []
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


func random_destination(start: int, previous: int, rng: RandomNumberGenerator) -> int:
	var cursor := start
	var visited := [start]
	for step in rng.randi_range(3, 7):
		var choices := _links[cursor].duplicate()
		for id in visited:
			if choices.has(id):
				choices.remove_at(choices.find(id))
		if choices.is_empty():
			break
		if step == 0 and choices.size() > 1 and choices.has(previous) and rng.randf() < .92:
			choices.remove_at(choices.find(previous))
		cursor = choices[rng.randi_range(0, choices.size()-1)]
		visited.append(cursor)
	return cursor


# Bounded BFS. The returned waypoints exclude start.
func path(start: int, goal: int, limit := 10) -> Array[int]:
	var result: Array[int] = []
	var frontier := [start]
	var parent := {start: -1}
	for depth in limit:
		var next := []
		for id in frontier:
			for other in _links[id]:
				if parent.has(other):
					continue
				parent[other] = id
				if other == goal:
					while goal != start:
						result.push_front(goal)
						goal = parent[goal]
					return result
				next.append(other)
		frontier = next
		if frontier.is_empty():
			break
	return result
