extends "res://scripts/tests/v0402_check.gd"
## 0.4.60（GB-32.2）：小肠模式真实/经典切换。默认真实；切经典只换一次小肠网格 + 路线拼接；两种模式都有路线；切回真实还原。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0460_check.gd


func _si_mesh(org: Node) -> MeshInstance3D:
	var arr: Array = org.call("viscera_meshes", "small_intestine")
	return arr[0] if not arr.is_empty() else null


func _route_si_len(org: Node) -> float:
	var gr = org.call("gut_route")
	if gr == null or not bool(gr.get("ok")):
		return -1.0
	var acc := 0.0
	var prev := Vector3.INF
	var P: PackedVector3Array = gr.get("P")
	var K: PackedStringArray = gr.get("K")
	for i in P.size():
		if str(K[i]) != "small_intestine":
			continue
		if prev != Vector3.INF:
			acc += P[i].distance_to(prev)
		prev = P[i]
	return acc


func _route_has_seg(org: Node, seg: String) -> bool:
	var gr = org.call("gut_route")
	if gr == null or not bool(gr.get("ok")):
		return false
	var SEG: PackedStringArray = gr.get("SEG")
	for s in SEG:
		if str(s) == seg:
			return true
	return false


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	_ok(org != null and bool(org.get("ready_ok")), "organ rig ready")
	await _frames(4)  # deferred _apply_saved_si_mode
	_ok(str(org.call("get_si_mode")) == "realistic", "default si_mode is realistic")
	var mi := _si_mesh(org)
	_ok(mi != null and mi.mesh != null, "realistic SI mesh present")
	var real_mesh: Mesh = mi.mesh
	var real_vc := real_mesh.get_surface_count() > 0
	_ok(real_vc, "realistic SI has surface")
	var real_verts := (real_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var real_si_len := _route_si_len(org)
	_ok(real_si_len > 1.0, "realistic SI route length > 1m (got %.3f)" % real_si_len)
	_ok(_route_has_seg(org, "duodenum_bulb") or _route_has_seg(org, "jejunum"), "realistic route has SI segments")

	# HUD option exists
	var br: Button = hud.find_child("SiModeRealistic", true, false) as Button
	var bc: Button = hud.find_child("SiModeClassic", true, false) as Button
	_ok(br != null and bc != null and str(br.text).find("真实") >= 0 and str(bc.text).find("经典") >= 0, "HUD SiMode 真实/经典 buttons")

	# GameSettings default
	var gs: Node = main.get_node_or_null("GameSettings")
	_ok(gs != null and str(gs.get("si_mode")) == "realistic", "GameSettings si_mode default realistic")

	# Switch to classic
	org.call("set_si_mode", "classic", true)
	await _frames(3)
	_ok(str(org.call("get_si_mode")) == "classic", "si_mode classic after set")
	mi = _si_mesh(org)
	_ok(mi != null and mi.mesh != null and mi.mesh != real_mesh, "classic swaps SI mesh once")
	var classic_verts := (mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	_ok(classic_verts == 9878, "classic SI verts 9878 (got %d)" % classic_verts)
	var classic_si_len := _route_si_len(org)
	_ok(classic_si_len > 1.5, "classic SI route length ~1.72m (got %.3f)" % classic_si_len)
	_ok(not _route_has_seg(org, "duodenum_bulb"), "classic route has no duodenum (0.4.45)")
	_ok(_route_has_seg(org, "jejunum") and _route_has_seg(org, "ileum"), "classic route has jejunum/ileum")
	_ok(_route_has_seg(org, "ascending") or _route_has_seg(org, "anus"), "colon route still present in classic mode")
	# gut_segments rebuild
	var gs2 = org.call("gut_segments")
	_ok(gs2 != null and bool(gs2.get("ok")), "gut_segments rebuild after classic switch")

	# Switch back to realistic
	org.call("set_si_mode", "realistic", true)
	await _frames(3)
	_ok(str(org.call("get_si_mode")) == "realistic", "back to realistic")
	mi = _si_mesh(org)
	_ok(mi != null and mi.mesh == real_mesh, "realistic mesh restored")
	_ok(absf(_route_si_len(org) - real_si_len) < 0.05, "realistic route length restored")
	_ok(_route_has_seg(org, "duodenum_bulb"), "duodenum back after realistic")

	# Idempotent
	var mesh_before = mi.mesh
	org.call("set_si_mode", "realistic", false)
	await _frames(1)
	_ok(_si_mesh(org).mesh == mesh_before, "idempotent set_si_mode keeps same mesh")

	# Assets exist
	_ok(FileAccess.file_exists("res://assets/organs/si_classic.bin"), "si_classic.bin present")
	_ok(FileAccess.file_exists("res://assets/organs/gut_route_si_classic.json"), "gut_route_si_classic.json present")

	print("v0460_check: fails=", fails)
	quit(1 if fails > 0 else 0)
