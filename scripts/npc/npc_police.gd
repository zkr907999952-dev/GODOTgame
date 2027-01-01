extends RefCounted

signal cleared

const Agent = preload("res://scripts/npc/npc_agent.gd")
const RELOAD := 2.
var sp
var core_options: Dictionary = {}
var enabled := true
var show_map := true
var rate := 2.
var spread := 4.
var delay := .8
var damage := 8
var reserve := 60
var cap := 6
var interval := 8.
var radius := 90.
var cooldown := 15.
var shrink := 6.

var center := Vector3.ZERO
var remaining := 0.
var outside := 0.
var spawn_time := 0.
var severity := 0
var elapsed := 0.
var heading := Vector3.ZERO
var on_foot := false
var _ray := PhysicsRayQueryParameters3D.new()


func _init(spawner) -> void:
	sp = spawner
	_ray.collision_mask = 3


func configure(s: Node) -> void:
	enabled = s.npc_police
	show_map = s.npc_wanted_map
	rate = s.npc_police_rate
	spread = s.npc_police_spread
	delay = s.npc_police_delay
	damage = s.npc_police_damage
	interval = s.npc_police_interval
	cooldown = s.npc_wanted_cooldown
	shrink = s.npc_wanted_shrink
	cap = s.npc_police_cap
	if remaining > 0. and radius != s.npc_wanted_radius:
		remaining = s.npc_wanted_radius
	radius = s.npc_wanted_radius
	if reserve != s.npc_police_reserve:
		reserve = s.npc_police_reserve
		for a: Agent in sp.agents:
			if a.officer:
				a.reserve = reserve
	refresh_duty()
	if not enabled:
		reset()
	else:
		_sync_map()


# Keep manually placed models when the live cap drops. Vacancies go
# to the next living officer in spawn order.
func refresh_duty() -> void:
	var count := 0
	for a: Agent in sp.agents:
		if not a.officer or a.is_dead() or a.recruited:
			continue
		count += 1
		a.on_duty = enabled and count <= cap
		if not a.on_duty:
			a.holster()


func apply_core_setting(key: String) -> void:
	if core_options.get(key, true):
		return
	match key:
		"npc_wanted":
			reset()
		"police_reinforce":
			spawn_time = 0.
		"police_reload":
			for a: Agent in sp.agents:
				if a.officer:
					a.reload_left = 0.


func reset() -> void:
	severity = 0
	elapsed = 0.
	heading = Vector3.ZERO
	on_foot = false
	remaining = 0.
	center = Vector3.ZERO
	outside = 0.
	spawn_time = 0.
	cleared.emit()
	for a: Agent in sp.agents:
		if a.officer:
			a.holster()
			a.reinforcement = false
	_sync_map()


func _sync_map() -> void:
	if is_instance_valid(sp._map_view) and sp._map_view.has_method("set_wanted"):
		sp._map_view.set_wanted(center, remaining if show_map else 0.)


func count_officers() -> int:
	var count := 0
	for a: Agent in sp.agents:
		if a.officer and not a.is_dead():
			count += 1
	return count


func inside(pos: Vector3) -> bool:
	return remaining > 0. and (pos - center).slide(Vector3.UP).length_squared() <= remaining * remaining


func _ready_to_see(a: Agent) -> bool:
	return a.on_duty and a.lod == Agent.LOD.NEAR and not a.is_dead() and not a.swimmer and a.recovery == Agent.Recovery.NONE and a.dodge_left <= 0.


func _sees(a: Agent, target: Vector3, exclude := RID()) -> bool:
	return sp.vision.can_see(sp.get_world_3d().direct_space_state, a.global_position + Vector3.UP * 1.5,
		-a.global_basis.z, target, exclude)


func _sees_player(a: Agent) -> bool:
	var car := sp.vehicle_system.occupied as CollisionObject3D if sp.vehicle_system else null
	if car:
		return _sees(a, car.global_position + Vector3.UP * .8, car.get_rid())
	return _sees(a, sp._player.global_position + Vector3.UP * 1.15)


func witness(victim: Node3D, attacker: Node) -> void:
	if attacker != sp._player:
		return
	var serious: bool = victim is Agent and (victim.hp <= 0. or victim.officer)
	report(victim.global_position, 2 if serious else 1)


# Only a completed player takeover or witness()'s verified player attack enters here.
func report(position: Vector3, weight: int) -> void:
	if not enabled or not core_options.get("npc_wanted", true) or not sp.visible:
		return
	var witnessed: bool = sp.traffic != null and sp.traffic.police.sees_player()
	for a: Agent in sp.agents:
		if not _ready_to_see(a):
			continue
		if _sees(a, position + Vector3.UP) or _sees_player(a):
			witnessed = true
			if not a.retreat():
				a.draw_pistol()
	if witnessed:
		center = position
		severity = mini(4, severity + weight)
		# Seeing the victim alone reveals no motion of a hidden attacker.
		heading = Vector3.ZERO
		on_foot = false
		remaining = radius
		outside = 0.
		_sync_map()


# Update the prediction only on an actual sighting.
func _record_motion() -> void:
	var vehicle = sp.vehicle_system.occupied if sp.vehicle_system else null
	on_foot = vehicle == null
	heading = vehicle.linear_velocity if vehicle is RigidBody3D else sp._player.velocity
	heading = heading.slide(Vector3.UP).normalized() if heading.length() > 1. else Vector3.ZERO


# Evaluate engagement against one snapshot, then publish the latest sighting.
func tick(dt: float, pos: Vector3) -> void:
	if not enabled:
		return
	refresh_duty()
	var spotted: bool = remaining > 0. and sp.traffic != null and sp.traffic.police.sees_player()
	for a: Agent in sp.agents:
		if not _ready_to_see(a):
			continue
		a.cooldown = maxf(0., a.cooldown - dt)
		if a.reload_left > 0.:
			a.reload_left = maxf(0., a.reload_left - dt)
			if a.reload_left <= .00001:
				var rounds := mini(Agent.MAG_SIZE, a.reserve)
				a.magazine = rounds
				a.reserve -= rounds
				a.reload_left = 0.
		var sees := remaining > 0. and _sees_player(a)
		spotted = spotted or sees
		if a.retreat():
			a.holster()
			a.flee(pos, true)
		elif sees and inside(a.global_position) and a.hit_left <= 0. and a.injury != "crawl":
			_engage(a, pos)
		elif a.drawn:
			a.holster()
	if remaining <= 0.:
		return
	elapsed += dt
	if spotted:
		_record_motion()
		center = sp.vehicle_system.occupied.global_position if not on_foot else pos
		remaining = radius
	if inside(pos):
		outside = 0.
		if core_options.get("police_reinforce", true):
			spawn_time += dt
		if spawn_time >= interval:
			spawn_time = 0.
			reinforce()
	else:
		outside += dt
		if outside > cooldown:
			remaining -= minf(dt, outside - cooldown) * shrink
			if remaining <= 0.:
				reset()
				return
	_sync_map()


func cone(distance: float) -> float:
	return spread * (1. + clampf(distance / 25., 0., 1.))


func _engage(a: Agent, pos: Vector3) -> void:
	var origin := a.global_position + Vector3.UP * 1.4
	var aim := pos + Vector3.UP * 1.15 - origin
	a.rotation.y = atan2(-aim.x, -aim.z)
	a.aim_pitch = atan2(aim.y, aim.slide(Vector3.UP).length())
	a.draw_pistol()
	if a.magazine == 0:
		if core_options.get("police_reload", true) and a.reload_left <= 0.:
			a.reload_left = core_options.get("police_reload_time", RELOAD)
		return
	if not core_options.get("police_fire", true) or a.draw_time < delay or a.cooldown > .00001 or a.reload_left > 0.:
		return
	if a.burst == 0:
		a.burst = sp.rng.randi_range(2, 3)
	a.burst -= 1
	a.cooldown = 1. / rate if a.burst else sp.rng.randf_range(1.5, 2.5)
	a.magazine -= 1
	a.recoil = .16
	if a.magazine == 0 and a.reserve > 0 and core_options.get("police_reload", true):
		a.reload_left = core_options.get("police_reload_time", RELOAD)
		a.burst = 0
	var dir := aim.normalized()
	var angle := deg_to_rad(cone(aim.length())) * sqrt(sp.rng.randf())
	dir = dir.rotated(a.global_basis.x, angle).rotated(dir, sp.rng.randf() * TAU)
	_ray.from = origin
	_ray.to = origin + dir * 65.
	_ray.exclude = [a.get_rid()]
	var hit: Dictionary = sp.get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.get("collider") == sp._player and sp._player.has_method("apply_damage"):
		sp._player.apply_damage(damage, {"kind":"gun", "zone":"body", "entry":hit.position,
			"dir":dir, "origin":origin, "damage":damage})
	if a.retreat():
		a.holster()
		a.flee(pos, true)


func reinforce() -> bool:
	if not enabled or not core_options.get("police_reinforce", true) or not sp.auto_enabled or remaining <= 0. or count_officers() >= cap:
		return false
	var replace: Agent
	var count := 0
	var farthest := 25. * 25.
	for a: Agent in sp.agents:
		if a.manual or a.recruited:
			continue
		count += 1
		var d := a.global_position.distance_squared_to(sp._player.global_position)
		if d > farthest and not a.officer and not a.is_dead():
			replace = a
			farthest = d
	if count >= sp.population_cap and not replace:
		return false
	# Intersect sidewalk links with the perimeter. Only exchange a distant
	# civilian after the normal ground, water and clearance tests succeed.
	var graph = sp.graph
	var nodes: Array[int] = graph.nearby(center, remaining)
	if nodes.is_empty():
		return false
	var start: int = sp.rng.randi_range(0, nodes.size()-1)
	var attempts := 0
	for i in nodes.size():
		var id := nodes[(start+i) % nodes.size()]
		var p: Vector3 = graph.positions[id]
		for other in graph.neighbours(id):
			var q: Vector3 = graph.positions[other]
			if inside(q):
				continue
			var v := (q-p).slide(Vector3.UP)
			var u := (p-center).slide(Vector3.UP)
			var dot := u.dot(v)
			var discriminant := dot*dot + v.length_squared() * (remaining*remaining-u.length_squared())
			var t := (sqrt(maxf(0., discriminant)) - dot) / v.length_squared()
			if sp._place(sp.sample_sex(), p.lerp(q, t), id, "police", false).ok:
				var officer: Agent = sp.agents.back()
				officer.reinforcement = true
				var goal: int = graph.nearest_node(center, 35.)
				if goal >= 0:
					officer._route.append_array(graph.path(id, goal, 32))
				if count >= sp.population_cap:
					sp._release(replace)
				return true
			attempts += 1
			if attempts >= 16:
				return false
	return false
