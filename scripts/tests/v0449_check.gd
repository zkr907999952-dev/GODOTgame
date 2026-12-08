extends "res://scripts/tests/v0452_check.gd"
## GB-28 检查床上球杆插入点对齐阴唇开口：床上球杆工具激活时，休息外口 = 蒙皮后的外口环（阴唇张开处），
## 轴向 / 长度 / 摆角限制不变；工具切走 / 非床场景不改 canal_rest。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0449_check.gd

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	if not await _enter_bed():
		print("v0449_check: fails=", fails)
		quit(1)
		return
	var org: Node = player.call("get_organs")
	var raw: Dictionary = org.call("canal_rest").duplicate(true)
	var frame: Transform3D = org.call("abdomen_frame")
	var raw_open_w: Vector3 = frame * (raw["opening_ab"] as Vector3)
	var ctl: Node = await _enter_ball_rod()
	await _frames(6)
	frame = org.call("abdomen_frame")
	_ok(ctl != null and bool(org.call("rod_pelvis_fix_active")), "ball rod on the exam bed switches the pelvis insertion fix on")
	var mouth: Vector3 = org.call("introitus_posed_world")
	_ok(mouth.is_finite(), "posed labia opening is available (%s)" % str(mouth))
	var old_err := raw_open_w.distance_to(mouth)
	_ok(old_err > 0.015, "premise: the old rest opening was off the labia opening on the bed (%.1f mm)" % (old_err * 1000.0))
	ctl.call("debug_set_depth", 0.0)
	ctl.call("_sync_pose", 0.0)
	var tip: Vector3 = ctl.call("tip_world")
	_ok(tip.distance_to(mouth) < 0.004, "rod pivot / ball at depth 0 sits on the labia opening (%.1f mm off)" % (tip.distance_to(mouth) * 1000.0))
	var piv: Vector3 = ctl.call("_opening_world")
	_ok(piv.distance_to(mouth) < 0.004, "pivot (_opening_world) is the labia opening")
	# 在口外的杆沿 -轴方向、插入后沿轴：深度 0.04 的球心在口内侧，离口距离 = 深度
	ctl.call("debug_set_depth", 0.04)
	ctl.call("_sync_pose", 0.0)
	var tip2: Vector3 = ctl.call("tip_world")
	_ok(absf(tip2.distance_to(mouth) - 0.04) < 0.003, "depth 40 mm is 40 mm from the labia opening (%.1f)" % (tip2.distance_to(mouth) * 1000.0))
	# 宫颈端（os）不动，轴 = 外口 → os：杆仍然打到真正的宫颈 / 子宫
	var rest_now: Dictionary = org.call("canal_rest")
	var os_w: Vector3 = frame * (rest_now["cervix_ab"] as Vector3)
	var os_raw: Vector3 = frame * (raw["cervix_ab"] as Vector3)
	_ok(os_w.distance_to(os_raw) < 1e-5, "cervix (os) end is not moved by the fix")
	var through: Vector3 = mouth + (frame.basis * (rest_now["axis_ab"] as Vector3)).normalized() * float(rest_now["length"])
	_ok(through.distance_to(os_w) < 0.002, "rod axis from the labia opening reaches the os (%.1f mm)" % (through.distance_to(os_w) * 1000.0))
	_ok(absf(float(ctl.call("_canal_length")) - float(rest_now["length"])) < 1e-6, "tool cervix depth follows the corrected canal")
	# 摆角限制不变：向腹 55°、向背 10°、左右 10°
	ctl.call("set_tilt_angles", 2.0, 0.0)
	ctl.call("_sync_pose", 0.0)
	var a_ant := rad_to_deg(float(ctl.call("rod_tilt_angle")))
	ctl.call("set_tilt_angles", -2.0, 0.0)
	ctl.call("_sync_pose", 0.0)
	var a_post := rad_to_deg(float(ctl.call("rod_tilt_angle")))
	ctl.call("set_tilt_angles", 0.0, 2.0)
	ctl.call("_sync_pose", 0.0)
	var a_lat := rad_to_deg(float(ctl.call("rod_tilt_angle")))
	_ok(absf(a_ant - 55.0) < 0.5 and absf(a_post - 10.0) < 0.5 and absf(a_lat - 10.0) < 0.5, "angle limits stay 55 / 10 / 10 deg (%.1f / %.1f / %.1f)" % [a_ant, a_post, a_lat])
	# 球过口后仍落在阴道通道里（离蒙皮中线 < 球半径 + 杆余量）
	ctl.call("set_tilt_angles", 0.0, 0.0)
	ctl.call("debug_set_depth", 0.02)
	ctl.call("_sync_pose", 0.0)
	var cl: PackedVector3Array = org.call("vagina_centerline_world")
	var bd := 1e9
	for q in cl:
		bd = minf(bd, q.distance_to(ctl.call("tip_world")))
	_ok(bd < 0.012, "ball at 20 mm stays inside the vagina canal (%.1f mm from the posed centreline)" % (bd * 1000.0))
	# 换工具：修正关闭，canal_rest 回到原值（扩张器 / 其它工具不受影响）
	var vm: Node = player.call("get_vagina_mode")
	vm.call("set_tool", "speculum")
	await _frames(4)
	_ok(not bool(org.call("rod_pelvis_fix_active")), "switching tool turns the fix off")
	var back: Dictionary = org.call("canal_rest")
	_ok((back["opening_ab"] as Vector3).distance_to(raw["opening_ab"] as Vector3) < 1e-6, "canal_rest is back to the raw rest opening for other tools")
	# 退出阴道模式后再进（球杆）仍对齐
	vm.call("exit")
	await _frames(3)
	_ok(not bool(org.call("rod_pelvis_fix_active")), "fix is off outside the ball-rod tool")
	var ctl2: Node = await _enter_ball_rod()
	await _frames(4)
	ctl2.call("debug_set_depth", 0.0)
	ctl2.call("_sync_pose", 0.0)
	_ok((ctl2.call("tip_world") as Vector3).distance_to(org.call("introitus_posed_world")) < 0.004, "re-entering keeps the pivot on the labia opening")
	# 肛门金属球 / 其它路径不走修正：直接问 canal_rest 在工具关闭时
	vm.call("set_tool", "anal_ball")
	await _frames(3)
	_ok(str(vm.call("current_tool")) == "anal_ball" and not bool(org.call("rod_pelvis_fix_active")), "anus ball tool does not use the fix")
	print("v0449_check: fails=", fails)
	quit(1 if fails > 0 else 0)
