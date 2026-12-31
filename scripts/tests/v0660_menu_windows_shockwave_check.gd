extends "v0629_pose_contact_fix_check.gd"

const Settings = preload("res://scripts/game_settings.gd")
const CityLights = preload("res://scripts/city_light_system.gd")
const SHOCK := "belly_shockwave_"


func run():
	var saved := ConfigFile.new()
	var existed := saved.load(Settings.PATH) == OK
	change_scene_to_file("res://scenes/main.tscn")
	for i in 12:
		await process_frame
	var game = current_scene
	var hud = game._hud
	hud.set_process(false)
	await check_menus(hud)
	hud.set_process(true)
	check_city()
	await check_shockwave(game)
	game.queue_free()
	await process_frame
	if existed:
		saved.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(Settings.PATH)
	print("v0660_menu_windows_shockwave_check: fails=", fails)
	quit(int(fails > 0))


func check_menus(hud):
	root.size = Vector2i(320, 640)
	hud.debug_force_mobile(1.)
	hud.close_panels()
	hud._overhead_ui.show()
	hud._wui.show_list(true)
	hud._wardrobe.show()
	for i in 20:
		var tile: Button = hud._wardrobe._button(hud._wardrobe.grid, "换装 %s" % i, func(): pass)
		tile.custom_minimum_size = Vector2(112, 112)
	hud._map_sidebar.show()
	for i in 20:
		var button := Button.new()
		button.text = "地点 %s" % i
		hud._map_sidebar_list.add_child(button)
	hud.pair_menu.show()
	hud.pair_menu.panel.show()
	for i in 20:
		hud.pair_menu.button("互动 %s" % i, hud.pair_menu.choices, func(): pass)
	var panels := [hud._panel_settings, hud._panel_interact, hud._panel_camera, hud._panel_map,
		hud._panel_vehicle, hud._panel_weapon, hud._map_sidebar_panel, hud._wardrobe, hud.pair_menu.panel]
	for panel in panels:
		panel.show()
		for group in panel.find_children("*", "VBoxContainer", true, false):
			if group.has_meta("menu_group"):
				group.get_child(0).button_pressed = true
	for roomy in [true, false]:
		hud._set_menu_option(roomy, "menu_roomy")
		for width in [34, 48]:
			hud._set_menu_option(width, "menu_scroll_width")
			for i in 4:
				await process_frame
			for sc: ScrollContainer in hud._menu_scrolls:
				var bar := sc.get_v_scroll_bar()
				var content := sc.get_child(0) as Control
				var rect := bar.get_global_rect()
				check(bar.is_visible_in_tree(), "menu fixture overflows vertically")
				var panel: PanelContainer = sc.get_parent() if sc.get_parent() is PanelContainer else sc.get_parent().get_parent()
				check(not bar.is_visible_in_tree() or is_equal_approx(rect.end.x, panel.get_global_rect().end.x),
					"track at panel edge %s (%s / %s)" % [panels.find(panel), rect, panel.get_global_rect()])
				check(is_equal_approx(rect.size.x, float(width)), "track width")
				check(content.get_global_rect().end.x <= rect.position.x+.1, "reserved gutter %s (%s / %s)" % [panels.find(panel), content.get_global_rect(), rect])
				for node in content.find_children("*", "Control", true, false):
					if node.is_visible_in_tree() and (node is Label or node is BaseButton or node is Range):
						check(node.get_global_rect().end.x <= rect.position.x+.1, "entry clear of scrollbar " + str(panel.name) + "/" + str(node.name))
	hud.close_panels()
	hud._overhead_ui.hide()
	hud.pair_menu.panel.hide()


func check_city() -> void:
	var zones: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/maps/city_lights.json")).windows
	var system := CityLights.new()
	system._build_windows(zones)
	system._update_windows(12*60, 1.)
	check(Array(system._window_levels).max() == 0., "tower windows off at noon")
	system._update_windows(22*60, 1.)
	# Bounds of the three tower 2 placements and the upper facades of 6, 8 and 9.
	var towers := [
		AABB(Vector3(-802, 10, 102), Vector3(42, 75, 29)),
		AABB(Vector3(-571, 10, 205), Vector3(41, 75, 29)),
		AABB(Vector3(-735, 10, 255), Vector3(41, 75, 29)),
		AABB(Vector3(-796, 80, 183), Vector3(52, 96, 52)),
		AABB(Vector3(-514, 80, 200), Vector3(51, 128, 56)),
		AABB(Vector3(-680, 80, 161), Vector3(94, 120, 75)),
	]
	var baked := [0, 0, 0, 0, 0, 0]
	var lit := baked.duplicate()
	for row in zones.commercial:
		var group := system._window_group(row[0], false)
		for pane in row[3]:
			for i in towers.size():
				if towers[i].has_point(system._point(pane)):
					baked[i] += 1
					if group >= 0 and system._window_levels[group] > 0.:
						lit[i] += 1
	print("tower panes (baked / lit at 22:00) ", baked, " / ", lit)
	check(lit.min() > 100, "six tower placements have lit upper panes")
	var expected := 0
	for zone in zones:
		for row in zones[zone]:
			if system._window_group(row[0], zone == "residential") >= 0:
				expected += row[3].size()
	for instance in system._glow.get_children():
		expected -= instance.multimesh.instance_count
	check(expected == 0, "all selected panes allocated in runtime batches")
	system._glow.free()
	system._cards.free()
	system._shafts.free()
	system.free()


func check_shockwave(game):
	var hud = game._hud
	var enabled := hud._core_controls[SHOCK+"enabled"] as CheckButton
	check(enabled != null, SHOCK + "enabled checkbox")
	if enabled == null:
		return
	check(not enabled.has_meta("numeric_setting"), SHOCK + "enabled has no numeric mode")
	enabled.button_pressed = Settings.CORE_SETTINGS[SHOCK+"enabled"][2]
	var numeric_keys := ["speed", "strength", "offset"]
	for key in numeric_keys:
		var full: String = SHOCK + key
		var control = hud._core_controls[full]
		check(control is HSlider and control.has_meta("numeric_setting"), full + " numeric mode")
		if not control is HSlider:
			return
		control.value = float(Settings.CORE_SETTINGS[full][2])
	var player = game._player
	game.spawn_clone(player.global_position+Vector3.RIGHT)
	var clone = game.get_clones()[0]
	check(game.companion_system.set_companion(clone, true), "recruit clone")
	var core: Core = game.companion_system.pair_interactions()
	for id in ["pair_stomp_belly", "pair_belly_strike_1"]:
		clone.global_position = player.global_position+Vector3.RIGHT
		check(core.begin(id, clone), id+" starts")
		for i in 3:
			core._process(.8)
		core.speed = 0.
		var rig = core.surfaces[1].rig
		rig._waves.clear()
		core.offset.x = .35
		for i in 60:
			core.phase = i*.01
			core._process(.016)
			if not rig._waves.is_empty():
				break
		check(rig._waves.size() == 1, id + " one wave on contact edge")
		if rig._waves.is_empty():
			core.abort()
			continue
		rig._flush_node._process(0.)
		var wave: Dictionary = rig._waves.back()
		var contact: Vector3 = core.stomp.ball if core.stomp else core.strike.tip
		var ring: MeshInstance3D = rig._ring
		var gap := ring.global_position.distance_to(contact)
		var opacity: float = rig._ring_mat.get_shader_parameter("color").a
		print(id, " contact gap_m=", gap, " base force=", wave.force, " range=", wave.range, " alpha=", opacity)
		check(not wave.anchor.is_empty() and gap < .04 and ring.visible, id + " ring at projected contact")
		check(wave.force >= .56 and wave.range >= .22 and opacity >= .63, id + " minimum impact")
		var origin := ring.global_position
		hud._core_controls[SHOCK+"offset"].value = .02
		rig._flush_node._process(0.)
		check(ring.global_position.distance_to(origin + wave.anchor.n*.02) < .001, id + " live offset")
		hud._core_controls[SHOCK+"strength"].value = .3
		rig._flush_node._process(0.)
		check(rig._ring_mat.get_shader_parameter("color").a < opacity*.3, id + " live strength")
		rig.step(1./60.)
		rig._flush_node._process(0.)
		check(is_equal_approx(wave.t, .03), id + " 1.8x time")
		var radius := ring.global_basis.x.length()
		hud._core_controls[SHOCK+"speed"].value = 4.
		# At minimum strength, one frame at 4× is still within the radius floor.
		for frame in 2:
			rig.step(1./60.)
		rig._flush_node._process(0.)
		check(is_equal_approx(wave.t, .03+2.*4./60.) and ring.global_basis.x.length() > radius, id + " live speed and expansion")
		enabled.button_pressed = false
		rig.step(1./60.)
		rig._flush_node._process(0.)
		rig.strike_at(contact)
		check(rig._waves.is_empty() and not ring.visible, id + " live disable")
		var reload := Settings.new()
		reload.load_cfg()
		check(not reload.core_value(SHOCK+"enabled") and is_equal_approx(reload.core_value(SHOCK+"speed"), 4.)
			and is_equal_approx(reload.core_value(SHOCK+"strength"), .3) and is_equal_approx(reload.core_value(SHOCK+"offset"), .02),
			id + " settings persisted")
		reload.clock.free()
		reload.free()
		enabled.button_pressed = Settings.CORE_SETTINGS[SHOCK+"enabled"][2]
		for key in numeric_keys:
			hud._core_controls[SHOCK+key].value = float(Settings.CORE_SETTINGS[SHOCK+key][2])
		core.abort()
		await process_frame
