extends "res://scripts/tests/v0402_check.gd"


func _run() -> void:
	root.size = Vector2i(1280,720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	_check_face()
	if await _enter_bed():
		await _check_clock("bed")
		vs.call("_finish_exit",player.global_position,true)
	await _frames(5)
	var car = vs.call("_spawn_car",player.global_position+Vector3(2,0,0),0,false,"room")
	player.global_position = car.global_position + Vector3(2,0.2,0)
	vs.call("_update_nearest")
	_ok(vs.call("try_enter"),"enter car")
	await _frames(12)
	_ok(vs.seat_kind == "car","driving")
	await _check_clock("seat")
	print("v0559_check: fails=",fails)
	quit(int(fails>0))


func _check_clock(label: String) -> void:
	await _phys(1)
	var face = player.call("get_face_expression")
	face.play_sentence()
	var start := Engine.get_physics_frames()
	for tick in 6:
		await _phys(1)
		_ok(absf(face.speech_ms-(tick+1)*1000.0/60)<0.01,label+" tick "+str(tick))
	var expected := (Engine.get_physics_frames()-start)*1000.0/60
	print(label," elapsed=",face.speech_ms," expected=",expected)
	_ok(absf(face.speech_ms-expected)<0.01,label+" once per tick")
	await process_frame
	var ms: float = face.speech_ms
	face.update_face_only(1.0/60,label=="seat")
	_ok(face.speech_ms==ms,label+" duplicate ignored")


func _check_face() -> void:
	var face = player.get_face_expression()
	var sec = player.get_secondary()
	face._rng.seed = 118
	face.clear_expression()
	player._hit_react.apply_from_info({"zone":"head","bone":"C_Head_a"},40)
	face.update(0.05)
	_ok(face.soreness>0.8 and face.tension>0.8 and sec.face_breath==0,"hit before breath")
	var saved_close: float = sec.close_l
	sec.close_l = 1
	face._apply_face()
	_ok(face.get_blend_shape("eyeSquintLeft")==0 and face.get_blend_shape("cheekSquintLeft")==0,"closed lid budget")
	sec.close_l = saved_close
	var early: float = face._auto.eyeWide
	for i in 4:
		face.update(0.08)
	_ok(face._auto.eyeWide>early and sec.face_breath>0,"eyes reopen then breath")
	for i in 22:
		face.update(0.1,true)
	_ok(face._auto.eyeWide==0 and face._auto.mouthFrown>0 and face.fatigue>0.3,"late recovery")
	for i in 130:
		face.update(0.1)
	_ok(face.soreness==0 and face.fatigue==0 and sec.face_breath==0,"rest")
	for mode in ["smile","preview","speech","scope","dead"]:
		face.react_hit(1.0)
		match mode:
			"smile": face.set_expression(mode)
			"preview": face.set_viseme("oh")
			"speech": face.play_sentence()
			"scope": face.set_external_mouth(1)
			"dead":
				face.update(0.05)
				_ok(not face._auto.is_empty() and not face._nose.is_empty(),"live reactions before freeze")
				for n in face._nose:
					face.skeleton.set_bone_pose_position(n[0],n[1]+n[2]*0.00012)
				sec.corpse_mode = true
		face.update(0.05)
		face.react_hit(1.0)
		_ok(face._auto.is_empty() and face.soreness==0 and sec.face_breath==0 and not face.tap_face(true,false),mode+" priority")
		if mode == "dead":
			for n in face._nose:
				_ok(face.skeleton.get_bone_pose_position(n[0]).is_equal_approx(n[1]),"dead nose reset")
			face.set_expression("smile")
			face.update(0.05)
			var smile: float = face.get_blend_shape("mouthSmileLeft")
			face.update(0.05)
			_ok(smile>0 and face.get_blend_shape("mouthSmileLeft")>smile,"dead smile blends in")
			_ok(face._auto.is_empty(),"dead smile keeps automatic reactions off")
		sec.corpse_mode = false
		face.set_external_mouth(0)
		face.clear_expression()
	var peak := Vector2.ZERO
	for i in 120:
		face.update(0.1)
		peak.x = maxf(peak.x,absf(face.get_blend_shape("browOuterUpLeft")-face.get_blend_shape("browOuterUpRight")))
		peak.y = maxf(peak.y,face.get_blend_shape("mouthPressLeft"))
	_ok(peak.x>0.01 and peak.x<0.03 and peak.y>0.01 and peak.y<0.02 and face._nose.size()==4,"bounded asymmetric idle")
	for i in 35:
		face.observe(0.85-i*0.01,0.05)
		face.update(0.05)
	_ok(face.attention>0.9 and sec.face_tilt>0.02 and face.tension==0,"slow approach")
	face.observe(0.83,0.05)
	_ok(face._near,"distance hysteresis")
	face.observe(0.4,0.05)
	face.update(0.05)
	_ok(face.tension>0.7,"fast approach")
	face.observe(0.25,0.05)
	_ok(face._startle_age>0,"cooldown")
	var shy := 0.0
	for i in 110:
		face.observe(0.4,0.05)
		face.update(0.05)
		shy = maxf(shy,sec.face_aversion)
	_ok(shy>0.1 and sec.face_aversion==0,"dwell then return")
	var frame: Transform3D = sec.face_frame()
	var near: Vector2 = sec.convergence(frame*Vector3(0,0,0.22))
	var mid: Vector2 = sec.convergence(frame*Vector3(0,0,0.9))
	_ok(near.x<mid.x and mid.x<0 and near.length()<=sec.MAX_VERGENCE+0.00001,"inward bounded vergence")
	_ok(sec.convergence(frame.origin)==Vector2.ZERO and sec.convergence(frame*Vector3(0,0,3))==Vector2.ZERO,"inside and far protection")
	player.set_play_mode(0)
	var camera: Camera3D = player.get_camera()
	camera.look_at_from_position(frame.origin+frame.basis.z*0.6,frame.origin,frame.basis.y)
	player._hitboxes.sync()
	var point := camera.unproject_position(frame.origin)
	_ok(player._face_input_allowed(),"ordinary observation")
	player._rmb_down = true
	_ok(not player.try_face_tap(point),"drag rejected")
	player._rmb_down = false
	player._organs.interact_mode = "fist"
	_ok(not player.try_face_tap(point),"tool rejected")
	player._organs.interact_mode = "drag"
	player.get_surgery().active = true
	_ok(not player.try_face_tap(point),"surgery rejected")
	player.get_surgery().active = false
	_ok(not player.try_face_tap(Vector2.ZERO),"miss rejected")
	_ok(player.try_face_tap(point) and not player.try_face_tap(point),"head hit and cooldown")
	face.update(0.1)
	_ok(maxf(face._auto.eyeSquintLeft,face._auto.eyeSquintRight)>0.05,"tap squint")
	player.touch_pan(Vector2(10,0))
	_ok(not player._face_input_allowed(true),"pan blocks observation")
	player.touch_dolly(0.8)
	_ok(player._face_input_allowed(true) and not player._face_input_allowed(),"pinch samples distance only")
