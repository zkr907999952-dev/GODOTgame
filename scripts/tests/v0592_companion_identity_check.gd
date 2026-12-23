extends SceneTree

var fails := 0
var ended := []

func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var g = load("res://scenes/main.tscn").instantiate()
	root.add_child(g)
	await frames(30)
	var p = g._player
	var sys = g.companion_system
	var pos = g.possession
	var hud = g._hud
	sys.interaction_ended.connect(func(_c, kind, reason): ended.append([kind, reason]))
	p.set_play_mode(1)
	hud.close_panels()
	await frames(5)
	g.spawn_clone(p.global_position + Vector3.RIGHT)
	await frames(4)
	var a = g.get_clones()[0]
	check(g.action_for_key(KEY_N, "control") == "companion_toggle" and g.action_for_key(KEY_G, "control") == "holster", "keys")
	for fp in [true, false]:
		p.set_first_person(fp)
		await frames(2)
		check(sys.companion_candidate() == a and hud._near_companion.visible, "nearby " + str(fp))
		g.run_action(g.action_for_key(KEY_N))
		check(a.companion, "recruit")
		hud._near_companion.pressed.emit()
		check(not a.companion, "dismiss")
	pos.select(a)
	hud._refresh_clone_list(true)
	for enabled in [true, false, true]:
		hud._list_companion.pressed.emit()
		check(a.companion == enabled and pos.clone_line(a).contains("伙伴") == enabled, "list")
	check(sys.begin_interaction(a, "talk") and sys.members[a].state == sys.State.INTERACT, "interaction")
	sys.end_interaction(a, "done")
	check(sys.begin_interaction(a, "talk"), "restart")
	sys.toggle_companion(a)
	check(ended.has(["talk", "dismiss"]), "dismiss signal")
	sys.set_companion(a, true)
	var ws = p.get_weapons()
	ws.select("pistol")
	await frames(60)
	check(sys.begin_interaction(a, "swap"), "swap begin")
	var old = p._body
	pos.possess(a)
	await frames(50)
	check(a.body == old and a.companion and sys.get_companions() == [a] and not sys.is_companion(p), "slot")
	check(ended.has(["swap", "possess"]), "swap signal")
	check(a.held_weapon == "pistol" and not a.loco.frozen and not a._held_visual.visible, "stowed")
	g.spawn_clone(p.global_position + Vector3.BACK)
	var b = g.get_clones()[1]
	pos.possess(b)
	await frames(50)
	check(not b.companion and a.companion and sys.get_companions() == [a], "second swap")
	pos.possess(a)
	await frames(60)
	check(ws.current == "pistol" and a.held_weapon == "", "restored")
	ws.possession_release()
	var vs = g.vehicle_system
	var bed
	for v in vs.vehicles:
		if vs.kind_of(v) == "exam_bed":
			bed = v
			break
	p.global_position = bed.global_position + Vector3(1.2, 0.1, 0)
	await frames(5)
	g.place_clone_on_bed(bed)
	check(b.is_on_exam_bed() and not a.is_on_exam_bed(), "bed preference")
	b.leave_exam_bed()
	sys.set_companion(b, true)
	check(sys.begin_interaction(b, "die"), "death begin")
	b.apply_damage(500, {})
	await frames(4)
	check(b.companion and sys.members[b].state == sys.State.SUSPENDED and ended.has(["die", "death"]), "death")
	g.spawn_clone(p.global_position + Vector3.LEFT)
	var c = g.get_clones()[2]
	sys.set_companion(c, true)
	g.spawn_clone()
	await frames(3)
	check(sys.begin_interaction(a, "travel"), "travel begin")
	var body = a.body
	var hp = a.get_hp()
	await g.switch_map("city")
	await frames(3)
	check(ended.has(["travel", "map_switch"]) and g.clone_count() == 3, "travel cleanup")
	check(a.body == body and a.get_hp() == hp and a.companion, "body retained")
	for member in [a, c]:
		var d = member.global_position.distance_to(p.global_position)
		check(member.spawn_map == "city" and member.visible and d > 0.7 and d < 5, "landing")
		var cap := CapsuleShape3D.new()
		cap.radius = 0.30
		cap.height = 1.64
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = cap
		query.transform = Transform3D(Basis.IDENTITY, member.global_position + Vector3.UP * 0.82)
		query.collision_mask = 3
		query.exclude = [member.body_hit.get_rid()]
		check(g.get_world_3d().direct_space_state.intersect_shape(query).is_empty(), "capsule clearance")
	check(a.global_position.distance_to(c.global_position) > 0.7, "separation")
	pos.select(b)
	pos.restore_selected()
	check(b.is_dead() and b.spawn_map == "room" and not b.visible and not pos.can_possess(b) and not sys.toggle_companion(b), "remote blocked")
	await g.switch_map("room")
	pos.select(b)
	pos.restore_selected()
	await frames(160)
	check(sys.companion_can_follow(b), "revival")
	check(sys.begin_interaction(a, "clear"), "clear begin")
	g.clear_clones()
	check(sys.get_companions().is_empty() and sys._registered.is_empty() and not sys._partner and ended.has(["clear", "removed"]), "clear")
	await frames(3)
	print("v0592_companion_identity_check: fails=", fails)
	quit(int(fails > 0))
