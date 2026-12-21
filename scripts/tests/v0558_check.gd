extends SceneTree
## 0.4.117 锁定例句节奏、口型缩放比例和唇齿音提颊量。

const OLD_FRAMES := [
	[85,"oo",0.87], [220,"oh",0.98], [330,"ih",0.63], [435,"ee",0.47],
	[545,"ih",0.54], [655,"ee",0.84], [755,"fv",1.0], [915,"aa",0.81],
	[1090,"oo",0.98], [1220,"oh",0.98], [1330,"ih",0.43], [1435,"aa",0.48],
	[1610,"aa",0.85], [1750,"ih",0.62], [1855,"ee",0.42], [1970,"",0.0], [2140,"",0.0],
	[2250,"ee",0.82], [2410,"ih",0.62], [2540,"oo",0.98], [2680,"oh",0.98],
	[2800,"ih",0.67], [2940,"ee",0.77], [3070,"aa",0.84], [3230,"oo",0.69],
]
const RATIOS := {"aa":0.94/0.85, "ee":0.94/0.85, "ih":0.81/0.70, "oh":0.60/0.98, "oo":0.60/0.98}

var fails := 0


func _initialize() -> void:
	var model := (load("res://scenes/characters/tifa.tscn") as PackedScene).instantiate()
	var face := FaceExpression.new()
	if face.setup(model.find_children("*","Skeleton3D",true,false)[0]):
		_check_balance(face)
	else:
		_check(false, "Face setup")
	model.free()
	print("v0558_check: fails=",fails)
	quit(int(fails > 0))


func _check_balance(face: FaceExpression) -> void:
	face.micro_enabled = false
	for id in ["fv","mbp"]:
		face.set_viseme(id)
		var cheek := 0.14 if id == "fv" else 0.11
		_check(is_equal_approx(face.get_blend_shape("cheekSquintLeft"),cheek), id+" preview cheek")
		_check(face.get_blend_shape("mouthUpperUpLeft") == 0, id+" preview lip lift")
	_check(FaceExpression.SPEECH.size() == OLD_FRAMES.size()+2 and FaceExpression.SPEECH[-1][0] == 3390,
		"Sentence frame count and duration")
	face.play_sentence()
	for i in OLD_FRAMES.size():
		var frame: Array = OLD_FRAMES[i]
		var ms: int = frame[0]
		var id: String = frame[1]
		var expected: float = frame[2] * RATIOS.get(id,1.0)
		face.update((ms-face.speech_ms)/1000.0)
		for viseme in face.list_visemes():
			var weight := face.get_blend_shape("viseme_"+viseme)
			_check(absf(weight-(expected if viseme == id else 0.0)) < 0.00006,
				"%d ms %s weight %.6f" % [ms,viseme,weight])
		if id in ["oh","oo","fv"]:
			var cheek: float = {"oh":0.025,"oo":0.020,"fv":0.14}[id]
			_check(absf(face.get_blend_shape("cheekSquintLeft")-expected*cheek) < 0.00006,
				"%d ms %s cheek" % [ms,id])


func _check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL "+message)
