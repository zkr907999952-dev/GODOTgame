extends "res://scripts/tests/v0647_npc_damage_check.gd"

const Melee = preload("res://scripts/melee_combat.gd")


func lane(x: float, rise: float, options: Dictionary, can_pass: bool, ceiling := false) -> void:
	var start := Vector3(x, 0., 0.)
	var curb := box(start + Vector3(0., rise / 2., -1.5), Vector3(3., rise, .4))
	var roof: StaticBody3D
	if ceiling:
		roof = box(start + Vector3(0., 1.95, -1.), Vector3(3., .1, 3.))
	var a: Agent = preload("res://scenes/npc/pedestrian.tscn").instantiate()
	root.add_child(a)
	var graph := Agent.Graph.new()
	graph.positions.append(start + Vector3.FORWARD * 6.)
	a.core_options = options
	a.activate(graph, sp.rng, start, 0, "female", "tourist", {}, true)
	a.state = Agent.State.WALK
	var peak := 0.
	for tick in 260:
		await physics_frame
		if a.think_due():
			a.think()
		if a.state == Agent.State.RECOVER:
			break
		a.move_tick(DT)
		peak = maxf(peak, a.position.y)
		if a.position.z < -2.6:
			break
	print("curb ", rise, " ", options, " roof=", ceiling, " peak=", peak, " at=", a.position)
	if can_pass:
		check(peak >= rise and a.position.z < -2.6 and a.is_on_floor(), "cross and land " + str(rise))
	else:
		check(peak < .05 and a.state == Agent.State.RECOVER, "safe fallback " + str(rise))
	a.free()
	curb.free()
	if roof:
		roof.free()


func strike(player, kick: bool) -> float:
	var m: Melee = player.melee
	var forward := Basis(Vector3.UP, player._yaw) * Vector3.FORWARD
	var reach := 0.
	check(player.attack(kick), "attack")
	var name := m.current
	while m.current != "":
		await physics_frame
		if m.current == "" or m.elapsed < m._clip.events.hit[0] or m.elapsed > m._clip.events.hit[1]:
			continue
		var xf := m._query.transform
		var half := m._volume.height * .5 - m._volume.radius
		var tip := forward.dot(xf.origin - player.global_position) + half * absf(forward.dot(xf.basis.y))
		reach = maxf(reach, tip + m._volume.radius)
	print(name, " reach=", reach)
	return reach


func combat() -> void:
	var player = preload("res://scenes/characters/tifa.tscn").instantiate()
	var host := Node3D.new()
	root.add_child(host)
	host.add_child(player)
	player.set_play_mode(1)
	for i in 12:
		await physics_frame
	var target: Agent = preload("res://scenes/npc/pedestrian.tscn").instantiate()
	root.add_child(target)
	target.factory = Agent.Factory.new()
	var desc := target.factory.build_appearance(661, "female", "tourist", {})
	var forward := Basis(Vector3.UP, player._yaw) * Vector3.FORWARD
	target.activate(Agent.Graph.new(), sp.rng, player.position + forward * 1.10, 0, "female", "tourist", desc, true)
	target.core_options.npc_kick_ragdoll = false
	var punch := 0.
	for id in Melee.PUNCH:
		punch = maxf(punch, await strike(player, false))
	check(target.hp == 100. and punch < .8, "punch unchanged")
	player.melee.core_options = {"melee_kick_extend": false}
	var old := await strike(player, true)
	check(target.hp == 100., "old kick misses")
	player.melee._remaining = 0.
	player.melee.core_options.clear()
	for id in Melee.KICK:
		var reach := await strike(player, true)
		check(reach > punch and reach > 1., id + " reaches beyond punches")
		if id == Melee.KICK[0]:
			check(absf(reach - old - .25) < .01, "extra forward reach")
			check(target.hp == 77., "single hit at 1.10 m")
	target.free()
	host.queue_free()
	await process_frame


func run() -> void:
	gun.free()
	hero.free()
	sp.rng.seed = 203
	box(Vector3(0,-.1,0), Vector3(50,.2,50))
	await lane(-9., .12, {}, true)
	await lane(-6., .30, {}, true)
	await lane(-3., .40, {"npc_step_height":.4}, true)
	await lane(0., .24, {}, true)
	await lane(3., .24, {"npc_step_up":false}, false)
	await lane(6., .24, {"npc_step_height":.15}, false)
	await lane(9., .36, {"npc_step_height":.4}, true)
	await lane(12., .24, {}, false, true)
	await lane(15., .6, {}, false)
	await combat()
	sp.free()
	print("npc_step_kick_check: fails=", fails)
	quit(int(fails > 0))
