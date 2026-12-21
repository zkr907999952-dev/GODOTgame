extends "res://scripts/tests/v0405_check.gd"
const Rope := preload("res://scripts/surgery/gut_rope.gd")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	if await _enter_bed():
		s = player.call("get_surgery")
		s.call("enter_surgery")
		await _frames(4)
		await _open_wound()
		_organ_rig().call("set_xray_enabled", true)
		_organ_rig().call("set_gut_route_enabled", true)
		await _frames(3)
		await _exercise()
	PerfMetrics.set_enabled(false)
	print("v0575_gut_rope_anchor_handoff_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _exercise() -> void:
	var org = _organ_rig()
	var gs = org.gut_segments()
	var si: int = gs.id_at_along("small_intestine", 0.4)
	if si < 0:
		_ok(false, "small intestine")
		return
	for idx in [si, si + 1]:
		gs.set_hp(idx, 15.0 if idx == si else 0.0)
		org.gut_physics()._apply_damage_thresholds(idx)
	org._push_gut_press_windows()
	org._refresh_gut_damage_visuals()
	await _frames(2)
	if not org._gut_hp_overlays.has(si) or org._gut_tears.size() != 2:
		_ok(false, "damage overlays")
		return
	var nodes := [org._gut_hp_overlays[si].node]
	for tear in org._gut_tears:
		nodes.append_array(tear.nodes)
	var ids := []
	var meshes := []
	var previous := []
	for node in nodes:
		ids.append(node.get_meta("gut_anchor_id"))
		meshes.append(node.mesh)
		previous.append(node.global_position)
	var a = org.gut_anchors[ids[0]]
	var hit: float = (a.mesh_along + org.gut_anchors[ids[1]].mesh_along) * 0.5
	if not s.call("debug_begin_si_along", hit, 0.05):
		_ok(false, "surgical extraction")
		return
	await _frames(3)
	var r: Rope = s.call("gut_ropes")[0]
	var am := r.mesh
	PerfMetrics.set_enabled(true)
	PerfMetrics.reset()
	var peak := 0.0
	var stable := true
	for tick in 150:
		if tick < 60:
			r.fed_len = 0.05 + 0.009 * tick
		if tick == 76:
			r.start_retract(1.0)
		await process_frame
		if is_instance_valid(r):
			stable = stable and r.mesh == am
		for j in nodes.size():
			var node: MeshInstance3D = nodes[j]
			stable = stable and node.mesh == meshes[j] and node.visible
			var step := node.global_position.distance_to(previous[j])
			peak = maxf(peak, step)
			previous[j] = node.global_position
		if tick == 74:
			for j in 2:
				var anchor = org.gut_anchors[ids[j]]
				var p: Dictionary = org.sample_gut_anchor(ids[j], 0.016)
				var target := _expected(r, anchor.mesh_along)
				_ok(nodes[j].global_position.distance_to(target.center) < 0.0001 and absf(p.radius - target.radius) < 0.00001, "arc and radius")
				_ok(anchor.on_rope and anchor.last_fx.y == 1.0 and nodes[j].global_position.distance_to(org.sample_gut_anchor(ids[j], 0.016, false).center) > 0.01, "outside body")
			_check_basis(r)
			var count := 0
			for child in nodes[0].get_parent().get_children():
				if child.has_meta("gut_anchor_id") and child.visible:
					count += 1
			_ok(count == nodes.size() and org.gut_anchors.size() == nodes.size(), "single overlay per anchor")
	print("max step ", peak)
	_ok(peak < 0.035, "continuous pull and retract")
	_ok(stable and PerfMetrics.snapshot().mesh.gut_rope.rebuilds == 0, "stable meshes")
	_ok(s.call("gut_pull_count") == 0, "put back")
	for j in nodes.size():
		var p: Dictionary = org.sample_gut_anchor(ids[j], 0.016)
		_ok(not org.gut_anchors[ids[j]].on_rope and nodes[j].global_position.distance_to(p.center) < 0.00001, "restored")


	PerfMetrics.set_enabled(false)
	await _check_multiple(org)


func _check_multiple(org) -> void:
	if not s.call("debug_begin_si_along", 0.4, 0.35) or not s.call("debug_begin_si_along", 0.75, 0.35):
		_ok(false, "two loops")
		return
	if not s.call("_start_colon_pull", _hole_center(), Vector3.DOWN):
		_ok(false, "colon pull")
		return
	s.call("debug_forceps_end")
	var ropes: Array = s.call("gut_ropes")
	ropes[2].fed_len = 0.35
	await _frames(5)
	# 让结肠与第一根小肠共用数值区间，并反向，检查种类筛选和 theta。
	ropes[2].set_along_span(ropes[0].along_b, ropes[0].along_a)
	var route = org.gut_route()
	for i in 3:
		var rope: Rope = ropes[i]
		var kind := "colon" if i == 2 else "small_intestine"
		var mid := (rope.along_a + rope.along_b) * 0.5
		var index: int = route.sample_along(kind, mid, false).index
		var id: int = org.register_gut_anchor("emitter", route.S[index], PI / 2, 0.002, 1.2)
		var along: float = org.gut_anchors[id].mesh_along
		var p: Dictionary = org.sample_gut_anchor(id, 0.016)
		var expected := _expected(rope, along)
		var point: Vector3 = p.center + p.b2 * p.radius * 1.2 + p.tangent * 0.002
		_ok(p.center.distance_to(expected.center) < 0.0001 and p.point.is_equal_approx(point), "match loop %d" % i)
		org.unregister_gut_anchor(id)
	s.call("restore_extracted_organs")


func _expected(r: Rope, along: float) -> Dictionary:
	var pts := r.points()
	var distance := inverse_lerp(r.along_a, r.along_b, along) * r._total_len()
	for i in range(1, pts.size()):
		var length := pts[i].distance_to(pts[i - 1])
		if distance <= length:
			var f := distance / length
			var radius := lerpf(r.radius_at(i - 1), r.radius_at(i), f)
			return {"center": pts[i - 1].lerp(pts[i], f), "radius": radius}
		distance -= length
	return {"center": Vector3.INF, "radius": -1.0}


func _check_basis(r: Rope) -> void:
	var previous := Vector3.ZERO
	var minimum := 1.0
	var arc := 0.0
	var pts := r.points()
	var total := r._total_len()
	for i in range(1, pts.size()):
		var length := pts[i].distance_to(pts[i - 1])
		for j in 32:
			var along := lerpf(r.along_a, r.along_b, (arc + length * j / 32.0) / total)
			var frame: Basis = r.sample_section(along).basis
			if previous != Vector3.ZERO:
				minimum = minf(minimum, previous.dot(frame.x))
			if absf(frame.x.dot(frame.z)) > 0.00001 or absf(frame.determinant() - 1.0) > 0.0001:
				minimum = -1.0
			previous = frame.x
		arc += length
	print("minimum ", minimum)
	_ok(minimum > 0.95, "continuous transported basis")
