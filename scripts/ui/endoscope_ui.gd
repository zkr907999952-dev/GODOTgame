extends Node
## t117u 内窥镜 HUD：「内窥镜」入口按钮（紧挨「阴道互动」右侧）、插入位置选择框、探头画面小窗（右上，叠加位置文字）、
## 手机端右侧「前进 / 后退」大按钮（按住连续）、「退出内窥镜」。控件都挂在 HUD 根节点下（UI 缩放 = Window.content_scale_factor
## 统一生效；hud.point_over_ui 能挡住触屏落到场景）。逻辑在 scripts/interact/endoscope_mode.gd。
const ProbeFisheye := preload("res://scripts/fx/probe_fisheye.gd")   # t146u 鱼眼
const SitesScript := preload("res://scripts/interact/endoscope_sites.gd")
const EndoscopeModeScript := preload("res://scripts/interact/endoscope_mode.gd")

var hud: Node
var btn_enter: Button
var picker: PanelContainer
## t170u：使用对象（第一人称近距离对准分身时，先选「对自己使用 / 对她使用」再选插入位置）
var target_box: VBoxContainer
var btn_self: Button
var btn_other: Button
var picker_title: Label
var picker_stage := "site"
var _aim_clone: Node = null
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
## t132u：探头画面 = 可拖拽悬浮窗。拖动后记住位置（按可用区域的比例，换分辨率 / 旋转屏幕也保持相对位置），本次运行内一直保留；
## 默认放左侧，给右侧工具和动作留出空间。
var view_grip: Label
var view_ratio := Vector2(-1, -1)
var _view_drag := false
var _view_drag_off := Vector2.ZERO
const VIEW_MOBILE_RECT := Rect2(0.04, 0.30, 0.42, 0.55)
## t132u：右侧 ▲前进 / ▼后退（用户图示：前进 y 50–65%、后退 y 70–88%，x 86–98%）
const HOLD_X := Vector2(0.86, 0.98)
const HOLD_FWD_Y := Vector2(0.50, 0.65)
const HOLD_BACK_Y := Vector2(0.70, 0.88)
## t147u：「取出内窥镜」（模式里，和「探头视角」同一行）；入口按钮常驻在「透视」左边（任何状态都在）。
var btn_extract: Button
## 0.4.80 右侧功能切换（充气/灌肠/电击/钻孔）+ 右下角触发
var tool_box: HBoxContainer
var tool_buttons: Dictionary = {}
var btn_tool_trigger: Button
var btn_balloon_plus: Button
var btn_balloon_minus: Button
## t183u：充气 / 灌肠模式的「抽出」（按住，触发键上方）+ 体内总灌入量（气 / 液 / 合计 / 5000 ml）
var btn_suction: Button
var volume_label: Label
## t206u：电击模式的电压拉条（触发键上方）+ 数值标签
var voltage_box: PanelContainer
var voltage_slider: HSlider
var voltage_label: Label
var flow_box: PanelContainer
var flow_slider: HSlider
var flow_label: Label
var flow_pressure_label: Label
var flow_presets: Array[Button] = []
const FLOW_WARNING_TEXT := ["正常", "紧张", "危险 · 半速", "临界 · 停注"]
const FLOW_WARNING_COLORS := [Color(0.7, 0.88, 1.0), Color(0.93, 0.88, 0.65),
	Color(1.0, 0.73, 0.36), Color(1.0, 0.49, 0.46)]
var tool_hint: Label
## t150u：双击 / 双触探头画面 = 全屏观察；全屏里拖动 = 转探头（不用开「探头视角」），右上「退出全屏」。
var fullscreen := false
var btn_exit_full: Button
const DOUBLE_TAP_MS := 350
const DOUBLE_TAP_DIST := 40.0
const DRAG_START_PX := 8.0       # 单指拖窗：移动超过这个距离才开始挪窗口（双击时手指轻微抖动不挪窗）
var _tap_last_ms := -100000
var _tap_last_pos := Vector2(-1e6, -1e6)
var _press_pos := Vector2.ZERO
var _moved := false
var _full_rot := false
## t152u：真机一次手指点按会派发两次 GUI 事件——触摸模拟出来的鼠标（device = DEVICE_ID_EMULATION，**先到**）+ ScreenTouch。
## 0.4.72 两次都算「按下」→ 单击就被当成双击进全屏，而且第二次「按下」把 _view_drag 重置、模拟鼠标的抬起又结束拖动 → 拖不动。
## 修法：按「指针」记账——同一指针的重复按下 / 抬起 / 拖动只算一次；触摸按下后短时间内的模拟鼠标事件一律忽略。
const EMU_IGNORE_MS := 250
var _ptr := -1                   # -1 没有 / 0 鼠标 / 1 触摸
var _last_touch_ms := -100000
var _last_src := ""


class GateOverlay extends Control:
	var charge := 0.0
	var footer_height := 0.0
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
		var bp := Vector2((sz.x - bw) * 0.5, sz.y - footer_height - 20.0)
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
	target_box = VBoxContainer.new()
	target_box.name = "EndoscopeTargetBox"
	target_box.add_theme_constant_override("separation", 8)
	target_box.visible = false
	vb.add_child(target_box)
	var tt := Label.new()
	tt.text = "内窥镜给谁用"
	tt.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	tt.add_theme_font_size_override("font_size", 17)
	target_box.add_child(tt)
	btn_self = hud.call("_make_chrome_button", "对自己使用（默认）")
	btn_self.name = "EndoscopeTargetSelf"
	btn_self.custom_minimum_size = Vector2(200, 44)
	btn_self.pressed.connect(func(): choose_target(false))
	target_box.add_child(btn_self)
	btn_other = hud.call("_make_chrome_button", "对她使用")
	btn_other.name = "EndoscopeTargetOther"
	btn_other.custom_minimum_size = Vector2(200, 44)
	btn_other.pressed.connect(func(): choose_target(true))
	target_box.add_child(btn_other)
	var title := Label.new()
	title.text = "选择插入位置"
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	title.add_theme_font_size_override("font_size", 17)
	vb.add_child(title)
	picker_title = title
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
	view_frame.mouse_filter = Control.MOUSE_FILTER_STOP   # t132u：可拖拽
	view_frame.gui_input.connect(_on_view_gui_input)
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
	view.material = ProbeFisheye.canvas_material()   # t146u：轻微鱼眼（小窗 / 全屏同一个 TextureRect）
	view_frame.add_child(view)
	location_label = Label.new()
	location_label.name = "EndoscopeLocation"
	location_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	location_label.add_theme_font_size_override("font_size", 18)
	location_label.add_theme_color_override("font_color", Color(1, 1, 1))
	location_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	location_label.add_theme_constant_override("outline_size", 5)
	location_label.position = Vector2(8, 6)
	location_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	view.add_child(location_label)
	view_grip = Label.new()
	view_grip.name = "EndoscopeViewGrip"
	view_grip.text = "⠿ 拖动"
	view_grip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view_grip.add_theme_font_size_override("font_size", 13)
	view_grip.add_theme_color_override("font_color", Color(0.8, 0.85, 0.92, 0.85))
	view_grip.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	view_grip.add_theme_constant_override("outline_size", 4)
	view.add_child(view_grip)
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
	root.move_child(view_frame, 0)   # t132u：悬浮窗在其它 HUD 按钮下面，拖到按钮上也不会挡住按钮
	# 前进 / 后退（按住）
	btn_fwd = hud.call("_make_chrome_button", "▲\n前进")
	btn_fwd.name = "EndoscopeForward"
	btn_back = hud.call("_make_chrome_button", "▼\n后退")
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
	btn_extract = hud.call("_make_chrome_button", "取出内窥镜")
	btn_extract.name = "EndoscopeExtract"
	btn_extract.visible = false
	btn_extract.pressed.connect(func():
		var em := endoscope()
		if em and em.has_method("extract"):
			em.call("extract"))
	root.add_child(btn_extract)
	# 0.4.80 功能切换（右侧横排，前进按钮上方）+ 触发（右下）
	tool_box = HBoxContainer.new()
	tool_box.name = "EndoscopeToolBox"
	tool_box.add_theme_constant_override("separation", 6)
	tool_box.visible = false
	root.add_child(tool_box)
	for tid in EndoscopeModeScript.TOOLS:
		var tb: Button = hud.call("_make_chrome_button", str(EndoscopeModeScript.TOOL_LABEL.get(tid, tid)))
		tb.name = "EndoscopeTool_%s" % tid
		tb.toggle_mode = true
		tb.custom_minimum_size = Vector2(72, 44)
		tb.add_theme_font_size_override("font_size", 16)
		if not bool(EndoscopeModeScript.TOOL_READY.get(tid, false)):
			tb.text = "%s·预留" % str(EndoscopeModeScript.TOOL_LABEL.get(tid, tid))
		var id_captured := str(tid)
		tb.pressed.connect(func(): _select_tool(id_captured))
		tool_box.add_child(tb)
		tool_buttons[tid] = tb
	btn_tool_trigger = hud.call("_make_chrome_button", "触发")
	btn_tool_trigger.name = "EndoscopeToolTrigger"
	btn_tool_trigger.visible = false
	btn_tool_trigger.custom_minimum_size = Vector2(120, 64)
	btn_tool_trigger.add_theme_font_size_override("font_size", 22)
	btn_tool_trigger.button_down.connect(func(): _trigger(true))
	btn_tool_trigger.button_up.connect(func(): _trigger(false))
	root.add_child(btn_tool_trigger)
	for pm in [["EndoscopeBalloonPlus", "放大 +", 1], ["EndoscopeBalloonMinus", "缩小 -", -1]]:
		var bb: Button = hud.call("_make_chrome_button", str(pm[1]))
		bb.name = str(pm[0])
		bb.visible = false
		bb.add_theme_font_size_override("font_size", 20)
		var dd: int = int(pm[2])
		bb.button_down.connect(func(): _balloon_hold(dd))
		bb.button_up.connect(func(): _balloon_hold(0))
		root.add_child(bb)
		if dd > 0:
			btn_balloon_plus = bb
		else:
			btn_balloon_minus = bb
	btn_suction = hud.call("_make_chrome_button", "抽出")
	btn_suction.name = "EndoscopeSuction"
	btn_suction.visible = false
	btn_suction.add_theme_font_size_override("font_size", 20)
	btn_suction.button_down.connect(func(): _suction(true))
	btn_suction.button_up.connect(func(): _suction(false))
	root.add_child(btn_suction)
	volume_label = Label.new()
	volume_label.name = "EndoscopeVolumeLabel"
	volume_label.visible = false
	volume_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	volume_label.add_theme_font_size_override("font_size", 13)
	volume_label.add_theme_color_override("font_color", Color(0.8, 0.95, 1.0))
	volume_label.add_theme_color_override("font_outline_color", Color(0.0, 0.05, 0.1))
	volume_label.add_theme_constant_override("outline_size", 4)
	volume_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	volume_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	view.add_child(volume_label)
	tool_hint = Label.new()
	tool_hint.name = "EndoscopeToolHint"
	tool_hint.visible = false
	tool_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tool_hint.add_theme_font_size_override("font_size", 18)
	tool_hint.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	tool_hint.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.0))
	tool_hint.add_theme_constant_override("outline_size", 4)
	root.add_child(tool_hint)
	voltage_box = PanelContainer.new()
	voltage_box.name = "EndoscopeVoltageBox"
	voltage_box.visible = false
	var vsb := StyleBoxFlat.new()
	vsb.bg_color = Color(0.03, 0.06, 0.12, 0.72)
	vsb.set_corner_radius_all(8)
	vsb.content_margin_left = 10
	vsb.content_margin_right = 10
	vsb.content_margin_top = 4
	vsb.content_margin_bottom = 4
	voltage_box.add_theme_stylebox_override("panel", vsb)
	var vcol := VBoxContainer.new()
	vcol.add_theme_constant_override("separation", 2)
	voltage_box.add_child(vcol)
	voltage_label = Label.new()
	voltage_label.name = "EndoscopeVoltageLabel"
	voltage_label.add_theme_font_size_override("font_size", 13)
	voltage_label.add_theme_color_override("font_color", Color(0.7, 0.88, 1.0))
	voltage_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vcol.add_child(voltage_label)
	voltage_slider = HSlider.new()
	voltage_slider.name = "EndoscopeVoltageSlider"
	voltage_slider.min_value = GutPhysics.SHOCK_V_MIN
	voltage_slider.max_value = GutPhysics.SHOCK_V_MAX
	voltage_slider.step = 5.0
	voltage_slider.value = GutPhysics.SHOCK_V_DEFAULT
	voltage_slider.custom_minimum_size = Vector2(160, 36)
	voltage_slider.focus_mode = Control.FOCUS_NONE
	voltage_slider.value_changed.connect(func(x: float): set_voltage(x))
	hud.numeric_input.register_range(voltage_slider, "电压（V）", "endoscope_voltage", voltage_label)
	vcol.add_child(voltage_slider)
	root.add_child(voltage_box)
	_build_flow_panel(root, vsb)
	btn_exit_full = hud.call("_make_chrome_button", "退出全屏")
	btn_exit_full.name = "EndoscopeExitFullscreen"
	btn_exit_full.visible = false
	btn_exit_full.pressed.connect(func(): set_fullscreen(false))
	root.add_child(btn_exit_full)
	add_to_group("endoscope_ui")
	set_process(true)


func _build_flow_panel(root: Control, panel_style: StyleBoxFlat) -> void:
	flow_box = PanelContainer.new()
	flow_box.name = "EndoscopeFlowBox"
	flow_box.hide()
	flow_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow_box.add_theme_stylebox_override("panel", panel_style)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	flow_box.add_child(column)
	flow_label = Label.new()
	flow_pressure_label = Label.new()
	for label in [flow_label, flow_pressure_label]:
		label.add_theme_font_size_override("font_size", 14)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(label)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow_slider = HSlider.new()
	flow_slider.name = "EndoscopeFlowSlider"
	flow_slider.max_value = 1.0
	flow_slider.step = 0.0
	flow_slider.custom_minimum_size = Vector2(156, 48)
	flow_slider.focus_mode = Control.FOCUS_NONE
	flow_slider.value_changed.connect(_set_flow_from_slider)
	hud.numeric_input.register_control(flow_slider, "流量（ml/s）", _flow_input_value,
		_apply_flow_input, func(): return flow_slider.editable and endoscope() != null, flow_label)
	column.add_child(flow_slider)
	column.add_child(row)
	for i in 3:
		var btn: Button = hud.call("_make_chrome_button", ["慢", "中", "快"][i])
		btn.custom_minimum_size = Vector2(48, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_set_flow_preset.bind(i))
		row.add_child(btn)
		flow_presets.append(btn)
	root.add_child(flow_box)


func _flow_input_value() -> float:
	var em := endoscope() as EndoscopeMode
	return em.get_fluid_flow_rate() if em.tool_id == "enema" else em.get_gas_flow_rate()


func _apply_flow_input(value: float) -> void:
	var em := endoscope() as EndoscopeMode
	var maximum := _flow_max(em.tool_id)
	var rate := clampf(value, EndoscopeModeScript.FLOW_MIN, maximum)
	_set_flow_rate(em, rate, rate == maximum)


func _flow_max(tool: String) -> float:
	return EndoscopeModeScript.FLUID_FLOW_MAX if tool == "enema" else EndoscopeModeScript.GAS_FLOW_MAX


static func flow_from_slider(u: float, maximum: float) -> float:
	var minimum := EndoscopeModeScript.FLOW_MIN
	return minimum * pow(maximum / minimum, clampf(u, 0.0, 1.0))


static func slider_from_flow(rate: float, maximum: float) -> float:
	var minimum := EndoscopeModeScript.FLOW_MIN
	return log(clampf(rate, minimum, maximum) / minimum) / log(maximum / minimum)


func _set_flow_from_slider(u: float) -> void:
	var em := endoscope() as EndoscopeMode
	if em:
		var top := u >= flow_slider.max_value - 0.001
		var maximum := _flow_max(em.tool_id)
		_set_flow_rate(em, maximum if top else flow_from_slider(u, maximum), top)


func _set_flow_preset(index: int) -> void:
	var em := endoscope() as EndoscopeMode
	if em:
		var presets := [2.0, 6.0, 20.0] if em.tool_id == "enema" else [2.0, 8.0, 24.0]
		_set_flow_rate(em, presets[index])


func _set_flow_rate(em: EndoscopeMode, rate: float, force_max := false) -> void:
	if not flow_box.visible or not em.active or em.extracting or not em.flow_tool_selected():
		return
	em.set_flow_preference(rate, force_max)
	_refresh_flow_panel(em)


func _refresh_flow_panel(em: EndoscopeMode) -> void:
	flow_box.visible = em != null and em.active and em.flow_tool_selected()
	if not flow_box.visible:
		return
	var rate := em.get_fluid_flow_rate() if em.tool_id == "enema" else em.get_gas_flow_rate()
	flow_slider.set_value_no_signal(slider_from_flow(rate, _flow_max(em.tool_id)))
	flow_slider.editable = not em.extracting
	for btn in flow_presets:
		btn.disabled = em.extracting
	var feedback := em.flow_feedback()
	var level := int(feedback.y)
	flow_label.text = "%.1f ml/s" % rate
	if feedback.x >= 0.0 and not is_equal_approx(feedback.z, rate):
		flow_label.text = "%.1f → %.1f ml/s" % [rate, feedback.z]
	var status: String = FLOW_WARNING_TEXT[level]
	if (em.force_max_flow or not em.flow_protection_enabled) and level >= 2:
		status = "临界" if level == 3 else "危险"
	flow_pressure_label.text = "段压力 %.0f · %s" % [feedback.x, status] if feedback.x >= 0.0 else "段压力 —"
	if em.force_max_flow:
		flow_label.text = "强制最大灌注 · %.0f ml/s" % rate
	var color: Color = FLOW_WARNING_COLORS[level]
	if flow_pressure_label.get_theme_color("font_color") != color:
		flow_pressure_label.add_theme_color_override("font_color", color)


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
	if not is_active():
		_hide_tool_extras()
	if hud and hud.has_method("_refresh_surgery_ui"):
		hud.call("_refresh_surgery_ui")


## t147u：模式里 = 退出模式（镜子在体内就保持）；保持中 = 直接续上；没插 = 开 / 关插入位置选择。
func _on_enter_pressed() -> void:
	var em := endoscope()
	if em == null:
		return
	if bool(em.call("is_active")):
		em.call("exit")
		picker.visible = false
		return
	if em.has_method("is_inserted") and bool(em.call("is_inserted")):
		picker.visible = false
		em.call("resume")
		return
	if picker.visible:
		picker.visible = false
	else:
		show_picker()


## t170u：打开选择框。第一人称近距离对准分身（且镜子没插着）→ 先选使用对象；否则直接选插入位置（对自己）。
func show_picker() -> void:
	var em := endoscope()
	_aim_clone = em.call("aimed_clone") if em and em.has_method("aimed_clone") else null
	picker.visible = true
	if _aim_clone != null:
		_set_stage("target")
	else:
		if em and em.has_method("set_target"):
			em.call("set_target", null)
		_set_stage("site")
	refresh_site_buttons()


func _set_stage(stage: String) -> void:
	picker_stage = stage
	target_box.visible = stage == "target"
	picker_title.visible = stage == "site"
	for id in site_buttons:
		(site_buttons[id] as Button).visible = stage == "site"
	if stage == "target" and btn_self.is_inside_tree():
		btn_self.grab_focus()   # 默认「对自己使用」
	var em := endoscope()
	var other: bool = em != null and em.has_method("using_on_other") and bool(em.call("using_on_other"))
	picker_title.text = "选择插入位置（她）" if other else "选择插入位置"


## t170u：选使用对象（other = 对她使用），然后进入插入位置选择。
func choose_target(other: bool) -> bool:
	var em := endoscope()
	if em == null:
		return false
	var ok := bool(em.call("set_target", _aim_clone if (other and _aim_clone != null and is_instance_valid(_aim_clone)) else null))
	_set_stage("site")
	refresh_site_buttons()
	return ok


## t149u：显示器交互 / 其它入口用：保持中 → 续上；否则打开插入位置选择。返回是否做了事。
func open_picker() -> bool:
	var em := endoscope()
	if em == null or not _entry_visible():
		return false
	if bool(em.call("is_active")):
		return true
	if em.has_method("is_inserted") and bool(em.call("is_inserted")):
		return bool(em.call("resume"))
	show_picker()
	return true


func set_fullscreen(on: bool) -> void:
	on = on and is_active()
	if on == fullscreen:
		return
	fullscreen = on
	_full_rot = false
	var em := endoscope()
	if em:
		em.set("fullscreen", on)
		if not on and em.has_method("end_rotate"):
			em.call("end_rotate")
			if not bool(em.get("view_control")):
				em.set("recentering", true)


func toggle_fullscreen() -> void:
	set_fullscreen(not fullscreen)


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


func _select_tool(id: String) -> void:
	var em := endoscope()
	if em and em.has_method("set_tool"):
		em.call("set_tool", id)
	_refresh_tool_buttons()


func _balloon_hold(d: int) -> void:
	var em := endoscope()
	if em and em.has_method("set_balloon_hold"):
		em.call("set_balloon_hold", d)


func _suction(on: bool) -> void:
	var em := endoscope()
	if em and em.has_method("set_suction"):
		em.call("set_suction", on)


## t206u：电压拉条 → EndoscopeMode.set_shock_voltage。
func set_voltage(x: float) -> void:
	var em := endoscope()
	if em:
		em.call("set_voltage_preference", x)
		x = float(em.get("shock_voltage"))
	if voltage_slider and absf(voltage_slider.value - x) > 0.01:
		voltage_slider.set_value_no_signal(x)
	_refresh_voltage_label()


func _refresh_voltage_label() -> void:
	var em := endoscope()
	if voltage_label == null:
		return
	var v := float(em.get("shock_voltage")) if em else voltage_slider.value
	voltage_label.text = "电压 %d V · 伤害 %.0f · 范围 ±%.0f cm（干）" % [int(round(v)), GutPhysics.shock_damage(v), GutPhysics.shock_range_m(v, 0.0) * 100.0]


func _trigger(on: bool) -> void:
	var em := endoscope()
	if em and em.has_method("set_tool_trigger"):
		em.call("set_tool_trigger", on)


func _refresh_tool_buttons() -> void:
	var em := endoscope()
	_refresh_flow_panel(em as EndoscopeMode)
	var cur := str(em.get("tool_id")) if em else "inflate"
	for tid in tool_buttons.keys():
		var b: Button = tool_buttons[tid]
		b.disabled = em != null and not bool(em.call("tool_enabled", str(tid)))
		var on := str(tid) == cur
		b.set_pressed_no_signal(on)
		hud.call("_style_button", b, on)
	if btn_tool_trigger:
		var ready := em != null and em.has_method("tool_ready") and bool(em.call("tool_ready"))
		var lab := str(EndoscopeModeScript.TOOL_LABEL.get(cur, cur))
		btn_tool_trigger.text = lab if ready else ("无可用工具" if cur.is_empty() else "%s（开发中）" % lab)
		if cur == "drill" and em != null and bool(em.get("tool_trigger")):
			btn_tool_trigger.text = "钻孔 %d%%" % int(round(float(em.call("drill_progress")) * 100.0))
		if voltage_box:
			var show_v := is_active() and cur == "shock" and em != null
			voltage_box.visible = show_v
			if show_v:
				var vv := float(em.get("shock_voltage"))
				if absf(voltage_slider.value - vv) > 0.01:
					voltage_slider.set_value_no_signal(vv)
				_refresh_voltage_label()
		var is_b := cur == "balloon" and em != null
		if is_b:
			var gp = em.call("_gp")
			var sid: int = int(em.call("tip_segment_id"))
			btn_tool_trigger.text = "取出气球" if (gp != null and sid >= 0 and gp.has_balloon(sid)) else "放置气球"
		if btn_suction:
			var show_s := is_active() and em != null and bool(em.call("suction_available"))
			btn_suction.visible = show_s
			btn_suction.text = "抽气" if cur == "inflate" else "抽液"
			if not show_s and em != null and bool(em.get("suction")):
				em.call("set_suction", false)
			hud.call("_style_button", btn_suction, em != null and bool(em.get("suction")))
		if btn_balloon_plus:
			var show_b := is_b and is_active()
			btn_balloon_plus.visible = show_b
			btn_balloon_minus.visible = show_b
		hud.call("_style_button", btn_tool_trigger, em != null and bool(em.get("tool_trigger")))


## t194u：退出内窥镜模式（含保持 / 取出 / 关机）后隐藏模式专属的抽气·抽液、气球 +/-，复位按住状态。
func _hide_tool_extras() -> void:
	if flow_box:
		flow_box.hide()
	if btn_suction:
		btn_suction.visible = false
	if voltage_box:
		voltage_box.visible = false
	if btn_balloon_plus:
		btn_balloon_plus.visible = false
	if btn_balloon_minus:
		btn_balloon_minus.visible = false
	var em := endoscope()
	if em == null:
		return
	if bool(em.get("suction")):
		em.call("set_suction", false)
	if int(em.get("balloon_hold")) != 0:
		em.call("set_balloon_hold", 0)
	if bool(em.get("tool_trigger")) and str(em.get("tool_id")) != "balloon":
		em.call("set_tool_trigger", false)


func _hold(d: int) -> void:
	var em := endoscope()
	if em:
		em.call("hold", d)


## t147u：常驻——任何状态都显示（只在死亡 / 地图 / 俯视预览时隐藏，「透视」按钮不在时也藏）。
func _entry_visible() -> bool:
	if is_active():
		return true
	var p: Node = hud.get("_player")
	if p == null:
		return false
	if bool(hud.call("is_map_open")):
		return false
	if p.has_method("is_dead") and bool(p.call("is_dead")):
		return false
	var xr := hud.get("_btn_xray") as Control
	return xr == null or xr.visible


## t132u：内窥镜进行中左上的「退出内窥镜 / 探头视角」放到顶栏按钮和提示文字下面（原来在顶栏那一行，和 设置 / 地图 重合）。
func _active_top_left(sl: float, st: float) -> Vector2:
	var y := st
	for key in ["_btn_settings", "_btn_map", "_btn_vehicle", "_status"]:
		var c := hud.get(key) as Control
		if c and c.is_visible_in_tree():
			y = maxf(y, c.get_global_rect().end.y + 8.0)
	var tc: Node = hud.get("_touch")
	if tc and bool(hud.get("touch_ui")) and tc.has_method("buttons"):
		var b: Dictionary = tc.call("buttons")
		if b.has("mode"):
			y = maxf(y, (b["mode"][0] as Rect2).end.y + 8.0)
	return Vector2(sl, y)


func _safe_rect(v: Vector2, safe: Vector4, margin: float) -> Rect2:
	return Rect2(Vector2(safe.x + margin, safe.y + margin), Vector2(v.x - safe.x - safe.z - 2.0 * margin, v.y - safe.y - safe.w - 2.0 * margin))


## 返回探头画面内容尺寸 vs（窗口 = vs + 6）。
func _layout_view(touch: bool, v: Vector2, safe: Vector4, sl: float, st: float) -> Vector2:
	var area := _safe_rect(v, safe, 6.0)
	if fullscreen:
		view_frame.position = Vector2.ZERO
		view_frame.size = v
		view.custom_minimum_size = v - Vector2(6, 6)
		return v - Vector2(6, 6)
	var fs: Vector2
	if touch:
		fs = Vector2(VIEW_MOBILE_RECT.size.x * v.x, VIEW_MOBILE_RECT.size.y * v.y)
	else:
		fs = Vector2(326, 246)
	fs = fs.min(area.size)
	var pos: Vector2
	if view_ratio.x >= 0.0:
		pos = area.position + view_ratio * (area.size - fs)
	elif touch:
		pos = Vector2(VIEW_MOBILE_RECT.position.x * v.x, VIEW_MOBILE_RECT.position.y * v.y)
	else:
		pos = _active_top_left(sl, st) + Vector2(0.0, maxf(btn_extract.size.y, 32.0) + 8.0)
	if view_ratio.x < 0.0:
		var hp := hud.get("_hp_box") as Control
		var hp_rect := hp.get_global_rect()
		if hp.visible and Rect2(pos, fs).intersects(hp_rect.grow(4.0)):
			fs.y = minf(fs.y, hp_rect.position.y - pos.y - 4.0)
	pos = _clamp_to(pos, fs, area)
	view_frame.position = pos
	view_frame.size = fs
	var vs := fs - Vector2(6, 6)
	view.custom_minimum_size = vs
	return vs


func _clamp_to(pos: Vector2, sz: Vector2, area: Rect2) -> Vector2:
	return Vector2(clampf(pos.x, area.position.x, maxf(area.position.x, area.end.x - sz.x)),
		clampf(pos.y, area.position.y, maxf(area.position.y, area.end.y - sz.y)))


func _store_view_ratio() -> void:
	var v: Vector2 = hud.get_viewport().get_visible_rect().size
	var safe: Vector4 = hud.get("_safe")
	var area := _safe_rect(v, safe, 6.0)
	var free := area.size - view_frame.size
	view_ratio = Vector2(
		clampf((view_frame.position.x - area.position.x) / free.x, 0.0, 1.0) if free.x > 1.0 else 0.0,
		clampf((view_frame.position.y - area.position.y) / free.y, 0.0, 1.0) if free.y > 1.0 else 0.0)


## t132u：拖动悬浮窗（鼠标左键 / 手指）。窗口内的控件都是 IGNORE，事件落到窗口本身。
## GUI 事件的 position 是窗口本地坐标 → 经画布变换换成 HudRoot 坐标。
func _on_view_gui_input(ev: InputEvent) -> void:
	var xf := view_frame.get_global_transform_with_canvas()
	var area := _safe_rect(hud.get_viewport().get_visible_rect().size, hud.get("_safe"), 6.0)
	var local := Vector2.ZERO
	var is_press := false
	var pressed := false
	var is_move := false
	var src := ""
	var src_id := -1
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		src = "mouse"
		src_id = 0
		local = (ev as InputEventMouseButton).position
		is_press = true
		pressed = (ev as InputEventMouseButton).pressed
	elif ev is InputEventScreenTouch:
		src = "touch"
		src_id = 1
		local = (ev as InputEventScreenTouch).position
		is_press = true
		pressed = (ev as InputEventScreenTouch).pressed
	elif ev is InputEventMouseMotion and _view_drag:
		src = "mouse"
		src_id = 0
		local = (ev as InputEventMouseMotion).position
		is_move = true
	elif ev is InputEventScreenDrag and _view_drag:
		src = "touch"
		src_id = 1
		local = (ev as InputEventScreenDrag).position
		is_move = true
	else:
		return
	var now := Time.get_ticks_msec()
	if src == "touch" and is_press:
		_last_touch_ms = now
	# t152u：触摸模拟的鼠标事件（任何时候）/ 触摸之后短时间内的鼠标事件 = 同一次手指操作的重复，忽略
	if src == "mouse" and (ev.device == InputEvent.DEVICE_ID_EMULATION or now - _last_touch_ms < EMU_IGNORE_MS):
		view_frame.accept_event()
		return
	# 另一个来源在本指针按住期间发来的事件也是重复
	if _ptr != -1 and src_id != _ptr:
		view_frame.accept_event()
		return
	var canvas_p := xf * local
	if is_press and pressed:
		if _ptr == src_id:
			view_frame.accept_event()   # 同一指针的重复按下
			return
		_ptr = src_id
		if now - _tap_last_ms <= DOUBLE_TAP_MS and canvas_p.distance_to(_tap_last_pos) <= DOUBLE_TAP_DIST:
			_tap_last_ms = -100000
			toggle_fullscreen()
			_view_drag = true
			if fullscreen:
				var em2 := endoscope()
				_full_rot = em2 != null and bool(em2.call("begin_free_rotate"))
			else:
				_view_drag_off = canvas_p - view_frame.global_position
				_press_pos = canvas_p
				_moved = false
			view_frame.accept_event()
			return
		_tap_last_ms = now
		_tap_last_pos = canvas_p
		_press_pos = canvas_p
		_moved = false
	elif is_press and not pressed:
		_ptr = -1
	if fullscreen:
		# 全屏：拖动 = 转探头
		var em := endoscope()
		if is_press:
			_view_drag = pressed
			if pressed:
				_full_rot = em != null and bool(em.call("begin_free_rotate"))
			elif _full_rot and em:
				em.call("end_rotate")
				_full_rot = false
		elif is_move and _full_rot and em:
			var rel := _motion_rel(ev, src)
			em.call("rotate_by_pixels", rel)
			if rel.length() > 0.0:
				_tap_last_ms = -100000
		view_frame.accept_event()
		return
	if is_press:
		_view_drag = pressed
		if pressed:
			_view_drag_off = canvas_p - view_frame.global_position
		elif _moved:
			_store_view_ratio()
	elif is_move:
		if not _moved and canvas_p.distance_to(_press_pos) < DRAG_START_PX:
			view_frame.accept_event()
			return
		_moved = true
		_tap_last_ms = -100000
		var par := view_frame.get_parent() as Control
		var parent_xf := par.get_global_transform_with_canvas() if par else Transform2D.IDENTITY
		view_frame.position = _clamp_to(parent_xf.affine_inverse() * (canvas_p - _view_drag_off), view_frame.size, area)
		_store_view_ratio()
	view_frame.accept_event()


## 拖动位移：用 relative；若引擎没填（0）就用位置差。
func _motion_rel(ev: InputEvent, _src: String) -> Vector2:
	if ev is InputEventMouseMotion:
		return (ev as InputEventMouseMotion).relative
	if ev is InputEventScreenDrag:
		return (ev as InputEventScreenDrag).relative
	return Vector2.ZERO


## t132u：右侧 ▲前进（上）/ ▼后退（下），按屏幕比例定位，始终完整在安全区内。
func _layout_hold_buttons(v: Vector2, safe: Vector4) -> void:
	var area := _safe_rect(v, safe, 8.0)
	var bw := clampf(v.x * (HOLD_X.y - HOLD_X.x), 96.0, 300.0)
	var fh := clampf(v.y * (HOLD_FWD_Y.y - HOLD_FWD_Y.x), 60.0, 240.0)
	var bh := clampf(v.y * (HOLD_BACK_Y.y - HOLD_BACK_Y.x), 60.0, 260.0)
	var x := area.end.x - bw
	var fy := clampf(HOLD_FWD_Y.x * v.y, area.position.y + 104.0, area.end.y - fh - bh - 8.0)
	var by := minf(maxf(HOLD_BACK_Y.x * v.y, fy + fh + 8.0), area.end.y - bh)
	for pair in [[btn_fwd, Vector2(bw, fh), Vector2(x, fy)], [btn_back, Vector2(bw, bh), Vector2(x, by)]]:
		var b: Button = pair[0]
		b.custom_minimum_size = pair[1]
		b.size = pair[1]
		b.position = pair[2]
		b.add_theme_font_size_override("font_size", int(clampf(fh * 0.26, 16.0, 32.0)))

## 功能键横排；动作列与前进 / 后退并排，先布局移动键再对齐。
func _layout_tools(v: Vector2, safe: Vector4, show_hold: bool) -> void:
	var area := _safe_rect(v, safe, 8.0)
	var right := area.end.x
	var forward_y := btn_fwd.position.y if show_hold else maxf(v.y * 0.5, area.position.y + 104.0)
	var back_y := btn_back.position.y if show_hold else v.y * 0.70
	var action_right := btn_fwd.position.x - 10.0 if show_hold else right
	var th := 44.0
	var count := tool_buttons.size()
	var left := maxf(area.position.x, v.x * VIEW_MOBILE_RECT.end.x + 8.0)
	var tw := clampf((right - left - 6.0 * (count - 1)) / count, 44.0, 88.0)
	for b: Button in tool_buttons.values():
		b.custom_minimum_size = Vector2(tw, th)
	var row_size := tool_box.get_combined_minimum_size()
	tool_box.size = row_size
	tool_box.position = Vector2(right - row_size.x, forward_y - row_size.y - 8.0)

	var action_size := Vector2(144.0, 56.0)
	btn_tool_trigger.custom_minimum_size = action_size
	btn_tool_trigger.size = action_size
	btn_tool_trigger.position = Vector2(action_right - btn_tool_trigger.size.x, minf(back_y, area.end.y - btn_tool_trigger.size.y))
	var hp := hud.get("_hp_box") as Control
	var hp_rect := hp.get_global_rect()
	if hp.visible and btn_tool_trigger.get_global_rect().intersects(hp_rect.grow(4.0)):
		btn_tool_trigger.position.y = hp_rect.position.y - btn_tool_trigger.size.y - 4.0
	btn_suction.custom_minimum_size = action_size
	btn_suction.size = action_size
	btn_suction.position = Vector2(action_right - btn_suction.size.x, forward_y)
	var split := Vector2((action_size.x - 6.0) * 0.5, action_size.y)
	for b in [btn_balloon_minus, btn_balloon_plus]:
		b.custom_minimum_size = split
		b.size = split
	btn_balloon_plus.position = Vector2(action_right - btn_balloon_plus.size.x, forward_y)
	btn_balloon_minus.position = Vector2(btn_balloon_plus.position.x - 6.0 - btn_balloon_minus.size.x, forward_y)
	var vbs := voltage_box.get_combined_minimum_size()
	voltage_box.size = vbs
	voltage_box.position = Vector2(action_right - vbs.x, forward_y)
	if tool_hint.visible:
		tool_hint.size = Vector2.ZERO
		tool_hint.position = Vector2(right - tool_hint.size.x, tool_box.position.y - tool_hint.size.y - 6.0)


func _layout_view_labels(vs: Vector2) -> void:
	view_grip.visible = not fullscreen
	var grip_width := view_grip.get_combined_minimum_size().x if view_grip.visible else 0.0
	view_grip.position = Vector2(vs.x - grip_width - 8.0, 6.0)
	location_label.size = Vector2(maxf(0.0, vs.x - grip_width - 24.0), 0.0)
	location_label.position.y = btn_extract.position.y + btn_extract.size.y + 4.0 if fullscreen else 6.0
	volume_label.size = Vector2(maxf(0.0, vs.x - 16.0), 0.0)
	volume_label.position = Vector2(8, vs.y - volume_label.size.y - 6.0)
	info_label.size = Vector2.ZERO
	info_label.position = Vector2(8, volume_label.position.y - info_label.size.y - 4.0)
	gate_overlay.footer_height = vs.y - info_label.position.y


func _layout_flow_panel(v: Vector2, safe: Vector4, touch: bool) -> void:
	if not flow_box.visible:
		return
	var area := _safe_rect(v, safe, 8.0)
	var sz := flow_box.get_combined_minimum_size()
	flow_box.size = sz
	var blocked: Array[Rect2] = []
	for c in [tool_box, btn_tool_trigger, btn_suction, btn_fwd, btn_back, btn_enter,
			btn_extract, btn_view_ctl, btn_exit_full, tool_hint, hud.get("_hp_box"),
			hud.get("_lift_debug_label"), hud.get("_btn_settings"), hud.get("_btn_xray")]:
		if c and c.is_visible_in_tree():
			blocked.append(c.get_global_rect().grow(8.0))
	if fullscreen:
		for label in [location_label, volume_label, info_label]:
			blocked.append(label.get_global_rect().grow(4.0))
	var badge := hud.get("_debug_status") as Control
	if badge and badge.is_visible_in_tree():
		blocked.append(badge.get_global_rect().grow(4.0))
	var tc: Node = hud.get("_touch")
	if touch and tc and tc.is_visible_in_tree():
		for item in tc.call("buttons").values():
			blocked.append(item[0].grow(8.0))
	var preferred := Vector2(tool_box.position.x + tool_box.size.x - sz.x, tool_box.position.y - sz.y - 8.0)
	preferred = _clamp_to(preferred, sz, area)
	if not fullscreen:
		blocked.append(view_frame.get_global_rect().grow(8.0))
	var pos := _find_flow_position(preferred, sz, area, blocked)
	if pos == Vector2.INF and not fullscreen:
		# 极紧凑的 HUD 在探头窗下方留出一行，原有操作键位置保持。
		blocked.pop_back()
		var dock_area := area
		dock_area.position.y = view_frame.position.y + 82.0
		dock_area.end.y = area.end.y
		pos = _find_flow_position(Vector2(view_frame.position.x, area.end.y - sz.y), sz, dock_area, blocked)
		if pos != Vector2.INF and Rect2(pos, sz).intersects(view_frame.get_global_rect().grow(8.0)):
			var height := pos.y - view_frame.position.y - 8.0
			view.custom_minimum_size.y = height - 6.0
			view_frame.size.y = height
			_layout_view_labels(view_frame.size - Vector2(6, 6))
	flow_box.visible = pos != Vector2.INF
	if flow_box.visible:
		flow_box.position = pos


func _find_flow_position(preferred: Vector2, sz: Vector2, area: Rect2, blocked: Array[Rect2]) -> Vector2:
	if _flow_panel_fits(Rect2(preferred, sz), area, blocked):
		return preferred
	if _flow_panel_fits(Rect2(flow_box.position, sz), area, blocked):
		return flow_box.position
	# 空位的边界由安全区和现有控件决定，缩放或拖窗时选离工具栏最近的可用位置。
	var xs := [preferred.x, area.position.x, area.end.x - sz.x]
	var ys := [preferred.y, area.position.y, area.end.y - sz.y]
	for rect in blocked:
		xs.append(rect.position.x - sz.x)
		xs.append(rect.end.x)
		ys.append(rect.position.y - sz.y)
		ys.append(rect.end.y)
	var nearest := INF
	var best := Vector2.INF
	for x in xs:
		for y in ys:
			var pos := Vector2(x, y)
			var distance := pos.distance_squared_to(preferred)
			if distance < nearest and _flow_panel_fits(Rect2(pos, sz), area, blocked):
				nearest = distance
				best = pos
	return best


func _flow_panel_fits(rect: Rect2, area: Rect2, blocked: Array[Rect2]) -> bool:
	if not area.encloses(rect):
		return false
	for other in blocked:
		if rect.intersects(other):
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
		var em0 := endoscope()
		var held := em0 != null and not active and em0.has_method("is_inserted") and bool(em0.call("is_inserted"))
		btn_enter.text = "退出内窥镜" if active else ("内窥镜·体内" if held else "内窥镜")
		hud.call("_style_button", btn_enter, held or active)
		_place_entry(touch, v, safe)
	if not show_enter or active:
		picker.visible = picker.visible and show_enter and not active
	if picker.visible:
		var ps := picker.get_combined_minimum_size()
		picker.position = Vector2((v.x - ps.x) * 0.5, maxf(st + 100.0, (v.y - ps.y) * 0.42))
	if not active and fullscreen:
		set_fullscreen(false)
	var em1 := endoscope()
	if em1:
		em1.set("fullscreen", fullscreen and active)
		btn_extract.disabled = bool(em1.get("extracting"))
		btn_extract.text = "取出中…" if bool(em1.get("extracting")) else "取出内窥镜"
	var settings_open := bool(hud.call("is_settings_open"))
	var show_controls := active and not settings_open
	view_frame.visible = show_controls
	btn_extract.visible = show_controls
	btn_view_ctl.visible = show_controls and not fullscreen
	btn_exit_full.visible = show_controls and fullscreen
	var show_hold := show_controls and (touch or force_hold_buttons)
	btn_fwd.visible = show_hold
	btn_back.visible = show_hold
	var show_tools := show_controls
	if tool_box:
		tool_box.visible = show_tools
	if btn_tool_trigger:
		btn_tool_trigger.visible = show_tools
	if tool_hint:
		var emh := endoscope()
		var flash := str(emh.get("tool_flash")) if emh else ""
		tool_hint.visible = show_tools and flash != ""
		tool_hint.text = flash
	if not active:
		# t194u：抽气 / 抽液与气球 放大 / 缩小 不在 tool_box 里，可见性只在 _refresh_tool_buttons（仅模式中调用）里更新，
		# 退出后会残留并挡住触屏按键；这里统一隐藏，并清掉按住状态。同时恢复模式中隐藏的 HUD 按键。
		_hide_tool_extras()
		_sync_chrome_hide(false)
		return
	_sync_chrome_hide(active)
	if not show_controls:
		_hold(0)
		_hide_tool_extras()
		return
	if show_hold:
		_layout_hold_buttons(v, safe)
	_refresh_tool_buttons()
	_layout_tools(v, safe, show_hold)
	var em := endoscope()
	# t132u：探头画面可拖拽悬浮窗
	var vs := _layout_view(touch, v, safe, sl, st)
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if fullscreen else TextureRect.STRETCH_SCALE
	if fullscreen:
		btn_exit_full.custom_minimum_size = Vector2(130, 44) if touch else Vector2(110, 34)
		# t152u：贴屏幕顶端边缘（安全区顶）
		btn_exit_full.position = Vector2(v.x * 0.5 - btn_exit_full.custom_minimum_size.x * 0.5, safe.y)
	if view.texture == null:
		view.texture = em.call("probe_texture")
	location_label.text = str(em.call("location_text"))
	var din := float(em.call("depth_in_body"))
	info_label.text = "%s%.1f cm%s" % ["插入 " if din >= 0.0 else "体外 ", absf(din) * 100.0, "  · 视角控制" if bool(em.get("view_control")) else ""]
	volume_label.visible = true
	volume_label.text = str(em.call("belly_text"))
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
	btn_extract.custom_minimum_size = Vector2(150, 40) if touch else Vector2(120, 32)
	btn_extract.position = _active_top_left(sl, st)
	btn_view_ctl.position = Vector2(btn_extract.position.x + maxf(btn_extract.size.x, btn_extract.custom_minimum_size.x) + 8.0, btn_extract.position.y)
	if touch:
		# 手机默认探头画面在左侧：这一行要塞在它上面；安全区把顶栏往下挤、放不下时改放到探头画面右侧
		var probe_r := Rect2(view_frame.position, view_frame.size)
		var top_y := btn_extract.position.y
		var bh := maxf(btn_extract.size.y, btn_extract.custom_minimum_size.y)
		var ew := maxf(btn_extract.size.x, btn_extract.custom_minimum_size.x)
		var vw := maxf(btn_view_ctl.size.x, btn_view_ctl.custom_minimum_size.x)
		var row := Rect2(Vector2(btn_extract.position.x, top_y), Vector2(btn_view_ctl.position.x + vw - btn_extract.position.x, bh))
		if not fullscreen and view_ratio.x < 0.0 and row.intersects(probe_r.grow(4.0)):
			var limit := probe_r.position.y - 4.0
			var y2 := top_y - 4.0 if top_y > st else top_y
			if limit - y2 >= 30.0:
				top_y = y2
				bh = minf(bh, limit - y2)
			else:
				btn_extract.position.x = probe_r.end.x + 8.0
				var fwd_r := Rect2(btn_fwd.position, btn_fwd.size) if btn_fwd.visible else Rect2()
				if btn_fwd.visible and Rect2(btn_extract.position, Vector2(ew + 8.0 + vw, bh)).intersects(fwd_r):
					top_y = minf(top_y, fwd_r.position.y - bh - 8.0)
		for b in [btn_extract, btn_view_ctl]:
			b.custom_minimum_size = Vector2(b.custom_minimum_size.x, bh)
			b.size = Vector2(b.size.x, bh)
			b.position = Vector2(b.position.x, top_y)
		btn_view_ctl.position.x = btn_extract.position.x + ew + 8.0

	_layout_view_labels(vs)
	_layout_flow_panel(v, safe, touch)


## t152u：内窥镜模式里隐藏用不到的 HUD 按键防止重叠。保留：透视、设置（菜单）、内窥镜自己的按钮（入口 / 退出内窥镜、
## 取出内窥镜、探头视角、前进 / 后退、探头画面）。触屏层（摇杆 / 切换·控制 / 动作键）不在这里隐藏——它同时处理划屏手势。
const HIDE_IN_MODE := ["_btn_map", "_btn_vehicle", "_btn_camera", "_btn_interact", "_status",
	"_btn_enter_exit", "_btn_place_clone", "_btn_observe", "_btn_vehicle_cam"]
var _hidden_chrome := {}


func _sync_chrome_hide(active: bool) -> void:
	if active:
		for key in HIDE_IN_MODE:
			var c := hud.get(key) as Control
			if c and c.visible:
				_hidden_chrome[key] = true
				c.visible = false
	elif not _hidden_chrome.is_empty():
		for key in _hidden_chrome:
			var c := hud.get(key) as Control
			if c:
				c.visible = true
		_hidden_chrome.clear()
		if hud.has_method("_refresh_surgery_ui"):
			hud.call("_refresh_surgery_ui")
		if hud.has_method("_refresh_vehicle_touch"):
			hud.call("_refresh_vehicle_touch")


## t147u：入口按钮常驻「透视」左边（手机载具里「观察」也在透视左边 → 再往左让开）。
func _place_entry(touch: bool, v: Vector2, safe: Vector4) -> void:
	var sz := Vector2(120, 40) if touch else Vector2(100, 32)
	if btn_enter.text == "退出内窥镜" or btn_enter.text == "内窥镜·体内":
		sz.x += 24.0 if touch else 20.0
	var xr := hud.get("_btn_xray") as Control
	var left := v.x - safe.z - 16.0
	var y := safe.y + 16.0
	if xr and xr.visible:
		var r := xr.get_global_rect()
		if r.size.x > 8.0:
			left = r.position.x
			y = r.position.y
			sz.y = r.size.y
	var ob := hud.get("_btn_observe") as Control
	if ob and ob.visible:
		left = minf(left, ob.get_global_rect().position.x)
	btn_enter.custom_minimum_size = sz
	btn_enter.size = sz
	btn_enter.position = Vector2(left - 8.0 - sz.x, y)
