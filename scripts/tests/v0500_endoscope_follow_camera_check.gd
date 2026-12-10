extends SceneTree
## t158u：(1) 角色移动时（保持中的内窥镜）路线点 = 渲染前重新蒙皮（插值骨架）的点，尖端不超前 / 不滞后于渲染出的肠子；
## (2) 突破前相机不越过还没打开的关口（肛门路线的回盲瓣 / 幽门 / 喉部，阴道路线的宫颈 / 输卵管口）。
##   godot --headless --path . -s res://scripts/tests/v0500_endoscope_follow_camera_check.gd
var fails := 0
var em
var worst_lag := 0.0
var frames_checked := 0


func _initialize() -> void:
	Engine.max_fps = 60
	call_deferred("_run")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0500: OK   ", m)
	else:
		fails += 1
		push_error("v0500: FAIL " + m)


func _post_frame() -> void:
	if em == null or not bool(em.get("held")) or em.get("path") == null:
		return
	var p = em.get("path")
	var d := float(em.get("depth"))
	var i: int = p.route_index_at(d)
	if i < 0:
		return
	var k := -1
	for kk in p.RI.size():
		if p.RI[kk] == i:
			k = kk
			break
	if k < 0:
		return
	var fresh: Vector3 = p.route.call("skin_indices", PackedInt32Array([i]))[0]
	worst_lag = maxf(worst_lag, (p.posed()[k] as Vector3).distance_to(fresh))
	frames_checked += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _gate_checks(site: String) -> void:
	if not bool(em.call("enter", site)):
		_ok(false, "enter " + site)
		return
	await _frames(4)
	var p = em.get("path")
	var clear := float(em.get("CAM_GATE_CLEAR"))
	_ok(p.gates.size() > 0, "[%s] route has gates (%d)" % [site, p.gates.size()])
	for gi in p.gates.size():
		var g_s := float(p.gates[gi]["s"])
		em.call("set_depth_now", maxf(g_s - 0.04, 0.0))
		await _frames(30)
		em.call("hold", 1)
		var worst := -1.0
		var worst_dot := -1e9
		var bt0 := int(em.get("breakthroughs"))
		var gpos: Vector3 = p.position_at(g_s)
		var tan: Vector3 = p.tangent_at(g_s)
		for f in 400:
			await process_frame
			if int(em.get("breakthroughs")) > bt0 or bool(em.get("bursting")):
				break
			worst = maxf(worst, float(em.call("camera_s")) - (g_s - clear))
			var cam: Camera3D = em.call("probe_camera")
			worst_dot = maxf(worst_dot, (cam.global_position - gpos).dot(tan))
		em.call("hold", 0)
		_ok(worst <= 1e-6, "[%s] camera s stays ≥ %.0f mm before gate '%s' until it breaks (%.4f)" % [site, clear * 1000.0, p.gates[gi]["label"], worst])
		_ok(worst_dot < -0.002, "[%s] camera world position short of gate '%s' (%.4f m along tangent)" % [site, p.gates[gi]["label"], worst_dot])
		await _frames(60)
	em.call("exit")
	await _frames(10)
	em.call("force_off")
	await _frames(5)


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	var player = main.get_node("Player")
	em = player.call("get_endoscope")
	var chk := Node.new()   # 最后处理的节点：此时骨架 / 内窥镜都已更新，等价于「渲染前」
	var gs := GDScript.new()
	gs.source_code = "extends Node\nvar cb: Callable\nfunc _process(_d):\n\tcb.call()\n"
	gs.reload()
	chk.set_script(gs)
	chk.process_priority = 1000000
	chk.set("cb", _post_frame)
	main.add_child(chk)
	_ok(em.process_priority > 0, "endoscope processes after organ rig / animation (priority %d)" % em.process_priority)
	_ok((em.get("_rig") == null) or (em.get("_rig") as Node3D).physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "scope rig not double-interpolated")
	# 保持中 + 角色移动
	_ok(bool(em.call("enter", "anus")), "enter anus")
	await _frames(4)
	em.call("set_depth_now", float(em.get("path").entry_s) + 0.3)
	await _frames(10)
	_ok((em.get("_rig") as Node3D).physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "scope rig not double-interpolated")
	_ok((em.get("_cam") as Camera3D).physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "probe camera not double-interpolated")
	em.call("exit")
	await _frames(10)
	_ok(bool(em.get("held")), "scope held after leaving the mode")
	worst_lag = 0.0
	frames_checked = 0
	Input.action_press("move_forward")
	await _frames(120)
	Input.action_press("sprint")
	await _frames(120)
	Input.action_release("move_forward")
	Input.action_release("sprint")
	_ok(frames_checked > 100, "checked %d frames while the character moved" % frames_checked)
	_ok(worst_lag < 0.0015, "scope route point = freshly skinned (interpolated) organ point while walking (worst %.5f m)" % worst_lag)
	em.call("force_off")
	await _frames(5)
	await _gate_checks("anus")
	await _gate_checks("vagina")
	print("v0500_endoscope_follow_camera_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
