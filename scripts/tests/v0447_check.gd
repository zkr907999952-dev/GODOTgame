extends "res://scripts/tests/v0414_check.gd"
## 0.4.47 手术钳拉小肠：体内肠管逐渐被扯直（着色器 gut_pull*，不重建网格）、窗口以夹点为中心、
## 体外悬挂肠袢并入肠道路线、放回后恢复。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0447_check.gd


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
	if not await _enter_bed():
		print("v0447_check: fails=", fails)
		quit(1)
		return
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	await _check_straighten()
	print("v0447_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _si_mat() -> ShaderMaterial:
	var rig: Node = _organ_rig()
	for mi in rig.get("organ_meshes"):
		if mi != null and str(mi.get_meta("organ_kind", "")) == "small_intestine":
			return mi.material_override as ShaderMaterial
	return null


func _check_straighten() -> void:
	var rig: Node = _organ_rig()
	await _open_wound()
	rig.call("set_xray_enabled", true)
	rig.call("set_gut_route_enabled", true)
	await _frames(3)
	_ok(rig.call("gut_pull_state").is_empty(), "no gut pull effect before any pull")
	_ok(bool(s.call("debug_begin_si_along", 0.5, 0.05)), "SI pull begun (along 0.5, fed 0.05)")
	s.call("_update_guts", 1.0 / 60.0)
	_ok(rig.call("gut_pull_state").is_empty(), "no straightening at the very start (fed 0.05)")
	var rope: Node = (s.get("_gut_pulls")[0] as Dictionary)["rope"]
	rope.set("fed_len", 0.10)
	s.call("_update_guts", 1.0 / 60.0)
	var st1: Dictionary = rig.call("gut_pull_state")
	_ok(not st1.is_empty(), "straightening starts as more is pulled out")
	var str1 := float(st1.get("strength", 0.0))
	rope.set("fed_len", 0.25)
	s.call("_update_guts", 1.0 / 60.0)
	var st2: Dictionary = rig.call("gut_pull_state")
	var str2 := float(st2.get("strength", 0.0))
	_ok(str2 >= str1 and str2 > 0.99, "straightening grows with the pulled length (%.2f -> %.2f)" % [str1, str2])
	rope.set("fed_len", 0.45)
	s.call("_update_guts", 1.0 / 60.0)
	var st3: Dictionary = rig.call("gut_pull_state")
	# 0.4.62：位移曲线（Bezier 表）长度由几何决定（锚点到断端的距离），不再随 fed 单调增长；这里只查表存在且有长度
	_ok(float(st3.get("tail", 0.0)) > 0.01, "the displaced stretch has a length (%.3f along)" % float(st3.get("tail", 0.0)))
	# 窗口以夹点为中心：lo/hi 两侧都在夹点 along 附近（窗口 = 隐藏区间，扣掉淡出）
	var along := float((s.get("_gut_pulls")[0] as Dictionary).get("along", 0.5))
	var lo := float(st3["lo"])
	var hi := float(st3["hi"])
	_ok(lo >= 0.0 and hi <= 1.0 and lo < along and hi > along, "hide window is centred on the clamped point (along %.2f, lo %.2f hi %.2f)" % [along, lo, hi])
	# 着色器参数真的下发
	var mat := _si_mat()
	_ok(mat != null, "SI material found")
	if mat != null:
		var v0: Vector4 = mat.get_shader_parameter("gut_pull0")
		_ok(v0.w > 0.99 and absf(v0.x - lo) < 1e-4, "shader uniform gut_pull0 carries the straightening (%s)" % str(v0))
		var qm: PackedVector4Array = mat.get_shader_parameter("gut_pull_qm")
		var tm: PackedVector4Array = mat.get_shader_parameter("gut_pull_tm")
		_ok(qm.size() == 16 and tm.size() == 16 and absf(Vector3(tm[0].x, tm[0].y, tm[0].z).length() - 1.0) < 1e-3, "pull curve table uploaded (16 points, unit tangents)")
	# 体外悬挂并入路线：路线开着时绳上有路线线，路线登记了悬挂肠袢
	var gr = rig.call("gut_route")
	if gr != null and gr.ok:
		await _frames(3)
		s.call("_update_guts", 1.0 / 60.0)
		_ok(int(gr.call("hanging_count")) == 1, "hanging loop is registered in the gut route (%d)" % int(gr.call("hanging_count")))
		_ok(bool(rope.get("route_show")), "hanging rope draws the route line while the route is shown")
		var rm: Node = rope.get_node_or_null("RouteLine")
		_ok(rm != null and (rm as MeshInstance3D).visible, "route line mesh exists and is visible on the rope")
	# 第二次扯：效果跟最新一根，先前的隐藏不退
	_ok(bool(s.call("debug_begin_si_along", 0.85, 0.2)), "second SI pull begun")
	s.call("_update_guts", 1.0 / 60.0)
	var st4: Dictionary = rig.call("gut_pull_state")
	_ok(not st4.is_empty() and float(st4["lo"]) > 0.6 or float(st4.get("hi", 0.0)) > 0.8, "second pull drives the straightening of its own stretch")
	# 放回：效果撤销
	rope.call("start_retract", 0.4)
	var rope2: Node = (s.get("_gut_pulls")[1] as Dictionary)["rope"]
	rope2.call("start_retract", 0.4)
	for i in 80:
		s.call("_update_guts", 1.0 / 30.0)
	_ok(rig.call("gut_pull_state").is_empty(), "put-back clears the straightening")
	if mat != null:
		var v1: Vector4 = mat.get_shader_parameter("gut_pull0")
		_ok(v1.w == 0.0, "shader uniform reset after put-back")
	s.call("restore_body")
	s.call("enter_surgery")
	await _frames(2)
