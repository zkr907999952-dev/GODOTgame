## godot --headless --path . -s res://tools/verify_tifa_rig.gd
extends SceneTree

func _initialize() -> void:
	var model := (load("res://scenes/characters/tifa.tscn") as PackedScene).instantiate()
	var speech := ["jawOpen", "mouthClose", "mouthFunnel", "mouthPucker"]
	for vowel in ["aa", "ee", "ih", "oh", "oo", "fv", "mbp"]:
		speech.append("viseme_" + vowel)
	var eyes := ["browInnerUp", "cheekPuff"]
	var feet := []
	for side in ["Left", "Right"]:
		for action in ["Smile", "Frown", "Press", "Stretch", "UpperUp", "LowerDown"]:
			speech.append("mouth" + action + side)
		for action in ["eyeBlink", "eyeSquint", "eyeWide", "eyeLookDown", "eyeLookUp",
				"browDown", "browOuterUp", "cheekSquint"]:
			eyes.append(action + side)
		for action in ["footToeCurl", "footToeSpread", "footToeUp", "footArch"]:
			feet.append(action + side)
	var fails := 0
	for pair in [["Head_0", eyes + speech], ["Mouth_0", speech], ["Skin_0", feet]]:
		var mesh := model.find_child("*" + pair[0], true, false) as MeshInstance3D
		if mesh == null:
			print("Missing ", pair[0])
			fails += 1
			continue
		print(mesh.name, " keys=", mesh.get_blend_shape_count())
		for key in pair[1]:
			if mesh.find_blend_shape_by_name(key) < 0:
				print("Missing ", key)
				fails += 1
	model.free()
	print("verify_tifa_rig: fails=", fails)
	quit(int(fails > 0))
