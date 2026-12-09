extends SceneTree
## t144u：肛门口「黏连」+ 撑开过度。
##  根因：躯干皮肤网格在肛门处是封闭的（没有开口），撑开只把顶点径向推到 ≥ 目标半径，跨过中心的三角形仍连着对侧顶点 → 一张膜盖住开口，看不见直肠。
##  修法：skin_common.gdshaderinc 的 anus_hole_cut()——开口里（< 0.7 × 目标半径）的皮肤片元裁掉（skin_xray ALPHA_SCISSOR、skin_xray_fade discard）。
##  本测试（CPU 复刻皮肤顶点的 anus_dilate_offset）：
##   1) 两个皮肤着色器都调用 anus_hole_cut；
##   2) 撑开时确实有跨口三角形（不裁就有膜）；它们在开口里的部分全部满足裁切条件（s 在窗口内、半径 < 0.7 T）；
##   3) 所有皮肤顶点本身都不会被裁（≥ 0.7 T）→ 开口外的皮肤不会出洞；
##   4) 开口大小：≥ 先端部 + 1 mm、≤ ANUS_HEAD_R + 0.5 mm（不过度撑开）；拔出后裁切关闭。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0486_anus_opening_check.gd
var fails := 0
var A_O := Vector4.ZERO
var A_D := Vector4.ZERO
var A_P := Vector4.ZERO


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0486: OK   ", m)
	else:
		fails += 1
		push_error("v0486: FAIL " + m)


func _target(s: float) -> float:
	var R := A_D.w
	var bs := A_O.w
	var t := 0.0
	if A_P.x > 0.001 and R > 1e-6:
		var ds := s - bs
		if absf(ds) <= R:
			t = sqrt(maxf(R * R - ds * ds, 0.0))
		if A_P.y >= 0.0:
			if s < bs and s > -0.02:
				t = maxf(t, A_P.y)
		elif s > bs and s < A_P.w + 0.02:
			t = maxf(t, -A_P.y)
		t *= A_P.x
	var op := A_P.z * exp(-maxf(s, 0.0) / 0.02)
	return maxf(t, op)


func _smooth_push(r: float, n: float, w: float) -> float:
	if r >= n + w:
		return 0.0
	if r <= n - w:
		return n - r
	var t := n + w - r
	return t * t / (4.0 * w)


func _offset(p: Vector3) -> Vector3:
	if A_P.x <= 0.001 and A_P.z <= 1e-5:
		return Vector3.ZERO
	var ax := Vector3(A_D.x, A_D.y, A_D.z).normalized()
	var v := p - Vector3(A_O.x, A_O.y, A_O.z)
	var s := v.dot(ax)
	var smax := maxf(A_O.w + A_D.w, 0.0) + 0.03
	if s < -0.03 or s > smax + 0.03:
		return Vector3.ZERO
	var aw := smoothstep(-0.022, -0.004, s) * (1.0 - smoothstep(smax - 0.01, smax + 0.03, s))
	if aw < 0.01:
		return Vector3.ZERO
	var radial := v - ax * s
	var pr := radial.length()
	if pr > 0.06:
		return Vector3.ZERO
	var rdir := radial / pr if pr > 1e-6 else ax.cross(Vector3.RIGHT).normalized()
	var tg := _target(s)
	if tg <= 1e-6:
		return Vector3.ZERO
	return rdir * _smooth_push(pr, tg, 0.010) * aw


## 与 anus_hole_cut 同一公式
func _cut(p: Vector3) -> bool:
	if A_P.x <= 0.001 and A_P.z <= 1e-5:
		return false
	var ax := Vector3(A_D.x, A_D.y, A_D.z).normalized()
	var v := p - Vector3(A_O.x, A_O.y, A_O.z)
	var s := v.dot(ax)
	if s < -0.004 or s > A_P.w:
		return false
	var tg := _target(s)
	if not (tg > 0.0015) or tg > 0.05:
		return false
	return (v - ax * s).length() < tg * 0.7


func _run() -> void:
	for f in ["res://shaders/skin_xray.gdshader", "res://shaders/skin_xray_fade.gdshader"]:
		_ok(FileAccess.get_file_as_string(f).find("anus_hole_cut(v_ab)") >= 0, "%s cuts the anus opening" % f.get_file())
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	var player = main.get_node("Player")
	var o = player.call("get_organs")
	var em = player.call("get_endoscope")
	var skin: MeshInstance3D = null
	for mi in o.get("skin_meshes"):
		if mi.get_active_material(0) is ShaderMaterial:
			var w: PackedVector3Array = o.call("_posed_organ_world_step", mi, true, 1)
			var fr: Transform3D = o.get("_frame")
			var an: Vector3 = o.call("anus_world")
			for q in w:
				if q.distance_to(an) < 0.02:
					skin = mi
					break
		if skin:
			break
	_ok(skin != null, "found the torso skin around the anus")
	if skin == null:
		quit(1)
		return
	_ok(bool(em.call("enter", "anus")), "enter anus")
	await _frames(3)
	var p = em.get("path")
	em.call("set_depth_now", p.entry_s + 0.012)
	await _frames(20)
	var mat := skin.get_active_material(0) as ShaderMaterial
	A_O = mat.get_shader_parameter("anus_o")
	A_D = mat.get_shader_parameter("anus_d")
	A_P = mat.get_shader_parameter("anus_p")
	var r_open := _target(0.004)
	_ok(r_open >= float(em.get("TIP_R")) + 0.0009 and r_open <= float(em.get("ANUS_HEAD_R")) + 0.0005, "opening radius %.4f (tip + 1 mm … ANUS_HEAD_R + 0.5 mm)" % r_open)
	var fr: Transform3D = o.get("_frame")
	var inv := fr.affine_inverse()
	var W: PackedVector3Array = o.call("_posed_organ_world_step", skin, true, 1)
	var arr := skin.mesh.surface_get_arrays(0)
	var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var ax := Vector3(A_D.x, A_D.y, A_D.z).normalized()
	var org := Vector3(A_O.x, A_O.y, A_O.z)
	var D := PackedVector3Array()
	D.resize(W.size())
	var near := {}
	var vert_cut := 0
	var nnear := 0
	for i in W.size():
		var l := inv * W[i]
		if l.distance_to(org) > 0.03:
			D[i] = l
			continue
		D[i] = l + _offset(l)
		near[i] = true
		nnear += 1
		if _cut(D[i]):
			vert_cut += 1
	_ok(nnear > 20, "skin vertices around the anus (%d)" % nnear)
	_ok(vert_cut == 0, "no skin vertex lies inside the cut opening (%d) → skin outside the opening never gets holes" % vert_cut)
	# 跨口三角形：轴平行线穿过开口内的格点（半径 < 0.5 T）时与哪些三角形相交
	var b1 := ax.cross(Vector3.FORWARD).normalized()
	var b2 := ax.cross(b1).normalized()
	var hits := 0
	var hits_uncut := 0
	for gx in range(-3, 4):
		for gy in range(-3, 4):
			var q2 := Vector2(gx, gy) / 3.0 * r_open * 0.5
			if q2.length() > r_open * 0.5:
				continue
			var q := org + b1 * q2.x + b2 * q2.y
			for t in range(0, I.size(), 3):
				var a := I[t]
				var b := I[t + 1]
				var c := I[t + 2]
				if not (near.has(a) and near.has(b) and near.has(c)):
					continue
				var hit = Geometry3D.ray_intersects_triangle(q - ax * 0.03, ax, D[a], D[b], D[c])
				if hit == null:
					continue
				var hp: Vector3 = hit
				var s := (hp - org).dot(ax)
				if s > 0.03:
					continue
				hits += 1
				if not _cut(hp):
					hits_uncut += 1
	_ok(hits > 0, "without the cut the deformed skin spans the opening (membrane hits %d = the 黏连 root cause)" % hits)
	_ok(hits_uncut == 0, "every membrane fragment inside the opening is cut (uncut %d)" % hits_uncut)
	em.call("force_off")
	await _frames(240)
	A_P = mat.get_shader_parameter("anus_p")
	_ok(not _cut(org + ax * 0.002), "cut disabled after the probe is out (anus_p %s)" % str(A_P))
	print("v0486_anus_opening_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
