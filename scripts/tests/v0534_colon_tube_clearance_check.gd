extends SceneTree
## t176u / 0.4.80：大肠让开左右输卵管（tools/gb47_colon_tube_clearance.py）。
##   1) 左右输卵管折线（repro_route.json，Catmull-Rom 加密）到大肠表面的最小距离 ≥ 11.5 mm
##      （输卵管内窥镜把管撑到 TUBE_LINE_R 9.5 mm、尖端球 ≥ 10.35 mm，大肠不跟着撑开）；右输卵管到小肠末端 ≥ 11.5 mm。
##   2) 大肠不新增与子宫 / 卵巢的穿插（≥ 4.0 mm），不越过前腹壁内侧。
##   3) 回盲环 W（大肠 ↔ 小肠末端共用顶点）仍然重合；大肠两段网格接缝重合。
##   4) 法线 / 切线有限、单位长；大肠面没有新增翻面（几何法线与顶点法线的朝向关系和修改前一致）。
##   5) 路线：gb47 标记存在；降结肠下段 → 直肠上段转角 ≤ 17°；路线节点贴着大肠圈心。
##   godot --headless --path . -s res://scripts/tests/v0534_colon_tube_clearance_check.gd

var fails := 0

func _ok(c: bool, m: String) -> void:
	if c:
		print("v0534: OK   ", m)
	else:
		fails += 1
		push_error("v0534: FAIL " + m)

func _initialize() -> void:
	call_deferred("_run")

func _load_pack() -> Array:
	var raw := FileAccess.get_file_as_bytes("res://assets/organs/organs_mesh.bin")
	if raw.size() > 4 and not (raw[0] == 0x4f and raw[1] == 0x52 and raw[2] == 0x47 and raw[3] == 0x4e):
		raw = raw.decompress_dynamic(64 * 1024 * 1024, FileAccess.COMPRESSION_GZIP)
	var off := 8
	var nb := raw.decode_u32(off)
	off += 4
	for i in nb:
		var n := raw.decode_u16(off)
		off += 2 + n
	off += 4
	var mc := raw.decode_u32(off - 4)
	var meshes := []
	for i in mc:
		var n := raw.decode_u16(off)
		var mname := raw.slice(off + 2, off + 2 + n).get_string_from_utf8()
		off += 2 + n
		n = raw.decode_u16(off)
		off += 2 + n
		off += 2 + 16
		var vc := raw.decode_u32(off)
		var ic := raw.decode_u32(off + 4)
		off += 8
		var pos := PackedVector3Array()
		pos.resize(vc)
		for v in vc:
			pos[v] = Vector3(raw.decode_float(off + v * 12), raw.decode_float(off + v * 12 + 4), raw.decode_float(off + v * 12 + 8))
		off += vc * 12
		var nrm := PackedVector3Array()
		nrm.resize(vc)
		for v in vc:
			nrm[v] = Vector3(raw.decode_float(off + v * 12), raw.decode_float(off + v * 12 + 4), raw.decode_float(off + v * 12 + 8))
		off += vc * 12
		var tan := PackedFloat32Array()
		tan.resize(vc * 4)
		for v in vc * 4:
			tan[v] = raw.decode_float(off + v * 4)
		off += vc * 16
		off += vc * 8      # uv
		off += vc * 4      # bones
		off += vc * 16     # weights
		var along := PackedFloat32Array()
		along.resize(vc)
		for v in vc:
			along[v] = raw.decode_float(off + v * 16)
		off += vc * 16
		var idx := PackedInt32Array()
		idx.resize(ic)
		for k in ic:
			idx[k] = raw.decode_s32(off + k * 4)
		off += ic * 4
		meshes.append({"name": mname, "pos": pos, "nrm": nrm, "tan": tan, "along": along, "idx": idx})
	return meshes

func _crom(pts: Array, n: int) -> PackedVector3Array:
	var P: Array = pts.duplicate()
	var out := PackedVector3Array()
	var ext: Array = [2.0 * P[0] - P[1]]
	ext.append_array(P)
	ext.append(2.0 * P[P.size() - 1] - P[P.size() - 2])
	for i in range(1, ext.size() - 2):
		var p0: Vector3 = ext[i - 1]
		var p1: Vector3 = ext[i]
		var p2: Vector3 = ext[i + 1]
		var p3: Vector3 = ext[i + 2]
		for k in n:
			var t := float(k) / float(n)
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t))
	out.append(P[P.size() - 1])
	return out

func _tri_dist(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	# Ericson, Real-Time Collision Detection
	var ab := b - a
	var ac := c - a
	var ap := p - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return p.distance_to(a)
	var bp := p - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return p.distance_to(b)
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		var v := d1 / (d1 - d3)
		return p.distance_to(a + ab * v)
	var cp := p - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return p.distance_to(c)
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		var w := d2 / (d2 - d6)
		return p.distance_to(a + ac * w)
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		var w2 := (d4 - d3) / ((d4 - d3) + (d5 - d6))
		return p.distance_to(b + (c - b) * w2)
	var den := 1.0 / (va + vb + vc)
	var vv := vb * den
	var ww := vc * den
	return p.distance_to(a + ab * vv + ac * ww)

## 点集 → 网格表面（三角形）的最小距离；返回 [min, 小于 need 的点数]
func _line_to_mesh(line: PackedVector3Array, meshes: Array, need: float) -> Array:
	var tris := []
	for m in meshes:
		var pos: PackedVector3Array = m["pos"]
		var idx: PackedInt32Array = m["idx"]
		for t in range(0, idx.size(), 3):
			var a := pos[idx[t]]
			var b := pos[idx[t + 1]]
			var c := pos[idx[t + 2]]
			var lo := Vector3(minf(a.x, minf(b.x, c.x)), minf(a.y, minf(b.y, c.y)), minf(a.z, minf(b.z, c.z)))
			var hi := Vector3(maxf(a.x, maxf(b.x, c.x)), maxf(a.y, maxf(b.y, c.y)), maxf(a.z, maxf(b.z, c.z)))
			tris.append([a, b, c, lo, hi])
	var best := 1e9
	var cnt := 0
	for p in line:
		var bd := 1e9
		for tr in tris:
			var lo: Vector3 = tr[3]
			var hi: Vector3 = tr[4]
			var dx := maxf(maxf(lo.x - p.x, p.x - hi.x), 0.0)
			var dy := maxf(maxf(lo.y - p.y, p.y - hi.y), 0.0)
			var dz := maxf(maxf(lo.z - p.z, p.z - hi.z), 0.0)
			if dx * dx + dy * dy + dz * dz >= bd * bd:
				continue
			bd = minf(bd, _tri_dist(p, tr[0], tr[1], tr[2]))
		best = minf(best, bd)
		if bd < need:
			cnt += 1
	return [best, cnt]

func _min_vd(pa: PackedVector3Array, pb: PackedVector3Array) -> float:
	var best := 1e9
	for a in pa:
		for b in pb:
			var d := a.distance_squared_to(b)
			if d < best:
				best = d
	return sqrt(best)

func _coincident(pa: PackedVector3Array, pb: PackedVector3Array, thr: float) -> int:
	var n := 0
	for a in pa:
		for b in pb:
			if a.distance_to(b) < thr:
				n += 1
				break
	return n

func _run() -> void:
	var ms := _load_pack()
	_ok(ms.size() >= 14, "organ pack parsed (%d meshes)" % ms.size())
	var colon := [ms[11], ms[12]]
	var si: Dictionary = ms[13]
	var repro: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/organs/repro_route.json"))
	var need := 0.0115
	for key in ["tube_l", "tube_r"]:
		var pts := []
		for e in repro[key]:
			var p: Array = e["p"]
			pts.append(Vector3(p[0], p[1], p[2]))
		var line := _crom(pts, 16)
		var r := _line_to_mesh(line, colon, need)
		_ok(float(r[0]) >= need, "%s centerline -> colon surface min %.2f mm (need %.1f, points below: %d)" % [key, float(r[0]) * 1000.0, need * 1000.0, int(r[1])])
		if key == "tube_r":
			var rs := _line_to_mesh(line, [si], need)
			_ok(float(rs[0]) >= need, "tube_r centerline -> small intestine surface min %.2f mm (need %.1f)" % [float(rs[0]) * 1000.0, need * 1000.0])
	var colpos := PackedVector3Array()
	colpos.append_array(ms[11]["pos"])
	colpos.append_array(ms[12]["pos"])
	var du := _min_vd(colpos, ms[9]["pos"])
	_ok(du >= 0.004, "colon -> uterus vertex min %.2f mm (>= 4.0)" % (du * 1000.0))
	var dov := minf(_min_vd(colpos, ms[0]["pos"]), _min_vd(colpos, ms[3]["pos"]))
	_ok(dov >= 0.005, "colon -> ovaries vertex min %.2f mm (>= 5.0)" % (dov * 1000.0))
	var zmax := -1e9
	var xmin := 1e9
	var xmax := -1e9
	for p in colpos:
		zmax = maxf(zmax, p.z)
		xmin = minf(xmin, p.x)
		xmax = maxf(xmax, p.x)
	_ok(zmax <= 0.1087 and xmin >= -0.0885 and xmax <= 0.0797, "colon stays inside abdominal bounds (z max %.4f, x %.4f..%.4f)" % [zmax, xmin, xmax])
	# 回盲环 W：大肠网格里与小肠重合的顶点
	var w := _coincident(ms[12]["pos"], si["pos"], 0.00005)
	_ok(w >= 16, "ileocecal shared ring W still coincident (%d colon verts on SI verts)" % w)
	var seam := _coincident(ms[11]["pos"], ms[12]["pos"], 0.00005)
	_ok(seam >= 25, "colon mesh 11/12 seam still coincident (%d verts)" % seam)
	# 法线 / 切线
	var bad_n := 0
	var flipped := 0
	var faces := 0
	for m in colon + [si]:
		var pos: PackedVector3Array = m["pos"]
		var nrm: PackedVector3Array = m["nrm"]
		var tan: PackedFloat32Array = m["tan"]
		for v in pos.size():
			var nv: Vector3 = nrm[v]
			var tv := Vector3(tan[v * 4], tan[v * 4 + 1], tan[v * 4 + 2])
			if not (nv.is_finite() and tv.is_finite() and pos[v].is_finite()) or absf(nv.length() - 1.0) > 0.01 or absf(tv.length() - 1.0) > 0.01:
				bad_n += 1
		var idx: PackedInt32Array = m["idx"]
		for t in range(0, idx.size(), 3):
			var a := idx[t]
			var b := idx[t + 1]
			var c := idx[t + 2]
			var fn := (pos[b] - pos[a]).cross(pos[c] - pos[a])
			var vn: Vector3 = nrm[a] + nrm[b] + nrm[c]
			faces += 1
			if fn.dot(vn) > 0.0:
				flipped += 1
	_ok(bad_n == 0, "normals / tangents finite and unit length (bad %d)" % bad_n)
	_ok(flipped <= 50, "no new flipped faces on colon / SI (faces disagreeing with vertex normals: %d, baseline 47)" % flipped)
	# 路线
	var route: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/organs/gut_route.json"))
	_ok(str(route.get("note", "")).contains("gb47"), "gut_route.json carries gb47 marker")
	var nodes: Array = route["nodes"]
	var worst := 0.0
	for i in range(886, 990):
		var a := _p(nodes[i - 1])
		var b := _p(nodes[i])
		var c := _p(nodes[i + 1])
		var t := rad_to_deg((b - a).angle_to(c - b))
		worst = maxf(worst, t)
	_ok(worst <= 17.0, "route turn in descending/sigmoid/upper rectum <= 17 deg (max %.1f)" % worst)
	# 路线节点贴圈心：每个大肠节点到最近大肠顶点 ≤ 半径 + 2 mm（节点在管腔内）
	var far := 0
	for nd in nodes:
		if str(nd["m"]) != "colon":
			continue
		var p := _p(nd)
		var bd := 1e9
		for q in colpos:
			bd = minf(bd, p.distance_squared_to(q))
		if sqrt(bd) > float(nd["r"]) + 0.002:
			far += 1
	_ok(far == 0, "colon route nodes lie inside the colon lumen (nodes farther than r+2mm from wall: %d)" % far)
	print("v0534_colon_tube_clearance_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)

func _p(nd: Dictionary) -> Vector3:
	var p: Array = nd["p"]
	return Vector3(p[0], p[1], p[2])
