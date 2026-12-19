extends "res://tools/verify_tifa_rig.gd"
## 0.4.115 用实际预览权重测唇形及碰撞，复用导入后网格的唇缘和三角形分类。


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
	# 中间 8 mm 的上门齿平均露出至少 3 mm，下门齿应被下唇或上门齿遮住。
	var exposure := 0.0
	for i in 8:
		var x := i - 3.5
		var bottom := _margin(h,head.lower,x,-1)
		var upper := _margin(m,mouth.upper,x,1)
		exposure += maxf(0,_margin(h,head.upper,x,1)-maxf(bottom,upper)) / 8
		var teeth := minf(upper,_margin(m,mouth.lower,x,-1))
		_check(teeth <= bottom + 0.01, "Lower teeth exposed at %s" % x)
	_check(exposure>=3.0 and is_finite(exposure), "Upper teeth exposed mm="+str(exposure))
	face.clear_expression()
	for i in 20:
		face.update(0.1)
	for id in face.list_visemes():
		face.set_viseme(id)
		h = _pose(head,face._applied)
		m = _pose(mouth,face._applied)
		if id in ["oh","oo"]:
			_aperture(head,h,"viseme_"+id+"_preview")
		_collision(head,mouth,h,m,id)
	face.play_sentence()
	# 取过渡中点和峰值，覆盖附加的下颌、嘴角和上唇形变。
	for ms in [295,655,705,755,835,1000,1155,1680,2280,2475,3005,3150]:
		face.update((ms-face.speech_ms)/1000.0)
		_collision(head,mouth,_pose(head,face._applied),_pose(mouth,face._applied),str(ms)+" ms")
	model.free()
	print("v0556_check: fails=",fails)
	quit(int(fails>0))


func _collision(head: Dictionary, mouth: Dictionary, h: PackedVector3Array, m: PackedVector3Array, label: String) -> void:
	_check(_hits(h,head.top,h,head.bottom)==0, "Lip collision "+label)
	_check(_hits(h,head.triangles,m,mouth.triangles)==0, "Teeth collision "+label)
