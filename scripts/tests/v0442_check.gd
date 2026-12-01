extends "res://scripts/tests/v0411_check.gd"
## 0.4.28：手术切口在「进入阴道交互 → 选钢球 → 插入撑开外口」后不被还原；
## 断面图体表拷贝用完整（未切开）腹壁网格，主视图仍显示带切口的网格。
##   godot --headless --path . -s res://scripts/tests/v0442_check.gd


var _baseline_front := -1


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
		print("v0442_check: fails=", fails)
		quit(1)
		return
	s = player.call("get_surgery")
	if s.get("_dress") == null:
		s.call("_find_meshes")
	var d0: MeshInstance3D = s.get("_dress")
	_baseline_front = _front_wall_segments(d0.mesh) if d0 else -1
	print("V0442 baseline (no surgery) front-wall segments=%d" % _baseline_front)
	s.call("enter_surgery")
	s.call("set_tool", "scalpel")
	await _frames(4)
	await _check_wound_survives_ball()
	await _check_restore_clears()
	print("v0442_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _tri_count(m: Mesh) -> int:
	if m == null or m.get_surface_count() < 1:
		return 0
	var n := 0
	for si in m.get_surface_count():
		var a := m.surface_get_arrays(si)
		var idx = a[Mesh.ARRAY_INDEX]
		n += (idx as PackedInt32Array).size() / 3 if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return n


## Dress 上落在腹部切口带内（肚脐附近前腹）的三角数：切开后必须为 0（腹部由手术网格接管）。
func _abdomen_tris_on(m: Mesh) -> int:
	if m == null or m.get_surface_count() < 1:
		return 0
	var nav: Vector3 = s.get("_navel_rest")
	var a := m.surface_get_arrays(0)
	var P: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var I: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var n := 0
	for f in I.size() / 3:
		var c := (P[I[f * 3]] + P[I[f * 3 + 1]] + P[I[f * 3 + 2]]) / 3.0
		var r := c - nav
		if absf(r.x) < 0.04 and r.y > -0.02 and r.y < 0.07 and r.z > -0.02:
			n += 1
	return n


func _state(tag: String) -> Dictionary:
	var dress: MeshInstance3D = s.get("_dress")
	var smi: MeshInstance3D = s.get("_surgical_mi")
	var org = player.call("get_organs") if player.has_method("get_organs") else null
	var vf = null
	if org == null:
		org = s.get("_organs")
	if org:
		vf = org.get("vulva")
	var d := {
		"dress_tris": _tri_count(dress.mesh) if dress else -1,
		"dress_abd_tris": _abdomen_tris_on(dress.mesh) if dress else -1,
		"dress_mesh": dress.mesh if dress else null,
		"surg_ok": smi != null and is_instance_valid(smi) and smi.visible and smi.mesh != null,
		"surg_tris": _tri_count(smi.mesh) if smi and is_instance_valid(smi) else -1,
		"cut_open": bool(s.get("cut_open")),
		"vf_dress_is_surg_dress": vf != null and vf.get("_dress_mi") == dress,
		"vf_intro": float(vf.get("_intro_mix")) if vf else -1.0,
		"dress_surfs": dress.mesh.get_surface_count() if dress and dress.mesh else -1,
		"orig_is_vf_body": vf != null and s.get("_dress_mesh_orig") == vf.get("_body_am"),
	}
	print("V0442 %s: %s" % [tag, str(d)])
	return d


func _check_wound_survives_ball() -> void:
	var baseline_open := _baseline_front
	await _open_wound()
	var a := _state("after cut")
	_ok(a["cut_open"] and a["surg_ok"], "surgery: wound open and surgical abdomen shown")
	_ok(int(a["dress_abd_tris"]) == 0, "surgery: the Dress no longer covers the abdomen (%d tris)" % int(a["dress_abd_tris"]))
	var vm: Node = player.call("get_vagina_mode")
	_ok(bool(vm.call("enter")), "enter vagina mode with an open wound")
	await _frames(4)
	var b := _state("after vagina enter")
	_ok(int(b["dress_abd_tris"]) == 0 and b["surg_ok"], "vagina mode: wound still open")
	vm.call("set_tool", "ball_rod")
	await _frames(8)
	await _phys(4)
	var c := _state("after ball select")
	_ok(int(c["dress_abd_tris"]) == 0 and c["surg_ok"], "ball selected: the Dress did not grow back over the wound (%d tris)" % int(c["dress_abd_tris"]))
	await _check_section_intact("ball selected", _baseline_front)
	var ctl: Node = vm.call("tool_controller")
	if ctl and ctl.has_method("debug_set_depth"):
		ctl.call("debug_set_depth", 0.05)
	await _frames(12)
	await _phys(4)
	var d := _state("after ball insert")
	_ok(int(d["dress_abd_tris"]) == 0 and d["surg_ok"], "ball inserted (introitus open): wound still open (%d tris)" % int(d["dress_abd_tris"]))
	_ok(int(d["surg_tris"]) == int(a["surg_tris"]), "the surgical wound surface is unchanged (%d vs %d)" % [int(d["surg_tris"]), int(a["surg_tris"])])
	await _check_section_intact("ball inserted", baseline_open)
	if ctl and ctl.has_method("debug_set_depth"):
		ctl.call("debug_set_depth", 0.0)
	await _frames(30)
	await _phys(4)
	var e := _state("after ball out")
	_ok(int(e["dress_abd_tris"]) == 0 and e["surg_ok"], "ball pulled back (introitus closing): wound still open")
	vm.call("exit")
	await _frames(4)
	s.call("enter_surgery")
	await _frames(4)
	var f := _state("back to surgery")
	_ok(int(f["dress_abd_tris"]) == 0 and int(f["surg_tris"]) == int(a["surg_tris"]), "back in surgery mode: same wound")


## 体表网格与旁正中矢状面（x = 11 mm，绑定空间）的交线中，落在前腹壁（肚脐上下 7 cm、身体前侧）的线段数。
## 完整腹壁 = 一条连续的体表轮廓；挖空的 Dress 在这里没有线段（由手术腹网接管）。
func _front_wall_segments(m: Mesh) -> int:
	if m == null or m.get_surface_count() < 1:
		return -1
	var nav: Vector3 = s.get("_navel_rest")
	var a := m.surface_get_arrays(0)
	var P: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var I: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var px := 0.0113
	var n := 0
	for f in I.size() / 3:
		var tri := [P[I[f * 3]], P[I[f * 3 + 1]], P[I[f * 3 + 2]]]
		var pts: Array = []
		for k in 3:
			var p0: Vector3 = tri[k]
			var p1: Vector3 = tri[(k + 1) % 3]
			var d0 := p0.x - px
			var d1 := p1.x - px
			if (d0 < 0.0) != (d1 < 0.0):
				pts.append(p0.lerp(p1, d0 / (d0 - d1)))
		if pts.size() != 2:
			continue
		var mid: Vector3 = ((pts[0] as Vector3) + (pts[1] as Vector3)) * 0.5
		if absf(mid.y - nav.y) < 0.07 and mid.z > nav.z - 0.05:
			n += 1
	return n


func _section_skin_copy(sec: Node, dress: MeshInstance3D) -> MeshInstance3D:
	for rec in (sec.get("_copies") as Array):
		if rec.get("src") == dress and str(rec.get("kind", "")) == "skin":
			return rec.get("copy")
	return null


func _check_section_intact(tag: String, baseline_open: int) -> void:
	var vm: Node = player.call("get_vagina_mode")
	var sec: Node = vm.call("cross_section") if vm else null
	_ok(sec != null, "%s: cross section exists" % tag)
	if sec == null:
		return
	sec.call("set_visible_on", true)
	if sec.has_method("set_view_mode"):
		sec.call("set_view_mode", "long")
	await _frames(4)
	var dress: MeshInstance3D = s.get("_dress")
	var cp := _section_skin_copy(sec, dress)
	_ok(cp != null, "%s: section has a Dress skin copy" % tag)
	if cp == null:
		return
	var intact = dress.get_meta("section_intact_mesh") if dress.has_meta("section_intact_mesh") else null
	var main_open := _front_wall_segments(dress.mesh)
	var sec_open := _front_wall_segments(cp.mesh)
	var sec_abd := _abdomen_tris_on(cp.mesh)
	print("V0442 %s section: front-wall section segments main=%d section copy=%d (before surgery %d) section abdomen tris=%d copy_is_intact=%s" % [tag, main_open, sec_open, baseline_open, sec_abd, str(intact != null and cp.mesh == intact)])
	_ok(intact != null and cp.mesh == intact, "%s: section copy uses the intact (uncut) body mesh" % tag)
	_ok(cp.mesh != dress.mesh and int(_abdomen_tris_on(dress.mesh)) == 0, "%s: main view still shows the cut (hollowed) Dress" % tag)
	_ok(baseline_open > 10 and sec_open == baseline_open and sec_abd > 100, "%s: section slices a continuous abdominal wall, same as before surgery (%d segments, before %d)" % [tag, sec_open, baseline_open])
	_ok(main_open == 0, "%s: main-view Dress is hollowed at the abdomen (%d segments), the wound mesh shows the opening" % [tag, main_open])
	# 每帧不重建：连续几帧指针不变。
	var m0 := cp.mesh
	await _frames(3)
	_ok(cp.mesh == m0, "%s: section copy keeps the same mesh across frames (no per-frame rebuild)" % tag)
	sec.call("set_visible_on", false)


func _check_restore_clears() -> void:
	s.call("restore_body")
	await _phys(3)
	if bool(s.call("is_active")):
		s.call("exit_surgery")
	await _phys(3)
	s.call("restore_body")
	await _phys(3)
	await _frames(3)
	var dress: MeshInstance3D = s.get("_dress")
	var org: Node = player.call("get_organs")
	var vf = org.get("vulva") if org else null
	print("V0442 restore: dress abd tris=%d meta=%s mask=%s" % [_abdomen_tris_on(dress.mesh), str(dress.has_meta("section_intact_mesh")), str(vf.call("has_dress_face_mask") if vf else null)])
	_ok(_abdomen_tris_on(dress.mesh) > 100, "restore_body: the abdomen skin is back on the Dress")
	_ok(not dress.has_meta("section_intact_mesh"), "restore_body: section override removed")
	_ok(vf == null or not bool(vf.call("has_dress_face_mask")), "restore_body: vulva no longer hollows the Dress")
