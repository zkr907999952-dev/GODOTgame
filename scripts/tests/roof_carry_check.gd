extends "res://scripts/tests/v0608_camera_3p_move_check.gd"


func _exercise(entry: Dictionary, width: float, height: float) -> void:
	var car := CarController.new()
	car.fleet_entry = entry
	main.add_child(car)
	car.set_physics_process(false)
	car.global_position = BASE
	player.global_position = BASE + Vector3(width+.55,.02,0)
	player.set_facing(PI/2)
	player.velocity = Vector3.ZERO
	var pk = player.parkour
	pk.cooldown = 0.
	await _phys(12)
	player.touch_jump_req = true
	for i in 60:
		await physics_frame
		if pk.hanging():
			break
	print("MET ",entry.id," edge ",pk.edge-BASE," player ",player.global_position-BASE)
	_ok(pk.hanging() and absf(pk.edge.y-BASE.y-height)<.02,entry.id+" high edge")
	if pk.hanging():
		var landing := car.to_local(pk.destination)
		for i in 15:
			car.position.z += .035
			await physics_frame
		player.touch_jump_req = true
		for i in 180:
			car.position.z += .035
			car.rotate_y(.005)
			await physics_frame
			if pk.state == "":
				break
		_ok(pk.roof.car == car and not pk.roof.animating and car.to_local(player.global_position).distance_to(landing)<.015,"moving climb landing")
		var drift := 0.
		for i in 75:
			car.position.z += .06*sin(i*.08)
			car.rotate_y(.012)
			car.rotation.z = .04*sin(i*.1)
			await physics_frame
			drift = maxf(drift,car.to_local(player.global_position).distance_to(landing))
		print("MET max drift ",drift)
		_ok(drift<.025,"local contact")
		# Free rigid-body motion above the suspension ray range.
		car.position.y += 3.
		await _phys(2)
		car.gravity_scale = 0.
		car.freeze = false
		car.sleeping = false
		car.linear_velocity = Vector3(3,0,2)
		car.angular_velocity = Vector3(0,1,0)
		var from := car.global_position
		for i in 30:
			await physics_frame
			await process_frame
			drift = maxf(drift,car.to_local(player.global_position).distance_to(landing))
			if i in [0,1,5,29]:
				print("MET rigid ",i," ",car.to_local(player.global_position)-landing," velocity ",player.velocity," attached ",pk.roof.car == car)
		print("MET rigid drift ",drift)
		_ok(pk.roof.car == car and car.global_position.distance_to(from)>1. and drift<.025,"dynamic rigid body carry")
		var expected := car.linear_velocity + car.angular_velocity.cross(player.global_position-car.to_global(car.center_of_mass))
		player.touch_jump_req = true
		await physics_frame
		await process_frame
		print("MET jumped ",player.velocity," expected ",expected)
		_ok(player.velocity.y>3 and player.velocity.slide(Vector3.UP).distance_to(expected)<.15 and pk.roof.car == null,"jump inherits linear and angular speed")
	car.queue_free()
	await _phys(2)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	player.set_play_mode(1)
	main._hud.close_panels()
	box(Vector3(0,-.5,0),Vector3(40,1,40))
	var count := 0
	for entry in preload("res://scripts/vehicles/fleet_catalog.gd").load_entries():
		if entry.id == "aviation_fuel_tanker_truck":
			await _exercise(entry,1.25,3.378)
			count += 1
		if entry.id == "scissor_lift_platform":
			await _exercise(entry,.6,3.14)
			count += 1
	_ok(count == 2,"both vehicles loaded")
	print("roof_carry_check: fails=",fails)
	quit(int(fails>0))
