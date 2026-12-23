extends SceneTree

var fails := 0

func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


# Movement distances and stuck timers are measured in 60 Hz physics ticks.
func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	await frames(30)
	var p = g._player
	var sys = g.companion_system
	p.set_play_mode(1)
	g._hud.close_panels()
	seed(152)
	var base := Vector3(0, 80, 0)
	box(base - Vector3.UP * 0.5, Vector3(100, 1, 100))
	g.spawn_clone(base + Vector3.RIGHT * 5)
	var c = g.get_clones()[0]
	var room_bed
	for vehicle in g.vehicle_system.vehicles:
		if g.vehicle_system.kind_of(vehicle) == "exam_bed":
			room_bed = vehicle
			break
	check(room_bed != null, "Room bed present")
	if room_bed:
		p.global_position = room_bed.global_position + Vector3.RIGHT * 1.8
		check(sys._safe(c, room_bed.seat_global()) == Vector3.INF, "real Room bed clearance")
	p.global_position = base
	p.velocity = Vector3.ZERO
	await frames(6)
	c.loco.set_dance("dance1")
	sys.set_companion(c, true)
	var m = sys.members[c]
	await frames(5)
	check(c.body_hit == c and c.loco.dance_override == "", "single capsule, dance cleared")
	var start: Vector3 = c.global_position
	await frames(30)
	var walk := start.distance_to(c.global_position) * 2
	check(absf(walk - 1.06) < 0.06 and c.global_basis.z.dot((c.global_position - start).normalized()) > 0.98, "walk +Z")
	for d in [2.75, 4.15, 4.3]:
		snap(c, base + Vector3.RIGHT * d, m)
		await frames(2)
		check((m.state == sys.State.FOLLOW) == (d > 4.2), "hysteresis " + str(d))
	for d in [2.95, 6.9, 7.2]:
		snap(c, base + Vector3.RIGHT * d, m)
		await frames(2)
		check(m.state == sys.State.FOLLOW and c.running == (d > 7.0), "follow speed " + str(d))
	snap(c, base + Vector3.RIGHT * 24, m)
	await frames(4)
	start = c.global_position
	await frames(180)
	var run := start.distance_to(c.global_position) / 3
	var sec = c.get_secondary()
	var high: float = sec.exertion
	check(absf(run - 4.9) < 0.08 and high > 0.7 and c.running, "sustained run")
	snap(c, base + Vector3.RIGHT * 1.5, m)
	await frames(90)
	print("METRIC walk=", walk, " run=", run, " exertion=", high, " -> ", sec.exertion)
	check(sec.exertion < high - 0.14 and not c.running, "natural recovery")
	check(sys.begin_interaction(c, "talk"), "talk")
	start = c.global_position
	p.global_position = base - Vector3.RIGHT * 2
	await frames(12)
	check(c.global_position.distance_to(start) < 0.03 and sec.gaze_target.distance_to(p.get_head_world_position()) < 0.1, "paused gaze")
	sys.end_interaction(c)
	p.global_position = base - Vector3.RIGHT * 3.5
	await frames(35)
	check(m.state == sys.State.FOLLOW and c.global_position.distance_to(start) > 0.04, "resume")
	p.global_position = base
	snap(c, base + Vector3.RIGHT * 9, m)
	for st in ["crouch", "prone"]:
		p.force_stance(st)
		m.delay = 0
		await frames(5)
		check(c.get_stance() == st and is_equal_approx(c.capsule.shape.height, 0.94 if st == "crouch" else 0.42) and not c.running, st)
	start = c.global_position
	await frames(210)
	check(absf(c.global_position.distance_to(start) - 0.84) < 0.05 and m.blocked_time < 1, "slow prone")
	var roof = box(c.global_position + Vector3.UP, Vector3(3, 0.2, 3))
	p.force_stance("stand")
	await frames(14)
	check(c.get_stance() == "prone", "roof")
	roof.queue_free()
	await frames(12)
	check(c.get_stance() == "stand", "clearance")
	var step = box(base + Vector3(3, 0.1, 0), Vector3(1.6, 0.2, 5))
	snap(c, base + Vector3.RIGHT * 4.3, m)
	await frames(53)
	check(c.global_position.y > 80.16 and c.global_position.x < 3.7, "0.2 m step")
	step.queue_free()
	await frames(2)
	snap(c, base + Vector3.RIGHT * 5, m)
	check(sys._reachable(c, base), "shortcut")
	var rail = box(base + Vector3(3, 0.24, 0), Vector3(0.15, 0.48, 2))
	await frames(2)
	check(sys._los(c.global_position, base, 0.9) and not sys._reachable(c, base), "rail capsule sweep")
	check(not sys.trail.is_empty() and sys.trail.back().normal.y > 0.7 and sys.trail.back().id > 0, "grounded trail")
	sys.trail.clear()
	for v in [Vector3(4,0,2), Vector3(2,0,2), Vector3.ZERO]:
		sys.trail.append({"pos":base + v, "arc":sys.trail.size() * 2.0})
	check(sys._route(c, m, base).z > 1, "corner fallback")
	await frames(180)
	check(c.global_position.z > 1 and c.global_position.x < 3, "rounded railing")
	rail.queue_free()
	sys.trail.clear()
	var wall = box(base + Vector3(7, 1.5, 0), Vector3(0.25, 3, 30))
	var bed = box(base + Vector3(1.35, 0.3, 0), Vector3(1, 0.6, 1))
	snap(c, base + Vector3.RIGHT * 7.45, m)
	await frames(3)
	check(sys._safe(c, base + Vector3.RIGHT * 1.35) == Vector3.INF, "bed rejected")
	var ticks := 0
	while c.global_position.x > 6 and ticks < 260:
		await physics_frame
		ticks += 1
	var dist: float = c.global_position.distance_to(base)
	print("METRIC wall seconds=", (ticks + 3) / 60.0, " landing=", dist)
	check(ticks >= 177 and ticks < 260 and dist >= 1.6 and dist < 2.81 and c.hitboxes.bodies()[0].global_position.distance_to(c.global_position) < 2, "stuck relocation")
	wall.queue_free()
	bed.queue_free()
	var barriers := []
	for signum in [-1, 1]:
		barriers.append(box(base + Vector3(signum * 0.65, 1, 0), Vector3(0.1, 2, 2)))
		barriers.append(box(base + Vector3(0, 1, signum * 0.65), Vector3(2, 2, 0.1)))
	await frames(2)
	sys.depart()
	sys.arrive()
	check(m.waiting and not c.visible, "waiting")
	for barrier in barriers:
		barrier.queue_free()
	await frames(55)
	check(c.visible and not m.waiting, "retry")
	for i in 16:
		m.idle_time = 9
		m.delay = 0
		await frames(2)
		if m.state == sys.State.WANDER:
			break
	check(m.state == sys.State.WANDER and m.wander.distance_to(base) >= 1.89 and m.wander.distance_to(base) <= 2.76, "safe wander")
	for i in 7:
		g.spawn_clone(base + Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / 8) * 5)
		sys.set_companion(g.get_clones().back(), true)
	snap(c, base + Vector3.RIGHT * 5, m)
	await frames(140)
	var total := 0
	for i in 120:
		var t := Time.get_ticks_usec()
		sys._physics_process(1.0 / 60)
		total += Time.get_ticks_usec() - t
	print("METRIC eight AI ms/tick=", total / 120000.0)
	check(sys.members.size() == 8, "eight")
	for a in sys.members:
		check(a.global_position.is_finite(), "finite")
		for b in sys.members:
			if a != b:
				check(a.global_position.distance_to(b.global_position) >= 1.0, "spacing")
	g.clear_clones()
	await frames(4)
	print("v0593_companion_follow_check: fails=", fails)
	quit(int(fails > 0))


func snap(c, p: Vector3, m) -> void:
	# Synthetic relocations invalidate the progress measurement from the previous case.
	m.anchor = Vector3.INF
	m.blocked_time = 0
	c.global_position = p
	c.finish_relocation()
	m.delay = 0


func box(center: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	b.add_child(cs)
	root.add_child(b)
	b.global_position = center
	return b
