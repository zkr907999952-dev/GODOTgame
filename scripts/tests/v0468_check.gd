extends "res://scripts/tests/v0402_check.gd"
## t109u：大肠 / 真实小肠比经典小肠暗。根因：0.4.46 重建的圆管三角形绕序让「外面」在 Godot 里是背面
## （Godot 正面 = 从相机看顺时针，与右手叉积相反）。背面会被引擎翻转 NORMAL（法线朝管内），
## 且 organ.gdshader `if (!FRONT_FACING) c *= 0.55` 再压暗。经典小肠绕序相反，外面是正面。
## 本测试：
##   1) 大肠两段、真实小肠、经典小肠：按 Godot 正面约定，朝外（远离中心路线）的正面三角形面积占比 ≥ 80%；
##   2) 顶点法线仍朝外（占比 ≥ 80%），即只改了绕序、没改法线；
##   3) 有画面时（xvfb）：内脏模式下同一机位逐个隐藏网格做差分掩膜，比较四者平均亮度，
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
	for m in org.organ_meshes:
		var k := str(m.get_meta("organ_kind", ""))
		if k == "colon":
			colons.append(m)
		elif k == "small_intestine":
			si = m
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
		org.call("set_si_mode", "classic")
		await _frames(6)
		lum["si_classic"] = await _mesh_lum(si)
		var base: float = lum["si_classic"][0]
		for key in lum:
			var v: float = lum[key][0]
			print("LUM %s mean=%.4f px=%d ratio_to_classic=%.3f" % [key, v, lum[key][1], v / maxf(base, 1e-6)])
			_ok(lum[key][1] > 2000, "%s: enough masked pixels (%d)" % [key, lum[key][1]])
			_ok(v / maxf(base, 1e-6) >= 0.80, "%s brightness within 80%% of classic SI (%.3f)" % [key, v / maxf(base, 1e-6)])
	print("v0468_check: fails=", fails)
	quit(1 if fails > 0 else 0)
