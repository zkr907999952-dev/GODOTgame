extends "res://scripts/tests/v0402_check.gd"
## 0.4.59（GB-34）：第一人称头发投影。头发本体仍 cast_shadow OFF；第一人称由只投影副本投影，第三人称副本隐藏。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0459_check.gd

const CharacterLookScript = preload("res://scripts/character_look.gd")


func _hair_state() -> Dictionary:
	var src_n := 0
	var src_off := 0
	var px_n := 0
	var px_on := 0
	for n in player.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not CharacterLookScript.is_hair_mesh(mi):
			continue
		if mi.name.ends_with("_ShadowProxy"):
			px_n += 1
			if mi.visible and mi.is_visible_in_tree() and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and (mi.layers & 1) != 0:
				px_on += 1
		else:
			src_n += 1
			if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				src_off += 1
	return {"src": src_n, "src_off": src_off, "px": px_n, "px_on": px_on}


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	player.call("set_play_mode", 0)
	await _frames(3)
	var tp := _hair_state()
	_ok(int(tp["src"]) >= 1 and int(tp["src_off"]) == int(tp["src"]), "third person: hair mesh itself does not cast (%s)" % str(tp))
	_ok(int(tp["px_on"]) == 0, "third person: no visible hair shadow proxy (%s)" % str(tp))
	player.call("set_first_person", true)
	await _frames(3)
	var fp := _hair_state()
	_ok(bool(player.get("first_person")), "first person on")
	_ok(int(fp["px"]) >= 1 and int(fp["px_on"]) == int(fp["px"]), "first person: hair shadow proxy casts (shadows-only, layer 1) (%s)" % str(fp))
	_ok(int(fp["src_off"]) == int(fp["src"]), "first person: hair mesh itself still cast_shadow OFF (%s)" % str(fp))
	player.call("set_play_mode", 0)
	await _frames(3)
	var tp2 := _hair_state()
	_ok(int(tp2["px_on"]) == 0, "back to third person: hair shadow proxy hidden (%s)" % str(tp2))
	print("v0459_check: fails=", fails)
	quit(1 if fails > 0 else 0)
