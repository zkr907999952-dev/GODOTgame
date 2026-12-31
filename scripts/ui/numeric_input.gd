extends Node
## Exact-value entry for HUD numeric controls. Hidden tap surfaces leave normal GUI input intact.
signal mode_changed(enabled: bool)

const DRAG_DISTANCE := 10.0

var enabled := false
var _dialog: AcceptDialog
var _edit: LineEdit
var _error: Label
var _target: Control
var _apply: Callable
var _can_edit: Callable


class TapSurface extends Control:
	var _pointer := -2 # Mouse uses -1. Touch uses the finger index.
	var _start := Vector2.ZERO
	var _dragged := false
	var _open: Callable

	func _init(open: Callable) -> void:
		_open = open
		mouse_force_pass_scroll_events = false
		visibility_changed.connect(func(): _pointer = -2)

	func _gui_input(event: InputEvent) -> void:
		if not (event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag):
			return
		accept_event()
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				_scroll(-48 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 48)
			return
		var pointer: int = event.index if event is InputEventScreenTouch or event is InputEventScreenDrag else -1
		if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
			if event.pressed and _pointer == -2:
				_pointer = pointer
				_start = get_global_transform_with_canvas() * event.position
				_dragged = false
			elif not event.pressed and _pointer == pointer:
				_pointer = -2
				var end: Vector2 = get_global_transform_with_canvas() * event.position
				if not event.is_canceled() and not _dragged and end.distance_to(_start) <= DRAG_DISTANCE \
						and Rect2(Vector2.ZERO, size).has_point(event.position):
					_open.call()
		elif _pointer == pointer and (event is InputEventScreenDrag or event is InputEventMouseMotion):
			if (get_global_transform_with_canvas() * event.position).distance_to(_start) > DRAG_DISTANCE:
				_dragged = true
			if _dragged:
				_scroll(-roundi(event.relative.y))

	func _scroll(pixels: int) -> void:
		var ancestor := get_parent()
		while ancestor and not ancestor is ScrollContainer:
			ancestor = ancestor.get_parent()
		if ancestor:
			ancestor.scroll_vertical += pixels


func set_mode(on: bool) -> void:
	if enabled == on:
		return
	enabled = on
	if not on and _dialog:
		_cancel()
	mode_changed.emit(on)


func register_range(control: Range, title: String, key: Variant, heading: Control = null) -> void:
	control.set_meta("numeric_setting", {
		"key": key, "min": control.min_value, "max": control.max_value, "step": control.step,
	})
	register_control(control, title, func(): return control.value,
		_apply_range.bind(control), func(): return control.editable, heading)


func register_control(control: Control, title: String, read: Callable, apply: Callable,
		can_edit: Callable, heading: Control = null) -> void:
	var open := _open.bind(control, title, read, apply, can_edit)
	_add_surface(control, open)
	if heading is Container:
		# Containers lay out direct children, so put hit surfaces on the labels.
		for child in heading.get_children():
			if child is Label:
				_add_surface(child, open)
	elif heading:
		_add_surface(heading, open)


func _add_surface(control: Control, open: Callable) -> void:
	var surface := TapSurface.new(open)
	surface.name = "NumericInputTap"
	surface.visible = enabled
	mode_changed.connect(surface.set_visible)
	control.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _apply_range(value: float, control: Range) -> void:
	var before := control.value
	if control is Slider:
		control.drag_started.emit()
	# Range applies its own step, rounding, and boundary rules.
	control.value = clampf(value, control.min_value, control.max_value)
	if control is Slider:
		control.drag_ended.emit(control.value != before)


func _open(control: Control, title: String, read: Callable, apply: Callable, can_edit: Callable) -> void:
	if not enabled or not control.is_visible_in_tree() or not can_edit.call():
		return
	if not _dialog:
		_build_dialog()
	if _dialog.visible:
		return
	_target = control
	_apply = apply
	_can_edit = can_edit
	_dialog.title = title
	_edit.text = str(read.call())
	_error.text = ""
	var window := get_window()
	var width := mini(360, window.size.x - 24)
	# Keep the field and actions at the top of the usable area when the IME opens.
	_dialog.popup(Rect2i((window.size.x - width) / 2, 42, width, 0))
	_focus_edit.call_deferred()


func _build_dialog() -> void:
	_dialog = AcceptDialog.new()
	_dialog.name = "NumericInputDialog"
	_dialog.visible = false
	_dialog.transient = true
	_dialog.exclusive = true
	_dialog.unresizable = true
	_dialog.dialog_hide_on_ok = false
	_dialog.ok_button_text = "确认"
	var cancel := _dialog.add_cancel_button("取消")
	for button in [_dialog.get_ok_button(), cancel]:
		button.custom_minimum_size = Vector2(88, 48)
	var column := VBoxContainer.new()
	_dialog.add_child(column)
	_edit = LineEdit.new()
	_edit.name = "NumericValue"
	_edit.custom_minimum_size.y = 48
	_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_edit.select_all_on_focus = true
	column.add_child(_edit)
	_error = Label.new()
	_error.custom_minimum_size.y = 22
	column.add_child(_error)
	_dialog.register_text_enter(_edit)
	_dialog.confirmed.connect(_confirm)
	_dialog.canceled.connect(_cancel)
	add_child(_dialog)


func _focus_edit() -> void:
	if _dialog.visible:
		_edit.grab_focus()
		_edit.select_all()


func _confirm() -> void:
	if not is_instance_valid(_target) or not _target.is_visible_in_tree() or not _can_edit.call():
		_cancel()
		return
	var content := _edit.text.strip_edges().replace(",", ".")
	var value := content.to_float() if content.is_valid_float() else NAN
	if not is_finite(value):
		_error.text = "请输入有效数字"
		_focus_edit()
		return
	var apply := _apply
	_cancel()
	apply.call(value)


func _cancel() -> void:
	_dialog.hide()
	_target = null
	_apply = Callable()
	_can_edit = Callable()
