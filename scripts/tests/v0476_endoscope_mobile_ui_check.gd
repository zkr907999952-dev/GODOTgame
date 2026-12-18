extends SceneTree
## t132u：内窥镜手机 UI 布局。探头画面可拖拽悬浮窗（默认左侧 4–46% × 30–85%）、右侧 ▲前进 / ▼后退 完整可见、
## 左上「退出内窥镜 / 探头视角」不与 设置 / 地图 / 切换·控制 / 提示文字重合。只比较控件矩形，不截图。
##   godot --headless --path . -s res://scripts/tests/v0476_endoscope_mobile_ui_check.gd

var main: Node
var player: Node
var hud: Node
var em: Node
var ui: Node
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0476: OK   ", m)
	else:
		fails += 1
		push_error("v0476: FAIL " + m)


func _r(c: Control) -> Rect2:
	var r := c.get_global_rect()
	if r.size.x < 2.0 or r.size.y < 2.0:
		r.size = Vector2(maxf(r.size.x, c.custom_minimum_size.x), maxf(r.size.y, c.custom_minimum_size.y))
	return r


func _pct(r: Rect2, v: Vector2) -> String:
	return "x %.0f–%.0f%% y %.0f–%.0f%%" % [r.position.x / v.x * 100.0, r.end.x / v.x * 100.0, r.position.y / v.y * 100.0, r.end.y / v.y * 100.0]


func _top_controls() -> Dictionary:
	var out := {}
	for pair in [["设置", "_btn_settings"], ["透视", "_btn_xray"], ["地图", "_btn_map"], ["载具", "_btn_vehicle"], ["摄像机", "_btn_camera"], ["互动", "_btn_interact"], ["提示", "_status"]]:
		var c := hud.get(pair[1]) as Control
		if c and c.is_visible_in_tree():
			out[pair[0]] = _r(c)
	var tc: Node = hud.get("_touch")
	if tc and tc.has_method("buttons") and bool(hud.get("touch_ui")):
		var b: Dictionary = tc.call("buttons")
		if b.has("mode"):
			out["切换·控制"] = b["mode"][0]
	return out


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	em = player.call("get_endoscope")
	ui = hud.get("endoscope_ui")
	for cfg in [[Vector2i(1024, 465), true], [Vector2i(2400, 1080), true], [Vector2i(1600, 720), true], [Vector2i(2340, 1080), true], [Vector2i(1280, 720), false]]:
		await _layout_case(cfg[0], cfg[1])
	await _drag_checks()
	await _safe_area_checks()
	_finish()


func _safe_area_checks() -> void:
	root.size = Vector2i(1024, 465)
	var safe := Vector4(90, 30, 70, 40)
	hud.call("debug_force_mobile", 1.0, safe)
	await _frames(6)
	ui.call("choose_site", "anus")
	await _frames(6)
	var v: Vector2 = root.get_visible_rect().size
	var area := Rect2(Vector2(safe.x, safe.y), Vector2(v.x - safe.x - safe.z, v.y - safe.y - safe.w))
	for pair in [["probe window", ui.get("view_frame")], ["前进", ui.get("btn_fwd")], ["后退", ui.get("btn_back")], ["取出内窥镜", ui.get("btn_extract")], ["退出内窥镜", ui.get("btn_enter")], ["探头视角", ui.get("btn_view_ctl")]]:
		var r := _r(pair[1] as Control)
		_ok(area.encloses(r), "[safe area L90 T30 R70 B40] %s inside safe area (%s)" % [pair[0], _pct(r, v)])
		print("v0476: info [safe] ", pair[0], " ", r, " probe ", _r(ui.get("view_frame")), " safe ", hud.get("_safe"))
		if pair[0] in ["取出内窥镜", "退出内窥镜", "探头视角"]:
			_ok(not r.intersects(_r(ui.get("view_frame"))), "[safe area] %s not overlapping the probe window" % pair[0])
	em.call("force_off")


func _send(ev: InputEvent) -> void:
	root.push_input(ev, true)
	await process_frame


func _drag_checks() -> void:
	root.size = Vector2i(1024, 465)
	hud.call("debug_force_mobile", 1.0)
	await _frames(6)
	ui.call("choose_site", "anus")
	await _frames(6)
	var vf: Control = ui.get("view_frame")
	var v: Vector2 = root.get_visible_rect().size
	var start := vf.position
	var c := vf.get_global_rect().get_center()
	var target := c + Vector2(300, -60)
	var t := InputEventScreenTouch.new()
	t.index = 0
	t.pressed = true
	t.position = c
	await _send(t)
	var d := InputEventScreenDrag.new()
	d.index = 0
	d.position = target
	d.relative = target - c
	await _send(d)
	var u := InputEventScreenTouch.new()
	u.index = 0
	u.pressed = false
	u.position = target
	await _send(u)
	await _frames(3)
	var moved := vf.position - start
	_ok(moved.distance_to(Vector2(300, -60)) < 3.0, "finger drag moves the probe window by the drag amount (%s)" % str(moved))
	var ratio: Vector2 = ui.get("view_ratio")
	_ok(ratio.x >= 0.0, "dragged position remembered (ratio %s)" % str(ratio))
	em.call("force_off")
	await _frames(3)
	ui.call("choose_site", "anus")
	await _frames(4)
	_ok(vf.position.distance_to(start + Vector2(300, -60)) < 3.0, "re-entering keeps the dragged position (%s vs %s)" % [str(vf.position), str(start + Vector2(300, -60))])
	# 横排工具在窗口上层。用窗内仍可拖动的左侧，等触摸防重入时间过去后换真鼠标。
	while Time.get_ticks_msec() - int(ui.get("_last_touch_ms")) < int(ui.get("EMU_IGNORE_MS")):
		await process_frame
	var current := vf.get_global_rect()
	c = Vector2(current.position.x + 24.0, current.get_center().y)
	var far := Vector2(3000, 3000)
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = c
	mb.global_position = c
	await _send(mb)
	var mm := InputEventMouseMotion.new()
	mm.position = far
	mm.global_position = far
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	await _send(mm)
	var mu := InputEventMouseButton.new()
	mu.button_index = MOUSE_BUTTON_LEFT
	mu.pressed = false
	mu.position = far
	mu.global_position = far
	await _send(mu)
	await _frames(3)
	var vr := _r(vf)
	_ok(Rect2(Vector2.ZERO, v).encloses(vr) and vr.end.x > v.x - 12.0 and vr.end.y > v.y - 12.0, "dragging past the edge keeps the window on screen (%s)" % _pct(vr, v))
	# 换分辨率：保持相对位置（右下角）
	root.size = Vector2i(2400, 1080)
	await _frames(6)
	vr = _r(vf)
	var v2: Vector2 = root.get_visible_rect().size
	_ok(Rect2(Vector2.ZERO, v2).encloses(vr) and vr.end.x > v2.x - 16.0 and vr.end.y > v2.y - 16.0, "after resize the remembered position stays at the bottom-right, on screen (%s)" % _pct(vr, v2))
	ui.set("view_ratio", Vector2(-1, -1))
	await _frames(3)
	vr = _r(vf)
	_ok(vr.position.x / v2.x < 0.06 and absf(vr.position.y / v2.y - 0.30) < 0.02, "reset → mobile default on the left (%s)" % _pct(vr, v2))
	em.call("force_off")


func _layout_case(wsz: Vector2i, mobile: bool) -> void:
	var tag := "%dx%d %s" % [wsz.x, wsz.y, "mobile" if mobile else "PC"]
	root.size = wsz
	if mobile and hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", 1.0)
	else:
		hud.call("set_touch_ui", false)
	await _frames(6)
	if not bool(em.call("is_active")):
		ui.call("choose_site", "anus")
	await _frames(6)
	var v: Vector2 = root.get_visible_rect().size
	print("v0476: info [%s] logical viewport %s touch_ui=%s" % [tag, str(v), str(hud.get("touch_ui"))])
	var vf: Control = ui.get("view_frame")
	var fwd: Control = ui.get("btn_fwd")
	var back: Control = ui.get("btn_back")
	var ex: Control = ui.get("btn_extract")   # t147u：左上这一行现在是「取出内窥镜 / 探头视角」，「退出内窥镜」常驻透视左边
	var vc: Control = ui.get("btn_view_ctl")
	var vr := _r(vf)
	var screen := Rect2(Vector2.ZERO, v)
	_ok(screen.encloses(vr), "[%s] probe window inside screen (%s)" % [tag, _pct(vr, v)])
	if mobile:
		_ok(vr.position.x / v.x < 0.12 and vr.end.x / v.x < 0.55 and vr.size.x / v.x > 0.3, "[%s] default probe window on the LEFT, ~42%% wide (%s)" % [tag, _pct(vr, v)])
		_ok(fwd.visible and back.visible, "[%s] forward / back visible" % tag)
		var fr := _r(fwd)
		var br := _r(back)
		var m := 4.0
		_ok(fr.position.x >= m and fr.end.x <= v.x - m and fr.position.y >= m and fr.end.y <= v.y - m, "[%s] 前进 fully on screen (%s)" % [tag, _pct(fr, v)])
		_ok(br.position.x >= m and br.end.x <= v.x - m and br.position.y >= m and br.end.y <= v.y - m, "[%s] 后退 fully on screen (%s)" % [tag, _pct(br, v)])
		_ok(fr.end.x / v.x > 0.95 and fr.position.x / v.x > 0.8 and br.position.x / v.x > 0.8, "[%s] buttons stacked on the right edge" % tag)
		_ok(fr.end.y <= br.position.y, "[%s] 前进 above 后退" % tag)
		_ok(not fr.intersects(vr) and not br.intersects(vr), "[%s] buttons not covered by probe window" % tag)
		_ok(fwd.text.contains("▲") and back.text.contains("▼"), "[%s] arrow glyphs (%s / %s)" % [tag, fwd.text.replace("\n", " "), back.text.replace("\n", " ")])
	var tops := _top_controls()
	for k in tops:
		print("v0476: info [%s] %s %s" % [tag, k, _pct(tops[k], v)])
	for nm in ["取出内窥镜", "探头视角", "退出内窥镜"]:
		var c: Control = ex if nm == "取出内窥镜" else (vc if nm == "探头视角" else ui.get("btn_enter"))
		var cr := _r(c)
		var hit := []
		for k in tops:
			if cr.intersects(tops[k]):
				hit.append(k)
		for other in ([vc] if nm == "取出内窥镜" else []):
			if cr.intersects(_r(other)):
				hit.append("探头视角")
		if cr.intersects(vr):
			hit.append("探头画面")
		for hb in [fwd, back]:
			if hb.visible and cr.intersects(_r(hb)):
				hit.append(hb.name)
		_ok(c.visible and screen.encloses(cr) and hit.is_empty(), "[%s] %s no overlap %s (%s)" % [tag, nm, str(hit), _pct(cr, v)])
	em.call("force_off")
	await _frames(4)


func _finish() -> void:
	print("v0476_endoscope_mobile_ui_check: fails=", fails)
	quit(1 if fails > 0 else 0)
