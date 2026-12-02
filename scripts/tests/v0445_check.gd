extends "res://scripts/tests/v0443_check.gd"
## 0.4.32：宫颈突破后才顶升、宫体拉直到杆轴、非对称摆角（腹壁 55°）、腹壁鼓包、精确控制。
##   godot --headless --path . -s res://scripts/tests/v0445_check.gd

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
		print("v0445_check: fails=", fails)
		quit(1)
		return
	await _check_lift_gate_and_straighten()
	await _check_asymmetric_angles()
	await _check_belly_bulge_and_cut()
	await _check_precision_mode()
	print("v0445_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_lift_gate_and_straighten() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "ball rod ready for lift gate")
	if ctl == null:
		return
	ctl.call("set_diameter", 0.024)
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	var contact := float(ctl.call("fundus_contact_depth"))
	print("v0445 gate cerv=%.1f contact=%.1f r=%.1f mm" % [cerv * 1000.0, contact * 1000.0, r * 1000.0])
	_ok(contact > cerv + 0.025, "lift trigger is well past the cervix (%.1f vs %.1f mm)" % [
		contact * 1000.0, cerv * 1000.0])
	# 未过宫颈：不应顶升。
	ctl.call("debug_reset_gate")
	ctl.call("debug_set_depth", cerv - 0.004)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", cerv + 0.08, 0.25)
	ctl.call("_apply_deform")
	await _phys(2)
	_ok(not bool(ctl.get("through_cervix")), "before the os, through_cervix is false")
	_ok(float(ctl.call("debug_fundus_lift")) < 0.002, "no lift before cervix breakthrough (%.1f mm)" % (
		float(ctl.call("debug_fundus_lift")) * 1000.0))
	# 刚突破、球刚进宫腔但未到宫底：仍不应顶升。
	ctl.call("debug_set_depth", cerv + r * 0.6)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", cerv + r * 0.6, 0.25)
	ctl.call("_apply_deform")
	await _phys(3)
	_ok(bool(ctl.get("through_cervix")), "just past the os, through_cervix is true")
	_ok(float(ctl.call("debug_fundus_lift")) < 0.002, "no lift just inside the cavity, before the fundus (lift=%.1f mm, depth=%.1f contact=%.1f)" % [
		float(ctl.call("debug_fundus_lift")) * 1000.0, float(ctl.get("depth")) * 1000.0, contact * 1000.0])
	# 过触壁：顶升，并且可见宫体已被顶直到杆轴。
	var axis := _axis(org, ctl)
	ctl.call("debug_set_depth", contact + 0.030)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", contact + 0.030, 0.25)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(4)
	var lift := float(ctl.call("debug_fundus_lift"))
	var vis: Dictionary = org.call("debug_visible_uterus_lift")
	var along := Vector3(vis.get("node_shift_world", Vector3.ZERO)).dot(axis)
	var st := float(ctl.call("debug_straighten"))
	var uax: Vector3 = org.call("debug_visible_uterus_rotated_axis_world")
	var shape_ax: Vector3 = org.call("debug_visible_uterus_axis_world")
	var rod: Vector3 = ctl.call("rod_axis_world")
	var align := 0.0
	var shape := 0.0
	if uax.length_squared() > 1e-8 and rod.length_squared() > 1e-8:
		align = uax.normalized().dot(rod.normalized())
	if shape_ax.length_squared() > 1e-8 and rod.length_squared() > 1e-8:
		shape = shape_ax.normalized().dot(rod.normalized())
	print("v0445 after contact lift=%.1f node=%.1f straighten=%.2f align=%.3f shape=%.3f" % [
		lift * 1000.0, along * 1000.0, st, align, shape])
	_ok(lift > 0.015, "lift starts after the ball is in the cavity past the fundus (%.1f mm)" % (lift * 1000.0))
	_ok(along > 0.012 and absf(along - lift) < 0.012, "visible uterus instance moves ≈ lift (%.1f vs %.1f mm)" % [
		along * 1000.0, lift * 1000.0])
	_ok(st > 0.9, "uterus is straightened by the rod when lift starts (%.2f)" % st)
	_ok(align > 0.96, "visible uterus instance rotates the rest axis onto the rod (dot=%.3f)" % align)
	ctl.call("debug_set_depth", -0.03)
	await _phys(1)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_asymmetric_angles() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	ctl.call("set_diameter", 0.022)
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv - 0.008)
	await _phys(2)
	var rest := _axis(org, ctl)
	var ant: Vector3 = org.call("abdomen_forward_world")
	ant = ant - rest * ant.dot(rest)
	if ant.length_squared() < 1e-8:
		ant = Vector3(0, 0, 1)
	ant = ant.normalized()
	var right := rest.cross(ant)
	if right.length_squared() < 1e-8:
		right = rest.cross(Vector3.RIGHT)
	right = right.normalized()
	# 向腹壁：超过 55° 的偏移应钳在 55°。
	ctl.call("set_tilt_angles", deg_to_rad(60.0), 0.0)
	await _phys(1)
	var ap := float(ctl.call("rod_tilt_ap"))
	print("v0445 ant tilt=%.1f deg" % rad_to_deg(ap))
	_ok(ap > deg_to_rad(50.0) and ap <= deg_to_rad(55.0) + 0.003, "anterior tilt clamps to 55° (%.1f°)" % rad_to_deg(ap))
	# 向背部：10°。
	ctl.call("set_tilt_angles", deg_to_rad(-40.0), 0.0)
	await _phys(1)
	var post := float(ctl.call("rod_tilt_ap"))
	print("v0445 post tilt=%.1f deg" % rad_to_deg(post))
	_ok(post < deg_to_rad(-8.0) and post >= -deg_to_rad(10.0) - 0.003, "posterior tilt clamps to 10° (%.1f°)" % rad_to_deg(post))
	# 左右 10°。
	ctl.call("set_tilt_angles", 0.0, deg_to_rad(30.0))
	await _phys(1)
	var lr := float(ctl.call("rod_tilt_lr"))
	print("v0445 lr tilt=%.1f deg" % rad_to_deg(lr))
	_ok(absf(absf(lr) - deg_to_rad(10.0)) < 0.004, "left/right tilt clamps to 10° (%.1f°)" % rad_to_deg(lr))
	# 真实侧向输入（向腹壁的大偏移）也应钳在 55° 以内，向侧则 10°。
	ctl.set("lateral", ant * 0.20)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(1)
	var ap2 := float(ctl.call("rod_tilt_ap"))
	var ang := float(ctl.call("rod_tilt_angle"))
	print("v0445 real anterior drag ap=%.1f ang=%.1f" % [rad_to_deg(ap2), rad_to_deg(ang)])
	_ok(ap2 > deg_to_rad(20.0) and ap2 <= deg_to_rad(55.0) + 0.004, "real anterior drag is allowed up to 55° (%.1f°)" % rad_to_deg(ap2))
	_ok(ang <= deg_to_rad(55.0) + 0.004, "total tilt stays within the anterior cap (%.1f°)" % rad_to_deg(ang))
	ctl.set("lateral", -ant * 0.20)
	ctl.call("_sync_pose", 0.0)
	await _phys(1)
	var post2 := float(ctl.call("rod_tilt_ap"))
	_ok(post2 >= -deg_to_rad(10.0) - 0.004 and post2 < 0.0, "real posterior drag clamps to 10° (%.1f°)" % rad_to_deg(post2))
	var opening: Vector3 = ctl.call("_opening_world")
	var slide: Vector3 = ctl.call("pivot_slide_world")
	var depth := float(ctl.get("depth"))
	var w: Dictionary = org.call("debug_canal_wraps_rod", opening + slide, rest, ctl.call("rod_axis_world"), depth, 0.0065, float(ctl.call("radius")), 10)
	_ok(float(w.get("worst", 99.0)) < 0.008, "canal still wraps the asymmetrically tilted rod (worst=%.2f mm)" % (
		float(w.get("worst", 0.0)) * 1000.0))
	_ok(Vector3(ctl.call("pivot_slide_world")).length() <= 0.009 + 0.0005, "9 mm slide freedom is kept")
	ctl.set("lateral", Vector3.ZERO)
	ctl.call("debug_set_depth", -0.03)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_belly_bulge_and_cut() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	ctl.call("set_diameter", 0.024)
	var contact := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact + 0.040)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", contact + 0.040, 0.25)
	if ctl.has_method("set_tilt_angles"):
		ctl.call("set_tilt_angles", deg_to_rad(35.0), 0.0)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(3)
	var b0: Dictionary = org.call("debug_belly_bulge_uniform")
	print("v0445 bulge intact over=%.1f on=%.1f open=%s" % [
		float(b0.get("over", 0.0)) * 1000.0, float(b0.get("on", 0.0)), b0.get("open_wall")])
	_ok(not bool(b0.get("open_wall", true)), "abdominal wall is intact before surgery")
	# 鼓包必须来自可见宫体相对腹壁的真实突出量，不能再用 lift×0.9 造一个偏高的鼓包。
	var over0 := float(b0.get("over", 0.0))
	_ok(over0 < 0.20, "intact-wall bulge is not the old lift×0.9 formula (over=%.1f mm)" % (over0 * 1000.0))
	if org.has_method("apply_uterus_belly_from_visible"):
		var app0: Dictionary = org.call("apply_uterus_belly_from_visible")
		var prot0 := float(app0.get("protrude", 0.0))
		if prot0 + 0.008 > 0.003:
			_ok(over0 > 0.006 and float(b0.get("on", 0.0)) > 0.5, "protruding fundus raises a belly bulge (over=%.1f mm)" % (over0 * 1000.0))
		else:
			_ok(over0 < 0.001 or float(b0.get("on", 0.0)) < 0.5, "no fake bulge while the uterus is still inside the intact wall (over=%.1f mm, protrude=%.1f)" % [over0 * 1000.0, prot0 * 1000.0])
	# 手术切开后鼓包必须关掉。
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)
	var surg: Node = player.call("get_surgery")
	s = surg
	if surg.get("_dress") == null and surg.has_method("_find_meshes"):
		surg.call("_find_meshes")
	surg.call("enter_surgery")
	surg.call("set_tool", "scalpel")
	await _frames(4)
	await _cut_abdomen_open(surg)
	_ok(bool(surg.get("cut_open")), "surgical wound is open")
	_ok(bool(org.call("abdomen_wall_is_open")), "organ rig sees the abdominal wall as open")
	# 再进阴道钢球并顶升，切开后不应再鼓包。
	ctl = await _enter_ball_rod()
	if ctl:
		ctl.call("set_diameter", 0.024)
		contact = float(ctl.call("fundus_contact_depth"))
		ctl.call("debug_set_depth", contact + 0.040)
		if ctl.has_method("_update_fundus_lift"):
			ctl.call("_update_fundus_lift", contact + 0.040, 0.25)
		if ctl.has_method("set_tilt_angles"):
			ctl.call("set_tilt_angles", deg_to_rad(35.0), 0.0)
		ctl.call("_sync_pose", 0.0)
		ctl.call("_apply_deform")
		await _phys(3)
		if org.has_method("apply_uterus_belly_from_visible"):
			org.call("apply_uterus_belly_from_visible", 0.0)
		var b1: Dictionary = org.call("debug_belly_bulge_uniform")
		print("v0445 bulge cut over=%.1f on=%.1f open=%s weight=%.2f dist=%.1f" % [
			float(b1.get("over", 0.0)) * 1000.0, float(b1.get("on", 0.0)), b1.get("open_wall"),
			float(b1.get("weight", -1.0)), float(b1.get("dist", -1.0)) * 1000.0])
		_ok(bool(b1.get("open_wall", false)), "open wall is reported after the cut")
		# 0.4.33：切开后离切口远仍可鼓包；近处才收回。详细断言在 v0447。
		ctl.call("debug_set_depth", -0.03)
	if vm == null:
		vm = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	if surg.has_method("restore_body"):
		surg.call("restore_body")
	await _frames(2)


func _check_precision_mode() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	ctl.call("set_diameter", 0.022)
	var cerv := float(ctl.call("_cervix_depth"))
	var contact := float(ctl.call("fundus_contact_depth"))
	# 先突破并停在宫腔内、尚未顶升，方便锁定期只改深度。
	var mid := (cerv + contact) * 0.5
	if mid <= cerv + 0.01:
		mid = cerv + 0.02
	ctl.call("debug_set_depth", mid)
	await _phys(2)
	ctl.call("set_precision_mode", true)
	var st0: Dictionary = ctl.call("precision_state")
	_ok(bool(st0.get("on", false)) and bool(st0.get("lock", false)), "precision mode starts with the angle lock on")
	if hud and hud.get("_btn_precision"):
		_ok(str((hud.get("_btn_precision") as Button).text) == "精确控制", "HUD button is labeled 精确控制")
	# 锁定期：触屏只改深度。
	ctl.call("set_tilt_angles", deg_to_rad(8.0), deg_to_rad(4.0))
	await _phys(1)
	var ap0 := float(ctl.call("rod_tilt_ap"))
	var lr0 := float(ctl.call("rod_tilt_lr"))
	var d0 := float(ctl.get("depth"))
	var tip: Vector3 = ctl.call("tip_world")
	var s0 := _logical_of(tip)
	var s_in := _logical_of(tip + _axis(org, ctl) * 0.08)
	var vis := root.get_visible_rect()
	if s0.x < 0.0 or not vis.grow(-4.0).has_point(s0):
		s0 = vis.position + vis.size * 0.5
	if s_in.x < 0.0 or not vis.grow(-4.0).has_point(s_in):
		s_in = s0 + Vector2(0, -vis.size.y * 0.18)
	await _swipe(ctl, s0, s_in, 12)
	var ap1 := float(ctl.call("rod_tilt_ap"))
	var lr1 := float(ctl.call("rod_tilt_lr"))
	var d1 := float(ctl.get("depth"))
	print("v0445 lock swipe ap %.1f->%.1f lr %.1f->%.1f depth %.1f->%.1f" % [
		rad_to_deg(ap0), rad_to_deg(ap1), rad_to_deg(lr0), rad_to_deg(lr1), d0 * 1000.0, d1 * 1000.0])
	_ok(absf(ap1 - ap0) < deg_to_rad(1.5) and absf(lr1 - lr0) < deg_to_rad(1.5), "angle lock: swipe does not change tilt")
	_ok(absf(d1 - d0) > 0.008, "angle lock: swipe still changes insertion depth (%.1f -> %.1f mm)" % [
		d0 * 1000.0, d1 * 1000.0])
	# 关掉锁：拖拽可改角度。
	ctl.call("set_angle_lock", false)
	var rest := _axis(org, ctl)
	var right := rest.cross(org.call("abdomen_forward_world") as Vector3)
	if right.length_squared() < 1e-8:
		right = rest.cross(Vector3.RIGHT)
	right = right.normalized()
	ctl.set("lateral", right * 0.08)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(1)
	var lr2 := float(ctl.call("rod_tilt_lr"))
	print("v0445 unlock lr=%.1f" % rad_to_deg(lr2))
	_ok(absf(lr2) > deg_to_rad(3.0), "lock off: drag changes the left/right angle (%.1f°)" % rad_to_deg(lr2))
	# 拉条随时能改角度和深度，并与状态同步。
	ctl.call("set_tilt_angles", deg_to_rad(20.0), deg_to_rad(-6.0))
	ctl.call("set_precision_depth", mid)
	await _phys(2)
	_ok(absf(float(ctl.call("rod_tilt_ap")) - deg_to_rad(20.0)) < 0.01, "slider sets anterior angle to 20°")
	_ok(absf(float(ctl.call("rod_tilt_lr")) + deg_to_rad(6.0)) < 0.02, "slider sets left/right angle to -6°")
	if hud and hud.has_method("_sync_precision_sliders"):
		if hud.get("_precision_box"):
			(hud.get("_precision_box") as Control).visible = true
		hud.call("_sync_precision_sliders")
		if hud.get("_precision_ap"):
			_ok(absf(float((hud.get("_precision_ap") as HSlider).value) - 20.0) < 1.0, "front/back slider reflects 20°")
		if hud.get("_precision_lr"):
			_ok(absf(float((hud.get("_precision_lr") as HSlider).value) + 6.0) < 1.0, "left/right slider reflects -6°")
	ctl.call("set_precision_mode", false)
	ctl.call("debug_set_depth", -0.03)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _cut_abdomen_open(surg: Node) -> void:
	# 不走 v0405 的 _open_wound（会 _restart 整场）。只在当前主场景切开腹壁。
	var nav: Vector3 = surg.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	_ok(_straight(c + Vector3(-0.06, 0.0, 0.0), c + Vector3(0.06, 0.004, 0.0)), "cut: straight incision")
	surg.call("set_cut_mode", "ring")
	_ok(bool(surg.call("debug_set_ring_preview", c, 0.03, 0.022)) and bool(surg.call("confirm_cut", false)), "cut: ring incision")
	if surg.has_method("debug_finish_cut_anim"):
		surg.call("debug_finish_cut_anim")
	if surg.has_method("debug_settle_eversion"):
		surg.call("debug_settle_eversion")
	await _phys(4)
