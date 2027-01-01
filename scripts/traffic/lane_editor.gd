extends Control
## 只投影附近的烘焙折线。俯视图的拖动、缩放沿用 MapView。
const Graph = preload("res://scripts/traffic/road_graph.gd")
var graph := Graph.new()
var selected := -1
var linking := false
var _game: Node
var _hud: CanvasLayer
var _settings: Node
var _panel := PanelContainer.new()
var _label := Label.new()
var _buttons := {}
var _center := Vector3.ZERO
var _radius := 80.
var _camera: Camera3D
var _last_view := Transform3D()
var _last_size := Vector2.ZERO
var _dirty := true


func setup(game: Node, hud: CanvasLayer) -> void:
	_game = game
	_hud = hud
	_settings = game.settings
	name = "TrafficOverlay"
	hud._root_ui.add_child(self)
	hud._root_ui.move_child(self, 0)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	game.map_view.traffic_pick = pick
	_panel.name = "TrafficEditor"
	hud._root_ui.add_child(_panel)
	_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.offset_right = -18
	_panel.hide()
	var box := VBoxContainer.new()
	_panel.add_child(box)
	box.add_child(_label)
	_label.custom_minimum_size = Vector2(236, 52)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var grid := GridContainer.new()
	grid.columns = 2
	box.add_child(grid)
	var actions := {"closed":"封路", "one_way":"单行", "reverse":"反向", "speed":"限速",
			"connect":"改连接", "signal":"信号灯", "stop":"停车标志", "undo":"撤销",
			"export":"导出", "exit":"退出修正"}
	for action in actions:
		var button := Button.new()
		button.custom_minimum_size = Vector2(116, 44)
		button.focus_mode = Control.FOCUS_NONE
		button.text = actions[action]
		button.pressed.connect(_action.bind(action))
		grid.add_child(button)
		_buttons[action] = button
	_settings.core_setting_changed.connect(_setting_changed)
	_setting_changed("traffic_edit")


func _setting_changed(key: String) -> void:
	if not key.begins_with("traffic_"):
		return
	var active: bool = _settings.core_value("traffic_debug") or _settings.core_value("traffic_edit")
	set_process(active)
	_dirty = true
	linking = false
	if not _settings.core_value("traffic_edit"):
		selected = -1
		_panel.hide()
		mouse_filter = MOUSE_FILTER_IGNORE
	if not active:
		hide()
	_refresh()


func _process(_delta: float) -> void:
	var overhead: bool = _game.map_view.is_open
	visible = _game._city.visible and not _hud.is_panel_open()
	_panel.visible = visible and _settings.core_value("traffic_edit")
	mouse_filter = MOUSE_FILTER_STOP if _panel.visible and not overhead else MOUSE_FILTER_IGNORE
	if not visible:
		return
	if graph.lanes.is_empty() and not graph.load_graph():
		_label.text = "路网加载失败"
		set_process(false)
		return
	_camera = get_viewport().get_camera_3d()
	if not _camera:
		return
	var center: Vector3 = _game._player.global_position
	if overhead:
		center = Vector3(_game.map_view.pan.x, 0, _game.map_view.pan.y)
	if _dirty or center.distance_to(_center) > .2 or size != _last_size or _last_view != _camera.global_transform:
		_last_view = _camera.global_transform
		_last_size = size
		_radius = _settings.core_value("traffic_radius")
		_center = center
		_dirty = false
		queue_redraw()


func _screen(p: Vector3) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * _camera.unproject_position(p)


func _visible_segment(a: Vector3, b: Vector3) -> bool:
	return a.distance_squared_to(_center) <= _radius * _radius \
		and not _camera.is_position_behind(a) and not _camera.is_position_behind(b)


func _draw() -> void:
	if not is_instance_valid(_camera):
		return
	for j in graph.junctions.values():
		if _center.distance_to(j.pos) < _radius and not _camera.is_position_behind(j.pos):
			var color := Color.ORANGE if j.control == "stop" else Color.WHITE
			draw_arc(_screen(j.pos), 7, 0, TAU, 16, color, 2)
	for walk in graph.crosswalks:
		var poly := PackedVector2Array()
		for corner in walk.polygon:
			var p := Vector3(corner[0], walk.y, corner[1])
			if _center.distance_to(p) > _radius or _camera.is_position_behind(p):
				break
			poly.append(_screen(p))
		if poly.size() == 4:
			poly.append(poly[0])
			draw_polyline(poly, Color.LIME if walk.lanes else Color.ORANGE, 2)
	for id in graph.nearby(_center, _radius, true):
		var lane: Dictionary = graph.lanes[id]
		var color := Color.TOMATO if lane.closed else Color.CYAN
		if id == selected:
			color = Color.YELLOW
			for target in lane.next:
				var link: PackedVector3Array = graph.connectors[Vector2i(id, target)].points
				for k in range(1, link.size()):
					if _visible_segment(link[k-1], link[k]):
						draw_line(_screen(link[k-1]), _screen(link[k]), Color.MAGENTA, 2.)
		elif selected >= 0 and id in graph.lanes[selected].next:
			color = Color.MAGENTA
		var points: PackedVector3Array = lane.points
		var distance := 100.
		for i in range(1, points.size()):
			var p := points[i-1]
			var q := points[i]
			if not _visible_segment(p, q):
				continue
			var a := _screen(p)
			var b := _screen(q)
			draw_line(a, b, color, 4 if id == selected else 2)
			distance += a.distance_to(b)
			if distance >= 70 and a.distance_to(b) > 2:
				var tip := (a + b) * .5
				var d := (a - b).normalized() * 9
				draw_polyline(PackedVector2Array([tip + d.rotated(.55), tip, tip + d.rotated(-.55)]), color, 2)
				distance = 0


func _gui_input(event: InputEvent) -> void:
	if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton
			and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION):
		pick(get_global_transform_with_canvas() * event.position)
		accept_event()


func pick(screen: Vector2) -> bool:
	if not _panel.is_visible_in_tree():
		return false
	var p := get_global_transform_with_canvas().affine_inverse() * screen
	var best := 24.
	var id := -1
	if not is_instance_valid(_camera):
		return false
	for candidate in graph.nearby(_center, _radius, true):
		var points: PackedVector3Array = graph.lanes[candidate].points
		for i in range(1, points.size()):
			var a := points[i-1]
			var b := points[i]
			if not _visible_segment(a, b):
				continue
			var gap := Geometry2D.get_closest_point_to_segment(p, _screen(a), _screen(b)).distance_to(p)
			if gap < best:
				best = gap
				id = candidate
	if id < 0:
		_label.text = "请点车道线，可在俯视地图放大"
	elif linking:
		var add: bool = not id in graph.lanes[selected].next
		linking = false
		_refresh("" if graph.correct(selected, "connect", add, id) else "无可通行连接或保存失败")
	else:
		selected = id
		_refresh()
	return true


func _action(action: String) -> void:
	match action:
		"exit":
			_settings.set_core_value(false, "traffic_edit")
		"export":
			_refresh("已导出至 " + Graph.EXPORT if graph.export_overrides() else "导出失败")
		"undo":
			linking = false
			_refresh("" if graph.undo() else "没有可撤销修正或保存失败")
		"connect":
			linking = not linking
			_refresh()
		_:
			var value: Variant = true
			if action in ["closed", "one_way"]:
				value = not graph.lanes[selected][action]
			elif action == "speed":
				value = float(_settings.core_value("traffic_speed")) / 3.6
			linking = false
			_refresh("" if graph.correct(selected, action, value) else "修正保存失败")


func _refresh(message := "") -> void:
	_dirty = true
	for key in _buttons:
		_buttons[key].disabled = selected < 0 and key not in ["exit", "undo", "export"]
	_label.text = "点选车道 · 可打开俯视地图"
	_buttons.speed.text = "限速 %d" % _settings.core_value("traffic_speed")
	_buttons.connect.text = "取消连接" if linking else "改连接"
	if selected >= 0:
		var l: Dictionary = graph.lanes[selected]
		_buttons.closed.text = "解除封路" if l.closed else "封路"
		_buttons.closed.disabled = l.blocked
		_buttons.one_way.text = "恢复双向" if l.one_way else "单行"
		var sign: String = graph.junctions[l.junction].control
		_label.text = "#%d · %d km/h · %s%s\n后继 %s" % [selected, roundi(l.speed * 3.6),
			"封闭 " if l.closed else "", {"":"无标志", "signal":"信号灯", "stop":"停车"}[sign], l.next]
	if linking:
		_label.text = "点紫色后继断开，点其他出口补连"
	if message:
		_label.text = message
