extends "res://scripts/tests/v0402_check.gd"
## 0.4.66（t164u）：真实模式小肠按经典弧形收紧 + 胃下移到横结肠上方。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0466_check.gd


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	var org: Node = player.call("get_organs")
	await _frames(2)

	# 经典模式资产仍在且可切换
	_ok(org.has_method("set_si_mode"), "set_si_mode exists")
	org.call("set_si_mode", "classic")
	await _frames(2)
	_ok(str(org.call("get_si_mode")) == "classic", "classic mode still switches")
	org.call("set_si_mode", "realistic")
	await _frames(2)
	_ok(str(org.call("get_si_mode")) == "realistic", "back to realistic")

	var gr = org.call("gut_route")
	var P := PackedVector3Array()
	var Rr := PackedFloat32Array()
	var S: PackedStringArray = PackedStringArray()
	for i in gr.P.size():
		if str(gr.K[i]) != "small_intestine":
			continue
		P.append(gr.P[i])
		Rr.append(float(gr.R[i]))
		S.append(str(gr.S[i]) if gr.get("S") != null else "")
	# 某些版本用 seg 名字数组
	if S.is_empty() or (S.size() > 0 and S[0] == ""):
		S.clear()
		for i in gr.P.size():
			if str(gr.K[i]) == "small_intestine":
				S.append(str(gr.call("segment_at", i)) if gr.has_method("segment_at") else "")

	var L := 0.0
	for i in range(1, P.size()):
		L += P[i].distance_to(P[i - 1])
	_ok(L >= 1.80, "realistic SI length >= 1.80 m (%.3f)" % L)
	var rmed: Array = Array(Rr)
	rmed.sort()
	var r_med := float(rmed[rmed.size() / 2])
	var r_min := float(rmed[0])
	_ok(r_med >= 0.0055 and r_med <= 0.0075 and r_min >= 0.0040, "SI radius ~6–7 mm (median %.1f, min %.1f)" % [r_med * 1000.0, r_min * 1000.0])

	# 紧凑：上缘贴横结肠下方（y max ≤ 1.165），左右半宽在中段小于上段（内收）
	var y_max := -1e9
	var y_min := 1e9
	for p in P:
		y_max = maxf(y_max, p.y)
		y_min = minf(y_min, p.y)
	_ok(y_max <= 1.165, "SI top under transverse colon (y_max %.3f)" % y_max)
	_ok(y_min >= 0.975, "SI stays above pelvis floor (y_min %.3f)" % y_min)
	var top_w := _half_width(P, 1.08, 1.14)
	# t112u：末端回肠（最后 10 个节点）必须伸到盲肠内侧壁接回盲瓣，不计入「下部内收」判断
	var bot_w := _half_width(P.slice(0, maxi(P.size() - 10, 1)), 0.995, 1.03)
	_ok(bot_w <= top_w + 0.001, "sides narrow toward pelvis (top half-width %.3f, bot %.3f)" % [top_w, bot_w])
	# t126u：小肠改成一层薄片后上部略向两侧铺开（0.0554），上限 0.055 → 0.057
	_ok(top_w <= 0.057, "top not over-spread (half-width %.3f)" % top_w)

	# 不互穿 / 不穿大肠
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
	_ok(pen <= 0.0003, "no SI self-intersection (max %.2f mm)" % (pen * 1000.0))
	var col := PackedVector3Array()
	var colr := PackedFloat32Array()
	for i in gr.P.size():
		if str(gr.K[i]) == "colon":
			col.append(gr.P[i])
			colr.append(float(gr.R[i]))
	var cpen := 0.0
	for i in P.size():
		# 末端 4 cm 接回盲部，允许贴近
		if acc[i] > acc[acc.size() - 1] - 0.04:
			continue
		for j in col.size():
			cpen = maxf(cpen, Rr[i] + colr[j] - P[i].distance_to(col[j]))
	_ok(cpen <= 0.0005, "SI does not cut colon (max %.2f mm)" % (cpen * 1000.0))

	# 胃下移：幽门 / 胃体低于 0.4.65 前（幽门 y ≤ 1.168）
	var py_y := -1.0
	var sto_ymax := -1e9
	for i in gr.P.size():
		if str(gr.K[i]) == "stomach":
			sto_ymax = maxf(sto_ymax, (gr.P[i] as Vector3).y)
			py_y = (gr.P[i] as Vector3).y
	_ok(py_y > 0.0 and py_y <= 1.168, "pylorus lowered above transverse colon (y %.3f)" % py_y)
	_ok(sto_ymax <= 1.250, "stomach fundus not floating high (ymax %.3f)" % sto_ymax)

	# 路线连续
	var max_step := 0.0
	for i in range(1, gr.P.size()):
		max_step = maxf(max_step, (gr.P[i] as Vector3).distance_to(gr.P[i - 1]))
	_ok(max_step < 0.008, "route continuous (max step %.1f mm)" % (max_step * 1000.0))

	# 0.4.65 回归：自定义 light() 仍在
	var src := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(src.find("void light()") >= 0 and src.find("h2 > 1e-6") >= 0, "0.4.65 full-precision light() kept")

	print("v0466_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _half_width(P: PackedVector3Array, y0: float, y1: float) -> float:
	var mx := 0.0
	var n := 0
	for p in P:
		if p.y >= y0 and p.y <= y1:
			mx = maxf(mx, absf(p.x))
			n += 1
	return mx if n > 0 else 0.0
