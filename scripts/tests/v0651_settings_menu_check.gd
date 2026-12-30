extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const HUD = preload("res://scripts/hud.gd")
var fails := 0


class MenuHost extends Node:
	var current_map := "room"

	func switch_map():
		pass

	func get_maps():
		return [{"id": current_map, "label": "房间", "spawns": [{"label": "默认出生点"}]}]


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func frames(count: int):
	for i in count:
		await process_frame


func gesture(at: Vector2, delta: Vector2):
	var mouse := InputEventMouseButton.new()
	mouse.position = at
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	root.push_input(mouse, true)
	if not delta.is_zero_approx():
		var drag := InputEventMouseMotion.new()
		drag.button_mask = MOUSE_BUTTON_MASK_LEFT
		drag.relative = delta
		drag.position = at + delta
		root.push_input(drag, true)
	mouse = mouse.duplicate()
	mouse.pressed = false
	mouse.position = at + delta
	root.push_input(mouse, true)


func run():
	var old := ConfigFile.new()
	var existed := old.load(Settings.PATH) == OK
	var defaults := Settings.new()
	check(defaults.menu_roomy and defaults.menu_collapsible and defaults.menu_scroll_width == 34
		and defaults.menu_spacing == 10, "menu defaults")
	defaults.load_cfg()
	defaults.ui_scale = 1.0
	defaults.npc_police_rate = 3.5
	defaults.menu_roomy = true
	defaults.menu_collapsible = true
	defaults.menu_scroll_width = 34
	defaults.menu_spacing = 10
	defaults.save_cfg()
	defaults.clock.free()
	defaults.free()
	var main := MenuHost.new()
	root.add_child(main)
	var hud := HUD.new()
	main.add_child(hud)
	var settings := Settings.new()
	settings.name = "GameSettings"
	main.add_child(settings)
	hud.setup(null)
	var weapons := preload("res://scripts/weapons/weapon_system.gd").new()
	weapons.load_defs()
	hud._wui.weapons = weapons
	hud._wui.rebuild()
	await frames(3)
	root.size = Vector2i(320, 640)
	hud.debug_force_mobile(1.0)
	await frames(4)
	check(hud.compact and root.get_visible_rect().size.x <= 320, "320px phone")
	check(hud._layout_slider.has_meta("numeric_setting") and hud._precision_ap.min_value == -10
		and hud._precision_ap.max_value == 55 and hud._precision_ap.has_meta("numeric_setting"), "auxiliary sliders")
	check(hud._panel_vehicle.is_ancestor_of(hud._flight_mode_row), "vehicle flight controls")
	check(hud._panel_camera.is_ancestor_of(hud._section_cap_slider), "camera section thickness")
	check(hud._panel_interact.is_ancestor_of(hud._pull_force_slider), "interaction pull force")
	check(hud._panel_settings.is_ancestor_of(hud._chk_ads_toggle), "combat settings")
	var panels := [hud._panel_settings, hud._panel_interact, hud._panel_camera,
		hud._panel_map, hud._panel_weapon, hud._panel_vehicle]
	var groups: Array[VBoxContainer] = []
	for panel in panels:
		var sc := hud._panel_scroll(panel)
		check(sc.get_v_scroll_bar().custom_minimum_size.x == 34
			and sc.get_h_scroll_bar().custom_minimum_size.y == 34, "scrollbar size")
		check(sc.get_child(0).get_theme_constant("margin_right") >= 8, "scroll gap")
		var before := groups.size()
		for group in panel.find_children("*", "VBoxContainer", true, false):
			if not group.has_meta("menu_group"):
				continue
			groups.append(group)
			var header: Button = group.get_child(0)
			var body: Control = group.get_child(1)
			check(not body.visible and not header.button_pressed, "collapsed " + header.text)
			check(header.custom_minimum_size.y >= 48, "large header")
			header.button_pressed = true
			check(body.visible, "expand " + header.text)
			header.button_pressed = false
			check(not body.visible, "collapse " + header.text)
			header.button_pressed = true
		check(groups.size() > before, "panel groups")
		for slider in panel.find_children("*", "HSlider", true, false):
			var meta: Dictionary = slider.get_meta("numeric_setting", {})
			check(meta.has_all(["key", "min", "max", "step"]) and meta.min == slider.min_value
				and meta.max == slider.max_value and meta.step == slider.step, "metadata " + slider.name)
			check(slider.custom_minimum_size.y >= 48, "large slider " + slider.name)
	check(not hud._blade_box.visible and not hud._fist_box.visible, "conditional tools remain hidden")
	check(not hud._btn_vehicle.get_global_rect().intersects(hud._btn_camera.get_global_rect()), "phone top bars")
	var breast_slider: HSlider = hud._core_controls["breast_strength"]
	for i in panels.size():
		hud._toggle_panel(i + 1)
		await frames(5)
		var sc := hud._panel_scroll(panels[i])
		if i == 0:
			var header: Button = groups[0].get_child(0)
			var center := header.get_global_rect().get_center()
			gesture(center, Vector2(0, -18))
			check(header.button_pressed and sc.scroll_vertical > 0, "scroll without toggling")
			sc.scroll_vertical = 0
			await frames(2)
			gesture(center, Vector2.ZERO)
			check(not header.button_pressed, "tap after drag")
			header.button_pressed = true
			await frames(2)
			var slider := breast_slider
			sc.ensure_control_visible(slider)
			await frames(2)
			var from := slider.get_global_rect().get_center() + Vector2(30, 0)
			var start := slider.value
			gesture(from, Vector2(0, -20))
			check(slider.value == start, "scroll without changing a slider")
			await frames(2)
			gesture(slider.get_global_rect().get_center(), Vector2(25, 0))
			check(slider.value > start, "horizontal adjustment")
			await frames(2)
			start = slider.value
			var touch := InputEventScreenTouch.new()
			touch.position = slider.get_global_rect().get_center()
			touch.pressed = true
			root.push_input(touch, true)
			var drag := InputEventScreenDrag.new()
			drag.relative = Vector2(0, -18)
			drag.position = touch.position + drag.relative
			var scroll_before := sc.scroll_vertical
			root.push_input(drag, true)
			touch = touch.duplicate()
			touch.pressed = false
			touch.position = drag.position
			root.push_input(touch, true)
			check(slider.value == start and sc.scroll_vertical > scroll_before, "screen drag over slider")
		if i in [1, 4]:
			check(panels[i].is_ancestor_of(hud._wui.cards.values()[0].btn), "active weapon list")
		check(sc.get_child(0).get_combined_minimum_size().x <= sc.size.x - sc.get_v_scroll_bar().size.x,
			"narrow content %d min %.1f available %.1f" % [i, sc.get_child(0).get_combined_minimum_size().x, sc.size.x - sc.get_v_scroll_bar().size.x])
		sc.scroll_vertical = 99999
		await frames(2)
		check(sc.get_child(0).get_global_rect().end.y <= sc.get_global_rect().end.y + 2, "reachable end %d" % i)
	check(hud._map_list.find_children("*", "Button", true, false).size() > 0, "dynamic map buttons")
	check(hud._wui.cards.size() > 0, "dynamic weapon cards")
	for button in hud._map_list.find_children("*", "Button", true, false):
		check(button.custom_minimum_size.y >= 48 and button.has_meta("menu_scroll_hooked"), "dynamic row")
	var prefs := hud._menu_preferences
	groups[0].get_child(0).button_pressed = false
	prefs.get_child(0).button_pressed = false
	check(breast_slider.custom_minimum_size.y < 48, "compact rows")
	prefs.get_child(1).button_pressed = false
	for slider in prefs.find_children("*", "HSlider", true, false):
		slider.value = slider.max_value
	var saved := Settings.new()
	saved.load_cfg()
	check(is_equal_approx(saved.npc_police_rate, 3.5), "existing settings preserved")
	check(not saved.menu_roomy and not saved.menu_collapsible and saved.menu_scroll_width == 48
		and saved.menu_spacing == 18, "preferences persist")
	saved.clock.free()
	saved.free()
	for group in groups:
		check(group.get_child(1).visible and group.get_child(0).disabled, "all groups accessible")
	check(hud._panel_scroll(hud._panel_settings).get_v_scroll_bar().custom_minimum_size.x == 48, "live width")
	check(hud._panel_scroll(hud._panel_settings).get_child(0).get_theme_constant("margin_right") == 18, "live spacing")
	prefs.get_child(1).button_pressed = true
	check(not groups[0].get_child(1).visible, "restore folded state")
	main.queue_free()
	await frames(3)
	weapons.free()
	if existed:
		old.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("v0651_settings_menu_check: fails=", fails)
	quit(int(fails > 0))
