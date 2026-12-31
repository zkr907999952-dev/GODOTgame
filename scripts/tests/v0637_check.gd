extends SceneTree

var fails := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL "+label)


func frames(n: int):
	for i in n:
		await process_frame


func run():
	var c := preload("res://scripts/game_clock.gd").new()
	var scale_before := Engine.time_scale
	c.advance(1440)
	check(c.day==2 and c.seconds==43200,"24 minutes")
	c.set_speed(0)
	c.advance(15)
	check(c.seconds==43200,"freeze")
	c.seek(1440)
	c.set_speed(60)
	c.advance(1)
	check(c.day==3 and c.seconds==3600 and Engine.time_scale==scale_before,"rollover")
	var cfg := ConfigFile.new()
	c.write_config(cfg)
	c.seek(0)
	c.read_config(cfg)
	check(c.day==3 and c.seconds==3600 and c.speed==60,"load")
	cfg.set_value("time","speed","bad")
	c.read_config(cfg)
	check(c.speed==1,"invalid")
	c.free()
	var state := preload("res://scripts/environment_state.gd").new()
	state.evaluate(1,43200.,Vector3(0,900,0),0.,true)
	check(state.energy>.94 and state.transmission==1.,"clear noon")
	var last := state.sun_dir
	for minute in range(721,2161):
		state.evaluate(1,minute*60.)
		check(last.dot(state.sun_dir)>.99998,"daily continuity")
		last = state.sun_dir
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames(4)
	var sky = main.get_node("DynamicSkySystem")
	var clock = main.settings.clock
	var backup := ConfigFile.new()
	clock.write_config(backup)
	clock.weather.select(0,true)
	clock.day = 1
	var hud = main.get_node("HUD")
	var speed = hud.find_child("TimeSpeed",true,false)
	var slider = hud.find_child("TimeOfDay",true,false)
	speed.value = 1.
	speed.value = 0.
	clock.seek(720)
	slider.drag_started.emit()
	slider.value = 400
	slider.value = 1080
	check(clock.seconds==43200 and clock.speed==0,"drag preview")
	slider.drag_ended.emit(true)
	check(clock.seconds==64800,"release")
	var room = sky.rig.get_node("WorldEnvironment").environment
	await main.switch_map("city")
	await frames(3)
	var sun: DirectionalLight3D = sky.sun
	check(sun.is_visible_in_tree() and sun.global_basis.z.x<-.999,"sunset west")
	check(sky.state.glow.x>1 and sun.light_energy<.001,"afterglow")
	var shadow_count := 0
	for node in main.find_children("*","DirectionalLight3D",true,false):
		if node.is_visible_in_tree() and node.shadow_enabled:
			shadow_count += 1
	check(shadow_count==1,"one shadow")
	clock.seek(360)
	await frames(2)
	check(sun.global_basis.z.x>.999,"dawn east")
	var before: int = sky.refreshes
	await frames(61)
	var dawn_count: int = sky.refreshes-before
	check(dawn_count==2,"dawn throttle")
	clock.seek(720)
	await frames(2)
	var noon := sun.light_energy
	var sea = sky.ocean.water
	var light: Vector3 = sea.get_shader_parameter("water_light")
	check(sun.global_basis.z.y>.9 and noon>.72 and noon<=.96 and is_equal_approx(noon/lerpf(.76,1.,sky.state.transmission),.95186883) and light.x>.95,"noon")
	before = sky.refreshes
	await frames(61)
	check(sky.refreshes-before==1,"noon throttle")
	clock.seek(0)
	await frames(3)
	var moon := sun.light_energy
	var floor_energy: float = main.settings.night_value("moon_light")
	check(moon>floor_energy+.025 and moon<floor_energy+.06 and sun.global_basis.z.dot(sky.state.moon_dir)>.999,"moon")
	check(sky.strength==0 and sky.state.stars>0 and sky.sun_dir.y<0,"night")
	check(sea.get_shader_parameter("water_light").x<.1 and sea.get_shader_parameter("sun_dir").dot(sun.global_basis.z)>.999,"sea")
	check(sky.clouds.is_visible_in_tree() and sky.clouds.multimesh.instance_count==60,"clouds")
	check(sky.puff.get_shader_parameter("cloud_top")==sky.sky.get_shader_parameter("cloud_top"),"cloud colors")
	for mat in sky.foliage.materials.values():
		check(mat.get_shader_parameter("sun_dir").dot(sun.global_basis.z)>.999,"foliage")
	await main.switch_map("room")
	clock.day = 16
	clock.seek(0)
	await frames(2)
	check(sky.rig.get_node("WorldEnvironment").environment==room and not sky.clouds.visible,"room")
	await main.switch_map("city")
	check(clock.day==16 and clock.seconds==0 and absf(sun.light_energy-floor_energy)<.001,"new moon floor on return")
	print("noon=",noon," moon=",moon," new_moon=",sun.light_energy," dawn_updates=",dawn_count)
	clock.read_config(backup)
	main.queue_free()
	await frames(3)
	print("v0637_check: fails=",fails)
	quit(int(fails>0))
