extends SceneTree

# Largest inscribed disc centres of enclosed ground gaps after import.
# Project upward triangles at street level, union on a 0.1 mm grid and
# retain area >= .04 m² and radius >= 4 mm. Exclude buildings, pools,
# covered bridge approaches, quay ladders and open water.
const GAPS := [
	Vector2(-869.63088, 337.28135),
	Vector2(133.92253, 179.19018),
	Vector2(223.91160, 289.57420),
	Vector2(-570.14110, 351.98825),
	Vector2(-360.22010, -389.50139),
	Vector2(-84.93755, -0.77558),
	Vector2(-100.69885, 30.83385),
	Vector2(-147.41510, -154.77595),
	Vector2(-60.40380, -286.52395),
	Vector2(-868.96538, 214.81067),
	Vector2(-626.36726, -43.81187),
	Vector2(236.42387, 208.95997),
	Vector2(122.39934, -202.50723),
	Vector2(161.11751, 194.02114),
	Vector2(-57.23998, 55.89550),
	Vector2(150.07055, 208.96054),
	Vector2(-647.64019, -22.56704),
	Vector2(-713.01412, 370.76012),
	Vector2(92.70936, 124.03421),
	Vector2(177.87320, 208.96055),
	Vector2(84.06249, 110.66524),
	Vector2(-698.36474, -386.78681),
	Vector2(135.02993, 173.66526),
	Vector2(68.96465, -76.23738),
	Vector2(68.99796, -63.73604),
	Vector2(109.65143, -84.37261),
	Vector2(-810.42522, 273.35726),
	Vector2(-722.62194, -376.73955),
	Vector2(-413.97801, -233.79211),
	Vector2(366.71711, -79.49518),
	Vector2(-616.53996, -88.96043),
	Vector2(33.45036, -69.20554),
	Vector2(23.23911, 119.65983),
	Vector2(-674.08244, 369.62624),
	Vector2(98.97060, 124.66046),
	Vector2(344.84348, -66.86907),
	Vector2(195.00156, -251.85521),
	Vector2(-84.56471, 71.52261),
	Vector2(369.51224, -265.65929),
	Vector2(-598.43521, -361.34749),
	Vector2(-458.90627, -186.24620),
	Vector2(-732.91526, -368.29498),
	Vector2(352.42874, -211.25623),
	Vector2(124.62229, -436.31593)
]
var fails := 0
var space: PhysicsDirectSpaceState3D

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)

func floor_hit(p: Vector3, exclude: Array[RID] = []) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(p, p - Vector3.UP * 4, 1, exclude)
	query.hit_back_faces = false
	return space.intersect_ray(query)

func check_paving(city):
	var repairs = city.get_node("PavingRepairs")
	var body = repairs.find_children("*", "StaticBody3D", false, false)[0]
	var before := 0
	var after := 0
	for point in GAPS:
		var p := Vector3(point.x, .65, point.y)
		var original := floor_hit(p, [body.get_rid()])
		if not original or original.collider.get_parent().name == "Seabed":
			before += 1
		var hit := floor_hit(p)
		if not hit or hit.collider != body or hit.position.y < -.25:
			after += 1
			check(false, str("paving ", point, " ", hit.get("position")))
	print("ground holes before=", before, " after=", after)
	check(before == GAPS.size() and after == 0, "paving inventory")

func check_supports(model, ocean):
	var posts := 0
	var deep := 0
	var shades := 0
	var stations := 0
	for m in model.find_children("*", "MeshInstance3D", true, false):
		var label := str(m.name)
		if label.begins_with("MainBridge_") or label.begins_with("Boulevard_Pier_") or label.begins_with("SmallDock") or label.begins_with("Harbor_MAT_") or label.begins_with("Dock_MAT_"):
			var centres: Array[Vector3] = []
			for p in m.global_transform * m.mesh.get_faces():
				if p.y > -4.8 or (label.begins_with("Harbor_") and p.y > -10):
					continue
				check(p.y <= ocean.get_seabed_height_at(p.x,p.z) + .03, str(label, p))
				if label.begins_with("Dock_MAT_") or (label.begins_with("Harbor_") and p.z > -462.):
					continue
				var known := false
				for centre in centres:
					if p.distance_to(centre) < (5.1 if label.begins_with("MainBridge") else .8):
						known = true
						break
				if not known:
					centres.append(p)
					posts += 1
					if p.y < -10:
						deep += 1
		if "Parasol" in label or "LifeguardStation" in label:
			var station := "Lifeguard" in label
			stations += int(station)
			shades += int(not station)
			var low: float = (m.global_transform * m.mesh.get_aabb()).position.y
			var body = m.find_children("*", "StaticBody3D", false, false)[0]
			var feet := {}
			for v in m.global_transform * m.mesh.get_faces():
				if v.y < low + (.06 if station else .01):
					feet[v] = true
			check(not feet.is_empty(), label)
			var gap := -INF
			for foot in feet:
				var hit := floor_hit(foot + Vector3.UP * .9, [body.get_rid()])
				check(not hit.is_empty(), str(label, foot))
				if hit:
					gap = maxf(gap, foot.y - hit.position.y)
			check(gap <= .03, str(label, " gap ", gap))
	print("posts=", posts, " extended=", deep, " parasols=", shades, " stations=", stations)
	check(posts == 86 and deep == 62 and shades == 39 and stations == 3, "support inventory")

func run():
	var city = load("res://scenes/maps/city.tscn").instantiate()
	root.add_child(city)
	await physics_frame
	await physics_frame
	space = city.get_world_3d().direct_space_state
	var ocean = city.get_node("OceanWaterSystem")
	check_supports(city.get_node("Model"), ocean)
	check_paving(city)
	for point in [Vector2(349.5,-238),Vector2(331,-240),Vector2(370,-260),Vector2(370,-220)]:
		var p := Vector3(point.x,1,point.y)
		var hit := floor_hit(p)
		check(hit and absf(hit.position.y+2.245)<.01 and ocean.is_point_underwater(p-Vector3.UP*1.5),str("pool ",point))
	for point in [Vector2(331,-260),Vector2(365,-240),Vector2(370,-238),Vector2(331,-210)]:
		var p := Vector3(point.x,1,point.y)
		var hit := floor_hit(p)
		check(hit and hit.position.y > -.05 and hit.normal.y > .7, str("deck ", p))
		check(not ocean.is_in_water_bounds(p.x,p.z) and not ocean.raycast_water_surface(p,p-Vector3.UP*3).hit, str("dry ", p))
	check(ocean.city_pools.basins.size() == 17 and ocean.city_pools.at(311,-125) != null, "Hotel A")
	check(ocean.is_in_water_bounds(500,100) and not ocean.banks.is_empty(), "sea and beach")
	print("v0632_map_ground_fix_check: fails=", fails)
	quit(int(fails > 0))
