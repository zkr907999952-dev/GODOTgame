extends "res://scripts/tests/v0468_check.gd"
## t126u / t127u：真实布局消化道重排（tools/gb39_real_gut_layout.py）。
##   1) 胃更低、更靠内：幽门在中线右侧（x -2.5…-0.3 cm）、y ≤ 1.159（原 -0.5 cm / 1.162；再低会压到横结肠）、胃网格重心 y ≤ 1.198（原 1.204）；胃网格最外侧 x ≤ 0.078（原 0.092，
##      离左侧腹壁 ≥ 2 cm）；胃网格最高点 ≤ 1.262（原 1.272）；贲门在中线左侧；胃不碰大肠网格。
##   2) 十二指肠是紧凑 C 环：段序 球部→降部→水平部→升部；降部在脊柱右侧（x < -0.025）；水平部是最低段并横过中线；
##      升部止于中线左侧、比水平部高；整体宽 / 高 4.5–8 cm（原高 ≈ 10 cm）；C 口朝左；位于小肠片后方（平均 z 至少靠后 1.5 cm）。
##   3) 小肠（空肠 + 回肠）是一层薄片：中心线 z 的 5–95% 跨度 ≤ 36 mm（原 52.8），1 cm 网格内管外缘前后深度均值 ≤ 26 mm（原 34.3）。
##   4) 经典小肠模式：路线里幽门末节点到经典小肠首节点 < 8 mm（经典起点跟随新幽门），经典小肠网格不穿胃。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0475_real_gut_layout_check.gd


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	player = main.get_node("Player")
	var org: Node = player.call("get_organs")
	await _frames(2)
	org.call("set_si_mode", "realistic")
	await _frames(3)
	var gr = org.call("gut_route")
	var sto := PackedVector3Array()
	var duo := PackedVector3Array()
	var duo_seg := PackedStringArray()
	var ji := PackedVector3Array()
	var ji_r := PackedFloat32Array()
	for i in gr.P.size():
		var k := str(gr.K[i])
		var sg := str(gr.SEG[i])
		if k == "stomach":
			sto.append(gr.P[i])
		elif k == "small_intestine" and sg.begins_with("duodenum"):
			duo.append(gr.P[i])
			duo_seg.append(sg)
		elif k == "small_intestine" and (sg == "jejunum" or sg == "ileum"):
			ji.append(gr.P[i])
			ji_r.append(float(gr.R[i]))
	_ok(sto.size() > 10 and duo.size() > 10 and ji.size() > 100, "route has stomach / duodenum / jejunum+ileum nodes (%d / %d / %d)" % [sto.size(), duo.size(), ji.size()])
	if sto.size() < 2 or duo.size() < 4 or ji.size() < 10:
		_finish()
		return

	# 1) 胃
	var pyl: Vector3 = sto[sto.size() - 1]
	var car: Vector3 = sto[0]
	_ok(pyl.x <= -0.003 and pyl.x >= -0.025, "pylorus just right of midline (x %.1f mm)" % (pyl.x * 1000.0))
	_ok(pyl.y <= 1.159, "pylorus lowered (y %.3f, was 1.162; limited by the transverse colon below)" % pyl.y)
	_ok(car.x > 0.0 and car.x < 0.02, "cardia slightly left of midline (x %.1f mm)" % (car.x * 1000.0))
	var smi: MeshInstance3D = null
	var colons: Array = []
	var si: MeshInstance3D = null
	for m in org.organ_meshes:
		var kd := str(m.get_meta("organ_kind", ""))
		if kd == "stomach":
			smi = m
		elif kd == "colon":
			colons.append(m)
		elif kd == "small_intestine":
			si = m
	var SV: PackedVector3Array = _mesh_arrays(smi)[Mesh.ARRAY_VERTEX]
	var sx := -1.0
	var sy := -1.0
	var cy := 0.0
	for p in SV:
		sx = maxf(sx, p.x)
		sy = maxf(sy, p.y)
		cy += p.y
	cy /= float(maxi(SV.size(), 1))
	_ok(cy <= 1.198, "stomach centroid lowered (y %.3f, was 1.204)" % cy)
	_ok(sx <= 0.078, "stomach no longer hugs the left wall (max x %.3f, was 0.092)" % sx)
	_ok(sy <= 1.262, "stomach top lowered (max y %.3f, was 1.272)" % sy)
	var clr := _min_dist(SV, colons, 3, 4)
	_ok(clr > 0.0015, "stomach clear of the colon mesh (%.1f mm)" % (clr * 1000.0))

	# 2) 十二指肠 C 环
	var order := ["duodenum_bulb", "duodenum_descending", "duodenum_horizontal", "duodenum_ascending"]
	var seq: Array = []
	for sg in duo_seg:
		if seq.is_empty() or seq[seq.size() - 1] != sg:
			seq.append(sg)
	_ok(seq == order, "duodenum segments in order %s" % str(seq))
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	var zsum := 0.0
	var seg_y := {}
	var seg_x := {}
	for i in duo.size():
		var p: Vector3 = duo[i]
		mn = mn.min(p)
		mx = mx.max(p)
		zsum += p.z
		var sg := duo_seg[i]
		if not seg_y.has(sg):
			seg_y[sg] = [0.0, 0]
			seg_x[sg] = [INF, -INF]
		seg_y[sg][0] += p.y
		seg_y[sg][1] += 1
		seg_x[sg][0] = minf(seg_x[sg][0], p.x)
		seg_x[sg][1] = maxf(seg_x[sg][1], p.x)
	var w := mx.x - mn.x
	var h := mx.y - mn.y
	_ok(w >= 0.045 and w <= 0.08 and h >= 0.045 and h <= 0.08, "duodenal C is compact (%.1f x %.1f cm)" % [w * 100.0, h * 100.0])
	var ym := func(sg: String) -> float: return float(seg_y[sg][0]) / maxf(1.0, float(seg_y[sg][1])) if seg_y.has(sg) else 0.0
	_ok(seg_x.has("duodenum_descending") and float(seg_x["duodenum_descending"][1]) < -0.025, "descending part right of the spine")
	_ok(seg_x.has("duodenum_horizontal") and float(seg_x["duodenum_horizontal"][0]) < -0.015 and float(seg_x["duodenum_horizontal"][1]) > 0.0, "horizontal part crosses the midline")
	_ok(ym.call("duodenum_horizontal") < ym.call("duodenum_descending") and ym.call("duodenum_horizontal") < ym.call("duodenum_ascending") and ym.call("duodenum_horizontal") < ym.call("duodenum_bulb"), "horizontal part is the lowest")
	var dj: Vector3 = duo[duo.size() - 1]
	_ok(dj.x > 0.01 and dj.y > mn.y + 0.015 and dj.y < pyl.y, "duodenojejunal flexure left of midline, risen, below the pylorus (%s)" % str(dj))
	# C 口朝左：降部（右）离中线比升部（左）远，且球部 / 升部都在降部左边
	_ok(float(seg_x["duodenum_descending"][0]) < dj.x - 0.04, "C opens to the left")
	var ji_z := 0.0
	for p in ji:
		ji_z += p.z
	ji_z /= float(ji.size())
	_ok(zsum / float(duo.size()) < ji_z - 0.015, "duodenum sits behind the SI sheet (z %.3f vs %.3f)" % [zsum / float(duo.size()), ji_z])

	# 3) 小肠薄片
	var zs: Array = []
	for p in ji:
		zs.append(p.z)
	zs.sort()
	var span := float(zs[int(zs.size() * 0.95)]) - float(zs[int(zs.size() * 0.05)])
	_ok(span <= 0.036, "SI loops form a thin sheet (z p5–p95 %.1f mm, was 52.8)" % (span * 1000.0))
	var cells := {}
	for i in ji.size():
		var p: Vector3 = ji[i]
		var key := Vector2i(floori(p.x / 0.01), floori(p.y / 0.01))
		var lo_hi: Array = cells.get(key, [INF, -INF])
		lo_hi[0] = minf(lo_hi[0], p.z - ji_r[i])
		lo_hi[1] = maxf(lo_hi[1], p.z + ji_r[i])
		cells[key] = lo_hi
	var dsum := 0.0
	for key in cells:
		dsum += float(cells[key][1]) - float(cells[key][0])
	var dmean := dsum / maxf(1.0, float(cells.size()))
	_ok(dmean <= 0.026, "SI sheet depth per 1 cm cell (mean %.1f mm, was 34.3)" % (dmean * 1000.0))

	# 4) 经典小肠跟随新幽门
	org.call("set_si_mode", "classic")
	await _frames(3)
	var gc = org.call("gut_route")
	var jump := INF
	for i in range(1, gc.P.size()):
		if str(gc.K[i - 1]) == "stomach" and str(gc.K[i]) == "small_intestine":
			jump = (gc.P[i] as Vector3).distance_to(gc.P[i - 1])
	_ok(jump < 0.008, "classic: pylorus -> first classic SI node %.1f mm" % (jump * 1000.0))
	var csi: MeshInstance3D = null
	for m in org.organ_meshes:
		if str(m.get_meta("organ_kind", "")) == "small_intestine":
			csi = m
	var CA: Array = _mesh_arrays(csi)
	var CV: PackedVector3Array = CA[Mesh.ARRAY_VERTEX]
	var CC: PackedFloat32Array = CA[Mesh.ARRAY_CUSTOM0]
	var far := PackedVector3Array()
	for i in range(0, CV.size(), 4):
		if CC[i * 4] > 0.02:
			far.append(CV[i])
	var cclr := _min_dist(far, [smi], 1, 3)
	_ok(cclr > 0.001, "classic SI (beyond its first 3 cm) clear of the stomach (%.1f mm)" % (cclr * 1000.0))
	org.call("set_si_mode", "realistic")
	await _frames(2)
	_finish()


func _min_dist(A: PackedVector3Array, meshes: Array, step_a: int, step_b: int) -> float:
	var best := INF
	for mi in meshes:
		var B: PackedVector3Array = _mesh_arrays(mi)[Mesh.ARRAY_VERTEX]
		for i in range(0, A.size(), step_a):
			var a: Vector3 = A[i]
			for j in range(0, B.size(), step_b):
				var d := a.distance_squared_to(B[j])
				if d < best:
					best = d
	return sqrt(best)


func _finish() -> void:
	print("v0475_real_gut_layout_check: fails=", fails)
	quit(1 if fails > 0 else 0)
