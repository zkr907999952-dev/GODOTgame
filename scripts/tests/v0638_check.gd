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
	var w := preload("res://scripts/weather_controller.gd").new()
	w.rng.seed = 638
	w.advance(300,0)
	check(w.target==0 and w.dwell==180,"paused scheduling")
	w.advance(3,60)
	check(w.target==1 and w.progress==0,"front before rain")
	w.advance(2.5,60)
	check(is_equal_approx(w.progress,.5),"real time minimum")
	w.select(4)
	w.advance(10,0)
	check(w.current.coverage>.25 and w.current.precipitation==0,"cloud lead")
	w.advance(19,0)
	var wet := w.current.precipitation
	w.select(5)
	check(wet>0 and is_equal_approx(wet,w.current.precipitation),"redirect")
	w.advance(18,0)
	var cfg := ConfigFile.new()
	w.write_config(cfg)
	var copy := preload("res://scripts/weather_controller.gd").new()
	copy.read_config(cfg)
	check(copy.progress==w.progress and copy.sample==w.sample and not copy.automatic,"resume")
	cfg.set_value("weather","goal",[NAN])
	copy.read_config(cfg)
	check(copy.goal==copy.PRESETS[5],"invalid config")
	copy.override_value(0,.59)
	copy.override_value(3,800.)
	copy.override_value(4,350.)
	copy.write_config(cfg)
	w.read_config(cfg)
	check(w.current.coverage==.59 and w.current.thickness==800. and not w.automatic,"manual reload")
	w.select(0)
	w.advance(w.duration*.5,1.)
	check(w.current.wind.x>0.9*w.current.wind.length(),"short wind arc")
	var field := preload("res://scripts/environment_state.gd").new()
	field.weather = w.current
	var coverage := []
	for k in 6:
		w.select(k,true)
		var hits := 0
		for i in 1024:
			var eye := Vector2(i%8*1627,i%7*943)
			var slope := .16+.84*(i+.5)/1024.
			var dir := Vector2.RIGHT.rotated(i*2.399963)*sqrt(1.-slope*slope)
			var start := field.weather.base/slope
			var span := minf(950.,field.weather.thickness/slope)
			for j in 6:
				var t := start+(j+.5)*span/6.
				if field.density(eye+t*dir,t*slope)>.5:
					hits += 1
					break
		coverage.append(hits/1024.)
		check(absf(hits/1024.-w.current.coverage)<.085,w.NAMES[k]+" cloud coverage")
	print("cloud fractions=",coverage)
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames(4)
	var sky = main.get_node("DynamicSkySystem")
	var clock = main.settings.clock
	var backup := ConfigFile.new()
	clock.write_config(backup)
	clock.set_speed(0)
	clock.seek(720)
	w = clock.weather
	var fx = sky.fx
	var button = main.get_node("HUD").find_child("Weather4",true,false)
	button.pressed.emit()
	check(w.target==4 and not w.automatic,"manual debug")
	await main.switch_map("city")
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.global_position = Vector3(100,65,100)
	cam.make_current()
	w.select(4,true)
	await frames(4)
	var rain: MultiMesh = fx.rain.multimesh
	check(fx.rain.is_visible_in_tree() and fx.rain.global_position.is_equal_approx(cam.global_position),"rain follows")
	check(rain.visible_instance_count in [600,1200] and not fx.snow.visible,"storm cap")
	check(fx.ground.size()>0 and w.current.wetness>0,"wet surfaces")
	var surface: Array = fx.surfaces[0]
	check(surface[0].is_visible_in_tree() and surface[0].get_active_material(surface[1])==surface[3],"wet city override")
	check(sky.sun.global_basis.z.y>.9 and sky.sun.light_energy<.07 and sky.rig.city_env.fog_depth_end<400,"storm noon")
	for mat in fx.ground.values():
		check(not mat.shader.get_shader_uniform_list().is_empty(),"ground shader")
	for node in [fx.rain,fx.snow,fx.rings[0]]:
		check(not node.material_override.shader.get_shader_uniform_list().is_empty(),"precip shader")
	fx.strike = 0.
	await frames(2)
	check(fx.flash>0 and fx.delay>0 and not fx.thunder.playing,"delayed thunder")
	fx.delay = .001
	await frames(2)
	check(fx.thunder.playing and fx.flash>0,"thunder playback")
	w.flashes = false
	fx.strike = 0.
	await frames(2)
	check(fx.flash==0 and fx.delay>0,"flash opt out")
	var scale_before: float = main.settings.render_scale
	main.settings.render_scale = .7
	await frames(2)
	check(sky.low and rain.visible_instance_count==600 and sky.strength==0,"low budget")
	main.settings.render_scale = scale_before
	var roof := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	roof.add_child(collider)
	main.add_child(roof)
	roof.global_position = cam.global_position+Vector3.UP*4.
	await physics_frame
	await physics_frame
	fx.roof_age = 0.
	await frames(2)
	check(not fx.rain.is_visible_in_tree() and fx.covered,"shelter")
	roof.queue_free()
	var before: float = w.current.wetness
	w.select(0,true)
	await frames(2)
	check(not fx.rain.is_visible_in_tree() and w.current.wetness>0 and w.current.wetness<before,"drying lag")
	w.select(5,true)
	cam.global_position += Vector3(500,2,90)
	await frames(2)
	check(fx.snow.is_visible_in_tree() and fx.snow.global_position==cam.global_position and fx.snow.multimesh.visible_instance_count<=600,"snow follows")
	w.select(4)
	w.advance(23,0)
	await frames(2)
	var total: int = rain.visible_instance_count+2*fx.snow.multimesh.visible_instance_count
	check(total<=1200 and fx.rain.visible and fx.snow.visible and rain==fx.rain.multimesh,"mixed budget")
	print("mixed=",total," ground materials=",fx.ground.size()," wet=",w.current.wetness)
	cam.position.y = 1600
	await frames(2)
	check(not fx.snow.is_visible_in_tree() and not fx.rain.is_visible_in_tree(),"above clouds")
	await main.switch_map("room")
	await frames(2)
	check(fx.delay<0 and not fx.thunder.playing and not fx.rain.is_visible_in_tree() and w.target==4,"map isolation")
	clock.read_config(backup)
	main.queue_free()
	await frames(3)
	print("v0638_check: fails=",fails)
	quit(int(fails>0))
