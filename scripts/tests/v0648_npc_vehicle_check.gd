extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Spawner = preload("res://scripts/npc/npc_spawner.gd")
const DT := 1. / 60.
var fails := 0
var sp := Spawner.new()
var hero := CharacterBody3D.new()

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)

func box(pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	body.position = pos
	root.add_child(body)
	return body

func spawn(pos: Vector3, model := true) -> Agent:
	var a := sp._acquire()
	var kind: String = sp.graph.categories[0]
	var desc := sp._factory.build_appearance(646, "female", kind, {}) if model else {}
	a.activate(sp.graph, sp.rng, pos, 0, "female", kind, desc, true)
	sp.agents.append(a)
	return a


func run() -> void:
	root.add_child(hero)
	hero.position = Vector3(15,0,0)
	root.add_child(sp)
	sp.setup(hero)
	sp.set_physics_process(false)
	sp.graph.load_graph()
	sp.graph._boxes.clear() # Flat test floor has no city obstacles.
	sp.rng.seed = 648
	box(Vector3(0,-.1,0),Vector3(50,.2,50))
	var system := VehicleSystem.new()
	root.add_child(system)
	system.set_physics_process(false)
	sp.vehicle_system = system
	var car := preload("res://scenes/vehicles/car.tscn").instantiate() as CarController
	car.position = Vector3(0,0,-8)
	root.add_child(car)
	car.set_physics_process(false)
	var a := spawn(Vector3(.5,0,0))
	await physics_frame
	await physics_frame
	var settings := preload("res://scripts/game_settings.gd").new()
	check(settings.npc_vehicle_hits and settings.npc_vehicle_dodge, "defaults")
	settings.clock.free()
	settings.free()
	for i in 250:
		check(Agent.vehicle_damage(i*.1) <= Agent.vehicle_damage((i+1)*.1), "monotone")
	check(Agent.vehicle_damage(3.) > 0. and Agent.vehicle_damage(3.) < 20., "light")
	check(Agent.vehicle_damage(8.) > 35. and Agent.vehicle_damage(8.) < 65., "moderate")
	check(Agent.vehicle_damage(14.) >= 100. and Agent.vehicle_damage(100.) <= 120., "lethal cap")
	car.linear_velocity = Vector3.BACK * 8.
	sp._vehicle_tick(DT, true)
	check(a.dodge_left == 0., "unoccupied")
	system.occupied = car
	sp.vehicle_dodge = false
	sp._vehicle_tick(DT, true)
	check(a.dodge_left == 0., "dodge off")
	sp.vehicle_dodge = true
	sp.set_reactions(false, false)
	a.rotation.y = PI
	sp._vehicle_tick(DT, true)
	check(a.dodge_left == 0., "facing away")
	a.rotation.y = 0.
	sp._vehicle_tick(DT, true)
	check(a.dodge_left > 0. and a._direction.dot(Vector3.RIGHT) > .99, "reverse approach dodge away")
	for i in 36:
		sp._tick_agents(DT, Vector3.ZERO)
	check(a.dodge_left == 0. and a.state == Agent.State.FLEE and a.position.x > 1.5, "sidestep then flee")
	sp._release(a)
	a = spawn(Vector3.ZERO)
	car.position = Vector3(0,0,-1)
	sp.vehicle_hits = false
	sp._vehicle_tick(DT, false)
	check(a.hp == 100., "damage off")
	sp.vehicle_hits = true
	car.linear_velocity = Vector3.BACK * 1.9
	sp._vehicle_tick(DT, false)
	check(a.hp == 100. and not a.ragdoll.sim, "low speed")
	car.linear_velocity = Vector3.BACK * 3.
	a.velocity = Vector3.BACK * 1.5
	sp._vehicle_tick(DT, false)
	check(a.hp == 100., "relative speed below threshold")
	a.velocity = Vector3.ZERO
	for speed in [3., 8., 11., 14.]:
		car.linear_velocity = Vector3.BACK * speed
		sp._vehicle_tick(DT, false)
		check(a.ragdoll.sim != null and a.hp < 100., "ragdoll at " + str(speed))
		var hp := a.hp
		sp._vehicle_tick(DT, false)
		check(a.hp == hp, "contact cooldown")
		if speed >= 14.:
			check(a.is_dead() and a.state == Agent.State.DEAD, "fatal")
		else:
			car.position.z = 12.
			await physics_frame
			await physics_frame
			var got_up := false
			var down := false
			for i in 600:
				if speed == 8.:
					await physics_frame
				a.move_tick(DT)
				a.advance_animation(DT)
				down = down or a.player.current_animation == "life/lie_idle"
				got_up = got_up or a.player.current_animation == "life/getup"
				if a.recovery == Agent.Recovery.NONE:
					break
			check(down and not a.ragdoll.sim and a.recovery == Agent.Recovery.NONE, "settled and down")
			check(a.state == Agent.State.FLEE, "resumed flee")
			var before := a.global_position
			for i in 18:
				if a.think_due():
					a.think()
				a.move_tick(DT)
				a.advance_animation(DT)
			check((a.global_position - before).slide(Vector3.UP).length() > .05, "moving after recovery")
			if speed == 11.:
				check(not got_up and a.injury == "crawl" and a.player.current_animation == "life/crawl", "crawl")
			else:
				check(got_up, "getup")
		car.position.z = -1.
		sp._release(a)
		a = spawn(Vector3.ZERO)
		check(a.hp == 100. and not a.ragdoll.sim and a.vehicle_cooldown == 0. and a.can_dodge(), "pool reset")
	car.position.z = 4.
	sp.vehicle_hits = false
	car.linear_velocity = Vector3.FORWARD * 40.
	sp._vehicle_tick(.2, false)
	check(a.hp == 100., "clear before sweep")
	car.position.z = -4.
	sp.vehicle_hits = true
	sp._vehicle_tick(.2, false)
	check(a.is_dead(), "swept crossing")
	sp.clear_all()
	for i in 5:
		var victim := spawn(Vector3(i * 2.,0,10))
		victim.vehicle_hit(Vector3.FORWARD * 5.)
		check(victim.ragdoll.sim != null, "each hit starts physics")
	check(Agent.Damage.active.size() == 4, "shared physics cap")
	a = sp.agents[0]
	a.move_tick(DT)
	check(a.recovery == Agent.Recovery.DOWN, "evicted survivor continues")
	sp.clear_all()
	a = spawn(Vector3.ZERO)
	check(a.recovery == Agent.Recovery.NONE and a.can_dodge(), "reuse during simulation")
	a.leg_damage = Agent.CRAWL_DAMAGE
	a.vehicle_hit(Vector3.RIGHT * 3.)
	check(a.injury == "crawl" and a.hp > 35., "leg injury")
	a.apply_damage(100., {"part":"body"})
	check(a.is_dead() and a.ragdoll.sim != null, "fatal follow-up during simulation")
	sp.clear_all()
	check(Agent.Damage.active.is_empty(), "no leaked ragdolls")
	print("v0648_npc_vehicle_check: fails=", fails)
	quit(int(fails > 0))
