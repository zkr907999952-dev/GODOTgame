extends CanvasLayer

const TouchLayout := preload("res://scripts/ui/touch_layout.gd")
## 中文 HUD：设置 / 互动 / 摄像机 面板（对齐网页 overlay 结构，精简版）。

enum PanelId { NONE, SETTINGS, INTERACT, CAMERA, MAP, WEAPON, VEHICLE, WARDROBE }

const INTERACT_MODES := [
	{"id": "drag", "label": "拖拽"},
	{"id": "strike", "label": "打击"},
	{"id": "fist", "label": "拳交"},
	{"id": "bayonet", "label": "刺刀"},
	{"id": "bayonet_long", "label": "长刺刀"},
	{"id": "navel", "label": "肚脐"},
]

var _player: Node = null
var _open: PanelId = PanelId.NONE
var _interact_mode: String = "drag"
var _show_help: bool = true

var _btn_settings: Button
var _btn_interact: Button
var _btn_camera: Button
var _btn_xray: Button
var _btn_surgery_enter: Button
var _btn_surgery_exit: Button
var _btn_surgery_restore: Button
var _btn_surgery_putback: Button
var _btn_surgery_view: Button
var _btn_tool_scalpel: Button
var _btn_tool_grab: Button
var _btn_tool_retractor: Button
var _btn_tool_forceps: Button
var _btn_retr_remove: Button
var _btn_fc_pull: Button
var _btn_fc_back: Button
var _btn_tool_speculum: Button
var _btn_spec_remove: Button
var _speculum_box: VBoxContainer
var _speculum_slider: HSlider
var _speculum_value: Label
var _btn_spec_place: Button
var _btn_spec_depth: Button
var _organ_target_label: Label
var _surgery_hint_label: Label
var _surgery_hint_t: float = 0.0
var _btn_cut_straight: Button
var _btn_cut_ring: Button
var _btn_cut_confirm: Button
var _surgery_bar: HBoxContainer
var _surgery_cut_bar: HBoxContainer
var _btn_vagina_enter: Button
## t117u 内窥镜 HUD（scripts/ui/endoscope_ui.gd）
const EndoscopeUIScript := preload("res://scripts/ui/endoscope_ui.gd")
var endoscope_ui: Node = null
var _btn_vagina_exit: Button
var _btn_cam_free: Button
var _btn_cam_introitus: Button
var _btn_cam_abdomen: Button
var _vagina_bar: HBoxContainer
var _vagina_tool_btns: Dictionary = {}
var _ball_box: VBoxContainer
var _prolapse_label: Label   # 0.4.12 子宫脱垂等级
var _ball_slider: HSlider
var _ball_value: Label
var _btn_precision: Button
var _precision_box: VBoxContainer
var _precision_ap: HSlider
var _precision_ap_val: Label
var _precision_lr: HSlider
var _precision_lr_val: Label
var _precision_depth: HSlider
var _precision_depth_val: Label
var _btn_angle_lock: Button
var _btn_pivot_move: Button
var _precision_slide_ap: HSlider
var _precision_slide_ap_val: Label
var _precision_slide_lr: HSlider
var _precision_slide_lr_val: Label
var _precision_syncing := false
var _btn_precision_reset: Button
var _panel_settings: PanelContainer
var _panel_interact: PanelContainer
## 0.4.111 表情测试（互动面板）
var _viseme_buttons := {}
var _speech_gain: HSlider
var _upper_lip: HSlider
var _speech_play: Button
var _speech_loop: CheckButton
var _speech_status: Label
var _expr_status: Label
var _expr_mouth: HSlider
var _expr_curve: HSlider
var _expr_curl: HSlider
var _expr_spread: HSlider
var _expr_side: OptionButton
var _expr_buttons: Dictionary = {}  # id -> Button
var _hand_buttons: Dictionary = {}  # id -> Button
var _panel_camera: PanelContainer
var _status: Label
var _help_label: Label
var _sens_slider: HSlider
var _touch_sens_slider: HSlider
var _chk_ads_toggle: CheckButton
var _chk_infinite_reserve: CheckButton
var _chk_no_reload: CheckButton
var _graphics_buttons: Dictionary[String, CheckButton] = {}
var _res_option: OptionButton
var _quality_option: OptionButton
var _ui_scale_slider: HSlider
var _ui_scale_value: Label
var _section_cap_slider: HSlider
var _section_cap_value: Label
var _cam_sens_slider: HSlider
var _quick_view: Button
var _btn_fp: Button
var _btn_play_mode: Button
var _interact_status: Label
var _mode_buttons: Dictionary = {}  # id -> Button
var _chk_xray: CheckButton
var _chk_gut_route: CheckButton
var _opt_si_mode: OptionButton  # 0.4.64 起不用，改用下面两个按钮
var _btn_si_realistic: Button
var _btn_si_classic: Button
## t183u：腹部膨胀测试拉条（0–5000 ml，0 = 完全由体内真实量驱动；> 0 预览 max(拉条, 真实)，所有身体）
var _belly_slider: HSlider
var _belly_value: Label
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")
var _tp_box: VBoxContainer
var _fist_box: VBoxContainer
var _blade_box: VBoxContainer
var _navel_box: VBoxContainer
var _clone_status: Label
## 0.4.07 附身：分身清单 + 附身 / 复原按钮 + 第一人称准星「附身」按钮
var _clone_list: VBoxContainer
var _clone_rows: Dictionary = {}  # clone instance_id -> Button
var pair_menu := preload("res://scripts/ui/pair_menu.gd").new()
var _near_companion: Button
const Wardrobe = preload("res://scripts/ui/npc_wardrobe.gd")
var _wardrobe: Wardrobe
var _npc_context: HBoxContainer
var _npc_target: Node
var _npc_actions := false
var _list_companion: Button
var _btn_possess: Button
var _btn_clone_restore: Button
var _possess_aim_btn: Button
var _clone_list_t: float = 0.0
var debug_possess_aim_visible: bool = false
var _tool_depth_sl: Array = []
var _focus_buttons: Dictionary = {}
var _zoom_slider: HSlider
var _zoom_value: Label
var _chk_autorot: CheckButton
var _preset_buttons: Array = []
var _root_ui: Control
var _depth_readout := Label.new()
var _ui_hidden: bool = false
var _btn_map: Button
var _btn_vehicle: Button
var _panel_vehicle: PanelContainer
var _vehicle_system: Node
var _btn_climb_ship: Button
var _btn_enter_exit: Button
var _btn_place_clone: Button
var _plane_throttle: VSlider
var _plane_throttle_box: Control
var _btn_observe: Button
var _btn_vehicle_cam: Button
var _btn_car_accel: Button
var _btn_car_brake: Button
var _btn_car_drift: Button
var _btn_car_nitro: Button
var _car_buttons := {}
var _btn_thrust_up: Button
var _btn_thrust_down: Button
var _btn_yaw_l: Button
var _btn_yaw_r: Button
var _btn_gear: Button
var _thrust_lever: Control
var _thrust_fill: ColorRect
var _thrust_ab: ColorRect
var _thrust_label: Label
## Live thrust percentage display (read-only). Distinct from the interactive
## `thrust` lever used in 按键 mode. Scale: plane.thrust 0..1 shown as 0–100%
## (idle 0%, military/dry 80%, full afterburner 100%). Fill turns orange and
## the label reads 「加力」 once thrust >= 0.8.
var _thrust_bar: Control
var _thrust_bar_fill: ColorRect
var _thrust_bar_pct: Label
var _thrust_bar_tag: Label
var _panel_map: PanelContainer
var _map_list: VBoxContainer
var _map_current: Label
var _overhead_ui: Control
var _overhead_info: Label
var _overhead_clear: Button
var _overhead_go: Button
var _map_sidebar: Control
var _map_sidebar_panel: Control
var _map_sidebar_arrow: Button
var _map_sidebar_list: VBoxContainer
var _map_sidebar_open: bool = false
## 触屏 / 手机布局
const TouchControlsScript := preload("res://scripts/ui/touch_controls.gd")
const WeaponUIScript := preload("res://scripts/ui/weapon_ui.gd")
const WeaponWheelScript := preload("res://scripts/ui/weapon_wheel.gd")
var _wui: RefCounted
var _btn_weapon: Button
var _panel_weapon: PanelContainer
var wheel: Control
var touch_ui: bool = false
var compact: bool = false
var _touch: Control
var _chk_touch: CheckButton
var _flight_group: Control
var _flight_mode_row: Control
var _flight_mode_option: OptionButton
var _chk_bullet_cam: CheckButton
var _chk_bullet_hole: CheckButton
var _chk_gut_spread_a: CheckButton
var _chk_gut_spread_c: CheckButton
var _chk_show_collision: CheckButton
var _chk_debug_status: CheckButton
var _debug_status: Label
const DEBUG_STATUS_INTERVAL := 0.22
var _debug_status_elapsed := DEBUG_STATUS_INTERVAL
var _build_version := str(ProjectSettings.get_setting("application/config/version"))
var _chk_lift_debug: CheckButton
var _lift_debug_label: Label
var _btn_restore_body: Button
var _cam_chance_slider: HSlider
var _cam_chance_value: Label
var _hit_force_slider: HSlider
var _hit_force_value: Label
var _pull_force_slider: HSlider
var _pull_force_value: Label
var _btn_sheet_close: Button
var _safe: Vector4 = Vector4.ZERO  # 逻辑像素：左 上 右 下
var _debug_safe: Variant = null
var _chrome_extra_y := 0.0
var _mobile_scale: float = 0.0  # > 0：按 DPI 设置界面缩放（手机）

var _hp_box: Control
var _hp_bar: ColorRect
var _hp_bar_bg: ColorRect
var _hp_num: Label
var _hp_revive: Button
var _world_hp: Control
var _world_hp_bar: ColorRect
var _world_hp_bar_bg: ColorRect
var _world_hp_num: Label
var _world_hp_target: Node = null
var _world_hp_hide_t: float = 0.0
var _world_hp_alpha: float = 0.0
var debug_world_hp_visible: bool = false
var _drag_btn: Button
var debug_drag_btn_visible: bool = false
var _reticle: Control
var _btn_layout: Button
var _layout_overlay: Control
var _layout_slider: HSlider
var _layout_slider_val: Label
var _layout_code_edit: LineEdit
var _layout_status: Label
var _layout_hint: Label


func setup(player: Node) -> void:
	_player = player
	_bind_surgery()
	_bind_weapons()
	_sync_bullet_cam_ui()
	_sync_hit_force_ui()
	_sync_pull_force_ui()
	_sync_render_scale_ui()
	_sync_graphics_options()
	_sync_ui_scale_ui()
	_sync_section_cap_ui()
	_bind_settings_changed()
	if _settings() and _menu_preferences.get_child_count() == 0:
		_build_menu_preferences(_settings())
	if _settings() and not _weather_status:
		_weather_controls(_weather_box,_settings().clock)
	if _settings() and not _npc_hint:
		_build_npc_controls(_settings())
	if _settings() and _core_controls.is_empty():
		_build_core_controls(_settings())
	if _touch:
		_touch.call("setup", player, self, get_parent())
		set_touch_ui(is_touch_device())
	_sync_from_systems()


const NumericInput = preload("res://scripts/ui/numeric_input.gd")
var numeric_input := NumericInput.new()


func _ready() -> void:
	add_child(numeric_input)
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_depth_readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_depth_readout.add_theme_constant_override("outline_size", 5)
	_depth_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root_ui.add_child(_depth_readout)
	_depth_readout.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_depth_readout.offset_left = -100.
	_depth_readout.offset_right = 100.
	_depth_readout.position.y = 48.
	_depth_readout.hide()
	_close_all_panels()
	# Late bind if game_root wired after add_child
	call_deferred("_try_auto_bind")


func _try_auto_bind() -> void:
	if _player != null:
		_sync_from_systems()
		return
	var main := get_parent()
	if main and main.has_node("Player"):
		setup(main.get_node("Player"))


func show_traffic_horn(_position: Vector3) -> void:
	if _root_ui.has_node("TrafficHorn"):
		return
	var caption := Label.new()
	caption.name = "TrafficHorn"
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.text = "嘀嘀！附近车辆正在等你让行"
	caption.add_theme_constant_override("outline_size", 5)
	_root_ui.add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	caption.position.y = 86.
	caption.create_tween().tween_callback(caption.queue_free).set_delay(1.6)


func _build_ui() -> void:
	var root := Control.new()
	root.name = "HudRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_root_ui = root

	# Top-left: 设置
	_btn_settings = _make_chrome_button("设置")
	_btn_settings.position = Vector2(16, 16)
	_btn_settings.pressed.connect(func(): _toggle_panel(PanelId.SETTINGS))
	root.add_child(_btn_settings)

	# 网页左上角「地图」按钮（M）
	_btn_map = _make_chrome_button("地图")
	_btn_map.position = Vector2(104, 16)
	_btn_map.pressed.connect(func(): toggle_map_panel())
	root.add_child(_btn_map)

	_btn_vehicle = _make_chrome_button("载具")
	_btn_vehicle.position = Vector2(192, 16)
	_btn_vehicle.pressed.connect(func(): _toggle_panel(PanelId.VEHICLE))
	root.add_child(_btn_vehicle)

	# Top-right chrome: 摄像机 + 互动
	var right_bar := HBoxContainer.new()
	right_bar.add_theme_constant_override("separation", 8)
	right_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_bar.offset_left = -320
	right_bar.offset_right = -16
	right_bar.offset_top = 16
	right_bar.offset_bottom = 48
	root.add_child(right_bar)

	_btn_weapon = _make_chrome_button("武器")
	_btn_weapon.pressed.connect(func(): _toggle_panel(PanelId.WEAPON))
	# 武器菜单已并入「互动」，顶栏不再单独显示武器按钮。
	_btn_weapon.visible = false
	_btn_weapon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_bar.add_child(_btn_weapon)

	_btn_xray = _make_chrome_button("透视")
	_btn_xray.name = "XrayButton"
	_btn_xray.toggle_mode = true
	_btn_xray.toggled.connect(_on_chrome_xray)
	right_bar.add_child(_btn_xray)

	_btn_camera = _make_chrome_button("摄像机")
	_btn_camera.pressed.connect(func(): _toggle_panel(PanelId.CAMERA))
	right_bar.add_child(_btn_camera)
	_quick_view = _make_chrome_button("切视角")
	_quick_view.pressed.connect(_on_toggle_fp)
	right_bar.add_child(_quick_view)

	_btn_interact = _make_chrome_button("互动")
	_btn_interact.pressed.connect(func(): _toggle_panel(PanelId.INTERACT))
	right_bar.add_child(_btn_interact)

	_status = Label.new()
	_status.text = "Tab 切换模式 · 右键环绕 · 中键平移 · 滚轮缩放 · 左键互动"
	_status.add_theme_font_size_override("font_size", 13)
	_status.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92, 0.85))
	_status.position = Vector2(16, 56)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_status)

	_panel_settings = _build_settings_panel()
	_panel_settings.position = Vector2(16, 88)
	_wrap_scroll(_panel_settings)
	root.add_child(_panel_settings)

	_panel_interact = _build_interact_panel()
	_panel_interact.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel_interact.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel_interact.offset_left = -280
	_panel_interact.offset_right = -16
	_panel_interact.offset_top = 88
	root.add_child(_panel_interact)

	_panel_map = _build_map_panel()
	_panel_map.position = Vector2(16, 88)
	_wrap_scroll(_panel_map)
	root.add_child(_panel_map)

	_panel_vehicle = _build_vehicle_panel()
	_panel_vehicle.position = Vector2(16, 88)
	_wrap_scroll(_panel_vehicle)
	root.add_child(_panel_vehicle)
	_wardrobe = Wardrobe.new()
	root.add_child(_wardrobe)
	_wardrobe.closed.connect(close_panels)
	style_menu_scroll(_wardrobe.scroll, _wardrobe)
	_build_vehicle_touch(root)
	_build_layout_overlay(root)

	_overhead_ui = _build_overhead_ui()
	root.add_child(_overhead_ui)

	_panel_camera = _build_camera_panel()
	_panel_camera.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel_camera.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel_camera.offset_left = -280
	_panel_camera.offset_right = -16
	_panel_camera.offset_top = 88
	root.add_child(_panel_camera)
	_wui = WeaponUIScript.new(self)
	_panel_weapon = _wui.call("build_panel")
	_panel_weapon.visible = false
	_panel_weapon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wrap_scroll(_panel_weapon)
	root.add_child(_panel_weapon)
	var interact_body: Control = _panel_interact.find_child("InteractBody", true, false) if _panel_interact else null
	if interact_body:
		var weapons := _menu_group(interact_body, "武器选择")
		_wui.call("build_into", weapons)
		weapons.visibility_changed.connect(Callable(_wui, "refresh"))
	_wui.call("build_ammo_hud", root)
	_build_health_ui(root)
	_build_debug_status(root)
	_build_reticle(root)
	# 手机底部抽屉的「收起」把手
	_btn_sheet_close = Button.new()
	_btn_sheet_close.text = "收起 ▾"
	_btn_sheet_close.custom_minimum_size = Vector2(96, 44)
	_btn_sheet_close.add_theme_font_size_override("font_size", 15)
	_style_button(_btn_sheet_close, false)
	_btn_sheet_close.visible = false
	_btn_sheet_close.pressed.connect(func(): close_panels())
	root.add_child(_btn_sheet_close)
	wheel = WeaponWheelScript.new()
	wheel.name = "WeaponWheel"
	root.add_child(wheel)
	_no_focus(root)
	_touch = TouchControlsScript.new()
	_touch.name = "TouchControls"
	add_child(_touch)
	move_child(_touch, 0)  # 画在 HUD 面板下面
	_build_surgery_ui(root)
	_build_vagina_ui(root)
	endoscope_ui = EndoscopeUIScript.new()
	endoscope_ui.name = "EndoscopeUI"
	add_child(endoscope_ui)
	endoscope_ui.call("setup", self, root)
	get_viewport().size_changed.connect(_apply_layout)
	call_deferred("_apply_layout")


## 所有 HUD 控件都不拿键盘焦点：否则点过的按钮会吃掉空格 / 回车（ui_accept → 再次按下
## 按钮 → 面板开关），Tab（ui_focus_next）和方向键也会被 GUI 焦点导航吞掉。
func _build_health_ui(root: Control) -> void:
	# 玩家生命值：屏幕底端中央、武器信息卡下方，数字 + 动态颜色条（绿→黄→红）。
	_hp_box = Control.new()
	_hp_box.name = "PlayerHealth"
	_hp_box.custom_minimum_size = Vector2(220, 52)
	_hp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hp_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hp_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_hp_box)
	var title := Label.new()
	title.text = "HP"
	title.position = Vector2(0, 0)
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92, 0.9))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_box.add_child(title)
	_hp_num = Label.new()
	_hp_num.name = "HpNumber"
	_hp_num.text = "100"
	_hp_num.position = Vector2(28, -4)
	_hp_num.custom_minimum_size = Vector2(90, 32)
	_hp_num.add_theme_font_size_override("font_size", 26)
	_hp_num.add_theme_color_override("font_color", Color(0.55, 0.95, 0.45))
	_hp_num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_box.add_child(_hp_num)
	_hp_bar_bg = ColorRect.new()
	_hp_bar_bg.color = Color(0.05, 0.06, 0.07, 0.7)
	_hp_bar_bg.position = Vector2(0, 30)
	_hp_bar_bg.size = Vector2(200, 14)
	_hp_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_box.add_child(_hp_bar_bg)
	var border := ColorRect.new()
	border.color = Color(1, 1, 1, 0.18)
	border.position = Vector2(-1, 29)
	border.size = Vector2(202, 16)
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_box.add_child(border)
	_hp_box.move_child(border, _hp_bar_bg.get_index())
	_hp_bar = ColorRect.new()
	_hp_bar.name = "HpBar"
	_hp_bar.color = Color(0.35, 0.9, 0.35)
	_hp_bar.position = Vector2(0, 30)
	_hp_bar.size = Vector2(200, 14)
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_box.add_child(_hp_bar)
	_hp_revive = Button.new()
	_hp_revive.name = "ReviveButton"
	_hp_revive.text = "复活"
	_hp_revive.visible = false
	_hp_revive.custom_minimum_size = Vector2(88, 36)
	_hp_revive.position = Vector2(108, -4)
	_hp_revive.focus_mode = Control.FOCUS_NONE
	_hp_revive.pressed.connect(func():
		if _player and _player.has_method("revive"):
			_player.call("revive")
			_refresh_player_hp()
	)
	_style_button(_hp_revive, true)
	_hp_box.add_child(_hp_revive)

	# 准星指向的目标头顶血条（默认隐藏）
	_world_hp = Control.new()
	_world_hp.name = "WorldHealth"
	_world_hp.visible = false
	_world_hp.custom_minimum_size = Vector2(140, 32)
	_world_hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world_hp.modulate.a = 0.0
	root.add_child(_world_hp)
	_world_hp_bar_bg = ColorRect.new()
	_world_hp_bar_bg.color = Color(0.05, 0.06, 0.07, 0.75)
	_world_hp_bar_bg.position = Vector2(0, 16)
	_world_hp_bar_bg.size = Vector2(140, 10)
	_world_hp_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world_hp.add_child(_world_hp_bar_bg)
	_world_hp_bar = ColorRect.new()
	_world_hp_bar.name = "WorldHpBar"
	_world_hp_bar.color = Color(0.35, 0.9, 0.35)
	_world_hp_bar.position = Vector2(0, 16)
	_world_hp_bar.size = Vector2(140, 10)
	_world_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world_hp.add_child(_world_hp_bar)
	_world_hp_num = Label.new()
	_world_hp_num.name = "WorldHpNumber"
	_world_hp_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_world_hp_num.position = Vector2(0, -4)
	_world_hp_num.size = Vector2(140, 20)
	_world_hp_num.add_theme_font_size_override("font_size", 14)
	_world_hp_num.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
	_world_hp_num.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_world_hp_num.add_theme_constant_override("outline_size", 4)
	_world_hp_num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world_hp.add_child(_world_hp_num)

	_drag_btn = Button.new()
	_drag_btn.name = "CorpseDragButton"
	_drag_btn.text = "拖拽"
	_drag_btn.visible = false
	_drag_btn.focus_mode = Control.FOCUS_NONE
	_drag_btn.custom_minimum_size = Vector2(92, 40)
	_drag_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_btn.pressed.connect(_on_corpse_drag_pressed)
	_style_button(_drag_btn, false)
	root.add_child(_drag_btn)

	_possess_aim_btn = Button.new()
	_possess_aim_btn.name = "PossessAimButton"
	_possess_aim_btn.text = "附身"
	_possess_aim_btn.visible = false
	_possess_aim_btn.focus_mode = Control.FOCUS_NONE
	_possess_aim_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_possess_aim_btn.pressed.connect(_on_possess_aim_pressed)
	_style_button(_possess_aim_btn, true)
	root.add_child(_possess_aim_btn)
	_near_companion = Button.new()
	_near_companion.hide()
	_near_companion.focus_mode = Control.FOCUS_NONE
	_near_companion.pressed.connect(func(): _game().run_action("companion_toggle"))
	_style_button(_near_companion, true)
	root.add_child(_near_companion)
	_npc_context = HBoxContainer.new()
	root.add_child(_npc_context)
	_npc_context.hide()
	_npc_context.add_theme_constant_override("separation", 8)
	for action_title in ["招募伙伴", "强制招募", "脱下衣物", "换装", "全部脱衣", "互动", "解除伙伴", "交谈", "环顾", "抱臂", "返回"]:
		var button := Button.new()
		button.text = action_title
		button.focus_mode = Control.FOCUS_NONE
		_style_button(button, true)
		button.custom_minimum_size = Vector2(112 if action_title.length() > 2 else 82, 52)
		button.pressed.connect(_npc_pressed.bind(action_title))
		_npc_context.add_child(button)
	root.add_child(pair_menu)
	pair_menu.setup(self)

	_refresh_player_hp()


func _hp_color(ratio: float) -> Color:
	var r := clampf(ratio, 0.0, 1.0)
	if r > 0.5:
		return Color(0.35, 0.88, 0.32).lerp(Color(0.95, 0.86, 0.22), 1.0 - (r - 0.5) / 0.5)
	return Color(0.95, 0.86, 0.22).lerp(Color(0.92, 0.18, 0.16), 1.0 - r / 0.5)


func _refresh_player_hp() -> void:
	if _hp_box == null:
		return
	_hp_box.visible = not is_map_open() and not is_endoscope_fullscreen()
	if _player == null:
		return
	var hp := 100.0
	var mx := 100.0
	if _player.has_method("get_hp"):
		hp = float(_player.call("get_hp"))
		mx = float(_player.call("get_max_hp"))
	var ratio := 0.0 if mx <= 0.0 else clampf(hp / mx, 0.0, 1.0)
	if _hp_num:
		_hp_num.text = str(int(round(hp)))
		var color := _hp_color(ratio)
		if _hp_num.get_theme_color("font_color") != color:
			_hp_num.add_theme_color_override("font_color", color)
	if _hp_bar:
		_hp_bar.size = Vector2(200.0 * ratio, 14)
		_hp_bar.color = _hp_color(ratio)
	if _hp_revive:
		_hp_revive.visible = _player.has_method("is_dead") and bool(_player.call("is_dead"))


func _aim_health_target() -> Node:
	if _player == null:
		return null
	var cam: Camera3D = _player.call("get_camera") if _player.has_method("get_camera") else get_viewport().get_camera_3d()
	if cam == null:
		return null
	var w3 := cam.get_world_3d()
	if w3 == null:
		return null
	var from := cam.global_position
	var to := from + (-cam.global_transform.basis.z) * 80.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1 | 2
	q.collide_with_areas = false
	var ex: Array[RID] = []
	if _player is CollisionObject3D:
		ex.append((_player as CollisionObject3D).get_rid())
	q.exclude = ex
	var hit := w3.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	var n: Node = hit.get("collider") as Node
	while n:
		if n != _player and n.has_method("get_hp") and n.has_method("is_dead") and not bool(n.call("is_dead")):
			return n
		n = n.get_parent()
	return null


func _refresh_world_hp(delta: float) -> void:
	if _world_hp == null:
		return
	var tgt := _aim_health_target()
	if tgt:
		_world_hp_target = tgt
		_world_hp_hide_t = 0.7
	else:
		_world_hp_hide_t = maxf(0.0, _world_hp_hide_t - delta)
		if _world_hp_hide_t <= 0.0:
			_world_hp_target = null
	var show := _world_hp_target != null and is_instance_valid(_world_hp_target) and _world_hp_target.is_inside_tree()
	var want := 1.0 if show else 0.0
	_world_hp_alpha = move_toward(_world_hp_alpha, want, delta * (8.0 if show else 5.0))
	debug_world_hp_visible = show and _world_hp_alpha > 0.15
	_world_hp.visible = _world_hp_alpha > 0.02
	_world_hp.modulate.a = _world_hp_alpha
	if not show or not is_instance_valid(_world_hp_target):
		return
	var body: Node = _world_hp_target
	var hp := float(body.call("get_hp"))
	var mx := float(body.call("get_max_hp"))
	var ratio := 0.0 if mx <= 0.0 else clampf(hp / mx, 0.0, 1.0)
	_world_hp_num.text = "%d / %d" % [int(round(hp)), int(round(mx))]
	_world_hp_bar.size = Vector2(140.0 * ratio, 10)
	_world_hp_bar.color = _hp_color(ratio)
	var world_p: Vector3 = body.global_position + Vector3.UP * 1.7
	if body.has_method("get_head_world_position"):
		world_p = (body.call("get_head_world_position") as Vector3) + Vector3.UP * 0.08
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(world_p):
		_world_hp.visible = false
		debug_world_hp_visible = false
		return
	var sp := cam.unproject_position(world_p)
	_world_hp.position = sp - Vector2(70, 36)


func _on_corpse_drag_pressed() -> void:
	if _player and _player.has_method("toggle_corpse_drag"):
		_player.call("toggle_corpse_drag")
		_refresh_corpse_drag_btn()


func _refresh_corpse_drag_btn() -> void:
	if _drag_btn == null:
		return
	var drag = _player.call("get_corpse_drag") if _player and _player.has_method("get_corpse_drag") else null
	var dragging := false
	var can := false
	var grab_pt := Vector3.ZERO
	if drag:
		dragging = bool(drag.call("is_dragging"))
		can = bool(drag.call("can_start"))
		if dragging and drag.has_method("current_grab_point"):
			grab_pt = drag.call("current_grab_point")
		elif can:
			grab_pt = drag.get("aimed_point")
	var hide_for_ui := false
	if has_method("is_wheel_open") and bool(call("is_wheel_open")):
		hide_for_ui = true
	var g := get_parent()
	if g and g.get("map_view") and bool(g.get("map_view").get("is_open")):
		hide_for_ui = true
	# 第一人称优先；观察视角只要瞄到尸体也可以显示，方便按 E / 点按钮。
	var show := (not hide_for_ui) and drag != null and (dragging or can)
	debug_drag_btn_visible = show
	_drag_btn.visible = show
	_drag_btn.mouse_filter = Control.MOUSE_FILTER_STOP if show else Control.MOUSE_FILTER_IGNORE
	if not show:
		return
	_drag_btn.text = "放下" if dragging else "拖拽"
	_style_button(_drag_btn, dragging)
	# 触屏：拖拽键画在原开火键位置（touch_controls），这里不再叠一个准星上方的按钮。
	if touch_ui:
		_drag_btn.visible = false
		_drag_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return
	var slot := Rect2()
	if _touch and _touch.has_method("fire_slot_rect"):
		slot = _touch.call("fire_slot_rect")
	var vp := get_viewport().get_visible_rect().size
	var pos: Vector2
	var sz := Vector2(80, 80)
	if slot.size.x > 1.0:
		pos = slot.position
		sz = slot.size
	else:
		pos = Vector2(vp.x - _safe.z - 20.0 - 80.0 - 76.0, vp.y - _safe.w - 32.0 - 80.0 - 20.0)
	_drag_btn.position = pos
	_drag_btn.size = sz
	_drag_btn.custom_minimum_size = sz


func _layout_health_ui(safe: Vector4, touch: bool) -> void:
	if _hp_box == null:
		return
	# 底端中央、武器信息卡下方。不要再放左下，避免和摇杆重叠。
	_hp_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hp_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hp_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var bar_w := 200.0
	var box_h := 52.0
	if touch:
		_hp_num.add_theme_font_size_override("font_size", 20)
		_hp_bar_bg.size = Vector2(180, 11)
		_hp_bar.size.y = 11
		bar_w = 180.0
		box_h = 48.0
	else:
		_hp_num.add_theme_font_size_override("font_size", 24)
		_hp_bar_bg.size = Vector2(200, 13)
		_hp_bar.size.y = 13
	var gap := 6.0
	var bottom := safe.w + gap
	_hp_box.offset_left = -bar_w * 0.5 - 10.0
	_hp_box.offset_right = bar_w * 0.5 + 10.0
	_hp_box.offset_top = -(bottom + box_h)
	_hp_box.offset_bottom = -bottom
	# 复活键跟在血条右侧，死亡时仍能点到。
	if _hp_revive:
		_hp_revive.position = Vector2(bar_w * 0.5 + 16.0, 8.0)
		_hp_revive.custom_minimum_size = Vector2(80, 32)
	_refresh_player_hp()


func _no_focus(n: Node) -> void:
	if n is Control:
		(n as Control).focus_mode = Control.FOCUS_NONE
	for c in n.get_children():
		_no_focus(c)


func _slider_row(parent: Control, label: String, lo: float, hi: float, step: float, value: float, cb: Callable, key := "") -> Array:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	row.add_child(l)
	var vl := Label.new()
	vl.set_meta("menu_value", true)
	var fmt := "%.4f" if step < 0.001 else ("%.3f" if step < 0.01 else ("%.0f" if step >= 1 else "%.2f"))
	vl.text = fmt % value
	vl.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	row.add_child(vl)
	parent.add_child(row)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.value = value
	sl.custom_minimum_size = Vector2(200, 18)
	sl.value_changed.connect(func(v: float):
		vl.text = fmt % v
		if cb.is_valid():
			cb.call(v))
	numeric_input.register_range(sl, label, cb.get_method() if key.is_empty() else key, row)
	parent.add_child(sl)
	return [sl, vl]


func _build_map_panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(260, 0)
	_style_panel(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var title := Label.new()
	title.text = "地图（M）"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	v.add_child(title)
	_map_current = Label.new()
	_map_current.add_theme_font_size_override("font_size", 12)
	_map_current.add_theme_color_override("font_color", Color(0.7, 0.74, 0.8))
	v.add_child(_map_current)
	_core_group(v, "俯视地图选项", "map_detail")
	v = _menu_group(v, "切换地图与传送")
	_map_list = VBoxContainer.new()
	_map_list.add_theme_constant_override("separation", 4)
	v.add_child(_map_list)
	var ov := Button.new()
	ov.text = "俯视地图 · 选点传送"
	ov.custom_minimum_size = Vector2(230, 32)
	_style_button(ov, true)
	ov.pressed.connect(func():
		_close_all_panels()
		var g := _game()
		if g:
			g.call("open_overhead"))
	v.add_child(ov)
	var hint := Label.new()
	hint.text = "切换地图保持当前模式。大地图里按 Tab 进角色控制测试移动物理；镜子只在房间。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(230, 0)
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.7, 0.74, 0.8))
	v.add_child(hint)
	return p


func _game() -> Node:
	var g := get_parent()
	return g if g and g.has_method("switch_map") else null


func _rebuild_map_list() -> void:
	if _map_list == null:
		return
	for c in _map_list.get_children():
		c.queue_free()
	var g := _game()
	if g == null:
		return
	var cur := str(g.get("current_map"))
	for m in g.call("get_maps"):
		var l := Label.new()
		l.text = str(m["label"]) + ("  ← 当前" if str(m["id"]) == cur else "")
		l.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
		_map_list.add_child(l)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		_map_list.add_child(grid)
		var spawns: Array = m["spawns"]
		for i in spawns.size():
			var b := Button.new()
			b.text = str(spawns[i]["label"])
			b.custom_minimum_size = Vector2(112, 28)
			b.add_theme_font_size_override("font_size", 12)
			b.focus_mode = Control.FOCUS_NONE
			_style_button(b, false)
			b.pressed.connect(_on_map_spawn.bind(str(m["id"]), i))
			grid.add_child(b)
	if _map_current:
		_map_current.text = "当前：%s" % ("房间" if cur == "room" else "城市大地图")


func _on_map_spawn(id: String, i: int) -> void:
	_close_all_panels()
	var g := _game()
	if g:
		if g.get("map_view") and bool(g.get("map_view").get("is_open")):
			g.call("close_overhead", false)
		g.call("switch_map", id, i)


## 网页 CityMapPanel：顶部（标题 / 回家 / 关闭）+ 底部（坐标 / 清除 / 传送）
func _build_overhead_ui() -> Control:
	var ui := Control.new()
	ui.name = "OverheadUI"
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.visible = false
	var catcher := Control.new()
	catcher.name = "MapInputCatcher"
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(_on_map_catcher_gui)
	ui.add_child(catcher)
	var top := PanelContainer.new()
	_style_panel(top)
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.offset_left = -270
	top.offset_right = 270
	top.offset_top = 16
	ui.add_child(top)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 10)
	top.add_child(th)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(tv)
	var t := Label.new()
	t.text = "城市俯视"
	t.add_theme_font_size_override("font_size", 17)
	tv.add_child(t)
	var t2 := Label.new()
	t2.text = "左键拖动平移 · 滚轮缩放 · 单击选点 · M / Esc 关闭"
	t2.add_theme_font_size_override("font_size", 11)
	t2.add_theme_color_override("font_color", Color(0.7, 0.74, 0.8))
	tv.add_child(t2)
	var home := Button.new()
	home.text = "回家"
	home.custom_minimum_size = Vector2(72, 34)
	_style_button(home, true)
	home.pressed.connect(func():
		var g := _game()
		if g:
			g.call("overhead_go_home"))
	th.add_child(home)
	var close := Button.new()
	close.text = "关闭"
	close.custom_minimum_size = Vector2(60, 34)
	_style_button(close, false)
	close.pressed.connect(func():
		var g := _game()
		if g:
			g.call("close_overhead"))
	th.add_child(close)
	var bot := PanelContainer.new()
	_style_panel(bot)
	bot.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bot.offset_left = -270
	bot.offset_right = 270
	bot.offset_top = -66
	bot.offset_bottom = -16
	ui.add_child(bot)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 8)
	bot.add_child(bh)
	_overhead_info = Label.new()
	_overhead_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overhead_info.add_theme_font_size_override("font_size", 12)
	_overhead_info.add_theme_color_override("font_color", Color(0.8, 0.84, 0.9))
	bh.add_child(_overhead_info)
	_overhead_clear = Button.new()
	_overhead_clear.text = "清除"
	_overhead_clear.custom_minimum_size = Vector2(56, 32)
	_style_button(_overhead_clear, false)
	_overhead_clear.pressed.connect(func():
		var g := _game()
		if g:
			g.get("map_view").call("set_marker", null))
	bh.add_child(_overhead_clear)
	_overhead_go = Button.new()
	_overhead_go.text = "传送"
	_overhead_go.custom_minimum_size = Vector2(80, 32)
	_style_button(_overhead_go, true)
	_overhead_go.pressed.connect(func():
		var g := _game()
		if g:
			g.call("overhead_teleport"))
	bh.add_child(_overhead_go)
	_build_map_sidebar(ui)
	return ui


func _build_map_sidebar(ui: Control) -> void:
	_map_sidebar = Control.new()
	_map_sidebar.name = "MapSidebar"
	_map_sidebar.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_map_sidebar.offset_left = 0
	_map_sidebar.offset_right = 280
	_map_sidebar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_map_sidebar)
	_map_sidebar_panel = PanelContainer.new()
	_map_sidebar_panel.name = "MapSidebarPanel"
	_style_panel(_map_sidebar_panel)
	_map_sidebar_panel.visible = false
	_map_sidebar_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_sidebar_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_map_sidebar_panel.offset_left = 8
	_map_sidebar_panel.offset_right = 258
	_map_sidebar_panel.offset_top = 88
	_map_sidebar_panel.offset_bottom = -80
	_map_sidebar.add_child(_map_sidebar_panel)
	var sc := ScrollContainer.new()
	style_menu_scroll(sc, _map_sidebar_panel)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_sidebar_panel.add_child(sc)
	_map_sidebar_list = VBoxContainer.new()
	_map_sidebar_list.name = "MapSidebarList"
	_map_sidebar_list.add_theme_constant_override("separation", 4)
	_map_sidebar_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_content(sc, _map_sidebar_list)
	_map_sidebar_arrow = Button.new()
	_map_sidebar_arrow.name = "MapSidebarArrow"
	_map_sidebar_arrow.text = ">"
	_map_sidebar_arrow.focus_mode = Control.FOCUS_NONE
	_map_sidebar_arrow.custom_minimum_size = Vector2(28, 72)
	_style_button(_map_sidebar_arrow, true)
	_map_sidebar_arrow.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_map_sidebar_arrow.grow_vertical = Control.GROW_DIRECTION_BOTH
	_map_sidebar_arrow.offset_left = 0
	_map_sidebar_arrow.offset_right = 28
	_map_sidebar_arrow.offset_top = -36
	_map_sidebar_arrow.offset_bottom = 36
	_map_sidebar_arrow.pressed.connect(toggle_map_sidebar)
	_map_sidebar.add_child(_map_sidebar_arrow)
	_set_map_sidebar_open(false)


func is_map_sidebar_open() -> bool:
	return _map_sidebar_open


func toggle_map_sidebar() -> void:
	_set_map_sidebar_open(not _map_sidebar_open)


func _set_map_sidebar_open(on: bool) -> void:
	_map_sidebar_open = on
	if _map_sidebar_panel:
		_map_sidebar_panel.visible = on
	if _map_sidebar_arrow:
		_map_sidebar_arrow.text = "<" if on else ">"
		# 收起时贴在左缘；展开时贴在侧栏右沿。
		if on:
			_map_sidebar_arrow.offset_left = 258
			_map_sidebar_arrow.offset_right = 286
		else:
			_map_sidebar_arrow.offset_left = 0
			_map_sidebar_arrow.offset_right = 28


func _rebuild_map_sidebar() -> void:
	if _map_sidebar_list == null:
		return
	for c in _map_sidebar_list.get_children():
		c.queue_free()
	var title := Label.new()
	title.text = "传送点"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	_map_sidebar_list.add_child(title)
	var g := _game()
	if g == null:
		return
	var cur := str(g.get("current_map"))
	for m in g.call("get_maps"):
		var l := Label.new()
		l.text = str(m["label"]) + ("  ← 当前" if str(m["id"]) == cur else "")
		l.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_map_sidebar_list.add_child(l)
		var grid := GridContainer.new()
		grid.columns = 1
		grid.add_theme_constant_override("v_separation", 4)
		_map_sidebar_list.add_child(grid)
		var spawns: Array = m["spawns"]
		for i in spawns.size():
			var b := Button.new()
			b.text = str(spawns[i]["label"])
			b.custom_minimum_size = Vector2(200, 32)
			b.add_theme_font_size_override("font_size", 13)
			b.focus_mode = Control.FOCUS_NONE
			_style_button(b, false)
			b.pressed.connect(_on_map_spawn.bind(str(m["id"]), i))
			grid.add_child(b)


## game_root 调用：俯视地图开 / 关
func set_overhead(on: bool) -> void:
	if _overhead_ui == null:
		return
	_overhead_ui.visible = on
	for c in [_btn_settings, _btn_map, _btn_vehicle, _btn_xray, _btn_camera, _btn_interact, _status]:
		if c:
			c.visible = not on
	if _btn_weapon:
		_btn_weapon.visible = false
	if on:
		_close_all_panels()
		_set_map_sidebar_open(false)
		_rebuild_map_sidebar()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var g := _game()
		if g:
			var mv: Node = g.get("map_view")
			if not mv.is_connected("marker_changed", _on_overhead_marker):
				mv.connect("marker_changed", _on_overhead_marker)
		_on_overhead_marker(null)
	_refresh_map_actions()
	_refresh_player_hp()
	_refresh_vehicle_touch()
	if _touch:
		_touch.queue_redraw()


func _refresh_map_actions() -> void:
	if _btn_vagina_enter and _btn_surgery_enter:
		_refresh_surgery_ui()
		_refresh_vagina_ui()
		_refresh_possess_aim(0.)


func _on_overhead_marker(m: Variant) -> void:
	var g := _game()
	var h := 120.0
	if g:
		h = float(g.get("map_view").get("height"))
	if _overhead_info:
		if m == null:
			_overhead_info.text = "点击地面选择传送点 · 高度 %dm" % int(round(h))
		else:
			var p: Vector3 = m
			_overhead_info.text = "选点 %.1f , %.1f · 高度 %dm" % [p.x, p.z, int(round(h))]
	if _overhead_clear:
		_overhead_clear.visible = m != null
	if _overhead_go:
		_overhead_go.disabled = m == null



func setup_vehicles(vs: Node) -> void:
	_vehicle_system = vs
	if vs and vs.has_signal("proximity_changed") and not vs.is_connected("proximity_changed", _on_vehicle_proximity):
		vs.connect("proximity_changed", _on_vehicle_proximity)
	if vs and vs.has_signal("occupancy_changed") and not vs.is_connected("occupancy_changed", _on_vehicle_occupancy):
		vs.connect("occupancy_changed", _on_vehicle_occupancy)
	_refresh_vehicle_touch()


func _build_vehicle_panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "VehiclePanel"
	p.visible = false
	p.custom_minimum_size = Vector2(260, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.1, 0.92)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	p.add_child(col)
	var title := Label.new()
	title.text = "载具"
	title.add_theme_font_size_override("font_size", 16)
	col.add_child(title)
	var body := col
	col = _menu_group(body, "生成载具与道具")
	var hint := Label.new()
	hint.text = "在准星 / 指针指向的地面生成。PC 靠近按 F 上下车；手机用屏幕按钮。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.78, 0.82, 0.9))
	col.add_child(hint)
	for item in [["跑车", "car"], ["战斗机", "plane"], ["检查床", "exam_bed"], ["内窥镜显示器", "endo_monitor"]]:
		var b := Button.new()
		b.text = "生成%s" % item[0]
		b.custom_minimum_size = Vector2(0, 36)
		b.focus_mode = Control.FOCUS_NONE
		_style_button(b, false)
		b.pressed.connect(_on_spawn_vehicle.bind(item[1]))
		col.add_child(b)
	var categories := {}
	for entry in preload("res://scripts/vehicles/fleet_catalog.gd").load_entries():
		if not categories.has(entry.menu_category):
			categories[entry.menu_category] = _menu_group(col, entry.menu_category)
		var button := Button.new()
		button.text = "生成%s" % preload("res://scripts/vehicles/fleet_catalog.gd").MENU_LABELS[entry.id]
		button.custom_minimum_size.y = 36
		button.focus_mode = Control.FOCUS_NONE
		_style_button(button, false)
		button.pressed.connect(_on_spawn_vehicle.bind(entry.id))
		categories[entry.menu_category].add_child(button)
	var ships := _menu_group(col, "船舶")
	for id in preload("res://scripts/vehicles/ship_catalog.gd").MENU_LABELS:
		var button := Button.new()
		button.text = "生成%s" % preload("res://scripts/vehicles/ship_catalog.gd").MENU_LABELS[id]
		button.custom_minimum_size.y = 36
		button.focus_mode = Control.FOCUS_NONE
		_style_button(button, false)
		button.pressed.connect(_on_spawn_vehicle.bind(id))
		ships.add_child(button)
	col = _menu_group(body, "清理与重置")
	var clr := Button.new()
	clr.text = "清除生成的载具"
	clr.custom_minimum_size = Vector2(0, 36)
	clr.focus_mode = Control.FOCUS_NONE
	_style_button(clr, false)
	clr.pressed.connect(func():
		if _vehicle_system:
			_vehicle_system.call("clear_spawned")
	)
	col.add_child(clr)
	var rst := Button.new()
	rst.text = "重置默认载具"
	rst.custom_minimum_size = Vector2(0, 36)
	rst.focus_mode = Control.FOCUS_NONE
	_style_button(rst, false)
	rst.pressed.connect(func():
		if _vehicle_system:
			_vehicle_system.call("reset_defaults")
	)
	col.add_child(rst)
	var note := Label.new()
	note.text = "「清除生成的载具」只删菜单生成的，不拆跑道默认飞机和家里的检查床。"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.65, 0.68, 0.72, 0.85))
	col.add_child(note)
	_core_group(body, "载具物理与动力", "vehicle")
	_core_group(body, "道具生成与使用", "props")
	_core_group(body, "船舶", "vehicle_ship")
	_core_group(body, "车队生成与驾驶", "vehicle_fleet")
	_core_group(body, "跑车制动、转向与乘坐", "vehicle_car")
	_core_group(body, "战机操纵与悬挂", "vehicle_plane")
	_core_group(body, "载具镜头", "vehicle_camera")
	var flight := _menu_group(body, "飞行控制")
	_flight_group = flight.get_parent()
	# 仅手机 / 触屏：飞机控制滑块 / 摇杆 / 按键。默认滑块。
	_flight_mode_row = VBoxContainer.new()
	_flight_mode_row.add_theme_constant_override("separation", 4)
	var fm_l := Label.new()
	fm_l.text = "飞机控制（仅手机）"
	fm_l.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_flight_mode_row.add_child(fm_l)
	_flight_mode_option = OptionButton.new()
	_flight_mode_option.add_item("滑块", 0)
	_flight_mode_option.add_item("摇杆", 1)
	_flight_mode_option.add_item("按键", 2)
	_flight_mode_option.item_selected.connect(_on_flight_mode_selected)
	_flight_mode_row.add_child(_flight_mode_option)
	flight.add_child(_flight_mode_row)
	return p


func _build_vehicle_touch(root: Control) -> void:
	_btn_enter_exit = _veh_btn("上载具", Vector2(108, 48), 16)
	_btn_enter_exit.visible = false
	_btn_enter_exit.pressed.connect(_on_enter_exit_pressed)
	root.add_child(_btn_enter_exit)
	_btn_climb_ship = _veh_btn("爬上甲板", Vector2(108, 48), 16)
	_btn_climb_ship.hide()
	_btn_climb_ship.pressed.connect(func(): _vehicle_system.try_enter(true))
	root.add_child(_btn_climb_ship)

	_btn_place_clone = _veh_btn("放置分身", Vector2(108, 48), 16)
	_btn_place_clone.visible = false
	_btn_place_clone.pressed.connect(_on_place_clone_on_bed)
	root.add_child(_btn_place_clone)

	_btn_observe = _veh_btn("观察", Vector2(80, 32), 14)
	_btn_observe.visible = false
	_btn_observe.pressed.connect(func():
		if _vehicle_system and _vehicle_system.has_method("toggle_observe_mode"):
			_vehicle_system.call("toggle_observe_mode")
		_refresh_vehicle_touch()
	)
	root.add_child(_btn_observe)

	_btn_vehicle_cam = _veh_btn("切换·第一人称", Vector2(128, 40), 14)
	_btn_vehicle_cam.visible = false
	_btn_vehicle_cam.pressed.connect(func():
		if _vehicle_system and _vehicle_system.has_method("toggle_vehicle_cam"):
			_vehicle_system.call("toggle_vehicle_cam")
		_refresh_vehicle_touch()
	)
	root.add_child(_btn_vehicle_cam)

	for id in TouchLayout.CAR_OFFSETS:
		var button := _veh_btn(TouchLayout.IDS[id], TouchLayout.CAR_SIZE, 15 if id == "brake" else 16)
		_car_buttons[id] = button
		_hold_btn(button, "touch_car_" + id)
		root.add_child(button)
	_btn_car_accel = _car_buttons.accel
	_btn_car_brake = _car_buttons.brake
	_btn_car_drift = _car_buttons.drift
	_btn_car_nitro = _car_buttons.nitro

	_btn_thrust_up = _veh_btn("加速", Vector2(88, 48), 15)
	_btn_thrust_down = _veh_btn("减速", Vector2(88, 48), 15)
	_btn_yaw_l = _veh_btn("Q 偏航", Vector2(64, 40), 13)
	_btn_yaw_r = _veh_btn("E 偏航", Vector2(64, 40), 13)
	_hold_btn(_btn_thrust_up, "touch_thrust_up")
	_hold_btn(_btn_thrust_down, "touch_thrust_down")
	_btn_yaw_l.button_down.connect(func(): _set_vs("touch_yaw", -1.0))
	_btn_yaw_l.button_up.connect(func(): _set_vs("touch_yaw", 0.0))
	_btn_yaw_r.button_down.connect(func(): _set_vs("touch_yaw", 1.0))
	_btn_yaw_r.button_up.connect(func(): _set_vs("touch_yaw", 0.0))
	_btn_gear = _veh_btn("起落架", Vector2(88, 40), 14)
	_btn_gear.pressed.connect(func():
		if _vehicle_system and _vehicle_system.has_method("toggle_occupied_gear"):
			_vehicle_system.call("toggle_occupied_gear")
		_refresh_vehicle_touch()
	)
	for b in [_btn_thrust_up, _btn_thrust_down, _btn_yaw_l, _btn_yaw_r, _btn_gear]:
		root.add_child(b)

	_thrust_lever = Control.new()
	_thrust_lever.name = "ThrustLever"
	_thrust_lever.custom_minimum_size = Vector2(40, 180)
	_thrust_lever.visible = false
	_thrust_lever.gui_input.connect(_on_thrust_lever_gui)
	var track := ColorRect.new()
	track.color = Color(0.12, 0.13, 0.16, 0.85)
	track.set_anchors_preset(Control.PRESET_FULL_RECT)
	_thrust_lever.add_child(track)
	_thrust_fill = ColorRect.new()
	_thrust_fill.color = Color(0.35, 0.75, 0.95, 0.9)
	_thrust_fill.position = Vector2(6, 6)
	_thrust_fill.size = Vector2(28, 0)
	_thrust_lever.add_child(_thrust_fill)
	_thrust_ab = ColorRect.new()
	_thrust_ab.color = Color(1.0, 0.45, 0.15, 0.35)
	_thrust_ab.position = Vector2(4, 6)
	_thrust_ab.size = Vector2(32, 34)
	_thrust_lever.add_child(_thrust_ab)
	_thrust_lever.move_child(_thrust_ab, 1)
	_thrust_label = Label.new()
	_thrust_label.text = "油门"
	_thrust_label.position = Vector2(-2, 182)
	_thrust_label.add_theme_font_size_override("font_size", 11)
	_thrust_lever.add_child(_thrust_label)
	root.add_child(_thrust_lever)

	_thrust_bar = Control.new()
	_thrust_bar.name = "ThrustBar"
	# 0.2.31: thinner bar, no gray panel (same treatment as the weapon HUD cards).
	_thrust_bar.custom_minimum_size = Vector2(28, 150)
	_thrust_bar.visible = false
	_thrust_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	# No gray Track / panel: the fill itself is the only bar.
	var bar_bg := ColorRect.new()
	bar_bg.name = "Track"
	bar_bg.color = Color(0, 0, 0, 0)
	bar_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thrust_bar.add_child(bar_bg)
	var bar_mil := ColorRect.new()
	bar_mil.name = "MilitaryMark"
	bar_mil.color = Color(1, 1, 1, 0.45)
	bar_mil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thrust_bar.add_child(bar_mil)
	_thrust_bar_fill = ColorRect.new()
	_thrust_bar_fill.name = "Fill"
	_thrust_bar_fill.color = Color(0.35, 0.75, 0.95, 0.95)
	_thrust_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thrust_bar.add_child(_thrust_bar_fill)
	_thrust_bar_pct = Label.new()
	_thrust_bar_pct.name = "Percent"
	_thrust_bar_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_thrust_bar_pct.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_thrust_bar_pct.add_theme_font_size_override("font_size", 12)
	_thrust_bar_pct.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98, 0.95))
	_thrust_bar_pct.text = "0%"
	_thrust_bar_pct.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thrust_bar.add_child(_thrust_bar_pct)
	_thrust_bar_tag = Label.new()
	_thrust_bar_tag.name = "Tag"
	_thrust_bar_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_thrust_bar_tag.add_theme_font_size_override("font_size", 11)
	_thrust_bar_tag.add_theme_color_override("font_color", Color(0.8, 0.82, 0.86, 0.9))
	_thrust_bar_tag.text = "推力"
	_thrust_bar_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thrust_bar.add_child(_thrust_bar_tag)
	root.add_child(_thrust_bar)

	_plane_throttle_box = Control.new()
	_plane_throttle_box.name = "PlaneThrottle"
	_plane_throttle_box.visible = false
	_plane_throttle = VSlider.new()
	_plane_throttle.min_value = 0.0
	_plane_throttle.max_value = 1.0
	_plane_throttle.step = 0.01
	_plane_throttle.visible = false
	_plane_throttle_box.add_child(_plane_throttle)
	root.add_child(_plane_throttle_box)


func _veh_btn(text: String, min_size: Vector2, font: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.size = min_size
	b.add_theme_font_size_override("font_size", font)
	_style_button(b, true)
	b.focus_mode = Control.FOCUS_NONE
	b.visible = false
	# 点按抬起才触发，避免被误当成「必须长按」。尺寸必须显式设定，
	# 否则挂在非容器根下时 size 可能是 0，点不中。
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	return b


func _hold_btn(b: Button, prop: String) -> void:
	b.button_down.connect(func(): _set_vs(prop, true))
	b.button_up.connect(func(): _set_vs(prop, false))


func _set_vs(prop: String, value: Variant) -> void:
	if _vehicle_system:
		_vehicle_system.set(prop, value)


func _on_thrust_lever_gui(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventMouseMotion or event is InputEventScreenDrag:
		var pressed := false
		var pos := Vector2.ZERO
		if event is InputEventMouseButton:
			pressed = (event as InputEventMouseButton).pressed or (event as InputEventMouseButton).button_mask != 0
			pos = (event as InputEventMouseButton).position
		elif event is InputEventMouseMotion:
			pressed = (event as InputEventMouseMotion).button_mask != 0
			pos = (event as InputEventMouseMotion).position
		elif event is InputEventScreenTouch:
			pressed = (event as InputEventScreenTouch).pressed
			pos = (event as InputEventScreenTouch).position
		elif event is InputEventScreenDrag:
			pressed = true
			pos = (event as InputEventScreenDrag).position
		if not pressed:
			return
		var h := maxf(_thrust_lever.size.y - 12.0, 1.0)
		var u := clampf(1.0 - (pos.y - 6.0) / h, 0.0, 1.0)
		_set_vs("touch_throttle", u)
		_update_thrust_lever(u)


func _update_thrust_lever(thrust: float) -> void:
	if _thrust_fill == null or _thrust_lever == null:
		return
	var h := maxf(_thrust_lever.size.y - 12.0, 1.0)
	if _thrust_ab:
		_thrust_ab.position = Vector2(4, 6)
		_thrust_ab.size = Vector2(32, h * 0.2)
	var fill := clampf(thrust, 0.0, 1.0) * h
	_thrust_fill.size = Vector2(28, fill)
	_thrust_fill.position = Vector2(6, 6 + h - fill)
	_thrust_fill.color = Color(1.0, 0.45, 0.15, 0.95) if thrust >= 0.8 else Color(0.35, 0.75, 0.95, 0.9)
	if _thrust_label:
		_thrust_label.text = "加力" if thrust >= 0.8 else "油门"



func _update_thrust_bar(thrust: float) -> void:
	## Display plane.thrust 0..1 as 0–100%. Military/dry is 80%; the last
	## 20% is afterburner and is drawn in orange with a 「加力」 tag.
	if _thrust_bar == null or _thrust_bar_fill == null:
		return
	var u := clampf(thrust, 0.0, 1.0)
	var pct := int(round(u * 100.0))
	var ab := u >= 0.8
	var pad := 4.0
	# Keep the colored fill itself thin (~8 px) inside the control.
	var bar_w := 8.0
	var inner := Vector2(bar_w, maxf(_thrust_bar.size.y - pad * 2.0 - 28.0, 8.0))
	var track_pos := Vector2(maxf((_thrust_bar.size.x - bar_w) * 0.5, 0.0), pad + 16.0)
	var fill_h := inner.y * u
	_thrust_bar_fill.size = Vector2(inner.x, fill_h)
	_thrust_bar_fill.position = Vector2(track_pos.x, track_pos.y + inner.y - fill_h)
	_thrust_bar_fill.color = Color(1.0, 0.45, 0.15, 0.95) if ab else Color(0.35, 0.75, 0.95, 0.95)
	var mil := _thrust_bar.get_node_or_null("MilitaryMark") as ColorRect
	if mil:
		# Tick at 80% (military) so afterburner is visually past that line.
		var mil_y := track_pos.y + inner.y * (1.0 - 0.8)
		mil.position = Vector2(track_pos.x - 1.0, mil_y)
		mil.size = Vector2(inner.x + 2.0, 2.0)
	if _thrust_bar_pct:
		_thrust_bar_pct.text = "%d%%" % pct
		_thrust_bar_pct.position = Vector2(0.0, track_pos.y + inner.y * 0.5 - 12.0)
		_thrust_bar_pct.size = Vector2(_thrust_bar.size.x, 24.0)
		_thrust_bar_pct.add_theme_color_override("font_color", Color(1.0, 0.85, 0.55, 0.98) if ab else Color(0.95, 0.96, 0.98, 0.95))
	if _thrust_bar_tag:
		_thrust_bar_tag.text = "加力" if ab else "推力"
		_thrust_bar_tag.position = Vector2(0.0, 2.0)
		_thrust_bar_tag.size = Vector2(_thrust_bar.size.x, 16.0)
		_thrust_bar_tag.add_theme_color_override("font_color", Color(1.0, 0.55, 0.25, 0.95) if ab else Color(0.8, 0.82, 0.86, 0.9))

func _on_spawn_vehicle(kind: String) -> void:
	if _vehicle_system and _vehicle_system.has_method("spawn_at_aim"):
		_vehicle_system.call("spawn_at_aim", kind)
	_close_all_panels()


func _on_vehicle_proximity(_v: Node, _occ: bool) -> void:
	_refresh_vehicle_touch()


func _on_vehicle_occupancy(_v: Node) -> void:
	_refresh_vehicle_touch()
	_refresh_surgery_ui()
	sync()


func _refresh_vehicle_touch() -> void:
	var vs := _vehicle_system
	var occ = vs.get("occupied") if vs else null
	var near = vs.get("nearest") if vs else null
	var kind := str(vs.call("kind_of", occ if occ else near)) if vs and (occ or near) and vs.has_method("kind_of") else ""
	var v := get_viewport().get_visible_rect().size
	var show_vehicle_chrome := not is_surgery_active() and not is_vagina_active() and not is_endoscope_active()
	var show_enter := show_vehicle_chrome and (occ != null or near != null)
	# Exit + gear sit on the same top-right row, gear to the RIGHT of exit,
	# no overlap. Leave room under the chrome bar.
	var right := v.x - _safe.z - 16.0
	var enter_sz := Vector2(108, 48)
	var gear_sz := Vector2(100, 48)
	var pair_gap := 8.0
	var gear_x := right - gear_sz.x
	var pair_y := _safe.y + 72.0
	# When the gear button is shown, slide exit left so gear sits on its right.
	# Otherwise exit stays on the right edge.
	var show_gear_row := (occ != null and kind == "plane" and touch_ui)
	var enter_x := (right - enter_sz.x - pair_gap - gear_sz.x) if show_gear_row else (right - enter_sz.x)
	if _btn_enter_exit:
		_btn_enter_exit.visible = show_enter and not (_touch and bool(_touch.get("layout_edit"))) and not is_map_open()
		_btn_enter_exit.disabled = false
		var clone_patient = vs.call("exam_bed_with_clone", near if near else occ) if vs and vs.has_method("exam_bed_with_clone") else null
		if occ:
			_btn_enter_exit.text = "离开检查床" if kind == "exam_bed" else "离开载具"
		elif near and kind == "exam_bed" and clone_patient:
			_btn_enter_exit.text = "开始手术"
		elif near and kind == "traffic":
			_btn_enter_exit.text = "抢车"
		elif near and kind == "endo_monitor":
			_btn_enter_exit.text = "打开内窥镜"   # t149u：显示器不能乘坐，按下 = 进内窥镜 / 选插入位置
		elif near:
			_btn_enter_exit.text = "上检查床" if kind == "exam_bed" else "上载具"
		_place_layout_btn(_btn_enter_exit, "enter", Vector2(enter_x, pair_y), enter_sz)
		_btn_climb_ship.visible = _btn_enter_exit.visible and vs and vs.can_climb_ship()
		if _btn_climb_ship.visible:
			_btn_enter_exit.text = "接管驾驶"
			_btn_climb_ship.position = _btn_enter_exit.position + Vector2.DOWN * 56.
	if _btn_place_clone:
		var show_place := false
		if vs and vs.has_method("can_place_clone_on_bed"):
			show_place = (occ == null) and near != null and bool(vs.call("can_place_clone_on_bed", near))
		show_place = show_vehicle_chrome and show_place and not (_touch and bool(_touch.get("layout_edit"))) and not is_map_open()
		_btn_place_clone.visible = show_place
		_btn_place_clone.disabled = false
		if show_place:
			_place_layout_btn(_btn_place_clone, "place_clone", Vector2(enter_x - enter_sz.x - 8.0, pair_y), enter_sz)
	var in_drive := occ != null and kind in ["car", "plane", "ship"]
	var editing := _touch != null and bool(_touch.get("layout_edit"))
	# 观察 sits at the TOP, immediately left of 透视.
	if _btn_observe:
		# 「观察」只给手机用。电脑按住右键即可环绕，不显示此按钮。
		_btn_observe.visible = in_drive and touch_ui and not editing and not is_map_open()
		if in_drive and vs:
			var orbit := str(vs.get("vehicle_look_mode")) == "orbit"
			_btn_observe.text = "观察·开" if orbit else "观察"
			_style_button(_btn_observe, orbit)
		# Match the 透视 button size and sit immediately to its left, no overlap.
		var obs_sz := Vector2(80, 32)
		var obs_pos := Vector2(v.x - _safe.z - 16.0 - obs_sz.x, _safe.y + 16.0)
		if _btn_xray:
			var xr := _btn_xray.get_global_rect()
			if xr.size.x > 8.0 and xr.size.y > 8.0:
				obs_sz = xr.size
			# root-local: root is typically at (0,0)
			obs_pos = Vector2(xr.position.x - 8.0 - obs_sz.x, xr.position.y)
		_place_layout_btn(_btn_observe, "observe", obs_pos, obs_sz)
	# Top 1st/3rd view-switch, restored in vehicles (in addition to 观察).
	if _btn_vehicle_cam:
		_btn_vehicle_cam.visible = in_drive and not editing and not is_map_open()
		if in_drive and vs:
			var first := str(vs.get("vehicle_cam")) == "first"
			_btn_vehicle_cam.text = "切换·第三人称" if first else "切换·第一人称"
			_style_button(_btn_vehicle_cam, first)
		_place_layout_btn(_btn_vehicle_cam, "vcam", Vector2(v.x * 0.5 - 64.0, _safe.y + 8.0), Vector2(128, 40))
	var show_car := touch_ui and occ != null and kind in ["car", "ship"] and not editing and not is_map_open()
	for id in _car_buttons:
		var button: Button = _car_buttons[id]
		button.visible = show_car and (kind == "car" or id in ["accel", "brake"])
		if id == "brake":
			button.text = "制动" if kind == "ship" else TouchLayout.IDS[id]
		_place_layout_btn(button, id, Vector2(right, v.y - _safe.w) + TouchLayout.CAR_OFFSETS[id], TouchLayout.CAR_SIZE)
		if vs and not button.visible:
			vs.set("touch_car_" + id, false)
	var show_plane := occ != null and kind == "plane"
	var stick_mode := _is_flight_stick_mode()
	var slider_mode := _is_flight_slider_mode()
	var show_plane_btns := touch_ui and show_plane and not editing and not is_map_open() and not stick_mode and not slider_mode
	var show_slider_accels := touch_ui and show_plane and not editing and not is_map_open() and slider_mode
	var show_gear := touch_ui and show_plane and not editing and not is_map_open()
	var by := v.y - _safe.w
	# Interactive thrust lever is only for 按键模式. The read-only percentage
	# bar (thrust_bar) is shown in every flight mode and on PC.
	if _thrust_lever:
		_thrust_lever.visible = show_plane and not editing and not is_map_open() and show_plane_btns
		_place_layout_btn(_thrust_lever, "thrust", Vector2(right - 88.0 - 12.0 - 40.0, by - 200.0), Vector2(40, 180))
		if _thrust_lever.visible and occ:
			var thl = occ.get("thrust")
			if thl != null:
				_update_thrust_lever(float(thl))
	if _thrust_bar:
		var show_bar := show_plane and not editing and not is_map_open()
		_thrust_bar.visible = show_bar
		var bar_sz := Vector2(48, 150)
		var bar_pos := Vector2(right - 16.0 - bar_sz.x, by - 200.0)
		if _touch and _touch.has_method("_default_item"):
			var it: Dictionary = _touch.call("_default_item", "thrust_bar")
			bar_sz = it["size"]
			bar_pos = it["center"] - bar_sz * 0.5
		_place_layout_btn(_thrust_bar, "thrust_bar", bar_pos, bar_sz)
		if show_bar and occ:
			var thb = occ.get("thrust")
			if thb != null:
				_update_thrust_bar(float(thb))
	# Accel / decel: 按键模式 keeps the four-button cluster; 滑块 mode places
	# them immediately above / below the yaw slider via _default_item.
	var up_pos := Vector2(right - 88.0, by - 200.0)
	var dn_pos := Vector2(right - 88.0, by - 146.0)
	if _touch and _touch.has_method("_default_item"):
		var itu: Dictionary = _touch.call("_default_item", "thrust_up")
		var itd: Dictionary = _touch.call("_default_item", "thrust_down")
		up_pos = itu["center"] - itu["size"] * 0.5
		dn_pos = itd["center"] - itd["size"] * 0.5
	if _btn_thrust_up:
		_btn_thrust_up.visible = show_plane_btns or show_slider_accels
		_place_layout_btn(_btn_thrust_up, "thrust_up", up_pos, Vector2(88, 48))
	if _btn_thrust_down:
		_btn_thrust_down.visible = show_plane_btns or show_slider_accels
		_place_layout_btn(_btn_thrust_down, "thrust_down", dn_pos, Vector2(88, 48))
	if _btn_yaw_l:
		_btn_yaw_l.visible = show_plane_btns
		_place_layout_btn(_btn_yaw_l, "yaw_l", Vector2(right - 132.0, by - 250.0), Vector2(64, 40))
	if _btn_yaw_r:
		_btn_yaw_r.visible = show_plane_btns
		_place_layout_btn(_btn_yaw_r, "yaw_r", Vector2(right - 64.0, by - 250.0), Vector2(64, 40))
	if _btn_gear:
		# Gear is to the RIGHT of the exit button (same row), not overlapping.
		# Visible in all mobile flight modes (滑块 / 摇杆 / 按键).
		_btn_gear.visible = show_gear
		_place_layout_btn(_btn_gear, "gear", Vector2(gear_x, pair_y), gear_sz)
		if show_gear and occ:
			var g = occ.get("gear")
			var gw = occ.get("gear_want")
			var down := float(gw if gw != null else (g if g != null else 1.0)) > 0.5
			_btn_gear.text = "收起落架" if down else "放下起落架"
	if _plane_throttle_box:
		_plane_throttle_box.visible = false
	if vs and not show_plane:
		vs.set("touch_throttle", -1.0)
		vs.set("touch_thrust_up", false)
		vs.set("touch_thrust_down", false)
		vs.set("touch_yaw", 0.0)
		vs.set("touch_flight_stick", Vector2.ZERO)
	elif vs and stick_mode:
		# Stick covers accel / decel; do not leave leftover button flags on.
		vs.set("touch_thrust_up", false)
		vs.set("touch_thrust_down", false)


func driving_button_at(point: Vector2) -> String:
	for id in _car_buttons:
		var button: Button = _car_buttons[id]
		if button.is_visible_in_tree() and button.get_global_rect().has_point(point):
			return id
	return ""


func _make_chrome_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(80, 32)
	b.add_theme_font_size_override("font_size", 15)
	_style_button(b, false)
	return b


func _style_panel(p: PanelContainer) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.88)
	sb.corner_radius_top_left = 10
	sb.corner_radius_top_right = 10
	sb.corner_radius_bottom_left = 10
	sb.corner_radius_bottom_right = 10
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(1, 1, 1, 0.12)
	p.add_theme_stylebox_override("panel", sb)


## 0.3.8：按钮样式只在状态变化时改写。每次 add_theme_*_override 都会让整个 HUD 重新计算主题 / 布局（实测约 38ms），
## 手术切割预览每次拖动都会刷新工具栏 5 个按钮，这就是预览卡顿的主要来源。
func _style_button(b: Button, active: bool) -> void:
	if b == null:
		return
	if b.has_meta("_styled_active") and bool(b.get_meta("_styled_active")) == active:
		return
	b.set_meta("_styled_active", active)
	var sb := StyleBoxFlat.new()
	if active:
		sb.bg_color = Color(0.28, 0.48, 0.78, 0.95)
	else:
		sb.bg_color = Color(0.14, 0.16, 0.2, 0.92)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	b.add_theme_stylebox_override("normal", sb)
	var sb_h := sb.duplicate() as StyleBoxFlat
	sb_h.bg_color = Color(0.22, 0.36, 0.58, 0.95)
	b.add_theme_stylebox_override("hover", sb_h)
	b.add_theme_stylebox_override("pressed", sb_h)
	b.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))


var _time_controls := []


func _hm(minutes: int) -> String:
	return "%02d:%02d" % [int(minutes/60.),minutes%60]


func _sync_time():
	if not _settings():
		return
	if _weather_status and _weather_status.is_visible_in_tree():
		var weather = _settings().clock.weather
		_weather_status.text = weather.status()
		_weather_auto.set_pressed_no_signal(weather.automatic)
		for i in _weather_rows.size():
			var row: Array = _weather_rows[i]
			if row[0].is_visible_in_tree() and not row[0].get_meta("dragging"):
				row[0].set_value_no_signal(weather.sample[i])
				row[1].text = "%.2f" % weather.sample[i]
	for entry in _time_controls:
		var slider: HSlider = entry[0]
		if not slider.is_visible_in_tree() or slider.get_meta("dragging"):
			continue
		var clock = _settings().clock
		var time: bool = entry[2]
		var v := floorf(clock.seconds/60.) if time else float(clock.speed)
		slider.set_value_no_signal(v)
		entry[1].text = _hm(int(v)) if time else "%.1f×" % v


func _clock_control(box: Control, time: bool):
	var controls := _slider_row(box,"时刻" if time else "时间倍率",0,1440 if time else 60,1 if time else .1,0,Callable(), "time_of_day" if time else "time_speed")
	var slider: HSlider = controls[0]
	var label: Label = controls[1]
	slider.name = "TimeOfDay" if time else "TimeSpeed"
	slider.set_meta("dragging",false)
	_time_controls.append([slider,label,time])
	var apply := func(v: float):
		var clock = _settings().clock
		if time:
			clock.seek(int(v))
		else:
			clock.set_speed(v)
		_sync_time()
	slider.drag_started.connect(func(): slider.set_meta("dragging",true))
	slider.value_changed.connect(func(v):
		label.text = _hm(int(v)) if time else "%.1f×" % v
		if not slider.get_meta("dragging"):
			apply.call(v))
	slider.drag_ended.connect(func(changed):
		slider.set_meta("dragging",false)
		if changed:
			apply.call(slider.value)
		else:
			_sync_time())
	var row := GridContainer.new()
	row.columns = 2
	box.add_child(row)
	var labels := ["日出","正午","日落","午夜"] if time else ["0×","1×","10×","60×"]
	var values := [360,720,1080,0] if time else [0,1,10,60]
	for i in 4:
		var btn := Button.new()
		btn.text = labels[i]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(apply.bind(values[i]))
		row.add_child(btn)


func _build_time_controls(parent: Control):
	var box := _menu_group(parent, "时间与天气 · 夜景照明")
	var note := Label.new()
	note.text = "室内继续走时，返城可见天色"
	note.add_theme_font_size_override("font_size",13)
	box.add_child(note)
	_clock_control(box,false)
	_clock_control(box,true)
	_weather_box = box
	_core_group(box, "天气效果", "weather")
	_core_group(box, "环境 / 水面", "graphics_ocean")
	_core_group(box, "交通灯光", "traffic_light")
	_core_group(box, "交通声音", "traffic_sound")


var _core_groups := {}
var _core_controls := {}


func _core_group(parent: Control, title: String, group: String) -> void:
	_core_groups[group] = _menu_group(parent, title)


func _build_core_controls(s: Node) -> void:
	for key: String in s.CORE_SETTINGS:
		var definition: Array = s.CORE_SETTINGS[key]
		var parent: Control = _core_groups[definition[0]]
		var value: Variant = s.core_value(key)
		var apply: Callable = s.set_core_value.bind(key)
		var control: Control
		if definition.size() == 3:
			control = _check(parent, definition[1], value, apply)
		else:
			control = _slider_row(parent, definition[1], definition[3], definition[4],
				definition[5], value, apply, key)[0]
		control.set_meta("core_setting", key)
		_core_controls[key] = control
	s.core_setting_changed.connect(_sync_core_control)


func _sync_core_control(key: String) -> void:
	var control: Control = _core_controls[key]
	var settings := _settings()
	_quality_option.select(settings.quality_preset)
	var value: Variant = settings.core_value(key)
	if control is BaseButton:
		control.set_pressed_no_signal(value)
	elif not is_equal_approx(control.value, float(value)):
		# 更新滑条的数字标签。设置写入器会忽略相同值。
		control.value = float(value)


var _weather_box: VBoxContainer
var _weather_status: Label
var _weather_auto: CheckButton
var _weather_rows := []


func _weather_controls(box: Control, clock):
	var weather = clock.weather
	_weather_status = Label.new()
	_weather_status.add_theme_font_size_override("font_size",13)
	box.add_child(_weather_status)
	_weather_auto = CheckButton.new()
	_weather_auto.text = "自动天气"
	box.add_child(_weather_auto)
	_weather_auto.toggled.connect(func(on):
		weather.automatic = on
		clock.checkpoint.emit())
	var instant := CheckBox.new()
	instant.text = "选择时立即应用"
	box.add_child(instant)
	var grid := GridContainer.new()
	grid.columns = 3
	box.add_child(grid)
	for i in 6:
		var button := Button.new()
		button.name = "Weather%d" % i
		button.text = weather.NAMES[i]
		button.add_theme_font_size_override("font_size",14)
		button.pressed.connect(func():
			weather.select(i,instant.button_pressed)
			clock.checkpoint.emit())
		grid.add_child(button)
	var duration := _slider_row(box,"过渡（游戏分钟）",5,90,1,weather.minutes,func(v): weather.minutes = v, "weather_minutes")
	duration[0].drag_ended.connect(func(_changed): clock.checkpoint.emit())
	var flash := CheckButton.new()
	flash.text = "闪电亮光"
	flash.button_pressed = weather.flashes
	flash.toggled.connect(func(on):
		weather.flashes = on
		clock.checkpoint.emit())
	box.add_child(flash)
	var settings := _settings()
	var lights := _check(box,"城市夜灯",settings.city_lights_enabled,settings.set_city_lights_enabled)
	lights.name = "CityLights"
	var brightness := _slider_row(box,"夜景亮度",0,2,.05,settings.night_brightness,settings.set_night_brightness)
	brightness[0].name = "NightBrightness"
	var quality_row := VBoxContainer.new()
	box.add_child(quality_row)
	var caption := Label.new()
	caption.text = "夜景画质"
	quality_row.add_child(caption)
	var quality := OptionButton.new()
	quality.name = "CityLightQuality"
	for title in ["省电", "标准", "高"]:
		quality.add_item(title)
	quality.selected = settings.city_light_quality
	quality.item_selected.connect(settings.set_city_light_quality)
	quality_row.add_child(quality)
	var neon := _check(box,"霓虹光晕",settings.neon_glow_enabled,settings.set_neon_glow_enabled)
	neon.name = "NeonGlow"
	settings.changed.connect(func():
		lights.set_pressed_no_signal(settings.city_lights_enabled)
		neon.set_pressed_no_signal(settings.neon_glow_enabled)
		quality.select(settings.city_light_quality))
	numeric_input.register_control(quality, "夜景画质（0 省电 / 1 标准 / 2 高）",
		func(): return quality.selected,
		func(value: float): settings.set_city_light_quality(roundi(value)),
		func(): return not quality.disabled, caption)
	var advanced := _menu_group(box, "高级天气参数")
	var names := ["云量","密度","云底 m","厚度 m","风向 °","风速 m/s","降水","能见度 m"]
	for i in names.size():
		var bounds: Array = weather.LIMITS[i]
		var row := _slider_row(advanced,names[i],bounds[0],bounds[1],.01 if i in [0,1,6] else 1,weather.sample[i],Callable(), "weather_%d" % i)
		var slider: HSlider = row[0]
		slider.set_meta("dragging",false)
		slider.drag_started.connect(func(): slider.set_meta("dragging",true))
		slider.value_changed.connect(func(v):
			if not slider.get_meta("dragging"):
				weather.override_value(i,v)
				clock.checkpoint.emit())
		slider.drag_ended.connect(func(changed):
			slider.set_meta("dragging",false)
			if changed:
				weather.override_value(i,slider.value)
				clock.checkpoint.emit())
		_weather_rows.append(row)
	var reset := Button.new()
	reset.text = "恢复当前预设"
	reset.pressed.connect(func():
		weather.select(weather.target,true)
		clock.checkpoint.emit())
	advanced.add_child(reset)


var _npc_box: VBoxContainer
var _npc_hint: Label
var _npc_ray: Array = []


func _build_npc_controls(s: Node) -> void:
	var life := _menu_group(_npc_box, "人口与日常行为")
	var police_box := _menu_group(_npc_box, "警察与增援")
	var wanted := _menu_group(_npc_box, "通缉与追捕")
	var senses := _menu_group(_npc_box, "视野与感知")
	var traffic := _menu_group(_npc_box, "交通与避让")
	var spawn := _menu_group(_npc_box, "生成与清除")
	_core_groups["npc_life"] = life
	_core_group(_npc_box, "步态与骨骼", "npc_locomotion")
	_core_group(_npc_box, "围观", "npc_watch")
	_core_group(_npc_box, "招募与路人同伴", "npc_recruitment")
	_core_group(_npc_box, "换装与脱衣", "npc_wardrobe")
	_core_group(life, "听觉、伤势与休息", "npc_reactions")
	_core_groups["npc_police"] = police_box
	_core_groups["npc_wanted"] = wanted
	var heatmap := _check(life, "人物生成热力图", s.npc_heatmap, s.set_npc_heatmap)
	var threats := _check(life, "路人威胁反应（枪声逃跑/举手投降）", s.npc_threats, s.set_npc_threats)
	var crowd := _check(life, "路人碰撞与人群避让", s.npc_crowd, s.set_npc_crowd)
	var decals := _check(life, "弹孔与血迹", s.npc_decals, s.set_npc_decals)
	var police := _check(police_box, "警察系统", s.npc_police, s.set_npc_police)
	var wanted_map := _check(wanted, "通缉圈显示", s.npc_wanted_map, s.set_npc_wanted_map)
	var police_rate := _slider_row(police_box, "警察射速（发/秒）", 1.0, 5.0, 0.1, s.npc_police_rate, s.set_npc_police_rate)
	var police_spread := _slider_row(police_box, "警察散布（°）", 1.0, 12.0, 0.5, s.npc_police_spread, s.set_npc_police_spread)
	var police_delay := _slider_row(police_box, "警察反应延迟（秒）", 0.2, 3.0, 0.1, s.npc_police_delay, s.set_npc_police_delay)
	var police_damage := _slider_row(police_box, "警察单发伤害", 1, 20, 1, s.npc_police_damage, s.set_npc_police_damage)
	var police_reserve := _slider_row(police_box, "警察备弹", 0, 180, 1, s.npc_police_reserve, s.set_npc_police_reserve)
	var police_cap := _slider_row(police_box, "警察数量上限", 1, 12, 1, s.npc_police_cap, s.set_npc_police_cap)
	var police_interval := _slider_row(police_box, "增援刷出间隔（秒）", 3.0, 30.0, 0.5, s.npc_police_interval, s.set_npc_police_interval)
	var wanted_radius := _slider_row(wanted, "通缉圈半径（米）", 20, 150, 1, s.npc_wanted_radius, s.set_npc_wanted_radius)
	var wanted_cooldown := _slider_row(wanted, "离开后冷却（秒）", 3.0, 60.0, 0.5, s.npc_wanted_cooldown, s.set_npc_wanted_cooldown)
	var wanted_shrink := _slider_row(wanted, "通缉圈缩小速度（米/秒）", 1.0, 20.0, 0.5, s.npc_wanted_shrink, s.set_npc_wanted_shrink)
	var vision := _check(senses, "路人视野", s.npc_vision, s.set_npc_vision)
	var vision_angle := _slider_row(senses, "视野角度（°）", 30, 120, 1, s.npc_vision_angle, s.set_npc_vision_angle)
	var vision_distance := _slider_row(senses, "视野距离（米）", 10, 60, 1, s.npc_vision_distance, s.set_npc_vision_distance)
	var night_vision := _check(senses, "夜间视野缩短", s.npc_night_vision, s.set_npc_night_vision)
	var night_scale := _slider_row(senses, "夜间视野系数", 0.2, 1.0, 0.05, s.npc_night_vision_scale, s.set_npc_night_vision_scale)
	var awareness := _slider_row(senses, "近距全向感知（米）", 0.0, 8.0, 0.5, s.npc_awareness_radius, s.set_npc_awareness_radius)
	var vehicle_hits := _check(traffic, "载具撞伤路人", s.npc_vehicle_hits, s.set_npc_vehicle_hits)
	var hit_scale := _slider_row(traffic, "载具撞击伤害倍率", 0.1, 3.0, 0.05, s.npc_vehicle_damage_scale, s.set_npc_vehicle_damage_scale)
	var vehicle_dodge := _check(traffic, "路人躲避车辆", s.npc_vehicle_dodge, s.set_npc_vehicle_dodge)
	var dodge_speed := _slider_row(traffic, "躲避触发车速（米/秒）", 1.0, 15.0, 0.5, s.npc_dodge_min_speed, s.set_npc_dodge_min_speed)
	var dodge_time := _slider_row(traffic, "躲避预判时间（秒）", 0.5, 3.0, 0.1, s.npc_dodge_prediction_time, s.set_npc_dodge_prediction_time)
	var damage := _check(life, "路人受伤与布娃娃", s.npc_damage, s.set_npc_damage)
	var auto := _check(life, "自动生成路人", s.npc_auto_spawn, s.set_npc_auto_spawn)
	var row := VBoxContainer.new()
	life.add_child(row)
	var male := SpinBox.new()
	var female := SpinBox.new()
	male.prefix = "男"
	female.prefix = "女"
	for spin in [male, female]:
		spin.max_value = 99
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spin)
		numeric_input.register_range(spin, "人口比例 · " + spin.prefix, "npc_male_ratio" if spin == male else "npc_female_ratio")
		spin.value_changed.connect(func(_value):
			s.set_npc_ratio(int(male.value), int(female.value))
			# 两项不能同时为零。
			spin.set_value_no_signal(s.npc_male_ratio if spin == male else s.npc_female_ratio))
	var cap := _slider_row(life, "自动人口上限", 0, 60, 1, s.npc_population_cap, s.set_npc_population_cap, "npc_population_cap")
	var sync_controls := func():
		heatmap.set_pressed_no_signal(s.npc_heatmap)
		auto.set_pressed_no_signal(s.npc_auto_spawn)
		threats.set_pressed_no_signal(s.npc_threats)
		crowd.set_pressed_no_signal(s.npc_crowd)
		decals.set_pressed_no_signal(s.npc_decals)
		police.set_pressed_no_signal(s.npc_police)
		wanted_map.set_pressed_no_signal(s.npc_wanted_map)
		police_rate[0].set_value_no_signal(s.npc_police_rate)
		police_rate[1].text = str(s.npc_police_rate)
		police_spread[0].set_value_no_signal(s.npc_police_spread)
		police_spread[1].text = str(s.npc_police_spread)
		police_delay[0].set_value_no_signal(s.npc_police_delay)
		police_delay[1].text = str(s.npc_police_delay)
		police_damage[0].set_value_no_signal(s.npc_police_damage)
		police_damage[1].text = str(s.npc_police_damage)
		police_reserve[0].set_value_no_signal(s.npc_police_reserve)
		police_reserve[1].text = str(s.npc_police_reserve)
		police_cap[0].set_value_no_signal(s.npc_police_cap)
		police_cap[1].text = str(s.npc_police_cap)
		police_interval[0].set_value_no_signal(s.npc_police_interval)
		police_interval[1].text = str(s.npc_police_interval)
		wanted_radius[0].set_value_no_signal(s.npc_wanted_radius)
		wanted_radius[1].text = str(s.npc_wanted_radius)
		wanted_cooldown[0].set_value_no_signal(s.npc_wanted_cooldown)
		wanted_cooldown[1].text = str(s.npc_wanted_cooldown)
		wanted_shrink[0].set_value_no_signal(s.npc_wanted_shrink)
		wanted_shrink[1].text = str(s.npc_wanted_shrink)
		vision.set_pressed_no_signal(s.npc_vision)
		vision_angle[0].set_value_no_signal(s.npc_vision_angle)
		vision_angle[1].text = str(s.npc_vision_angle)
		vision_distance[0].set_value_no_signal(s.npc_vision_distance)
		vision_distance[1].text = str(s.npc_vision_distance)
		night_vision.set_pressed_no_signal(s.npc_night_vision)
		vehicle_hits.set_pressed_no_signal(s.npc_vehicle_hits)
		vehicle_dodge.set_pressed_no_signal(s.npc_vehicle_dodge)
		for setting in [[night_scale, s.npc_night_vision_scale], [awareness, s.npc_awareness_radius],
				[hit_scale, s.npc_vehicle_damage_scale], [dodge_speed, s.npc_dodge_min_speed],
				[dodge_time, s.npc_dodge_prediction_time]]:
			setting[0][0].set_value_no_signal(setting[1])
			setting[0][1].text = "%.2f" % setting[1]
		damage.set_pressed_no_signal(s.npc_damage)
		male.set_value_no_signal(s.npc_male_ratio)
		female.set_value_no_signal(s.npc_female_ratio)
		cap[0].set_value_no_signal(s.npc_population_cap)
		cap[1].text = str(s.npc_population_cap)
	s.changed.connect(sync_controls)
	sync_controls.call()
	for sex in ["female", "male"]:
		var button := Button.new()
		button.text = "准星生成随机女性" if sex == "female" else "准星生成随机男性"
		button.pressed.connect(_spawn_npc.bind(sex))
		spawn.add_child(button)
	var clear := Button.new()
	clear.text = "清除全部路人"
	clear.pressed.connect(func():
		get_parent().npc_spawner.clear_all()
		_npc_hint.text = "已清除，自动生成仍开启" if s.npc_auto_spawn else "已清除全部路人")
	spawn.add_child(clear)
	_npc_hint = Label.new()
	_npc_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	spawn.add_child(_npc_hint)


func _npc_center_ray() -> Array:
	if not _player or not _player.has_method("camera_ray"):
		return []
	return _player.camera_ray(get_viewport().get_visible_rect().get_center())


func _spawn_npc(sex: String) -> Dictionary:
	var ray := _npc_ray if not _npc_ray.is_empty() else _npc_center_ray()
	var result := {"ok": false, "reason": "准星未命中地面"}
	if not ray.is_empty():
		var query := PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * 200.0, 1)
		var hit := get_viewport().find_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			result = get_parent().npc_spawner.spawn_manual(sex, hit.position)
	_npc_hint.text = "已生成路人" if result.ok else result.reason
	return result


func _build_settings_panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(260, 0)
	_style_panel(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)

	var title := Label.new()
	title.text = "设置"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	v.add_child(title)

	var body := v
	v = _menu_group(body, "玩家与操作")
	_core_group(v, "地面移动与跳跃", "locomotion")
	_core_group(v, "跑酷", "parkour")
	_core_group(v, "游泳与潜水", "swimming")
	_core_group(v, "生命与受击", "health")
	_core_group(v, "次级动画参数", "secondary")
	_chk_touch = CheckButton.new()
	_chk_touch.text = "触屏操作（摇杆 / 手势）"
	_chk_touch.toggled.connect(func(on: bool): set_touch_ui(on))
	v.add_child(_chk_touch)

	var sens_row := _slider_row(v, "鼠标灵敏度", 0.0005, 0.012, 0.0001, 0.0025, _on_sens_changed)
	_sens_slider = sens_row[0]
	var touch_sens_row := _slider_row(v, "触屏划屏灵敏度", 0.002, 0.04, 0.0005, 0.014, _on_touch_sens_changed)
	_touch_sens_slider = touch_sens_row[0]
	_btn_restore_body = Button.new()
	_btn_restore_body.text = "复原身体"
	_btn_restore_body.custom_minimum_size = Vector2(220, 34)
	_btn_restore_body.pressed.connect(_on_restore_body_pressed)
	v.add_child(_btn_restore_body)

	v = _menu_group(body, "战斗与武器")
	_core_group(v, "开火、近战与特效", "combat")
	_core_group(v, "枪械与命中反馈", "combat_feedback")
	_chk_ads_toggle = CheckButton.new()
	_chk_ads_toggle.text = "举枪瞄准：切换（关=长按）"
	_chk_ads_toggle.button_pressed = true
	_chk_ads_toggle.toggled.connect(_on_ads_toggle_changed)
	v.add_child(_chk_ads_toggle)

	_chk_infinite_reserve = CheckButton.new()
	_chk_infinite_reserve.text = "无限备弹（显示∞，仍需换弹）"
	_chk_infinite_reserve.button_pressed = true
	_chk_infinite_reserve.toggled.connect(_on_infinite_reserve_changed)
	v.add_child(_chk_infinite_reserve)

	_chk_no_reload = CheckButton.new()
	_chk_no_reload.text = "武器无需换弹"
	_chk_no_reload.button_pressed = false
	_chk_no_reload.toggled.connect(_on_no_reload_changed)
	v.add_child(_chk_no_reload)

	_chk_bullet_cam = CheckButton.new()
	_chk_bullet_cam.text = "弹道特写"
	_chk_bullet_cam.button_pressed = true
	_chk_bullet_cam.toggled.connect(_on_bullet_cam_toggled)
	v.add_child(_chk_bullet_cam)

	_chk_bullet_hole = CheckButton.new()
	_chk_bullet_hole.text = "弹孔贯穿"
	_chk_bullet_hole.button_pressed = false
	_chk_bullet_hole.toggled.connect(_on_bullet_hole_toggled)
	v.add_child(_chk_bullet_hole)

	var cam_chance_row := _slider_row(v, "特写概率", 0.0, 100.0, 1.0, 20.0, _on_bullet_cam_chance)
	_cam_chance_slider = cam_chance_row[0]
	_cam_chance_value = cam_chance_row[1]
	_cam_chance_value.text = "20%"
	var hit_force_row := _slider_row(v, "受击力度", 0.35, 2.0, 0.05, 1.0, _on_hit_force_changed)
	_hit_force_slider = hit_force_row[0]
	_hit_force_value = hit_force_row[1]
	_hit_force_value.text = "1.00"

	_npc_box = _menu_group(body, "路人 NPC · 警察与通缉")
	_build_time_controls(body)

	v = _menu_group(body, "画面与性能")
	var preset_label := Label.new()
	preset_label.text = "画质预设"
	v.add_child(preset_label)
	_quality_option = OptionButton.new()
	_quality_option.name = "QualityPreset"
	const Settings := preload("res://scripts/game_settings.gd")
	for title_text in Settings.QUALITY_NAMES:
		_quality_option.add_item(title_text)
	_quality_option.set_item_disabled(Settings.Quality.CUSTOM, true)
	_quality_option.item_selected.connect(func(index: int):
		if _settings():
			_settings().apply_quality_preset(index))
	v.add_child(_quality_option)
	_core_groups["graphics"] = v
	_core_group(v, "室内灯光", "graphics_room")
	_core_group(v, "夜景与天体", "graphics_night")
	_core_group(v, "海岸与天气材质", "graphics_coast")
	var res_l := Label.new()
	res_l.text = "画面分辨率"
	res_l.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	v.add_child(res_l)
	_res_option = OptionButton.new()
	_res_option.add_item("100%", 100)
	_res_option.add_item("75%", 75)
	_res_option.add_item("50%", 50)
	_res_option.item_selected.connect(_on_render_scale_selected)
	v.add_child(_res_option)
	numeric_input.register_control(_res_option, "画面分辨率（%）",
		func(): return _res_option.get_selected_id(),
		func(value: float):
			var index := roundi((100.0 - clampf(value, 50, 100)) / 25.0)
			if index != _res_option.selected:
				_res_option.select(index)
				_res_option.item_selected.emit(index),
		func(): return not _res_option.disabled, res_l)

	var quality_title := Label.new()
	quality_title.text = "画质选项（关闭可省电提帧）"
	quality_title.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	v.add_child(quality_title)
	for option in [
		["city_ao_enabled", "城市环境光遮蔽", "OptCityAO"],
		["volumetric_light_enabled", "夜景体积光与高度雾", "OptVolumetricLight"],
		["night_atmosphere_enabled", "城市夜景漫反射", "OptNightAtmosphere"],
		["city_bloom_enabled", "夜景辉光泛光", "OptCityBloom"],
		["terrain_detail_enabled", "草地沙滩起伏与质感", "OptTerrainDetail"],
		["surface_pbr_enabled", "地图法线与粗糙度质感", "OptSurfacePBR"],
	]:
		var key: String = option[0]
		var button := _check(v, option[1], true, _set_graphics_option.bind(key))
		button.name = option[2]
		_graphics_buttons[key] = button

	_core_group(body, "城市地图 · 地面接缝", "city_seams")
	_core_group(body, "城市交通", "traffic")

	v = _menu_group(body, "脏器与膨胀")
	_core_group(v, "手术模式", "organs")
	_core_group(v, "腹部冲击波", "belly_shockwave")
	_core_group(v, "手术工具与切口", "surgery_tools")
	var belly_row := _slider_row(v, "腹部膨胀（测试）", 0.0, OrganRigScript.BELLY_MAX_ML, 50.0, 0.0, _on_belly_test)
	_belly_slider = belly_row[0]
	_belly_value = belly_row[1]
	_belly_value.text = "0 ml（真实）"
	_belly_slider.name = "BellyInflateSlider"
	var si_box := VBoxContainer.new()
	si_box.name = "SiModeBox"
	si_box.add_theme_constant_override("separation", 4)
	var si_l := Label.new()
	si_l.text = "小肠模式"
	si_l.add_theme_font_size_override("font_size", 15)
	si_l.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	si_box.add_child(si_l)
	var si_row := HBoxContainer.new()
	si_row.add_theme_constant_override("separation", 8)
	si_row.name = "SiModeOption"  # 测试仍按此名找
	_btn_si_realistic = Button.new()
	_btn_si_realistic.name = "SiModeRealistic"
	_btn_si_realistic.text = "真实（密铺）"
	_btn_si_realistic.toggle_mode = true
	_btn_si_realistic.button_pressed = true
	_btn_si_realistic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_si_realistic.custom_minimum_size = Vector2(0, 40)
	_btn_si_realistic.pressed.connect(func(): _on_si_mode_selected(0))
	si_row.add_child(_btn_si_realistic)
	_btn_si_classic = Button.new()
	_btn_si_classic.name = "SiModeClassic"
	_btn_si_classic.text = "经典"
	_btn_si_classic.toggle_mode = true
	_btn_si_classic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_si_classic.custom_minimum_size = Vector2(0, 40)
	_btn_si_classic.pressed.connect(func(): _on_si_mode_selected(1))
	si_row.add_child(_btn_si_classic)
	si_box.add_child(si_row)
	var si_hint := Label.new()
	si_hint.name = "SiModeHint"
	si_hint.text = "经典 = 0.4.46 前原小肠模型（约 1.72 m）"
	si_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	si_hint.add_theme_font_size_override("font_size", 11)
	si_hint.add_theme_color_override("font_color", Color(0.70, 0.74, 0.80))
	si_box.add_child(si_hint)
	v.add_child(si_box)
	_opt_si_mode = null  # 改用两个按钮；保留变量以免旧引用崩
	# t210u：肠管膨胀散开两个开关（全局、不存档、默认开；效果不好可单独关掉对比，见 HANDOFF §12.36）
	_chk_gut_spread_a = CheckButton.new()
	_chk_gut_spread_a.name = "GutSpreadA"
	_chk_gut_spread_a.text = "肠管散开（A：膨腹按中心线）"
	_chk_gut_spread_a.button_pressed = OrganRigScript.gut_spread_center
	_chk_gut_spread_a.toggled.connect(func(on: bool) -> void: OrganRigScript.gut_spread_center = on)
	v.add_child(_chk_gut_spread_a)
	_chk_gut_spread_c = CheckButton.new()
	_chk_gut_spread_c.name = "GutSpreadC"
	_chk_gut_spread_c.text = "膨胀限位（C：碰邻肠即停）"
	_chk_gut_spread_c.button_pressed = OrganRigScript.gut_spread_clamp
	_chk_gut_spread_c.toggled.connect(func(on: bool) -> void: OrganRigScript.gut_spread_clamp = on)
	v.add_child(_chk_gut_spread_c)

	v = _menu_group(body, "界面与调试")
	_menu_preferences = VBoxContainer.new()
	v.add_child(_menu_preferences)
	var ui_scale_row := _slider_row(v, "UI缩放", 50.0, 150.0, 5.0, 100.0, _on_ui_scale_changed)
	_ui_scale_slider = ui_scale_row[0]
	_ui_scale_value = ui_scale_row[1]
	_ui_scale_value.text = "100%"
	_btn_layout = Button.new()
	_btn_layout.text = "自定义按键布局"
	_btn_layout.custom_minimum_size = Vector2(0, 36)
	_btn_layout.focus_mode = Control.FOCUS_NONE
	_style_button(_btn_layout, false)
	_btn_layout.pressed.connect(_open_layout_editor)
	v.add_child(_btn_layout)

	_chk_debug_status = CheckButton.new()
	_chk_debug_status.name = "DebugStatusToggle"
	_chk_debug_status.text = "调试状态角标（FPS）"
	_chk_debug_status.button_pressed = true
	_chk_debug_status.toggled.connect(_on_debug_status_toggled)
	v.add_child(_chk_debug_status)

	# 显示碰撞（所有碰撞体半透明覆盖）。
	_chk_show_collision = CheckButton.new()
	_chk_show_collision.text = "显示碰撞"
	_chk_show_collision.button_pressed = false
	_chk_show_collision.toggled.connect(_on_show_collision_toggled)
	v.add_child(_chk_show_collision)

	_chk_lift_debug = CheckButton.new()
	_chk_lift_debug.text = "插入调试信息"
	_chk_lift_debug.button_pressed = false
	_chk_lift_debug.toggled.connect(_on_lift_debug_toggled)
	v.add_child(_chk_lift_debug)

	var help_chk := CheckButton.new()
	help_chk.text = "显示本面板说明"
	help_chk.button_pressed = true
	help_chk.toggled.connect(_on_help_toggled)
	v.add_child(help_chk)

	_help_label = Label.new()
	_help_label.text = "开关次级动画（呼吸 B / 眨眼 / 头发 / 乳摇）、鼠标与触屏灵敏度、举枪瞄准（切换/长按），画面分辨率（只缩放 3D，不影响按钮点击；手机默认 75%），UI缩放（50%–150%，同时调整按钮、菜单和断面图窗口大小，不影响 3D 分辨率；手机默认 80%，电脑默认 100%），以及弹道特写（默认开，判定将命中肠道/子宫时按概率进入狙击精英式慢动作：从枪口跟随，入体后停在伤口旁环绕，局部球形透视，连发不会叠特写）。「弹孔贯穿」默认关闭：只有开启且这发确实触发了特写时，才会在腹网上冲压去掉圆心皮瓣的柱状弹孔通道；关闭时即使特写也只保留原来的伤口贴花。受击力度调节子弹对布娃娃的撞击强弱。拉扯力度调节拖拽尸体时的拉力。「武器无需换弹」开启后开火不必换弹，与「无限备弹」独立。电脑瞄准为按住，手机为切换。手机可在载具菜单里把飞机控制切成滑块（默认：右侧加速键、长条偏航滑块、减速键）、摇杆（一个摇杆管偏航和加减速）或按键。飞行时右侧显示当前推力百分比（0% 怠速，80% 军用推力，100% 加力）。Esc 关闭面板，H 隐藏界面。点击或触摸可跳过特写。"
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.custom_minimum_size = Vector2(230, 0)
	_help_label.add_theme_font_size_override("font_size", 12)
	_help_label.add_theme_color_override("font_color", Color(0.7, 0.74, 0.8))
	v.add_child(_help_label)

	return p


func _build_interact_panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(240, 0)
	_style_panel(p)
	var sc := ScrollContainer.new()
	style_menu_scroll(sc, p)
	sc.custom_minimum_size = Vector2(250, 540)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	var v := VBoxContainer.new()
	v.name = "InteractBody"
	v.add_theme_constant_override("separation", 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_content(sc, v)

	var title := Label.new()
	title.text = "互动"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	v.add_child(title)

	var body := v

	v = _menu_group(body, "互动模式与工具")
	_core_groups["interaction"] = v
	_core_group(v, "内窥镜功能", "endoscope_detail")
	var hint := Label.new()
	hint.text = "左键点腹部：拖拽=按住拖动软组织，打击=点击释放环状冲击；拳交=按住拖动手臂（往里推=深入，左右=倾斜）；刺刀/长刺刀=先点腹部选入口，再按住刀柄往里推；肚脐=按住往里拖让她的手指插入肚脐。观察视角用光标点，角色控制以屏幕中心为准；本体和分身都能互动。T 循环模式，R 复位。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(210, 0)
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.7, 0.74, 0.8))
	v.add_child(hint)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)

	_mode_buttons.clear()
	for m in INTERACT_MODES:
		var b := Button.new()
		b.text = str(m["label"])
		b.custom_minimum_size = Vector2(100, 30)
		b.add_theme_font_size_override("font_size", 14)
		var mid: String = str(m["id"])
		_style_button(b, mid == _interact_mode)
		b.pressed.connect(_on_mode_pressed.bind(mid))
		grid.add_child(b)
		_mode_buttons[mid] = b

	_interact_status = Label.new()
	_interact_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_interact_status.custom_minimum_size = Vector2(210, 0)
	_interact_status.add_theme_font_size_override("font_size", 13)
	_interact_status.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95))
	v.add_child(_interact_status)
	_build_tool_boxes(v)
	var pull_force_row := _slider_row(v, "拉扯力度", 0.35, 2.5, 0.05, 1.0, _on_pull_force_changed)
	_pull_force_slider = pull_force_row[0]
	_pull_force_value = pull_force_row[1]
	_pull_force_value.text = "1.00"
	_build_expression_test_box(_menu_group(body, "表情、口型与手脚"))
	var clones := _menu_group(body, "分身与附身")
	_build_clone_box(clones)
	_core_group(clones, "伙伴与双人互动", "companions")
	_core_group(clones, "伙伴细分行为", "companion_detail")
	_core_group(clones, "双人动作", "pair_actions")
	_build_gut_seg_box(_menu_group(body, "肠段状态"))
	_build_interact_action_bar(_menu_group(body, "互动动作"))
	_refresh_interact_status()
	return p



func _face_expr():
	if _player == null or not _player.has_method("get_face_expression"):
		return null
	return _player.call("get_face_expression")


func _build_expression_test_box(v: VBoxContainer) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	v.add_child(box)
	var title := Label.new()
	title.text = "表情测试"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	box.add_child(title)
	var tabs := TabContainer.new()
	tabs.use_hidden_tabs_for_min_size = false
	tabs.get_tab_bar().add_theme_font_size_override("font_size", 15)
	tabs.get_tab_bar().custom_minimum_size.y = 44
	box.add_child(tabs)
	var pages: Array[VBoxContainer] = []
	for label in ["表情", "口型", "手部", "脚部"]:
		var page := VBoxContainer.new()
		page.name = label
		tabs.add_child(page)
		pages.append(page)
	_expr_grid(pages[0], FaceExpression.PRESET_LABELS, _expr_buttons, _on_expr_preset)
	_expr_mouth = _expr_slider(pages[0], "张嘴", _on_expr_mouth)
	_expr_curve = _expr_slider(pages[0], "撇嘴 ↔ 笑", _on_curve, -1)
	_build_speech_page(pages[1])
	_expr_side = OptionButton.new()
	for label in ["双手", "左手", "右手"]:
		_expr_side.add_item(label)
	_expr_side.custom_minimum_size.y = 40
	_expr_side.item_selected.connect(func(_i): _sync_hand_controls())
	pages[2].add_child(_expr_side)
	pages[2].visibility_changed.connect(func():
		var face = _face_expr()
		if face:
			face.gesture_preview = pages[2].is_visible_in_tree())
	_expr_grid(pages[2], FaceExpression.HAND_LABELS, _hand_buttons, _on_hand_pose)
	_expr_grid(pages[3], FaceExpression.FOOT_LABELS, _foot_buttons, _on_foot_pose)
	pages[3].visibility_changed.connect(func():
		if not pages[3].is_visible_in_tree():
			_on_foot_pose("relax"))
	_expr_curl = _expr_slider(pages[2], "握紧", _on_hand_detail)
	_expr_curl.set_value_no_signal(0.13)
	_expr_spread = _expr_slider(pages[2], "张指", _on_hand_detail)
	var reset := Button.new()
	reset.text = "重置表情和手脚"
	reset.custom_minimum_size.y = 40
	reset.pressed.connect(func():
		_expr_side.select(0)
		_on_expr_preset("neutral")
		_on_hand_pose("relax")
		_on_foot_pose("relax"))
	box.add_child(reset)
	_expr_status = Label.new()
	_expr_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_expr_status.custom_minimum_size = Vector2(210, 0)
	_expr_status.add_theme_font_size_override("font_size", 12)
	_expr_status.add_theme_color_override("font_color", Color(0.8, 0.86, 0.92))
	_expr_status.text = "当前：平静"
	box.add_child(_expr_status)


var _foot_buttons := {}


func _build_speech_page(page: VBoxContainer) -> void:
	var labels := {}
	for id in FaceExpression.VISEMES:
		labels[id] = id
	labels[""] = "自然"
	_expr_grid(page, labels, _viseme_buttons, _on_viseme, 4)
	_speech_gain = _expr_slider(page, "口型强度", func(value):
		var fe = _face_expr()
		if fe:
			fe.set_speech_gain(value))
	_speech_gain.set_value_no_signal(1)
	_upper_lip = _expr_slider(page, "上唇微调", func(value):
		var fe = _face_expr()
		if fe:
			fe.set_upper_lip(value))
	var sentence := Label.new()
	sentence.text = FaceExpression.SENTENCE
	sentence.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sentence.add_theme_font_size_override("font_size",14)
	page.add_child(sentence)
	_speech_status = Label.new()
	_speech_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speech_status.add_theme_font_size_override("font_size",15)
	_speech_status.add_theme_color_override("font_color", Color(0.62,0.84,1))
	page.add_child(_speech_status)
	var row := HBoxContainer.new()
	page.add_child(row)
	_speech_play = Button.new()
	_speech_play.text = "播放例句"
	_speech_play.custom_minimum_size.y = 44
	_speech_play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(_speech_play,false)
	_speech_play.pressed.connect(func():
		var fe = _face_expr()
		if fe:
			if fe.speech_ms >= 0:
				fe.clear_visemes()
			else:
				fe.play_sentence()
			_refresh_speech())
	row.add_child(_speech_play)
	_speech_loop = CheckButton.new()
	_speech_loop.text = "循环"
	_speech_loop.toggled.connect(func(on):
		var fe = _face_expr()
		if fe:
			fe.speech_loop = on)
	row.add_child(_speech_loop)
	page.visibility_changed.connect(func():
		if page.is_visible_in_tree():
			_refresh_speech()
		elif is_inside_tree():
			_on_viseme(""))


func _on_viseme(id: String) -> void:
	var fe = _face_expr()
	if not fe:
		return
	if id == "":
		_speech_gain.set_value_no_signal(1)
		_upper_lip.set_value_no_signal(0)
		fe.set_speech_gain(1)
		fe.set_upper_lip(0)
		fe.clear_visemes()
	else:
		fe.set_viseme(id)
	_refresh_speech()


func _refresh_speech() -> void:
	var fe = _face_expr()
	if not fe:
		return
	if _speech_status.text == fe.speech_label:
		return
	var playing: bool = fe.speech_ms >= 0
	_speech_status.text = fe.speech_label
	_speech_play.text = "停止" if playing else "播放例句"
	_style_button(_speech_play,playing)
	for id in _viseme_buttons:
		_style_button(_viseme_buttons[id], not playing and fe.speech_label == _viseme_buttons[id].text)


func _expr_grid(page: VBoxContainer, labels: Dictionary, buttons: Dictionary, callback: Callable, columns := 2) -> void:
	buttons.clear()
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 4 if columns == 4 else 8)
	grid.add_theme_constant_override("v_separation", 6)
	page.add_child(grid)
	for id in labels:
		var button := Button.new()
		button.text = labels[id]
		button.custom_minimum_size = Vector2(46 if columns == 4 else 100, 44)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 14)
		_style_button(button, false)
		button.pressed.connect(callback.bind(id))
		grid.add_child(button)
		buttons[id] = button


func _on_foot_pose(id: String) -> void:
	var fe = _face_expr()
	if fe:
		fe.set_foot_pose(id)
		_refresh_expr_status()


func _expr_slider(box: VBoxContainer, title: String, callback: Callable, minimum := 0.0) -> HSlider:
	var controls := _slider_row(box, title, minimum, 1.0, 0.01, 0.0, callback, title)
	controls[1].hide() # 表情预设会静默修改滑块
	return controls[0]


func _on_curve(value: float) -> void:
	var fe = _face_expr()
	if fe:
		fe.set_lip_curve(value)


func _selected_hand() -> String:
	return ["both", "L", "R"][_expr_side.selected]


func _sync_hand_controls() -> void:
	var fe = _face_expr()
	if fe:
		var values: Vector2 = fe.hand_values(_selected_hand())
		_expr_curl.set_value_no_signal(values.x)
		_expr_spread.set_value_no_signal(values.y)
		_refresh_expr_status()


func _on_hand_detail(_value: float) -> void:
	var fe = _face_expr()
	if fe:
		fe.set_hand_controls(_expr_curl.value, _expr_spread.value, _selected_hand())
		_refresh_expr_status()


func _on_expr_preset(pid: String) -> void:
	var fe = _face_expr()
	if fe == null:
		if _expr_status:
			_expr_status.text = "表情层未就绪"
		return
	if pid == "neutral":
		fe.call("clear_expression")
		_speech_loop.button_pressed = false
		_on_viseme("")
		if _expr_mouth:
			_expr_mouth.set_value_no_signal(0.0)
		_expr_curve.set_value_no_signal(0)
	else:
		fe.call("set_expression", pid, 1.0)
	_refresh_expr_status()


func _on_expr_mouth(v: float) -> void:
	var fe = _face_expr()
	if fe and fe.has_method("set_mouth_open"):
		fe.call("set_mouth_open", v)
	_refresh_expr_status()


func _on_hand_pose(hid: String) -> void:
	var fe = _face_expr()
	if fe == null:
		return
	fe.set_hand_pose(hid, 1.0, _selected_hand())
	_sync_hand_controls()


func _refresh_expr_status() -> void:
	var fe = _face_expr()
	if _expr_status == null:
		return
	if fe == null:
		_expr_status.text = "表情层未就绪"
		return
	var st: Dictionary = fe.call("debug_state") if fe.has_method("debug_state") else {}
	var label := str(fe.call("preset_label", str(st.get("preset", "neutral")))) if fe.has_method("preset_label") else str(st.get("preset", ""))
	var hand: String = fe.pose_for_side(_selected_hand())
	_expr_status.text = "%s · 张嘴 %.0f%% · %s" % [label, _expr_mouth.value * 100, fe.hand_label(hand)]
	for k in _foot_buttons:
		_style_button(_foot_buttons[k], k == st.get("foot", "relax"))
	for k in _expr_buttons.keys():
		_style_button(_expr_buttons[k], str(k) == str(st.get("preset", "neutral")))
	for k in _hand_buttons.keys():
		_style_button(_hand_buttons[k], str(k) == hand)


## 0.4.48 肠段状态：小肠 / 大肠各一个方块矩阵（按小肠入口 → 肛管顺序），方块带名称，颜色 = 生命值（绿 100 → 黄 → 橙 → 红 0）。
## 数据来自 OrganRig.gut_segments()；事件驱动（changed 信号），不逐帧刷新。后面可整体移到别处：只依赖 _build_gut_seg_box。
const GutSegCols := 4
var _gut_seg_toggle: CheckButton
var _gut_seg_panel: VBoxContainer
var _gut_seg_grid_duo: GridContainer
var _gut_seg_grid_eso: GridContainer
var _gut_seg_grid_sto: GridContainer
var _gut_seg_sel := -1
var _gut_seg_grid_small: GridContainer
var _gut_seg_grid_colon: GridContainer
var _gut_seg_info: Label
var _gut_seg_src = null
var _gut_seg_cells: Dictionary = {}
## t205u：肠段方块刷新合并 + 复用 StyleBox + 分帧限额。HUD 里任何 theme override / StyleBox 属性变化都会触发一次 THEME_CHANGED 通知，
## 实测每次 ≈ 4.7 ms（同一个 Button 放在 HUD 外只要 0.02 ms）。原来每次 changed（腹壁喷水 / 注气每帧触发，段内内容物每步都变）
## 对 76 个方块各新建 3 个 StyleBoxFlat 并 add_theme_stylebox_override（每方块 ≈ 14 ms，整盘重绘 ≈ 2 s / 次，肠段面板打开时每帧都发生）。
## 现在：信号只记脏位；_process 里每帧最多花 GUT_SEG_BUDGET_US 刷脏方块（余下的下一帧接着刷）；每个方块的 3 个 StyleBox 建一次、
## 之后在 bulk override 里原地改属性（一次通知）；颜色量化到 1/64、内容没变（签名相同）直接跳过。
var _gut_seg_sb: Dictionary = {}       # id -> [normal, hover, pressed]
var _gut_seg_sig: Dictionary = {}      # id -> 上次绘制的签名
var _gut_seg_dirty: Dictionary = {}    # id -> true；-1 = 全部
const GUT_SEG_BUDGET_US := 2000


func _build_gut_seg_box(v: VBoxContainer) -> void:
	_gut_seg_toggle = CheckButton.new()
	_gut_seg_toggle.name = "GutSegToggle"
	_gut_seg_toggle.text = "显示肠段状态"
	_gut_seg_toggle.button_pressed = false
	_gut_seg_toggle.toggled.connect(_on_gut_seg_toggled)
	v.add_child(_gut_seg_toggle)
	_gut_seg_panel = VBoxContainer.new()
	_gut_seg_panel.name = "GutSegPanel"
	_gut_seg_panel.visible = false
	_gut_seg_panel.add_theme_constant_override("separation", 4)
	v.add_child(_gut_seg_panel)
	_gut_seg_grid_eso = _gut_seg_group(_gut_seg_panel, "食管（口腔 → 咽 → 食管）", "GutSegGridEso")
	_gut_seg_grid_sto = _gut_seg_group(_gut_seg_panel, "胃（贲门 → 幽门）", "GutSegGridStomach")
	var l0 := Label.new()
	l0.text = "十二指肠（球部 → 升部）"
	l0.add_theme_font_size_override("font_size", 13)
	l0.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_gut_seg_panel.add_child(l0)
	_gut_seg_grid_duo = GridContainer.new()
	_gut_seg_grid_duo.name = "GutSegGridDuo"
	_gut_seg_grid_duo.columns = GutSegCols
	_gut_seg_grid_duo.add_theme_constant_override("h_separation", 3)
	_gut_seg_grid_duo.add_theme_constant_override("v_separation", 3)
	_gut_seg_panel.add_child(_gut_seg_grid_duo)
	var l1 := Label.new()
	l1.text = "小肠（空肠 → 回肠 → 回盲部）"
	l1.add_theme_font_size_override("font_size", 13)
	l1.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_gut_seg_panel.add_child(l1)
	_gut_seg_grid_small = GridContainer.new()
	_gut_seg_grid_small.name = "GutSegGridSmall"
	_gut_seg_grid_small.columns = GutSegCols
	_gut_seg_grid_small.add_theme_constant_override("h_separation", 3)
	_gut_seg_grid_small.add_theme_constant_override("v_separation", 3)
	_gut_seg_panel.add_child(_gut_seg_grid_small)
	var l2 := Label.new()
	l2.text = "大肠（盲肠 → 肛管）"
	l2.add_theme_font_size_override("font_size", 13)
	l2.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_gut_seg_panel.add_child(l2)
	_gut_seg_grid_colon = GridContainer.new()
	_gut_seg_grid_colon.name = "GutSegGridColon"
	_gut_seg_grid_colon.columns = GutSegCols
	_gut_seg_grid_colon.add_theme_constant_override("h_separation", 3)
	_gut_seg_grid_colon.add_theme_constant_override("v_separation", 3)
	_gut_seg_panel.add_child(_gut_seg_grid_colon)
	_gut_seg_info = Label.new()
	_gut_seg_info.name = "GutSegInfo"
	_gut_seg_info.text = "点方块查看详情"
	_gut_seg_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gut_seg_info.custom_minimum_size = Vector2(210, 0)
	_gut_seg_info.add_theme_font_size_override("font_size", 12)
	_gut_seg_info.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95))
	_gut_seg_panel.add_child(_gut_seg_info)


func _gut_seg_group(parent: Control, title: String, grid_name: String) -> GridContainer:
	var lb := Label.new()
	lb.text = title
	lb.add_theme_font_size_override("font_size", 13)
	lb.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	parent.add_child(lb)
	var g := GridContainer.new()
	g.name = grid_name
	g.columns = GutSegCols
	g.add_theme_constant_override("h_separation", 3)
	g.add_theme_constant_override("v_separation", 3)
	parent.add_child(g)
	return g


func _on_gut_seg_toggled(on: bool) -> void:
	if _gut_seg_panel == null:
		return
	_gut_seg_panel.visible = on
	if on:
		_rebuild_gut_seg_cells()
	else:
		_gut_seg_select(-1)
	if not on and _gut_seg_src != null and _gut_seg_src.changed.is_connected(_on_gut_seg_changed):
		_gut_seg_src.changed.disconnect(_on_gut_seg_changed)
		_gut_seg_src = null


func _rebuild_gut_seg_cells() -> void:
	_gut_seg_select(-1)
	for g in [_gut_seg_grid_eso, _gut_seg_grid_sto, _gut_seg_grid_duo, _gut_seg_grid_small, _gut_seg_grid_colon]:
		for c in (g as Node).get_children():
			(g as Node).remove_child(c)
			c.queue_free()
	_gut_seg_cells.clear()
	_gut_seg_sb.clear()
	_gut_seg_sig.clear()
	_gut_seg_dirty.clear()
	if _gut_seg_src != null and _gut_seg_src.changed.is_connected(_on_gut_seg_changed):
		_gut_seg_src.changed.disconnect(_on_gut_seg_changed)
	_gut_seg_src = null
	var o := _target_org()
	var gs = o.call("gut_segments") if o and o.has_method("gut_segments") else null
	if gs == null or not bool(gs.ok):
		_gut_seg_info.text = "肠段数据不可用"
		return
	_gut_seg_src = gs
	gs.changed.connect(_on_gut_seg_changed)
	for r in gs.segs:
		var id := int(r["id"])
		var b := Button.new()
		b.name = "Seg_%d" % id
		b.text = str(r["name"])
		b.clip_text = true
		b.custom_minimum_size = Vector2(50, 34)
		b.add_theme_font_size_override("font_size", 11)
		b.add_theme_color_override("font_color", Color(0.06, 0.07, 0.09))
		b.add_theme_color_override("font_hover_color", Color(0, 0, 0))
		b.add_theme_color_override("font_pressed_color", Color(0, 0, 0))
		b.tooltip_text = str(r["name"])
		b.pressed.connect(_on_gut_seg_pressed.bind(id))
		var grid: GridContainer = _gut_seg_grid_colon
		match str(r["group"]):
			"esophagus":
				grid = _gut_seg_grid_eso
			"stomach":
				grid = _gut_seg_grid_sto
			"duodenum":
				grid = _gut_seg_grid_duo
			"small_intestine":
				grid = _gut_seg_grid_small
		grid.add_child(b)
		_gut_seg_cells[id] = b
		_paint_gut_seg_cell(id)


func _paint_gut_seg_cell(id: int) -> void:
	var b := _gut_seg_cells.get(id) as Button
	if b == null or _gut_seg_src == null:
		return
	var r: Dictionary = _gut_seg_src.record(id)
	var col: Color = _gut_seg_src.hp_color(float(r["hp"]))
	# 0.4.80：压力越高底色越偏青蓝；有液体偏褐、有气体偏浅青（生命值色仍主导）
	var p := clampf(float(r.get("pressure", 0.0)) / 100.0, 0.0, 1.0)
	var gml := float(r.get("gas_ml", 0.0))
	var fml := float(r.get("fluid_ml", 0.0))
	if p > 0.02:
		col = col.lerp(Color(0.35, 0.75, 0.95), p * 0.45)
	if fml > 0.5:
		col = col.lerp(Color(0.55, 0.38, 0.18), clampf(fml / 80.0, 0.0, 0.35))
	elif gml > 0.5:
		col = col.lerp(Color(0.75, 0.92, 1.0), clampf(gml / 80.0, 0.0, 0.3))
	col = Color(snappedf(col.r, 1.0 / 64.0), snappedf(col.g, 1.0 / 64.0), snappedf(col.b, 1.0 / 64.0), col.a)
	var sel := id == _gut_seg_sel
	var hurt := bool(r["ruptured"]) or bool(r["perforated"])
	var bw := 3 if sel else (2 if hurt else 1)
	var bcol := Color(1.0, 0.95, 0.3) if sel else (Color(0.95, 0.95, 1.0) if hurt else Color(0.1, 0.1, 0.12))
	var shadow_on := p > 0.05
	var shadow_col := Color(0.2, 0.7, 1.0, snappedf(0.35 + 0.5 * p, 1.0 / 32.0)) if shadow_on else Color(0, 0, 0, 0.6)
	var shadow_sz := int(2.0 + 6.0 * p) if shadow_on else 1   # 1 = StyleBoxFlat 默认值（与原来新建 StyleBox 时一致）
	var bw0 := bw   # hover / pressed 不带「球」粉边（原来它们在加粉边之前复制）
	var bcol0 := bcol
	# 方块文字附带简短气/液/压
	var tag := str(r["name"])
	var bex: Dictionary = r.get("extra", {})
	var has_b := bex.has("balloon_ml")
	if gml + fml > 0.5 or p > 0.05 or has_b:
		tag = "%s\nG%.0f L%.0f P%d" % [r["name"], gml, fml, int(round(float(r.get("pressure", 0.0))))]
	if has_b:
		tag += "\n" + ("球·堵" if bool(bex.get("balloon_block", false)) else "球")
		if not sel:
			bcol = Color(1.0, 0.55, 0.85)
		bw = 3
	var tip: String = _gut_seg_src.describe(id)
	var sig := [col, bw, bcol, bw0, bcol0, shadow_col, shadow_sz, tag, tip]
	if _gut_seg_sig.get(id, null) == sig:
		return
	_gut_seg_sig[id] = sig
	var sbs: Array = _gut_seg_sb.get(id, [])
	b.begin_bulk_theme_override()
	if sbs.is_empty():
		sbs = [StyleBoxFlat.new(), StyleBoxFlat.new(), StyleBoxFlat.new()]
		_gut_seg_sb[id] = sbs
		b.add_theme_stylebox_override("normal", sbs[0])
		b.add_theme_stylebox_override("hover", sbs[1])
		b.add_theme_stylebox_override("pressed", sbs[2])
	for k in 3:
		var sb: StyleBoxFlat = sbs[k]
		sb.bg_color = col if k == 0 else (col.lightened(0.18) if k == 1 else col.darkened(0.15))
		sb.set_corner_radius_all(4)
		sb.set_border_width_all(bw if k == 0 else bw0)
		sb.border_color = bcol if k == 0 else bcol0
		sb.shadow_color = shadow_col
		sb.shadow_size = shadow_sz
		sb.shadow_offset = Vector2.ZERO
	b.end_bulk_theme_override()
	b.text = tag
	b.tooltip_text = tip


func _on_gut_seg_changed(id: int) -> void:
	if _gut_seg_panel == null or not _gut_seg_panel.visible or _gut_seg_src == null:
		return
	if id < 0:
		_gut_seg_dirty[-1] = true
	else:
		_gut_seg_dirty[id] = true


func _flush_gut_seg_dirty() -> void:
	if _gut_seg_panel == null or not _gut_seg_panel.visible or _gut_seg_src == null:
		_gut_seg_dirty.clear()
		return
	if _gut_seg_dirty.has(-1):
		_gut_seg_dirty.erase(-1)
		for k in _gut_seg_cells.keys():
			_gut_seg_dirty[int(k)] = true
	var t0 := Time.get_ticks_usec()
	for k2 in _gut_seg_dirty.keys():
		_gut_seg_dirty.erase(k2)
		_paint_gut_seg_cell(int(k2))
		if Time.get_ticks_usec() - t0 > GUT_SEG_BUDGET_US:
			break


func _on_gut_seg_pressed(id: int) -> void:
	if _gut_seg_src != null and _gut_seg_info != null:
		_gut_seg_info.text = _gut_seg_src.describe(id)
	# 0.4.51：点方块 → 模型上对应肠段高亮（along 区间 + shader uniform）；再点同一块 / 点别的块取消 / 切换
	_gut_seg_select(-1 if id == _gut_seg_sel else id)


func _gut_seg_select(id: int) -> void:
	var prev := _gut_seg_sel
	_gut_seg_sel = id
	var o := _target_org()
	if id < 0 or _gut_seg_src == null:
		_gut_seg_sel = -1
		if o and o.has_method("clear_gut_highlight"):
			o.call("clear_gut_highlight")
	else:
		var r: Dictionary = _gut_seg_src.record(id)
		if o and o.has_method("set_gut_highlight") and not r.is_empty():
			o.call("set_gut_highlight", str(r["kind"]), float(r["along0"]), float(r["along1"]))
	if prev >= 0:
		_paint_gut_seg_cell(prev)
	if _gut_seg_sel >= 0:
		_paint_gut_seg_cell(_gut_seg_sel)


## 当前互动目标的 OrganRig（最近点过的本体 / 分身）；参数类设置一律写本体（分身每帧同步）。
func _target_org() -> Node:
	if _player and _player.has_method("get_interact_target_rig"):
		var r: Node = _player.call("get_interact_target_rig")
		if r:
			return r
	return _org()


func _tools() -> RefCounted:
	var o := _org()
	return o.get("tools") if o else null


func _set_tool(k: String, v: Variant) -> void:
	var t := _tools()
	if t:
		t.set(k, v)


func _section(v: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.95, 0.9, 0.86))
	v.add_child(l)


func _small_button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(100, 28)
	b.add_theme_font_size_override("font_size", 13)
	_style_button(b, false)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _check(parent: Control, text: String, on: bool, cb: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = on
	c.toggled.connect(cb)
	parent.add_child(c)
	return c


## 网页 overlay 拳交 / 刺刀参数（studio-store 默认值）
func _build_tool_boxes(v: VBoxContainer) -> void:
	_tool_depth_sl.clear()
	_fist_box = VBoxContainer.new()
	_fist_box.add_theme_constant_override("separation", 4)
	v.add_child(_fist_box)
	_section(_fist_box, "拳交参数")
	_tool_depth_sl.append(_slider_row(_fist_box, "深度", 0.0, 1.0, 0.01, 0.0, func(x: float):
		var o := _target_org()
		if o:
			o.call("tool_set_depth01", x), "tool_depth")[0])
	_slider_row(_fist_box, "腹部鼓包", 0.0, 3.0, 0.05, 1.4, func(x: float): _set_tool("fist_bulge", x), "fist_bulge")
	_slider_row(_fist_box, "鼓包范围", 0.2, 2.0, 0.05, 1.0, func(x: float): _set_tool("fist_spread", x), "fist_spread")
	_slider_row(_fist_box, "抬升", 0.0, 1.5, 0.05, 0.7, func(x: float): _set_tool("fist_rise", x), "fist_rise")
	_slider_row(_fist_box, "倾斜杠杆", 0.0, 2.0, 0.05, 1.0, func(x: float): _set_tool("fist_lever", x), "fist_lever")
	_slider_row(_fist_box, "肠道撑开", 0.0, 2.0, 0.05, 1.0, func(x: float): _set_tool("fist_gut", x), "fist_gut")
	_slider_row(_fist_box, "最大深度", 0.5, 1.5, 0.05, 1.0, func(x: float):
		_set_tool("fist_max_depth", x)
		var t := _tools()
		if t:
			t.call("set_fist_max_scale", x), "fist_max_depth")
	_check(_fist_box, "自动抽插", false, func(on: bool): _set_tool("fist_thrust", on))
	_slider_row(_fist_box, "抽插速度", 0.1, 1.0, 0.01, 0.45, func(x: float): _set_tool("fist_thrust_speed", x), "fist_thrust_speed")
	_check(_fist_box, "搅动", false, func(on: bool): _set_tool("fist_stir", on))
	_slider_row(_fist_box, "搅动速度", 0.1, 1.0, 0.01, 0.55, func(x: float): _set_tool("fist_stir_speed", x), "fist_stir_speed")
	_slider_row(_fist_box, "搅动幅度", 0.05, 1.0, 0.01, 0.4, func(x: float): _set_tool("fist_stir_radius", x), "fist_stir_radius")

	_blade_box = VBoxContainer.new()
	_blade_box.add_theme_constant_override("separation", 4)
	v.add_child(_blade_box)
	_section(_blade_box, "刺刀参数")
	_tool_depth_sl.append(_slider_row(_blade_box, "刺入深度", 0.0, 1.0, 0.01, 0.0, func(x: float):
		var o := _target_org()
		if o:
			o.call("tool_set_depth01", x), "tool_depth")[0])
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 6)
	_blade_box.add_child(g)
	_small_button(g, "自动刺入", func():
		var o := _target_org()
		if o:
			var t: RefCounted = o.get("tools")
			if not bool(t.get("has_entry")):
				o.call("tool_set_depth01", 0.0)
			t.call("begin_auto"))
	_small_button(g, "拔出 / 重选", func():
		var o := _target_org()
		if o:
			o.call("tool_release"))
	_small_button(g, "清除伤口", func():
		var o := _target_org()
		if o:
			(o.get("tools") as RefCounted).call("clear_marks"))
	_check(_blade_box, "连续抽插", false, func(on: bool): _set_tool("bayonet_pump", on))

	# 网页 overlay 肚脐面板：插入深度 / 深度比率 / 抽插 / 搅动（studio-store 默认值）
	_navel_box = VBoxContainer.new()
	_navel_box.add_theme_constant_override("separation", 4)
	v.add_child(_navel_box)
	_section(_navel_box, "肚脐参数")
	_tool_depth_sl.append(_slider_row(_navel_box, "插入深度", 0.0, 1.0, 0.01, 0.0, func(x: float):
		var o := _target_org()
		if o:
			o.set("navel_insert", x), "navel_insert")[0])
	_slider_row(_navel_box, "深度比率", 0.0, 1.2, 0.01, 0.7, func(x: float): _set_org("navel_depth_ratio", x), "navel_depth_ratio")
	_check(_navel_box, "抽插", false, func(on: bool):
		var o := _target_org()
		if on and o and float(o.get("navel_insert")) < 0.55:
			o.set("navel_insert", 1.0)
		_set_org("navel_thrust", on))
	_check(_navel_box, "搅动", false, func(on: bool):
		var o := _target_org()
		if on and o and float(o.get("navel_insert")) < 0.55:
			o.set("navel_insert", 0.85)
		_set_org("navel_stir", on))
	_slider_row(_navel_box, "抽插速度", 0.0, 1.0, 0.01, 0.45, func(x: float): _set_org("navel_thrust_speed", x), "navel_thrust_speed")
	_slider_row(_navel_box, "抽插起始", 0.0, 0.98, 0.01, 0.5, func(x: float): _set_org("navel_thrust_start", x), "navel_thrust_start")
	_slider_row(_navel_box, "搅动速度", 0.0, 1.0, 0.01, 0.55, func(x: float): _set_org("navel_stir_speed", x), "navel_stir_speed")
	_slider_row(_navel_box, "搅动半径", 0.0, 1.0, 0.01, 0.4, func(x: float): _set_org("navel_stir_radius", x), "navel_stir_radius")


func _set_org(k: String, v: Variant) -> void:
	var o := _org()
	if o:
		o.set(k, v)


func _build_clone_box(v: VBoxContainer) -> void:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 6)
	v.add_child(g)
	_small_button(g, "创建分身", _on_spawn_clone)
	_small_button(g, "清除所有分身", _on_clear_clones)
	_clone_status = Label.new()
	_clone_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_clone_status.custom_minimum_size = Vector2(210, 0)
	_clone_status.add_theme_font_size_override("font_size", 12)
	_clone_status.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	_clone_status.text = "分身站在视线所指的位置，面朝你；最多 %d 个。" % 8
	v.add_child(_clone_status)
	var cap := Label.new()
	cap.text = "分身清单（点选 → 模型描边高亮）"
	cap.add_theme_font_size_override("font_size", 12)
	cap.add_theme_color_override("font_color", Color(0.75, 0.85, 0.95))
	v.add_child(cap)
	_clone_list = VBoxContainer.new()
	_clone_list.name = "CloneList"
	_clone_list.add_theme_constant_override("separation", 3)
	v.add_child(_clone_list)
	var g2 := GridContainer.new()
	g2.columns = 3
	g2.add_theme_constant_override("h_separation", 6)
	v.add_child(g2)
	_btn_possess = _small_button(g2, "附身", _on_possess_selected)
	_btn_clone_restore = _small_button(g2, "复原", _on_restore_selected_clone)
	_list_companion = _small_button(g2, "设为伙伴", func():
		_game().companion_system.toggle_companion(_possession().selected)
		_refresh_clone_list(false)
	)
	_refresh_clone_list(true)


func _on_spawn_clone() -> void:
	var g := _game()
	if g and g.has_method("spawn_clone"):
		set_clone_message(str(g.call("spawn_clone")))


func _on_clear_clones() -> void:
	var g := _game()
	if g and g.has_method("clear_clones"):
		set_clone_message(str(g.call("clear_clones")))


func _possession() -> Node:
	var g := _game()
	return g.get("possession") if g else null


func _refresh_clone_list(force: bool = false) -> void:
	if _clone_list == null:
		return
	var pz := _possession()
	if pz == null:
		return
	var cl: Array = pz.call("clones")
	var ids := {}
	for c in cl:
		ids[c.get_instance_id()] = c
	var changed := force or ids.size() != _clone_rows.size()
	if not changed:
		for k in ids.keys():
			if not _clone_rows.has(k):
				changed = true
				break
	if changed:
		for ch in _clone_list.get_children():
			ch.queue_free()
		_clone_rows.clear()
		if cl.is_empty():
			var none := Label.new()
			none.text = "（还没有分身）"
			none.add_theme_font_size_override("font_size", 12)
			_clone_list.add_child(none)
		for c in cl:
			var b := Button.new()
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.custom_minimum_size = Vector2(210, 44 if touch_ui else 28)
			b.add_theme_font_size_override("font_size", 12)
			b.focus_mode = Control.FOCUS_NONE
			b.clip_text = true
			var cref: Node = c
			b.pressed.connect(func(): _on_clone_row_pressed(cref))
			b.mouse_entered.connect(func(): _on_clone_row_hover(cref, true))
			b.mouse_exited.connect(func(): _on_clone_row_hover(cref, false))
			_clone_list.add_child(b)
			_clone_rows[c.get_instance_id()] = b
	var sel: Node = pz.get("selected")
	for k in _clone_rows.keys():
		var c2: Node = ids.get(k)
		var b2: Button = _clone_rows[k]
		if c2 == null or b2 == null:
			continue
		b2.text = str(pz.call("clone_line", c2))
		_style_button(b2, c2 == sel)
	var has_sel := sel != null and is_instance_valid(sel)
	if _btn_possess:
		_btn_possess.disabled = not (has_sel and bool(pz.call("can_possess", sel)))
	if _btn_clone_restore:
		_btn_clone_restore.disabled = not has_sel or not _game().companion_system.current(sel)
		_list_companion.disabled = _btn_clone_restore.disabled or (sel.is_dead() and not sel.companion)
		_list_companion.text = "解除伙伴" if has_sel and sel.companion else "设为伙伴"


func _on_clone_row_pressed(c: Node) -> void:
	var pz := _possession()
	if pz == null:
		return
	pz.call("select", null if pz.get("selected") == c else c)
	_refresh_clone_list()
	var sel: Node = pz.get("selected")
	if sel:
		set_clone_message("已选中 %s（%s）" % [str(pz.call("clone_label", sel)), str(pz.call("clone_status", sel))])


func _on_clone_row_hover(c: Node, inside: bool) -> void:
	var pz := _possession()
	if pz == null or not pz.has_method("set_hovered"):
		return
	if inside:
		pz.call("set_hovered", c)
	elif pz.get("hovered") == c:
		pz.call("set_hovered", null)


func _on_possess_selected() -> void:
	var pz := _possession()
	if pz:
		set_clone_message(str(pz.call("possess_selected")))
		_refresh_clone_list(true)
		_sync_from_systems()


func _on_restore_selected_clone() -> void:
	var pz := _possession()
	if pz:
		set_clone_message(str(pz.call("restore_selected")))
		_refresh_clone_list()


func _on_possess_aim_pressed() -> void:
	var pz := _possession()
	if pz:
		set_clone_message(str(pz.call("possess_aimed")))
		_sync_from_systems()


func _npc_pressed(title: String) -> void:
	if title == "换装":
		var social = _game().npc_spawner.social
		if is_instance_valid(_npc_target) and _npc_target.recruited and _npc_target.character and (
				social.options.get("npc_wardrobe", true) and social._target() == _npc_target and not _npc_target.undressing()):
			_wardrobe.present(_npc_target)
			_toggle_panel(PanelId.WARDROBE)
	elif title in ["互动", "返回"]:
		_npc_actions = title == "互动"
	else:
		_game().npc_spawner.social.command(_npc_target, title)
		_npc_actions = false


func _refresh_npc_context(available: bool) -> void:
	var game := _game()
	if not game or not game.get("npc_spawner"):
		_npc_target = null
		_npc_context.hide()
		return
	var social = game.npc_spawner.social
	var target: Node = social.candidate if available and not is_panel_open() and not is_wheel_open() else null
	if target != _npc_target:
		_npc_actions = false
		_npc_target = target
	_npc_context.visible = is_instance_valid(target) and not target.is_dead()
	if not _npc_context.visible:
		return
	var titles := ["强制招募" if target.state == target.State.SURRENDER else "招募伙伴"]
	if target.recruited:
		titles = ["解除伙伴"]
		if social.options.get("npc_companion_actions", true):
			titles = ["交谈", "环顾", "抱臂", "返回"] if _npc_actions else ["互动", "解除伙伴"]
		if not _npc_actions and target.character:
			if social.options.get("npc_wardrobe", true):
				titles.append("换装")
			if social.options.get("npc_undress", true):
				titles.append("全部脱衣")
	elif target.state == target.State.SURRENDER:
		if not social.can_recruit(target):
			titles.clear()
		if social.options.get("npc_force_undress", true):
			titles.append("脱下衣物")
	if target.undressing():
		titles.clear()
	_npc_context.visible = not titles.is_empty()
	for button in _npc_context.get_children():
		button.visible = button.text in titles


func _refresh_possess_aim(delta: float) -> void:
	if _possess_aim_btn == null:
		return
	var pz := _possession()
	var available := not is_map_open()
	var show := available and pz != null and pz.get("aimed") != null and not is_panel_open()
	var candidate: Node = _game().companion_system.companion_candidate() if available and pz else null
	_near_companion.visible = candidate != null
	if candidate:
		_near_companion.text = ("解除伙伴" if candidate.companion else "招募伙伴") + ("" if touch_ui else " (N)")
	_refresh_npc_context(available and not show)
	debug_possess_aim_visible = show
	_possess_aim_btn.visible = show
	_possess_aim_btn.mouse_filter = Control.MOUSE_FILTER_STOP if show else Control.MOUSE_FILTER_IGNORE
	if show:
		_possess_aim_btn.text = "附身" if touch_ui else "附身 (P)"
	if pz:
		pair_menu.refresh(_game().companion_system)
	if _panel_interact and _panel_interact.visible:
		_clone_list_t -= delta
		if _clone_list_t <= 0.0:
			_clone_list_t = 0.4
			_refresh_clone_list()


func set_clone_message(msg: String) -> void:
	if _clone_status:
		_clone_status.text = msg
	if _status and msg != "":
		_status.text = msg


func _build_view_options(v: VBoxContainer) -> void:
	var settings := _settings()
	if settings:
		var pref := OptionButton.new()
		pref.name = "DefaultControlView"
		pref.add_item("默认第一人称")
		pref.add_item("默认第三人称")
		pref.select(int(settings.get("default_third_person")))
		pref.item_selected.connect(func(i: int):
			settings.set("default_third_person", i == 1)
			settings.call("save_cfg"))
		v.add_child(pref)
		var distance := _slider_row(v, "第三人称视距（米）", 1.4, 4.5, 0.1, settings.ots_distance, func(d: float):
			settings.set("ots_distance", d)
			settings.call("save_cfg"), "ots_distance")
		distance[0].name = "OTSDistance"


func _build_camera_panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(240, 0)
	_style_panel(p)
	# 内容较多：放进滚动容器，矮窗口也能完整操作。
	var sc := ScrollContainer.new()
	style_menu_scroll(sc, p)
	sc.custom_minimum_size = Vector2(250, 520)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_content(sc, v)

	var title := Label.new()
	title.text = "摄像机"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	v.add_child(title)

	var body := v

	v = _menu_group(body, "视角与模式")
	_core_group(v, "镜头行为", "camera")
	var reset_b := Button.new()
	reset_b.text = "重置视角"
	reset_b.custom_minimum_size = Vector2(200, 32)
	_style_button(reset_b, false)
	reset_b.pressed.connect(_on_reset_camera)
	v.add_child(reset_b)

	_btn_play_mode = Button.new()
	_btn_play_mode.text = "展示互动模式"
	_btn_play_mode.custom_minimum_size = Vector2(200, 32)
	_style_button(_btn_play_mode, true)
	_btn_play_mode.pressed.connect(_on_toggle_play_mode)
	v.add_child(_btn_play_mode)

	var mode_hint := Label.new()
	mode_hint.text = "Tab 切换 · 展示=第三人称观察（右键环绕 / 中键或 Shift+右键平移 / 滚轮缩放 / 左键互动）· 控制=角色移动（J 切换视角）"
	mode_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mode_hint.custom_minimum_size = Vector2(200, 0)
	mode_hint.add_theme_font_size_override("font_size", 11)
	mode_hint.add_theme_color_override("font_color", Color(0.7, 0.74, 0.8))
	v.add_child(mode_hint)

	_btn_fp = Button.new()
	_btn_fp.text = "第三人称"
	_btn_fp.custom_minimum_size = Vector2(200, 32)
	_style_button(_btn_fp, false)
	_btn_fp.pressed.connect(_on_toggle_fp)

	v.add_child(_btn_fp)
	var options := VBoxContainer.new()
	v.add_child(options)
	_build_view_options.call_deferred(options)
	var cam_sens_row := _slider_row(v, "视角灵敏度", 0.0005, 0.012, 0.0001, 0.0025, _on_sens_changed)
	_cam_sens_slider = cam_sens_row[0]

	# ---- 观察视角控制（网页 CameraMenu：视角预设 / 视觉中心 / 缩放 / 平移）
	_tp_box = VBoxContainer.new()
	_tp_box.add_theme_constant_override("separation", 6)
	v.add_child(_tp_box)
	var fl := Label.new()
	fl.text = "视觉中心（F 循环）"
	fl.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_tp_box.add_child(fl)
	var fg := GridContainer.new()
	fg.columns = 4
	fg.add_theme_constant_override("h_separation", 4)
	_tp_box.add_child(fg)
	_focus_buttons.clear()
	for f in [["face", "面部"], ["chest", "胸部"], ["belly", "腹部"], ["groin", "阴部"]]:
		var fb := Button.new()
		fb.text = f[1]
		fb.custom_minimum_size = Vector2(48, 28)
		fb.add_theme_font_size_override("font_size", 12)
		_style_button(fb, false)
		fb.pressed.connect(_on_focus.bind(f[0]))
		fg.add_child(fb)
		_focus_buttons[f[0]] = fb
	var zoom_row := _slider_row(_tp_box, "缩放（滚轮）", 0.2, 6.2, 0.01, 0.2, _on_zoom)
	_zoom_slider = zoom_row[0]
	_zoom_value = zoom_row[1]
	var pan := GridContainer.new()
	pan.columns = 5
	pan.add_theme_constant_override("h_separation", 4)
	_tp_box.add_child(pan)
	for spec in [["◀", -0.08, 0.0, 0.0], ["▲", 0.0, 0.08, 0.0], ["▼", 0.0, -0.08, 0.0], ["▶", 0.08, 0.0, 0.0], ["近", 0.0, 0.0, 0.08]]:
		var pb := Button.new()
		pb.text = spec[0]
		pb.custom_minimum_size = Vector2(36, 28)
		_style_button(pb, false)
		pb.pressed.connect(_on_pan.bind(spec[1], spec[2], spec[3]))
		pan.add_child(pb)
	_chk_autorot = CheckButton.new()
	_chk_autorot.text = "自动旋转"
	_chk_autorot.toggled.connect(_on_autorot)
	_tp_box.add_child(_chk_autorot)
	var pl := Label.new()
	pl.text = "视角预设（点=调用，右键=保存）"
	pl.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_tp_box.add_child(pl)
	var pg := GridContainer.new()
	pg.columns = 4
	pg.add_theme_constant_override("h_separation", 4)
	_tp_box.add_child(pg)
	_preset_buttons.clear()
	for i in 4:
		var b := Button.new()
		b.text = "预设%d·空" % (i + 1)
		b.custom_minimum_size = Vector2(48, 28)
		b.add_theme_font_size_override("font_size", 11)
		_style_button(b, false)
		b.gui_input.connect(_on_preset_input.bind(i))
		b.pressed.connect(_apply_view_preset.bind(i))
		pg.add_child(b)
		_preset_buttons.append(b)

	v = _menu_group(body, "透视与脏器")
	_core_groups["xray"] = v
	var section_cap_row := _slider_row(v, "断面图厚度", 40.0, 200.0, 5.0, 100.0, _on_section_cap_changed)
	_section_cap_slider = section_cap_row[0]
	_section_cap_value = section_cap_row[1]
	_section_cap_value.text = "100%"
	_chk_xray = CheckButton.new()
	_chk_xray.text = "腹部透视（X）"
	_chk_xray.button_pressed = true
	_chk_xray.toggled.connect(_on_xray_toggled)
	v.add_child(_chk_xray)

	# 0.4.47：肠道中心路线（透视时显示，按段着色 + 段标），默认开
	_chk_gut_route = CheckButton.new()
	_chk_gut_route.name = "GutRouteToggle"
	_chk_gut_route.text = "透视显示肠道路线"
	_chk_gut_route.button_pressed = true
	_chk_gut_route.toggled.connect(_on_gut_route_toggled)
	v.add_child(_chk_gut_route)

	v = _menu_group(body, "肠道蠕动")
	_core_groups["peristalsis"] = v
	var peri_reset := Button.new()
	peri_reset.text = "蠕动参数复位"
	peri_reset.custom_minimum_size = Vector2(200, 30)
	_style_button(peri_reset, false)
	peri_reset.pressed.connect(func():
		var settings := _settings()
		for key in ["peristalsis_on", "gut_amp", "gut_speed", "peri_waves", "peri_seg"]:
			settings.set_core_value(settings.CORE_SETTINGS[key][2], key))
	v.add_child(peri_reset)

	return p


func _toggle_panel(id: PanelId) -> void:
	if _open == id:
		_close_all_panels()
		return
	var map_changed := _open == PanelId.MAP or id == PanelId.MAP
	if id == PanelId.SETTINGS:
		_npc_ray = _npc_center_ray()
	_open = id
	_wardrobe.visible = id == PanelId.WARDROBE
	_panel_settings.visible = id == PanelId.SETTINGS
	_panel_interact.visible = id == PanelId.INTERACT
	_panel_camera.visible = id == PanelId.CAMERA
	_panel_map.visible = id == PanelId.MAP
	_panel_weapon.visible = id == PanelId.WEAPON
	if _panel_vehicle:
		_panel_vehicle.visible = id == PanelId.VEHICLE
	if id == PanelId.SETTINGS:
		if _npc_hint:
			_npc_hint.text = "使用打开设置前的准星落点"
		var sc := _panel_scroll(_panel_settings)
		if sc:
			sc.scroll_vertical = 0
		_sync_si_mode_ui()
	if id == PanelId.WEAPON:
		_wui.call("show_list", true)
	if id == PanelId.MAP:
		_rebuild_map_list()
	if id == PanelId.INTERACT:
		_refresh_clone_list(true)
		_wui.call("show_list", false)
	_sync_possess_menu()
	_set_mouse_for_ui(true)
	_apply_layout()
	_sync_from_systems()
	if map_changed:
		_refresh_map_actions()


func _close_all_panels() -> void:
	if _wardrobe:
		_wardrobe.hide()
	var was_map := _open == PanelId.MAP
	_open = PanelId.NONE
	if _panel_settings:
		_panel_settings.visible = false
	if _panel_interact:
		_panel_interact.visible = false
	if _panel_camera:
		_panel_camera.visible = false
	if _panel_map:
		_panel_map.visible = false
	if _panel_weapon:
		_panel_weapon.visible = false
	if _panel_vehicle:
		_panel_vehicle.visible = false
	if _btn_sheet_close:
		_btn_sheet_close.visible = false
	_sync_possess_menu()
	_set_mouse_for_ui(false)
	if was_map:
		_refresh_map_actions()


## t103u：分身描边只在附身切换菜单（互动面板的分身清单）打开时显示，关闭即清除。
func _sync_possess_menu() -> void:
	var pz := _possession()
	if pz and pz.has_method("set_menu_open"):
		pz.call("set_menu_open", _open == PanelId.INTERACT and _panel_interact != null and _panel_interact.visible)


func _set_mouse_for_ui(open: bool) -> void:
	if _player != null:
		_player.ui_blocks_capture = open
	if open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# When closing, leave mouse visible so user can click again; Esc / click captures as before.


# ---- 按键由 game_root 统一路由后调用这些接口（HUD 自己不处理任何按键）

func sync() -> void:
	_sync_from_systems()


## Esc：有面板就关面板（返回 true），否则返回 false 让角色处理鼠标。
func close_panels() -> bool:
	if _open == PanelId.NONE:
		return false
	_close_all_panels()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


func is_panel_open() -> bool:
	return _open != PanelId.NONE


func open_panel_name() -> String:
	return str(PanelId.keys()[_open])


func toggle_map_panel() -> void:
	# 地图按钮默认直接进俯视投影；再点（或 M / Esc）关闭。传送点在地图左侧栏。
	if is_surgery_active():
		return
	var g := _game()
	if g == null:
		return
	var mv = g.get("map_view")
	if mv and bool(mv.get("is_open")):
		g.call("close_overhead")
	else:
		_close_all_panels()
		g.call("open_overhead")
	_refresh_player_hp()
	_refresh_vehicle_touch()
	if _touch:
		_touch.queue_redraw()


func set_pair_control_ui(enabled: bool) -> void:
	if enabled:
		pair_menu.reparent(self,false)
		_touch._release_all()
	else:
		pair_menu.reparent(_root_ui,false)
	_root_ui.visible = not enabled and not _ui_hidden
	_touch.visible = not enabled and pair_menu.touch_was_visible
	_player.pair_controlling = enabled
	_player._pair_drag = false


func toggle_ui_hidden() -> void:
	if _player and _player.pair_controlling:
		return
	_ui_hidden = not _ui_hidden
	if _root_ui:
		_root_ui.visible = not _ui_hidden


func cycle_interact_mode() -> void:
	if _player and str(_player.get("occupancy")) == "exam_bed":
		return
	var ids: Array = []
	for m in INTERACT_MODES:
		ids.append(str(m["id"]))
	_on_mode_pressed(ids[(ids.find(_interact_mode) + 1) % ids.size()])


func _sync_from_systems() -> void:
	if _player == null:
		return
	if "mouse_sensitivity" in _player:
		var s: float = float(_player.mouse_sensitivity)
		if _sens_slider:
			_sens_slider.value = s
		if _cam_sens_slider:
			_cam_sens_slider.value = s
	if "touch_look_sensitivity" in _player and _touch_sens_slider:
		_touch_sens_slider.value = float(_player.touch_look_sensitivity)
	if "ads_toggle" in _player and _chk_ads_toggle:
		var tog: bool = bool(_player.ads_toggle)
		_chk_ads_toggle.set_pressed_no_signal(tog)
		_chk_ads_toggle.text = "举枪瞄准：切换（关=长按）" if tog else "举枪瞄准：长按（开=切换）"
	var st := _settings()
	if st and _chk_debug_status:
		_chk_debug_status.set_pressed_no_signal(bool(st.get("debug_status_overlay")))
	if st and _chk_infinite_reserve:
		_chk_infinite_reserve.set_pressed_no_signal(bool(st.get("infinite_reserve")))
	if st and _chk_no_reload:
		_chk_no_reload.set_pressed_no_signal(bool(st.get("no_reload")))
	_sync_graphics_options()
	_sync_ui_scale_ui()
	_sync_section_cap_ui()
	_sync_flight_mode_ui()
	if "first_person" in _player and _btn_fp:
		_style_button(_btn_fp, bool(_player.first_person))
	if _btn_play_mode and _player.has_method("is_display_mode"):
		var disp: bool = bool(_player.call("is_display_mode"))
		_btn_play_mode.text = "展示互动模式" if disp else "角色控制模式"
		_style_button(_btn_play_mode, disp)
		if _status:
			_status.text = (
				("展示互动（观察）· 右键环绕 · 中键/Shift+右键平移 · 滚轮缩放 · 左键互动 · F 视觉中心 · R 复位 · Tab 切换")
				if disp
				else ("角色控制 · J 切视角 · WASD 移动 · Shift 奔跑 · 空格跳 · Ctrl/C 蹲 · Z 匍匐 · Esc 释放鼠标 · M 地图 · Tab 切换")
			)
			if touch_ui:
				_status.text = "触屏观察：单指点身体=互动 · 双击后拖=环绕 · 双指=平移/缩放" if disp else "触屏控制：左下摇杆（外圈奔跑）· 右侧拖动转视角 · 右下 互动/跳跃/下蹲 · 瞄准/开火/武器"
		if _tp_box:
			_tp_box.visible = disp
		if disp and _player.has_method("get_tp_distance"):
			if _zoom_slider:
				_zoom_slider.set_value_no_signal(float(_player.call("get_tp_distance")))
			if _zoom_value:
				_zoom_value.text = "%.2f" % float(_player.call("get_tp_distance"))
			var foc := str(_player.call("get_tp_focus"))
			for k in _focus_buttons.keys():
				_style_button(_focus_buttons[k], k == foc)
			if _chk_autorot:
				_chk_autorot.set_pressed_no_signal(bool(_player.get("tp_auto_rotate")))
			for i in _preset_buttons.size():
				var has := bool(_player.call("has_tp_preset", i))
				(_preset_buttons[i] as Button).text = ("预设%d" % (i + 1)) if has else ("预设%d·空" % (i + 1))
	var org := _org()
	if org != null:
		if _chk_xray:
			_chk_xray.set_pressed_no_signal(bool(org.get("xray_enabled")))
		_sync_xray_chrome()
		_sync_si_mode_ui()
		org.call("set_interact_mode", _interact_mode)
	_sync_bullet_cam_ui()
	_sync_hit_force_ui()
	_sync_pull_force_ui()


func _org() -> Node:
	if _player and _player.has_method("get_organs"):
		return _player.call("get_organs")
	return null


func _on_chrome_xray(_on: bool) -> void:
	# 0.4.51：三态循环（透视无路径 → 透视有路径 → 不透视）
	var g := _game()
	if g and g.has_method("cycle_xray_mode"):
		g.call("cycle_xray_mode")
	else:
		_on_xray_toggled(_on)
	_sync_xray_chrome()


## 外部（game_root）改了透视 / 路径状态后同步所有相关 UI。
func sync_xray_ui() -> void:
	_sync_si_mode_ui()
	var o := _org()
	if o:
		if _chk_xray:
			_chk_xray.set_pressed_no_signal(bool(o.get("xray_enabled")))
		if _chk_gut_route:
			_chk_gut_route.set_pressed_no_signal(bool(o.get("gut_route_enabled")))
	_sync_xray_chrome()


func _sync_xray_chrome() -> void:
	if _btn_xray == null:
		return
	var on := false
	var o := _org()
	if o:
		on = bool(o.get("xray_enabled"))
	_btn_xray.set_pressed_no_signal(on)
	_style_button(_btn_xray, on)
	# 0.4.58 四态文字：透视+路径 / 透视关 / 透视 / 内脏
	if o != null and "viscera_only" in o and bool(o.get("viscera_only")):
		_btn_xray.set_pressed_no_signal(true)
		_style_button(_btn_xray, true)
		_btn_xray.text = "内脏"
		return
	var route := on and o != null and bool(o.get("gut_route_enabled"))
	_btn_xray.text = ("透视+路径" if route else "透视") if on else "透视关"


func _sync_si_mode_ui() -> void:
	if _btn_si_realistic == null or _btn_si_classic == null:
		return
	var mode := "realistic"
	var gs = _settings()
	if gs and "si_mode" in gs:
		mode = str(gs.get("si_mode"))
	else:
		var o := _org()
		if o and o.has_method("get_si_mode"):
			mode = str(o.call("get_si_mode"))
	var classic := mode in ["classic", "经典"]
	_btn_si_realistic.set_pressed_no_signal(not classic)
	_btn_si_classic.set_pressed_no_signal(classic)
	_style_button(_btn_si_realistic, not classic)
	_style_button(_btn_si_classic, classic)


func _on_si_mode_selected(idx: int) -> void:
	var mode := "classic" if int(idx) == 1 else "realistic"
	var gs = _settings()
	if gs and gs.has_method("set_si_mode"):
		gs.call("set_si_mode", mode)
	var g := _game()
	if g and g.has_method("all_organ_rigs"):
		for r in g.call("all_organ_rigs"):
			if r and r.has_method("set_si_mode"):
				r.call("set_si_mode", mode, true)
	else:
		var o := _org()
		if o and o.has_method("set_si_mode"):
			o.call("set_si_mode", mode, true)


func _on_gut_route_toggled(on: bool) -> void:
	var g := _game()
	if g and g.has_method("all_organ_rigs"):
		for r in g.call("all_organ_rigs"):
			if r and r.has_method("set_gut_route_enabled"):
				r.call("set_gut_route_enabled", on)
	else:
		var o := _org()
		if o and o.has_method("set_gut_route_enabled"):
			o.call("set_gut_route_enabled", on)
	_sync_xray_chrome()


func _on_xray_toggled(on: bool) -> void:
	var g := _game()
	if g and g.has_method("apply_xray_enabled"):
		g.call("apply_xray_enabled", on)
		_sync_xray_chrome()
		return
	var o := _org()
	if o:
		o.call("set_xray_enabled", on)
	_sync_xray_chrome()


func _on_belly_test(v: float) -> void:
	var r := clampf(v / OrganRigScript.BELLY_MAX_ML, 0.0, 1.0)
	OrganRigScript.belly_test_ratio = r
	if _belly_value:
		_belly_value.text = "0 ml（真实）" if v < 1.0 else "%d ml · %d%%" % [int(v), int(round(r * 100.0))]


func _on_focus(f: String) -> void:
	if _player and _player.has_method("set_tp_focus"):
		_player.call("set_tp_focus", f)
	_sync_from_systems()


func _on_zoom(v: float) -> void:
	if _player and _player.has_method("set_tp_distance"):
		_player.call("set_tp_distance", v)
	if _zoom_value:
		_zoom_value.text = "%.2f" % v


func _on_pan(dx: float, dy: float, dz: float) -> void:
	if _player and _player.has_method("tp_pan_step"):
		_player.call("tp_pan_step", dx, dy, dz)


func _on_autorot(on: bool) -> void:
	if _player:
		_player.set("tp_auto_rotate", on)


func _on_preset_input(ev: InputEvent, i: int) -> void:
	if not (ev is InputEventMouseButton) or not ev.pressed or _player == null:
		return
	var mb := ev as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		_player.call("save_tp_preset", i)
		_sync_from_systems()


func _apply_view_preset(index: int) -> void:
	if _player:
		_player.call("apply_tp_preset", index)
		_sync_from_systems()


var _last_mode: int = -1


func _build_reticle(root: Control) -> void:
	_reticle = Control.new()
	_reticle.name = "Reticle"
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reticle.draw.connect(_draw_reticle)
	root.add_child(_reticle)


func reticle_mode() -> String:
	## hidden / dot / cross。第一人称：空手小白点，持枪髋射十字准星，开镜隐藏（用机瞄）。
	## 手机和电脑同一套逻辑。载具第三人称不显示中心圆点。
	if _vehicle_system and _vehicle_system.has_method("is_drive_third") and bool(_vehicle_system.call("is_drive_third")):
		return "hidden"
	if _player == null or not bool(_player.call("is_control_mode")):
		return "hidden"
	if not _player.has_method("weapon_drawn") or not bool(_player.call("weapon_drawn")):
		return "dot"
	var ws: Node = _player.call("get_weapons") if _player.has_method("get_weapons") else null
	if _player.first_person and ws and (bool(ws.get("ads")) or float(ws.get("_ads_k")) > 0.45):
		return "hidden"
	return "cross"


func _draw_reticle() -> void:
	if _reticle == null:
		return
	var mode := reticle_mode()
	if mode == "hidden":
		return
	var cc: Vector2 = _reticle.size * 0.5
	if mode == "dot":
		_reticle.draw_circle(cc, 2.6, Color(1, 1, 1, 0.95))
	elif mode == "cross":
		var col := Color(1, 1, 1, 0.78)
		_reticle.draw_line(cc - Vector2(9, 0), cc + Vector2(9, 0), col, 1.2)
		_reticle.draw_line(cc - Vector2(0, 9), cc + Vector2(0, 9), col, 1.2)


func _process(_delta: float) -> void:
	if _player and _player.is_swimming() and _player.swim.options.get("player_depth_readout", false):
		# Depth at the swimmer's neck, independent of third-person camera lift.
		var depth: float = _player.swim.surface + _player.swim.options.get("swim_surface_draft", 1.18) - _player.global_position.y - 1.22
		_depth_readout.visible = depth > .05
		_depth_readout.text = "水深 %.1f 米" % depth
	else:
		_depth_readout.hide()
	if _player and _btn_fp and _quick_view:
		var available: bool = bool(_player.call("is_control_mode")) and _player.occupancy == ""
		_btn_fp.disabled = not available
		_btn_fp.text = "角色视角切换 · 第三人称" if _player.first_person else "角色视角切换 · 第一人称"
		_quick_view.visible = available and _player.touch_active and _btn_camera.visible
	if _speech_status and _speech_status.is_visible_in_tree():
		_refresh_speech()
	if _panel_settings.visible:
		_sync_time()
	_tick_debug_status(_delta)
	_tick_lift_debug()
	_layout_status_hint()
	if not _gut_seg_dirty.is_empty():
		_flush_gut_seg_dirty()
	if _ub_box and _ub_box.visible:
		_refresh_ub_box()
	if _surgery_hint_t > 0.0:
		_surgery_hint_t = maxf(0.0, _surgery_hint_t - _delta)
		if _surgery_hint_label:
			_surgery_hint_label.modulate.a = clampf(_surgery_hint_t / 0.4, 0.0, 1.0) if _surgery_hint_t < 0.4 else 1.0
			if _surgery_hint_t <= 0.0:
				_surgery_hint_label.visible = false
	if _reticle:
		_reticle.queue_redraw()
	if _wui:
		_wui.call("_refresh_ammo_hud")
	_refresh_player_hp()
	_refresh_world_hp(_delta)
	_refresh_corpse_drag_btn()
	_refresh_possess_aim(_delta)
	_refresh_bed_actions()
	_tick_prolapse_label()
	_sync_precision_sliders()
	if _panel_interact and _panel_interact.visible:
		_refresh_interact_actions()
	# 模式由任何途径改变（Tab / 按钮 / 脚本）都刷新状态栏
	if _player and "play_mode" in _player and int(_player.play_mode) != _last_mode:
		_last_mode = int(_player.play_mode)
		_sync_from_systems()
		_refresh_surgery_ui()
	if _vehicle_system:
		var occ = _vehicle_system.get("occupied")
		if occ:
			var th = occ.get("thrust")
			if th != null:
				if _thrust_lever and _thrust_lever.visible:
					_update_thrust_lever(float(th))
				if _thrust_bar and _thrust_bar.visible:
					_update_thrust_bar(float(th))
	# 缩放滑条跟随滚轮
	if _open == PanelId.CAMERA and _player and _zoom_slider and _player.has_method("get_tp_distance"):
		var d := float(_player.call("get_tp_distance"))
		if absf(_zoom_slider.value - d) > 0.005:
			_zoom_slider.set_value_no_signal(d)
			if _zoom_value:
				_zoom_value.text = "%.2f" % d


func _on_sens_changed(v: float) -> void:
	if _player and _player.has_method("set_mouse_sensitivity"):
		_player.call("set_mouse_sensitivity", v)
	if _sens_slider and absf(_sens_slider.value - v) > 1e-9:
		_sens_slider.value = v
	if _cam_sens_slider and absf(_cam_sens_slider.value - v) > 1e-9:
		_cam_sens_slider.value = v


func _on_touch_sens_changed(v: float) -> void:
	if _player and _player.has_method("set_touch_look_sensitivity"):
		_player.call("set_touch_look_sensitivity", v)


func _on_ads_toggle_changed(on: bool) -> void:
	if _player and _player.has_method("set_ads_toggle"):
		_player.call("set_ads_toggle", on)
	if _chk_ads_toggle:
		_chk_ads_toggle.text = "举枪瞄准：切换（关=长按）" if on else "举枪瞄准：长按（开=切换）"


func _on_no_reload_changed(on: bool) -> void:
	var s: Node = _settings()
	if s and s.has_method("set_no_reload"):
		s.call("set_no_reload", on)


func _on_infinite_reserve_changed(on: bool) -> void:
	var s := _settings()
	if s and s.has_method("set_infinite_reserve"):
		s.call("set_infinite_reserve", on)
	if _wui:
		_wui.call("refresh")


func _set_graphics_option(on: bool, key: String) -> void:
	var settings := _settings()
	if settings:
		settings.call("set_" + key, on)


func _sync_graphics_options() -> void:
	var settings := _settings()
	if settings:
		_quality_option.select(settings.quality_preset)
		for key in _graphics_buttons:
			_graphics_buttons[key].set_pressed_no_signal(settings.get(key))


func _sync_render_scale_ui() -> void:
	var s := _settings()
	if s == null or _res_option == null:
		return
	var sc := float(s.call("effective_render_scale"))
	var idx := 0
	if sc <= 0.6:
		idx = 2
	elif sc <= 0.85:
		idx = 1
	_res_option.set_block_signals(true)
	_res_option.select(idx)
	_res_option.set_block_signals(false)


func _on_render_scale_selected(idx: int) -> void:
	var s := _settings()
	if s == null:
		return
	var v := 1.0
	if idx == 1:
		v = 0.75
	elif idx == 2:
		v = 0.5
	s.call("set_render_scale", v)


func _bind_settings_changed() -> void:
	var s := _settings()
	if s and s.has_signal("changed") and not s.changed.is_connected(_on_settings_changed):
		s.changed.connect(_on_settings_changed)


func _on_settings_changed() -> void:
	_sync_render_scale_ui()
	_sync_graphics_options()
	_sync_ui_scale_ui()
	_sync_section_cap_ui()
	# 其它设置改动也可以顺带重排；UI 缩放变化时必须重排，否则逻辑可见区域已经变了。
	if _root_ui:
		_apply_layout()


func _sync_ui_scale_ui() -> void:
	var s := _settings()
	if s == null or _ui_scale_slider == null:
		return
	var sc := 1.0
	if s.has_method("effective_ui_scale"):
		sc = float(s.call("effective_ui_scale"))
	var pct := int(round(sc * 100.0))
	_ui_scale_slider.set_block_signals(true)
	_ui_scale_slider.value = float(pct)
	_ui_scale_slider.set_block_signals(false)
	if _ui_scale_value:
		_ui_scale_value.text = "%d%%" % pct


func _on_ui_scale_changed(v: float) -> void:
	var pct := int(round(v))
	if _ui_scale_value:
		_ui_scale_value.text = "%d%%" % pct
	var s := _settings()
	if s and s.has_method("set_ui_scale"):
		s.call("set_ui_scale", float(pct) / 100.0)
	# content_scale_factor 变化会改逻辑可见区域，立刻重排以免按钮和断面图错位。
	_apply_layout()


func _sync_section_cap_ui() -> void:
	var s := _settings()
	if s == null or _section_cap_slider == null:
		return
	var sc := 1.0
	if "section_cap_scale" in s:
		sc = float(s.get("section_cap_scale"))
	var pct := int(round(sc * 100.0))
	_section_cap_slider.set_block_signals(true)
	_section_cap_slider.value = float(pct)
	_section_cap_slider.set_block_signals(false)
	if _section_cap_value:
		_section_cap_value.text = "%d%%" % pct


func _on_section_cap_changed(v: float) -> void:
	var pct := int(round(v))
	if _section_cap_value:
		_section_cap_value.text = "%d%%" % pct
	var s := _settings()
	if s and s.has_method("set_section_cap_scale"):
		s.call("set_section_cap_scale", float(pct) / 100.0)


func camera_panel_open() -> bool:
	return _panel_camera != null and _panel_camera.visible


func gui_consumes_scroll(pos: Vector2) -> bool:
	## True when a scrollable HUD sheet under the cursor should keep the
	## mouse wheel (settings / map / weapon / vehicle / interact). The
	## camera panel does not consume it — wheel still dollies distance and
	## the zoom slider follows.
	if has_method("is_wheel_open") and bool(call("is_wheel_open")):
		return true
	if _open == PanelId.NONE or _open == PanelId.CAMERA:
		return false
	for panel in [_wardrobe, _panel_settings, _panel_map, _panel_vehicle, _panel_interact, _panel_weapon]:
		if panel and panel.visible and panel.get_global_rect().has_point(pos):
			return true
	return false


func _on_help_toggled(on: bool) -> void:
	_show_help = on
	if _help_label:
		_help_label.visible = on


func _on_mode_pressed(mode_id: String) -> void:
	_interact_mode = mode_id
	var o := _org()
	if o:
		o.call("set_interact_mode", "bayonet_short" if mode_id == "bayonet" else mode_id)
	# 网页：进入肚脐模式时相机切到腹部近景
	if mode_id == "navel" and _player and _player.has_method("is_display_mode") and bool(_player.call("is_display_mode")):
		_player.call("set_tp_focus", "belly")
	for id in _mode_buttons.keys():
		_style_button(_mode_buttons[id], id == mode_id)
	_refresh_interact_status()


func _refresh_interact_status() -> void:
	if _interact_status == null:
		return
	if _gut_seg_panel != null and _gut_seg_panel.visible:
		var tg := _target_org()
		if tg != null and tg.has_method("gut_segments") and tg.call("gut_segments") != _gut_seg_src:
			_rebuild_gut_seg_cells()
	var label := _interact_mode
	for m in INTERACT_MODES:
		if str(m["id"]) == _interact_mode:
			label = str(m["label"])
			break
	if _fist_box:
		_fist_box.visible = _interact_mode == "fist"
	if _blade_box:
		_blade_box.visible = _interact_mode == "bayonet" or _interact_mode == "bayonet_long"
	if _navel_box:
		_navel_box.visible = _interact_mode == "navel"
	if _interact_mode == "drag" or _interact_mode == "strike":
		_interact_status.text = "当前模式：%s（已接入：腹壁 + 体内肠道/子宫随之形变并回弹）" % label
	elif _interact_mode == "fist":
		_interact_status.text = "当前模式：拳交（按住拖动：往里推深入、左右倾斜；腹部随拳头鼓起，透视可见肠道被撑开）"
	elif _interact_mode == "bayonet" or _interact_mode == "bayonet_long":
		_interact_status.text = "当前模式：%s（点腹部选入口 → 按住刀柄往里推；刺破留伤口、肠道受伤变红%s）" % [label, "，长刀可刺穿背部" if _interact_mode == "bayonet_long" else ""]
	elif _interact_mode == "navel":
		_interact_status.text = "当前模式：肚脐（她用右手食指插入自己的肚脐：按住往里拖=插深，往外=拔出；0.5 处指尖接触，越深肚脐被撑得越深越大）"
	else:
		_interact_status.text = "当前模式：%s" % label


func _on_reset_camera() -> void:
	if _player and _player.has_method("reset_camera"):
		_player.call("reset_camera")


func _on_toggle_fp() -> void:
	if _player:
		_player.call("toggle_control_view")
		_sync_from_systems()


func _on_toggle_play_mode() -> void:
	if _player and _player.has_method("toggle_play_mode"):
		_player.call("toggle_play_mode")
		_sync_from_systems()


func _sec() -> RefCounted:
	if _player and _player.has_method("get_secondary"):
		return _player.call("get_secondary")
	return null


# ------------------------------------------------------------------ 触屏 / 手机布局
## 网页 touchUi：(pointer: coarse) || maxTouchPoints > 0 || 窄屏。这里：移动平台或有触摸屏。
static func is_touch_device() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios") or DisplayServer.is_touchscreen_available()


static func is_mobile_os() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")


func set_touch_ui(on: bool) -> void:
	touch_ui = on
	if _chk_touch and _chk_touch.button_pressed != on:
		_chk_touch.set_pressed_no_signal(on)
	if _touch:
		_touch.call("set_enabled", on)
	_touchify(_root_ui, on)
	_apply_layout()
	_sync_flight_mode_ui()
	_refresh_vehicle_touch()


## 触屏「切换」按钮放在顶部按钮 + 状态提示下面（不遮挡）
func touch_top_y() -> float:
	var y := 0.0
	for c in [_btn_interact, _status]:
		var ctl := c as Control
		if ctl and ctl.is_visible_in_tree():
			y = maxf(y, ctl.get_global_rect().end.y)
	return y + 8.0


func get_touch_controls() -> Control:
	return _touch


## 测试 / 截图：模拟手机（DPI 缩放 + 安全区）
func debug_force_mobile(scale: float, safe_px: Vector4 = Vector4.ZERO) -> void:
	_mobile_scale = scale
	_debug_safe = safe_px
	_apply_ui_scale()
	set_touch_ui(true)


## 手机：按屏幕 DPI 设界面缩放（Android 160dpi = 1x），canvas_items + expand 下逻辑尺寸 = 窗口 / 缩放
func _apply_ui_scale() -> void:
	var win := get_window()
	if win == null:
		return
	var s := _mobile_scale
	if s <= 0.0 and is_mobile_os():
		s = clampf(float(DisplayServer.screen_get_dpi()) / 160.0, 1.0, 4.0)
	if s <= 0.0:
		var base := Vector2i(int(ProjectSettings.get_setting("display/window/size/viewport_width", 1280)), int(ProjectSettings.get_setting("display/window/size/viewport_height", 720)))
		if win.content_scale_size != base:
			win.content_scale_size = base
		_apply_ui_scale_factor(win)
		return
	var want := Vector2i(maxi(320, int(win.size.x / s)), maxi(320, int(win.size.y / s)))
	if win.content_scale_size != want:
		win.content_scale_size = want
	_apply_ui_scale_factor(win)


func _apply_ui_scale_factor(win: Window = null) -> void:
	if win == null:
		win = get_window()
	if win == null:
		return
	var factor := 1.0
	var s := _settings()
	if s and s.has_method("effective_ui_scale"):
		factor = float(s.call("effective_ui_scale"))
	if not is_equal_approx(win.content_scale_factor, factor):
		win.content_scale_factor = factor


func _compute_safe() -> Vector4:
	if _debug_safe != null:
		return _debug_safe
	if not is_mobile_os():
		return Vector4.ZERO
	var sa := DisplayServer.get_display_safe_area()
	var scr := DisplayServer.screen_get_size()
	var win := get_window()
	var k := float(win.size.x) / maxf(1.0, get_viewport().get_visible_rect().size.x)
	return Vector4(sa.position.x, sa.position.y, scr.x - sa.end.x, scr.y - sa.end.y) / maxf(0.01, k)


## 菜单由 _style_menu_node 独立控制尺寸，保留其他 HUD 控件的原有触屏布局。
func _touchify(n: Node, on: bool) -> void:
	if n == null:
		return
	if n.has_meta("menu_height"):
		return
	if n is BaseButton or n is HSlider:
		var c := n as Control
		if not c.has_meta("min0"):
			c.set_meta("min0", c.custom_minimum_size)
		var m0: Vector2 = c.get_meta("min0")
		if on:
			c.custom_minimum_size = Vector2(m0.x, maxf(m0.y, 30.0 if n is BaseButton else 26.0))
		else:
			c.custom_minimum_size = m0
	for ch in n.get_children():
		_touchify(ch, on)


## 把面板内容放进滚动容器（参数列表长，手机上可滚动）
func _wrap_scroll(p: PanelContainer) -> void:
	if p.get_child_count() == 0 or p.get_child(0) is ScrollContainer:
		return
	var content := p.get_child(0)
	p.remove_child(content)
	var sc := ScrollContainer.new()
	style_menu_scroll(sc, p)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	_menu_content(sc, content)
	(content as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL


var _menu_preferences: VBoxContainer
var _menu_scrolls: Array[ScrollContainer] = []


# 只折叠外层，模式切换和动态列表仍独立管理子控件。
func _menu_group(parent: Control, title: String) -> VBoxContainer:
	var group := VBoxContainer.new()
	group.set_meta("menu_group", title)
	var header := Button.new()
	header.toggle_mode = true
	header.focus_mode = Control.FOCUS_NONE
	header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.add_theme_font_size_override("font_size", 18)
	header.add_theme_color_override("font_disabled_color", Color(0.78, 0.86, 0.98))
	header.custom_minimum_size.y = 54
	_style_button(header, false)
	group.add_child(header)
	var content := VBoxContainer.new()
	group.add_child(content)
	header.toggled.connect(func(_on: bool): _sync_group(group))
	_sync_group(group)
	parent.add_child(group)
	return content


func _sync_group(group: VBoxContainer) -> void:
	var header := group.get_child(0) as Button
	var settings := _settings()
	var fold := not settings or bool(settings.menu_collapsible)
	var arrow := "▼  " if header.button_pressed else "▶  "
	header.disabled = not fold
	header.text = (arrow if fold else "") + str(group.get_meta("menu_group"))
	group.get_child(1).visible = not fold or header.button_pressed


func _build_menu_preferences(s: Node) -> void:
	_check(_menu_preferences, "宽松触屏布局", s.menu_roomy, _set_menu_option.bind("menu_roomy"))
	_check(_menu_preferences, "允许折叠菜单", s.menu_collapsible, _set_menu_option.bind("menu_collapsible"))
	_menu_dimension("滚动条宽度（像素）", 26, 48, s.menu_scroll_width, "menu_scroll_width")
	_menu_dimension("菜单间距（像素）", 6, 18, s.menu_spacing, "menu_spacing")
	var exact := _check(_menu_preferences, "赋值模式", s.numeric_input_mode, s.set_numeric_input_mode)
	exact.name = "NumericInputMode"
	numeric_input.set_mode(s.numeric_input_mode)
	s.numeric_input_mode_changed.connect(numeric_input.set_mode)
	s.numeric_input_mode_changed.connect(exact.set_pressed_no_signal)
	# HUD 先于 GameSettings 入树，存档与默认值不同时才需要重排。
	if s.menu_scroll_width != 34:
		_refresh_menu_layout("menu_scroll_width")
	if not s.menu_collapsible:
		_refresh_menu_layout("menu_collapsible")
	if not s.menu_roomy or s.menu_spacing != 10:
		_refresh_menu_layout("menu_roomy")


# 拖动时仅预览读数，松手后再重排，避免滑块在手指下移动。
func _menu_dimension(label: String, lo: int, hi: int, value: int, key: String) -> void:
	var row := _slider_row(_menu_preferences, label, lo, hi, 1, value, Callable(), key)
	var slider: HSlider = row[0]
	slider.drag_started.connect(func(): slider.set_meta("dragging", true))
	slider.value_changed.connect(func(v: float):
		if not slider.get_meta("dragging", false):
			_set_menu_option(v, key))
	slider.drag_ended.connect(func(changed: bool):
		slider.set_meta("dragging", false)
		if changed:
			_set_menu_option(slider.value, key))


func _set_menu_option(value: Variant, key: String) -> void:
	var s := _settings()
	s.set(key, value if value is bool else roundi(value))
	s.save_cfg()
	_refresh_menu_layout(key)


func _refresh_menu_layout(key: String) -> void:
	var s := _settings()
	for sc in _menu_scrolls:
		if key == "menu_scroll_width":
			_set_scroll_width(sc, s.menu_scroll_width)
			continue
		for node in sc.find_children("*", "Control", true, false):
			if key == "menu_collapsible":
				if node.has_meta("menu_group"):
					_sync_group(node)
			elif node is Container or (key == "menu_roomy" and node.has_meta("menu_height")):
				_menu_size(node, s.menu_roomy, s.menu_spacing)


func style_menu_scroll(sc: ScrollContainer, panel: PanelContainer = null) -> void:
	if panel != null:
		var panel_style := panel.get_theme_stylebox("panel").duplicate() as StyleBox
		# The scroll track touches the outside edge. Keep the opposite inset.
		panel_style.content_margin_right = 0
		panel.add_theme_stylebox_override("panel", panel_style)
	sc.layout_direction = Control.LAYOUT_DIRECTION_LTR
	sc.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	if sc not in _menu_scrolls:
		_menu_scrolls.append(sc)
	var settings := _settings()
	var width := int(settings.menu_scroll_width) if settings else 34
	_set_scroll_width(sc, width)
	for bar in [sc.get_v_scroll_bar(), sc.get_h_scroll_bar()]:
		var vertical := bar is VScrollBar
		for key in ["grabber", "grabber_highlight", "grabber_pressed"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color(.45,.62,.77) if key == "grabber" else Color(.69,.86,1.)
			style.set_corner_radius_all(9)
			if vertical:
				style.content_margin_top = 24
				style.content_margin_bottom = 24
			else:
				style.content_margin_left = 24
				style.content_margin_right = 24
			bar.add_theme_stylebox_override(key, style)


func _set_scroll_width(sc: ScrollContainer, width: int) -> void:
	for bar in [sc.get_v_scroll_bar(), sc.get_h_scroll_bar()]:
		var vertical := bar is VScrollBar
		bar.custom_minimum_size = Vector2(width, 0) if vertical else Vector2(0, width)
		# ScrollContainer reserves the scrollbar's theme minimum, even when
		# the actual control is wider due to custom_minimum_size.
		for key in ["scroll", "scroll_focus"]:
			var track := StyleBoxFlat.new()
			track.bg_color = Color(.13, .18, .24, .8)
			track.set_corner_radius_all(9)
			track.set_content_margin(SIDE_LEFT if vertical else SIDE_TOP, width)
			bar.add_theme_stylebox_override(key, track)
	sc.queue_sort()


func _menu_content(sc: ScrollContainer, content: Control) -> void:
	var margin := MarginContainer.new()
	margin.name = "MenuMargin"
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(margin)
	_style_menu_node(margin, sc)
	margin.add_child(content)


func _menu_size(n: Control, roomy: bool, gap: int) -> void:
	if n is MarginContainer and n.name == "MenuMargin":
		n.add_theme_constant_override("margin_right", gap)
	elif n is VBoxContainer:
		n.add_theme_constant_override("separation", gap if roomy else 4)
	elif n is GridContainer:
		n.add_theme_constant_override("h_separation", gap if roomy else 4)
		n.add_theme_constant_override("v_separation", gap if roomy else 4)
	elif n is TabContainer:
		n.get_tab_bar().custom_minimum_size.y = 50 if roomy else 44
	elif n.has_meta("menu_height"):
		n.custom_minimum_size = Vector2(0, maxf(n.get_meta("menu_height"), 50 if roomy else 36))


# 入树时逐层挂接，静态行和后续动态添加的行只初始化一次。
func _style_menu_node(n: Node, sc: ScrollContainer) -> void:
	if not n is Control or n.has_meta("menu_styled"):
		return
	n.set_meta("menu_styled", true)
	if n is Container:
		n.child_entered_tree.connect(_style_menu_node.bind(sc))
		if n is GridContainer:
			n.columns = mini(n.columns, 2)
	elif n is Label and not n.has_meta("menu_value"):
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		n.custom_minimum_size.x = 0
	elif n is Button or n is HSlider or n is SpinBox:
		n.set_meta("menu_height", n.custom_minimum_size.y)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if n is Button:
			n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			if n is OptionButton:
				n.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
		if not n is SpinBox:
			_hook_menu_drag_scroll(sc, n)
	if (n is Label or n is Button) and n.get_theme_font_size("font_size") < 14:
		n.add_theme_font_size_override("font_size", 14)
	var s := _settings()
	_menu_size(n, not s or bool(s.menu_roomy), int(s.menu_spacing) if s else 10)


func _panel_scroll(p: PanelContainer) -> ScrollContainer:
	return p.get_child(0) as ScrollContainer if p.get_child_count() > 0 else null


## 触摸点是否落在 HUD 控件上（交给 GUI，不当作场景手势）
func point_over_ui(pos: Vector2) -> bool:
	if _root_ui and _root_ui.is_visible_in_tree():
		var overlay := _root_ui.get_node_or_null("TrafficOverlay") as Control
		if overlay and overlay.visible and overlay.mouse_filter == Control.MOUSE_FILTER_STOP:
			return true
	if _root_ui == null or not _root_ui.visible:
		return false
	return _over(_root_ui, pos, get_viewport().get_visible_rect().size)


## 0.4.06：只挡住真正可点的控件（按钮 / 滑条 / 输入框 / 打开的面板），
## 忽略手术工具条空边或半透明大容器对腹部点击的误挡。
func point_over_interactive(pos: Vector2) -> bool:
	if _root_ui == null or not _root_ui.visible:
		return false
	return _over_interactive(_root_ui, pos)


func _over_interactive(n: Node, pos: Vector2) -> bool:
	for ch in n.get_children():
		var c := ch as Control
		if c == null or not c.visible:
			continue
		var r := c.get_global_rect()
		if r.size.x < 2.0 or r.size.y < 2.0:
			r.size = Vector2(maxf(r.size.x, c.custom_minimum_size.x), maxf(r.size.y, c.custom_minimum_size.y))
		var interactive := c is BaseButton or c is Range or c is TextEdit or c is LineEdit or c is ItemList or c is NumericInput.TapSurface
		# 打开的设置 / 地图 / 面板：整块都算交互
		var panel := c is PanelContainer or c is Panel
		if r.grow(6.0).has_point(pos) and (interactive or (panel and c.visible and r.size.x > 80.0 and r.size.y > 80.0 and c.mouse_filter == Control.MOUSE_FILTER_STOP)):
			# 手术工具条本身是 HBox，不要整条吞点击；只认上面的按钮（interactive）
			if c == _surgery_bar or c == _surgery_cut_bar:
				pass
			else:
				return true
		if _over_interactive(c, pos):
			return true
	return false


func _over(n: Node, pos: Vector2, vp: Vector2) -> bool:
	for ch in n.get_children():
		var c := ch as Control
		if c == null or not c.visible:
			continue
		var r := c.get_global_rect()
		if r.size.x < 2.0 or r.size.y < 2.0:
			r.size = Vector2(maxf(r.size.x, c.custom_minimum_size.x), maxf(r.size.y, c.custom_minimum_size.y))
		if c.mouse_filter == Control.MOUSE_FILTER_STOP and r.size.x < vp.x * 0.98 and r.grow(8.0).has_point(pos):
			return true
		if _over(c, pos, vp):
			return true
	return false


## 响应式布局：
##   PC / 横屏：原布局（左上 设置 / 地图，右上 摄像机 / 互动，面板在下方），高度不够时面板内滚动；
##   手机竖屏（触屏且逻辑宽度 < 640，网页 sm 断点）：面板变成底部抽屉（左右铺满，最高半屏，可滚动，「收起」把手）；
##   触屏时顶栏按钮 48px 高；所有位置都加上安全区（刘海 / 圆角 / 手势条）。
func _apply_layout() -> void:
	if _root_ui == null:
		return
	_apply_ui_scale()
	var v := get_viewport().get_visible_rect().size
	_safe = _compute_safe()
	compact = touch_ui and v.x < 640.0
	if _touch:
		_touch.set("safe", _safe)
	var bw := (60.0 if compact else 72.0) if touch_ui else 80.0
	var bh := 48.0 if touch_ui else 32.0
	var stacked := v.x - _safe.x - _safe.z < 7 * bw + 80
	for b in [_btn_settings, _btn_map, _btn_vehicle, _btn_weapon, _btn_xray, _btn_camera, _quick_view, _btn_interact]:
		if b == null:
			continue
		b.custom_minimum_size = Vector2(bw, bh)
		b.add_theme_font_size_override("font_size", 16 if touch_ui else 15)
	var sl := _safe.x + 16.0
	var st := _safe.y + 16.0
	var sr := _safe.z + 16.0
	var sb := _safe.w + 16.0
	_btn_settings.position = Vector2(sl, st)
	_btn_map.position = Vector2(sl + bw + 8.0, st)
	if _btn_vehicle:
		_btn_vehicle.position = Vector2(sl + (bw + 8.0) * 2.0, st)
	var right_bar := _btn_camera.get_parent() as Control
	right_bar.offset_right = -sr
	right_bar.offset_left = -sr - (bw * 3.0 + 16.0)
	_chrome_extra_y = bh + 6.0 if stacked else 0.0
	var right_top := st + _chrome_extra_y
	right_bar.offset_top = right_top
	right_bar.offset_bottom = right_top + bh
	if has_method("_refresh_vehicle_touch"):
		_refresh_vehicle_touch()
	_refresh_surgery_ui()
	_status.position = Vector2(sl, right_top + bh + 8.0)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if compact else TextServer.AUTOWRAP_OFF
	_status.size = Vector2(v.x - sl - sr, 0) if compact else Vector2.ZERO
	var top := right_top + bh + 40.0  # PC 默认 = 88
	if _wardrobe:
		_wardrobe.position = Vector2(sl, right_top + bh + 8.)
		_wardrobe.size = Vector2(minf(560., v.x - sl - sr), v.y - _safe.w - _wardrobe.position.y - 12.)
	var open_p: PanelContainer = null
	for p in [_panel_settings, _panel_map, _panel_vehicle, _panel_interact, _panel_camera, _panel_weapon]:
		var panel := p as PanelContainer
		if panel.visible:
			open_p = panel
		var sc := _panel_scroll(panel)
		panel.custom_minimum_size.x = 0
		var right_side := panel == _panel_interact or panel == _panel_camera or panel == _panel_weapon
		var panel_top := top
		if panel == _panel_settings and _btn_surgery_enter and _btn_surgery_enter.visible:
			panel_top = maxf(top, _btn_surgery_enter.get_global_rect().end.y + 8.0)
		if compact:
			var h := maxf(100.0, minf((v.y - _safe.y - _safe.w) * 0.65, v.y - _safe.w - right_top - bh - 64))
			panel.anchor_left = 0.0
			panel.anchor_right = 1.0
			panel.anchor_top = 1.0
			panel.anchor_bottom = 1.0
			panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
			panel.offset_left = _safe.x + 8.0
			panel.offset_right = -(_safe.z + 8.0)
			panel.offset_bottom = -(_safe.w + 8.0)
			panel.offset_top = panel.offset_bottom - h
			if sc:
				sc.custom_minimum_size = Vector2(0, h - 24.0)
		else:
			var h2 := minf(540.0, maxf(100.0, v.y - panel_top - sb - 24.0))
			panel.grow_vertical = Control.GROW_DIRECTION_END
			if right_side:
				panel.anchor_left = 1.0
				panel.anchor_right = 1.0
				panel.anchor_top = 0.0
				panel.anchor_bottom = 0.0
				panel.offset_left = -sr - 264.0
				panel.offset_right = -sr
				panel.offset_top = panel_top
				panel.offset_bottom = panel_top
			else:
				panel.anchor_left = 0.0
				panel.anchor_right = 0.0
				panel.anchor_top = 0.0
				panel.anchor_bottom = 0.0
				panel.offset_left = sl
				panel.offset_top = panel_top
				panel.offset_right = sl
				panel.offset_bottom = panel_top
			if sc:
				sc.custom_minimum_size = Vector2(minf(340, v.x - sl - sr - 28), h2)
	if _wui:
		_wui.call("layout_ammo", _safe, touch_ui)
	_layout_health_ui(_safe, touch_ui)
	if _btn_sheet_close:
		_btn_sheet_close.visible = compact and open_p != null
		if _btn_sheet_close.visible:
			_btn_sheet_close.position = Vector2(v.x - _safe.z - 8.0 - 96.0, v.y + open_p.offset_top - 52.0)


# ------------------------------------------------------------------ 武器
func _bind_weapons() -> void:
	if _player == null or not _player.has_method("get_weapons") or _wui == null:
		return
	var ws: Node = _player.call("get_weapons")
	if ws == null or _wui.get("weapons") == ws:
		return
	_wui.set("weapons", ws)
	wheel.set("weapons", ws)
	var cb := func(_a = null, _b = null, _c = null): _wui.call("refresh")
	for sig in ["weapon_changed", "ammo_changed", "reloaded"]:
		ws.connect(sig, cb)
	wheel.connect("picked", func(id: String): ws.call("select", id))
	_wui.call("rebuild")


func toggle_weapon_panel() -> void:
	# 武器菜单已并入互动，不再单独打开顶栏武器面板。
	_toggle_panel(PanelId.INTERACT)


func is_map_open() -> bool:
	## 俯视地图或地图面板打开时，隐藏血条和角色交互按键。
	if _overhead_ui and _overhead_ui.visible:
		return true
	if _open == PanelId.MAP:
		return true
	var g := _game()
	if g and g.get("map_view") and bool(g.get("map_view").get("is_open")):
		return true
	return false


func should_hide_weapon_ui() -> bool:
	# 打开地图菜单或俯视选点时不显示弹药 HUD / 武器界面。
	return is_map_open()


func _to_wheel_local(p: Vector2) -> Vector2:
	if wheel == null or not wheel.is_inside_tree():
		return p
	var xf := wheel.get_global_transform_with_canvas()
	return xf.affine_inverse() * p


func open_weapon_wheel(origin: Variant = null) -> void:
	if wheel and not _ui_hidden:
		# 轮盘固定在屏幕中央。origin 忽略（兼容旧的按钮按下点调用）。
		wheel.call("open", null)


func close_weapon_wheel(apply: bool = true) -> Variant:
	return wheel.call("close", apply) if wheel else null


func is_wheel_open() -> bool:
	return wheel != null and bool(wheel.get("is_open"))


func weapon_wheel_point(p: Vector2) -> void:
	if wheel:
		wheel.call("point_at", _to_wheel_local(p))


func weapon_wheel_drag(rel_from_press: Vector2) -> void:
	if wheel and wheel.has_method("set_vec"):
		wheel.call("set_vec", rel_from_press)


## 手机菜单：从按钮上按下后拖动应滚动面板，只有几乎没移动的单击才触发按钮。
var _menu_scroll_from: Vector2 = Vector2.ZERO
var _menu_scroll_dragging: bool = false
var _menu_slider_dragging := false
var _menu_slider_start := 0.0
const MENU_DRAG_PX := 10.0


func _hook_menu_drag_scroll(sc: ScrollContainer, control: Control) -> void:
	control.set_meta("menu_scroll_hooked", true)
	control.gui_input.connect(_on_menu_scroll_input.bind(sc, control))


func _on_menu_scroll_input(event: InputEvent, sc: ScrollContainer, w: Control) -> void:
	if sc == null or w == null:
		return
	var pos := Vector2.ZERO
	var rel := Vector2.ZERO
	var down := false
	var up := false
	var moving := false
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		pos = st.position
		down = st.pressed
		up = not st.pressed
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		pos = sd.position
		rel = sd.relative
		moving = true
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		pos = mb.position
		down = mb.pressed
		up = not mb.pressed
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		var mm := event as InputEventMouseMotion
		pos = mm.position
		rel = mm.relative
		moving = true
	else:
		return
	# 触屏会同时派发模拟鼠标事件。已由触摸处理的滑条不重复接收模拟点击。
	if event.device == InputEvent.DEVICE_ID_EMULATION and event is InputEventMouse:
		if w is HSlider:
			w.accept_event()
		return
	# 方向锁定后，滚动造成的局部坐标变化不会切换手势。
	var slider := w as HSlider
	if slider and not slider.editable:
		slider = null
	if down:
		_menu_scroll_from = pos
		_menu_scroll_dragging = false
		_menu_slider_dragging = false
		if slider:
			_menu_slider_start = slider.value
			w.accept_event()
		return
	if moving and not _menu_scroll_dragging and not _menu_slider_dragging:
		var delta := pos - _menu_scroll_from
		if delta.length() > MENU_DRAG_PX:
			if slider and absf(delta.x) >= absf(delta.y):
				_menu_slider_dragging = true
				slider.drag_started.emit()
			else:
				_menu_scroll_dragging = true
				w.notification(Control.NOTIFICATION_SCROLL_BEGIN)
	if _menu_scroll_dragging:
		if moving:
			sc.scroll_vertical -= roundi(rel.y)
		if up:
			w.notification(Control.NOTIFICATION_SCROLL_END)
			_menu_scroll_dragging = false
		w.accept_event()
	elif slider:
		# 按下时暂不赋值，确认横拖或轻点后才调节。保留时钟和天气的拖动提交信号。
		w.accept_event()
		if up and not _menu_slider_dragging:
			slider.drag_started.emit()
		if _menu_slider_dragging or up:
			var radius := slider.get_theme_icon("grabber").get_width() * 0.5
			slider.ratio = clampf((pos.x - radius) / maxf(1, slider.size.x - 2 * radius), 0, 1)
		if up:
			_menu_slider_dragging = false
			slider.drag_ended.emit(not is_equal_approx(_menu_slider_start, slider.value))


func _flight_mode_id() -> String:
	var s := _settings()
	if s and "flight_control_mode" in s:
		var m := str(s.get("flight_control_mode"))
		if m in ["slider", "stick", "buttons"]:
			return m
	return "slider"


func _is_flight_slider_mode() -> bool:
	var s := _settings()
	if s and s.has_method("is_flight_slider_mode"):
		return bool(s.call("is_flight_slider_mode"))
	return _flight_mode_id() == "slider"


func _is_flight_stick_mode() -> bool:
	var s := _settings()
	if s and s.has_method("is_flight_stick_mode"):
		return bool(s.call("is_flight_stick_mode"))
	return _flight_mode_id() == "stick"


func _is_flight_buttons_mode() -> bool:
	return _flight_mode_id() == "buttons"


func _sync_flight_mode_ui() -> void:
	var show := touch_ui or is_mobile_os()
	if _flight_mode_row:
		_flight_mode_row.visible = show
		_flight_group.visible = show
	if _flight_mode_option == null:
		return
	var m := _flight_mode_id()
	var idx := 0
	if m == "stick":
		idx = 1
	elif m == "buttons":
		idx = 2
	if _flight_mode_option.selected != idx:
		_flight_mode_option.select(idx)


func _on_flight_mode_selected(idx: int) -> void:
	var s := _settings()
	var mode := "slider"
	if idx == 1:
		mode = "stick"
	elif idx == 2:
		mode = "buttons"
	if s and s.has_method("set_flight_control_mode"):
		s.call("set_flight_control_mode", mode)
	_refresh_vehicle_touch()
	if _touch:
		_touch.queue_redraw()


func _settings() -> Node:
	var g := get_parent()
	return g.get_node_or_null("GameSettings") if g else null


func _sync_bullet_cam_ui() -> void:
	var s := _settings()
	if s == null:
		return
	if _chk_bullet_cam:
		_chk_bullet_cam.set_pressed_no_signal(bool(s.get("bullet_cam_enabled")))
	if _cam_chance_slider:
		_cam_chance_slider.set_value_no_signal(float(s.get("bullet_cam_chance")) * 100.0)
	if _cam_chance_value:
		_cam_chance_value.text = "%d%%" % int(round(float(s.get("bullet_cam_chance")) * 100.0))
	if _chk_bullet_hole:
		_chk_bullet_hole.set_pressed_no_signal(bool(s.get("bullet_hole_penetrate")))


func _on_bullet_cam_toggled(on: bool) -> void:
	var s := _settings()
	if s:
		s.call("set_bullet_cam_enabled", on)


func _on_bullet_cam_chance(v: float) -> void:
	if _cam_chance_value:
		_cam_chance_value.text = "%d%%" % int(round(v))
	var s := _settings()
	if s:
		s.call("set_bullet_cam_chance", v / 100.0)


func _on_show_collision_toggled(on: bool) -> void:
	var g := get_parent()
	if g and g.has_method("set_show_collision"):
		g.call("set_show_collision", on)


func is_settings_open() -> bool:
	return _open == PanelId.SETTINGS


func _build_debug_status(root: Control) -> void:
	_debug_status = Label.new()
	_debug_status.name = "DebugStatusBadge"
	_debug_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_debug_status.add_theme_font_size_override("font_size", 13)
	_debug_status.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_debug_status.add_theme_constant_override("outline_size", 5)
	root.add_child(_debug_status)
	_debug_status.visible = _chk_debug_status.button_pressed


func _on_debug_status_toggled(on: bool) -> void:
	var settings := _settings()
	if settings:
		settings.call("set_debug_status_overlay", on)
	_debug_status_elapsed = DEBUG_STATUS_INTERVAL
	_tick_debug_status(0.0)


func _tick_debug_status(delta: float) -> void:
	if _debug_status == null or not _chk_debug_status.button_pressed:
		if _debug_status:
			_debug_status.hide()
		return
	_debug_status_elapsed += delta
	if _debug_status_elapsed >= DEBUG_STATUS_INTERVAL:
		_debug_status_elapsed = 0.0
		var fps := Engine.get_frames_per_second()
		var mode := "观察" if _player and _player.call("is_display_mode") else "控制"
		if is_endoscope_active():
			mode = "内窥镜"
		elif is_surgery_active():
			mode = "手术"
		elif is_vagina_active():
			mode = "阴道互动"
		elif is_map_open():
			mode = "地图"
		var org := _org()
		var rig := ""
		if org:
			rig = " · OrganRig %.1f ms" % (float(org.get("last_step_usec")) * 0.001)
		var xray := _btn_xray.button_pressed
		var status_text := "%d FPS · %.1f ms%s\n%s · %s · 透视%s" % [
			fps, 1000.0 / maxf(fps, 1.0), rig, _build_version, mode, "开" if xray else "关",
		]
		var settings := _settings()
		if settings:
			var clock = settings.clock
			status_text += "\n第 %d 日 %s · %.1f× · %s" % [clock.day,_hm(int(clock.seconds/60.)),clock.speed,clock.weather.status()]
		if _debug_status.text != status_text:
			_debug_status.text = status_text
			_debug_status.size = Vector2.ZERO
	_place_debug_status()


func _layout_status_hint() -> void:
	if not _status.visible:
		return
	var top := _safe.y + _chrome_extra_y + (72.0 if touch_ui else 56.0)
	var entry := _btn_vagina_enter if _btn_vagina_enter.visible else _btn_surgery_enter
	if entry.visible:
		top = maxf(top, entry.get_global_rect().end.y + 8.0)
	_status.position.y = top
	# The settings panel occupies this area while it is open.
	_status.modulate.a = 0.0 if is_settings_open() else 1.0


func _place_debug_status() -> void:
	var right := get_viewport().get_visible_rect().size.x - _safe.z - 16.0
	var top := _safe.y + _chrome_extra_y + (72.0 if touch_ui else 56.0)
	if _btn_enter_exit.visible:
		top = maxf(top, _btn_enter_exit.get_global_rect().end.y + 8.0)
	if _btn_place_clone.visible:
		top = maxf(top, _btn_place_clone.get_global_rect().end.y + 8.0)
	_debug_status.position = Vector2(right - _debug_status.size.x, top)
	var monitor := endoscope_ui.get("view_frame") as Control if endoscope_ui else null
	var covered := monitor != null and monitor.visible and monitor.get_global_rect().intersects(_debug_status.get_global_rect())
	_debug_status.visible = not covered and _open != PanelId.INTERACT and _open != PanelId.CAMERA and _open != PanelId.WEAPON


func _on_lift_debug_toggled(on: bool) -> void:
	var s := _settings()
	if s and s.has_method("set_debug_lift_overlay"):
		s.call("set_debug_lift_overlay", on)
	_ensure_lift_debug_label()
	if _lift_debug_label:
		_lift_debug_label.visible = on


func _ensure_lift_debug_label() -> void:
	if _lift_debug_label != null and is_instance_valid(_lift_debug_label):
		return
	var lab := Label.new()
	lab.name = "LiftDebugOverlay"
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.add_theme_font_size_override("font_size", 15)
	lab.add_theme_color_override("font_color", Color(0.95, 0.98, 0.7, 1.0))
	lab.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	lab.add_theme_constant_override("outline_size", 4)
	lab.z_index = 80
	_root_ui.add_child(lab)
	_lift_debug_label = lab


func _tick_lift_debug() -> void:
	var s := _settings()
	var on := s != null and bool(s.get("debug_lift_overlay"))
	if _chk_lift_debug and _chk_lift_debug.button_pressed != on and not _chk_lift_debug.has_focus():
		_chk_lift_debug.set_pressed_no_signal(on)
	if not on:
		if _lift_debug_label:
			_lift_debug_label.visible = false
		return
	_ensure_lift_debug_label()
	if _lift_debug_label == null:
		return
	_lift_debug_label.visible = true
	var txt := "插入调试：无钢球"
	var player = _player
	if player and player.has_method("get_vagina_mode"):
		var vm = player.call("get_vagina_mode")
		var ctl = vm.call("tool_controller") if vm and vm.has_method("tool_controller") else null
		if ctl and ctl.has_method("debug_insert_state"):
			var d: Dictionary = ctl.call("debug_insert_state")
			txt = "插入调试\n分支 %s\nthrough_cervix %s  caught %s  latch %s\ndesired %.1f mm\ndepth   %.1f mm\ncontact0 %.1f mm\nlift    %.1f / %.1f mm\n钳制 %s" % [
				str(d.get("branch", "?")),
				"是" if bool(d.get("through_cervix", false)) else "否",
				"是" if bool(d.get("caught", false)) else "否",
				"是" if bool(d.get("latch", false)) else "否",
				float(d.get("desired", 0.0)) * 1000.0,
				float(d.get("depth", 0.0)) * 1000.0,
				float(d.get("contact0", 0.0)) * 1000.0,
				float(d.get("lift", 0.0)) * 1000.0,
				float(d.get("lift_max", 0.2)) * 1000.0,
				str(d.get("clamp", "无")),
			]
	_lift_debug_label.text = txt
	_lift_debug_label.size = Vector2.ZERO
	var v := get_viewport().get_visible_rect().size
	var top := _safe.y + (120.0 if touch_ui else 104.0)
	if _debug_status.visible:
		top = maxf(top, _debug_status.get_global_rect().end.y + 8.0)
	elif _btn_enter_exit.visible:
		top = maxf(top, _btn_enter_exit.get_global_rect().end.y + 8.0)
	if is_vagina_active():
		# 断面小窗和开关在右侧，插入调试接在它们下方。
		top = maxf(top, _safe.y + 380.0)
	_lift_debug_label.position = Vector2(v.x - _safe.z - 16.0 - _lift_debug_label.size.x, top)
	if is_endoscope_active():
		var monitor: Control = endoscope_ui.get("view_frame")
		var tools: Control = endoscope_ui.get("tool_box")
		var rect := _lift_debug_label.get_global_rect()
		_lift_debug_label.visible = not (monitor.visible and rect.intersects(monitor.get_global_rect())) \
			and not (tools.visible and rect.intersects(tools.get_global_rect()))


func _on_restore_body_pressed() -> void:
	var g := get_parent()
	if g and g.has_method("restore_all_bodies"):
		var n := int(g.call("restore_all_bodies"))
		if _status:
			_status.text = "已复原 %d 个身体" % n


func _on_bullet_hole_toggled(on: bool) -> void:
	var s := _settings()
	if s and s.has_method("set_bullet_hole_penetrate"):
		s.call("set_bullet_hole_penetrate", on)


func _on_map_catcher_gui(event: InputEvent) -> void:
	# 手机可靠路径：全屏捕捉层走 GUI，而不是 _unhandled_input（真机触控经常到不了那里）。
	var g := _game()
	if g == null:
		return
	var mv: Node = g.get("map_view")
	if mv == null or not bool(mv.get("is_open")):
		return
	if not (event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	var catcher: Control = _overhead_ui.find_child("MapInputCatcher", true, false) if _overhead_ui else null
	var xf := catcher.get_global_transform_with_canvas() if catcher else Transform2D.IDENTITY
	if mv.has_method("handle_gui_event"):
		if bool(mv.call("handle_gui_event", event, xf)):
			if catcher:
				catcher.accept_event()
	elif mv.has_method("handle_input"):
		mv.call("handle_input", event)


func _sync_hit_force_ui() -> void:
	var s := _settings()
	if s == null:
		return
	var v := clampf(float(s.get("hit_force")), 0.35, 2.0)
	if _hit_force_slider:
		_hit_force_slider.set_value_no_signal(v)
	if _hit_force_value:
		_hit_force_value.text = "%.2f" % v


func _on_hit_force_changed(v: float) -> void:
	var s := _settings()
	if s:
		s.call("set_hit_force", v)
	if _hit_force_value:
		_hit_force_value.text = "%.2f" % v


func _sync_pull_force_ui() -> void:
	var s := _settings()
	if s == null:
		return
	var v := clampf(float(s.get("pull_force")), 0.35, 2.5)
	if _pull_force_slider:
		_pull_force_slider.set_value_no_signal(v)
	if _pull_force_value:
		_pull_force_value.text = "%.2f" % v


func _on_pull_force_changed(v: float) -> void:
	var s := _settings()
	if s:
		s.call("set_pull_force", v)
	if _pull_force_value:
		_pull_force_value.text = "%.2f" % v



func _place_layout_btn(b: Control, id: String, default_pos: Vector2, default_size: Vector2) -> void:
	if b == null:
		return
	var sc := 1.0
	var pos := default_pos
	var sz := default_size
	if _touch and _touch.has_method("_layout_scale"):
		sc = float(_touch.call("_layout_scale", id))
		sz = default_size * sc
		var c: Vector2 = default_pos + default_size * 0.5
		if _touch.has_method("_layout_center"):
			c = _touch.call("_layout_center", id, c)
		pos = c - sz * 0.5
	b.position = pos
	b.size = sz
	b.custom_minimum_size = sz
	b.reset_size()
	b.size = sz


func _on_enter_exit_pressed() -> void:
	# 点一下上车 / 再点一下下车。只走 Button 的抬起信号，避免
	# 按下处理 + 抬起处理、或触摸+模拟鼠标把同一次点击做成上车立刻下车。
	# try_toggle 本身还有短锁，防止同一次手势连触发两次。
	var g := _game()
	var vs = g.get("vehicle_system") if g else null
	# 靠近已躺在检查床上的分身：按下进入手术，而不是再上同一张床。
	if vs and vs.get("occupied") == null and vs.has_method("exam_bed_with_clone"):
		var clone = vs.call("exam_bed_with_clone", vs.get("nearest"))
		if clone and g and g.has_method("toggle_surgery"):
			g.call("toggle_surgery")
			_bind_surgery()
			_refresh_surgery_ui()
			if _btn_enter_exit:
				_btn_enter_exit.disabled = false
				_btn_enter_exit.set_pressed_no_signal(false)
			_refresh_vehicle_touch()
			return
	if vs and vs.has_method("try_toggle"):
		vs.call("try_toggle")
	if _btn_enter_exit:
		_btn_enter_exit.disabled = false
		_btn_enter_exit.set_pressed_no_signal(false)
	_refresh_vehicle_touch()


func _on_place_clone_on_bed() -> void:
	var g := _game()
	if g and g.has_method("place_clone_on_bed"):
		set_clone_message(str(g.call("place_clone_on_bed")))
	_refresh_vehicle_touch()
	_refresh_surgery_ui()
	_bind_surgery()


func _build_layout_overlay(root: Control) -> void:
	_layout_overlay = Control.new()
	_layout_overlay.name = "LayoutEditor"
	_layout_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layout_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout_overlay.visible = false
	root.add_child(_layout_overlay)

	var bar := PanelContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_style_panel(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -210.0
	bar.offset_bottom = -8.0
	bar.offset_left = 12.0
	bar.offset_right = -12.0
	_layout_overlay.add_child(bar)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	bar.add_child(col)

	_layout_hint = Label.new()
	_layout_hint.text = "自定义按键布局：点选按键后拖动改位置，下方拉条改大小。"
	_layout_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_layout_hint.add_theme_font_size_override("font_size", 13)
	_layout_hint.add_theme_color_override("font_color", Color(0.92, 0.94, 0.96))
	col.add_child(_layout_hint)

	var scale_row := _slider_row(col, "按键缩放", 0.50, 2.00, 0.05, 1.0, _on_layout_scale_changed, "layout_scale")
	_layout_slider = scale_row[0]
	_layout_slider.custom_minimum_size = Vector2(200, 22)
	_layout_slider_val = scale_row[1]

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	var save_b := Button.new()
	save_b.text = "保存"
	save_b.focus_mode = Control.FOCUS_NONE
	_style_button(save_b, true)
	save_b.pressed.connect(_save_layout_editor)
	row.add_child(save_b)
	var cancel_b := Button.new()
	cancel_b.text = "取消"
	cancel_b.focus_mode = Control.FOCUS_NONE
	_style_button(cancel_b, false)
	cancel_b.pressed.connect(_close_layout_editor)
	row.add_child(cancel_b)
	var reset_b := Button.new()
	reset_b.text = "恢复默认"
	reset_b.focus_mode = Control.FOCUS_NONE
	_style_button(reset_b, false)
	reset_b.pressed.connect(_reset_layout_editor)
	row.add_child(reset_b)

	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 6)
	col.add_child(code_row)
	var gen_b := Button.new()
	gen_b.text = "生成布局码"
	gen_b.focus_mode = Control.FOCUS_NONE
	_style_button(gen_b, false)
	gen_b.pressed.connect(_generate_layout_code)
	code_row.add_child(gen_b)
	var copy_b := Button.new()
	copy_b.text = "复制"
	copy_b.focus_mode = Control.FOCUS_NONE
	_style_button(copy_b, false)
	copy_b.pressed.connect(_copy_layout_code)
	code_row.add_child(copy_b)
	var use_b := Button.new()
	use_b.text = "使用布局码"
	use_b.focus_mode = Control.FOCUS_NONE
	_style_button(use_b, true)
	use_b.pressed.connect(_use_layout_code)
	code_row.add_child(use_b)

	_layout_code_edit = LineEdit.new()
	_layout_code_edit.placeholder_text = "布局码 TYL1.…"
	_layout_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_layout_code_edit)

	_layout_status = Label.new()
	_layout_status.text = ""
	_layout_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_layout_status.add_theme_font_size_override("font_size", 12)
	_layout_status.add_theme_color_override("font_color", Color(0.75, 0.85, 0.7))
	col.add_child(_layout_status)


func _open_layout_editor() -> void:
	_close_all_panels()
	if _touch == null:
		return
	# 布局编辑需要看到按键，必要时先打开触屏层。
	if not touch_ui:
		set_touch_ui(true)
	_touch.call("set_enabled", true)
	_touch.call("begin_layout_edit")
	if not _touch.layout_selection_changed.is_connected(_on_layout_selected):
		_touch.layout_selection_changed.connect(_on_layout_selected)
	if _layout_overlay:
		_layout_overlay.visible = true
	_layout_status.text = ""
	if _layout_code_edit:
		_layout_code_edit.text = str(_touch.call("current_layout_code"))
	_refresh_vehicle_touch()


func _close_layout_editor() -> void:
	if _touch and _touch.has_method("cancel_layout_edit"):
		_touch.call("cancel_layout_edit")
	if _layout_overlay:
		_layout_overlay.visible = false
	_refresh_vehicle_touch()


func _save_layout_editor() -> void:
	if _touch and _touch.has_method("commit_layout_edit"):
		_touch.call("commit_layout_edit")
	if _layout_overlay:
		_layout_overlay.visible = false
	if _layout_status:
		_layout_status.text = "已保存到本机，下次启动仍会使用。"
	_refresh_vehicle_touch()


func _reset_layout_editor() -> void:
	TouchLayout.clear_saved()
	if _touch:
		_touch.layout_working = {}
		_touch.queue_redraw()
		if _layout_code_edit:
			_layout_code_edit.text = str(_touch.call("current_layout_code"))
	if _layout_status:
		_layout_status.text = "已恢复内置默认布局。"
	_refresh_vehicle_touch()


func _on_layout_selected(id: String) -> void:
	if _layout_hint:
		var name := str(TouchLayout.IDS.get(id, id))
		_layout_hint.text = "正在编辑：%s。拖动改位置，拉条改大小。" % name
	if _layout_slider and _touch:
		_layout_slider.set_value_no_signal(float(_touch.call("selected_scale")))
		if _layout_slider_val:
			_layout_slider_val.text = "%.2f" % _layout_slider.value


func _on_layout_scale_changed(v: float) -> void:
	if _layout_slider_val:
		_layout_slider_val.text = "%.2f" % v
	if _touch and _touch.has_method("set_selected_scale"):
		_touch.call("set_selected_scale", v)
	_refresh_vehicle_touch()


func _generate_layout_code() -> void:
	if _touch == null:
		return
	var code := str(_touch.call("current_layout_code"))
	if _layout_code_edit:
		_layout_code_edit.text = code
	if _layout_status:
		_layout_status.text = "已生成布局码。可复制发给别人，或以后贴回来设成默认。"


func _copy_layout_code() -> void:
	var code := ""
	if _layout_code_edit:
		code = _layout_code_edit.text.strip_edges()
	if code.is_empty() and _touch:
		code = str(_touch.call("current_layout_code"))
		if _layout_code_edit:
			_layout_code_edit.text = code
	if code.is_empty():
		return
	DisplayServer.clipboard_set(code)
	if _layout_status:
		_layout_status.text = "布局码已复制到剪贴板。"


func _use_layout_code() -> void:
	if _touch == null or _layout_code_edit == null:
		return
	var code := _layout_code_edit.text.strip_edges()
	# 若框是空的，试着从剪贴板读取。
	if code.is_empty():
		code = DisplayServer.clipboard_get().strip_edges()
		_layout_code_edit.text = code
	var ok: bool = bool(_touch.call("apply_layout_code", code))
	if _layout_status:
		_layout_status.text = "已应用布局码。" if ok else "布局码无效，请检查是否完整（TYL1. 开头，末尾有校验）。"
	_refresh_vehicle_touch()


# ------------------------------------------------------------------ 手术模式
func _bind_surgery() -> void:
	var s: Node = _surgery()
	if s == null:
		_refresh_surgery_ui()
		return
	if s.has_signal("mode_changed") and not s.is_connected("mode_changed", _on_surgery_mode):
		s.connect("mode_changed", _on_surgery_mode)
	if s.has_signal("tool_changed") and not s.is_connected("tool_changed", _on_surgery_tool):
		s.connect("tool_changed", _on_surgery_tool)
	if s.has_signal("cut_mode_changed") and not s.is_connected("cut_mode_changed", _on_surgery_cut_mode_changed):
		s.connect("cut_mode_changed", _on_surgery_cut_mode_changed)
	if s.has_signal("preview_changed") and not s.is_connected("preview_changed", _on_surgery_preview_changed):
		s.connect("preview_changed", _on_surgery_preview_changed)
	if s.has_signal("forceps_mode_changed") and not s.is_connected("forceps_mode_changed", _on_forceps_mode_changed):
		s.connect("forceps_mode_changed", _on_forceps_mode_changed)
	if s.has_signal("retractor_selection_changed") and not s.is_connected("retractor_selection_changed", _refresh_surgery_ui):
		s.connect("retractor_selection_changed", _refresh_surgery_ui)
	if s.has_signal("speculum_changed") and not s.is_connected("speculum_changed", _refresh_surgery_ui):
		s.connect("speculum_changed", _refresh_surgery_ui)
	if s.has_signal("organ_target_changed") and not s.is_connected("organ_target_changed", _on_organ_target_changed):
		s.connect("organ_target_changed", _on_organ_target_changed)
	if s.has_signal("surgery_hint") and not s.is_connected("surgery_hint", _on_surgery_hint):
		s.connect("surgery_hint", _on_surgery_hint)
	_refresh_surgery_ui()


func _surgery() -> Node:
	var g := _game()
	if g and g.has_method("surgery_system_of"):
		var s: Node = g.call("surgery_system_of")
		if s:
			return s
	if _player and _player.has_method("get_surgery"):
		return _player.call("get_surgery")
	return null


# ------------------------------------------------------------------ 动作栏（互动菜单，可扩展）
func _action_host() -> Node:
	var rig: Node = _target_org()
	if rig:
		var p: Node = rig.get_parent()
		if p and p.has_method("get_actions"):
			return p
	if _player and _player.has_method("get_actions"):
		return _player
	return null


func _host_actions(host: Node):
	if host and host.has_method("get_actions"):
		return host.call("get_actions")
	return null


func _build_interact_action_bar(v: VBoxContainer) -> void:
	var hint := Label.new()
	hint.text = "对当前互动目标使用。以后可在此栏加入更多动作。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(210, 0)
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.7, 0.74, 0.8))
	v.add_child(hint)
	_interact_action_box = VBoxContainer.new()
	_interact_action_box.name = "ActionBar"
	_interact_action_box.add_theme_constant_override("separation", 6)
	v.add_child(_interact_action_box)
	_refresh_interact_actions()


func _refresh_interact_actions() -> void:
	if _interact_action_box == null:
		return
	var host := _action_host()
	var acts = _host_actions(host)
	var items: Array = acts.call("list", host) if acts else []
	var act := str(acts.get("active_id")) if acts else ""
	var busy := acts != null and bool(acts.call("busy"))
	var sig := "%s|%s|%s|%s" % [act, str(busy), str(host), str(items.size())]
	if sig == _interact_action_sig and _interact_action_box.get_child_count() > 0:
		debug_interact_action_labels = PackedStringArray()
		for c in _interact_action_box.get_children():
			if c is Button:
				debug_interact_action_labels.append((c as Button).text)
		return
	_interact_action_sig = sig
	for c in _interact_action_box.get_children():
		c.queue_free()
	debug_interact_action_labels = PackedStringArray()
	var any := false
	for it in items:
		var d: Dictionary = it
		if not bool(d.get("available", true)) and not bool(d.get("active", false)):
			continue
		any = true
		var label := str(d["stop_label"]) if bool(d.get("active", false)) else str(d["label"])
		var b := Button.new()
		b.text = label
		b.custom_minimum_size = Vector2(200, 36) if touch_ui else Vector2(200, 30)
		b.add_theme_font_size_override("font_size", 15 if touch_ui else 14)
		_style_button(b, bool(d.get("active", false)))
		b.pressed.connect(_on_interact_action_pick.bind(str(d["id"])))
		_interact_action_box.add_child(b)
		debug_interact_action_labels.append(label)
	if busy:
		var stop := Button.new()
		stop.text = "停止"
		stop.custom_minimum_size = Vector2(200, 36) if touch_ui else Vector2(200, 30)
		stop.add_theme_font_size_override("font_size", 15 if touch_ui else 14)
		_style_button(stop, false)
		stop.pressed.connect(_on_interact_action_pick.bind("__stop"))
		_interact_action_box.add_child(stop)
		debug_interact_action_labels.append("停止")
	if not any and not busy:
		var empty := Label.new()
		empty.text = "暂无可用动作"
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", Color(0.7, 0.74, 0.8))
		_interact_action_box.add_child(empty)


func _on_interact_action_pick(id: String) -> void:
	var host := _action_host()
	var acts = _host_actions(host)
	if acts == null:
		return
	if id == "__stop":
		acts.call("stop")
	else:
		acts.call("toggle_on", host, id)
	_interact_action_sig = ""
	_refresh_interact_actions()
	_refresh_bed_actions()


## 测试用：等同在互动菜单动作栏点一下。
func debug_run_interact_action(id: String) -> void:
	_on_interact_action_pick(id)


# ------------------------------------------------------------------ 0.4.08 检查床「动作」
var _btn_bed_action: Button
var _bed_action_panel: PanelContainer
var _bed_action_box: VBoxContainer
var _bed_action_sig: String = ""
var debug_bed_action_visible: bool = false
var _interact_action_box: VBoxContainer
var _interact_action_sig: String = ""
var debug_interact_action_labels: PackedStringArray = PackedStringArray()


func _build_bed_action_ui(root: Control) -> void:
	_btn_bed_action = _make_chrome_button("动作")
	_btn_bed_action.name = "BedActionButton"
	_btn_bed_action.visible = false
	_btn_bed_action.pressed.connect(_on_bed_action_button)
	root.add_child(_btn_bed_action)
	_bed_action_panel = PanelContainer.new()
	_bed_action_panel.name = "BedActionPanel"
	_style_panel(_bed_action_panel)
	_bed_action_panel.visible = false
	_bed_action_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_bed_action_box = VBoxContainer.new()
	_bed_action_box.add_theme_constant_override("separation", 8)
	_bed_action_panel.add_child(_bed_action_box)
	root.add_child(_bed_action_panel)


func _bed_vs() -> Node:
	if _vehicle_system:
		return _vehicle_system
	var g := _game()
	return g.get("vehicle_system") if g else null


func _on_bed_action_button() -> void:
	if _bed_action_panel == null:
		return
	_bed_action_panel.visible = not _bed_action_panel.visible
	_bed_action_sig = ""
	_refresh_bed_actions()


func _on_bed_action_pick(id: String) -> void:
	var vs := _bed_vs()
	if vs == null:
		return
	if id == "__stop":
		vs.call("stop_bed_action")
	else:
		vs.call("toggle_bed_action", id)
	_bed_action_panel.visible = false
	_bed_action_sig = ""
	_refresh_bed_actions()


## 测试 / 截图用：等同在列表里点一下。
func debug_run_bed_action(id: String) -> void:
	_on_bed_action_pick(id)


func debug_bed_action_labels() -> PackedStringArray:
	var out := PackedStringArray()
	if _bed_action_box:
		for c in _bed_action_box.get_children():
			if c is Button:
				out.append((c as Button).text)
	return out


func _refresh_bed_actions() -> void:
	if _btn_bed_action == null:
		return
	var vs := _bed_vs()
	var s := _surgery()
	var surgery_on := s != null and bool(s.call("is_active"))
	var avail := vs != null and vs.has_method("bed_actions_available") and bool(vs.call("bed_actions_available")) and not is_map_open()
	var show := avail and not surgery_on
	debug_bed_action_visible = show
	_btn_bed_action.visible = show
	if not show:
		_bed_action_panel.visible = false
		return
	var sl := _safe.x + 16.0
	var st := _safe.y + 16.0
	var enter_w := 120.0 if touch_ui else 100.0
	if _btn_surgery_enter and _btn_surgery_enter.visible:
		enter_w = maxf(enter_w, _btn_surgery_enter.size.x)
	_btn_bed_action.custom_minimum_size = Vector2(110, 40) if touch_ui else Vector2(88, 32)
	_btn_bed_action.position = Vector2(sl + enter_w + 8.0, st + 56.0 + _chrome_extra_y)
	var bs: Object = vs.get("bed_actions")
	var busy := bs != null and bool(bs.call("busy"))
	var act := str(bs.get("active_id")) if bs else ""
	_btn_bed_action.text = ("动作 · 进行中" if act != "" else "动作 ▾")
	_style_button(_btn_bed_action, _bed_action_panel.visible or act != "")
	if not _bed_action_panel.visible:
		return
	var items: Array = vs.call("bed_action_list")
	var sig := "%s|%s|%s" % [act, str(busy), str(touch_ui)]
	if sig != _bed_action_sig:
		_bed_action_sig = sig
		for c in _bed_action_box.get_children():
			c.queue_free()
		var title := Label.new()
		title.text = "检查床动作"
		title.add_theme_font_size_override("font_size", 14)
		title.modulate = Color(1, 1, 1, 0.7)
		_bed_action_box.add_child(title)
		for it in items:
			var d: Dictionary = it
			var b := _make_chrome_button(str(d["stop_label"]) if bool(d["active"]) else str(d["label"]))
			b.custom_minimum_size = Vector2(180, 48) if touch_ui else Vector2(150, 34)
			b.add_theme_font_size_override("font_size", 17 if touch_ui else 15)
			_style_button(b, bool(d["active"]))
			b.pressed.connect(_on_bed_action_pick.bind(str(d["id"])))
			_bed_action_box.add_child(b)
		if busy:
			var stop := _make_chrome_button("停止")
			stop.custom_minimum_size = Vector2(180, 48) if touch_ui else Vector2(150, 34)
			stop.add_theme_font_size_override("font_size", 17 if touch_ui else 15)
			stop.pressed.connect(_on_bed_action_pick.bind("__stop"))
			_bed_action_box.add_child(stop)
	_bed_action_panel.position = _btn_bed_action.position + Vector2(0.0, _btn_bed_action.size.y + 6.0)


func _build_surgery_ui(root: Control) -> void:
	_build_bed_action_ui(root)
	_btn_surgery_enter = _make_chrome_button("开始手术")
	_btn_surgery_enter.name = "SurgeryEnterButton"
	_btn_surgery_enter.visible = false
	_btn_surgery_enter.pressed.connect(_on_surgery_enter)
	root.add_child(_btn_surgery_enter)

	_btn_surgery_exit = _make_chrome_button("退出手术模式")
	_btn_surgery_exit.name = "SurgeryExitButton"
	_btn_surgery_exit.visible = false
	_btn_surgery_exit.custom_minimum_size = Vector2(140, 32)
	_btn_surgery_exit.pressed.connect(_on_surgery_exit)
	root.add_child(_btn_surgery_exit)

	# 0.4.02：手术模式里「退出手术模式」右边的「复原」，与设置里的「复原身体」完全相同。
	_btn_surgery_restore = _make_chrome_button("复原")
	_btn_surgery_restore.name = "SurgeryRestoreButton"
	_btn_surgery_restore.visible = false
	_btn_surgery_restore.custom_minimum_size = Vector2(72, 32)
	_btn_surgery_restore.pressed.connect(_on_restore_body_pressed)
	root.add_child(_btn_surgery_restore)

	# 复原旁边：只把体外内脏放回，不整身清创口。
	_btn_surgery_putback = _make_chrome_button("放回内脏")
	_btn_surgery_putback.name = "SurgeryPutbackOrgansButton"
	_btn_surgery_putback.visible = false
	_btn_surgery_putback.custom_minimum_size = Vector2(96, 32)
	_btn_surgery_putback.pressed.connect(_on_putback_organs_pressed)
	root.add_child(_btn_surgery_putback)

	_btn_surgery_view = _make_chrome_button("切换·第一人称")
	_btn_surgery_view.name = "SurgeryViewButton"
	_btn_surgery_view.visible = false
	_btn_surgery_view.custom_minimum_size = Vector2(140, 32)
	_btn_surgery_view.pressed.connect(_on_surgery_view)
	root.add_child(_btn_surgery_view)

	_surgery_bar = HBoxContainer.new()
	_surgery_bar.name = "SurgeryToolbar"
	_surgery_bar.add_theme_constant_override("separation", 8)
	_surgery_bar.visible = false
	_surgery_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_surgery_bar)

	_btn_tool_scalpel = _make_chrome_button("手术刀")
	_btn_tool_scalpel.toggle_mode = true
	_btn_tool_scalpel.pressed.connect(func(): _on_surgery_tool_picked("scalpel"))
	_surgery_bar.add_child(_btn_tool_scalpel)

	_btn_tool_grab = _make_chrome_button("拿取")
	_btn_tool_grab.toggle_mode = true
	_btn_tool_grab.pressed.connect(func(): _on_surgery_tool_picked("grab"))
	_surgery_bar.add_child(_btn_tool_grab)

	# 0.4.02：拉钩（固定皮瓣 / 撑开切口）。
	_btn_tool_retractor = _make_chrome_button("拉钩")
	_btn_tool_retractor.toggle_mode = true
	_btn_tool_retractor.pressed.connect(func(): _on_surgery_tool_picked("retractor"))
	_surgery_bar.add_child(_btn_tool_retractor)

	# 0.4.03：手术钳（夹住腹腔内的肠子 / 内脏往外扯）。
	_btn_tool_forceps = _make_chrome_button("手术钳")
	_btn_tool_forceps.name = "SurgeryForcepsButton"
	_btn_tool_forceps.toggle_mode = true
	_btn_tool_forceps.pressed.connect(func(): _on_surgery_tool_picked("forceps"))
	_surgery_bar.add_child(_btn_tool_forceps)

	# 阴道扩张器已移到阴道互动工具栏，这里只创建按钮，不挂手术栏。
	_btn_tool_speculum = _make_chrome_button("阴道扩张器")
	_btn_tool_speculum.name = "VaginaSpeculumButton"
	_btn_tool_speculum.toggle_mode = true
	_btn_tool_speculum.pressed.connect(func(): _on_vagina_tool_picked("speculum"))

	_btn_spec_remove = _make_chrome_button("取出扩张器")
	_btn_spec_remove.name = "VaginaRemoveSpeculumButton"
	_btn_spec_remove.visible = false
	_btn_spec_remove.pressed.connect(_on_remove_speculum_pressed)

	# 0.4.04：选中的拉钩可移除（手机上没有 Delete / 右键）。
	_btn_retr_remove = _make_chrome_button("移除拉钩")
	_btn_retr_remove.name = "SurgeryRemoveRetractorButton"
	_btn_retr_remove.visible = false
	_btn_retr_remove.pressed.connect(_on_remove_retractor_pressed)
	_surgery_bar.add_child(_btn_retr_remove)

	# 0.4.05：手术钳子选项：扯出 / 放回（手机可点）
	_btn_fc_pull = _make_chrome_button("扯出")
	_btn_fc_pull.name = "ForcepsPullButton"
	_btn_fc_pull.toggle_mode = true
	_btn_fc_pull.visible = false
	_btn_fc_pull.pressed.connect(_on_forceps_mode.bind("pull"))
	_surgery_bar.add_child(_btn_fc_pull)
	_btn_fc_back = _make_chrome_button("放回")
	_btn_fc_back.name = "ForcepsPutBackButton"
	_btn_fc_back.toggle_mode = true
	_btn_fc_back.visible = false
	_btn_fc_back.pressed.connect(_on_forceps_mode.bind("putback"))
	_surgery_bar.add_child(_btn_fc_back)

	# 预留后续器械空位（缝合），本版不启用。
	for label in ["缝合"]:
		var slot := _make_chrome_button(label)
		slot.disabled = true
		slot.modulate = Color(1, 1, 1, 0.45)
		_surgery_bar.add_child(slot)

	_surgery_cut_bar = HBoxContainer.new()
	_surgery_cut_bar.name = "SurgeryCutToolbar"
	_surgery_cut_bar.add_theme_constant_override("separation", 8)
	_surgery_cut_bar.visible = false
	_surgery_cut_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_surgery_cut_bar)

	_btn_cut_straight = _make_chrome_button("直线切割")
	_btn_cut_straight.toggle_mode = true
	_btn_cut_straight.pressed.connect(func(): _on_surgery_cut_mode("straight"))
	_surgery_cut_bar.add_child(_btn_cut_straight)

	_btn_cut_ring = _make_chrome_button("环状切割")
	_btn_cut_ring.toggle_mode = true
	_btn_cut_ring.pressed.connect(func(): _on_surgery_cut_mode("ring"))
	_surgery_cut_bar.add_child(_btn_cut_ring)

	_btn_cut_confirm = _make_chrome_button("切割")
	_btn_cut_confirm.pressed.connect(_on_surgery_confirm_cut)
	_surgery_cut_bar.add_child(_btn_cut_confirm)

	_speculum_box = VBoxContainer.new()
	_speculum_box.name = "SpeculumOpenBox"
	_speculum_box.visible = false
	_speculum_box.add_theme_constant_override("separation", 4)
	_speculum_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var sl_row := HBoxContainer.new()
	var sl_lab := Label.new()
	sl_lab.text = "开合角度"
	sl_lab.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	sl_row.add_child(sl_lab)
	_speculum_value = Label.new()
	_speculum_value.text = "0°"
	_speculum_value.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	sl_row.add_child(_speculum_value)
	_speculum_box.add_child(sl_row)
	_speculum_slider = HSlider.new()
	_speculum_slider.min_value = 0.0
	_speculum_slider.max_value = 24.0
	_speculum_slider.step = 0.5
	_speculum_slider.value = 0.0
	_speculum_slider.custom_minimum_size = Vector2(240, 22)
	_speculum_slider.value_changed.connect(_on_speculum_angle)
	numeric_input.register_range(_speculum_slider, "开合角度（°）", "speculum_angle", sl_row)
	_speculum_box.add_child(_speculum_slider)
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	_btn_spec_place = _make_chrome_button("放置")
	_btn_spec_place.name = "SpeculumPlaceButton"
	_btn_spec_place.pressed.connect(_on_speculum_place)
	btn_row.add_child(_btn_spec_place)
	_btn_spec_depth = _make_chrome_button("插入/拔出")
	_btn_spec_depth.name = "SpeculumDepthButton"
	_btn_spec_depth.toggle_mode = true
	_btn_spec_depth.pressed.connect(_on_speculum_depth_toggle)
	btn_row.add_child(_btn_spec_depth)
	_speculum_box.add_child(btn_row)
	root.add_child(_speculum_box)

	_organ_target_label = Label.new()
	_organ_target_label.name = "SurgeryOrganTarget"
	_organ_target_label.visible = false
	_organ_target_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_organ_target_label.add_theme_font_size_override("font_size", 18)
	_organ_target_label.add_theme_color_override("font_color", Color(0.96, 0.93, 0.82))
	_organ_target_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_organ_target_label.add_theme_constant_override("outline_size", 4)
	root.add_child(_organ_target_label)
	_surgery_hint_label = Label.new()
	_surgery_hint_label.name = "SurgeryHintToast"
	_surgery_hint_label.visible = false
	_surgery_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_surgery_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_surgery_hint_label.add_theme_font_size_override("font_size", 16)
	_surgery_hint_label.add_theme_color_override("font_color", Color(1.0, 0.93, 0.75))
	_surgery_hint_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_surgery_hint_label.add_theme_constant_override("outline_size", 4)
	root.add_child(_surgery_hint_label)


func _on_surgery_cut_mode(mode: String) -> void:
	var s := _surgery()
	if s and s.has_method("set_cut_mode"):
		s.call("set_cut_mode", mode)
	_refresh_surgery_ui()


func _on_surgery_confirm_cut() -> void:
	var s := _surgery()
	if s and s.has_method("confirm_cut"):
		s.call("confirm_cut", true)
	_refresh_surgery_ui()


func _on_surgery_cut_mode_changed(_mode: String) -> void:
	_refresh_surgery_ui()


func _on_surgery_preview_changed() -> void:
	_refresh_surgery_ui()


func _on_surgery_enter() -> void:
	var g := _game()
	if g and g.has_method("can_toggle_surgery") and not bool(g.call("can_toggle_surgery")) and g.has_method("enter_mode_from_observe"):
		g.call("enter_mode_from_observe", "surgery")
		_refresh_surgery_ui()
		return
	if g and g.has_method("toggle_surgery"):
		_bind_surgery()
		var s := _surgery()
		if s and not bool(s.call("is_active")):
			s.call("enter_surgery")
		elif s:
			s.call("enter_surgery")
		_refresh_surgery_ui()
		return
	var s2 := _surgery()
	if s2:
		s2.call("enter_surgery")


func _on_surgery_exit() -> void:
	var s := _surgery()
	if s:
		s.call("exit_surgery")


func _on_surgery_view() -> void:
	if _player and _player.has_method("toggle_play_mode"):
		_player.call("toggle_play_mode")
		_sync_from_systems()
		_refresh_surgery_ui()


func _on_surgery_tool_picked(tool: String) -> void:
	var s := _surgery()
	if s:
		s.call("set_tool", tool)
	_refresh_surgery_ui()


func _on_surgery_mode(_active: bool) -> void:
	if _active:
		close_panels()
	_refresh_surgery_ui()
	_sync_from_systems()


func _on_surgery_tool(_tool: String) -> void:
	_refresh_surgery_ui()


func is_surgery_active() -> bool:
	var s := _surgery()
	return s != null and bool(s.call("is_active"))


func _refresh_surgery_ui() -> void:
	var s := _surgery()
	var g := _game()
	var on_bed := _player != null and str(_player.get("occupancy")) == "exam_bed"
	if not on_bed and g and g.has_method("can_toggle_surgery"):
		on_bed = bool(g.call("can_toggle_surgery"))
	var active := s != null and bool(s.call("is_active"))
	var vag_on := is_vagina_active()
	var special := active or vag_on
	var v := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1280, 720)
	var sl := _safe.x + 16.0
	var st := _safe.y + 16.0
	# 手术中隐藏无关顶栏 / 菜单 / 触屏摇杆，保留透视和第一/第三人称切换。
	# 俯视地图开着时不要把顶栏抢回来。
	var show_chrome := (not special) and (not is_map_open())
	if _btn_settings:
		_btn_settings.visible = show_chrome
	if _btn_map:
		_btn_map.visible = show_chrome
	if _btn_vehicle:
		_btn_vehicle.visible = show_chrome
	if _btn_camera:
		_btn_camera.visible = show_chrome
	if _btn_interact:
		_btn_interact.visible = show_chrome
	if _btn_xray:
		_btn_xray.visible = not is_map_open()
	if _status:
		_status.visible = show_chrome
	if _touch:
		# 手术中仍要处理划屏（无工具转视角、选工具后切割），只是不画摇杆等无关触控铬。
		# 整层隐藏会导致 TouchControls._input 直接返回，手机上手术刀完全无法交互。
		if _player and _player.pair_controlling:
			_touch.hide()
		elif special and touch_ui:
			_touch.visible = true
		else:
			_touch.visible = show_chrome
	if special and _btn_enter_exit:
		_btn_enter_exit.visible = false
		_btn_climb_ship.visible = false
	if special and _btn_place_clone:
		_btn_place_clone.visible = false
	if _btn_surgery_enter:
		# T-11 / T-15：角色观察视角（站在地上）也显示，按下以当前站姿直接进入（不上检查床）。
		var obs_s := g != null and g.has_method("can_enter_body_mode_from_observe") and bool(g.call("can_enter_body_mode_from_observe"))
		_btn_surgery_enter.visible = (on_bed or obs_s) and not special and not is_map_open() and not is_endoscope_active()
		_btn_surgery_enter.position = Vector2(sl, st + 56.0 + _chrome_extra_y)
		_btn_surgery_enter.custom_minimum_size = Vector2(120, 40) if touch_ui else Vector2(100, 32)
	if _btn_surgery_exit:
		_btn_surgery_exit.visible = active
		_btn_surgery_exit.position = Vector2(sl, st)
		_btn_surgery_exit.custom_minimum_size = Vector2(160, 40) if touch_ui else Vector2(140, 32)
	if _btn_surgery_restore:
		_btn_surgery_restore.visible = active
		var ew := 160.0 if touch_ui else 140.0
		if _btn_surgery_exit:
			ew = maxf(ew, _btn_surgery_exit.size.x)
		_btn_surgery_restore.position = Vector2(sl + ew + 8.0, st)
		_btn_surgery_restore.custom_minimum_size = Vector2(88, 40) if touch_ui else Vector2(72, 32)
	if _btn_surgery_putback:
		_btn_surgery_putback.visible = active
		var rx := sl + (160.0 if touch_ui else 140.0) + 8.0
		var rw := 88.0 if touch_ui else 72.0
		if _btn_surgery_restore:
			rx = _btn_surgery_restore.position.x
			rw = maxf(_btn_surgery_restore.size.x, _btn_surgery_restore.custom_minimum_size.x)
		_btn_surgery_putback.custom_minimum_size = Vector2(128, 40) if touch_ui else Vector2(96, 32)
		_btn_surgery_putback.position = Vector2(rx + rw + 8.0, st)
	if _btn_surgery_view:
		_btn_surgery_view.visible = active
		var first: bool = _player != null and _player.call("is_control_mode")
		_btn_surgery_view.text = "切换·第三人称" if first else "切换·第一人称"
		_btn_surgery_view.position = Vector2(v.x * 0.5 - 70.0, st)
	if _surgery_bar:
		_surgery_bar.visible = active
		_surgery_bar.position = Vector2(sl, st + 48.0)
		if touch_ui:
			for b in [_btn_tool_scalpel, _btn_tool_grab, _btn_tool_retractor, _btn_tool_forceps, _btn_tool_speculum, _btn_spec_remove, _btn_retr_remove, _btn_fc_pull, _btn_fc_back]:
				if b:
					b.custom_minimum_size = Vector2(maxf(b.custom_minimum_size.x, 80.0), 48.0)
					b.add_theme_font_size_override("font_size", 16)
			_surgery_bar.add_theme_constant_override("separation", 10)
	if active:
		var tool := str(s.call("current_tool")) if s else ""
		if _btn_tool_scalpel:
			_btn_tool_scalpel.set_pressed_no_signal(tool == "scalpel")
			_style_button(_btn_tool_scalpel, tool == "scalpel")
		if _btn_tool_grab:
			# 与手术刀一样随时可点，不必先切开；无皮瓣时只是抓不到东西。
			_btn_tool_grab.disabled = false
			_btn_tool_grab.set_pressed_no_signal(tool == "grab")
			_style_button(_btn_tool_grab, tool == "grab")
		if _btn_tool_retractor:
			_btn_tool_retractor.set_pressed_no_signal(tool == "retractor")
			_style_button(_btn_tool_retractor, tool == "retractor")
		if _btn_tool_forceps:
			_btn_tool_forceps.set_pressed_no_signal(tool == "forceps")
			_style_button(_btn_tool_forceps, tool == "forceps")
		# 扩张器已从手术栏移走；开合滑条改在阴道互动模式里显示。
		var fm := str(s.get("forceps_mode")) if s != null and s.get("forceps_mode") != null else "pull"
		for pair in [[_btn_fc_pull, "pull"], [_btn_fc_back, "putback"]]:
			var b: Button = pair[0]
			if b:
				b.visible = tool == "forceps"
				b.set_pressed_no_signal(fm == pair[1])
				_style_button(b, fm == pair[1])
		_sync_organ_target_label(s, tool, sl, st, touch_ui, v)
		if _btn_retr_remove:
			_btn_retr_remove.visible = s != null and s.has_method("selected_retractor") and int(s.call("selected_retractor")) >= 0
		if _surgery_cut_bar:
			_surgery_cut_bar.visible = tool == "scalpel"
			_surgery_cut_bar.position = Vector2(sl, st + (104.0 if touch_ui else 92.0))
			if touch_ui:
				for b in [_btn_cut_straight, _btn_cut_ring, _btn_cut_confirm]:
					if b:
						b.custom_minimum_size = Vector2(maxf(b.custom_minimum_size.x, 88.0), 48.0)
						b.add_theme_font_size_override("font_size", 16)
		var cmode := str(s.call("current_cut_mode")) if s and s.has_method("current_cut_mode") else "straight"
		if _btn_cut_straight:
			_btn_cut_straight.set_pressed_no_signal(cmode == "straight")
			_style_button(_btn_cut_straight, cmode == "straight")
		if _btn_cut_ring:
			_btn_cut_ring.set_pressed_no_signal(cmode == "ring")
			_style_button(_btn_cut_ring, cmode == "ring")
		if _btn_cut_confirm:
			var can := s and s.has_method("can_confirm_cut") and bool(s.call("can_confirm_cut"))
			_btn_cut_confirm.disabled = not can
			_style_button(_btn_cut_confirm, can)
	else:
		if _surgery_cut_bar:
			_surgery_cut_bar.visible = false
		if _organ_target_label:
			_organ_target_label.visible = false
	_refresh_vagina_ui()


func _sync_organ_target_label(s: Node, tool: String, sl: float, st: float, touch_ui: bool, v: Vector2) -> void:
	if _organ_target_label == null:
		return
	var show := tool == "forceps" and s != null
	_organ_target_label.visible = show
	if not show:
		return
	var text := ""
	if s.has_method("get_organ_target_label"):
		text = str(s.call("get_organ_target_label"))
	_organ_target_label.text = ("当前选择：%s" % text) if text != "" else "当前选择：—"
	_organ_target_label.add_theme_font_size_override("font_size", 20 if touch_ui else 16)
	var bar_y := st + (104.0 if touch_ui else 92.0)
	if _btn_fc_pull and _btn_fc_pull.visible:
		bar_y += 56.0 if touch_ui else 44.0
	_organ_target_label.position = Vector2(sl, bar_y)
	if _surgery_hint_label and _surgery_hint_label.visible:
		_surgery_hint_label.position = Vector2(v.x * 0.5 - 180.0, st + 48.0)
		_surgery_hint_label.custom_minimum_size = Vector2(360, 0)


func _on_organ_target_changed(label: String) -> void:
	# 只改标签，不要整页刷新（悬停每帧都会发信号）。
	if _organ_target_label == null or not _organ_target_label.visible:
		return
	_organ_target_label.text = ("当前选择：%s" % label) if label != "" else "当前选择：—"


func _on_putback_organs_pressed() -> void:
	var s: Node = _surgery()
	if s == null or not s.has_method("restore_extracted_organs"):
		return
	s.call("restore_extracted_organs")
	_refresh_surgery_ui()


func _on_surgery_hint(text: String) -> void:
	if _surgery_hint_label == null:
		return
	_surgery_hint_label.text = text
	_surgery_hint_label.visible = text != ""
	_surgery_hint_t = 3.2 if text != "" else 0.0
	_refresh_surgery_ui()


func _on_remove_retractor_pressed() -> void:
	var s := _surgery()
	if s and s.has_method("remove_selected_retractor"):
		s.call("remove_selected_retractor")
	_refresh_surgery_ui()


func _on_remove_speculum_pressed() -> void:
	var s := _surgery()
	if s and s.has_method("request_remove_speculum"):
		s.call("request_remove_speculum")
	_refresh_surgery_ui()


func _on_speculum_angle(v: float) -> void:
	var s := _surgery()
	if s and s.has_method("set_speculum_angle"):
		s.call("set_speculum_angle", v)
	if _speculum_value:
		_speculum_value.text = "%.0f°" % v


func _on_speculum_place() -> void:
	var s := _surgery()
	if s and s.has_method("place_speculum"):
		s.call("place_speculum")


func _on_speculum_depth_toggle() -> void:
	var s := _surgery()
	if s and s.has_method("toggle_speculum_depth_control"):
		s.call("toggle_speculum_depth_control")


func _on_forceps_mode(m: String) -> void:
	var s := _surgery()
	if s and s.has_method("set_forceps_mode"):
		s.call("set_forceps_mode", m)
	_refresh_surgery_ui()


func _on_forceps_mode_changed(_m: String) -> void:
	_refresh_surgery_ui()


func _vagina() -> Node:
	if _player and _player.has_method("get_vagina_mode"):
		return _player.call("get_vagina_mode")
	return null


func is_endoscope_active() -> bool:
	return _player != null and _player.has_method("endoscope_active") and bool(_player.call("endoscope_active"))


func is_endoscope_fullscreen() -> bool:
	return is_endoscope_active() and bool(endoscope_ui.get("fullscreen")) and not is_settings_open()


func is_vagina_active() -> bool:
	var vm := _vagina()
	return vm != null and bool(vm.call("is_active"))


func _build_vagina_ui(root: Control) -> void:
	_btn_vagina_enter = _make_chrome_button("阴道互动")
	_btn_vagina_enter.name = "VaginaEnterButton"
	_btn_vagina_enter.visible = false
	_btn_vagina_enter.pressed.connect(_on_vagina_enter)
	root.add_child(_btn_vagina_enter)

	_btn_vagina_exit = _make_chrome_button("退出阴道互动")
	_btn_vagina_exit.name = "VaginaExitButton"
	_btn_vagina_exit.visible = false
	_btn_vagina_exit.custom_minimum_size = Vector2(140, 32)
	_btn_vagina_exit.pressed.connect(_on_vagina_exit)
	root.add_child(_btn_vagina_exit)

	_btn_cam_free = _make_chrome_button("自由视角")
	_btn_cam_free.name = "VaginaCamFreeButton"
	_btn_cam_free.toggle_mode = true
	_btn_cam_free.pressed.connect(func(): _on_vagina_preset("free"))
	_btn_cam_introitus = _make_chrome_button("阴道口视角")
	_btn_cam_introitus.name = "VaginaCamIntroitusButton"
	_btn_cam_introitus.toggle_mode = true
	_btn_cam_introitus.pressed.connect(func(): _on_vagina_preset("introitus"))
	_btn_cam_abdomen = _make_chrome_button("小腹视角")
	_btn_cam_abdomen.name = "VaginaCamAbdomenButton"
	_btn_cam_abdomen.toggle_mode = true
	_btn_cam_abdomen.pressed.connect(func(): _on_vagina_preset("abdomen"))

	_vagina_bar = HBoxContainer.new()
	_vagina_bar.name = "VaginaToolbar"
	_vagina_bar.add_theme_constant_override("separation", 8)
	_vagina_bar.visible = false
	_vagina_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_vagina_bar.add_child(_btn_cam_free)
	_vagina_bar.add_child(_btn_cam_introitus)
	_vagina_bar.add_child(_btn_cam_abdomen)
	# 工具按钮按注册表生成，扩张器沿用已有按钮。
	_vagina_tool_btns.clear()
	if _btn_tool_speculum:
		_vagina_bar.add_child(_btn_tool_speculum)
		_vagina_tool_btns["speculum"] = _btn_tool_speculum
	if _btn_spec_remove:
		_vagina_bar.add_child(_btn_spec_remove)
	# 长柄金属球：可用。其余仍是预留空位。
	var ball := _make_chrome_button("长柄金属球")
	ball.name = "VaginaTool_ball_rod"
	ball.toggle_mode = true
	ball.pressed.connect(func(): _on_vagina_tool_picked("ball_rod"))
	_vagina_bar.add_child(ball)
	_vagina_tool_btns["ball_rod"] = ball
	# 0.4.46：肛门金属球（占用原预留位 2）
	var anal := _make_chrome_button("肛门金属球")
	anal.name = "VaginaTool_anal_ball"
	anal.toggle_mode = true
	anal.pressed.connect(func(): _on_vagina_tool_picked("anal_ball"))
	_vagina_bar.add_child(anal)
	_vagina_tool_btns["anal_ball"] = anal
	# 0.4.89（t183u / t184u）：子宫气球（原预留位 3）
	var ubb := _make_chrome_button("子宫气球")
	ubb.name = "VaginaTool_uterus_balloon"
	ubb.toggle_mode = true
	ubb.pressed.connect(func(): _on_vagina_tool_picked("uterus_balloon"))
	_vagina_bar.add_child(ubb)
	_vagina_tool_btns["uterus_balloon"] = ubb
	root.add_child(_vagina_bar)
	_build_ub_box(root)
	_ball_box = VBoxContainer.new()
	_ball_box.name = "BallDiameterBox"
	_ball_box.visible = false
	_ball_box.add_theme_constant_override("separation", 4)
	_ball_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 8)
	var bl := Label.new()
	bl.text = "球直径"
	bl.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	brow.add_child(bl)
	_ball_value = Label.new()
	_ball_value.text = "20 mm"
	_ball_value.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	brow.add_child(_ball_value)
	_ball_box.add_child(brow)
	_ball_slider = HSlider.new()
	_ball_slider.min_value = 12.0
	_ball_slider.max_value = 44.0
	_ball_slider.step = 0.5
	_ball_slider.value = 20.0
	_ball_slider.custom_minimum_size = Vector2(240, 22)
	_ball_slider.value_changed.connect(_on_ball_diameter)
	numeric_input.register_range(_ball_slider, "球杆直径（mm）", "ball_diameter", brow)
	_ball_box.add_child(_ball_slider)
	root.add_child(_ball_box)
	_btn_precision = _make_chrome_button("精确控制")
	_btn_precision.name = "PrecisionControlButton"
	_btn_precision.toggle_mode = true
	_btn_precision.visible = false
	_btn_precision.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_precision.pressed.connect(_on_precision_toggled)
	root.add_child(_btn_precision)
	_btn_pivot_move = _make_chrome_button("插入点可移动")
	_btn_pivot_move.name = "PivotMoveButton"
	_btn_pivot_move.toggle_mode = true
	_btn_pivot_move.button_pressed = false
	_btn_pivot_move.visible = false
	_btn_pivot_move.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_pivot_move.pressed.connect(_on_pivot_move_toggled)
	root.add_child(_btn_pivot_move)
	_precision_box = VBoxContainer.new()
	_precision_box.name = "PrecisionControlBox"
	_precision_box.visible = false
	_precision_box.add_theme_constant_override("separation", 4)
	_precision_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var ap_row := _precision_slider_row("前后角度", -10.0, 55.0, 0.5, 0.0)
	_precision_ap = ap_row[0]
	_precision_ap_val = ap_row[1]
	_precision_ap.value_changed.connect(_on_precision_ap)
	var lr_row := _precision_slider_row("左右角度", -10.0, 10.0, 0.5, 0.0)
	_precision_lr = lr_row[0]
	_precision_lr_val = lr_row[1]
	_precision_lr.value_changed.connect(_on_precision_lr)
	var dp_row := _precision_slider_row("插入深度", -60.0, 280.0, 0.5, 0.0)
	_precision_depth = dp_row[0]
	_precision_depth_val = dp_row[1]
	_precision_depth.value_changed.connect(_on_precision_depth)
	# 0.4.36：插入点平移（仅「插入点可移动」打开时可调；关闭时置灰并归零）。
	var sap_row := _precision_slider_row("插入点前后平移", -9.0, 9.0, 0.5, 0.0)
	_precision_slide_ap = sap_row[0]
	_precision_slide_ap_val = sap_row[1]
	_precision_slide_ap.name = "PivotSlideAP"
	_precision_slide_ap.value_changed.connect(_on_precision_slide)
	var slr_row := _precision_slider_row("插入点左右平移", -9.0, 9.0, 0.5, 0.0)
	_precision_slide_lr = slr_row[0]
	_precision_slide_lr_val = slr_row[1]
	_precision_slide_lr.name = "PivotSlideLR"
	_precision_slide_lr.value_changed.connect(_on_precision_slide)
	# 0.4.38（t97u）：一键复位到中间姿态（0°/0 mm），深度不变，拉条同步。
	_btn_precision_reset = _make_chrome_button("复位")
	_btn_precision_reset.name = "PrecisionResetButton"
	_btn_precision_reset.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_precision_reset.pressed.connect(_on_precision_reset)
	_precision_box.add_child(_btn_precision_reset)
	_btn_angle_lock = _make_chrome_button("插入角度锁定")
	_btn_angle_lock.name = "InsertionAngleLockButton"
	_btn_angle_lock.toggle_mode = true
	_btn_angle_lock.button_pressed = true
	_btn_angle_lock.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_angle_lock.pressed.connect(_on_angle_lock_toggled)
	_precision_box.add_child(_btn_angle_lock)
	root.add_child(_precision_box)
	_prolapse_label = Label.new()
	_prolapse_label.name = "ProlapseGradeLabel"
	_prolapse_label.visible = false
	_prolapse_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.86))
	_prolapse_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_prolapse_label.add_theme_constant_override("outline_size", 4)
	_prolapse_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_prolapse_label)
	_bind_vagina()


func _precision_slider_row(label: String, lo: float, hi: float, step: float, value: float) -> Array:
	var controls := _slider_row(_precision_box, label, lo, hi, step, value, Callable(), label)
	controls[0].custom_minimum_size = Vector2(240, 22)
	controls[0].mouse_filter = Control.MOUSE_FILTER_STOP
	controls[1].get_parent().mouse_filter = Control.MOUSE_FILTER_STOP
	controls[1].text = "%.1f" % value
	return controls


func _ball_rod_ctl() -> Node:
	var vm := _vagina()
	if vm and vm.has_method("tool_controller") and str(vm.call("current_tool")) == "ball_rod":
		return vm.call("tool_controller")
	return null


func _on_precision_toggled() -> void:
	var ctl := _ball_rod_ctl()
	var on := _btn_precision.button_pressed if _btn_precision else false
	if ctl and ctl.has_method("set_precision_mode"):
		ctl.call("set_precision_mode", on)
	if _precision_box:
		_precision_box.visible = on and ctl != null
	if on and _btn_angle_lock:
		_btn_angle_lock.button_pressed = true
		_style_button(_btn_angle_lock, true)
	_style_button(_btn_precision, on)
	_sync_precision_sliders()


func _on_precision_reset() -> void:
	var ctl := _ball_rod_ctl()
	if ctl and ctl.has_method("reset_precision_pose"):
		ctl.call("reset_precision_pose")
	# 滑块按控制器真实姿态刷新（复位后前后角为初始 20°，其余为 0）。
	_sync_precision_sliders()


func _on_angle_lock_toggled() -> void:
	var ctl := _ball_rod_ctl()
	var on := _btn_angle_lock.button_pressed if _btn_angle_lock else true
	if ctl and ctl.has_method("set_angle_lock"):
		ctl.call("set_angle_lock", on)
	_style_button(_btn_angle_lock, on)


func _on_precision_ap(v: float) -> void:
	if _precision_syncing:
		return
	if _precision_ap_val:
		_precision_ap_val.text = "%.1f°" % v
	var ctl := _ball_rod_ctl()
	if ctl and ctl.has_method("set_tilt_angles"):
		var lr := deg_to_rad(float(_precision_lr.value)) if _precision_lr else 0.0
		ctl.call("set_tilt_angles", deg_to_rad(v), lr)


func _on_precision_lr(v: float) -> void:
	if _precision_syncing:
		return
	if _precision_lr_val:
		_precision_lr_val.text = "%.1f°" % v
	var ctl := _ball_rod_ctl()
	if ctl and ctl.has_method("set_tilt_angles"):
		var ap := deg_to_rad(float(_precision_ap.value)) if _precision_ap else 0.0
		ctl.call("set_tilt_angles", ap, deg_to_rad(v))


func _on_pivot_move_toggled() -> void:
	var ctl := _ball_rod_ctl()
	var on := _btn_pivot_move.button_pressed if _btn_pivot_move else false
	if ctl and ctl.has_method("set_pivot_move_enabled"):
		ctl.call("set_pivot_move_enabled", on)
	_style_button(_btn_pivot_move, on)
	_sync_precision_sliders()


func _on_precision_slide(_v: float) -> void:
	if _precision_syncing:
		return
	var ap := float(_precision_slide_ap.value) if _precision_slide_ap else 0.0
	var lr := float(_precision_slide_lr.value) if _precision_slide_lr else 0.0
	if _precision_slide_ap_val:
		_precision_slide_ap_val.text = "%.1f mm" % ap
	if _precision_slide_lr_val:
		_precision_slide_lr_val.text = "%.1f mm" % lr
	var ctl := _ball_rod_ctl()
	if ctl and ctl.has_method("set_pivot_slide_mm"):
		ctl.call("set_pivot_slide_mm", ap, lr)


func _on_precision_depth(v: float) -> void:
	if _precision_syncing:
		return
	if _precision_depth_val:
		_precision_depth_val.text = "%.1f mm" % v
	var ctl := _ball_rod_ctl()
	if ctl and ctl.has_method("set_precision_depth"):
		ctl.call("set_precision_depth", v * 0.001)


func _sync_precision_sliders() -> void:
	if _precision_box == null or not _precision_box.visible:
		return
	var ctl := _ball_rod_ctl()
	if ctl == null:
		return
	_precision_syncing = true
	var ap := rad_to_deg(float(ctl.call("rod_tilt_ap")) if ctl.has_method("rod_tilt_ap") else 0.0)
	var lr := rad_to_deg(float(ctl.call("rod_tilt_lr")) if ctl.has_method("rod_tilt_lr") else 0.0)
	var dep := float(ctl.get("depth")) * 1000.0
	if _precision_ap and absf(_precision_ap.value - ap) > 0.2:
		_precision_ap.set_value_no_signal(ap)
	if _precision_ap_val:
		_precision_ap_val.text = "%.1f°" % ap
	if _precision_lr and absf(_precision_lr.value - lr) > 0.2:
		_precision_lr.set_value_no_signal(lr)
	if _precision_lr_val:
		_precision_lr_val.text = "%.1f°" % lr
	if _precision_depth and absf(_precision_depth.value - dep) > 0.4:
		_precision_depth.set_value_no_signal(dep)
	if _precision_depth_val:
		_precision_depth_val.text = "%.1f mm" % dep
	var pm_on := bool(ctl.get("pivot_move_enabled")) if "pivot_move_enabled" in ctl else false
	var sl_mm: Vector2 = ctl.call("pivot_slide_mm") if ctl.has_method("pivot_slide_mm") else Vector2.ZERO
	for pair in [[_precision_slide_ap, _precision_slide_ap_val, sl_mm.x], [_precision_slide_lr, _precision_slide_lr_val, sl_mm.y]]:
		var s_sl: HSlider = pair[0]
		var s_vl: Label = pair[1]
		if s_sl:
			s_sl.editable = pm_on
			s_sl.modulate = Color(1, 1, 1, 1.0 if pm_on else 0.45)
			if absf(s_sl.value - float(pair[2])) > 0.2:
				s_sl.set_value_no_signal(float(pair[2]))
		if s_vl:
			s_vl.text = ("%.1f mm" % float(pair[2])) if pm_on else "关闭"
	if _btn_angle_lock and ctl:
		var locked := bool(ctl.get("angle_lock")) if "angle_lock" in ctl else true
		if _btn_angle_lock.button_pressed != locked:
			_btn_angle_lock.set_pressed_no_signal(locked)
		_style_button(_btn_angle_lock, locked)
	_precision_syncing = false


func _bind_vagina() -> void:
	var vm := _vagina()
	if vm == null:
		return
	if vm.has_signal("mode_changed") and not vm.is_connected("mode_changed", _on_vagina_mode):
		vm.connect("mode_changed", _on_vagina_mode)
	if vm.has_signal("tool_changed") and not vm.is_connected("tool_changed", _on_vagina_tool_changed):
		vm.connect("tool_changed", _on_vagina_tool_changed)
	if vm.has_signal("camera_preset_changed") and not vm.is_connected("camera_preset_changed", _on_vagina_preset_changed):
		vm.connect("camera_preset_changed", _on_vagina_preset_changed)


func _on_vagina_enter() -> void:
	var g := _game()
	if g and g.has_method("toggle_vagina"):
		if not is_vagina_active():
			g.call("toggle_vagina")
	else:
		var vm := _vagina()
		if vm:
			vm.call("enter")
	_refresh_surgery_ui()


func _on_vagina_exit() -> void:
	var vm := _vagina()
	if vm:
		vm.call("exit")
	_refresh_surgery_ui()


func _on_vagina_mode(_active: bool) -> void:
	if _active:
		close_panels()
	_refresh_surgery_ui()
	_sync_from_systems()


func _on_vagina_tool_changed(_tool: String) -> void:
	_refresh_surgery_ui()


func _on_vagina_preset_changed(_p: String) -> void:
	_refresh_surgery_ui()


func _on_vagina_tool_picked(tool: String) -> void:
	var vm := _vagina()
	if vm:
		vm.call("set_tool", tool)
	_refresh_surgery_ui()


func _on_vagina_preset(preset: String) -> void:
	var vm := _vagina()
	if vm:
		vm.call("set_camera_preset", preset, false)
	_refresh_surgery_ui()


func _refresh_vagina_ui() -> void:
	_bind_vagina()
	var vm := _vagina()
	var g := _game()
	var on_bed := _player != null and str(_player.get("occupancy")) == "exam_bed"
	if not on_bed and g and g.has_method("can_toggle_vagina"):
		on_bed = bool(g.call("can_toggle_vagina"))
	var active := vm != null and bool(vm.call("is_active"))
	var surgery_on := is_surgery_active()
	var v := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1280, 720)
	var sl := _safe.x + 16.0
	var st := _safe.y + 16.0
	if _btn_vagina_enter:
		var obs_v := g != null and g.has_method("can_enter_body_mode_from_observe") and bool(g.call("can_enter_body_mode_from_observe"))
		_btn_vagina_enter.visible = (on_bed or obs_v) and not active and not surgery_on and not is_map_open() and not is_endoscope_active()
		var enter_x := sl + (128.0 if touch_ui else 112.0)
		if _btn_surgery_enter and _btn_surgery_enter.visible:
			enter_x = _btn_surgery_enter.position.x + maxf(_btn_surgery_enter.size.x, _btn_surgery_enter.custom_minimum_size.x) + 8.0
		_btn_vagina_enter.position = Vector2(enter_x, st + 56.0 + _chrome_extra_y)
		_btn_vagina_enter.custom_minimum_size = Vector2(120, 40) if touch_ui else Vector2(100, 32)
	if _btn_vagina_exit:
		_btn_vagina_exit.visible = active
		_btn_vagina_exit.position = Vector2(sl, st)
		_btn_vagina_exit.custom_minimum_size = Vector2(160, 40) if touch_ui else Vector2(140, 32)
	if _vagina_bar:
		_vagina_bar.visible = active
		_vagina_bar.position = Vector2(sl, st + 48.0)
		if touch_ui:
			_vagina_bar.add_theme_constant_override("separation", 10)
			for b in [_btn_cam_free, _btn_cam_introitus, _btn_cam_abdomen, _btn_tool_speculum, _btn_spec_remove]:
				if b:
					b.custom_minimum_size = Vector2(maxf(b.custom_minimum_size.x, 80.0), 48.0)
					b.add_theme_font_size_override("font_size", 16)
	if not active:
		if _speculum_box and not surgery_on:
			_speculum_box.visible = false
		if _btn_spec_remove and not surgery_on:
			_btn_spec_remove.visible = false
		if _ball_box:
			_ball_box.visible = false
		if _ub_box:
			_ub_box.visible = false
		if _btn_precision:
			_btn_precision.visible = false
		if _btn_pivot_move:
			_btn_pivot_move.visible = false
		if _precision_box:
			_precision_box.visible = false
		if _prolapse_label:
			_prolapse_label.visible = false
		return
	var preset := str(vm.call("current_preset")) if vm else "free"
	if _btn_cam_free:
		_btn_cam_free.set_pressed_no_signal(preset == "free")
		_style_button(_btn_cam_free, preset == "free")
	if _btn_cam_introitus:
		_btn_cam_introitus.set_pressed_no_signal(preset == "introitus")
		_style_button(_btn_cam_introitus, preset == "introitus")
	if _btn_cam_abdomen:
		_btn_cam_abdomen.set_pressed_no_signal(preset == "abdomen")
		_style_button(_btn_cam_abdomen, preset == "abdomen")
	var tool := str(vm.call("current_tool")) if vm else ""
	if _btn_tool_speculum:
		_btn_tool_speculum.visible = true
		_btn_tool_speculum.disabled = false
		_btn_tool_speculum.set_pressed_no_signal(tool == "speculum")
		_style_button(_btn_tool_speculum, tool == "speculum")
	if _vagina_tool_btns.has("anal_ball"):
		var ab: Button = _vagina_tool_btns["anal_ball"]
		if ab:
			ab.set_pressed_no_signal(tool == "anal_ball")
			_style_button(ab, tool == "anal_ball")
	if _vagina_tool_btns.has("ball_rod"):
		var bb: Button = _vagina_tool_btns["ball_rod"]
		if bb:
			bb.visible = true
			bb.disabled = false
			bb.modulate = Color(1, 1, 1, 1)
			bb.set_pressed_no_signal(tool == "ball_rod")
			_style_button(bb, tool == "ball_rod")
	var s := _surgery()
	var spec_in := s != null and s.has_method("is_speculum_present") and bool(s.call("is_speculum_present"))
	var spec_ready := s != null and s.has_method("is_speculum_inserted") and bool(s.call("is_speculum_inserted"))
	if _btn_spec_remove:
		_btn_spec_remove.visible = tool == "speculum" and spec_in
	if _speculum_box:
		_speculum_box.visible = tool == "speculum" and spec_in
		var bar_y := st + (104.0 if touch_ui else 92.0)
		_speculum_box.position = Vector2(sl, bar_y)
		if touch_ui and _speculum_slider:
			_speculum_slider.custom_minimum_size = Vector2(280, 32)
		if spec_in and _speculum_slider and s.has_method("speculum_angle"):
			var ang := float(s.call("speculum_angle"))
			if absf(_speculum_slider.value - ang) > 0.25:
				_speculum_slider.set_value_no_signal(ang)
			if _speculum_value:
				_speculum_value.text = "%.0f°" % ang
		var depth_on := s != null and s.has_method("is_speculum_depth_control") and bool(s.call("is_speculum_depth_control"))
		if _btn_spec_place:
			_btn_spec_place.visible = true
			_btn_spec_place.disabled = not spec_in
		if _btn_spec_depth:
			_btn_spec_depth.visible = true
			_btn_spec_depth.disabled = not spec_in
			if _btn_spec_depth.toggle_mode:
				_btn_spec_depth.set_pressed_no_signal(depth_on)
			_style_button(_btn_spec_depth, depth_on)

	if _vagina_tool_btns.has("uterus_balloon"):
		var ubt: Button = _vagina_tool_btns["uterus_balloon"]
		if ubt:
			ubt.set_pressed_no_signal(tool == "uterus_balloon")
			_style_button(ubt, tool == "uterus_balloon")
	if _ub_box:
		_refresh_ub_box()
		_ub_box.position = Vector2(sl, st + (104.0 if touch_ui else 92.0) + (96.0 if _speculum_box and _speculum_box.visible else 0.0))
	if _ball_box:
		_ball_box.visible = tool == "ball_rod" or tool == "anal_ball"
		var bar_yb := st + (104.0 if touch_ui else 92.0)
		if _speculum_box and _speculum_box.visible:
			bar_yb += 96.0
		_ball_box.position = Vector2(sl, bar_yb)
		if touch_ui and _ball_slider:
			_ball_slider.custom_minimum_size = Vector2(280, 32)
		var ctl: Node = vm.call("tool_controller") if vm and vm.has_method("tool_controller") else null
		if ctl and "diameter" in ctl and _ball_slider:
			var mm := float(ctl.diameter) * 1000.0
			if absf(_ball_slider.value - mm) > 0.25:
				_ball_slider.set_value_no_signal(mm)
			if _ball_value:
				_ball_value.text = "%.0f mm" % mm
		var prec_y := bar_yb + (52.0 if touch_ui else 44.0)
		if _btn_precision:
			_btn_precision.visible = tool == "ball_rod"
			_btn_precision.position = Vector2(sl, prec_y)
			_btn_precision.custom_minimum_size = Vector2(140, 40) if touch_ui else Vector2(120, 32)
			var pon := ctl != null and bool(ctl.get("precision_mode")) if ctl and "precision_mode" in ctl else false
			_btn_precision.set_pressed_no_signal(pon)
			_style_button(_btn_precision, pon)
		if _btn_pivot_move:
			_btn_pivot_move.visible = tool == "ball_rod"
			_btn_pivot_move.position = Vector2(sl + (148.0 if touch_ui else 128.0), prec_y)
			_btn_pivot_move.custom_minimum_size = Vector2(150, 40) if touch_ui else Vector2(130, 32)
			var pmo := bool(ctl.get("pivot_move_enabled")) if ctl and "pivot_move_enabled" in ctl else false
			_btn_pivot_move.set_pressed_no_signal(pmo)
			_style_button(_btn_pivot_move, pmo)
		if _precision_box:
			_precision_box.visible = tool == "ball_rod" and ctl != null and bool(ctl.get("precision_mode")) if ctl and "precision_mode" in ctl else false
			_precision_box.position = Vector2(sl, prec_y + (48.0 if touch_ui else 40.0))
			if touch_ui:
				if _precision_ap:
					_precision_ap.custom_minimum_size = Vector2(280, 32)
				if _precision_lr:
					_precision_lr.custom_minimum_size = Vector2(280, 32)
				if _precision_depth:
					_precision_depth.custom_minimum_size = Vector2(280, 32)
				if _precision_slide_ap:
					_precision_slide_ap.custom_minimum_size = Vector2(280, 32)
				if _precision_slide_lr:
					_precision_slide_lr.custom_minimum_size = Vector2(280, 32)
			_sync_precision_sliders()
	elif _btn_precision:
		_btn_precision.visible = false
		if _btn_pivot_move:
			_btn_pivot_move.visible = false
		if _precision_box:
			_precision_box.visible = false
	_refresh_prolapse_label(sl, st + (104.0 if touch_ui else 92.0) + (64.0 if _ball_box and _ball_box.visible else 0.0) + (100.0 if _ub_box and _ub_box.visible else 0.0) + (96.0 if _speculum_box and _speculum_box.visible else 0.0))


const PROLAPSE_GRADE_TEXT := ["", "I 度 · 宫颈下移", "II 度 · 宫颈到达阴道口", "III 度 · 宫颈脱出", "IV 度 · 子宫完全脱出"]


var _prol_lbl_pos := Vector2(16, 120)


func _tick_prolapse_label() -> void:
	if _prolapse_label == null:
		return
	var vm := _vagina()
	if vm == null or not bool(vm.call("is_active")):
		_prolapse_label.visible = false
		return
	_refresh_prolapse_label(_prol_lbl_pos.x, _prol_lbl_pos.y)


## 0.4.12：阴道互动中显示子宫脱垂等级（没有脱垂时隐藏）。
func _refresh_prolapse_label(x: float, y: float) -> void:
	if _prolapse_label == null:
		return
	_prol_lbl_pos = Vector2(x, y)
	var org: Node = _player.call("get_organs") if _player and _player.has_method("get_organs") else null
	var on := org != null and org.has_method("has_prolapse") and bool(org.call("has_prolapse"))
	if not on:
		_prolapse_label.visible = false
		return
	var pc: Node = org.call("prolapse")
	var g := clampi(int(pc.get("grade")), 0, 4)
	_prolapse_label.text = "子宫脱垂 %s（%d%%）" % [PROLAPSE_GRADE_TEXT[g] if g > 0 else "0 度", int(round(float(pc.call("amount")) * 100.0))]
	_prolapse_label.position = Vector2(x, y)
	_prolapse_label.visible = true


# ------------------------------------------------------------------ 0.4.89 子宫气球面板
var _ub_box: VBoxContainer
var _ub_value: Label
var _ub_slider: HSlider
var _ub_plus: Button
var _ub_minus: Button


func _build_ub_box(root: Control) -> void:
	_ub_box = VBoxContainer.new()
	_ub_box.name = "UterusBalloonBox"
	_ub_box.visible = false
	_ub_box.add_theme_constant_override("separation", 4)
	_ub_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var t := Label.new()
	t.text = "子宫气球"
	t.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	row.add_child(t)
	_ub_value = Label.new()
	_ub_value.name = "UterusBalloonValue"
	_ub_value.text = "0 ml"
	_ub_value.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	row.add_child(_ub_value)
	_ub_box.add_child(row)
	_ub_slider = HSlider.new()
	_ub_slider.name = "UterusBalloonSlider"
	_ub_slider.min_value = 0.0
	_ub_slider.max_value = 5000.0
	_ub_slider.step = 10.0
	_ub_slider.custom_minimum_size = Vector2(240, 22)
	_ub_slider.value_changed.connect(_on_ub_slider)
	numeric_input.register_range(_ub_slider, "子宫球囊体积（ml）", "uterus_balloon_volume", row)
	_ub_box.add_child(_ub_slider)
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 8)
	_ub_plus = _make_chrome_button("放大 +")
	_ub_plus.name = "UterusBalloonPlus"
	_ub_plus.button_down.connect(func(): _ub_hold(1))
	_ub_plus.button_up.connect(func(): _ub_hold(0))
	_ub_minus = _make_chrome_button("缩小 -")
	_ub_minus.name = "UterusBalloonMinus"
	_ub_minus.button_down.connect(func(): _ub_hold(-1))
	_ub_minus.button_up.connect(func(): _ub_hold(0))
	brow.add_child(_ub_plus)
	brow.add_child(_ub_minus)
	_ub_box.add_child(brow)
	root.add_child(_ub_box)


func _ub_ctl() -> Node:
	var vm := _vagina()
	if vm and vm.has_method("tool_controller") and str(vm.call("current_tool")) == "uterus_balloon":
		return vm.call("tool_controller")
	return null


func _ub_hold(d: int) -> void:
	var ctl := _ub_ctl()
	if ctl and ctl.has_method("set_hold"):
		ctl.call("set_hold", d)


func _on_ub_slider(v: float) -> void:
	var ctl := _ub_ctl()
	if ctl and ctl.has_method("set_balloon_ml"):
		ctl.call("set_balloon_ml", v)
	_refresh_ub_box()


func _refresh_ub_box() -> void:
	if _ub_box == null:
		return
	var ctl := _ub_ctl()
	_ub_box.visible = ctl != null
	if ctl == null:
		return
	var ml := float(ctl.get("balloon_ml"))
	if _ub_slider and absf(_ub_slider.value - ml) > 5.0:
		_ub_slider.set_value_no_signal(ml)
	if _ub_value:
		var ok := bool(ctl.call("can_inflate"))
		_ub_value.text = "%d ml%s" % [int(round(ml)), "" if ok else "（先插入宫腔 / 脱垂子宫宫口）"]
	if touch_ui:
		if _ub_slider:
			_ub_slider.custom_minimum_size = Vector2(280, 32)
		for b in [_ub_plus, _ub_minus]:
			if b:
				b.custom_minimum_size = Vector2(96, 44)


func _on_ball_diameter(v: float) -> void:
	var vm := _vagina()
	var ctl: Node = vm.call("tool_controller") if vm and vm.has_method("tool_controller") else null
	if ctl and ctl.has_method("set_diameter"):
		ctl.call("set_diameter", v * 0.001)
	if _ball_value:
		_ball_value.text = "%.0f mm" % v
