extends SceneTree
## t170u：阴道内窥镜撑开时宫颈口 os 环（阴道 / 宫体外壁 / 宫腔共用的 12 边环）不裂、阴道不翻面。
## 原因：cervix_canal_offset 只作用阴道（静态裂 2.5 mm）；内窥镜时阴道扩张 + 杆净空 + 通道弯曲把阴道 os 环再推开 ~6 mm。
## 修法：宫体 / 宫腔也吃 cervix_canal；阴道内窥镜开着（OrganRig.set_scope_vag_on）时宫颈口附近（scope_os_w）这三项淡出、改吃插入管折线。
##   godot --headless --path . -s res://scripts/tests/v0532_cervix_os_seam_check.gd
var fails := 0
func _ok(c: bool, m: String) -> void:
	if c:
		print("v0532: OK   ", m)
	else:
		fails += 1
		push_error("v0532: FAIL " + m)
const SC := preload("res://scripts/tests/scope_clearance.gd")
func _initialize() -> void:
	call_deferred("_run")
func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _bpairs(organs, mi_a, mi_b, cx) -> Array:
	var ra: PackedVector3Array = organs.call("_posed_organ_world_step", mi_a, true, 1)
	var rb: PackedVector3Array = organs.call("_posed_organ_world_step", mi_b, true, 1)
	var idx := SC._indices(mi_a)
	var cnt := {}
	for t in range(0, idx.size() - 2, 3):
		for e in 3:
			var a := idx[t + e]
			var b := idx[t + (e + 1) % 3]
			var key := Vector2i(mini(a, b), maxi(a, b))
			cnt[key] = int(cnt.get(key, 0)) + 1
	var verts := {}
	for k in cnt:
		if cnt[k] == 1:
			for v in [k.x, k.y]:
				if ra[v].distance_to(cx) < 0.02:
					verts[v] = true
	var out := []
	for v in verts:
		var best := -1
		var bd := 1e9
		for j in rb.size():
			var d := ra[v].distance_to(rb[j])
			if d < bd:
				bd = d
				best = j
		if bd < 0.001:
			out.append([v, best, bd])
	return out

func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	var player = main.get_node("Player")
	var em = player.call("get_endoscope")
	var organs = player.call("get_organs")
	var gaps0 := []
	_ok(bool(em.call("enter", "vagina")), "endoscope enters vagina")
	await _frames(4)
	var p = em.get("path")
	var canal: Dictionary = organs.call("vagina_canal")
	var cx: Vector3 = canal["cervix_world"]
	var gs := -1.0
	for gg in p.gates:
		if str(gg["id"]) == "cervix":
			gs = float(gg["s"])
	var vag: Array = organs.call("viscera_meshes", "vagina")
	var ut: Array = organs.call("viscera_meshes", "uterus")
	var cav: Array = organs.call("viscera_meshes", "uterus_cavity")
	print("meshes vag %d ut %d cav %d  entry %.3f gate %.3f" % [vag.size(), ut.size(), cav.size(), p.entry_s, gs])
	var pairs := {}
	for u in ut + cav:
		for v in vag:
			var pr := _bpairs(organs, u, v, cx)
			if pr.size() > 0:
				pairs[[u, v]] = pr
				pass
	_ok(pairs.size() >= 2, "os ring vertex pairs found (%d)" % pairs.size())
	for dd in [-0.055, -0.03, -0.015, -0.006, -0.002, 0.004, 0.01, 0.02, 0.04]:
		em.call("set_depth_now", gs + dd)
		await _frames(8)
		if dd == -0.055:
			_ok(organs.get("_scope_vag_on") == true, "scope_vag flag on while inserted")
		for kp in pairs:
			var da := SC.deformed_world(organs, kp[0])
			var db := SC.deformed_world(organs, kp[1])
			var mx := 0.0
			for e in pairs[kp]:
				mx = maxf(mx, (da[e[0]] as Vector3).distance_to(db[e[1]]))
			_ok(mx < 0.0005, "s-gate %+.3f os ring gap %s|%s = %.2f mm < 0.5" % [dd, kp[0].name, kp[1].name, mx * 1000.0])
		for m in vag + ut:
			var h: Dictionary = SC.tri_health(organs, m, cx, 0.025)
			_ok(int(h["flipped"]) == 0 and int(h["degenerate"]) == 0, "s-gate %+.3f %s near cervix: flipped %d degenerate %d" % [dd, m.name, h["flipped"], h["degenerate"]])
	em.call("_shutdown")
	await _frames(8)
	_ok(not organs.get("_scope_vag_on") == true, "scope_vag flag off after exit")
	print("v0532 fails=%d" % fails)
	quit(1 if fails > 0 else 0)
