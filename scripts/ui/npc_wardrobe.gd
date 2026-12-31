extends PanelContainer

const Agent = preload("res://scripts/npc/npc_agent.gd")
signal closed

var target: Agent
var library: Dictionary
var tabs := HFlowContainer.new()
var grid := GridContainer.new()
var scroll := ScrollContainer.new()
var actions := HFlowContainer.new()
var heading := Label.new()
var active := ""
var selected := ""
var rig_id := 0


func _init() -> void:
	hide()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var row := HBoxContainer.new()
	body.add_child(row)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.clip_text = true
	heading.add_theme_font_size_override("font_size", 20)
	row.add_child(heading)
	_button(row, "关闭", closed.emit)
	body.add_child(tabs)
	body.add_child(scroll)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(grid)
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.resized.connect(_columns)
	scroll.get_v_scroll_bar().minimum_size_changed.connect(_columns)
	body.add_child(actions)
	visibility_changed.connect(func():
		if not visible:
			target = null
			_clear(grid)
	)


func _columns() -> void:
	grid.columns = maxi(1, int((scroll.size.x - scroll.get_v_scroll_bar().custom_minimum_size.x) / 122.))


func _button(parent: Control, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(74, 50)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _clear(container: Control) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func present(agent: Agent) -> void:
	target = agent
	rig_id = agent.character.get_instance_id()
	if library.is_empty():
		library = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/ui/wardrobe_manifest.json")).parts
	_clear(tabs)
	var available := {}
	for item in library.values():
		if item.sex == agent.sex:
			available[item.tab] = true
	for tab in ["上衣", "下装", "连身装", "鞋", "丝袜", "内搭", "发型", "配饰"]:
		if available.has(tab):
			_button(tabs, tab, _tab.bind(tab))
	_tab("上衣")


func _tab(tab: String) -> void:
	active = tab
	selected = ""
	heading.text = target.pedestrian_name + " · 换装"
	_clear(actions)
	_clear(grid)
	scroll.scroll_vertical = 0
	for button in tabs.get_children():
		button.disabled = button.text == active
	for id in library:
		var item: Dictionary = library[id]
		if item.sex != target.sex or item.tab != active:
			continue
		var tile := _button(grid, "", _select.bind(id))
		tile.set_meta("id", id)
		tile.custom_minimum_size = Vector2(112, 112)
		tile.expand_icon = true
		tile.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.tooltip_text = id.get_slice(":", 1)
		tile.toggle_mode = true
		var worn := StyleBoxFlat.new()
		worn.bg_color = Color("#174d52")
		worn.border_color = Color("#61ebcc")
		worn.set_border_width_all(4)
		worn.set_corner_radius_all(8)
		tile.add_theme_stylebox_override("pressed", worn)
	_mark()


func _mark() -> void:
	for tile in grid.get_children():
		tile.button_pressed = tile.get_meta("id") in target.appearance.parts


func _select(id: String) -> void:
	selected = id
	_mark()
	_clear(actions)
	var worn: bool = id in target.appearance.parts
	heading.text = id.get_slice(":", 1) + (" · 已穿戴" if worn else "")
	_button(actions, "穿上", _edit.bind(true)).disabled = worn
	_button(actions, "脱下", _edit.bind(false)).disabled = not worn or library[id].slot == "hair"
	_button(actions, "颜色", _palette).disabled = not worn


func _edit(wear: bool) -> void:
	if target.edit_outfit(selected, wear):
		_select(selected)
	else:
		heading.text = "无法换装，请检查配饰上限"


func _palette() -> void:
	_clear(actions)
	for color in ["ffffff","242435","e05365","ffc15e","48cfa7","5592ed","b279dc","ea9fbf"]:
		var swatch := _button(actions, "■", target.color_item.bind(selected, Color(color)))
		swatch.custom_minimum_size.x = 54
		swatch.add_theme_font_size_override("font_size", 32)
		swatch.add_theme_color_override("font_color", Color(color))
	_button(actions, "原色", target.color_item.bind(selected, null))
	_button(actions, "返回", _select.bind(selected))


func _process(_delta: float) -> void:
	if not visible:
		return
	if not is_instance_valid(target) or not target.recruited or target.is_dead() or not target.visible or (
			not target.character or target.character.get_instance_id() != rig_id or target.recovery != Agent.Recovery.NONE
			or not target.core_options.get("npc_wardrobe", true)):
		closed.emit()
		return
	var view := scroll.get_global_rect().grow(112.)
	for tile in grid.get_children():
		if not tile.icon and view.intersects(tile.get_global_rect()):
			tile.icon = load(library[tile.get_meta("id")].thumb)
