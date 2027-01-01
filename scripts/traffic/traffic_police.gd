extends RefCounted
## Dispatch owns assignments only. All cruisers use the traffic lane, population,
## collision and drawing budgets. The wanted circle owns all sighting data.
const Track = preload("traffic_routes.gd").Track
const Wanted = preload("res://scripts/npc/npc_police.gd")
const SALOON := 1
var t: Node
var wanted: Wanted
var cfg: Dictionary
var units := []
var blocks := []
var strength := 0
var _dispatch_in := 0.
var _yield_in := 0.
var _retry_block := 0.
var _next_unit := 0


func setup(traffic: Node, police: Wanted) -> void:
	t = traffic
	cfg = t._cfg
	wanted = police
	wanted.cleared.connect(clear)


func configure(key: String) -> void:
	if not cfg.pursue:
		clear()
	elif not cfg.roadblocks or key in ["traffic_block_gap", "traffic_block_distance"]:
		_clear_blocks()
	for car in blocks:
		_filter(car.barrier)
	_dispatch_in = 0.


func _clear_blocks() -> void:
	while not blocks.is_empty():
		t._release(blocks.back())
	_retry_block = 0.


func clear() -> void:
	_clear_blocks()
	for car in units.duplicate():
		if car.parked:
			t._release(car)
		else:
			_stand_down(car)
			if not cfg.patrol or not wanted.enabled:
				retire(car)
	if strength > 0:
		for car in t.cars:
			car.yielding = false
	strength = 0
	_dispatch_in = 0.
	_yield_in = 0.


func _stand_down(car) -> void:
	if car.pursuing:
		# Complete a committed turn, discard the rest of the pursuit route.
		car.path = car.path.slice(0,2) if car.track.target >= 0 or car.reserved else PackedInt64Array()
	car.destination = INF
	car.pursuing = false


func retire(car) -> void:
	_stand_down(car)
	units.erase(car)
	car.cruiser = false
	if car.parked:
		car.track.accidents -= 1
		t.routes.cache.clear()
		car.parked = false
		car.interacted = false
	if car.barrier:
		blocks.erase(car)
		car.barrier.collision_layer = 0
		car.barrier.collision_mask = 0
		car.barrier.queue_free()
		car.barrier = null
		car.barrier_width = 0.


func _patrol_cap() -> int:
	return 1 + int(cfg.cap >= 40.) if cfg.patrol and wanted.enabled else 0


func on_spawn(car, dispatch := false) -> void:
	if dispatch or (car.model == SALOON and units.size() < _patrol_cap()):
		car.cruiser = true
		units.append(car)


func sees_player() -> bool:
	if units.is_empty() or not t.is_processing():
		return false
	var sp: Node = wanted.sp
	var vehicle := sp.vehicle_system.occupied as CollisionObject3D
	var target: Vector3 = vehicle.global_position + Vector3.UP*.8 if vehicle else sp._player.global_position + Vector3.UP*1.15
	var exclude := vehicle.get_rid() if vehicle else RID()
	for car in units:
		if car.parked:
			continue
		var xf: Transform3D = car.display()
		if sp.vision.can_see(sp.get_world_3d().direct_space_state, xf.origin + Vector3.UP*1.25, -xf.basis.z, target, exclude):
			return true
	return false


func update(dt: float) -> void:
	if not wanted.enabled or wanted.remaining <= 0. or not cfg.pursue:
		if strength > 0 or (not wanted.enabled and not units.is_empty()):
			clear()
	elif strength == 0:
		_dispatch_in = 0.
	_dispatch_in -= dt
	_retry_block -= dt
	if _dispatch_in <= 0.:
		_dispatch_in = .5
		_dispatch()
	if strength > 0:
		_yield_in -= dt
		if _yield_in <= 0.:
			_yield_in = .2
			_yield_traffic()


func _dispatch() -> void:
	if wanted.enabled and wanted.remaining > 0. and cfg.pursue:
		strength = clampi(maxi(1, wanted.severity) + floori(wanted.elapsed / cfg.backup_time), 1, 4)
	var count := 0
	if strength > 0:
		count = int(cfg.pursuers) if strength >= 2 and cfg.backup else 1
		units.sort_custom(func(a,b): return a.pose.origin.distance_squared_to(wanted.center) < b.pose.origin.distance_squared_to(wanted.center))
	var limit := maxi(_patrol_cap(), count)
	while units.size() > limit:
		var last = units.back()
		if last.parked:
			t._release(last)
		else:
			retire(last)
	# When patrol is disabled, dispatch an off-camera saloon from the live fleet.
	if units.size() < limit:
		var camera: Camera3D = t.get_viewport().get_camera_3d()
		for car in t.cars:
			if car.model != SALOON or car.cruiser or car.crashed or t._on_screen(camera, car.pose.origin):
				continue
			car.cruiser = true
			units.append(car)
			if units.size() >= limit:
				break
	if strength == 0:
		return
	if units.size() < count and cfg.spawn and t.cars.size() < t._target:
		t._spawn(t._center, true)
	var sight := _project()
	# Round robin even when the shared A* budget is only one path per frame.
	for n in units.size():
		var i := (n + _next_unit) % units.size()
		var car = units[i]
		if car.parked:
			continue
		if i >= count:
			_stand_down(car)
			continue
		car.pursuing = true
		if not sight.is_empty():
			_route(car, sight, i > 0)
		else:
			car.destination = INF
			if car.path.size() < 2 and t.routes.remaining > 0:
				t._plan(car)
		if wanted.on_foot and cfg.dismount and car.speed < .3 and car.pose.origin.distance_to(wanted.center) < 18.:
			_dismount(car)
	_next_unit += 1
	var allowed := int(cfg.block_cap) if strength >= 3 and cfg.roadblocks else 0
	while blocks.size() > allowed:
		t._release(blocks.back())
	if blocks.size() < allowed and _retry_block <= 0. and not sight.is_empty():
		_retry_block = 2.
		_roadblock(sight)


# Project the last report onto a directed lane. Heading breaks ties between
# opposing directions. No player transform is consulted by route prediction.
func _project() -> Dictionary:
	var best := INF
	var result := {}
	for id in t.graph.nearby(wanted.center, 48.):
		var lane: Track = t.routes.lanes[id]
		if lane.clearance < 5.21:
			continue
		for i in range(1, lane.points.size()):
			var a := lane.points[i-1]
			var b := lane.points[i]
			var point := Geometry3D.get_closest_point_to_segment(wanted.center, a, b)
			var score := point.distance_to(wanted.center) - wanted.heading.dot((b-a).normalized())*6.
			if score < best:
				best = score
				result = {"lane":id, "s":lane.distances[i-1] + point.distance_to(a)}
	return result


func _forward(id: int) -> int:
	var from: Track = t.routes.lanes[id]
	var direction := -from.pose(from.length).basis.z
	var best := -1
	var score := .6
	for next in t._exits[id]:
		var lane: Track = t.routes.lanes[next]
		var dot := direction.dot(-lane.pose(0.).basis.z)
		if dot > score and lane.clearance >= 5.21:
			score = dot
			best = next
	return best


func _route(car, sight: Dictionary, intercept: bool) -> void:
	var lane: Track = car.track
	if lane.target >= 0 or car.reserved or car.changing:
		return
	var goal: int = sight.lane
	var s: float = sight.s
	if intercept and not wanted.on_foot:
		var ahead := _forward(goal)
		if ahead >= 0:
			goal = ahead
			s = 9.
	car.destination = INF
	var start := lane.lane
	if start == goal or (t.graph.lanes[goal].road == t.graph.lanes[start].road and
			t.graph.lanes[goal].start == t.graph.lanes[start].start):
		if car.s <= s + 12.:
			car.destination = maxf(car.s, s - 5.)
			car.path = PackedInt64Array()
			return
		# Already past the sighting. Loop back legally via an outgoing edge.
		for next in t._exits[start]:
			if t.routes.lanes[next].clearance >= car.half*2. + .5:
				start = next
				break
	if t.routes.remaining <= 0:
		return
	var path: PackedInt64Array = t.routes.route(start, goal, true)
	if path.is_empty():
		return
	if start != lane.lane:
		path = path.duplicate()
		path.insert(0,lane.lane)
	if path.size() < 2:
		car.path = PackedInt64Array()
		return
	for id in path:
		if t.routes.lanes[id].clearance < car.half*2. + .5:
			return
	car.path = path


func _yield_traffic() -> void:
	for car in t.cars:
		car.yielding = false
		if not cfg.yield_police or not cfg.beacons or car.cruiser or car.crashed:
			continue
		for unit in units:
			if not unit.pursuing or unit.parked:
				continue
			var offset: Vector3 = car.pose.origin - unit.pose.origin
			if offset.length_squared() > 35.*35. or absf(offset.y) > 2.5:
				continue
			if offset.dot(-unit.pose.basis.z) > 0. and absf(offset.dot(unit.pose.basis.x)) < 2.3 and car.pose.basis.z.dot(unit.pose.basis.z) > .75:
				car.yielding = true
				break


func vehicle_gap(car) -> float:
	# Parked fleet cars have no lane reservation. Check their projected hull,
	# including the occupied car even when a cruiser has no near physics slot.
	var gap := INF
	# The normal queue already guards leaders. Protect crossing movements
	# even with arbitration disabled, and off-lane wrecks after a slide.
	if not cfg.junctions or car.track.target >= 0 or car.changing:
		for other in t.cars:
			if other == car or other.track == car.track:
				continue
			var d: Vector3 = other.pose.origin - car.pose.origin
			if absf(d.y) > 2.5 or d.length_squared() > 18.*18.:
				continue
			var width: float = t.visuals.models[other.model].dimensions_m.width
			gap = minf(gap, _hull_gap(car, d, other.pose.basis.z, width, other.half))
	for other in t._game.vehicle_system.vehicles:
		if not is_instance_valid(other) or not other is CarController or not other.is_visible_in_tree():
			continue
		var offset: Vector3 = other.global_position - car.pose.origin
		if absf(offset.y) > 2.5 or offset.length_squared() > 40.*40.:
			continue
		var size: Dictionary = other.fleet_entry.get("dimensions_m", {"width":2., "length":4.8})
		gap = minf(gap, _hull_gap(car, offset, other.global_basis.z, size.width, size.length*.5))
	return gap


func _hull_gap(car, offset: Vector3, axis: Vector3, width: float, half: float) -> float:
	var along := offset.dot(-car.pose.basis.z)
	if along <= 0.:
		return INF
	var across := absf(car.pose.basis.x.dot(axis))
	var aligned := absf(car.pose.basis.z.dot(axis))
	if absf(offset.dot(car.pose.basis.x)) >= 1.05 + aligned*width*.5 + across*half:
		return INF
	return along - car.half - aligned*half - across*width*.5


func _park(car) -> void:
	car.speed = 0.
	car.parked = true
	car.interacted = true
	car.track.accidents += 1
	t.routes.cache.clear()


func _dismount(car) -> void:
	var sp: Node = wanted.sp
	if not sp.auto_enabled or not wanted.core_options.get("police_reinforce",true) or wanted.count_officers() >= wanted.cap:
		return
	if car.changing or car.reserved or car.track.target >= 0 or car.s < 6. or car.track.length-car.s < 6.:
		return
	var count := 0
	for agent in sp.agents:
		if not agent.manual and not agent.recruited:
			count += 1
	if count >= sp.population_cap:
		return
	for side in [1.,-1.]:
		var point: Vector3 = car.pose * Vector3(side*1.9,0.,0.)
		var id: int = sp.graph.nearest_node(point, 20.)
		if id >= 0 and not t._blocked(point) and sp._place(sp.sample_sex(), point, id, "police", false).ok:
			sp.agents.back().reinforcement = true
			_park(car)
			return


func _roadblock(sight: Dictionary) -> void:
	# Walk straight connectors only. Search outwards from the requested
	# distance within the 80–180 m window, reserving the left lane.
	var id: int = sight.lane
	var offset: float = -sight.s
	var sites := []
	while id >= 0 and offset <= 180.:
		var lane: Track = t.routes.lanes[id]
		var left: int = t.graph.lanes[id].left
		var closed := left if left >= 0 else id
		var info: Dictionary = t.graph.lanes[closed]
		var track: Track = t.routes.lanes[closed]
		if info.right >= 0 and not "bridge" in info.flags and track.clearance >= 5.21:
			var low := maxf(12.,80.-offset)
			var high := minf(track.length-12.,180.-offset)
			if high >= low:
				var target := clampf(cfg.block_distance-offset,low,high)
				for s in [target,low,high]:
					sites.append([absf(offset+s-cfg.block_distance), track, s])
		var next := _forward(id)
		if next < 0:
			break
		offset += lane.length + t.routes.turns[Vector2i(id,next)].length
		id = next
	sites.sort_custom(func(a,b): return a[0] < b[0])
	for site in sites:
		if _place_block(site[1],site[2]):
			return


func _place_block(track: Track, s: float) -> bool:
	var xf := track.pose(s)
	var camera: Camera3D = t.get_viewport().get_camera_3d()
	var distance: float = xf.origin.distance_to(t._center)
	if t._on_screen(camera, xf.origin) or distance > cfg.distance or distance < cfg.min:
		return false
	for vehicle in t._game.vehicle_system.vehicles:
		if vehicle is CarController and vehicle.is_visible_in_tree() and xf.origin.distance_to(vehicle.global_position) < 12.:
			return false
	for agent in wanted.sp.agents:
		if agent.visible and xf.origin.distance_to(agent.global_position) < 7.:
			return false
	if track.pose(s-9.).basis.z.dot(track.pose(s+9.).basis.z) < .99:
		return false
	var info: Dictionary = t.graph.lanes[track.lane]
	var right: Track = t.routes.lanes[info.right]
	for lane in [track,right]:
		for stop in lane.blocked_spawns:
			if xf.origin.distance_to(stop) < 12.:
				return false
		for car in lane.cars:
			if absf(car.at(lane)-s) < car.half + maxf(9., car.speed*2.):
				return false
	for other in blocks:
		if xf.origin.distance_to(other.pose.origin) < 45.:
			return false
	if t.cars.size() >= t._target:
		var spare
		for car in t.cars:
			if not car.cruiser and not car.interacted and not car.reserved and car.pose.origin.distance_to(t._center) > cfg.near and not t._on_screen(camera,car.pose.origin):
				spare = car
				break
		if not spare:
			return false
		t._release(spare)
	var block = t._place_car(track,s,SALOON)
	block.cruiser = true
	block.barrier_width = info.width + t.graph.lanes[info.right].width - cfg.block_gap
	block.barrier = StaticBody3D.new()
	block.barrier.transform = xf
	_filter(block.barrier)
	var size: Dictionary = t.visuals.models[SALOON].dimensions_m
	_box(block.barrier, Vector3(0.,size.height*.5,0.), Vector3(size.width,size.height,size.length))
	_box(block.barrier, Vector3((block.barrier_width-info.width)*.5,.5,3.4), Vector3(block.barrier_width,1.,.25))
	t.add_child(block.barrier)
	blocks.append(block)
	_park(block)
	# Include the barrier behind the cruiser in followers' hard clearance.
	block.half = 3.65
	return true


func _filter(body: StaticBody3D) -> void:
	body.collision_layer = CarController.TRAFFIC_LAYER if cfg.collisions else 0
	body.collision_mask = CarController.CAR_LAYER if cfg.collisions else 0


func _box(body: StaticBody3D, offset: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var hull := CollisionShape3D.new()
	hull.shape = shape
	hull.position = offset
	body.add_child(hull)
