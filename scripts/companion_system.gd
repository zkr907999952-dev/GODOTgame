extends Node
## 身份属于分身槽位。只缓存节点，不缓存附身会交换的 rig。
signal companion_changed(clone: Node, enabled: bool)
signal interaction_started(kind: String)
signal interaction_ended(clone: Node, kind: String, reason: String)

const Agent = preload("res://scripts/npc/npc_agent.gd")
const NpcPair = preload("res://scripts/interaction/npc_pair.gd")
const SWIM_START := 5.2
const SWIM_STOP := 3.6
const DIVE_STOP := 3.5
const SWIM_SPRINT := 8.2
const SWIM_SEPARATION := 1.8

enum State { SUSPENDED, IDLE, WANDER, FOLLOW, INTERACT }

class Member:
	var state := State.SUSPENDED
	var desired_stance := "stand"
	var sprinting := false
	var blocked_time := 0.0
	var slot_index := 0
	var delay := 0.0
	var retry := 0.0
	var waiting := false
	var wander := Vector3.INF
	var idle_time := 0.0
	var anchor := Vector3.INF
	var waypoint := Vector3.INF
	var broken := false
	var greeting := 0.0
	var last_distance := INF
	var wander_time := 0.0
	var weapon_stowed := false

var game: Node
var player: Node
var members := {}
var _registered: Array[Node] = []
var _near: Node
var _partner: Node
var _kind := ""
var context := {}
var trail: Array[Dictionary] = []
var sequence := 0
var last_player := Vector3.INF
const FLAT := Vector3(1, 0, 1)
var travelling := false


var pair_core: Node
var core_options: Dictionary = {}


func _apply_core_setting(key: String) -> void:
	if key == "npc_companion_pair" and _partner is Agent and not core_options.get(key,true):
		end_interaction(_partner, "settings")
	if key.begins_with("pair_style_") and _partner and not interaction_enabled(_kind):
		end_interaction(_partner, "settings")
	if key in ["companion_swim_follow", "companion_stance", "companion_sprint", "companion_greeting"]:
		for c in members:
			var m: Member = members[c]
			m.delay = 0.
			if key == "companion_greeting" and not core_options.get(key, true) and m.greeting > 0.:
				m.greeting = 0.
				c.gaze_offset = Vector3.ZERO
	match key:
		"pair_access":
			if not core_options.get(key, true) and _partner:
				end_interaction(_partner, "settings")
		"companion_wander":
			if not core_options.get(key, true):
				for c in members:
					var m: Member = members[c]
					if m.state == State.WANDER:
						_refresh(c)
						m.delay = 0.



func pair_interactions() -> Node:
	if not pair_core:
		pair_core = load("res://scripts/interaction/pair_interaction_controller.gd").new()
		add_child(pair_core)
		pair_core.setup(self)
	return pair_core


func setup(g: Node, p: Node) -> void:
	game = g
	player = p
	if game.settings:
		core_options = game.settings.core_overrides()
		game.settings.core_setting_changed.connect(_apply_core_setting)
	game.possession.possessed.connect(_possessed)
	player.get_health().died.connect(func(_info): end_interaction(_partner, "death"))


func register(c: Node) -> void:
	_registered.append(c)
	c.tree_exiting.connect(_remove.bind(c), CONNECT_ONE_SHOT)
	c.health.died.connect(_died.bind(c))
	if c.companion:
		set_companion(c, true)


func _remove(c: Node) -> void:
	if c.passenger_vehicle_system:
		c.passenger_vehicle_system.unboard(c)
	_registered.erase(c)
	if _near == c:
		_near = null
	members.erase(c)
	end_interaction(c, "removed")


func _died(_info: Dictionary, c: Node) -> void:
	if members.has(c):
		_stop(c, members[c])
		members[c].state = State.SUSPENDED
		end_interaction(c, "death")


func current(c: Node) -> bool:
	return is_instance_valid(c) and c in _registered and not c.is_queued_for_deletion() \
		and c._map_visible and c.spawn_map == game.current_map and not travelling


func is_companion(c: Node) -> bool:
	return members.has(c)


func get_companions() -> Array:
	return members.keys()


func set_companion(c: Node, enabled: bool) -> bool:
	if not current(c) or (enabled and c.is_dead()):
		return false
	if enabled == is_companion(c):
		return true
	if not enabled and c.passenger_vehicle_system:
		c.passenger_vehicle_system.unboard(c)
	c.companion = enabled
	if enabled:
		var m := Member.new()
		var used := {}
		for other in members:
			used[members[other].slot_index] = true
		while used.has(m.slot_index):
			m.slot_index += 1
		m.delay = m.slot_index * 0.021
		m.desired_stance = c.get_stance()
		members[c] = m
		c.stow_weapon(true)
		_refresh(c)
	else:
		_stop(c, members[c])
		members.erase(c)
		c.stow_weapon(false)
		end_interaction(c, "dismiss")
	companion_changed.emit(c, enabled)
	return true


func toggle_companion(c: Node) -> bool:
	var ok := set_companion(c, not is_companion(c))
	if ok:
		game._hud.set_clone_message(game.possession.clone_label(c) + (" 已成为伙伴" if c.companion else " 已解除伙伴"))
	return ok


func _player_ready() -> bool:
	if travelling or game._busy or game.map_view.is_open or game.possession.is_transitioning():
		return false
	if game.vehicle_system.occupied or player.occupancy != "" or player.is_dead() or player.is_ragdoll() or player.is_getting_up():
		return false
	var s: Node = player.active_surgery()
	var vm: Node = player.get_vagina_mode()
	return not (player.endoscope_active() or (s and s.is_active()) or (vm and vm.is_active()) \
		or player.melee.current != "" or player.actions.busy() or player.get_corpse_drag().is_dragging() or player._interact_held \
		or player.get_organs().is_dragging() or player.get_organs().navel_pose_t() >= 0)


func idle(c: Node) -> bool:
	if c is Agent:
		return core_options.get("npc_companion_pair", true) and c.recruited and c.is_visible_in_tree() and not c.is_queued_for_deletion() \
			and c.player and not c.undressing() and c.activity.is_empty() and game.npc_spawner.social._free(c)
	if not current(c) or c.passenger_vehicle_system or c.is_dead() or c.is_ragdoll() or c.is_getting_up() or c.is_on_exam_bed():
		return false
	var vm: Node = c.get_vagina_mode()
	return not (c.surgery.is_active() or c.actions.busy() or c.hit_react.is_active() or c.hit_react.is_covering() \
		or c.organs.is_dragging() or c.organs.navel_pose_t() >= 0 or (vm and vm.is_active()) \
		or player.get_corpse_drag().grabbed_body == c)


func companion_can_follow(c: Node) -> bool:
	return is_companion(c) and c != _partner and idle(c) and _player_ready()


func companion_candidate(pair_only := false) -> Node:
	var focus := get_viewport().gui_get_focus_owner()
	if (_registered.is_empty() and not pair_only) or _partner or not _player_ready() or player.input_locked \
			or game._hud.is_panel_open() or game._hud.is_wheel_open() or focus is LineEdit or focus is TextEdit:
		return null
	var best: Node
	var score := INF
	var cam := get_viewport().get_camera_3d()
	var forward := -cam.global_basis.z if cam else Vector3.ZERO
	var origin: Vector3 = player.global_position + Vector3.UP
	var candidates := _registered
	if pair_only:
		if player.get_stance()!="stand" or player.is_swimming():
			return null
		if core_options.get("npc_companion_pair", true) and game.get("npc_spawner"):
			candidates = _registered.duplicate()
			for npc in game.npc_spawner.agents:
				if npc.recruited:
					candidates.append(npc)
	for c in candidates:
		if not c is Agent:
			if not current(c) or c.is_dead():
				continue
			if pair_only and (not is_companion(c) or c.get_stance()!="stand" or c.is_swimming()):
				continue
		var target: Vector3 = c.global_position + Vector3.UP
		var offset := (target - origin) * Vector3(1, 0, 1)
		if offset.length() > 2.2 or absf(target.y - origin.y) > 1.6:
			continue
		var cost := offset.length() - forward.dot(offset.normalized()) * 0.25 - (0.14 if c == _near else 0.0)
		if cost >= score or not idle(c):
			continue
		var ray := PhysicsRayQueryParameters3D.create(origin, target, 1, [player.get_rid()])
		if player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			best = c
			score = cost
	if not pair_only:
		_near = best
	return best


func interacting_with(c: Node) -> bool:
	return c != null and c == _partner


func interaction_enabled(kind: String) -> bool:
	var style := kind
	for family in ["pair_fisting", "pair_belly_strike"]:
		if kind.begins_with(family + "_"):
			style = family
			break
	return core_options.get("pair_style_" + style, true)


func can_interact(c: Node, kind := "") -> bool:
	if _partner or not core_options.get("pair_access", true) or not interaction_enabled(kind):
		return false
	if c is Agent:
		return kind in NpcPair.CLIPS and idle(c) and _player_ready() and not player.is_swimming() \
			and player.get_stance()=="stand" and player.global_position.distance_to(c.global_position)<=2.5
	if is_companion(c):
		return companion_can_follow(c)
	# Direct pair starts do not recruit the doll or change the companion menu.
	return pair_core != null and pair_core.registry.has(kind) and idle(c) and _player_ready() \
		and not c.is_swimming() and not player.is_swimming() and c.get_stance()=="stand" and player.get_stance()=="stand" \
		and c.global_position.distance_to(player.global_position)<=pair_core.registry[kind].config.get("break_distance",2.5)


func begin_interaction(c: Node, kind: String, ctx := {}) -> bool:
	if not can_interact(c, kind):
		return false
	_partner = c
	if not c is Agent:
		c.organs.clone_paired = true
		c.organs.refresh_clone_sleep()
	_kind = kind
	interaction_started.emit(kind)
	context = ctx
	if members.has(c):
		_refresh(c)
	return true


func end_interaction(c: Node, reason := "") -> void:
	if not _partner or c != _partner:
		return
	var kind := _kind
	_partner = null
	if is_instance_valid(c) and not c is Agent:
		c.organs.clone_paired = false
		c.organs.refresh_clone_sleep()
	_kind = ""
	context = {}
	if members.has(c):
		_refresh(c)
		members[c].delay = 0
	interaction_ended.emit(c, kind, reason)


func _possessed(_c: Node) -> void:
	_reset_trail()
	end_interaction(_partner, "possess")
	for c in members:
		members[c].desired_stance = c.get_stance()
		_refresh(c)


func _refresh(c: Node) -> void:
	var m: Member = members[c]
	m.weapon_stowed = c.held_weapon != ""
	m.state = State.INTERACT if c == _partner else (State.IDLE if companion_can_follow(c) else State.SUSPENDED)
	_stop(c, m)
	c.watch_player = m.state == State.INTERACT


func _stop(c, m: Member) -> void:
	c.reset_swim()
	c.autonomous = false
	c.drive = Vector3.ZERO
	c.running = false
	c.watch_player = false
	c.gaze_offset = Vector3.ZERO
	m.blocked_time = 0
	m.anchor = Vector3.INF
	m.sprinting = false
	m.greeting = 0
	m.idle_time = 0


func _reset_trail() -> void:
	trail.clear()
	last_player = Vector3.INF
	for c in members:
		_refresh(c)


func _record() -> void:
	var p: Vector3 = player.global_position
	if last_player != Vector3.INF and p.distance_to(last_player) > 1.5:
		_reset_trail()
	last_player = p
	if not player.is_on_floor() and not player.debug_ledge_supported():
		return
	var arc := 0.0
	if not trail.is_empty():
		var step: Vector3 = p - trail.back().pos
		if (step * FLAT).length() < 0.25 and absf(step.y) < 0.14:
			return
		arc = trail.back().arc + step.length()
	sequence += 1
	trail.append({"pos": p, "arc": arc, "normal": player.get_floor_normal(), "floor_y": p.y, "id": sequence})
	if trail.size() > 128:
		trail.pop_front()


func _physics_process(delta: float) -> void:
	if members.is_empty() and not trail.is_empty():
		_reset_trail()
	if travelling or members.is_empty():
		return
	if _partner and _partner.global_position.distance_to(player.global_position) > 4:
		end_interaction(_partner, "distance")
	var ready_now := _player_ready()
	if ready_now:
		_record()
	for c in members:
		var m: Member = members[c]
		m.retry -= delta
		if c.is_queued_for_deletion():
			continue
		if m.waiting and ready_now and not c.is_dead() and m.retry <= 0:
			_place(c, m)
		if c == _partner:
			continue
		if not ready_now or not idle(c):
			if m.state != State.SUSPENDED:
				_refresh(c)
			continue
		if m.state == State.SUSPENDED:
			_refresh(c)
		var d: float = c.global_position.distance_to(player.global_position)
		if core_options.get("companion_greeting", true) and m.last_distance > 2.2 and m.last_distance < INF and d <= 2.2:
			m.greeting = 0.6
		m.last_distance = d
		if m.greeting > 0:
			m.greeting = maxf(0, m.greeting - delta)
			c.gaze_offset = Vector3.DOWN * 0.13 * sin(PI * m.greeting / 0.6)
		if m.state == State.WANDER:
			m.wander_time += delta
		m.delay -= delta
		if m.delay <= 0:
			_decide(c, m, d)
			m.delay += 0.5 if m.state == State.IDLE or d > 25 else 0.125
		if m.state == State.IDLE:
			m.idle_time += delta
		_progress(c, m, d, delta)


func _progress(c, m: Member, d: float, delta: float) -> void:
	if m.state != State.FOLLOW or (not c.grounded() and not c.is_swimming()) or c.drive == Vector3.ZERO or (d <= 5.5 and not m.broken):
		m.blocked_time = 0
		m.anchor = Vector3.INF
		return
	# 以路径目标方向的净进展计时，侧滑和来回挤动不算前进。
	var p: Vector3 = c.global_position
	if m.anchor == Vector3.INF or m.anchor.distance_to(m.waypoint) - p.distance_to(m.waypoint) >= minf(0.22, c.drive.length() * 0.4):
		m.anchor = p
		m.blocked_time = 0
		return
	m.blocked_time += delta
	if m.blocked_time >= 3 and m.retry <= 0:
		_place(c, m)


func _los(a: Vector3, b: Vector3, h: float) -> bool:
	var up := Vector3.UP * h
	var ray := PhysicsRayQueryParameters3D.create(a + up, b + up, 1, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _reachable(c, target: Vector3) -> bool:
	var a: Vector3 = c.global_position
	var cap: CapsuleShape3D = c.capsule.shape
	if not _los(a, target, cap.height * 0.55):
		return false
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.transform.origin = a + Vector3.UP * (cap.height / 2 + 0.025)
	q.motion = target - a
	q.collision_mask = 1
	q.exclude = [c.get_rid()]
	return c.get_world_3d().direct_space_state.cast_motion(q)[0] >= 0.999


func _route(c, m: Member, goal: Vector3) -> Vector3:
	m.broken = false
	if absf(c.global_position.y - goal.y) < 1.0 and _reachable(c, goal):
		return goal
	var nearest := -1
	var best := INF
	for i in range(trail.size() - 1, -1, -1):
		var dist: float = c.global_position.distance_to(trail[i].pos)
		if dist < best:
			best = dist
			nearest = i
	if nearest >= 0:
		for i in range(mini(nearest + 16, trail.size() - 1), nearest - 1, -1):
			var p: Vector3 = trail[i].pos
			if c.global_position.distance_to(p) > 0.22 and _reachable(c, p):
				return p
		# 台阶会挡住水平扫掠，交给脚底抬阶。
		if best < 0.6 and nearest + 1 < trail.size():
			return trail[nearest + 1].pos
	m.broken = true
	return goal


func _steer(c, dir: Vector3) -> Vector3:
	var push := Vector3.ZERO
	for other in members:
		if other == c or not other._map_visible:
			continue
		var gap: Vector3 = c.global_position - other.global_position
		if gap.length() < 1.35:
			push += gap.normalized() * (1.35 - gap.length()) * 1.6
	var a: Vector3 = c.global_position
	for angle in [-0.65, 0.0, 0.65]:
		var whisker := dir.rotated(Vector3.UP, angle)
		if not _los(a, a + whisker * 0.68, minf(0.48, c.capsule.position.y)):
			push += dir.cross(Vector3.UP) * (0.28 if angle >= 0 else -0.28)
	return (dir + push * FLAT).normalized()


func _decide(c, m: Member, d: float) -> void:
	c.autonomous = true
	if player.is_swimming() or c.is_swimming():
		if not core_options.get("companion_swim_follow", true):
			_stop(c, m)
			return
		if c.get_stance() != "stand":
			c.set_stance("stand")
		var offset: Vector3 = player.global_position - c.global_position
		if not c.is_swimming() or not player.is_underwater_diving():
			offset.y = 0.
		var distance := offset.length()
		m.waypoint = player.global_position
		m.broken = false
		m.sprinting = core_options.get("companion_sprint", true) and distance > SWIM_SPRINT
		c.running = m.sprinting and not player.is_underwater_diving()
		var spacing := DIVE_STOP if player.is_underwater_diving() else SWIM_STOP
		if m.state != State.FOLLOW:
			spacing = SWIM_START
		if not player.is_swimming():
			spacing = .45
		m.state = State.FOLLOW if distance > spacing else State.IDLE
		c.drive = Vector3.ZERO
		if m.state == State.FOLLOW:
			var direction := offset.normalized()
			if not c.is_swimming():
				direction = _steer(c, direction)
			c.drive = direction * (3.5 if c.running else 2.05)
		if c.is_swimming():
			for other in members:
				if other == c or not other.is_swimming():
					continue
				var away: Vector3 = (c.global_position - other.global_position) * FLAT
				if away.length() < SWIM_SEPARATION:
					c.drive += away.normalized() * (SWIM_SEPARATION - away.length()) * 2.
		return
	m.desired_stance = player.get_stance() if core_options.get("companion_stance", true) else "stand"
	if c.get_stance() != m.desired_stance:
		c.set_stance(m.desired_stance)
	var stand: bool = c.get_stance() == "stand"
	var room: bool = game.current_map == "room"
	var feet: Vector3 = player.global_position
	var forward: Vector3 = (player._body.global_basis.z * FLAT).normalized()
	var goal := feet
	var speed := 1.06
	c.gaze_offset = Vector3.ZERO
	c.watch_player = true
	m.sprinting = false
	if d > 4.2 or (m.state == State.FOLLOW and d > 2.8):
		m.state = State.FOLLOW
		m.idle_time = 0
		c.loco.clear_dance()
		var spread := clampf((d - 2.8) / 3.0, 0.0, 1.0)
		var side := (1 if m.slot_index % 2 else -1) * (0.65 if room else 0.88)
		side *= 1.0 + spread * (0.18 if room else 0.22) * (m.slot_index >> 1)
		var back := (1.52 if room else 1.86) + 0.12 * (m.slot_index >> 1)
		goal = _route(c, m, feet - forward * back + forward.cross(Vector3.UP) * side)
		m.sprinting = stand and core_options.get("companion_sprint", true) and (d > 7.0 or (player.velocity * FLAT).length() > 3)
		speed = 4.9 if m.sprinting else 1.06
		if not stand:
			speed = 0.24 if c.get_stance() == "prone" else 0.85
		speed *= float(core_options.get("companion_speed_scale", 1.))
		c.watch_player = d < 4
	else:
		if not stand or members.size() >= 6 or c.loco.dance_override != "":
			m.idle_time = 0
			m.state = State.IDLE
		if core_options.get("companion_wander", true) and m.state == State.IDLE and m.idle_time > 6 + m.slot_index:
			m.idle_time = 0
			var radius := randf_range(1.9, 2.75) if room else randf_range(2.65, 3.85)
			var candidate := _safe(c, feet + Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU) * radius)
			if candidate != Vector3.INF and c.global_position.distance_to(candidate) < 3.4:
				m.wander_time = 0
				m.wander = candidate
				m.state = State.WANDER
		if m.state != State.WANDER or m.wander_time > 5 \
				or c.global_position.distance_to(m.wander) < 0.16 or not _reachable(c, m.wander):
			m.state = State.IDLE
			c.drive = Vector3.ZERO
			c.running = false
			if m.idle_time > 3 and m.idle_time < 3.6:
				c.gaze_offset = forward.cross(Vector3.UP) * 0.65
			return
		goal = m.wander
		speed = 0.62
	m.waypoint = goal
	var diff: Vector3 = (goal - c.global_position) * FLAT
	if diff.length() < 0.05 and m.state == State.FOLLOW:
		diff = (feet - c.global_position) * FLAT
		if diff.length() < 0.05:
			diff = forward
		m.broken = true
	c.drive = _steer(c, diff.normalized()) * minf(speed, diff.length() * (2 if d > 25 else 8))
	c.running = m.sprinting


func depart() -> void:
	travelling = true
	_reset_trail()
	end_interaction(_partner, "map_switch")
	for c in members:
		if not c.is_dead():
			if c.is_on_exam_bed():
				c.leave_exam_bed()
			c.set_map_active(false)
			_refresh(c)


func arrive() -> void:
	for c in members:
		if not c.is_dead() and not c.is_queued_for_deletion():
			members[c].waiting = true
			_place(c, members[c])
	travelling = false


func _place(c, m: Member) -> void:
	m.retry = 0.75
	var p := _landing(c)
	if p == Vector3.INF:
		return
	c.global_position = p
	c.spawn_map = game.current_map
	c.set_map_active(true)
	c.finish_relocation()
	m.waiting = false
	_refresh(c)


func _landing(c) -> Vector3:
	for i in range(trail.size() - 1, -1, -1):
		if trail.back().arc - trail[i].arc > 2.8:
			break
		if trail.back().arc - trail[i].arc >= 2.0:
			var spot := _safe(c, trail[i].pos)
			if spot != Vector3.INF and (spot - player.global_position).length() >= 1.6:
				return spot
	for radius in [2.35, 2.75, 2.0, 1.65, 1.15, 0.85]:
		for i in 16:
			var spot := _safe(c, player.global_position + Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 16) * radius)
			if spot != Vector3.INF:
				return spot
	return Vector3.INF


func _safe(c, p: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var feet: Vector3 = player.global_position
	p.y = feet.y
	if p.distance_to(feet) < 0.75:
		return Vector3.INF
	for other in members:
		if other != c and other._map_visible and other.global_position.distance_to(p) < 1.15:
			return Vector3.INF
	if player.is_swimming():
		var ocean = get_tree().get_first_node_in_group("ocean_water")
		if not ocean or not ocean.is_in_water_bounds(p.x, p.z):
			return Vector3.INF
		var low: float = ocean.get_seabed_height_at(p.x, p.z) + .15
		var high: float = ocean.get_water_level_at(p.x, p.z) - 1.08
		if low > high:
			return Vector3.INF
		p.y = clampf(feet.y, low, high)
	else:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.4, p - Vector3.UP * 0.35, 1))
		if hit.is_empty() or hit.normal.y <= 0.7 or absf(hit.position.y - feet.y) > 0.18:
			return Vector3.INF
		p = hit.position + Vector3.UP * 0.025
	if not _los(feet, p, minf(0.85, c.capsule.position.y)):
		return Vector3.INF
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = c.capsule.shape
	query.collision_mask = 3
	query.exclude = [c.get_rid()]
	query.transform.origin = p + c.capsule.position
	return p if space.intersect_shape(query, 1).is_empty() else Vector3.INF
