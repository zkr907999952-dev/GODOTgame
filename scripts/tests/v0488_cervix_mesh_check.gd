extends SceneTree
## t144u：宫颈「破损」——子宫外壁 / 宫腔内膜在宫颈口的拉链（tools/build_uterus_cavity.py）有问题，tools/gb44_cervix_rezip.py 修复。
## 根因：按角度排序的环做拉链 + 整条拉链只按一个总分决定朝向 → 外壁宫颈袖口 100 个三角形里 94 个绕序和相邻子宫面相反
## （104 条不一致边 + 1 条非流形边，全在宫颈口 6 mm 内），organ.gdshader cull_disabled、背面压暗并翻法线 → 宫颈一片片发黑、光照错 =「破损」；
## 内膜在宫颈口被向内收缩压成几个小环，拉链接到不在边界上的顶点 → 洞 + 交叉三角形；内膜整体绕序与 Godot 正面约定相反（腔内看全是背面）。
## 检查（静止网格，器官包原始坐标）：
##  1) 外壁 / 内膜：宫颈口 15 mm 内绕序全部一致、无非流形边、无退化三角形；边界边只剩接阴道的那一圈（12 条）；
##  2) 接口闭合：两层的宫颈环顶点都和阴道网格的边界顶点重合（没有缝）；
##  3) 朝向：外壁 / 内膜 / 阴道都是「右手叉积与顶点法线相反」（Godot 正面 = 法线一侧；内膜从腔内看是正面）；
##  4) 法线 / 切线有限、单位长。
##   godot --headless --path . -s res://scripts/tests/v0488_cervix_mesh_check.gd
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0488: OK   ", m)
	else:
		fails += 1
		push_error("v0488: FAIL " + m)


func _key(p: Vector3) -> Vector3i:
	return Vector3i(roundi(p.x / 2e-5), roundi(p.y / 2e-5), roundi(p.z / 2e-5))


func _analyse(mi: MeshInstance3D, osc: Vector3, label: String) -> Dictionary:
	var arr := mi.mesh.surface_get_arrays(0)
	var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var N: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var wid := {}
	var w := PackedInt32Array()
	w.resize(V.size())
	for i in V.size():
		var k := _key(V[i])
		if not wid.has(k):
			wid[k] = wid.size()
		w[i] = wid[k]
	var edges := {}
	var deg := 0
	var agree := 0
	for t in range(0, I.size(), 3):
		var a := I[t]
		var b := I[t + 1]
		var c := I[t + 2]
		var cr := (V[b] - V[a]).cross(V[c] - V[a])
		if cr.length() < 1e-12:
			deg += 1
		if cr.dot(N[a] + N[b] + N[c]) > 0.0:
			agree += 1
		for e in 3:
			var u := w[I[t + e]]
			var v := w[I[t + (e + 1) % 3]]
			var ek := Vector2i(mini(u, v), maxi(u, v))
			var ent: Array = edges.get(ek, [0, 0, V[I[t + e]], V[I[t + (e + 1) % 3]]])
			ent[0] += 1
			ent[1] += 1 if u < v else -1
			edges[ek] = ent
	var bnd_near := 0
	var wind_near := 0
	var nm_near := 0
	var bnd_pts := []
	for ek in edges:
		var e: Array = edges[ek]
		var mid: Vector3 = (e[2] + e[3]) * 0.5
		var near := mid.distance_to(osc) < 0.015
		if e[0] == 1:
			if near:
				bnd_near += 1
				bnd_pts.append(e[2])
		elif e[0] > 2:
			if near:
				nm_near += 1
		elif e[1] != 0 and near:
			wind_near += 1
	var bad_n := 0
	for n in N:
		if not (is_finite(n.x) and is_finite(n.y) and is_finite(n.z)) or absf(n.length() - 1.0) > 0.02:
			bad_n += 1
	var tris := I.size() / 3
	print("v0488: info %s tris %d degenerate %d boundary(os) %d winding(os) %d nonmanifold(os) %d rh·n>0 %d bad normals %d" % [label, tris, deg, bnd_near, wind_near, nm_near, agree, bad_n])
	return {"deg": deg, "bnd": bnd_near, "wind": wind_near, "nm": nm_near, "agree": agree, "tris": tris, "bad_n": bad_n, "bnd_pts": bnd_pts, "V": V}


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await process_frame
	var o = main.get_node("Player").call("get_organs")
	var meta: Dictionary = o.get("meta")
	var oc: Array = (meta.get("uterus_cavity", {}) as Dictionary).get("os_center", [0, 0, 0])
	var osc := Vector3(float(oc[0]), float(oc[1]), float(oc[2]))
	_ok(str((meta.get("uterus_cavity", {}) as Dictionary).get("cervix_rezip", "")) == "gb44", "organ pack carries the gb44 cervix repair")
	var ut: Array = o.call("viscera_meshes", "uterus")
	var cav: Array = o.call("viscera_meshes", "uterus_cavity")
	var vag: Array = o.call("viscera_meshes", "vagina")
	_ok(ut.size() >= 1 and cav.size() == 1 and vag.size() >= 1, "uterus / cavity / vagina meshes present")
	var vag_keys := {}
	for mi in vag:
		var r := _analyse(mi, osc, "vagina " + str(mi.name))
		_ok(r["agree"] == 0, "vagina %s faces follow the Godot front convention" % mi.name)
		for p in r["V"]:
			vag_keys[_key(p)] = true
	for pair in [[ut[0], "uterus"], [cav[0], "cavity"]]:
		var r := _analyse(pair[0], osc, pair[1])
		_ok(r["wind"] == 0, "[%s] consistent winding around the cervix (%d bad edges)" % [pair[1], r["wind"]])
		_ok(r["nm"] == 0, "[%s] no non-manifold edge at the cervix (%d)" % [pair[1], r["nm"]])
		_ok(r["deg"] == 0, "[%s] no degenerate triangles (%d)" % [pair[1], r["deg"]])
		_ok(r["bnd"] == 12, "[%s] only the 12-edge vaginal junction stays open at the cervix (%d boundary edges)" % [pair[1], r["bnd"]])
		var seam_ok := 0
		for p in r["bnd_pts"]:
			if vag_keys.has(_key(p)):
				seam_ok += 1
		_ok(seam_ok == r["bnd_pts"].size() and seam_ok > 0, "[%s] cervical ring sits exactly on the vagina boundary (%d / %d)" % [pair[1], seam_ok, r["bnd_pts"].size()])
		_ok(float(r["agree"]) < 0.02 * float(r["tris"]), "[%s] faces follow the Godot front convention (%d / %d agree with normals)" % [pair[1], r["agree"], r["tris"]])
		_ok(r["bad_n"] == 0, "[%s] normals finite and unit length" % pair[1])
	print("v0488_cervix_mesh_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
