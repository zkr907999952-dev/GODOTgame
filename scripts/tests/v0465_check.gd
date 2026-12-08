extends "res://scripts/tests/v0402_check.gd"
## 0.4.65（t164u）：真机 Mobile 大小肠黑影根因 = 引擎内置 FP16 光照（H = normalize(V+L) 等在半精度下 NaN）。
## 内脏材质改用全精度、带保护的自定义 light()。本测试：
##   1) organ.gdshader 有 light()，且对 V+L / 衰减 / 结果做有限值保护；
##   2) 用 GDScript 复刻 light() 数学，在退化输入（L = -V、掠射、超大衰减、NaN 灯色）下输出必须有限且非负；
##      同时用半精度模拟引擎原写法，证明 L ≈ -V 时确实出 NaN（根因可复现）；
##   3) 胃 / 大肠 / 小肠网格的法线、切线有限、单位长、互相正交，三角形绕序与法线一致。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0465_check.gd


func _half(x: float) -> float:
	# IEEE half：11 位有效数字，|x| < 2^-14 冲零（真机 FTZ），> 65504 溢出成 INF
	if is_nan(x) or is_inf(x):
		return x
	var ax := absf(x)
	if ax < 6.103515625e-05:
		return 0.0
	if ax > 65504.0:
		return INF * signf(x)
	var e := floorf(log(ax) / log(2.0))
	var q := pow(2.0, e - 10.0)
	return signf(x) * roundf(ax / q) * q


func _engine_h_half(v: Vector3, l: Vector3) -> Vector3:
	# 引擎 Mobile FP16：hvec3 H = normalize(V + L)
	var s := Vector3(_half(v.x + l.x), _half(v.y + l.y), _half(v.z + l.z))
	var d := _half(_half(s.x * s.x) + _half(s.y * s.y) + _half(s.z * s.z))
	var inv := INF if d == 0.0 else 1.0 / sqrt(d)
	return Vector3(s.x * inv if s.x != 0.0 or not is_inf(inv) else NAN, s.y * inv if s.y != 0.0 or not is_inf(inv) else NAN, s.z * inv if s.z != 0.0 or not is_inf(inv) else NAN)


func _light(n: Vector3, l: Vector3, v: Vector3, att: float, lc: Vector3, rough: float, spec_amt: float) -> Array:
	# 与 shaders/organ.gdshader light() 同一套数学
	var dl := Vector3.ZERO
	var sl := Vector3.ZERO
	var ndl := n.dot(l)
	var ok := ndl > 0.0 and att > 0.0 and att < 1e4 and lc.dot(lc) < 1e8
	if ok:
		var cndl := minf(ndl, 1.0)
		var cndv := clampf(n.dot(v), 1e-4, 1.0)
		var hv := v + l
		var h2 := hv.dot(hv)
		var cldh := 0.0
		var cndh := 0.0
		var spec_ok := h2 > 1e-6
		if spec_ok:
			var h := hv / sqrt(h2)
			cldh = clampf(l.dot(h), 0.0, 1.0)
			cndh = clampf(n.dot(h), 0.0, 1.0)
		var r := clampf(rough, 0.05, 1.0)
		var fd90m1 := 2.0 * cldh * cldh * r - 0.5
		var fv := 1.0 - cndv
		var fl := 1.0 - cndl
		var fdv := 1.0 + fd90m1 * pow(fv, 5.0)
		var fdl := 1.0 + fd90m1 * pow(fl, 5.0)
		var d0 := lc * att * ((1.0 / PI) * fdv * fdl * cndl)
		if d0.dot(d0) >= 0.0 and d0.dot(d0) < 1e8:
			dl += d0
		if spec_ok:
			var a := r * r
			var ah := cndh * a
			var kd := a / maxf(1.0 - cndh * cndh + ah * ah, 1e-7)
			var dd := kd * kd / PI
			var g := 0.5 / maxf(lerpf(2.0 * cndl * cndv, cndl + cndv, a), 1e-5)
			var f := 0.0484 + (1.0 - 0.0484) * pow(1.0 - cldh, 5.0)
			var s0 := lc * att * (cndl * dd * g * f * spec_amt)
			if s0.dot(s0) >= 0.0 and s0.dot(s0) < 1e8:
				sl += s0
	return [dl, sl]


func _finite_nonneg(x: Vector3) -> bool:
	for c in [x.x, x.y, x.z]:
		if is_nan(c) or is_inf(c) or c < 0.0:
			return false
	return true


func _run() -> void:
	# 1) 着色器源码
	var src := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(src.find("void light()") >= 0, "organ.gdshader defines a full-precision light()")
	_ok(src.find("h2 > 1e-6") >= 0, "light() guards normalize(V + L) against V+L -> 0")
	_ok(src.find("att < 1e4") >= 0 and src.find("< 1e8") >= 0, "light() rejects overflowing attenuation / results")
	_ok(src.find("NORMAL_MAP =") < 0, "still no built-in NORMAL_MAP path")

	# 2) 根因复现 + 新光照稳健
	var v := Vector3(0.0, 0.0, 1.0)
	var l_bad := Vector3(0.0003, -0.0002, -1.0).normalized()  # 光源正好在表面背后
	var he := _engine_h_half(v, l_bad)
	_ok(is_nan(he.x) or is_nan(he.y) or is_nan(he.z), "half-precision engine H = normalize(V+L) is NaN when L ~ -V (root cause)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 465
	var bad := 0
	var cases := 0
	var lc := Vector3(3.0, 2.6, 2.4)
	var specials: Array = [
		[Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(0, 0, 1), 1.0],
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(-1, 0, 0), 1.0],
		[Vector3(0, 0, 1), Vector3(0, 0.0001, 1).normalized(), Vector3(0, 0, 1), 1.0],
		[Vector3(0, 0, 1), Vector3(0, 0.7, 0.7).normalized(), Vector3(0, -0.7, 0.7).normalized(), 1e6],
		[Vector3(0, 0, 1), Vector3(0, 0.7, 0.7).normalized(), Vector3(0, 0.0, 1.0), INF],
		[Vector3(0, 0, 1), Vector3(0, 0.7, 0.7).normalized(), Vector3(0, 0.0, 1.0), NAN],
	]
	for sp in specials:
		var o: Array = _light(sp[0], sp[1], sp[2], sp[3], lc, 0.42, 0.55)
		cases += 1
		if not (_finite_nonneg(o[0]) and _finite_nonneg(o[1])):
			bad += 1
	for i in 4000:
		var n := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var l := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var vv := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		if i % 4 == 0:
			vv = (-l + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 1e-4).normalized()
		var o2: Array = _light(n, l, vv, rng.randf_range(0.0, 50.0), lc, rng.randf_range(0.18, 0.95), 0.55)
		cases += 1
		if not (_finite_nonneg(o2[0]) and _finite_nonneg(o2[1])):
			bad += 1
	_ok(bad == 0, "light() replica finite & non-negative on %d cases incl. L = -V / grazing / INF / NaN attenuation (bad %d)" % [cases, bad])
	# 正常朝向时有光：不是靠全部置零躲 NaN
	var on: Array = _light(Vector3(0, 0, 1), Vector3(0, 0.5, 0.86).normalized(), Vector3(0, -0.3, 0.95).normalized(), 1.0, lc, 0.42, 0.55)
	_ok((on[0] as Vector3).x > 0.3 and (on[1] as Vector3).x > 0.0, "light() still lights normally (diffuse %.2f, spec %.3f)" % [(on[0] as Vector3).x, (on[1] as Vector3).x])

	# 3) 网格法线 / 切线合法性
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(20)
	player = main.get_node("Player")
	var org: Node = player.call("get_organs")
	# 0.4.63 迁来：真机关法线贴图；扯肠曲线保持收紧
	var Curve = load("res://scripts/organs/gut_pull_curve.gd")
	_ok(float(Curve.MULT) <= 1.6 and float(Curve.LT_MAX) <= 0.16, "pull curve tight (MULT %.2f LT_MAX %.2f)" % [float(Curve.MULT), float(Curve.LT_MAX)])
	var checked := 0
	for mi in org.get("organ_meshes"):
		if mi == null:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		if not (kind in ["small_intestine", "colon", "stomach"]):
			continue
		var mat0 := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat0 != null and kind == "small_intestine":
			_ok(bool(mat0.get_shader_parameter("nmap_on")) == (not OS.has_feature("mobile")), "nmap_on matches platform (mobile off)")
		var m: Mesh = (mi as MeshInstance3D).mesh
		var arr: Array = m.surface_get_arrays(0)
		var N: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var T: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
		var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var nbad := 0
		var tbad := 0
		for i in N.size():
			var n0: Vector3 = N[i]
			if not n0.is_finite() or absf(n0.length() - 1.0) > 0.02:
				nbad += 1
			var t0 := Vector3(T[i * 4], T[i * 4 + 1], T[i * 4 + 2])
			if not t0.is_finite() or absf(t0.length() - 1.0) > 0.02 or absf(t0.dot(n0)) > 0.05 or absf(absf(T[i * 4 + 3]) - 1.0) > 0.01:
				tbad += 1
		var pos_n := 0
		var neg_n := 0
		for k in I.size() / 3:
			var ia: int = I[k * 3]
			var ib: int = I[k * 3 + 1]
			var ic: int = I[k * 3 + 2]
			var fd := (P[ib] - P[ia]).cross(P[ic] - P[ia]).dot(N[ia] + N[ib] + N[ic])
			if fd > 0.0:
				pos_n += 1
			elif fd < 0.0:
				neg_n += 1
		var agree := float(maxi(pos_n, neg_n)) / float(maxi(1, pos_n + neg_n))
		_ok(agree >= 0.99, "%s %s: triangle winding consistent with normals (%.4f)" % [kind, mi.name, agree])
		_ok(nbad == 0 and tbad == 0, "%s %s: normals/tangents finite, unit, orthogonal (bad n %d, t %d of %d)" % [kind, mi.name, nbad, tbad, N.size()])
		checked += 1
	_ok(checked >= 3, "checked colon / small intestine / stomach meshes (%d)" % checked)
	print("v0465_check: fails=", fails)
	quit(1 if fails > 0 else 0)
