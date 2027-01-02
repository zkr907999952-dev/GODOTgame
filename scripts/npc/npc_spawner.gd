extends Node3D

const Agent = preload("res://scripts/npc/npc_agent.gd")
const PEDESTRIAN := preload("res://scenes/npc/pedestrian.tscn")
const Factory = preload("res://scripts/npc/npc_factory.gd")
const POOL_CAP := 72
const MANUAL_CAP := 12
const MAX_DENSITY := 2.0
const AI_BUDGET := 6

var social := preload("res://scripts/npc/npc_companion.gd").new(self)
var city_active := true
var graph := preload("res://scripts/npc/sidewalk_graph.gd").new()
var rng := RandomNumberGenerator.new()
var agents: Array[Agent] = []
var damage_enabled := true
var auto_enabled := true
var population_cap := 14
var _spawn_credit := 0.
var _spawn_areas := {}
var _area_counts := {}
var male_probability := 1.0/9.0
var tendencies := PackedFloat32Array([1, 1, 1, 1, 1, 1])
var _player: Node3D
var _map_view: Node
var _pool: Array[Agent] = []
var _factory := Factory.new()
var _batches := Agent.Batches.new(self, _factory)
var _capsule := CapsuleShape3D.new()
var _cursor := 0
var _cooldown := 0.0
var _ocean: Node
var core_options: Dictionary = {}
var threats_enabled := true
var crowd_enabled := true
var _weapons: Node
var _shot := Vector3.INF
var vision := preload("res://scripts/npc/npc_vision.gd").new()
var police := preload("res://scripts/npc/npc_police.gd").new(self)
var _sense_elapsed := 0.
var _sense_left := 0.
var _spread_left := 0.
var _last_motion := Vector3.ZERO


func setup(player: Node3D, map_view: Node = null) -> void:
	if is_instance_valid(_weapons):
		_weapons.shot_fired.disconnect(_on_shot)
	_player = player
	_weapons = player.get_node_or_null("Weapons") if player else null
	if _weapons:
		_weapons.shot_fired.connect(_on_shot)
	_map_view = map_view
	_capsule.radius = .35
	_capsule.height = 1.82


func set_city_active(enabled: bool) -> void:
	_shot = Vector3.INF
	_last_motion = Vector3.ZERO
	city_active = enabled and graph.load_graph()
	visible = city_active or social.count() > 0
	for child in get_children():
		if child is MultiMeshInstance3D:
			child.visible = city_active
	if not city_active:
		police.reset()
	if enabled and is_inside_tree():
		_ocean = get_tree().get_first_node_in_group("ocean_water")
	set_physics_process(visible)
	for agent in agents:
		if city_active and not agent.recruited and agent.room_return:
			agent.global_position = agent.home
			agent.room_return = false
			agent.end_reaction()
		agent.set_active((city_active and not agent.recruited) or (agent.recruited and not social.travelling))
		if not agent.swimmer:
			agent.ocean = _ocean


func set_auto_spawn(enabled: bool) -> void:
	auto_enabled = enabled
	_trim()


func set_ratio(male: float, female: float) -> void:
	if male >= 0 and female >= 0 and male + female > 0:
		male_probability = male / (male + female)


func set_cap(value: int) -> void:
	population_cap = maxi(value, 0)
	_trim()


func set_tendencies(values: PackedFloat32Array) -> void:
	if values.size() == 6:
		for i in values.size():
			tendencies[i] = maxf(0, values[i])


func sample_sex() -> String:
	return "male" if rng.randf() < male_probability else "female"


func sample_category(zone: Dictionary) -> String:
	var weights := PackedFloat32Array(zone.weights)
	var total := 0.0
	for i in weights.size():
		weights[i] *= tendencies[i]
		total += weights[i]
	if total <= 0:
		return ""
	return graph.categories[rng.rand_weighted(weights)]


func clear_all() -> void:
	police.reset()
	_sense_elapsed = 0.
	_shot = Vector3.INF
	_sense_left = 0.
	while not agents.is_empty():
		_release(agents.back())


func _release(agent: Agent) -> void:
	var index := agents.find(agent)
	if index < 0:
		return
	social.forget(agent)
	_spawn_areas.erase(agent)
	_drivers.erase(agent)
	agents.remove_at(index)
	if index < _cursor:
		_cursor -= 1
	agent.deactivate()
	if _pool.size() < POOL_CAP:
		_pool.append(agent)
	else:
		agent.queue_free()


# XZ footprints measured from city.glb AirPort_Track and Airport_Front.
# The baked graph labels both surfaces "open" across multiple districts.
const AIRSIDE := [Vector2(-1132,202), Vector2(-1061,131), Vector2(-863,329),
	Vector2(-742,469), Vector2(-803,530), Vector2(-897,509), Vector2(-1085,321)]
const TERMINAL := [Vector2(-775,379), Vector2(-864,327), Vector2(-810,273), Vector2(-740,344)]
const DENSITIES := {"apron": .04, "terminal": .7, "street": .8, "commercial": 1.3,
	"residential": .65, "beach": 1.5, "industrial": .4, "wilderness": .08}


func _airside(pos: Vector3) -> bool:
	return pos.x < -740 and pos.z > 130 and Geometry2D.is_point_in_polygon(Vector2(pos.x,pos.z), AIRSIDE)


func _area(pos: Vector3, zone: Dictionary) -> String:
	if _airside(pos):
		return "apron"
	if pos.x < -739 and pos.z > 272 and Geometry2D.is_point_in_polygon(Vector2(pos.x,pos.z), TERMINAL):
		return "terminal"
	var district := str(zone.id).get_slice("_", 0)
	return "street" if district == "normal" else district


func _density(area: String) -> float:
	var value: float = DENSITIES[area] * core_options.get("npc_density_" + area, 1.)
	if not vision.clock or not core_options.get("npc_density_time", true):
		return value
	var hour := vision.clock.seconds / 3600.
	var evening := area in ["commercial", "street", "residential", "terminal"]
	var sunset := 21. if evening else 17.
	var day := smoothstep(5., 9., hour) * (1. - smoothstep(sunset, sunset + 3., hour))
	return value * lerpf(.08 if area == "beach" else .2, 1., day)


func _area_limit(area: String) -> int:
	# A small custom global cap can still fill in a busy district.
	var limit := ceili(maxi(14, population_cap) * _density(area) / MAX_DENSITY)
	return mini(population_cap, mini(limit, 2) if area == "apron" else limit)


func _trim() -> int:
	_area_counts.clear()
	var radius := maxf(110., Agent.lod_limits(core_options).z)
	var count := 0
	for i in range(agents.size()-1, -1, -1):
		var agent := agents[i]
		if agent.manual or agent.recruited or agent.state == Agent.State.WITHDRAW:
			continue
		if _drivers.has(agent) and _drivers[agent] > 0.:
			count += 1
			continue
		if not auto_enabled or count >= population_cap or (not agent.reinforcement and agent.global_position.distance_squared_to(_player.global_position) > radius * radius):
			_release(agent)
			continue
		# Track ambient cohorts only. Leave mission police and ejected drivers alone.
		if _spawn_areas.has(agent) and not agent.reinforcement and not (agent.on_duty and police.severity > 0):
			var area: String = _spawn_areas[agent]
			var inside := _airside(agent.global_position)
			if inside:
				area = "apron"
			var used: int = _area_counts.get(area, 0)
			if (inside and agent.category != "worker") or used >= _area_limit(area):
				_release(agent)
				continue
			_area_counts[area] = used + 1
		count += 1
	return count


func _physics_process(delta: float) -> void:
	if social.travelling or not _player or (_map_view and _map_view.is_open):
		return
	if not city_active:
		social.tick(delta)
		for i in range(agents.size()-1, -1, -1):
			var a := agents[i]
			if not a.visible:
				continue
			if a.is_dead():
				social.forget(a)
				if a.corpse_tick(delta):
					_release(a)
			elif a.recruited or a.state == Agent.State.WITHDRAW:
				a.update_label(a.global_position.distance_squared_to(_player.global_position))
				a.advance_animation(delta)
				if a.think_due():
					a.think()
				a.move_tick(delta)
			else:
				a.set_active(false)
				a.global_position = a.home
				a.room_return = false
		return
	for driver in _drivers:
		_drivers[driver] -= delta
	_cooldown -= delta
	if _cooldown <= 0:
		_cooldown = .5
		if not is_instance_valid(_ocean):
			_ocean = get_tree().get_first_node_in_group("ocean_water")
		var count := _trim()
		if auto_enabled and population_cap > 0 and tendencies.count(0.0) < tendencies.size():
			_spawn_credit += .5 * float(core_options.get("npc_spawn_rate", 1.))
			if _spawn_credit >= .99999:
				_spawn_credit = maxf(0., _spawn_credit - 1.)
				if (not core_options.get("npc_swim", true) or not _try_swimmer(count)) and count < population_cap:
					_try_auto()
		if core_options.get("npc_chat", true):
			_try_chat()
	_tick_agents(delta, _player.global_position)


var vehicle_system: VehicleSystem
var traffic: Node
var _dodge_choices := {}
var _drivers := {}
var vehicle_hits := true
var vehicle_dodge := true
var vehicle_damage_scale := 1.0
var dodge_min_speed := 4.0
var dodge_prediction_time := 1.5
var _last_car: CarController
var _last_position := Vector3.ZERO


func _sees_car(a: Agent, car: CarController) -> bool:
	return _sees_vehicle(a, car.global_position, car.get_rid())


func _sees_vehicle(a: Agent, pos: Vector3, exclude: RID) -> bool:
	var space := get_world_3d().direct_space_state
	var eye := a.global_position + Vector3.UP * 1.5
	var target := pos + Vector3.UP * .8
	if not vision.enabled:
		var offset := (a.global_position - pos).slide(Vector3.UP)
		if a.global_basis.z.dot(offset.normalized()) < -.25:
			return false
		return vision.clear_sight(space, eye, target, exclude)
	return vision.can_see(space, eye, -a.global_basis.z, target, exclude)


func _vehicle_tick(delta: float, sense: bool) -> void:
	_dodge_choices.clear()
	var car := vehicle_system.occupied as CarController if vehicle_system else null
	if car and car.visuals and (vehicle_hits or vehicle_dodge):
		var v := car.linear_velocity
		var pos := car.global_position
		var travel := pos - _last_position
		# Don't sweep across a teleport or a change of driver.
		if car != _last_car or travel.length() > v.length() * delta * 2. + 1.:
			travel = v * delta
		_last_car = car
		_last_position = pos
		var rig := car.visuals
		vehicle_sweep(agents, car.global_transform, v, travel, Vector3(rig.half_w, rig.height*.5, rig.half_l),
				sense, car.get_rid(), vehicle_damage_scale)
	else:
		_last_car = null
	if traffic and traffic.is_processing():
		traffic.sweep_people(delta, sense)
	for agent: Agent in _dodge_choices:
		if agent.can_dodge() and not agent.is_dead():
			agent.dodge_vehicle(_dodge_choices[agent].side)


static func swept_hit(bounds: AABB, inverse: Basis, offset: Vector3, travel: Vector3) -> bool:
	var end := inverse * (offset + Vector3.UP * .88)
	return bounds.has_point(end) or bounds.intersects_segment(end + inverse * travel, end) != null


func vehicle_sweep(people: Array, xf: Transform3D, v: Vector3, travel: Vector3, size: Vector3,
		sense: bool, exclude: RID, scale: float, ai = null) -> bool:
	var flat := v.slide(Vector3.UP)
	var speed := flat.length()
	if speed < .1 or (not vehicle_hits and not sense):
		return false
	var heading := flat / speed
	var inverse := xf.basis.transposed()
	var half := size + Vector3(.32, .88, .32)
	var bounds := AABB(Vector3.UP * size.y - half, half * 2.)
	var hit := false
	for a: Agent in people:
		if not is_instance_valid(a) or not a.visible or a.is_dead() or a.swimmer or a.lod > Agent.LOD.MID:
			continue
		var offset := a.global_position - xf.origin
		if vehicle_hits and damage_enabled and scale > 0. and a.vehicle_cooldown <= 0.:
			if swept_hit(bounds, inverse, offset, travel):
				a.vehicle_hit(v, scale, ai if ai else _player)
				hit = hit or a.vehicle_cooldown > 0.
				continue
		if not sense or not vehicle_dodge or speed <= dodge_min_speed or a.lod != Agent.LOD.NEAR or not a.can_dodge():
			continue
		if absf(offset.y) > 1.8:
			continue
		offset.y = 0.
		var ttc := offset.dot(heading) / speed
		if ttc <= 0. or ttc > dodge_prediction_time or (_dodge_choices.has(a) and _dodge_choices[a].ttc <= ttc):
			continue
		var side := heading.cross(Vector3.UP)
		var miss := offset.dot(side)
		if absf(miss) < 2. and _sees_vehicle(a, xf.origin, exclude):
			_dodge_choices[a] = {"ttc": ttc, "side": side if miss >= 0. else -side}
	return hit


# Spawn a full pedestrian only at ejection. Reserve a short grace period even
# with automatic population disabled, then return to the normal trim rules.
func eject_driver(xf: Transform3D, width: float, seat_z: float, flee: bool, blocked: Callable) -> bool:
	if not city_active or graph.positions.is_empty():
		return false
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _capsule
	query.collision_mask = 3
	for side in [-1., 1.]:
		for z in [0., 1.25, -1.25, 2.5, -2.5]:
			var p := xf * Vector3(side * (width + .83), 0., seat_z + z)
			var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p - Vector3.UP * 2., 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or not hit.collider is StaticBody3D or hit.normal.y < .7:
				continue
			p = hit.position + Vector3.UP * .025
			query.transform.origin = p + Vector3.UP * .97
			if not space.intersect_shape(query, 1).is_empty() or blocked.call(p) or Agent.too_deep(_ocean, p):
				continue
			var id := graph.nearest_node(p, 100.)
			if id < 0:
				id = graph.nearest_node(p, 1500.)
			if id < 0:
				return false
			var sex := sample_sex()
			var look := _factory.build_appearance(rng.randi(), sex, "tourist", graph.zone_at(p))
			var a := _acquire()
			a.activate(graph, rng, p, id, sex, "tourist", look, false)
			a.ocean = _ocean
			a.update_lod(p.distance_squared_to(_player.global_position))
			agents.append(a)
			_drivers[a] = 7.
			if flee:
				a.flee(xf.origin, true)
			return true
	return false


func _tick_agents(delta: float, center: Vector3) -> void:
	var switches := 2
	for i in range(agents.size()-1,-1,-1):
		var agent := agents[i]
		var dist_sq := agent.global_position.distance_squared_to(center)
		if agent.is_dead():
			social.forget(agent)
			if switches > 0 and agent.update_lod(dist_sq):
				switches -= 1
			if agent.corpse_tick(delta):
				_release(agent)
			continue
		if agent.swimmer and (dist_sq > 625 or not is_instance_valid(agent.ocean) or agent.ocean != _ocean):
			_release(agent)
			continue
		agent.ocean = _ocean
		agent.update_label(dist_sq)
		if (switches > 0 or not agent.activity.is_empty()) and agent.update_lod(dist_sq):
			switches -= 1
		agent.advance_animation(delta)
	_vehicle_tick(delta, _sense_left <= delta)
	_sense(delta, center)
	social.tick(delta)
	# Scan past agents that are not due. Resume after the last visited agent
	# when the budget runs out, so every tier gets a turn.
	var budget := AI_BUDGET
	for i in agents.size():
		_cursor %= agents.size()
		var agent := agents[_cursor]
		_cursor += 1
		if agent.visible and not agent.is_dead() and agent.think_due():
			agent.think()
			budget -= 1
			if budget == 0:
				break
	for agent in agents:
		if agent.visible:
			agent.move_tick(delta)


func _try_auto() -> void:
	var center := _player.global_position
	var nearby := graph.nearby(center, 106)
	if nearby.is_empty():
		return
	var camera := get_viewport().get_camera_3d()
	var candidates := []
	for attempt in 40:
		var a := nearby[rng.randi_range(0, nearby.size()-1)]
		var links := graph.neighbours(a)
		var b := links[rng.randi_range(0, links.size()-1)]
		if core_options.get("npc_obey_crossings", true) and not graph.spawn_edge(a, b):
			continue
		var pos := graph.positions[a].lerp(graph.positions[b], rng.randf())
		var distance := pos.distance_to(center)
		if distance < 25 or distance > 80:
			continue
		var zone := graph.zone_at(pos)
		if zone.is_empty():
			continue
		var area := _area(pos, zone)
		if _area_counts.get(area, 0) >= _area_limit(area) or rng.randf()*MAX_DENSITY >= _density(area):
			continue
		var kind := "worker" if area == "apron" else sample_category(zone)
		if area == "apron" and tendencies[graph.categories.find("worker")] <= 0:
			continue
		if kind.is_empty():
			continue
		var candidate := [pos, b, kind, area]
		if camera and camera.is_position_in_frustum(pos + Vector3.UP):
			candidates.append(candidate)
		else:
			candidates.push_front(candidate)
	for i in mini(8, candidates.size()):
		var c: Array = candidates[i]
		if _place(sample_sex(), c[0], c[1], c[2], false).ok:
			_spawn_areas[agents.back()] = c[3]
			return


func spawn_manual(sex: String, hit_pos: Vector3) -> Dictionary:
	if not city_active or not visible or not _player or (_map_view and _map_view.is_open):
		return _fail("仅限城市中生成")
	if sex not in ["male", "female"]:
		return _fail("性别无效")
	var count := 0
	for agent in agents:
		if agent.manual:
			count += 1
	if count >= MANUAL_CAP:
		return _fail("手动路人已达上限")
	if graph.is_forbidden(hit_pos):
		return _fail("建筑禁区")
	var id := graph.nearest_node(hit_pos, 14)
	if core_options.get("npc_obey_crossings", true):
		var walk := graph.nearest_walk(hit_pos, 14.)
		if walk.is_empty():
			return _fail("距离步行路线太远")
		# Keep the same vertical reach as the ground ray before snapping to a path.
		if absf(hit_pos.y - walk.point.y) > 1.:
			return _fail("没有可站立的地面")
		hit_pos = walk.point
		id = walk.node
	if id < 0:
		return _fail("距离步行路线太远")
	var zone := graph.zone_at(hit_pos)
	if zone.is_empty():
		return _fail("无效区域")
	var kind := sample_category(zone)
	if kind.is_empty():
		return _fail("本区域无可用类别")
	return _place(sex, hit_pos, id, kind, true)


func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


func _place(sex: String, pos: Vector3, id: int, kind: String, manual: bool) -> Dictionary:
	if graph.is_forbidden(pos):
		return _fail("建筑禁区")
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(pos + Vector3.UP, pos + Vector3.DOWN, 1)
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or not hit.collider is StaticBody3D:
		return _fail("没有可站立的地面")
	var foot: Vector3 = hit.position
	if Agent.too_deep(_ocean,foot):
		return _fail("水域过深")
	if absf(foot.y-graph.positions[id].y) > .55 or absf(foot.y-pos.y) > .35:
		return _fail("地面高度不符")
	if hit.normal.y < .9:
		return _fail("坡度过大")
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _capsule
	query.collision_mask = 3
	query.transform = Transform3D(Basis.IDENTITY, foot + Vector3.UP*.97)
	if not space.intersect_shape(query, 1).is_empty():
		return _fail("空间不足")
	var appearance := _factory.build_appearance(rng.randi(), sex, kind, graph.zone_at(pos))
	if police.enabled and Agent.police_identity(kind, appearance) and police.count_officers() >= police.cap:
		return _fail("警察数量已达上限")
	var agent := _acquire()
	agent.activate(graph, rng, foot, id, sex, kind, appearance, manual)
	agent.on_duty = agent.officer and police.enabled
	agent.reserve = police.reserve
	agent.ocean = _ocean
	var dist_sq := foot.distance_squared_to(_player.global_position)
	agent.update_lod(dist_sq)
	agent.update_label(dist_sq)
	agents.append(agent)
	return {"ok": true, "reason": ""}


func _acquire() -> Agent:
	if not _pool.is_empty():
		var reused: Agent = _pool.pop_back()
		reused.damage_enabled = damage_enabled
		reused.core_options = core_options
		return reused
	var agent: Agent = PEDESTRIAN.instantiate()
	agent.core_options = core_options
	agent.damage_enabled = damage_enabled
	agent.assault.connect(police.witness)
	agent.factory = _factory
	agent.batches = _batches
	add_child(agent)
	return agent

func _try_chat() -> void:
	for a in agents:
		if a.lod != Agent.LOD.NEAR or a.state not in [Agent.State.IDLE,Agent.State.WAIT] or rng.randf() > .25:
			continue
		for b in agents:
			if a != b and a.chat_with(b):
				return


func _try_swimmer(count: int) -> bool:
	if not is_instance_valid(_ocean) or _area_counts.get("beach", 0) >= _area_limit("beach"):
		return false
	var center := _player.global_position
	var swimmers := 0
	var distant: Agent
	for agent in agents:
		if agent.swimmer:
			swimmers += 1
		elif not agent.manual and not agent.recruited and not agent.reinforcement and agent.global_position.distance_squared_to(center) > 55*55:
			distant = agent
	if swimmers >= 2 or (count >= population_cap and not distant):
		return false
	# Anchor the swim area to a low beach route node. Keep the whole
	# six-metre roaming radius within 26 m of the sand.
	var shore := []
	for id in graph.nearby(center,43):
		if graph.node_kind(id) == "beach" and graph.positions[id].y < -2.:
			shore.append(id)
	if shore.is_empty():
		return false
	for attempt in 24:
		var id: int = shore[rng.randi_range(0,shore.size()-1)]
		var sand := graph.positions[id]
		var pos := sand + Vector3.BACK.rotated(Vector3.UP,rng.randf()*TAU)*rng.randf_range(7.,20.)
		if pos.distance_squared_to(center) > 23*23 or pos.distance_squared_to(center) < 8*8:
			continue
		if graph.is_forbidden(pos) or not Agent.swim_site(_ocean,pos):
			continue
		var zone := graph.zone_at(sand)
		if not str(zone.get("id","")).begins_with("beach_"):
			continue
		var kind := sample_category(zone)
		if kind.is_empty():
			continue
		pos.y = _ocean.get_water_level_at(pos.x,pos.z)
		var sex := sample_sex()
		var appearance := _factory.build_appearance(rng.randi(),sex,kind,zone)
		if Agent.police_identity(kind, appearance):
			continue
		if count >= population_cap:
			_release(distant)
		var agent := _acquire()
		agent.activate(graph,rng,pos,id,sex,kind,appearance,false)
		agent.start_swimming(_ocean)
		_spawn_areas[agent] = "beach"
		agents.append(agent)
		return true
	return false


func bind_core_settings(s: Node) -> void:
	core_options = s.core_overrides()
	police.core_options = core_options
	s.core_setting_changed.connect(_apply_core_setting)
	s.changed.connect(_sync_dodge_option)


func _sync_dodge_option() -> void:
	if not vehicle_dodge:
		for a in agents:
			if a.state == Agent.State.FLEE and a._vehicle_escape:
				a.dodge_left = 0.
				a.end_reaction()


func _apply_core_setting(key: String) -> void:
	if not key.begins_with("npc_") and not key.begins_with("police_"):
		return
	if key.begins_with("npc_density_"):
		_trim()
		return
	if key == "npc_spawn_rate":
		_spawn_credit = 0.
		return
	police.apply_core_setting(key)
	if key == "npc_swim" and not core_options.get(key, true):
		for i in range(agents.size() - 1, -1, -1):
			if agents[i].swimmer:
				_release(agents[i])
		return
	for a in agents:
		a.apply_core_toggle(key)


func set_reactions(threats: bool, crowd: bool) -> void:
	threats_enabled = threats
	crowd_enabled = crowd
	if not threats:
		_shot = Vector3.INF
	for a in agents:
		if not threats and a.recovery == Agent.Recovery.NONE and a.dodge_left <= 0. and a.state in [Agent.State.FLEE, Agent.State.SURRENDER, Agent.State.WITHDRAW]:
			a.end_reaction()
		elif not crowd and a.state == Agent.State.BUMP:
			a.end_reaction()


# Coalesce pellets until the next sense tick.
func _on_shot(origin: Vector3, _dir: Vector3, _weapon_id: String) -> void:
	if threats_enabled and city_active and visible:
		_shot = origin


func _sense(delta: float, center: Vector3) -> void:
	_sense_elapsed += delta
	_sense_left -= delta
	if _sense_left <= 0. and _shot.is_finite():
		var space := get_world_3d().direct_space_state
		for a in agents:
			if a.is_dead() or a.state == Agent.State.FLEE:
				continue
			var eye := a.global_position + Vector3.UP * (0. if a.swimmer else 1.5)
			var radius: float = core_options.get("npc_gun_hearing_radius", 45.)
			var heard := bool(core_options.get("npc_gun_hearing", true)) and eye.distance_squared_to(_shot) <= radius * radius
			var seen := bool(core_options.get("npc_gun_sight", true)) and a.lod == Agent.LOD.NEAR and vision.can_see(space, eye, -a.global_basis.z, _shot)
			if heard or seen:
				a.flee(_shot, seen)
		_shot = Vector3.INF
	_spread_left -= delta
	if threats_enabled and _spread_left <= 0.:
		_spread_left = .4
		_spread_panic()
	if _sense_left > 0.:
		return
	_sense_left = .1
	police.tick(_sense_elapsed, center)
	_sense_elapsed = 0.
	if not (crowd_enabled or threats_enabled):
		return
	var camera: Camera3D
	if threats_enabled and is_instance_valid(_weapons) and _weapons.ads and _weapons.is_armed():
		camera = _weapons.camera
	var motion := Vector3.ZERO
	if crowd_enabled and _player is CharacterBody3D:
		motion = _player.velocity.slide(Vector3.UP)
	# move_and_slide can zero the runner's velocity on contact.
	var previous := _last_motion
	_last_motion = motion
	for a in agents:
		if a.is_dead() or a.lod != Agent.LOD.NEAR or a.swimmer or a.state == Agent.State.FLEE:
			continue
		var offset := a.global_position - center
		if camera and core_options.get("npc_surrender", true) and offset.length_squared() <= 144.:
			var forward := -camera.global_basis.z
			var to_feet := a.global_position - camera.global_position
			var height := forward.y * forward.dot(to_feet) - to_feet.y
			var target := a.global_position + Vector3.UP * clampf(height, .35, 1.7)
			var sight := (target - camera.global_position).normalized()
			if sight.dot(forward) >= cos(deg_to_rad(12.)) and vision.clear_sight(
					get_world_3d().direct_space_state, camera.global_position, target):
				a.surrender(center)
				continue
		if not crowd_enabled:
			continue
		if offset.length_squared() <= 1.:
			var normal := offset.normalized()
			if motion.dot(normal) > 2. or previous.dot(normal) > 2.:
				a.bump(center)
		if not core_options.get("npc_peer_avoid", true) or a.state != Agent.State.WALK or not a.activity.is_empty():
			continue
		for peer in agents:
			if peer.is_dead() or peer == a or peer.lod != Agent.LOD.NEAR:
				continue
			var gap := peer.global_position - a.global_position
			if gap.length_squared() < 2.56 and gap.dot(a._direction) > 0.:
				a.avoid_peer(gap)
				break


func _spread_panic() -> void:
	if not core_options.get("npc_panic_spread", true) or not core_options.get("npc_flee", true):
		return
	# Snapshot sources so each poll propagates at most one hop.
	var sources: Array[Vector3] = []
	for a in agents:
		if a.state == Agent.State.FLEE and (a.swimmer or not a._direction.is_zero_approx()):
			sources.append(a.global_position)
	for a in agents:
		if a.state in [Agent.State.FLEE, Agent.State.SURRENDER] or a.panic_cooldown > 0.:
			continue
		for source in sources:
			if a.global_position.distance_squared_to(source) <= 64.:
				a.flee(source)
				break


func set_damage(enabled: bool, decals: bool) -> void:
	if _weapons and _weapons.ballistics:
		_weapons.ballistics.decals_enabled = decals
	damage_enabled = enabled
	for a in agents.duplicate():
		a.damage_enabled = enabled
		if not enabled:
			if a.is_dead():
				_release(a)
			elif a.hp < 100.:
				a.reset_damage()
