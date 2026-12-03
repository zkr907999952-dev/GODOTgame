extends "res://scripts/tests/v0449_check.gd"
## 0.4.36：附件刚体随宫体；球整个过宫颈、顶到可见宫底才顶升，顶升全程球在可见宫腔里；
## 阴道同帧接住宫颈；插入点可移动开关（默认关）+ 精确平移拉条；断面其他内脏选项；
## 顶升对内脏的挤开减弱、膀胱不受顶升影响。只量渲染状态（实例变换、真实材质 uniform、断面拷贝）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0450_check.gd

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
		print("v0450_check: fails=", fails)
		quit(1)
		return
	await _check_lift_geometry()
	await _check_pivot_toggle()
	await _check_section_viscera_and_perf()
	print("v0450_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _rest_global(org: Node, mi: MeshInstance3D) -> Transform3D:
	var rest: Dictionary = org.get("_lift_rest_xf")
	var par := mi.get_parent() as Node3D
	var l: Transform3D = rest.get(mi.get_instance_id(), mi.transform)
	return par.global_transform * l if par else l


func _delta_xf(org: Node, mi: MeshInstance3D) -> Transform3D:
	return mi.global_transform * _rest_global(org, mi).affine_inverse()


func _xf_diff(a: Transform3D, b: Transform3D, probe: Vector3) -> float:
	# 同一点经两种变换后的距离（含旋转误差）。
	var m := 0.0
	for o in [Vector3.ZERO, Vector3(0.05, 0, 0), Vector3(0, 0.05, 0), Vector3(0, 0, 0.05)]:
		m = maxf(m, (a * (probe + o)).distance_to(b * (probe + o)))
	return m


func _cavity_axis_stats(org: Node, op: Vector3, ax: Vector3) -> Dictionary:
	var cav: MeshInstance3D = org.call("viscera_meshes", "uterus_cavity")[0]
	var pts: PackedVector3Array = org.call("_posed_organ_world", cav, true)
	var cen := Vector3.ZERO
	for q in pts:
		cen += q
	cen /= float(maxi(pts.size(), 1))
	var rc := cen - op
	return {"cen_s": rc.dot(ax), "cen_rho": (rc - ax * rc.dot(ax)).length(), "cen": cen}


func _check_lift_geometry() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	_ok(not bool(ctl.get("pivot_move_enabled")), "insertion point is fixed by default")
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	# 1) 球刚进宫颈一半：不顶升。
	_place(ctl, cerv + r * 0.5)
	_push(ctl, cerv + r * 0.5, 8)
	await _phys(2)
	_ok(float(ctl.call("debug_fundus_lift")) < 1e-4, "no lift while the ball is still in the cervix")
	# 宫体拉直后，可见宫腔质心落在杆轴上，且多帧同输入不乱摆。
	_push(ctl, cerv + r + 0.004, 8)
	await _phys(2)
	var op: Vector3 = ctl.call("_opening_world") + ctl.call("pivot_slide_world")
	var ax: Vector3 = ctl.call("rod_axis_world")
	var st0 := _cavity_axis_stats(org, op, ax)
	var ut: MeshInstance3D = org.call("viscera_meshes", "uterus")[0]
	var xf_a := ut.global_transform
	_push(ctl, cerv + r + 0.004, 4)
	await _frames(3)
	var xf_b := ut.global_transform
	var jitter := _xf_diff(xf_a, xf_b, ut.global_transform.origin)
	print("v0450 straight cavity cen_s=%.1f rho=%.1f mm jitter=%.3f mm" % [float(st0["cen_s"]) * 1000.0, float(st0["cen_rho"]) * 1000.0, jitter * 1000.0])
	_ok(float(st0["cen_rho"]) < 0.004, "straightened visible cavity sits on the rod axis (rho=%.1f mm)" % (float(st0["cen_rho"]) * 1000.0))
	_ok(jitter < 0.0005, "uterus pose is stable frame to frame (%.3f mm)" % (jitter * 1000.0))
	# 2) 触底点 = 球前表面碰到可见宫底（远在宫颈+半径之外）；到之前不顶升。
	var contact := float(ctl.call("fundus_contact_depth"))
	var cav_far := float(st0["cen_s"])
	print("v0450 contact=%.1f cerv=%.1f r=%.1f" % [contact * 1000.0, cerv * 1000.0, r * 1000.0])
	_ok(contact > cerv + r + 0.015, "fundus contact is deep inside the cavity (%.1f > cervix+r+15 = %.1f mm)" % [contact * 1000.0, (cerv + r + 0.015) * 1000.0])
	_ok(contact > cav_far, "contact is beyond the cavity centroid (%.1f vs %.1f mm)" % [contact * 1000.0, cav_far * 1000.0])
	_push(ctl, contact - 0.006, 6)
	await _phys(2)
	var pre: Dictionary = ctl.call("debug_ball_fundus_gap")
	print("v0450 pre-contact lift=%.2f gap=%.2f inside=%s" % [float(ctl.call("debug_fundus_lift")) * 1000.0, float(pre.get("gap", 99)) * 1000.0, pre.get("inside")])
	_ok(float(ctl.call("debug_fundus_lift")) < 1e-4, "no lift 6 mm before the visible fundus")
	_ok(bool(pre.get("inside", false)) and float(pre.get("gap", 0.0)) > 0.003, "ball is inside the cavity and short of the fundus before lift")
	# 3) 顶升：位移 = 超出触底点的深度；球在可见宫腔里贴住宫底，整个过了已顶起的宫颈。
	for extra in [0.010, 0.030, 0.050]:
		var want: float = contact + extra
		_push(ctl, want, 8)
		await _phys(2)
		var lift := float(ctl.call("debug_fundus_lift"))
		var g: Dictionary = ctl.call("debug_ball_fundus_gap")
		var tip: Vector3 = ctl.call("tip_world")
		var lc: Vector3 = org.call("lifted_cervix_world")
		var ax2: Vector3 = ctl.call("rod_axis_world")
		var past := (tip - lc).dot(ax2)
		var c0 := float(g.get("contact0", contact))
		print("v0450 lift want=+%.0f lift=%.1f (exp %.1f) gap=%.2f inside=%s tip-past-cervix=%.1f cen_off=%.1f" % [extra * 1000.0, lift * 1000.0, (want - c0) * 1000.0, float(g.get("gap", 99)) * 1000.0, g.get("inside"), past * 1000.0, float(g.get("center_off", 0)) * 1000.0])
		_ok(absf(lift - (want - c0)) < 0.002, "lift equals depth beyond contact (+%.0f mm: lift %.1f vs %.1f)" % [extra * 1000.0, lift * 1000.0, (want - c0) * 1000.0])
		_ok(bool(g.get("inside", false)), "ball inside the visible cavity during lift (+%.0f mm)" % (extra * 1000.0))
		_ok(absf(float(g.get("gap", 99.0))) <= 0.0015, "ball rests on the fundus during lift (gap %.2f mm)" % (float(g.get("gap", 99.0)) * 1000.0))
		_ok(past > r + 0.010, "ball is fully past the lifted cervix (%.1f mm > r+10)" % (past * 1000.0))
		# 4) 阴道同帧接住宫颈：本帧输入 → flush → 阴道材质的 canal_os_now = 已顶升宫颈。
		ctl.call("apply_desired_depth", want + 0.002, 0.016)
		org.call("flush_uniforms")
		var fr: Transform3D = org.get("_frame")
		var lc_ab: Vector3 = fr.affine_inverse() * (org.call("lifted_cervix_world") as Vector3)
		var vag_err := 99.0
		var vag_on := 0.0
		var vag_k := 0.0
		for vm in org.call("viscera_meshes", "vagina"):
			var vmat := (vm as MeshInstance3D).material_override as ShaderMaterial
			if vmat:
				vag_err = minf(vag_err, (vmat.get_shader_parameter("canal_os_now") as Vector3).distance_to(lc_ab))
				vag_on = float(vmat.get_shader_parameter("canal_stretch_on"))
				vag_k = float(vmat.get_shader_parameter("canal_stretch_k"))
		_ok(vag_err < 0.0002 and vag_on > 0.99 and vag_k > 0.99, "vagina apex is on the lifted cervix in the same frame (%.3f mm)" % (vag_err * 1000.0))
	# 可见宫腔被球撑开后包住球：撑开后的宫腔顶点到球心 ≥ r - 2 mm。
	var tipw: Vector3 = ctl.call("tip_world")
	var frx: Transform3D = org.get("_frame")
	var cavm: MeshInstance3D = org.call("viscera_meshes", "uterus_cavity")[0]
	var cpts: PackedVector3Array = org.call("_posed_organ_world", cavm, true)
	var min_raw := 99.0
	var min_dil := 99.0
	for q in cpts:
		var qab: Vector3 = frx.affine_inverse() * q
		var off: Vector3 = org.call("uterus_ball_offset_at", qab, 0.0)
		var qd: Vector3 = frx * (qab + off)
		min_raw = minf(min_raw, q.distance_to(tipw))
		min_dil = minf(min_dil, qd.distance_to(tipw))
	print("v0450 cavity wall to ball centre raw=%.1f dilated=%.1f r=%.1f mm" % [min_raw * 1000.0, min_dil * 1000.0, r * 1000.0])
	_ok(min_dil >= r - 0.002, "dilated visible cavity wraps the ball (%.1f mm >= r-2)" % (min_dil * 1000.0))
	# 附件：同一实例变换，刚体随宫体；不走通道拉伸/球推/内脏位移。
	var d_ut := _delta_xf(org, ut)
	var adn_n := 0
	var adn_err := 0.0
	for kind in ["tube", "ovary"]:
		for mi in org.call("viscera_meshes", kind):
			adn_n += 1
			adn_err = maxf(adn_err, _xf_diff(_delta_xf(org, mi), d_ut, (mi as MeshInstance3D).global_transform.origin))
	var df: Dictionary = org.call("debug_uterus_shader_deform")
	print("v0450 adnexa n=%d xf_err=%.4f mm not_rigid=%s stretch_k=%s ball=%s uterus_ball=%.1f mm" % [adn_n, adn_err * 1000.0, df.get("adnexa_not_rigid", 0), df.get("adnexa_stretch_k", 0), df.get("max_ball"), float(df.get("uterus_ball", 0.0)) * 1000.0])
	_ok(adn_n > 0 and adn_err < 1e-5, "tubes/ovaries carry exactly the uterus instance transform (%.5f mm)" % (adn_err * 1000.0))
	_ok(int(df.get("adnexa_n", 0)) > 0 and int(df.get("adnexa_not_rigid", 0)) == 0 and float(df.get("adnexa_stretch_k", 1.0)) == 0.0 and float(df.get("max_ball", 1.0)) < 1e-6, "adnexa materials are rigid (no canal stretch / ball push)")
	_ok(float(df.get("uterus_ball", 0.0)) > 0.005, "uterus/cavity materials carry the ball dilation")
	_ok(bool(df.get("ok", false)), "uterus/adnexa materials free of viscera/belly/stir/lift displacement")
	# 8) 内脏：挤开减弱；膀胱完全不受顶升影响；canal_stretch 只给阴道。
	var gut_k := 0.0
	var gut_ax := 0.0
	var bl_n := 0
	var bl_max := 0.0
	var other_stretch := 0.0
	for mi in org.get("organ_meshes"):
		var kind := str((mi as Node).get_meta("organ_kind", ""))
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		if kind != "vagina":
			other_stretch = maxf(other_stretch, absf(float(mat.get_shader_parameter("canal_stretch_k"))))
		var vk = mat.get_shader_parameter("viscera_k")
		var bf = mat.get_shader_parameter("belly_follow")
		var vu = mat.get_shader_parameter("viscera_u")
		if kind == "bladder":
			bl_n += 1
			if vk is Vector3:
				bl_max = maxf(bl_max, (vk as Vector3).length())
			if bf is Vector4:
				bl_max = maxf(bl_max, absf((bf as Vector4).z) + absf((bf as Vector4).w))
			if vu is Vector4:
				bl_max = maxf(bl_max, absf((vu as Vector4).w))
		elif kind == "colon" or kind == "small_intestine":
			if vk is Vector3:
				gut_k = maxf(gut_k, (vk as Vector3).x)
				gut_ax = maxf(gut_ax, (vk as Vector3).y)
	print("v0450 viscera push k=%.2f axial=%.1f mm bladder n=%d max=%.5f other canal_stretch_k=%.1f lift=%.1f" % [gut_k, gut_ax * 1000.0, bl_n, bl_max, other_stretch, float(ctl.call("debug_fundus_lift")) * 1000.0])
	_ok(gut_k > 0.0 and gut_k <= 0.5 + 1e-6 and gut_ax <= 0.004 + 1e-6, "lift push on guts is weakened (k=%.2f axial=%.1f mm)" % [gut_k, gut_ax * 1000.0])
	_ok(bl_n > 0 and bl_max < 1e-6, "bladder gets no lift follow / push")
	_ok(other_stretch == 0.0, "canal stretch only on the vagina")


func _check_pivot_toggle() -> void:
	var pair := await _prepare_rod()
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var cerv := float(ctl.call("_cervix_depth"))
	_place(ctl, cerv * 0.5)
	_push(ctl, cerv * 0.5, 3)
	var rest: Vector3 = ctl.call("_inward_axis_world")
	var side := rest.cross(Vector3.UP).normalized() * 0.02
	ctl.call("set_pivot_move_enabled", false)
	ctl.call("debug_step_lateral", side, 0.016)
	var s_off: Vector3 = ctl.call("pivot_slide_world")
	var tilt_off := float(ctl.call("rod_tilt_angle"))
	ctl.call("set_pivot_move_enabled", true)
	ctl.call("debug_step_lateral", side, 0.016)
	var s_on: Vector3 = ctl.call("pivot_slide_world")
	print("v0450 pivot off slide=%.2f mm tilt=%.1f deg / on slide=%.2f mm" % [s_off.length() * 1000.0, rad_to_deg(tilt_off), s_on.length() * 1000.0])
	_ok(s_off.length() < 1e-7 and tilt_off > deg_to_rad(1.0), "toggle off: only rotates about the opening, no translation")
	_ok(s_on.length() > 0.005 and s_on.length() <= 0.009 + 1e-6, "toggle on: insertion point translates (≤ 9 mm)")
	ctl.call("set_pivot_slide_mm", 5.0, -3.0)
	var mm: Vector2 = ctl.call("pivot_slide_mm")
	_ok(absf(mm.x - 5.0) < 0.05 and absf(mm.y + 3.0) < 0.05, "precision slide sets the insertion point (%.2f, %.2f mm)" % [mm.x, mm.y])
	ctl.call("set_pivot_move_enabled", false)
	ctl.call("set_pivot_slide_mm", 5.0, -3.0)
	_ok((ctl.call("pivot_slide_mm") as Vector2).length() < 1e-6, "precision slide is ignored while the toggle is off")
	# HUD：开关按钮 + 两条平移拉条，关闭时拉条不可调。
	ctl.call("set_precision_mode", true)
	var btn := hud.find_child("PrecisionControlButton", true, false) as Button
	if btn:
		btn.button_pressed = true
		hud.call("_on_precision_toggled")
	await _frames(3)
	var pm := hud.find_child("PivotMoveButton", true, false) as Button
	var sap := hud.find_child("PivotSlideAP", true, false) as HSlider
	var slr := hud.find_child("PivotSlideLR", true, false) as HSlider
	_ok(pm != null and pm.visible and not pm.button_pressed, "HUD has the insertion-point-movable toggle (off)")
	_ok(sap != null and slr != null and not sap.editable and not slr.editable, "precision slide sliders exist and are locked while off")
	if pm and sap:
		pm.button_pressed = true
		hud.call("_on_pivot_move_toggled")
		await _frames(2)
		_ok(bool(ctl.get("pivot_move_enabled")) and sap.editable, "turning the toggle on unlocks the slide sliders")
		sap.value = 4.0
		await _frames(1)
		var mm2: Vector2 = ctl.call("pivot_slide_mm")
		_ok(absf(mm2.x - 4.0) < 0.1, "AP slide slider moves the insertion point (%.2f mm)" % mm2.x)
		pm.button_pressed = false
		hud.call("_on_pivot_move_toggled")
	ctl.call("set_precision_mode", false)
	if btn:
		btn.button_pressed = false
		hud.call("_on_precision_toggled")


func _check_section_viscera_and_perf() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var sec := _section()
	_ok(sec != null, "cross section exists")
	if sec == null:
		return
	_ok(bool(sec.get("show_viscera")), "section shows other viscera by default")
	sec.call("set_visible_on", true)
	await _frames(4)
	var vc: Dictionary = sec.call("debug_viscera_copies")
	print("v0450 section viscera copies=%s" % str(vc))
	_ok(vc.has("small_intestine") and vc.has("colon") and vc.has("bladder"), "section has small intestine / colon / bladder copies")
	var tg := sec.find_child("SectionVisceraToggle", true, false)
	if tg == null and sec.get("_btn_viscera") != null:
		tg = sec.get("_btn_viscera")
	_ok(tg != null and (tg as Button).button_pressed, "section viscera toggle button is on")
	# 不每帧重建：拖动顶升 60 帧，拷贝重建次数不变。
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	_place(ctl, cerv + r + 0.004)
	_push(ctl, cerv + r + 0.004, 8)
	var contact := float(ctl.call("fundus_contact_depth"))
	_push(ctl, contact + 0.03, 8)
	ctl.set("dragging", true)
	await _frames(6)
	var rb0 := int(sec.get("rebuild_count"))
	var lift_ms := await _avg_frame_ms(90, func(i): ctl.call("apply_desired_depth", contact + 0.03 + 0.03 * sin(i * 0.2), 0.016))
	var rb1 := int(sec.get("rebuild_count"))
	print("v0450 lifted drag (section+viscera on) %.1f ms, rebuilds %d" % [lift_ms, rb1 - rb0])
	_ok(rb1 == rb0, "section copies are not rebuilt during drag")
	_ok(lift_ms < 16.0, "lifted drag frame under 16 ms with section viscera (%.1f)" % lift_ms)
	sec.call("set_show_viscera", false)
	await _frames(2)
	_ok((sec.call("debug_viscera_copies") as Dictionary).is_empty(), "turning the option off removes the viscera copies")
	var lift_ms2 := await _avg_frame_ms(90, func(i): ctl.call("apply_desired_depth", contact + 0.03 + 0.03 * sin(i * 0.2), 0.016))
	print("v0450 lifted drag (section, viscera off) %.1f ms" % lift_ms2)
	sec.call("set_show_viscera", true)
	ctl.set("dragging", false)
	sec.call("set_visible_on", false)
