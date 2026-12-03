extends "res://scripts/tests/v0443_check.gd"
## 0.4.32：顶升时阴道跟上宫颈、鼓包贴宫底、宫体刚体、钢球留在宫腔内、平移时阴道包杆。
##   godot --headless --path . -s res://scripts/tests/v0446_check.gd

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
		print("v0446_check: fails=", fails)
		quit(1)
		return
	await _check_vagina_follows_cervix_and_rigid()
	await _check_bulge_matches_fundus()
	await _check_wrap_at_slide_and_tilt()
	print("v0446_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _lift_past_contact(ctl: Node, extra: float = 0.050) -> float:
	ctl.call("set_diameter", 0.024)
	var contact := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact + extra)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", contact + extra, 0.25)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	return contact


func _check_vagina_follows_cervix_and_rigid() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "ball rod ready")
	if ctl == null:
		return
	var contact := _lift_past_contact(ctl, 0.050)
	if ctl.has_method("set_tilt_angles"):
		ctl.call("set_tilt_angles", deg_to_rad(30.0), 0.0)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(4)
	var lift := float(ctl.call("debug_fundus_lift"))
	print("v0446 lift=%.1f contact=%.1f" % [lift * 1000.0, contact * 1000.0])
	_ok(lift > 0.020, "lift is active for vagina/cavity checks (%.1f mm)" % (lift * 1000.0))
	var gap: Dictionary = org.call("debug_vagina_cervix_gap")
	print("v0446 vagina-cervix gap=%.1f open_move=%.1f stretch=%.2f n=%s" % [
		float(gap.get("gap", 99.0)) * 1000.0,
		float(gap.get("open_move", 0.0)) * 1000.0,
		float(gap.get("stretch_on", 0.0)),
		gap.get("n")])
	# 0.4.37：顶端连接改走 canal_link（不再占用 canal_stretch）；顶端与宫颈的距离按「相对静止」量（模型本身差约 2 cm）。
	_ok(float(gap.get("link_on", 0.0)) > 0.5, "vagina material has the apex-cervix link on during lift")
	_ok(float(gap.get("rel_dev", 99.0)) <= 0.003, "vaginal top stays on the lifted cervix (dev=%.1f mm, rest gap %.1f)" % [
		float(gap.get("rel_dev", 99.0)) * 1000.0, float(gap.get("rest_gap", 0.0)) * 1000.0])
	_ok(float(gap.get("open_move", 99.0)) <= 0.008, "vaginal opening barely moves while the canal stretches (%.1f mm)" % (
		float(gap.get("open_move", 0.0)) * 1000.0))
	var rig: Dictionary = org.call("debug_uterus_instance_rigid")
	print("v0446 rigid shear=%.4f scale_ratio=%.4f ok=%s" % [
		float(rig.get("max_shear", 1.0)), float(rig.get("scale_ratio", 9.0)), rig.get("ok")])
	_ok(bool(rig.get("ok", false)) and float(rig.get("max_shear", 1.0)) < 0.02, "visible uterus instance has no shear (%.4f)" % float(rig.get("max_shear", 1.0)))
	_ok(absf(float(rig.get("scale_ratio", 9.0)) - 1.0) < 0.04, "visible uterus scale ratio is about 1 (%.3f)" % float(rig.get("scale_ratio", 9.0)))
	# 钢球留在已顶起的宫腔内。
	var enc: Dictionary = org.call("debug_ball_in_lifted_cavity", ctl.call("tip_world"), float(ctl.call("radius")), ctl.call("_opening_world") + ctl.call("pivot_slide_world"), ctl.call("rod_axis_world"))
	print("v0446 ball tip=%.1f wall=%.1f clr=%.1f ok=%s" % [
		float(enc.get("tip_s", 0.0)) * 1000.0,
		float(enc.get("wall_s", 0.0)) * 1000.0,
		float(enc.get("clearance", 0.0)) * 1000.0,
		enc.get("ok")])
	_ok(bool(enc.get("ok", false)), "ball stays inside the lifted cavity (tip=%.1f wall=%.1f clr=%.1f mm)" % [
		float(enc.get("tip_s", 0.0)) * 1000.0, float(enc.get("wall_s", 0.0)) * 1000.0, float(enc.get("clearance", 0.0)) * 1000.0])
	var sec: Dictionary = org.call("debug_section_uterus_deform")
	print("v0446 section uter_str=%.3f fundus_lift=%.3f n=%s ok=%s" % [
		float(sec.get("max_str", -1.0)), float(sec.get("max_lift", -1.0)), sec.get("n"), sec.get("ok")])
	if int(sec.get("n", 0)) > 0:
		_ok(bool(sec.get("ok", false)), "section uterus copies have no extra shader stretch/lift")
	# 腹壁 55° 上限。
	ctl.call("set_tilt_angles", deg_to_rad(70.0), 0.0)
	await _phys(1)
	var ap := float(ctl.call("rod_tilt_ap"))
	print("v0446 ant tilt=%.1f deg" % rad_to_deg(ap))
	_ok(ap > deg_to_rad(50.0) and ap <= deg_to_rad(55.0) + 0.003, "anterior tilt clamps to 55° (%.1f°)" % rad_to_deg(ap))
	if hud and hud.get("_precision_ap"):
		_ok(is_equal_approx(float((hud.get("_precision_ap") as HSlider).max_value), 55.0), "precision slider max is 55°")
	ctl.call("debug_set_depth", -0.03)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_bulge_matches_fundus() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	_lift_past_contact(ctl, 0.140)
	ctl.call("set_tilt_angles", deg_to_rad(55.0), 0.0)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(4)
	var contact2 := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact2 + 0.140)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", contact2 + 0.140, 0.25)
	ctl.call("set_tilt_angles", deg_to_rad(55.0), 0.0)
	ctl.call("_apply_deform")
	await _phys(2)
	print("v0446 bulge lift=%.1f" % (float(ctl.call("debug_fundus_lift")) * 1000.0))
	var app: Dictionary = org.call("apply_uterus_belly_from_visible")
	print("v0446 belly apply over=%.1f protrude=%.1f fund=%s" % [
		float(app.get("over", 0.0)) * 1000.0,
		float(app.get("protrude", 0.0)) * 1000.0,
		app.get("fundus_ab")])
	var b: Dictionary = org.call("debug_belly_vs_fundus")
	print("v0446 bulge xy_err=%.1f z_err=%.1f max_out=%.1f over=%.1f fund=%s" % [
		float(b.get("xy_err", 99.0)) * 1000.0,
		float(b.get("z_err", 99.0)) * 1000.0,
		float(b.get("max_outside", 99.0)) * 1000.0,
		float(b.get("over", 0.0)) * 1000.0,
		b.get("fundus_ab")])
	_ok(not bool(b.get("open_wall", true)), "abdominal wall is intact for bulge match")
	var prot := float(app.get("protrude", 0.0))
	var over := float(b.get("over", 0.0))
	# 旧公式用 lift×0.9，顶升 148 mm 时会鼓出约 130 mm，峰值远高于还在皮内的宫底。
	_ok(over < 0.25, "bulge is not the old lift×0.9 formula (over=%.1f mm, lift=%.1f, protrude=%.1f)" % [
		over * 1000.0, float(ctl.call("debug_fundus_lift")) * 1000.0, prot * 1000.0])
	if prot + 0.008 > 0.003:
		_ok(over > 0.006 and float(b.get("on", 0.0)) > 0.5, "protruding fundus raises a matching belly bulge (over=%.1f mm, protrude=%.1f)" % [
			over * 1000.0, prot * 1000.0])
		_ok(float(b.get("xy_err", 99.0)) < 0.025, "bulge peak is near the fundus in the belly plane (%.1f mm)" % (
			float(b.get("xy_err", 99.0)) * 1000.0))
	else:
		_ok(over < 0.001 or float(b.get("on", 0.0)) < 0.5, "no fake belly bulge while the uterus is still inside (over=%.1f mm, protrude=%.1f)" % [
			over * 1000.0, prot * 1000.0])
	_ok(float(b.get("max_outside", 99.0)) < 0.006, "uterus surface stays inside the displaced skin (outside=%.1f mm)" % (
		float(b.get("max_outside", 99.0)) * 1000.0))
	ctl.call("debug_set_depth", -0.03)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_wrap_at_slide_and_tilt() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return
	ctl.call("set_diameter", 0.022)
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", maxf(cerv + 0.02, 0.06))
	await _phys(1)
	# 先放满 9 mm 平移，再设摆角。set_tilt_angles 会保留已有 _pivot_slide，不要再改 lateral，
	# 否则 _sync_pose 会清掉 _tilts_from_input，把 55° 吃回平移剩余量。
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
	ctl.set("_pivot_slide", right * 0.009)
	ctl.call("set_tilt_angles", deg_to_rad(55.0), deg_to_rad(10.0))
	await _phys(2)
	var slide: Vector3 = ctl.call("pivot_slide_world")
	var opening: Vector3 = ctl.call("_opening_world")
	var depth := float(ctl.get("depth"))
	var ap := float(ctl.call("rod_tilt_ap"))
	var lr := float(ctl.call("rod_tilt_lr"))
	print("v0446 wrap slide=%.1f ap=%.1f lr=%.1f depth=%.1f" % [
		slide.length() * 1000.0, rad_to_deg(ap), rad_to_deg(lr), depth * 1000.0])
	_ok(slide.length() > 0.004, "pivot slide is in use (%.1f mm)" % (slide.length() * 1000.0))
	var w: Dictionary = org.call("debug_canal_wraps_rod", opening + slide, rest, ctl.call("rod_axis_world"), depth, 0.0065, float(ctl.call("radius")), 12)
	print("v0446 wrap worst=%.2f open_err=%.2f lat=%.2f" % [
		float(w.get("worst", 99.0)) * 1000.0,
		float(w.get("open_err", 0.0)) * 1000.0,
		float(w.get("lat", 0.0)) * 1000.0])
	_ok(float(w.get("worst", 99.0)) < 0.008, "vagina wraps the rod at max slide plus tilt (worst=%.2f mm)" % (
		float(w.get("worst", 0.0)) * 1000.0))
	_ok(float(w.get("open_err", 99.0)) < 0.006, "introitus follows the 9 mm slide (open_err=%.2f mm)" % (
		float(w.get("open_err", 0.0)) * 1000.0))
	ctl.set("lateral", Vector3.ZERO)
	ctl.call("debug_set_depth", -0.03)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)
