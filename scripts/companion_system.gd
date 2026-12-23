extends Node
## 身份属于分身槽位。只缓存节点，不缓存附身会交换的 rig。
signal companion_changed(clone: Node, enabled: bool)
signal interaction_ended(clone: Node, kind: String, reason: String)

enum State { SUSPENDED, IDLE, WANDER, FOLLOW, INTERACT }

class Member:
	var state := State.SUSPENDED
	var desired_stance := "stand"
	var sprinting := false
	var blocked_time := 0.0
	var slot_index := 0
	var weapon_stowed := false

var game: Node
var player: Node
var members := {}
var _registered: Array[Node] = []
var _near: Node
var _partner: Node
var _kind := ""
var context := {}
var travelling := false


func setup(g: Node, p: Node) -> void:
	game = g
	player = p
	game.possession.possessed.connect(_possessed)
	player.get_health().died.connect(func(_info): end_interaction(_partner, "death"))


func register(c: Node) -> void:
	_registered.append(c)
	c.tree_exiting.connect(_remove.bind(c), CONNECT_ONE_SHOT)
	c.health.died.connect(_died.bind(c))
	if c.companion:
		set_companion(c, true)


func _remove(c: Node) -> void:
	_registered.erase(c)
	if _near == c:
		_near = null
	members.erase(c)
	end_interaction(c, "removed")


func _died(_info: Dictionary, c: Node) -> void:
	if members.has(c):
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
	c.companion = enabled
	if enabled:
		var m := Member.new()
		var used := {}
		for other in members:
			used[members[other].slot_index] = true
		while used.has(m.slot_index):
			m.slot_index += 1
		m.desired_stance = c.get_stance()
		members[c] = m
		c.stow_weapon(true)
		_refresh(c)
	else:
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
	if not current(c) or c.is_dead() or c.is_ragdoll() or c.is_getting_up() or c.is_on_exam_bed():
		return false
	var vm: Node = c.get_vagina_mode()
	return not (c.surgery.is_active() or c.actions.busy() or c.hit_react.is_active() or c.hit_react.is_covering() \
		or c.organs.is_dragging() or c.organs.navel_pose_t() >= 0 or (vm and vm.is_active()) \
		or player.get_corpse_drag().grabbed_body == c)


func companion_can_follow(c: Node) -> bool:
	return is_companion(c) and c != _partner and idle(c) and _player_ready()


func companion_candidate() -> Node:
	var focus := get_viewport().gui_get_focus_owner()
	if _registered.is_empty() or _partner or not _player_ready() or player.input_locked \
			or game._hud.is_panel_open() or game._hud.is_wheel_open() or focus is LineEdit or focus is TextEdit:
		return null
	var best: Node
	var score := INF
	var cam := get_viewport().get_camera_3d()
	var forward := -cam.global_basis.z if cam else Vector3.ZERO
	var origin: Vector3 = player.global_position + Vector3.UP
	for c in _registered:
		if not current(c) or c.is_dead():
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
	_near = best
	return best


func interacting_with(c: Node) -> bool:
	return c != null and c == _partner


func can_interact(c: Node, _kind_hint := "") -> bool:
	return _partner == null and companion_can_follow(c)


func begin_interaction(c: Node, kind: String, ctx := {}) -> bool:
	if not can_interact(c, kind):
		return false
	_partner = c
	_kind = kind
	context = ctx
	_refresh(c)
	return true


func end_interaction(c: Node, reason := "") -> void:
	if not _partner or c != _partner:
		return
	var kind := _kind
	_partner = null
	_kind = ""
	context = {}
	if members.has(c):
		_refresh(c)
	interaction_ended.emit(c, kind, reason)


func _possessed(_c: Node) -> void:
	end_interaction(_partner, "possess")
	for c in members:
		members[c].desired_stance = c.get_stance()
		_refresh(c)


func _refresh(c: Node) -> void:
	var m: Member = members[c]
	m.weapon_stowed = c.held_weapon != ""
	m.state = State.INTERACT if c == _partner else (State.IDLE if companion_can_follow(c) else State.SUSPENDED)
	if m.state != State.IDLE:
		m.blocked_time = 0.0
		m.sprinting = false


func _physics_process(_delta: float) -> void:
	for c in members:
		_refresh(c)


func depart() -> void:
	travelling = true
	end_interaction(_partner, "map_switch")
	for c in members:
		if not c.is_dead():
			if c.is_on_exam_bed():
				c.leave_exam_bed()
			c.set_map_active(false)
			_refresh(c)


func arrive() -> void:
	var taken: Array[Vector3] = []
	for c in members:
		if c.is_dead() or c.is_queued_for_deletion():
			continue
		var point := _landing(taken)
		if point == Vector3.INF:
			push_warning("伙伴落点不足，保留隐藏槽位")
			continue
		taken.append(point)
		c.global_position = point
		c.reset_physics_interpolation()
		c.spawn_map = game.current_map
		c.set_map_active(true)
	travelling = false


func _landing(taken: Array[Vector3]) -> Vector3:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.33
	cap.height = 1.74
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = cap
	query.collision_mask = 1 | 2
	var feet: Vector3 = player.global_position
	for radius in [0.95, 1.75, 2.55, 3.35, 4.15]:
		for i in 24:
			var p: Vector3 = feet + Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 24) * radius
			var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.4, p - Vector3.UP * 0.35, 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y < 0.92 or absf(hit.position.y - feet.y) > 0.18:
				continue
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(feet + Vector3.UP, p + Vector3.UP, 1, [player.get_rid()])).is_empty():
				continue
			p = hit.position + Vector3.UP * 0.025
			var clear := true
			for other in taken:
				if p.distance_to(other) < 0.75:
					clear = false
					break
			query.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 0.88)
			if clear and space.intersect_shape(query, 1).is_empty():
				return p
	return Vector3.INF
