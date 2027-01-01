extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ship := preload("res://scripts/vehicles/ship_controller.gd")
var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func read(s: Node, key: String) -> Variant:
	return s.core_value(key) if Settings.CORE_SETTINGS.has(key) else s.get(key)


func check_saved(s: Node) -> void:
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.quality_preset == s.quality_preset, "persist preset")
	for key: String in Settings.QUALITY_VALUES:
		check(read(s, key) == read(saved, key), "persist " + key)
	saved.clock.free()
	saved.free()


func presets(game: Node) -> void:
	var hud: Node = game._hud
	var s: Node = game.settings
	var picker: OptionButton = hud._quality_option
	check(picker.get_index() == 1 and picker.get_parent() == hud._core_groups.graphics, "top of graphics")
	check(picker.item_count == 5 and picker.is_item_disabled(4) and picker.selected == 2, "default high")
	var defaults := {}
	for key: String in Settings.QUALITY_VALUES:
		defaults[key] = read(s, key)
	s.set_numeric_input_mode(true)
	for key: String in Settings.QUALITY_VALUES:
		if Settings.CORE_SETTINGS.has(key) and Settings.CORE_SETTINGS[key].size() > 3:
			var slider: HSlider = hud._core_controls[key]
			check(slider.get_meta("numeric_setting").key == key and slider.get_node("NumericInputTap").visible, "numeric " + key)
	check(hud._res_option.get_node("NumericInputTap").visible, "resolution numeric")
	var lights: OptionButton = hud.find_child("CityLightQuality", true, false)
	check(lights.get_node("NumericInputTap").visible, "night numeric")
	for i in [0, 3, 1, 2]:
		picker.item_selected.emit(i)
		check(s.quality_preset == i and picker.selected == i, "tier %d" % i)
		check(lights.selected == [0, 0, 1, 2][i] and game.npc_spawner.population_cap == [8,16,24,60][i], "live city and cap")
		check(root.msaa_3d == [0,0,1,3][i] and is_equal_approx(root.scaling_3d_scale, [.5,.75,s.default_render_scale(),1.][i]), "viewport")
		for key: String in Settings.QUALITY_VALUES:
			var expected: Variant = defaults[key] if i == 2 else Settings.QUALITY_VALUES[key][i]
			var value: Variant = read(s, key)
			check(is_equal_approx(value, expected) if value is float else value == expected, "tier %d %s" % [i,key])
		check_saved(s)
	s.set_core_value(false, "vehicle_handbrake")
	check(picker.selected == 2, "unrelated edit")
	hud._btn_settings.pressed.emit()
	hud._core_groups.graphics.get_parent().get_child(0).button_pressed = true
	var tap: Control = hud._core_controls.graphics_msaa_samples.get_node("NumericInputTap")
	tap._open.call()
	var editor: Node = hud.numeric_input
	check(editor._dialog != null and editor._dialog.visible, "numeric dialog")
	if editor._dialog:
		editor._edit.text = "2"
		editor._confirm()
	check(picker.selected == 4 and s.core_value("graphics_msaa_samples") == 2., "numeric custom")
	check_saved(s)
	picker.item_selected.emit(1)
	s.set_city_ao_enabled(true)
	check(picker.selected == 4, "city custom")
	picker.item_selected.emit(2)
	s.set_npc_population_cap(12)
	check(picker.selected == 4, "cap custom")
	picker.item_selected.emit(0)
	s.set_render_scale(.75)
	check(picker.selected == 4, "scale custom")
	picker.item_selected.emit(2)
	check(not s.core_value("vehicle_handbrake"), "preset leaves unrelated settings alone")
	s.set_core_value(true, "vehicle_handbrake")
	hud.close_panels()


func check_skids() -> void:
	var marks := CarSkidMarks.new()
	root.add_child(marks)
	marks.setup()
	var node: MeshInstance3D = marks._trails[0].mesh
	var ribbon := node.mesh
	for i in 60:
		marks.update([{"contact": true, "slip": 6., "pos": Vector3(40., 0., i)}], .02)
	check(node.visible and node.mesh == ribbon and ribbon.get_surface_count() == 1, "stable skid ribbon")
	check(ribbon.custom_aabb.has_point(Vector3(40., 0., 59.)), "skid bounds")
	marks.update([], 7.)
	check(not node.visible, "skids fade")
	marks.free()


func vehicles(game: Node) -> void:
	seed(206)
	game.switch_map("city", 4)
	await frames(50)
	var vs: VehicleSystem = game.vehicle_system
	var player: Node = vs.player
	player.set_play_mode(1)
	var car: CarController
	var boat: Ship
	for v in vs.vehicles:
		if v is CarController and v.fleet:
			# The tanker overlaps Airport_Front even on fa9c7d0. The forklift
			# has a clear runway for a displacement check at its original pad.
			if v.fleet_entry.id == "cargo_forklift":
				car = v
			check(v.freeze and not v.occupied, "fleet parked")
			for ray in v._wheels:
				check(not ray.enabled, "parked ray")
		if v is Ship and v.deck_dormant and not boat:
			boat = v
	check(car != null and boat != null, "city fleet and distant ship")
	if not car or not boat:
		return
	check(not boat.probes[0].has("level"), "moored probes inactive")
	check(boat.freeze and boat.deck.get_child(0).disabled and boat.collision_layer == 1, "dormant deck, solid hull")
	player.global_position = car.global_position + car.exit_offset()
	vs._update_nearest()
	check(vs.nearest == car and vs.try_enter() and not car.freeze, "enter fleet")
	vs._tick_board_anim(1.)
	for ray in car._wheels:
		check(ray.enabled, "wake ray")
	await frames(6)
	check(car.grounded_wheel_count() > 0 and vs.occupied == car, "suspension active")
	var start := car.global_position
	# The desktop HUD clears hidden touch-button state on proximity changes.
	Input.action_press("move_forward")
	await frames(48)
	check(car.throttle_in > .9, "forward input reaches driver")
	Input.action_release("move_forward")
	print("fleet travel ", start, " -> ", car.global_position, " contacts ", car.grounded_wheel_count())
	check((car.global_position - start).dot(-car.global_basis.z) > .25, "drive after wake")
	check(vs.try_exit(), "leave fleet")
	vs._tick_board_anim(1.)
	player.global_position = boat.to_global(boat.boarding[0].water) - Vector3.UP * 1.5
	player.velocity = Vector3.ZERO
	await frames(4)
	check(not boat.deck_dormant and not boat.deck.get_child(0).disabled, "near deck restored")
	vs._update_nearest()
	check(vs.nearest == boat and vs.try_enter() and not boat.freeze and boat.berth == "", "board and unmoor")
	await frames(42)
	check(vs.occupied == boat and boat.probes[0].has("level"), "live buoyancy")
	var fx := vs.ship_effects
	boat.linear_velocity = -boat.global_basis.z * 5.
	fx.tick(vs, .1)
	check(not fx._drained and fx.foam != null, "wake starts")
	boat.linear_velocity = Vector3.ZERO
	fx.tick(vs, .1)
	check(not fx._drained, "wake survives stop")
	fx.tick(vs, 20.)
	check(fx._drained and fx.tracks.is_empty(), "inactive effects drained")


func run() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".gb206"
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "settings backup")
	else:
		var game: Node = load("res://scenes/main.tscn").instantiate()
		root.add_child(game)
		await frames(6)
		check_skids()
		presets(game)
		await vehicles(game)
		game.free()
		DirAccess.remove_absolute(path)
		if existed:
			check(DirAccess.rename_absolute(backup, path) == OK, "settings restore")
	print("mobile_perf_presets_check: fails=", fails)
	quit(int(fails > 0))
