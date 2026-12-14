extends "res://scripts/tests/v0540_endoscope_spray_fx_check.gd"
## t206u 内窥镜电击 / 钻孔：
##   1) 公式：伤害随电压单调增、范围随液体量增大、蠕动系数（低血量 / 电击增强）；
##   2) 实机：UI 电压拉条改 EndoscopeMode.shock_voltage，高电压伤害更大；同电压灌液后影响段数 / 半径更大；
##   3) 痉挛 + 蠕动增强：电击后 spasm / shock_boost / peri_amp / peri_speed 上升，gut_spasm uniform 写入，随时间衰减并清零；
##   4) 低血量段蠕动幅度 / 速度更大；
##   5) 钻孔：按住 2.9 s 不穿孔（有伤害、hp ≥ 穿孔阈值），满 3 s 穿孔（孔位记在 extra.perf_s）；中途松开清零；
##   6) 特效节点：放电 / 激光 / 热点在探头相机下、PROBE_FX_LAYER、默认隐藏，触发显示、结束 / 关机隐藏；无新 SpotLight3D、organ 着色器预算。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0546_endoscope_shock_drill_check.gd
const GPS := preload("res://scripts/organs/gut_physics.gd")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_check_formulas()
	_check_src2()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	var gp = org.call("gut_physics")
	_ok(gp != null and bool(gp.ok), "gut physics bound")
	if gp != null and bool(gp.ok):
		await _check_shock_drill(org, gp)
	print("v0546_endoscope_shock_drill_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_formulas() -> void:
	var d1 := GPS.shock_damage(40.0)
	var d2 := GPS.shock_damage(150.0)
	var d3 := GPS.shock_damage(300.0)
	_ok(d1 < d2 and d2 < d3, "damage grows with voltage (%.1f < %.1f < %.1f)" % [d1, d2, d3])
	var r0 := GPS.shock_range_m(100.0, 0.0)
	var r1 := GPS.shock_range_m(100.0, 100.0)
	var r2 := GPS.shock_range_m(100.0, 200.0)
	_ok(r0 < r1 and r1 < r2 and r2 > r0 * 3.5, "range grows with fluid (%.3f < %.3f < %.3f m)" % [r0, r1, r2])
	_ok(GPS.shock_range_m(300.0, 0.0) > GPS.shock_range_m(30.0, 0.0), "range grows with voltage")
	var hi := GPS.peri_factors(0.0, 100.0, 0.0)
	var lo := GPS.peri_factors(0.0, 25.0, 0.0)
	var bo := GPS.peri_factors(0.0, 100.0, 1.0)
	_ok(is_equal_approx(hi.x, 1.0) and is_equal_approx(hi.y, 1.0), "healthy unpressurised = neutral peristalsis")
	_ok(lo.x > hi.x * 1.5 and lo.y > hi.y * 1.3, "low HP → stronger and faster peristalsis (%s vs %s)" % [lo, hi])
	_ok(bo.x > 1.9 and bo.y > 2.1, "shock boost → stronger / faster peristalsis (%s)" % bo)


func _check_src2() -> void:
	var full := _expanded("res://shaders/organ.gdshader")
	var stmts := full.count(";")
	print("v0546: organ.gdshader expanded statements=", stmts)
	_ok(stmts <= 1315, "organ.gdshader statements %d <= 1315" % stmts)
	_ok(full.find("uniform vec4 gut_spasm") >= 0 and full.find("gut_spasm.z > 0.0") >= 0, "organ vertex has gut_spasm twitch")
	var src := FileAccess.get_file_as_string("res://scripts/interact/endoscope_mode.gd")
	_ok(src.find("SpotLight3D.new()") == src.rfind("SpotLight3D.new()"), "no new SpotLight3D")
	var i0 := src.find("func _update_tool_fx(")
	var i1 := src.find("func _reset_tool_fx(")
	var body := src.substr(i0, i1 - i0)
	_ok(i0 > 0 and body.find("Mesh.new") < 0 and body.find("add_surface_from_arrays") < 0 and body.find("Light3D.new") < 0, "per-frame tool fx never builds meshes / lights")
	var fx := FileAccess.get_file_as_string("res://shaders/endoscope_tool_fx.gdshader")
	_ok(fx.find("uniform float intensity") >= 0 and fx.find("uniform float mode") >= 0, "tool fx shader present")


func _fresh(gp, em: Node, depth_k: float = 0.15) -> int:
	gp.reset()
	em.call("set_depth_now", float(em.call("path_length")) * depth_k)
	em.call("reset_view_dir")
	var aim: Dictionary = em.call("wall_aim")
	return int(aim["sid"])


func _check_shock_drill(org: Node, gp) -> void:
	gp.reset()
	var gs = org.call("gut_segments")
	var em: Node = player.call("get_endoscope")
	_ok(em != null, "endoscope present")
	if em == null:
		return
	if not bool(em.call("is_active")):
		_ok(bool(em.call("enter", "anus")), "enter anus endoscope")
		await _frames(6)
	em.set("depth_goal", float(em.call("path_length")) * 0.15)
	em.set("depth", float(em.get("depth_goal")))
	await _frames(4)
	var sid := _fresh(gp, em)
	_ok(sid >= 0, "wall aim hits a gut segment (%d)" % sid)
	if sid < 0:
		return
	# --- UI：工具按钮 + 电压拉条 ---
	var ui: Node = hud.get("endoscope_ui")
	em.call("set_tool", EMS.TOOL_SHOCK)
	await _frames(2)
	var slider := ui.get("voltage_slider") as HSlider
	var vbox := ui.get("voltage_box") as Control
	_ok(slider != null and vbox != null and vbox.visible, "voltage slider visible in shock mode")
	var tb: Dictionary = ui.get("tool_buttons")
	_ok(str((tb["shock"] as Button).text).find("预留") < 0 and str((tb["drill"] as Button).text).find("预留") < 0, "shock / drill buttons no longer reserved")
	# --- 电压影响伤害 ---
	slider.value = 40.0
	_ok(is_equal_approx(float(em.get("shock_voltage")), 40.0), "slider sets voltage 40")
	sid = _fresh(gp, em)
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	var dmg_lo := 100.0 - float(gs.get_value(sid, "hp"))
	slider.value = 250.0
	_ok(is_equal_approx(float(em.get("shock_voltage")), 250.0), "slider sets voltage 250")
	sid = _fresh(gp, em)
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	var dmg_hi := 100.0 - float(gs.get_value(sid, "hp"))
	print("v0546: damage 40V=%.1f 250V=%.1f" % [dmg_lo, dmg_hi])
	_ok(dmg_lo > 0.5 and dmg_hi > dmg_lo * 4.0, "higher voltage → more damage (%.1f → %.1f)" % [dmg_lo, dmg_hi])
	# --- 液体扩大范围 ---
	slider.value = 100.0
	sid = _fresh(gp, em)
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	var dry: Dictionary = gp.last_shock.duplicate()
	sid = _fresh(gp, em)
	gp.inject_fluid(sid, 150.0)
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	var wet: Dictionary = gp.last_shock.duplicate()
	print("v0546: dry range=%.3f ids=%d  wet range=%.3f ids=%d" % [float(dry.get("range", 0)), (dry.get("ids", []) as Array).size(), float(wet.get("range", 0)), (wet.get("ids", []) as Array).size()])
	_ok(float(wet.get("range", 0.0)) > float(dry.get("range", 0.0)) * 2.0 and (wet.get("ids", []) as Array).size() > (dry.get("ids", []) as Array).size(), "fluid widens the shocked range")
	# --- 痉挛 / 蠕动增强 + 衰减 ---
	var rc: Dictionary = gs.record(sid)
	var sp0 := float(rc.get("spasm", 0.0))
	var bo0 := float(rc.get("shock_boost", 0.0))
	_ok(sp0 > 0.3 and bo0 > 0.4, "shock causes spasm %.2f and peristalsis boost %.2f" % [sp0, bo0])
	_ok(float(rc["peri_amp"]) > 1.3 and float(rc["peri_speed"]) > 1.3, "peri amp / speed boosted (%.2f / %.2f)" % [float(rc["peri_amp"]), float(rc["peri_speed"])])
	_ok(float(org.call("_shock_peri_boost")) > 0.4, "global peristalsis clock boost active")
	org.call("_push_gut_spasm", 0.016)
	var win: Dictionary = org.call("gut_spasm_state")
	var kind := str(rc["kind"])
	_ok(win.has(kind) and (win[kind] as Vector4).z > 0.3, "gut_spasm window written for %s (%s)" % [kind, str(win.get(kind))])
	var mat_ok := false
	for mi in org.get("organ_meshes"):
		if str((mi as Node).get_meta("organ_kind", "")) == kind:
			var m := (mi as MeshInstance3D).material_override as ShaderMaterial
			if m != null and (m.get_shader_parameter("gut_spasm") as Vector4).z > 0.3:
				mat_ok = true
	_ok(mat_ok, "organ material receives gut_spasm uniform")
	for i in 80:
		gp.step(0.05)
	rc = gs.record(sid)
	_ok(float(rc["spasm"]) < sp0 * 0.05 and float(rc["shock_boost"]) < bo0 * 0.6 and float(rc["shock_boost"]) > 0.0, "spasm decays fast, boost decays slower (%.3f, %.3f)" % [float(rc["spasm"]), float(rc["shock_boost"])])
	for i2 in 600:
		gp.step(0.05)
	rc = gs.record(sid)
	org.call("_push_gut_spasm", 0.016)
	win = org.call("gut_spasm_state")
	_ok(float(rc["spasm"]) == 0.0 and float(rc["shock_boost"]) == 0.0 and win.is_empty(), "spasm / boost fully decay, uniform cleared")
	var cleared := true
	for mi2 in org.get("organ_meshes"):
		if str((mi2 as Node).get_meta("organ_kind", "")) == kind:
			var m2 := (mi2 as MeshInstance3D).material_override as ShaderMaterial
			if m2 != null and m2.get_shader_parameter("gut_spasm") != null and (m2.get_shader_parameter("gut_spasm") as Vector4).z > 0.0:
				cleared = false
	_ok(cleared, "material gut_spasm back to 0")
	# --- 低血量蠕动加强 ---
	gp.reset()
	var a := sid
	var b := sid + 1 if sid + 1 < gs.count() else sid - 1
	gs.set_hp(b, 25.0)
	gp.step(0.05)
	_ok(float(gs.get_value(b, "peri_amp")) > float(gs.get_value(a, "peri_amp")) * 1.5 and float(gs.get_value(b, "peri_speed")) > float(gs.get_value(a, "peri_speed")) * 1.3, "low-HP segment peristalsis stronger (%.2f/%.2f vs %.2f/%.2f)" % [float(gs.get_value(b, "peri_amp")), float(gs.get_value(b, "peri_speed")), float(gs.get_value(a, "peri_amp")), float(gs.get_value(a, "peri_speed"))])
	# --- 放电特效 ---
	sid = _fresh(gp, em)
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	em.call("_update", 0.016)
	var fx: Dictionary = em.call("tool_fx_state")
	var cam: Camera3D = em.call("probe_camera")
	var zn := fx["zap_node"] as MeshInstance3D
	var ln := fx["laser_node"] as MeshInstance3D
	var hn := fx["hot_node"] as MeshInstance3D
	_ok(zn != null and ln != null and hn != null and cam.is_ancestor_of(zn) and cam.is_ancestor_of(ln) and cam.is_ancestor_of(hn), "fx nodes under probe camera")
	_ok(zn.layers == EMS.PROBE_FX_LAYER and ln.layers == EMS.PROBE_FX_LAYER and hn.layers == EMS.PROBE_FX_LAYER, "fx nodes on PROBE_FX_LAYER")
	_ok(bool(fx["zap_visible"]) and not bool(fx["laser_visible"]), "discharge fx visible after shock, laser hidden")
	var zmesh: Mesh = zn.mesh
	for i3 in 40:
		em.call("_update", 0.03)
	fx = em.call("tool_fx_state")
	_ok(not bool(fx["zap_visible"]) and zn.mesh == zmesh, "discharge fx fades out and hides, mesh unchanged")
	# --- 钻孔 ---
	em.call("set_tool", EMS.TOOL_DRILL)
	sid = _fresh(gp, em)
	em.call("set_tool_trigger", true)
	for i4 in 58:
		em.call("_tick_tool", 0.05)
	em.call("_update", 0.0)
	fx = em.call("tool_fx_state")
	var dsid := int(fx["drill_sid"])
	var hp29 := float(gs.get_value(dsid, "hp"))
	_ok(dsid >= 0 and not bool(gs.get_value(dsid, "perforated")) and hp29 < 100.0 and hp29 >= GPS.RUPTURE_HP, "2.9 s drilling: damaged (hp %.1f) but not perforated" % hp29)
	_ok(bool(fx["laser_visible"]) and bool(fx["hot_visible"]), "laser beam + hot spot visible while drilling")
	for i5 in 3:
		em.call("_tick_tool", 0.05)
	var ex: Dictionary = gs.get_value(dsid, "extra")
	_ok(bool(gs.get_value(dsid, "perforated")) and bool(ex.get("drilled", false)), "3 s drilling perforates the segment")
	var r_d: Dictionary = gs.record(dsid)
	_ok(ex.has("perf_s") and float(ex["perf_s"]) >= float(r_d["s0"]) and float(ex["perf_s"]) <= float(r_d["s1"]), "hole position stored inside segment")
	_ok(gp.has_digestive_leak(), "perforation goes through the existing leak path")
	em.call("set_tool_trigger", false)
	em.call("_update", 0.016)
	fx = em.call("tool_fx_state")
	_ok(not bool(fx["laser_visible"]) and not bool(fx["hot_visible"]) and float(fx["drill_t"]) == 0.0, "release hides laser and resets progress")
	# 中途松开清零
	sid = _fresh(gp, em)
	em.call("set_tool_trigger", true)
	for i6 in 30:
		em.call("_tick_tool", 0.05)
	em.call("set_tool_trigger", false)
	em.call("set_tool_trigger", true)
	for i7 in 32:
		em.call("_tick_tool", 0.05)
	fx = em.call("tool_fx_state")
	_ok(not bool(gs.get_value(int(fx["drill_sid"]), "perforated")), "interrupted drilling (1.5 s + 1.6 s) does not perforate")
	em.call("set_tool_trigger", false)
	# --- 关机隐藏 ---
	em.call("set_tool", EMS.TOOL_SHOCK)
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	em.call("_update", 0.016)
	em.call("_shutdown")
	fx = em.call("tool_fx_state")
	_ok(not bool(fx["zap_visible"]) and not bool(fx["laser_visible"]) and not bool(fx["hot_visible"]) and float(fx["zap"]) == 0.0, "shutdown hides all tool fx")
	await _frames(2)
	_ok(not vbox.visible, "voltage slider hidden after exit")
	gp.reset()
