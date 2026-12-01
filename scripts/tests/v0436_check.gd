extends "res://scripts/tests/v0409b_check.gd"
## 0.4.22：透视恢复、取消扩张器灯、断面加厚、切口点击对准、
## 脱垂宫颈圆滑细缝、脉搏不重建网格、悬挂路径内走、真路径回收交接。
##   godot --headless --path . -s res://scripts/tests/v0436_check.gd

const DT := 1.0 / 60.0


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
		print("v0436_check: fails=", fails)
		quit(1)
		return
	var org: Node = player.call("get_organs")
	await _check_xray_and_light(org)
	await _check_section_caps()
	await _check_handle_pick()
	await _check_cervix_and_pulse(org)
	await _check_hang_and_reel(org)
	print("v0436_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_xray_and_light(org: Node) -> void:
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(3)
	var nav: Vector3 = s.get("_navel_rest") if "_navel_rest" in s else Vector3.ZERO
	if nav == Vector3.ZERO and org:
		nav = org.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	if s.has_method("set_cut_mode"):
		s.call("set_cut_mode", "ring")
	if s.has_method("debug_set_ring_preview"):
		s.call("debug_set_ring_preview", c, 0.03, 0.022)
		s.call("confirm_cut", false)
	if s.has_method("debug_finish_cut_anim"):
		s.call("debug_finish_cut_anim")
	await _phys(3)
	org.call("set_xray_enabled", true)
	org.call("set_xray_amount", 1.0)
	if s.has_method("sync_lining_xray"):
		s.call("sync_lining_xray")
	await _frames(2)
	var skin_xr := float(org.call("debug_skin_xray")) if org.has_method("debug_skin_xray") else -1.0
	_ok(skin_xr > 0.5, "surgery X-ray still reaches the abdomen skin (xray=%.2f)" % skin_xr)
	var lin: Dictionary = s.call("debug_lining_xray") if s.has_method("debug_lining_xray") else {}
	_ok(bool(lin.get("xray_on", false)) and (float(lin.get("mat_xray", 0.0)) > 0.5 or float(lin.get("wall_xray", 0.0)) > 0.5),
		"wound lining follows surgery X-ray (on=%s mat=%.2f wall=%.2f)" % [lin.get("xray_on"), float(lin.get("mat_xray", -1)), float(lin.get("wall_xray", -1))])
	s.call("set_tool", "speculum")
	await _frames(2)
	var light: Dictionary = s.call("debug_canal_light") if s.has_method("debug_canal_light") else {}
	_ok(float(light.get("energy", 9.0)) <= 0.001 and not bool(light.get("visible", true)),
		"speculum canal light is gone (energy=%.2f)" % float(light.get("energy", -1.0)))
	org.call("set_xray_enabled", false)
	if s.has_method("sync_lining_xray"):
		s.call("sync_lining_xray")


func _check_section_caps() -> void:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	if not bool(vm.call("is_active")):
		_ok(bool(vm.call("enter")), "enter vagina mode for section caps")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	var cv: Node = vm.call("cross_section") if vm.has_method("cross_section") else null
	_ok(cv != null and cv.has_method("debug_cap_thickness"), "cross-section view exposes cap thickness")
	if cv and cv.has_method("debug_cap_thickness"):
		var tu := float(cv.call("debug_cap_thickness", 4, "uterus"))
		var tc := float(cv.call("debug_cap_thickness", 5, "uterus_cavity"))
		var tv := float(cv.call("debug_cap_thickness", 3, "vagina"))
		_ok(absf(tu - 0.020) < 0.0005, "uterus cap is back to 20 mm solid fill (%.1f mm)" % (tu * 1000.0))
		_ok(absf(tc - 0.014) < 0.0005, "cavity cap is back to 14 mm (%.1f mm)" % (tc * 1000.0))
		_ok(absf(tv - 0.018) < 0.0005, "vagina cap is back to 18 mm (%.1f mm)" % (tv * 1000.0))
	if cv and cv.has_method("debug_section_metrics"):
		var met: Dictionary = cv.call("debug_section_metrics", "long")
		print("v0436 section metrics path=%s ok=%s uter_wall=%s sil=%s" % [met.get("path"), met.get("ok"), met.get("uter_wall"), met.get("silhouette")])
		if int(met.get("uter_wall", 0)) > 0:
			_ok(int(met.get("uter_wall", 0)) > 80, "longitudinal section has solid uterine wall fill (px=%s)" % met.get("uter_wall"))
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_handle_pick() -> void:
	s = player.call("get_surgery")
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
	await _frames(2)
	var nav: Vector3 = s.get("_navel_rest") if "_navel_rest" in s else Vector3.ZERO
	var org: Node = player.call("get_organs")
	if nav == Vector3.ZERO and org:
		nav = org.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	s.call("set_cut_mode", "ring")
	_ok(bool(s.call("debug_set_ring_preview", c, 0.03, 0.022)), "ring preview for handle pick")
	await _frames(2)
	var cam: Camera3D = player.call("get_camera") if player.has_method("get_camera") else null
	_ok(cam != null, "player camera exists for handle pick")
	if cam == null or not s.has_method("debug_handle_world"):
		return
	var hw: Vector3 = s.call("debug_handle_world", "rx")
	if cam.is_position_behind(hw):
		# 把镜头转到预览附近再测。
		if player.has_method("set_play_mode"):
			player.call("set_play_mode", 0)
		await _frames(1)
	var px: Vector2 = cam.unproject_position(hw)
	# unproject 是视口像素；换算回 to_camera_pixel 的输入。
	var ev := px
	if player.has_method("to_camera_pixel"):
		var conv: Vector2 = player.call("to_camera_pixel", ev)
		# 若需要缩放，用反变换：event * backing/vis = px
		var vp := player.get_viewport()
		if vp:
			var backing := Vector2(vp.size)
			var vis := vp.get_visible_rect().size
			if backing.x > 1.0 and vis.x > 1.0 and absf(backing.x - vis.x) > 0.5:
				ev = Vector2(px.x * vis.x / backing.x, px.y * vis.y / backing.y)
	var hit := str(player.call("debug_pick_handle_at_screen", ev)) if player.has_method("debug_pick_handle_at_screen") else ""
	_ok(hit == "rx" or hit == "move", "visible rotation handle lines up with the click (hit=%s px=%s)" % [hit, px])
	# 仅当逻辑坐标与视口像素不一致时，确认拾取走的是换算后的射线，而不是原始像素。
	var vp2 := player.get_viewport()
	if vp2 and (hit == "rx" or hit == "move"):
		var backing2 := Vector2(vp2.size)
		var vis2 := vp2.get_visible_rect().size
		if backing2.x > 1.0 and vis2.x > 1.0 and absf(backing2.x - vis2.x) > 0.5:
			var ray_ok: Array = player.call("camera_ray", ev)
			var px_ok: Vector2 = player.call("to_camera_pixel", ev)
			var origin_ok: Vector3 = cam.project_ray_origin(px_ok)
			_ok(ray_ok[0].distance_to(origin_ok) < 0.0001, "surgery camera_ray uses to_camera_pixel")


func _check_cervix_and_pulse(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	if not bool(vm.call("is_active")):
		_ok(bool(vm.call("enter")), "enter vagina mode for cervix")
	await _frames(2)
	var pc: Node = org.call("prolapse")
	_ok(pc != null, "prolapse controller exists")
	if pc == null:
		return
	pc.call("set_amount", 0.45)
	await _phys(8)
	var model = pc.get("_model")
	_ok(model != null, "prolapse model exists")
	if model == null:
		return
	var sides := int(model.get("SIDES"))
	_ok(sides >= 20 and sides <= 28, "cervix tessellation is modest (sides=%d)" % sides)
	if model.has_method("os_slit_radii"):
		var sl: Vector2 = model.call("os_slit_radii")
		_ok(sl.y > sl.x * 1.4 and sl.x > 0.0008 and sl.x < 0.0028,
			"os is a small horizontal slit (rx=%.1f ry=%.1f mm)" % [sl.x * 1000.0, sl.y * 1000.0])
	var os: Dictionary = pc.call("debug_os_canal") if pc.has_method("debug_os_canal") else {}
	var r := float(os.get("inner_r", 0.0))
	_ok(bool(os.get("open", false)) and r >= 0.0016 and r <= 0.0042,
		"prolapsed os is a small open slit (inner_r=%.1f mm)" % (r * 1000.0))
	_ok(bool(os.get("inside_ok", false)), "a probe through the os enters the cavity")
	model.set_meta("pulse_lock", true)
	var rebuilds0 := int(model.get("rebuilds"))
	model.call("set_os_pulse", 0.80)
	var r_a := float(model.call("os_inner_radius"))
	model.call("set_os_pulse", 1.24)
	var r_b := float(model.call("os_inner_radius"))
	var rebuilds1 := int(model.get("rebuilds"))
	model.remove_meta("pulse_lock")
	_ok(absf(r_b - r_a) > 0.00012, "os pulses slightly (%.2f -> %.2f mm)" % [r_a * 1000.0, r_b * 1000.0])
	_ok(rebuilds1 == rebuilds0, "os pulse does not rebuild the mesh (rebuilds %d -> %d)" % [rebuilds0, rebuilds1])
	pc.call("set_amount", 0.0)
	await _phys(4)
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_hang_and_reel(org: Node) -> void:
	# 沿用本测已切开的创口；先关掉脱垂、收起扩张器，避免 extract 被挡住。
	var pc0: Node = org.call("prolapse") if org.has_method("prolapse") else null
	if pc0 and pc0.has_method("reset"):
		pc0.call("reset")
	s = player.call("get_surgery")
	var vm0: Node = player.call("get_vagina_mode")
	if vm0 and bool(vm0.call("is_active")):
		vm0.call("exit")
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
		await _frames(3)
	if s.get("speculum") and s.get("speculum").has_method("force_clear"):
		s.get("speculum").call("force_clear")
	s.call("set_tool", "")
	await _frames(1)
	var nav: Vector3 = s.get("_navel_rest") if "_navel_rest" in s else Vector3.ZERO
	if nav == Vector3.ZERO:
		nav = org.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	if not bool(s.get("cut_open")):
		s.call("set_cut_mode", "ring")
		s.call("debug_set_ring_preview", c, 0.03, 0.022)
		s.call("confirm_cut", false)
		if s.has_method("debug_finish_cut_anim"):
			s.call("debug_finish_cut_anim")
		if s.has_method("debug_settle_eversion"):
			s.call("debug_settle_eversion")
		await _phys(4)
	s.call("set_tool", "forceps")
	var began := bool(s.call("debug_begin_extract", "uterus"))
	s.call("debug_forceps_end")
	var so: Node = s.call("soft_organ", "uterus")
	for i in 40:
		s.call("debug_add_extract_charge", "uterus", 1.0, 1.0 / 30.0)
		s.call("_update_guts", DT)
		await _phys(1)
	for i2 in 80:
		s.call("_update_guts", DT)
		await _phys(1)
	s.call("set_tool", "")
	so = s.call("soft_organ", "uterus")
	print("v0436 extract began=%s so=%s extracted=%s cut_open=%s speculum=%s prolapse=%s hint=%s" % [
		began, so != null,
		bool(so.call("is_extracted")) if so else false,
		bool(s.get("cut_open")),
		bool(s.call("is_speculum_present")) if s.has_method("is_speculum_present") else "?",
		bool(pc0.call("is_active")) if pc0 else false,
		s.get("extraction_hint")])
	_ok(so != null and bool(so.call("is_extracted")), "uterus is extracted and hanging")
	if so and so.has_method("debug_hang_path_stats"):
		var st: Dictionary = so.call("debug_hang_path_stats")
		_ok(float(st.get("mid_outward", 9.0)) <= float(st.get("tip_outward", 0.0)) + 0.008,
			"hang tube stays on the inner route (mid=%.1f tip=%.1f mm)" % [
				float(st.get("mid_outward", 0.0)) * 1000.0, float(st.get("tip_outward", 0.0)) * 1000.0])
		_ok(int(st.get("outside_mids", 99)) <= 1, "almost no midpoints sit outside the wound (n=%s)" % st.get("outside_mids", -1))
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "vagina mode with extracted uterus")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	var ctl: Node = vm.call("tool_controller")
	_ok(ctl != null, "ball rod ready")
	if ctl == null:
		return
	ctl.call("set_diameter", 0.026)
	var lk = ctl.call("link")
	_ok(lk != null, "extracted-uterus link ready")
	# 0.4.23：把球放到体外宫腔里，再往宫底以里顶，按插入深度顶回体内。
	if ctl.has_method("debug_set_depth") and lk:
		if not bool(ctl.call("_link_on")):
			lk.call("update", 0.0)
		var sc := float(lk.get("s_cervix"))
		var sf := float(lk.get("s_fundus"))
		ctl.call("debug_set_depth", lerpf(sc, sf, 0.55))
		await _phys(4)
	_ok(bool(ctl.call("is_in_uterus")), "large ball is inside the hanging uterus")
	ctl.set("dragging", true)
	var d := float(ctl.get("depth"))
	var contact := float(lk.call("fundus_contact_depth", ctl.call("radius"))) if lk.has_method("fundus_contact_depth") else d
	d = maxf(d, contact - 0.002)
	var started := false
	for i3 in 120:
		d += 0.003
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
		if bool(lk.get("reeling")):
			started = true
			break
	_ok(started, "pushing past the fundus starts reinsertion of the hanging uterus")
	if not started:
		ctl.set("dragging", false)
		return
	var steps := 0
	while bool(lk.get("reeling")) and steps < 400:
		d += 0.004
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
		steps += 1
	ctl.set("dragging", false)
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(int(lk.get("handoff_count")) >= 1, "push-in hands off to the in-body uterus (handoff=%s)" % lk.get("handoff_count"))
	_ok(not bool(org.get_meta("uterus_extracted", true)), "uterus is no longer marked extracted")
	# 回到体内后再外拉大球，才应触发脱垂。
	ctl.set("dragging", true)
	var d2 := float(ctl.get("depth"))
	for i4 in 100:
		d2 -= 0.004
		ctl.call("debug_push_depth", d2, DT)
		await _phys(1)
	ctl.set("dragging", false)
	_ok(bool(ctl.get("caught")) or (pc != null and bool(pc.call("is_active"))),
		"pulling the large ball back out triggers prolapse")
	if pc:
		var ax: Vector3 = ctl.call("_axis_world")
		var tgt: Vector3 = ctl.call("tip_world")
		for i4 in 70:
			tgt -= ax * 0.002
			ctl.call("drive_caught_to", tgt)
			await _phys(1)
		_ok(float(pc.get("descent")) > 0.03, "further pull continues as normal prolapse (descent %.1f cm)" % (float(pc.get("descent")) * 100.0))
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	if bool(s.call("is_active")):
		s.call("exit_surgery")
	await _frames(2)
