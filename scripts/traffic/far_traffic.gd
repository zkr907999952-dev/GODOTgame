extends RefCounted
## Map-only traffic. Share the road geometry without joining the local queues,
## intersection reservations, driver pool, physics or pathfinding budget.
const Routes = preload("traffic_routes.gd")
const STEP := .25

class Agent:
	var track: Routes.Track
	var s: float
	var pace: float

var agents: Array[Agent] = []
var _elapsed := 0.
var _count := -1
var _rng := RandomNumberGenerator.new()


func reset() -> void:
	agents.clear()
	_count = -1
	_elapsed = 0.


func _seed(routes: Routes, exits: Dictionary, count: int) -> void:
	reset()
	_count = count
	if count == 0:
		return
	_rng.seed = 208
	# Stratify by total drivable length so long peripheral roads get cars too.
	var total := 0.
	for lane in routes.lanes:
		if not exits[lane.lane].is_empty():
			total += lane.length
	if total <= 0.:
		return
	var stride := total / count
	var offset := 0.
	for lane in routes.lanes:
		if exits[lane.lane].is_empty():
			continue
		while agents.size() < count and (agents.size() + .5) * stride < offset + lane.length:
			var agent := Agent.new()
			agent.track = lane
			agent.s = (agents.size() + .5) * stride - offset
			agent.pace = _rng.randf_range(.65, .95)
			agents.append(agent)
		offset += lane.length


func tick(dt: float, routes: Routes, exits: Dictionary, count: int, speed: float) -> bool:
	if count != _count:
		_seed(routes, exits, count)
		return true
	_elapsed += dt
	if _elapsed < STEP:
		return false
	_elapsed -= STEP
	for agent in agents:
		var track := agent.track
		agent.s += track.limit * speed * agent.pace * STEP
		while agent.s >= track.length:
			agent.s -= track.length
			if track.target >= 0:
				track = routes.lanes[track.target]
			else:
				var choices: Array = exits[track.lane]
				var next: int = choices[_rng.randi_range(0, choices.size() - 1)]
				track = routes.turns[Vector2i(track.lane, next)]
		agent.track = track
	return true
