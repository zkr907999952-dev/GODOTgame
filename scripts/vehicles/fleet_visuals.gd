extends CarVisuals

var entry: Dictionary
var baked: BakedHulls
var front_z := INF
var rear_z := -INF
var half_track := 0.0
var hubs: Array[Node3D] = []
var rest: Array[Transform3D] = []


func _init(vehicle: Dictionary) -> void:
	entry = vehicle


func setup() -> bool:
	baked = load(entry.model.get_base_dir() + "/hulls.tres")
	wrap = preload("fleet_catalog.gd").instantiate_visual(entry)
	if not baked or not wrap:
		return false
	add_child(wrap)
	half_l = entry.dimensions_m.length * 0.5
	half_w = entry.dimensions_m.width * 0.5
	height = entry.dimensions_m.height
	var radius_sum := 0.0
	for key in entry.wheel_nodes + entry.track_nodes:
		var hub := wrap.find_child(key, true, false) as Node3D
		var p := to_local(hub.global_position)
		half_track = maxf(half_track, absf(p.x))
		radius_sum += p.y
		var extent := 0.0
		if entry.track_nodes.has(key):
			extent = VehicleCommon.world_aabb(hub).size.z * 0.36
		else:
			hubs.append(hub)
			rest.append(hub.transform)
		front_z = minf(front_z, p.z - extent)
		rear_z = maxf(rear_z, p.z + extent)
	wheel_r = radius_sum / (entry.wheel_nodes.size() + entry.track_nodes.size())
	half_track = maxf(half_track, 0.36) # virtual support for bicycles
	var eye := _driver_eye()
	cockpit = {"x": eye.x, "y": eye.y, "z": eye.z}
	ready_ok = true
	return true


func _driver_eye() -> Vector3:
	# Eye anchor in ground-relative model coordinates, just behind the windshield.
	match entry.id:
		"food_delivery_bicycle", "parked_bicycle":
			return Vector3(0, 1.62, 0.13)
		"rental_quad_bike", "scout_jeep":
			return Vector3(0 if entry.id == "rental_quad_bike" else -0.34, 1.48, 0.1)
		"scissor_lift_platform":
			return Vector3(0, 4.32, 0)
		"cargo_forklift":
			return Vector3(0, 1.79, 0.46)
		"istanbul_yellow_city_bus":
			return Vector3(-0.71, 1.91, -half_l + 0.95)
	for key in ["Collision_Cabin", "Collision_Cab", "Collision_Body"]:
		var i := baked.hull_names.find(key)
		if i < 0:
			continue
		var box := AABB(baked.hull_points[i][0], Vector3.ZERO)
		for p in baked.hull_points[i]:
			box = box.expand(p)
		box.position += baked.hull_transforms[i].origin
		var x := box.get_center().x
		if box.size.x > 1.4 and entry.id != "wheeled_loader":
			x -= box.size.x * 0.23
		return Vector3(x, box.end.y - 0.28, box.position.z + minf(0.88, box.size.z * 0.55))
	return Vector3(0, height * 0.8, 0)


func wheel_layout() -> Array:
	var result := []
	for z in [front_z, rear_z]:
		for x in [-half_track, half_track]:
			result.append({"x": x, "y": wheel_r, "z": z, "steer": z == front_z})
	return result


func apply_pose(st: Dictionary, _delta: float, _time: float) -> void:
	for i in hubs.size():
		var xf := rest[i]
		var turn: float = st.steer_angle if entry.wheel_nodes[i].begins_with("Wheel_F") else 0.0
		xf.basis = Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, st.wheel_spin) * xf.basis
		hubs[i].transform = xf
