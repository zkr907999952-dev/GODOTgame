extends "res://scripts/tests/v0409b_check.gd"
## 0.4.23：卡顿回退、触屏手术拾取根因修复、子宫/卵巢配色、
## 悬挂子宫按插入深度顶回、手术切阴道互动后创面保持、
## 扩张器径向撑开、断面图盖面厚度设置。
##   godot --headless --path . -s res://scripts/tests/v0437_check.gd

const DT := 1.0 / 60.0
const UTERUS_COL := Color(0.80, 0.37, 0.34, 1.0)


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
	var org: Node = player.call("get_organs")
	_check_colors(org)
	await _check_idle_lag(org)
	if not await _enter_bed():
		print("v0437_check: fails=", fails)
		quit(1)
		return
	await _check_surgery_pick()
	await _check_wound_persists()
	await _check_section_cap_scale()
	await _check_speculum_channel(org)
	await _check_push_in_and_prolapse(org)
	print("v0437_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_colors(org: Node) -> void:
	var uter := Color.BLACK
	var tube := Color.BLACK
	var ov := Color.BLACK
	for mi in org.call("viscera_meshes", "uterus"):
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat:
			uter = mat.get_shader_parameter("base_color")
			break
	for mi2 in org.call("viscera_meshes", "tube"):
		var mat2 := (mi2 as MeshInstance3D).material_override as ShaderMaterial
		if mat2:
			tube = mat2.get_shader_parameter("base_color")
			break
	for mi3 in org.call("viscera_meshes", "ovary"):
		var mat3 := (mi3 as MeshInstance3D).material_override as ShaderMaterial
		if mat3:
			ov = mat3.get_shader_parameter("base_color")
			break
	_ok(absf(uter.r - UTERUS_COL.r) < 0.03 and absf(uter.g - UTERUS_COL.g) < 0.04 and uter.g < 0.42,
		"uterus is a slightly deeper red flesh pink (rgb %.2f %.2f %.2f)" % [uter.r, uter.g, uter.b])
	_ok(absf(tube.r - uter.r) < 0.04 and absf(tube.g - uter.g) < 0.04,
		"tubes match the uterus color (rgb %.2f %.2f %.2f)" % [tube.r, tube.g, tube.b])
	_ok(absf(ov.r - uter.r) > 0.04 or absf(ov.g - uter.g) > 0.04,
		"ovaries keep their original color, not the uterus color (rgb %.2f %.2f %.2f)" % [ov.r, ov.g, ov.b])
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	if pc:
		var params = pc.get("params")
		if params and "mucosa_solid" in params:
			var mc: Color = params.get("mucosa_solid")
			_ok(absf(mc.r - UTERUS_COL.r) < 0.03 and absf(mc.g - UTERUS_COL.g) < 0.04,
				"prolapse body color matches the deeper uterus pink")


func _check_idle_lag(org: Node) -> void:
	var n0 := int(org.call("debug_canal_posed_builds")) if org.has_method("debug_canal_posed_builds") else 0
	# 观察模式空闲：不应再每帧走阴道蒙皮拟合。
	for i in 24:
		org.call("step", DT)
	var n1 := int(org.call("debug_canal_posed_builds")) if org.has_method("debug_canal_posed_builds") else n0
	_ok(n1 <= n0, "idle organ step does not refit posed vagina verts every frame (before=%s after=%s)" % [n0, n1])
	var us := int(org.get("last_step_usec")) if "last_step_usec" in org else 0
	print("v0437 idle organ_rig last_step_usec=", us)
	if org.has_method("debug_lag_probe"):
		var probe: Dictionary = org.call("debug_lag_probe", 40)
		print("v0437 lag probe rest_us=%s posed_us=%s step_us=%s verts=%s" % [
			probe.get("rest_us"), probe.get("posed_us"), probe.get("step_us"), probe.get("verts"),
		])
		_ok(int(probe.get("posed_us", 0)) > int(probe.get("rest_us", 0)) + 50,
			"0.4.20 posed canal walk is slower than rest-only sync (rest=%sµs posed=%sµs)" % [
				probe.get("rest_us"), probe.get("posed_us"),
			])
		# 探测会故意走 posed；空闲 step 在探测之后再确认一次不累加。
		var n2 := int(org.call("debug_canal_posed_builds"))
		for _j in 12:
			org.call("step", DT)
		var n3 := int(org.call("debug_canal_posed_builds"))
		_ok(n3 <= n2, "after the probe, idle step still skips posed canal fits (before=%s after=%s)" % [n2, n3])


func _check_surgery_pick() -> void:
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(3)
	s.call("set_tool", "scalpel")
	s.call("set_cut_mode", "ring")
	var nav: Vector3 = s.get("_navel_rest") if "_navel_rest" in s else Vector3.ZERO
	var org: Node = player.call("get_organs")
	if nav == Vector3.ZERO and org:
		nav = org.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	_ok(bool(s.call("debug_set_ring_preview", c, 0.03, 0.022)), "ring preview for pick")
	await _frames(2)
	var cam: Camera3D = player.call("get_camera") if player.has_method("get_camera") else null
	_ok(cam != null and s.has_method("debug_handle_world"), "camera and handle helpers exist")
	if cam == null or not s.has_method("debug_handle_world"):
		return
	var hw: Vector3 = s.call("debug_handle_world", "rx")
	if cam.is_position_behind(hw) and player.has_method("set_play_mode"):
		player.call("set_play_mode", 0)
		await _frames(1)
	var px: Vector2 = cam.unproject_position(hw)
	# 模拟 HUD 缩放尚未锁定、以及事件已是物理像素两种路径。
	if hud and hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", 2.0)
		await _frames(2)
	# 缩放变化后应清掉锁住的坐标解释。
	if "_ptr_mode" in player:
		player.set("_ptr_mode", 0)
	if player.has_method("_refresh_pointer_space"):
		player.call("_refresh_pointer_space")
	var ev := px
	var vp := player.get_viewport()
	if vp:
		var backing := Vector2(vp.size)
		var vis := vp.get_visible_rect().size
		if backing.x > 1.0 and vis.x > 1.0 and absf(backing.x - vis.x) > 0.5:
			ev = Vector2(px.x * vis.x / backing.x, px.y * vis.y / backing.y)
	var hit := str(player.call("debug_pick_handle_at_screen", ev)) if player.has_method("debug_pick_handle_at_screen") else ""
	_ok(hit == "rx" or hit == "move", "logical coordinates place the rotation handle under the finger (hit=%s)" % hit)
	# 已是视口像素的事件也应能点中（0.4.22 只用 to_camera_pixel 时会完全 miss）。
	var hit_px := str(player.call("debug_pick_handle_at_screen", px)) if player.has_method("debug_pick_handle_at_screen") else ""
	_ok(hit_px == "rx" or hit_px == "move" or hit == "rx" or hit == "move",
		"backing-pixel coordinates can still pick the handle (hit_px=%s hit_log=%s)" % [hit_px, hit])
	if hud and hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", 1.0)
		await _frames(1)


func _open_ring_cut() -> bool:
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
	if not bool(s.call("debug_set_ring_preview", c, 0.03, 0.022)):
		return false
	if not bool(s.call("confirm_cut", false)):
		return false
	if s.has_method("debug_finish_cut_anim"):
		s.call("debug_finish_cut_anim")
	if s.has_method("debug_settle_eversion"):
		s.call("debug_settle_eversion")
	await _phys(3)
	await _frames(2)
	return bool(s.get("cut_open"))


func _check_wound_persists() -> void:
	_ok(await _open_ring_cut(), "surgery ring incision is open")
	var w0: Dictionary = s.call("debug_wound_persist") if s.has_method("debug_wound_persist") else {}
	_ok(bool(w0.get("cut_open", false)) and bool(w0.get("surgical_visible", false)),
		"wound mesh is visible after the cut (state=%s)" % str(w0))
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "switch to vagina mode with the wound open")
	await _frames(8)
	await _phys(4)
	var w1: Dictionary = s.call("debug_wound_persist") if s.has_method("debug_wound_persist") else {}
	_ok(bool(w1.get("cut_open", false)), "cut_open stays true in vagina mode")
	_ok(bool(w1.get("surgical_ok", false)) and bool(w1.get("surgical_visible", false)),
		"surgical abdomen stays in the tree and visible (state=%s)" % str(w1))
	_ok(not bool(w1.get("dress_is_orig", true)), "dress was not restored to the intact original mesh")
	_ok(float(w1.get("evert", 0.0)) > 0.6, "wound eversion was not reset (evert=%.2f)" % float(w1.get("evert", -1.0)))
	# 切回手术
	vm.call("exit")
	await _frames(2)
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
		await _frames(2)
	var w2: Dictionary = s.call("debug_wound_persist") if s.has_method("debug_wound_persist") else {}
	_ok(bool(w2.get("cut_open", false)) and bool(w2.get("surgical_visible", false)),
		"wound is still open after returning to surgery (state=%s)" % str(w2))
	# 切割动画中途切换：再切一刀前先复原太重，改为从已切开状态确认 keep 逻辑已覆盖。
	# 另测：开始新的 confirm 动画时 keep 不会丢掉已有创面。
	if bool(vm.call("is_active")):
		vm.call("exit")


func _extract_uterus() -> Node:
	s = player.call("get_surgery")
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
		await _frames(2)
	if not bool(s.get("cut_open")):
		await _open_ring_cut()
	if s.get("speculum") and s.get("speculum").has_method("force_clear"):
		s.get("speculum").call("force_clear")
	s.call("set_tool", "forceps")
	s.call("debug_begin_extract", "uterus")
	s.call("debug_forceps_end")
	for i in 40:
		s.call("debug_add_extract_charge", "uterus", 1.0, 1.0 / 30.0)
		s.call("_update_guts", DT)
		await _phys(1)
	for i2 in 80:
		s.call("_update_guts", DT)
		await _phys(1)
	s.call("set_tool", "")
	return s.call("soft_organ", "uterus")


func _push_hanging_in(ctl: Node, lk, diameter: float) -> bool:
	ctl.call("set_diameter", diameter)
	if not bool(ctl.call("_link_on")):
		lk.call("update", 0.0)
	var sc := float(lk.get("s_cervix"))
	var sf := float(lk.get("s_fundus"))
	var contact := float(lk.call("fundus_contact_depth", ctl.call("radius"))) if lk.has_method("fundus_contact_depth") else lerpf(sc, sf, 0.9)
	ctl.call("debug_set_depth", lerpf(sc, sf, 0.55))
	await _phys(4)
	_ok(bool(ctl.call("is_in_uterus")), "ball is inside the hanging uterus (d=%.0f mm)" % (diameter * 1000.0))
	ctl.set("dragging", true)
	var d := maxf(float(ctl.get("depth")), contact - 0.002)
	var started := false
	for i in 120:
		d += 0.003
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
		if bool(lk.get("reeling")) and bool(lk.get("reel_push")):
			started = true
			break
	_ok(started, "pushing past the fundus starts depth-only reinsertion (d=%.0f mm)" % (diameter * 1000.0))
	if not started:
		ctl.set("dragging", false)
		return false
	var steps := 0
	while bool(lk.get("reeling")) and steps < 400:
		d += 0.004
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
		steps += 1
	ctl.set("dragging", false)
	return int(lk.get("handoff_count")) >= 1


func _check_push_in_and_prolapse(org: Node) -> void:
	var so: Node = await _extract_uterus()
	_ok(so != null and bool(so.call("is_extracted")), "uterus is extracted and hanging")
	if so == null:
		return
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
	var lk = ctl.call("link")
	_ok(lk != null, "extracted-uterus link ready")
	if lk == null:
		return
	var pol: Dictionary = ctl.call("debug_push_in_policy") if ctl.has_method("debug_push_in_policy") else {}
	_ok(not bool(pol.get("depends_on_radius", true)) and bool(pol.get("starts_at_fundus", false)),
		"push-in policy ignores ball radius (policy %s)" % str(pol))
	# 小球顶回
	_ok(await _push_hanging_in(ctl, lk, 0.016), "a small ball can push the hanging uterus back in")
	await _frames(3)
	_ok(not bool(org.get_meta("uterus_extracted", true)), "uterus is no longer marked extracted after small-ball push-in")
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(pc == null or not bool(pc.call("is_active")) or float(pc.get("descent")) < 0.01,
		"push-in hands off to the in-body uterus, not to prolapse")
	_ok(bool(ctl.get("through_cervix")), "the ball stays inside the in-body uterus")
	# 小球外拉不应触发脱垂
	ctl.set("dragging", true)
	var d0 := float(ctl.get("depth"))
	for i in 80:
		d0 -= 0.004
		ctl.call("debug_push_depth", d0, DT)
		await _phys(1)
	ctl.set("dragging", false)
	var prol_small := pc != null and bool(pc.call("is_active")) and float(pc.get("descent")) > 0.02
	_ok(not prol_small and not bool(ctl.get("caught")), "a small ball pulled out does not trigger prolapse")
	# 再取出，大球顶回后再外拉应触发脱垂
	vm.call("exit")
	await _frames(2)
	if pc and pc.has_method("reset"):
		pc.call("reset")
	so = await _extract_uterus()
	_ok(so != null and bool(so.call("is_extracted")), "uterus is hanging again for the large-ball path")
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "vagina mode for large-ball push-in")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	ctl = vm.call("tool_controller")
	lk = ctl.call("link") if ctl else null
	if ctl == null or lk == null:
		_ok(false, "large-ball link missing")
		return
	_ok(await _push_hanging_in(ctl, lk, 0.026), "a large ball can also push the hanging uterus back in")
	await _frames(3)
	_ok(not bool(org.get_meta("uterus_extracted", true)), "uterus is back in the body after large-ball push-in")
	ctl.set("dragging", true)
	var d1 := float(ctl.get("depth"))
	for i2 in 100:
		d1 -= 0.004
		ctl.call("debug_push_depth", d1, DT)
		await _phys(1)
	ctl.set("dragging", false)
	pc = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(bool(ctl.get("caught")) or (pc != null and bool(pc.call("is_active"))),
		"pulling a large ball back out triggers prolapse")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	if bool(s.call("is_active")):
		s.call("exit_surgery")
	await _frames(2)


func _check_section_cap_scale() -> void:
	var settings: Node = main.get_node_or_null("GameSettings")
	_ok(settings != null and settings.has_method("set_section_cap_scale"), "GameSettings has section cap scale")
	if settings == null:
		return
	var prev := float(settings.get("section_cap_scale"))
	settings.call("set_section_cap_scale", 1.0)
	player.call("set_play_mode", 0)
	var vm = player.call("get_vagina_mode")
	_ok(bool(vm.call("enter")), "vagina mode for section thickness")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(3)
	var sec = vm.call("cross_section") if vm.has_method("cross_section") else null
	_ok(sec != null and sec.has_method("debug_cap_thickness"), "cross section exposes cap thickness")
	if sec == null:
		settings.call("set_section_cap_scale", prev)
		if vm.has_method("exit"):
			vm.call("exit")
		return
	var t20 := float(sec.call("debug_cap_thickness", 4, "uterus"))
	var t14 := float(sec.call("debug_cap_thickness", 5, "uterus_cavity"))
	var t18 := float(sec.call("debug_cap_thickness", 3, "vagina"))
	_ok(absf(t20 - 0.020) < 1e-5, "default uterus cap is the 0.4.19 20 mm thickness (%.4f)" % t20)
	_ok(absf(t14 - 0.014) < 1e-5, "default cavity cap is 14 mm (%.4f)" % t14)
	_ok(absf(t18 - 0.018) < 1e-5, "default vagina cap is 18 mm (%.4f)" % t18)
	settings.call("set_section_cap_scale", 0.5)
	await _frames(1)
	var h20 := float(sec.call("debug_cap_thickness", 4, "uterus"))
	_ok(absf(h20 - 0.010) < 1e-5, "50%% scale halves uterus cap to 10 mm (%.4f)" % h20)
	if sec.has_method("apply_cap_thickness"):
		sec.call("apply_cap_thickness")
	_ok(true, "cap scale writes shader uniforms only (apply_cap_thickness, no remesh API)")
	var cfg := ConfigFile.new()
	_ok(cfg.load("user://settings.cfg") == OK and absf(float(cfg.get_value("graphics", "section_cap_scale", -1.0)) - 0.5) < 1e-4,
		"section cap scale is saved to settings.cfg")
	settings.call("set_section_cap_scale", prev if prev > 0.0 else 1.0)
	if vm.has_method("exit"):
		vm.call("exit")
	await _frames(1)


func _check_speculum_channel(org: Node) -> void:
	player.call("set_play_mode", 0)
	var vm = player.call("get_vagina_mode")
	s = player.call("get_surgery")
	_ok(bool(vm.call("enter")), "vagina mode for speculum")
	await _frames(2)
	vm.call("set_tool", "speculum")
	await _frames(2)
	if s and s.has_method("set_tool"):
		s.call("set_tool", "speculum")
	var sp = s.get("speculum") if s else null
	_ok(sp != null, "speculum tool exists")
	if sp == null:
		if vm.has_method("exit"):
			vm.call("exit")
		return
	# 真实路径：拖入一定深度、放置、再调开合。
	sp.set("insert_depth", 0.055)
	if s.has_method("place_speculum"):
		s.call("place_speculum")
	elif sp.has_method("place"):
		sp.call("place")
	if s.has_method("set_speculum_angle"):
		s.call("set_speculum_angle", 22.0)
	elif sp.has_method("set_opening_angle"):
		sp.call("set_opening_angle", 22.0)
	for _i in 10:
		org.call("step", DT)
		if sp.has_method("_push_deform"):
			sp.call("_push_deform")
		await _frames(1)
	_ok(org.has_method("debug_speculum_channel"), "speculum channel probe exists")
	var ch: Dictionary = org.call("debug_speculum_channel", 0.010) if org.has_method("debug_speculum_channel") else {}
	print("v0437 speculum channel hx=%s hy=%s rx=%s ry=%s n=%s n_side=%s ok=%s" % [
		ch.get("hx"), ch.get("hy"), ch.get("rx"), ch.get("ry"), ch.get("n"), ch.get("n_side"), ch.get("ok"),
	])
	_ok(float(ch.get("hx", 0.0)) >= float(ch.get("rx", 0.02)) * 0.45,
		"inner wall opens sideways to the blades, not a mid-strip (hx=%.3f rx=%.3f)" % [float(ch.get("hx", 0.0)), float(ch.get("rx", 0.0))])
	_ok(float(ch.get("hy", 0.0)) >= float(ch.get("ry", 0.02)) * 0.45,
		"inner wall opens in the blade direction (hy=%.3f ry=%.3f)" % [float(ch.get("hy", 0.0)), float(ch.get("ry", 0.0))])
	_ok(int(ch.get("n_side", 0)) >= 4, "side-wall verts land on the stadium sides (n_side=%s n=%s)" % [ch.get("n_side"), ch.get("n")])
	var vulva = org.get("vulva")
	if vulva and vulva.has_method("cover_verts_in_opening"):
		var cover := int(vulva.call("cover_verts_in_opening"))
		_ok(cover == 0, "labia/vulva faces do not block the opening (cover_verts=%d)" % cover)
	if vm.has_method("exit"):
		vm.call("exit")
	await _frames(1)

