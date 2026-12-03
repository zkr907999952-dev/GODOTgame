extends "res://scripts/tests/v0448_check.gd"
## 0.4.35：插球卡顿优化（蒙皮缓存、宫腔钳制缓存、鼓包脏标记、外口重建限频、uniform 帧末合并）。
## 只量渲染状态：可见网格实例变换、真实材质 uniform、外口网格提交次数和帧耗时。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0449_check.gd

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
		print("v0449_check: fails=", fails)
		quit(1)
		return
	await _check_caches_and_frame_cost()
	print("v0449_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _max_diff(a: PackedVector3Array, b: PackedVector3Array) -> float:
	if a.size() != b.size():
		return 99.0
	var m := 0.0
	for i in a.size():
		m = maxf(m, a[i].distance_to(b[i]))
	return m


func _avg_frame_ms(n: int, drv: Callable) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		drv.call(i)
		await process_frame
	return float(Time.get_ticks_usec() - t0) / float(n) / 1000.0


func _check_caches_and_frame_cost() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var sec := _section()
	if sec:
		sec.call("set_visible_on", true)
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	# 0.4.36：触底点要在球整个进宫腔、宫体拉直后量（可见宫底在宫腔深处）；宫体沿杆轴拉直，
	# 腹壁鼓包要杆朝腹壁摆（55°）才顶得到前腹壁。
	_place(ctl, cerv + r + 0.004)
	_push(ctl, cerv + r + 0.004, 8)
	var contact := float(ctl.call("fundus_contact_depth"))
	# 1) 顶升后：缓存的可见宫腔点 = 清缓存后重算；且就是可见实例变换作用在未顶升蒙皮上的结果。
	_place(ctl, contact + 0.03, deg_to_rad(55.0), 0.0)
	_push(ctl, contact + 0.03, 6)
	await _frames(3)
	var cav: MeshInstance3D = org.call("viscera_meshes", "uterus_cavity")[0]
	var ut: MeshInstance3D = org.call("viscera_meshes", "uterus")[0]
	var lifted_a: PackedVector3Array = org.call("_posed_organ_world", cav, true)
	var lifted_b: PackedVector3Array = org.call("_posed_organ_world", cav, true)
	org.set("_skin_cache", {})
	org.set("_skin_src", {})
	var lifted_c: PackedVector3Array = org.call("_posed_organ_world", cav, true)
	var rest_c: PackedVector3Array = org.call("_posed_organ_world", cav, false)
	var skel: Node3D = org.get("_skel")
	var extra: Transform3D = cav.global_transform * skel.global_transform.affine_inverse()
	var d_cache := maxf(_max_diff(lifted_a, lifted_c), _max_diff(lifted_b, lifted_c))
	var d_inst := _max_diff(extra * rest_c, lifted_c)
	print("v0449 skin cache diff=%.6f mm  instance diff=%.6f mm  lift=%.1f mm" % [d_cache * 1000.0, d_inst * 1000.0, float(org.get("_fundus_lift")) * 1000.0])
	_ok(d_cache < 1e-7, "cached skinning equals a fresh skin (%.6f mm)" % (d_cache * 1000.0))
	_ok(d_inst < 1e-6 and float(org.get("_fundus_lift")) > 0.005, "cached cavity follows the visible lifted instance transform")
	# 改返回值不能污染缓存。
	lifted_a[0] = Vector3(9, 9, 9)
	var lifted_d: PackedVector3Array = org.call("_posed_organ_world", cav, true)
	_ok(lifted_d[0].distance_to(lifted_c[0]) < 1e-7, "caller edits do not leak into the skin cache")
	# 采样版与整网同一批顶点（顺序一致）。
	var step := 9
	var sub: PackedVector3Array = org.call("_posed_organ_world_step", cav, true, step)
	var sub_ref := PackedVector3Array()
	for i in range(0, lifted_c.size(), step):
		sub_ref.append(lifted_c[i])
	_ok(_max_diff(sub, sub_ref) < 1e-7, "sampled skin matches every %d-th vertex of the full skin" % step)
	# 2) 钳制缓存：同输入复用；换半径/轴立即失效，结果与清缓存后一致。
	var op: Vector3 = ctl.call("_opening_world")
	var ax: Vector3 = ctl.call("rod_axis_world")
	var c1 := float(org.call("cavity_ball_center_cap", op, ax, r, true))
	var c2 := float(org.call("cavity_ball_center_cap", op, ax, r * 0.5, true))
	org.set("_cap_memo_key", [])
	var c2b := float(org.call("cavity_ball_center_cap", op, ax, r * 0.5, true))
	org.set("_cap_memo_key", [])
	var c1b := float(org.call("cavity_ball_center_cap", op, ax, r, true))
	print("v0449 cap r=%.2f mm -> %.2f / r/2 -> %.2f" % [r * 1000.0, c1 * 1000.0, c2 * 1000.0])
	_ok(absf(c1 - c1b) < 1e-7 and absf(c2 - c2b) < 1e-7 and c2 > c1, "cavity cap cache invalidates on radius change")
	# 球仍在宫腔内（可见宫腔量）。
	var enc: Dictionary = org.call("debug_ball_cavity_enclosure", ctl.call("tip_world"), r, op, ax)
	_ok(bool(enc.get("inside", false)), "ball stays inside the visible cavity while lifted (gap=%.2f mm)" % (float(enc.get("gap", 99.0)) * 1000.0))
	# 3) 鼓包脏标记：静止时复用测量，皮肤材质上的鼓包不变；再顶升时重新测量且鼓包跟着变。
	ctl.set("dragging", false)
	await _frames(10)
	var m0 := int(org.get("belly_measures"))
	var s0 := int(org.get("belly_measure_skips"))
	var bu0: Dictionary = org.call("debug_belly_bulge_uniform")
	await _frames(30)
	var bu1: Dictionary = org.call("debug_belly_bulge_uniform")
	var dm := int(org.get("belly_measures")) - m0
	var ds := int(org.get("belly_measure_skips")) - s0
	print("v0449 idle belly measures=%d skips=%d over %.2f -> %.2f mm" % [dm, ds, float(bu0["over"]) * 1000.0, float(bu1["over"]) * 1000.0])
	_ok(ds > dm, "idle frames reuse the belly measurement (measures=%d skips=%d)" % [dm, ds])
	_ok(absf(float(bu1["over"]) - float(bu0["over"])) < 0.0005 and float(bu1["over"]) > 0.001, "idle bulge stays on the skin material")
	ctl.set("dragging", true)
	m0 = int(org.get("belly_measures"))
	_place(ctl, contact + 0.006, deg_to_rad(55.0), 0.0)
	_push(ctl, contact + 0.006, 8)
	await _frames(40)
	var bu2: Dictionary = org.call("debug_belly_bulge_uniform")
	print("v0449 lower lift over=%.2f mm (measures +%d)" % [float(bu2["over"]) * 1000.0, int(org.get("belly_measures")) - m0])
	_ok(int(org.get("belly_measures")) > m0 and absf(float(bu2["over"]) - float(bu1["over"])) > 0.0005, "moving the uterus re-measures and changes the skin bulge")
	# 4) uniform 帧末合并：每帧最多 flush 一次；渲染用的材质值 = 当前状态；宫体材质仍被清零。
	var f0 := int(org.get("uniform_flushes")) + int(org.get("uniform_flush_skips"))
	var dil_ms := await _avg_frame_ms(30, func(i): ctl.call("apply_desired_depth", contact + 0.03 + 0.02 * sin(i * 0.3), 0.016))
	var nf := int(org.get("uniform_flushes")) + int(org.get("uniform_flush_skips")) - f0
	_ok(nf <= 31, "dilate uniforms flushed at most once per frame (%d in 30 frames)" % nf)
	var vag_ok := true
	var ut_ok := true
	for mi in org.get("organ_meshes"):
		var kind := str((mi as Node).get_meta("organ_kind", ""))
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		if kind == "vagina":
			vag_ok = vag_ok and mat.get_shader_parameter("dilate_p") == org.get("_dilate_p") and mat.get_shader_parameter("canal_os_now") == org.get("_canal_os_now")
		elif kind == "uterus" or kind == "uterus_cavity":
			# 0.4.36：宫体/宫腔只保留被球撑开（uter_ball），内脏/腹壁跟随仍须为 0。
			var bf = mat.get_shader_parameter("belly_follow")
			var vk = mat.get_shader_parameter("viscera_k")
			ut_ok = ut_ok and (bf == null or (bf as Vector4) == Vector4.ZERO) and (vk == null or (vk as Vector3) == Vector3.ZERO)
	_ok(vag_ok, "vagina material carries this frame's dilate/canal-stretch values")
	_ok(ut_ok, "uterus materials stay free of shader displacement")
	# 5) 外口：静止时不再每帧整片重建，且外口仍贴合插入物包络（≤ 0.2 mm）。
	ctl.set("dragging", false)
	_place(ctl, -0.03)
	await _frames(10)
	ctl.set("dragging", true)
	for i in 120:
		ctl.call("apply_desired_depth", -0.03 + (cerv + r * 0.5 + 0.03) * float(i) / 119.0, 0.016)
		await process_frame
	ctl.set("dragging", false)
	var vf = org.get("vulva")
	await _frames(6)
	var k0 := int(vf.get("commits"))
	await _frames(60)
	var kn := int(vf.get("commits")) - k0
	var ins = vf.get("inserter")
	var env: Dictionary = ins.call("envelope") if ins != null else {}
	var hx_err := absf(float(vf.get("_intro_hx")) - float(env.get("half_x", vf.get("_intro_hx"))))
	print("v0449 vulva commits at rest=%d/60 frames, hx err=%.3f mm" % [kn, hx_err * 1000.0])
	_ok(kn <= 15, "labia mesh is not rebuilt every frame at rest (%d/60)" % kn)
	_ok(hx_err <= 0.0002, "introitus still matches the inserter envelope (%.3f mm)" % (hx_err * 1000.0))
	# 6) 帧耗时（headless 桌面 CPU）：顶升拖动 < 16 ms，球在体外 < 8 ms。
	_place(ctl, contact + 0.03)
	_push(ctl, contact + 0.03, 4)
	ctl.set("dragging", true)
	await _frames(6)
	var lift_ms := await _avg_frame_ms(90, func(i): ctl.call("apply_desired_depth", contact + 0.03 + 0.03 * sin(i * 0.2), 0.016))
	ctl.set("dragging", false)
	_place(ctl, -0.03)
	await _frames(10)
	var out_ms := await _avg_frame_ms(60, func(_i): pass)
	print("v0449 frame ms: ball out=%.1f lifted drag=%.1f (dilate drag %.1f)" % [out_ms, lift_ms, dil_ms])
	_ok(lift_ms < 16.0, "lifted drag frame under 16 ms (%.1f)" % lift_ms)
	_ok(out_ms < 8.0, "ball-out frame under 8 ms (%.1f)" % out_ms)
	if sec:
		sec.call("set_visible_on", false)
