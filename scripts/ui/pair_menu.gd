extends Control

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
	scroll.custom_minimum_size = Vector2(246,232)
	column.add_child(scroll)
	choices.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(choices)
	button("关闭",column,close)
	panel.hide()
	hide()


func refresh(sys: Node) -> void:
	var active: bool = core != null and core.state != 0
	if not active:
		target = sys.companion_candidate(true) if not sys.members.is_empty() and not sys.player.weapon_drawn() else null
		if target and not core:
			core = sys.pair_interactions()
			core.changed.connect(_changed)
	visible = active or target != null
	if not visible:
		close()
		return
	var center := get_viewport_rect().size*.5
	open_button.position = center + Vector2(92,44)
	finish_button.position = center + Vector2(92,104)
	finish_button.visible = active
	observe_button.visible = active
	observe_button.position = center + Vector2(92,-16)
	observe_button.text = "退出观察" if sys.player.pair_observing else "观察模式"
	panel.position = center - panel.size*.5
	if active and (Input.get_vector("move_left","move_right","move_forward","move_back").length()>.1 or sys.player.touch_move.length()>.1):
		stop()


func toggle() -> void:
	if not is_visible_in_tree():
		return
	if panel.visible:
		close()
		return
	for child in choices.get_children():
		child.free()
	for item in core.list_interactions():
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
