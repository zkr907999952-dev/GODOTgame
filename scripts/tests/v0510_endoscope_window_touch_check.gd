extends SceneTree
## t152u：探头小窗——真机一次手指 = 模拟鼠标（device -1，先到）+ ScreenTouch，单击不能进全屏、要能拖动；双击 / 双触才全屏。
## 另：退出全屏贴顶、内窥镜模式隐藏无关 HUD 按键、内窥镜显示器屏幕面积 ×4（SCREEN_LINEAR_SCALE 2）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0510_endoscope_window_touch_check.gd

var fails := 0
var main: Node
var player: Node
var em: Node
var ui: Node
var hud: Node
var vf: Control


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0510: OK   ", m)
	else:
		fails += 1
		push_error("v0510: FAIL " + m)


# ---- 事件：parse = 走引擎输入管线（会生成触摸模拟鼠标，和真机一样）；push = 直接进视口（只有这一种事件）
func _finger_down(p: Vector2, engine: bool) -> void:
	var t := InputEventScreenTouch.new()
	t.index = 0
	t.pressed = true
	t.position = p
	if engine:
		Input.parse_input_event(t)
	else:
		root.push_input(t, true)
	await _frames(2)


func _finger_move(p: Vector2, rel: Vector2, engine: bool) -> void:
	var d := InputEventScreenDrag.new()
	d.index = 0
	d.position = p
	d.relative = rel
	if engine:
		Input.parse_input_event(d)
	else:
		root.push_input(d, true)
	await _frames(1)


func _finger_up(p: Vector2, engine: bool) -> void:
	var t := InputEventScreenTouch.new()
	t.index = 0
	t.pressed = false
	t.position = p
	if engine:
		Input.parse_input_event(t)
	else:
		root.push_input(t, true)
	await _frames(2)


func _mouse(p: Vector2, down: bool, device: int) -> void:
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_LEFT
	m.pressed = down
	m.position = p
	m.global_position = p
	m.device = device
	root.push_input(m, true)
	await _frames(1)


func _mouse_move(p: Vector2, rel: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	m.relative = rel
	m.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(m, true)
	await _frames(1)


func _center() -> Vector2:
	return vf.get_global_rect().get_center()


func _tap(p: Vector2, engine: bool) -> void:
	await _finger_down(p, engine)
	await _finger_up(p, engine)


func _drag(p: Vector2, delta: Vector2, engine: bool, steps: int = 5) -> void:
	await _finger_down(p, engine)
	for i in steps:
		await _finger_move(p + delta * float(i + 1) / float(steps), delta / float(steps), engine)
	await _finger_up(p + delta, engine)
	await _frames(2)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	player = main.get_node("Player")
	em = player.call("get_endoscope")
	for n in main.get_children():
		if n.get("endoscope_ui") != null:
			hud = n
	ui = hud.get("endoscope_ui")
	vf = ui.get("view_frame")
	root.size = Vector2i(1024, 465)
	if hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", 1.0)
	await _frames(6)
	print("v0510: info emulate_mouse_from_touch=", Input.emulate_mouse_from_touch, " emulate_touch_from_mouse=", Input.emulate_touch_from_mouse)
	ui.call("choose_site", "anus")
	await _frames(6)
	_ok(bool(em.call("is_active")), "endoscope mode on")
	for engine in [true, false]:
		await _touch_checks("engine pipeline (emulated mouse)" if engine else "touch only", engine)
	await _mouse_checks()
	await _fullscreen_button_check()
	await _chrome_checks()
	await _monitor_scale_check()
	print("v0510_endoscope_window_touch_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _reset_window() -> void:
	ui.set("fullscreen", false)
	em.set("fullscreen", false)
	ui.set("view_ratio", Vector2(-1, -1))
	await _frames(3)


func _touch_checks(tag: String, engine: bool) -> void:
	await _reset_window()
	# 1) 单击 → 不全屏
	await _tap(_center(), engine)
	await _frames(3)
	_ok(not bool(ui.get("fullscreen")), "[%s] single tap does NOT enter fullscreen" % tag)
	# 2) 单指拖动 → 挪窗口
	var p0 := vf.position
	var c := _center()
	print("v0510: dbg [%s] before drag window=%s center=%s ratio=%s full=%s ptr=%s" % [tag, str(p0), str(c), str(ui.get("view_ratio")), str(ui.get("fullscreen")), str(ui.get("_ptr"))])
	await _drag(c, Vector2(160, -70), engine)
	print("v0510: dbg [%s] after drag window=%s ratio=%s full=%s ptr=%s viewdrag=%s" % [tag, str(vf.position), str(ui.get("view_ratio")), str(ui.get("fullscreen")), str(ui.get("_ptr")), str(ui.get("_view_drag"))])
	var moved := vf.position - p0
	_ok(moved.distance_to(Vector2(160, -70)) < 4.0 and not bool(ui.get("fullscreen")), "[%s] single-finger drag moves the window (%s)" % [tag, str(moved)])
	# 3) 拖动后再单击 → 仍不全屏（拖动清掉了双击计时）
	await _tap(_center(), engine)
	await _frames(2)
	_ok(not bool(ui.get("fullscreen")), "[%s] tap after a drag is a single tap" % tag)
	# 4) 双触 → 全屏
	await _frames(30)
	c = _center()
	await _tap(c, engine)
	await _tap(c, engine)
	await _frames(3)
	_ok(bool(ui.get("fullscreen")), "[%s] double tap → fullscreen" % tag)
	# 5) 全屏里拖动 → 转探头
	em.call("reset_view_dir")
	await _frames(2)
	var y0 := float(em.get("yaw"))
	await _finger_down(Vector2(600, 300), engine)
	for i in 6:
		await _finger_move(Vector2(600 - 15 * (i + 1), 300), Vector2(-15, 0), engine)
	await _frames(1)
	var y1 := float(em.get("yaw"))
	await _finger_up(Vector2(510, 300), engine)
	_ok(absf(y1 - y0) > 0.3, "[%s] fullscreen drag rotates the probe (yaw %.3f → %.3f)" % [tag, y0, y1])
	# 6) 全屏里双触 → 退出全屏；单击不退出
	await _frames(30)
	await _tap(Vector2(600, 300), engine)
	await _frames(2)
	_ok(bool(ui.get("fullscreen")), "[%s] single tap in fullscreen keeps fullscreen" % tag)
	await _tap(Vector2(600, 300), engine)
	await _frames(3)
	_ok(not bool(ui.get("fullscreen")), "[%s] double tap in fullscreen → exit fullscreen" % tag)
	await _frames(30)


func _mouse_checks() -> void:
	await _reset_window()
	var c := _center()
	await _mouse(c, true, 32)
	await _mouse(c, false, 32)
	await _frames(2)
	_ok(not bool(ui.get("fullscreen")), "[mouse] single click does not enter fullscreen")
	var p0 := vf.position
	await _mouse(c, true, 32)
	for i in 5:
		await _mouse_move(c + Vector2(-20 * (i + 1), 10 * (i + 1)), Vector2(-20, 10))
	await _mouse(c + Vector2(-100, 50), false, 32)
	await _frames(2)
	_ok((vf.position - p0).distance_to(Vector2(-100, 50)) < 4.0, "[mouse] drag moves the window (%s)" % str(vf.position - p0))
	await _frames(30)
	c = _center()
	await _mouse(c, true, 32)
	await _mouse(c, false, 32)
	await _mouse(c, true, 32)
	await _mouse(c, false, 32)
	await _frames(2)
	_ok(bool(ui.get("fullscreen")), "[mouse] double click → fullscreen")
	ui.call("set_fullscreen", false)
	await _frames(30)
	# 模拟鼠标单独出现（没有 ScreenTouch）：仍按一次点按处理
	c = _center()
	await _mouse(c, true, InputEvent.DEVICE_ID_EMULATION)
	await _mouse(c, false, InputEvent.DEVICE_ID_EMULATION)
	await _frames(2)
	_ok(not bool(ui.get("fullscreen")), "[emulated mouse only] ignored, no fullscreen")


func _fullscreen_button_check() -> void:
	ui.call("set_fullscreen", true)
	await _frames(4)
	var b: Control = ui.get("btn_exit_full")
	var safe: Vector4 = hud.get("_safe")
	_ok(b.visible and absf(b.position.y - safe.y) < 0.5, "退出全屏 sits at the top edge (y %.1f, safe top %.1f)" % [b.position.y, safe.y])
	ui.call("set_fullscreen", false)
	await _frames(3)


func _chrome_checks() -> void:
	em.call("force_off")
	await _frames(6)
	var keys := ["_btn_map", "_btn_vehicle", "_btn_camera", "_btn_interact", "_status"]
	var before := {}
	for k in keys:
		var c := hud.get(k) as Control
		before[k] = c.visible if c else false
	ui.call("choose_site", "anus")
	await _frames(6)
	var hid := []
	for k in keys:
		var c := hud.get(k) as Control
		if c == null or not c.visible:
			hid.append(k)
	_ok(hid.size() == keys.size(), "in endoscope mode hidden: %s" % str(hid))
	var keep := []
	for pair in [["透视", "_btn_xray"], ["设置", "_btn_settings"]]:
		var c := hud.get(pair[1]) as Control
		if c and c.visible:
			keep.append(pair[0])
	for pair in [["退出内窥镜", "btn_enter"], ["取出内窥镜", "btn_extract"], ["探头视角", "btn_view_ctl"]]:
		var c := ui.get(pair[1]) as Control
		if c and c.visible:
			keep.append(pair[0])
	_ok(keep.size() == 5, "kept visible: %s" % str(keep))
	em.call("exit")
	await _frames(6)
	var restored := true
	for k in keys:
		var c := hud.get(k) as Control
		if c and c.visible != before[k]:
			restored = false
	_ok(restored, "leaving endoscope mode restores those buttons")


func _monitor_scale_check() -> void:
	var vs: Node = main.get("vehicle_system")
	var mon: Node3D = vs.call("spawn_at_aim", "endo_monitor")
	await _frames(3)
	var scr := mon.get_node("Screen") as MeshInstance3D
	var sz := (scr.mesh as QuadMesh).size
	_ok( sz.distance_to(Vector2(2.24, 1.68)) < 1e-4,
		"screen %.2f × %.2f m = 4× linear of 0.56 × 0.42 (t153u)" % [sz.x, sz.y])
	var base := mon.get_node("Base") as MeshInstance3D
	var bb := base.mesh.get_aabb()
	_ok(absf((base.position.y + bb.position.y)) < 0.005, "base stands on the floor (bottom y %.3f)" % (base.position.y + bb.position.y))
	var case := mon.get_node("Case") as MeshInstance3D
	var cs := (case.mesh as BoxMesh).size
	_ok(cs.x > sz.x and cs.y > sz.y and absf(cs.x - sz.x - 0.12) < 1e-3, "case frame ×2 around the big screen (%s)" % str(cs))
	var bottom := case.position.y - cs.y * 0.5
	_ok(absf(bottom - 1.11) < 0.005, "case bottom on the original pole top 1.11 m (%.3f)" % bottom)
	var bm := base.mesh as CylinderMesh
	_ok(absf(bm.bottom_radius - 0.25) < 1e-4 and absf(bm.height - 0.04) < 1e-4, "base back to original size (t170u, r %.3f h %.3f)" % [bm.bottom_radius, bm.height])
	var pole := mon.get_node("Pole") as MeshInstance3D
	var pmm := pole.mesh as CylinderMesh
	var ptop := pole.position.y + pmm.height * 0.5
	_ok(absf(pmm.top_radius - 0.016) < 1e-4 and ptop >= bottom and ptop <= bottom + 0.1, "pole original thickness, top inside the case bottom (%.3f)" % ptop)
