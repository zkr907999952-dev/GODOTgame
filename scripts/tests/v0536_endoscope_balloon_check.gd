extends "res://scripts/tests/v0535_gut_physics_check.gd"
## 0.4.85 内窥镜膨胀气球：放置 / 取出、放大缩小、大小肠压力差异、≥50% 阻断扩散、超限疲劳穿孔撑爆、3D 球体共享网格。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0536_endoscope_balloon_check.gd


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	var gs = org.call("gut_segments")
	var gp = org.call("gut_physics")
	_ok(gs != null and gp != null and bool(gp.ok), "gut physics bound")
	if gs == null or gp == null or not bool(gp.ok):
		print("v0536_endoscope_balloon_check: fails=", fails)
		quit(1)
		return
	_check_api_and_pressure(gs, gp)
	_check_block(gs, gp)
	_check_burst(gs, gp)
	await _check_endoscope_balloon(org, gs, gp)
	print("v0536_endoscope_balloon_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _pair(gs, gp) -> Array:
	var a := _si_id(gs)
	var b := a + 1
	while b < gs.count() and (str(gs.get_value(b, "kind")) != "small_intestine" or gp.is_gate_between(a, b)):
		a = b
		b = a + 1
	return [a, b]


func _check_api_and_pressure(gs, gp) -> void:
	gp.reset()
	var si := _si_id(gs)
	var co := _colon_id(gs)
	_ok(gp.place_balloon(si, float(gs.get_value(si, "s0"))), "place balloon in small intestine")
	_ok(gp.has_balloon(si) and not gp.place_balloon(si, 0.0), "one balloon per segment")
	_ok(gp.place_balloon(co, float(gs.get_value(co, "s0"))), "place balloon in colon")
	gp.adjust_balloon(si, 30.0 - gp.balloon_ml(si))
	gp.adjust_balloon(co, 30.0 - gp.balloon_ml(co))
	var psi := float(gs.get_value(si, "pressure"))
	var pco := float(gs.get_value(co, "pressure"))
	_ok(psi > pco * 3.0, "same 30 ml: small intestine pressure >> colon (%.1f vs %.1f)" % [psi, pco])
	_ok(absf(psi - 30.0) < 1.5 and absf(pco - 7.5) < 1.0, "pressure = ml / capacity (SI 30, colon 7.5)")
	var d: String = gs.describe(si)
	_ok(d.find("气球") >= 0, "describe shows balloon")
	gp.adjust_balloon(si, -999.0)
	_ok(gp.balloon_ml(si) == 0.0 and float(gs.get_value(si, "pressure")) < 0.5, "shrink to 0 → pressure back")
	_ok(gp.remove_balloon(si) and not gp.has_balloon(si) and not gp.remove_balloon(si), "remove balloon")
	gp.reset()


func _check_block(gs, gp) -> void:
	var pr := _pair(gs, gp)
	var a: int = pr[0]
	var b: int = pr[1]
	gp.reset()
	gp.place_balloon(a, float(gs.get_value(a, "s0")), 60.0)
	_ok(gp.balloon_blocks(a), "balloon at 60%% blocks (p=%.0f)" % gp.balloon_pressure(a))
	gs.set_value(a, "gas_ml", 30.0)
	gs.set_value(a, "fluid_ml", 5.0)
	gp._recompute_pressure(a)
	for i in 40:
		gp.step(GutPhysicsScript.STEP)
	_ok(float(gs.get_value(b, "gas_ml")) < 0.01 and float(gs.get_value(b, "fluid_ml")) < 0.01, "blocked: no gas/fluid out of balloon segment")
	# 反向：b 里的内容物进不去 a
	gs.set_value(b, "gas_ml", 30.0)
	gp._recompute_pressure(b)
	var ga := float(gs.get_value(a, "gas_ml"))
	for i2 in 40:
		gp.step(GutPhysicsScript.STEP)
	_ok(absf(float(gs.get_value(a, "gas_ml")) - ga) < 0.01, "blocked: no flow into balloon segment")
	# 缩到 < 50% 恢复
	gp.adjust_balloon(a, 45.0 - gp.balloon_ml(a))
	_ok(not gp.balloon_blocks(a), "45%% no longer blocks")
	for i3 in 40:
		gp.step(GutPhysicsScript.STEP)
	_ok(absf(float(gs.get_value(a, "gas_ml")) - ga) > 0.5, "diffusion resumes below 50%%")
	gp.reset()


func _check_burst(gs, gp) -> void:
	var si := _si_id(gs)
	gp.reset()
	gp.place_balloon(si, float(gs.get_value(si, "s0")), 100.0)
	_ok(float(gs.get_value(si, "pressure")) >= 99.0, "balloon at full capacity → pressure 100")
	var hp0 := float(gs.get_value(si, "hp"))
	var perf_seen := false
	var n := 0
	while n < 600 and not bool(gs.get_value(si, "ruptured")):
		gp.adjust_balloon(si, 3.0)
		gp.step(GutPhysicsScript.STEP)
		if n == 5:
			_ok(gp.wall_fatigue(si) > 0 and gs.get_value(si, "hp") == hp0, "over-inflating builds fatigue first")
		if bool(gs.get_value(si, "perforated")):
			perf_seen = true
		n += 1
	_ok(perf_seen, "perforates when hp < 20")
	_ok(bool(gs.get_value(si, "ruptured")) and float(gs.get_value(si, "hp")) <= 0.0, "ruptures at hp 0 (%d steps)" % n)
	_ok(not gp.has_balloon(si), "balloon gone after burst")
	gp.reset()


func _check_endoscope_balloon(org: Node, gs, gp) -> void:
	gp.reset()
	var em: Node = player.call("get_endoscope")
	_ok(em != null, "endoscope present")
	if em == null:
		return
	if not bool(em.call("is_active")):
		_ok(bool(em.call("enter", "anus")), "enter anus endoscope")
		await _frames(6)
	var ui: Node = hud.get("endoscope_ui")
	var btns: Dictionary = ui.get("tool_buttons")
	_ok(btns.has("balloon") and ui.get("btn_balloon_plus") != null and ui.get("btn_balloon_minus") != null, "balloon tool button + +/- buttons")
	em.call("set_tool", "balloon")
	em.set("depth_goal", float(em.call("path_length")) * 0.15)
	em.set("depth", float(em.get("depth_goal")))
	await _frames(4)
	var sid: int = int(em.call("tip_segment_id"))
	_ok(sid >= 0, "tip in body (%d)" % sid)
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	_ok(gp.has_balloon(sid), "trigger places balloon at tip segment")
	var m0: float = gp.balloon_ml(sid)
	em.call("set_balloon_hold", 1)
	for i in 10:
		em.call("_tick_tool", 0.05)
	em.call("set_balloon_hold", 0)
	var m1: float = gp.balloon_ml(sid)
	_ok(m1 > m0 + 1.0, "+ inflates (%.1f → %.1f)" % [m0, m1])
	em.call("set_balloon_hold", -1)
	for i2 in 5:
		em.call("_tick_tool", 0.05)
	em.call("set_balloon_hold", 0)
	_ok(gp.balloon_ml(sid) < m1 - 0.5, "- deflates")
	# 3D 球体：共享网格、脏器层、半径随体积变
	org.call("_sync_gut_balloons")
	var nodes: Dictionary = org.get("_balloon_nodes")
	_ok(nodes.has(sid), "balloon 3D node created")
	if nodes.has(sid):
		var mi: MeshInstance3D = nodes[sid]
		_ok(mi.mesh is SphereMesh and mi.layers == (1 << 19), "shared SphereMesh on ORGAN_LIGHT_LAYER")
		var r1 := mi.global_transform.basis.x.length()
		var mesh1 = mi.mesh
		gp.adjust_balloon(sid, 40.0)
		org.call("_sync_gut_balloons")
		_ok(mi.global_transform.basis.x.length() > r1 * 1.1 and mi.mesh == mesh1, "radius grows, mesh not rebuilt")
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	_ok(not gp.has_balloon(sid), "trigger again removes balloon")
	org.call("_sync_gut_balloons")
	_ok(not (org.get("_balloon_nodes") as Dictionary).has(sid), "3D node removed")
	gp.reset()

