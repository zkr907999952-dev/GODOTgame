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
	check(system._positions.size() == 428, "street count")
	check(system._signs.size() == 43, "sign overrides")
	check(not system._glow.visible, "noon")
	check(system._lights.size() == 4, "pool size")
	for light in system._lights:
		check(not light.shadow_enabled and not (light.light_cull_mask & (1 << 19)), "light budget")
	player.position = system._positions[0] - Vector3.UP*5.
	settings.clock.seek(18*60+40)
	check(not system._glow.visible and system._signs[0].emission_energy_multiplier > 0., "shops first")
	settings.clock.seek(19*60)
	check(system._levels[0] > system._levels[7] and system._levels[7] > 0., "stagger")
	settings.clock.advance(15.)
	sky.state.evaluate(settings.clock.day, settings.clock.seconds)
	system._process(.25)
	check(system._levels[7] > .99, "clock progression")
	settings.clock.seek(0)
	check(system._lights[0].visible and system._lights[0].light_energy > 0., "near lamp")
	settings.clock.seek(120)
	var open := 0
	for mat in system._signs:
		if mat.emission_energy_multiplier > 0.:
			open += 1
	check(open > 0 and open < 43, "late subset")
	settings.clock.speed = 0.
	settings.clock.advance(100.)
	system._process(.3)
	check(system._levels[0] == 1., "paused")
	var first := system._assigned[0]
	player.position += Vector3.RIGHT*2000.
	system._process(.25)
	check(system._assigned[0] == -1, "empty near field")
	player.position = system._positions[first] - Vector3.UP*5.
	system._process(.25)
	check(first in system._assigned, "return to lit street while clock paused")
	settings.night_brightness = .5
	settings.changed.emit()
	check(system._levels[0] == .5, "brightness")
	settings.city_lights_enabled = false
	settings.changed.emit()
	check(not system.visible and not system.is_processing(), "disabled")
	settings.city_lights_enabled = true
	settings.night_brightness = 1.
	settings.changed.emit()
	system.set_city_active(false)
	check(not system.visible and not system._lights[0].visible, "room")
	system.set_city_active(true)
	settings.clock.seek(320)
	check(system._levels[0] > 0. and system._levels[0] < 1., "dawn")
	settings.clock.seek(340)
	check(not system._glow.visible and not system._lights[0].visible, "sunrise")
	city.free()
	settings.clock.free()
	settings.free()
	sky.free()
	print("v0639_city_light_check: fails=", fails)
	quit(int(fails > 0))
