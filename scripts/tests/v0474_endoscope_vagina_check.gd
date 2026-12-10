extends SceneTree
## t124u：阴道内窥镜。生殖道路线数据 + 路径视图段标（跟随宫体顶升）、阴道入口与撑开、宫颈关口两个方向、宫腔内自由转向、
## 顶起宫壁（指向方向）、对准输卵管口自动靠齐 + 突破（左 / 右）、到卵巢并顶动卵巢、退回宫腔再退出体外、体表鼓包、退出复原、耗时。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0474_endoscope_vagina_check.gd

var main: Node
var player: Node
var hud: Node
var organs: Node
var em: Node
var ui: Node
var fails := 0


func _initialize() -> void:
	Engine.max_fps = 60   # 按帧数等待的步骤与机器快慢无关（headless 不开垂直同步，空闲机器能跑到 150 fps）
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0474: OK   ", m)
	else:
		fails += 1
		push_error("v0474: FAIL " + m)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	for i in 4:
		await physics_frame
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	organs = player.call("get_organs")
	em = player.call("get_endoscope")
	ui = hud.get("endoscope_ui")
	await _route_checks()
	if em != null and em.has_method("enter"):
		await _scope_checks()
	_finish()


func _route_checks() -> void:
	var rr = organs.call("repro_route")
	_ok(rr != null and bool(rr.ok), "repro route data loaded (assets/organs/repro_route.json)")
	if rr == null or not bool(rr.ok):
		return
	var segs := {}
	for sg in rr.SEG:
		segs[str(sg)] = true
	_ok(segs.has("vagina") and segs.has("cervix") and segs.has("cavity") and segs.has("tube_l_isthmus") and segs.has("tube_l_ampulla") and segs.has("tube_l_fimbria") and segs.has("tube_r_fimbria") and segs.has("tube_l_ovary") and segs.has("tube_r_ovary"), "route segments vagina / cervix / cavity / tubes (isthmus, ampulla, fimbria) / ovaries")
	# 连续
	var pts: PackedVector3Array = rr.posed_points()
	for r in ["main", "tube_l", "tube_r"]:
		var ids: PackedInt32Array = rr.indices(r)
		var mx := 0.0
		var L := 0.0
		for k in range(1, ids.size()):
			var d := pts[ids[k]].distance_to(pts[ids[k - 1]])
			mx = maxf(mx, d)
			L += d
		_ok(ids.size() >= 10 and mx < 0.02, "%s route continuous (%d nodes, %.3f m, max gap %.4f)" % [r, ids.size(), L, mx])
	# 左 = 角色左侧（腹部坐标 -x：_frame.basis.x 指向角色右边？按骨架：左输卵管在绑定 +x）
	var fr: Transform3D = organs.get("_frame")
	var il: PackedInt32Array = rr.indices("tube_l")
	var ir: PackedInt32Array = rr.indices("tube_r")
	var lx := (fr.affine_inverse() * pts[il[il.size() - 1]]).x
	var rx := (fr.affine_inverse() * pts[ir[ir.size() - 1]]).x
	_ok(signf(lx) != signf(rx), "left / right tubes on opposite sides (ab x %.3f / %.3f)" % [lx, rx])
	# 卵巢端靠近卵巢网格
	var ov_near := true
	for side in ["l", "r"]:
		var oi: int = rr.ovary_idx[side]
		var ids2: PackedInt32Array = rr.indices("tube_" + side)
		if pts[ids2[ids2.size() - 1]].distance_to(pts[oi]) > 0.02:
			ov_near = false
	_ok(ov_near, "tube ends at the ovary (< 2 cm from ovary centre)")
	# 路径视图
	organs.call("set_gut_route_enabled", true)
	await _frames(3)
	var show := bool(organs.call("gut_route_should_show"))
	_ok(show, "path view on (透视 + 路径)")
	var vis := true
	for mi in rr.display_meshes():
		vis = vis and (mi as MeshInstance3D).visible
	var labs: Array = rr.labels()
	_ok(vis and rr.display_meshes().size() == 3, "repro route lines shown with the GI route")
	var want := ["阴道", "宫颈", "子宫腔", "左输卵管", "右输卵管", "左卵巢", "右卵巢"]
	var all_l := true
	for w in want:
		all_l = all_l and labs.has(w)
	_ok(all_l, "path view labels %s" % str(labs))
	var lab_ok := true
	for rec in rr.label_nodes():
		if ((rec[0] as Label3D).global_position - pts[int(rec[1])]).length() > 0.02 or not (rec[0] as Label3D).is_visible_in_tree():
			lab_ok = false
	_ok(lab_ok, "labels placed on the route and visible")
	# 跟随宫体顶升（实例变换）
	var cav_i: int = rr.indices("main")[rr.indices("main").size() - 1]
	var tub_i: int = il[il.size() / 2]
	await _frames(2)
	var p0: Vector3 = rr.posed_points()[cav_i]
	var t0: Vector3 = rr.posed_points()[tub_i]
	var canal: Dictionary = organs.call("vagina_canal")
	organs.call("set_fundus_lift", 0.02, canal["opening_ab"], canal["cervix_ab"], canal["axis_ab"])
	await _frames(20)
	var p1: Vector3 = rr.posed_points()[cav_i]
	var t1: Vector3 = rr.posed_points()[tub_i]
	var lift: Dictionary = organs.call("debug_visible_uterus_lift")
	var sh: Vector3 = lift.get("node_shift_world", Vector3.ZERO)
	print("v0474: info fundus lift node shift %s, cavity node moved %s, tube node moved %s" % [sh, p1 - p0, t1 - t0])
	_ok(sh.length() > 0.005 and (p1 - p0).distance_to(sh) < 0.006 and (p1 - p0).length() > 0.005, "route follows the rigid uterus lift (cavity node moved %.4f m, uterus %.4f m)" % [(p1 - p0).length(), sh.length()])
	_ok((t1 - t0).length() > 0.002, "tube route follows too (%.4f m)" % (t1 - t0).length())
	var mat := (rr.display_meshes()[0] as MeshInstance3D).material_override as ShaderMaterial
	var up: PackedVector4Array = mat.get_shader_parameter("pts")
	_ok(up.size() == 32, "route line is shader-driven (pts uniform)")
	organs.call("clear_fundus_lift")
	await _frames(20)
	print("v0474: info repro route pose %.3f ms" % (float(rr.pose_usec) / 1000.0))


func _hold_until(dir: int, cond: Callable, max_frames: int) -> int:
	em.call("hold", dir)
	var n := 0
	while n < max_frames:
		await process_frame
		n += 1
		if bool(cond.call()):
			break
	em.call("hold", 0)
	return n


func _ang_to_ostia(d: Vector3, base: Vector3) -> float:
	var a := INF
	for sd in ["l", "r"]:
		a = minf(a, d.angle_to((em.call("ostium_world", sd) - base).normalized()))
	return a


func _rigid_mat(kind: String) -> ShaderMaterial:
	for mi in organs.call("viscera_meshes", kind):
		var m := (mi as MeshInstance3D).material_override as ShaderMaterial
		if m:
			return m
	return null


func _scope_checks() -> void:
	# 选择框：阴道可选
	if ui and ui.has_method("refresh_site_buttons"):
		ui.call("refresh_site_buttons")
		var b: Button = (ui.get("site_buttons") as Dictionary).get("vagina")
		_ok(b != null and not b.disabled and b.text == "阴道", "picker: 阴道 enabled")
	_ok(bool(em.call("enter", "vagina")), "enter vagina endoscope")
	if not bool(em.get("active")):
		return
	await _frames(3)
	var path = em.get("path")
	_ok(str(em.call("location_text")) == "体外", "starts outside (%s)" % em.call("location_text"))
	_ok(not bool((organs.call("repro_route")).is_shown()), "route display hidden while the endoscope is active")
	var es := float(path.get("entry_s"))
	var gates: Array = path.get("gates")
	_ok(gates.size() == 1 and str(gates[0]["id"]) == "cervix", "canal path has the cervix gate (%d gates)" % gates.size())
	var g_s := float(gates[0]["s"])
	# 入口 / 撑开
	em.call("set_depth_now", es + 0.03)
	await _frames(6)
	var dp: Vector4 = organs.get("_dilate_p")
	_ok(str(em.call("location_text")) == "阴道", "location 阴道 (%s)" % em.call("location_text"))
	_ok(dp.x > 0.0, "vagina canal dilated around the probe (_dilate_p %s)" % str(dp))
	_ok(organs.vulva.get("inserter") != null, "introitus opened by the sphere inserter")
	# 宫颈关口 前进
	em.call("set_depth_now", g_s - 0.03)
	await _frames(2)
	var b0 := int(em.get("breakthroughs"))
	var maxc := [0.0]
	await _hold_until(1, func():
		maxc[0] = maxf(maxc[0], float(em.get("gate_charge")))
		return int(em.get("breakthroughs")) > b0, 400)
	_ok(int(em.get("breakthroughs")) > b0 and maxc[0] > 0.2, "cervix: charge %.2f then breakthrough going in" % maxc[0])
	_ok(str(em.get("flash_text")) == "突破 宫颈", "breakthrough label (%s)" % str(em.get("flash_text")))
	await _frames(20)
	# 宫颈关口 退出
	em.call("set_depth_now", g_s + 0.012)
	await _frames(2)
	_ok(str(em.call("location_text")) == "宫颈" or str(em.call("location_text")) == "子宫腔", "inside cervix (%s)" % em.call("location_text"))
	b0 = int(em.get("breakthroughs"))
	var nb: int = await _hold_until(-1, func(): return int(em.get("breakthroughs")) > b0, 400)
	_ok(int(em.get("breakthroughs")) > b0, "cervix: breakthrough going out (%d frames)" % nb)
	# 宫腔：自由转向
	var cL := float(em.get("_canal_L"))
	em.call("set_depth_now", cL + 0.006)
	await _frames(3)
	_ok(bool(em.call("in_cavity")) and str(em.call("location_text")) == "子宫腔", "in uterine cavity (%s)" % em.call("location_text"))
	em.call("set_view_control", true)
	var d0: Vector3 = em.call("view_dir")
	em.call("rotate_by_pixels", Vector2(-400, 0))
	await _frames(2)
	var d1: Vector3 = em.call("view_dir")
	_ok(float(em.get("yaw")) > deg_to_rad(80.0) and rad_to_deg(d0.angle_to(d1)) > 70.0, "free rotation in the cavity (yaw %.0f°, view turned %.0f°)" % [rad_to_deg(float(em.get("yaw"))), rad_to_deg(d0.angle_to(d1))])
	_ok((em.call("tip_world") as Vector3).distance_to(em.call("cavity_base_world") + d1 * 0.006) < 0.002, "tip sits along the view direction in the cavity")
	# 顶起宫壁：选一个离两个输卵管口都远的方向
	var base: Vector3 = em.call("cavity_base_world")
	var fr: Transform3D = organs.get("_frame")
	var best := Vector3.ZERO
	var best_a := 0.0
	var t0: Vector3 = em.call("tip_tangent")
	for cand in [t0, (t0 + fr.basis.z * 0.6).normalized(), (t0 - fr.basis.z * 0.6).normalized(), (t0 + fr.basis.z).normalized(), (t0 - fr.basis.z).normalized()]:
		var a := _ang_to_ostia(cand, base)
		if a > best_a:
			best_a = a
			best = cand
	var tent_dirs := []
	for dirv in [best, (best + fr.basis.x * 0.5).normalized()]:
		em.call("set_depth_now", cL + 0.006)
		em.call("aim_at", dirv)
		await _frames(2)
		var aim: Vector3 = em.call("view_dir")
		var wd := float(em.call("wall_distance"))
		await _hold_until(1, func(): return false, 150)
		await _frames(40)   # 松手后惯性停稳（uniform 是上一帧的尖端；t144u 追目标变慢，多等）
		# t132u：宫腔里顶壁改用 scope_sph（球心留在原宫腔里、沿视线；半径伸到尖端前 HEAD_CLEAR）
		var ub: Vector4 = organs.call("scope_rigid_uniforms")["sph"]
		var c_w: Vector3 = fr * Vector3(ub.x, ub.y, ub.z)
		var cd := float(em.call("cav_depth"))
		var tipw: Vector3 = em.call("tip_world")
		var front := c_w + aim * ub.w
		var ang := rad_to_deg((front - base).normalized().angle_to(aim))
		var c_off := ((c_w - base) - aim * (c_w - base).dot(aim)).length()
		tent_dirs.append((front - base).normalized())
		_ok(float(em.get("tent")) > 0.003 and ub.w > 0.0 and ang < 15.0 and c_off < 2e-3 and (front - base).dot(aim) > wd + 0.002
			and tipw.distance_to(c_w) + float(em.get("TIP_R")) <= ub.w + 5e-4 and cd <= wd - float(em.get("HEAD_CLEAR")) + float(em.get("TENT_MAX")) + 0.002
			and (front - base).dot(aim) <= wd + float(em.get("TENT_MAX")) + 0.003,
			"advancing tents the wall toward the aim (wall %.3f, depth %.3f, tent %.4f, push front %.3f, off-aim %.1f°, centre off-axis %.4f, tip→push surface %.4f)" % [wd, cd, float(em.get("tent")), (front - base).dot(aim), ang, c_off, ub.w - tipw.distance_to(c_w)])
		var si: Dictionary = organs.get("scope_skin_info")
		_ok(not si.is_empty() and float(si.get("height", 0.0)) > 0.002, "abdominal skin bulge while tenting (h %.4f, dist %.3f)" % [float(si.get("height", 0.0)), float(si.get("dist", -1.0))])
	if tent_dirs.size() == 2:
		_ok(rad_to_deg((tent_dirs[0] as Vector3).angle_to(tent_dirs[1])) > 10.0, "tent follows the aim (%.0f° apart)" % rad_to_deg((tent_dirs[0] as Vector3).angle_to(tent_dirs[1])))
	# 帧耗时（宫腔里推）
	var acc := 0
	em.call("hold", 1)
	for i in 60:
		await process_frame
		acc += int(em.get("last_step_usec"))
	em.call("hold", 0)
	_ok(float(acc) / 60.0 < 3000.0, "vagina endoscope update %.2f ms / frame in the cavity" % (float(acc) / 60000.0))
	# 输卵管
	for sd in ["l", "r"]:
		await _tube_checks(sd)
	# 退出体外
	em.call("set_depth_now", cL + 0.004)
	await _frames(3)
	em.call("set_depth_now", 0.0)
	await _frames(10)
	_ok(str(em.call("location_text")) == "体外", "retracted back outside")
	em.call("force_off")
	await _frames(40)
	var um := _rigid_mat("uterus")
	var line: PackedVector4Array = um.get_shader_parameter("scope_line") if um else PackedVector4Array()
	_ok(not bool(em.get("active")) and (organs.get("_uter_ball") as Vector4) == Vector4.ZERO and organs.vulva.get("inserter") == null
		and (line.is_empty() or line[0].w == 0.0) and (um == null or (um.get_shader_parameter("scope_sph") as Vector4).w == 0.0),
		"exit restores (uterus ball / inserter / scope line cleared)")
	_ok(bool((organs.call("repro_route")).is_shown()) == bool(organs.call("gut_route_should_show")), "route display back after exit")
	# 子宫隐藏（摘除）→ 禁用并给原因；中途隐藏 → 退出
	organs.call("set_kind_visible", "uterus", false)
	await _frames(2)
	var why := str(load("res://scripts/interact/endoscope_sites.gd").block_reason("vagina", organs))
	_ok(why != "" and not bool(em.call("enter", "vagina")), "uterus removed/hidden → vagina site blocked (%s)" % why)
	if ui:
		ui.call("refresh_site_buttons")
		var b2: Button = (ui.get("site_buttons") as Dictionary).get("vagina")
		_ok(b2 != null and b2.disabled and b2.text.contains(why), "picker shows the reason (%s)" % (b2.text if b2 else "?"))
	organs.call("set_kind_visible", "uterus", true)
	await _frames(2)
	_ok(bool(em.call("enter", "vagina")), "re-enter after the uterus is back")
	em.call("set_depth_now", g_s + 0.02)
	await _frames(3)
	organs.call("set_kind_visible", "uterus", false)
	await _frames(3)
	_ok(not bool(em.get("active")), "hiding the uterus mid-session exits the endoscope")
	organs.call("set_kind_visible", "uterus", true)
	await _frames(2)


func _tube_checks(sd: String) -> void:
	var lr := "左输卵管" if sd == "l" else "右输卵管"
	var cL := float(em.get("_canal_L"))
	em.call("set_depth_now", cL + 0.006)
	await _frames(2)
	var base: Vector3 = em.call("cavity_base_world")
	var o_w: Vector3 = em.call("ostium_world", sd)
	var d_o := (o_w - base).normalized()
	# 偏开约 15°（朝前腹壁）再推 → 自动靠齐
	var fr: Transform3D = organs.get("_frame")
	var off := fr.basis.z - d_o * fr.basis.z.dot(d_o)
	var raw := d_o.rotated(d_o.cross(off).normalized(), deg_to_rad(15.0)) if off.length() > 1e-4 else d_o
	em.call("aim_at", raw)
	await _frames(2)
	var a0 := rad_to_deg((em.call("view_dir") as Vector3).angle_to(d_o))
	var b0 := int(em.get("breakthroughs"))
	var maxk := [0.0]
	var n: int = await _hold_until(1, func():
		maxk[0] = maxf(maxk[0], float(em.get("align_k")))
		return int(em.get("breakthroughs")) > b0, 600)
	_ok((maxk[0] > 0.8 or str(em.get("phase")) == "tube_" + sd) and a0 > 10.0, "[%s] aiming %.0f° off the ostium while pushing auto-aligns (align_k %.2f)" % [sd, a0, maxk[0]])
	_ok(str(em.get("phase")) == "tube_" + sd and int(em.get("breakthroughs")) > b0, "[%s] breakthrough into the tube (%d frames, phase %s)" % [sd, n, str(em.get("phase"))])
	_ok(str(em.get("flash_text")) == "突破 " + lr, "[%s] label %s" % [sd, str(em.get("flash_text"))])
	await _frames(10)
	_ok(str(em.call("location_text")).begins_with(lr), "[%s] location %s" % [sd, em.call("location_text")])
	# 一路推到卵巢
	await _hold_until(1, func(): return float(em.get("ovary_push")) > 0.004, 900)
	await _frames(2)
	var rr = organs.call("repro_route")
	var ovc: Vector3 = rr.skin_indices(PackedInt32Array([int(rr.ovary_idx[sd])]))[0]
	var tip: Vector3 = em.call("tip_world")
	_ok(str(em.call("location_text")) == "卵巢" and float(em.get("ovary_push")) > 0.004, "[%s] reached the ovary (%s, push %.4f)" % [sd, em.call("location_text"), float(em.get("ovary_push"))])
	var ovm: ShaderMaterial = null
	for mi in organs.call("viscera_meshes", "ovary"):
		var m := (mi as MeshInstance3D).material_override as ShaderMaterial
		if m and (m.get_shader_parameter("scope_sph") as Vector4).w > 0.0:
			ovm = m
	_ok(ovm != null and tip.distance_to(ovc) < 0.025, "[%s] tip pushes into the ovary (tip–ovary %.3f m)" % [sd, tip.distance_to(ovc)])
	var si: Dictionary = organs.get("scope_skin_info")
	_ok(not si.is_empty() and float(si.get("height", 0.0)) > 0.001, "[%s] skin bulge in the tube (h %.4f)" % [sd, float(si.get("height", 0.0))])
	# 退回宫腔
	var nb: int = await _hold_until(-1, func():
		return bool(em.call("in_cavity")) and str(em.get("phase")) == "canal", 1200)
	_ok(bool(em.call("in_cavity")) and str(em.call("location_text")) == "子宫腔", "[%s] retracting returns to cavity free mode (%d frames)" % [sd, nb])
	_ok(rad_to_deg((em.call("view_dir") as Vector3).angle_to(d_o)) < 20.0, "[%s] view still points at the ostium after backing out" % sd)
	await _frames(5)


func _finish() -> void:
	print("v0474_endoscope_vagina_check: fails=", fails)
	quit(1 if fails > 0 else 0)
