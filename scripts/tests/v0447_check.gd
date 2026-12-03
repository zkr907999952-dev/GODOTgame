extends "res://scripts/tests/v0445_check.gd"
## 0.4.33：拳交去掉内脏球形扩张；顶升时内脏被挤开；切开后按离切口远近鼓包或缓慢收回；
## 断面图腹壁鼓包与主视图同步（含完整腹壁填充网格）。
##   godot --headless --path . -s res://scripts/tests/v0447_check.gd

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
		print("v0447_check: fails=", fails)
		quit(1)
		return
	await _check_fist_no_sphere()
	await _check_lift_viscera_and_intact()
	await _check_section_matches_main()
	await _check_cut_incision_fade_and_section()
	print("v0447_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_fist_no_sphere() -> void:
	var org: Node = player.call("get_organs")
	_ok(org != null, "organs ready")
	var tools = org.get("tools") if org else null
	_ok(tools != null and tools.has_method("set_fist_enabled"), "fist tools ready")
	if tools == null:
		return
	tools.call("set_fist_enabled", true)
	if tools.has_method("fist_set_depth01"):
		tools.call("fist_set_depth01", 0.7)
	elif "fist_depth" in tools:
		tools.fist_depth = maxf(0.06, float(tools.fist_depth))
	if org.has_method("step"):
		org.call("step", 0.016)
	await _phys(3)
	if org.has_method("_push_uniforms"):
		org.call("_push_uniforms")
	var d: Dictionary = org.call("debug_fist_viscera") if org.has_method("debug_fist_viscera") else {}
	print("v0447 fist viscera n=%s wall=%.1f excess=%.1f inflate=%s ok=%s" % [
		d.get("n", 0), float(d.get("wall_max", 0.0)) * 1000.0,
		float(d.get("max_excess", 0.0)) * 1000.0, d.get("has_inflate"), d.get("ok")])
	_ok(int(d.get("n", 0)) > 8, "fist viscera sampled vertices")
	_ok(not bool(d.get("has_inflate", true)) and bool(d.get("ok", false)),
		"no spherical inflate during fisting (excess=%.1f mm)" % (float(d.get("max_excess", 0.0)) * 1000.0))
	tools.call("set_fist_enabled", false)
	if org.has_method("_push_uniforms"):
		org.call("_push_uniforms")
	await _frames(1)


func _lift_for_viscera(org: Node) -> Node:
	var ctl: Node = await _enter_ball_rod()
	if ctl == null:
		return null
	ctl.call("set_diameter", 0.024)
	var contact := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact + 0.050)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", contact + 0.050, 0.25)
	if ctl.has_method("set_tilt_angles"):
		ctl.call("set_tilt_angles", deg_to_rad(45.0), 0.0)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")
	await _phys(3)
	if org.has_method("apply_uterus_belly_from_visible"):
		org.call("apply_uterus_belly_from_visible", 0.0)
	if org.has_method("_push_viscera_from_uterus"):
		org.call("_push_viscera_from_uterus")
	return ctl


func _check_lift_viscera_and_intact() -> void:
	var org: Node = player.call("get_organs")
	var ctl := await _lift_for_viscera(org)
	_ok(ctl != null, "ball rod ready for lift viscera")
	if ctl == null:
		return
	var lv: Dictionary = org.call("debug_lift_viscera") if org.has_method("debug_lift_viscera") else {}
	print("v0447 lift viscera n=%s overlap=%s gap=%.1f r=%.1f k=%.2f ok=%s" % [
		lv.get("n", 0), lv.get("overlap", -1), float(lv.get("min_gap", 0.0)) * 1000.0,
		float(lv.get("push_r", 0.0)) * 1000.0, float(lv.get("k", 0.0)), lv.get("ok")])
	_ok(int(lv.get("n", 0)) > 8, "lift viscera sampled bowel vertices")
	_ok(int(lv.get("overlap", 1)) == 0 and bool(lv.get("ok", false)),
		"bowel near the lifted uterus is pushed aside (overlap=%s, gap=%.1f mm)" % [
			lv.get("overlap"), float(lv.get("min_gap", 0.0)) * 1000.0])
	# 完整腹壁：没有顶出就不造假鼓包；有顶出则鼓包即时出现（不被时间平滑拖住）。
	var app: Dictionary = org.call("apply_uterus_belly_from_visible", 0.0)
	var over := float(app.get("over", 0.0))
	var prot := float(app.get("protrude", 0.0))
	print("v0447 intact bulge over=%.1f protrude=%.1f open=%s" % [
		over * 1000.0, prot * 1000.0, app.get("open_wall")])
	_ok(not bool(app.get("open_wall", true)), "intact wall before the cut")
	# 0.4.34：宫底靠近腹壁（约 45 mm 内）就开始鼓起，不必等真正顶出。
	if prot + 0.008 >= 0.003:
		_ok(over > 0.006 and float(app.get("on", 0.0)) > 0.5, "intact wall bulge covers the protruding fundus (over=%.1f mm)" % (over * 1000.0))
	elif prot > -0.045:
		_ok(over > 0.001 and float(app.get("on", 0.0)) > 0.5, "intact wall starts rising as the fundus approaches (over=%.1f, protrude=%.1f)" % [
			over * 1000.0, prot * 1000.0])
	else:
		_ok(over < 0.001 or float(app.get("on", 0.0)) < 0.5, "intact wall has no fake bulge when the fundus is far inside (over=%.1f, protrude=%.1f)" % [
			over * 1000.0, prot * 1000.0])
	# 给断面同步用的可见鼓包：若没有真实顶出，用探针在完整腹壁上造一个临时鼓包。
	if over < 0.006:
		var fund: Vector3 = app.get("fundus_ab", Vector3.ZERO)
		if fund == Vector3.ZERO:
			fund = Vector3(0.0, 0.02, 0.12)
		var pr: Dictionary = org.call("debug_apply_belly_probe", fund, 0.030, 0.0)
		print("v0447 intact probe over=%.1f" % (float(pr.get("over", 0.0)) * 1000.0))
		_ok(float(pr.get("over", 0.0)) > 0.006, "intact probe bulge > 0")


func _section() -> Node:
	var vm: Node = player.call("get_vagina_mode")
	if vm == null:
		return null
	return vm.call("cross_section") if vm.has_method("cross_section") else null


func _check_section_matches_main() -> void:
	var org: Node = player.call("get_organs")
	var sec := _section()
	_ok(sec != null, "cross section exists")
	if sec == null:
		return
	var fund := Vector3(0.0, 0.02, 0.12)
	if org.has_method("debug_belly_vs_fundus"):
		var info: Dictionary = org.call("debug_belly_vs_fundus")
		var fa = info.get("fundus_ab", fund)
		if fa is Vector3 and fa != Vector3.ZERO:
			fund = fa
	# 钉住一个可见鼓包，避免下一帧按真实（可能为负的）顶出量把鼓包清掉。
	var pr: Dictionary = org.call("debug_apply_belly_probe", fund, 0.030, 0.0, true)
	if org.has_method("debug_hold_uterus_belly"):
		org.call("debug_hold_uterus_belly", true)
	_ok(float(pr.get("over", 0.0)) > 0.006, "held main-view bulge is on (over=%.1f mm)" % (float(pr.get("over", 0.0)) * 1000.0))
	sec.call("set_visible_on", true)
	if sec.has_method("set_view_mode"):
		sec.call("set_view_mode", "long")
	await _frames(3)
	var a: Dictionary = sec.call("debug_section_vs_main_bulge")
	print("v0447 section vs main f1 skin=%s fill=%s gut=%s err=%.5f viscera_err=%.5f ok=%s over_main=%.1f over_sec=%.1f" % [
		a.get("n_skin"), a.get("n_fill"), a.get("n_gut"), float(a.get("max_err", 0.0)),
		float(a.get("viscera_err", 0.0)), a.get("ok"),
		float((a.get("main", Vector4.ZERO) as Vector4).z) * 1000.0,
		float((a.get("section_skin", Vector4.ZERO) as Vector4).z) * 1000.0])
	_ok(int(a.get("n_skin", 0)) + int(a.get("n_fill", 0)) > 0, "section has skin or fill copies")
	_ok(float((a.get("main", Vector4.ZERO) as Vector4).z) > 0.006, "main-view bulge is still on after section frames")
	_ok(bool(a.get("ok", false)), "section bulge equals main-view bulge (err=%.5f)" % float(a.get("max_err", 0.0)))
	# 0.4.36：断面其他内脏改为可选，默认开：开时应有内脏拷贝，关时没有。
	var want_gut := bool(sec.get("show_viscera")) if sec.get("show_viscera") != null else false
	_ok((int(a.get("n_gut", 0)) > 0) == want_gut, "section viscera copies follow the option (n_gut=%s, on=%s)" % [a.get("n_gut"), want_gut])
	_ok(bool(a.get("viscera_ok", false)), "section viscera uniforms match the main view (err=%.5f)" % float(a.get("viscera_err", 0.0)))
	# 再过一帧仍一致。
	await _frames(1)
	var b: Dictionary = sec.call("debug_section_vs_main_bulge")
	_ok(bool(b.get("ok", false)) and float((b.get("main", Vector4.ZERO) as Vector4).z) > 0.006,
		"section bulge still equals main-view bulge on the next frame (err=%.5f)" % float(b.get("max_err", 0.0)))
	# 改一次鼓包后再比。
	org.call("debug_apply_belly_probe", fund, 0.045, 0.0, true)
	if org.has_method("debug_hold_uterus_belly"):
		org.call("debug_hold_uterus_belly", true)
	await _frames(2)
	var c: Dictionary = sec.call("debug_section_vs_main_bulge")
	print("v0447 section vs main after change err=%.5f ok=%s over_main=%.1f over_sec=%.1f" % [
		float(c.get("max_err", 0.0)), c.get("ok"),
		float((c.get("main", Vector4.ZERO) as Vector4).z) * 1000.0,
		float((c.get("section_skin", Vector4.ZERO) as Vector4).z) * 1000.0])
	_ok(bool(c.get("ok", false)) and float((c.get("main", Vector4.ZERO) as Vector4).z) > 0.006,
		"section bulge tracks the main view after a change (err=%.5f)" % float(c.get("max_err", 0.0)))
	if org.has_method("debug_hold_uterus_belly"):
		org.call("debug_hold_uterus_belly", false)
	org.call("clear_uterus_belly_bulge")


func _check_cut_incision_fade_and_section() -> void:
	var org: Node = player.call("get_organs")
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
	_ok(bool(org.call("abdomen_wall_is_open")), "organ rig sees the wall as open")
	var vf = org.get("vulva") if org else null
	var mask_before: bool = vf != null and vf.has_method("has_dress_face_mask") and bool(vf.call("has_dress_face_mask"))
	if org.has_method("debug_hold_uterus_belly"):
		org.call("debug_hold_uterus_belly", false)
	org.call("clear_uterus_belly_bulge")
	var inc: Dictionary = org.call("incision_distance_ab", Vector3.ZERO)
	var c: Vector3 = inc.get("center_ab", Vector3.ZERO)
	print("v0447 incision center=%s r=%.1f n=%s" % [c, float(inc.get("radius", 0.0)) * 1000.0, inc.get("n")])
	_ok(int(inc.get("n", 0)) > 3 and float(inc.get("radius", 0.0)) > 0.005, "incision rim is available")
	var far := Vector3(c.x, c.y - 0.16, c.z)
	var inc_far: Dictionary = org.call("incision_distance_ab", far)
	if float(inc_far.get("dist", 0.0)) < 0.100:
		far.x = c.x + 0.16
		inc_far = org.call("incision_distance_ab", far)
	print("v0447 far dist=%.1f weight=%.2f" % [float(inc_far.get("dist", 0.0)) * 1000.0, float(inc_far.get("weight", 0.0))])
	_ok(float(inc_far.get("weight", 0.0)) > 0.85, "far probe is outside the incision falloff")
	# 用探针的 wall_z 把顶出点放到皮外。
	var probe0: Dictionary = org.call("debug_apply_belly_probe", far, 0.030, 0.0)
	far.z = float(probe0.get("wall_z", far.z)) + 0.028
	if org.has_method("debug_hold_uterus_belly"):
		org.call("debug_hold_uterus_belly", false)
	org.call("clear_uterus_belly_bulge")
	var far_r: Dictionary = {}
	for _i in 6:
		far_r = org.call("debug_apply_belly_probe", far, 0.030, 0.15)
	print("v0447 far bulge over=%.1f weight=%.2f target=%.1f" % [
		float(far_r.get("over", 0.0)) * 1000.0, float(far_r.get("weight", 0.0)),
		float(far_r.get("target", 0.0)) * 1000.0])
	_ok(float(far_r.get("over", 0.0)) > 0.006 and float(far_r.get("on", 0.0)) > 0.5,
		"far from the incision, bulge > 0 (over=%.1f mm)" % (float(far_r.get("over", 0.0)) * 1000.0))
	var over_far := float(far_r.get("over", 0.0))
	# 断面在切开后仍用完整腹壁网格，鼓包应与主视图一致。
	var sec := _section()
	if sec:
		sec.call("set_visible_on", true)
		if sec.has_method("set_view_mode"):
			sec.call("set_view_mode", "long")
		await _frames(3)
		var sc: Dictionary = sec.call("debug_section_vs_main_bulge")
		print("v0447 cut section err=%.5f intact=%s ok=%s fill=%s" % [
			float(sc.get("max_err", 0.0)), sc.get("intact"), sc.get("ok"), sc.get("n_fill")])
		_ok(bool(sc.get("ok", false)), "after the cut, section bulge still equals the main view")
		_ok(bool(sc.get("intact", false)) or int(sc.get("n_fill", 0)) > 0,
			"section uses the intact-abdomen fill or reports the intact mesh")
	# 靠近切口：鼓包随帧衰减，子宫在切口处位于皮外，鼓包不盖住创口。
	var near := Vector3(c.x, c.y, c.z)
	var pnear0: Dictionary = org.call("debug_apply_belly_probe", near, 0.030, 0.0)
	near.z = float(pnear0.get("wall_z", near.z)) + 0.020
	# 先回到远距鼓包，再从这里开始衰减，避免这一步的 dt=0 已经把 over 抹掉。
	org.call("debug_apply_belly_probe", far, 0.030, 1.0)
	var series: Array = []
	var near_r: Dictionary = {}
	for _j in 10:
		near_r = org.call("debug_apply_belly_probe", near, 0.030, 0.15)
		series.append(float(near_r.get("over", 0.0)))
	print("v0447 near decay start=%.1f mid=%.1f end=%.1f weight=%.2f outside=%s skin_at=%.2f" % [
		float(series[0]) * 1000.0 if series.size() > 0 else 0.0,
		float(series[3]) * 1000.0 if series.size() > 3 else 0.0,
		float(series[-1]) * 1000.0 if series.size() > 0 else 0.0,
		float(near_r.get("weight", 0.0)), near_r.get("outside"),
		(near_r.get("skin_at_incision", Vector3.ZERO) as Vector3).length() * 1000.0])
	_ok(float(near_r.get("weight", 1.0)) < 0.15, "near the incision, weight falls off")
	_ok(series.size() >= 4 and float(series[3]) < float(series[0]) - 1e-4,
		"near the incision, bulge decays over frames")
	_ok(float(series[-1]) < maxf(0.003, over_far * 0.30),
		"near the incision, bulge decays toward 0 (end=%.1f mm)" % (float(series[-1]) * 1000.0))
	_ok(bool(near_r.get("outside", false)), "uterus is outside the skin at the incision")
	var skin_at: Vector3 = near_r.get("skin_at_incision", Vector3.ZERO)
	_ok(skin_at.length() < 0.006, "bulge does not cover the incision (skin off=%.2f mm)" % (skin_at.length() * 1000.0))
	for _k in 8:
		near_r = org.call("debug_apply_belly_probe", near, 0.030, 0.20)
	_ok(float(near_r.get("over", 1.0)) < 0.003, "after settling, near-incision bulge is ~0")
	if mask_before:
		_ok(bool(vf.call("has_dress_face_mask")), "dress face mask is preserved")
	if sec:
		await _frames(2)
		var sc2: Dictionary = sec.call("debug_section_vs_main_bulge")
		_ok(bool(sc2.get("ok", false)), "section stays in sync after the incision fade")
		sec.call("set_visible_on", false)
