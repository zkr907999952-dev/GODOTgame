extends "res://scripts/tests/v0538_uterus_balloon_check.gd"
## 0.4.105（t223u）：子宫气球 + 腹部膨胀 + 肠压叠加卡顿；膨腹后腹壁「撕裂」排查。
##   timeout 900 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0548_balloon_stack_perf_check.gd
## 1) 性能：气球 3000 ml + 肠内充气叠加时 OrganRig.step（修复前 ≈ 1170 ms / 帧：子宫拟合每帧对皮肤整网 CPU 蒙皮采样）。
## 2) 颤动：拟合不含颤动，巨胀子宫随 belly_jig 整体平移，前缘仍在腹壁内。
## 3) 几何：膨腹 / 气球 / 肠压组合下肠壁顶点不顶出膨胀后的皮肤（CPU 复刻着色器同式）。
## 4) 皮肤剔除余量、局部透视关、手术挖空版与完整网格的表面稳定性。

func _ok(c: bool, m: String) -> void:
	if c:
		print("v0548: OK   ", m)
	else:
		fails += 1
		push_error("v0548: FAIL " + m)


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
	_check_fade(org)
	var vf = org.call("vulva_flaps")
	for mi: MeshInstance3D in org.get("skin_meshes") + [vf.flaps_mi, vf.vest_mi]:
		print("v0548: ", mi.name, " basis scale=", mi.global_basis.get_scale(), " custom_aabb=", mi.custom_aabb)
		_ok(mi.extra_cull_margin >= 0.6, "%s extra_cull_margin %.2f (inflated belly outside bone AABB)" % [mi.name, (mi as GeometryInstance3D).extra_cull_margin])
	_check_gut_inside_skin(org)
	await _check_stack_perf(org)
	_check_soft_surfaces(org)
	OrganRigScript.belly_test_ratio = 0.0
	print("v0548_balloon_stack_perf_check: fails=", fails)
	quit(1 if fails > 0 else 0)


# fade 与主层共用 MeshInstance3D，实际可见性由 next_pass 决定。
func _check_fade(org: Node) -> void:
	var before: bool = org.get("xray_enabled")
	var amt: float = org.get("xray_amount")
	org.call("clear_xray_sphere")
	org.call("set_xray_amount", 0.38)
	org.call("set_xray_enabled", false)
	var skins: Array = org.get("skin_meshes")
	_ok(not skins.is_empty(), "torso skin present")
	for mi in skins:
		_ok(mi.get_active_material(0).next_pass == null, "no transparent draw with both windows off")
	org.call("set_xray_sphere_world", org.call("navel_world"), 0.04)
	org.call("flush_uniforms")
	for mi in skins:
		_ok(mi.get_active_material(0).next_pass != null, "independent sphere restores fade")
	org.call("clear_xray_sphere")
	org.call("flush_uniforms")
	for mi in skins:
		_ok(mi.get_active_material(0).next_pass == null, "clearing sphere detaches fade")
	org.call("set_xray_enabled", true)
	for mi in skins:
		var fade := mi.get_active_material(0).next_pass as ShaderMaterial
		_ok(fade != null and fade.shader == OrganRigScript.SKIN_FADE_SHADER, "global xray restores skin fade")
	org.call("set_xray_amount", amt)
	org.call("set_xray_enabled", before)


# 在软体提交前给 surface 做标记，清空再重建会丢掉标记。仅在测试末尾临时去掉一个三角。
func _check_soft_surfaces(org: Node) -> void:
	var vf = org.call("vulva_flaps")
	var dress: MeshInstance3D = vf.get("_dress_mi")
	var body: ArrayMesh = vf.call("intact_dress_mesh")
	var idx: PackedInt32Array = body.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var masked: ArrayMesh = vf.call("set_dress_face_mask", idx.slice(3))
	var mat := dress.get_active_material(0)
	var surfaces: Array[ArrayMesh] = [body, masked, vf.get("_am"), vf.get("_vest_am")]
	for mesh in surfaces:
		mesh.surface_set_name(0, "v0548")
	vf.call("set_introitus_open", 0.012, 0.010, 1.0)
	vf.call("set_introitus_open", 0.0, 0.0, 0.0)
	for mesh in surfaces:
		_ok(mesh.surface_get_name(0) == "v0548", "soft deformation kept the original surface")
	_ok(dress.mesh == masked and dress.get_active_material(0) == mat, "masked surface keeps skin material")
	_ok(masked.surface_get_array_index_len(0) == idx.size() - 3 and body.surface_get_array_index_len(0) == idx.size(), "surgical mask and intact indices preserved")
	vf.call("clear_dress_face_mask")
	_ok(dress.mesh == body, "intact dress restored")


func _step_avg(org: Node, frames: int) -> float:
	var ls := 0
	for i in frames:
		await process_frame
		ls += int(org.get("last_step_usec"))
	return ls / 1000.0 / float(frames)


func _check_stack_perf(org: Node) -> void:
	var gp = org.call("gut_physics")
	gp.reset()
	org.call("belly_snap")
	var vm := await _enter_vagina(org)
	vm.call("set_camera_preset", "abdomen")
	_ok(org.call("has_xray_sphere"), "abdomen preset opens its local window")
	org.call("set_xray_enabled", false)
	var scope: Node = player.call("get_endoscope")
	_ok(scope.call("enter", "anus"), "scope active during interaction")
	scope.call("set_depth_now", 0.25)
	await _frames(3)
	_ok(not org.call("has_xray_sphere"), "xray off suppresses preset sphere")
	for mi in org.get("skin_meshes"):
		_ok(mi.get_active_material(0).next_pass == null, "preset sphere cannot keep fade visible")
	for mat in org.get("_skin_mats"):
		_ok(mat.get_shader_parameter("xray") == 0.0 and mat.get_shader_parameter("xray_sphere_r") == 0.0, "both skin windows disabled")
	vm.call("set_tool", "uterus_balloon")
	await _frames(4)
	var ctl: Node = vm.call("tool_controller")
	if ctl == null:
		_ok(false, "balloon controller")
		return
	ctl.call("debug_set_depth", float(ctl.call("_cervix_depth")) + 0.02)
	await _phys(3)
	var b0 := int(org.get("ub_skin_builds"))
	ctl.call("set_balloon_ml", 3000.0)
	for sid in range(0, 60):
		gp.inject(sid, 300.0, 60.0)
	const FRAMES := 90
	var avg := await _step_avg(org, FRAMES)
	var builds := int(org.get("ub_skin_builds")) - b0
	print("v0548: stacked balloon 3000 ml + gut gas: OrganRig.step avg %.2f ms, skin envelope rebuilds %d / 90 frames, rest samples %d" % [avg, builds, (org.get("_ub_rest_pts") as PackedVector3Array).size()])
	_ok(avg < 40.0, "balloon + inflation + gut gas: OrganRig.step %.1f ms / frame (was ≈ 1170 ms)" % avg)
	_ok(builds <= ceili(FRAMES * 10.0 / 60.0), "skin envelope rebuilt ≤ 10 Hz while the belly grows (%d in 90 frames)" % builds)
	_ok(int(org.get("ub_rest_builds")) <= 2, "rest skin sampled once per pose (%d)" % int(org.get("ub_rest_builds")))
	var p: Dictionary = org.call("uterus_inflate_params")
	_ok(not p.is_empty() and float(p["w"]) > 0.99, "giant uterus active")
	# 颤动：子宫跟着腹壁平移，前缘仍在腹壁内
	org.call("belly_jiggle_impulse", Vector3(0.0, 0.0, -0.9))
	var worst := 1e9
	var moved := 0.0
	for i in 40:
		await process_frame
		var q: Dictionary = org.call("uterus_inflate_params")
		var fit: Dictionary = org.get("_ub_fit_cache")
		if q.is_empty() or fit.is_empty():
			continue
		var c1: Vector3 = q["c1"]
		var E: Vector3 = q["E"]
		moved = maxf(moved, (c1 - (fit["c1"] as Vector3)).length())
		var fz: Dictionary = org.call("belly_front_z", c1.y)
		worst = minf(worst, float(fz["now"]) - (c1.z + E.z + float(OrganRigScript.UB_WALL)))
	print("v0548: jiggle: uterus follows %.1f mm, min front clearance %.1f mm" % [moved * 1000.0, worst * 1000.0])
	_ok(moved > 0.002, "giant uterus follows the belly jiggle (%.1f mm)" % (moved * 1000.0))
	_ok(worst > 0.006, "uterus front stays ≥ 6 mm inside the jiggling wall (%.1f mm)" % (worst * 1000.0))
	ctl.call("set_balloon_ml", 0.0)
	await _phys(2)
	gp.reset()


## 肠壁顶点（截面中心 + 径向 × (1 + 压力扩张)，膨腹 A / 子宫挤肠同着色器）与膨胀后皮肤（静止皮肤顶点 + 膨腹位移，按高度 × 截面角分格取最外）比较。
func _check_gut_inside_skin(org: Node) -> void:
	var rt = org.call("gut_route")
	var navel: Vector3 = org.get("_navel_rest")
	var C := PackedVector3Array()
	var R := PackedVector3Array()
	var K := PackedInt32Array()
	var ids_by := {}
	for i in rt.P.size():
		var k := str(rt.K[i])
		if not ids_by.has(k):
			ids_by[k] = []
		(ids_by[k] as Array).append(i)
	for k in ids_by:
		(ids_by[k] as Array).sort_custom(func(x, y): return float(rt.A[x]) < float(rt.A[y]))
	for mi in org.get("organ_meshes"):
		var kind := str((mi as Node).get_meta("organ_kind", ""))
		if not ids_by.has(kind) or (mi as MeshInstance3D).mesh == null:
			continue
		var arr: Array = (mi as MeshInstance3D).mesh.surface_get_arrays(0)
		var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var CU = arr[Mesh.ARRAY_CUSTOM0]
		if not (CU is PackedFloat32Array) or (CU as PackedFloat32Array).size() < V.size() * 4:
			continue
		var ids: Array = ids_by[kind]
		for vi in range(0, V.size(), 5):
			var rad := Vector3(CU[vi * 4 + 1], CU[vi * 4 + 2], CU[vi * 4 + 3])
			if rad.length() < 0.0008:
				continue
			var a: float = CU[vi * 4]
			var lo := 0
			var hi := ids.size() - 1
			while hi - lo > 1:
				var mid := (lo + hi) / 2
				if float(rt.A[ids[mid]]) < a:
					lo = mid
				else:
					hi = mid
			C.append(V[vi] - rad - navel)
			R.append(rad)
			K.append(ids[lo])
	var inv: Transform3D = (org.get("_frame") as Transform3D).affine_inverse()
	var skin := PackedVector3Array()
	for smi in org.get("skin_meshes"):
		for q in (org.call("_posed_organ_world_step", smi, true, 1) as PackedVector3Array):
			var l: Vector3 = inv * q
			if l.y > -0.23 and l.y < 0.2:
				skin.append(l)
	var cases := [[0.5, 0.0, 100.0], [1.0, 0.0, 100.0], [0.0, 3000.0, 100.0], [0.6, 3000.0, 100.0]]
	for cs in cases:
		OrganRigScript.belly_test_ratio = float(cs[0])
		if float(cs[1]) > 0.0:
			org.call("set_uterus_balloon", float(cs[1]), Vector3(0, -0.10, -0.075), Vector3(0, -0.123, -0.082), false)
		else:
			org.call("clear_uterus_balloon")
		for i in 8:
			org.call("_step_belly", 1.0)
		var gs = org.call("gut_segments")
		for r in gs.segs:
			gs.set_value(int(r["id"]), "pressure", float(cs[2]))
		org.call("_push_gut_press_windows")
		org.call("refresh_gut_clamp", true)
		var cz := float((org.get("_belly_params") as Dictionary).get("cz", 0.0))
		var env := {}
		for q2 in skin:
			var s: Vector3 = q2 + org.call("belly_skin_offset_ab", q2)
			var ang := atan2(s.x, s.z - cz)
			if absf(ang) > 1.9:
				continue
			var key := Vector2i(floori(s.y / 0.01), floori(ang / 0.06))
			env[key] = maxf(float(env.get(key, -1.0)), Vector2(s.x, s.z - cz).length())
		var imgs: Dictionary = org.get("_gut_press_img")
		var tot := 0
		var out := 0
		var worst := -1.0
		for v in C.size():
			var i2 := K[v]
			var img: Image = imgs.get(str(rt.K[i2]), null)
			var ks := 0.0
			if img != null:
				ks = img.get_pixel(clampi(int(round(clampf(float(rt.A[i2]), 0.0, 1.0) * 1023.0)), 0, 1023), 0).r
			if OrganRigScript.gut_spread_clamp:
				var ka := float((org.call("gut_clamp_node", i2) as Vector2).y)
				var w := OrganRigScript.GUT_CLAMP_SOFT
				var h := clampf(0.5 + 0.5 * (ka - ks) / w, 0.0, 1.0)
				ks = maxf(lerpf(ka, ks, h) - w * h * (1.0 - h), 0.0)
			var c: Vector3 = C[v]
			var l2: Vector3 = c + R[v] * (1.0 + ks)
			var off: Vector3 = org.call("belly_gut_offset_ab", c if OrganRigScript.gut_spread_center else l2)
			off += org.call("uterus_gut_push_ab", l2 + off)
			var p := l2 + off
			if p.y < -0.19 or p.y > 0.17:
				continue
			var ang2 := atan2(p.x, p.z - cz)
			var key2 := Vector2i(floori(p.y / 0.01), floori(ang2 / 0.06))
			var sr := -1.0
			for dy in range(-1, 2):
				for da in range(-1, 2):
					var e = env.get(key2 + Vector2i(dy, da))
					if e != null and (sr < 0.0 or float(e) < sr):
						sr = float(e)
			if sr < 0.0:
				continue
			tot += 1
			var dep := Vector2(p.x, p.z - cz).length() - sr
			if dep > 0.0:
				out += 1
			worst = maxf(worst, dep)
		var frac := float(out) / maxf(float(tot), 1.0)
		print("v0548: belly %.1f balloon %.0f ml pressure %.0f: gut verts %d, outside inflated skin %d (%.2f%%), worst %+.1f mm" % [float(cs[0]), float(cs[1]), float(cs[2]), tot, out, frac * 100.0, worst * 1000.0])
		_ok(tot > 800 and frac < 0.005, "gut wall stays inside the inflated skin (belly %.1f, balloon %.0f ml): %.2f%% outside" % [float(cs[0]), float(cs[1]), frac * 100.0])
	org.call("clear_uterus_balloon")
	var gs2 = org.call("gut_segments")
	for r2 in gs2.segs:
		gs2.set_value(int(r2["id"]), "pressure", 0.0)
	org.call("_push_gut_press_windows")
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")
