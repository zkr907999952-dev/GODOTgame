extends "res://scripts/tests/v0472_endoscope_check.gd"

const DT := 1.0 / 60.0


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	main.process_mode = Node.PROCESS_MODE_DISABLED
	await _exercise(player.call("get_organs"))
	print("v0573_gut_anchor_sampler_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _exercise(org) -> void:
	var gs = org.gut_segments()
	var gp = org.gut_physics()
	var route = org.gut_route()
	var si := -1
	for r in gs.segs:
		if r.kind == "small_intestine":
			si = int(r.id) + 3
			break
	_ok(si > 0, "small intestine segment")
	if si < 0:
		return
	gs.segs[si].extra.perf_ang = 0.73
	gs.set_hp(si, 15.0)
	gp._apply_damage_thresholds(si)
	gs.set_hp(si + 3, 0.0)
	gp._apply_damage_thresholds(si + 3)
	org._push_gut_press_windows()
	org._refresh_gut_damage_visuals()
	org._refresh_gut_damage_visuals()
	_ok(org.gut_anchors.size() == 5 and org._gut_tears.size() == 2, "rim and four stumps without duplicates")
	if not org._gut_hp_overlays.has(si):
		_ok(false, "missing rim")
		return
	var rim: MeshInstance3D = org._gut_hp_overlays[si].node
	var nodes := [rim]
	for tear in org._gut_tears:
		nodes.append_array(tear.nodes)
	var id: int = rim.get_meta("gut_anchor_id")
	var anchor = org.gut_anchors[id]
	_ok(absf(anchor.theta - 0.73) < 0.0001 and anchor.tube == "small_intestine", "rim angle and tube")
	var transforms := []
	for node in nodes:
		transforms.append(node.global_transform)
		var aid: int = node.get_meta("gut_anchor_id")
		var entry = org.gut_anchors[aid]
		_ok(entry.kind == ("rim" if node == rim else "stump") and entry.along == node.get_meta("belly_s"), "overlay registration")
		var sm: Dictionary = org.sample_gut_anchor(aid, DT, false)
		_ok(sm.center.distance_to(route.sample(entry.along, true).pos) < 0.00001 and sm.velocity == Vector3.ZERO, "rest and first velocity")
	var first: Dictionary = org.sample_gut_anchor(id, DT, false)
	var start: Vector3 = first.center
	await process_frame
	_ok(org.sample_gut_anchor(id, DT, false).velocity.length() < 0.0001, "stationary")
	await process_frame
	var skel: Skeleton3D = org._skel
	var bone := skel.find_bone(route._src.esophagus.skin.get_bind_name(route.B[anchor._i * 4]))
	_ok(bone >= 0, "active skin bone")
	if bone < 0:
		return
	skel.set_bone_pose_position(bone, skel.get_bone_pose_position(bone) + Vector3(0.02, 0.01, 0.0))
	route.invalidate_pose()
	for node in nodes:
		var sm: Dictionary = org.sample_gut_anchor(node.get_meta("gut_anchor_id"), DT, false)
		_ok(sm.center.distance_to(route.sample(node.get_meta("belly_s"), true).pos) < 0.00001, "posed center")
	var moved: Dictionary = org.sample_gut_anchor(id, DT, false)
	_ok(is_same(first, moved), "scratch reused")
	_ok(moved.velocity.length() > 0.001 and (moved.velocity * DT).distance_to(moved.center - start) < 0.00001, "same-frame velocity")
	var emitter: int = org.register_gut_anchor("emitter", anchor.along, PI / 2, 0.003, 0.7)
	var e: Dictionary = org.sample_gut_anchor(emitter, DT)
	var frame := Basis(e.b1, e.b2, e.tangent)
	_ok((frame.transposed() * frame).is_equal_approx(Basis.IDENTITY) and frame.determinant() > 0.999, "orthonormal basis")
	_ok(e.point.distance_to(e.center + e.b2 * e.radius * 0.7 + e.tangent * 0.003) < 0.00001, "wall point")
	_ok(e.expansion > 0.0 and e.radius > 0.0, "damage expansion")
	org.peristalsis_on = true
	org._peri_clock.x = anchor.mesh_along
	org._spasm_win[anchor.tube] = Vector4(anchor.mesh_along - 0.01, anchor.mesh_along + 0.01, 1, -anchor.mesh_along * 157.0)
	var target: Vector3 = e.center + Vector3.UP * 0.04
	org.set_gut_pull({"lo": -1.0, "hi": anchor.mesh_along - 0.001, "tail": 0.01, "strength": 1.0,
		"a_m": target, "a_p": target, "d_m": Vector3.DOWN, "d_p": Vector3.UP, "plen": 2.0})
	org.sample_gut_anchor(emitter, DT)
	_ok(e.pulse > 0.0 and absf(e.spasm - 0.2) < 0.0001, "pulse and spasm phase")
	_ok(e.center.distance_to(target + Vector3.UP * 0.002) < 0.00001 and e.tangent.dot(Vector3.UP) > 0.999, "pull")
	org.set_gut_pull({})
	org.unregister_gut_anchor(emitter)
	org.belly_test_ratio = 0.85
	org._step_belly(0.0)
	org._sync_belly_fx()
	for i in nodes.size():
		var node: MeshInstance3D = nodes[i]
		var pw: Vector3 = route.sample(node.get_meta("belly_s"), true).pos
		var off: Vector3 = org.belly_gut_offset_world(pw - org.belly_gut_offset_world(pw))
		var sm: Dictionary = org.sample_gut_anchor(node.get_meta("gut_anchor_id"), DT)
		_ok(sm.center.distance_to(pw) < 0.00001, "belly follows route once")
		_ok(node.global_transform == transforms[i] and node.material_override.get_shader_parameter("fx_off").is_equal_approx(off), "legacy transform and fx_off")
	gs.reset()
	org._refresh_gut_damage_visuals()
	_ok(org.gut_anchors.is_empty() and org.sample_gut_anchor(id, DT) == null, "unregister on removal")
