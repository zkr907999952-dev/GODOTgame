extends "res://scripts/tests/v0447_check.gd"
## 0.4.53 扯出小肠的接缝：体内断端整管径（硬边隐藏）、扯直后正好接到体外肠段端口（无空隙、同管径）、
## 体外肠段 = 体内被扯出的那段（CUSTOM0.x / 蠕动 / 高亮用同一 along），路线穿过体外段，放回后全部复原。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0451_check.gd


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	if not await _enter_bed():
		print("v0451_check: fails=", fails)
		quit(1)
		return
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	await _check_seam()
	print("v0451_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_seam() -> void:
	var rig: Node = _organ_rig()
	await _open_wound()
	rig.call("set_xray_enabled", true)
	rig.call("set_gut_route_enabled", true)
	await _frames(3)
	_ok(bool(s.call("debug_begin_si_along", 0.45, 0.05)), "SI pull begun")
	var g: Dictionary = s.get("_gut_pulls")[0]
	var rope: Node = g["rope"]
	for fed in [0.10, 0.18, 0.26, 0.32]:
		rope.set("fed_len", fed)
		for _i in 6:
			s.call("_update_guts", 1.0 / 60.0)
	await _frames(2)
	s.call("_update_guts", 1.0 / 60.0)
	var iv: Vector2 = g["hide_iv"]
	var st: Dictionary = rig.call("gut_pull_state")
	_ok(not st.is_empty() and float(st["strength"]) > 0.99, "fully straightened after 32 cm")
	_ok(absf(float(st.get("lo", -9.0)) - iv.x) < 1e-5 and absf(float(st.get("hi", -9.0)) - iv.y) < 1e-5, "straightened stump starts exactly at the hidden boundary (no tapered fade band)")
	var mat := _si_mat()
	var eat: PackedVector4Array = mat.get_shader_parameter("gut_eat") if mat else PackedVector4Array()
	_ok(eat.size() > 0 and eat[0].w > 0.0 and eat[0].w <= 0.006, "SI hide window has a hard edge (fade %.4f along)" % (eat[0].w if eat.size() > 0 else -1.0))
	# 接缝：体内断端（扯直后 = 锚点外伸 GUT_SEAM_OVERLAP）与体外肠段端点
	var pts: PackedVector3Array = rope.call("points")
	var am: Vector3 = st["a_m"]
	var ap: Vector3 = st["a_p"]
	var gap_m := minf(am.distance_to(pts[0]), am.distance_to(pts[pts.size() - 1]))
	var gap_p := minf(ap.distance_to(pts[0]), ap.distance_to(pts[pts.size() - 1]))
	_ok(gap_m <= 0.0045 and gap_p <= 0.0045, "in-body stumps meet the hanging loop ends (%.1f / %.1f mm)" % [gap_m * 1000.0, gap_p * 1000.0])
	# 同管径
	var gr = rig.call("gut_route")
	var sm: Dictionary = gr.call("sample_along", "small_intestine", iv.x, false)
	var r_in := float(sm.get("radius", 0.0095))
	var r_rope := float(rope.call("radius_at", 0)) / (1.0 + 0.25) * 1.25
	var rr := float(rope.get("radius")) * 1.25 * 0.94
	_ok(absf(rr - r_in) / r_in < 0.15, "hanging loop end has the gut's diameter (rope %.1f mm vs gut %.1f mm)" % [rr * 1000.0, r_in * 1000.0])
	# 体外肠段 = 体内对应肠段：CUSTOM0.x 覆盖隐藏区间
	var mi := rope as MeshInstance3D
	var arr: Array = _gut_surface_arrays(rope.get("_tube")) if mi.mesh and mi.mesh.get_surface_count() > 0 else []
	var lo_c := 9.0
	var hi_c := -9.0
	if not arr.is_empty():
		var cust = arr[Mesh.ARRAY_CUSTOM0]
		if cust is PackedFloat32Array:
			for i in range(0, (cust as PackedFloat32Array).size(), 4):
				lo_c = minf(lo_c, cust[i])
				hi_c = maxf(hi_c, cust[i])
		elif cust is PackedByteArray:
			var fa := (cust as PackedByteArray).to_float32_array()
			for i in range(0, fa.size(), 4):
				lo_c = minf(lo_c, fa[i])
				hi_c = maxf(hi_c, fa[i])
	_ok(absf(lo_c - iv.x) < 0.003 and absf(hi_c - iv.y) < 0.003, "hanging loop carries the pulled-out segment's along (%.3f..%.3f vs hidden %.3f..%.3f)" % [lo_c, hi_c, iv.x, iv.y])
	var segs = rig.call("gut_segments")
	if segs != null and segs.ok:
		var mid := (iv.x + iv.y) * 0.5
		var id_mid: int = segs.id_at_along("small_intestine", mid)
		_ok(id_mid >= 0, "hanging loop maps onto a named in-body segment (%s)" % (segs.record(id_mid).get("name", "?") if id_mid >= 0 else "none"))
	# 路线穿过体外段
	_ok(bool(rope.get("route_show")) and int(gr.call("hanging_count")) == 1, "route runs through the hanging loop")
	# 放回
	rope.call("start_retract", 0.4)
	for _i in 120:
		s.call("_update_guts", 1.0 / 30.0)
	_ok(rig.call("gut_pull_state").is_empty(), "put-back clears the straightening")
	var eat2: PackedVector4Array = mat.get_shader_parameter("gut_eat") if mat else PackedVector4Array()
	var any := false
	for w in eat2:
		any = any or w.z > 0.0
	_ok(not any, "put-back shows the whole small intestine again")
	_ok((s.get("_gut_pulls") as Array).is_empty(), "rope removed after put-back")
