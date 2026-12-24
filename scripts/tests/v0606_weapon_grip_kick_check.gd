extends "res://scripts/tests/v0472_endoscope_check.gd"

const Combat := preload("res://scripts/melee_combat.gd")

var ws
var sk: Skeleton3D


func _ok(condition: bool, label: String) -> void:
	if not condition:
		fails += 1
		push_error("v0606 FAIL "+label)


func point(b: String) -> Vector3:
	return ws.gun.to_local(sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	player.set_play_mode(1)
	ws = player.get_weapons()
	sk = player.get_loco().skeleton
	kicks()
	_ok(ws.weapon_ids().size() == 4, "all firearm definitions loaded")
	print("MET columns: firearm FP ADS stance hand wrist_deg palm_mm normal_deg elbow_deg min_curl_deg over_mm tips_gun")
	for id in ws.weapon_ids():
		ws.select(id)
		for i in 6:
			ws.debug_finish_state()
			await process_frame
		for fp in [true,false]:
			player.set_first_person(fp)
			for aim in [false,true]:
				ws.set_ads(aim)
				await _phys(24)
				_ok(ws.current == id and ws.state == "ready" and ws.ads == aim and player.first_person == fp, "state "+id)
				var label := "%s %s %s" % [id,int(fp),int(aim)]
				_ok(absf(ws._ads_k - float(aim)) < 0.01,label+" ADS blend")
				check_pose(label+" idle")
				for motion in ["crouch","walk","run"]:
					if not fp and motion != "crouch":
						continue # Display mode has no movement input.
					if aim and motion == "run":
						continue # ADS suppresses sprint.
					player.force_stance("crouch" if motion == "crouch" else "stand")
					player.touch_move = Vector2.ZERO if motion == "crouch" else Vector2.UP
					player.touch_sprint = motion == "run"
					await _phys(12)
					check_pose(label+" "+motion)
				player.force_stance("stand")
				player.touch_move = Vector2.ZERO
				player.touch_sprint = false
	print("v0606_weapon_grip_kick_check: fails=",fails)
	quit(int(fails>0))


func check_pose(label: String) -> void:
	var head := sk.find_bone("C_Head_a")
	var before := sk.get_bone_pose_rotation(head)
	_ok(before.is_finite() and ws._ik_w > 0.999 and ws._lgrip_w > 0.999, label+" settled")
	var scale: float = ws.gun.global_basis.get_scale().x
	var info: Dictionary = ws._foregrip_info()
	for side in ["L","R"]:
		var s: String = side+"_"
		var arm: Dictionary = ws._arm[side]
		var support: bool = side == "L" and not info.is_empty()
		var target: Dictionary = ws._left_grip_pose(arm) if support else ws._side_grip(side,arm)
		var h := point(s+"Hand_a")
		var f := point(s+"Middle_a")-h
		var n := f.cross(point(s+"Index_a")-point(s+"Pinky_a")).normalized()
		var elbow := point(s+"Forearm_a")
		var bend := rad_to_deg(f.angle_to(h-elbow))
		var flex := rad_to_deg((elbow-point(s+"UpperArm_a")).angle_to(h-elbow))
		var palm := h+0.5*f
		var err := palm.distance_to(target.palm_g)*scale*1000
		var wrist_err := h.distance_to(ws.gun.to_local(ws.view.to_global(target.wrist)))*scale*1000
		_ok(wrist_err < 3,label+s+" wrist mm "+str(wrist_err))
		if support:
			var clearance: float = (info.y_lo-palm.y)*scale
			_ok(clearance > 0.012 and clearance < 0.026,label+" palm clearance")
		else:
			_ok(absf(palm.z*scale - (0.024 if side == "R" else -0.029)) < 0.003,label+s+" grip side")
		var normal := rad_to_deg(n.angle_to(info.n if support else Vector3.BACK))
		if support:
			_ok(n.dot(Vector3.UP) > 0.94,label+" palm up")
		var edge: float = info.rz*scale if support else 0.016
		var over := 0.0
		var curl := INF
		var tips := []
		var trigger_error := 0.0
		for digit in ["Index","Middle","Ring","Pinky","Thumb"]:
			var total := 0.0
			for joint in ["a","b","c"]:
				var idx := sk.find_bone(s+digit+"_"+joint)
				var q := sk.get_bone_pose_rotation(idx)
				total += rad_to_deg(q.angle_to(sk.get_bone_rest(idx).basis.get_rotation_quaternion()))
			_ok(total > 10 and total < 260,label+s+digit)
			if digit == "Thumb":
				continue
			if side != "R" or digit != "Index":
				curl = minf(curl,total)
			var c := point(s+digit+"_c")
			var ci := sk.find_bone(s+digit+"_c")
			var rest := sk.get_bone_global_rest(ci)
			var axis := rest.basis.inverse() * (rest.origin-sk.get_bone_global_rest(sk.get_bone_parent(ci)).origin)
			# Estimate the pad from the distal joint's rotation, not the preceding link.
			var dir: Vector3 = ws.gun.global_basis.inverse()*sk.global_basis*sk.get_bone_global_pose(ci).basis*axis
			var tip := c + dir.normalized()*0.014/scale
			over = maxf(over,absf(tip.z)*scale-edge)
			if digit == "Index" and side == "R":
				var pad: Vector3 = ws.TRIGGER_PAD[ws.current]
				trigger_error = pad.distance_to(Geometry3D.get_closest_point_to_segment(pad,c,tip))*scale*1000
				_ok(trigger_error < 3,label+" trigger "+str(trigger_error))
			if support:
				_ok(tip.y < info.y_hi and c.y < info.y_hi,label+" rail "+digit+str(tip))
			tips.append(tip.snapped(Vector3.ONE*0.001))
		_ok(err < 3 and normal < 3 and bend < 70 and flex > 3 and flex < 150 and curl > 120 and over < 0.005,label+side+" grip")
		print("MET ",label," ",side," %.1f %.1f %.1f %.1f %.1f %.1f " % [bend,err,normal,flex,curl,over*1000],tips," trigger_mm=",trigger_error," wrist_mm=",wrist_err)
	# Verify the weapon pass in isolation only after sampling the live pose.
	ws._apply_ik(ws._last_pose,ws._ik_w)
	_ok(before == sk.get_bone_pose_rotation(head),label+" head")


func kicks() -> void:
	var loco = player.get_loco()
	var m = Combat.new()
	var bones := ["L_UpperLeg_a","R_UpperLeg_a","L_Foreleg_a","R_Foreleg_a","L_Foot_a","R_Foot_a"]
	var base := {}
	for b in loco.bone_idx:
		base[b] = sk.get_bone_pose(loco.bone_idx[b])
	for id in Combat.KICK:
		_ok(m.press(loco,true) and m.current == id,id)
		_ok(not m._clip.bones.has("C_Head_a"),id+" no head track")
		var duration: float = m._clip.dur
		var ground := {}
		for b in bones:
			ground[b] = sk.get_bone_global_pose(loco.bone_idx[b])
		var last := {}
		var jump := 0.0
		var angle := 0.0
		var landing := 0.0
		while m.current != "":
			for b in base:
				sk.set_bone_pose(loco.bone_idx[b],base[b])
			m.tick(loco,1.0/60,true)
			m.apply(loco)
			for b in bones:
				var t := sk.get_bone_global_pose(loco.bone_idx[b])
				if last.has(b) and m.elapsed >= duration-Combat.KICK_RELEASE:
					var delta := t.origin.distance_to(last[b].origin)
					jump = maxf(jump,delta)
					if m.current == "":
						landing = maxf(landing,delta)
					angle = maxf(angle,rad_to_deg(t.basis.get_rotation_quaternion().angle_to(last[b].basis.get_rotation_quaternion())))
				last[b] = t
		print("KICK ",id," ",jump," ",angle," landing_m=",landing)
		_ok(landing < 0.008,id+" final frame")
		_ok(Combat.KICK_RELEASE >= 0.19 and jump < 0.11 and angle < 25,id+" recovery")
		for b in bones:
			_ok(last[b].is_equal_approx(ground[b]),id+" grounded "+b)
	for id in Combat.KICK:
		_ok(m.press(loco,true) and m.current == id and not m.press(loco,true),id+" combo")
		m.tick(loco,m._clip.events.cancel[0]+0.01,true)
		m.apply(loco)
	m.tick(loco,1.0,false)
	for b in base:
		sk.set_bone_pose(loco.bone_idx[b],base[b])
