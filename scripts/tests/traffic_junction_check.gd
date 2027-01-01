extends SceneTree

const Traffic = preload("res://scripts/traffic/city_traffic_system.gd")
const Settings = preload("res://scripts/game_settings.gd")
const Manager = preload("res://scripts/traffic/intersection_manager.gd")
const Agent = preload("res://scripts/npc/npc_agent.gd")
const Light = Manager.Light

class Game extends Node:
	var settings := Settings.new()
	var npc_spawner := preload("res://scripts/npc/npc_spawner.gd").new()
	var vehicle_system := {"occupied": null, "vehicles": []}
	var _player := CharacterBody3D.new()
	var _busy := false

var game := Game.new()
var t := Traffic.new()
var j := t.junctions
var fails := 0
var horns := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails <= 15:
			print("FAIL ", label)


func car(source: int, target: int, distance := .3, speed := 0.) -> Traffic.Car:
	var c := Traffic.Car.new()
	c.track = t.routes.lanes[source]
	c.path = PackedInt64Array([source, target])
	c.half = 2.
	c.s = c.track.length - c.half - distance
	c.speed = speed
	c.pose = c.track.pose(c.s)
	t._insert(c, c.track)
	t.cars.append(c)
	return c


func clear_cars() -> void:
	while not t.cars.is_empty():
		t._release(t.cars.back())
	t.pool.clear()
	j.time = 0.


func tick() -> void:
	j.arbitrate(t.cars, .1, t._detour)


func signals() -> void:
	for phase in [[0., Light.GREEN, Light.RED], [24., Light.YELLOW, Light.RED],
			[27., Light.RED, Light.RED], [28., Light.RED, Light.GREEN],
			[46., Light.RED, Light.YELLOW], [49., Light.RED, Light.RED], [50., Light.GREEN, Light.RED]]:
		j.time = phase[0]
		check(j.light(true) == phase[1] and j.light(false) == phase[2], "phase %s" % phase[0])
	var main: Traffic.Track = t.routes.turns[Vector2i(26,34)]
	var right: Traffic.Track = t.routes.turns[Vector2i(39,34)]
	check(main.main_phase and not right.main_phase and not t.graph.signals[7].protected_left.enabled, "approach groups")
	check(not j.permits(right, 8., 1., 0.), "no right on red")
	j.time = 24.
	check(j.permits(main, 10., 12., 0.) and not j.permits(main, 10., 25., 0.), "yellow braking distance")
	j.time = 29.
	var c := car(26, 34, 15., 8.)
	for i in 70:
		tick()
		t._advance(c, .1)
	check(c.track.target < 0 and c.speed < .01 and c.s+c.half < c.track.length and c.waiting == 0., "red line, no deadlock")
	clear_cars()
	t.graph.junctions[7].control = "stop"
	c = car(26,34,.3,.5)
	for i in 15:
		tick()
	check(c.reserved == null and c.stopped == 0., "rolling stop rejected")
	c.speed = 0.
	for i in 9:
		tick()
	check(c.reserved == null, "stop dwell")
	tick()
	tick()
	check(c.reserved == main, "full stop released")
	t.graph.junctions[7].control = "signal"
	clear_cars()


func reservations() -> void:
	var left := car(36,38)
	var straight := car(26,34)
	tick()
	check(straight.reserved != null and left.reserved == null, "main straight beats conflicting left")
	j.time += t._cfg.reservation + .1
	tick()
	check(straight.reserved == null and left.reserved != null, "expired before entry")
	j.release(left)
	left.waiting = 3.*t._cfg.deadlock_wait
	tick()
	check(left.reserved != null and straight.reserved == null, "aging")
	for i in 20:
		t._advance(left, .1)
	j.time += 10.
	tick()
	check(left.track.target == 38 and left.reserved == left.track and straight.reserved == null, "in junction never expires")
	clear_cars()
	straight = car(26,34)
	var other := car(36,28)
	tick()
	check(straight.reserved != null and other.reserved != null, "compatible movements")
	var tail := car(34,42, t.routes.lanes[34].length-5.)
	tick()
	check(straight.reserved == null and straight.denied, "blocked exit revokes approach")
	t._release(tail)
	j.release(other)
	straight.waiting = 8.
	j.recover({straight:other, other:straight}, t._detour)
	check(straight.path[1] == 38 and straight.boost and other.path[1] == 28, "cycle releases just one by alternate exit")
	clear_cars()


func crossings() -> void:
	var graph := game.npc_spawner.graph
	var agent: Agent = game.npc_spawner._acquire()
	agent._graph = graph
	agent._last = 38
	agent._route.assign([21])
	agent.state = Agent.State.WALK
	agent.position = graph.positions[38]
	var edge := agent.crossing_edge()
	check(edge == Vector2i(21,38) and j.walks.size() == graph.crossing_count(), "shared sidewalk edges")
	j.time = 30.
	agent._steer(.2)
	check(agent._direction == Vector3.ZERO and j.active_walks.is_empty(), "pedestrian red")
	j.time = 1.
	check(graph.crossing_gate.call(agent,edge), "pedestrian green")
	var turning := car(26,38)
	tick()
	check(j.walks[edge].occupied and turning.denied and not turning.reserved, "right turn checks destination stripe")
	j.time = 28.
	check(j.request(agent,edge), "finish after phase change")
	agent.state = Agent.State.WAIT
	tick()
	check(j.active_walks.is_empty() and turning.waiting == 0., "occupancy released, no deadlock")
	clear_cars()
	agent.state = Agent.State.WALK
	agent._last = 31
	agent._route.assign([32])
	edge = agent.crossing_edge()
	var w: Manager.Walk = j.walks[edge]
	var lane := t.routes.lanes[253]
	check(w.junction < 0 and w.tracks.has(lane), "uncontrolled crossing")
	var c := car(253, t._exits[253][0], lane.length-w.tracks[lane]+4., 10.)
	check(not j.request(agent,edge) and w.requested and not w.occupied, "too late to stop")
	check(j.walk_gap(c, lane, -c.s) == INF, "committed car clears")
	c.s -= 20.
	check(j.walk_gap(c, lane, -c.s) < INF and j.request(agent,edge), "distant car yields to request")
	c.s = w.tracks[lane]-12.
	c.pose = lane.pose(c.s)
	t._advance(c, .1)
	check(c.emergency and c.speed <= 9.26, "crossing TTC")
	for i in 40:
		t._advance(c, .1)
	check(c.speed < .01 and c.s + c.half < w.tracks[lane], "stopped before occupied crossing")
	agent.free()
	tick()
	check(j.active_walks.is_empty(), "despawn clears occupancy")
	clear_cars()


func reactions() -> void:
	var c := car(26,34,35.,10.)
	var lead := car(26,34,21.)
	t._advance(c, .1)
	check(c.emergency and c.speed <= 9.26, "sudden stop TTC")
	t._release(lead)
	var forward := -c.pose.basis.z
	t._center = c.pose.origin + forward * 11.
	c.speed = 10.
	t._advance(c,.1)
	check(c.emergency and c.speed <= 9.26, "player in lane")
	var side := c.pose.basis.x
	check(t._hazard(c, t._center+side*4., Vector3.ZERO,.4).x == INF, "sidewalk clear")
	check(t._hazard(c, t._center+side*4., -side*4.,.4).y <= 1.5, "entering path")
	check(t._hazard(c, t._center+Vector3.UP*6., Vector3.ZERO,.4).x == INF, "overpass clear")
	for i in 80:
		t._advance(c,.1)
	check(horns == 1 and c.speed < .1 and c.player_wait >= 3., "wait and honk once")
	for i in 30:
		t._advance(c,.1)
	check(c.changing != null or c.track.lane != 26 or c.path[1] != 34, "long block reroute")
	clear_cars()


func endurance() -> void:
	t.rng.seed = 202
	game._player.position = Vector3(-742.,10.,-253.)
	var stopped := {}
	var longest := 0
	var entered := {}
	var conflicts := 0
	var passages := 0
	for frame in 6000:
		game.settings.clock.seconds = 43200. + frame * 3.
		t._process(.1)
		for c in t.cars:
			stopped[c] = stopped.get(c,0)+1 if c.speed < .1 else 0
			longest = maxi(longest, stopped[c])
			if c.track.target < 0:
				continue
			if c.previous.origin != c.pose.origin and c.s < c.speed * .1:
				passages += 1
				entered[c.track.junction] = true
			if c.reserved != c.track:
				conflicts += 1
			for owner in j.grants[c.track.junction]:
				if owner != c and (owner.reserved.curve_id in c.track.conflicts or owner.reserved.target == c.track.target):
					conflicts += 1
		if frame % 600 == 599:
			check(passages > 10, "continued flow minute %d" % ((frame+1)/600))
			passages = 0
	print("600 s junctions=",entered.size()," conflicts=",conflicts," longest stationary s=",longest*.1)
	check(entered.size() >= 5 and conflicts == 0 and longest < 1800, "ten-minute progress")
	check(is_equal_approx(j.time,600.), "simulation clock independent of world time")


func run() -> void:
	root.add_child(game)
	game.add_child(game._player)
	game.add_child(game.npc_spawner)
	game.npc_spawner.graph.load_graph()
	game.add_child(t)
	t.setup(game, Traffic.Graph.new())
	t.set_city_active(true)
	t.horn_requested.connect(func(_p): horns += 1)
	signals()
	reservations()
	crossings()
	reactions()
	endurance()
	t.set_city_active(false)
	check(not game.npc_spawner.graph.crossing_gate.is_valid() and j.active_walks.is_empty(), "gate detached")
	game.settings.clock.free()
	game.settings.free()
	game.free()
	print("traffic_junction_check: fails=", fails)
	quit(int(fails > 0))
