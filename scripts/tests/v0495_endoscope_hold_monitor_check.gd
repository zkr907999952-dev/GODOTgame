extends SceneTree
## t147u–t150u：内窥镜保持 / 取出 / 无线「内窥镜显示器」（载具菜单可放置、实时画面、交互打开内窥镜）/ 入口常驻透视旁 / 自回正 / 全屏观察。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0495_endoscope_hold_monitor_check.gd
##   ROUCHANG_PROBE_LIGHT=omni godot ...（手机灯型）

var fails := 0
var main: Node
var player: Node
var em: Node
var ui: Node
var hud: Node
var organs: Node
var vs: Node


func _initialize() -> void:
	Engine.max_fps = 60   # 按帧数等待的步骤与机器快慢无关（headless 不开垂直同步，空闲机器能跑到 150 fps）
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0495: OK   ", m)
	else:
		fails += 1
		push_error("v0495: FAIL " + m)


func _p(v4: Vector4) -> Vector3:
	return Vector3(v4.x, v4.y, v4.z)


func _scope_on() -> bool:
	var u: Array = organs.call("scope_state_uniforms")
	return (u[1] as Vector4) != Vector4.ZERO or float(organs.get("anus_mix")) > 0.0


func _press(ctrl: Control, pos: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = pos
	ui.call("_on_view_gui_input", ev)


func _move(pos: Vector2, rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.relative = rel
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ui.call("_on_view_gui_input", ev)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	player = main.get_node("Player")
	em = player.call("get_endoscope")
	hud = main.get_node_or_null("HUD")
	if hud == null:
		for n in main.get_children():
			if n.get("endoscope_ui") != null:
				hud = n
	ui = hud.get("endoscope_ui") if hud else null
	organs = player.call("get_organs")
	vs = main.get("vehicle_system")
	_ok(em != null and ui != null and organs != null and vs != null, "endoscope / HUD / organs / vehicle system exist")
	await _monitor_spawn_checks()
	await _hold_checks()
	await _recenter_checks()
	await _fullscreen_checks()
	await _extract_checks()
	await _monitor_interact_checks()
	await _tail_checks()
	print("v0495_endoscope_hold_monitor_check: fails=", fails)
	quit(1 if fails > 0 else 0)


var mon: Node3D


func _monitor_spawn_checks() -> void:
	# 载具菜单项
	var panel: Control = hud.get("_panel_vehicle")
	var found := false
	for b in panel.find_children("*", "Button", true, false):
		if (b as Button).text == "生成内窥镜显示器":
			found = true
	_ok(found, "载具 panel has 生成内窥镜显示器")
	mon = vs.call("spawn_at_aim", "endo_monitor")
	await _frames(3)
	_ok(mon != null and mon.is_in_group("endoscope_monitors") and str(vs.call("kind_of", mon)) == "endo_monitor", "spawn_at_aim(endo_monitor) → monitor registered as 载具 kind endo_monitor")
	var scr := mon.get_node("Screen") as MeshInstance3D
	var qm := scr.mesh as QuadMesh
	_ok(qm.size.x >= 0.5 and qm.size.y >= 0.37, "screen bigger than the old 0.30 × 0.225 placeholder (%s)" % str(qm.size))
	# t146u：屏幕换成 unshaded 鱼眼 ShaderMaterial（scripts/fx/probe_fisheye.gd）
	var sm := scr.material_override as ShaderMaterial
	_ok(sm != null and sm.shader != null and sm.shader.code.contains("unshaded"), "screen material unshaded (mobile-safe)")
	_ok(mon.find_children("*", "Light3D", true, false).is_empty(), "monitor adds no lights")
	_ok(not bool(mon.call("is_powered")) and mon.call("screen_texture") == null and not bool(sm.get_shader_parameter("screen_on")), "screen black while scope off")
	_ok(float(vs.call("enter_radius", mon)) > 0.5, "monitor has an interaction radius")
	var rig: Node = em.get("_rig")
	if rig:
		_ok(rig.get_node_or_null("Monitor") == null, "no monitor hanging off the scope rig (wireless)")


func _hold_checks() -> void:
	_ok(bool(em.call("enter", "anus")), "enter anus")
	await _frames(4)
	var p = em.get("path")
	em.call("set_depth_now", float(p.entry_s) + 0.25)
	await _frames(4)
	_ok(mon.call("screen_texture") == em.call("probe_texture") and mon.call("screen_texture") != null, "monitor shows the probe viewport texture (no second camera)")
	_ok(str(em.call("feed_policy")) == "always", "in mode: probe viewport updates every frame")
	var d0 := float(em.get("depth"))
	em.call("exit")
	await _frames(4)
	_ok(not bool(em.call("is_active")) and bool(em.get("held")) and bool(em.call("is_inserted")), "exit inside the body → held")
	_ok(absf(float(em.get("depth")) - d0) < 1e-4, "held scope keeps its depth (%.3f)" % float(em.get("depth")))
	_ok(_scope_on(), "held: deformation still applied")
	_ok(bool((em.get("_rig") as Node3D).visible), "held: tube still visible")
	_ok(bool(mon.call("is_powered")) and mon.call("screen_texture") != null, "held: monitor screen still live")
	_ok(not bool(player.call("is_body_mode_held")), "held: character free to move")
	_ok(not bool(main.call("_endoscope_on")), "held: other modes not blocked by the endoscope")
	var pol := str(em.call("feed_policy"))
	_ok(pol in ["idle", "half"], "held: reduced feed policy (%s)" % pol)
	if pol == "idle":
		_ok((em.get("_viewport") as SubViewport).render_target_update_mode == SubViewport.UPDATE_DISABLED, "held + monitor not on screen → probe viewport paused")
	# 角色移动 → 镜子跟着身体
	var tip0: Vector3 = em.call("tip_world")
	player.global_position += Vector3(0.6, 0, 0)
	await _frames(4)
	var tip1: Vector3 = em.call("tip_world")
	_ok(tip1.distance_to(tip0) > 0.3, "held scope follows the body when she moves (%.2f m)" % tip1.distance_to(tip0))
	player.global_position -= Vector3(0.6, 0, 0)
	await _frames(4)
	# 入口按钮
	hud.call("_refresh_surgery_ui")
	await _frames(2)
	var eb: Button = ui.get("btn_enter")
	var xr: Rect2 = (hud.get("_btn_xray") as Control).get_global_rect()
	var er := Rect2(eb.position, eb.size)
	_ok(eb.visible and eb.text == "内窥镜·体内", "entry button visible while held (%s)" % eb.text)
	_ok(absf(er.position.y - xr.position.y) < 1.0 and er.end.x <= xr.position.x + 0.5 and xr.position.x - er.end.x < 20.0, "entry button sits left of 透视 (%s vs %s)" % [str(er), str(xr)])
	eb.emit_signal("pressed")
	await _frames(3)
	_ok(bool(em.call("is_active")) and not bool(em.get("held")) and absf(float(em.get("depth")) - d0) < 0.01, "pressing it resumes the held scope at the same depth")
	_ok(eb.text == "退出内窥镜", "entry button = 退出内窥镜 in mode")
	var ex: Button = ui.get("btn_extract")
	_ok(ex.visible and ex.text == "取出内窥镜", "取出内窥镜 button visible in mode")
	_ok(not Rect2(ex.position, ex.size).intersects(er) and not Rect2(ex.position, ex.size).intersects(xr), "取出内窥镜 does not overlap entry / 透视")


func _recenter_checks() -> void:
	em.call("set_view_control", true)
	em.set("yaw", 0.6)
	em.set("pitch", -0.3)
	await _frames(60)
	_ok(absf(float(em.get("yaw")) - 0.6) < 1e-3, "view control on: view stays where rotated")
	em.call("set_view_control", false)
	await _frames(20)
	var y_mid := float(em.get("yaw"))
	await _frames(160)
	var y_end := float(em.get("yaw"))
	_ok(y_mid < 0.6 - 0.05 and y_mid > 0.05, "after leaving view control the view returns slowly (0.33 s: yaw %.3f)" % y_mid)
	_ok(absf(y_end) < 0.03 and absf(float(em.get("pitch"))) < 0.03, "…and reaches the initial orientation (3 s: yaw %.3f pitch %.3f)" % [y_end, float(em.get("pitch"))])


func _fullscreen_checks() -> void:
	await _frames(2)
	var vf: Control = ui.get("view_frame")
	var pos0 := vf.position
	var c := vf.size * 0.5
	# 小抖动（< 8 px）不挪窗口
	_press(vf, c, true)
	_move(c + Vector2(3, 2), Vector2(3, 2))
	_press(vf, c + Vector2(3, 2), false)
	await _frames(2)
	_ok(vf.position.distance_to(pos0) < 0.5 and not bool(ui.get("fullscreen")), "single tap with tiny jitter: window not moved, not fullscreen")
	# 双击 → 全屏
	_press(vf, c, true)
	_press(vf, c, false)
	await _frames(2)
	var v: Vector2 = vf.get_viewport().get_visible_rect().size
	_ok(bool(ui.get("fullscreen")) and bool(em.get("fullscreen")), "double tap → fullscreen")
	_ok(vf.size.distance_to(v) < 1.0 and vf.position.length() < 1.0, "fullscreen window covers the screen (%s / %s)" % [str(vf.size), str(v)])
	var bx: Button = ui.get("btn_exit_full")
	_ok(bx.visible and bx.text == "退出全屏", "退出全屏 button shown")
	_ok((em.get("_viewport") as SubViewport).size == em.get("VIEW_SIZE_FULL"), "probe viewport upscaled in fullscreen")
	# 全屏拖动 = 转探头（不开探头视角）
	_ok(not bool(em.get("view_control")), "view control is off")
	var y0 := float(em.get("yaw"))
	_press(vf, c, true)
	await _frames(1)
	for i in 10:
		_move(c + Vector2(-10 * (i + 1), 0), Vector2(-10, 0))
	await _frames(2)
	var y1 := float(em.get("yaw"))
	_ok(absf(y1 - y0) > 0.3, "fullscreen drag rotates the probe (yaw %.3f → %.3f)" % [y0, y1])
	_ok(vf.position.length() < 1.0, "fullscreen drag doesn't move the window")
	await _frames(15)
	_ok(absf(float(em.get("yaw")) - y1) < 1e-3, "while still holding: no recentre")
	_press(vf, c, false)
	await _frames(20)
	_ok(absf(float(em.get("yaw")) - y1) < 0.02, "released: waits a moment before recentring")
	await _frames(200)
	_ok(absf(float(em.get("yaw"))) < 0.05, "released: recentres (yaw %.3f)" % float(em.get("yaw")))
	bx.emit_signal("pressed")
	await _frames(3)
	_ok(not bool(ui.get("fullscreen")) and vf.size.x < v.x - 10.0, "退出全屏 restores the floating window")
	_ok((em.get("_viewport") as SubViewport).size == em.get("VIEW_SIZE"), "probe viewport back to normal size")
	# 单指拖动仍然挪窗口
	var p1 := vf.position
	var cc := vf.size * 0.5
	await _frames(25)   # 与上次点击拉开（不算双击）
	_press(vf, cc, true)
	for i in 6:
		_move(cc + Vector2(-8 * (i + 1), 6 * (i + 1)), Vector2(-8, 6))
	_press(vf, cc + Vector2(-48, 36), false)
	await _frames(2)
	_ok(vf.position.distance_to(p1) > 20.0 and not bool(ui.get("fullscreen")), "single drag still moves the floating window (%.0f px)" % vf.position.distance_to(p1))


func _extract_checks() -> void:
	var p = em.get("path")
	em.call("set_depth_now", float(p.entry_s) + 0.6)
	await _frames(2)
	var ex: Button = ui.get("btn_extract")
	var d0 := float(em.get("depth"))
	ex.emit_signal("pressed")
	await _frames(60)
	var d1 := float(em.get("depth"))
	var spd := d0 - d1
	_ok(bool(em.get("extracting")) and spd > 0.2 and spd < 0.4, "extract retracts fast (%.2f m/s)" % spd)
	_ok(bool(mon.call("is_powered")), "monitor still live while extracting")
	for i in 60 * 6:
		if not bool(em.call("is_powered")):
			break
		await process_frame
	await _frames(3)
	_ok(not bool(em.call("is_active")) and not bool(em.call("is_inserted")) and not bool(em.call("is_powered")), "extraction finished → scope off and out of mode")
	_ok(not _scope_on(), "deformation cleared")
	_ok(not bool((em.get("_rig") as Node3D).visible), "tube hidden")
	_ok(mon.call("screen_texture") == null and not bool(((mon.get_node("Screen") as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("screen_on")), "monitor screen black")
	_ok((em.get("_viewport") as SubViewport).render_target_update_mode == SubViewport.UPDATE_DISABLED, "probe viewport stopped")
	# 保持中也能取出
	_ok(bool(em.call("enter", "anus")), "re-enter")
	await _frames(3)
	em.call("set_depth_now", float(em.get("path").entry_s) + 0.1)
	em.call("exit")
	await _frames(2)
	_ok(bool(em.get("held")) and bool(em.call("extract")), "extract while held")
	for i in 60 * 3:
		if not bool(em.call("is_powered")):
			break
		await process_frame
	_ok(not bool(em.call("is_powered")), "held extraction finishes and turns off")
	# 体外就退出 → 直接关机（不保持）
	em.call("enter", "anus")
	await _frames(3)
	em.call("exit")
	await _frames(2)
	_ok(not bool(em.call("is_powered")), "exit while still outside the body turns the scope off")


func _monitor_interact_checks() -> void:
	# 站到显示器旁边：nearest = 显示器，按「上载具」= 打开内窥镜
	player.global_position = mon.global_position + mon.global_transform.basis.z * 0.8
	await _frames(4)
	_ok(vs.get("nearest") == mon, "player near the monitor → it is the nearest 载具")
	hud.call("_refresh_vehicle_touch")
	var be: Button = hud.get("_btn_enter_exit")
	if be:
		_ok(be.text == "打开内窥镜", "enter button reads 打开内窥镜 (%s)" % be.text)
	var picker: Control = ui.get("picker")
	picker.visible = false
	_ok(bool(vs.call("try_enter")) and picker.visible and vs.get("occupied") == null, "no scope inserted: monitor interaction opens the insertion picker (not occupied)")
	ui.call("choose_site", "anus")
	await _frames(3)
	em.call("set_depth_now", float(em.get("path").entry_s) + 0.15)
	em.call("exit")
	await _frames(3)
	_ok(bool(em.get("held")), "held again")
	_ok(bool(vs.call("try_enter")) and bool(em.call("is_active")), "scope inserted: monitor interaction goes straight into endoscope mode")
	em.call("force_off")
	await _frames(3)


func _tail_checks() -> void:
	em.call("enter", "mouth")
	await _frames(3)
	var p = em.get("path")
	em.call("set_depth_now", float(p.entry_s) + 0.05)
	await _frames(2)
	var pts: PackedVector4Array = em.call("tube_points")
	var s0: Vector3 = p.position_at(0.0)
	var tail := _p(pts[pts.size() - 1])
	var tl := float(em.get("TAIL_LEN")) + float(em.get("TAIL_DROOP"))
	_ok(tail.distance_to(s0) <= tl + 0.01, "wireless: tube ends in a short free tail outside the body (%.3f m)" % tail.distance_to(s0))
	var anchor := Node3D.new()
	root.add_child(anchor)
	anchor.global_position = s0 + Vector3(0.1, -0.1, 0.05)
	em.call("set_tail_anchor", anchor)
	await _frames(2)
	pts = em.call("tube_points")
	_ok(_p(pts[pts.size() - 1]).distance_to(anchor.global_position) < 1e-4, "tail_anchor hook: tail end follows the anchor node")
	em.call("set_tail_anchor", null)
	anchor.queue_free()
	var lamp: Light3D = em.call("probe_light")
	var omni := bool(em.get("probe_light_omni"))
	_ok(lamp != null and ((lamp is OmniLight3D) == omni), "probe light kind unchanged (%s)" % lamp.get_class())
	em.call("force_off")
	await _frames(3)
