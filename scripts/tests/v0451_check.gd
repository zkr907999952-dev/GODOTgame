extends "res://scripts/tests/v0450_check.gd"
## 0.4.37：阴道在任意角度/深度、顶升前后都连到可见宫颈；断面图与主视图同一帧、同一朝向。
## 只读渲染状态：可见网格实例变换、阴道/断面拷贝材质上的真实 uniform、断面相机姿态。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0451_check.gd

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
		print("v0451_check: fails=", fails)
		quit(1)
		return
	await _check_vagina_connects_at_angles()
	await _check_section_matches_main_view()
	print("v0451_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _u(mat: ShaderMaterial, key: String, dflt):
	var v = mat.get_shader_parameter(key)
	return dflt if v == null else v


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
func _apex_gap(org: Node) -> Dictionary:
	org.call("flush_uniforms")
	var fr: Transform3D = org.get("_frame")
	var inv := fr.affine_inverse()
	var rest: Dictionary = org.call("canal_rest")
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
	print("v0451 rest apex-cervix gap=%.1f mm (model) n=%d" % [rest_gap * 1000.0, int(base.get("n", 0))])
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
		var contact := float(ctl.call("fundus_contact_depth"))
		_push(ctl, contact + 0.030, 8)
		ctl.call("set_tilt_angles", ap, lr)
		_push(ctl, contact + 0.030, 4)
		await _frames(2)
		var g2: Dictionary = _apex_gap(org)
		var lift := float(ctl.call("debug_fundus_lift"))
		var enc: Dictionary = ctl.call("debug_ball_fundus_gap")
		# 偏差 = 顶端相对宫颈的向量与静止时（模型本身就接着）相比的变化。
		var e := [(g0["rel"] as Vector3).distance_to(g0["rel0"]), (g1["rel"] as Vector3).distance_to(g1["rel0"]), (g2["rel"] as Vector3).distance_to(g2["rel0"])]
		print("v0451 ap=%.0f lr=%.0f gap(mid/past/lift)=%.1f/%.1f/%.1f mm cerv_move=%.1f/%.1f/%.1f lift=%.1f inside=%s" % [
			a[0], a[1], float(g0["gap"]) * 1000.0, float(g1["gap"]) * 1000.0, float(g2["gap"]) * 1000.0,
			float(g0["cerv_move"]) * 1000.0, float(g1["cerv_move"]) * 1000.0, float(g2["cerv_move"]) * 1000.0,
			lift * 1000.0, enc.get("inside")])
		for i in 3:
			worst = maxf(worst, float(e[i]))
		_ok(maxf(float(e[0]), maxf(float(e[1]), float(e[2]))) < 0.003, "vagina apex stays on the visible cervix at ap=%s lr=%s (dev %.1f/%.1f/%.1f mm)" % [a[0], a[1], float(e[0]) * 1000.0, float(e[1]) * 1000.0, float(e[2]) * 1000.0])
		_ok(lift > 0.02 and bool(enc.get("inside", false)), "lift with ball inside the cavity at ap=%s lr=%s" % [a[0], a[1]])
		# 阴道包裹杆和球：阴道材质的扩张轴 = 当前杆轴，扩张半径 ≥ 杆半径。
		var vmat := ((org.call("viscera_meshes", "vagina")[0]) as MeshInstance3D).material_override as ShaderMaterial
		var dd4: Vector4 = _u(vmat, "dilate_d", Vector4.ZERO)
		var dd := Vector3(dd4.x, dd4.y, dd4.z)
		var fr: Transform3D = org.get("_frame")
		var rod_ab: Vector3 = (fr.basis.inverse() * (ctl.call("rod_axis_world") as Vector3)).normalized()
		var dp: Vector4 = _u(vmat, "dilate_p", Vector4.ZERO)
		_ok(dd.length_squared() > 1e-8 and dd.normalized().dot(rod_ab) > 0.999 and dp.x > 0.5 and dd4.w >= r - 1e-4, "vagina dilation follows the rod axis at ap=%s lr=%s" % [a[0], a[1]])
	print("v0451 worst apex deviation %.2f mm" % (worst * 1000.0))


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
	print("v0451 section rod angle on screen=%.1f rest=%.1f shown tilt=%.1f deg (actual %.1f)" % [ang_rod, ang_rest, shown_tilt, rad_to_deg(float(ctl.call("rod_tilt_angle")))])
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
	print("v0451 section organ copies=%d xf_mismatch=%d uniform_mismatch=%s" % [n_org, bad_xf, str(bad_u.slice(0, 8))])
	_ok(n_org >= 12, "section has organ copies for every view (%d)" % n_org)
	_ok(bad_xf == 0, "section organ copies carry the visible instance transform (lift/straighten)")
	_ok(bad_u.is_empty(), "section organ copies use the same deformation path and uniforms as the main view")
	sec.call("set_visible_on", false)
