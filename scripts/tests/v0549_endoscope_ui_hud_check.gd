extends SceneTree
## t238u：实测逻辑横屏矩形（含手绘触控按钮），不依赖渲染器。
var fails := 0
var main: Node
var hud: Node
var player: Node3D
var ui: Node
var scope: Node
var badge: Label
var toggle: CheckButton


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(condition: bool, message: String) -> void:
	if not condition:
		fails += 1
		push_error("v0549: FAIL " + message)


func _visible_rect(control: Control) -> Rect2:
	var rect := control.get_global_rect()
	var parent := control.get_parent()
	while parent is Control:
		if parent.clip_contents:
			rect = rect.intersection(parent.get_global_rect())
		parent = parent.get_parent()
	return rect


func _buttons(node: Node, out: Dictionary) -> void:
	for child in node.get_children():
		if child is Control and not child.is_visible_in_tree():
			continue
		if child is BaseButton:
			var rect := _visible_rect(child)
			if rect.has_area():
				out[str(child.get_path())] = rect
		_buttons(child, out)


func _layout(tag: String, overlays: Array[Control] = []) -> void:
	var rects := {}
	_buttons(hud, rects)
	var touch: Control = hud.get_touch_controls()
	if touch.is_visible_in_tree() and not touch.call("_blocked"):
		var buttons: Dictionary = touch.call("buttons")
		for id in buttons:
			rects["touch/" + id] = buttons[id][0]
	for overlay in overlays:
		if overlay and overlay.is_visible_in_tree():
			rects[str(overlay.get_path())] = overlay.get_global_rect()
	var overlay_paths := {}
	for overlay in overlays:
		if overlay:
			overlay_paths[str(overlay.get_path())] = true
	var screen := root.get_visible_rect()
	var keys := rects.keys()
	for i in keys.size():
		var first: Rect2 = rects[keys[i]]
		_ok(screen.grow(0.5).encloses(first), "%s %s outside viewport: %s" % [tag, keys[i], first])
		for j in range(i + 1, keys.size()):
			if (overlay_paths.has(keys[j]) and str(keys[i]).begins_with(str(keys[j]) + "/")) \
					or (overlay_paths.has(keys[i]) and str(keys[j]).begins_with(str(keys[i]) + "/")):
				continue
			var second: Rect2 = rects[keys[j]]
			_ok(not first.intersects(second), "%s %s %s overlaps %s %s" % [tag, keys[i], first, keys[j], second])


func _monitor_labels() -> void:
	var frame: Control = ui.get("view_frame")
	var volume: Label = ui.get("volume_label")
	_ok(frame.is_ancestor_of(volume), "volume is inside the probe monitor")
	_ok(volume.is_visible_in_tree() and volume.text.contains("体内") and volume.text.contains("/ 5000 ml"), "monitor shows volume and capacity")
	var rect := volume.get_global_rect()
	_ok(frame.get_global_rect().encloses(rect), "volume fits monitor: %s" % rect)
	var labels: Array[Control] = [volume, ui.get("info_label"), ui.get("location_label"), ui.get("view_grip")]
	for i in labels.size():
		_ok(frame.get_global_rect().encloses(labels[i].get_global_rect()), "monitor encloses %s" % labels[i].name)
		for j in range(i + 1, labels.size()):
			_ok(not labels[i].get_global_rect().intersects(labels[j].get_global_rect()),
				"monitor labels %s / %s separated" % [labels[i].name, labels[j].name])


func _camera(vm: Node) -> void:
	var anchor: Vector3 = player.get("_orbit_anchor_world")
	var target: Vector3 = vm.call("organ_group_center")
	var front: Vector3 = vm.call("canal_up_world")
	var camera: Camera3D = player.call("get_camera")
	_ok(bool(scope.get("_owns_camera")), "scope takes the standing orbit camera")
	_ok(anchor.distance_to(target) < 0.035, "camera anchor matches the abdomen overview: %s / %s" % [anchor, target])
	_ok(camera.global_basis.z.dot(front) > 0.90, "camera is on the front of the abdomen")
	_ok(absf(float(player.get("_tp_dist_goal")) - 0.46) < 0.001, "camera uses abdomen preset distance")


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(20)
	hud = main.get_node("HUD")
	player = main.get_node("Player")
	scope = player.call("get_endoscope")
	ui = hud.get("endoscope_ui")
	badge = hud.find_child("DebugStatusBadge", true, false)
	toggle = hud.find_child("DebugStatusToggle", true, false)
	_ok(badge != null and toggle != null, "badge and settings toggle exist")
	if badge == null or toggle == null:
		_finish()
		return
	_ok(badge.visible and toggle.button_pressed and badge.mouse_filter == Control.MOUSE_FILTER_IGNORE, "badge visible by default and ignores input")
	_ok(badge.text.contains("FPS") and badge.text.contains("ms") and badge.text.contains(str(ProjectSettings.get_setting("application/config/version"))) and badge.text.contains("透视"), "badge displays telemetry")
	var settings: Node = main.get_node("GameSettings")
	var lift_initial := bool(settings.get("debug_lift_overlay"))
	settings.set("debug_lift_overlay", true)
	var vm: Node = player.call("get_vagina_mode")
	var surgery: Node = player.call("active_surgery")
	for resolution in [Vector2i(1280, 720), Vector2i(2400, 1080)]:
		root.size = resolution
		hud.call("debug_force_mobile", 1.0)
		player.call("set_play_mode", 0)
		await _frames(5)
		var tag := str(resolution)
		var lift: Label = hud.get("_lift_debug_label")
		var hp: Control = hud.get("_hp_box")
		_layout(tag + " standing", [badge, hp, lift])
		var menu: Button = hud.get("_btn_settings")
		menu.pressed.emit()
		await _frames(4)
		_layout(tag + " settings", [badge, hp, lift])
		toggle.button_pressed = false
		_ok(not badge.visible, "settings toggle hides badge")
		toggle.button_pressed = true
		_ok(badge.visible, "settings toggle shows badge again")
		menu.pressed.emit()
		_ok(bool(ui.call("choose_site", "anus")), "enter endoscope")
		await _frames(16)
		_camera(vm)
		_ok(badge.visible and badge.text.contains("内窥镜") and lift.visible, "debug overlays visible with probe controls")
		var frame: Control = ui.get("view_frame")
		var forward: Control = ui.get("btn_fwd")
		var tools: Dictionary = ui.get("tool_buttons")
		var last_x := 0.0
		var row_y: float = tools.values()[0].position.y
		for id in tools:
			var button: Button = tools[id]
			var r := button.get_global_rect()
			_ok(button.position.y == row_y and r.position.x >= last_x and r.end.y < forward.position.y, "tool %s sits in the row above forward" % id)
			last_x = r.end.x
			scope.call("set_tool", id)
			await _frames(3)
			_layout(tag + " scope/" + id, [badge, hp, lift, frame])
			_monitor_labels()
		ui.call("set_fullscreen", true)
		await _frames(3)
		_ok(not badge.visible, "badge yields to fullscreen monitor")
		_layout(tag + " scope/fullscreen", [badge, hp, lift, ui.get("location_label"), ui.get("info_label"), ui.get("volume_label")])
		ui.call("set_fullscreen", false)
		menu.pressed.emit()
		await _frames(3)
		_layout(tag + " scope/settings", [badge, hp, lift, frame])
		menu.pressed.emit()
		scope.call("force_off")
		_ok(bool(vm.call("enter_standing")), "enter standing vagina mode")
		vm.call("set_tool", "ball_rod")
		await _frames(5)
		var section: Node = vm.call("cross_section")
		var section_panel: Control = section.get("_panel") if section else null
		_layout(tag + " vagina", [badge, hp, lift, section_panel])
		vm.call("exit")
		_ok(bool(surgery.call("enter_surgery_standing")), "enter standing surgery")
		await _frames(4)
		_layout(tag + " surgery", [badge, hp, lift])
		surgery.call("exit_surgery")
		await _frames(4)
	root.size = Vector2i(1280, 720)
	hud.call("debug_force_mobile", 2.0)
	await _frames(5)
	_ok(bool(ui.call("choose_site", "anus")), "enter scope at 2x UI scale")
	scope.call("set_tool", "shock")
	await _frames(5)
	_monitor_labels()
	_layout("1280x720 at 2x scope", [badge, hud.get("_hp_box"), ui.get("view_frame")])
	scope.call("force_off")
	settings.call("set_debug_lift_overlay", lift_initial)
	main.queue_free()
	await _frames(3)
	_finish()


func _finish() -> void:
	print("v0549_endoscope_ui_hud_check: fails=", fails)
	quit(1 if fails > 0 else 0)
