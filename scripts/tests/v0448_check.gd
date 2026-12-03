extends "res://scripts/tests/v0447_check.gd"
## 0.4.34：断面去掉内脏拷贝；完整腹壁被顶起的子宫顶起；触壁按可见宫腔内壁；
## 顶升时球贴宫底；倾斜时球留在宫腔里；内脏挤扭不影响宫体网格。
##   godot --headless --path . -s res://scripts/tests/v0448_check.gd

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
		print("v0448_check: fails=", fails)
		quit(1)
		return
	await _check_section_no_guts_and_perf()
	await _check_contact_gap_and_bulge()
	await _check_tilt_enclosure_and_rigid()
	print("v0448_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _prepare_rod() -> Array:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null and org != null, "ball rod ready")
	if ctl == null:
		return [null, null]
	ctl.call("set_diameter", 0.024)
	return [org, ctl]


func _place(ctl: Node, s: float, ap: float = 0.0, lr: float = 0.0, dt: float = 0.25) -> void:
	# debug_set_depth 会清掉摆角，所以先布置深度再摆杆，再走顶升/变形。
	ctl.call("debug_set_depth", s)
	if absf(ap) > 1e-6 or absf(lr) > 1e-6:
		ctl.call("set_tilt_angles", ap, lr)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", s, dt)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")


func _push(ctl: Node, s: float, frames: int = 4) -> void:
	if ctl.has_method("debug_push_depth"):
		ctl.call("debug_push_depth", s, 0.12)
	else:
		ctl.call("_update_fundus_lift", s, 0.12)
		ctl.call("_sync_pose", 0.0)
		ctl.call("_apply_deform")
	# 连走几帧模拟真实输入。
	for _i in frames:
		if ctl.has_method("apply_desired_depth"):
			ctl.call("apply_desired_depth", s, 0.05)
		ctl.call("_sync_pose", 0.016)
		ctl.call("_apply_deform")


func _check_section_no_guts_and_perf() -> void:
	# 断面是在进入阴道模式后才创建的。
	await _enter_ball_rod()
	var sec := _section()
	_ok(sec != null, "cross section exists")
	if sec == null:
		return
	# 0.4.36：断面其他内脏改为可选（默认开）；这里验证关掉后没有内脏拷贝。
	if sec.has_method("set_show_viscera"):
		sec.call("set_show_viscera", false)
	sec.call("set_visible_on", true)
	if sec.has_method("set_view_mode"):
		sec.call("set_view_mode", "long")
	sec.set("_test_render", true)
	await _frames(8)
	var perf: Dictionary = sec.call("debug_section_perf") if sec.has_method("debug_section_perf") else {}
	var vsb: Dictionary = sec.call("debug_section_vs_main_bulge") if sec.has_method("debug_section_vs_main_bulge") else {}
	var n_gut := int(perf.get("n_gut", vsb.get("n_gut", -1)))
	print("v0448 section copies=%s guts=%s step=%s us" % [
		perf.get("n", vsb.get("n_skin", 0)), n_gut, perf.get("last_step_usec", 0)])
	_ok(n_gut == 0, "section has no viscera copies (n_gut=%s)" % n_gut)
	# 躯体和子宫拷贝还在。
	var n_skin := int(vsb.get("n_skin", 0)) + int(vsb.get("n_fill", 0))
	_ok(n_skin > 0, "section still has body copies")
	sec.call("set_visible_on", false)
	if sec.has_method("set_show_viscera"):
		sec.call("set_show_viscera", true)


func _check_contact_gap_and_bulge() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	# 先突破宫颈、进到宫腔中部并拉直，此时不应顶升。
	_place(ctl, cerv + r * 0.5)
	await _phys(3)
	_push(ctl, cerv + r * 0.5, 6)
	await _phys(2)
	var contact := float(ctl.call("fundus_contact_depth"))
	print("v0448 contact=%.1f cerv=%.1f r=%.1f mid_lift=%.2f depth=%.1f" % [
		contact * 1000.0, cerv * 1000.0, r * 1000.0, float(ctl.call("debug_fundus_lift")) * 1000.0,
		float(ctl.get("depth")) * 1000.0])
	_ok(contact > cerv + 0.012, "visible contact is past the cervix (%.1f vs %.1f mm)" % [
		contact * 1000.0, cerv * 1000.0])
	_ok(float(ctl.call("debug_fundus_lift")) < 0.002, "no lift mid-cavity before the fundus")
	# 离触壁还有一段：仍不顶升。
	var pre_d := (contact + float(ctl.get("depth"))) * 0.5
	if contact - pre_d < 0.004:
		pre_d = contact - 0.006
	_place(ctl, pre_d)
	_push(ctl, pre_d, 4)
	await _phys(2)
	var pre: Dictionary = ctl.call("debug_ball_fundus_gap") if ctl.has_method("debug_ball_fundus_gap") else {}
	var pre_gap := float(pre.get("gap", 99.0))
	var pre_lift := float(ctl.call("debug_fundus_lift"))
	print("v0448 pre-contact gap=%.2f lift=%.2f wall=%.1f tip=%.1f depth=%.1f contact=%.1f" % [
		pre_gap * 1000.0, pre_lift * 1000.0,
		float(pre.get("wall", 0.0)) * 1000.0, float(pre.get("tip_along", 0.0)) * 1000.0,
		float(ctl.get("depth")) * 1000.0, contact * 1000.0])
	_ok(pre_lift < 0.002, "no lift before the visible fundus (lift=%.2f mm)" % (pre_lift * 1000.0))
	_ok(float(ctl.get("depth")) <= contact - 0.003, "ball is still short of contact (depth=%.1f contact=%.1f)" % [
		float(ctl.get("depth")) * 1000.0, contact * 1000.0])
	# 推到触壁：顶升可以开始，球与壁的距离应在 2 mm 内。
	# 0.4.36：宫体此时已完全拉直，按拉直后的可见宫底重量触底点。
	contact = float(ctl.call("fundus_contact_depth"))
	_push(ctl, contact + 0.001, 6)
	await _phys(2)
	var at: Dictionary = ctl.call("debug_ball_fundus_gap")
	var at_gap := float(at.get("gap", 99.0))
	var at_lift := float(ctl.call("debug_fundus_lift"))
	print("v0448 at-contact gap=%.2f lift=%.2f" % [at_gap * 1000.0, at_lift * 1000.0])
	_ok(absf(at_gap) <= 0.002 or at_lift > 1e-4, "lift starts as the ball reaches the visible wall (gap=%.2f mm, lift=%.2f mm)" % [
		at_gap * 1000.0, at_lift * 1000.0])
	# 继续顶升：间隙 ≤ 1 mm，完整腹壁鼓起。
	_push(ctl, contact + 0.055, 8)
	if ctl.has_method("set_tilt_angles"):
		ctl.call("set_tilt_angles", deg_to_rad(55.0), 0.0)
	_push(ctl, contact + 0.055, 6)
	await _phys(3)
	if org.has_method("apply_uterus_belly_from_visible"):
		org.call("apply_uterus_belly_from_visible", 0.0)
	var mid: Dictionary = ctl.call("debug_ball_fundus_gap")
	var mid_gap := float(mid.get("gap", 99.0))
	var lift := float(ctl.call("debug_fundus_lift"))
	print("v0448 during-lift gap=%.2f lift=%.1f inside=%s" % [
		mid_gap * 1000.0, lift * 1000.0, mid.get("inside")])
	_ok(lift > 0.02, "uterus lifts after fundus contact (lift=%.1f mm)" % (lift * 1000.0))
	_ok(absf(mid_gap) <= 0.0012, "ball stays on the visible fundus during lift (gap=%.2f mm)" % (mid_gap * 1000.0))
	var uni: Dictionary = org.call("debug_belly_bulge_uniform") if org.has_method("debug_belly_bulge_uniform") else {}
	var app: Dictionary = org.call("apply_uterus_belly_from_visible", 0.0) if org.has_method("apply_uterus_belly_from_visible") else {}
	var over := maxf(float(uni.get("over", 0.0)), float(app.get("over", 0.0)))
	print("v0448 intact bulge over=%.1f prot=%.1f on=%.1f open=%s" % [
		over * 1000.0, float(app.get("protrude", 0.0)) * 1000.0,
		float(uni.get("on", 0.0)), uni.get("open_wall")])
	_ok(not bool(app.get("open_wall", uni.get("open_wall", true))), "wall is intact for the bulge check")
	_ok(over > 0.006 and float(uni.get("on", 1.0)) > 0.5, "intact wall bulges under the lifted uterus (over=%.1f mm)" % (over * 1000.0))
	# 搅动上限大约减半：快速侧移后位移不超过 9 mm。
	if ctl.has_method("debug_step_lateral"):
		var side := Vector3(0.03, 0, 0)
		ctl.call("debug_step_lateral", side, 0.016)
		ctl.call("_apply_deform")
		var stir: Vector3 = ctl.get("_stir_world") if ctl.get("_stir_world") != null else Vector3.ZERO
		print("v0448 stir=%.2f mm" % (stir.length() * 1000.0))
		_ok(stir.length() <= 0.0095, "viscera stir cap is halved (%.2f mm)" % (stir.length() * 1000.0))


func _check_tilt_enclosure_and_rigid() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var cerv := float(ctl.call("_cervix_depth"))
	_place(ctl, cerv + 0.020)
	_push(ctl, cerv + 0.020, 3)
	var contact := float(ctl.call("fundus_contact_depth"))
	var tilts := [
		[0.0, 0.0],
		[deg_to_rad(20.0), 0.0],
		[deg_to_rad(40.0), 0.0],
		[deg_to_rad(55.0), 0.0],
		[deg_to_rad(55.0), deg_to_rad(10.0)],
		[deg_to_rad(55.0), deg_to_rad(-10.0)],
		[0.0, deg_to_rad(10.0)],
		[0.0, deg_to_rad(-10.0)],
	]
	for rec in tilts:
		var ap := float(rec[0])
		var lr := float(rec[1])
		_place(ctl, contact - 0.004, ap, lr)
		_push(ctl, contact + 0.040, 6)
		if ctl.has_method("set_tilt_angles"):
			ctl.call("set_tilt_angles", ap, lr)
		_push(ctl, contact + 0.040, 4)
		await _phys(1)
		var enc: Dictionary = ctl.call("debug_ball_fundus_gap")
		var gap := float(enc.get("gap", 99.0))
		var inside := bool(enc.get("inside", false))
		var min_d := float(enc.get("min_vert_dist", 0.0))
		var r := float(ctl.call("radius"))
		var st := float(ctl.call("debug_straighten")) if ctl.has_method("debug_straighten") else -1.0
		var rod: Vector3 = ctl.call("rod_axis_world")
		var uax: Vector3 = org.call("debug_visible_uterus_axis_world") if org.has_method("debug_visible_uterus_axis_world") else Vector3.ZERO
		var align := 0.0
		if uax.length_squared() > 1e-8 and rod.length_squared() > 1e-8:
			align = uax.normalized().dot(rod.normalized())
		print("v0448 tilt ap=%.0f lr=%.0f lift=%.1f gap=%.2f inside=%s min_d=%.1f r=%.1f st=%.2f align=%.3f rad=%.1f cav_r=%.1f" % [
			rad_to_deg(ap), rad_to_deg(lr), float(ctl.call("debug_fundus_lift")) * 1000.0,
			gap * 1000.0, inside, min_d * 1000.0, r * 1000.0, st, align,
			float(enc.get("radial", 0.0)) * 1000.0, float(enc.get("cavity_r", 0.0)) * 1000.0])
		_ok(inside, "ball stays inside the visible cavity at ap=%.0f lr=%.0f (gap=%.2f, min=%.1f)" % [
			rad_to_deg(ap), rad_to_deg(lr), gap * 1000.0, min_d * 1000.0])
		_ok(min_d + 1e-4 >= r - 0.002, "wall clearance >= radius at ap=%.0f (min=%.1f r=%.1f)" % [
			rad_to_deg(ap), min_d * 1000.0, r * 1000.0])
		_ok(absf(gap) <= 0.0012, "fundus gap <= 1.2 mm at ap=%.0f (%.2f mm)" % [
			rad_to_deg(ap), gap * 1000.0])
	# 顶升且内脏挤开开启时，宫体材质上的挤扭/跟随/搅动一律为 0。
	if org.has_method("_push_viscera_from_uterus"):
		org.call("_push_viscera_from_uterus")
	if org.has_method("_push_uniforms"):
		org.call("_push_uniforms")
	var df: Dictionary = org.call("debug_uterus_shader_deform") if org.has_method("debug_uterus_shader_deform") else {}
	print("v0448 uterus deform n=%s fist=%.4f follow=%.4f viscera=%.4f stir=%.4f str=%.4f lift=%.4f ball=%.4f ok=%s" % [
		df.get("n", 0), float(df.get("max_fist", 0)), float(df.get("max_follow", 0)),
		float(df.get("max_viscera", 0)), float(df.get("max_stir", 0)),
		float(df.get("max_str", 0)), float(df.get("max_lift", 0)),
		float(df.get("max_ball", 0)), df.get("ok")])
	_ok(int(df.get("n", 0)) > 0 and bool(df.get("ok", false)),
		"lifted uterus materials have viscera/belly/stir uniforms zeroed")
	# 断面宫体拷贝也不走这些位移。
	var sec := _section()
	if sec:
		sec.call("set_visible_on", true)
		sec.set("_test_render", true)
		await _frames(2)
		var sd: Dictionary = org.call("debug_section_uterus_deform") if org.has_method("debug_section_uterus_deform") else {}
		print("v0448 section uterus deform n=%s str=%.4f lift=%.4f ok=%s" % [
			sd.get("n", 0), float(sd.get("max_str", 0)), float(sd.get("max_lift", 0)), sd.get("ok")])
		_ok(bool(sd.get("ok", true)), "section uterus copies have no shader lift/straighten")
		sec.call("set_visible_on", false)
