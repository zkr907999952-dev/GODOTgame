extends "res://scripts/tests/v0452_check.gd"
## 0.4.51：X 键 / 透视按钮三态循环 + 肠段矩阵点选高亮（along 区间 + shader uniform）。
## 0.4.58（GB-33）：三态 → 四态（新增内脏模式）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0450_check.gd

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
	var org: Node = player.call("get_organs")
	await _check_tristate(org)
	await _check_highlight(org)
	print("v0450_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _state(org: Node) -> String:
	return "xray=%s route=%s show=%s" % [str(org.get("xray_enabled")), str(org.get("gut_route_enabled")), str(org.call("gut_route_should_show"))]


func _check_tristate(org: Node) -> void:
	var gr: Node = main
	var btn := hud.find_child("XrayButton", true, false) as Button
	_ok(btn != null, "xray button exists")
	# 起始：透视 + 显示路径（默认）
	gr.call("apply_xray_mode", 1)
	await _frames(2)
	_ok(bool(org.get("xray_enabled")) and bool(org.get("gut_route_enabled")) and bool(org.call("gut_route_should_show")), "state 1: xray on, route shown (" + _state(org) + ")")
	# X 键：1 → 2（不透视、不显示路径）
	gr.call("cycle_xray_mode")
	await _frames(2)
	_ok(not bool(org.get("xray_enabled")) and not bool(org.call("gut_route_should_show")), "X from state 1 -> xray off, no route (" + _state(org) + ")")
	# 2 → 0（透视、不显示路径）
	gr.call("cycle_xray_mode")
	await _frames(2)
	_ok(bool(org.get("xray_enabled")) and not bool(org.get("gut_route_enabled")) and not bool(org.call("gut_route_should_show")), "X from state 2 -> xray on, route hidden (" + _state(org) + ")")
	_ok(btn != null and btn.text == "透视", "button label in state 0 (" + (btn.text if btn else "") + ")")
	var chk := hud.find_child("GutRouteToggle", true, false) as CheckButton
	# 0.4.58 四态：0 → 3（内脏模式，默认不显示路线）
	if btn != null:
		btn.emit_signal("toggled", true)
	await _frames(2)
	_ok(gr.call("xray_mode_of", org) == 3 and bool(org.get("viscera_only")), "xray button cycles 0 -> 3 viscera-only (" + _state(org) + ")")
	_ok(btn != null and btn.text == "内脏", "button label in viscera mode (" + (btn.text if btn else "") + ")")
	_ok(not bool(org.call("gut_route_should_show")), "viscera mode: route hidden by default")
	# 3 → 1（透视+路径）
	if btn != null:
		btn.emit_signal("toggled", true)
	await _frames(2)
	_ok(gr.call("xray_mode_of", org) == 1 and not bool(org.get("viscera_only")) and bool(org.call("gut_route_should_show")), "xray button cycles 3 -> 1 (" + _state(org) + ")")
	_ok(btn != null and btn.text == "透视+路径", "button label in state 1 (" + (btn.text if btn else "") + ")")
	_ok(chk != null and chk.button_pressed, "settings route toggle follows the four-state")
	# 1 → 2
	if btn != null:
		btn.emit_signal("toggled", true)
	await _frames(2)
	_ok(not bool(org.get("xray_enabled")) and btn != null and btn.text == "透视关", "xray button cycles 1 -> 2 (off)")
	_ok(chk != null and chk.button_pressed, "route toggle keeps its own value while x-ray is off")
	# 2 → 0
	gr.call("cycle_xray_mode")
	await _frames(2)
	_ok(gr.call("xray_mode_of", org) == 0 and bool(org.get("xray_enabled")) and not bool(org.get("gut_route_enabled")), "X from state 2 -> 0 (xray, no route)")
	gr.call("apply_xray_mode", 1)
	await _frames(2)


func _check_highlight(org: Node) -> void:
	var gs = org.call("gut_segments")
	var tgl := hud.find_child("GutSegToggle", true, false) as CheckButton
	_ok(tgl != null and gs != null and gs.ok, "segment panel available")
	if tgl == null:
		return
	tgl.button_pressed = true
	await _frames(3)
	var id: int = gs.id_of("空肠3")
	var cell := hud.find_child("Seg_%d" % id, true, false) as Button
	_ok(cell != null, "segment square exists")
	if cell == null:
		return
	var rec: Dictionary = gs.record(id)
	cell.emit_signal("pressed")
	await _frames(2)
	var st: Dictionary = org.call("gut_highlight_state")
	_ok(str(st.get("kind", "")) == "small_intestine" and absf(float(st.get("lo", -1.0)) - float(rec["along0"])) < 1e-5 and absf(float(st.get("hi", -1.0)) - float(rec["along1"])) < 1e-5, "click highlights the segment's along range " + str(st))
	var found := false
	for mi in org.get("organ_meshes"):
		if str((mi as Node).get_meta("organ_kind", "")) == "small_intestine":
			var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
			var v: Vector4 = mat.get_shader_parameter("gut_hl")
			found = v.z > 0.0 and absf(v.x - float(rec["along0"])) < 1e-5
	_ok(found, "small-intestine material gets the gut_hl uniform")
	var colon_off := true
	for mi2 in org.get("organ_meshes"):
		if str((mi2 as Node).get_meta("organ_kind", "")) == "colon":
			var v2: Vector4 = ((mi2 as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("gut_hl")
			colon_off = colon_off and v2.z == 0.0
	_ok(colon_off, "colon is not highlighted")
	# 点另一块 → 切换
	var id2: int = gs.id_of("回肠2")
	(hud.find_child("Seg_%d" % id2, true, false) as Button).emit_signal("pressed")
	await _frames(2)
	st = org.call("gut_highlight_state")
	_ok(absf(float(st.get("lo", -1.0)) - float(gs.get_value(id2, "along0"))) < 1e-5, "clicking another square switches the highlight")
	# 再点同一块 → 取消
	(hud.find_child("Seg_%d" % id2, true, false) as Button).emit_signal("pressed")
	await _frames(2)
	_ok((org.call("gut_highlight_state") as Dictionary).is_empty(), "clicking the same square clears the highlight")
	# 大肠
	var cid: int = gs.id_of("升结肠1")
	(hud.find_child("Seg_%d" % cid, true, false) as Button).emit_signal("pressed")
	await _frames(2)
	_ok(str((org.call("gut_highlight_state") as Dictionary).get("kind", "")) == "colon", "colon segment highlights the colon")
	tgl.button_pressed = false
	await _frames(2)
	_ok((org.call("gut_highlight_state") as Dictionary).is_empty(), "closing the panel clears the highlight")
