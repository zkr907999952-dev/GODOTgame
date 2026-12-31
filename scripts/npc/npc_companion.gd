extends RefCounted

const Agent = preload("res://scripts/npc/npc_agent.gd")
const State = Agent.State
const ACTIONS := {"交谈":"talk", "环顾":"look", "抱臂":"fold_arms"}
var sp: Node3D
var clones: Node
var candidate: Agent
var watching := {}
var trail: Array[Vector3] = []
var pending := ""
var last_action := ""
var refresh := 0.
var elapsed := 0.
var travelling := false
var retry := {}
var stalled := {}
var options: Dictionary:
	get: return sp.core_options
var center: Vector3:
	get: return sp._player.global_position


func _init(owner_node: Node3D) -> void:
	sp = owner_node


func count() -> int:
	var n := 0
	for a: Agent in sp.agents:
		if a.recruited:
			n += 1
	return n


func forget(a: Agent) -> void:
	watching.erase(a)
	retry.erase(a)
	stalled.erase(a)
	if candidate == a:
		candidate = null


func depart() -> void:
	stalled.clear()
	travelling = true
	candidate = null
	trail.clear()
	pending = ""
	last_action = ""
	for a: Agent in sp.agents:
		if a.state in [State.WATCH, State.ATTEND]:
			a.end_reaction()
		if a.recruited:
			a.set_active(false)
	watching.clear()


func arrive() -> void:
	travelling = false
	for a: Agent in sp.agents:
		if a.recruited:
			_place(a)


func _place(a: Agent) -> void:
	if not clones:
		return
	var point: Vector3 = clones._landing(a)
	retry[a] = .8
	if point.is_finite():
		a.global_position = point
		a.velocity = Vector3.ZERO
		a._direction = Vector3.ZERO
		stalled.erase(a)
		a.set_active(true)
		a.reset_physics_interpolation()


# Combat clips also use begin_interaction.
func _attracts(kind: String) -> bool:
	return kind not in ["pair_dagger_belly", "pair_stomp_belly"] and not kind.begins_with("pair_belly_strike_")


func started(kind: String) -> void:
	if sp.city_active and options.get("npc_watch", true) and options.get("npc_crowd_pair", true) and _attracts(kind):
		pending = kind


func _action() -> String:
	var kind := pending
	pending = ""
	if options.get("npc_crowd_pair", true):
		if not kind.is_empty():
			return kind
		if clones and clones._partner and _attracts(clones._kind):
			return clones._kind
	if options.get("npc_crowd_tools", true) and sp._player.has_method("get_vagina_mode"):
		var mode: Node = sp._player.get_vagina_mode()
		if mode and mode.is_active() and mode.is_subject(sp._player) and mode.tool_controller():
			return mode.current_tool()
		var rig: Node = sp._player.get_organs()
		if rig and ((rig.interact_mode == "fist" and rig.tools.fist_depth > .01) or (rig.interact_mode == "navel" and rig.navel_insert > .01)):
			return rig.interact_mode
	return ""


func _free(a: Agent) -> bool:
	return not a.is_dead() and not a.swimmer and not a.on_duty and not a.drawn and a.recovery == Agent.Recovery.NONE and a.dodge_left <= 0. and a.hit_left <= 0. and a.state not in [State.FLEE, State.BUMP, State.WITHDRAW]


func _sees(a: Agent) -> bool:
	return sp.vision.can_see(sp.get_world_3d().direct_space_state, a.global_position + Vector3.UP * 1.5, -a.global_basis.z, center + Vector3.UP * 1.2)


func can_recruit(a: Agent) -> bool:
	return options.get("npc_recruit", true) and count() < int(options.get("npc_companion_max", 4)) and (
			a.state != State.SURRENDER or options.get("npc_force_recruit", true))


func _eligible(a: Agent, full := false) -> bool:
	if not _free(a):
		return false
	if a.recruited:
		return true
	if a.state == State.SURRENDER:
		return options.get("npc_force_undress", true) or (not full and can_recruit(a))
	if full or not options.get("npc_recruit", true):
		return false
	return a.recruitable and a.injury.is_empty() and _sees(a)


func _target() -> Agent:
	var cam := sp.get_viewport().get_camera_3d()
	if not cam or (clones and (clones._partner or sp._player.input_locked)):
		return null
	if clones and clones.game and not clones._player_ready():
		return null
	var full := count() >= int(options.get("npc_companion_max", 4))
	var reach: float = options.get("npc_recruit_range", 2.2)
	var best: Agent
	var score := INF
	var forward := -cam.global_basis.z
	for a: Agent in sp.agents:
		if not a.visible or a.global_position.distance_squared_to(center) > reach * reach:
			continue
		var offset := a.global_position - cam.global_position
		offset.y += clampf(forward.y * forward.dot(offset) - offset.y, .35, 1.7)
		var dot := forward.dot(offset.normalized())
		var cost := (1. - dot) * 100. + a.global_position.distance_to(center) * .1
		if dot <= .98 or cost >= score or not _eligible(a, full):
			continue
		if sp.vision.clear_sight(sp.get_world_3d().direct_space_state, cam.global_position, cam.global_position + offset):
			best = a
			score = cost
	return best


func command(a: Agent, action: String) -> void:
	if not is_instance_valid(a) or a != candidate or a != _target():
		return
	if a.undressing():
		return
	if action in ["脱下衣物", "全部脱衣"]:
		a.start_undress(action == "脱下衣物")
	elif action == "招募伙伴" or action == "强制招募":
		if not can_recruit(a) or a.recruited or (action == "强制招募") != (a.state == State.SURRENDER):
			return
		forget(a)
		a._interrupt()
		a.home = a.global_position
		a.recruited = true
		a.state = State.FOLLOW
		a.update_lod(0.)
	elif a.recruited and action == "解除伙伴":
		forget(a)
		a.recruited = false
		a.room_return = not sp.city_active
		a._interrupt()
		a._escape = (a.global_position - center).slide(Vector3.UP).normalized()
		a._reaction_left = 2.
		a.state = State.WITHDRAW
	elif a.recruited and ACTIONS.has(action) and options.get("npc_companion_actions", true):
		a.social_move(State.FOLLOW, a.global_position, center, .1)
		a._begin(ACTIONS[action], options.get("npc_companion_duration", 5.))


func _watch(a: Agent, event: bool, dt: float) -> void:
	var limit := int(options.get("npc_crowd_max", 8))
	var distance := a.global_position.distance_to(center)
	var info: Dictionary = watching.get(a, {})
	if not info.is_empty():
		info.left -= dt
		if info.slot >= limit or info.origin.distance_to(center) > float(options.get("npc_crowd_limit", 12.)) or info.left <= 0. or not options.get("npc_watch", true):
			watching.erase(a)
			a.end_reaction()
			return
	if event and distance <= float(options.get("npc_crowd_radius", 25.)) and (not info.is_empty() or watching.size() < limit) and _sees(a):
		if info.is_empty():
			var used := {}
			for other in watching.values():
				used[other.slot] = true
			var best := INF
			for i in limit:
				var cost := (center + Vector3.RIGHT.rotated(Vector3.UP, TAU*i/limit) - a.global_position).length_squared()
				if not used.has(i) and cost < best:
					best = cost
					info = {"slot":i, "origin":center, "anchor":center}
			watching[a] = info
		info.left = float(options.get("npc_crowd_patience", 20.)) * (1. + .25 * info.slot / limit)
	if info.is_empty():
		return
	if options.get("npc_crowd_follow", true) and info.anchor.distance_to(center) > 1.8:
		info.anchor = center
	var point: Vector3 = info.anchor + Vector3.RIGHT.rotated(Vector3.UP, TAU * info.slot / limit) * float(options.get("npc_crowd_ring", 3.))
	a.social_move(State.WATCH, point, center, .25)


func _follow(a: Agent, index: int, dt: float) -> void:
	if a.pair_active or a.undressing():
		return
	retry[a] = float(retry.get(a, 0.)) - dt
	var distance := a.global_position.distance_to(center)
	if not a.visible or distance > 18.:
		if retry[a] <= 0.:
			_place(a)
		return
	var spacing := float(options.get("npc_companion_follow_distance", 2.5)) + index * .95
	# If a corner or obstacle traps the follower, retry a safe landing.
	if distance > spacing + 2.:
		var progress: Dictionary = stalled.get(a, {"pos":a.global_position, "time":0.})
		if a.global_position.distance_to(progress.pos) > .8:
			progress.pos = a.global_position
			progress.time = 0.
		progress.time += dt
		stalled[a] = progress
		if progress.time > 4. and retry[a] <= 0.:
			_place(a)
			return
	else:
		stalled.erase(a)
	var goal := center
	if distance > spacing + .25:
		for sample in trail:
			if sample.distance_to(center) >= spacing - .5:
				goal = sample
				break
	else:
		goal = a.global_position
	if distance > spacing + 2. and not a.activity.is_empty():
		a._finish_activity()
	a.social_move(State.FOLLOW, goal, center, .25)


func tick(delta: float) -> void:
	elapsed += delta
	if elapsed < .09999 or travelling:
		return
	var dt := elapsed
	elapsed = 0.
	if sp.agents.is_empty():
		pending = ""
		candidate = null
		return
	var fresh := not pending.is_empty()
	var action := _action() if sp.city_active and options.get("npc_watch", true) else ""
	refresh -= dt
	var event := not action.is_empty() and (action != last_action or refresh <= 0. or fresh)
	last_action = action
	if event:
		refresh = options.get("npc_crowd_refresh", 2.)
	candidate = _target()
	if trail.is_empty() or trail.front().distance_to(center) > .35:
		trail.push_front(center)
		if trail.size() > 48:
			trail.pop_back()
	var index := 0
	for a: Agent in sp.agents:
		if not sp.city_active and not a.recruited:
			continue
		if a.recruited and not a.visible:
			_follow(a, index, dt)
			index += 1
			continue
		if not _free(a) or a.state == State.SURRENDER or (not a.recruited and not a.injury.is_empty()):
			watching.erase(a)
			if a.state in [State.ATTEND, State.WATCH]:
				a.end_reaction()
			if a == candidate and a.state == State.SURRENDER:
				a._reaction_left = maxf(.75, a._reaction_left)
			continue
		if a.recruited:
			_follow(a, index, dt)
			index += 1
		elif a == candidate:
			watching.erase(a)
			a.social_move(State.ATTEND, a.global_position, center, .1)
		else:
			if a.state == State.ATTEND:
				a.end_reaction()
			if event or watching.has(a):
				_watch(a, event, dt)
