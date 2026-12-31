extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Spawner = preload("res://scripts/npc/npc_spawner.gd")
const Weapons = preload("res://scripts/weapons/weapon_system.gd")
const DT := 1. / 60.
var fails := 0
var sp := Spawner.new()
var hero := CharacterBody3D.new()
var guns := Weapons.new()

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

func spawn(pos: Vector3, model := false) -> Agent:
	var a := sp._acquire()
	var kind: String = sp.graph.categories[0]
	var desc := sp._factory.build_appearance(646, "female", kind, {}) if model else {}
	a.activate(sp.graph, sp.rng, pos, 0, "female", kind, desc, true)
	sp.agents.append(a)
	return a

func tick(count: int) -> void:
	for i in count:
		sp._tick_agents(DT, hero.position)

func shoot() -> void:
	guns.shot_fired.emit(guns.camera.global_position, Vector3.FORWARD, "shotgun")

func run() -> void:
	root.add_child(hero)
	hero.collision_layer = 2
	guns.name = "Weapons"
	guns.process_mode = Node.PROCESS_MODE_DISABLED
	hero.add_child(guns)
	guns.camera = Camera3D.new()
	hero.add_child(guns.camera)
	guns.camera.position.y = 1.4
	guns.current = "pistol"
	guns.state = "ready"
	root.add_child(sp)
	sp.setup(hero)
	sp.set_physics_process(false)
	sp.rng.seed = 646
	var graph := sp.graph
	graph.load_graph()
	# A straight sidewalk with a forbidden strip behind it.
	graph._boxes.clear()
	graph._cells.clear()
	graph.positions[0] = Vector3(0, 0, -6)
	graph._cells[Vector2i(0,-1)] = [0]
	for x in range(-3, 4):
		graph._boxes[Vector2i(x,-1)] = [Rect2(-60,-19,120,11)]
	box(Vector3(0,-.5,0), Vector3(180,1,180))
	var wall := box(Vector3(0,1,-3), Vector3(3,3,.3))
	await physics_frame
	await physics_frame
	var a := spawn(graph.positions[0], true)
	guns.ads = true
	tick(9)
	check(a.state != Agent.State.SURRENDER, "wall blocks ADS")
	wall.queue_free()
	await physics_frame
	await physics_frame
	sp.set_reactions(false, false)
	shoot()
	tick(10)
	check(a.state not in [Agent.State.SURRENDER, Agent.State.FLEE], "threats disabled")
	sp.set_reactions(true, true)
	tick(35)
	check(a.state == Agent.State.SURRENDER and a.velocity.length() < 1., "ADS stops pedestrian")
	var rig: Skeleton3D = a.character.get_node("Skeleton3D")
	for side in ["_l","_r"]:
		var wrist := rig.get_bone_global_pose(rig.find_bone("hand"+side)).origin
		var shoulder := rig.get_bone_global_pose(rig.find_bone("upperarm"+side)).origin
		check(wrist.y > shoulder.y + .2, "raised wrist "+side)
	guns.ads = false
	tick(155)
	check(a.state == Agent.State.SURRENDER, "hold after aim ends")
	tick(59)
	check(a.state != Agent.State.SURRENDER and a._hands == 0., "lower hands after 3s")
	check(a.position.z < -6.2 and a.velocity.length() < 2., "walk away calmly")
	sp.clear_all()
	a = spawn(Vector3(0,0,-.8))
	hero.velocity = Vector3.FORWARD * 5.
	sp.set_reactions(true, false)
	tick(9)
	check(a.state != Agent.State.BUMP, "bump disabled")
	sp.set_reactions(true, true)
	tick(9)
	check(a.state == Agent.State.BUMP and a.global_basis.z.z < -.9, "pause facing runner")
	hero.velocity = Vector3.ZERO
	tick(33)
	check(a.position.z < -1., "step back")
	tick(19)
	check(a.state != Agent.State.BUMP, "resume")
	sp.clear_all()
	a = spawn(Vector3(0,0,-2))
	var peer := spawn(Vector3(0,0,-3.4))
	a.state = Agent.State.WALK
	a._direction = Vector3.FORWARD
	sp._sense(.2, hero.position)
	check(a.state == Agent.State.AVOID and absf(a._direction.x) > .9, "peer sidestep")
	sp.clear_all()
	a = spawn(graph.positions[0])
	a._begin("lie_idle")
	peer = spawn(Vector3(44,0,0))
	var far := spawn(Vector3(49,0,0))
	var group: Array[Agent] = []
	for x in [-9,-6,-3,3,6,9]:
		group.append(spawn(Vector3(x,0,-6)))
	for i in 10:
		shoot()
	tick(1)
	check(a.activity == "lie_standup", "stand before fleeing")
	check(group[0].state == Agent.State.FLEE and group[0].activity.is_empty() and peer.state == Agent.State.FLEE, "near startle and mid hearing")
	check(far.state != Agent.State.FLEE, "out of earshot")
	tick(50)
	check(far.state == Agent.State.FLEE, "panic spreads beyond hearing")
	var directions := {}
	for walker in group:
		directions[roundi(walker._direction.signed_angle_to(Vector3.FORWARD,Vector3.UP)*4.)] = true
		check(walker.state == Agent.State.FLEE and walker.velocity.length() > 3., "running")
	check(directions.size() >= 3, "scattered headings")
	var left := group[0]._reaction_left
	shoot()
	tick(5)
	check(group[0]._reaction_left < left and group[0].activity.is_empty(), "repeat shot does not restart")
	var safe := true
	var off_path := false
	for i in 350:
		tick(1)
		for walker in group:
			safe = safe and not graph.is_forbidden(walker.position)
			off_path = off_path or absf(walker.position.z + 6.) > 1.
	check(safe and off_path, "leave sidewalk without entering forbidden strip")
	check(group[0].state != Agent.State.FLEE and group[0]._route.has(0), "return route")
	sp._release(a)
	a = spawn(Vector3.ZERO)
	check(a.state == Agent.State.IDLE and a.panic_cooldown == 0. and a._escape == Vector3.ZERO, "pool reset")
	sp.clear_all()
	a = spawn(graph.positions[0])
	shoot()
	tick(380)
	check(a.position.distance_to(graph.positions[0]) > 3., "fled beyond sidewalk")
	for i in 1800:
		tick(1)
		if a._last == 0:
			break
	check(a._last == 0 and a.position.distance_to(graph.positions[0]) < .5, "reached sidewalk")
	sp.clear_all()
	var water := preload("res://scripts/ocean_water_system.gd").new()
	water.heights.resize(water.WIDTH * water.ROWS)
	water.heights.fill(water.SEA - 3.)
	sp._ocean = water
	a = spawn(Vector3(0, water.SEA, -5))
	a.start_swimming(water)
	shoot()
	tick(60)
	check(a.state == Agent.State.FLEE and a.position.z < -5.3, "swim away")
	tick(340)
	check(a.swimmer and a.state != Agent.State.FLEE and a.position.distance_to(a._anchor) <= 6.1, "recover in swim band")
	sp.clear_all()
	water.overlay.free()
	water.shafts.free()
	water.free()
	print("v0646_npc_threat_check: fails=", fails)
	quit(int(fails > 0))
