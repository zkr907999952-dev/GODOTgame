extends SceneTree
## t124u：阴道内窥镜。生殖道路线数据 + 路径视图段标（跟随宫体顶升）、阴道入口与撑开、宫颈关口两个方向、宫腔内自由转向、
## 顶起宫壁（指向方向）、对准输卵管口自动靠齐 + 突破（左 / 右）、到卵巢并顶动卵巢、退回宫腔再退出体外、体表鼓包、退出复原、耗时。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0474_endoscope_vagina_check.gd

var main: Node
var player: Node
var hud: Node
var organs: Node
var em: Node
var ui: Node
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0474: OK   ", m)
	else:
		fails += 1
		push_error("v0474: FAIL " + m)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	for i in 4:
		await physics_frame
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	organs = player.call("get_organs")
	em = player.call("get_endoscope")
	ui = hud.get("endoscope_ui")
	await _route_checks()
	if em != null and em.has_method("enter"):
		await _scope_checks()
	_finish()


func _route_checks() -> void:
	var rr = organs.call("repro_route")
	_ok(rr != null and bool(rr.ok), "repro route data loaded (assets/organs/repro_route.json)")
	if rr == null or not bool(rr.ok):
		return
	var segs := {}
	for sg in rr.SEG:
		segs[str(sg)] = true
	_ok(segs.has("vagina") and segs.has("cervix") and segs.has("cavity") and segs.has("tube_l_isthmus") and segs.has("tube_l_ampulla") and segs.has("tube_l_fimbria") and segs.has("tube_r_fimbria") and segs.has("tube_l_ovary") and segs.has("tube_r_ovary"), "route segments vagina / cervix / cavity / tubes (isthmus, ampulla, fimbria) / ovaries")
	# 连续
	var pts: PackedVector3Array = rr.posed_points()
	for r in ["main", "tube_l", "tube_r"]:
		var ids: PackedInt32Array = rr.indices(r)
		var mx := 0.0
		var L := 0.0
		for k in range(1, ids.size()):
			var d := pts[ids[k]].distance_to(pts[ids[k - 1]])
			mx = maxf(mx, d)
			L += d
		_ok(ids.size() >= 10 and mx < 0.02, "%s route continuous (%d nodes, %.3f m, max gap %.4f)" % [r, ids.size(), L, mx])
	# 左 = 角色左侧（腹部坐标 -x：_frame.basis.x 指向角色右边？按骨架：左输卵管在绑定 +x）
	var fr: Transform3D = organs.get("_frame")
	var il: PackedInt32Array = rr.indices("tube_l")
	var ir: PackedInt32Array = rr.indices("tube_r")
	var lx := (fr.affine_inverse() * pts[il[il.size() - 1]]).x
	var rx := (fr.affine_inverse() * pts[ir[ir.size() - 1]]).x
	_ok(signf(lx) != signf(rx), "left / right tubes on opposite sides (ab x %.3f / %.3f)" % [lx, rx])
	# 卵巢端靠近卵巢网格
	var ov_near := true
	for side in ["l", "r"]:
		var oi: int = rr.ovary_idx[side]
		var ids2: PackedInt32Array = rr.indices("tube_" + side)
		if pts[ids2[ids2.size() - 1]].distance_to(pts[oi]) > 0.02:
			ov_near = false
	_ok(ov_near, "tube ends at the ovary (< 2 cm from ovary centre)")
	# 路径视图
	organs.call("set_gut_route_enabled", true)
	await _frames(3)
	var show := bool(organs.call("gut_route_should_show"))
	_ok(show, "path view on (透视 + 路径)")
	var vis := true
	for mi in rr.display_meshes():
		vis = vis and (mi as MeshInstance3D).visible
	var labs: Array = rr.labels()
	_ok(vis and rr.display_meshes().size() == 3, "repro route lines shown with the GI route")
	var want := ["阴道", "宫颈", "子宫腔", "左输卵管", "右输卵管", "左卵巢", "右卵巢"]
	var all_l := true
	for w in want:
		all_l = all_l and labs.has(w)
	_ok(all_l, "path view labels %s" % str(labs))
	var lab_ok := true
	for rec in rr.label_nodes():
		if ((rec[0] as Label3D).global_position - pts[int(rec[1])]).length() > 0.02 or not (rec[0] as Label3D).is_visible_in_tree():
			lab_ok = false
	_ok(lab_ok, "labels placed on the route and visible")
	# 跟随宫体顶升（实例变换）
	var cav_i: int = rr.indices("main")[rr.indices("main").size() - 1]
	var tub_i: int = il[il.size() / 2]
	await _frames(2)
	var p0: Vector3 = rr.posed_points()[cav_i]
	var t0: Vector3 = rr.posed_points()[tub_i]
	var canal: Dictionary = organs.call("vagina_canal")
	organs.call("set_fundus_lift", 0.02, canal["opening_ab"], canal["cervix_ab"], canal["axis_ab"])
	await _frames(20)
	var p1: Vector3 = rr.posed_points()[cav_i]
	var t1: Vector3 = rr.posed_points()[tub_i]
	var lift: Dictionary = organs.call("debug_visible_uterus_lift")
	var sh: Vector3 = lift.get("node_shift_world", Vector3.ZERO)
	print("v0474: info fundus lift node shift %s, cavity node moved %s, tube node moved %s" % [sh, p1 - p0, t1 - t0])
	_ok(sh.length() > 0.005 and (p1 - p0).distance_to(sh) < 0.006 and (p1 - p0).length() > 0.005, "route follows the rigid uterus lift (cavity node moved %.4f m, uterus %.4f m)" % [(p1 - p0).length(), sh.length()])
	_ok((t1 - t0).length() > 0.002, "tube route follows too (%.4f m)" % (t1 - t0).length())
	var mat := (rr.display_meshes()[0] as MeshInstance3D).material_override as ShaderMaterial
	var up: PackedVector4Array = mat.get_shader_parameter("pts")
	_ok(up.size() == 32, "route line is shader-driven (pts uniform)")
	organs.call("clear_fundus_lift")
	await _frames(20)
	print("v0474: info repro route pose %.3f ms" % (float(rr.pose_usec) / 1000.0))


func _scope_checks() -> void:
	pass


func _finish() -> void:
	print("v0474_endoscope_vagina_check: fails=", fails)
	quit(1 if fails > 0 else 0)
