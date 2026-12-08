extends "res://scripts/tests/v0452_check.gd"
## 0.4.43 性能优化自检：头发不投影、球杆空闲跳过、剖面脏标记、检查床预烘焙、无用资源已删。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0453_check.gd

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
	_check_unused_assets_gone()
	_check_hair_no_shadow()
	_check_exam_bed_baked()
	if not await _enter_bed():
		print("v0453_check: fails=", fails)
		quit(1)
		return
	await _check_rod_idle_skip()
	await _check_section_dirty_and_match()
	print("v0453_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_unused_assets_gone() -> void:
	_ok(not FileAccess.file_exists("res://assets/branding/cover.png"), "cover.png removed")
	_ok(not DirAccess.dir_exists_absolute("res://assets/vehicles/exam_bed/pose_refs"), "pose_refs removed")
	_ok(FileAccess.file_exists("res://assets/props/wounds.webp"), "wounds.webp kept")


func _check_hair_no_shadow() -> void:
	var n_hair := 0
	var n_off := 0
	for mi in player.find_children("*", "MeshInstance3D", true, false):
		if not ("_007_" in mi.name or "hair" in mi.name.to_lower()):
			continue
		if mi.name.ends_with("_ShadowProxy"):
			continue
		n_hair += 1
		if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			n_off += 1
	_ok(n_hair >= 1 and n_off == n_hair, "hair meshes cast_shadow OFF (%d/%d)" % [n_off, n_hair])
	# 头/眼仍投影（显示模式）
	var sh: Dictionary = player.call("debug_head_shadow_state")
	_ok(int(sh.get("heads", 0)) >= 2 and int(sh.get("casting", 0)) == int(sh.get("heads", -1)), "non-hair head still casts shadows %s" % str(sh))


func _check_exam_bed_baked() -> void:
	_ok(ResourceLoader.exists("res://assets/vehicles/collision/exam_bed_hulls.res"), "exam_bed_hulls.res present")
	var bed: Node = null
	for n in main.find_children("*", "StaticBody3D", true, false):
		if n is ExamBed or (n.get("KIND") != null and str(n.get("KIND")) == "exam_bed"):
			bed = n
			break
	_ok(bed != null, "default exam bed found")
	if bed == null:
		return
	var hulls := 0
	for c in bed.get_children():
		if c is CollisionShape3D and c.name.begins_with("hull_"):
			hulls += 1
	_ok(hulls >= 10, "exam bed has baked/runtime hulls (%d)" % hulls)


func _check_rod_idle_skip() -> void:
	var pair := await _prepare_rod()
	var ctl: Node = pair[1]
	_ok(ctl != null, "ball rod ready")
	if ctl == null:
		return
	ctl.call("debug_set_depth", -0.03)
	ctl.set("dragging", false)
	await _phys(30)
	var us: Array = []
	for i in 40:
		await _phys(1)
		us.append(int(ctl.get("last_step_usec")))
	us.sort()
	var p50: int = us[us.size() / 2]
	# 空闲跳过开启后，杆 step 应明显低于改前 ~1.5ms；允许本机波动。
	_ok(p50 < 900, "ball rod idle last_step_usec p50=%d us (skip engaged)" % p50)
	# 拖拽时不能跳过
	ctl.set("dragging", true)
	for i in 10:
		ctl.call("apply_desired_depth", -0.02 + 0.001 * i, 0.016)
		await _phys(1)
	var drag_us := int(ctl.get("last_step_usec"))
	_ok(drag_us > 0, "ball rod drag still steps (%d us)" % drag_us)
	ctl.set("dragging", false)
	# 松弛：residual 衰减期间仍在算
	ctl.call("debug_set_depth", 0.05)
	await _phys(2)
	ctl.call("debug_set_depth", -0.03)
	var mid := int(ctl.get("last_step_usec"))
	await _phys(45)
	var late_us: Array = []
	for i in 20:
		await _phys(1)
		late_us.append(int(ctl.get("last_step_usec")))
	late_us.sort()
	_ok(late_us[late_us.size() / 2] <= mid + 50, "after residual settle, step cost does not rise")


func _check_section_dirty_and_match() -> void:
	var pair := await _prepare_rod()
	var ctl: Node = pair[1]
	var org: Node = pair[0]
	_section().call("set_visible_on", true)
	ctl.call("debug_set_depth", -0.02)
	await _frames(20)
	var pip: Array = []
	for i in 30:
		await _frames(1)
		var sec = player.call("get_vagina_mode").call("cross_section")
		pip.append(int(sec.get("last_step_usec")))
	pip.sort()
	var p50: int = pip[pip.size() / 2]
	_ok(p50 < 5000, "section idle last_step_usec p50=%d us (dirty cache)" % p50)
	# 与主视图一致（沿用 v0452 探针）
	await _check_section_matches_main_view()
	_section().call("set_visible_on", false)
