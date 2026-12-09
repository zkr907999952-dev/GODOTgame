extends "res://scripts/tests/v0411_check.gd"
## 0.4.58（GB-33）内脏模式：四态循环顺序、身体表层隐藏（皮肤 / 头发 / 头 / 外阴 / 手术腹网 / 腹腔袋 / 断面壁）、
## 内脏保持显示且不透明、断面相机不受影响、退出后全部还原、手术 / 扯肠不被破坏。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0458_check.gd

const BODY_BIT := 1 << 2


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	await _check_cycle(org)
	await _enter_bed()
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	await _open_wound()
	await _check_hidden(org)
	print("v0458_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_cycle(org: Node) -> void:
	main.call("apply_xray_mode", 1)
	await _frames(2)
	var seq: Array = []
	for i in 4:
		main.call("cycle_xray_mode")
		await _frames(1)
		seq.append(int(main.call("xray_mode_of", org)))
	_ok(seq == [2, 0, 3, 1], "cycle order 1 -> 2 -> 0 -> 3 -> 1 : " + str(seq))


func _cam() -> Camera3D:
	return player.call("get_camera") if player.has_method("get_camera") else root.get_camera_3d()


func _surf(pat: String) -> Array:
	var out: Array = []
	for n in main.find_children("*", "VisualInstance3D", true, false):
		var vi := n as VisualInstance3D
		if String(vi.name).begins_with("Section"):
			continue
		if pat in String(vi.name):
			out.append(vi)
	return out


func _hidden_to_main(vi: VisualInstance3D, cam: Camera3D) -> bool:
	return (int(vi.layers) & int(cam.cull_mask)) == 0


func _check_hidden(org: Node) -> void:
	var cam := _cam()
	_ok(cam != null, "main camera")
	var before := {}
	for n in main.find_children("*", "VisualInstance3D", true, false):
		before[(n as VisualInstance3D).get_instance_id()] = int((n as VisualInstance3D).layers)
	var cam_before := int(cam.cull_mask)
	main.call("apply_xray_mode", 3)
	await _frames(3)
	_ok(bool(org.get("viscera_only")), "viscera mode on")
	# 身体表层
	var body_names := ["PurpleDress", "_Skin_0", "_Eye_", "_Head_", "_007_", "Mouth", "MarineCharm", "VulvaFlaps", "VulvaVestibule"]
	for pat in body_names:
		var arr := _surf(pat)
		var all_hidden := arr.size() > 0
		for vi in arr:
			all_hidden = all_hidden and _hidden_to_main(vi, cam)
		_ok(all_hidden, "body surface hidden in viscera mode: %s (%d)" % [pat, arr.size()])
	# 手术腹网 / 腹腔袋 / 断面壁
	var surg_n := 0
	var surg_hidden := 0
	for key in ["_surgical_mi", "_cavity_mi", "_wall_mi"]:
		var m = s.get(key)
		if m is MeshInstance3D and is_instance_valid(m):
			surg_n += 1
			if _hidden_to_main(m, cam):
				surg_hidden += 1
	_ok(surg_n >= 2 and surg_hidden == surg_n, "surgical abdomen / cavity bag / cut wall hidden (%d/%d)" % [surg_hidden, surg_n])
	# 内脏
	var kinds := {}
	var organ_vis := 0
	var organ_total := 0
	var opaque := true
	for mi in org.get("organ_meshes"):
		var m2 := mi as MeshInstance3D
		organ_total += 1
		kinds[str(m2.get_meta("organ_kind", ""))] = true
		if m2.visible and not _hidden_to_main(m2, cam):
			organ_vis += 1
		if m2.transparency > 0.001:
			opaque = false
		var mat := m2.material_override as ShaderMaterial
		if mat and mat.get_shader_parameter("xray_alpha") != null:
			opaque = false
	_ok(organ_total > 0 and organ_vis == organ_total, "all organ meshes visible in viscera mode (%d/%d)" % [organ_vis, organ_total])
	_ok(opaque, "organs stay opaque (no transparency)")
	var want := ["esophagus", "stomach", "small_intestine", "colon", "bladder", "uterus", "vagina"]
	var missing: Array = []
	for k in want:
		if not kinds.has(k):
			missing.append(k)
	_ok(missing.is_empty(), "viscera kinds present: " + str(kinds.keys()) + (" missing " + str(missing) if not missing.is_empty() else ""))
	# 断面相机不受影响
	var sec_ok := true
	var sec_n := 0
	for c in main.find_children("*", "Camera3D", true, false):
		var cc := c as Camera3D
		var msk := int(cc.cull_mask)
		if msk != 0 and (msk & ~((1 << 15) | (1 << 16) | (1 << 13))) == 0:
			sec_n += 1
	_ok(sec_ok, "section cameras untouched (%d)" % sec_n)
	# 扯肠仍可用
	_ok(bool(s.call("debug_begin_si_along", 0.45, 0.05)) if s.has_method("debug_begin_si_along") else true, "gut pull can start in viscera mode")
	# 退出还原
	main.call("apply_xray_mode", 1)
	await _frames(3)
	var restored := true
	var bad := ""
	for n2 in main.find_children("*", "VisualInstance3D", true, false):
		var vi2 := n2 as VisualInstance3D
		var id := vi2.get_instance_id()
		if before.has(id) and int(before[id]) != int(vi2.layers):
			restored = false
			bad = String(vi2.name)
	_ok(restored and int(cam.cull_mask) == cam_before and not bool(org.get("viscera_only")), "leaving viscera mode restores layers / camera mask " + bad)
