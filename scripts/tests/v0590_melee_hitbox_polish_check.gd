extends "res://scripts/tests/v0589_melee_combat_check.gd"

var hits := []
var clearance := INF


func _quat(v: Array) -> Quaternion:
	return Quaternion(v[0], v[1], v[2], v[3]).normalized()


func _spin() -> void:
	var c: Dictionary = Combat.clips.kick_spin_axe
	var hip := 0.0
	var torso := 0.0
	for i in c.n:
		var q := _quat(c.bones.C_Hip_a[i])
		hip = maxf(hip, q.get_euler().y)
		for k in ["a","b","c"]:
			q *= _quat(c.bones["C_Spine_" + k][i])
		torso = maxf(torso, q.get_euler().y)
	print("spin hip/torso old 39.70/24.33 new ",rad_to_deg(hip)," ",rad_to_deg(torso))
	_ok(rad_to_deg(hip)>44 and rad_to_deg(torso)>50, "turn")


func _aim(pitch: float) -> float:
	player._pitch = pitch
	await _phys(4)
	var sk: Skeleton3D = player.get_skeleton()
	var cam: Camera3D = player._camera
	var height := -INF
	for clip in Combat.PUNCH:
		_ok(player.attack(false), "punch")
		while player.melee.current != "":
			await physics_frame
			for side in ["L","R"]:
				var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(side+"_Hand_a")).origin
				var fist := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(side+"_Middle_a")).origin
				var near := Geometry3D.get_closest_point_to_segment(cam.global_position, hand, fist)
				clearance = minf(clearance, near.distance_to(cam.global_position))
				if clip == Combat.PUNCH[0] and side == "L" and player.melee.elapsed >= Combat.clips[clip].events.hit[0] and height == -INF:
					height = hand.y - player.global_position.y
	return height


func _hit(info: Dictionary) -> void:
	var m = player.melee
	var e: Dictionary = Combat.clips[info.clip].events
	print("hit ",info.clip," ",m.elapsed," ",info.bone," ",info.zone)
	_ok(m.current == info.clip and m.elapsed >= e.hit[0] and m.elapsed <= e.hit[1], "window")
	_ok(info.swing_id == m.swing_id and info.limb == e.limb+"_a", "swing")
	_ok(info.target != player and info.collider.get_meta("hitbox_host") == info.target, "owner")
	_ok(info.bone != "" and info.zone != "" and info.hit.is_finite() and info.dir.is_normalized(), "payload")
	hits.append(info)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	player.set_play_mode(1)
	await _phys(12)
	_assets(player.get_loco())
	_spin()
	player.melee_hit.connect(_hit)
	var down := await _aim(-0.32)
	var up := await _aim(0.32)
	print("metrics down/up ",down," ",up," shift ",up-down," min clearance ",clearance)
	_ok(up-down > 0.18 and clearance > 0.15 and hits.is_empty(), "aim and self exclusion")
	player._pitch = -0.55
	var forward := Basis(Vector3.UP, player._yaw) * Vector3.FORWARD
	main.spawn_clone(player.global_position + forward * 0.68)
	await _phys(60)
	var clone := get_first_node_in_group("clone_dolls")
	player.get_organs().interact_mode = "drag"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = player._camera.unproject_position(clone.get_organs().abdomen_frame().origin)
	click.pressed = true
	player._unhandled_input(click)
	_ok(player._interact_held and player._interact_target == clone.get_organs() and player.melee.current == "", "drag priority")
	click.pressed = false
	player._unhandled_input(click)
	_ok(not player._interact_held, "release")
	player._pitch = 0
	await _phys(5)
	click.position = Vector2.ZERO
	click.pressed = true
	player._unhandled_input(click)
	_ok(player.melee.current == Combat.PUNCH[0], "empty click punch")
	await _phys(32)
	_ok(hits.size() == 1 and hits[0].target == clone and hits[0].clip == Combat.PUNCH[0], "one jab")
	for clip in Combat.KICK:
		_ok(player.attack(true), "kick")
		var cam: Camera3D = player._camera
		var eye := cam.global_position
		while player.melee.current != "":
			await physics_frame
			_ok(absf(cam.global_basis.x.y)<0.001 and absf(cam.global_position.y-eye.y)<0.025, "stable eye")
		if clip == Combat.KICK[0]:
			_ok(hits.size() == 2 and hits[1].target == clone and hits[1].clip == clip and hits[1].swing_id != hits[0].swing_id, "one kick")
	player.touch_sprint = true
	player.touch_move = Vector2.UP
	clearance = INF
	await _aim(0.38)
	print("metrics sprint clearance ",clearance)
	_ok(clearance > 0.15, "sprint clearance")
	main.queue_free()
	await _frames(3)
	print("v0590_melee_hitbox_polish_check: fails=",fails)
	quit(int(fails > 0))
