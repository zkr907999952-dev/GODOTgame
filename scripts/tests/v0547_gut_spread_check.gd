extends "res://scripts/tests/v0535_gut_physics_check.gd"
## t210u（0.4.104）肠管膨胀散开 A + C：
##   A = 膨腹位移在肠管截面中心求值（截面整体平移，圆管不被拉扁，肠袢间距随腹腔扩张）；
##   C = 按中心线预算的净空软夹紧压力扩张（gut_clear_tex）。
## 穿模测量（CPU 复刻着色器）：小肠顶点（抽样）膨胀后是否进入弧长 ≥ 3 cm 之外别的肠管（中心线节点 + 网格半径），深度 > 0.5 mm 记一次。
##   开关全关的旧行为：膨腹位移是连续单射映射，不改变「谁穿进谁」，所以在膨腹前的空间里测（与旧着色器穿模集合相同）。
##   timeout 400 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0547_gut_spread_check.gd
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")
const LEX := 0.03
const DEPTH := 0.0005
const CELL := 0.035

var _rt = null
var _node_r := PackedFloat32Array()      # 每节点网格外半径（该 along 附近顶点 |CUSTOM0.yzw| 最大值）
var _vc := PackedVector3Array()          # 抽样小肠顶点：截面中心（绑定空间）
var _vr := PackedVector3Array()          # 径向
var _vn := PackedInt32Array()            # 所属节点


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0547: OK   ", m)
	else:
		fails += 1
		push_error("v0547: FAIL " + m)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	_rt = org.call("gut_route")
	_ok(_rt != null and bool(_rt.ok), "gut route loaded")
	if _rt == null:
		quit(1)
		return
	_ok(OrganRigScript.gut_spread_center and OrganRigScript.gut_spread_clamp, "A and C default on")
	_check_shaders()
	_check_hud()
	_prepare_samples(org)
	_check_penetration(org)
	_check_clamp_single(org)
	_check_switches_off(org)
	OrganRigScript.gut_spread_center = true
	OrganRigScript.gut_spread_clamp = true
	OrganRigScript.belly_test_ratio = 0.0
	print("v0547_gut_spread_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _expanded(path: String, depth: int = 0) -> String:
	var src := FileAccess.get_file_as_string(path)
	var out := ""
	for line in src.split("\n"):
		var t := line.strip_edges()
		if t.begins_with("#include") and depth < 4:
			var q := t.split("\"")
			if q.size() >= 2:
				out += _expanded(q[1], depth + 1) + "\n"
				continue
		var i := line.find("//")
		out += (line.substr(0, i) if i >= 0 else line) + "\n"
	return out


func _check_shaders() -> void:
	var full := _expanded("res://shaders/organ.gdshader")
	var stmts := full.count(";")
	var rx := RegEx.new()
	rx.compile("\\bvarying\\b")
	var vary := rx.search_all(full).size()
	print("v0547: organ.gdshader expanded statements=", stmts, " varyings=", vary)
	_ok(stmts <= 1315, "organ.gdshader statements %d <= 1315" % stmts)
	_ok(vary <= 9, "varyings %d <= 9" % vary)
	var vtx := FileAccess.get_file_as_string("res://shaders/organ_vertex.gdshaderinc")
	_ok(vtx.find("uniform vec4 gut_spread = vec4(0.0, 0.0,") >= 0, "gut_spread uniform defaults off")
	_ok(vtx.find("vec3 lb = gut_spread.x > 0.5 ? lc : l;") >= 0 and vtx.find("belly_gut_offset(lb, organ_torso_profile(lb.y))") >= 0, "A: belly offset at centre only when switch on (else old per-vertex l)")
	_ok(vtx.find("if (gut_spread.y > 0.5) {") >= 0 and vtx.find("hint_default_white") >= 0, "C: clamp only when switch on, default texture = no clamp")
	var org_src := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(org_src.find("vec3 gc = VERTEX - CUSTOM0.yzw;") >= 0 and org_src.find("kpc = kg;") >= 0, "A: centre from CUSTOM0, pulled gut falls back to vertex")
	for p in ["res://shaders/section_cut.gdshader", "res://shaders/section_cap.gdshader"]:
		_ok(FileAccess.get_file_as_string(p).find("gut_spread.x > 0.5 ? to_ab((MODEL_MATRIX * vec4(gc, 1.0)).xyz) : l") >= 0, "cross-section copy uses same centre: " + p.get_file())
	_ok(FileAccess.get_file_as_string("res://scripts/interact/cross_section_view.gd").find("\"gut_spread\"") >= 0, "cross-section copies gut_spread")
	_ok(not FileAccess.get_file_as_string("res://scripts/organs/organ_rig.gd").contains("SpotLight3D.new()"), "no new SpotLight3D in organ rig")


func _check_hud() -> void:
	var a := hud.find_child("GutSpreadA", true, false) as CheckButton
	var c := hud.find_child("GutSpreadC", true, false) as CheckButton
	_ok(a != null and c != null, "settings toggles GutSpreadA / GutSpreadC exist")
	if a and c:
		a.button_pressed = false
		_ok(not OrganRigScript.gut_spread_center, "toggle A off writes static")
		a.button_pressed = true
		c.button_pressed = false
		_ok(not OrganRigScript.gut_spread_clamp, "toggle C off writes static")
		c.button_pressed = true


func _prepare_samples(org: Node) -> void:
	var n: int = _rt.P.size()
	# 每种肠管：节点按 along 排序，顶点按 along 找最近节点
	var by_kind := {}
	for i in n:
		var k := str(_rt.K[i])
		if not by_kind.has(k):
			by_kind[k] = []
		(by_kind[k] as Array).append(i)
	for k in by_kind:
		(by_kind[k] as Array).sort_custom(func(x, y): return float(_rt.A[x]) < float(_rt.A[y]))
	_node_r.resize(n)
	_node_r.fill(0.0)
	for mi in org.get("organ_meshes"):
		var kind := str((mi as Node).get_meta("organ_kind", ""))
		if not by_kind.has(kind) or (mi as MeshInstance3D).mesh == null:
			continue
		var arr: Array = (mi as MeshInstance3D).mesh.surface_get_arrays(0)
		var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var C = arr[Mesh.ARRAY_CUSTOM0]
		if not (C is PackedFloat32Array) or (C as PackedFloat32Array).size() < V.size() * 4:
			continue
		var ids: Array = by_kind[kind]
		for vi in V.size():
			var rad := Vector3(C[vi * 4 + 1], C[vi * 4 + 2], C[vi * 4 + 3])
			var rl := rad.length()
			if rl < 0.0008:
				continue
			var a: float = C[vi * 4]
			var lo := 0
			var hi := ids.size() - 1
			while hi - lo > 1:
				var mid := (lo + hi) / 2
				if float(_rt.A[ids[mid]]) < a:
					lo = mid
				else:
					hi = mid
			var ni: int = ids[lo] if absf(float(_rt.A[ids[lo]]) - a) <= absf(float(_rt.A[ids[hi]]) - a) else ids[hi]
			_node_r[ni] = maxf(_node_r[ni], rl)
			if kind == "small_intestine" and vi % 3 == 0:
				_vc.append(V[vi] - rad)
				_vr.append(rad)
				_vn.append(ni)
	for i in n:
		if _node_r[i] <= 0.0:
			_node_r[i] = float(_rt.R[i])
	print("v0547: sampled small-intestine vertices=", _vc.size())
	_ok(_vc.size() > 2000, "enough small-intestine samples")


func _set_pressure(org: Node, p: float, only_seg: int = -1) -> void:
	var gs = org.call("gut_segments")
	for r in gs.segs:
		var k := str(r["kind"])
		var id := int(r["id"])
		var on := (k == "small_intestine" or k == "colon" or k == "stomach") if only_seg < 0 else id == only_seg
		gs.set_value(id, "pressure", p if on else 0.0)
	org.call("_push_gut_press_windows")


## 着色器同式的 C 软夹紧
func _soft(ks: float, ka: float) -> float:
	var w := OrganRigScript.GUT_CLAMP_SOFT
	var h := clampf(0.5 + 0.5 * (ka - ks) / w, 0.0, 1.0)
	return maxf(lerpf(ka, ks, h) - w * h * (1.0 - h), 0.0)


## 返回小肠抽样顶点的穿模比例与最大深度（mm）。mode: "off" / "A" / "C" / "AC"
func _measure(org: Node, mode: String) -> Vector2:
	var n: int = _rt.P.size()
	var navel: Vector3 = org.get("_navel_rest")
	var use_a := mode.contains("A") and bool(org.call("belly_active"))
	var use_c := mode.contains("C")
	var imgs: Dictionary = org.get("_gut_press_img")
	var k := PackedFloat32Array()
	k.resize(n)
	for i in n:
		var img: Image = imgs.get(str(_rt.K[i]), null)
		var ks := 0.0
		if img != null:
			ks = img.get_pixel(clampi(int(round(clampf(float(_rt.A[i]), 0.0, 1.0) * 1023.0)), 0, 1023), 0).r
		if use_c:
			ks = _soft(ks, float((org.call("gut_clamp_node", i) as Vector2).y))
		k[i] = ks
	var cen := PackedVector3Array()
	cen.resize(n)
	var grid := {}
	for i in n:
		var c: Vector3 = _rt.P[i]
		if use_a:
			c += org.call("belly_gut_offset_ab", c - navel)
		cen[i] = c
		var key := Vector3i(floori(c.x / CELL), floori(c.y / CELL), floori(c.z / CELL))
		if grid.has(key):
			(grid[key] as Array).append(i)
		else:
			grid[key] = [i]
	var hit := 0
	var worst := 0.0
	for v in _vc.size():
		var i := _vn[v]
		var c: Vector3 = _vc[v]
		if use_a:
			c += org.call("belly_gut_offset_ab", c - navel)
		var p: Vector3 = c + _vr[v] * (1.0 + k[i])
		var key := Vector3i(floori(p.x / CELL), floori(p.y / CELL), floori(p.z / CELL))
		var best := -1.0
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var cell = grid.get(key + Vector3i(dx, dy, dz))
					if cell == null:
						continue
					for j in (cell as Array):
						if absf(float(_rt.S[j]) - float(_rt.S[i])) < LEX:
							continue
						var dep := _node_r[j] * (1.0 + k[j]) - p.distance_to(cen[j])
						best = maxf(best, dep)
		if best > DEPTH:
			hit += 1
			worst = maxf(worst, best)
	return Vector2(float(hit) / maxf(float(_vc.size()), 1.0), worst * 1000.0)


func _scenario(org: Node, b: float, a_on: bool, c_on: bool) -> void:
	OrganRigScript.gut_spread_center = a_on
	OrganRigScript.gut_spread_clamp = c_on
	OrganRigScript.belly_test_ratio = b
	org.call("belly_snap")
	org.call("refresh_gut_clamp", true)


func _check_penetration(org: Node) -> void:
	_set_pressure(org, 100.0)
	var res := {}
	_scenario(org, 0.0, false, false)
	for row in [["off", 0.0, false, false], ["A b0.5", 0.5, true, false], ["A b1.0", 1.0, true, false],
			["C b0", 0.0, false, true], ["AC b0.5", 0.5, true, true], ["AC b1.0", 1.0, true, true]]:
		_scenario(org, float(row[1]), bool(row[2]), bool(row[3]))
		var mode := ("A" if bool(row[2]) else "") + ("C" if bool(row[3]) else "")
		var t0 := Time.get_ticks_usec()
		org.call("refresh_gut_clamp", true)
		var us := Time.get_ticks_usec() - t0
		var m := _measure(org, mode if mode != "" else "off")
		res[row[0]] = m
		print("v0547: pressure 100, %-8s penetrating %.1f%%  max depth %.1f mm  (clamp refresh %d us, pairs %d)" % [row[0], m.x * 100.0, m.y, us, int(org.call("gut_clamp_pair_count"))])
	_set_pressure(org, 0.0)
	_scenario(org, 0.0, false, false)
	var r0 := _measure(org, "off")
	print("v0547: rest pose penetrating %.2f%%" % (r0.x * 100.0))
	_ok(r0.x < 0.005, "rest pose has (almost) no penetration")
	var off: Vector2 = res["off"]
	_ok(off.x > 0.25, "switches off: pressure 100 penetrates heavily (old behaviour) %.1f%%" % (off.x * 100.0))
	_ok((res["A b0.5"] as Vector2).x < off.x * 0.6, "A at belly 0.5 cuts penetration by > 40%")
	_ok((res["A b1.0"] as Vector2).x < off.x * 0.25, "A at belly 1.0 cuts penetration by > 75%")
	_ok((res["AC b1.0"] as Vector2).x < 0.03, "A+C at belly 1.0 < 3%")
	_ok((res["AC b0.5"] as Vector2).x < 0.05, "A+C at belly 0.5 < 5%")
	_ok((res["C b0"] as Vector2).x < 0.05, "C alone keeps penetration < 5%")
	_ok(int(org.get("gut_clamp_last_usec")) < 200000, "clamp refresh cheap (%d us)" % int(org.get("gut_clamp_last_usec")))


func _check_clamp_single(org: Node) -> void:
	var gs = org.call("gut_segments")
	var sid := int(gs.ids("small_intestine")[25])
	_ok(sid >= 0, "picked a jejunum segment")
	_set_pressure(org, 100.0, sid)
	_scenario(org, 0.0, true, true)
	var ratio := float(org.call("gut_swell_clamp_ratio", sid))
	var clamped := 0
	var n: int = _rt.P.size()
	for i in n:
		var v: Vector2 = org.call("gut_clamp_node", i)
		if v.x > 0.0 and v.y < v.x - 1e-3:
			clamped += 1
	print("v0547: single segment p100: clamped nodes=", clamped, " lumen ratio=", ratio)
	_ok(clamped > 0, "C clamps a segment inflating next to resting loops")
	_ok(ratio < 1.0 and ratio > 0.0, "endoscope lumen ratio follows clamp (%.2f)" % ratio)
	var img: Image = (org.get("_gc_img") as Dictionary).get("small_intestine", null)
	var dark := 0
	if img:
		for x in img.get_width():
			if img.get_pixel(x, 0).r < 0.99:
				dark += 1
	_ok(dark > 0, "gut_clear_tex has clamped texels (%d)" % dark)
	var ep = EndoscopeModeScript.lumen_metrics(0.0, 50.0, 100.0, 1.0 * ratio)
	_ok(float(ep["rad"]) < float(EndoscopeModeScript.lumen_metrics(0.0, 50.0, 100.0, 1.0)["rad"]), "clamped lumen radius smaller")
	_set_pressure(org, 0.0)


func _check_switches_off(org: Node) -> void:
	_set_pressure(org, 100.0)
	_scenario(org, 0.6, false, false)
	await_frames_sync(org)
	var bad := 0
	for m in org.get("_all_mats"):
		var v = (m as ShaderMaterial).get_shader_parameter("gut_spread")
		if v is Vector4 and ((v as Vector4).x > 0.5 or (v as Vector4).y > 0.5):
			bad += 1
	_ok(bad == 0, "switches off: every organ material gets gut_spread = off")
	var gs = org.call("gut_segments")
	var sid := int(gs.ids("small_intestine")[10])
	_ok(is_equal_approx(float(org.call("gut_swell_clamp_ratio", sid)), 1.0), "C off: lumen ratio = 1 (old)")
	OrganRigScript.gut_spread_center = true
	OrganRigScript.gut_spread_clamp = true
	await_frames_sync(org)
	var on := 0
	for m in org.get("_all_mats"):
		var v2 = (m as ShaderMaterial).get_shader_parameter("gut_spread")
		if v2 is Vector4 and (v2 as Vector4).x > 0.5 and (v2 as Vector4).y > 0.5:
			on += 1
	_ok(on > 0, "switches on: materials get gut_spread on")
	# 网格不重建
	var si: Array = org.call("viscera_meshes", "small_intestine")
	var mesh_before = (si[0] as MeshInstance3D).mesh if not si.is_empty() else null
	org.call("refresh_gut_clamp", true)
	_ok(si.is_empty() or (si[0] as MeshInstance3D).mesh == mesh_before, "no mesh rebuild on clamp refresh")
	_set_pressure(org, 0.0)
	OrganRigScript.belly_test_ratio = 0.0
	org.call("belly_snap")


func await_frames_sync(org: Node) -> void:
	org.call("_step_gut_spread", 0.0)
