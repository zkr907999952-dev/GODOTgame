class_name CityTrafficSystem
extends Node3D
## Ambient traffic owns no physics bodies, raycasts or NPC agents.
const Routes = preload("traffic_routes.gd")
const Track = Routes.Track
const Visuals = preload("traffic_visuals.gd")
const Graph = preload("road_graph.gd")
const CHANGE_TIME := 2.4
const TRAITS := ["普通", "激进", "谨慎", "新手", "职业"]
# Desired speed, time gap, standstill gap, acceleration, MOBIL threshold.
const STYLES := [
	[1., 1., 1., 1., .35], [1.12, .8, .85, 1.15, .18],
	[.91, 1.25, 1.2, .9, .6], [.84, 1.35, 1.2, .68, .85], [1., 1.08, 1., .94, .3],
]
const HOURS := [0., 5., 7., 9., 16., 19., 22., 24.]
const DENSITY := [.25, .55, 1.25, .85, 1.30, .90, .50]

class Car:
	var track: Track
	var changing: Track
	var lateral := 0.
	var cooldown := 0.
	var path := PackedInt64Array()
	var s := 0.
	var speed := 0.
	var half := 0.
	var model := 0
	var personality := 0
	var variation := 1.
	var interacted := false
	var lod := 2
	var elapsed := 0.
	var interval := 0.
	var previous := Transform3D.IDENTITY
	var pose := Transform3D.IDENTITY

	func at(t: Track) -> float:
		return s if t == track else s * t.length / track.length


var cars: Array[Car] = []
var pool: Array[Car] = []
var routes := Routes.new()
var visuals := Visuals.new()
var rng := RandomNumberGenerator.new()
var graph: Graph
var _game: Node
var _city := false
var _cfg := {}
var _center := Vector3.ZERO
var _last_center := Vector3.INF
var _sample_center := Vector3.INF
var _candidates := []
var _spawn_credit := 0.
var _target := 0
var _refresh := 0.
var _weights := PackedFloat32Array()
var _taxi_weights := PackedFloat32Array()
var _exits := {}


func setup(game: Node, roads: Graph) -> void:
	_game = game
	graph = roads
	add_child(visuals)
	game.settings.core_setting_changed.connect(_setting)
	_setting("traffic_enabled")


func _setting(key: String) -> void:
	if not key.begins_with("traffic_"):
		return
	for k: String in _game.settings.CORE_SETTINGS:
		if k.begins_with("traffic_"):
			_cfg[k.trim_prefix("traffic_")] = _game.settings.core_value(k)
	_weights = PackedFloat32Array([_cfg.normal, _cfg.aggressive, _cfg.cautious, _cfg.novice, _cfg.pro])
	if _weights == PackedFloat32Array([0,0,0,0,0]):
		_weights[0] = 1.
	_taxi_weights = _weights.duplicate()
	_taxi_weights[4] *= 12.
	_refresh = 0.
	_sample_center = Vector3.INF
	set_city_active(_city)


func set_city_active(active: bool) -> void:
	_city = active
	if not _game:
		return
	var enabled: bool = active and _cfg.enabled
	set_process(enabled)
	visible = enabled
	if not enabled:
		_clear()
		return
	if graph.lanes.is_empty() and not graph.load_graph():
		set_process(false)
		return
	if not graph.rebuilt.is_connected(_rebuild):
		graph.rebuilt.connect(_rebuild)
		_rebuild()
		visuals.build(int(_game.settings.CORE_SETTINGS.traffic_cap[4]),
				int(_game.settings.CORE_SETTINGS.traffic_driver_cap[4]))


func _rebuild() -> void:
	_sample_center = Vector3.INF
	_candidates.clear()
	var edited := routes.build(graph)
	# Prune dead ends recursively so a random destination always has a way out.
	_exits.clear()
	for lane in graph.lanes:
		_exits[lane.id] = lane.next.duplicate()
	var changed := true
	while changed:
		changed = false
		for exits in _exits.values():
			for i in range(exits.size()-1, -1, -1):
				if _exits[exits[i]].is_empty():
					exits.remove_at(i)
					changed = true

	# Road editor updates replace the track index. Keep unrelated traffic alive.
	for car: Car in cars.duplicate():
		var t := car.track
		var key := Vector2i(t.lane, t.target)
		if _exits[t.lane].is_empty() or (t.target < 0 and t.points[0] != routes.lanes[t.lane].points[0]) \
				or (t.target >= 0 and (not routes.turns.has(key) or _exits[t.target].is_empty())):
			_release(car)
			continue
		t.cars.erase(car)
		car.track = routes.lanes[t.lane] if t.target < 0 else routes.turns[key]
		_insert(car, car.track)
		if car.changing:
			var id := car.changing.lane
			car.changing.cars.erase(car)
			car.changing = null
			if not _exits[id].is_empty() and id in [graph.lanes[t.lane].left, graph.lanes[t.lane].right]:
				car.changing = routes.lanes[id]
				_insert(car, car.changing)
		for id in car.path:
			if edited.has(id):
				car.path = car.path.slice(0, 2) if t.target >= 0 else PackedInt64Array()
				break


func _exit_tree() -> void:
	_clear()


func _clear() -> void:
	while not cars.is_empty():
		_release(cars.back())
	pool.clear()
	routes.cache.clear()
	_candidates.clear()
	_sample_center = Vector3.INF
	_spawn_credit = 0.
	_target = 0
	_refresh = 0.
	visuals.flush()


func _release(car: Car) -> void:
	car.track.cars.erase(car)
	if car.changing:
		car.changing.cars.erase(car)
	car.track = null
	car.changing = null
	car.path = PackedInt64Array()
	cars.erase(car)
	pool.append(car)


static func density(hour: float) -> float:
	# Blend across a 30 minute window, including midnight.
	for i in DENSITY.size():
		if hour < HOURS[i] + .25:
			return lerpf(DENSITY[i-1], DENSITY[i], smoothstep(HOURS[i]-.25, HOURS[i]+.25, hour))
		if hour < HOURS[i+1] - .25:
			return DENSITY[i]
	return lerpf(DENSITY[-1], DENSITY[0], smoothstep(23.75, 24.25, hour))


func _population() -> void:
	var cap := int(_cfg.cap)
	var factor := density(_game.settings.clock.seconds / 3600.) / .85 if _cfg.time else 1.
	_target = mini(cap, roundi(cap * _cfg.density * factor))
	var reducing := cars.size() > _target
	var farthest: Array[Car] = []
	for car in cars:
		var distance := car.pose.origin.distance_to(_center)
		if not _cfg.lod:
			car.lod = 0
		elif distance <= _cfg.near + (5. if car.lod == 0 else 0.):
			car.lod = 0
		elif distance <= _cfg.mid + (5. if car.lod == 1 else 0.):
			car.lod = 1
		else:
			car.lod = 2
		if not car.interacted and (reducing or (_cfg.recycle and distance > _cfg.distance + 6.)):
			farthest.append(car)
	# Steady traffic only needs to remove departures, in any order.
	if reducing:
		farthest.sort_custom(func(a, b): return a.pose.origin.distance_squared_to(_center) > b.pose.origin.distance_squared_to(_center))
	var camera := get_viewport().get_camera_3d()
	for car in farthest:
		var distance := car.pose.origin.distance_to(_center)
		# Hard cap changes are immediate. Normal depletion waits for a distant,
		# off-camera car, or one already outside the display radius.
		if cars.size() > cap or (_cfg.recycle and (distance > _cfg.distance + 6. or
				(cars.size() > _target and distance > _cfg.near and not _on_screen(camera, car.pose.origin)))):
			_release(car)


func _on_screen(camera: Camera3D, p: Vector3) -> bool:
	return camera != null and camera.is_position_in_frustum(p + Vector3.UP)


func _collect(center: Vector3) -> void:
	_sample_center = center
	_candidates.clear()
	for id in graph.nearby(center, _cfg.distance):
		if _exits[id].is_empty():
			continue
		var track := routes.lanes[id]
		var s := 10.
		while s < track.length - 9.:
			var p := track.pose(s).origin
			if p.distance_to(center) < _cfg.distance:
				var clear := true
				for stop in track.blocked_spawns:
					if p.distance_to(stop) < 10.:
						clear = false
						break
				if clear:
					_candidates.append([track, s, p])
			s += 10.


func _spawn(center: Vector3) -> bool:
	if _sample_center.distance_to(center) > 18.:
		_collect(center)
	var camera := get_viewport().get_camera_3d()
	var model: int = Visuals.MIX[rng.randi_range(0, Visuals.MIX.size()-1)]
	var half := visuals.lengths[model] * .5
	for attempt in mini(_candidates.size(), 28):
		var slot: Array = _candidates[rng.randi_range(0, _candidates.size()-1)]
		var t: Track = slot[0]
		var s: float = slot[1]
		var p: Vector3 = slot[2]
		var distance := p.distance_to(_center)
		if distance < _cfg.min or distance > _cfg.distance or _on_screen(camera, p):
			continue
		var room := true
		for other: Car in t.cars:
			if absf(other.at(t) - s) < half + other.half + maxf(4., _cfg.gap):
				room = false
				break
		if not room:
			continue
		var car: Car = Car.new() if pool.is_empty() else pool.pop_back()
		car.model = model
		car.half = half
		car.personality = rng.rand_weighted(_taxi_weights if model == 3 else _weights) if _cfg.personality else 0
		car.variation = rng.randf_range(.96, 1.04) if _cfg.personality else 1.
		car.track = t
		car.s = s
		car.lateral = 0.
		car.cooldown = 0.
		car.speed = minf(12., t.limit) * rng.randf_range(.5, .85)
		car.pose = t.pose(s)
		car.previous = car.pose
		car.elapsed = 0.
		car.interval = 0.
		car.lod = 0 if not _cfg.lod or distance <= _cfg.near else (1 if distance <= _cfg.mid else 2)
		_insert(car, t)
		cars.append(car)
		return true
	return false


func _insert(car: Car, track: Track) -> void:
	var i := 0
	while i < track.cars.size() and track.cars[i].at(track) < car.at(track):
		i += 1
	track.cars.insert(i, car)


func _plan(car: Car) -> void:
	var start := car.track.lane
	var goal := start
	for i in rng.randi_range(3, 7):
		var choices: Array = _exits[goal]
		goal = choices[rng.randi_range(0, choices.size()-1)]
	if goal == start:
		goal = _exits[start][0]
	car.path = routes.route(start, goal)


func _next(car: Car) -> Track:
	if car.track.target >= 0:
		return routes.lanes[car.track.target]
	if car.path.size() >= 2:
		return routes.turns[Vector2i(car.track.lane, car.path[1])]
	return null


func _accel(car: Car, desired: float, lead: Car, gap: float) -> float:
	var style: Array = STYLES[car.personality]
	var a: float = _cfg.accel * style[3]
	var free := 1. - pow(car.speed / maxf(.5, desired), 4.)
	if not lead or not _cfg.follow:
		return a * free
	var closing := car.speed - lead.speed
	if closing > 0. and gap < closing * _cfg.ttc:
		return -_cfg.emergency
	var dynamic_gap: float = car.speed * (_cfg.headway * style[1] + closing / (2. * sqrt(a * _cfg.brake)))
	var safe: float = _cfg.gap * style[2] + maxf(0., dynamic_gap)
	return a * (free - pow(safe / maxf(.1, gap), 2.))


func _desired(car: Car, track: Track) -> float:
	return track.limit * _cfg.speed_scale * STYLES[car.personality][0] * car.variation


func _try_change(car: Car, lead: Car, current: float) -> void:
	var t := car.track
	if not _cfg.change or car.cooldown > 0. or car.changing or t.target >= 0 or car.s < 10.:
		return
	if t.length - car.s < 12. + CHANGE_TIME * _desired(car, t) or lead.speed >= _desired(car, t) * .9:
		return
	var lane: Dictionary = graph.lanes[t.lane]
	for id in [lane.left, lane.right]:
		if id < 0 or _exits[id].is_empty():
			continue
		var dest := routes.lanes[id]
		var s := car.at(dest)
		var front: Car
		var back: Car
		for other: Car in dest.cars:
			if other.at(dest) >= s:
				front = other
				break
			back = other
		var ahead := front.at(dest) - s - front.half - car.half if front else INF
		var behind := s - back.at(dest) - back.half - car.half if back else INF
		if ahead < _cfg.gap + car.speed or (back and behind < _cfg.gap + back.speed):
			continue
		# MOBIL safety and incentive with politeness toward the new follower.
		var cost := 0.
		if back:
			var v := _desired(back, dest)
			var after := _accel(back, v, car, behind)
			if after < -_cfg.brake:
				continue
			cost = _accel(back, v, front, behind + ahead + 2.*car.half) - after
		var gain := _accel(car, _desired(car, dest), front, ahead) - current
		if gain - .3 * cost > STYLES[car.personality][4]:
			car.changing = dest
			car.lateral = 0.
			_insert(car, dest)
			return


func _advance(car: Car, dt: float) -> void:
	var t := car.track
	var next := _next(car)
	var desired := _desired(car, t)
	var lead: Car
	var gap := INF
	var i := t.cars.find(car) + 1
	if i < t.cars.size():
		lead = t.cars[i]
		gap = lead.at(t) - car.s - car.half - lead.half
	elif next and not next.cars.is_empty():
		lead = next.cars[0]
		gap = t.length - car.s + lead.at(next) - car.half - lead.half
	elif next and next.target >= 0:
		var out := routes.lanes[next.target]
		if not out.cars.is_empty():
			lead = out.cars[0]
			gap = t.length - car.s + next.length + lead.at(out) - car.half - lead.half
	if next and next.target >= 0:
		desired = minf(desired, sqrt(next.limit * next.limit + 2.*_cfg.brake*(t.length-car.s)))
	var accel := _accel(car, desired, lead, gap)
	car.cooldown -= dt
	if lead and lead.track == t:
		_try_change(car, lead, accel)
	if car.changing:
		var dest := car.changing
		var j := dest.cars.find(car) + 1
		if j < dest.cars.size():
			var other: Car = dest.cars[j]
			var clearance := other.at(dest) - car.at(dest) - car.half - other.half
			gap = minf(gap, clearance * t.length / dest.length)
			accel = minf(accel, _accel(car, desired, other, clearance))
	if not next or car.changing:
		gap = minf(gap, t.length - car.s)
	# Even at 2 Hz, never take a step through the leader's current rear bumper.
	var speed := maxf(0., car.speed + maxf(-_cfg.emergency, accel) * dt)
	car.speed = minf(speed, maxf(0., gap - .3) / dt)
	car.s += car.speed * dt
	if car.changing:
		car.lateral = minf(1., car.lateral + dt / CHANGE_TIME)
		if car.lateral >= 1.:
			t.cars.erase(car)
			car.s = car.at(car.changing)
			car.track = car.changing
			car.changing = null
			car.cooldown = _cfg.cooldown
			if car.path.size() > 1:
				if _exits[car.track.lane].has(car.path[1]):
					# The cached route may be shared. Edits must invalidate the new lane.
					car.path = car.path.duplicate()
					car.path[0] = car.track.lane
				else:
					car.path = PackedInt64Array()
	elif car.s >= t.length and next:
		t.cars.erase(car)
		car.s = minf(car.s - t.length, next.length - .01)
		car.track = next
		if t.target >= 0:
			car.path = car.path.slice(1)
		_insert(car, next)
	car.previous = car.pose
	car.pose = car.track.pose(car.s)
	if car.changing:
		var side := car.changing.pose(car.at(car.changing))
		car.pose = car.pose.interpolate_with(side, smoothstep(0., 1., car.lateral))


func _process(delta: float) -> void:
	if _game._busy:
		return
	var occupied: Node3D = _game.vehicle_system.occupied
	_center = occupied.global_position if occupied else _game._player.global_position
	var velocity: Vector3 = occupied.linear_velocity if occupied is RigidBody3D else Vector3.ZERO
	var dt := minf(delta, .1)
	_refresh -= dt
	if _refresh <= 0. or _center.distance_to(_last_center) > 40.:
		_last_center = _center
		_refresh = .2
		_population()
	if cars.size() < _target and _cfg.spawn:
		# Fill one slot per frame on entry or after a teleport, then trickle.
		var rate := maxf(_cfg.spawn_rate, velocity.length() * .45)
		if cars.size() < _target - 4:
			rate = 60.
		_spawn_credit = minf(1., _spawn_credit + rate * dt)
		if _spawn_credit >= .999:
			_spawn(_center + velocity.limit_length(40.))
			_spawn_credit = 0.
	routes.begin_frame(int(_cfg.paths), int(_cfg.cache_size) if _cfg.cache else 0)
	var drivers := 0
	for car in cars:
		if car.path.size() < 2 and routes.remaining > 0:
			_plan(car)
		car.elapsed += dt
		while car.elapsed >= car.interval:
			var hz: float = _cfg.near_hz if car.lod == 0 else (_cfg.mid_hz if car.lod == 1 else _cfg.far_hz)
			car.elapsed -= car.interval
			car.interval = 1. / hz
			_advance(car, car.interval)
		if car.pose.origin.distance_squared_to(_center) > _cfg.distance * _cfg.distance:
			continue
		var driver: bool = _cfg.drivers and drivers < _cfg.driver_cap and car.pose.origin.distance_to(_center) < _cfg.near
		drivers += int(driver)
		visuals.submit(car.model, car.previous.interpolate_with(car.pose, minf(1., car.elapsed/car.interval)), driver)
	visuals.flush()
