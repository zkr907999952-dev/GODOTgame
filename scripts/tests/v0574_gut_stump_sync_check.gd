extends "res://scripts/tests/v0472_endoscope_check.gd"

const DT := 1.0 / 60.0
const TUBE := "small_intestine"
var nodes := []
var initial := {}


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	main.process_mode = Node.PROCESS_MODE_DISABLED
	await _exercise(player.call("get_organs"))
	print("v0574_gut_stump_sync_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _exercise(org) -> void:
	var gs = org.gut_segments()
	var gp = org.gut_physics()
	var si := -1
	for r in gs.segs:
		if r.kind == TUBE:
			si = int(r.id) + 3
			break
	_ok(si >= 0, "small intestine")
	if si < 0:
		return
	gs.segs[si].extra.perf_ang = 0.73
	gs.set_hp(si, 15.0)
	gp._apply_damage_thresholds(si)
	gs.set_hp(si + 3, 0.0)
	gp._apply_damage_thresholds(si + 3)
	org._push_gut_press_windows()
	org._refresh_gut_damage_visuals()
	_ok(org._gut_hp_overlays.has(si) and org._gut_tears.size() == 2, "rim and tears")
	if not org._gut_hp_overlays.has(si):
		return
	nodes.append(org._gut_hp_overlays[si].node)
	for tear in org._gut_tears:
		nodes.append_array(tear.nodes)
	_ok(nodes.size() == 5, "four stumps")
	for node in nodes:
		var arrays: Array = node.mesh.surface_get_arrays(0)
		_ok(arrays[Mesh.ARRAY_BONES] == null and node.skin == null, "single CPU skin")
		initial[node] = [node.mesh, node.mesh.get_rid(), node.mesh.get_surface_count(), arrays[Mesh.ARRAY_VERTEX]]
	var img: Image = org._gut_press_img[TUBE]
	var mat: ShaderMaterial = org.gut_route()._src[TUBE].material_override
	org.gut_spread_clamp = false
	org._step_gut_spread(0.0)
	org.peristalsis_on = false
	org.belly_test_ratio = 0.0
	org._step_belly(0.0)
	img.fill(Color.BLACK)
	org._gut_press_tex[TUBE].update(img)
	org._push_uniforms()
	# 冻结进场动画仍保留了躯干姿态。无形变对照需要骨架回到绑定姿态。
	var skel: Skeleton3D = org._skel
	var poses := []
	for i in skel.get_bone_count():
		poses.append(skel.get_bone_pose(i))
	skel.reset_bone_poses()
	org.gut_route().invalidate_pose()
	_check(org, "rest")
	for i in skel.get_bone_count():
		skel.set_bone_pose(i, poses[i])
	org.gut_route().invalidate_pose()
	_check(org, "posed")
	org.belly_test_ratio = 0.85
	org._step_belly(0.0)
	_check(org, "belly")
	org.belly_test_ratio = 0.0
	org._step_belly(0.0)
	org.peristalsis_on = true
	org._peri_clock.x = org.gut_anchors[nodes[0].get_meta("gut_anchor_id")].mesh_along
	org._push_uniforms()
	_ok(mat.get_shader_parameter("peri_clock").is_equal_approx(org._peri_clock), "same clock")
	_check(org, "pulse")
	org.peristalsis_on = false
	org._push_uniforms()
	img.fill(Color(0.35, 0, 0, 1))
	org._gut_press_tex[TUBE].update(img)
	_check(org, "expansion")
	img.fill(Color.BLACK)
	org._gut_press_tex[TUBE].update(img)
	var win := Vector4(0, 1, 1, 0.5)
	org._spasm_win[TUBE] = win
	mat.set_shader_parameter("gut_spasm", win)
	_check(org, "spasm")
	org._spasm_win.clear()
	mat.set_shader_parameter("gut_spasm", Vector4.ZERO)
	for node in nodes:
		await process_frame
		var a = org.gut_anchors[node.get_meta("gut_anchor_id")]
		var target: Vector3 = initial[node][4] + Vector3.RIGHT * 0.035
		org.set_gut_pull({"lo": -1.0, "hi": a.mesh_along - 0.001, "tail": 0.01, "strength": 1.0,
			"a_m": target, "a_p": target, "d_m": Vector3.DOWN, "d_p": Vector3.UP, "plen": 2.0})
		_check(org, "pull", node)
		_ok(node.global_position.distance_to(target + Vector3.UP * 0.002) < 0.00001, "straight center")
		org.belly_test_ratio = 0.85
		org._step_belly(0.0)
		_check(org, "combined", node)
		org.belly_test_ratio = 0.0
		org._step_belly(0.0)
	org.set_gut_pull({})
	org.set_gut_eaten(TUBE, [Vector3(0, 1, 0.5)])
	await _frames(2)
	_ok(nodes[0].material_override.get_shader_parameter("fx_section").is_equal_approx(Vector2(0.5, 0.5)), "partial extraction")
	org.clear_gut_eaten()
	org.gut_spread_clamp = true
	org._refresh_gut_damage_visuals()
	await _frames(3)
	_check(org, "return")
	for node in nodes:
		var old: Array = initial[node]
		_ok(node.mesh == old[0] and node.mesh.get_rid() == old[1] and node.mesh.get_surface_count() == old[2], "stable mesh")
	gs.reset()
	org._refresh_gut_damage_visuals()
	_ok(org.gut_anchors.is_empty(), "anchors removed")


func _check(org, phase: String, focus = null) -> void:
	org._flush_node._process(DT)
	var good := true
	var active := false
	for node in nodes:
		if focus != null and focus != node:
			continue
		var id: int = node.get_meta("gut_anchor_id")
		var a = org.gut_anchors[id]
		var wall: Dictionary = org.sample_gut_anchor(id, DT)
		var fx: Vector2 = node.material_override.get_shader_parameter("fx_section")
		var verts: PackedVector3Array = initial[node][3]
		if phase == "rest":
			var old: Transform3D = org.gut_route().point_skin_transform(a._i)
			var sm: Dictionary = org.gut_route().sample(a.along, false)
			var ref: Vector3 = org._gut_perf_dir(sm.tangent)
			var bind := Transform3D(Basis(ref, sm.tangent.cross(ref), sm.tangent), sm.pos)
			good = good and fx == Vector2.ONE
			var worst := 0.0
			for vertex in verts:
				worst = maxf(worst, (old * bind * vertex).distance_to(node.global_transform * vertex))
			print("rest max error (m) ", worst)
			good = good and worst < 0.00001
		elif phase == "posed":
			initial[node].append(wall.center)
		elif phase == "belly":
			active = active or wall.center.distance_to(initial[node][4]) > 0.0001
		elif phase in ["pulse", "expansion", "spasm", "pull"]:
			active = active or wall[phase] > 0.001
		# 复算 vertex + MODEL_MATRIX，对照 C1 极坐标点。末两个样本含孔缘雾锥底和尖端。
		for i in [0, 1, 17, 61, verts.size() - 6, verts.size() - 1]:
			var v := verts[i]
			var actual: Vector3 = node.global_transform * Vector3(v.x * fx.x, v.y * fx.x, v.z)
			var point: int = org.register_gut_anchor("emitter", a.along, atan2(v.y, v.x), v.z, Vector2(v.x, v.y).length() / a._radius)
			var expected: Vector3 = org.sample_gut_anchor(point, DT).point
			org.unregister_gut_anchor(point)
			good = good and actual.distance_to(expected) < 0.00001
	_ok(good and (active or phase in ["rest", "posed", "combined", "return"]), phase + " section points")
