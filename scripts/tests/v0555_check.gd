extends SceneTree
## 0.4.114 低帧率与高刷下的例句时间轴、握拳局部轴。

var fails := 0


func _initialize() -> void:
	var model := (load("res://scenes/characters/tifa.tscn") as PackedScene).instantiate()
	var rig: Skeleton3D = model.find_children("*","Skeleton3D",true,false)[0]
	var face := FaceExpression.new()
	if not face.setup(rig):
		fails += 1
	else:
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
	model.free()
	print("v0555_check: fails=",fails)
	quit(int(fails > 0))
