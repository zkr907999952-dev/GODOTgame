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


	_check_jiggle_physics(org, corg)
	_check_upper_belly(org)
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
	var expect: Vector3 = rest[i0] + org.call("belly_gut_offset_world", rest[i0], route.K[i0], route.A[i0])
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
	_ok(ov.find("belly_common.gdshaderinc") >= 0 and ov.find("belly_gut_offset(lb, organ_torso_profile(lb.y))") >= 0, "organ_vertex: gut offset in organ_offsets (t210u: lb = centre or vertex)")
	_ok(ex.find("vec3 belly_skin_offset(") >= 0 and og.find("organ_common_extra") < 0, "skin function lives in organ_common_extra (not in organ.gdshader)")
	_ok(sc.find("belly_skin_offset(l, bhx, 0.0)") >= 0 and sc.find("NORMAL = skin_belly_normal(") >= 0, "skin vertex: belly offset + normal update")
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


## ======================= t195u（0.4.92）膨腹颤动：对齐乳摇的稳定管线 =======================
const BellyJiggleScript := preload("res://scripts/organs/belly_jiggle.gd")


## 旧算法（逐帧二阶差分 + 单步弹簧）的对照实现，只在测试里量化「重影」根因。
class OldJig:
	var jig := Vector3.ZERO
	var vel := Vector3.ZERO
	var prev_o := Vector3.ZERO
	var prev_v := Vector3.ZERO
	var have := false

	func step(frame: Transform3D, k: float, dt: float) -> Vector3:
		var v := Vector3.ZERO
		var acc := Vector3.ZERO
		if have:
			v = (frame.origin - prev_o) / dt
			acc = (v - prev_v) / dt
			if acc.length() > 400.0:
				acc = Vector3.ZERO
		prev_o = frame.origin
		prev_v = v
		have = true
		var a_ab := frame.basis.inverse() * acc
		var h := minf(dt, 1.0 / 30.0)
		var steps := maxi(1, int(ceil(dt / h)))
		h = dt / float(steps)
		for _i in steps:
			var f := -230.0 * jig - 10.5 * vel - a_ab * 0.9
			vel += f * h
			jig += vel * h
		var lim := 0.016 * k
		if jig.length() > lim:
			jig = jig.normalized() * lim
			vel *= 0.5
		return jig


## 第一人称式阶梯输入：物理 60Hz 位置阶梯，渲染 144Hz（物理插值缺失 / 步进时位置在两帧间 0 ↔ 2V 跳）。
func _stair_origin(t: float, speed: float) -> Vector3:
	var tick := floorf(t * 60.0) / 60.0
	return Vector3(speed * tick, 1.0 + 0.004 * sin(tick * TAU * 1.8), 0.0)


func _check_jiggle_physics(org: Node, corg: Node) -> void:
	var dt := 1.0 / 144.0
	var fr := Transform3D(Basis.IDENTITY, Vector3.ZERO)
	# 1) 阶梯式位置输入（匀速走 + 步伐起伏）：新管线平滑，旧管线逐帧闪
	var oj := OldJig.new()
	var nj = BellyJiggleScript.new()
	var old_prev := Vector3.ZERO
	var new_prev := Vector3.ZERO
	var old_step := 0.0
	var new_step := 0.0
	var new_peak := 0.0
	var n_steps := 0
	for i in 432:
		var t := float(i) * dt
		fr.origin = _stair_origin(t, 0.8)
		var a := oj.step(fr, 1.0, dt)
		var b: Vector3 = nj.step(fr, 1.0, dt)
		if i > 144:
			old_step = maxf(old_step, (a - old_prev).length())
			new_step = maxf(new_step, (b - new_prev).length())
			new_peak = maxf(new_peak, b.length())
		old_prev = a
		new_prev = b
		n_steps += int(nj.last_steps)
	print("v0537 jiggle stair-input: max frame-to-frame jump old %.2f mm → new %.2f mm (new peak %.2f mm, substeps/frame %.1f)" % [old_step * 1000.0, new_step * 1000.0, new_peak * 1000.0, float(n_steps) / 432.0])
	_ok(old_step > 0.003, "对照：旧二阶差分在阶梯输入下逐帧跳 %.2f mm（重影根因）" % (old_step * 1000.0))
	_ok(new_step < 0.0015 and new_step < old_step * 0.35, "新管线阶梯输入下帧间跳变 %.2f mm < 1.5 mm（零重影）" % (new_step * 1000.0))
	_ok(new_peak <= 0.0361, "新管线幅度上限内 %.2f mm" % (new_peak * 1000.0))
	# 2) 大 dt / 瞬移 / 帧时间抖动：有界、有限、不发散
	var rj = BellyJiggleScript.new()
	var bad := false
	var peak := 0.0
	var tt := 0.0
	var seed_i := 7
	for i in 600:
		seed_i = (seed_i * 1103515245 + 12345) & 0x7fffffff
		var dtr := lerpf(1.0 / 240.0, 0.2, pow(float(seed_i % 1000) / 999.0, 3.0))
		tt += dtr
		fr = Transform3D(Basis(Vector3.UP, tt * 2.0), Vector3(sin(tt * 5.0) * 3.0, 1.0 + sin(tt * 9.0) * 0.1, cos(tt * 4.0) * 3.0))
		if i == 300:
			fr.origin += Vector3(80.0, 0.0, -40.0)   # 瞬移
		var d: Vector3 = rj.step(fr, 1.0, dtr)
		if not (is_finite(d.x) and is_finite(d.y) and is_finite(d.z)) or d.length() > 0.0361:
			bad = true
		peak = maxf(peak, d.length())
	_ok(not bad, "大 dt（≤0.2 s）/ 瞬移 / 抖动帧时间：输出有限且 ≤ 36 mm（peak %.2f mm）" % (peak * 1000.0))
	var tj = BellyJiggleScript.new()
	tj.step(Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)), 1.0, 1.0 / 60.0)
	tj.step(Transform3D(Basis.IDENTITY, Vector3(500, 1, 0)), 1.0, 1.0 / 60.0)
	_ok(tj.disp_ab.length() < 0.0005, "瞬移 500 m 不产生冲击（%.3f mm）" % (tj.disp_ab.length() * 1000.0))
	# 3) 匀速直线后静止：衰减归零、无高频振荡
	var sj = BellyJiggleScript.new()
	var crossings := 0
	var last_sign := 0
	var rest_amp := 0.0
	fr = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	for i in 144 * 6:
		if i < 144:
			fr.origin.x += 4.0 * dt   # 冲刺 1 s
		var d2: Vector3 = sj.step(fr, 1.0, dt)
		if i > 144 * 3:
			var sg := 1 if d2.x > 1e-4 else (-1 if d2.x < -1e-4 else 0)
			if sg != 0 and last_sign != 0 and sg != last_sign:
				crossings += 1
			if sg != 0:
				last_sign = sg
		if i > 144 * 5:
			rest_amp = maxf(rest_amp, d2.length())
	_ok(rest_amp < 0.0003 and crossings <= 2, "冲刺后静止 5 s：回弹衰减归零（%.3f mm，过零 %d）" % [rest_amp * 1000.0, crossings])
	# 4) 转视角（观察模式相机环绕角速度）带动横向摇动，停转后平滑归零
	var vj = BellyJiggleScript.new()
	fr = Transform3D(Basis.IDENTITY, Vector3(0, 1, 0))
	var vpeak := Vector3.ZERO
	var vnext := 0.0
	for i in 144 * 5:
		var spin := 4.0 if i < 72 else 0.0
		vj.push_view_spin(spin, 0.0)
		var d3: Vector3 = vj.step(fr, 1.0, dt)
		if i < 144 * 2:
			vpeak = vpeak.max(d3.abs())
		if i > 144 * 4:
			vnext = maxf(vnext, d3.length())
	_ok(vpeak.x > 0.0015 and vpeak.x <= 0.0331, "转视角 4 rad/s → 腹部横向摇动 %.2f mm（≤ 33 mm）" % (vpeak.x * 1000.0))
	_ok(vnext < 0.0003, "停止转视角后平滑归零（%.3f mm）" % (vnext * 1000.0))
	# 5) 角色转身（第一 / 第三人称同一套躯干参考系）→ 切向惯性
	var yj = BellyJiggleScript.new()
	var ypeak := 0.0
	var yend := 0.0
	for i in 144 * 5:
		var ang := 3.0 * minf(float(i) * dt, 0.5)
		fr = Transform3D(Basis(Vector3.UP, ang), Vector3(0, 1, 0))
		var d4: Vector3 = yj.step(fr, 1.0, dt)
		if i < 144 * 2:
			ypeak = maxf(ypeak, absf(d4.x))
		if i > 144 * 4:
			yend = maxf(yend, d4.length())
	_ok(ypeak > 0.0015, "转身 3 rad/s → 切向惯性横向摇动 %.2f mm" % (ypeak * 1000.0))
	_ok(yend < 0.0003, "转身停止后归零（%.3f mm）" % (yend * 1000.0))
	# 6) 平腹 k=0 为 0；幅度随 k 缩放；两个实例互不干扰
	var kj = BellyJiggleScript.new()
	kj.impulse(Vector3(0, 0, 0.5))
	var z: Vector3 = kj.step(fr, 0.0, dt)
	_ok(z == Vector3.ZERO and kj.disp_ab == Vector3.ZERO, "平腹 k=0 摇动恒为 0")
	var h1 = BellyJiggleScript.new()
	var h2 = BellyJiggleScript.new()
	h1.step(fr, 1.0, dt)
	h2.step(fr, 0.4, dt)
	h1.impulse(Vector3(0, 0, 0.6))
	h2.impulse(Vector3(0, 0, 0.6))
	var m1 := 0.0
	var m2 := 0.0
	for i in 144:
		m1 = maxf(m1, (h1.step(fr, 1.0, dt) as Vector3).length())
		m2 = maxf(m2, (h2.step(fr, 0.4, dt) as Vector3).length())
	_ok(m2 < m1 * 0.6 and m2 <= 0.0361 * 0.4, "幅度随膨胀度缩放（k=1 %.2f mm / k=0.4 %.2f mm）" % [m1 * 1000.0, m2 * 1000.0])
	# 7) OrganRig：分身独立；所有共享腹部形变的材质同帧拿到完全一致的 belly_jig
	OrganRigScript.belly_test_ratio = 1.0
	org.call("belly_snap")
	corg.call("belly_snap")
	await_frames_noop()
	org.call("belly_jiggle_impulse", Vector3(0.0, 0.0, 0.6))
	var peak_org := 0.0
	var peak_clone := 0.0
	var sync_bad := 0
	var fp_frames := 0
	for i in 40:
		org.call("_step_belly", 1.0 / 60.0)
		corg.call("_step_belly", 1.0 / 60.0)
		peak_org = maxf(peak_org, (org.get("belly_jig") as Vector3).length())
		peak_clone = maxf(peak_clone, (corg.get("belly_jig") as Vector3).length())
		var jg: Vector3 = org.get("belly_jig")
		for m in (org.get("_all_mats") as Array):
			fp_frames += 1
			if (m as ShaderMaterial).get_shader_parameter("belly_jig") != jg:
				sync_bad += 1
	_ok(peak_org > 0.003, "OrganRig 受冲击颤动 %.2f mm" % (peak_org * 1000.0))
	_ok(peak_clone < peak_org * 0.5, "分身独立（A %.2f mm / B %.2f mm）" % [peak_org * 1000.0, peak_clone * 1000.0])
	_ok(fp_frames > 0 and sync_bad == 0, "全部 %d 次材质写入 belly_jig 与 CPU 值逐帧一致（不一致 %d）" % [fp_frames, sync_bad])
	# 新注册的材质（手术壁 / 断面 / 重建）下一帧也立刻拿到同一个值
	var mats: Array = org.get("_all_mats")
	if mats.size() > 0:
		var nm := (mats[0] as ShaderMaterial).duplicate() as ShaderMaterial
		nm.set_shader_parameter("belly_jig", Vector3.ZERO)
		mats.append(nm)
		org.call("_step_belly", 1.0 / 60.0)
		_ok(nm.get_shader_parameter("belly_jig") == (org.get("belly_jig") as Vector3), "后注册的材质下一帧同步 belly_jig")
		mats.erase(nm)
	for i in 240:
		org.call("_step_belly", 1.0 / 60.0)
	_ok((org.get("belly_jig") as Vector3).length() < 0.0005, "颤动衰减回静止")
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")
	corg.call("belly_snap")
	org.call("belly_jiggle_impulse", Vector3(0, 0, 0.5))
	org.call("_step_belly", 1.0 / 60.0)
	_ok((org.get("belly_jig") as Vector3) == Vector3.ZERO, "OrganRig 平腹不颤")


func await_frames_noop() -> void:
	pass


## t196u：上腹（胃区）基础膨胀——脐上各高度的前凸不再落后于中腹，且上缘与胸廓之间平滑过渡无凹陷 / 断层。
func _protrusion(org: Node, y: float) -> float:
	var d: Dictionary = org.call("belly_front_z", y)
	return float(d["now"]) - float(d["rest"])


func _check_upper_belly(org: Node) -> void:
	for kk in [0.2, 0.35, 0.5, 0.75, 1.0]:
		OrganRigScript.belly_test_ratio = kk
		org.call("belly_snap")
		var prof := []
		var y := -0.12
		while y <= 0.301:
			prof.append(_protrusion(org, y))
			y += 0.02
		var pk := 0.0
		var pi := 0
		for i in prof.size():
			if float(prof[i]) > pk:
				pk = float(prof[i])
				pi = i
		# 上腹（脐上 6 / 10 cm）前凸占峰值的比例：胃区跟上膨胀
		var r6: float = float(prof[9]) / maxf(pk, 1e-4)
		var r10: float = float(prof[11]) / maxf(pk, 1e-4)
		print("v0537 upper belly k=%.2f: peak %.0f mm @ y=%.2f, y=+6 cm %.0f%%, y=+10 cm %.0f%%" % [kk, pk * 1000.0, -0.12 + 0.02 * pi, r6 * 100.0, r10 * 100.0])
		_ok(r6 >= (0.55 if kk < 0.3 else 0.7), "k=%.2f 脐上 6 cm 前凸 %.0f%% 峰值（上腹跟上）" % [kk, r6 * 100.0])
		if kk >= 0.3:
			_ok(r10 >= 0.38, "k=%.2f 脐上 10 cm 前凸 %.0f%% 峰值（胃区 / 胸下不落后）" % [kk, r10 * 100.0])
		# 平滑：峰前不降、峰后不升（无凹陷 / 断层），二阶差分有界（法线无折角）
		var mono := true
		var kink := 0.0
		for j in range(1, prof.size()):
			var dj: float = float(prof[j]) - float(prof[j - 1])
			if (j <= pi and dj < -0.0015) or (j > pi and dj > 0.0015):
				mono = false
			if j >= 2:
				kink = maxf(kink, absf(float(prof[j]) - 2.0 * float(prof[j - 1]) + float(prof[j - 2])))
		_ok(mono and kink < 0.06, "k=%.2f 前凸轮廓单峰平滑（无凹陷，最大二阶差分 %.0f mm）" % [kk, kink * 1000.0])
		# 上缘与胸廓衔接：y ≥ 0.26 完全不动（不穿胸 / 乳房底）
		_ok(float(prof[prof.size() - 1]) < 0.0005 and float(prof[prof.size() - 2]) < 0.003, "k=%.2f 胸廓上缘不被顶出（%.1f mm）" % [kk, float(prof[prof.size() - 2]) * 1000.0])
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")
