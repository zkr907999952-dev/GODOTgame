extends SceneTree

var fails := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func frames(count: int):
	for i in count:
		await process_frame

func run():
	var rig = preload("res://scripts/lighting_rig.gd").new()
	var ocean = preload("res://scripts/ocean_water_system.gd").new()
	var system = preload("res://scripts/dynamic_sky_system.gd").new()
	var cam := Camera3D.new()
	var model := Node3D.new()
	model.name = "Model"
	root.add_child(model)
	for node in [rig,ocean,system,cam]:
		root.add_child(node)
	system.setup(rig,ocean)
	rig.set_map("city")
	var env = rig.get_node("WorldEnvironment").environment
	check(env == rig.city_env and env.background_mode == Environment.BG_SKY and
		env.sky.sky_material.shader.resource_path == "res://shaders/dynamic_sky.gdshader","sky")
	var sun := (rig.get_node("CityLights/Sun") as DirectionalLight3D).global_basis.z.normalized()
	cam.position = Vector3(0,800,0)
	cam.look_at(cam.position+sun)
	await frames(15)
	var batch = system.clouds.multimesh
	var mesh = batch.mesh
	check(batch.instance_count == 120 and system.clouds.visible,"batch")
	var start = system.wind_time
	var min_dot = sun.dot(system.sun_dir)
	for dir in [ocean.sun_dir,ocean.water.get_shader_parameter("sun_dir")]:
		min_dot = minf(min_dot,sun.dot(dir))
	for y in [200.,450.,800.]:
		cam.position += Vector3(3160,0,-4170)
		cam.position.y = y
		await frames(3)
		for mat in [system.sky,system.puff,system.optics]:
			min_dot = minf(min_dot,sun.dot(mat.get_shader_parameter("sun_dir")))
			check(mat.get_shader_parameter("camera_altitude")==y and mat.get_shader_parameter("wind_time")>start,"flight")
			check(mat.get_shader_parameter("cloud_immersion")==system.cloud_immersion,"mist")
		check(batch==system.clouds.multimesh and batch.mesh==mesh,"reuse")
		for i in batch.instance_count:
			var p = system.positions[i]
			check(p.y>=140 and p.y<=480 and abs(p.x-cam.position.x)<=1120 and abs(p.z-cam.position.z)<=1120,"wrap")
	print("min_dot=",min_dot," strength=",system.strength)
	check(min_dot>.999 and system.strength>0 and system.screen.visible,"sun")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	wall.add_child(shape)
	wall.position = cam.position+sun*10
	root.add_child(wall)
	await frames(16)
	check(system.strength==0,"blocked")
	wall.queue_free()
	cam.look_at(cam.position-sun)
	await frames(3)
	check(system.strength==0,"away")
	cam.position = system.positions[0]
	cam.look_at(cam.position+sun)
	await frames(4)
	check(system.cloud_immersion>.9 and system.strength>0,"inside")
	cam.position = Vector3(-1300,-8,0)
	await frames(3)
	check(ocean.is_camera_underwater() and system.strength==0 and system.cloud_immersion==0 and not system.clouds.visible and not system.screen.visible,"wet")
	cam.position.y = 800
	await frames(20)
	check(system.strength>0,"resurface")
	rig.set_map("room")
	check(system.strength==0 and system.cloud_immersion==0 and not system.clouds.visible and not system.screen.visible,"room")
	check(root.find_children("*","SpotLight3D",true,false).is_empty(),"lights")
	print("v0603_dynamic_sky_check: fails=",fails)
	quit(int(fails>0))
