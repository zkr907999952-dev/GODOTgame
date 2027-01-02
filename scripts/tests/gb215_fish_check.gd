extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
const Fish := preload("res://scripts/reef_fish_system.gd")
var fails := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		print("FAIL ",label)


func simulate(water: Ocean):
	var fish := water.fish
	var clown := fish.schools[0]
	fish.pos[0] = clown.home+Vector3.UP*1.65
	var hull := [Transform3D(Basis(Vector3.UP,.45),Vector3(-160,water.SEA,332)),Vector3(1.8,4,3),Vector3.ZERO]
	fish.hulls = [hull]
	var bounds := true
	var speeds := true
	var contact := false
	var closest := INF
	for g in fish.schools:
		g.due = true
		g.interval = 1./30.
	for frame in 1800:
		water.clock += 1./30.
		fish._step(water)
		for i in fish.pos.size():
			var g := fish.membership[i]
			var p := fish.pos[i]
			var v := fish.vel[i]
			var margin: float = Fish.LENGTH[g.kind]*.5
			speeds = speeds and v.is_finite() and v.length() <= Fish.SPEED[g.kind]+.001 and v.length() > 0.
			bounds = bounds and p.is_finite() and p.y >= water._bed_height(p.x,p.z)+.18+margin and p.y < water.get_water_height_at(p)-.35-margin
			if g.kind == 6:
				var local: Vector3 = hull[0].inverse()*p
				var gap: Vector3 = local.abs()-hull[1]
				closest = minf(closest,gap[gap.max_axis_index()])
				contact = contact or gap[gap.max_axis_index()] < -1.2
	print("60s updates=",fish.updates," hull clearance beyond skin=",closest," clown=",fish.pos[0].distance_to(clown.home))
	check(speeds and bounds,"finite velocities and bed/wave bounds")
	check(not contact and closest<1.,"rotated hull approached and avoided")
	check(fish.pos[0].distance_to(clown.home)<.9,"returns to anemone")
	check(fish.schools.back().center.distance_to(fish.schools.back().home)<2.5,"anthias home")


func schedule(water: Ocean, cam: Camera3D):
	var fish := water.fish
	var silver := fish.schools.filter(func(g): return g.kind==6)[0] as Fish.School
	for offset in [10.,18.,39.]:
		cam.global_position = silver.center+Vector3.BACK*offset
		cam.look_at(silver.center)
		fish.tick(water,cam,1./60.)
		check(silver.draw,"in view")
		if offset == 39.:
			check(not silver.due,"far frozen")
		else:
			check(is_equal_approx(silver.interval,1./30. if offset==10. else 1./15.),"near/mid frequency")
	cam.global_position = silver.center+Vector3.BACK*10.
	cam.look_at(cam.global_position+Vector3.BACK)
	for frame in 65:
		fish.tick(water,cam,1./60.)
	check(not silver.draw and not silver.due and silver.offscreen>=1.,"frustum idle")


func check_visible(water: Ocean, cam: Camera3D, offshore: bool):
	var fish := water.fish
	var silver := 0
	var submitted := [0,0,0,0,0,0,0,0]
	for g in fish.schools:
		if not g.draw:
			continue
		var k := g.kind
		var node := fish.get_child(k) as MultiMeshInstance3D
		var fraction := minf(1.,g.elapsed/g.interval) if g.interval>0. else 1.
		for i in range(g.first,g.end):
			# The dummy renderer returns IDENTITY for every transform.
			var point := fish.previous[i].lerp(fish.pos[i],fraction)
			if DisplayServer.get_name()!="headless":
				check(node.multimesh.get_instance_transform(submitted[k]).origin.is_equal_approx(point),"GPU transform")
			submitted[k] += 1
			check(node.visible and node.custom_aabb.encloses(AABB(point,Vector3.ZERO).grow(.6)),"batch bounds "+str(k))
			if k==6 and cam.is_position_in_frustum(point):
				silver += 1
			if offshore:
				check(point.distance_to(cam.global_position)<24. and point.y>water._bed_height(point.x,point.z)+.18
					and point.y<water.get_water_height_at(point)-.35,"offshore clearance")
	for k in 8:
		check(fish.batches[k].visible_instance_count==submitted[k],"visible instance count "+str(k))
	print("silver in frustum ",silver," at ",cam.global_position)
	check(fish.is_visible_in_tree() and silver>0,"silver visible")
	if offshore:
		check(fish.batches[5].visible_instance_count>0,"cruising pair")


func run():
	var backup := ConfigFile.new()
	var saved := backup.load(Settings.PATH)==OK
	var old := ConfigFile.new()
	old.set_value("graphics","quality_preset",Settings.Quality.LOW)
	old.save(Settings.PATH)
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 18:
		await physics_frame
	var water: Ocean = game.get_node("City/OceanWaterSystem")
	var fish := water.fish
	var cfg: Node = game.settings
	check(cfg.core_value("graphics_reef_fish_count")==12. and cfg.core_value("graphics_school_count")==32. and cfg.core_value("graphics_fish_range")==20.,"old low")
	check(Fish.ATLAS.get_size()==Vector2(2048,1024),"atlas")
	var atlas := Fish.ATLAS.get_image()
	if atlas.is_compressed():
		check(atlas.decompress()==OK,"atlas readable")
	for k in 8:
		var mm := fish.batches[k]
		var mesh := mm.mesh
		var tris := mesh.get_faces().size()/3
		check(tris>=60 and tris<=220 and absf(mesh.get_aabb().size.z-1.)<.005,"mesh "+Fish.NAMES[k])
		var uv: PackedVector2Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		check(not uv.is_empty() and mm.use_custom_data and fish.get_child(k).layers==1,"instance")
		var origin := Vector2i(k%4,k/4)*512
		var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var height := mesh.get_aabb().size.y
		for j in uv.size():
			# The same local Y/Z must sample the same texel on both flanks.
			var local := Vector2(vertices[j].z,-vertices[j].y/height)
			var pixel := uv[j]*Vector2(2048,1024)-Vector2(origin)
			if pixel.distance_to(Vector2(256,256)+466.*local)>1.:
				check(false,"side projection "+Fish.NAMES[k])
				break
		var body := atlas.get_pixelv(origin+Vector2i(256,256))
		var corner := atlas.get_pixelv(origin+Vector2i(40,40))
		check(body.a>.8 and corner.a<.2,"alpha silhouette "+Fish.NAMES[k])
	game.get_node("City").show()
	var cam := Camera3D.new()
	game.add_child(cam)
	cam.global_position = Vector3(-160,-8,344)
	cam.look_at(Vector3(-160,-8,332))
	for tier in 4:
		cfg.apply_quality_preset(tier)
		fish.tick(water,cam,1./60.)
		var counts := [0,0,0,0,0,0,0,0]
		for g in fish.schools:
			counts[g.kind] += g.end-g.first
		print("tier ",tier," ",counts)
		check(counts==Fish.QUOTA[tier] and fish.pos.size()==[44,104,218,384][tier],"preset")
		if tier==0:
			simulate(water)
		if tier==2:
			schedule(water,cam)
	check(fish.uploads>0,"camera upload")
	cam.global_position = Vector3(-160,-8,344)
	cam.look_at(Vector3(-160,-8,332))
	fish.tick(water,cam,.1)
	check_visible(water,cam,false)
	for eye in [Vector3(900,-10,800),Vector3(1100,-100,1100),Vector3(-1550,-158,1200)]:
		cam.global_position = eye
		fish.tick(water,cam,.1)
		check_visible(water,cam,true)
		check(fish.pos.size()==384,"no extra instances")
	cam.global_position = Vector3(-160,-8,344)
	fish.tick(water,cam,.1)
	check(fish.schools.all(func(g): return not g.roaming and g.home==g.anchor),"return to reef")
	check_visible(water,cam,false)
	cam.global_position = Vector3(0,1,0)
	var before := Vector2i(fish.updates,fish.uploads)
	for i in 120:
		fish.tick(water,cam,1./60.)
	check(before==Vector2i(fish.updates,fish.uploads) and not fish.visible,"inland idle")
	check(cfg._core_normalize("graphics_school_count",400.)==320. and cfg._core_normalize("graphics_fish_range",5.)==12. and cfg._core_normalize("graphics_reef_fish_count",-10.)==0.,"clamp")
	cfg.set_numeric_input_mode(true)
	var edits := {"graphics_reef_fish_count":17.,"graphics_school_count":71.,"graphics_fish_range":29.}
	for key in edits:
		var control: Control = game._hud._core_controls[key]
		check(control.get_meta("numeric_setting",{}).get("key")==key and control.get_node("NumericInputTap").visible,"赋值 "+key)
		game._hud.numeric_input._apply_range(edits[key],control)
	fish.tick(water,cam,.1)
	check(fish.pos.size()==88 and fish.distance_limit==29.,"custom")
	cfg.set_core_value(false,"graphics_reef_enabled")
	fish.tick(water,cam,.1)
	check(fish.schools.size()>0 and fish.schools.all(func(g): return g.kind==6),"anchors cleared")
	cfg.set_core_value(true,"graphics_reef_enabled")
	fish.tick(water,cam,.1)
	check(fish.pos.size()==88,"hosts restored")
	cfg.set_core_value(false,"graphics_reef_fish")
	fish.tick(water,cam,.1)
	check(fish.pos.is_empty() and not fish.visible,"off")
	cfg.load_cfg()
	for key in edits:
		check(is_equal_approx(cfg.core_value(key),edits[key]),"reload "+key)
	check(not cfg.core_value("graphics_reef_fish") and cfg.quality_preset==Settings.Quality.CUSTOM,"custom save")
	game.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("gb215_fish_check: fails=",fails)
	quit(int(fails>0))
