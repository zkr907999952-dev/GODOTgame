class_name RoadGraph
extends RefCounted
## Baked lanes in city metres. Only the user operation log is writable in a build.
const MAP := "res://assets/maps/city_traffic.json"
const DEFAULTS := "res://assets/maps/city_traffic_overrides.json"
const LOCAL := "user://city_traffic_edits.json"
const EXPORT := "user://city_traffic_overrides.json"
const CELL := 32.0

signal rebuilt

var lanes := []
var junctions := {}
var signals := {}
var crosswalks := []
var spawn_points := []
var connectors := {}
var stats := {}
var unmatched := []
var _base := {}
var _defaults := []
var _edits := []
var _cells := {}
var _local := ""
var _curves := {}
var _enabled := {}


static func vec(p: Array) -> Vector3:
	return Vector3(p[0], p[1], p[2])


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary and data.get("schema") == 1:
		return data
	push_warning("路网数据无法读取 " + path)
	return {}


func load_graph(local := LOCAL, defaults := DEFAULTS) -> bool:
	_base = _read(MAP)
	if _base.get("handedness") != "right" or _base.get("lanes", []).is_empty():
		return false
	_local = local
	_defaults = _read(defaults).get("edits", [])
	_edits = _read(local).get("edits", [])
	var installed := {}
	for op in _defaults:
		installed[op.uid] = true
	_edits = _edits.filter(func(op): return not installed.has(op.uid))
	stats = _base.stats
	crosswalks = _base.crosswalks
	_cells.clear()
	_curves.clear()
	for item in _base.lanes + _base.connectors + _base.alternatives:
		var points := PackedVector3Array()
		for p in item.points:
			points.append(vec(p))
		item.points = points
		if item.has("road"):
			for key in ["id", "left", "right", "start", "junction", "road"]:
				item[key] = int(item[key])
			# Baked segments are shorter than a cell. Cover their bounding cells.
			for i in range(1, points.size()):
				var a := _cell(points[i-1])
				var b := _cell(points[i])
				for x in range(mini(a.x, b.x), maxi(a.x, b.x)+1):
					for z in range(mini(a.y, b.y), maxi(a.y, b.y)+1):
						_cells.get_or_add(Vector2i(x, z), {})[item.id] = true
		else:
			_curves[Vector3i(item.source, item.target, item.junction)] = item
	_rebuild()
	return true


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


func nearby(p: Vector3, radius: float, include_closed := false) -> Array[int]:
	var result: Array[int] = []
	var start := _cell(p - Vector3.ONE * radius)
	var end := _cell(p + Vector3.ONE * radius)
	var seen := {}
	for x in range(start.x, end.x + 1):
		for z in range(start.y, end.y + 1):
			for id in _cells.get(Vector2i(x, z), {}):
				if seen.has(id) or (lanes[id].closed and not include_closed):
					continue
				seen[id] = true
				var points: PackedVector3Array = lanes[id].points
				for i in range(1, points.size()):
					var q := Geometry3D.get_closest_point_to_segment(p, points[i-1], points[i])
					if q.distance_squared_to(p) <= radius * radius:
						result.append(id)
						break
	return result


func route(start: int, goal: int) -> Array[int]:
	var path: Array[int] = []
	if not _open(start) or not _open(goal):
		return path
	var queue := [start]
	var previous := {start: -1}
	var cursor := 0
	while cursor < queue.size() and not previous.has(goal):
		var id: int = queue[cursor]
		cursor += 1
		for target in lanes[id].next:
			if not previous.has(target):
				queue.append(target)
				previous[target] = id
	if previous.has(goal):
		while goal != -1:
			path.push_front(goal)
			goal = previous[goal]
	return path


func _open(id: int) -> bool:
	return id >= 0 and id < lanes.size() and not lanes[id].closed


func route_points(path: Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	var last := -1
	for id in path:
		if not _open(id):
			return PackedVector3Array()
		if last >= 0:
			var key := Vector2i(last, id)
			if not connectors.has(key):
				return PackedVector3Array()
			result.append_array(connectors[key].points.slice(1, -1))
		result.append_array(lanes[id].points)
		last = id
	return result


func _reference(id: int) -> Dictionary:
	var p: Vector3 = _base.lanes[id].points[0]
	return {"id": id, "pos": [p.x, p.y, p.z]}


func _matches(ref: Dictionary) -> bool:
	var id := int(ref.get("id", -1))
	return id >= 0 and id < lanes.size() and ref.get("pos", []).size() == 3 \
		and vec(ref.pos).distance_to(_base.lanes[id].points[0]) <= 1.0


func _apply(op: Dictionary) -> bool:
	if not _matches(op.lane):
		return false
	var id := int(op.lane.id)
	var lane: Dictionary = lanes[id]
	match op.action:
		"speed":
			if not (op.value is float or op.value is int) or not (op.value >= 1 and op.value <= 60):
				return false
			lane.speed = op.value
		"closed":
			lane.closed = bool(op.value)
		"one_way":
			for other in lanes:
				if other.road == lane.road:
					other.one_way = bool(op.value)
					other.review_one_way = false
					other.blocked = other.one_way and other.start != lane.start
		"reverse":
			var points: PackedVector3Array = lane.points.duplicate()
			points.reverse()
			lane.points = points
			lane.stop_line = [points[-1].x, points[-1].y, points[-1].z]
			var origin: int = lane.start
			lane.start = lane.junction
			lane.junction = origin
			lane.reversed = not lane.reversed
			lane.review_one_way = false
			if lane.one_way:
				lane.blocked = not lane.blocked
		"connect":
			if not _matches(op.get("target", {})):
				return false
			var key := Vector2i(id, op.target.id)
			if not _valid_pair(key):
				return false
			_enabled[key] = bool(op.value)
		"signal", "stop":
			var j: int = lane.junction
			if op.action == "stop":
				signals.erase(j)
				junctions[j].control = "stop"
			else:
				junctions[j].control = "signal"
				signals[j] = {"id": j, "phases": ["main", "side"],
					"protected_left": {"enabled": false, "connectors": []}}
		_:
			return false
	return true


func _valid_pair(key: Vector2i) -> bool:
	var j: int = lanes[key.x].junction
	return lanes[key.y].start == j and (_curves.has(Vector3i(key.x, key.y, j)) \
		or _curves.has(Vector3i(key.y, key.x, j)))


func _rebuild() -> void:
	lanes.clear()
	signals.clear()
	junctions.clear()
	connectors.clear()
	_enabled.clear()
	unmatched.clear()
	for original in _base.lanes:
		var lane: Dictionary = original.duplicate()
		lane.merge({"closed": false, "blocked": false, "one_way": false, "reversed": false})
		lane.next = []
		lanes.append(lane)
	for j in _base.junctions:
		junctions[int(j.id)] = {"pos": vec(j.pos), "incoming": [], "outgoing": [], "control": ""}
	for s in _base.signals:
		signals[int(s.id)] = s
		junctions[int(s.id)].control = "signal"
	for op in _defaults + _edits:
		if not _apply(op):
			unmatched.append(op.uid)
			push_warning("无法匹配路网修正 " + str(op.uid))
	for lane in lanes:
		lane.closed = lane.closed or lane.blocked
		if not lane.closed:
			junctions[lane.start].outgoing.append(lane.id)
			junctions[lane.junction].incoming.append(lane.id)
	for lane in lanes:
		for side in ["left", "right"]:
			if not _open(lane[side]) or lanes[lane[side]].start != lane.start or lane.closed:
				lane[side] = -1
	for pair: Vector3i in _curves:
		if not _open(pair.x) or not _open(pair.y):
			continue
		var key := Vector2i(pair.x, pair.y)
		if lanes[pair.x].junction != pair.z:
			key = Vector2i(pair.y, pair.x)
		if lanes[key.x].junction != pair.z or lanes[key.y].start != pair.z:
			continue
		var original: Dictionary = _base.lanes[key.x]
		var active: bool = lanes[key.x].reversed or lanes[key.y].reversed or float(key.y) in original.next
		if not _enabled.get(key, active):
			continue
		var curve: Dictionary = _curves[pair].duplicate()
		if pair.x != key.x:
			var points: PackedVector3Array = curve.points.duplicate()
			points.reverse()
			curve.points = points
			curve.source = key.x
			curve.target = key.y
			if curve.turn != "straight":
				curve.turn = "right" if curve.turn == "left" else "left"
		lanes[key.x].next.append(key.y)
		connectors[key] = curve
	spawn_points = _base.spawn_points.filter(func(p): return _open(int(p.lane)) and not lanes[int(p.lane)].next.is_empty())
	rebuilt.emit()


func _write(path: String, edits: Array) -> bool:
	var file := FileAccess.open(path + ".new", FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify({"schema": 1, "edits": edits}, "\t"))
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok and DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".new"),
			ProjectSettings.globalize_path(path)) == OK


func correct(id: int, action: String, value: Variant = true, target := -1) -> bool:
	if id < 0 or id >= lanes.size() or target >= lanes.size():
		return false
	var op := {"uid": "%s-%s" % [Time.get_unix_time_from_system(), Time.get_ticks_usec()],
		"lane": _reference(id), "action": action, "value": value}
	if target >= 0:
		op.target = _reference(target)
	if not _apply(op) or not _write(_local, _edits + [op]):
		_rebuild()
		return false
	_edits.append(op)
	_rebuild()
	return true


func undo() -> bool:
	if _edits.is_empty() or not _write(_local, _edits.slice(0, -1)):
		return false
	_edits.pop_back()
	_rebuild()
	return true


func export_overrides(path := EXPORT) -> bool:
	return _write(path, _defaults + _edits)
