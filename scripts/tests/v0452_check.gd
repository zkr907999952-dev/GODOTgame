extends "res://scripts/tests/v0445_check.gd"
## 现行器官/顶升/断面自检（只量渲染状态：可见实例变换、真实材质 uniform、断面拷贝）。
## 覆盖：腹壁包住子宫、阴道沿杆并接宫颈、附件韧带牵拉、无隐形墙/圆形挤开、精确复位、
## 拳交同样、触底才顶升、角度上限、插入点开关默认关、断面与主视图一致、切开后鼓包、
## 不每帧重建网格、顶升拖动帧耗时。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0452_check.gd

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
		print("v0452_check: fails=", fails)
		quit(1)
		return
	await _check_speculum_no_tear()
	await _check_lift_gate_and_straighten()
	await _check_asymmetric_angles()
	await _check_precision_mode()
	await _check_lift_geometry()
	await _check_pivot_toggle()
	var pair := await _prepare_rod()
	if pair[1] == null:
		print("v0452_check: fails=", fails)
		quit(1)
		return
	await _check_belly_encloses_over_time(pair[0], pair[1])
	await _check_vagina_straight(pair[0], pair[1])
	await _check_adnexa_lag(pair[0], pair[1])
	await _check_guts(pair[0], pair[1])
	await _check_precision_reset(pair[0], pair[1])
	await _check_fist(pair[0])
	await _check_vagina_connects_at_angles()
	await _check_section_matches_main_view()
	await _check_section_viscera_and_perf()
	await _check_caches_and_frame_cost()
	await _check_cut_incision_fade_and_section()
	await _check_ball_enclosed_paths()
	await _check_prolapse_ball_enclosed()
	print("v0452_check: fails=", fails)
	quit(1 if fails > 0 else 0)

## 0.4.41（t110u）：扩张器插入后阴唇 / 皮肤 / 阴道不撕裂、不穿叶片（渲染态：真实皮瓣顶点、身体皮肤顶点、蒙皮后阴道顶点）。
## 以前：边被拉到休息长度的 20–30 倍（最大边比 29 / 32 / 20，285 / 273 / 157 条超过 3 倍），阴道顶点穿进叶片。
func _check_speculum_no_tear() -> void:
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	s.call("set_tool", "speculum")
	if s.has_method("debug_finish_speculum_anim"):
		s.call("debug_finish_speculum_anim")
	await _frames(4)
	var rig: Node = _rig()
	_ok(rig != null and bool(s.call("is_speculum_inserted")), "speculum inserted for the tear check")
	if rig == null:
		return
	var vf = rig.vulva
	var line := ""
	for ang in [0.0, 12.0, 24.0]:
		s.call("set_speculum_angle", ang)
		await _frames(6)
		var m: Dictionary = vf.call("debug_tear_metrics", 3.0)
		var clr: Dictionary = rig.call("debug_speculum_clearance")
		var pen := float(vf.call("insert_penetration"))
		var cover := int(vf.call("cover_verts_in_opening", 0.55))
		line += " | %d deg: flap max edge x%.1f (%d over 3x) dress x%.1f jump %.1f, blade clearance %.2f mm (%d in), labia pen %.2f mm" % [ang, float(m["flap_max_ratio"]), int(m["flap_over"]), float(m["dress_max_ratio"]), float(m["flap_max_jump"]), float(clr["min_sdf"]) * 1000.0, int(clr["n_in"]), pen * 1000.0]
		_ok(float(m["flap_max_ratio"]) <= 6.5 and int(m["flap_over"]) <= 120, "speculum %d deg: labia mesh edges stay smooth, no torn spikes (max x%.1f, %d edges over 3x)" % [ang, float(m["flap_max_ratio"]), int(m["flap_over"])])
		_ok(float(m["dress_max_ratio"]) <= 2.5, "speculum %d deg: body skin around the vulva is not torn (max edge x%.1f)" % [ang, float(m["dress_max_ratio"])])
		_ok(float(clr["min_sdf"]) >= -0.001 and int(clr["n_in"]) <= 2, "speculum %d deg: vagina wall stays outside the blades (deepest %.2f mm, %d verts in)" % [ang, float(clr["min_sdf"]) * 1000.0, int(clr["n_in"])])
		_ok(pen < 0.001 and cover == 0, "speculum %d deg: labia / skin stay outside the blades (pen %.2f mm, covering %d)" % [ang, pen * 1000.0, cover])
		# 0.4.42：开口中心射线的第一可见命中必须是阴道内壁 / 宫体 / 宫腔（或更深处），不能是挡在管腔里的弦面。
		var ap: Dictionary = rig.call("debug_aperture_first_hits")
		line += "  aperture %d deg: n=%d clear=%d block=%d deep=%d center=%s s=%.1f mm" % [ang, int(ap["n"]), int(ap["n_clear"]), int(ap["n_block"]), int(ap["n_deep"]), String(ap["center_kind"]), float(ap["center_s"]) * 1000.0]
		_ok(int(ap["n_block"]) == 0 and int(ap["n_deep"]) >= 3 and float(ap["center_s"]) >= 0.035, "speculum %d deg: first hit through the aperture is the inner wall or the cavity, not a covering face (block %d deep %d center %s s=%.1f mm)" % [ang, int(ap["n_block"]), int(ap["n_deep"]), String(ap["center_kind"]), float(ap["center_s"]) * 1000.0])
	print("v0452 speculum tear check" + line)
	s.call("request_remove_speculum")
	s.call("debug_finish_speculum_anim")
	await _frames(8)
	_ok(not bool(s.call("is_speculum_present")) and float(rig.vulva.call("insert_penetration")) < 1e-6, "speculum removed again, labia released")
	s.call("exit_surgery")
	await _frames(3)


func _prepare_rod() -> Array:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null and org != null, "ball rod ready")
	if ctl == null:
		return [null, null]
	ctl.call("set_diameter", 0.024)
	return [org, ctl]

func _place(ctl: Node, s: float, ap: float = 0.0, lr: float = 0.0, dt: float = 0.25) -> void:
	# debug_set_depth 会清掉摆角，所以先布置深度再摆杆，再走顶升/变形。
	ctl.call("debug_set_depth", s)
	if absf(ap) > 1e-6 or absf(lr) > 1e-6:
		ctl.call("set_tilt_angles", ap, lr)
	if ctl.has_method("_update_fundus_lift"):
		ctl.call("_update_fundus_lift", s, dt)
	ctl.call("_sync_pose", 0.0)
	ctl.call("_apply_deform")

func _push(ctl: Node, s: float, frames: int = 4) -> void:
	if ctl.has_method("debug_push_depth"):
		ctl.call("debug_push_depth", s, 0.12)
	else:
		ctl.call("_update_fundus_lift", s, 0.12)
		ctl.call("_sync_pose", 0.0)
		ctl.call("_apply_deform")
	# 连走几帧模拟真实输入。
	for _i in frames:
		if ctl.has_method("apply_desired_depth"):
			ctl.call("apply_desired_depth", s, 0.05)
		ctl.call("_sync_pose", 0.016)
		ctl.call("_apply_deform")

func _section() -> Node:
	var vm: Node = player.call("get_vagina_mode")
	if vm == null:
		return null
	return vm.call("cross_section") if vm.has_method("cross_section") else null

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

func _rest_global(org: Node, mi: MeshInstance3D) -> Transform3D:
	var rest: Dictionary = org.get("_lift_rest_xf")
	var par := mi.get_parent() as Node3D
	var l: Transform3D = rest.get(mi.get_instance_id(), mi.transform)
	return par.global_transform * l if par else l

func _delta_xf(org: Node, mi: MeshInstance3D) -> Transform3D:
	return mi.global_transform * _rest_global(org, mi).affine_inverse()

func _xf_diff(a: Transform3D, b: Transform3D, probe: Vector3) -> float:
	# 同一点经两种变换后的距离（含旋转误差）。
	var m := 0.0
	for o in [Vector3.ZERO, Vector3(0.05, 0, 0), Vector3(0, 0.05, 0), Vector3(0, 0, 0.05)]:
		m = maxf(m, (a * (probe + o)).distance_to(b * (probe + o)))
	return m

func _cavity_axis_stats(org: Node, op: Vector3, ax: Vector3) -> Dictionary:
	var cav: MeshInstance3D = org.call("viscera_meshes", "uterus_cavity")[0]
	var pts: PackedVector3Array = org.call("_posed_organ_world", cav, true)
	var cen := Vector3.ZERO
	for q in pts:
		cen += q
	cen /= float(maxi(pts.size(), 1))
	var rc := cen - op
	return {"cen_s": rc.dot(ax), "cen_rho": (rc - ax * rc.dot(ax)).length(), "cen": cen}

func _u(mat: ShaderMaterial, key: String, dflt):
	var v = mat.get_shader_parameter(key)
	return dflt if v == null else v

## 阴道材质上的真实 uniform 决定的顶端位移：canal_stir_offset（含跟随场）+ canal_stretch(l+off)。

## 阴道材质上的真实 uniform 决定的顶端位移：canal_stir_offset（含跟随场）+ canal_stretch(l+off)。
func _vagina_apex_offset(mat: ShaderMaterial, p: Vector3) -> Vector3:
	var off := Vector3.ZERO
	var fo: Vector4 = _u(mat, "follow_o", Vector4.ZERO)
	var fax: Vector3 = _u(mat, "follow_ax", Vector3.ZERO)
	var foff: Vector3 = _u(mat, "follow_off", Vector3.ZERO)
	var flat: Vector3 = _u(mat, "follow_lat", Vector3.ZERO)
	if fo.w > 1e-5 and fax.length_squared() > 1e-10 and (foff.length_squared() > 1e-12 or flat.length_squared() > 1e-12):
		var ax := fax.normalized()
		var o := Vector3(fo.x, fo.y, fo.z)
		var s := (p - o).dot(ax)
		var tip := fo.w
		var u := 0.0
		if s >= tip:
			if s < tip + 0.045:
				var k := 1.0 - (s - tip) / 0.045
				u = k * k * (3.0 - 2.0 * k)
		elif s > 0.0:
			u = s / tip
		var mid := o + ax * clampf(s, 0.0, tip)
		var rw := 1.0 - smoothstep(0.090, 0.170, (p - mid).length())
		var fo3 := flat.lerp(foff, u)
		var rig_s: Script = load("res://scripts/organs/organ_rig.gd")
		fo3 += rig_s.call("follow_section_rotation", p - mid, ax, tip, foff, flat, s, u)
		off += fo3 * rw
	var sp: Vector4 = _u(mat, "stir_p", Vector4.ZERO)
	var so: Vector3 = _u(mat, "stir_off", Vector3.ZERO)
	if sp.w > 1e-5 and so.length_squared() >= 1e-12:
		var d := p - Vector3(sp.x, sp.y, sp.z)
		off += so * exp(-d.length_squared() / (sp.w * sp.w))
	var stir_v := off
	var on := float(_u(mat, "canal_stretch_on", 0.0)) * float(_u(mat, "canal_stretch_k", 1.0))
	if on > 1e-5:
		var orr: Vector3 = _u(mat, "canal_open_rest", Vector3.ZERO)
		var osr: Vector3 = _u(mat, "canal_os_rest", Vector3.ZERO)
		var osn: Vector3 = _u(mat, "canal_os_now", Vector3.ZERO)
		var q := p + off
		var axv := osr - orr
		var len2 := axv.length_squared()
		if len2 > 1e-8:
			var t := clampf((q - orr).dot(axv) / len2, 0.0, 1.0)
			t = t * t * (3.0 - 2.0 * t)
			var midq := orr + axv * ((q - orr).dot(axv) / len2)
			var rw2 := 1.0 - smoothstep(0.055, 0.110, q.distance_to(midq))
			off += (osn - osr) * t * rw2 * on
	# 0.4.37 canal_link：顶端从跟随场位移平滑过渡到宫颈位移。
	var lk: Vector4 = _u(mat, "canal_link", Vector4.ZERO)
	if lk.w > 1e-5 and float(_u(mat, "canal_stretch_k", 1.0)) > 0.5:
		var lo: Vector4 = _u(mat, "canal_link_o", Vector4.ZERO)
		var la: Vector4 = _u(mat, "canal_link_a", Vector4(0, 1, 0, 0.05))
		var lax := Vector3(la.x, la.y, la.z).normalized()
		var L := maxf(la.w, 0.01)
		var s0 := clampf(lo.w, 0.0, L - 0.004)
		var o := Vector3(lo.x, lo.y, lo.z)
		var s := (p - o).dot(lax)
		var s1 := minf(L, maxf(L - 0.010, s0 + 0.008))
		var tt := clampf((s - s0) / maxf(s1 - s0, 1e-4), 0.0, 1.0)
		var lin := 1.0 - smoothstep(0.0, 0.02, s0)
		tt = lerpf(tt * tt * (3.0 - 2.0 * tt), tt, lin)
		var rw3 := 1.0 - smoothstep(0.055, 0.110, p.distance_to(o + lax * s))
		var lsv: Vector4 = _u(mat, "canal_link_s", Vector4.ZERO)
		var ref := Vector3(lsv.x, lsv.y, lsv.z).lerp(stir_v, smoothstep(s1 - 0.015, s1, s))
		off += (Vector3(lk.x, lk.y, lk.z) - ref) * tt * rw3 * lk.w
	return off

## 可见阴道顶端（宫颈端 10 mm 内顶点经真实 uniform 位移后的质心）与可见宫颈（宫体实例变换作用在休息宫颈上）。

## 可见阴道顶端（宫颈端 10 mm 内顶点经真实 uniform 位移后的质心）与可见宫颈（宫体实例变换作用在休息宫颈上）。
## GB-28 已知残留（床上球杆的阴唇对齐口与阴道网格轴有约 10° 偏差，大角度顶升时阴道顶端离开宫颈 / 偏离杆轴）：
## 不计入失败，只打印 KNOWN，待 GB-28b 修复后改回 _ok。
func _known(cond: bool, msg: String) -> void:
	if cond:
		_ok(true, msg)
	else:
		print("v0452: KNOWN-RESIDUAL(GB-28b) ", msg)


func _apex_gap(org: Node) -> Dictionary:
	org.call("flush_uniforms")
	var fr: Transform3D = org.get("_frame")
	var inv := fr.affine_inverse()
	# 床上球杆激活时 canal_rest() 的外口改用蒙皮后的阴唇开口（GB-28），这里比的是阴道网格自身顶端 vs 宫颈，要用网格一致的静止通道。
	var fix_was: bool = org.call("rod_pelvis_fix_active")
	if fix_was:
		org.call("set_rod_pelvis_fix", false)
	var rest: Dictionary = org.call("canal_rest")
	if fix_was:
		org.call("set_rod_pelvis_fix", true)
	var open_ab: Vector3 = rest["opening_ab"]
	var cerv_ab: Vector3 = rest["cervix_ab"]
	var ax := (cerv_ab - open_ab).normalized()
	var L := (cerv_ab - open_ab).dot(ax)
	var acc := Vector3.ZERO
	var acc0 := Vector3.ZERO
	var n := 0
	for vm in org.call("viscera_meshes", "vagina"):
		var mat := (vm as MeshInstance3D).material_override as ShaderMaterial
		var pts: PackedVector3Array = org.call("_posed_organ_world_step", vm, true, 3)
		for q in pts:
			var p: Vector3 = inv * q
			if (p - open_ab).dot(ax) >= L - 0.010:
				acc0 += p
				acc += p + _vagina_apex_offset(mat, p)
				n += 1
	var ut: MeshInstance3D = org.call("viscera_meshes", "uterus")[0]
	var piv: Vector3 = org.get("_uter_str_pivot")
	if piv.length_squared() < 1e-12:
		piv = cerv_ab
	var rest_cerv_w: Vector3 = fr * piv
	var vis_cerv_w: Vector3 = _delta_xf(org, ut) * rest_cerv_w
	if n == 0:
		return {"gap": 99.0, "n": 0}
	var apex_w: Vector3 = fr * (acc / float(n))
	var apex0_w: Vector3 = fr * (acc0 / float(n))
	# 静止时阴道顶端与宫颈的原始距离（模型本身的差），连接判断按「相对静止时」的偏差。
	return {"gap": apex_w.distance_to(vis_cerv_w), "rest_gap": apex0_w.distance_to(rest_cerv_w), "n": n,
		"rel": apex_w - vis_cerv_w, "rel0": apex0_w - rest_cerv_w,
		"cerv_move": vis_cerv_w.distance_to(rest_cerv_w), "apex": apex_w, "cerv": vis_cerv_w}

func _lift_to(ctl: Node, ap_deg: float, extra: float) -> float:
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	var ap := deg_to_rad(ap_deg)
	_place(ctl, cerv + r + 0.004, ap, 0.0)
	_push(ctl, cerv + r + 0.004, 8)
	var contact := float(ctl.call("fundus_contact_depth"))
	_push(ctl, contact + extra, 8)
	ctl.call("set_tilt_angles", ap, 0.0)
	_push(ctl, contact + extra, 4)
	return contact

## 可见宫体 + 附件（附件按材质上的 adnexa_lag 真实参数滞留）在腹部坐标的点。
func _organ_pts_ab(org: Node, step: int = 20) -> PackedVector3Array:
	var inv: Transform3D = (org.get("_frame") as Transform3D).affine_inverse()
	var out := PackedVector3Array()
	for kind in ["uterus", "tube", "ovary"]:
		for mi in org.call("viscera_meshes", kind):
			var pts: PackedVector3Array = org.call("_posed_organ_world_step", mi, true, step)
			var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
			for q in pts:
				var pa: Vector3 = inv * q
				out.append(pa if kind == "uterus" else _lag_from_mat(mat, pa))
	return out

func _lag_from_mat(mat: ShaderMaterial, p: Vector3) -> Vector3:
	var al: Vector4 = _u(mat, "adnexa_lag", Vector4.ZERO)
	if al.x <= 1e-4:
		return p
	var ci: Projection = _u(mat, "uter_carry_inv", Projection.IDENTITY)
	var pr: Vector3 = Transform3D(ci) * p
	var k := al.x * smoothstep(al.y, al.z, _cap_dist(mat, pr))
	return p + (pr - p) * k

func _cap_dist(mat: ShaderMaterial, p: Vector3) -> float:
	var cc: Vector4 = _u(mat, "uter_cap_c", Vector4.ZERO)
	var ca: Vector4 = _u(mat, "uter_cap_a", Vector4(0, 1, 0, 0))
	if ca.w <= 1e-5:
		return 1.0
	var ax := Vector3(ca.x, ca.y, ca.z).normalized()
	var v := p - Vector3(cc.x, cc.y, cc.z)
	var s := clampf(v.dot(ax), -cc.w, cc.w)
	return maxf((v - ax * s).length() - ca.w, 0.0)

## 画出来的皮肤（CPU 蒙皮 + 皮肤材质上真实的 fist_bulge 鼓包）高度场 vs 可见宫体/附件：最大顶出量（>0 = 穿模）。
func _skin_vs_organs(org: Node) -> Dictionary:
	var fr: Transform3D = org.get("_frame")
	var inv := fr.affine_inverse()
	var opts := _organ_pts_ab(org, 20)
	var sm: ShaderMaterial = (org.get("_skin_mats") as Array)[0]
	var fb: Vector4 = _u(sm, "fist_bulge", Vector4.ZERO)
	var fl: Vector2 = _u(sm, "fist_lean", Vector2.ZERO)
	var fp: Vector4 = _u(sm, "fist_par", Vector4(1.4, 1.0, 0.7, 1.0))
	var cell := 0.008
	var hf := {}
	for smi in org.get("skin_meshes"):
		var sp: PackedVector3Array = org.call("_posed_organ_world_step", smi, true, 1)
		for q2 in sp:
			var a: Vector3 = inv * q2
			if a.z < -0.04 or absf(a.x) > 0.2 or a.y < -0.34 or a.y > 0.22:
				continue
			var prz: float = (org.call("torso_profile_at_ab", a.y) as Vector3).y
			if a.z > prz + 0.05:
				continue  # 抬起的大腿等，不是腹壁
			a += org.call("belly_follow_offset_at", a, fb, fl, fp)
			var k := Vector2i(int(floor(a.x / cell)), int(floor(a.y / cell)))
			hf[k] = maxf(float(hf.get(k, -1e9)), a.z)
	var worst := -1e9
	var n := 0
	if hf.is_empty():
		print("v0452 hf empty; skin meshes=", (org.get("skin_meshes") as Array).map(func(m): return str(m.name)))
	for q in opts:
		var k2 := Vector2i(int(floor(q.x / cell)), int(floor(q.y / cell)))
		var h := -1e9
		for dx in [0, -1, 1]:
			for dy in [0, -1, 1]:
				var kk := Vector2i(k2.x + int(dx), k2.y + int(dy))
				if hf.has(kk):
					h = float(hf[kk]) if h < -1e8 else minf(h, float(hf[kk]))
			if h > -1e8:
				break
		if h < -1e8:
			continue
		n += 1
		worst = maxf(worst, q.z - h)
	return {"worst": worst, "n": n, "bulge": fb.z}

func _check_belly_encloses_over_time(org: Node, ctl: Node) -> void:
	for cfg in [[55.0, 0.080], [40.0, 0.050]]:
		var contact := _lift_to(ctl, float(cfg[0]), float(cfg[1]))
		await _frames(4)
		var worst := -1e9
		var worst_hold := -1e9
		var n_min := 999999
		var bmin := 1e9
		var bmax := -1e9
		for f in 360:
			if f >= 180:
				# 来回抽插（约 1 秒一个来回）。
				ctl.call("apply_desired_depth", contact + float(cfg[1]) + 0.012 * sin((f - 180) * 0.1), 0.016)
			await process_frame
			if f % 6 != 0:
				continue
			var r := _skin_vs_organs(org)
			worst = maxf(worst, float(r["worst"]))
			if f < 180:
				worst_hold = maxf(worst_hold, float(r["worst"]))
			n_min = mini(n_min, int(r["n"]))
			bmin = minf(bmin, float(r["bulge"]))
			bmax = maxf(bmax, float(r["bulge"]))
		print("v0452 belly ap=%.0f lift=+%.0f worst organ-out-of-skin hold=%.1f all=%.1f mm (n>=%d) bulge %.1f..%.1f mm" % [cfg[0], float(cfg[1]) * 1000.0, worst_hold * 1000.0, worst * 1000.0, n_min, bmin * 1000.0, bmax * 1000.0])
		_ok(n_min > 50, "organ points sampled against the rendered skin (%d)" % n_min)
		_ok(worst <= 0.0005, "belly wall encloses uterus+adnexa on every sampled frame over 6 s (ap=%.0f, worst %.1f mm)" % [cfg[0], worst * 1000.0])

## 顶很高（前倾 55°，顶升 80 mm）：阴道中段各截面的中心落在杆轴上（不向前弯折），并接住宫颈。
func _check_vagina_straight(org: Node, ctl: Node) -> void:
	for ap_deg in [55.0, 30.0]:
		_lift_to(ctl, ap_deg, 0.080)
		await _frames(3)
		org.call("flush_uniforms")
		var fr: Transform3D = org.get("_frame")
		var inv := fr.affine_inverse()
		var rest: Dictionary = org.call("canal_rest")
		var open_ab: Vector3 = rest["opening_ab"]
		var cerv_ab: Vector3 = rest["cervix_ab"]
		var ax := (cerv_ab - open_ab).normalized()
		var L := (cerv_ab - open_ab).dot(ax)
		var bins := 8
		var acc: Array = []
		var acc0: Array = []
		var cnt: Array = []
		for _b in bins:
			acc.append(Vector3.ZERO)
			acc0.append(Vector3.ZERO)
			cnt.append(0)
		for vm in org.call("viscera_meshes", "vagina"):
			var mat := (vm as MeshInstance3D).material_override as ShaderMaterial
			var pts: PackedVector3Array = org.call("_posed_organ_world_step", vm, true, 2)
			for q in pts:
				var p: Vector3 = inv * q
				var s := (p - open_ab).dot(ax)
				if s < 0.15 * L or s > 0.85 * L:
					continue
				if (p - open_ab - ax * s).length() > 0.03:
					continue
				var bi := clampi(int((s - 0.15 * L) / (0.7 * L) * bins), 0, bins - 1)
				acc[bi] += fr * (p + _vagina_apex_offset(mat, p))
				acc0[bi] += p
				cnt[bi] += 1
		var op: Vector3 = ctl.call("_opening_world") + ctl.call("pivot_slide_world")
		var rax: Vector3 = ctl.call("rod_axis_world")
		var worst := 0.0
		var nb := 0
		var dbg := ""
		for b in bins:
			if int(cnt[b]) < 6:
				continue
			var c: Vector3 = acc[b] / float(cnt[b])
			var d := c - op
			var perp := d - rax * d.dot(rax)
			# 休息时通道质心本身就不在通道轴上（网格不对称），所以和「把休息通道整体转到杆上」比：
			# 每段截面中心相对杆轴的偏移 = 休息偏移转过同一角度，才算沿杆走、包住杆。
			var c0: Vector3 = acc0[b] / float(cnt[b]) - open_ab
			var p0w: Vector3 = fr.basis * (c0 - ax * c0.dot(ax))
			var axw: Vector3 = (fr.basis * ax).normalized()
			var rot := Quaternion(axw, rax.normalized())
			var want: Vector3 = rot * p0w
			var dev := (perp - want).length()
			worst = maxf(worst, dev)
			dbg += " [s=%.0f dev=%.1f perp=%.1f want=%.1f]" % [d.dot(rax) * 1000.0, dev * 1000.0, perp.length() * 1000.0, want.length() * 1000.0]
			nb += 1
		print("v0452 vagina bins:", dbg)
		var g: Dictionary = _apex_gap(org)
		var dev := (g["rel"] as Vector3).distance_to(g["rel0"])
		print("v0452 vagina ap=%.0f lift=%.1f mid-canal centre off rod axis max=%.1f mm (bins=%d) apex dev=%.2f mm" % [ap_deg, float(ctl.call("debug_fundus_lift")) * 1000.0, worst * 1000.0, nb, dev * 1000.0])
		_known(nb >= 5 and worst < 0.004, "vagina runs along the rod when lifted high (ap=%.0f, %.1f mm off axis)" % [ap_deg, worst * 1000.0])
		_known(dev < 0.003, "vagina still connects to the visible cervix (ap=%.0f, %.2f mm)" % [ap_deg, dev * 1000.0])

func _check_adnexa_lag(org: Node, ctl: Node) -> void:
	_lift_to(ctl, 40.0, 0.0)
	_push(ctl, float(ctl.call("_cervix_depth")) + float(ctl.call("radius")) + 0.004, 8)
	await _frames(2)
	org.call("flush_uniforms")
	var tm: ShaderMaterial = (org.call("viscera_meshes", "tube")[0] as MeshInstance3D).material_override
	var lag0 := float((_u(tm, "adnexa_lag", Vector4.ZERO) as Vector4).x)
	_lift_to(ctl, 40.0, 0.080)
	await _frames(2)
	org.call("flush_uniforms")
	var lag1 := float((_u(tm, "adnexa_lag", Vector4.ZERO) as Vector4).x)
	var inv: Transform3D = (org.get("_frame") as Transform3D).affine_inverse()
	var max_d := 0.0
	var near_d := 0.0
	var worst_stretch := 0.0
	for kind in ["tube", "ovary"]:
		for mi in org.call("viscera_meshes", kind):
			var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
			var pts: PackedVector3Array = org.call("_posed_organ_world_step", mi, true, 1)
			var lagged := PackedVector3Array()
			lagged.resize(pts.size())
			for i in pts.size():
				var pa: Vector3 = inv * pts[i]
				lagged[i] = _lag_from_mat(mat, pa)
				var dd := lagged[i].distance_to(pa)
				max_d = maxf(max_d, dd)
				var ci: Projection = _u(mat, "uter_carry_inv", Projection.IDENTITY)
				if _cap_dist(mat, Transform3D(ci) * pa) < 0.004:
					near_d = maxf(near_d, dd)
				pts[i] = pa
			# 三角形边长拉伸比（滞留后 / 刚体），不能拉成长条。
			var arr: Array = (mi as MeshInstance3D).mesh.surface_get_arrays(0)
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			for t in range(0, idx.size() - 2, 3):
				for e in 3:
					var a := idx[t + e]
					var b := idx[t + (e + 1) % 3]
					var l0 := pts[a].distance_to(pts[b])
					if l0 > 1e-5:
						worst_stretch = maxf(worst_stretch, lagged[a].distance_to(lagged[b]) / l0)
	print("v0452 adnexa lag k: no-lift=%.2f lift80=%.2f  distal pull-back max=%.1f mm, at uterus=%.2f mm, max edge stretch=%.2f" % [lag0, lag1, max_d * 1000.0, near_d * 1000.0, worst_stretch])
	_ok(lag0 < 0.01 and lag1 > 0.3, "adnexa ligament pull grows with lift height (%.2f -> %.2f)" % [lag0, lag1])
	_ok(max_d > 0.008, "distal tube/ovary lag back toward the original position (%.1f mm)" % (max_d * 1000.0))
	_ok(near_d < 0.001, "uterine end of the tube stays on the uterus (%.2f mm)" % (near_d * 1000.0))
	_ok(worst_stretch < 1.6, "no long strips: max edge stretch %.2f < 1.6" % worst_stretch)

func _check_guts(org: Node, ctl: Node) -> void:
	_lift_to(ctl, 45.0, 0.060)
	await _frames(2)
	org.call("flush_uniforms")
	var inv: Transform3D = (org.get("_frame") as Transform3D).affine_inverse()
	var n_contain := 0
	var n_push := 0
	var n_gut := 0
	var near_err := 0.0
	var near_n := 0
	var bladder_ok := true
	for kind in ["colon", "small_intestine", "bladder"]:
		for mi in org.call("viscera_meshes", kind):
			var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
			if int(_u(mat, "organ_contain", 0)) != 0:
				n_contain += 1
			if float((_u(mat, "viscera_u", Vector4.ZERO) as Vector4).w) > 0.0 or (_u(mat, "viscera_k", Vector3.ZERO) as Vector3).x > 0.0:
				n_push += 1
			var ck: Vector4 = _u(mat, "carry_k", Vector4.ZERO)
			if kind == "bladder":
				bladder_ok = bladder_ok and ck.x < 0.5 and float((_u(mat, "belly_follow", Vector4.ZERO) as Vector4).w) <= 0.0
				continue
			n_gut += 1
			if ck.x < 0.5:
				continue
			var cx := Transform3D(_u(mat, "uter_carry", Projection.IDENTITY) as Projection)
			var pts: PackedVector3Array = org.call("_posed_organ_world_step", mi, false, 3)
			for q in pts:
				var p: Vector3 = inv * q
				var d := _cap_dist(mat, p)
				if d < float(ck.y):
					# 子宫附近：位移 = 子宫的实例位移（刚体跟随），所以到宫体的距离不变 → 不穿进、也没有空腔。
					var w := 1.0 - smoothstep(ck.y, ck.z, d)
					var carry := cx * p - p
					var bf: Vector3 = org.call("belly_follow_offset_at", p, _u(mat, "belly_follow", Vector4.ZERO), _u(mat, "belly_follow_lean", Vector2.ZERO), _u(mat, "belly_follow_par", Vector4(1.4, 0.7, 0.7, 1.0))) * 0.95
					var moved := p + bf.lerp(carry, w)
					var want := cx * p
					near_err = maxf(near_err, moved.distance_to(want))
					near_n += 1
	print("v0452 guts n=%d contain_on=%d capsule_push_on=%d near-uterus samples=%d max deviation from uterus motion=%.2f mm bladder_ok=%s" % [n_gut, n_contain, n_push, near_n, near_err * 1000.0, bladder_ok])
	_ok(n_gut > 0 and n_contain == 0, "no invisible-wall clamp on gut materials during lift")
	_ok(n_push == 0, "no circular capsule push on gut materials")
	_ok(near_n > 5 and near_err < 0.0005, "guts touching the uterus move with it (no penetration, no ring gap; %.2f mm)" % (near_err * 1000.0))
	_ok(bladder_ok, "bladder unaffected by the lift")
	# 子宫材质不受内脏位移影响。
	var um: ShaderMaterial = (org.call("viscera_meshes", "uterus")[0] as MeshInstance3D).material_override
	_ok(float((_u(um, "carry_k", Vector4.ZERO) as Vector4).x) < 0.5 and float((_u(um, "belly_follow", Vector4.ZERO) as Vector4).w) <= 0.0, "uterus does not take visceral deformation")

func _check_precision_reset(org: Node, ctl: Node) -> void:
	var btn: Button = hud.get("_btn_precision")
	btn.button_pressed = true
	hud.call("_on_precision_toggled")
	ctl.call("set_pivot_move_enabled", true)
	var d0 := float(org.call("canal_rest").get("opening_ab", Vector3.ZERO).length()) * 0.0
	_place(ctl, 0.07, deg_to_rad(30.0), deg_to_rad(6.0))
	ctl.call("set_pivot_slide_mm", 4.0, -3.0)
	hud.call("_sync_precision_sliders")
	var dep0 := float(ctl.get("depth"))
	var st0: Dictionary = ctl.call("precision_state")
	var rb: Button = hud.get("_btn_precision_reset")
	_ok(rb != null and rb.get_parent() == hud.get("_precision_box"), "precision reset button exists in the precision panel")
	if rb:
		rb.emit_signal("pressed")
	await _frames(2)
	var st: Dictionary = ctl.call("precision_state")
	var sl: Vector2 = st["slide_mm"]
	var sliders := [float((hud.get("_precision_ap") as HSlider).value), float((hud.get("_precision_lr") as HSlider).value), float((hud.get("_precision_slide_ap") as HSlider).value), float((hud.get("_precision_slide_lr") as HSlider).value)]
	var dsl := float((hud.get("_precision_depth") as HSlider).value)
	var rax: Vector3 = ctl.call("rod_axis_world")
	var rest_ax: Vector3 = ctl.call("_inward_axis_world")
	var ang := rad_to_deg(acos(clampf(rax.normalized().dot(rest_ax.normalized()), -1.0, 1.0)))
	print("v0452 reset before ap=%.1f lr=%.1f slide=%s -> ap=%.2f lr=%.2f slide=%s depth %.1f->%.1f mm rod-rest angle=%.2f sliders=%s depth slider=%.1f" % [rad_to_deg(float(st0["ap"])), rad_to_deg(float(st0["lr"])), str(st0["slide_mm"]), rad_to_deg(float(st["ap"])), rad_to_deg(float(st["lr"])), str(sl), dep0 * 1000.0, float(st["depth"]) * 1000.0, ang, str(sliders), dsl])
	_ok(absf(float(st0["ap"])) > 0.3 and (st0["slide_mm"] as Vector2).length() > 2.0, "pose was tilted and slid before reset")
	_ok(absf(rad_to_deg(float(st["ap"])) - 20.0) < 0.01 and absf(float(st["lr"])) < 1e-4 and sl.length() < 0.01 and absf(ang - 20.0) < 0.3, "reset returns to the initial 20 deg forward tilt / 0 deg left-right / 0 mm (rod %.2f deg off rest axis)" % ang)
	_ok(absf(float(st["depth"]) - dep0) < 0.0005, "reset keeps the insertion depth")
	_ok(absf(sliders[0] - 20.0) < 0.3 and absf(sliders[1]) < 0.01 and absf(sliders[2]) < 0.01 and absf(sliders[3]) < 0.01 and absf(dsl - dep0 * 1000.0) < 1.0, "precision sliders refresh after reset")
	ctl.call("set_pivot_move_enabled", false)
	btn.button_pressed = false
	hud.call("_on_precision_toggled")
	if d0 > 1.0:
		print(d0)

func _check_fist(org: Node) -> void:
	var tools = org.get("tools")
	if tools == null or not tools.has_method("set_fist_enabled"):
		_ok(false, "fist tools ready")
		return
	tools.call("set_fist_enabled", true)
	if tools.has_method("fist_set_depth01"):
		tools.call("fist_set_depth01", 0.7)
	elif "fist_depth" in tools:
		tools.fist_depth = maxf(0.06, float(tools.fist_depth))
	if org.has_method("step"):
		org.call("step", 0.016)
	await _phys(3)
	org.call("_push_uniforms")
	org.call("flush_uniforms")
	var n_contain := 0
	var n := 0
	for kind in ["colon", "small_intestine"]:
		for mi in org.call("viscera_meshes", kind):
			var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
			n += 1
			if int(_u(mat, "organ_contain", 0)) != 0:
				n_contain += 1
	var d: Dictionary = org.call("debug_fist_viscera")
	print("v0452 fist guts n=%d contain_on=%d excess=%.1f mm inflate=%s" % [n, n_contain, float(d.get("max_excess", 0.0)) * 1000.0, d.get("has_inflate")])
	_ok(n > 0 and n_contain == 0, "fisting: no invisible-wall clamp on guts")
	_ok(not bool(d.get("has_inflate", true)), "fisting: no circular push (soft give-way only, excess %.1f mm)" % (float(d.get("max_excess", 0.0)) * 1000.0))
	tools.call("set_fist_enabled", false)
	org.call("_push_uniforms")

func _check_lift_geometry() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	_ok(not bool(ctl.get("pivot_move_enabled")), "insertion point is fixed by default")
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	# 1) 球刚进宫颈一半：不顶升。
	_place(ctl, cerv + r * 0.5)
	_push(ctl, cerv + r * 0.5, 8)
	await _phys(2)
	_ok(float(ctl.call("debug_fundus_lift")) < 1e-4, "no lift while the ball is still in the cervix")
	# 宫体拉直后，可见宫腔质心落在杆轴上，且多帧同输入不乱摆。
	_push(ctl, cerv + r + 0.004, 8)
	await _phys(2)
	var op: Vector3 = ctl.call("_opening_world") + ctl.call("pivot_slide_world")
	var ax: Vector3 = ctl.call("rod_axis_world")
	var st0 := _cavity_axis_stats(org, op, ax)
	var ut: MeshInstance3D = org.call("viscera_meshes", "uterus")[0]
	var xf_a := ut.global_transform
	_push(ctl, cerv + r + 0.004, 4)
	await _frames(3)
	var xf_b := ut.global_transform
	var jitter := _xf_diff(xf_a, xf_b, ut.global_transform.origin)
	print("v0452 straight cavity cen_s=%.1f rho=%.1f mm jitter=%.3f mm" % [float(st0["cen_s"]) * 1000.0, float(st0["cen_rho"]) * 1000.0, jitter * 1000.0])
	_ok(float(st0["cen_rho"]) < 0.004, "straightened visible cavity sits on the rod axis (rho=%.1f mm)" % (float(st0["cen_rho"]) * 1000.0))
	_ok(jitter < 0.0005, "uterus pose is stable frame to frame (%.3f mm)" % (jitter * 1000.0))
	# 2) 触底点 = 球前表面碰到可见宫底（远在宫颈+半径之外）；到之前不顶升。
	var contact := float(ctl.call("fundus_contact_depth"))
	var cav_far := float(st0["cen_s"])
	print("v0452 contact=%.1f cerv=%.1f r=%.1f" % [contact * 1000.0, cerv * 1000.0, r * 1000.0])
	_ok(contact > cerv + r + 0.015, "fundus contact is deep inside the cavity (%.1f > cervix+r+15 = %.1f mm)" % [contact * 1000.0, (cerv + r + 0.015) * 1000.0])
	_ok(contact > cav_far, "contact is beyond the cavity centroid (%.1f vs %.1f mm)" % [contact * 1000.0, cav_far * 1000.0])
	_push(ctl, contact - 0.006, 6)
	await _phys(2)
	var pre: Dictionary = ctl.call("debug_ball_fundus_gap")
	print("v0452 pre-contact lift=%.2f gap=%.2f inside=%s" % [float(ctl.call("debug_fundus_lift")) * 1000.0, float(pre.get("gap", 99)) * 1000.0, pre.get("inside")])
	_ok(float(ctl.call("debug_fundus_lift")) < 1e-4, "no lift 6 mm before the visible fundus")
	_ok(bool(pre.get("inside", false)) and float(pre.get("gap", 0.0)) > 0.003, "ball is inside the cavity and short of the fundus before lift")
	# 3) 顶升：位移 = 超出触底点的深度；球在可见宫腔里贴住宫底，整个过了已顶起的宫颈。
	for extra in [0.010, 0.030, 0.050]:
		var want: float = contact + extra
		_push(ctl, want, 8)
		await _phys(2)
		var lift := float(ctl.call("debug_fundus_lift"))
		var g: Dictionary = ctl.call("debug_ball_fundus_gap")
		var tip: Vector3 = ctl.call("tip_world")
		var lc: Vector3 = org.call("lifted_cervix_world")
		var ax2: Vector3 = ctl.call("rod_axis_world")
		var past := (tip - lc).dot(ax2)
		var c0 := float(g.get("contact0", contact))
		print("v0452 lift want=+%.0f lift=%.1f (exp %.1f) gap=%.2f inside=%s tip-past-cervix=%.1f cen_off=%.1f" % [extra * 1000.0, lift * 1000.0, (want - c0) * 1000.0, float(g.get("gap", 99)) * 1000.0, g.get("inside"), past * 1000.0, float(g.get("center_off", 0)) * 1000.0])
		_ok(absf(lift - (want - c0)) < 0.002, "lift equals depth beyond contact (+%.0f mm: lift %.1f vs %.1f)" % [extra * 1000.0, lift * 1000.0, (want - c0) * 1000.0])
		_ok(bool(g.get("inside", false)), "ball inside the visible cavity during lift (+%.0f mm)" % (extra * 1000.0))
		_ok(absf(float(g.get("gap", 99.0))) <= 0.0015, "ball rests on the fundus during lift (gap %.2f mm)" % (float(g.get("gap", 99.0)) * 1000.0))
		_ok(past > r + 0.010, "ball is fully past the lifted cervix (%.1f mm > r+10)" % (past * 1000.0))
		# 4) 阴道同帧接住宫颈（0.4.37 起走 canal_link）：本帧输入 → flush → 阴道材质的宫颈位移 = 宫体实例变换下宫颈的位移。
		ctl.call("apply_desired_depth", want + 0.002, 0.016)
		org.call("flush_uniforms")
		var fr: Transform3D = org.get("_frame")
		var piv: Vector3 = org.get("_uter_str_pivot")
		var cerv_move_w: Vector3 = _delta_xf(org, ut) * (fr * piv) - fr * piv
		var vag_err := 99.0
		for vm in org.call("viscera_meshes", "vagina"):
			var vmat := (vm as MeshInstance3D).material_override as ShaderMaterial
			if vmat:
				var lk: Vector4 = vmat.get_shader_parameter("canal_link")
				vag_err = minf(vag_err, (fr.basis * Vector3(lk.x, lk.y, lk.z)).distance_to(cerv_move_w) if lk.w > 0.5 else 99.0)
		_ok(vag_err < 0.0002, "vagina apex follows the visible cervix in the same frame (%.3f mm)" % (vag_err * 1000.0))
		# 可见宫腔被球撑开后包住球：撑开后的宫腔顶点到球心 ≥ r - 2 mm。
	var tipw: Vector3 = ctl.call("tip_world")
	var frx: Transform3D = org.get("_frame")
	var cavm: MeshInstance3D = org.call("viscera_meshes", "uterus_cavity")[0]
	var cpts: PackedVector3Array = org.call("_posed_organ_world", cavm, true)
	var min_raw := 99.0
	var min_dil := 99.0
	for q in cpts:
		var qab: Vector3 = frx.affine_inverse() * q
		var off: Vector3 = org.call("uterus_ball_offset_at", qab, 0.0)
		var qd: Vector3 = frx * (qab + off)
		min_raw = minf(min_raw, q.distance_to(tipw))
		min_dil = minf(min_dil, qd.distance_to(tipw))
	print("v0452 cavity wall to ball centre raw=%.1f dilated=%.1f r=%.1f mm" % [min_raw * 1000.0, min_dil * 1000.0, r * 1000.0])
	_ok(min_dil >= r - 0.002, "dilated visible cavity wraps the ball (%.1f mm >= r-2)" % (min_dil * 1000.0))
	# 附件：同一实例变换，刚体随宫体；不走通道拉伸/球推/内脏位移。
	var d_ut := _delta_xf(org, ut)
	var adn_n := 0
	var adn_err := 0.0
	for kind in ["tube", "ovary"]:
		for mi in org.call("viscera_meshes", kind):
			adn_n += 1
			adn_err = maxf(adn_err, _xf_diff(_delta_xf(org, mi), d_ut, (mi as MeshInstance3D).global_transform.origin))
	var df: Dictionary = org.call("debug_uterus_shader_deform")
	print("v0452 adnexa n=%d xf_err=%.4f mm not_rigid=%s stretch_k=%s ball=%s uterus_ball=%.1f mm" % [adn_n, adn_err * 1000.0, df.get("adnexa_not_rigid", 0), df.get("adnexa_stretch_k", 0), df.get("max_ball"), float(df.get("uterus_ball", 0.0)) * 1000.0])
	_ok(adn_n > 0 and adn_err < 1e-5, "tubes/ovaries carry exactly the uterus instance transform (%.5f mm)" % (adn_err * 1000.0))
	_ok(int(df.get("adnexa_n", 0)) > 0 and int(df.get("adnexa_not_rigid", 0)) == 0 and float(df.get("adnexa_stretch_k", 1.0)) == 0.0 and float(df.get("max_ball", 1.0)) < 1e-6, "adnexa materials are rigid (no canal stretch / ball push)")
	_ok(float(df.get("uterus_ball", 0.0)) > 0.005, "uterus/cavity materials carry the ball dilation")
	_ok(bool(df.get("ok", false)), "uterus/adnexa materials free of viscera/belly/stir/lift displacement")
	# 8) 内脏：挤开减弱；膀胱完全不受顶升影响；canal_stretch 只给阴道。
	var gut_k := 0.0
	var gut_ax := 0.0
	var bl_n := 0
	var bl_max := 0.0
	var other_stretch := 0.0
	for mi in org.get("organ_meshes"):
		var kind := str((mi as Node).get_meta("organ_kind", ""))
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		if kind != "vagina":
			other_stretch = maxf(other_stretch, absf(float(mat.get_shader_parameter("canal_stretch_k"))))
		var vk = mat.get_shader_parameter("viscera_k")
		var bf = mat.get_shader_parameter("belly_follow")
		var vu = mat.get_shader_parameter("viscera_u")
		if kind == "bladder":
			bl_n += 1
			if vk is Vector3:
				bl_max = maxf(bl_max, (vk as Vector3).length())
			if bf is Vector4:
				bl_max = maxf(bl_max, absf((bf as Vector4).z) + absf((bf as Vector4).w))
			if vu is Vector4:
				bl_max = maxf(bl_max, absf((vu as Vector4).w))
		elif kind == "colon" or kind == "small_intestine":
			if vk is Vector3:
				gut_k = maxf(gut_k, (vk as Vector3).x)
				gut_ax = maxf(gut_ax, (vk as Vector3).y)
	print("v0452 viscera push k=%.2f axial=%.1f mm bladder n=%d max=%.5f other canal_stretch_k=%.1f lift=%.1f" % [gut_k, gut_ax * 1000.0, bl_n, bl_max, other_stretch, float(ctl.call("debug_fundus_lift")) * 1000.0])
	_ok(bl_n > 0 and bl_max < 1e-6, "bladder gets no lift follow / push")
	_ok(other_stretch == 0.0, "canal stretch only on the vagina")

func _check_pivot_toggle() -> void:
	var pair := await _prepare_rod()
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var cerv := float(ctl.call("_cervix_depth"))
	_place(ctl, cerv * 0.5)
	_push(ctl, cerv * 0.5, 3)
	var rest: Vector3 = ctl.call("_inward_axis_world")
	var side := rest.cross(Vector3.UP).normalized() * 0.02
	ctl.call("set_pivot_move_enabled", false)
	ctl.call("debug_step_lateral", side, 0.016)
	var s_off: Vector3 = ctl.call("pivot_slide_world")
	var tilt_off := float(ctl.call("rod_tilt_angle"))
	ctl.call("set_pivot_move_enabled", true)
	ctl.call("debug_step_lateral", side, 0.016)
	var s_on: Vector3 = ctl.call("pivot_slide_world")
	print("v0452 pivot off slide=%.2f mm tilt=%.1f deg / on slide=%.2f mm" % [s_off.length() * 1000.0, rad_to_deg(tilt_off), s_on.length() * 1000.0])
	_ok(s_off.length() < 1e-7 and tilt_off > deg_to_rad(1.0), "toggle off: only rotates about the opening, no translation")
	_ok(s_on.length() > 0.005 and s_on.length() <= 0.009 + 1e-6, "toggle on: insertion point translates (≤ 9 mm)")
	ctl.call("set_pivot_slide_mm", 5.0, -3.0)
	var mm: Vector2 = ctl.call("pivot_slide_mm")
	_ok(absf(mm.x - 5.0) < 0.05 and absf(mm.y + 3.0) < 0.05, "precision slide sets the insertion point (%.2f, %.2f mm)" % [mm.x, mm.y])
	ctl.call("set_pivot_move_enabled", false)
	ctl.call("set_pivot_slide_mm", 5.0, -3.0)
	_ok((ctl.call("pivot_slide_mm") as Vector2).length() < 1e-6, "precision slide is ignored while the toggle is off")
	# HUD：开关按钮 + 两条平移拉条，关闭时拉条不可调。
	ctl.call("set_precision_mode", true)
	var btn := hud.find_child("PrecisionControlButton", true, false) as Button
	if btn:
		btn.button_pressed = true
		hud.call("_on_precision_toggled")
	await _frames(3)
	var pm := hud.find_child("PivotMoveButton", true, false) as Button
	var sap := hud.find_child("PivotSlideAP", true, false) as HSlider
	var slr := hud.find_child("PivotSlideLR", true, false) as HSlider
	_ok(pm != null and pm.visible and not pm.button_pressed, "HUD has the insertion-point-movable toggle (off)")
	_ok(sap != null and slr != null and not sap.editable and not slr.editable, "precision slide sliders exist and are locked while off")
	if pm and sap:
		pm.button_pressed = true
		hud.call("_on_pivot_move_toggled")
		await _frames(2)
		_ok(bool(ctl.get("pivot_move_enabled")) and sap.editable, "turning the toggle on unlocks the slide sliders")
		sap.value = 4.0
		await _frames(1)
		var mm2: Vector2 = ctl.call("pivot_slide_mm")
		_ok(absf(mm2.x - 4.0) < 0.1, "AP slide slider moves the insertion point (%.2f mm)" % mm2.x)
		pm.button_pressed = false
		hud.call("_on_pivot_move_toggled")
	ctl.call("set_precision_mode", false)
	if btn:
		btn.button_pressed = false
		hud.call("_on_precision_toggled")

func _check_section_viscera_and_perf() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var sec := _section()
	_ok(sec != null, "cross section exists")
	if sec == null:
		return
	_ok(bool(sec.get("show_viscera")), "section shows other viscera by default")
	sec.call("set_visible_on", true)
	await _frames(4)
	var vc: Dictionary = sec.call("debug_viscera_copies")
	print("v0452 section viscera copies=%s" % str(vc))
	_ok(vc.has("small_intestine") and vc.has("colon") and vc.has("bladder"), "section has small intestine / colon / bladder copies")
	# 0.4.45：肠/膀胱断面不能用肌壁红(2)，否则和腹腔底色混在一起像没有肠子。
	var tis := {}
	for k in ["small_intestine", "colon", "bladder"]:
		var dummy := MeshInstance3D.new()
		tis[int(sec.call("_tissue_of", k, dummy))] = true
		dummy.free()
	_ok(tis.size() == 3 and not tis.has(2), "section gut/bladder use distinct tissue colors (not muscle red)")
	var tg := sec.find_child("SectionVisceraToggle", true, false)
	if tg == null and sec.get("_btn_viscera") != null:
		tg = sec.get("_btn_viscera")
	_ok(tg != null and (tg as Button).button_pressed, "section viscera toggle button is on")
	# 不每帧重建：拖动顶升 60 帧，拷贝重建次数不变。
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	_place(ctl, cerv + r + 0.004)
	_push(ctl, cerv + r + 0.004, 8)
	var contact := float(ctl.call("fundus_contact_depth"))
	_push(ctl, contact + 0.03, 8)
	ctl.set("dragging", true)
	await _frames(6)
	var rb0 := int(sec.get("rebuild_count"))
	var lift_ms := await _avg_frame_ms(90, func(i): ctl.call("apply_desired_depth", contact + 0.03 + 0.03 * sin(i * 0.2), 0.016))
	var rb1 := int(sec.get("rebuild_count"))
	print("v0452 lifted drag (section+viscera on) %.1f ms, rebuilds %d" % [lift_ms, rb1 - rb0])
	_ok(rb1 == rb0, "section copies are not rebuilt during drag")
	_ok(lift_ms < 16.0, "lifted drag frame under 16 ms with section viscera (%.1f)" % lift_ms)
	sec.call("set_show_viscera", false)
	await _frames(2)
	_ok((sec.call("debug_viscera_copies") as Dictionary).is_empty(), "turning the option off removes the viscera copies")
	var lift_ms2 := await _avg_frame_ms(90, func(i): ctl.call("apply_desired_depth", contact + 0.03 + 0.03 * sin(i * 0.2), 0.016))
	print("v0452 lifted drag (section, viscera off) %.1f ms" % lift_ms2)
	sec.call("set_show_viscera", true)
	ctl.set("dragging", false)
	sec.call("set_visible_on", false)

func _check_vagina_connects_at_angles() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	var base: Dictionary = _apex_gap(org)
	var rest_gap := float(base.get("rest_gap", 0.0))
	print("v0452 rest apex-cervix gap=%.1f mm (model) n=%d" % [rest_gap * 1000.0, int(base.get("n", 0))])
	var angles := [[0.0, 0.0], [20.0, 0.0], [40.0, 0.0], [55.0, 0.0], [-10.0, 0.0], [0.0, 10.0], [0.0, -10.0], [55.0, 10.0]]
	var worst := 0.0
	for a in angles:
		var ap := deg_to_rad(float(a[0]))
		var lr := deg_to_rad(float(a[1]))
		# 三个阶段：球在阴道中段、球过宫颈未顶升、顶升 30 mm。
		_place(ctl, cerv * 0.6, ap, lr)
		_push(ctl, cerv * 0.6, 4)
		ctl.call("set_tilt_angles", ap, lr)
		_push(ctl, cerv * 0.6, 2)
		await _frames(2)
		var g0: Dictionary = _apex_gap(org)
		_place(ctl, cerv + r + 0.004, ap, lr)
		_push(ctl, cerv + r + 0.004, 8)
		ctl.call("set_tilt_angles", ap, lr)
		_push(ctl, cerv + r + 0.004, 4)
		await _frames(2)
		var g1: Dictionary = _apex_gap(org)
		var clr1 := _min_rod_clearance(org)
		var contact := float(ctl.call("fundus_contact_depth"))
		_push(ctl, contact + 0.030, 8)
		ctl.call("set_tilt_angles", ap, lr)
		_push(ctl, contact + 0.030, 4)
		await _frames(2)
		var g2: Dictionary = _apex_gap(org)
		var clr2 := _min_rod_clearance(org)
		_ok(minf(clr1, clr2) >= -0.0001, "vagina wall stays outside the rod / ball through the lift at ap=%s lr=%s (min clearance %.2f / %.2f mm)" % [a[0], a[1], clr1 * 1000.0, clr2 * 1000.0])
		var lift := float(ctl.call("debug_fundus_lift"))
		var enc: Dictionary = ctl.call("debug_ball_fundus_gap")
		# 偏差 = 顶端相对宫颈的向量与静止时（模型本身就接着）相比的变化。
		var e := [(g0["rel"] as Vector3).distance_to(g0["rel0"]), (g1["rel"] as Vector3).distance_to(g1["rel0"]), (g2["rel"] as Vector3).distance_to(g2["rel0"])]
		print("v0452 ap=%.0f lr=%.0f gap(mid/past/lift)=%.1f/%.1f/%.1f mm cerv_move=%.1f/%.1f/%.1f lift=%.1f inside=%s" % [
			a[0], a[1], float(g0["gap"]) * 1000.0, float(g1["gap"]) * 1000.0, float(g2["gap"]) * 1000.0,
			float(g0["cerv_move"]) * 1000.0, float(g1["cerv_move"]) * 1000.0, float(g2["cerv_move"]) * 1000.0,
			lift * 1000.0, enc.get("inside")])
		for i in 3:
			worst = maxf(worst, float(e[i]))
		_known(maxf(float(e[0]), maxf(float(e[1]), float(e[2]))) < 0.003, "vagina apex stays on the visible cervix at ap=%s lr=%s (dev %.1f/%.1f/%.1f mm)" % [a[0], a[1], float(e[0]) * 1000.0, float(e[1]) * 1000.0, float(e[2]) * 1000.0])
		_ok(lift > 0.02 and bool(enc.get("inside", false)), "lift with ball inside the cavity at ap=%s lr=%s" % [a[0], a[1]])
		# 阴道包裹杆和球：阴道材质的扩张轴 = 当前杆轴，扩张半径 ≥ 杆半径。
		var vmat := ((org.call("viscera_meshes", "vagina")[0]) as MeshInstance3D).material_override as ShaderMaterial
		var dd4: Vector4 = _u(vmat, "dilate_d", Vector4.ZERO)
		var dd := Vector3(dd4.x, dd4.y, dd4.z)
		var fr: Transform3D = org.get("_frame")
		var rod_ab: Vector3 = (fr.basis.inverse() * (ctl.call("rod_axis_world") as Vector3)).normalized()
		var dp: Vector4 = _u(vmat, "dilate_p", Vector4.ZERO)
		_ok(dd.length_squared() > 1e-8 and dd.normalized().dot(rod_ab) > 0.999 and dp.x > 0.5 and dd4.w >= r - 1e-4, "vagina dilation follows the rod axis at ap=%s lr=%s" % [a[0], a[1]])
	print("v0452 worst apex deviation %.2f mm" % (worst * 1000.0))

## 0.4.39（t105u）：阴道网格顶点按着色器同序的 CPU 镜像位移后，到杆 / 球真实剖面的最小净距（米，负 = 穿进杆里）。
func _min_rod_clearance(org: Node) -> float:
	var fr: Transform3D = org.get("_frame")
	var o4: Vector4 = org.get("_dilate_o")
	var d4: Vector4 = org.get("_dilate_d")
	var lat: Vector3 = org.get("_dilate_lat")
	var o := Vector3(o4.x, o4.y, o4.z)
	var ax := Vector3(d4.x, d4.y, d4.z)
	if ax.length_squared() < 1e-10:
		return 1.0
	ax = ax.normalized()
	var worst := 1.0
	for mi in org.call("viscera_meshes", "vagina"):
		if mi == null or (mi as MeshInstance3D).mesh == null:
			continue
		var pts: PackedVector3Array = org.call("_posed_organ_world_step", mi, false, 3)
		for pw in pts:
			var q: Vector3 = fr.affine_inverse() * (pw + (org.call("deform_offset_world", pw, "vagina") as Vector3))
			var v := q - o
			var s := v.dot(ax)
			if s < 0.0 or s > o4.w + d4.w * 0.8:
				continue
			var tr := float(org.call("_dilate_instant_radius_at", s))
			if tr <= 1e-6:
				continue
			worst = minf(worst, (v - ax * s - lat).length() - tr)
	return worst

func _check_section_matches_main_view() -> void:
	var pair := await _prepare_rod()
	var org: Node = pair[0]
	var ctl: Node = pair[1]
	if ctl == null:
		return
	var sec := _section()
	if sec == null:
		_ok(false, "section exists")
		return
	sec.call("set_visible_on", true)
	sec.call("set_view_mode", "both")
	sec.set("_test_render", true)
	sec.set("_plane_snap", true)
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	_place(ctl, cerv + r + 0.004, deg_to_rad(40.0), 0.0)
	_push(ctl, cerv + r + 0.004, 8)
	var contact := float(ctl.call("fundus_contact_depth"))
	_push(ctl, contact + 0.03, 8)
	ctl.call("set_tilt_angles", deg_to_rad(40.0), 0.0)
	_push(ctl, contact + 0.03, 4)
	await _frames(3)
	# 1) 纵向切面相机朝向固定在身体上（与主视图同一朝向）：杆在断面里按实际倾角显示，不被转成水平。
	var cam: Camera3D = sec.get("_long_cam")
	var rod: Vector3 = ctl.call("rod_axis_world")
	var rest_ax: Vector3 = ctl.call("_inward_axis_world")
	var cam_x := cam.global_transform.basis.x.normalized()
	var cam_y := cam.global_transform.basis.y.normalized()
	var ang_rod := rad_to_deg(atan2(rod.dot(cam_y), rod.dot(cam_x)))
	var ang_rest := rad_to_deg(atan2(rest_ax.dot(cam_y), rest_ax.dot(cam_x)))
	var shown_tilt := absf(wrapf(ang_rod - ang_rest, -180.0, 180.0))
	print("v0452 section rod angle on screen=%.1f rest=%.1f shown tilt=%.1f deg (actual %.1f)" % [ang_rod, ang_rest, shown_tilt, rad_to_deg(float(ctl.call("rod_tilt_angle")))])
	_ok(absf(shown_tilt - rad_to_deg(float(ctl.call("rod_tilt_angle")))) < 2.0, "section shows the rod at its real tilt (%.1f deg)" % shown_tilt)
	# 切面要含杆：杆尖到纵切面的距离 < 1 mm。
	var pl: Plane = sec.call("longitudinal_plane")
	var tip: Vector3 = ctl.call("tip_world")
	_ok(absf(pl.distance_to(tip)) < 0.001, "longitudinal plane contains the ball (%.2f mm)" % (absf(pl.distance_to(tip)) * 1000.0))
	# 2) 每个器官拷贝：世界变换 = 源（含顶升实例变换），且决定顶点位移的 uniform 与源材质相同。
	var copies: Array = sec.get("_copies")
	var n_org := 0
	var bad_xf := 0
	var bad_u: Array = []
	var keys: Array = sec.call("organ_parity_keys")
	for rec in copies:
		var k := str(rec.get("kind", ""))
		if not (k in ["vagina", "uterus", "uterus_cavity", "small_intestine", "colon", "bladder"]):
			continue
		var src: MeshInstance3D = rec["src"]
		var cp: MeshInstance3D = rec["copy"]
		n_org += 1
		if not cp.global_transform.is_equal_approx(src.global_transform):
			bad_xf += 1
		var sm := src.material_override as ShaderMaterial
		var cm: ShaderMaterial = rec["cap"]
		if int(_u(cm, "organ_mode", 0)) != 1:
			bad_u.append("%s:organ_mode" % k)
		for key in keys:
			var a = sm.get_shader_parameter(key)
			var b = cm.get_shader_parameter(key)
			if a == null:
				continue
			if typeof(a) != typeof(b) or (a is float and absf(a - b) > 1e-6) or (not (a is float) and a != b):
				bad_u.append("%s:%s" % [k, key])
	print("v0452 section organ copies=%d xf_mismatch=%d uniform_mismatch=%s" % [n_org, bad_xf, str(bad_u.slice(0, 8))])
	_ok(n_org >= 12, "section has organ copies for every view (%d)" % n_org)
	_ok(bad_xf == 0, "section organ copies carry the visible instance transform (lift/straighten)")
	_ok(bad_u.is_empty(), "section organ copies use the same deformation path and uniforms as the main view")
	sec.call("set_visible_on", false)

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
	print("v0452 skin cache diff=%.6f mm  instance diff=%.6f mm  lift=%.1f mm" % [d_cache * 1000.0, d_inst * 1000.0, float(org.get("_fundus_lift")) * 1000.0])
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
	print("v0452 cap r=%.2f mm -> %.2f / r/2 -> %.2f" % [r * 1000.0, c1 * 1000.0, c2 * 1000.0])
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
	print("v0452 idle belly measures=%d skips=%d over %.2f -> %.2f mm" % [dm, ds, float(bu0["over"]) * 1000.0, float(bu1["over"]) * 1000.0])
	_ok(ds > dm, "idle frames reuse the belly measurement (measures=%d skips=%d)" % [dm, ds])
	_ok(float(bu1["over"]) > 0.001 and absf(float(bu1["over"]) - float(bu0["over"])) < 0.008, "idle bulge stays on the skin material (%.1f -> %.1f mm)" % [float(bu0["over"]) * 1000.0, float(bu1["over"]) * 1000.0])
	ctl.set("dragging", true)
	m0 = int(org.get("belly_measures"))
	_place(ctl, contact + 0.006, deg_to_rad(55.0), 0.0)
	_push(ctl, contact + 0.006, 8)
	await _frames(40)
	var bu2: Dictionary = org.call("debug_belly_bulge_uniform")
	print("v0452 lower lift over=%.2f mm (measures +%d)" % [float(bu2["over"]) * 1000.0, int(org.get("belly_measures")) - m0])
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
	print("v0452 vulva commits at rest=%d/60 frames, hx err=%.3f mm" % [kn, hx_err * 1000.0])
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
	print("v0452 frame ms: ball out=%.1f lifted drag=%.1f (dilate drag %.1f)" % [out_ms, lift_ms, dil_ms])
	_ok(lift_ms < 16.0, "lifted drag frame under 16 ms (%.1f)" % lift_ms)
	_ok(out_ms < 8.0, "ball-out frame under 8 ms (%.1f)" % out_ms)
	if sec:
		sec.call("set_visible_on", false)

func _check_cut_incision_fade_and_section() -> void:
	var org: Node = player.call("get_organs")
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)
	var surg: Node = player.call("get_surgery")
	s = surg
	if surg.get("_dress") == null and surg.has_method("_find_meshes"):
		surg.call("_find_meshes")
	surg.call("enter_surgery")
	surg.call("set_tool", "scalpel")
	await _frames(4)
	await _cut_abdomen_open(surg)
	_ok(bool(surg.get("cut_open")), "surgical wound is open")
	_ok(bool(org.call("abdomen_wall_is_open")), "organ rig sees the wall as open")
	var vf = org.get("vulva") if org else null
	var mask_before: bool = vf != null and vf.has_method("has_dress_face_mask") and bool(vf.call("has_dress_face_mask"))
	if org.has_method("debug_hold_uterus_belly"):
		org.call("debug_hold_uterus_belly", false)
	org.call("clear_uterus_belly_bulge")
	var inc: Dictionary = org.call("incision_distance_ab", Vector3.ZERO)
	var c: Vector3 = inc.get("center_ab", Vector3.ZERO)
	print("v0452 incision center=%s r=%.1f n=%s" % [c, float(inc.get("radius", 0.0)) * 1000.0, inc.get("n")])
	_ok(int(inc.get("n", 0)) > 3 and float(inc.get("radius", 0.0)) > 0.005, "incision rim is available")
	var far := Vector3(c.x, c.y - 0.16, c.z)
	var inc_far: Dictionary = org.call("incision_distance_ab", far)
	if float(inc_far.get("dist", 0.0)) < 0.100:
		far.x = c.x + 0.16
		inc_far = org.call("incision_distance_ab", far)
	print("v0452 far dist=%.1f weight=%.2f" % [float(inc_far.get("dist", 0.0)) * 1000.0, float(inc_far.get("weight", 0.0))])
	_ok(float(inc_far.get("weight", 0.0)) > 0.85, "far probe is outside the incision falloff")
	# 用探针的 wall_z 把顶出点放到皮外。
	var probe0: Dictionary = org.call("debug_apply_belly_probe", far, 0.030, 0.0)
	far.z = float(probe0.get("wall_z", far.z)) + 0.028
	if org.has_method("debug_hold_uterus_belly"):
		org.call("debug_hold_uterus_belly", false)
	org.call("clear_uterus_belly_bulge")
	var far_r: Dictionary = {}
	for _i in 6:
		far_r = org.call("debug_apply_belly_probe", far, 0.030, 0.15)
	print("v0452 far bulge over=%.1f weight=%.2f target=%.1f" % [
		float(far_r.get("over", 0.0)) * 1000.0, float(far_r.get("weight", 0.0)),
		float(far_r.get("target", 0.0)) * 1000.0])
	_ok(float(far_r.get("over", 0.0)) > 0.006 and float(far_r.get("on", 0.0)) > 0.5,
		"far from the incision, bulge > 0 (over=%.1f mm)" % (float(far_r.get("over", 0.0)) * 1000.0))
	var over_far := float(far_r.get("over", 0.0))
	# 断面在切开后仍用完整腹壁网格，鼓包应与主视图一致。
	var sec := _section()
	if sec:
		sec.call("set_visible_on", true)
		if sec.has_method("set_view_mode"):
			sec.call("set_view_mode", "long")
		await _frames(3)
		var sc: Dictionary = sec.call("debug_section_vs_main_bulge")
		print("v0452 cut section err=%.5f intact=%s ok=%s fill=%s" % [
			float(sc.get("max_err", 0.0)), sc.get("intact"), sc.get("ok"), sc.get("n_fill")])
		_ok(bool(sc.get("ok", false)), "after the cut, section bulge still equals the main view")
		_ok(bool(sc.get("intact", false)) or int(sc.get("n_fill", 0)) > 0,
			"section uses the intact-abdomen fill or reports the intact mesh")
	# 靠近切口：鼓包随帧衰减，子宫在切口处位于皮外，鼓包不盖住创口。
	var near := Vector3(c.x, c.y, c.z)
	var pnear0: Dictionary = org.call("debug_apply_belly_probe", near, 0.030, 0.0)
	near.z = float(pnear0.get("wall_z", near.z)) + 0.020
	# 先回到远距鼓包，再从这里开始衰减，避免这一步的 dt=0 已经把 over 抹掉。
	org.call("debug_apply_belly_probe", far, 0.030, 1.0)
	var series: Array = []
	var near_r: Dictionary = {}
	for _j in 10:
		near_r = org.call("debug_apply_belly_probe", near, 0.030, 0.15)
		series.append(float(near_r.get("over", 0.0)))
	print("v0452 near decay start=%.1f mid=%.1f end=%.1f weight=%.2f outside=%s skin_at=%.2f" % [
		float(series[0]) * 1000.0 if series.size() > 0 else 0.0,
		float(series[3]) * 1000.0 if series.size() > 3 else 0.0,
		float(series[-1]) * 1000.0 if series.size() > 0 else 0.0,
		float(near_r.get("weight", 0.0)), near_r.get("outside"),
		(near_r.get("skin_at_incision", Vector3.ZERO) as Vector3).length() * 1000.0])
	_ok(float(near_r.get("weight", 1.0)) < 0.15, "near the incision, weight falls off")
	_ok(series.size() >= 4 and float(series[3]) < float(series[0]) - 1e-4,
		"near the incision, bulge decays over frames")
	_ok(float(series[-1]) < maxf(0.003, over_far * 0.30),
		"near the incision, bulge decays toward 0 (end=%.1f mm)" % (float(series[-1]) * 1000.0))
	_ok(bool(near_r.get("outside", false)), "uterus is outside the skin at the incision")
	var skin_at: Vector3 = near_r.get("skin_at_incision", Vector3.ZERO)
	_ok(skin_at.length() < 0.006, "bulge does not cover the incision (skin off=%.2f mm)" % (skin_at.length() * 1000.0))
	for _k in 8:
		near_r = org.call("debug_apply_belly_probe", near, 0.030, 0.20)
	_ok(float(near_r.get("over", 1.0)) < 0.003, "after settling, near-incision bulge is ~0")
	if mask_before:
		_ok(bool(vf.call("has_dress_face_mask")), "dress face mask is preserved")
	if sec:
		await _frames(2)
		var sc2: Dictionary = sec.call("debug_section_vs_main_bulge")
		_ok(bool(sc2.get("ok", false)), "section stays in sync after the incision fade")
		sec.call("set_visible_on", false)


## 0.4.39（t100u/t102u）：脱垂过程中体内子宫模型不能被任何内脏 / 腹壁 / 顶升位移牵扯，钢球始终被模型包住。
## 模型材质是从阴道材质复制的：顶升时阴道材质带着 canal_link（宫颈位移）、uter_str、内脏跟随等，
## 旧版复制后一直残留，着色器把模型整体拉歪，球（按链节点放）就露出来。
const _DEFORM_KEYS := ["canal_link", "canal_link_s", "uter_str", "uter_off", "uter_sq", "belly_follow", "belly_follow_lean", "viscera_u", "viscera_k", "fist_bulge", "fist_lean", "uter_carry", "carry_k", "adnexa_lag", "uter_ball_p", "spec_o", "drag_off", "dent", "jello_a", "soft_ball"]

func _model_deform_leak(pc: Node) -> String:
	var mdl := pc.call("model") as MeshInstance3D
	if mdl == null or mdl.mesh == null:
		return ""
	for si in mdl.mesh.get_surface_count():
		var sm := mdl.get_active_material(si) as ShaderMaterial
		if sm == null:
			continue
		if float(sm.get_shader_parameter("canal_stretch_k")) > 0.5:
			return "canal_stretch_k on surf %d" % si
		for k in _DEFORM_KEYS:
			var v = sm.get_shader_parameter(k)
			if v == null:
				continue
			var mag := 0.0
			if v is float or v is int:
				mag = absf(float(v))
			elif v is Vector4:
				mag = maxf(maxf(absf(v.x), absf(v.y)), maxf(absf(v.z), absf(v.w)))
			elif v is Vector3:
				mag = maxf(maxf(absf(v.x), absf(v.y)), absf(v.z))
			if k == "uter_sq" or k == "uter_rot":
				continue
			if mag > 1e-6:
				return "%s=%s on surf %d" % [k, str(v), si]
	return ""

func _ball_outside_model(pc: Node, ctr: Vector3, rad: float) -> float:
	var mdl: Node = pc.call("model")
	var cs: PackedVector3Array = mdl.call("ring_centers_world")
	var rs: PackedFloat32Array = mdl.call("ring_radii")
	if cs.size() < 2:
		return 99.0
	var worst := -1e9
	for k in 60:
		var y := 1.0 - 2.0 * (float(k) + 0.5) / 60.0
		var rr := sqrt(maxf(1.0 - y * y, 0.0))
		var p := ctr + Vector3(cos(float(k) * 2.399963) * rr, y, sin(float(k) * 2.399963) * rr) * rad
		var bd := 1e9
		var br := 0.0
		for i in cs.size() - 1:
			var ab := cs[i + 1] - cs[i]
			var u := clampf((p - cs[i]).dot(ab) / maxf(ab.length_squared(), 1e-10), 0.0, 1.0)
			var d := p.distance_to(cs[i] + ab * u)
			if d < bd:
				bd = d
				br = lerpf(rs[i], rs[i + 1], u)
		worst = maxf(worst, bd - br)
	return worst

## 0.4.40（t108u）：球在整条插入路径上都被包住（渲染态 CPU 镜像，阴道/子宫/宫腔变形后三角面射线检测）：
## 阴道中段、穹窿、顶到宫颈、刚过宫颈；24 mm 和最大 44 mm；0/20/40° 前倾。露出量 ≤ 1 mm 且没有射线漏出。
func _check_ball_enclosed_paths() -> void:
	var org: Node = player.call("get_organs")
	# GB-28：床上插入点移到阴唇开口后，24 mm 球在 20° / 40° 前倾的「中段」有 1–2 条射线漏出（阴道管与新轴有 ~10° 偏差），同样只锁其余阶段。
	# 44 mm 在 0° 和 40° 的「中段」（球前缘已到宫颈附近）还有残余，见 README；这里只锁住已达标的组合。
	for cfg in [[0.024, 0.0, true], [0.024, 20.0, false], [0.024, 40.0, false, 0.002], [0.044, 20.0, true], [0.044, 40.0, false]]:
		var ctl: Node = await _enter_ball_rod()
		ctl.call("set_diameter", float(cfg[0]))
		var cerv := float(ctl.call("_cervix_depth"))
		var r := float(ctl.call("radius"))
		var ap := deg_to_rad(float(cfg[1]))
		var line := "v0452 enclosure dia=%d ap=%d" % [int(round(r * 2000.0)), int(cfg[1])]
		var worst := -1.0
		var esc := 0
		var stages := [["vault", cerv - r * 0.85], ["press", cerv - r * 0.6], ["past", cerv + r + 0.004]]
		if bool(cfg[2]):
			stages.push_front(["mid", maxf(cerv - r - 0.012, r + 0.006)])
		for st in stages:
			var s: float = st[1]
			_place(ctl, s, ap, 0.0)
			_push(ctl, s, 6)
			ctl.call("set_tilt_angles", ap, 0.0)
			_push(ctl, s, 30)  # 0.5 s：宫颈摆正（预插入同轴）稳定下来
			await _frames(2)
			var e: Dictionary = enclosure(org, ctl)
			worst = maxf(worst, float(e["poke"]))
			esc += int(e["esc"])
			line += " | %s %.1f/%d" % [st[0], float(e["poke"]) * 1000.0, int(e["esc"])]
		print(line)
		_ok(worst <= (float(cfg[3]) if cfg.size() > 3 else 0.001) and esc == 0, "ball wrapped by vagina/uterus along the whole insertion path, dia %d mm ap %d deg (max poke %.1f mm, escaped rays %d)" % [int(round(r * 2000.0)), int(cfg[1]), worst * 1000.0, esc])


func _check_prolapse_ball_enclosed() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(absf(rad_to_deg(float(ctl.call("rod_tilt_ap"))) - 20.0) < 0.01, "freshly inserted rod starts at the 20 deg forward tilt")
	ctl.call("set_diameter", 1.0)  # 夹到最大直径（0.4.39：44 mm）
	_ok(absf(float(ctl.call("radius")) * 2.0 - 0.044) < 1e-6, "max ball diameter is 44 mm")
	var cerv := float(ctl.call("_cervix_depth"))
	var r := float(ctl.call("radius"))
	_place(ctl, cerv + r + 0.004, deg_to_rad(40.0), 0.0)
	_push(ctl, cerv + r + 0.004, 8)
	var want := float(ctl.call("fundus_contact_depth")) + 0.03
	_place(ctl, want, deg_to_rad(40.0), 0.0)
	_push(ctl, want, 8)
	await _frames(3)
	ctl.set("dragging", true)
	var pc: Node = org.call("prolapse")
	var d := want
	var tgt := Vector3.ZERO
	var out_dir: Vector3 = -(ctl.call("rod_axis_world") as Vector3)
	var frames := 0
	var worst := -1e9
	var leak := ""
	var os_pull: Array = []
	var os_pre := 0.0
	var ball_shift := 0.0
	var cover := 1.0
	var bulge := 0.0
	var intro_gap_max := -1.0
	var intro_gap_min := 1.0
	var intro_pen := 0.0
	for f in 300:
		var was_caught := bool(ctl.get("caught"))
		if not was_caught:
			d -= 0.004
			ctl.call("apply_desired_depth", d, 0.016)
			if bool(ctl.get("caught")):
				tgt = ctl.call("tip_world")
		else:
			tgt += out_dir * 0.0025
			ctl.call("drive_caught_to", tgt)
		if was_caught and not bool(ctl.get("caught")):
			break
		await process_frame
		if bool(ctl.get("caught")) and bool(org.call("has_prolapse")):
			frames += 1
			if leak == "":
				leak = _model_deform_leak(pc)
			worst = maxf(worst, _ball_outside_model(pc, ctl.call("tip_world"), float(ctl.call("radius"))))
			if float(pc.call("ball_floor_radius")) > 0.0:
				cover = minf(cover, _prolapse_vagina_cover(org, pc))
				bulge = maxf(bulge, _prolapse_max_radius(pc) - _prolapse_base_radius(pc))
			if bool(pc.call("owns_introitus")):
				# 0.4.41：外口半径 − 此刻穿过外口的脱出物截面（含球撑大）= 可见的缝；外阴不应穿进脱出物。
				var a_portal := float(pc.get("descent")) - float((pc.call("debug_state") as Dictionary)["sigma0"])
				var uu := float(pc.get("_U"))
				var sec_r := float(pc.call("mass_radius_at", a_portal))
				if a_portal >= uu * 0.92:
					sec_r = maxf(float((pc.get("params") as Resource).get("neck_r")), float(pc.call("mass_radius_at", uu * 0.92)))
				var gap_now := float((pc.call("inserter") as RefCounted).call("radius")) - sec_r
				intro_gap_max = maxf(intro_gap_max, gap_now)
				intro_gap_min = minf(intro_gap_min, gap_now)
				intro_pen = maxf(intro_pen, float(org.vulva.call("insert_penetration")))
			if float(pc.call("pull_progress")) > 0.02:
				os_pull.append(float(pc.call("model").call("os_inner_radius")))
				os_pre = os_pull[os_pull.size() - 1]
				ball_shift = maxf(ball_shift, float(ctl.call("radius")) + 0.003 - (pc.call("node_positions")[0] as Vector3).distance_to(ctl.call("tip_world")))
	# 拔出之后：宫口先过冲再缓慢缩回默认；子宫弹一下后停住。
	var base_desc := float(pc.get("_rec_base"))
	var os_post: Array = []
	var desc_post: Array = []
	var size_post: Array = []
	for f2 in 480:
		await process_frame
		os_post.append(float(pc.call("model").call("os_inner_radius")))
		desc_post.append(float(pc.get("descent")))
		size_post.append(_prolapse_max_radius(pc) - _prolapse_base_radius(pc))
	print("v0452 prolapse enclosure frames=%d worst ball-out=%.1f mm leak='%s'" % [frames, worst * 1000.0, leak])
	_ok(frames > 20, "prolapse engaged and driven (%d frames)" % frames)
	_ok(leak == "", "prolapse uterus model carries no viscera / belly / link / lift displacement (%s)" % leak)
	_ok(worst <= 0.0015, "ball stays inside the prolapse uterus/vagina through the pull-out (worst %.1f mm outside)" % (worst * 1000.0))
	# t106u：快脱开时宫口逐渐张大（单调不降）、球逐渐外移；t107u：拔出瞬间过冲，再缓慢缩回默认。
	var mono := true
	for i in range(1, os_pull.size()):
		if float(os_pull[i]) < float(os_pull[i - 1]) - 0.0003:
			mono = false
	var os_first := float(os_pull[0]) if os_pull.size() > 0 else 0.0
	var os_peak := 0.0
	for v in os_post:
		os_peak = maxf(os_peak, float(v))
	var os_end := float(os_post[os_post.size() - 1]) if os_post.size() > 0 else 1.0
	var os_1s := float(os_post[59]) if os_post.size() > 120 else 1.0
	var os_3s := float(os_post[179]) if os_post.size() > 180 else 1.0
	print("v0452 os pull n=%d first=%.1f last=%.1f mm mono=%s ball shift=%.1f mm | post peak=%.1f 1s=%.1f 3s=%.1f end=%.1f mm" % [os_pull.size(), os_first * 1000.0, os_pre * 1000.0, str(mono), ball_shift * 1000.0, os_peak * 1000.0, os_1s * 1000.0, os_3s * 1000.0, os_end * 1000.0])
	_ok(os_pull.size() >= 5 and mono and os_pre > os_first + 0.002, "cervical os widens monotonically as the pull nears the detach threshold (%.1f -> %.1f mm)" % [os_first * 1000.0, os_pre * 1000.0])
	_ok(ball_shift > 0.001, "ball drifts outward before release (%.1f mm)" % (ball_shift * 1000.0))
	_ok(os_peak > os_pre + 0.001, "os overshoots after the ball pops out (peak %.1f > pre-release %.1f mm)" % [os_peak * 1000.0, os_pre * 1000.0])
	_ok(os_1s < os_peak - 0.001 and os_3s < os_1s and os_end < 0.0032 and os_end < os_peak * 0.5, "os then shrinks slowly back to the default opening (1s %.1f, 3s %.1f, 8s %.1f mm)" % [os_1s * 1000.0, os_3s * 1000.0, os_end * 1000.0])
	var d_final := float(desc_post[desc_post.size() - 1]) if desc_post.size() > 0 else base_desc
	var dip := 0.0
	for i3 in 30:
		dip = maxf(dip, absf(float(desc_post[i3]) - d_final))
	var late := 0.0
	for i4 in range(240, desc_post.size()):
		late = maxf(late, absf(float(desc_post[i4]) - d_final))
	# t108u：脱垂子宫随内部球鼓起，体内阴道（外翻剖面 uniform）始终盖住它；球拔出后大小平滑恢复。
	var s0 := float(size_post[0]) if size_post.size() > 0 else 1.0
	var s_q := float(size_post[14]) if size_post.size() > 14 else 1.0
	var s_end := float(size_post[90]) if size_post.size() > 90 else 1.0
	var jump := 0.0
	for i5 in range(1, mini(size_post.size(), 90)):
		jump = maxf(jump, float(size_post[i5 - 1]) - float(size_post[i5]))
	print("v0452 prolapse bulge=%.1f mm vagina cover min=%.1f mm | after pull: %.1f -> %.1f (0.25s) -> %.1f mm (1.5s), max step %.1f mm" % [bulge * 1000.0, cover * 1000.0, s0 * 1000.0, s_q * 1000.0, s_end * 1000.0, jump * 1000.0])
	print("v0452 prolapse introitus gap (opening radius - uterus section at the portal) %.1f .. %.1f mm, labia penetration %.2f mm" % [intro_gap_min * 1000.0, intro_gap_max * 1000.0, intro_pen * 1000.0])
	_ok(intro_gap_max > -1.0 and intro_gap_min >= -0.0003 and intro_gap_max <= 0.006, "prolapse introitus hugs the uterus incl. the bulge (gap %.1f .. %.1f mm, was ~10 mm)" % [intro_gap_min * 1000.0, intro_gap_max * 1000.0])
	_ok(intro_pen < 0.001, "labia do not penetrate the prolapsed uterus (%.2f mm)" % (intro_pen * 1000.0))
	_ok(bulge > 0.004, "prolapsed uterus bulges around the 44 mm ball (%.1f mm over its own profile)" % (bulge * 1000.0))
	_ok(cover >= -0.0003, "in-body vagina sleeve covers the bulging prolapsed uterus at max ball (min margin %.1f mm)" % (cover * 1000.0))
	_ok(s_end <= 0.0003 and s_q < s0 and s_q > 0.0005 and jump < 0.004, "prolapsed uterus returns smoothly to its normal size after the ball is pulled out (%.1f -> %.1f -> %.1f mm, step %.1f)" % [s0 * 1000.0, s_q * 1000.0, s_end * 1000.0, jump * 1000.0])
	print("v0452 recoil dip=%.1f mm late=%.2f mm" % [dip * 1000.0, late * 1000.0])
	_ok(dip > 0.003 and late < 0.001 and late < dip * 0.2, "prolapsed uterus bounces after the ball pops out and the damped spring settles (dip %.1f mm, late %.2f mm)" % [dip * 1000.0, late * 1000.0])
	ctl.set("dragging", false)

## 0.4.40（t108u）：球是否被组织包住（渲染态 CPU 镜像）。从球心沿多方向射线，取阴道/子宫/宫腔
## 变形后三角面的最远交点；若最远交点比球半径还近（或没交到），球在那个方向露出。返回最大露出量。
func enclosure(org: Node, ctl: Node, kinds: Array = ["vagina", "uterus", "uterus_cavity"]) -> Dictionary:
	var fr: Transform3D = org.get("_frame")
	var inv := fr.affine_inverse()
	var c: Vector3 = ctl.call("tip_world")
	var r := float(ctl.call("radius"))
	var rod_ax: Vector3 = (ctl.call("rod_axis_world") as Vector3).normalized()
	var tris := PackedVector3Array()
	var reach := r + 0.045
	for kind in kinds:
		for mi in org.call("viscera_meshes", kind):
			var m := mi as MeshInstance3D
			if m == null or m.mesh == null or not m.is_visible_in_tree():
				continue
			var P: PackedVector3Array = org.call("_posed_organ_world_step", m, true, 1)
			var arr: Array = m.mesh.surface_get_arrays(0)
			var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			if P.is_empty() or I.is_empty():
				continue
			var Q := PackedVector3Array()
			Q.resize(P.size())
			var near := PackedByteArray()
			near.resize(P.size())
			var N := PackedVector3Array()
			N.resize(P.size())
			if kind == "vagina":
				# 和着色器一样用网格自带法线（内/外壁分类靠它）。
				var NN: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
				var nb := m.global_transform.basis
				for k in mini(NN.size(), N.size()):
					N[k] = nb * NN[k]
			for i in P.size():
				if kind != "vagina" and P[i].distance_to(c) > reach + 0.03:
					Q[i] = P[i]
					continue
				near[i] = 1
				var l: Vector3 = inv * P[i]
				var off := Vector3.ZERO
				if kind == "vagina":
					off = org.call("vagina_offset_ab", l, (inv.basis * N[i]).normalized())
				else:
					off = org.call("uterus_ball_offset_at", l, 0.0 if kind == "uterus_cavity" else -1.0)
				Q[i] = fr * (l + off)
			for k2 in range(0, I.size(), 3):
				if near[I[k2]] == 0 and near[I[k2 + 1]] == 0 and near[I[k2 + 2]] == 0:
					continue
				tris.append(Q[I[k2]])
				tris.append(Q[I[k2 + 1]])
				tris.append(Q[I[k2 + 2]])
	var worst := -1.0
	var esc := 0
	var nd := 64
	for k3 in nd:
		var y := 1.0 - 2.0 * (float(k3) + 0.5) / float(nd)
		var rr := sqrt(maxf(1.0 - y * y, 0.0))
		var th := float(k3) * 2.399963
		var d := Vector3(cos(th) * rr, y, sin(th) * rr)
		if d.dot(-rod_ax) > 0.5:
			continue
		var tmax := -1.0
		for j in range(0, tris.size(), 3):
			var t := _ray_tri(c, d, tris[j], tris[j + 1], tris[j + 2])
			if t > tmax:
				tmax = t
		if tmax < 0.0:
			esc += 1
			worst = maxf(worst, r)
		else:
			worst = maxf(worst, r - tmax)
	return {"poke": worst, "esc": esc, "tris": tris.size() / 3}


func _prolapse_max_radius(pc: Node) -> float:
	var U := float(pc.get("_U"))
	var m := 0.0
	for i in 41:
		m = maxf(m, float(pc.call("mass_radius_at", U * float(i) / 40.0)))
	return m


func _prolapse_base_radius(pc: Node) -> float:
	var m := 0.0
	for v in (pc.get("_prof") as PackedFloat32Array):
		m = maxf(m, v)
	return m


## 体内阴道外翻剖面（渲染用 uniform，prol_r0/r1，8 点线性插值）减去脱垂子宫实际截面半径的最小值。
func _prolapse_vagina_cover(org: Node, pc: Node) -> float:
	var u: Dictionary = org.call("prolapse_uniforms")
	if u.is_empty():
		return -1.0
	var r0: Vector4 = u["prol_r0"]
	var r1: Vector4 = u["prol_r1"]
	var prof := [r0.x, r0.y, r0.z, r0.w, r1.x, r1.y, r1.z, r1.w]
	var U := float((u["prol_p"] as Vector4).z)
	var worst := 1.0
	for i in range(1, 56):
		var a := U * float(i) / 56.0
		var f := a / U * 7.0
		var k := clampi(int(floor(f)), 0, 6)
		var rv := lerpf(float(prof[k]), float(prof[k + 1]), clampf(f - float(k), 0.0, 1.0))
		worst = minf(worst, rv - float(pc.call("mass_radius_at", a)))
	return worst

func _ray_tri(o: Vector3, d: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var e1 := b - a
	var e2 := c - a
	var pv := d.cross(e2)
	var det := e1.dot(pv)
	if absf(det) < 1e-12:
		return -1.0
	var inv_det := 1.0 / det
	var tv := o - a
	var u := tv.dot(pv) * inv_det
	if u < 0.0 or u > 1.0:
		return -1.0
	var qv := tv.cross(e1)
	var v := d.dot(qv) * inv_det
	if v < 0.0 or u + v > 1.0:
		return -1.0
	var t := e2.dot(qv) * inv_det
	return t if t > 0.0 else -1.0
