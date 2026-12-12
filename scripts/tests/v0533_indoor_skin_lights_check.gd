extends "res://scripts/tests/v0520_indoor_organ_lights_check.gd"
## t172u / 0.4.79：安卓真机室内开透视皮肤不开孔、看不到内脏（室外正常）。
## 核实：躯干皮肤（skin_xray + next_pass skin_xray_fade，外阴皮瓣同材质，前庭 vulva_soft）在第 1 层 + 补光层 + 贴花层，
## 室内同时配对吸顶灯 + 台灯 2 盏全向灯 → Mobile「多全向灯」特化管线；室外 0 盏。t154u 只让脏器躲开了房间灯。
## 0.4.79：躯干皮肤离开第 1 层（只留补光层 + 贴花层），房间两盏全向灯的 cull_mask 再排除这两层。
## 本测试守着：两张地图 × 往返 × 透视开 / 关：
##   ① 躯干皮肤 / 外阴网格仍被主相机与镜子相机看到，且不在第 1 层；
##   ② 第三人称下配对的全向灯 = 0（室内 = 室外），聚光灯 = 0；第一人称下最多只多 CameraFill（≤ 1）；
##   ③ 分身的躯干皮肤同样；④ 房间灯仍照房间与角色其它网格（第 1 层），没有把房间灯整个关掉。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0533_indoor_skin_lights_check.gd

const SKIN_SHADERS := ["skin_xray.gdshader", "vulva_soft.gdshader"]


func _shader_of(mi: MeshInstance3D) -> String:
	var m := mi.get_active_material(0)
	if m is ShaderMaterial and (m as ShaderMaterial).shader:
		return (m as ShaderMaterial).shader.resource_path.get_file()
	return ""


func _skin_meshes(under: Node) -> Array:
	var out: Array = []
	for n in under.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if _shader_of(mi) in SKIN_SHADERS or String(mi.name) == "SurgicalAbdomen":
			out.append(mi)
	return out


func _check_skins(tag: String, under: Node, cams: Array) -> void:
	var skins := _skin_meshes(under)
	_ok(skins.size() >= 3, "%s: torso skin meshes found (%d)" % [tag, skins.size()])
	var on_base := 0
	var unseen := 0
	var worst := 0
	var worst_names := []
	var spots := 0
	for mi in skins:
		var m := mi as MeshInstance3D
		if (m.layers & 1) != 0:
			on_base += 1
		for c in cams:
			if (int((c as Camera3D).cull_mask) & m.layers) == 0:
				unseen += 1
		var om := _lights_hitting(m, "OmniLight3D")
		if om.size() > worst:
			worst = om.size()
			worst_names = om
		spots += _lights_hitting(m, "SpotLight3D").size()
	_ok(on_base == 0, "%s: torso skin not on layer 1 (%d still)" % [tag, on_base])
	_ok(unseen == 0, "%s: torso skin visible to main / mirror cameras (%d missed)" % [tag, unseen])
	_ok(worst == 0, "%s: 0 omni lights pair with torso skin (%d %s)" % [tag, worst, str(worst_names)])
	_ok(spots == 0, "%s: no spot light pairs with torso skin" % tag)


func _cams() -> Array:
	var out: Array = []
	for c in root.find_children("*", "Camera3D", true, false):
		if String(c.name) in ["Camera3D", "MirrorCamera"]:
			out.append(c)
	return out


func _map(id: String) -> void:
	await main.call("switch_map", id)
	await _frames(20)
	await _phys(4)
	for mode in [2, 0]:
		main.call("apply_xray_mode", mode)
		await _frames(6)
		_check_skins("%s xray=%d" % [id, mode], player, _cams())
	main.call("apply_xray_mode", 0)


func _run() -> void:
	var lr := FileAccess.get_file_as_string("res://scripts/lighting_rig.gd")
	_ok(lr.find("& ~CHAR_LIGHT_LAYER & ~(1 << 14)") >= 0, "room omni mask excludes char fill + skin decal layers")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	await _phys(4)
	player = main.get_node("Player")
	await _map("room")
	await _map("city")
	await _map("room")
	# 房间灯仍照房间与角色其它第 1 层网格
	var lit_other := 0
	for n in root.find_children("*", "OmniLight3D", true, false):
		var l := n as OmniLight3D
		if String(l.name) in ["CeilingLamp", "Lamp"]:
			_ok(l.is_visible_in_tree() and (l.light_cull_mask & 1) != 0 and (l.light_cull_mask & (1 << 19)) == 0, "%s still lights layer 1, not organs" % l.name)
	for n in player.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if (mi.layers & 1) != 0 and not _lights_hitting(mi, "OmniLight3D").is_empty():
			lit_other += 1
	_ok(lit_other > 0, "room lamps still light other character meshes on layer 1 (%d)" % lit_other)
	# 分身
	main.call("spawn_clone", player.global_position + Vector3(1.2, 0, 0))
	await _frames(40)
	var clones: Array = main.call("get_clones")
	_ok(clones.size() >= 1, "clone spawned")
	for c in clones:
		_check_skins("room clone", c as Node, _cams())
	# 第一人称：只有 CameraFill（≤ 1 盏）
	player.call("set_first_person", true)
	await _frames(10)
	var worst_fp := 0
	var names_fp := []
	for mi in _skin_meshes(player):
		var om := _lights_hitting(mi as MeshInstance3D, "OmniLight3D")
		if om.size() > worst_fp:
			worst_fp = om.size()
			names_fp = om
	_ok(worst_fp <= 1 and (names_fp.is_empty() or names_fp == ["CameraFill"]), "room first person: torso skin ≤ 1 omni (CameraFill only) (%d %s)" % [worst_fp, str(names_fp)])
	player.call("set_first_person", false)
	await _frames(6)
	# 手术腹网
	var surgery: Node = player.call("get_surgery") if player.has_method("get_surgery") else null
	if surgery and surgery.has_method("enter_surgery_standing"):
		surgery.call("enter_surgery_standing")
		await _frames(10)
		var sa := player.find_children("SurgicalAbdomen", "MeshInstance3D", true, false)
		_ok(not sa.is_empty(), "SurgicalAbdomen exists")
		for n in sa:
			var m := n as MeshInstance3D
			_ok((m.layers & 1) == 0 and _lights_hitting(m, "OmniLight3D").is_empty(), "SurgicalAbdomen off layer 1, 0 room omni (%d %s)" % [m.layers, str(_lights_hitting(m, "OmniLight3D"))])
	print("v0533_indoor_skin_lights_check: fails=", fails)
	quit(1 if fails > 0 else 0)
