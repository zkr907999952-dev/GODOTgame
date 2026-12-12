extends "res://scripts/tests/v0535_gut_physics_check.gd"
## t183u（0.4.88）真实腹部膨胀 阶段 1：分身独立体内气 / 液总量、5000 ml = 最大膨腹、设置「腹部膨胀」测试拉条、
## 膨腹时肠子前移填充且不越出膨胀腹壁、内窥镜路径 / 气球跟随位移、内窥镜「抽出」按固定速度吸出、体内总量显示、着色器源码。
##   timeout 300 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0537_belly_inflation_check.gd
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0537: OK   ", m)
	else:
		fails += 1
		push_error("v0537: FAIL " + m)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	var gp = org.call("gut_physics")
	_ok(gp != null and bool(gp.ok), "gut physics bound")
	main.call("spawn_clone", (player as Node3D).global_position + Vector3(1.5, 0.0, 0.0))
	await _frames(30)
	var clones: Array = main.call("get_clones")
	_ok(clones.size() >= 1, "clone spawned")
	var corg: Node = clones[clones.size() - 1].call("get_organs") if clones.size() > 0 else null
	_ok(corg != null and corg != org, "clone has its own OrganRig")
	if gp == null or corg == null:
		print("v0537_belly_inflation_check: fails=", fails)
		quit(1)
		return
	await _check_independent_totals(org, corg)
	_check_no_mesh_rebuild(org)
	await _check_slider(org, corg)
	_check_gut_follow(org)
	await _check_endoscope(org)
	await _check_cavity_leak(org, corg)
	await _check_exit_ui_cleanup()
	_check_shaders()
	OrganRigScript.belly_test_ratio = 0.0
	print("v0537_belly_inflation_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _fill(org: Node, total_ml: float, fluid: bool) -> void:
	var gs = org.call("gut_segments")
	var gp = org.call("gut_physics")
	var left := total_ml
	for r in gs.segs:
		if left <= 0.0:
			break
		var k := str(r["kind"])
		if k != "colon" and k != "small_intestine":
			continue
		var id := int(r["id"])
		var want := minf(gp.capacity_of(id) * 0.9, left)
		var got: Dictionary = gp.inject(id, 0.0 if fluid else want, want if fluid else 0.0, false)
		left -= float(got["gas"]) + float(got["fluid"])


func _check_independent_totals(org: Node, corg: Node) -> void:
	var gp = org.call("gut_physics")
	var cgp = corg.call("gut_physics")
	gp.reset()
	cgp.reset()
	OrganRigScript.belly_test_ratio = 0.0
	_fill(org, 600.0, false)
	_fill(org, 400.0, true)
	org.call("belly_snap")
	corg.call("belly_snap")
	var c: Dictionary = org.call("belly_contents")
	var cc: Dictionary = corg.call("belly_contents")
	_ok(absf(float(c["gas"]) - 600.0) < 1.0 and absf(float(c["fluid"]) - 400.0) < 1.0, "A records gas 600 / fluid 400 separately (%.0f / %.0f)" % [c["gas"], c["fluid"]])
	_ok(float(cc["total"]) < 0.01 and float(corg.get("belly_ratio")) == 0.0, "clone B unaffected (total %.1f)" % cc["total"])
	_ok(absf(float(org.get("belly_ratio")) - 0.2) < 0.005, "1000 ml → belly ratio 0.2 (%.3f)" % float(org.get("belly_ratio")))
	_fill(org, 4000.0, false)
	org.call("belly_snap")
	c = org.call("belly_contents")
	_ok(absf(float(c["total"]) - 5000.0) < 2.0 and absf(float(org.get("belly_ratio")) - 1.0) < 0.001, "5000 ml → max belly 1.0 (total %.0f)" % c["total"])
	var fz: Dictionary = org.call("belly_front_z", 0.0)
	_ok(float(fz["now"]) - float(fz["rest"]) > 0.16 and float(fz["now"]) - float(fz["rest"]) < 0.21, "max belly (t187u round, not pointy): navel front pushed %.1f cm forward (16–21)" % ((float(fz["now"]) - float(fz["rest"])) * 100.0))
	var mats: Array = org.get("_skin_mats")
	var mb: Vector4 = (mats[0] as ShaderMaterial).get_shader_parameter("belly_b") if mats.size() > 0 else Vector4.ZERO
	var cmats: Array = corg.get("_skin_mats")
	var cb = (cmats[0] as ShaderMaterial).get_shader_parameter("belly_b") if cmats.size() > 0 else null
	_ok(mb.w > 0.99 and mb.y > 0.18, "A skin uniforms on (belly_b=%s)" % str(mb))
	_ok(cb == null or (cb as Vector4).w == 0.0, "B skin uniforms off")
	_fill(org, 3000.0, true)
	org.call("belly_snap")
	_ok(float(org.get("belly_ratio")) <= 1.0, "over 5000 ml clamps at 1.0")
	# 渐变单调：ratio 0.25 / 0.5 / 1 前凸递增，且下缘 / 上缘平滑（相邻 1 cm 高度前凸差 < 2.5 cm）
	var prev := -1.0
	var smooth_ok := true
	var max_step := 0.0
	var max_y := 0.0
	for k in [0.25, 0.5, 1.0]:
		OrganRigScript.belly_test_ratio = k
		gp.reset()
		org.call("belly_snap")
		var d := float((org.call("belly_front_z", 0.0) as Dictionary)["now"]) - float((org.call("belly_front_z", 0.0) as Dictionary)["rest"])
		_ok(d > prev + 0.02, "ratio %.2f protrusion %.1f cm grows" % [k, d * 100.0])
		prev = d
		var last := 0.0
		for yy in range(-20, 22):
			var y := float(yy) * 0.01
			var f2: Dictionary = org.call("belly_front_z", y)
			var dz := float(f2["now"])   # 膨胀后轮廓（绝对 z）
			if yy > -20 and y > -0.03 and absf(dz - last) > max_step:
				max_step = absf(dz - last)
				max_y = y
			if yy > -20 and y > -0.03 and absf(dz - last) > 0.025:
				smooth_ok = false
			last = dz
	_ok(smooth_ok, "upper edge blends into the rib line (max step %.1f cm per 1 cm at y %.2f)" % [max_step * 100.0, max_y])
	OrganRigScript.belly_test_ratio = 0.0
	gp.reset()
	org.call("belly_snap")
	_ok(float(org.get("belly_ratio")) == 0.0 and not bool(org.call("belly_active")), "empty → flat belly")
	await _frames(2)


func _check_no_mesh_rebuild(org: Node) -> void:
	var sk: Array = org.get("skin_meshes")
	var before := []
	for mi in sk:
		before.append((mi as MeshInstance3D).mesh)
	OrganRigScript.belly_test_ratio = 1.0
	org.call("belly_snap")
	var same := true
	for i in sk.size():
		if (sk[i] as MeshInstance3D).mesh != before[i]:
			same = false
	_ok(same and sk.size() > 0, "skin meshes untouched (uniform-only deformation)")
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")


func _check_slider(org: Node, corg: Node) -> void:
	var sl: HSlider = hud.get("_belly_slider")
	_ok(sl != null and sl.max_value == 5000.0, "settings slider 腹部膨胀 0–5000 ml")
	if sl == null:
		return
	sl.value = 2500.0
	_ok(absf(OrganRigScript.belly_test_ratio - 0.5) < 1e-4, "slider 2500 ml → test ratio 0.5")
	org.call("belly_snap")
	corg.call("belly_snap")
	_ok(absf(float(org.get("belly_ratio")) - 0.5) < 1e-3 and absf(float(corg.get("belly_ratio")) - 0.5) < 1e-3, "slider previews every body")
	_ok(str((hud.get("_belly_value") as Label).text).find("2500") >= 0, "slider label shows ml")
	# 拉条与真实量取较大
	var gp = org.call("gut_physics")
	gp.reset()
	_fill(org, 4000.0, true)
	org.call("belly_snap")
	_ok(absf(float(org.get("belly_ratio")) - 0.8) < 0.01, "max(test 0.5, physical 0.8) = 0.8")
	sl.value = 0.0
	org.call("belly_snap")
	corg.call("belly_snap")
	_ok(absf(float(org.get("belly_ratio")) - 0.8) < 0.01 and float(corg.get("belly_ratio")) == 0.0, "slider back to 0 → real amounts again")
	gp.reset()
	org.call("belly_snap")
	await _frames(1)


## 膨腹时肠子前移：路线点（ab）对比静止；不越出膨胀后的体表（沿截面径向）；肛门入口不动。
func _check_gut_follow(org: Node) -> void:
	var route = org.call("gut_route")
	var fr: Transform3D = org.get("_frame")
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")
	route.set("_posed_frame", -1)
	var rest: PackedVector3Array = route.call("posed_points")
	rest = rest.duplicate()
	OrganRigScript.belly_test_ratio = 1.0
	org.call("belly_snap")
	route.set("_posed_frame", -1)
	var now: PackedVector3Array = route.call("posed_points")
	var p: Dictionary = org.get("_belly_params")
	var moved := 0
	var n_in := 0
	var worst := 1.0
	var sum_fwd := 0.0
	var anus_d := (now[now.size() - 1] - rest[rest.size() - 1]).length()
	for i in rest.size():
		var k := str(route.K[i])
		if k != "small_intestine" and k != "colon" and k != "stomach":
			continue
		var l0: Vector3 = fr.affine_inverse() * rest[i]
		var l1: Vector3 = fr.affine_inverse() * now[i]
		if l0.y < -0.14 or l0.y > 0.2:
			continue
		n_in += 1
		sum_fwd += l1.z - l0.z
		if l1.z - l0.z > 0.03:
			moved += 1
		var gap := _skin_gap(org, p, l1) - float(route.R[i])
		worst = minf(worst, gap)
	_ok(n_in > 50 and float(moved) / float(n_in) > 0.5, "gut moves forward into the belly (%d / %d nodes > 3 cm, mean %.1f cm)" % [moved, n_in, sum_fwd / maxf(n_in, 1) * 100.0])
	_ok(worst > 0.0, "gut tubes stay inside the inflated wall (min gap %.1f mm)" % (worst * 1000.0))
	_ok(anus_d < 0.004, "anus end stays put (%.1f mm)" % (anus_d * 1000.0))
	# 同一着色器公式：路线 = 蒙皮点 + belly_gut_offset_world
	var i0 := 0
	for i in rest.size():
		if str(route.K[i]) == "small_intestine":
			i0 = i
			break
	var expect: Vector3 = rest[i0] + org.call("belly_gut_offset_world", rest[i0])
	_ok((now[i0] - expect).length() < 1e-4, "route offset == belly_gut_offset_world")
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")


## 体表（静止躯干截面椭圆 → 膨腹外推）在 l 所在方向上的半径 − l 的半径（ab，xz 平面，以 (0, cz) 为心）。
func _skin_gap(org: Node, p: Dictionary, l: Vector3) -> float:
	var pr: Vector3 = org.call("_profile_at", l.y)
	var cz := float(p["cz"])
	var zm := 0.5 * (pr.y + pr.z)
	var az := 0.5 * (pr.y - pr.z)
	var d := Vector2(l.x, l.z - cz)
	var tp := d.length()
	if tp < 1e-5:
		return 1.0
	var u := d / tp
	# 射线 (0, cz) + t u 与椭圆 (x/hx)² + ((z-zm)/az)² = 1 的正根
	var oz := cz - zm
	var A := (u.x / pr.x) * (u.x / pr.x) + (u.y / az) * (u.y / az)
	var B := 2.0 * oz * u.y / (az * az)
	var C := oz * oz / (az * az) - 1.0
	var disc := B * B - 4.0 * A * C
	if disc < 0.0:
		return -1.0
	var t := (-B + sqrt(disc)) / (2.0 * A)
	var s := Vector3(u.x * t, l.y, cz + u.y * t)
	var s2: Vector3 = s + org.call("belly_skin_offset_ab", s, -1.0, 0.0)
	return Vector2(s2.x, s2.z - cz).length() - tp


func _check_endoscope(org: Node) -> void:
	var gp = org.call("gut_physics")
	var gs = org.call("gut_segments")
	gp.reset()
	var em: Node = player.call("get_endoscope")
	_ok(em != null, "endoscope present")
	if em == null:
		return
	if not bool(em.call("is_active")):
		_ok(bool(em.call("enter", "anus")), "enter anus endoscope")
		await _frames(6)
	var ui: Node = hud.get("endoscope_ui")
	em.call("set_tool", "inflate")
	em.set("depth_goal", float(em.call("path_length")) * 0.35)
	em.set("depth", float(em.get("depth_goal")))
	await _frames(4)
	var sid: int = int(em.call("tip_segment_id"))
	_ok(sid >= 0, "tip in gut segment %d" % sid)
	# 内窥镜路径跟着位移后的肠管
	var path = em.get("path")
	var d: float = float(em.get("depth"))
	path.set("_posed_frame", -1)
	var p_rest: Vector3 = path.call("position_at", d)
	OrganRigScript.belly_test_ratio = 1.0
	org.call("belly_snap")
	await _frames(1)
	var p_now: Vector3 = path.call("position_at", d)
	var route = org.call("gut_route")
	var ra: float = path.call("route_arc_at", d)
	var rs: Dictionary = route.call("sample", ra, true)
	_ok((p_now - p_rest).length() > 0.02, "endoscope path shifted with gut (%.1f cm)" % ((p_now - p_rest).length() * 100.0))
	_ok((p_now - (rs["pos"] as Vector3)).length() < 0.01, "endoscope path == displaced gut route (%.1f mm)" % ((p_now - (rs["pos"] as Vector3)).length() * 1000.0))
	# 气球跟随
	em.call("set_tool", "balloon")
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	org.call("_sync_gut_balloons")
	var nodes: Dictionary = org.get("_balloon_nodes")
	if nodes.has(sid):
		var b: Dictionary = gp.balloons[sid]
		var bs: Dictionary = route.call("sample", float(b["s"]), true)
		_ok(((nodes[sid] as Node3D).global_position - (bs["pos"] as Vector3)).length() < 1e-3, "balloon sits on displaced gut")
	else:
		_ok(false, "balloon placed")
	em.call("set_tool_trigger", true)
	em.call("set_tool_trigger", false)
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")
	gp.reset()
	# 抽出：充气模式抽气
	em.call("set_tool", "inflate")
	_refresh_ui(ui)
	var bsuc: Button = ui.get("btn_suction")
	var vl: Label = ui.get("volume_label")
	_ok(bsuc != null and bsuc.visible and bsuc.text == "抽气", "inflate mode shows 抽气 button")
	gp.inject(sid, 80.0, 0.0, false)
	org.call("belly_snap")
	_refresh_ui(ui)
	_ok(vl != null and vl.visible and vl.text.find("气 80 ml") >= 0 and vl.text.find("/ 5000 ml") >= 0, "volume label after inflate: %s" % (vl.text if vl else ""))
	var p0 := float(gs.get_value(sid, "pressure"))
	var r0 := float(org.get("belly_ratio"))
	em.call("set_suction", true)
	for i in 5:
		em.call("_tick_tool", 0.1)
	em.call("set_suction", false)
	var g1 := float(gs.get_value(sid, "gas_ml"))
	_ok(absf((80.0 - g1) - gp.SUCTION_RATE * 0.5) < 0.5, "suction removes gas at fixed %.0f ml/s (80 → %.1f)" % [gp.SUCTION_RATE, g1])
	_ok(float(gs.get_value(sid, "pressure")) < p0, "pressure drops")
	org.call("belly_snap")
	_ok(float(org.get("belly_ratio")) < r0, "belly shrinks back")
	_refresh_ui(ui)
	_ok(vl.text.find("气 %d ml" % int(round(g1))) >= 0, "volume label after suction: %s" % vl.text)
	# 灌肠模式抽液（液体优先，液抽空后再抽气）
	gp.reset()
	em.call("set_tool", "enema")
	_refresh_ui(ui)
	_ok(bsuc.visible and bsuc.text == "抽液", "enema mode shows 抽液 button")
	gp.inject(sid, 10.0, 30.0, false)
	_refresh_ui(ui)
	_ok(vl.text.find("液 30 ml") >= 0, "volume label after enema: %s" % vl.text)
	em.call("set_suction", true)
	em.call("_tick_tool", 0.25)
	_ok(absf(float(gs.get_value(sid, "fluid_ml")) - 15.0) < 0.2 and absf(float(gs.get_value(sid, "gas_ml")) - 10.0) < 0.01, "enema suction takes fluid first")
	for i2 in 6:
		em.call("_tick_tool", 0.1)
	em.call("set_suction", false)
	_ok(float(gs.get_value(sid, "fluid_ml")) < 0.01 and float(gs.get_value(sid, "gas_ml")) < 0.01, "then the remaining gas; segment emptied")
	_refresh_ui(ui)
	_ok(vl.text.find("合计 0 / 5000 ml") >= 0, "volume label back to 0: %s" % vl.text)
	em.call("set_tool", "balloon")
	_refresh_ui(ui)
	_ok(not bsuc.visible, "抽出 hidden for balloon tool")
	em.call("set_suction", true)
	_ok(not bool(em.get("suction")), "suction only in inflate / enema")
	em.call("set_tool", "inflate")
	gp.reset()


func _refresh_ui(ui: Node) -> void:
	ui.call("_process", 0.016)


func _check_shaders() -> void:
	var bc := FileAccess.get_file_as_string("res://shaders/belly_common.gdshaderinc")
	var ov := FileAccess.get_file_as_string("res://shaders/organ_vertex.gdshaderinc")
	var ex := FileAccess.get_file_as_string("res://shaders/organ_common_extra.gdshaderinc")
	var sc := FileAccess.get_file_as_string("res://shaders/skin_common.gdshaderinc")
	var og := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(bc.find("#ifndef BELLY_COMMON_INC") >= 0 and bc.find("belly_gut_offset") >= 0, "belly_common include guarded + gut offset")
	_ok(ov.find("belly_common.gdshaderinc") >= 0 and ov.find("belly_gut_offset(l, organ_torso_profile(l.y))") >= 0, "organ_vertex: gut offset in organ_offsets")
	_ok(ex.find("vec3 belly_skin_offset(") >= 0 and og.find("organ_common_extra") < 0, "skin function lives in organ_common_extra (not in organ.gdshader)")
	_ok(sc.find("belly_skin_offset(l, bhx, 0.0)") >= 0 and sc.find("NORMAL = normalize(nm)") >= 0, "skin vertex: belly offset + normal update")
	_ok(bc.find("SpotLight") < 0 and FileAccess.get_file_as_string("res://shaders/gut_fx.gdshader").find("safe_light") >= 0, "gut_fx uses safe_light, no new light types")


## t192u（0.4.91）：穿孔 / 撑爆泄压的气液漏进腹腔（cavity_*），体内总量 / 膨腹不变；抽出仍减少总量。
func _seg_fill(gs, id: int) -> float:
	return float(gs.get_value(id, "gas_ml")) + float(gs.get_value(id, "fluid_ml"))


func _check_cavity_leak(org: Node, corg: Node) -> void:
	var gp = org.call("gut_physics")
	var gs = org.call("gut_segments")
	var cgp = corg.call("gut_physics")
	gp.reset()
	cgp.reset()
	OrganRigScript.belly_test_ratio = 0.0
	_ok(float(gp.cavity_fluid_ml) == 0.0 and float(gp.cavity_gas_ml) == 0.0, "reset clears cavity free fluid / gas")
	_fill(org, 900.0, true)
	_fill(org, 600.0, false)
	org.call("belly_snap")
	var c0: Dictionary = org.call("belly_contents")
	var r0 := float(org.get("belly_ratio"))
	var bias0 := float(org.get("belly_bias_dy"))
	# 选一个有内容物的小肠段
	var sid := -1
	for r in gs.segs:
		if str(r["kind"]) == "small_intestine" and _seg_fill(gs, int(r["id"])) > 50.0:
			sid = int(r["id"])
			break
	_ok(sid >= 0, "found filled small-intestine segment %d" % sid)
	if sid < 0:
		return
	# 穿孔
	var seg0 := _seg_fill(gs, sid)
	var p_before := float(gs.get_value(sid, "pressure"))
	gs.set_hp(sid, 19.0)
	gp._apply_damage_thresholds(sid)
	for i in 20:
		gp.step(0.05)
	org.call("belly_snap")
	var c1: Dictionary = org.call("belly_contents")
	var seg1 := _seg_fill(gs, sid)
	var cav1 := float(gp.cavity_fluid_ml) + float(gp.cavity_gas_ml)
	_ok(bool(gs.get_value(sid, "perforated")) and seg1 < seg0 - 1.0 and float(gs.get_value(sid, "pressure")) < p_before, "perforation vents the segment (fill %.1f → %.1f, pressure %.1f → %.1f)" % [seg0, seg1, p_before, float(gs.get_value(sid, "pressure"))])
	_ok(cav1 > 1.0 and float(gp.cavity_fluid_ml) > 0.0, "leaked contents moved into cavity (fluid %.1f / gas %.1f)" % [gp.cavity_fluid_ml, gp.cavity_gas_ml])
	_ok(absf(float(c1["fluid"]) - float(c0["fluid"])) < 1e-3 and absf(float(c1["gas"]) - float(c0["gas"])) < 1e-3 and absf(float(c1["total"]) - float(c0["total"])) < 1e-3, "perforation: body fluid / gas / total unchanged (%.3f → %.3f)" % [c0["total"], c1["total"]])
	_ok(absf(float(org.get("belly_ratio")) - r0) < 1e-3, "perforation: belly ratio unchanged (%.4f → %.4f)" % [r0, float(org.get("belly_ratio"))])
	_ok(absf(float(org.get("belly_bias_dy")) - bias0) < 0.002, "cavity contents count as mid belly (bias %.4f → %.4f)" % [bias0, float(org.get("belly_bias_dy"))])
	var cc: Dictionary = corg.call("belly_contents")
	_ok(float(cc["total"]) < 1e-3 and float(cgp.cavity_fluid_ml) == 0.0 and float(cgp.cavity_gas_ml) == 0.0, "clone B unaffected by A's leak")
	# 撑爆破裂
	var cav_f1 := float(gp.cavity_fluid_ml)
	var cav_g1 := float(gp.cavity_gas_ml)
	var segf1 := float(gs.get_value(sid, "fluid_ml"))
	var segg1 := float(gs.get_value(sid, "gas_ml"))
	gs.set_hp(sid, 0.0)
	gp._apply_damage_thresholds(sid)
	_ok(float(gs.get_value(sid, "fluid_ml")) < segf1 and absf((float(gp.cavity_fluid_ml) - cav_f1) - (segf1 - float(gs.get_value(sid, "fluid_ml")))) < 1e-3 and absf((float(gp.cavity_gas_ml) - cav_g1) - (segg1 - float(gs.get_value(sid, "gas_ml")))) < 1e-3, "rupture dump (85%) goes to cavity")
	for i2 in 40:
		gp.step(0.05)
	org.call("belly_snap")
	var c2: Dictionary = org.call("belly_contents")
	_ok(bool(gs.get_value(sid, "ruptured")) and _seg_fill(gs, sid) < seg1, "ruptured segment keeps draining (%.1f → %.1f)" % [seg1, _seg_fill(gs, sid)])
	_ok(absf(float(c2["fluid"]) - float(c0["fluid"])) < 1e-3 and absf(float(c2["gas"]) - float(c0["gas"])) < 1e-3 and absf(float(c2["total"]) - float(c0["total"])) < 1e-3, "rupture: body fluid / gas / total unchanged (%.3f → %.3f)" % [c0["total"], c2["total"]])
	_ok(absf(float(org.get("belly_ratio")) - r0) < 1e-3, "rupture: belly ratio unchanged (%.4f)" % float(org.get("belly_ratio")))
	_ok(str(org.call("belly_contents_text")).find("合计 %d" % int(round(float(c0["total"])))) >= 0, "endoscope total text unchanged: %s" % org.call("belly_contents_text"))
	cc = corg.call("belly_contents")
	_ok(float(cc["total"]) < 1e-3 and float(cgp.cavity_fluid_ml) + float(cgp.cavity_gas_ml) == 0.0, "clone B still unaffected")
	# 子弹打穿：同一路径
	var sid2 := -1
	for r2 in gs.segs:
		var id2 := int(r2["id"])
		if id2 != sid and not bool(r2["ruptured"]) and not bool(r2["perforated"]) and _seg_fill(gs, id2) > 20.0:
			sid2 = int(r2["id"])
			break
	_ok(sid2 >= 0, "found another filled intact segment for bullet (%d)" % sid2)
	if sid2 >= 0:
		var segb := _seg_fill(gs, sid2)
		for i3 in 4:
			gp.apply_bullet(sid2, 40.0)
		for i4 in 20:
			gp.step(0.05)
		org.call("belly_snap")
		var c3: Dictionary = org.call("belly_contents")
		_ok(absf(float(c3["total"]) - float(c0["total"])) < 1e-3, "bullet perforation/rupture: body total unchanged (%.3f, seg %d seg fill %.1f → %.1f, ruptured=%s perf=%s)" % [c3["total"], sid2, segb, _seg_fill(gs, sid2), str(gs.get_value(sid2, "ruptured")), str(gs.get_value(sid2, "perforated"))])
	# 抽出：从完好段抽出体外 → 总量下降
	var sid3 := -1
	for r3 in gs.segs:
		var id3 := int(r3["id"])
		if not bool(r3["ruptured"]) and not bool(r3["perforated"]) and _seg_fill(gs, id3) > 20.0:
			sid3 = id3
			break
	if sid3 >= 0:
		var t_before := float((org.call("belly_contents") as Dictionary)["total"])
		var rb := float(org.get("belly_ratio"))
		var ex: Dictionary = gp.extract(sid3, 15.0, "fluid")
		org.call("belly_snap")
		var t_after := float((org.call("belly_contents") as Dictionary)["total"])
		_ok(absf((t_before - t_after) - (float(ex["gas"]) + float(ex["fluid"]))) < 1e-3 and t_after < t_before - 1.0 and float(org.get("belly_ratio")) < rb, "suction/extract still lowers body total and belly (%.1f → %.1f)" % [t_before, t_after])
	gp.reset()
	cgp.reset()
	org.call("belly_snap")
	corg.call("belly_snap")
	_ok(float(gp.cavity_fluid_ml) == 0.0 and float(gp.cavity_gas_ml) == 0.0 and float((org.call("belly_contents") as Dictionary)["total"]) < 1e-3, "reset after leak clears cavity")



## t194u：退出内窥镜模式后，所有内窥镜专属按钮（抽气 / 抽液、气球 +/-、触发、工具栏、总量、前进后退等）都要隐藏，
## 按住状态复位，模式中隐藏的 HUD 按键恢复，第一 / 三人称可正常切换。
func _endo_only_visible(ui: Node) -> Array:
	var left: Array = []
	for n in ["btn_suction", "btn_balloon_plus", "btn_balloon_minus", "btn_tool_trigger", "tool_box", "volume_label",
			"tool_hint", "btn_fwd", "btn_back", "btn_extract", "btn_view_ctl", "view_frame", "btn_exit_full"]:
		var c = ui.get(n)
		if c != null and (c as Control).is_visible_in_tree():
			left.append(n)
	for tb in (ui.get("tool_buttons") as Dictionary).values():
		if (tb as Control).is_visible_in_tree() and not left.has("tool_buttons"):
			left.append("tool_buttons")
	return left


func _check_exit_ui_cleanup() -> void:
	var em: Node = player.call("get_endoscope")
	var ui: Node = hud.get("endoscope_ui")
	if em == null or ui == null:
		_ok(false, "t194u endoscope / ui present")
		return
	var touch_prev = hud.get("touch_ui")
	hud.set("touch_ui", true)
	ui.set("force_hold_buttons", true)
	var bsuc: Button = ui.get("btn_suction")
	var bplus: Button = ui.get("btn_balloon_plus")
	var bminus: Button = ui.get("btn_balloon_minus")
	for tool in ["inflate", "enema", "balloon"]:
		em.call("force_off")
		await _frames(4)
		var entered := bool(em.call("enter", "anus"))
		await _frames(6)
		_ok(entered and bool(em.call("is_active")), "t194u enter endoscope (%s)" % tool)
		em.call("set_tool", tool)
		await _frames(3)
		if tool == "balloon":
			_ok(bplus.visible and bminus.visible and not bsuc.visible, "t194u balloon tool shows +/- in mode")
			em.call("set_balloon_hold", 1)
		else:
			_ok(bsuc.visible and bsuc.text == ("抽气" if tool == "inflate" else "抽液"), "t194u %s shows suction button in mode" % tool)
			em.call("set_suction", true)
		em.call("exit")
		await _frames(8)
		_ok(not bool(em.call("is_active")), "t194u exited endoscope mode (%s)" % tool)
		var left := _endo_only_visible(ui)
		_ok(left.is_empty(), "t194u after exit (%s) no endoscope-only controls visible: %s" % [tool, str(left)])
		_ok(not bool(em.get("suction")) and int(em.get("balloon_hold")) == 0 and not bool(em.get("tool_trigger")),
			"t194u after exit (%s) held states reset (suction=%s balloon_hold=%s trigger=%s)" % [tool, str(em.get("suction")), str(em.get("balloon_hold")), str(em.get("tool_trigger"))])
		var chrome_hidden: Array = []
		for key in (ui.get("_hidden_chrome") as Dictionary).keys():
			chrome_hidden.append(key)
		_ok(chrome_hidden.is_empty(), "t194u after exit (%s) hidden HUD chrome restored: %s" % [tool, str(chrome_hidden)])
		var fp0 := bool(player.get("first_person"))
		var dm0 = player.get("display_mode")
		player.call("toggle_play_mode")
		await _frames(6)
		var changed: bool = bool(player.get("first_person")) != fp0 or player.get("display_mode") != dm0
		_ok(changed, "t194u after exit (%s) play mode toggles (fp %s to %s)" % [tool, str(fp0), str(player.get("first_person"))])
		player.call("toggle_play_mode")
		await _frames(6)
	em.call("force_off")
	await _frames(4)
	ui.set("force_hold_buttons", false)
	hud.set("touch_ui", touch_prev)
