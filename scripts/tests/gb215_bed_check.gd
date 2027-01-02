extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ship := preload("res://scripts/vehicles/ship_controller.gd")
const Population := preload("res://scripts/vehicles/ship_population.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
const DT := 1./60.
var fails := 0
var ocean: Ocean


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		print("FAIL ", label)


func settings():
	var backup := ConfigFile.new()
	var saved := backup.load(Settings.PATH) == OK
	var old := ConfigFile.new()
	old.set_value("core", "graphics_ocean_deep", 8.2)
	old.save(Settings.PATH)
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 18:
		await physics_frame
	var cfg: Node = game.settings
	var water: Ocean = game.get_node("City/OceanWaterSystem")
	check(water.deep_bed and water.max_depth == 160. and not cfg.core_value("player_depth_readout"), "old defaults")
	check(is_equal_approx(cfg.core_value("graphics_ocean_deep"), 8.2), "old optics")
	cfg.set_numeric_input_mode(true)
	var edits := {"graphics_ocean_max_depth": 100., "vehicle_wreck_timeout": 210.,
		"vehicle_wreck_distance": 300., "player_depth_readout": true,
		"vehicle_wreck_recycle": false, "graphics_ocean_deep_bed": false}
	for key in edits:
		if edits[key] is float:
			var control: Control = game._hud._core_controls[key]
			check(control.get_meta("numeric_setting", {}).get("key") == key and control.get_node("NumericInputTap").visible, "赋值 " + key)
			game._hud.numeric_input._apply_range(edits[key], control)
		else:
			cfg.set_core_value(edits[key], key)
	var swimmer = game._player
	swimmer.swim.active = true
	swimmer.swim.surface = -5.78
	swimmer.global_position.y = -105.82
	game._hud._process(0.)
	check(game._hud._depth_readout.visible and "100.0" in game._hud._depth_readout.text,"depth readout")
	swimmer.swim.active = false
	game._hud._process(0.)
	check(not game._hud._depth_readout.visible,"readout hidden")
	for tier in 4:
		cfg.apply_quality_preset(tier)
		check(water.max_depth == 160. and water.deep_bed and cfg.core_value("graphics_ocean_max_depth") == 100., "deferred physics")
	cfg.load_cfg()
	for key in edits:
		check(cfg.core_value(key) == edits[key], "save " + key)
	check(cfg._core_normalize("graphics_ocean_max_depth", 49.) == 80., "clamp")
	game.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))


func rays():
	var chunks := ocean.get_node("Seabed").get_children()
	check(chunks.size() > 1, "chunk groups")
	for body in chunks:
		body.collision_layer = 1 << 29
	await physics_frame
	var rng := RandomNumberGenerator.new()
	rng.seed = 215
	var worst := 0.
	var hits := 0
	for i in 1000:
		var x := rng.randi_range(0, Ocean.WIDTH-2)
		var z := rng.randi_range(0, Ocean.ROWS-2)
		match i % 5:
			0: x = Ocean.BORDER - i % 2
			1: x = Ocean.BORDER + Ocean.CITY.x - i % 2
			2: z = Ocean.BORDER - i % 2
			3: z = Ocean.BORDER + Ocean.CITY.y - i % 2
		var u := rng.randf_range(.01,.99)
		var v := 1.-u if i%3 == 0 else rng.randf()
		var p := Vector3(lerpf(ocean.xs[x],ocean.xs[x+1],u), 20., lerpf(ocean.zs[z],ocean.zs[z+1],v))
		var ray := PhysicsRayQueryParameters3D.create(p,p-Vector3.UP*200.,1<<29)
		var result := root.world_3d.direct_space_state.intersect_ray(ray)
		if result:
			hits += 1
			worst = maxf(worst, absf(result.position.y - ocean._bed_height(p.x,p.z)))
	print("rays ", hits, " max error ", worst)
	check(hits == 1000 and worst <= .02, "ray vs query")
	for body in chunks:
		body.collision_layer = 1
	await physics_frame


func lane(ph: Dictionary, p: Vector3, heading: Vector3, length_m: float) -> float:
	var side := heading.cross(Vector3.UP)
	var depth := INF
	var width := ceili(ph.beam_m)
	for i in ceili(length_m + ph.length_m) + 1:
		for j in width+1:
			var q := p + heading*(i - float(ph.length_m)*.5) + side*((float(j)/width-.5)*float(ph.beam_m))
			if Ship.Spawn.zone_at(q) == 0 or ocean.city_pools.at(q.x,q.z):
				return 0.
			depth = minf(depth, ocean.live_sea_level-ocean._bed_height(q.x,q.z))
	return depth


func navigation(pop):
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/vehicles/ships/navigation/placements.json"))
	Ship.Spawn.load_grid()
	ocean.tide_offset = 0. # SEA is now low tide.
	var minima := {}
	var passages := {}
	for point in data.spawns + data.moorings:
		var ph: Dictionary = pop.catalog[point.ship].physics_profile
		var p := Ship._vec(point.position)
		var yaw: float = point.yaw_rad
		check(Ship.Spawn.find_spawn(ocean,ph,p,yaw,true,point.has("dock")) != null, str(point))
		var heading := Vector3.FORWARD.rotated(Vector3.UP,yaw)
		if not point.has("dock"):
			for dir in [heading,-heading]:
				var depth := lane(ph,p,dir,60.)
				if depth >= ph.minimum_spawn_depth_m + Ship.Spawn.RESERVE:
					passages[point.ship] = true
					minima[point.ship] = minf(minima.get(point.ship, INF),depth)
	check(passages.size() == 10, "60 m passages " + str(passages.keys()))
	for spec in pop.routes.SERVICES:
		var route: Dictionary = pop.routes._trace(spec, pop.moorings, ocean, pop.catalog)
		check(not route.is_empty(), "service " + str(spec))
		if route.is_empty():
			continue
		var points: PackedVector3Array = route.points
		var ph: Dictionary = pop.catalog[route.id].physics_profile
		var depth := lane(ph,points[0],points[0].direction_to(points[-1]),points[0].distance_to(points[-1]))
		check(depth >= ph.minimum_spawn_depth_m + Ship.Spawn.RESERVE, "service depth " + str(spec))
		minima[route.id] = minf(minima.get(route.id, INF), depth)
	print("lane minima ", minima)
	ocean.tide_offset = 0.


func balance(pop):
	var fleet := []
	for id in pop.catalog:
		var ship := Ship.new()
		ship.setup(pop.catalog[id],ocean,{})
		ship.position = Vector3(-1300.+fleet.size()*210.,Ocean.SEA+.18,1100.)
		root.add_child(ship)
		fleet.append(ship)
		var bottom := 0.
		for node in ship.get_children():
			if node is CollisionShape3D:
				for vertex in node.shape.points:
					bottom = minf(bottom,vertex.y)
		check(absf(bottom + ship.profile.draft_m)<.002, "keel " + id)
		var body: MeshInstance3D = ship.find_child("Body",true,false)
		check(body != null and absf(body.mesh.get_aabb().position.y+ship.profile.draft_m)<.02,"visual " + id)
	for i in 3600:
		await physics_frame
	for ship: Ship in fleet:
		print(ship.entry.id, " trim ", ship.position.y-Ocean.SEA, " up ", ship.global_basis.y)
		check(absf(ship.position.y-Ocean.SEA)<=.1 and ship.global_basis.y.y>.9999, "trim "+ship.entry.id)
		ship.free()


class Pose:
	var swim_pitch := 0.
	func set_swim(_clip,pitch):
		swim_pitch = pitch


func ascent(p: Vector3):
	var swim := preload("res://scripts/swim_motor.gd").new()
	var diver := CharacterBody3D.new()
	root.add_child(diver)
	var pose := Pose.new()
	swim.diving = true
	swim.surface = ocean.get_water_height_at(p)-swim.DRAFT
	swim.floor_y = ocean.get_seabed_height_at(p.x,p.z)
	diver.position = Vector3(p.x,swim.floor_y+.12,p.z)
	for i in 5000:
		swim.steer(diver,pose,Vector3.UP,false,DT)
		diver.position += diver.velocity*DT
		if diver.position.y >= swim.surface:
			break
	check(diver.position.y >= swim.surface, "surface " + str(p))
	diver.free()


func sinking(pop):
	var wrecks := []
	for p in [Vector3(830.,-8.,120.),Vector3(1100.,-8.,1100.)]:
		var depth := Ocean.SEA-ocean._bed_height(p.x,p.z)
		print("sink depth ",depth)
		check(absf(depth-(100. if wrecks.is_empty() else 160.)) < 2., "target depth")
		ascent(p)
		var ship := Ship.new()
		ship.setup(pop.catalog.painted_rowing_boat,ocean,{})
		ship.position = p
		root.add_child(ship)
		wrecks.append(ship)
	for i in 7800:
		await physics_frame
		for ship: Ship in wrecks:
			ship.immersion.tick(ship,ocean,DT,false,true)
			if ship.collision_layer == 0 or ship.collision_mask == 0:
				check(false,"sinking collision")
				return
		if wrecks.all(func(v): return v.immersion.settled):
			break
	for ship: Ship in wrecks:
		var wet = ship.immersion
		var pos := ship.position
		print("wreck ",pos," gap ",pos.y-ocean._bed_height(pos.x,pos.z)," speed ",ship.linear_velocity)
		check(ship.freeze and wet.settled and absf(pos.y-ocean._bed_height(pos.x,pos.z)-ship.profile.draft_m)<.45, "bottom")
		var far := pos + Vector3.RIGHT*151.
		wet.age = 120.
		check(not wet.recyclable({},pos,far,far),"age boundary")
		wet.age += .1
		check(not wet.recyclable({},pos,pos+Vector3.RIGHT*150.,far),"distance boundary")
		check(not wet.recyclable({},pos,pos,far) and not wet.recyclable({},pos,far,pos),"near")
		check(not wet.recyclable({"vehicle_wreck_recycle":false},pos,far,far) and wet.recyclable({},pos,far,far),"far and old")
	# Exercise the actual vehicle list and active camera, including owned ships.
	var system := VehicleSystem.new()
	system.current_map = "city"
	system.player = CharacterBody3D.new()
	system.add_child(system.player)
	var eye := Camera3D.new()
	system.add_child(eye)
	root.add_child(system)
	eye.make_current()
	system.vehicles.assign(wrecks)
	eye.position = wrecks[0].position
	system.player.position = wrecks[1].position
	system._tick_flooding(DT)
	check(system.vehicles.size() == 2,"camera and player protect separate wrecks")
	eye.position = Vector3.ZERO
	system.player.position = Vector3.ZERO
	system._tick_flooding(DT)
	check(system.vehicles.is_empty(),"owned ships recycled")
	system.free()


func bed_options():
	for deep in [false,true]:
		var city = load("res://scenes/maps/city.tscn").instantiate()
		var water: Ocean = city.get_node("OceanWaterSystem")
		water.core_options = {"graphics_ocean_deep_bed":deep, "graphics_ocean_max_depth":80.}
		root.add_child(city)
		var depth := Ocean.SEA-water._bed_height(1100.,1100.)
		check(absf(depth-80.) < .02 if deep else depth>=5.85 and depth<=7.45,"bed option " + str(depth))
		city.free()


func run():
	await settings()
	bed_options()
	var city = load("res://scenes/maps/city.tscn").instantiate()
	root.add_child(city)
	ocean = city.get_node("OceanWaterSystem")
	ocean.set_process(false)
	ocean.core_options = {"graphics_ocean_swell":0.}
	ocean.clock = 0.
	await physics_frame
	await rays()
	var pop := Population.new()
	pop.plan({})
	navigation(pop)
	await balance(pop)
	await sinking(pop)
	city.free()
	print("gb215_bed_check: fails=",fails)
	quit(int(fails>0))
