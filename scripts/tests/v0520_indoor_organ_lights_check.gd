extends "res://scripts/tests/v0468_check.gd"
## t154u：室外 → 室内脏器在真机上消失、回室外又出现。
## 根因（推断，见 HANDOFF §7 顶部）：Godot 4.7 Mobile 按「每个实例配对的全向 / 聚光灯数 = 0 / 1 / 多」选特化管线；
## 室内吸顶灯 + 台灯（range 7 / 4.2，cull_mask 全层）照到脏器 → 脏器进「多全向灯」管线（循环上限 8，自定义 light() 内联多份，
## 最大的变体）→ 真机驱动编不过 → 脏器不画；室外只有 BellyLight（≤ 1）→ 正常。0.4.70 进内窥镜加第一盏聚光灯是同一类问题。
## 本测试守着：两张地图 × 四种透视状态下，脏器网格①在树里、可见、跟着角色（不是「模型没跟过来」）、
## ②只在 ORGAN_LIGHT_LAYER，③能照到它的全向灯 ≤ 1、聚光灯 = 0；源码里房间 / 枪口 / 尾焰全向灯排除脏器层。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0520_indoor_organ_lights_check.gd

const ORGAN_BIT := 1 << 19


func _organ_meshes(rig: Node) -> Array:
	var out: Array = []
	for n in player.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.has_meta("organ_group"):
			out.append(mi)
	return out


func _lights_hitting(mi: MeshInstance3D, cls: String) -> Array:
	var out: Array = []
	var box := mi.get_aabb()
	var gb: AABB = mi.global_transform * box
	gb = gb.grow(mi.extra_cull_margin)
	for n in root.find_children("*", cls, true, false):
		var l := n as Light3D
		if not l.is_visible_in_tree() or (l.light_cull_mask & mi.layers) == 0:
			continue
		var rng: float = l.get("omni_range") if cls == "OmniLight3D" else float(l.get("spot_range"))
		var p := l.global_position
		var c := p.clamp(gb.position, gb.end)
		if c.distance_to(p) <= rng:
			out.append(String(l.name))
	return out


func _check_map(id: String) -> void:
	await main.call("switch_map", id)
	await _frames(20)
	await _phys(4)
	var rigs: Array = main.call("all_organ_rigs")
	_ok(not rigs.is_empty(), "%s: organ rig exists" % id)
	if rigs.is_empty():
		return
	var rig: Node = rigs[0]
	var meshes := _organ_meshes(rig)
	_ok(meshes.size() >= 5, "%s: organ meshes found (%d)" % [id, meshes.size()])
	for mode in 4:
		main.call("apply_xray_mode", mode)
		await _frames(6)
		var worst_omni := 0
		var worst_spot := 0
		var worst_names := []
		var bad_follow := 0
		var bad_layer := 0
		var bad_vis := 0
		for mi in meshes:
			var m := mi as MeshInstance3D
			if not m.is_inside_tree():
				bad_vis += 1
				continue
			if m.layers != ORGAN_BIT:
				bad_layer += 1
			var gb: AABB = m.global_transform * m.get_aabb()
			if gb.get_center().distance_to(player.global_position + Vector3(0, 1.0, 0)) > 1.5:
				bad_follow += 1
			var om := _lights_hitting(m, "OmniLight3D")
			var sp := _lights_hitting(m, "SpotLight3D")
			if om.size() > worst_omni:
				worst_omni = om.size()
				worst_names = om
			worst_spot = maxi(worst_spot, sp.size())
		_ok(bad_vis == 0, "%s xray=%d: all organ meshes in tree" % [id, mode])
		_ok(bad_layer == 0, "%s xray=%d: organ meshes only on ORGAN_LIGHT_LAYER, no CHAR / base layer (%d bad)" % [id, mode, bad_layer])
		_ok(bad_follow == 0, "%s xray=%d: organ meshes follow the character (%d far)" % [id, mode, bad_follow])
		_ok(worst_omni <= 1, "%s xray=%d: ≤1 omni light pairs with any organ mesh (%d %s)" % [id, mode, worst_omni, str(worst_names)])
		_ok(worst_spot == 0, "%s xray=%d: no spot light pairs with organs" % [id, mode])
	main.call("apply_xray_mode", 0)
	await _frames(4)


func _run() -> void:
	var lr := FileAccess.get_file_as_string("res://scripts/lighting_rig.gd")
	_ok(lr.find("l.light_cull_mask = SKIN_NO_ROOM_LAMP_MASK") >= 0 and lr.find("const SKIN_NO_ROOM_LAMP_MASK := 0xFFFFFFFF & ~ORGAN_LIGHT_LAYER") >= 0, "room omni lamps exclude the organ layer")  # t172u：掩码改名，仍排除脏器层
	_ok(FileAccess.get_file_as_string("res://scripts/weapons/weapon_system.gd").find("flash_light.light_cull_mask = 0xFFFFFFFF & ~(1 << 19)") >= 0, "muzzle flash excludes organ layer")
	_ok(FileAccess.get_file_as_string("res://scripts/vehicles/jet_exhaust.gd").find("light.light_cull_mask = 0xFFFFFFFF & ~(1 << 19)") >= 0, "jet exhaust light excludes organ layer")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	await _phys(4)
	player = main.get_node("Player")
	await _check_map("room")
	await _check_map("city")
	await _check_map("room")
	print("v0520_indoor_organ_lights_check: fails=", fails)
	quit(1 if fails > 0 else 0)
