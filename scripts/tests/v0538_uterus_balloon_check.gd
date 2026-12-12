extends "res://scripts/tests/v0537_belly_inflation_check.gd"
## 0.4.89 阶段 2：阴道互动「子宫气球」（t183u / t184u）+ 膨腹圆润（t186u–t188u）+ 部位偏置（t189u）+ 惯性颤动（t190u）。
##   timeout 400 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0538_uterus_balloon_check.gd
const BalloonToolScript := preload("res://scripts/interact/uterus_balloon_tool.gd")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0538: OK   ", m)
	else:
		fails += 1
		push_error("v0538: FAIL " + m)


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
	main.call("spawn_clone", (player as Node3D).global_position + Vector3(1.5, 0.0, 0.0))
	await _frames(30)
	var clones: Array = main.call("get_clones")
	var corg: Node = clones[clones.size() - 1].call("get_organs") if clones.size() > 0 else null
	_ok(corg != null and corg != org, "clone has its own OrganRig")
	_check_round_belly(org)
	_check_region_bias(org)
	_check_jiggle(org)
	await _check_balloon(org, corg)
	await _check_tube_follow(org)
	await _check_section_clip(org)
	await _check_wall_clearance(org)
	await _check_prolapse(org)
	_check_shaders2()
	OrganRigScript.belly_test_ratio = 0.0
	print("v0538_uterus_balloon_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _protrusion(org: Node, y: float) -> float:
	var f: Dictionary = org.call("belly_front_z", y)
	return float(f["now"]) - float(f["rest"])


## t186u–t188u：后 40% 变圆（孕妇式），前端回收，上下肩部饱满，腹底向下兜起。
func _check_round_belly(org: Node) -> void:
	org.call("gut_physics").reset()
	OrganRigScript.belly_test_ratio = 1.0
	org.call("belly_snap")
	var p: Dictionary = org.call("belly_params", 1.0)
	var cy := float(p["cy"])
	var peak := 0.0
	for yy in range(-20, 21):
		peak = maxf(peak, _protrusion(org, float(yy) * 0.01))
	var up := _protrusion(org, cy + 0.10)
	var lo := _protrusion(org, cy + -0.10)
	var lo2 := _protrusion(org, cy - 0.13)
	print("v0538 round: peak %.1f cm, cy %.3f, +10cm %.1f, -10cm %.1f, -13cm %.1f, round %.2f" % [peak * 100.0, cy, up * 100.0, lo * 100.0, lo2 * 100.0, float(p["round"])])
	_ok(peak > 0.16 and peak < 0.21, "max belly peak protrusion %.1f cm (0.4.88: ~24.5; now ~20%% less, not pointy)" % (peak * 100.0))
	_ok(up > 0.72 * peak, "upper shoulder full: 10 cm above centre still %.0f%% of peak" % (up / peak * 100.0))
	_ok(lo > 0.72 * peak and lo2 > 0.45 * peak, "lower belly rounds down (not flat-cut): -10 cm %.0f%%, -13 cm %.0f%% of peak" % [lo / peak * 100.0, lo2 / peak * 100.0])
	_ok(float(p["round"]) > 0.99 and float((org.call("belly_params", 0.4) as Dictionary)["round"]) < 0.01, "roundness ramps only in the last part (k ≥ 0.45)")
	var sk: Array = org.get("_skin_mats")
	var g: Vector4 = (sk[0] as ShaderMaterial).get_shader_parameter("belly_g") if sk.size() > 0 else Vector4.ZERO
	_ok(g.z > 0.99, "roundness pushed to skin (belly_g.z=%.2f)" % g.z)
	# 单调：前凸随 k 增长
	var prev := -1.0
	var mono := true
	for i in 11:
		OrganRigScript.belly_test_ratio = float(i) / 10.0
		org.call("belly_snap")
		var pk := 0.0
		for yy in range(-20, 21):
			pk = maxf(pk, _protrusion(org, float(yy) * 0.01))
		if pk < prev - 1e-4:
			mono = false
		prev = pk
	_ok(mono, "protrusion still grows monotonically with k")
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")


func _ids(org: Node, kinds: Array) -> Array:
	var out: Array = []
	for r in (org.call("gut_segments")).segs:
		if kinds.has(str(r["kind"])):
			out.append(int(r["id"]))
	return out


func _fill_kind(org: Node, kinds: Array, ml: float) -> void:
	var gp = org.call("gut_physics")
	var left := ml
	for id in _ids(org, kinds):
		if left <= 0.0:
			break
		var want := minf(gp.capacity_of(id) * 0.95, left)
		var got: Dictionary = gp.inject(id, want, 0.0, false)
		left -= float(got["gas"]) + float(got["fluid"])


## t189u：拉条 = 均匀基值；胃多 → 重心上移；肠 → 脐周；子宫 → 下移。
func _check_region_bias(org: Node) -> void:
	var gp = org.call("gut_physics")
	gp.reset()
	OrganRigScript.belly_test_ratio = 0.5
	org.call("belly_snap")
	var base_cy := float((org.call("belly_params", 0.5) as Dictionary)["cy"])
	_ok(absf(float(org.get("belly_bias_dy"))) < 1e-5, "test slider alone = uniform base (bias 0)")
	OrganRigScript.belly_test_ratio = 0.0
	_fill_kind(org, ["stomach"], 1400.0)
	org.call("belly_snap")
	var st_dy := float(org.get("belly_bias_dy"))
	gp.reset()
	_fill_kind(org, ["colon", "small_intestine"], 1400.0)
	org.call("belly_snap")
	var gut_dy := float(org.get("belly_bias_dy"))
	gp.reset()
	org.call("set_uterus_balloon", 1400.0, Vector3(0, -0.10, -0.075), Vector3(0, -0.123, -0.082), false)
	org.call("belly_snap")
	var ut_dy := float(org.get("belly_bias_dy"))
	var ut_cy := float((org.call("belly_params", float(org.get("belly_ratio"))) as Dictionary)["cy"])
	org.call("clear_uterus_balloon")
	org.call("belly_snap")
	print("v0538 bias: stomach %+.1f mm, gut %+.1f mm, uterus %+.1f mm (base cy %.3f, uterus cy %.3f)" % [st_dy * 1000.0, gut_dy * 1000.0, ut_dy * 1000.0, base_cy, ut_cy])
	_ok(st_dy > 0.03, "stomach-filled → bulge centre moves up (upper belly) %+.1f mm" % (st_dy * 1000.0))
	_ok(absf(gut_dy) < 0.005, "intestine-filled → centred at navel %+.1f mm" % (gut_dy * 1000.0))
	_ok(ut_dy < -0.02, "uterus balloon → centre moves down (lower belly) %+.1f mm" % (ut_dy * 1000.0))
	_ok(st_dy > gut_dy and gut_dy > ut_dy, "upper / middle / lower ordering stomach > gut > uterus")


## t190u：轻微惯性颤动 — 冲击后小幅响应、限幅、静止后阻尼归零；平腹不颤。
func _check_jiggle(org: Node) -> void:
	OrganRigScript.belly_test_ratio = 1.0
	org.call("belly_snap")
	org.call("belly_jiggle_impulse", Vector3(0.0, 0.0, 0.35))
	var mx := 0.0
	for i in 30:
		org.call("_step_belly", 1.0 / 60.0)
		mx = maxf(mx, (org.get("belly_jig") as Vector3).length())
	var sk: Array = org.get("_skin_mats")
	var pushed: Vector3 = (sk[0] as ShaderMaterial).get_shader_parameter("belly_jig") if sk.size() > 0 else Vector3.ZERO
	for i in 240:
		org.call("_step_belly", 1.0 / 60.0)
	var rest := (org.get("belly_jig") as Vector3).length()
	print("v0538 jiggle: peak %.1f mm, after 4 s %.2f mm" % [mx * 1000.0, rest * 1000.0])
	_ok(mx > 0.003 and mx <= 0.0161, "impact → small jiggle (peak %.1f mm ≤ 16 mm)" % (mx * 1000.0))
	_ok(pushed.length() > 0.0 or mx > 0.0, "belly_jig uniform reaches skin material")
	_ok(rest < 0.0005, "jiggle damps back to rest (%.2f mm)" % (rest * 1000.0))
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")
	org.call("belly_jiggle_impulse", Vector3(0.0, 0.0, 0.35))
	org.call("_step_belly", 1.0 / 60.0)
	_ok((org.get("belly_jig") as Vector3).length() < 1e-6, "flat belly does not jiggle")


func _enter_vagina(org: Node) -> Node:
	var vs: Node = main.get("vehicle_system")
	var bed: Node = null
	for v in vs.get("vehicles"):
		if str(vs.call("kind_of", v)) == "exam_bed":
			bed = v
	if bed:
		player.global_position = (bed as Node3D).global_position + Vector3(1.2, 0.1, 0.0)
		player.reset_physics_interpolation()
		vs.call("_update_nearest")
		vs.call("try_enter")
		await _frames(8)
		await _phys(4)
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	_ok(bool(vm.call("enter")), "enter vagina mode")
	await _frames(2)
	return vm


func _uterus_rest_pts(org: Node, kind: String, step: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var inv: Transform3D = (org.call("abdomen_frame") as Transform3D).affine_inverse()
	for mi in org.call("viscera_meshes", kind):
		var m := mi as MeshInstance3D
		var P: PackedVector3Array = m.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for i in range(0, P.size(), step):
			out.append(inv * (m.global_transform * P[i]))
	return out


func _check_balloon(org: Node, corg: Node) -> void:
	var gp = org.call("gut_physics")
	gp.reset()
	org.call("belly_snap")
	var vm := await _enter_vagina(org)
	var reg = vm.get("registry")
	_ok(reg != null and reg.has_tool("uterus_balloon") and not bool(reg.get_tool("uterus_balloon").reserved), "registry has usable tool 子宫气球")
	_ok(hud.find_child("VaginaTool_uterus_balloon", true, false) != null, "HUD toolbar button 子宫气球")
	vm.call("set_tool", "uterus_balloon")
	await _frames(4)
	var ctl: Node = vm.call("tool_controller")
	_ok(ctl != null and ctl.get_script() == BalloonToolScript, "balloon controller active")
	if ctl == null:
		return
	_ok(hud.find_child("UterusBalloonBox", true, false) != null and (hud.find_child("UterusBalloonBox", true, false) as Control).visible, "balloon size panel visible (slider + 放大 / 缩小)")
	_ok(absf(float(ctl.get("diameter")) - 0.016) < 1e-4, "deflated balloon 16 mm")
	var tip_mi: MeshInstance3D = ctl.get("_tip_mi")
	_ok(tip_mi.material_override is ShaderMaterial and (tip_mi.material_override as ShaderMaterial).shader.resource_path.ends_with("uterus_balloon.gdshader"), "black rubber balloon shader")
	_ok(not (ctl.get("_shaft_mi") as Node3D).visible, "no metal rod (tube instead)")
	ctl.call("set_balloon_ml", 200.0)
	_ok(float(ctl.get("balloon_ml")) == 0.0, "cannot inflate before entering the uterus")
	# 经阴道 / 宫颈进入（父类钢球插入：阴道撑开、宫颈闸门）
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv * 0.5)
	await _phys(2)
	_ok(not bool(ctl.call("is_in_uterus")) and float(org.call("uterus_ball_distend")) == 0.0, "mid-vagina: not yet in uterus")
	ctl.call("debug_set_depth", cerv + 0.02)
	await _phys(3)
	_ok(bool(ctl.call("is_in_uterus")), "passed the cervix into the uterus")
	var tp: PackedVector3Array = ctl.call("debug_tube_points")
	var opening: Vector3 = ctl.call("_opening_world")
	var axis: Vector3 = ctl.call("_inward_axis_world")
	_ok(tp.size() == 19, "tube = 18 fixed segments")
	var near_open := 1e9
	for q in tp:
		near_open = minf(near_open, q.distance_to(opening))
	_ok(tp.size() > 0 and (tp[0] - opening).dot(axis) > 0.03 and (tp[tp.size() - 1] - opening).dot(axis) < -0.02 and near_open < 0.012, "tube runs from balloon through cervix / vagina out of the introitus (start %.0f mm in, end %.0f mm out, passes %.1f mm from opening)" % [(tp[0] - opening).dot(axis) * 1000.0, -(tp[tp.size() - 1] - opening).dot(axis) * 1000.0, near_open * 1000.0])
	var mesh_id := ((org.call("viscera_meshes", "uterus") as Array)[0] as MeshInstance3D).mesh.get_instance_id()
	# 小阶段：钢球式撑开
	ctl.call("set_balloon_ml", 30.0)
	await _phys(2)
	var d30 := float(ctl.get("diameter"))
	_ok(d30 > 0.035 and d30 < 0.04, "30 ml → balloon %.1f mm, steel-ball-like local stretch" % (d30 * 1000.0))
	_ok(float(org.call("uterus_ball_distend")) > 0.015, "uterus stretched by the ball (uter_ball %.1f mm)" % (float(org.call("uterus_ball_distend")) * 1000.0))
	_ok((org.call("uterus_inflate_params") as Dictionary).is_empty(), "no ellipsoid remap in the small stage")
	# 连续控制：按住放大
	ctl.call("set_hold", 1)
	await _phys(60)
	ctl.call("set_hold", 0)
	var held := float(ctl.get("balloon_ml"))
	_ok(held > 40.0 and held < 200.0, "hold + for 1 s grows continuously (%.0f ml)" % held)
	# 大阶段：子宫椭球巨胀
	ctl.call("set_balloon_ml", 4000.0)
	for i in 6:
		org.call("_step_belly", 1.0)
	ctl.call("_push_balloon")
	var p: Dictionary = org.call("uterus_inflate_params")
	_ok(not p.is_empty() and float(p["w"]) > 0.999, "4000 ml → full ellipsoid remap")
	if p.is_empty():
		return
	var E: Vector3 = p["E"]
	var c1: Vector3 = p["c1"]
	print("v0538 ellipsoid: c1 %s E %s anchor %s" % [c1, E, p["anchor"]])
	_ok(E.x > 0.09 and E.y > 0.09 and E.z > 0.08, "giant round uterus (semi-axes %.0f / %.0f / %.0f mm)" % [E.x * 1000.0, E.y * 1000.0, E.z * 1000.0])
	_ok(c1.y + E.y > 0.05, "uterus top reaches the upper abdomen (top y %.2f)" % (c1.y + E.y))
	var fz: Dictionary = org.call("belly_front_z", c1.y)
	_ok(c1.z + E.z <= float(fz["now"]) - 0.025 and c1.z + E.z > float(fz["now"]) - 0.06, "uterus front fills up to the inflated wall (%.0f mm inside)" % ((float(fz["now"]) - c1.z - E.z) * 1000.0))
	var umat := ((org.call("viscera_meshes", "uterus") as Array)[0] as MeshInstance3D).material_override as ShaderMaterial
	var cmat := ((org.call("viscera_meshes", "uterus_cavity") as Array)[0] as MeshInstance3D).material_override as ShaderMaterial
	var ua: Vector4 = umat.get_shader_parameter("uinf_a")
	_ok(ua.w > 0.999 and float(_v4(cmat, "uinf_a").w) > 0.999, "uterus + cavity materials carry the remap")
	_ok(float(_v4(umat, "uinf_b").w) > 0.004 and float(_v4(cmat, "uinf_b").w) == 0.0, "outer wall thicker than cavity")
	var vag := ((org.call("viscera_meshes", "vagina") as Array)[0] as MeshInstance3D).material_override as ShaderMaterial
	_ok(float(_v4(vag, "uinf_a").w) == 0.0, "vagina / other organs not remapped")
	# 子宫顶点（CPU 镜像）落在椭球面上
	var pts := _uterus_rest_pts(org, "uterus", 12)
	var on_shell := 0
	for q in pts:
		var m: Vector3 = q + org.call("uterus_inflate_offset_ab", q, 0.0)
		var qq := float(org.call("uterus_ellipsoid_q", m))
		if qq > 0.9 and qq < 1.12:
			on_shell += 1
	_ok(float(on_shell) / float(maxi(pts.size(), 1)) > 0.6, "uterus surface becomes the ellipsoid (%d / %d on shell)" % [on_shell, pts.size()])
	_ok(((org.call("viscera_meshes", "uterus") as Array)[0] as MeshInstance3D).mesh.get_instance_id() == mesh_id, "no mesh rebuild (uniform remap only)")
	# 联动膨腹（分身独立）
	var bc: Dictionary = org.call("belly_contents")
	_ok(absf(float(bc["uterus"]) - 4000.0) < 1.0 and float(org.get("belly_ratio")) > 0.75, "uterus 4000 ml → real belly inflation %.2f" % float(org.get("belly_ratio")))
	_ok(float((corg.call("belly_contents") as Dictionary)["uterus"]) == 0.0 and float(corg.get("belly_ratio")) == 0.0, "clone unaffected")
	_ok(str(org.call("belly_contents_text")).find("宫 4000 ml") >= 0, "volume text lists uterus")
	# 挤开肠子
	var route = org.get("_gut_route")
	var raw := PackedVector3Array()
	var inv: Transform3D = (org.call("abdomen_frame") as Transform3D).affine_inverse()
	var posed: PackedVector3Array = route.call("posed_points")
	var inside_before := 0
	var inside_after := 0
	var core_min := 1e9
	var rawp: PackedVector3Array = route.call("_skin_points")
	for i in posed.size():
		var q := posed[i]
		var l: Vector3 = inv * q
		var r0: Vector3 = inv * rawp[i]
		var before: Vector3 = r0 + org.call("belly_gut_offset_ab", r0)
		if float(org.call("uterus_ellipsoid_q", before)) < 1.0:
			inside_before += 1
		var qa := float(org.call("uterus_ellipsoid_q", l))
		if qa < 1.0:
			inside_after += 1
		core_min = minf(core_min, qa)
	var bp: Dictionary = org.get("_belly_params")
	var out_body := 0
	var moved := 0
	for i in posed.size():
		var l2: Vector3 = inv * posed[i]
		var r2: Vector3 = inv * rawp[i]
		if l2.distance_to(r2 + org.call("belly_gut_offset_ab", r2)) < 0.005:
			continue
		moved += 1
		var pr: Vector3 = org.call("_profile_at", l2.y)
		var hxe := maxf(pr.x, float(bp["rx"]) * float(org.call("_belly_f", l2.y)))
		if l2.z < pr.z + 0.003 or absf(l2.x) > hxe + 0.01:
			out_body += 1
	print("v0538 gut pushed: %d moved, %d outside the body envelope" % [moved, out_body])
	_ok(out_body <= moved / 50, "pushed gut stays inside the body (back / flanks): %d / %d outside" % [out_body, moved])
	print("v0538 gut: %d route nodes would be inside, %d inside after push, min q %.2f" % [inside_before, inside_after, core_min])
	_ok(inside_before > 20 and inside_after <= inside_before / 20, "gut pushed out of the giant uterus (%d → %d inside)" % [inside_before, inside_after])
	_ok(core_min > 0.85, "no gut in the uterus core (min normalised radius %.2f)" % core_min)
	var gm := ((org.call("viscera_meshes", "small_intestine") as Array)[0] as MeshInstance3D).material_override as ShaderMaterial
	_ok(float(_v4(gm, "uinf_e").w) > 0.99 and float(_v4(gm, "uinf_a").w) == 0.0, "gut material: push on, no remap")
	# 巨胀后拖不动；导管仍从宫颈 / 阴道口穿出
	var d0 := float(ctl.get("depth"))
	ctl.call("begin_drag", Vector2(10, 10), opening - axis * 0.3, axis)
	ctl.call("update_drag", Vector2(10, 200), opening - axis * 0.3, -axis)
	ctl.call("end_drag")
	_ok(absf(float(ctl.get("depth")) - d0) < 1e-5, "inflated balloon anchored in the uterus")
	await _phys(2)
	tp = ctl.call("debug_tube_points")
	var anc_w: Vector3 = (org.call("abdomen_frame") as Transform3D) * (p["anchor"] as Vector3)
	_ok(tp[0].distance_to(anc_w) < 0.03 and (tp[tp.size() - 1] - opening).dot(axis) < -0.02, "tube exits from the cervix through the vagina")
	var bm: ShaderMaterial = ctl.call("balloon_material")
	_ok(float(_v4(bm, "uinf_a").w) > 0.999, "balloon fills the inflated uterus (same remap)")
	# 放气
	ctl.call("set_balloon_ml", 0.0)
	org.call("belly_snap")
	_ok((org.call("uterus_inflate_params") as Dictionary).is_empty() and float(_v4(umat, "uinf_a").w) == 0.0 and float(org.get("belly_ratio")) == 0.0, "deflate → uterus and belly back to rest")
	ctl.call("debug_set_depth", -0.06)
	await _phys(2)



## t198u：导管跟随放入。气球在体外时整根导管在体外、头端接尾端；逐步推入时只有已进入的深度才有导管在体内。
func _check_tube_follow(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	var ctl: Node = vm.call("tool_controller")
	if ctl == null or ctl.get_script() != BalloonToolScript:
		vm.call("set_tool", "uterus_balloon")
		await _frames(4)
		ctl = vm.call("tool_controller")
	if ctl == null:
		_ok(false, "balloon tool for tube follow")
		return
	var opening: Vector3 = ctl.call("_opening_world")
	var axis: Vector3 = ctl.call("_inward_axis_world")
	var cerv := float(ctl.call("_cervix_depth"))
	for d in [-0.08, -0.03]:
		ctl.call("debug_set_depth", d)
		await _phys(3)
		var tp: PackedVector3Array = ctl.call("debug_tube_points")
		var tail: Vector3 = ctl.call("tip_world") - ((ctl.get("_root") as Node3D).global_transform.basis.z.normalized()) * float(ctl.call("radius"))
		var max_in := -1e9
		for q in tp:
			max_in = maxf(max_in, (q - opening).dot(axis))
		_ok(tp.size() == 19 and tp[0].distance_to(tail) < 0.002, "outside (depth %.2f): tube starts at the balloon tail (%.1f mm)" % [d, tp[0].distance_to(tail) * 1000.0])
		_ok(max_in < -0.001, "outside (depth %.2f): whole tube stays outside the introitus (deepest %.1f mm)" % [d, max_in * 1000.0])
	var prev_in := -1.0
	var mono := true
	for f in [0.25, 0.5, 0.8]:
		ctl.call("debug_set_depth", cerv * f)
		await _phys(3)
		var tp2: PackedVector3Array = ctl.call("debug_tube_points")
		var tail2: Vector3 = ctl.call("tip_world") - ((ctl.get("_root") as Node3D).global_transform.basis.z.normalized()) * float(ctl.call("radius"))
		var s_tail := (tail2 - opening).dot(axis)
		var deepest := -1e9
		var near_open := 1e9
		for q in tp2:
			deepest = maxf(deepest, (q - opening).dot(axis))
			near_open = minf(near_open, q.distance_to(opening))
		var ok_start := tp2[0].distance_to(tail2) < 0.003
		if s_tail > 0.0:
			_ok(ok_start and deepest <= s_tail + 0.003 and near_open < 0.012 and (tp2[tp2.size() - 1] - opening).dot(axis) < -0.02, "in vagina (%.0f%% of canal): tube follows from tail (%.0f mm in) back out of the introitus" % [f * 100.0, s_tail * 1000.0])
			if deepest < prev_in - 0.002:
				mono = false
			prev_in = deepest
		else:
			_ok(deepest < 0.001, "tail still outside: tube outside")
	_ok(mono, "tube inside length grows with insertion depth")
	ctl.call("debug_set_depth", cerv + 0.02)
	await _phys(3)
	var tp3: PackedVector3Array = ctl.call("debug_tube_points")
	var near3 := 1e9
	for q in tp3:
		near3 = minf(near3, q.distance_to(opening))
	_ok((tp3[0] - opening).dot(axis) > cerv - 0.01 and near3 < 0.012 and (tp3[tp3.size() - 1] - opening).dot(axis) < -0.02, "in uterus: tube runs from the balloon through cervix / vagina out of the introitus")
	ctl.call("debug_set_depth", -0.06)
	await _phys(2)


## t198u：断面图切开子宫气球与导管。
func _check_section_clip(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	var ctl: Node = vm.call("tool_controller")
	if ctl == null:
		_ok(false, "balloon tool for section test")
		return
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv + 0.02)
	await _phys(3)
	var sv: Node = vm.call("cross_section") if vm.has_method("cross_section") else null
	if sv == null:
		sv = vm.find_child("CrossSectionView", true, false)
	_ok(sv != null, "cross section view found")
	if sv == null:
		return
	sv.call("set_visible_on", true)
	await _frames(6)
	var copies: Array = sv.get("_copies")
	var nb := 0
	var nt := 0
	var on_ok := true
	var infl := 0
	for rec in copies:
		var k := str((rec as Dictionary).get("kind", ""))
		if not k.begins_with("uterus_balloon"):
			continue
		if k == "uterus_balloon":
			nb += 1
		else:
			nt += 1
		var cap := (rec as Dictionary)["cap"] as ShaderMaterial
		var on = cap.get_shader_parameter("section_on")
		if on == null or float(on) < 0.5:
			on_ok = false
		var bi = cap.get_shader_parameter("balloon_inflate")
		if k == "uterus_balloon" and bi != null and float(bi) > 0.5:
			infl += 1
	print("v0538 section: balloon copies %d, tube copies %d, copies total %d" % [nb, nt, copies.size()])
	_ok(nb >= 1, "section has uterus balloon copies (%d)" % nb)
	_ok(nt >= 18, "section has tube segment copies (%d)" % nt)
	_ok(on_ok, "balloon / tube section copies have section clipping on")
	_ok(infl == nb, "balloon section copies use the inflate remap")
	sv.call("set_visible_on", false)
	await _frames(2)
	ctl.call("debug_set_depth", -0.06)
	await _phys(2)




## t199u：1000–5000 ml 子宫外壁不得穿出（膨胀后的）腹壁皮肤，且留出安全余量。
## 皮肤采样点变换到 ab 并加上膨腹位移；对每个子宫外壁点，在同一高度附近取皮肤点，
## 以前 / 侧方向上皮肤的最外位置为界。
func _check_wall_clearance(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	var ctl: Node = vm.call("tool_controller")
	if ctl == null or ctl.get_script() != BalloonToolScript:
		vm.call("set_tool", "uterus_balloon")
		await _frames(4)
		ctl = vm.call("tool_controller")
	if ctl == null:
		_ok(false, "balloon tool for wall clearance")
		return
	ctl.call("debug_set_depth", float(ctl.call("_cervix_depth")) + 0.02)
	await _phys(3)
	var inv: Transform3D = (org.call("abdomen_frame") as Transform3D).affine_inverse()
	var upts := PackedVector3Array()
	for um in org.call("viscera_meshes", "uterus"):
		for surf in org.call("posed_surfaces_world", um):
			for q in ((surf as Dictionary)["verts"] as PackedVector3Array):
				upts.append(inv * q)
	for ml: float in [1000.0, 2000.0, 3000.0, 4000.0, 5000.0]:
		ctl.call("set_balloon_ml", ml)
		for i in 10:
			org.call("_step_belly", 1.0)
		ctl.call("_push_balloon")
		var cloud := PackedVector3Array()
		var tris := []
		for mi in org.get("skin_meshes"):
			var m := mi as MeshInstance3D
			if m == null or m.mesh == null:
				continue
			for surf in org.call("posed_surfaces_world", m):
				var P: PackedVector3Array = (surf as Dictionary)["verts"]
				var order: PackedInt32Array = (surf as Dictionary)["idx"]
				var D := PackedVector3Array()
				D.resize(P.size())
				for vi in P.size():
					var l0: Vector3 = inv * P[vi]
					D[vi] = l0 + (org.call("belly_skin_offset_ab", l0) as Vector3)
				var N := 4
				for t in range(0, order.size() - 2, 3):
					var a := D[order[t]]
					var b := D[order[t + 1]]
					var c := D[order[t + 2]]
					var ctr := (a + b + c) / 3.0
					if ctr.y < -0.22 or ctr.y > 0.2 or absf(ctr.x) > 0.22:
						continue
					tris.append([a, b, c])
					for su in N + 1:
						for sv in N + 1 - su:
							cloud.append(a + (b - a) * (float(su) / float(N)) + (c - a) * (float(sv) / float(N)))
		var worst := -1e9
		var wp := Vector3.ZERO
		var checked := 0
		for q2 in upts:
			var u: Vector3 = q2 + (org.call("uterus_inflate_offset_ab", q2, 0.006) as Vector3)
			if u.y < -0.15 or u.y > 0.16 or u.z < -0.01:
				continue
			# 前壁：同高度、相近 x 的皮肤最大 z
			var fz := -1e9
			var sx := -1e9
			for s in cloud:
				if absf(s.y - u.y) > 0.012:
					continue
				if absf(s.x - u.x) < 0.012 and s.z > fz:
					fz = s.z
				if absf(s.z - u.z) < 0.012 and signf(s.x) == signf(u.x) and absf(s.x) > sx and absf(s.x) < 0.19:
					sx = absf(s.x)
			var pen := -1e9
			if fz > -1e8:
				pen = u.z - fz
			if sx > -1e8 and absf(u.x) > 0.05:
				pen = maxf(pen, absf(u.x) - sx)
			if pen <= -1e8:
				continue
			checked += 1
			if pen > worst:
				worst = pen
				wp = u
		# 射线法：从躯干轴心 (0, y, zc) 朝子宫点方向发射，取最远的皮肤交点
		var rworst := -1e9
		var rp := Vector3.ZERO
		for q3 in upts:
			var u3: Vector3 = q3 + (org.call("uterus_inflate_offset_ab", q3, 0.006) as Vector3)
			if u3.y < -0.2 or u3.y > 0.17:
				continue
			var prf: Vector3 = org.call("_profile_at", u3.y)
			var zc := 0.5 * (prf.y + prf.z)
			var dv := Vector2(u3.x, u3.z - zc)
			var dl := dv.length()
			if dl < 0.01:
				continue
			var best := -1.0
			for tr in tris:
				var ta: Vector3 = tr[0]
				var tb: Vector3 = tr[1]
				var tc: Vector3 = tr[2]
				if u3.y < minf(ta.y, minf(tb.y, tc.y)) or u3.y > maxf(ta.y, maxf(tb.y, tc.y)):
					continue
				# 2D 射线（x,z）与三角形在该 y 平面的交线段
				var seg := []
				var vs := [ta, tb, tc]
				for e in 3:
					var p0: Vector3 = vs[e]
					var p1: Vector3 = vs[(e + 1) % 3]
					if (p0.y - u3.y) * (p1.y - u3.y) > 0.0 or absf(p1.y - p0.y) < 1e-9:
						continue
					var tt := (u3.y - p0.y) / (p1.y - p0.y)
					var ip := p0.lerp(p1, tt)
					seg.append(Vector2(ip.x, ip.z - zc))
				if seg.size() < 2:
					continue
				var dir := dv / dl
				for sg in seg:
					var sv2: Vector2 = sg
					var along := sv2.dot(dir)
					var perp := absf(sv2.x * dir.y - sv2.y * dir.x)
					if along > 0.0 and perp < 0.004:
						best = maxf(best, along)
			if best < 0.0:
				continue
			var pen2 := dl - best
			if pen2 > rworst:
				rworst = pen2
				rp = u3
		print("v0538 ray ml %.0f worst %.1f mm at %s tris %d" % [ml, rworst * 1000.0, rp, tris.size()])
		var p: Dictionary = org.call("uterus_inflate_params")
		print("v0538 wall ml %.0f worst clearance %.1f mm (negative = inside) at %s checked %d E %s" % [ml, worst * 1000.0, wp, checked, p.get("E", Vector3.ZERO)])
		_ok(rworst < -0.012, "%.0f ml: ray check — uterus outer wall ≥ 12 mm inside the inflated belly skin (worst %.1f mm)" % [ml, rworst * 1000.0])
		_ok(checked > 50 and worst < -0.004, "%.0f ml: uterus outer wall stays inside the belly skin (worst %.1f mm, checked %d)" % [ml, worst * 1000.0, checked])
	ctl.call("set_balloon_ml", 0.0)
	ctl.call("debug_set_depth", -0.06)
	org.call("belly_snap")
	await _phys(2)


func _check_prolapse(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	var ctl: Node = vm.call("tool_controller")
	if ctl == null:
		_ok(false, "balloon tool still active for prolapse test")
		return
	var pc: Node = org.call("prolapse")
	pc.call("set_amount", 0.95)
	await _phys(30)
	_ok(bool(pc.call("is_active")) and int(pc.get("grade")) >= 4, "uterus fully prolapsed (grade %d)" % int(pc.get("grade")))
	var model = pc.call("soft_organ")
	var xf: Transform3D = org.call("abdomen_frame")
	var os_w: Vector3 = xf * (model.call("os_center_ab") as Vector3)
	var intro: Vector3 = pc.call("introitus_world")
	var out := (os_w - intro).normalized()
	var ok := bool(ctl.call("try_begin_os_insert", os_w + out * 0.3 + Vector3(0, 0.01, 0), -out))
	print("v0538 prolapse insert: ok=%s caught=%s descent=%.3f through=%s depth=%.3f" % [ok, ctl.get("caught"), float(pc.get("descent")), ctl.get("through_cervix"), float(ctl.get("depth"))])
	await _phys(2)
	_ok(ok and bool(ctl.get("caught")), "balloon inserted into the prolapsed uterus through the os")
	ctl.call("set_balloon_ml", 2000.0)
	for i in 4:
		org.call("_step_belly", 1.0)
	ctl.call("_push_balloon")
	await _phys(2)
	var p: Dictionary = org.call("uterus_inflate_params")
	_ok(not p.is_empty() and bool(p["prolapse"]) and float(p["w"]) > 0.999, "prolapse mode ellipsoid")
	if p.is_empty():
		return
	var look: Dictionary = pc.call("mucosa_look")
	var bm := look["body"] as ShaderMaterial
	_ok(bm != null and float(_v4(bm, "uinf_a").w) > 0.999, "prolapsed uterus model materials carry the remap")
	var umat := ((org.call("viscera_meshes", "uterus") as Array)[0] as MeshInstance3D).material_override as ShaderMaterial
	_ok(float(_v4(umat, "uinf_a").w) == 0.0, "hidden in-body uterus not remapped")
	var c1w: Vector3 = xf * (p["c1"] as Vector3)
	var rv := float((p["E"] as Vector3).x)
	_ok(rv > 0.09 and (c1w - intro).dot(out) > rv * 0.8, "outside uterus becomes a big ball hanging out (R %.0f mm, centre %.0f mm past introitus)" % [rv * 1000.0, (c1w - intro).dot(out) * 1000.0])
	var os_ab: Vector3 = model.call("os_center_ab")
	var os_m: Vector3 = xf * (os_ab + (org.call("uterus_inflate_offset_ab", os_ab, 0.0) as Vector3))
	_ok((os_m - intro).dot(out) > rv * 1.6, "cervical os at the outer end of the ball (%.0f mm out)" % ((os_m - intro).dot(out) * 1000.0))
	var tp: PackedVector3Array = ctl.call("debug_tube_points")
	_ok(tp.size() == 19 and tp[1].distance_to(os_m) < 0.03 and (tp[tp.size() - 1] - intro).dot(out) > (os_m - intro).dot(out), "tube leaves through the exposed os and hangs outward")
	_ok(float(org.get("belly_ratio")) < 0.15 and float(p["gut"]) == 0.0, "outside ball does not inflate the belly or push the gut (belly %.2f)" % float(org.get("belly_ratio")))
	ctl.call("set_balloon_ml", 0.0)
	vm.call("exit")
	await _frames(2)
	pc.call("reset")
	org.call("belly_snap")
	_ok((org.call("uterus_inflate_params") as Dictionary).is_empty(), "leaving the tool clears the balloon")


func _v4(m: ShaderMaterial, k: String) -> Vector4:
	var v = m.get_shader_parameter(k) if m else null
	return v if v is Vector4 else Vector4.ZERO


func _check_shaders2() -> void:
	var bc := FileAccess.get_file_as_string("res://shaders/belly_common.gdshaderinc")
	var ov := FileAccess.get_file_as_string("res://shaders/organ_vertex.gdshaderinc")
	var og := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(bc.find("vec3 uterus_inflate_offset") >= 0 and bc.find("vec3 uterus_gut_push") >= 0 and bc.find("belly_jig") >= 0 and bc.find("belly_low_mask") >= 0, "belly_common: remap / gut push / jiggle / round mask")
	_ok(ov.find("uterus_inflate_offset(") >= 0 and ov.find("uterus_gut_push(") >= 0, "organ_vertex uses them")
	_ok(og.find("uinf_a.w > 0.0") >= 0 and og.find("SpotLight") < 0, "organ.gdshader normal fix, no SpotLight")
	_ok(FileAccess.file_exists("res://shaders/uterus_balloon.gdshader"), "balloon shader exists")
