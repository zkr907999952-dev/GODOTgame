extends SceneTree

class TestSky extends Node:
	var state := preload("res://scripts/environment_state.gd").new()


var fails := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func _initialize():
	run.call_deferred()


func check_pool(city, system):
	var lights := system.find_children("*", "OmniLight3D", true, false) as Array
	check(lights.size() == 4 and system._lights.size() == 4, "four real lights")
	check(system._assigned.size() - system._assigned.count(-1) <= 4, "assignment budget")
	check(city.find_children("*", "SpotLight3D", true, false).is_empty(), "no city spots")
	for light in lights:
		check(not light.shadow_enabled and not (light.light_cull_mask & (1 << 19)), "light budget")


func check_settings(settings, system):
	var path: String = settings.PATH
	var existed := FileAccess.file_exists(path)
	var backup := PackedByteArray()
	if existed:
		var file := FileAccess.open(path, FileAccess.READ)
		if not file:
			check(false, "read settings backup")
			return
		backup = file.get_buffer(file.get_length())
		if backup.size() != file.get_length():
			check(false, "complete settings backup")
			return
		file.close()

	# Keep both nodes outside the tree to avoid loading or saving on entry/exit.
	var host := Node.new()
	settings.name = "GameSettings"
	host.add_child(settings)
	var hud := preload("res://scripts/hud.gd").new()
	host.add_child(hud)
	hud.add_child(hud.numeric_input)
	hud.add_child(hud.pair_menu)
	hud.pair_menu.setup(hud)
	var box := VBoxContainer.new()
	root.add_child(box)
	hud._weather_controls(box, settings.clock)
	var quality := box.find_child("CityLightQuality", true, false) as OptionButton
	var neon := box.find_child("NeonGlow", true, false) as CheckButton
	check(quality != null and neon != null, "quality controls")
	if quality and neon:
		check(quality.selected == 1 and neon.button_pressed and system._cards.visible, "default tier and glow")
		neon.button_pressed = false
		check(not system._cards.visible and not settings.neon_glow_enabled, "live glow toggle")
		check(not system._pools.get_shader_parameter("neon_enabled"), "neon reflection switch")
		var original := system._lights.duplicate() as Array
		for tier in [0, 1, 2]:
			quality.select(tier)
			quality.item_selected.emit(tier)
			system._process(.3)
			var lights := system.find_children("*", "OmniLight3D", true, false) as Array
			check(lights.size() == tier*4 and system._lights.size() == tier*4, "tier lights")
			for light in lights:
				check(not light.shadow_enabled and not (light.light_cull_mask & (1 << 19)), "tier mask")
			check(system._pools.get_shader_parameter("range_end") == [45.,90.,140.][tier], "pool tier")
			for mat in [system._heads, system._windows]:
				check(mat.get_shader_parameter("range_end") == [400.,800.,1200.][tier], "far tier")
			if tier == 1:
				check(original == system._lights, "reuse lights")
	var toggle := box.find_child("CityLights", true, false) as CheckButton
	var slider := box.find_child("NightBrightness", true, false) as HSlider
	check(toggle != null and slider != null, "night controls")
	if toggle and slider:
		check(slider.min_value == 0. and slider.max_value == 2. and is_equal_approx(slider.step, .05), "slider range")
		slider.value = .5
		check(settings.night_brightness == .5 and system._levels[0] == .5, "live brightness")
		check(Array(system._window_levels).max() == .5, "window brightness")
		toggle.button_pressed = false
		check(Array(system._window_levels).max() == 0., "window disable")
		check(not settings.city_lights_enabled and not system.visible and not system.is_processing(), "live disable")
	settings.set_night_brightness(1.25)
	settings.set_city_lights_enabled(true)
	settings.set_city_lights_enabled(false)
	settings.save_cfg()
	settings.city_lights_enabled = true
	settings.night_brightness = 1.
	settings.city_light_quality = 1
	settings.neon_glow_enabled = true
	settings.load_cfg()
	check(settings.city_light_quality == 2 and not settings.neon_glow_enabled, "tier and glow saved")
	settings.set_city_light_quality(1)
	settings.set_neon_glow_enabled(true)
	check(not system._cards.visible, "master switch suppresses glow")
	check(not settings.city_lights_enabled and settings.night_brightness == 1.25, "settings round trip")
	settings.set_night_brightness(1.)
	settings.set_city_lights_enabled(true)
	check(system._cards.visible, "glow restored")
	box.free()
	host.remove_child(settings)
	host.free()
	if existed:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_buffer(backup)
			file.close()
		check(file != null and FileAccess.get_file_as_bytes(path) == backup, "restore settings")
	else:
		check(DirAccess.remove_absolute(path) == OK, "remove test settings")


func check_coverage(system, roads: Array):
	check(roads.size() == 723, "all road centres baked")
	var farthest := 0.
	for tile in roads:
		var nearest := INF
		for head in system._positions:
			nearest = minf(nearest, Vector2(tile[0], tile[1]).distance_to(Vector2(head.x, head.z)))
		farthest = maxf(farthest, nearest)
	check(farthest <= 30., "road coverage")
	print("road max distance=", farthest)


func lit_windows(system, rows: Array, residential: bool) -> int:
	var count := 0
	for row in rows:
		var group: int = system._window_group(int(row[0]), residential)
		if group >= 0 and system._window_levels[group] > 0.:
			count += 1
	return count


func check_windows(system, clock, zones: Dictionary):
	check(Array(system._window_levels).max() == 0., "noon windows")
	clock.seek(18*60+50)
	check(system._levels[0] > 0. and Array(system._window_levels).max() == 0., "lamps before windows")
	clock.seek(19*60+20)
	var partial := lit_windows(system, zones.commercial, false)
	clock.seek(22*60)
	var shops := lit_windows(system, zones.commercial, false)
	var homes := lit_windows(system, zones.residential, true)
	check(partial > 0 and partial < shops, "staggered windows")
	var commercial: float = float(shops)/zones.commercial.size()
	var residential: float = float(homes)/zones.residential.size()
	check(.35 <= residential and residential < commercial and commercial <= .65, "window fractions")
	print("windows commercial=", commercial, " residential=", residential)
	var panes := 0
	for zone in zones:
		for row in zones[zone]:
			if system._window_group(int(row[0]), zone == "residential") >= 0:
				panes += row[3].size()
	for child in system._glow.get_children():
		if child.multimesh.mesh.material == system._windows:
			panes -= child.multimesh.instance_count
	check(panes == 0, "all selected panes batched")
	clock.seek(60)
	var closing := lit_windows(system, zones.residential, true)
	clock.seek(120)
	var late := lit_windows(system, zones.residential, true)
	check(late > 0 and late < closing and closing < homes, "gradual residential shutoff")
	check(lit_windows(system, zones.commercial, false) == shops, "commercial stays on")
	clock.seek(22*60)
	check(lit_windows(system, zones.residential, true) == homes, "immediate reverse seek")


func check_weather(system, state, player, brightness: float):
	var full_panel := 2. * brightness
	var pools: ShaderMaterial = system._pools
	check(pools.get_shader_parameter("wetness") == 0. and pools.get_shader_parameter("snow") == 0., "dry")
	state.weather.wetness = .75
	system._process(.1)
	check(pools.get_shader_parameter("wetness") == .75, "rain streaks")
	state.weather.snow_fraction = .5
	state.weather.precipitation = .5
	system._process(.1)
	check(pools.get_shader_parameter("snow") == .25, "snow diffusion")
	check(system._billboards.size() == 2, "two ad panels")
	print("billboards=", system._billboards.size(), " glow cards=", system._cards.get_child_count())
	var start: Vector3 = player.position
	for i in system._billboards:
		player.position = system._sign_positions[i] + Vector3.RIGHT*300.
		system._process(.1)
		var mat: BaseMaterial3D = system._signs[i]
		check(mat.emission_texture == mat.albedo_texture and is_equal_approx(mat.emission_energy_multiplier, full_panel), "textured panel")
		check(is_equal_approx(system._halos[i].get_shader_parameter("energy"), full_panel), "panel halo")
		state.visibility = 500.
		system._process(.1)
		check(mat.emission_energy_multiplier > 0. and mat.emission_energy_multiplier < full_panel, "partial fade")
		state.visibility = 250.
		system._process(.1)
		check(mat.emission_energy_multiplier == 0. and system._halos[i].get_shader_parameter("energy") == 0., "distant panel")
		for far_mat in [system._heads, system._windows]:
			check(far_mat.get_shader_parameter("range_end") == 250., "visibility")
		state.visibility = 3400.
	player.position = start
	state.weather.wetness = 0.
	state.weather.precipitation = 0.
	state.weather.snow_fraction = 0.
	system._process(.3)
	check(pools.get_shader_parameter("wetness") == 0. and pools.get_shader_parameter("snow") == 0., "dry restored")
	check(system._range_end == 800., "clear restored")


func run():
	var city := Node3D.new()
	root.add_child(city)
	var model := preload("res://assets/maps/city.glb").instantiate()
	city.add_child(model)
	var player := Node3D.new()
	city.add_child(player)
	var settings := preload("res://scripts/game_settings.gd").new()
	var sky := TestSky.new()
	var system := preload("res://scripts/city_light_system.gd").new()
	city.add_child(system)
	system.setup(model, player, settings, sky)
	check(system._positions.size() == 433, "street count")
	check(system._signs.size() == 43, "sign overrides")
	settings.clock.seek(0)
	settings.clock.seek(12*60)
	check(not system._glow.visible and Array(system._levels).max() == 0. and system._assigned.max() == -1, "seek noon")
	for mat in system._signs:
		check(mat.emission_energy_multiplier == 0., "noon sign")
	for light in system._lights:
		check(not light.visible and light.light_energy == 0., "noon Omni")
	check_pool(city, system)
	var data = JSON.parse_string(FileAccess.get_file_as_string(system.DATA))
	check_coverage(system, data.roads)
	check_windows(system, settings.clock, data.windows)
	player.position = system._positions[0] - Vector3.UP*5.
	settings.clock.seek(18*60+40)
	check(not system._glow.visible and system._signs[0].emission_energy_multiplier > 0., "shops first")
	settings.clock.seek(19*60)
	check(system._levels[0] < settings.night_brightness and system._levels[0] > system._levels[7] and system._levels[7] > 0., "stagger")
	settings.clock.advance(15.)
	sky.state.evaluate(settings.clock.day, settings.clock.seconds)
	system._process(.25)
	check(system._levels[7] > .99, "clock progression")
	settings.clock.seek(0)
	check(is_equal_approx(Array(system._levels).min(), settings.night_brightness) and is_equal_approx(Array(system._levels).max(), settings.night_brightness), "midnight full")
	check_pool(city, system)
	check(system._lights[0].visible and system._lights[0].light_energy > 0., "near lamp")
	settings.clock.seek(120)
	var open := 0
	for mat in system._signs:
		if mat.emission_energy_multiplier > 0.:
			open += 1
	check(open > 0 and open < 43, "late subset")
	settings.clock.speed = 0.
	var paused_levels := system._levels.duplicate()
	var paused_slots := system._assigned.duplicate()
	settings.clock.advance(100.)
	system._process(.3)
	check(system._levels == paused_levels and system._assigned == paused_slots, "paused")
	var first := system._assigned[0]
	player.position += Vector3.RIGHT*2000.
	system._process(.25)
	check(system._assigned[0] == -1, "empty near field")
	player.position = system._positions[first] - Vector3.UP*5.
	system._process(.25)
	check(first in system._assigned, "return to lit street while clock paused")
	check_pool(city, system)
	check_weather(system, sky.state, player, settings.night_brightness)
	check_settings(settings, system)
	system.set_city_active(false)
	check(not system.visible and not system._lights[0].visible, "room")
	system.set_city_active(true)
	settings.clock.seek(320)
	check(system._levels[0] > 0. and system._levels[0] < 1., "dawn")
	check(Array(system._window_levels).max() > 0. and Array(system._window_levels).max() < 1., "window dawn")
	settings.clock.seek(340)
	check(Array(system._window_levels).max() == 0., "window sunrise")
	check(not system._glow.visible and Array(system._levels).max() == 0. and system._assigned.max() == -1, "sunrise")
	check_pool(city, system)
	city.free()
	settings.clock.free()
	settings.free()
	sky.free()
	print("v0639_city_light_check: fails=", fails)
	quit(int(fails > 0))
