extends "res://scripts/tests/v0468_check.gd"
## t112u：真实布局小肠末端和大肠在回盲部接上；盲肠重做（圆钝盲端、比升结肠粗）；阑尾。
##   1) 真实小肠末端环 W 与大肠网格里的环 W 逐点重合（间隙 < 0.05 mm），末端环外的小肠顶点不穿进盲肠（≥ 0.9 mm）；
##   2) 盲肠 / 阑尾 / 小肠尾巴不穿进邻近的子宫附件（≥ 1.5 mm）；
##   3) 阑尾：路线 JSON 有 appendix 元数据（长 3–5 cm、半径 2–3 mm），大肠网格里有 uv.x >= 3 的阑尾顶点，
##      根部与盲肠壁间隙 < 2.5 mm，尖端离根 > 2.5 cm（t115u 缩小）；
##   4) 盲肠：最低点在瓣口以下 3–4.5 cm，水平切片宽度与升结肠相当（0.98–1.3 倍）；
##   5) 路线：真实模式小肠末节点是 ileocecal / along=1，与首个大肠节点相距 < 3 cm；along 单调；
##      经典小肠模式下路线仍可用，结肠网格在瓣口处是封闭的（经典小肠不依赖回盲环）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0470_ileocecal_check.gd

func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	player = main.get_node("Player")
	var org: Node = player.call("get_organs")
	await _frames(2)
	var colons: Array = []
	var si: MeshInstance3D = null
	var others: Array = []
	for m in org.organ_meshes:
		var k := str(m.get_meta("organ_kind", ""))
		if k == "colon":
			colons.append(m)
		elif k == "small_intestine":
			si = m
		elif k != "stomach" and k != "esophagus":
			others.append(m)
	org.call("set_si_mode", "realistic")
	await _frames(3)
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://assets/organs/gut_route.json"))
	_ok(d.has("ileocecal") and d.has("appendix"), "route json carries ileocecal + appendix metadata")
	var P_e := Vector3(float(d["ileocecal"]["p"][0]), float(d["ileocecal"]["p"][1]), float(d["ileocecal"]["p"][2]))
	var n_e := Vector3(float(d["ileocecal"]["n"][0]), float(d["ileocecal"]["n"][1]), float(d["ileocecal"]["n"][2]))
	var P_w := P_e + n_e * float(d["ileocecal"].get("lift", 0.001))
	# 含盲肠的大肠网格：离瓣口最近的那一段
	var cec: MeshInstance3D = null
	var near_d := INF
	var low := INF
	for c in colons:
		var V: PackedVector3Array = _mesh_arrays(c)[Mesh.ARRAY_VERTEX]
		var dn := INF
		var mn := INF
		for p in V:
			dn = minf(dn, p.distance_to(P_e))
			mn = minf(mn, p.y)
		if dn < near_d:
			near_d = dn
			low = mn
			cec = c
	var ca: Array = _mesh_arrays(cec)
	var CV: PackedVector3Array = ca[Mesh.ARRAY_VERTEX]
	var CU: PackedVector2Array = ca[Mesh.ARRAY_TEX_UV]
	var SV: PackedVector3Array = _mesh_arrays(si)[Mesh.ARRAY_VERTEX]
	# 1) 末端环逐点重合
	var ring := PackedVector3Array()
	var rest := PackedVector3Array()
	for p in SV:
		var rel := p - P_w
		var ax := rel.dot(n_e)
		var lat := (rel - n_e * ax).length()
		if absf(ax) < 0.00003 and absf(lat - 0.0072) < 0.00003:
			ring.append(p)
		elif p.distance_to(P_w) < 0.03:
			rest.append(p)
	_ok(ring.size() >= 16, "SI end ring found (%d verts)" % ring.size())
	var worst := 0.0
	for p in ring:
		var best := INF
		for q in CV:
			best = minf(best, p.distance_to(q))
		worst = maxf(worst, best)
	_ok(worst < 0.00005, "ileum end ring welded to cecum ring: max gap %.4f mm (< 0.05)" % (worst * 1000.0))
	var mind := INF
	for p in rest:
		for q in CV:
			mind = minf(mind, p.distance_to(q))
	_ok(mind > 0.0009, "ileum tail does not penetrate cecum: min vertex distance %.2f mm (> 0.9)" % (mind * 1000.0))
	# 2) 与附件间隙
	var worst_adn := INF
	for o in others:
		var OV: PackedVector3Array = _mesh_arrays(o)[Mesh.ARRAY_VERTEX]
		var near_o := PackedVector3Array()
		for q in OV:
			if q.distance_to(P_e) < 0.09:
				near_o.append(q)
		for arr in [CV, SV]:
			for p in arr:
				if p.distance_to(P_e) < 0.07:
					for q in near_o:
						worst_adn = minf(worst_adn, p.distance_to(q))
	_ok(worst_adn > 0.0015, "cecum/appendix/ileum tail keep clear of adnexa: %.2f mm (> 1.5)" % (worst_adn * 1000.0))
	# 3) 阑尾
	var ap: Dictionary = d["appendix"]
	_ok(float(ap["length"]) >= 0.03 and float(ap["length"]) <= 0.05, "appendix length %.1f cm in 3-5" % (float(ap["length"]) * 100.0))
	_ok(float(ap["radius"]) >= 0.002 and float(ap["radius"]) <= 0.003, "appendix radius %.1f mm in 2-3" % (float(ap["radius"]) * 1000.0))
	var app_v := PackedVector3Array()
	var body_v := PackedVector3Array()
	for i in CV.size():
		if CU[i].x >= 3.0:
			app_v.append(CV[i])
		else:
			body_v.append(CV[i])
	_ok(app_v.size() > 200, "appendix vertices in colon mesh: %d" % app_v.size())
	var root_p := Vector3(float(ap["root"][0]), float(ap["root"][1]), float(ap["root"][2]))
	var tip_p := Vector3(float(ap["tip"][0]), float(ap["tip"][1]), float(ap["tip"][2]))
	_ok(root_p.distance_to(tip_p) > 0.025, "appendix tip is %.1f cm from root (> 2.5)" % (root_p.distance_to(tip_p) * 100.0))
	var gap_a := _min_gap(app_v, body_v, root_p, 0.012)
	_ok(gap_a < 0.0025, "appendix base fused to cecum wall: gap %.2f mm (< 2.5)" % (gap_a * 1000.0))
	var tipmax := 0.0
	for p in app_v:
		tipmax = maxf(tipmax, p.distance_to(root_p))
	_ok(tipmax > 0.025 and tipmax < 0.05, "appendix mesh reaches %.1f cm from the root (2.5-5)" % (tipmax * 100.0))
	# 4) 盲肠
	low = INF
	for p in body_v:
		low = minf(low, p.y)
	_ok(low < P_e.y - 0.03 and low > P_e.y - 0.045, "cecum pouch extends %.1f cm below the ileocecal valve (3-4.5)" % ((P_e.y - low) * 100.0))
	# 盲肠比升结肠粗：同样「水平切片」里（管轴近似竖直），盲肠最宽处 / 升结肠
	var w_cec := _slab_width(body_v, low + 0.0178)
	var w_asc := _slab_width(body_v, P_e.y + 0.04)
	_ok(w_cec >= w_asc * 0.98 and w_cec <= w_asc * 1.30, "cecum slab width %.1f mm about equal to / slightly wider than ascending colon %.1f mm (0.98-1.30x)" % [w_cec * 1000.0, w_asc * 1000.0])
	var R: Array = d["nodes"]
	# 5) 路线
	var last_si: Dictionary = {}
	var first_col: Dictionary = {}
	var prev_a := -1.0
	var prev_m := ""
	var mono := true
	for n in R:
		var m := str(n["m"])
		if m == "small_intestine":
			last_si = n
		elif m == "colon" and first_col.is_empty():
			first_col = n
		if m == prev_m and float(n["a"]) + 1e-6 < prev_a and m in ["small_intestine", "colon"]:
			mono = false
		prev_a = float(n["a"])
		prev_m = m
	_ok(mono, "route along is monotonic inside the small intestine and the colon")
	_ok(str(last_si["seg"]) == "ileocecal" and absf(float(last_si["a"]) - 1.0) < 1e-6, "route: last SI node is ileocecal, along = 1")
	var pl := Vector3(float(last_si["p"][0]), float(last_si["p"][1]), float(last_si["p"][2]))
	var pf := Vector3(float(first_col["p"][0]), float(first_col["p"][1]), float(first_col["p"][2]))
	_ok(pl.distance_to(pf) < 0.03, "route: ileocecal node to first colon node %.1f mm (< 30)" % (pl.distance_to(pf) * 1000.0))
	_ok(pl.distance_to(P_w) < 0.0006, "route: last SI node sits on the welded ring centre (%.2f mm)" % (pl.distance_to(P_w) * 1000.0))
	# 经典小肠：路线仍然可用，盲肠在瓣口处封闭（没有朝外开着的孔）
	org.call("set_si_mode", "classic")
	await _frames(3)
	var gr = org.get("_gut_route")
	_ok(gr != null and bool(gr.ok), "classic SI mode: gut route still builds")
	var open_n := _open_edges_near(ca, P_e, 0.02)
	_ok(open_n == 0, "cecum is closed around the valve in classic SI mode (open edges %d)" % open_n)
	org.call("set_si_mode", "realistic")
	await _frames(3)
	print("v0470_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _slab_width(V: PackedVector3Array, y: float) -> float:
	var lo := INF
	var hi := -INF
	for p in V:
		if absf(p.y - y) < 0.0015:
			lo = minf(lo, p.x)
			hi = maxf(hi, p.x)
	return hi - lo if hi > lo else 0.0


## 位置焊接后，三角形边只属于一个三角形（开口边）且离 near 在 rad 内的条数。
func _open_edges_near(arr: Array, near: Vector3, rad: float) -> int:
	var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var key := {}
	var canon := PackedInt32Array()
	canon.resize(V.size())
	for i in V.size():
		var k := Vector3i(roundi(V[i].x * 100000.0), roundi(V[i].y * 100000.0), roundi(V[i].z * 100000.0))
		if not key.has(k):
			key[k] = i
		canon[i] = key[k]
	var cnt := {}
	for t in I.size() / 3:
		for e in 3:
			var a := canon[I[t * 3 + e]]
			var b := canon[I[t * 3 + (e + 1) % 3]]
			var ek := Vector2i(mini(a, b), maxi(a, b))
			cnt[ek] = int(cnt.get(ek, 0)) + 1
	var n := 0
	for ek in cnt:
		if int(cnt[ek]) == 1:
			var pa := V[ek.x]
			if pa.distance_to(near) < rad:
				n += 1
	return n
