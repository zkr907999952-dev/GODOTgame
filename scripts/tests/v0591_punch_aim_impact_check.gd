extends "res://scripts/tests/v0589_melee_combat_check.gd"

# vc192, standing at 60 Hz. Duration, measured maximum wrist depth time,
# depth and peak forward speed from frame 4 (66.7 ms) through apex.
const OLD := [[460,200,35.22,2.924],[540,233,35.59,2.303],[620,267,30.57,2.127],[580,217,33.13,1.738]]
var sk: Skeleton3D
var cam: Camera3D
var hits := []


func _pos(bone: String) -> Vector3:
	return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(bone)).origin


func _gap(side: String) -> float:
	var near := Geometry3D.get_closest_point_to_segment(cam.global_position,
		_pos(side+"Hand_a"), _pos(side+"Middle_a"))
	return near.distance_to(cam.global_position)


func _punches(pitch: int, yaw: int) -> void:
	player._pitch = deg_to_rad(pitch)
	await _phys(4)
	for i in Combat.PUNCH.size():
		var id: String = Combat.PUNCH[i]
		var clip: Dictionary = Combat.clips[id]
		var side: String = clip.events.limb.left(2)
		var m = player.melee
		player._yaw = wrapf(player._body_logic_yaw + deg_to_rad(yaw), -PI, PI)
		_ok(player.attack(false) and m.current == id, id)
		var last := 0.0
		var speed := 0.0
		var gap := INF
		var samples := 0
		while m.current != "":
			await physics_frame
			var t: float = m.elapsed
			var v := _pos(side+"Hand_a") - cam.global_position
			var ray := -cam.global_basis.z
			var z := v.dot(ray)
			gap = minf(gap, minf(_gap("L_"),_gap("R_")))
			if t > 0.067 and t <= clip.events.apex + 0.001:
				speed = maxf(speed,(z-last)*60)
			last = z
			_ok(absf(cam.global_basis.x.y)<0.001, "roll")
			if t < 0.02 and yaw != 0:
				var lag := absf(angle_difference(player._body_logic_yaw,player._yaw))
				_ok(lag > 0.1 and lag < deg_to_rad(yaw), "smooth turn")
			var age: float = t - clip.events.apex
			if age >= -0.001 and age < 0.034:
				samples += 1
				var cm := v.cross(ray).length()*100
				var deg := rad_to_deg(v.angle_to(ray))
				_ok(absf(rad_to_deg(asin(ray.y))-pitch)<0.1, "actual pitch")
				_ok(absf(angle_difference(player._body_logic_yaw,player._yaw))<0.001, "yaw")
				_ok(cm < 0.5 and deg < 0.75 and z > 0.18, id+" aim")
				if samples == 1:
					print("%s pitch=%d yaw=%d error=%.4f cm %.4f deg depth=%.2f cm fov=%.3f" % [id,pitch,yaw,cm,deg,z*100,cam.fov])
					_ok(absf(cam.fov-player.fp_fov-1.25)<0.01, "impact")
					if pitch == 0 and yaw == 0:
						print("%s old=%s new=[%.0f, %.1f, %.2f, %.3f] ms/ms/cm/mps" % [id,OLD[i],clip.dur*1000,t*1000,z*100,speed])
						_ok(absf(clip.dur-[0.30,0.36,0.38,0.37][i])<0.02 and t*1000<OLD[i][1]*0.75, "timing")
						_ok(z*100>OLD[i][2]+3 and speed>maxf(4.0,OLD[i][3]*1.5), "reach and speed")
			if age >= 0.101:
				_ok(absf(cam.fov-player.fp_fov)<0.001, "FOV recovery")
		_ok(samples == 3 and gap>0.15, "%s hold/clearance %.3f" % [id,gap])


func _kicks() -> void:
	player._pitch = 0
	await _phys(5)
	for id in Combat.KICK:
		_ok(player.attack(true) and player.melee.current == id, id)
		var gap := INF
		var ribs := INF
		var wrist := 0.0
		var front: bool = id == Combat.KICK[1]
		var center: float = Combat.clips[id].events.hit[0]+0.05
		while player.melee.current != "":
			await physics_frame
			var t: float = player.melee.elapsed
			var chest := _pos("C_Spine_d")
			for side in ["L_","R_"]:
				gap = minf(gap,_gap(side))
				var a := _pos(side+"UpperArm_a")
				var b := _pos(side+"Forearm_a")
				var c := _pos(side+"Hand_a")
				# Centerline separation from the torso capsule, excluding the socket.
				for pair in [[a.lerp(b,0.45),b],[b,c]]:
					var pts := Geometry3D.get_closest_points_between_segments(pair[0],pair[1],_pos("C_Hip_a"),_pos("C_Neck_a"))
					ribs = minf(ribs,pts[0].distance_to(pts[1]))
				if t >= 0.10 and t <= Combat.clips[id].dur-0.10:
					var h := sk.find_bone(side+"Hand_a")
					wrist = maxf(wrist,rad_to_deg(sk.get_bone_pose_rotation(h).angle_to(sk.get_bone_rest(h).basis.get_rotation_quaternion())))
					_ok(player.get_loco().face_expression.pose_for_side("both")=="fist","kick fist")
				if absf(t-center)<0.009:
					var angle := rad_to_deg((a-b).angle_to(c-b))
					var forward := (a-_pos(("R_" if side=="L_" else "L_")+"UpperArm_a")).cross(_pos("C_Neck_a")-chest).normalized()
					if side=="R_":
						forward = -forward
					var depth := (c-chest).dot(forward)
					print("%s %s chest=%.2f cm forward=%.2f cm height=%.2f cm elbow=%.1f deg" % [id,side,c.distance_to(chest)*100,depth*100,(c.y-chest.y)*100,angle])
					if front or side=="L_":
						_ok(c.distance_to(chest)<0.39 and c.y>chest.y-0.04 and angle>50 and angle<125, "guard")
					else:
						_ok(depth<0 and c.y<chest.y-0.12 and angle>85 and angle<175, "counter")
		print("%s clearance=%.2f cm torso axis=%.2f cm wrist=%.2f deg" % [id,gap*100,ribs*100,wrist])
		_ok(gap>0.15 and ribs>0.115 and wrist<5, "kick clearance/wrist")


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	player.set_play_mode(1)
	await _phys(12)
	sk = player.get_skeleton()
	cam = player._camera
	player.melee_hit.connect(func(info): hits.append(info))
	for yaw in [0,45]:
		for pitch in [0,-35,35,-55,55]:
			await _punches(pitch,yaw)
	await _kicks()
	_ok(hits.is_empty(),"self exclusion")
	player._yaw += PI/4
	player._pitch = -0.15
	var forward := Basis(Vector3.UP,player._yaw)*Vector3.FORWARD
	main.spawn_clone(player.global_position+forward*0.58)
	await _phys(55)
	var clone := get_first_node_in_group("clone_dolls")
	for pitch in [-0.15,0.07]:
		player._pitch = pitch
		await _phys(3)
		hits.clear()
		_ok(player.attack(false),"clone strike")
		await _phys(26)
		print("clone pitch=",pitch," hits=",hits.size())
		_ok(hits.size()==1 and hits[0].target==clone and hits[0].swing_id==player.melee.swing_id,"clone dedup")
	main.queue_free()
	await _frames(3)
	print("v0591_punch_aim_impact_check: fails=",fails)
	quit(int(fails>0))
