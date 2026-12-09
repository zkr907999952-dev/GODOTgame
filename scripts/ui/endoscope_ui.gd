extends Node
## t117u 内窥镜 HUD：「内窥镜」入口按钮（紧挨「阴道互动」右侧）、插入位置选择框、探头画面小窗（右上，叠加位置文字）、
## 手机端右侧「前进 / 后退」大按钮（按住连续）、「退出内窥镜」。控件都挂在 HUD 根节点下（UI 缩放 = Window.content_scale_factor
## 统一生效；hud.point_over_ui 能挡住触屏落到场景）。逻辑在 scripts/interact/endoscope_mode.gd。
const SitesScript := preload("res://scripts/interact/endoscope_sites.gd")
const EndoscopeModeScript := preload("res://scripts/interact/endoscope_mode.gd")

var hud: Node
var btn_enter: Button
var picker: PanelContainer
var site_buttons: Dictionary = {}
var view: TextureRect
var view_frame: PanelContainer
var location_label: Label
var info_label: Label
var btn_fwd: Button
var btn_back: Button
var btn_view_ctl: Button
## 测试 / 设置用：电脑上也显示前进 / 后退按钮（默认只在触屏 UI 显示）。
var force_hold_buttons := false
var _bound: Node = null
## t121u 关口：探头画面上的收紧圆环 + 「蓄力」条 + 关口名；突破时中间闪「突破 幽门」
var gate_overlay: Control
var flash_label: Label


class GateOverlay extends Control:
	var charge := 0.0
	var label := ""
	var _last := [-1.0, ""]

	func set_state(c: float, l: String) -> void:
		c = snappedf(c, 0.01)
		if _last[0] == c and _last[1] == l:
			return
		_last = [c, l]
		charge = c
		label = l
		queue_redraw()

	func _draw() -> void:
		if label == "":
			return
		var sz := size
		var c := sz * 0.5
		var r0 := minf(sz.x, sz.y) * 0.46
		var r := lerpf(r0, r0 * 0.28, charge)
		var col := Color(1.0, lerpf(0.85, 0.25, charge), lerpf(0.4, 0.15, charge), 0.35 + 0.45 * charge)
		draw_arc(c, r, 0.0, TAU, 48, col, 3.0 + 5.0 * charge, true)
		# 蓄力条（底部居中）
		var bw := sz.x * 0.5
		var bh := 8.0
		var bp := Vector2((sz.x - bw) * 0.5, sz.y - 46.0)
		draw_rect(Rect2(bp, Vector2(bw, bh)), Color(0, 0, 0, 0.55))
		draw_rect(Rect2(bp, Vector2(bw * clampf(charge, 0.0, 1.0), bh)), Color(1.0, 0.45, 0.15, 0.95))
		draw_rect(Rect2(bp, Vector2(bw, bh)), Color(1, 1, 1, 0.6), false, 1.0)
		var f := ThemeDB.fallback_font
		draw_string_outline(f, bp + Vector2(0, -5), "蓄力 · " + label, HORIZONTAL_ALIGNMENT_LEFT, bw, 13, 4, Color(0, 0, 0))
		draw_string(f, bp + Vector2(0, -5), "蓄力 · " + label, HORIZONTAL_ALIGNMENT_LEFT, bw, 13, Color(1, 0.9, 0.75))


func setup(p_hud: Node, root: Control) -> void:
	hud = p_hud
	btn_enter = hud.call("_make_chrome_button", "内窥镜")
	btn_enter.name = "EndoscopeEnterButton"
	btn_enter.visible = false
	btn_enter.pressed.connect(_on_enter_pressed)
	root.add_child(btn_enter)
	# 插入位置选择
	picker = PanelContainer.new()
	picker.name = "EndoscopeSitePicker"
	picker.visible = false
	picker.mouse_filter = Control.MOUSE_FILTER_STOP
	hud.call("_style_panel", picker)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	picker.add_child(vb)
	var title := Label.new()
	title.text = "选择插入位置"
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	title.add_theme_font_size_override("font_size", 17)
	vb.add_child(title)
	for s in SitesScript.SITES:
		var id := str(s["id"])
		var en := bool(s["enabled"])
		var b: Button = hud.call("_make_chrome_button", str(s["label"]) if en else "%s（待开发）" % str(s["label"]))
		b.name = "EndoscopeSite_" + id
		b.custom_minimum_size = Vector2(200, 44)
		b.disabled = not en
		if not en:
			b.modulate = Color(1, 1, 1, 0.45)
		b.pressed.connect(func(): choose_site(id))
		vb.add_child(b)
		site_buttons[id] = b
	var cancel: Button = hud.call("_make_chrome_button", "取消")
	cancel.name = "EndoscopeSiteCancel"
	cancel.custom_minimum_size = Vector2(200, 40)
	cancel.pressed.connect(func(): picker.visible = false)
	vb.add_child(cancel)
	root.add_child(picker)
	# 探头画面
	view_frame = PanelContainer.new()
	view_frame.name = "EndoscopeViewFrame"
	view_frame.visible = false
	view_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.92)
	sb.border_color = Color(0.55, 0.6, 0.68, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(3)
	view_frame.add_theme_stylebox_override("panel", sb)
	view = TextureRect.new()
	view.name = "EndoscopeView"
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_SCALE
	view_frame.add_child(view)
	location_label = Label.new()
	location_label.name = "EndoscopeLocation"
	location_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	location_label.add_theme_font_size_override("font_size", 18)
	location_label.add_theme_color_override("font_color", Color(1, 1, 1))
	location_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	location_label.add_theme_constant_override("outline_size", 5)
	location_label.position = Vector2(8, 6)
	view.add_child(location_label)
	info_label = Label.new()
	info_label.name = "EndoscopeInfo"
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_label.add_theme_font_size_override("font_size", 13)
	info_label.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95))
	info_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	info_label.add_theme_constant_override("outline_size", 4)
	view.add_child(info_label)
	gate_overlay = GateOverlay.new()
	gate_overlay.name = "EndoscopeGateOverlay"
	gate_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gate_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.add_child(gate_overlay)
	flash_label = Label.new()
	flash_label.name = "EndoscopeFlash"
	flash_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	flash_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	flash_label.add_theme_font_size_override("font_size", 30)
	flash_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	flash_label.add_theme_color_override("font_outline_color", Color(0.25, 0.05, 0.0))
	flash_label.add_theme_constant_override("outline_size", 8)
	flash_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_label.visible = false
	view.add_child(flash_label)
	root.add_child(view_frame)
	# 前进 / 后退（按住）
	btn_fwd = hud.call("_make_chrome_button", "前进")
	btn_fwd.name = "EndoscopeForward"
	btn_back = hud.call("_make_chrome_button", "后退")
	btn_back.name = "EndoscopeBackward"
	for pair in [[btn_fwd, 1], [btn_back, -1]]:
		var b: Button = pair[0]
		var d: int = pair[1]
		b.visible = false
		b.add_theme_font_size_override("font_size", 22)
		b.button_down.connect(func(): _hold(d))
		b.button_up.connect(func(): _hold(0))
		root.add_child(b)
	btn_view_ctl = hud.call("_make_chrome_button", "探头视角")
	btn_view_ctl.name = "EndoscopeViewControl"
	btn_view_ctl.toggle_mode = true
	btn_view_ctl.visible = false
	btn_view_ctl.pressed.connect(func():
		var em := endoscope()
		if em:
			em.call("toggle_view_control"))
	root.add_child(btn_view_ctl)
	set_process(true)


func endoscope() -> Node:
	var p: Node = hud.get("_player") if hud else null
	if p and p.has_method("get_endoscope"):
		return p.call("get_endoscope")
	return null


func is_active() -> bool:
	var em := endoscope()
	return em != null and bool(em.call("is_active"))


func _bind() -> void:
	var em := endoscope()
	if em == null or em == _bound:
		return
	_bound = em
	em.connect("mode_changed", func(_a): _on_mode_changed())


func _on_mode_changed() -> void:
	if hud and hud.has_method("_refresh_surgery_ui"):
		hud.call("_refresh_surgery_ui")


func _on_enter_pressed() -> void:
	var em := endoscope()
	if em == null:
		return
	if bool(em.call("is_active")):
		em.call("exit")
		picker.visible = false
		return
	picker.visible = not picker.visible
	if picker.visible:
		refresh_site_buttons()


## t124u：每次打开选择框按当前状态刷新（阴道：子宫脱垂 / 摘除时禁用并显示原因）。
func refresh_site_buttons() -> void:
	var em := endoscope()
	var o: Node = em.call("organs") if em else null
	for s in SitesScript.SITES:
		var id := str(s["id"])
		var b: Button = site_buttons.get(id)
		if b == null:
			continue
		var why := SitesScript.block_reason(id, o)
		b.text = str(s["label"]) if why == "" else "%s（%s）" % [str(s["label"]), why]
		b.disabled = why != ""
		b.modulate = Color(1, 1, 1, 1) if why == "" else Color(1, 1, 1, 0.45)


func choose_site(id: String) -> bool:
	picker.visible = false
	var em := endoscope()
	if em == null or not SitesScript.is_enabled(id):
		return false
	if SitesScript.block_reason(id, em.call("organs")) != "":
		return false
	if hud and hud.has_method("close_panels"):
		hud.call("close_panels")
	return bool(em.call("enter", id))


func _hold(d: int) -> void:
	var em := endoscope()
	if em:
		em.call("hold", d)


func _entry_visible() -> bool:
	if is_active():
		return true
	var p: Node = hud.get("_player")
	if p == null:
		return false
	var g: Node = hud.call("_game") if hud.has_method("_game") else null
	var on_bed := str(p.get("occupancy")) == "exam_bed"
	var obs := g != null and g.has_method("can_enter_body_mode_from_observe") and bool(g.call("can_enter_body_mode_from_observe"))
	if not (on_bed or obs):
		return false
	if bool(hud.call("is_vagina_active")) or bool(hud.call("is_surgery_active")) or bool(hud.call("is_map_open")):
		return false
	if p.has_method("is_dead") and bool(p.call("is_dead")):
		return false
	return true


func _process(_dt: float) -> void:
	if hud == null:
		return
	_bind()
	var touch := bool(hud.get("touch_ui"))
	var safe: Vector4 = hud.get("_safe")
	var v: Vector2 = hud.get_viewport().get_visible_rect().size
	var sl := safe.x + 16.0
	var st := safe.y + 16.0
	var active := is_active()
	# 入口按钮：紧挨「阴道互动」右侧；内窥镜进行中变成「退出内窥镜」（左上，原退出按钮位置）
	var show_enter := _entry_visible()
	btn_enter.visible = show_enter
	if show_enter:
		btn_enter.text = "退出内窥镜" if active else "内窥镜"
		btn_enter.custom_minimum_size = (Vector2(150, 40) if touch else Vector2(120, 32)) if active else (Vector2(110, 40) if touch else Vector2(90, 32))
		var vb: Button = hud.get("_btn_vagina_enter")
		if active:
			btn_enter.position = Vector2(sl, st)
		elif vb and vb.visible:
			btn_enter.position = Vector2(vb.position.x + maxf(vb.size.x, vb.custom_minimum_size.x) + 8.0, vb.position.y)
		else:
			var sb: Button = hud.get("_btn_surgery_enter")
			var x := sl + (128.0 if touch else 112.0)
			if sb and sb.visible:
				x = sb.position.x + maxf(sb.size.x, sb.custom_minimum_size.x) + 8.0
			btn_enter.position = Vector2(x + (128.0 if touch else 108.0), st + 56.0)
	if not show_enter or active:
		picker.visible = picker.visible and show_enter and not active
	if picker.visible:
		var ps := picker.get_combined_minimum_size()
		picker.position = Vector2((v.x - ps.x) * 0.5, maxf(st + 100.0, (v.y - ps.y) * 0.42))
	view_frame.visible = active
	btn_view_ctl.visible = active
	var show_hold := active and (touch or force_hold_buttons)
	btn_fwd.visible = show_hold
	btn_back.visible = show_hold
	if not active:
		return
	var em := endoscope()
	# 探头画面：右上，顶栏按钮下面
	var vs := Vector2(288, 216) if touch else Vector2(320, 240)
	var right := v.x - safe.z - 16.0
	var top := st + (64.0 if touch else 52.0)
	view_frame.position = Vector2(right - vs.x - 6.0, top)
	view_frame.size = vs + Vector2(6, 6)
	view.custom_minimum_size = vs
	if view.texture == null:
		view.texture = em.call("probe_texture")
	location_label.text = str(em.call("location_text"))
	var din := float(em.call("depth_in_body"))
	info_label.text = "%s%.1f cm%s" % ["插入 " if din >= 0.0 else "体外 ", absf(din) * 100.0, "  · 视角控制" if bool(em.get("view_control")) else ""]
	info_label.position = Vector2(8, vs.y - 24.0)
	gate_overlay.size = vs
	gate_overlay.set_state(float(em.get("gate_charge")), str(em.call("gate_label")) if float(em.get("gate_charge")) > 0.005 else "")
	var fa := float(em.call("flash_alpha"))
	flash_label.visible = fa > 0.0
	if fa > 0.0:
		flash_label.text = str(em.get("flash_text"))
		flash_label.size = vs
		flash_label.modulate = Color(1, 1, 1, fa)
		var pk := clampf((float(em.get("flash_t")) - (EndoscopeModeScript.FLASH_TIME - 0.25)) / 0.25, 0.0, 1.0)
		flash_label.scale = Vector2.ONE * (1.0 + 0.35 * pk)
		flash_label.pivot_offset = vs * 0.5
	btn_view_ctl.set_pressed_no_signal(bool(em.get("view_control")))
	hud.call("_style_button", btn_view_ctl, bool(em.get("view_control")))
	btn_view_ctl.custom_minimum_size = Vector2(110, 40) if touch else Vector2(96, 32)
	btn_view_ctl.position = Vector2(sl + (166.0 if touch else 132.0), st)
	if show_hold:
		var bs := Vector2(120, 84)
		var y0 := top + vs.y + 20.0
		btn_fwd.custom_minimum_size = bs
		btn_back.custom_minimum_size = bs
		btn_fwd.position = Vector2(right - bs.x, y0)
		btn_back.position = Vector2(right - bs.x, y0 + bs.y + 12.0)
