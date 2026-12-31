extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const HUD = preload("res://scripts/hud.gd")

var fails := 0
var applied: Array[float] = []


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)


func frame() -> void:
	await process_frame
	await process_frame


func gesture(at: Vector2, delta := Vector2.ZERO, touch := false) -> void:
	var press: InputEvent
	if touch:
		press = InputEventScreenTouch.new()
	else:
		press = InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
	press.position = at
	press.pressed = true
	root.push_input(press, true)
	if touch:
		var emulated := InputEventMouseButton.new()
		emulated.device = InputEvent.DEVICE_ID_EMULATION
		emulated.button_index = MOUSE_BUTTON_LEFT
		emulated.position = at
		emulated.pressed = true
		root.push_input(emulated, true)
	if delta != Vector2.ZERO:
		var drag: InputEvent
		if touch:
			drag = InputEventScreenDrag.new()
		else:
			drag = InputEventMouseMotion.new()
			drag.button_mask = MOUSE_BUTTON_MASK_LEFT
		drag.position = at + delta
		drag.relative = delta
		root.push_input(drag, true)
	var release := press.duplicate()
	release.position = at + delta
	release.pressed = false
	root.push_input(release, true)
	if touch:
		var emulated := InputEventMouseButton.new()
		emulated.device = InputEvent.DEVICE_ID_EMULATION
		emulated.button_index = MOUSE_BUTTON_LEFT
		emulated.position = at + delta
		root.push_input(emulated, true)


func run() -> void:
	var backup := ConfigFile.new()
	var existed := backup.load(Settings.PATH) == OK
	if existed:
		DirAccess.remove_absolute(Settings.PATH)
	var main := Node.new()
	root.add_child(main)
	var hud := HUD.new()
	main.add_child(hud)
	var settings := Settings.new()
	settings.name = "GameSettings"
	main.add_child(settings)
	check(not settings.numeric_input_mode, "default off with no save")
	hud.setup(null)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(48, 110)
	scroll.size = Vector2(290, 250)
	hud._root_ui.add_child(scroll)
	hud.style_menu_scroll(scroll)
	var rows := VBoxContainer.new()
	hud._menu_content(scroll, rows)
	var existing: HSlider = hud._slider_row(rows, "已有参数", -2.0, 2.0, .25, 0,
		func(v: float): applied.append(v), "existing")[0]
	var filler := Control.new()
	filler.custom_minimum_size.y = 400
	rows.add_child(filler)
	await frame()
	var mode: CheckButton = hud._menu_preferences.get_node("NumericInputMode")
	var editor: Node = hud.numeric_input
	var surface := existing.get_node("NumericInputTap") as Control
	check(not surface.visible and not mode.button_pressed, "mode starts off")
	gesture(existing.get_global_rect().get_center() + Vector2(45, 0))
	check(existing.value > 0 and applied.size() == 1 and editor._dialog == null, "off keeps slider tap")
	existing.set_value_no_signal(0)
	applied.clear()

	mode.button_pressed = true
	var reloaded := Settings.new()
	reloaded.load_cfg()
	check(settings.numeric_input_mode and reloaded.numeric_input_mode and surface.visible, "on persists and updates existing row")
	gesture(existing.get_global_rect().get_center(), Vector2(0, -24), true)
	check(scroll.scroll_vertical > 0 and existing.value == 0 and editor._dialog == null, "touch swipe scrolls without editing")
	scroll.scroll_vertical = 0
	await frame()
	gesture(existing.get_global_rect().get_center(), Vector2(30, 0))
	check(editor._dialog == null and existing.value == 0, "horizontal swipe is not a tap in exact mode")
	gesture(existing.get_global_rect().get_center(), Vector2.ZERO, true)
	await frame()
	if editor._dialog == null or not editor._dialog.visible:
		check(false, "touch tap opens editor")
	else:
		var edit: LineEdit = editor._edit
		check(edit.has_focus() and edit.get_selected_text() == edit.text and existing.value == 0, "focus and selection before editing")
		gesture(existing.get_global_rect().get_center(), Vector2(0, -24), true)
		check(editor._dialog.visible and scroll.scroll_vertical == 0, "modal blocks menu scroll behind it")
		for invalid in ["", "junk", "1 2", "NaN", "inf", "-Infinity", "9e308"]:
			edit.text = invalid
			edit.text_submitted.emit(invalid)
			check(editor._dialog.visible and existing.value == 0 and applied.is_empty(), "reject " + invalid)
		edit.text = " -1.38 "
		edit.text_submitted.emit(edit.text)
		check(not editor._dialog.visible and existing.value == -1.5 and applied == [-1.5], "step negative value and apply once")

		gesture(existing.get_global_rect().get_center())
		edit.text = "99"
		editor._dialog.get_ok_button().pressed.emit()
		check(existing.value == 2 and applied == [-1.5, 2.0], "mouse tap and high clamp")
		gesture(existing.get_global_rect().get_center())
		edit.text = "-99"
		editor._dialog.get_ok_button().pressed.emit()
		check(existing.value == -2 and applied.size() == 3, "low clamp")
		gesture(existing.get_global_rect().get_center())
		edit.text = "0"
		editor._dialog.canceled.emit()
		check(not editor._dialog.visible and existing.value == -2 and applied.size() == 3, "cancel has no effect")

		existing.editable = false
		gesture(existing.get_global_rect().get_center())
		check(not editor._dialog.visible, "non-editable slider ignores tap")
		existing.editable = true

		var dynamic: Array = hud._slider_row(rows, "动态参数", -10.0, 10.0, 0.0, 0.0,
			func(v: float): applied.append(v), "dynamic")
		rows.move_child(dynamic[1].get_parent(), 2)
		rows.move_child(dynamic[0], 3)
		await frame()
		var heading_center: Vector2 = dynamic[1].get_parent().get_global_rect().get_center()
		check(hud.point_over_interactive(heading_center), "exact heading tap stays in HUD during surgery")
		gesture(heading_center)
		check(editor._target == dynamic[0], "dynamic heading tap opens exact editor")
		edit.text = "1,23456789"
		edit.text_submitted.emit(edit.text)
		check(is_equal_approx(dynamic[0].value, 1.23456789) and applied.size() == 4, "step zero and decimal keyboard input")

		hud._toggle_panel(1)
		var prefs: Control = hud._menu_preferences
		prefs.get_parent().get_parent().get_child(0).button_pressed = true
		var prefs_scroll := hud._panel_scroll(hud._panel_settings)
		var dimension: HSlider = prefs.find_children("*", "HSlider", true, false)[0]
		await frame()
		prefs_scroll.ensure_control_visible(dimension)
		await frame()
		var notifications := [0]
		settings.changed.connect(func(): notifications[0] += 1)
		gesture(dimension.get_global_rect().get_center())
		check(editor._target == dimension, "existing menu dimension opens editor")
		edit.text = "43"
		edit.text_submitted.emit(edit.text)
		reloaded.load_cfg()
		check(settings.menu_scroll_width == 43 and reloaded.menu_scroll_width == 43
			and notifications[0] == 1, "drag-end setting applies and saves once")

	mode.button_pressed = false
	reloaded.load_cfg()
	check(not reloaded.numeric_input_mode and not surface.visible, "off persists and restores original hit target")
	reloaded.clock.free()
	reloaded.free()
	main.free()
	if existed:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(Settings.PATH)
	print("v0656_numeric_input_mode_check: fails=%d" % fails)
	quit(int(fails > 0))
