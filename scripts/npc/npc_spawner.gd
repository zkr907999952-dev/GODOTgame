extends Node3D

const Agent = preload("res://scripts/npc/npc_agent.gd")
const PEDESTRIAN := preload("res://scenes/npc/pedestrian.tscn")
const Factory = preload("res://scripts/npc/npc_factory.gd")
const POOL_CAP := 72
const MANUAL_CAP := 12
const MAX_DENSITY := 2.0
const AI_BUDGET := 6

var graph := preload("res://scripts/npc/sidewalk_graph.gd").new()
var rng := RandomNumberGenerator.new()
var agents: Array[Agent] = []
var auto_enabled := true
var population_cap := 24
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


func setup(player: Node3D, map_view: Node = null) -> void:
	_player = player
	_map_view = map_view
	_capsule.radius = .35
	_capsule.height = 1.82


func set_city_active(enabled: bool) -> void:
	visible = enabled and graph.load_graph()
	if enabled and is_inside_tree():
		_ocean = get_tree().get_first_node_in_group("ocean_water")
	set_physics_process(visible)
	for agent in agents:
		agent.set_active(visible)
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
	while not agents.is_empty():
		_release(agents.back())


func _release(agent: Agent) -> void:
	var index := agents.find(agent)
	if index < 0:
		return
	agents.remove_at(index)
	if index < _cursor:
		_cursor -= 1
	agent.deactivate()
	if _pool.size() < POOL_CAP:
		_pool.append(agent)
	else:
		agent.queue_free()


func _trim() -> int:
	var count := 0
	for i in range(agents.size()-1, -1, -1):
		var agent := agents[i]
		if agent.manual:
			continue
		if not auto_enabled or count >= population_cap or agent.global_position.distance_squared_to(_player.global_position) > 110*110:
			_release(agent)
		else:
			count += 1
	return count


func _physics_process(delta: float) -> void:
	if not _player or (_map_view and _map_view.is_open):
		return
	_cooldown -= delta
	if _cooldown <= 0:
		_cooldown = .5
		if not is_instance_valid(_ocean):
			_ocean = get_tree().get_first_node_in_group("ocean_water")
		var count := _trim()
		if auto_enabled and population_cap > 0 and tendencies.count(0.0) < tendencies.size():
			if not _try_swimmer(count) and count < population_cap:
				_try_auto()
		_try_chat()
	_tick_agents(delta, _player.global_position)


func _tick_agents(delta: float, center: Vector3) -> void:
	var switches := 2
	for i in range(agents.size()-1,-1,-1):
		var agent := agents[i]
		var dist_sq := agent.global_position.distance_squared_to(center)
		if agent.swimmer and (dist_sq > 625 or not is_instance_valid(agent.ocean) or agent.ocean != _ocean):
			_release(agent)
			continue
		agent.ocean = _ocean
		agent.update_label(dist_sq)
		if (switches > 0 or not agent.activity.is_empty()) and agent.update_lod(dist_sq):
			switches -= 1
		agent.advance_animation(delta)
	# Scan past agents that are not due. Resume after the last visited agent
	# when the budget runs out, so every tier gets a turn.
	var budget := AI_BUDGET
	for i in agents.size():
		_cursor %= agents.size()
		var agent := agents[_cursor]
		_cursor += 1
		if agent.think_due():
			agent.think()
			budget -= 1
			if budget == 0:
				break
	for agent in agents:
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
		var pos := graph.positions[a].lerp(graph.positions[b], rng.randf())
		var distance := pos.distance_to(center)
		if distance < 25 or distance > 80:
			continue
		var zone := graph.zone_at(pos)
		if zone.is_empty() or rng.randf()*MAX_DENSITY > zone.density:
			continue
		var kind := sample_category(zone)
		if kind.is_empty():
			continue
		var candidate := [pos, b, kind]
		if camera and camera.is_position_in_frustum(pos + Vector3.UP):
			candidates.append(candidate)
		else:
			candidates.push_front(candidate)
	for i in mini(8, candidates.size()):
		var c: Array = candidates[i]
		if _place(sample_sex(), c[0], c[1], c[2], false).ok:
			return


func spawn_manual(sex: String, hit_pos: Vector3) -> Dictionary:
	if not visible or not _player or (_map_view and _map_view.is_open):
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
	var agent := _acquire()
	var appearance := _factory.build_appearance(rng.randi(), sex, kind, graph.zone_at(pos))
	agent.activate(graph, rng, foot, id, sex, kind, appearance, manual)
	agent.ocean = _ocean
	var dist_sq := foot.distance_squared_to(_player.global_position)
	agent.update_lod(dist_sq)
	agent.update_label(dist_sq)
	agents.append(agent)
	return {"ok": true, "reason": ""}


func _acquire() -> Agent:
	if not _pool.is_empty():
		return _pool.pop_back()
	var agent: Agent = PEDESTRIAN.instantiate()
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
	if not is_instance_valid(_ocean):
		return false
	var center := _player.global_position
	var swimmers := 0
	var distant: Agent
	for agent in agents:
		if agent.swimmer:
			swimmers += 1
		elif not agent.manual and agent.global_position.distance_squared_to(center) > 55*55:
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
		if count >= population_cap:
			_release(distant)
		var agent := _acquire()
		var sex := sample_sex()
		var appearance := _factory.build_appearance(rng.randi(),sex,kind,zone)
		agent.activate(graph,rng,pos,id,sex,kind,appearance,false)
		agent.start_swimming(_ocean)
		agents.append(agent)
		return true
	return false
