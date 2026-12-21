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
	await _check_t208u(org, gp, gs, em)


## t208u：电击最多伤到断裂前；断裂 / 穿孔段内充气 / 灌肠增加腹腔总量。
func _check_t208u(org: Node, gp, gs, em: Node) -> void:
	# --- 电击不断裂 ---
	gp.reset()
	var sid := 10
	var s_mid := 0.5 * (float(gs.get_value(sid, "s0")) + float(gs.get_value(sid, "s1")))
	for i in 12:
		gp.apply_shock(sid, s_mid, 300.0)
	var min_hp := 100.0
	var any_perf := false
	var any_rupt := false
	for r in gs.segs:
		min_hp = minf(min_hp, float(r["hp"]))
		any_perf = any_perf or bool(r["perforated"])
		any_rupt = any_rupt or bool(r["ruptured"])
	print("v0546: 12x 300V shock min hp=%.2f perf=%s rupt=%s" % [min_hp, str(any_perf), str(any_rupt)])
	_ok(not any_rupt and min_hp >= GPS.SHOCK_HP_FLOOR - 1e-6 and min_hp > 0.0, "repeated max-voltage shocks never rupture (min hp %.2f)" % min_hp)
	_ok(any_perf, "shock can still perforate (hp < 20)")
	gs.set_hp(sid + 3, 0.4)
	gp.apply_shock(sid + 3, 0.5 * (float(gs.get_value(sid + 3, "s0")) + float(gs.get_value(sid + 3, "s1"))), 300.0)
	_ok(float(gs.get_value(sid + 3, "hp")) <= 0.4 + 1e-6 and not bool(gs.get_value(sid + 3, "ruptured")), "segment already below floor is not healed and not ruptured")
	# --- 断裂段充气 / 灌肠 → 腹腔 ---
	gp.reset()
	gs.set_hp(sid, 0.0)
	gp.apply_bullet(sid, 0.0)
	_ok(bool(gs.get_value(sid, "ruptured")), "segment %d ruptured" % sid)
	var c0: Dictionary = gp.total_contents()
	var b0 := float(org.call("belly_contents")["total"])
	var rg: Dictionary = gp.inject(sid, 40.0, 0.0)
	var rf: Dictionary = gp.inject(sid, 0.0, 35.0)
	var c1: Dictionary = gp.total_contents()
	_ok(absf(float(rg["gas"]) - 40.0) < 1e-4 and absf(float(rf["fluid"]) - 35.0) < 1e-4, "ruptured segment accepts inflow")
	_ok(absf(float(c1["cavity_gas"]) - float(c0["cavity_gas"]) - 40.0) < 1e-3 and absf(float(c1["cavity_fluid"]) - float(c0["cavity_fluid"]) - 35.0) < 1e-3, "ruptured: all inflow goes to cavity free pools")
	_ok(float(gs.get_value(sid, "gas_ml")) + float(gs.get_value(sid, "fluid_ml")) < 0.01, "ruptured: nothing kept in segment")
	_ok(absf(float(org.call("belly_contents")["total"]) - b0 - 75.0) < 1e-3, "ruptured: belly total rises by inflow")
	# --- 穿孔段 ---
	gp.reset()
	gp.force_perforate(sid)
	_ok(bool(gs.get_value(sid, "perforated")) and not bool(gs.get_value(sid, "ruptured")), "segment perforated")
	c0 = gp.total_contents()
	var rp: Dictionary = gp.inject(sid, 20.0, 0.0)
	c1 = gp.total_contents()
	var cav_add := float(c1["cavity_gas"]) - float(c0["cavity_gas"])
	print("v0546: perforated inject 20 ml → cavity +%.2f, kept %.2f" % [cav_add, float(gs.get_value(sid, "gas_ml"))])
	_ok(cav_add >= 20.0 * GPS.PERF_LEAK_BASE - 1e-3 and cav_add <= 20.0 * (GPS.PERF_LEAK_BASE + GPS.PERF_LEAK_K) + 1e-3, "perforated: fraction of inflow leaks to cavity immediately")
	_ok(absf(float(gs.get_value(sid, "gas_ml")) + cav_add - 20.0) < 1e-3 and absf(float(c1["total"]) - float(c0["total"]) - 20.0) < 1e-3, "perforated: kept + leaked = inflow, total conserved")
	_ok(absf(float(rp["cavity_gas"]) - cav_add) < 1e-6, "inject reports cavity share")
	# 压力越高漏得越多
	gp.reset()
	gp.force_perforate(sid)
	var lo_share := float(gp.inject(sid, 5.0, 0.0)["cavity_gas"]) / 5.0
	gs.set_value(sid, "gas_ml", float(gp.capacity_of(sid)) * 0.9)
	gp._recompute_pressure(sid)
	var hi_share := float(gp.inject(sid, 5.0, 0.0)["cavity_gas"]) / 5.0
	_ok(hi_share > lo_share, "perforated leak share grows with pressure (%.2f → %.2f)" % [lo_share, hi_share])
	# --- 内窥镜实机：断裂段里按住充气 / 灌肠 ---
	gp.reset()
	if not bool(em.call("is_active")):
		_ok(bool(em.call("enter", "anus")), "re-enter anus endoscope")
		await _frames(6)
	var tsid := _fresh(gp, em)
	_ok(tsid >= 0, "probe tip in gut (%d)" % tsid)
	if tsid >= 0:
		gs.set_hp(tsid, 0.0)
		gp.apply_bullet(tsid, 0.0)
		gp.step(GPS.STEP)
		em.set("flow_protection_enabled", false) # 单独验证断裂段的注入去向。
		em.call("set_gas_flow_rate", EMS.GAS_FLOW_MAX)
		em.call("set_fluid_flow_rate", EMS.FLUID_FLOW_MAX)
		b0 = float(org.call("belly_contents")["total"])
		em.call("set_tool", EMS.TOOL_INFLATE)
		em.call("set_tool_trigger", true)
		for k in 20:
			em.call("_tick_tool", 0.05)
		em.call("set_tool_trigger", false)
		var b1 := float(org.call("belly_contents")["total"])
		em.call("set_tool", EMS.TOOL_ENEMA)
		em.call("set_tool_trigger", true)
		for k2 in 20:
			em.call("_tick_tool", 0.05)
		em.call("set_tool_trigger", false)
		var b2 := float(org.call("belly_contents")["total"])
		var tc: Dictionary = gp.total_contents()
		print("v0546: endoscope in ruptured seg belly total %.1f → %.1f (gas) → %.1f (fluid); cavity g=%.1f f=%.1f" % [b0, b1, b2, float(tc["cavity_gas"]), float(tc["cavity_fluid"])])
		_ok(b1 > b0 + 30.0 and b2 > b1 + 25.0 and float(tc["cavity_gas"]) > 30.0 and float(tc["cavity_fluid"]) > 25.0, "endoscope inflate / enema inside ruptured segment raise belly total via cavity")
		em.call("reset_flow_rates")
	if bool(em.call("is_active")):
		em.call("_shutdown")
	gp.reset()
