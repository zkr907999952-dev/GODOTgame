extends SceneTree

const Catalog := preload("res://scripts/vehicles/fleet_catalog.gd")
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		push_error("fleet_drive_check FAIL " + message)


func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _collision(car: CarController, entry: Dictionary) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(entry.collision_data))
	_check(car.visuals.baked.walkable == data.walkable, entry.id + " walkable")
	var nodes := car.find_children("*", "CollisionShape3D", false, false)
	_check(nodes.size() == data.shape_count, entry.id + " shape count")
	for part in data.boxes:
		var node := car.get_node_or_null(part.name) as CollisionShape3D
		_check(node != null, entry.id + part.name)
		if not node:
			continue
		var expected: AABB
		var actual: AABB
		if part.type == "box":
			var size := _vec(part.size)
			expected = AABB(_vec(part.center) - size / 2, size)
			var box := node.shape as BoxShape3D
			actual = AABB(-box.size / 2, box.size)
		else:
			expected = AABB(_vec(part.points[0]), Vector3.ZERO)
			for p in part.points:
				expected = expected.expand(_vec(p))
			var points := (node.shape as ConvexPolygonShape3D).points
			actual = AABB(points[0], Vector3.ZERO)
			for p in points:
				actual = actual.expand(p)
		_check(expected.is_equal_approx(node.transform * actual), entry.id + part.name + " bounds")


func _check_menu(entries: Array) -> void:
	var hud := preload("res://scripts/hud.gd").new()
	root.add_child(hud)
	var panel := hud._panel_vehicle
	var buttons := {}
	for button in panel.find_children("*", "Button", true, false):
		buttons[button.text] = button
	for label in ["跑车", "战斗机", "检查床", "内窥镜显示器"]:
		_check(buttons.has("生成" + label), label)
	var categories := {}
	for entry in entries:
		var button: Button = buttons.get("生成" + Catalog.MENU_LABELS[entry.id])
		_check(button != null and button.pressed.is_connected(hud._on_spawn_vehicle.bind(entry.id)), entry.id + " button")
		if button:
			var group := button.get_parent().get_parent()
			_check(group.get_meta("menu_group") == entry.menu_category, entry.id + " category")
			categories[group] = true
	_check(categories.size() == 7 and hud._core_groups.has("vehicle_fleet"), "fleet groups")
	hud.free()


# No map camera or skeleton. Exercise the real manager, input and physics on flat ground.
class Driver extends CharacterBody3D:
	var pose_transition := preload("res://scripts/vehicles/pose_transition.gd").new()
	var _yaw := 0.0
	var _pitch := 0.0
	var _body_logic_yaw := 0.0
	var occupancy := ""
	var occupier: Node
	var touch_move := Vector2.ZERO
	var ui_blocks_capture := false
	var input_locked := false

	func get_camera() -> Camera3D:
		return null

	func get_skeleton() -> Skeleton3D:
		return null

	func is_dead() -> bool:
		return false

	func _apply_fp_mesh_visibility() -> void:
		pass


func _run() -> void:
	var vs := preload("res://scripts/vehicles/vehicle_system.gd").new()
	var player := Driver.new()
	root.add_child(player)
	root.add_child(vs)
	vs.player = player
	vs.set_physics_process(false)
	vs.set_process(false)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(100, 1, 100)
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	root.add_child(floor_body)
	await physics_frame
	var entries := Catalog.load_entries()
	_check(entries.size() == 24, "catalog size")
	_check_menu(entries)
	vs.core_options = {"fleet_spawn": false}
	_check(vs.spawn_at_aim(entries[0].id) == null, "spawn disabled")
	vs.core_options = {}
	var masses := {}
	var speeds := {}
	var grips := {}
	for entry in entries:
		player.global_position = floor_body.position + Vector3.UP * 0.55
		player._yaw = 0.0
		var car := vs.spawn_at_aim(entry.id) as CarController
		_check(car != null and car.freeze and car.is_menu_spawned, entry.id + " parked")
		if not car:
			continue
		_collision(car, entry)
		masses[car.mass] = true
		speeds[car.fleet.top_speed] = true
		grips[car.fleet.grip] = true
		var profile: Dictionary = entry.physics_profile
		_check(car.mass == profile.mass_kg, entry.id + " mass")
		_check(is_equal_approx(car.fleet.top_speed * 3.6, profile.top_speed_kmh), entry.id + " speed")
		_check(is_equal_approx(car.fleet.grip, profile.grip), entry.id + " grip")
		var start := car.global_position
		player.global_position = start + car.exit_offset()
		vs._update_nearest()
		_check(vs.nearest == car and vs.try_enter() and vs.occupied == car and not car.freeze, entry.id + " enter")
		vs._tick_board_anim(1.0)
		player.touch_move = Vector2.UP
		vs._drive_input(1.0 / 60)
		for i in 48:
			await physics_frame
		var distance := start.z - car.global_position.z
		print(entry.id, " forward=", distance, " contacts=", car.grounded_wheel_count())
		_check(distance > 0.06 and car.grounded_wheel_count() >= 2, entry.id + " drive")
		player.touch_move = Vector2.ZERO
		vs.touch_car_brake = true
		vs._drive_input(1.0 / 60)
		for i in 55:
			await physics_frame
		_check(absf(car.linear_velocity.z) < 0.3, entry.id + " brake")
		vs.touch_car_brake = false
		player.touch_move = Vector2.DOWN
		vs._drive_input(1.0 / 60)
		for i in 24:
			await physics_frame
		_check(car.linear_velocity.z > 0.05, entry.id + " reverse")
		_check(vs.try_exit(), entry.id + " exit")
		vs._tick_board_anim(1.0)
		_check(not car.occupied and vs.occupied == null and vs.clear_spawned() == 1, entry.id + " clear")
		await physics_frame
	_check(masses.size() > 1 and speeds.size() > 1 and grips.size() > 1, "different profiles")
	print("fleet_drive_check: fails=", fails)
	quit(int(fails > 0))
