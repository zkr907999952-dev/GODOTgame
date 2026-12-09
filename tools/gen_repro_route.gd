extends SceneTree
## t124u：生成生殖道路线数据 assets/organs/repro_route.json（同 gut_route.json 的思路：绑定空间节点 + 锚定网格的骨骼权重）。
##   godot --headless --path . -s res://tools/gen_repro_route.gd
## 路线：
##   main   = 阴道外口 → 阴道（阴道网格分箱质心）→ 宫颈外口（UterusCavity os_center）→ 宫颈管（宫腔中线前 28%）→ 内口 → 子宫腔 → 宫底
##   tube_l / tube_r = 输卵管口（宫角处宫腔壁上离输卵管根最近的点）→ 输卵管根（meta tubes horn）→ 输卵管网格中线（从根部沿网格测地距离分箱的质心）→ 伞端 → 卵巢表面
## 每个节点：p（绑定空间）、seg、r（腔半径）、mesh（锚定网格节点名）、b / w（该网格 skin 的 bind 下标与权重，取最近顶点）。
## 「左」= 角色左侧 = 绑定空间 +x（角色面朝 +z）。
const OUT := "res://assets/organs/repro_route.json"

var organs: Node


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await process_frame
	organs = main.get_node("Player").call("get_organs")
	var out := build()
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "", false))
	f.close()
	print("repro_route: wrote ", OUT)
	quit()


func _mesh(kind: String, side: int = 0) -> MeshInstance3D:
	for mi in organs.call("viscera_meshes", kind):
		var m: MeshInstance3D = mi
		if side == 0:
			return m
		var c := _centroid(_verts(m))
		if signf(c.x) == float(side):
			return m
	return null


func _verts(m: MeshInstance3D) -> PackedVector3Array:
	return m.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func _centroid(P: PackedVector3Array) -> Vector3:
	var a := Vector3.ZERO
	for p in P:
		a += p
	return a / float(maxi(P.size(), 1))


func _node(p: Vector3, seg: String, r: float, m: MeshInstance3D) -> Dictionary:
	var arr: Array = m.mesh.surface_get_arrays(0)
	var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones = arr[Mesh.ARRAY_BONES]
	var wts = arr[Mesh.ARRAY_WEIGHTS]
	var best := 0
	var bd := INF
	for i in P.size():
		var d := P[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	var b := []
	var w := []
	for k in 4:
		b.append(int(bones[best * 4 + k]) if bones != null else 0)
		w.append(snappedf(float(wts[best * 4 + k]), 0.0001) if wts != null else (1.0 if k == 0 else 0.0))
	return {"p": [snappedf(p.x, 0.00001), snappedf(p.y, 0.00001), snappedf(p.z, 0.00001)], "seg": seg, "r": snappedf(r, 0.0001), "mesh": str(m.name), "b": b, "w": w}


## 沿 a→b 方向分箱求质心中线（只取投影在 [0,1] 内的顶点）。
func _bin_line(P: PackedVector3Array, a: Vector3, b: Vector3, bins: int, min_n: int = 4) -> Array:
	var ax := b - a
	var L := ax.length()
	ax /= L
	var acc: Array = []
	var cnt: Array = []
	for i in bins:
		acc.append(Vector3.ZERO)
		cnt.append(0)
	for p in P:
		var t := (p - a).dot(ax) / L
		if t < 0.0 or t >= 1.0:
			continue
		var k := int(t * bins)
		acc[k] += p
		cnt[k] += 1
	var out: Array = []
	for i in bins:
		if int(cnt[i]) >= min_n:
			var c: Vector3 = acc[i] / float(cnt[i])
			var rs := 0.0
			for p in P:
				var t := (p - a).dot(ax) / L
				if t >= float(i) / bins and t < float(i + 1) / bins:
					rs += ((p - c) - ax * (p - c).dot(ax)).length()
			out.append([c, rs / float(cnt[i]), (float(i) + 0.5) / bins])
	return out


func build() -> Dictionary:
	var canal: Dictionary = organs.call("_fit_vagina_canal_rest")
	var opening: Vector3 = canal["opening_rest"]
	var os: Vector3 = canal["cervix_rest"]
	var vag := _mesh("vagina")
	var vag_p := PackedVector3Array()
	for mi in organs.call("viscera_meshes", "vagina"):
		vag_p.append_array(_verts(mi))
	var main_nodes: Array = []
	# t132u：阴道段放在「通道直轴」上 —— 外口 = 阴道网格沿 introitus→os 分 10 箱的第一箱质心（同 OrganRig._fit_vagina_canal_posed，
	# 也就是金属球 / set_canal_dilate 撑开的中心），直线连到宫颈外口 os。以前外口用 introitus、中间用分箱质心，
	# 和撑开轴差 4–14 mm，插入管从阴道壁里穿过去。运行时 endoscope_sites 还会每帧把阴道段钉到蒙皮后的通道轴上。
	var vopen := opening
	var vb := _bin_line(vag_p, opening, os, 10, 6)
	if not vb.is_empty():
		vopen = vb[0][0]
	main_nodes.append(_node(vopen, "vagina", 0.006, vag))
	for e in _bin_line(vag_p, opening, os, 8):
		if float(e[2]) > 0.08 and float(e[2]) < 0.92:
			main_nodes.append(_node(vopen.lerp(os, float(e[2])), "vagina", clampf(float(e[1]) * 0.6, 0.004, 0.012), vag))
	# 宫腔中线：os → 离 os 最远的宫腔顶点（宫底）
	var cav := _mesh("uterus_cavity")
	var cav_p := _verts(cav)
	var fundus := os
	for p in cav_p:
		if p.distance_squared_to(os) > fundus.distance_squared_to(os):
			fundus = p
	var cl := _bin_line(cav_p, os, fundus, 12, 6)
	# 宫颈管：os → 内口（第一个 t ≥ CERV_T 的宫腔中线点）直线三等分；之后是子宫腔中线
	var CERV_T := 0.28
	var internal := os.lerp(fundus, CERV_T)
	var cav_line: Array = []
	for e in cl:
		if float(e[2]) >= CERV_T and float(e[2]) < 0.97:
			cav_line.append(e)
	if not cav_line.is_empty():
		internal = cav_line[0][0]
	main_nodes.append(_node(os, "cervix", 0.0035, cav))
	main_nodes.append(_node(os.lerp(internal, 1.0 / 3.0), "cervix", 0.0035, cav))
	main_nodes.append(_node(os.lerp(internal, 2.0 / 3.0), "cervix", 0.0035, cav))
	for e in cav_line:
		main_nodes.append(_node(e[0], "cavity", clampf(float(e[1]), 0.006, 0.02), cav))
	var out := {"version": 1, "main": main_nodes, "cervix_t": CERV_T}
	# 输卵管
	var meta: Dictionary = organs.get("meta")
	for side in [1, -1]:
		var key := "tube_l" if side == 1 else "tube_r"
		var tm := _mesh("tube", side)
		var om := _mesh("ovary", side)
		var horn := Vector3.ZERO
		for t in meta.get("tubes", []):
			if str(tm.name).ends_with(str(t["name"])):
				horn = Vector3(float(t["horn"][0]), float(t["horn"][1]), float(t["horn"][2]))
		var tube_nodes: Array = []
		# 输卵管口：宫腔顶点里离根部最近的
		var ost := cav_p[0]
		for p in cav_p:
			if p.distance_squared_to(horn) < ost.distance_squared_to(horn):
				ost = p
		var tag := "左" if side == 1 else "右"
		tube_nodes.append(_node(ost, "ostium", 0.002, cav))
		tube_nodes.append(_node(horn, "isthmus", 0.002, tm))
		var line := _geodesic_line(tm, horn)
		var n := line.size()
		for i in n:
			var f := float(i + 1) / float(n)
			var seg := "isthmus" if f < 0.33 else ("ampulla" if f < 0.8 else "fimbria")
			tube_nodes.append(_node(line[i][0], seg, clampf(float(line[i][1]) * 0.55, 0.0015, 0.005), tm))
		var fim: Vector3 = line[n - 1][0]
		var op := _verts(om)
		var near := op[0]
		for p in op:
			if p.distance_squared_to(fim) < near.distance_squared_to(fim):
				near = p
		var oc := _centroid(op)
		# t132u：末节点留在卵巢表面外 ≥ 6 mm（顶卵巢时挤压球心在卵巢外 → 表面被顶凹，不会被劈开）
		var gap := fim.distance_to(near)
		tube_nodes.append(_node(near + (fim - near).normalized() * minf(maxf(gap * 0.25, 0.006), gap * 0.8), "ovary", 0.003, om))
		out[key] = tube_nodes
		out["ovary_" + ("l" if side == 1 else "r")] = _node(oc, "ovary", 0.008, om)
		print("repro_route: %s%s n=%d horn=%s fimbria=%s ovary gap %.4f" % [tag, "输卵管", tube_nodes.size(), horn, fim, fim.distance_to(near)])
	print("repro_route: main n=%d os=%s fundus=%s" % [main_nodes.size(), os, fundus])
	return out


## 输卵管网格中线：从根部附近顶点出发沿网格边做测地距离，按距离分箱取质心。返回 [[质心, 平均半径], ...]（根 → 伞端）。
func _geodesic_line(m: MeshInstance3D, horn: Vector3) -> Array:
	var arr: Array = m.mesh.surface_get_arrays(0)
	var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		idx = PackedInt32Array()
		for i in P.size():
			idx.append(i)
	# 焊接同位置顶点（法线 / UV 接缝处顶点是分开的，否则测地距离过不去接缝）
	var weld := PackedInt32Array()
	weld.resize(P.size())
	var seen := {}
	for i in P.size():
		var key := Vector3i(roundi(P[i].x * 2e5), roundi(P[i].y * 2e5), roundi(P[i].z * 2e5))
		if seen.has(key):
			weld[i] = int(seen[key])
		else:
			seen[key] = i
			weld[i] = i
	var adj: Array = []
	adj.resize(P.size())
	for i in P.size():
		adj[i] = []   # Array（引用类型）；PackedInt32Array 取出来是拷贝，append 会丢
	for t in range(0, idx.size() - 2, 3):
		for e in [[0, 1], [1, 2], [2, 0]]:
			var a := weld[idx[t + e[0]]]
			var b := weld[idx[t + e[1]]]
			(adj[a] as Array).append(b)
			(adj[b] as Array).append(a)
	for i in P.size():
		if weld[i] != i:
			(adj[i] as Array).append(weld[i])
			(adj[weld[i]] as Array).append(i)
	print("repro_route: tube verts %d idx %d welded %d" % [P.size(), idx.size(), seen.size()])
	var dist := PackedFloat32Array()
	dist.resize(P.size())
	var near_d := INF
	for i in P.size():
		near_d = minf(near_d, P[i].distance_to(horn))
	for i in P.size():
		dist[i] = 0.0 if P[i].distance_to(horn) < near_d + 0.003 else INF
	var changed := true
	var it := 0
	while changed and it < 400:
		changed = false
		it += 1
		for i in P.size():
			for j in adj[i]:
				var nd := dist[i] + P[i].distance_to(P[j])
				if nd < dist[j] - 1e-7:
					dist[j] = nd
					changed = true
	var dmax := 0.0
	for d in dist:
		if d < INF:
			dmax = maxf(dmax, d)
	if dmax <= 1e-5:
		push_error("repro_route: geodesic failed")
		return [[horn, 0.002]]
	var bins := clampi(int(dmax / 0.005), 6, 24)
	var acc: Array = []
	var cnt: Array = []
	for i in bins:
		acc.append(Vector3.ZERO)
		cnt.append(0)
	for i in P.size():
		if dist[i] == INF:
			continue
		var k := mini(int(dist[i] / dmax * bins), bins - 1)
		acc[k] += P[i]
		cnt[k] += 1
	var out: Array = []
	for k in bins:
		if int(cnt[k]) < 3:
			continue
		var c: Vector3 = acc[k] / float(cnt[k])
		var rs := 0.0
		for i in P.size():
			if dist[i] < INF and mini(int(dist[i] / dmax * bins), bins - 1) == k:
				rs += P[i].distance_to(c)
		out.append([c, rs / float(cnt[k])])
	print("repro_route: tube geodesic length %.3f m, %d bins" % [dmax, out.size()])
	# t132u：测地分箱在弯管上是斜切片，质心会偏到弯的内侧 / 管外。按「投影到当前中线上的弧长」重新分箱 2 轮，质心回到管腔中心。
	for it2 in 2:
		out = _refine_line(P, dist, out)
	return out


func _refine_line(P: PackedVector3Array, dist: PackedFloat32Array, line: Array) -> Array:
	var n := line.size()
	if n < 3:
		return line
	var L := PackedFloat32Array()
	L.append(0.0)
	for k in range(1, n):
		L.append(L[k - 1] + (line[k][0] as Vector3).distance_to(line[k - 1][0]))
	var tot := L[n - 1]
	var acc: Array = []
	var cnt: Array = []
	var rs: Array = []
	for k in n:
		acc.append(Vector3.ZERO)
		cnt.append(0)
		rs.append(0.0)
	var proj := PackedFloat32Array()
	proj.resize(P.size())
	for i in P.size():
		proj[i] = -1.0
		if dist[i] == INF:
			continue
		var best := INF
		var bs := 0.0
		for k in n - 1:
			var a: Vector3 = line[k][0]
			var b: Vector3 = line[k + 1][0]
			var q := Geometry3D.get_closest_point_to_segment(P[i], a, b)
			var d := P[i].distance_squared_to(q)
			if d < best:
				best = d
				bs = L[k] + a.distance_to(q)
		proj[i] = bs
		var kk := clampi(int(round(bs / maxf(tot, 1e-6) * float(n - 1))), 0, n - 1)
		acc[kk] += P[i]
		cnt[kk] += 1
	var out: Array = []
	for k in n:
		if int(cnt[k]) < 3:
			continue
		out.append([acc[k] / float(cnt[k]), 0.0, k])
	for e in out:
		var c: Vector3 = e[0]
		var r := 0.0
		var m := 0
		for i in P.size():
			if proj[i] < 0.0:
				continue
			if clampi(int(round(proj[i] / maxf(tot, 1e-6) * float(n - 1))), 0, n - 1) == int(e[2]):
				r += P[i].distance_to(c)
				m += 1
		e[1] = r / float(maxi(m, 1))
	var res: Array = []
	for e in out:
		res.append([e[0], e[1]])
	return res
