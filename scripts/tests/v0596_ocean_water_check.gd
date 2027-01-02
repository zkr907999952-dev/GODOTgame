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
	check(o != null, "ocean group")
	check(o.banks.size() == 16, "natural ground meshes")
	# Five metres seaward of sampled GLB lips in Boulevard, Business,
	# Hotel, Island, Little Havana and Rich Area (one per ground mesh).
	for coast in [
		Vector2(241.7,394.1), Vector2(314.4,138.3), Vector2(-1.4,195.8), Vector2(-21.4,-8.6),
		Vector2(-445.8,453.2), Vector2(-615.7,453.2), Vector2(325.5,8.3), Vector2(-4.3,-116.7),
		Vector2(447.9,-422.2), Vector2(46,-413.2), Vector2(-219.7,293.1), Vector2(-942.3,-73.2),
		Vector2(-934.5,19.7), Vector2(-57.7,-90.7), Vector2(-204.3,-42.2), Vector2(-184.2,-369.8)
	]:
		var top := Vector3(coast.x, 1., coast.y)
		var ray := PhysicsRayQueryParameters3D.create(top, top - Vector3.UP * 15., 1)
		var bank := root.world_3d.direct_space_state.intersect_ray(ray)
		check(not bank.is_empty() and bank.collider.get_parent() == o.get_node("Seabed")
			and bank.normal.y >= cos(deg_to_rad(35.)) and bank.position.y > -9.
			and absf(bank.position.y - o.get_seabed_height_at(coast.x, coast.y)) < .02,
			"coast %s %s" % [coast, bank])
	check(o.pool.size() == 16 and o.SPRITES.size() == 7, "prewarmed sprite pool")
	for key in o.SPRITES:
		var tex: Texture2D = o.pool[0].material_override.get_shader_parameter(key)
		check(tex != null and tex.resource_path.begins_with("res://assets/vfx/water/")
			and tex.get_size() == Vector2(512, 512), "CC0 " + key)
	var sea = game._city.find_child("Sea_MAT_Water_0", true, false)
	check(
		not sea.visible and sea.find_children("*", "StaticBody3D", true, false).is_empty(),
		"excavation"
	)
	var p := Vector3(500, 2, 100)
	var bottom := p - Vector3.UP * 20
	var hit = root.world_3d.direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(p, p - Vector3.UP * 170.)
	)
	check(
		(
			not hit.is_empty()
			and hit.collider.get_parent() == o.get_node("Seabed")
			and abs(hit.position.y - o.get_seabed_height_at(500, 100)) < .02
			and hit.position.y < -9.6
			and hit.position.y >= o.SEA - o.max_depth - .02
		),
		"solid basin"
	)
	var y: float = o.get_seabed_height_at(298, 100)
	for x in range(299, 340):
		var h: float = o.get_seabed_height_at(x, 100)
		check(abs(h - y) < .4 and h <= y + .04, "smooth ramp")
		y = h
	var level: float = o.get_water_level_at(500, 100)
	await frames(12)
	check(abs(level - o.get_water_level_at(500, 100)) > .0001, "waves")
	var cam := Camera3D.new()
	game.add_child(cam)
	cam.make_current()
	cam.position = p - Vector3.UP * 9
	var env = root.world_3d.environment
	await frames(14)
	check(
		(
			o.is_camera_underwater()
			and o.overlay.visible
			and cam.environment.fog_enabled
			and o.shafts.visible
			and o.get_node("Seabed").material_override.shader != null
		),
		"underwater effects"
	)
	cam.position = p
	await frames(15)
	check(
		(
			not o.is_camera_underwater()
			and not o.overlay.visible
			and cam.environment == null
			and root.world_3d.environment == env
		),
		"surface restore"
	)
	var r = o.raycast_water_surface(p, bottom)
	check(
		r.hit and abs(r.position.y - o.get_water_level_at(500, 100)) < .001 and r.normal.y > .98,
		"wave ray"
	)
	var ws = game._player.get_weapons()
	ws.select("pistol")
	await frames(10)
	check(
		o.is_point_underwater(bottom + Vector3.UP * 8) and not o.is_point_underwater(p), "depth API"
	)
	check(not o.raycast_water_surface(Vector3(2000, 0, 0), Vector3(2000, -10, 0)).hit, "bounds")
	var before: int = o.active_splash_count
	ws._water_impact(Vector3(42.5, 4, 40.2), Vector3.DOWN, 30.)
	check(o.active_splash_count == before, "land occludes water")
	check(ws.fire_along_ray(p, Vector3.DOWN) and o.active_splash_count > before, "gunshot splash")
	check(o.pool[o.cursor - 1].get_meta("kind") == "gunshot", "impact burst")
	await frames(2)
	game._player.global_position = Vector3(500, -5, 100)
	await frames(2)
	check(o.active_splash_count > before + 1 and o.pool[o.cursor - 1].get_meta("kind") == "entry", "player entry")
	cam.position = p - Vector3.UP * 9
	await frames(5)
	check(o.is_camera_underwater(), "resubmerge")
	game.switch_map("room")
	await frames(3)
	check(
		(
			not o.overlay.visible
			and not o.is_camera_underwater()
			and cam.environment == null
			and not o.shafts.visible
		),
		"room restore"
	)
	check(root.find_children("*", "SpotLight3D", true, false).is_empty(), "mobile lights")
	print("v0596_ocean_water_check: fails=", fails)
	quit(int(fails > 0))
