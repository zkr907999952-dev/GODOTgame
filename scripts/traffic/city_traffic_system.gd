class_name CityTrafficSystem
extends Node3D
## One lane record per AI vehicle. Only the closest collision risks own bodies.
const Body = preload("traffic_body.gd")
const KIND := "traffic"
signal horn_requested(position: Vector3)

const Intersections = preload("intersection_manager.gd")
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
	var wheel_travel := 0.
	var steer := 0.
	var speed := 0.
	var half := 0.
	var model := 0
	var personality := 0
	var variation := 1.
	var interacted := false
	var body: Body
	var risk := 0.
	var braking := false
	var cruiser := false
	var pursuing := false
	var parked := false
	var barrier: StaticBody3D
	var barrier_width := 0.
	var destination := INF
	var yielding := false
	var crashed := false
	var crash_time := 0.
	var last_sweep := Vector3.INF
	var obstacle_wait := 0.
	var lod := 2
	var elapsed := 0.
	var interval := 0.
	var reserved: Track
	var intent: Track
	var denied := false
	var expiry := 0.
	var waiting := 0.
	var stopped := 0.
	var boost := false
	var player_wait := 0.
	var honked := false
	var detoured := false
	var emergency := false
	var previous := Transform3D.IDENTITY
	var pose := Transform3D.IDENTITY

	var from_track: Track
	var from_s := 0.
	var rendered := Transform3D.IDENTITY

	var distance_sq := 0.

	func roll(dt: float) -> void:
		wheel_travel += speed * dt
		var yaw := previous.basis.z.signed_angle_to(pose.basis.z, Vector3.UP)
		var curvature := yaw / maxf(.05, speed * interval)
		steer = clampf(atan(curvature * half * 1.25), -.6, .6) if speed > .1 else 0.

	func display() -> Transform3D:
		return pose if crashed or parked or interval <= 0. else rendered

	func interpolate(dt: float) -> void:
		var weight := minf(1., elapsed / interval)
		var sample: Transform3D
		if not from_track: # Lane change spans two parallel tracks.
			sample = previous.interpolate_with(pose, weight)
		elif from_track == track:
			sample = track.pose(lerpf(from_s, s, weight))
		else:
			# Interpolate distance through the seam even on a 2 Hz tick.
			var offset := lerpf(from_s - from_track.length, s, weight)
			sample = track.pose(offset) if offset >= 0. else from_track.pose(from_track.length + offset)
		var turn := rendered.basis.z.angle_to(sample.basis.z)
		if turn > .0001:
			var blend := minf(1. - exp(-18. * dt), deg_to_rad(135.) * dt / turn)
			sample.basis = rendered.basis.slerp(sample.basis, blend)
		rendered = sample

	func at(t: Track) -> float:
		return s if t == track else s * t.length / track.length


var cars: Array[Car] = []
var pool: Array[Car] = []
var police := preload("traffic_police.gd").new()
var routes := Routes.new()
var far := preload("far_traffic.gd").new()
var _preview := false
var _map_view: Node
var _local_dirty := true
var junctions := Intersections.new()
var _control_elapsed := 0.
var _ped_cells := {}
var _velocity := Vector3.ZERO
var _player_radius := .4
var visuals := Visuals.new()
var light_level: Callable
var lights := preload("traffic_lights.gd").new()
var sounds := preload("traffic_sound.gd").new()
var rng := RandomNumberGenerator.new()
var graph: Graph
var _game: Node
var _city := false
var _offer: Car
var _nearby: Array[Car] = []
var _physical: Array[Car] = []
var _player_cooldown := 0.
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


func setup(game: Node, roads: Graph, map_view: Node = null) -> void:
	_map_view = map_view
	_game = game
	police.setup(self, game.npc_spawner.police)
	process_physics_priority = -1 # Refresh the near list before NPC sweeps.
	graph = roads
	add_child(visuals)
	add_child(lights)
	add_child(sounds)
	sounds.cfg = _cfg
	horn_requested.connect(sounds.horn)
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
	set_city_active(_city, _preview)
	police.configure(key)


func set_city_active(active: bool, preview := false) -> void:
	_preview = preview
	_city = active
	if not _game:
		return
	var enabled: bool = active and _cfg.enabled
	var preview_only: bool = preview and _cfg.enabled and _cfg.map_markers and _cfg.far_count > 0.
	set_process(enabled or preview_only)
	set_physics_process(enabled)
	visible = enabled
	if not enabled:
		_clear()
		if not preview_only:
			return
	if graph.lanes.is_empty() and not graph.load_graph():
		set_process(false)
		set_physics_process(false)
		return
	if enabled:
		_game.npc_spawner.graph.crossing_gate = junctions.request
	if not graph.rebuilt.is_connected(_rebuild):
		graph.rebuilt.connect(_rebuild)
		_rebuild()
	elif enabled and _local_dirty:
		_rebuild()
	if enabled and visuals.models.is_empty():
		visuals.build_police(int(_game.settings.CORE_SETTINGS.traffic_cap[4]))
		visuals.build(int(_game.settings.CORE_SETTINGS.traffic_cap[4]),
				int(_game.settings.CORE_SETTINGS.traffic_driver_cap[4]), _game.npc_spawner._factory)


func _rebuild() -> void:
	police.clear()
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

	far.reset()
	_local_dirty = not _city
	if _local_dirty:
		return
	junctions.build(graph, routes, _cfg)
	lights.build(graph, routes, junctions, int(_game.settings.CORE_SETTINGS.traffic_cap[4]))
	_control_elapsed = .1
	# Propagate bottleneck lengths backwards. Never send a bus into a
	# pocket whose only onward connection cannot hold the whole bus.
	for t in routes.lanes:
		t.clearance = t.length
	changed = true
	while changed:
		changed = false
		for t in routes.lanes:
			var room := 0.
			for id in _exits[t.lane]:
				room = maxf(room, routes.lanes[id].clearance)
			if t.clearance > room:
				t.clearance = room
				changed = true

	# Road editor updates replace the track index. Keep unrelated traffic alive.
	for car: Car in cars.duplicate():
		var t := car.track
		car.reserved = null
		car.intent = null
		var key := Vector2i(t.lane, t.target)
		if routes.lanes[t.lane if t.target < 0 else t.target].clearance < car.half*2. + .5 or (t.target < 0 and t.points[0] != routes.lanes[t.lane].points[0]) \
				or (t.target >= 0 and (not routes.turns.has(key) or _exits[t.target].is_empty())):
			_release(car)
			continue
		t.cars.erase(car)
		car.track = routes.lanes[t.lane] if t.target < 0 else routes.turns[key]
		_insert(car, car.track)
		if car.crashed:
			car.track.accidents += 1
		if t.target >= 0:
			junctions.grant(car, car.track)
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
	far.reset()
	if is_instance_valid(_map_view):
		_map_view.hide_traffic()
	police.clear()
	if is_instance_valid(_game) and is_instance_valid(_game.npc_spawner):
		_game.npc_spawner.graph.crossing_gate = Callable()
	for w in junctions.active_walks.values():
		w.users.clear()
		w.occupied = false
		w.requested = false
	junctions.active_walks.clear()
	junctions.time = 0.
	_ped_cells.clear()
	_player_cooldown = 0.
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
	sounds.clear()
	lights.clear()


func _release(car: Car) -> void:
	if car == _offer:
		_offer = null
	if car.cruiser:
		police.retire(car)
	car.yielding = false
	_nearby.erase(car)
	_drop_body(car)
	if car.crashed:
		car.track.accidents -= 1
		routes.cache.clear()
	car.crashed = false
	car.braking = false
	car.interacted = false
	car.last_sweep = Vector3.INF
	car.obstacle_wait = 0.
	junctions.release(car)
	car.intent = null
	car.denied = false
	car.stopped = 0.
	car.waiting = 0.
	car.boost = false
	car.player_wait = 0.
	car.honked = false
	car.detoured = false
	car.emergency = false
	car.track.cars.erase(car)
	if car.changing:
		car.changing.cars.erase(car)
	car.from_track = null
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
	_target = mini(cap, roundi(cap * _cfg.density * _cfg.local_density * factor))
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
		if ((car.crashed or car.parked) and cars.size() > cap) or (not car.interacted and (reducing or (_cfg.recycle and distance > _cfg.distance + 6.))):
			farthest.append(car)
	# Steady traffic only needs to remove departures, in any order.
	if reducing:
		farthest.sort_custom(func(a, b): return a.pose.origin.distance_squared_to(_center) > b.pose.origin.distance_squared_to(_center))
	var camera := get_viewport().get_camera_3d()
	for car in farthest:
		var distance := car.pose.origin.distance_to(_center)
		# Hard cap changes are immediate. Normal depletion waits for a distant,
		# off-camera car, or one already outside the display radius.
		if cars.size() > cap or (not car.interacted and _cfg.recycle and (distance > _cfg.distance + 6. or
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


func _spawn(center: Vector3, dispatch := false) -> bool:
	if _sample_center.distance_to(center) > 18.:
		_collect(center)
	var camera := get_viewport().get_camera_3d()
	var model: int = police.SALOON if dispatch else Visuals.MIX[rng.randi_range(0, Visuals.MIX.size()-1)]
	var half := visuals.lengths[model] * .5
	for attempt in mini(_candidates.size(), 28):
		var slot: Array = _candidates[rng.randi_range(0, _candidates.size()-1)]
		var t: Track = slot[0]
		if t.clearance < 2.*half + .5:
			continue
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
		var car := _place_car(t, s, model)
		car.personality = rng.rand_weighted(_taxi_weights if model == 3 else _weights) if _cfg.personality else 0
		car.variation = rng.randf_range(.96, 1.04) if _cfg.personality else 1.
		car.speed = minf(12., t.limit) * rng.randf_range(.5, .85)
		police.on_spawn(car, dispatch)
		return true
	return false


func _place_car(t: Track, s: float, model: int) -> Car:
	var car: Car = Car.new() if pool.is_empty() else pool.pop_back()
	car.wheel_travel = 0.
	car.steer = 0.
	car.model = model
	car.half = visuals.lengths[model] * .5
	car.track = t
	car.s = s
	car.speed = 0.
	car.personality = 0
	car.variation = 1.
	car.lateral = 0.
	car.cooldown = 0.
	car.pose = t.pose(s)
	car.previous = car.pose
	car.rendered = car.pose
	car.elapsed = 0.
	car.interval = 0.
	var distance := car.pose.origin.distance_to(_center)
	car.lod = 0 if not _cfg.lod or distance <= _cfg.near else (1 if distance <= _cfg.mid else 2)
	_insert(car, t)
	cars.append(car)
	return car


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
	for id in car.path:
		if routes.lanes[id].clearance < car.half*2. + .5:
			for dest in _exits[start]:
				if routes.lanes[dest].clearance >= car.half*2. + .5:
					car.path = PackedInt64Array([start, dest])
					break
			break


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
	if not lead:
		return a * free
	var closing := car.speed - lead.speed
	if _cfg.ttc_enabled and closing > 0. and gap <= closing * _cfg.ttc:
		return -_cfg.emergency
	if not _cfg.follow:
		return a * free
	var dynamic_gap: float = car.speed * (_cfg.headway * style[1] + closing / (2. * sqrt(a * _cfg.brake)))
	var safe: float = _cfg.gap * style[2] + maxf(0., dynamic_gap)
	return a * (free - pow(safe / maxf(.1, gap), 2.))


func _desired(car: Car, track: Track) -> float:
	if car.pursuing:
		return track.limit * _cfg.speed_scale * _cfg.pursuit_speed
	return track.limit * _cfg.speed_scale * STYLES[car.personality][0] * car.variation


func _try_change(car: Car, lead: Car, current: float, bypass := false, right_only := false) -> void:
	var t := car.track
	if not _cfg.change or car.cooldown > 0. or car.changing or car.reserved or t.target >= 0 or car.s < 10.:
		return
	if t.length - car.s < 12. + CHANGE_TIME * (car.speed if bypass else _desired(car, t)):
		return
	if not bypass and lead.speed >= _desired(car, t) * .9:
		return
	var lane: Dictionary = graph.lanes[t.lane]
	for id in ([lane.right] if right_only else [lane.left, lane.right]):
		if id < 0 or routes.lanes[id].clearance < 2.*car.half + .5:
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
		if bypass or gain - .3 * cost > STYLES[car.personality][4]:
			car.changing = dest
			car.lateral = 0.
			_insert(car, dest)
			return


func _detour(car: Car, reclaim := false) -> bool:
	if reclaim:
		if car.interacted or car.reserved or _on_screen(get_viewport().get_camera_3d(), car.pose.origin):
			return false
		_release(car)
		return true
	var t := car.track
	if t.target >= 0 or car.reserved or car.changing or car.path.size() < 2:
		return false
	for id in _exits[t.lane]:
		if id == car.path[1] or routes.lanes[id].clearance < car.half*2. + .5:
			continue
		var turn: Track = routes.turns[Vector2i(t.lane, id)]
		if not junctions.blocker(car, turn):
			car.path = PackedInt64Array([t.lane, id])
			car.waiting = 0.
			return true
	return false


func _ped_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / 32.), floori(p.z / 32.))


func _index_people() -> void:
	_ped_cells.clear()
	for agent in _game.npc_spawner.agents:
		if agent.visible and not agent.swimmer:
			_ped_cells.get_or_add(_ped_cell(agent.global_position), []).append(agent)


# Project onto the current lane tangent. A moving pedestrian can enter the
# swept width before the car reaches them. Ignore overpasses and receding feet.
func _hazard(car: Car, p: Vector3, velocity: Vector3, radius: float) -> Vector2:
	var diff := p - car.pose.origin
	if absf(diff.y) > 2.5:
		return Vector2(INF, INF)
	var forward := -car.pose.basis.z
	var along := diff.dot(forward)
	if along <= 0.:
		return Vector2(INF, INF)
	var gap := maxf(0., along - car.half - radius)
	var closing := car.speed - velocity.dot(forward)
	var ttc := gap / closing if closing > .01 else INF
	var side := diff.dot(car.pose.basis.x)
	var width := 1.05 + radius
	if absf(side) <= width or (ttc <= _cfg.ttc and absf(side + velocity.dot(car.pose.basis.x)*ttc) <= width):
		return Vector2(gap, ttc)
	return Vector2(INF, INF)


func _people_gap(car: Car, dt: float, lead_gap: float) -> float:
	var hit := _hazard(car, _center, _velocity, _player_radius)
	var gap := hit.x
	if gap < minf(lead_gap, 5.) and car.speed < .5:
		car.player_wait += dt
		if _cfg.horn and not car.honked and car.player_wait >= _cfg.horn_wait:
			car.honked = true
			horn_requested.emit(car.pose.origin)
		if not car.detoured and car.player_wait >= _cfg.detour_wait:
			_try_change(car, null, 0., true)
			car.detoured = car.changing != null or _detour(car)
	else:
		car.player_wait = 0.
		car.honked = false
		car.detoured = false
	# With a physical car, brake at the configured maximum. A sudden step
	# into the bumper can still reach the swept hit test this frame.
	if not car.cruiser and car.body and _cfg.player_hits and not _game.vehicle_system.occupied and car.speed >= 2. and gap < car.speed * dt + .32:
		car.emergency = true
		gap = INF
	if not _cfg.ttc_enabled and not car.cruiser:
		return gap
	car.emergency = car.emergency or hit.y <= _cfg.ttc
	var cell := _ped_cell(car.pose.origin)
	for x in range(cell.x-1, cell.x+2):
		for z in range(cell.y-1, cell.y+2):
			var key := Vector2i(x,z)
			if not _ped_cells.has(key):
				continue
			for agent in _ped_cells[key]:
				if not is_instance_valid(agent) or not agent.visible:
					continue
				hit = _hazard(car, agent.global_position, agent.velocity, .4)
				if car.cruiser or hit.y <= _cfg.ttc or hit.x <= _cfg.gap:
					if car.cruiser or not (car.body and _cfg.npc_hits and _game.npc_spawner.vehicle_hits and car.speed >= 2. and hit.x < car.speed * dt + .32):
						gap = minf(gap, hit.x)
					car.emergency = car.emergency or hit.y <= _cfg.ttc
	return gap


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
	car.emergency = _cfg.ttc_enabled and lead != null and car.speed > lead.speed and gap <= (car.speed-lead.speed)*_cfg.ttc
	car.cooldown -= dt
	if car.yielding:
		_try_change(car, null, accel, true, true)
		if not car.changing:
			accel = minf(accel, maxf(-_cfg.brake, (desired*.5-car.speed)/dt))
	elif lead and (lead.crashed or lead.parked):
		car.obstacle_wait += dt
		if _cfg.horn and car.obstacle_wait >= _cfg.horn_wait and car.obstacle_wait - dt < _cfg.horn_wait:
			horn_requested.emit(car.pose.origin)
		if lead.track == t:
			_try_change(car, lead, accel, true)
		elif _detour(car):
			next = _next(car)
	else:
		car.obstacle_wait = 0.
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
	var stop := junctions.walk_gap(car, t, -car.s)
	if car.cruiser:
		stop = minf(stop, minf(car.destination - car.s, police.vehicle_gap(car)))
	var remaining := t.length - car.s
	if next:
		stop = minf(stop, junctions.walk_gap(car, next, remaining))
	if _cfg.ttc_enabled and car.speed > 0. and stop <= car.speed * _cfg.ttc:
		car.emergency = true
	if car.cruiser or car.pose.origin.distance_squared_to(_center) <= _cfg.near * _cfg.near:
		stop = minf(stop, _people_gap(car, dt, gap))
		next = _next(car)
	elif car.player_wait > 0.:
		car.player_wait = 0.
		car.honked = false
		car.detoured = false
	if next and next.target >= 0 and _cfg.junctions and car.reserved == next and remaining >= car.half:
		if junctions.blocker(car, next) or junctions.crossing_blocked(car, next) \
				or not junctions.permits(next, car.speed, remaining-car.half, car.stopped):
			junctions.release(car)
			car.denied = true
	# Leave the standstill gap after a pedestrian/player emergency stop.
	# Releasing the brake at zero closing speed would produce repeated
	# accelerate/brake pulses all the way up to the pedestrian.
	if stop <= _cfg.gap:
		accel = minf(accel, -car.speed/dt)
	if not next or car.changing:
		stop = minf(stop, remaining - car.half)
	elif next.target >= 0 and _cfg.junctions and car.reserved != next:
		# Hard limit even between arbitration ticks or on a far-LOD step.
		gap = minf(gap, remaining - car.half)
		if car.denied:
			stop = minf(stop, remaining - car.half)
	if stop < INF:
		gap = minf(gap, stop)
		var target := sqrt(2.*_cfg.brake*maxf(0., stop-.3))
		accel = minf(accel, (target-car.speed) / dt)
	if car.emergency:
		accel = -_cfg.emergency
	# Even at 2 Hz, never take a step through the leader's current rear bumper.
	var speed := maxf(0., car.speed + maxf(-_cfg.emergency, accel) * dt)
	var previous_speed := car.speed
	car.speed = minf(speed, maxf(0., gap - .3) / dt)
	var deceleration := (previous_speed - car.speed) / dt
	if not car.braking and deceleration >= 5. and previous_speed > 4.:
		sounds.effect("squeal", car.pose.origin)
	car.braking = deceleration > .65 or car.speed < .15
	car.from_s = car.s
	car.from_track = null if car.changing else t
	car.s += car.speed * dt
	if car.changing:
		car.destination = INF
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
			car.stopped = 0.
			car.waiting = 0.
			car.intent = null
			car.denied = false
		_insert(car, next)
	car.previous = car.pose
	car.pose = car.track.pose(car.s)
	if car.changing:
		var side := car.changing.pose(car.at(car.changing))
		car.pose = car.pose.interpolate_with(side, smoothstep(0., 1., car.lateral))


func _process(delta: float) -> void:
	if _game._busy:
		return
	var count := int(_cfg.far_count) if _cfg.spawn else 0
	var moved := far.tick(minf(delta, .1), routes, _exits, count, _cfg.speed_scale)
	if _map_view and _map_view.is_open:
		if _cfg.map_markers:
			_map_view.show_traffic(far.agents, cars, _center, 0. if _preview else _cfg.distance, moved)
		else:
			_map_view.hide_traffic()
	if _preview:
		return
	var occupied: Node3D = _game.vehicle_system.occupied
	_center = occupied.global_position if occupied else _game._player.global_position
	var velocity: Vector3 = occupied.linear_velocity if occupied is RigidBody3D else Vector3.ZERO
	_velocity = velocity if occupied else _game._player.velocity
	_player_radius = 1.8 if occupied else .4
	var dt := minf(delta, .1)
	junctions.time += dt
	_control_elapsed += dt
	if _control_elapsed >= .09999:
		_index_people()
		junctions.arbitrate(cars, _control_elapsed, _detour)
		_control_elapsed = 0.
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
	for i in range(cars.size()-1, -1, -1):
		var car := cars[i]
		if car.crashed:
			var overdue: float = junctions.time - car.crash_time - _cfg.accident_time
			if not _cfg.accidents or (_cfg.recover and overdue >= 0. and (overdue >= 5. or
					not _on_screen(get_viewport().get_camera_3d(), car.pose.origin))):
				_release(car)
	police.update(dt)
	for car in cars:
		if car.crashed or car.parked:
			continue
		if car.path.size() < 2 and not car.pursuing and routes.remaining > 0:
			_plan(car)
		car.elapsed += dt
		while car.elapsed >= car.interval:
			var hz: float = _cfg.near_hz if car.lod == 0 else (_cfg.mid_hz if car.lod == 1 else _cfg.far_hz)
			car.elapsed -= car.interval
			car.interval = 1. / hz
			_advance(car, car.interval)
		if _cfg.wheel_rotation and car.lod <= 1:
			car.roll(dt)
		car.interpolate(dt)
	_draw_cars()


func _draw_cars() -> void:
	var near := []
	var others := []
	var level: float = light_level.call() if _cfg.auto_lights and light_level.is_valid() else 0.
	lights.begin(level)
	for car in cars:
		car.distance_sq = car.display().origin.distance_squared_to(_center)
		if car.distance_sq <= _cfg.distance * _cfg.distance:
			if car.distance_sq < _cfg.near * _cfg.near:
				near.append(car)
			else:
				others.append(car)
	near.sort_custom(func(a, b): return a.distance_sq < b.distance_sq)
	for i in near.size():
		_submit(near[i], _cfg.drivers and i < _cfg.driver_cap)
	# Fill spare driver slots in distance order without expanding the audio/light list.
	var spare := int(_cfg.driver_cap) - near.size() if _cfg.drivers else 0
	if spare > 0:
		others.sort_custom(func(a, b): return a.distance_sq < b.distance_sq)
	for i in others.size():
		_submit(others[i], i < spare)
	lights.finish(near, _game.vehicle_system.occupied)
	sounds.update(near)
	visuals.flush()


func _submit(car: Car, driver: bool) -> void:
	var xf := car.display()
	var detailed: bool = car.distance_sq <= _cfg.mid * _cfg.mid
	var variant := (car.get_instance_id() & 1) if detailed and _cfg.npc_drivers else -1
	visuals.submit(car.model, xf, driver and not car.parked, variant,
			detailed and _cfg.wheel_rotation, car.wheel_travel, car.steer)
	if car.cruiser:
		visuals.police_car(xf, visuals.models[car.model].dimensions_m.height,
			_cfg.beacons and (car.pursuing or car.parked), junctions.time, car.barrier_width)
	if car.barrier:
		return # The obstacle length includes the barricade. Use only the roof bar.
	lights.submit(car, xf, visuals.models[car.model].dimensions_m.width)


func _drop_body(car: Car) -> void:
	if not car.body:
		return
	_physical.erase(car)
	car.body.filters(false, false)
	car.body.queue_free()
	car.body = null


func _physics_process(delta: float) -> void:
	if _game._busy:
		return
	_player_cooldown -= delta
	var occupied: Node3D = _game.vehicle_system.occupied
	var center: Vector3 = occupied.global_position if occupied else _game._player.global_position
	var velocity: Vector3 = occupied.linear_velocity if occupied is RigidBody3D else _game._player.velocity
	_nearby.clear()
	var candidates: Array[Car] = []
	var radius := minf(_cfg.physics_radius, _cfg.near)
	for car in cars:
		var d := car.pose.origin - center
		if d.length_squared() > _cfg.near * _cfg.near:
			car.last_sweep = Vector3.INF
			continue
		_nearby.append(car)
		if car.barrier:
			continue
		if not (_cfg.collisions or _cfg.peer_hits) or d.length_squared() > radius * radius:
			continue
		# Rank by closest approach in the next half second. A crossing car
		# in the player's path outranks a closer car moving away.
		var relative := -car.pose.basis.z * car.speed - velocity
		var t := clampf(-d.dot(relative) / maxf(.01, relative.length_squared()), 0., .5)
		car.risk = (d + relative*t).length() + t*4. - car.half - (1. if car.body else 0.)
		candidates.append(car)
	if candidates.size() > int(_cfg.physics_cap):
		candidates.sort_custom(func(a, b): return a.risk < b.risk)
		candidates.resize(int(_cfg.physics_cap))
	for car: Car in _physical.duplicate():
		var body := car.body
		if body.impact:
			body.impact = false
			sounds.effect("impact", car.pose.origin)
			_crash(car)
		if car.crashed and not body.freeze:
			# Shift the blocking distance with the sliding wreck. Preserve
			# the lane ordering even after a high-speed rear impact.
			var slide := body.global_position - car.pose.origin
			var lane := car.track
			var index := lane.cars.find(car)
			var low: float = lane.cars[index-1].at(lane) if index > 0 else 0.
			var high: float = lane.cars[index+1].at(lane) if index+1 < lane.cars.size() else lane.length
			car.s = clampf(car.s - slide.dot(lane.pose(car.s).basis.z), low, high)
			car.pose = body.global_transform
			if junctions.time - car.crash_time > .95 or not _cfg.spin:
				body.freeze = true
				body.linear_velocity = Vector3.ZERO
				body.angular_velocity = Vector3.ZERO
		if car not in candidates:
			_drop_body(car)
	for car in candidates:
		if not car.body:
			car.body = Body.new()
			car.body.setup(visuals.models[car.model], car.display())
			car.body.freeze = car.crashed
			add_child(car.body)
			_physical.append(car)
		car.body.filters(_cfg.collisions, _cfg.peer_hits)
		if not car.crashed:
			var xf := car.display()
			car.body.follow(xf, -xf.basis.z * car.speed)


func _crash(car: Car) -> void:
	if car.crashed or not _cfg.accidents:
		return
	car.pose = car.display()
	if car.cruiser:
		police.retire(car)
	car.crashed = true
	car.interacted = true
	car.crash_time = junctions.time
	car.speed = 0.
	car.track.accidents += 1
	routes.cache.clear()
	# A crashed car stays in the ordered lane list. Keep its reservation if
	# it is already inside the crossing, never grant a new approach to it.
	if car.track.target < 0 and car.s >= car.half:
		junctions.release(car)
	if car.body:
		var body := car.body
		var outgoing := body.incoming.lerp(body.linear_velocity, _cfg.impulse)
		body.linear_velocity = outgoing.slide(Vector3.UP).limit_length(9.)
		body.angular_velocity = body.angular_velocity.limit_length(2.) if _cfg.spin else Vector3.ZERO
		car.pose = body.global_transform
	car.previous = car.pose


func sweep_people(delta: float, sense: bool) -> void:
	var sp: Node = _game.npc_spawner
	var player: CharacterBody3D = _game._player
	for car in _nearby:
		if car.crashed:
			continue
		var xf := car.display()
		var velocity := -xf.basis.z * car.speed
		var travel := xf.origin - car.last_sweep
		if not travel.is_finite() or travel.length() > car.speed * delta * 2. + 1.:
			travel = velocity * delta
		car.last_sweep = xf.origin
		if car.speed < .1:
			continue
		var size: Dictionary = visuals.models[car.model].dimensions_m
		var half := Vector3(size.width * .5, size.height * .5, car.half)
		var hit := false
		if _cfg.player_hits and _player_cooldown <= 0. and not _game.vehicle_system.occupied:
			var extent := half + Vector3(.32, .88, .32)
			var bounds := AABB(Vector3.UP * half.y - extent, extent * 2.)
			if sp.swept_hit(bounds, xf.basis.transposed(), player.global_position - xf.origin, travel):
				var speed := (velocity - player.velocity).slide(Vector3.UP).length()
				if speed >= 2.:
					_player_cooldown = 1.25
					hit = true
					var amount: float = sp.Agent.vehicle_damage(speed) * _cfg.damage
					if player.apply_damage(amount, {"kind":"vehicle", "dir":velocity.normalized()}) > 0.:
						player.velocity += velocity.limit_length(8.) * .75
		if not _ped_cells.is_empty() and ((_cfg.npc_hits and sp.vehicle_hits) or (sense and sp.vehicle_dodge)):
			var people := []
			var cell := _ped_cell(xf.origin)
			for x in range(cell.x-1, cell.x+2):
				for z in range(cell.y-1, cell.y+2):
					var key := Vector2i(x,z)
					if _ped_cells.has(key):
						people.append_array(_ped_cells[key])
			var scale: float = sp.vehicle_damage_scale * _cfg.damage if _cfg.npc_hits else 0.
			var rid := car.body.get_rid() if car.body else RID()
			if sp.vehicle_sweep(people, xf, velocity, travel, half, sense, rid, scale, car.body if car.body else self):
				hit = true
		if hit:
			_crash(car)


func _can_take(car: Car, p: Vector3) -> float:
	if car.parked or not _cfg.enter or not _cfg.carjack or car.speed > _cfg.takeover_speed:
		return INF
	if car.crashed and car.body and car.body.linear_velocity.length() > _cfg.takeover_speed:
		return INF
	var entry := visuals.models[car.model]
	if entry.controller_type != "car_controller":
		return INF
	var xf := car.display()
	var door := xf * Vector3(-entry.dimensions_m.width*.5, 0., Visuals.EYES[entry.id].z)
	return p.distance_squared_to(door) if absf(p.y-door.y) < 2. else INF


func offer(p: Vector3, best: float) -> bool:
	_offer = null
	if not is_processing():
		return false
	best = minf(best, 3. * 3.)
	for car in _nearby:
		var distance := _can_take(car, p)
		if distance < best:
			best = distance
			_offer = car
	return _offer != null


func _blocked(p: Vector3) -> bool:
	for car in _nearby:
		var local := car.display().affine_inverse() * p
		if absf(local.y) < 2. and absf(local.z) < car.half + .4 and absf(local.x) < visuals.models[car.model].dimensions_m.width*.5 + .4:
			return true
	return false


func takeover(p: Vector3) -> Dictionary:
	var car := _offer
	if not car or not is_processing() or _can_take(car, p) >= 9.:
		return {}
	var entry := visuals.models[car.model]
	var xf := car.display()
	if not _game.npc_spawner.eject_driver(xf, entry.dimensions_m.width*.5, Visuals.EYES[entry.id].z, _cfg.flee, _blocked):
		return {}
	var velocity := car.body.linear_velocity if car.crashed and car.body else -xf.basis.z * car.speed
	var spec := {"entry":entry, "pose":xf, "velocity":velocity}
	if _cfg.report_theft:
		_game.npc_spawner.police.report(xf.origin, 1)
	_release(car)
	_draw_cars()
	return spec
