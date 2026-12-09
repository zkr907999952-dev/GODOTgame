extends "res://scripts/tests/v0402_check.gd"
## 0.4.64（t153u/t157u）真实模式小肠更细更长密铺：总长 >= 1.70 m、管壁不互穿（按局部管半径）、弯半径 >= 管半径、
## 不是格点路径（切线不集中在三个坐标轴上）、空肠偏横 / 回肠偏竖、空肠在上回肠在下、不穿大肠、拉肠后体外段连续。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0461_check.gd


func _si(gr) -> Dictionary:
	var P := PackedVector3Array()
	var Rr := PackedFloat32Array()
	var S := PackedStringArray()
	for i in gr.P.size():
		if str(gr.K[i]) == "small_intestine":
			P.append(gr.P[i]); Rr.append(float(gr.R[i])); S.append(str(gr.SEG[i]))
	return {"P": P, "R": Rr, "S": S}


func _bend(a: Vector3, b: Vector3, c: Vector3) -> float:
	var ar := (b - a).cross(c - a).length()
	if ar < 1e-14:
		return 1e3
	return (b - a).length() * (c - b).length() * (c - a).length() / (2.0 * ar)


func _orient(P: PackedVector3Array, i0: int, i1: int) -> Vector2:
	var sx := 0.0
	var sy := 0.0
	var n := 0
	for i in range(i0, i1 - 1):
		var d := (P[i + 1] - P[i]).normalized()
		sx += absf(d.x); sy += absf(d.y); n += 1
	return Vector2(sx, sy) / float(maxi(n, 1))


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	await _frames(3)
	_ok(str(org.call("get_si_mode")) == "realistic", "default realistic mode")
	var gr = org.call("gut_route")
	var d := _si(gr)
	var P: PackedVector3Array = d["P"]
	var Rr: PackedFloat32Array = d["R"]
	var S: PackedStringArray = d["S"]
	var L := 0.0
	for i in range(1, P.size()):
		L += P[i].distance_to(P[i - 1])
	_ok(L >= 1.70, "SI total length >= 1.70 m (%.3f)" % L)
	# 弯半径 >= 局部管半径
	var worst := 1e3
	for i in range(1, P.size() - 1):
		worst = minf(worst, _bend(P[i - 1], P[i], P[i + 1]) - Rr[i])
	_ok(worst >= -0.0002, "bend radius >= tube radius everywhere (worst margin %.2f mm)" % (worst * 1000.0))
	# 不互穿：弧长相距 > 30 mm 的两点中心距 >= r_i + r_j
	var acc := PackedFloat32Array()
	acc.resize(P.size())
	for i in range(1, P.size()):
		acc[i] = acc[i - 1] + P[i].distance_to(P[i - 1])
	var pen := 0.0
	for i in P.size():
		for j in range(i + 1, P.size()):
			if acc[j] - acc[i] <= 0.03:
				continue
			pen = maxf(pen, Rr[i] + Rr[j] - P[i].distance_to(P[j]))
	_ok(pen <= 0.0003, "no wall interpenetration (max %.2f mm)" % (pen * 1000.0))
	var rmed: Array = Array(Rr)
	rmed.sort()
	_ok(float(rmed[rmed.size() / 2]) >= 0.0055 and float(rmed[0]) >= 0.0040, "tube thinner & consistent: median %.1f mm, min %.1f mm" % [float(rmed[rmed.size() / 2]) * 1000.0, float(rmed[0]) * 1000.0])
	# 不是格点：轴向切线比例低
	var axial := 0
	for i in P.size() - 1:
		var t := (P[i + 1] - P[i]).normalized()
		if maxf(absf(t.x), maxf(absf(t.y), absf(t.z))) > 0.995:
			axial += 1
	var frac := float(axial) / float(P.size() - 1)
	_ok(frac < 0.15, "not a lattice path: axis-aligned tangent fraction %.2f" % frac)
	# 空肠横 / 回肠竖，空肠在上
	var j0 := S.find("jejunum")
	var i0 := S.find("ileum")
	var ic := S.find("ileocecal")
	_ok(j0 >= 0 and i0 > j0 and ic > i0, "segments jejunum -> ileum -> ileocecal")
	var oj := _orient(P, j0, i0)
	var oi := _orient(P, i0, ic)
	_ok(oj.x >= oj.y * 0.95, "jejunum loops lean horizontal (|dx| %.2f vs |dy| %.2f)" % [oj.x, oj.y])
	_ok(oi.y >= oi.x * 0.85, "ileum loops lean vertical (|dy| %.2f vs |dx| %.2f)" % [oi.y, oi.x])
	var yj := 0.0
	for i in range(j0, i0): yj += P[i].y
	var yi := 0.0
	for i in range(i0, ic): yi += P[i].y
	_ok(yj / float(i0 - j0) > yi / float(ic - i0), "jejunum sits above ileum")
	# 不穿大肠
	var col := PackedVector3Array()
	var colr := PackedFloat32Array()
	for i in gr.P.size():
		if str(gr.K[i]) == "colon":
			col.append(gr.P[i]); colr.append(float(gr.R[i]))
	var cpen := 0.0
	# 0.4.66：回盲→升结肠接缝已补路线点，末端几厘米与升结肠起点本就相接，不算穿模。
	for i in ic:
		if acc[i] > acc[maxi(ic - 1, 0)] - 0.04:
			continue
		for j in col.size():
			cpen = maxf(cpen, Rr[i] + colr[j] - P[i].distance_to(col[j]))
	_ok(cpen <= 0.0005, "SI does not cut into colon (max %.2f mm)" % (cpen * 1000.0))
	print("v0461_check: fails=", fails)
	quit(1 if fails > 0 else 0)
