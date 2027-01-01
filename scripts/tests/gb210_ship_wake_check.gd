extends SceneTree

const Ship := preload("res://scripts/vehicles/ship_controller.gd")
const Settings := preload("res://scripts/game_settings.gd")
var fails := 0
const FX := preload("res://scripts/vehicles/ship_effects.gd")


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("gb210_ship_wake_check FAIL " + label)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _settings(game: Node) -> void:
	var settings: Node = game.settings
	var backup := ConfigFile.new()
	var saved := backup.load(Settings.PATH) == OK
	for tier in 4:
		settings.apply_quality_preset(tier)
		_check(settings.core_value("ship_wake_count") == tier + 1 and settings.core_value("ship_wake")
			and settings.core_value("ship_spray") == (tier > 0), "preset " + str(tier))
	settings.set_numeric_input_mode(true)
	var values := {"ship_wake_strength": 1.25, "ship_wake_length": 1.4, "ship_spray_amount": .75,
		"ship_agility": 1.3, "ship_bank_scale": .65, "ship_wake_count": 2., "ship_planing": false,
		"ship_wake": false, "ship_spray": false}
	for key in values:
		var control: Control = game._hud._core_controls[key]
		_check(Settings.CORE_SETTINGS[key][0] == "vehicle_ship", key)
		if values[key] is float:
			_check(control.get_meta("numeric_setting", {}).get("key") == key and control.get_node("NumericInputTap").visible, "赋值 " + key)
			game._hud.numeric_input._apply_range(values[key], control)
		else:
			settings.set_core_value(values[key], key)
	var loaded := Settings.new()
	loaded.load_cfg()
	for key in values:
		_check(is_equal_approx(float(loaded.core_value(key)), float(values[key])), "roundtrip " + key)
	loaded.clock.free()
	loaded.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	settings.load_cfg()


func _handling(small: Ship, large: Ship) -> void:
	var options := small.core_options
	var trim := small.running_trim(10., .5)
	_check(trim.x > small.running_trim(4., .5).x and trim.z > 0. and small.running_trim(10., -.5).z < 0., "trim signs")
	options.ship_bank_scale = .5
	_check(is_equal_approx(small.running_trim(10., .5).z, trim.z * .5), "bank scale")
	options.ship_bank_scale = 1.
	options.ship_planing = false
	_check(small.running_trim(10., .5) == Vector3.ZERO, "trim off")
	options.ship_planing = true
	var limit := small.yaw_limit()
	var heavy := large.yaw_limit()
	options.ship_agility = 1.3
	_check(small.yaw_limit() > limit and large.yaw_limit() == heavy, "agility scale")
	options.ship_agility = 1.
	var fast := 8.
	var slow := 8.
	for i in 300:
		fast = small._drive_speed(fast, 1./60., 1., 1., 1.)
		slow = large._drive_speed(slow, 1./60., 1., 1., 1.)
	_check(slow > fast + 1., "large ship coasts longer")
	for ship in [small, large]:
		ship.linear_velocity = Vector3.FORWARD * 8.
		ship.set_driver_input(1., 1., false)
	await _frames(100)
	print("yaw ", small.angular_velocity.y, " vs ", large.angular_velocity.y,
		" bow ", -small.global_basis.z.y, " bank ", small.global_basis.x.y, " coast ", fast, " vs ", slow)
	_check(small.angular_velocity.y > large.angular_velocity.y * 3. and large.angular_velocity.y > 0., "physical yaw")
	_check(-small.global_basis.z.y > .005 and small.global_basis.x.y > .005, "bow lifts and port drops")
	_check(small.global_basis.y.y > .97 and small.deck.global_basis.is_equal_approx(small.global_basis)
		and absf(small.position.y - small.ocean.SEA) < .3, "stable deck and flotation")


func _wakes(vs: Node, boat: Ship, route: Ship, large: Ship) -> void:
	var opts: Dictionary = vs.core_options
	var fx: FX = vs.ship_effects
	var mat: ShaderMaterial = boat.ocean.water
	var uniforms := []
	for entry in mat.shader.get_shader_uniform_list():
		uniforms.append(entry.name)
	for key in ["wake_count", "wake_points", "wake_hulls", "wake_bounds", "wake_data"]:
		_check(key in uniforms, "ocean shader " + key)
	_check(FX.intensity(0., 78.) == 0. and FX.intensity(8., 9.) > FX.intensity(3., 9.)
		and FX.intensity(8., 78.) > FX.intensity(8., 9.), "intensity")
	boat.on_enter()
	boat.global_basis = Basis.IDENTITY
	boat.linear_velocity = Vector3.FORWARD * 10.
	route.global_transform = Transform3D(Basis.IDENTITY, boat.global_position + Vector3.RIGHT * 100.)
	route.freeze = true
	route.pilot.far = true
	route.pilot.speed = 5.
	large.global_transform = Transform3D(Basis.IDENTITY, boat.global_position + Vector3.LEFT * 190.)
	large.linear_velocity = Vector3.FORWARD * 10.
	for tier in 4:
		opts.graphics_ocean_detail = tier + 1
		opts.ship_wake_count = tier + 1
		for j in 60:
			vs.player.global_position = boat.global_position
			boat.global_position.z -= 1.
			large.global_position.z -= 1.
			route.global_position.z -= .5
			fx.tick(vs, .1)
		var count: int = mat.get_shader_parameter("wake_count")
		var data: PackedVector4Array = mat.get_shader_parameter("wake_data")
		var points: PackedVector4Array = mat.get_shader_parameter("wake_points")
		_check(count == mini(3, tier+1) and fx.tracks.has(boat.get_instance_id())
			and fx.tracks.has(large.get_instance_id()) == (tier >= 2), "nearest cap " + str([tier, count]))
		_check(points.size() == 48 and int(data[0].w) == FX.POINTS[tier]-1 and points[2].y > points[0].y, "ring " + str(tier))
		_check(is_equal_approx(points[0].y, boat.to_global(boat.stern).z), "live player stern")
		if tier > 0:
			_check(fx.tracks.has(route.get_instance_id()) and points[14].y > points[12].y
				and is_equal_approx(points[12].y, route.to_global(route.stern).z), "far route trail")
			_check(fx.spray.mesh.visible_instance_count > 0 and fx.spray.limit == FX.DROPS[tier], "pooled spray")
		else:
			_check(not fx.spray and not fx.foam, "low no particles")
	# Move the observer to the liner. The yacht is now second, the route ship out of range.
	vs.player.global_position = large.global_position
	opts.ship_wake_count = 1
	fx.tick(vs, .1)
	_check(fx.tracks.size() == 1 and fx.tracks.has(large.get_instance_id()), "nearest changes with observer")
	vs.player.global_position = boat.global_position
	opts.ship_wake_count = 4
	large.linear_velocity = Vector3.ZERO
	route.pilot.far = false
	route.freeze = false
	route.linear_velocity = Vector3.FORWARD * 5.
	opts.ship_spray = false
	opts.ship_wake_strength = .5
	opts.ship_wake_length = 2.
	fx.tick(vs, .1)
	var data: PackedVector4Array = mat.get_shader_parameter("wake_data")
	_check(fx.spray.mesh.visible_instance_count == 0 and data[1].y > 0. and mat.get_shader_parameter("wake_count") == 2, "near route and spray off")
	_check(is_equal_approx(data[0].y, .5 * FX.intensity(10.,boat.profile.length_m))
		and is_equal_approx(data[0].z, 1./(boat.profile.length_m * 9.)), "strength and length")
	opts.ship_wake = false
	fx.tick(vs, .1)
	_check(mat.get_shader_parameter("wake_count") == 0 and fx.tracks.is_empty() and fx.foam.mesh.visible_instance_count == 0, "off clears")
	opts.ship_wake = true
	fx.tick(vs, .1)
	boat.linear_velocity = Vector3.ZERO
	route.linear_velocity = Vector3.ZERO
	fx.tick(vs, .1)
	_check(mat.get_shader_parameter("wake_count") == 0, "stopped")


func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _frames(6)
	_settings(game)
	var vs: Node = game.vehicle_system
	vs.core_options = {"ship_zone": false, "ship_moor": false, "ship_routes": true, "ship_route_count": 1.}
	game.switch_map("city", 4)
	await _frames(32)
	vs.set_physics_process(false)
	var ocean: Node = game.get_node("City/OceanWaterSystem")
	ocean.set_process(false)
	ocean.core_options = {"graphics_ocean_swell": 0.}
	ocean.clock = 0.
	var small: Ship = vs.spawn_at_aim("motor_cruiser")
	var large: Ship = vs.spawn_at_aim("transatlantic_ocean_liner")
	var fleet: Dictionary = vs.ship_population.routes.fleet
	_check(small != null and large != null and fleet.has(0), "spawn")
	if small and large and fleet.has(0):
		small.global_transform = Transform3D(Basis.IDENTITY, Vector3(700., ocean.SEA, -650.))
		large.global_transform = Transform3D(Basis.IDENTITY, Vector3(500., ocean.SEA, -750.))
		await _frames(5)
		await _handling(small, large)
		_wakes(vs, small, fleet[0], large)
	game.queue_free()
	await process_frame
	print(get_script().resource_path.get_file().get_basename(), ": fails=", fails)
	quit(int(fails > 0))
