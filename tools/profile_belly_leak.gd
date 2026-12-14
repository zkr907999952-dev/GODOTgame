extends "res://scripts/tests/v0542_belly_puncture_spray_check.gd"
## 腹部破腹喷水性能剖析（无头）：timeout 300 godot --headless --fixed-fps 60 --path . -s res://tools/profile_belly_leak.gd
var T := {}
var N := {}

func _t(name: String, t0: int) -> void:
	T[name] = int(T.get(name, 0)) + (Time.get_ticks_usec() - t0)
	N[name] = int(N.get(name, 0)) + 1

func _dump(title: String, frames: int) -> void:
	print("== ", title, " (", frames, " frames) ==")
	var keys := T.keys()
	keys.sort_custom(func(a, b): return int(T[a]) > int(T[b]))
	for k in keys:
		print("  %-28s %8.3f ms/frame  (calls %d)" % [k, float(T[k]) / 1000.0 / float(frames), int(N[k])])
	T.clear()
	N.clear()

func _manual(org: Node, frames: int, dt: float) -> void:
	var gp = org.call("gut_physics")
	for i in frames:
		var t := Time.get_ticks_usec()
		var t0 := t
		gp.step(dt); _t("gp.step", t)
		t = Time.get_ticks_usec()
		org.call("_step_gut_physics", dt); _t("_step_gut_physics(total)", t)
		t = Time.get_ticks_usec()
		org.call("_step_belly_leak", dt); _t("_step_belly_leak", t)
		t = Time.get_ticks_usec()
		org.call("_update_frame"); _t("_update_frame", t)
		t = Time.get_ticks_usec()
		org.call("_step_belly", dt); _t("_step_belly", t)
		t = Time.get_ticks_usec()
		org.call("_sync_belly_leak_fx"); _t("_sync_belly_leak_fx", t)
		t = Time.get_ticks_usec()
		org.call("_step_belly_hernia", dt); _t("_step_belly_hernia", t)
		t = Time.get_ticks_usec()
		org.call("_push_gut_press_windows"); _t("_push_gut_press_windows", t)
		t = Time.get_ticks_usec()
		org.call("_tick_dilate_recoil", dt); _t("_tick_dilate_recoil", t)
		t = Time.get_ticks_usec()
		org.call("_tick_anus", dt); _t("_tick_anus", t)
		t = Time.get_ticks_usec()
		org.call("sync_cervix_canal"); _t("sync_cervix_canal", t)
		t = Time.get_ticks_usec()
		org.call("_step_drag", dt); _t("_step_drag", t)
		t = Time.get_ticks_usec()
		org.call("_step_tools", dt); _t("_step_tools", t)
		t = Time.get_ticks_usec()
		org.call("_step_navel", dt); _t("_step_navel", t)
		t = Time.get_ticks_usec()
		org.call("_sync_gut_balloons"); _t("_sync_gut_balloons", t)
		t = Time.get_ticks_usec()
		org.call("_update_fx"); _t("_update_fx", t)
		t = Time.get_ticks_usec()
		org.call("_update_props"); _t("_update_props", t)
		t = Time.get_ticks_usec()
		org.call("_tick_gut_route"); _t("_tick_gut_route", t)
		t = Time.get_ticks_usec()
		org.call("_refresh_gut_damage_visuals"); _t("_refresh_gut_damage_visuals", t)
		t = Time.get_ticks_usec()
		org.call("_update_skin_bullet_marks"); _t("_update_skin_bullet_marks", t)
		t = Time.get_ticks_usec()
		org.call("_push_uniforms"); _t("_push_uniforms", t)
		t = Time.get_ticks_usec()
		org.call("_apply_organ_visibility"); _t("_apply_organ_visibility", t)
		_t("ALL(sum)", t0)

func _real(org: Node, frames: int) -> void:
	var tot := 0
	var mx := 0
	var ls := 0
	var arr: Array = []
	for i in frames:
		var t0 := Time.get_ticks_usec()
		await process_frame
		var d := Time.get_ticks_usec() - t0
		arr.append(d)
		tot += d
		mx = maxi(mx, d)
		ls += int(org.get("last_step_usec"))
	arr.sort()
	print("  real frames: avg %.2f ms  p95 %.2f ms  max %.2f ms  org.step avg %.3f ms" % [tot / 1000.0 / frames, arr[int(frames * 0.95)] / 1000.0, mx / 1000.0, ls / 1000.0 / frames])


func _hitprof(org: Node) -> void:
	_fresh(org, 4000.0)
	_perforate_one(org)
	var ab: Transform3D = org.call("abdomen_frame")
	var o: Vector3 = ab.origin + ab.basis.z.normalized() * 0.55
	var d: Vector3 = (ab.origin - o).normalized()
	for rep in 3:
		var t := Time.get_ticks_usec()
		var q: Dictionary = org.call("ballistic_query", o, d, PISTOL)
		print("  [hit rep %d] ballistic_query %.2f ms" % [rep, (Time.get_ticks_usec() - t) / 1000.0])
		t = Time.get_ticks_usec()
		var sm = org.get("skin_meshes")
		var mi = sm[0]
		var P: PackedVector3Array = org.call("_skin_posed_visible", mi)
		print("             _skin_posed_visible(skin[0], %d verts) %.2f ms  (skin meshes %d)" % [P.size(), (Time.get_ticks_usec() - t) / 1000.0, sm.size()])
		t = Time.get_ticks_usec()
		org.call("skin_locate", o, d, o + d * 0.3, 0.12, true)
		print("             skin_locate(ray) %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
		t = Time.get_ticks_usec()
		org.call("apply_ballistic_hit", o, d, PISTOL, q)
		print("             apply_ballistic_hit total %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
		await process_frame


func _hitprof2(org: Node) -> void:
	var sm = org.get("skin_meshes")
	for rep in 2:
		for mi in sm:
			var t := Time.get_ticks_usec()
			var p: PackedVector3Array = org.call("_posed_organ_world", mi)
			var t1 := Time.get_ticks_usec() - t
			t = Time.get_ticks_usec()
			var q: PackedVector3Array = org.call("belly_skin_displace_world", p)
			var t2 := Time.get_ticks_usec() - t
			t = Time.get_ticks_usec()
			var idx: PackedInt32Array = org.call("_skin_tris", mi)
			var t3 := Time.get_ticks_usec() - t
			t = Time.get_ticks_usec()
			var ab: Transform3D = org.call("abdomen_frame")
			var o: Vector3 = ab.origin + ab.basis.z.normalized() * 0.55
			var d: Vector3 = (ab.origin - o).normalized()
			var hits := 0
			for k in range(0, idx.size() - 2, 3):
				var h: Vector3 = OrganRigScript._t204_tri_hit(o, d, q[idx[k]], q[idx[k + 1]], q[idx[k + 2]])
				if h.x < INF: hits += 1
			var t4 := Time.get_ticks_usec() - t
			var me := 0.0
			var cnt := 0
			var big := 0
			for k in range(0, idx.size() - 2, 3):
				var e := maxf(q[idx[k]].distance_to(q[idx[k + 1]]), maxf(q[idx[k + 1]].distance_to(q[idx[k + 2]]), q[idx[k]].distance_to(q[idx[k + 2]])))
				me = maxf(me, e)
				if e > 0.05: big += 1
			print("  skin %s verts %d tris %d: posed %.2f ms, displace %.2f ms, _skin_tris %.2f ms, ray loop %.2f ms (hits %d); max edge %.3f m, edges>5cm: %d" % [mi.name, p.size(), idx.size() / 3, t1 / 1000.0, t2 / 1000.0, t3 / 1000.0, t4 / 1000.0, hits, me, big])


func _firsthit(org: Node) -> void:
	var gp = org.call("gut_physics")
	gp.reset()
	org.call("clear_belly_leaks")
	_fill(org, 4000.0)
	org.call("belly_snap")
	await _frames(5)
	var ab: Transform3D = org.call("abdomen_frame")
	var o: Vector3 = ab.origin + ab.basis.z.normalized() * 0.55
	var d: Vector3 = (ab.origin - o).normalized()
	var q: Dictionary = org.call("ballistic_query", o, d, PISTOL)
	var t := Time.get_ticks_usec()
	org.call("skin_locate", o, d, o + d * 0.3, 0.12, true)
	print("  FIRST skin_locate %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	org.call("skin_locate", o, d, o + d * 0.3, 0.12, true)
	print("  2nd   skin_locate %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	var surg: Node = player.call("get_surgery")
	var r = surg.call("apply_bullet_hit", q, PISTOL)
	print("  surgery.apply_bullet_hit %.2f ms -> %s" % [(Time.get_ticks_usec() - t) / 1000.0, r])
	t = Time.get_ticks_usec()
	org.call("_refresh_gut_damage_visuals")
	print("  _refresh_gut_damage_visuals %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	org.call("apply_ballistic_hit", o, d, PISTOL, q)
	print("  FIRST apply_ballistic_hit(full) %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	org.call("_step_belly_leak", 0.016)
	org.call("_sync_belly_leak_fx")
	print("  FIRST leak step+fx (ensure_nodes) %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	org.call("_step_belly_leak", 0.016)
	org.call("_sync_belly_leak_fx")
	print("  2nd   leak step+fx %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
	for i in 6:
		t = Time.get_ticks_usec()
		await process_frame
		print("  frame+%d %.2f ms" % [i, (Time.get_ticks_usec() - t) / 1000.0])


func _hudleak(org: Node) -> void:
	_fresh(org, 4000.0)
	_perforate_one(org)
	hud.call("_on_gut_seg_toggled", true)
	await _frames(10)
	print("-- C: gut segment panel OPEN + leak")
	_gut_shot(org, PISTOL)
	_wall_shot(org, PISTOL, 1)
	var arr: Array = []
	for i in 150:
		var t0 := Time.get_ticks_usec()
		await process_frame
		arr.append(Time.get_ticks_usec() - t0)
	var tot := 0
	var mx := 0
	for v in arr:
		tot += v
		mx = maxi(mx, v)
	arr.sort()
	print("  panel-open real frames: avg %.2f ms p95 %.2f ms max %.2f ms  (dirty left %d)" % [tot / 1000.0 / 150.0, arr[142] / 1000.0, mx / 1000.0, (hud.get("_gut_seg_dirty") as Dictionary).size()])
	hud.call("_on_gut_seg_toggled", false)

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	OrganRigScript.belly_test_ratio = 0.0
	var org: Node = player.call("get_organs")
	var dt := 1.0 / 60.0
	print("organ_meshes ", (org.get("organ_meshes") as Array).size(), " _all_mats ", (org.get("_all_mats") as Array).size(), " _organ_mats ", (org.get("_organ_mats") as Array).size())
	await _firsthit(org)
	# A：腹部膨胀 4000 ml，无孔
	_fresh(org, 4000.0)
	await _frames(30)
	print("-- A: inflated 4000, no leak (real)")
	await _real(org, 120)
	_manual(org, 120, dt)
	_dump("A manual idle", 120)
	# B：开枪（经肠）
	var th := Time.get_ticks_usec()
	_gut_shot(org, PISTOL)
	print("  hit #1 (gut shot) cost: %.2f ms" % ((Time.get_ticks_usec() - th) / 1000.0))
	th = Time.get_ticks_usec()
	_wall_shot(org, PISTOL, 1)
	print("  hit #2 (wall shot) cost: %.2f ms" % ((Time.get_ticks_usec() - th) / 1000.0))
	_wall_shot(org, PISTOL, 2)
	print("-- B: leak active (real frames, first 30 + steady)")
	var hit := []
	for i in 40:
		var t0 := Time.get_ticks_usec()
		await process_frame
		hit.append(Time.get_ticks_usec() - t0)
	var mxh := 0
	for h in hit: mxh = maxi(mxh, h)
	print("  first 40 frames after hit: max %.2f ms, first 5: " % (mxh / 1000.0), hit.slice(0, 5))
	await _real(org, 120)
	print("  total now ", _total(org), " rate ", _st(org)["rate"])
	_manual(org, 120, dt)
	_dump("B manual leak active", 120)
	print("  total now ", _total(org), " rate ", _st(org)["rate"], " revision ", (org.call("gut_segments")).revision)
	await _hitprof(org)
	_hitprof2(org)
	await _hudleak(org)
	(org.call("gut_physics")).reset()
	org.call("clear_belly_leaks")
	quit(0)
