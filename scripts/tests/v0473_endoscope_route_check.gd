extends SceneTree
## t121u / t123u：内窥镜全程路线（肛门 ↔ 嘴）、关口（回盲瓣 / 幽门 / 喉部）阻力 + 蓄力 + 突破（两个方向、两个插入位置）、
## 张嘴、口腔插入从肛门穿出（肛门扩张）、各肠管撑开、体表鼓包强度、弯曲部、退出复原、经典小肠布局、耗时。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0473_endoscope_route_check.gd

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
		print("v0473: OK   ", m)
	else:
		fails += 1
		push_error("v0473: FAIL " + m)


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
	_ok(em != null and organs != null, "endoscope + organs exist")
	if em == null:
		_finish()
		return
	_ok(absf(float(em.get("SPOT_ENERGY")) - 0.8) < 1e-6 and absf(float(em.get("SPOT_DECAY")) - 0.4) < 1e-6, "t132u soft probe light (SPOT_ENERGY 0.8, decay 0.4)")
	_ok(float(organs.get("SCOPE_SKIN_H")) >= 0.0105 and float(organs.get("SCOPE_SKIN_R")) >= 0.04, "skin bulge stronger / wider (h %.3f r %.3f)" % [float(organs.get("SCOPE_SKIN_H")), float(organs.get("SCOPE_SKIN_R"))])
	await _site_checks("anus")
	await _site_checks("mouth")
	await _bend_checks()
	await _classic_checks()
	_finish()


func _cat(lt: String) -> String:
	if lt.begins_with("回肠"):
		return "回肠"
	if lt.begins_with("空肠"):
		return "空肠"
	if lt.begins_with("回盲部"):
		return "回盲部"
	if lt.find("结肠") >= 0 or lt.begins_with("直肠") or lt.begins_with("肛"):
		return "大肠"
	return lt


func _site_checks(site: String) -> void:
	_ok(bool(em.call("enter", site)), "[%s] enter" % site)
	await _frames(3)
	var path = em.get("path")
	var L := float(em.call("path_length"))
	_ok(L > 2.5 and L < 4.2 and bool(path.call("has_exit")), "[%s] full route with exit, length %.2f m" % [site, L])
	# 连续：沿路径 5 mm 采样，相邻点距离 < 2 cm（体内节点间距 8 mm）
	var mx := 0.0
	var prev: Vector3 = path.call("position_at", 0.0)
	var s := 0.005
	while s <= L:
		var p: Vector3 = path.call("position_at", s)
		mx = maxf(mx, p.distance_to(prev))
		prev = p
		s += 0.005
	_ok(mx < 0.02, "[%s] route continuous (max 5 mm-step gap %.4f m)" % [site, mx])
	# 关口
	var gates: Array = path.get("gates")
	var labels := []
	for g in gates:
		labels.append(str(g["label"]))
	var want := ["回盲瓣", "幽门", "喉部"] if site == "anus" else ["喉部", "幽门", "回盲瓣"]
	_ok(labels == want, "[%s] gates in order %s" % [site, str(labels)])
	# 位置文字顺序
	var seq: Array = []
	s = 0.0
	while s <= L + 1e-4:
		em.call("set_depth_now", s)
		var c := _cat(str(em.call("location_text")))
		if seq.is_empty() or seq[seq.size() - 1] != c:
			seq.append(c)
		s += 0.01
	var order := ["体外", "大肠", "盲肠", "回盲部", "回肠", "空肠", "十二指肠", "胃", "食管", "咽喉", "口腔", "体外"]
	if site == "mouth":
		order = ["体外", "口腔", "咽喉", "食管", "胃", "十二指肠", "空肠", "回肠", "回盲部", "盲肠", "大肠", "体外"]
	var k := 0
	for c in seq:
		if k < order.size() and c == order[k]:
			k += 1
	_ok(k == order.size(), "[%s] labels follow %s (got %s)" % [site, str(order), str(seq)])
	em.call("set_depth_now", L)
	_ok(str(em.call("location_text")) == "体外", "[%s] tip out of the %s at the end" % [site, "mouth" if site == "anus" else "anus"])
	# 关口：每个关口都测往前（深处）和往回
	for gi in gates.size():
		await _gate_checks(site, gates, gi)
	# 按住穿关口（恒速 + 突破）
	var g0s := float(gates[0]["s"])
	em.call("set_depth_now", g0s - 0.03)
	var b0 := int(em.get("breakthroughs"))
	em.call("hold", 1)
	var hs := 0.0
	for i in 900:
		await process_frame
		if int(em.get("breakthroughs")) > b0:
			break
	hs = float(em.get("hold_time"))
	em.call("hold", 0)
	_ok(int(em.get("breakthroughs")) > b0, "[%s] holding 前进 breaks through %s (after %.2f s)" % [site, str(gates[0]["label"]), hs])
	# 张嘴
	await _mouth_checks(site, path)
	# 口腔插入：从肛门穿出
	if site == "mouth":
		var ex := float(path.get("exit_s"))
		em.call("set_depth_now", ex - 0.03)
		await _frames(10)
		_ok(float(organs.get("anus_mix")) > 0.5 and bool(organs.get("anus_shaft_inward")), "[mouth] probe nearing the anus from inside dilates it (inward shaft)")
		em.call("set_depth_now", ex + 0.06)
		await _frames(20)
		var r_open := float(organs.call("anus_open_radius"))
		_ok(r_open > float(em.get("TUBE_R")), "[mouth] tube out of the anus keeps it dilated (open r %.4f)" % r_open)
		var tip: Vector3 = em.call("tip_world")
		var a: Vector3 = organs.call("anus_world")
		var ax: Vector3 = organs.call("anus_axis_world")
		_ok((a - tip).dot(ax) > 0.04, "[mouth] tip protrudes out of the anus (%.3f m)" % (a - tip).dot(ax))
		# 各肠管撑开：尖端在小肠 → 食管 / 胃整段撑开，小肠按尖端
		var rs: Array = path.get("kind_range")["small_intestine"]
		em.call("set_depth_now", 0.5 * (float(rs[0]) + float(rs[1])))
		await _frames(2)
		var tu: Dictionary = organs.call("scope_tube_uniforms")
		var e4: Vector4 = tu.get("esophagus", Vector4.ZERO)
		var st4: Vector4 = tu.get("stomach", Vector4.ZERO)
		var si4: Vector4 = tu.get("small_intestine", Vector4.ZERO)
		_ok(e4.w > 0.5 and absf(e4.x) >= 999.0 and st4.w > 0.5 and absf(st4.x) >= 999.0, "[mouth] esophagus / stomach fully dilated behind the tip")
		_ok(si4.w > 0.5 and absf(si4.x) < 100.0 and not tu.has("colon"), "[mouth] small intestine dilated up to the tip, colon not yet (%s)" % si4)
		var ok_mat := false
		for mi in organs.call("viscera_meshes", "esophagus"):
			var m := (mi as MeshInstance3D).material_override as ShaderMaterial
			if m and (m.get_shader_parameter("scope_tube") as Vector4).w > 0.5:
				ok_mat = true
		_ok(ok_mat, "[mouth] esophagus material receives scope_tube")
	# 耗时（深处按住前进）
	em.call("set_depth_now", L * 0.55)
	var acc := 0
	var t0 := Time.get_ticks_usec()
	em.call("hold", 1)
	for i in 60:
		await process_frame
		acc += int(em.get("last_step_usec"))
	em.call("hold", 0)
	var fm := float(Time.get_ticks_usec() - t0) / 60000.0
	_ok(float(acc) / 60.0 < 3000.0, "[%s] endoscope update %.2f ms / frame" % [site, float(acc) / 60000.0])
	if DisplayServer.get_name() == "headless":
		_ok(fm < 40.0, "[%s] whole headless frame %.2f ms" % [site, fm])
	# 退出复原
	em.call("set_depth_now", L)
	await _frames(30)
	em.call("force_off")
	await _frames(60)
	_ok(not bool(em.call("is_active")), "[%s] exit" % site)
	_ok(float(organs.get("anus_mix")) == 0.0 and float(organs.call("anus_open_radius")) < 0.002 and not bool(organs.get("anus_shaft_inward")), "[%s] anus restored" % site)
	_ok((organs.call("scope_tube_uniforms") as Dictionary).is_empty() and (organs.call("scope_state_uniforms")[1] as Vector4) == Vector4.ZERO, "[%s] scope uniforms cleared" % site)
	_ok(float(em.get("mouth_open")) == 0.0 and float(em.call("mouth_bone_offset", "C_Dlip")) < 1e-5, "[%s] mouth closed / lip bones at rest" % site)


func _push_until(dir: int, max_steps: int) -> int:
	var b0 := int(em.get("breakthroughs"))
	for i in max_steps:
		em.call("advance", 0.015 * float(dir))
		await _frames(4)
		if int(em.get("breakthroughs")) > b0:
			return i + 1
	return -1


func _gate_checks(site: String, gates: Array, gi: int) -> void:
	var g_s := float(gates[gi]["s"])
	var lab := str(gates[gi]["label"])
	# 往深处：停在关口前，蓄力，尖端最多蹭 GATE_CREEP
	em.call("set_depth_now", g_s - 0.04)
	await _frames(2)
	em.call("advance", 0.09)
	await _frames(40)
	var d := float(em.get("depth"))
	var ch := float(em.get("gate_charge"))
	_ok(d < g_s - 0.006 + 0.0061 and d > g_s - 0.012 and ch > 0.1, "[%s] %s blocks forward (tip %.4f before gate, charge %.2f)" % [site, lab, g_s - d, ch])
	_ok(str(em.call("gate_label")) == lab, "[%s] %s tension label (%s)" % [site, lab, str(em.call("gate_label"))])
	var r1 := (organs.call("scope_state_uniforms")[1] as Vector4).w
	em.call("set_depth_now", d)   # 同一深度、蓄力清零
	var r0 := (organs.call("scope_state_uniforms")[1] as Vector4).w
	_ok(r1 > r0 * 1.05, "[%s] %s strain grows the squeeze sphere (charged %.4f vs uncharged %.4f)" % [site, lab, r1, r0])
	# 回到蓄力状态继续测衰减
	em.call("advance", 0.04)
	await _frames(20)
	ch = float(em.get("gate_charge"))
	if ui:
		var ov: Control = ui.get("gate_overlay")
		_ok(ov != null and str(ov.get("label")) == lab and float(ov.get("charge")) > 0.05, "[%s] %s ring / charge overlay shown" % [site, lab])
	# 不推 → 衰减
	await _frames(30)
	_ok(float(em.get("gate_charge")) < ch, "[%s] %s charge decays when not pushing (%.2f → %.2f)" % [site, lab, ch, float(em.get("gate_charge"))])
	em.call("set_depth_now", g_s - 0.03)
	await _frames(2)
	var n_f: int = await _push_until(1, 40)
	_ok(n_f > 0, "[%s] %s breakthrough forward after %d wheel steps" % [site, lab, n_f])
	_ok(str(em.get("flash_text")) == "突破 " + lab and float(em.get("pop_t")) > 0.0 and float(em.get("shake_t")) > 0.0, "[%s] %s flash「%s」+ pop + shake" % [site, lab, str(em.get("flash_text"))])
	var r_pop := (organs.call("scope_state_uniforms")[1] as Vector4).w
	await _frames(30)
	_ok(float(em.get("depth")) > g_s + 0.015, "[%s] %s lurched past the gate (%.3f past)" % [site, lab, float(em.get("depth")) - g_s])
	var r_after := (organs.call("scope_state_uniforms")[1] as Vector4).w
	_ok(r_pop > r_after * 1.05 or r_pop > r0 * 1.2, "[%s] %s ring pop dilation (%.4f vs settled %.4f)" % [site, lab, r_pop, r_after])
	# 往回：阻力更小
	em.call("set_depth_now", g_s + 0.04)
	await _frames(2)
	var n_b: int = await _push_until(-1, 40)
	await _frames(30)
	_ok(n_b > 0 and n_b < n_f, "[%s] %s retract breakthrough easier (%d vs %d steps)" % [site, lab, n_b, n_f])
	_ok(float(em.get("depth")) < g_s - 0.015, "[%s] %s retracted through" % [site, lab])


func _mouth_checks(site: String, path) -> void:
	var sr: Dictionary = path.get("seg_range")
	em.call("set_depth_now", float(path.get("entry_s")) - 0.04 if site == "mouth" else 0.5)
	await _frames(40)
	_ok(float(em.get("mouth_open")) == 0.0, "[%s] mouth closed while the tube is not in the mouth" % site)
	var d_m := float(path.get("entry_s")) + 0.03 if site == "mouth" else float(sr["oral_cavity"][1])
	em.call("set_depth_now", d_m)
	await _frames(40)
	var off := float(em.call("mouth_bone_offset", "C_Dlip"))
	var offu := float(em.call("mouth_bone_offset", "C_Ulip"))
	_ok(float(em.get("mouth_open")) > 0.99 and off > 0.010 and offu > 0.002, "[%s] mouth opens with the tube in the oral cavity (lower lip %.4f m, upper %.4f m)" % [site, off, offu])
	if site == "anus":
		em.call("set_depth_now", float(em.call("path_length")))
		await _frames(5)
		var tip: Vector3 = em.call("tip_world")
		var m0: Vector3 = path.call("position_at", float(path.get("exit_s")))
		_ok(tip.distance_to(m0) > 0.10, "[anus] probe protrudes out of the mouth (%.3f m)" % tip.distance_to(m0))
		_ok(float(em.get("mouth_open")) > 0.99, "[anus] mouth stays open while the tube passes")
	em.call("set_depth_now", float(path.get("entry_s")) - 0.04 if site == "mouth" else 0.5)
	await _frames(40)
	_ok(float(em.get("mouth_open")) == 0.0 and float(em.call("mouth_bone_offset", "C_Dlip")) < 1e-5, "[%s] mouth closes after the tube leaves" % site)


func _bend_checks() -> void:
	_ok(bool(em.call("enter", "anus")), "[bend] enter")
	await _frames(3)
	var path = em.get("path")
	var cs: Array = path.get("kind_range")["colon"]
	var d := float(cs[0]) + 0.6 * (float(cs[1]) - float(cs[0]))
	em.call("set_depth_now", d)
	await _frames(3)
	var r_straight := (organs.call("scope_state_uniforms")[1] as Vector4).w
	var t_straight: Vector3 = em.call("tip_world")
	em.call("set_view_control", true)
	em.set("yaw", deg_to_rad(60.0))
	await _frames(3)
	var tip: Vector3 = em.call("tip_world")
	var straight: Vector3 = em.call("tip_world_straight")
	var off := tip.distance_to(straight)
	# t132u：弯曲侧移按肠腔半径限幅（尖端 / 镜头不出腔），只要求明显侧移
	_ok(off > 0.004 and straight.distance_to(t_straight) < 2e-3, "[bend] tip bends sideways %.3f m toward the view" % off)
	var vd: Vector3 = em.call("view_dir")
	_ok((tip - straight).normalized().dot(vd) > 0.2, "[bend] bend goes toward the view direction")
	var cam: Camera3D = em.call("probe_camera")
	var spot: Light3D = em.call("probe_light")
	_ok(cam.global_position.distance_to(tip) < 0.002 and spot.global_position.distance_to(tip) < 0.01, "[bend] camera + light at the bent tip")
	var pts: PackedVector4Array = em.call("tube_points")
	var p0 := Vector3(pts[0].x, pts[0].y, pts[0].z)
	var gap := 0.0
	for i in range(1, 40):
		gap = maxf(gap, Vector3(pts[i].x, pts[i].y, pts[i].z).distance_to(Vector3(pts[i - 1].x, pts[i - 1].y, pts[i - 1].z)))
	_ok(p0.distance_to(tip) < 1e-4 and gap < 0.01, "[bend] tube render follows the bent tip (smooth, max gap %.4f)" % gap)
	var u: Vector4 = organs.call("scope_state_uniforms")[1]
	var fr: Transform3D = organs.get("_frame")
	var c_w := fr * Vector3(u.x, u.y, u.z)
	# t132u：球心可往视线方向挪 ≤ r - HEAD_CLEAR（视线侧撑得更开），尖端仍在球内且离球面 ≥ HEAD_CLEAR
	var c_off := c_w.distance_to(tip)
	_ok(c_off <= maxf(u.w - float(em.get("HEAD_CLEAR")), 0.0) + 1e-4 and (c_w - tip).dot(vd) >= -1e-4 and u.w > r_straight * 1.1, "[bend] wall push around the bent tip (shifted %.4f toward the view) and stronger (r %.4f vs %.4f)" % [c_off, u.w, r_straight])
	em.set("yaw", deg_to_rad(20.0))
	await _frames(2)
	var u_small: Vector4 = organs.call("scope_state_uniforms")[1]
	_ok(u_small.w < u.w and u_small.w > r_straight, "[bend] more bend = more dilation (%.4f < %.4f)" % [u_small.w, u.w])
	em.set("yaw", deg_to_rad(60.0))
	await _frames(2)
	var inf: Dictionary = organs.get("scope_skin_info")
	if not inf.is_empty():
		_ok((inf["center_world"] as Vector3).distance_to(tip) < 0.1, "[bend] skin bulge computed from the bent tip")
	em.call("reset_view_dir")
	await _frames(2)
	var dr := (em.call("tip_world") as Vector3).distance_to(em.call("tip_world_straight"))
	_ok(dr < 1e-4, "[bend] reset view → tube straight again (%.6f, yaw %.3f pitch %.3f)" % [dr, float(em.get("yaw")), float(em.get("pitch"))])
	em.call("force_off")
	await _frames(10)


func _classic_checks() -> void:
	var prev_mode := str(organs.get("si_mode"))
	organs.call("set_si_mode", "classic")
	await _frames(3)
	_ok(bool(em.call("enter", "anus")), "[classic SI] enter")
	await _frames(3)
	var path = em.get("path")
	var labels := []
	if path:
		for g in path.get("gates"):
			labels.append(str(g["label"]))
	_ok(labels == ["回盲瓣", "幽门", "喉部"], "[classic SI] gates %s" % str(labels))
	_ok(path != null and path.get("route") == organs.call("gut_route"), "[classic SI] path uses the active SI layout route")
	organs.call("set_si_mode", "realistic")
	await _frames(3)
	_ok(not bool(em.call("is_active")), "[classic SI] switching the SI layout mid-session exits the endoscope")
	organs.call("set_si_mode", prev_mode)
	await _frames(3)


func _finish() -> void:
	print("v0473_endoscope_route_check: fails=", fails)
	quit(1 if fails > 0 else 0)
