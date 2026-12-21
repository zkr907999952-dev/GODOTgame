extends SceneTree
## 0.4.115 微笑、单音、例句连读与头眼协同、跨帧率一致性、握拳局部轴。

var fails := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var model := (load("res://assets/characters/tifa/Tifa_Web_Skinned.glb") as PackedScene).instantiate()
	root.add_child(model)
	var rig: Skeleton3D = model.find_children("*","Skeleton3D",true,false)[0]
	var face := FaceExpression.new()
	if not face.setup(rig):
		fails += 1
	else:
		face.micro_enabled = false
		_preview(face)
		_sentence(face)
		face.set_hand_pose("fist")
		face.speech_loop = true
		var reference := []
		for fps in [30,60,120]:
			face.play_sentence()
			var peak := 0.0
			for tick in 120:
				for frame in int(fps/30):
					face.update(1.0/fps)
				var sample := []
				for id in face.list_visemes():
					sample.append(face.get_blend_shape("viseme_"+id))
				for key in ["jawOpen","mouthSmileLeft","mouthPucker","mouthUpperUpLeft","cheekSquintLeft","browOuterUpRight"]:
					sample.append(face.get_blend_shape(key))
				if fps == 30:
					reference.append(sample)
				else:
					for i in sample.size():
						peak = maxf(peak,absf(sample[i]-reference[tick][i]))
			print("fps=%d loop_ms=%.4f max_weight_error=%.8f" % [fps,face.speech_ms,peak])
			if peak > 0.0001 or absf(face.speech_ms-610) > 0.01:
				fails += 1
		for side in ["L","R"]:
			var mirror := 1 if side == "L" else -1
			for j in 3:
				var idx := rig.find_bone(side+"_Thumb_"+"abc"[j])
				var axis := Vector3([-0.374607,0.374607,0.866025][j],0,[0.927184,0.927184,0.5][j]*mirror)
				var rest := rig.get_bone_rest(idx).basis.get_rotation_quaternion()
				var expected := rest * Quaternion(axis.normalized(), deg_to_rad([17,47,33][j]))
				if absf(expected.dot(rig.get_bone_pose_rotation(idx))) < 0.999999:
					push_error("Thumb local rotation "+rig.get_bone_name(idx))
					fails += 1
		_head_and_blink(rig)
	model.free()
	print("v0555_check: fails=",fails)
	quit(int(fails > 0))


func _preview(face: FaceExpression) -> void:
	face.set_expression("smile")
	for i in 20:
		face.update(0.1)
	_check(absf(face.get_blend_shape("jawOpen")-0.045)<0.0001, "smile jaw")
	var smile := {"mouthSmile":0.88,"mouthUpperUp":0.10,"cheekSquint":0.65,"eyeSquint":0.24,"browOuterUp":0.15}
	for side in ["Left","Right"]:
		for key in smile:
			_check(absf(face.get_blend_shape(key+side)-smile[key])<0.0001, "smile "+key+side)
	# 刻意保留上一页的张嘴和漏斗唇，满强度预览须隔离它们。
	face.set_expression("surprise")
	for i in 12:
		face.update(0.1)
	var peaks := {"aa":0.94,"ee":0.94,"ih":0.81,"oh":0.60,"oo":0.60,"fv":1.0,"mbp":1.0}
	for id in peaks:
		face.set_viseme(id)
		for other in peaks:
			var expected: float = peaks[id] if id == other else 0.0
			_check(is_equal_approx(face.get_blend_shape("viseme_"+other),expected), id+" isolated "+other)
		for key in ["mouthFunnel","mouthPucker","mouthSmileLeft","mouthUpperUpRight","jawOpen"]:
			_check(face.get_blend_shape(key)==0, id+" preview "+key)
		face.set_speech_gain(0.5)
		_check(is_equal_approx(face.get_blend_shape("viseme_"+id),0.5*peaks[id]), id+" live gain")
		face.set_speech_gain(1)
	face.clear_expression()
	for i in 20:
		face.update(0.1)


func _sentence(face: FaceExpression) -> void:
	face.play_sentence()
	for ms in [220,295,655,705,755,915,1090,1220,1610,1680,2050,2280,2540,2680,2990]:
		face.update((ms-face.speech_ms)/1000.0)
		match ms:
			220,1090,1220,2540,2680,755:
				var key := "fv" if ms == 755 else ("oo" if ms in [1090,2540] else "oh")
				_check(is_equal_approx(face.get_blend_shape("viseme_"+key),1.0 if key=="fv" else 0.60), "peak "+key)
				for extra in ["mouthSmileLeft","mouthPucker","mouthFunnel","mouthUpperUpLeft","jawOpen"]:
					_check(face.get_blend_shape(extra)<0.0001, "%d protected %s" % [ms,extra])
			295,1680:
				var jaw := face.get_blend_shape("jawOpen")
				_check(jaw>0.01 and jaw<0.065, "delayed jaw "+str(ms))
			655,915:
				_check(face.get_blend_shape("cheekSquintLeft")>0.07 and face.get_blend_shape("mouthUpperUpRight")>0.03
					and face.get_blend_shape("mouthPucker")>0.008 and face.get_blend_shape("mouthSmileRight")>0.055,
					"cheek, lift, pucker and warmth "+str(ms))
			705:
				_check(face.get_blend_shape("viseme_fv")>0.5 and face.get_blend_shape("viseme_ee")>0.3, "anticipated fv overlap")
			1610,2050:
				_check(face.get_blend_shape("jawOpen")<0.0001 and face.get_blend_shape("browOuterUpLeft")<0.001, "no lag or accent "+str(ms))
		if ms in [655,2280,2990]:
			_check(face.get_blend_shape("browOuterUpLeft")>0.11 and face.get_blend_shape("browInnerUp")>0.06, "accent "+str(ms))
	face.clear_visemes()


func _head_and_blink(rig: Skeleton3D) -> void:
	var sec := SoftSecondary.new()
	var face := FaceExpression.new()
	_check(sec.setup(rig) and face.setup(rig,sec), "secondary setup")
	sec.hair_enabled = false
	sec.breath_enabled = false
	sec.next_blink = 0
	sec._rng.seed = 115
	var head := rig.find_bone("C_Head_a")
	var rest := rig.get_bone_rest(head).basis.get_rotation_quaternion()
	var previous := rest
	var max_step := 0.0
	var blink := 0.0
	var outside := 0.0
	face.play_sentence()
	for tick in range(1,341):
		sec.update(0.01)
		face.update(0.01)
		var q := rig.get_bone_pose_rotation(head)
		max_step = maxf(max_step,previous.angle_to(q))
		previous = q
		if tick in [67,231]:
			_check(absf(sec._speech_offset.y)>0.015 and q.angle_to(rest)>0.014, "tilt "+str(tick))
		if tick in [93,311]:
			_check(sec._speech_offset.x>0.026 and q.angle_to(rest)>0.025, "nod "+str(tick))
		var lid := face.get_blend_shape("eyeBlinkLeft")
		if tick >= 198 and tick < 215:
			blink = maxf(blink,lid)
		elif tick<198 or tick>228:
			outside = maxf(outside,lid)
	print("head peak_step=",max_step," comma_blink=",blink," elsewhere=",outside)
	for i in 40:
		sec.update(0.01)
	_check(max_step<0.006 and previous.angle_to(rest)<0.006 and rig.get_bone_pose_rotation(head).angle_to(rest)<0.001,
		"smooth head return")
	_check(blink>0.75 and blink<0.95 and outside==0, "hold spontaneous blinks and release at comma")
	_check(not sec.speech_active and sec.speech_head==Vector2.ZERO, "end releases secondary")
	face.play_sentence()
	var basis := sec._bone_world_xform("C_Spine_c").basis.orthonormalized()
	var origin := sec._bone_world_xform("C_Neck_a").origin + basis.y * 0.12
	sec.set_gaze_target(origin + basis * Vector3(0.45,0,1))
	var neck := rig.find_bone("C_Neck_a")
	for i in 90:
		rig.reset_bone_pose(neck) # 实际运行时 SoftLoco 先采样颈骨
		sec.update(0.01)
		face.update(0.01)
	var pitch := sec.gaze_neck_pitch * sec.gaze_neck_blend + sec.gaze_head_pitch * sec.gaze_blend
	pitch += sec._speech_offset.x + sec.gaze_eye_pitch * sec.gaze_eye_blend
	_check(sec.gaze_head_yaw>0.06 and sec._speech_offset.x>0.025
		and absf(pitch-sec._fixation.y-sec._aversion.y)<0.01, "eyes compensate nod during gaze")
	sec.set_body_look(0.2,0.1)
	sec.update(0.01)
	_check(sec._speech_offset==Vector2.ZERO, "first person priority")
	face.set_viseme("mbp")
	sec.next_blink = 0
	sec.update(0.01)
	_check(not sec.speech_active and sec.blink_t>=0, "interrupt restores automatic blink")
