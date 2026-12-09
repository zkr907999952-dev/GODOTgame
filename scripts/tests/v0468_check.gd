extends "res://scripts/tests/v0402_check.gd"
## t109u：大肠 / 真实小肠比经典小肠暗。根因：0.4.46 重建的圆管三角形绕序让「外面」在 Godot 里是背面
## （Godot 正面 = 从相机看顺时针，与右手叉积相反）。背面会被引擎翻转 NORMAL（法线朝管内），
## 且 organ.gdshader `if (!FRONT_FACING) c *= 0.55` 再压暗。经典小肠绕序相反，外面是正面。
## 本测试：
##   1) 大肠两段、真实小肠、经典小肠：按 Godot 正面约定，朝外（远离中心路线）的正面三角形面积占比 ≥ 80%；
##   2) 顶点法线仍朝外（占比 ≥ 80%），即只改了绕序、没改法线；
##   3) t111u 扩展：胃 / 食管（双层壁：外层 uv.x<50 朝外、内层 uv.x>=50 朝腔内）也按 Godot 正面约定：
##      正面法向与顶点法线一致的面积占比 ≥ 97%（所有消化道网格，含经典小肠）；
##      胃 / 食管外层顶点法线朝外、内层朝腔内 ≥ 85%；食管-胃、大肠两段、小肠-胃的接缝间隙；
##      体外肠绳 GutRope 的圆管外面是正面；
##   4) 有画面时（xvfb）：内脏模式下同一机位逐个隐藏网格做差分掩膜，比较四者平均亮度，
##      大肠 / 真实小肠 与 经典小肠 之比须 ≥ 0.80。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0468_check.gd
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://scripts/tests/v0468_check.gd

func _nearest(pts: PackedVector3Array, C: PackedVector3Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(pts.size())
	for i in pts.size():
		var best := 0
		var bd := INF
		var p := pts[i]
		for j in C.size():
			var d := p.distance_squared_to(C[j])
			if d < bd:
				bd = d
				best = j
		out[i] = best
	return out


func _route_points(kind: String, classic: bool) -> PackedVector3Array:
	var path := "res://assets/organs/gut_route_si_classic.json" if classic else "res://assets/organs/gut_route.json"
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	var C := PackedVector3Array()
	for n in d["nodes"]:
		if not classic and kind != "" and str(n.get("m", "")) != kind:
			continue
		var p: Array = n["p"]
		C.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	return C


func _winding(mi: MeshInstance3D, C: PackedVector3Array) -> Array:
	var arr: Array = mi.mesh.surface_get_arrays(0)
	var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var N: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var nt := I.size() / 3
	var cen := PackedVector3Array()
	cen.resize(nt)
	for k in nt:
		cen[k] = (P[I[k * 3]] + P[I[k * 3 + 1]] + P[I[k * 3 + 2]]) / 3.0
	var kc := _nearest(cen, C)
	var kv := _nearest(P, C)
	var front_out := 0.0
	var total := 0.0
	for k in nt:
		var a := P[I[k * 3]]
		var fn := (P[I[k * 3 + 1]] - a).cross(P[I[k * 3 + 2]] - a)
		var area := fn.length()
		total += area
		# Godot 正面法向 = -(右手叉积)
		if (-fn).dot(cen[k] - C[kc[k]]) > 0.0:
			front_out += area
	var n_out := 0
	for i in P.size():
		if N[i].dot(P[i] - C[kv[i]]) > 0.0:
			n_out += 1
	return [front_out / maxf(total, 1e-12), float(n_out) / float(maxi(P.size(), 1))]


## 面积加权：Godot 正面法向（= -右手叉积）与顶点法线之和一致的比例。与路线无关，能处理胃 / 食管内层。
func _front_vs_normal(P: PackedVector3Array, N: PackedVector3Array, I: PackedInt32Array) -> float:
	var agree := 0.0
	var total := 0.0
	for k in I.size() / 3:
		var a := P[I[k * 3]]
		var fn := (P[I[k * 3 + 1]] - a).cross(P[I[k * 3 + 2]] - a)
		var area := fn.length()
		total += area
		if (-fn).dot(N[I[k * 3]] + N[I[k * 3 + 1]] + N[I[k * 3 + 2]]) > 0.0:
			agree += area
	return agree / maxf(total, 1e-12)


func _mesh_arrays(mi: MeshInstance3D) -> Array:
	return mi.mesh.surface_get_arrays(0)


## 双层壁：外层（uv.x < 50）法线朝外、内层（uv.x >= 50）法线朝腔内（相对路线中心）的占比
func _layer_normals(mi: MeshInstance3D, C: PackedVector3Array) -> Array:
	var arr: Array = _mesh_arrays(mi)
	var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var N: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var UV: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var kv := _nearest(P, C)
	var o_ok := 0
	var o_n := 0
	var i_ok := 0
	var i_n := 0
	for i in P.size():
		var out := N[i].dot(P[i] - C[kv[i]]) > 0.0
		if UV[i].x >= 50.0:
			i_n += 1
			if not out:
				i_ok += 1
		else:
			o_n += 1
			if out:
				o_ok += 1
	return [float(o_ok) / float(maxi(o_n, 1)), float(i_ok) / float(maxi(i_n, 1)), o_n, i_n]


## 同位置、同层（胃 / 食管内外层分开）顶点的法线最大夹角（度）：UV 缝上的分裂法线会在高光里画出一条纵线。
func _seam_normal_split(mi: MeshInstance3D) -> float:
	var arr: Array = _mesh_arrays(mi)
	var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var N: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var UV: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var first := {}
	var worst := 0.0
	for i in P.size():
		var key := Vector4i(roundi(P[i].x / 2e-5), roundi(P[i].y / 2e-5), roundi(P[i].z / 2e-5), 1 if UV[i].x >= 50.0 else 0)
		if first.has(key):
			var j: int = first[key]
			var ang := rad_to_deg(N[i].angle_to(N[j]))
			# 真正的折边（> 60°，如胃 / 食管端环）不算缝
			if ang < 60.0:
				worst = maxf(worst, ang)
		else:
			first[key] = i
	return worst


func _min_gap(A: PackedVector3Array, B: PackedVector3Array, near: Vector3, rad: float) -> float:
	var sa := PackedVector3Array()
	var sb := PackedVector3Array()
	for p in A:
		if p.distance_to(near) < rad:
			sa.append(p)
	for p in B:
		if p.distance_to(near) < rad:
			sb.append(p)
	var best := INF
	for p in sa:
		for q in sb:
			best = minf(best, p.distance_to(q))
	return best


func _cap() -> Image:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _diff_mask(a: Image, b: Image) -> PackedByteArray:
	var w := a.get_width()
	var h := a.get_height()
	var m := PackedByteArray()
	m.resize(w * h)
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var ok := true
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var ca := a.get_pixel(x + dx, y + dy)
					var cb := b.get_pixel(x + dx, y + dy)
					if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) <= 0.02:
						ok = false
			m[y * w + x] = 1 if ok else 0
	return m


func _mean_lum(img: Image, mask: PackedByteArray) -> Array:
	var w := img.get_width()
	var s := 0.0
	var n := 0
	for i in mask.size():
		if mask[i] == 1:
			var c := img.get_pixel(i % w, i / w)
			s += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			n += 1
	return [s / maxf(float(n), 1.0), n]


func _mesh_lum(t: MeshInstance3D) -> Array:
	var img := await _cap()
	var L: int = t.layers
	t.layers = 0
	var bg := await _cap()
	t.layers = L
	return _mean_lum(img, _diff_mask(img, bg))


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	player = main.get_node("Player")
	var org: Node = player.call("get_organs")
	await _frames(2)
	var colons: Array = []
	var si: MeshInstance3D = null
	var stomach: MeshInstance3D = null
	var eso: MeshInstance3D = null
	for m in org.organ_meshes:
		var k := str(m.get_meta("organ_kind", ""))
		if k == "colon":
			colons.append(m)
		elif k == "small_intestine":
			si = m
		elif k == "stomach":
			stomach = m
		elif k == "esophagus":
			eso = m
	org.call("set_si_mode", "realistic")
	await _frames(3)
	var Cc := _route_points("colon", false)
	var Cs := _route_points("small_intestine", false)
	var Ck := _route_points("", true)
	for c in colons:
		var r := _winding(c, Cc)
		_ok(r[0] >= 0.80, "%s: Godot front faces outward (%.3f)" % [c.name, r[0]])
		_ok(r[1] >= 0.80, "%s: vertex normals outward (%.3f)" % [c.name, r[1]])
	var rr := _winding(si, Cs)
	_ok(rr[0] >= 0.80, "realistic SI: Godot front faces outward (%.3f)" % rr[0])
	_ok(rr[1] >= 0.80, "realistic SI: vertex normals outward (%.3f)" % rr[1])
	org.call("set_si_mode", "classic")
	await _frames(3)
	var rc := _winding(si, Ck)
	_ok(rc[0] >= 0.80, "classic SI: Godot front faces outward (%.3f)" % rc[0])
	_ok(rc[1] >= 0.80, "classic SI: vertex normals outward (%.3f)" % rc[1])

	# ---- t111u：所有消化道网格，正面法向与顶点法线一致（不依赖路线，胃 / 食管内层也适用）
	var all_meshes: Array = []
	for c in colons:
		all_meshes.append(c)
	all_meshes.append(stomach)
	all_meshes.append(eso)
	all_meshes.append(si)  # 此刻是经典
	org.call("set_si_mode", "realistic")
	await _frames(3)
	all_meshes.append(si)  # 真实（同一节点，换了网格）
	for idx in all_meshes.size():
		var mi: MeshInstance3D = all_meshes[idx]
		if idx == all_meshes.size() - 2:
			org.call("set_si_mode", "classic")
			await _frames(3)
		elif idx == all_meshes.size() - 1:
			org.call("set_si_mode", "realistic")
			await _frames(3)
		var arr: Array = _mesh_arrays(mi)
		var fa := _front_vs_normal(arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_NORMAL], arr[Mesh.ARRAY_INDEX])
		_ok(fa >= 0.97, "%s (#%d): Godot front normal agrees with vertex normals (%.4f)" % [mi.name, idx, fa])
		var sp := _seam_normal_split(mi)
		_ok(sp <= 3.0, "%s (#%d): UV-seam duplicate vertices share normals (max split %.1f deg)" % [mi.name, idx, sp])
	# 胃 / 食管双层壁：外层朝外、内层朝腔内
	var Cst := _route_points("stomach", false)
	var Ces := _route_points("esophagus", false)
	var ln_s := _layer_normals(stomach, Cst)
	var ln_e := _layer_normals(eso, Ces)
	_ok(ln_s[2] > 1000 and ln_s[3] > 1000, "stomach has outer + inner layers (%d / %d verts)" % [ln_s[2], ln_s[3]])
	_ok(ln_s[0] >= 0.85 and ln_s[1] >= 0.85, "stomach: outer normals outward %.3f, inner normals toward lumen %.3f" % [ln_s[0], ln_s[1]])
	_ok(ln_e[0] >= 0.85 and ln_e[1] >= 0.85, "esophagus: outer normals outward %.3f, inner normals toward lumen %.3f" % [ln_e[0], ln_e[1]])
	# 接缝：食管-胃贲门、大肠两段
	var AS: PackedVector3Array = _mesh_arrays(stomach)[Mesh.ARRAY_VERTEX]
	var AE: PackedVector3Array = _mesh_arrays(eso)[Mesh.ARRAY_VERTEX]
	var cardia := Ces[Ces.size() - 1]
	var g1 := _min_gap(AS, AE, cardia, 0.03)
	_ok(g1 < 0.001, "esophagus-stomach seam gap %.2f mm (< 1)" % (g1 * 1000.0))
	if colons.size() >= 2:
		var A0: PackedVector3Array = _mesh_arrays(colons[0])[Mesh.ARRAY_VERTEX]
		var A1: PackedVector3Array = _mesh_arrays(colons[1])[Mesh.ARRAY_VERTEX]
		var jn := Vector3(0.061, 1.144, 0.066)
		var g2 := _min_gap(A0, A1, jn, 0.03)
		_ok(g2 < 0.0005, "colon halves seam gap %.2f mm (< 0.5)" % (g2 * 1000.0))
	# 体外肠绳：圆管外面是正面
	var rope = load("res://scripts/surgery/gut_rope.gd").new()
	root.add_child(rope)
	await _frames(1)
	var rp := PackedVector3Array()
	for i in 12:
		rp.append(Vector3(0.0, 1.0 + 0.01 * i, 0.3 + 0.002 * sin(i)))
	rope.set("_p", rp)
	rope.call("_build_mesh")
	var rmesh: ArrayMesh = rope.mesh
	if rmesh != null and rmesh.get_surface_count() > 0:
		var ra: Array = rmesh.surface_get_arrays(0)
		var rf := _front_vs_normal(ra[Mesh.ARRAY_VERTEX], ra[Mesh.ARRAY_NORMAL], ra[Mesh.ARRAY_INDEX])
		_ok(rf >= 0.97, "GutRope tube: Godot front normal agrees with vertex normals (%.4f)" % rf)
	else:
		_ok(false, "GutRope mesh could not be built in test")
	rope.queue_free()
	# 着色器仍带全精度 light() 与背面压暗（内层壁要靠正确绕序保证从腔内看是正面）
	var shsrc := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(shsrc.contains("void light()") and shsrc.contains("h2 > 1e-6"), "organ.gdshader keeps guarded full-precision light()")

	if DisplayServer.get_name() != "headless":
		main.call("apply_xray_mode", 3)
		await _frames(10)
		var dc := Camera3D.new()
		root.add_child(dc)
		var f: Transform3D = org.get("_frame")
		var center: Vector3 = si.global_transform * si.get_aabb().get_center()
		dc.global_position = center + f.basis.z.normalized() * 0.42
		dc.look_at(center, f.basis.y.normalized())
		dc.fov = 38
		dc.current = true
		await _frames(5)
		var lum := {}
		org.call("set_si_mode", "realistic")
		await _frames(6)
		for c in colons:
			lum["colon:" + String(c.name)] = await _mesh_lum(c)
		lum["si_realistic"] = await _mesh_lum(si)
		lum["stomach"] = await _mesh_lum(stomach)
		lum["esophagus"] = await _mesh_lum(eso)
		org.call("set_si_mode", "classic")
		await _frames(6)
		lum["si_classic"] = await _mesh_lum(si)
		var base: float = lum["si_classic"][0]
		for key in lum:
			var v: float = lum[key][0]
			print("LUM %s mean=%.4f px=%d ratio_to_classic=%.3f" % [key, v, lum[key][1], v / maxf(base, 1e-6)])
			_ok(lum[key][1] > 2000, "%s: enough masked pixels (%d)" % [key, lum[key][1]])
			# 胃 / 食管是另一种组织色（更红），只要求不低于经典小肠的 70%；肠道要求 80%
			var thr := 0.70 if key in ["stomach", "esophagus"] else 0.80
			_ok(v / maxf(base, 1e-6) >= thr, "%s brightness within %d%% of classic SI (%.3f)" % [key, int(thr * 100.0), v / maxf(base, 1e-6)])
	print("v0468_check: fails=", fails)
	quit(1 if fails > 0 else 0)
