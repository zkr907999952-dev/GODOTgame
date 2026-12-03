extends "res://scripts/tests/v0451_check.gd"
## 0.4.38：腹壁始终包住子宫（连续帧，静止 + 来回抽插）；顶很高时阴道沿杆走直线、包住杆并接住宫颈；
## 附件随顶升向原位滞留（不拉成长条）；肠管无隐形墙、无圆形挤开且不穿进子宫；拳交同样；精确控制复位。
## 只读渲染状态：CPU 蒙皮的可见网格 + 材质上的真实 uniform（皮肤鼓包、肠/附件位移参数）。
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
	print("v0452_check: fails=", fails)
	quit(1 if fails > 0 else 0)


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
		_ok(nb >= 5 and worst < 0.004, "vagina runs along the rod when lifted high (ap=%.0f, %.1f mm off axis)" % [ap_deg, worst * 1000.0])
		_ok(dev < 0.003, "vagina still connects to the visible cervix (ap=%.0f, %.2f mm)" % [ap_deg, dev * 1000.0])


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
	_ok(absf(float(st["ap"])) < 1e-4 and absf(float(st["lr"])) < 1e-4 and sl.length() < 0.01 and ang < 0.2, "reset returns to 0 deg / 0 mm (rod on rest axis, %.2f deg)" % ang)
	_ok(absf(float(st["depth"]) - dep0) < 0.0005, "reset keeps the insertion depth")
	_ok(absf(sliders[0]) < 0.01 and absf(sliders[1]) < 0.01 and absf(sliders[2]) < 0.01 and absf(sliders[3]) < 0.01 and absf(dsl - dep0 * 1000.0) < 1.0, "precision sliders refresh after reset")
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
