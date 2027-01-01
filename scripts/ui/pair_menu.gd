extends Control
const Agent = preload("res://scripts/npc/npc_agent.gd")

class Indicator extends Control:
	var xy := Vector2.ZERO
	const BOX := Rect2(16,42,176,132)

	func dot() -> Vector2:
		return BOX.get_center()+xy*(BOX.size*.5-Vector2.ONE*6)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO,size),Color(.035,.06,.105,.91))
		draw_rect(BOX,Color(.58,.83,1),false,2)
		var center := BOX.get_center()
		var line := Color(.58,.83,1,.28)
		draw_line(Vector2(16,center.y),Vector2(192,center.y),line)
		draw_line(Vector2(center.x,42),Vector2(center.x,174),line)
		draw_circle(dot(),11,Color(.12,1,.84,.24))
		draw_circle(dot(),5,Color(.3,1,.86))


var control_button: Button
var indicator := Indicator.new()
var depth_slider := HSlider.new()
var thrust_button: Button
var reset_button: Button
var touch_was_visible := false
var control_captured := false
var hud: Node
var core: Node
var target: Node
var open_button: Button
var observe_button: Button
var finish_button: Button
var panel := PanelContainer.new()
var choices := VBoxContainer.new()
var role_button: Button
var player_role := "actor"
var pending := ""
var captured := false
var _actions: Array[Button] = []


func button(title: String, parent: Control, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.focus_mode = FOCUS_NONE
	b.custom_minimum_size = Vector2(136,54)
	b.pressed.connect(action)
	parent.add_child(b)
	hud._style_button(b,true)
	return b


func setup(owner_hud: Node) -> void:
	hud = owner_hud
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	open_button = button("互动 (I)",self,toggle)
	finish_button = button("结束互动",self,stop)
	observe_button = button("观察模式",self,func(): hud._player.toggle_pair_observe())
	control_button = button("互动控制",self,_toggle_control)
	_actions = [control_button, observe_button, open_button, finish_button, hud._possess_aim_btn, hud._near_companion]
	add_child(indicator)
	indicator.size = Vector2(208,284)
	indicator.hide()
	for caption in ["互动偏移","深度"]:
		var label := Label.new()
		label.text = caption
		label.position = Vector2(16,8 if caption=="互动偏移" else 190)
		indicator.add_child(label)
	depth_slider.min_value = -1
	depth_slider.max_value = 1
	depth_slider.step = .01
	depth_slider.value = 0
	depth_slider.position = Vector2(66,180)
	depth_slider.size = Vector2(126,44)
	depth_slider.focus_mode = FOCUS_NONE
	depth_slider.value_changed.connect(func(v): core.control_depth = v)
	hud.numeric_input.register_range(depth_slider, "互动深度", "pair_depth")
	indicator.add_child(depth_slider)
	reset_button = button("复位",indicator,_reset_control)
	reset_button.position = Vector2(16,226)
	reset_button.custom_minimum_size = Vector2(176,48)
	thrust_button = button("",indicator,_toggle_thrust)
	thrust_button.position = Vector2(75,226)
	thrust_button.custom_minimum_size = Vector2(117,48)
	thrust_button.add_theme_font_size_override("font_size",15)
	add_child(panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(.065,.095,.15,.94)
	style.set_corner_radius_all(16)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel",style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",10)
	panel.add_child(column)
	var title := Label.new()
	title.text = "互动菜单"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size",22)
	column.add_child(title)
	role_button = button("模式：攻（主控实施）",column,toggle_role)
	var scroll := ScrollContainer.new()
	hud.style_menu_scroll(scroll, panel)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(246,232)
	column.add_child(scroll)
	choices.size_flags_horizontal = SIZE_EXPAND_FILL
	hud._menu_content(scroll, choices)
	button("关闭",column,close)
	panel.hide()
	hide()


func refresh(sys: Node) -> void:
	if hud.is_map_open():
		hide()
		for b in [control_button,observe_button,open_button,finish_button]:
			b.hide()
		return
	var active: bool = core != null and core.state != 0
	if not active:
		var previous := target
		target = sys.companion_candidate(true) if not sys.player.weapon_drawn() else null
		if target != previous and panel.visible:
			close()
		if target and not core:
			core = sys.pair_interactions()
			core.changed.connect(_changed)
	visible = active or target != null
	if not visible:
		close()
		_layout_actions()
		return
	var center := get_viewport_rect().size*.5
	var controlling: bool = active and core.interaction_control_mode
	control_button.visible = active and not core.npc_pair and core.state in [core.State.ALIGN,core.State.ENTER,core.State.ACTIVE]
	indicator.position = Vector2(size.x-hud._safe.z-224,hud._safe.y+16)
	open_button.visible = not controlling
	finish_button.visible = active and not controlling
	observe_button.visible = active and not controlling
	_layout_actions()
	observe_button.text = "退出观察" if sys.player.pair_observing else "观察模式"
	panel.position = center - panel.size*.5
	if active and (Input.get_vector("move_left","move_right","move_forward","move_back").length()>.1 or sys.player.touch_move.length()>.1):
		stop()


func _layout_actions() -> void:
	var touch: bool = hud.touch_ui
	var extent := Vector2(112,40) if touch else Vector2(104,34)
	var viewport := get_viewport_rect().size
	var right: float = viewport.x-hud._safe.z-16
	var row: float = indicator.position.y+294 if indicator.visible else maxf(hud._safe.y+64,viewport.y*.28)
	var font_size := 16 if touch else 13
	# NPC actions occupy the same stack as clone actions.
	var context: HBoxContainer = hud._npc_context
	if context and context.visible:
		context.size = context.get_combined_minimum_size()
		context.position = Vector2(right - context.size.x, roundf(row))
		row += context.size.y + 6.
	# Pack active actions first, keeping distinct slots even during visibility changes.
	for shown in [true,false]:
		for b in _actions:
			if (b.visible and b.get_parent().visible) != shown:
				continue
			b.clip_text = true
			# Reapplying the same theme override invalidates text layout.
			if not b.has_theme_font_size_override("font_size") or b.get_theme_font_size("font_size") != font_size:
				b.add_theme_font_size_override("font_size", font_size)
			b.custom_minimum_size = extent
			b.size = extent
			b.position = Vector2(right-extent.x,roundf(row))
			row += extent.y+6


func toggle() -> void:
	if not is_visible_in_tree() or indicator.visible:
		return
	if panel.visible:
		close()
		return
	for child in choices.get_children():
		child.free()
	for item in core.list_interactions():
		if target is Agent and item.id not in core.NpcPair.CLIPS:
			continue
		button(item.label,choices,choose.bind(item.id))
	captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if captured:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	panel.show()


func close() -> void:
	panel.hide()
	if captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		captured = false


func toggle_role() -> void:
	player_role = "receiver" if player_role=="actor" else "actor"
	role_button.text = "模式：攻（主控实施）" if player_role=="actor" else "模式：受（同伴实施）"
	if core.state in [core.State.ALIGN,core.State.ENTER,core.State.ACTIVE]:
		choose(core.interaction_id)


func choose(id: String) -> void:
	close()
	if core.state == 0:
		if target and target == core._host.companion_candidate(true):
			core.begin(id,target,player_role)
	else:
		pending = id
		core.finish()


func _changed(state: int) -> void:
	if indicator.visible and not core.interaction_control_mode:
		_sync_control()
	if state == core.State.ABORT:
		pending = ""
	if state == core.State.IDLE:
		close()
		if pending != "":
			var id := pending
			pending = ""
			if is_instance_valid(target):
				core.begin(id,target,player_role)


func stop() -> bool:
	var handled := panel.visible
	close()
	pending = ""
	if core and core.state != 0:
		core.finish()
		return true
	return handled


func _toggle_control() -> void:
	close()
	core.set_control_mode(not core.interaction_control_mode)
	_sync_control()


func _sync_control() -> void:
	var enabled: bool = core.interaction_control_mode
	if enabled == indicator.visible:
		return
	indicator.visible = enabled
	control_button.text = "退出控制" if enabled else "互动控制"
	mouse_filter = MOUSE_FILTER_STOP if enabled else MOUSE_FILTER_IGNORE
	if enabled:
		touch_was_visible = hud._touch.visible
		_sync_control_values()
		control_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		if control_captured:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif control_captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if is_inside_tree() and hud.is_inside_tree():
		hud.set_pair_control_ui(enabled)
		refresh(core._host)


func _reset_control() -> void:
	core.reset_control()
	_sync_control_values()


func _toggle_thrust() -> void:
	core.auto_thrust = not core.auto_thrust
	_sync_control_values()


func _sync_control_values() -> void:
	thrust_button.visible = core.strike!=null or core.stomp!=null or core.fist!=null or core.navel!=null
	thrust_button.text = ("自动击打: " if core.strike else "自动踩踏: " if core.stomp else "自动抽插: ")+("开" if core.auto_thrust else "关")
	reset_button.custom_minimum_size.x = 55 if thrust_button.visible else 176
	reset_button.size.x = reset_button.custom_minimum_size.x
	depth_slider.set_value_no_signal(core.control_depth)
	indicator.xy = core.control_xy
	indicator.queue_redraw()


# GUI pointer capture keeps a drag owned by the slider/button where it began.
func _gui_input(event: InputEvent) -> void:
	if not indicator.visible:
		return
	accept_event()
	if event is InputEventScreenDrag or (event is InputEventMouseMotion and
			event.device != InputEvent.DEVICE_ID_EMULATION and
			event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT)):
		core.control_xy += event.relative/maxf(100.,size.y*.32)
		indicator.xy = core.control_xy
		indicator.queue_redraw()
