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
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(25)
	game.switch_map("city")
	await frames(5)
	await physics_frame
	var o = get_first_node_in_group("ocean_water")
	o.set_process(false)
	o.game_clock.day = 1
	var low := INF
	var high := -1.
	var wash_min := 1.
	var wash_max := -1.
	var error := 0.
	var k := 0
	for i in o.heights.size():
		if abs(o.heights[i]-o.SEA)<.05:
			k = i
			break
	check(k>0,"bank")
	var cell: Vector2i = Vector2i(k%o.WIDTH,floori(float(k)/o.WIDTH))-Vector2i.ONE*o.BORDER
	var sand = o.get_node("Seabed").material_override
	for i in 129:
		o.game_clock.seconds = i * o.TIDE_HOURS * 3600. / 128.
		o.clock = i*.5
		var tide: float = o.water.get_shader_parameter("tide_offset")
		low = minf(low,tide)
		high = maxf(high,tide)
		var bank: Vector3 = o._surface_vertex(cell)
		var wash: float = o.get_water_height_at(bank)-o.SEA-tide
		wash_min = minf(wash_min,wash)
		wash_max = maxf(wash_max,wash)
		check(is_equal_approx(sand.get_shader_parameter("swash_high_water"),o.swash_high_water)
			and is_equal_approx(sand.get_shader_parameter("tide_offset"),tide)
			and sand.get_shader_parameter("clock")==o.clock,"wet sand")
		for source in [o.ORIGIN+Vector2(cell)*o.STEP,Vector2(500,100)]:
			var depth: float = o.SEA+tide-o.get_seabed_height_at(source.x,source.y)
			var runup: float = o.water.get_shader_parameter("runup_height")
			var shore: float = o.water.get_shader_parameter("shore_depth")
			var y: float = o.SEA+tide+runup*sin(.93*o.clock+.85*depth)*(1.-smoothstep(runup,shore,absf(depth)))
			var xz: Vector2 = source
			var gain: float = o.water.get_shader_parameter("amplitude")
			var chop: float = o.water.get_shader_parameter("chop_ratio")
			var wave_time: float = o.water.get_shader_parameter("wave_time")
			for j in o.water.get_shader_parameter("wave_count"):
				var wave: Vector4 = o.water.get_shader_parameter("wave%d"%j)
				var dir := Vector2(wave.x,wave.y)
				var phase: float = dir.dot(source)+wave.z*wave_time
				var amp := gain*wave.w*smoothstep(0.,shore,depth)
				xz += dir.normalized()*chop*amp*cos(phase)
				y += amp*sin(phase)
			error = maxf(error,absf(y-o.get_water_level_at(xz.x,xz.y)))
	print("tide=",low,"..",high," wash=",wash_min,"..",wash_max," max_error=",error)
	check(high-low>=.5 and wash_max-wash_min>.35 and error<.001,"wave parity")
	var h = o.get_node("OceanHorizon")
	var mesh = h.mesh
	check(mesh is CylinderMesh and mesh.top_radius>=18000 and h.material_override.shader.resource_path.ends_with("/ocean_horizon.gdshader"),"disc")
	var cam := root.get_camera_3d()
	o.set_sun(Vector3.UP,Vector3.ONE)
	for y in [300,800,-7]:
		cam.global_position = Vector3(y*10,y,-2500)
		o._process(.1)
		print("eye=",cam.global_position," disc=",h.global_position," far=",cam.far," near=",cam.near," reused=",h.mesh==mesh)
		check(h.mesh==mesh,"mesh reused")
		check(h.global_position.is_equal_approx(Vector3(cam.global_position.x,0,cam.global_position.z)),"follow")
		check(cam.far>=25000,"far plane")
		check(h.material_override.get_shader_parameter("sun_dir")==Vector3.UP and is_equal_approx(h.material_override.get_shader_parameter("tide_offset"),o.tide_offset),"sync")
	check(o.is_camera_underwater(),"underwater")
	for key in ["lod_factor","fwidth","snell_cos","tir_width","refract(","!FRONT_FACING"]:
		check(key in o.water.shader.code,key)
	print("v0604_ocean_tide_horizon_check: fails=",fails)
	quit(int(fails>0))
