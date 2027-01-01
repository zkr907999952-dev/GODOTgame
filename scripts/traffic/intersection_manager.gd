extends RefCounted
## Reservations use simulation seconds. A car owns its entire connector until
## the rear clears it, including when road edits rebuild the track index.
const Routes = preload("traffic_routes.gd")
const Track = Routes.Track
const Graph = preload("road_graph.gd")
enum Light { RED, YELLOW, GREEN }

class Walk:
	var junction: int
	var main_phase: bool
	var tracks := {}
	var users := {} # Agent -> admitted. Waiting agents never own a red crossing.
	var requested := false
	var occupied := false

var time := 0.
var grants := {} # junction -> cars
var walks := {}
var active_walks := {}
var cfg: Dictionary
var _graph: Graph
var _routes: Routes
var _axes := {}
var _supports := {}
var _scan := 0.


func build(graph: Graph, routes: Routes, settings: Dictionary) -> void:
	_graph = graph
	_routes = routes
	cfg = settings
	grants.clear()
	_supports.clear()
	# Closed lanes lose their graph links, but still occupy asphalt.
	for lane in graph.lanes:
		var key := Vector2i(lane.road, lane.junction)
		var outer: int = _supports.get_or_add(key, lane.id)
		var track := routes.lanes[outer]
		var curb := track.pose(track.length)
		if (lane.points[-1] - curb.origin).dot(curb.basis.x) > .1:
			_supports[key] = lane.id
	var previous := active_walks
	walks.clear()
	active_walks = {}
	for id in graph.junctions:
		grants[id] = []
		_axes[id] = _main_axis(graph.junctions[id].incoming)
	for key in routes.turns:
		var turn: Track = routes.turns[key]
		var curve: Dictionary = graph.connectors[key]
		turn.junction = int(curve.junction)
		turn.curve_id = int(curve.id)
		for other in curve.conflicts:
			turn.conflicts[int(other)] = true
		var direction := -routes.lanes[key.x].pose(routes.lanes[key.x].length).basis.z
		turn.main_phase = absf(direction.dot(_axes[turn.junction])) >= .707
		turn.priority = 2 if curve.turn == "right" else 1
		if curve.turn == "straight" and "main" in graph.lanes[key.x].flags:
			turn.priority = 3
	for data in graph.crosswalks:
		_index_walk(data)
	for edge in previous:
		if walks.has(edge):
			walks[edge].users = previous[edge].users
			active_walks[edge] = walks[edge]
	refresh_walks()


func _main_axis(incoming: Array) -> Vector3:
	# Many junctions have four "main" roads. Group opposing approaches,
	# favouring the widest through road over a single T branch.
	var best := Vector3.FORWARD
	var score := 0
	for id in incoming:
		var axis := -_routes.lanes[id].pose(_routes.lanes[id].length).basis.z
		var weight := 0
		for other in incoming:
			var t := _routes.lanes[other]
			if absf(t.pose(t.length).basis.z.dot(axis)) >= .707:
				weight += 3 if "main" in _graph.lanes[other].flags else 1
		if weight > score:
			score = weight
			best = axis
	return best


func _index_walk(data: Dictionary) -> void:
	var edge := Vector2i(mini(data.edge[0], data.edge[1]), maxi(data.edge[0], data.edge[1]))
	var w := Walk.new()
	walks[edge] = w
	w.junction = int(data.signal_group)
	var p: Array = data.polygon
	var a := Vector3(p[0][0]+p[1][0], 2.*data.y, p[0][1]+p[1][1]) * .5
	var b := Vector3(p[2][0]+p[3][0], 2.*data.y, p[2][1]+p[3][1]) * .5
	w.main_phase = absf(a.direction_to(b).dot(_axes.get(w.junction, Vector3.FORWARD))) >= .707
	# The baked lanes list covers every approach. Only tracks physically
	# touching this stripe need to yield, including the far end of turns.
	var nearby := {}
	for id in _graph.nearby((a+b)*.5, a.distance_to(b)*.5 + 5.):
		nearby[id] = true
	for id in data.lanes:
		nearby[int(id)] = true
	for id in nearby:
		_map_track(w, edge, _routes.lanes[id], a, b)
		for target in _graph.lanes[id].next:
			_map_track(w, edge, _routes.turns[Vector2i(id, target)], a, b)


func _map_track(w: Walk, edge: Vector2i, t: Track, a: Vector3, b: Vector3) -> void:
	var best := 2.4
	for i in range(1, t.points.size()):
		var pair := Geometry3D.get_closest_points_between_segments(t.points[i-1], t.points[i], a, b)
		var d := pair[0].distance_to(pair[1])
		if d < best:
			best = d
			var s := t.distances[i-1] + t.points[i-1].distance_to(pair[0])
			t.walks[edge] = s
			w.tracks[t] = s


# Physical damage never changes the virtual phases used by reservations,
# pedestrians and permits. Group even across a closed outer lane.
func signal_support(lane: int) -> int:
	var data: Dictionary = _graph.lanes[lane]
	return _supports[Vector2i(data.road, data.junction)]


func light(main: bool) -> Light:
	var span: float = cfg.yellow + cfg.all_red
	var clock := fposmod(time, cfg.main_green + cfg.side_green + 2.*span)
	if not main:
		clock -= cfg.main_green + span
	var green: float = cfg.main_green if main else cfg.side_green
	if clock < 0. or clock >= green + cfg.yellow:
		return Light.RED
	return Light.GREEN if clock < green else Light.YELLOW


func permits(turn: Track, speed: float, distance: float, stopped: float) -> bool:
	var control: String = _graph.junctions[turn.junction].control
	if control == "stop" and cfg.stop_signs:
		return stopped >= cfg.stop_wait
	if control == "signal" and cfg.signals:
		match light(turn.main_phase):
			Light.RED:
				return false
			Light.YELLOW:
				return distance < speed * speed / (2.*cfg.brake)
	return true


func _walk_green(w: Walk) -> bool:
	return not (cfg.junctions and cfg.signals and cfg.walk_signals and _graph.signals.has(w.junction)) \
		or light(w.main_phase) == Light.GREEN


func _too_close(car, distance: float) -> bool:
	var front: float = distance - car.half
	return front > -2.*car.half - 1.6 and front < 1.6 + car.speed * car.speed / (2.*cfg.brake)


func request(agent, edge: Vector2i) -> bool:
	var w: Walk = walks.get(edge)
	if not w or w.users.get(agent, false):
		return true
	if not _walk_green(w):
		return false
	active_walks[edge] = w
	w.users[agent] = false
	w.requested = true
	if cfg.yield_walk:
		for t: Track in w.tracks:
			for car in t.cars:
				if _too_close(car, w.tracks[t] - car.at(t)):
					return false
			if t.target >= 0:
				var lane := _routes.lanes[t.lane]
				if not lane.cars.is_empty():
					var head = lane.cars.back()
					if head.path.size() > 1 and head.path[1] == t.target and _too_close(head, lane.length - head.s + w.tracks[t]):
						return false
	w.users[agent] = true
	w.occupied = true
	return true


func refresh_walks() -> void:
	for edge in active_walks.keys():
		var w: Walk = active_walks[edge]
		w.occupied = false
		w.requested = false
		for agent in w.users.keys():
			if not is_instance_valid(agent) or not agent.visible or agent.crossing_edge() != edge:
				w.users.erase(agent)
			elif w.users[agent]:
				w.occupied = true
			elif _walk_green(w):
				w.requested = true
		if w.users.is_empty():
			active_walks.erase(edge)


func walk_gap(car, t: Track, offset: float) -> float:
	var gap := INF
	if not cfg.yield_walk or active_walks.is_empty():
		return gap
	for edge in t.walks:
		var w: Walk = walks[edge]
		var distance: float = offset + t.walks[edge]
		if distance < car.half or not (w.occupied or w.requested):
			continue
		if not w.occupied and _too_close(car, distance):
			continue
		var front: float = distance - car.half - 1.6
		if front < maxf(car.speed * cfg.walk_ahead, car.speed * car.speed / (2.*cfg.brake)) + 3.:
			gap = minf(gap, maxf(0., front))
	return gap


func crossing_blocked(car, turn: Track) -> bool:
	if not cfg.yield_walk or active_walks.is_empty():
		return false
	var lane: Track = car.track
	var remaining: float = lane.length - car.s
	if walk_gap(car, lane, -car.s) < INF:
		return true
	for edge in turn.walks:
		var w: Walk = walks[edge]
		if w.occupied or (w.requested and not _too_close(car, remaining + turn.walks[edge])):
			return true
	var out := _routes.lanes[turn.target]
	for edge in out.walks:
		var w: Walk = walks[edge]
		if out.walks[edge] <= car.half*2. + 2. and (w.occupied or w.requested):
			return true
	return false


func release(car) -> void:
	if car.reserved:
		grants[car.reserved.junction].erase(car)
		car.reserved = null


func grant(car, turn: Track) -> void:
	car.reserved = turn
	car.expiry = time + cfg.reservation
	grants[turn.junction].append(car)


func blocker(car, turn: Track):
	var out := _routes.lanes[turn.target]
	if not out.cars.is_empty():
		var first = out.cars[0]
		if first != car and first.at(out) - first.half < car.half * 2. + cfg.gap:
			return first
	for owner in grants[turn.junction]:
		if owner == car:
			continue
		var held: Track = owner.reserved
		if held.target == turn.target or held.lane == turn.lane or held.curve_id in turn.conflicts \
				or turn.curve_id in held.conflicts:
			return owner
	return null


func _rank(car) -> float:
	return car.intent.priority + car.waiting / cfg.deadlock_wait + (10. if car.boost else 0.)


func arbitrate(cars: Array, dt: float, detour: Callable) -> void:
	refresh_walks()
	var queue := []
	var waits := {}
	for car in cars:
		var t: Track = car.track
		var front: float = t.length - car.s - car.half
		car.denied = false
		if t.target >= 0:
			if not car.reserved:
				grant(car, t)
			continue
		if car.reserved and car.reserved.target == t.lane:
			if car.s < car.half:
				continue
			release(car)
		if car.crashed:
			release(car)
			continue
		if not cfg.junctions or car.changing or car.path.size() < 2:
			release(car)
			continue
		if t.cars.back() != car:
			release(car)
			if car.speed < .1:
				waits[car] = t.cars[t.cars.find(car)+1]
			continue
		if not car.reserved and front > 3. + car.speed * (car.speed / (2.*cfg.brake) + .6):
			continue
		var turn: Track = _routes.turns[Vector2i(t.lane, car.path[1])]
		car.intent = turn
		if car.reserved and front < 0.:
			continue
		if front <= .65 and car.speed < .05:
			car.stopped += dt
		elif car.stopped < cfg.stop_wait:
			car.stopped = 0.
		car.denied = true
		if not permits(turn, car.speed, front, car.stopped) or car.player_wait > 0. \
				or crossing_blocked(car, turn):
			release(car)
			continue
		if car.reserved and (time >= car.expiry or car.reserved != turn):
			release(car)
			continue
		queue.append(car)
	queue.sort_custom(func(a,b): return _rank(a) > _rank(b))
	for car in queue:
		var other = blocker(car, car.intent)
		if other:
			release(car)
			waits[car] = other
			car.waiting += dt
			continue
		car.denied = false
		if not car.reserved and car.track.length-car.s-car.half <= 2. + car.speed * 1.25:
			grant(car, car.intent)
			car.boost = false
	_scan -= dt
	if cfg.deadlock and _scan <= 0.:
		_scan = 1.
		recover(waits, detour)


func recover(waits: Dictionary, detour: Callable) -> void:
	# Only car-to-car edges enter the graph. Never grant through a red light,
	# an occupied crossing, a full exit or a connector already in use.
	var seen := {}
	for start in waits:
		var chain := []
		var car = start
		while waits.has(car) and not seen.has(car):
			seen[car] = true
			chain.append(car)
			car = waits[car]
		var i := chain.find(car)
		if i < 0:
			continue
		var cycle := chain.slice(i)
		cycle.sort_custom(func(a,b): return a.waiting > b.waiting)
		if cycle[0].waiting < cfg.deadlock_wait:
			continue
		for candidate in cycle:
			if candidate.track.cars.back() == candidate and detour.call(candidate):
				candidate.boost = true
				return
		# No free branch in a completely packed ring. Ask the owner to
		# reclaim one off-camera ambient car, never force a blocked exit.
		for candidate in cycle:
			if detour.call(candidate, true):
				return
