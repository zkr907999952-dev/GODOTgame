extends "res://tools/verify_tifa_rig.gd"
## 0.4.116 用实际预览权重测唇形及碰撞，复用导入后网格的唇缘和三角形分类。


func _initialize() -> void:
	var model := (load("res://scenes/characters/tifa.tscn") as PackedScene).instantiate()
	var face := FaceExpression.new()
	_check(face.setup(model.find_children("*","Skeleton3D",true,false)[0]), "Face setup")
	face.micro_enabled = false
	var head := _surface(model.find_child("*Head_0",true,false))
	var mouth := _surface(model.find_child("*Mouth_0",true,false),head.rest)
	face.set_expression("smile")
	for i in 20:
		face.update(0.1)
	var h := _pose(head,face._applied)
	var m := _pose(mouth,face._applied)
	_exposure(head,mouth,h,m,"runtime_smile")
	_contour(head,h,"runtime_smile")
	_linkage(mouth)
	face.clear_expression()
	for i in 20:
		face.update(0.1)
	var rounded := {}
	for id in face.list_visemes():
		face.set_viseme(id)
		h = _pose(head,face._applied)
		m = _pose(mouth,face._applied)
		if id in ["oh","oo"]:
			rounded[id] = _round_lips(head,mouth,h,m,"viseme_"+id+"_preview")
		_collision(head,mouth,h,m,id)
	_check(rounded.oo.x < rounded.oh.x and rounded.oo.y < rounded.oh.y
		and rounded.oo.z > rounded.oh.z and rounded.oo.w > rounded.oh.w, "Distinct OH and OO")
	# 覆盖所有峰值及其间的 60 fps 采样点，检查附加表情的组合。
	var times := []
	for frame in 204:
		times.append(frame * (1000.0 / 60.0))
	for row in FaceExpression.SPEECH:
		if row[0] not in times:
			times.append(row[0])
	times.sort()
	face.play_sentence()
	for ms in times:
		face.update((ms-face.speech_ms)/1000.0)
		_collision(head,mouth,_pose(head,face._applied),_pose(mouth,face._applied),str(ms)+" ms")
	print("sentence collision samples=",times.size())
	# 待机抿唇峰值与受惊后的嘴角恢复也使用实际合成权重。
	face.clear_expression()
	face.micro_enabled = true
	face.set_expression("idle_micro")
	face._rng.seed = 118
	face.react_hit(1.0)
	for i in 40:
		face.update(0.1)
		if i%4 == 0:
			_collision(head,mouth,_pose(head,face._applied),_pose(mouth,face._applied),"recovery "+str(i))
	model.free()
	print("v0556_check: fails=",fails)
	quit(int(fails>0))
