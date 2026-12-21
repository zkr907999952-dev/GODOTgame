extends "res://tools/verify_tifa_rig.gd"
## 0.4.116 连读时读取两张网格实际收到的权重，检查口型叠加和下牙、舌头的逐帧位移。


func _initialize() -> void:
	var model := (load("res://scenes/characters/tifa.tscn") as PackedScene).instantiate()
	var face := FaceExpression.new()
	_check(face.setup(model.find_children("*","Skeleton3D",true,false)[0]),"Face setup")
	face.micro_enabled = false
	var head := model.find_child("*Head_0",true,false) as MeshInstance3D
	var mouth := model.find_child("*Mouth_0",true,false) as MeshInstance3D
	var oral := _surface(mouth,_surface(head).rest)
	face.set_expression("smile")
	face.set_upper_lip(1)
	for i in 20:
		face.update(.1)
	for key in ["mouthSmileLeft","mouthSmileRight","mouthFunnel","mouthPucker"]:
		face.set_blend_shape(key,1)
	for id in face.list_visemes():
		face.set_viseme(id)
		var weights := _weights_on_meshes(head,mouth)
		_check(is_equal_approx(weights["viseme_"+id],FaceExpression.VISEME_PEAK[id]),id+" preview")
	face.play_sentence()
	var previous := _pose(oral,_weights_on_meshes(head,mouth))
	var peak := Vector2.ZERO
	for frame in 204:
		face.update(1.0/60)
		var current := _pose(oral,_weights_on_meshes(head,mouth))
		for i in oral.islands.lower.ids:
			peak.x = maxf(peak.x,current[i].distance_to(previous[i]))
		for i in oral.islands.tongue.ids:
			peak.y = maxf(peak.y,current[i].distance_to(previous[i]))
		previous = current
	print("speech peak_step_mm_60fps(lower,tongue)=",peak)
	_check(face.speech_ms<0 and peak.x>.5 and peak.y>.5 and peak.x<3 and peak.y<3,"Speech motion")
	model.free()
	print("v0557_check: fails=",fails)
	quit(int(fails>0))


func _weights_on_meshes(head: MeshInstance3D, mouth: MeshInstance3D) -> Dictionary:
	var weights := {}
	var speech := 0.0
	for i in mouth.get_blend_shape_count():
		var key := String(mouth.mesh.get_blend_shape_name(i))
		var w := mouth.get_blend_shape_value(i)
		_check(is_equal_approx(w,head.get_blend_shape_value(head.find_blend_shape_by_name(key))),"Mesh mismatch "+key)
		weights[key] = w
		if key.begins_with("viseme_"):
			speech += w
	var corners := maxf(weights.mouthSmileLeft,weights.mouthSmileRight)
	var extras: float = corners + weights.mouthFunnel + weights.mouthPucker
	_check(speech+extras<=1.0001 and speech+weights.jawOpen<=1.0001,"Overlapping lip weights")
	if weights.viseme_oh+weights.viseme_oo>=.49:
		_check(extras+weights.mouthUpperUpLeft+weights.mouthUpperUpRight+weights.jawOpen<.0001,"Round lip protection")
	return weights
