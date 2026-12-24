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
	await verify_materials(system,ocean,cam)
	var batch = system.clouds.multimesh
	var mesh = batch.mesh
	check(batch.instance_count == 60 and system.clouds.visible,"batch")
	check_distribution(system,cam)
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
			check(p.y>=180 and p.y<=520 and abs(p.x-cam.position.x)<=2830 and abs(p.z-cam.position.z)<=2830,"wrap")
	print("min_dot=",min_dot," strength=",system.strength)
	check(min_dot>.999 and system.strength>0 and system.screen.visible,"sun")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	wall.add_child(shape)
	wall.position = cam.position+sun*10
	root.add_child(wall)
	await physics_frame
	await physics_frame
	await frames(16)
	print("blocked=",system.strength)
	check(system.strength==0,"blocked")
	wall.queue_free()
	cam.look_at(cam.position-sun)
	await frames(3)
	check(system.strength==0,"away")
	cam.position = system.positions[0]
	cam.look_at(cam.position+sun)
	await frames(4)
	print("immersion=",system.cloud_immersion)
	check(system.cloud_immersion>.9 and system.strength>0,"inside")
	cam.position = Vector3(-1300,-8,0)
	await frames(3)
	print("underwater=",system.strength)
	check(ocean.is_camera_underwater() and system.strength==0 and system.cloud_immersion==0 and not system.clouds.visible and not system.screen.visible,"wet")
	cam.position.y = 800
	await frames(20)
	check(system.strength>0,"resurface")
	rig.set_map("room")
	check(system.strength==0 and system.cloud_immersion==0 and not system.clouds.visible and not system.screen.visible,"room")
	print("room=",system.strength," spots=",root.find_children("*","SpotLight3D",true,false).size())
	probe()
	check(root.find_children("*","SpotLight3D",true,false).is_empty(),"lights")
	print("v0603_dynamic_sky_check: fails=",fails)
	quit(int(fails>0))


func check_distribution(system,cam):
	var separation := INF
	var low := INF
	var high := -INF
	var moved := 0
	var first = system.centers.duplicate()
	check(first.size()==12 and system.PERIOD>=4200,"islands")
	for sector in 3:
		cam.position.x = sector*system.PERIOD
		system._process(0.)
		for i in first.size():
			var a: Vector3 = system.centers[i]
			if sector and a.distance_to(first[i]+Vector3.RIGHT*cam.position.x)>1.:
				moved += 1
			for j in i:
				var d: Vector3 = a-system.centers[j]
				separation = minf(separation,system._wrapped(Vector2(d.x,d.z)).length())
		for p in system.positions:
			low = minf(low,p.y)
			high = maxf(high,p.y)
	print("islands=",first.size()," span=",system.PERIOD," min_m=",separation," altitude=",low,"..",high," moved=",moved,"/24")
	check(separation>=650 and moved==24 and low>=180 and high<=520 and high-low>250,"spacing")


const TURN := Transform2D(Vector2(-.73737,.67549),Vector2(-.67549,-.73737),Vector2.ZERO)


func lattice(x:int,y:int)->float:
	var u := (x*1597334677 ^ y*3812015801)&0xffffffff
	u = ((u ^ (u>>16))*2246822519)&0xffffffff
	u = ((u ^ (u>>13))*3266489917)&0xffffffff
	return float(u ^ (u>>16))/4294967296.


func noise(p:Vector2)->float:
	var i := Vector2i(p.floor())
	var f := p-p.floor()
	f = f*f*(Vector2.ONE*3.-2.*f)
	return lerpf(lerpf(lattice(i.x,i.y),lattice(i.x+1,i.y),f.x),
		lerpf(lattice(i.x,i.y+1),lattice(i.x+1,i.y+1),f.x),f.y)


# cloud_field at wind_time=0.
func density(pos:Vector2,h:float)->float:
	var w := (pos+Vector2(.18,-.08)*h)/1900.+Vector2(3.84,7.2)
	var warp := Vector2(noise(w),noise(TURN*w+Vector2.ONE*17.))-Vector2.ONE*.5
	var p := w+warp*.48
	var q := p*4.19
	var r := TURN*q*2.732
	var n := .34*noise(TURN*p*1.618)+.39*noise(q)+.18*noise(r)+.09*noise(TURN*r*1.618)
	var z := (h-310.)/170.
	return smoothstep(.562,.592,n-.21*z*z)


func probe():
	for y in [0.,200.,450.,800.,1200.]:
		var cloud := 0
		var clear := 0
		var core := 0
		var cirrus := 0
		for i in 2048:
			var eye := Vector2.ZERO if y==0. else Vector2(i%8*1627,i%7*943)
			var slope := (i+.5)/2048.
			var dir := Vector2.RIGHT.rotated(i*2.399963)*sqrt(1.-slope*slope)
			var c: Vector2 = (eye+dir*(1800.-y)/maxf(.04,slope))*Vector2(.001,.006)
			if .7*noise(c)+.3*noise(TURN*c*2.732)>.69:
				cirrus += 1
			var up: bool = y<310.
			var start := maxf(0.,(140.-y if up else y-480.)/maxf(.025,slope))
			var span := minf(950.,(480.-y if up else y-140.)/maxf(.025,slope)-start)
			var optical := 0.
			if start<9000.:
				for j in 6:
					var t := start+(j+.5)*span/6.
					optical += density(eye+t*dir,y+t*slope*(1. if up else -1.))
			var alpha := (1.-exp(-optical*span*.004))*smoothstep(.025,.16,slope)*(1.-smoothstep(3500.,9000.,start))
			cloud += int(alpha>=.5)
			clear += int(alpha==0.)
			core += int(alpha>.9)
		check(cirrus>=164 and cirrus<=307,"cirrus")
		print("y=",y," coverage=",cloud/2048.," clear=",clear/2048.," core=",core/2048.," veil=",1.-(cloud+clear)/2048.," cirrus=",cirrus/2048.)
		check(cloud>=410 and cloud<=778 and clear>=1229 and core>100 and cloud+clear>1843,"coverage")
	for shift in [Vector2(1000,0),Vector2(0,2240),Vector2(5000,0)]:
		var a := 0.
		var b := 0.
		var ab := 0.
		for i in 4096:
			var p := Vector2(i%64,floori(i/64.))*317.
			var x := float(density(p,310.)>.5)
			var z := float(density(p+shift,310.)>.5)
			a += x
			b += z
			ab += x*z
		var corr := (4096.*ab-a*b)/sqrt(a*b*(4096.-a)*(4096.-b))
		print("offset=",shift," corr=",corr)
		check(absf(corr)<.2,"repeat")


func verify_materials(system,ocean,_cam):
	for mat in [system.sky,system.puff,system.optics,ocean.water,ocean.horizon_mat]:
		print("shader=",mat.shader.resource_path)
		check(not mat.shader.get_shader_uniform_list().is_empty(),"shader uniforms")
