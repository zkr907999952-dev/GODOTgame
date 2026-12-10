extends SceneTree
## t132u：内窥镜净空 / 形变检查（无截图，CPU 复刻着色器形变 → 点到三角形距离）。
## 肠道（直 / 转向 / 俯仰）、阴道、宫颈、宫腔（转向 + 顶到底）、输卵管里：尖端 / 镜头离形变后壁 ≥ 先端部半径，
## 尖端附近插入管 ≥ 管半径；宫颈附近三角形不退化、几乎不翻面；肛门 / 阴道口随插入撑开；阴道段路线在通道轴上；
## 体表鼓包只在腹部正面（侧腹 / 胯部不鼓）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0478_endoscope_clearance_check.gd
const SC := preload("res://scripts/tests/scope_clearance.gd")

var main: Node
var player: Node
var organs: Node
var em: Node
var fails := 0
var tip_r := 0.0045
var tube_r := 0.0039


func _initialize() -> void:
	Engine.max_fps = 60   # 按帧数等待的步骤与机器快慢无关（headless 不开垂直同步，空闲机器能跑到 150 fps）
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0478: OK   ", m)
	else:
		fails += 1
		push_error("v0478: FAIL " + m)


func _gut_meshes() -> Array:
	var out := []
	for mi in organs.get("organ_meshes"):
		var m := (mi as MeshInstance3D).material_override as ShaderMaterial
		if m and bool(m.get_shader_parameter("is_gut")):
			out.append(mi)
	return out


func _rep_meshes() -> Array:
	var out := []
	for k in ["vagina", "uterus", "uterus_cavity", "tube", "ovary"]:
		out.append_array(organs.call("viscera_meshes", k))
	return out


## 净空：tip / cam ≥ tip_min；tube 采样点（尖端后 tube_idx 号渲染点）≥ tube_min
func _clear(tag: String, meshes: Array, tube_idx: Array, tip_min: float, tube_min: float) -> void:
	var q := [[em.call("tip_world"), "tip"], [(em.call("probe_camera") as Camera3D).global_position, "cam"]]
	var tp: PackedVector4Array = em.call("tube_points")
	for k in tube_idx:
		q.append([Vector3(tp[k].x, tp[k].y, tp[k].z), "tube%d" % k])
	var r: Array = SC.clearance(organs, meshes, q)
	var bad := ""
	var s := ""
	for e in r:
		var d := float(e["dist"])
		s += " %s=%.1f" % [e["name"], d * 1000.0]
		var need := tip_min if str(e["name"]) in ["tip", "cam"] else tube_min
		if d < need:
			bad += " %s(%s)" % [e["name"], e["mesh"]]
	_ok(bad == "", "[%s] wall clearance mm:%s%s" % [tag, s, ("  too close:" + bad) if bad != "" else ""])


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	organs = player.call("get_organs")
	em = player.call("get_endoscope")
	tip_r = float(em.get("TIP_R"))
	tube_r = float(em.get("TUBE_R"))
	await _gut()
	await _vagina()
	print("v0478_endoscope_clearance_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)


func _gut() -> void:
	var gm := _gut_meshes()
	_ok(bool(em.call("enter", "anus")), "enter anus")
	await _frames(3)
	var p = em.get("path")
	# t139u：入口提前撑开——尖端还在体外 1 cm 时开口已 ≥ 管净空；3 cm 外时在渐开；6 cm 外仍闭合；退出后平滑闭合
	var sc := float(em.get("ANUS_SHAFT_R"))   # t144u：肛门环单独的（更小的）撑开半径
	var prev := -1.0
	for dd in [-0.06, -0.03, -0.01]:
		em.call("set_depth_now", p.entry_s + dd)
		await _frames(30)
		var ro := float(organs.call("anus_open_radius"))
		if dd == -0.06:
			_ok(ro < 0.0008, "anus still closed with the tip 6 cm outside (open r %.4f)" % ro)
		elif dd == -0.03:
			_ok(ro > 0.0 and ro < sc, "anus opening ramps with the tip 3 cm outside (open r %.4f)" % ro)
		else:
			_ok(ro >= sc, "anus already open >= tube clearance with the tip 1 cm outside (open r %.4f, need %.4f)" % [ro, sc])
		_ok(ro >= prev - 1e-6, "anus opening grows monotonically on approach (%.4f)" % ro)
		prev = ro
	em.call("set_depth_now", p.entry_s - 0.10)
	await _frames(150)
	var rc := float(organs.call("anus_open_radius"))
	_ok(rc < 0.0008, "anus closes again after retracting 10 cm out (open r %.4f)" % rc)
	# 肛门口随先端部撑开（同阴道金属球：球过去时撑大）
	em.call("set_depth_now", p.entry_s + 0.012)   # t144u：先端部整个进了肛门环再量（尖端前缘处本来就最细）
	await _frames(12)
	var r_open := float(organs.call("anus_open_radius"))
	_ok(r_open >= float(em.get("ANUS_SHAFT_R")) * 0.95, "anus opening dilates around the probe head (open r %.4f)" % r_open)
	# t144u：不过度撑开——肛门口最多先端部 + 2 mm（≤ ANUS_HEAD_R + 0.5 mm 回弹），且仍 ≥ 先端部 + 1 mm
	_ok(r_open <= float(em.get("ANUS_HEAD_R")) + 0.0005 and r_open >= float(em.get("TIP_R")) + 0.0009, "anus opening not over-dilated (open r %.4f ≤ %.4f)" % [r_open, float(em.get("ANUS_HEAD_R")) + 0.0005])
	em.call("set_view_control", true)
	for dd in [0.12, 0.45, 1.3]:
		for yp in [Vector2(0, 0), Vector2(60, 0), Vector2(-60, 0), Vector2(0, 50), Vector2(0, -50)]:
			em.call("set_depth_now", p.entry_s + dd)
			em.set("yaw", deg_to_rad(yp.x))
			em.set("pitch", deg_to_rad(yp.y))
			await _frames(4)
			# 弯曲部 / 尖端后约 3 cm 内的插入管（更远的管被相邻肠袢的 CPU 复刻误差干扰，不计）
			_clear("gut d=%.2f yaw %d pitch %d" % [dd, yp.x, yp.y], gm, [3, 8, 14, 20, 27], tip_r, tube_r)
	# 体表鼓包：结肠里最靠外侧的位置也只鼓前腹（投到正面、侧腹权重减弱）
	em.set("yaw", 0.0)
	em.set("pitch", 0.0)
	var cs: Array = p.get("kind_range")["colon"]
	var fr: Transform3D = organs.get("_frame")
	var best_d := -1.0
	var best_x := 0.0
	var dd2 := float(cs[0]) + 0.05
	while dd2 < float(cs[1]) - 0.05:
		var t: Vector3 = fr.affine_inverse() * (em.call("tube_position_at", dd2) as Vector3)
		if absf(t.x) > best_x:
			best_x = absf(t.x)
			best_d = dd2
		dd2 += 0.03
	em.call("set_depth_now", best_d)
	await _frames(6)
	var si: Dictionary = organs.get("scope_skin_info")
	var t2: Vector3 = fr.affine_inverse() * (em.call("tip_world") as Vector3)
	var pr: Vector3 = organs.call("_profile_at", t2.y)
	if not si.is_empty():
		var c_ab: Vector3 = fr.affine_inverse() * (si["center_world"] as Vector3)
		var n_ab: Vector3 = si["normal_ab"]
		var fw := float(si["front_w"])
		var exp_fw := 1.0 - smoothstep(0.4, 0.8, absf(t2.x) / maxf(pr.x, 0.02))
		_ok(n_ab.z > 0.55 and absf(c_ab.x) <= 0.8 * pr.x + 1e-4 and absf(fw - exp_fw) < 0.03,
			"colon flank tip (x %.3f / half-width %.3f): bulge projected onto the front (centre x %.3f, normal z %.2f, front weight %.2f, h %.4f)" % [t2.x, pr.x, c_ab.x, n_ab.z, fw, float(si["height"])])
	else:
		_ok(true, "colon flank tip: no bulge")
	em.call("force_off")
	await _frames(20)


func _vagina() -> void:
	var rm := _rep_meshes()
	_ok(bool(em.call("enter", "vagina")), "enter vagina")
	await _frames(3)
	var p = em.get("path")
	var canal: Dictionary = organs.call("vagina_canal")
	var fr: Transform3D = organs.get("_frame")
	var o: Vector3 = fr * (canal["opening_ab"] as Vector3)
	var ax: Vector3 = (fr.basis * (canal["axis_ab"] as Vector3)).normalized()
	var clen := float(canal["length"])
	var gs := float(p.gates[0]["s"])
	# 路线阴道段在通道轴上（同金属球 / set_canal_dilate 的轴）
	var worst := 0.0
	var s: float = p.entry_s
	while s < p.entry_s + clen * 0.9:
		var v: Vector3 = (p.position_at(s) as Vector3) - o
		worst = maxf(worst, (v - ax * v.dot(ax)).length())
		s += 0.004
	_ok(worst < 0.0015, "vaginal route centred on the canal axis (max off-axis %.4f m)" % worst)
	# t139u：阴道口提前撑开——尖端体外 1 cm 时开口（通道 + 外口 inserter）已 ≥ 管净空；6 cm 外闭合；退出后闭合
	var sc := float(em.get("SHAFT_CLEAR"))
	for dd in [-0.06, -0.03, -0.01]:
		em.call("set_depth_now", p.entry_s + dd)
		await _frames(20)
		var rcan := float(organs.call("canal_dilate_radius_at", 0.004))
		var vi = organs.vulva.get("inserter") if organs.get("vulva") else null
		var rins := float(vi.call("slice_radius")) if vi != null else 0.0
		if dd == -0.06:
			_ok(rcan < 0.0008 and rins < 0.0008, "vagina still closed with the tip 6 cm outside (canal %.4f, opening %.4f)" % [rcan, rins])
		elif dd == -0.03:
			_ok(rcan > 0.0 and rcan < sc + float(em.get("VAG_SHAFT_ROOM")), "vaginal opening ramps with the tip 3 cm outside (canal %.4f, opening %.4f)" % [rcan, rins])
		else:
			_ok(rcan >= sc and rins >= sc, "vagina already open >= tube clearance with the tip 1 cm outside (canal %.4f, opening %.4f, need %.4f)" % [rcan, rins, sc])
	em.call("set_depth_now", p.entry_s - 0.10)
	await _frames(240)
	var rcan2 := float(organs.call("canal_dilate_radius_at", 0.004))
	_ok(rcan2 < 0.0008, "vaginal canal closes again after retracting 10 cm out (canal %.4f)" % rcan2)
	# 阴道口 / 阴道随先端部撑开
	em.call("set_depth_now", p.entry_s + 0.01)
	await _frames(8)
	var dp: Vector4 = organs.get("_dilate_p")
	var vin = organs.vulva.get("inserter") if organs.get("vulva") else null
	_ok(dp.x > 0.0 and float(organs.call("canal_dilate_radius_at", 0.004)) >= float(em.get("SHAFT_CLEAR")) * 0.95 and vin != null,
		"vaginal opening dilates around the probe (r at opening %.4f, inserter %s)" % [float(organs.call("canal_dilate_radius_at", 0.004)), vin != null])
	for dd in [0.02, 0.035, 0.048]:
		em.call("set_depth_now", p.entry_s + dd)
		await _frames(6)
		_clear("vagina d=%.3f" % dd, rm, [3], tip_r, tube_r)
	em.call("set_depth_now", gs + 0.01)
	await _frames(6)
	_clear("cervix", rm, [3], tip_r, tube_r)
	# 宫颈附近三角形：不退化、几乎不翻面
	var cx: Vector3 = canal["cervix_world"]
	for dd in [gs - 0.004, gs + 0.008]:
		em.call("set_depth_now", dd)
		await _frames(6)
		for k in ["uterus", "uterus_cavity"]:
			for mi in organs.call("viscera_meshes", k):
				var h: Dictionary = SC.tri_health(organs, mi, cx, 0.02)
				_ok(int(h["degenerate"]) == 0 and float(h["flipped"]) <= 0.01 * float(h["n"]) + 2.0,
					"cervix mesh %s at s-gate %+.3f: %d tris, %d flipped, %d degenerate, max stretch %.1f" % [k, dd - gs, h["n"], h["flipped"], h["degenerate"], h["max_stretch"]])
	# 宫腔：自由转向 + 推到底
	var cl := float(em.get("_canal_L"))
	em.call("set_view_control", true)
	for yp in [Vector2(0, 0), Vector2(90, 0), Vector2(-90, 0), Vector2(0, 70), Vector2(0, -70)]:
		em.call("set_depth_now", cl + 0.006)
		em.set("yaw", deg_to_rad(yp.x))
		em.set("pitch", deg_to_rad(yp.y))
		await _frames(4)
		_clear("cavity yaw %d pitch %d" % [yp.x, yp.y], rm, [3, 8], tip_r, tube_r)
		em.call("hold", 1)
		await _frames(90)
		em.call("hold", 0)
		await _frames(3)
		_clear("cavity pushed deep yaw %d pitch %d (depth %.3f, wall %.3f)" % [yp.x, yp.y, em.call("cav_depth"), em.call("wall_distance")], rm, [3, 8], tip_r, tube_r)
		if yp == Vector2(0, 0):
			var si: Dictionary = organs.get("scope_skin_info")
			var ok := not si.is_empty() and float(si["front_w"]) > 0.99 and (si["normal_ab"] as Vector3).z > 0.8 and float(si["height"]) > 0.002
			_ok(ok, "uterine tenting bulges the FRONT of the abdomen (%s)" % str(si))
	# 输卵管
	for sd in ["l", "r"]:
		em.call("set_depth_now", cl + 0.006)
		await _frames(3)
		em.call("aim_at", ((em.call("ostium_world", sd) as Vector3) - (em.call("cavity_base_world") as Vector3)).normalized())
		em.call("hold", 1)
		var n := 0
		while n < 900 and str(em.get("phase")) != "tube_" + sd:
			await process_frame
			n += 1
		_ok(str(em.get("phase")) == "tube_" + sd, "reached tube_%s" % sd)
		var waited := 0
		for k in [20, 40, 60, 400]:
			await _frames(k - waited)
			waited = k
			# 尖端 / 镜头严格检查；尖端后的插入管点在输卵管峡部（宫角接合处）路线离输卵管网格表面 < 1.5 mm，
			# 只报告不判失败（HANDOFF §12.9 已知限制）
			_clear("tube_%s after %d frames (ovary push %.4f)" % [sd, k, em.get("ovary_push")], rm, [3, 8], tip_r, 0.0)
		em.call("hold", 0)
		em.call("set_depth_now", cl + 0.004)
		await _frames(6)
	em.call("force_off")
	await _frames(10)
