extends "res://scripts/tests/v0401_check.gd"
## t204u 非网格穿孔皮肤弹孔贴图：
##   - 腹部 / 非腹部皮肤被子弹命中且没有冲出真实网格弹孔 → 命中点出现写实弹孔贴图；
##   - 特写冲出真实网格弹孔的位置不再叠贴图；
##   - 贴图边缘柔和淡出（alpha 到边缘趋近 0）；
##   - 腹部膨胀后贴图仍贴在膨胀后的皮肤上；
##   - 分身独立；复原清除。
##   timeout 300 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0545_skin_bullet_mark_check.gd
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")
var org: Node
const PISTOL := {"energy": 0.45, "impulse": 0.4, "overpen": 0.1, "category": "pistol"}


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0545: OK   ", m)
	else:
		fails += 1
		push_error("v0545: FAIL " + m)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	OrganRigScript.belly_test_ratio = 0.0
	org = player.call("get_organs")
	main.call("spawn_clone", (player as Node3D).global_position + Vector3(1.5, 0.0, 0.0))
	await _frames(30)
	var clones: Array = main.call("get_clones")
	var corg: Node = clones[clones.size() - 1].call("get_organs") if clones.size() > 0 else null
	_ok(corg != null and corg != org, "clone has its own OrganRig")
	if corg == null:
		quit(1)
		return
	_check_texture()
	await _check_abdomen(org)
	await _check_non_abdomen(org)
	await _check_belly(org)
	await _check_mesh_hole(org)
	_check_clone(org, corg)
	org.call("reset_interaction")
	_ok(int(org.call("skin_bullet_mark_count")) == 0, "reset_interaction clears skin bullet marks")
	print("v0545_skin_bullet_mark_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _navel(o: Node) -> Vector3:
	return (o.call("abdomen_frame") as Transform3D).origin


func _fwd(o: Node) -> Vector3:
	return (o.call("abdomen_frame") as Transform3D).basis.z.normalized()


func _check_texture() -> void:
	var tex := load("res://assets/props/skin_bullet_hole.png") as Texture2D
	_ok(tex != null, "skin bullet hole texture loads")
	if tex == null:
		return
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	var w := img.get_width()
	var h := img.get_height()
	var c := img.get_pixel(w / 2, h / 2)
	_ok(c.a > 0.8 and c.r < 0.2, "center is a dark opaque wound (a=%.2f r=%.2f)" % [c.a, c.r])
	var edge := 0.0
	for i in w:
		edge = maxf(edge, maxf(img.get_pixel(i, 0).a, maxf(img.get_pixel(i, h - 1).a, maxf(img.get_pixel(0, i).a, img.get_pixel(w - 1, i).a))))
	_ok(edge < 0.02, "border alpha ≈ 0 (no rectangular patch edge), max=%.3f" % edge)
	# 边缘柔和过渡：外圈（r 0.72→0.98）平均 alpha 逐圈缓慢下降，且外圈已很淡
	var rings: Array = []
	for ri in range(9):
		var rr := 0.70 + 0.035 * ri
		var acc := 0.0
		for ai in 48:
			var ang := TAU * ai / 48.0
			var px := int(w / 2 + cos(ang) * rr * w / 2)
			var py := int(h / 2 + sin(ang) * rr * h / 2)
			acc += img.get_pixel(clampi(px, 0, w - 1), clampi(py, 0, h - 1)).a
		rings.append(acc / 48.0)
	var mono := true
	var step := 0.0
	for ri in range(1, rings.size()):
		var d: float = float(rings[ri - 1]) - float(rings[ri])
		step = maxf(step, absf(d))
		if d < -0.01:
			mono = false
	_ok(mono and step < 0.12 and float(rings[0]) < 0.45 and float(rings[rings.size() - 1]) < 0.02,
		"outer halo fades softly to the edge (rings=%s)" % str(rings.map(func(x): return snappedf(x, 0.001))))


## 贴图离可见皮肤（蒙皮 + 膨腹）的最近距离
func _skin_gap(o: Node, p: Vector3) -> float:
	var best := INF
	for smi in o.get("skin_meshes"):
		var pts: PackedVector3Array = o.call("_skin_posed_visible", smi)
		for q in pts:
			best = minf(best, q.distance_to(p))
	return best


func _check_abdomen(o: Node) -> void:
	o.call("reset_interaction")
	var w0: int = (o.get("tools") as RefCounted).get("wounds").size()
	var nv := _navel(o)
	var f := _fwd(o)
	var info: Dictionary = o.call("apply_ballistic_hit", nv + f * 0.55, -f, PISTOL)
	_ok(bool(info.get("hit", false)), "abdomen hit")
	await _frames(3)
	var n := int(o.call("skin_bullet_mark_count"))
	_ok(n >= 1, "non-mesh abdomen bullet hit → skin bullet mark (n=%d)" % n)
	_ok((o.get("tools") as RefCounted).get("wounds").size() == w0, "bullet hit no longer adds the old stab-wound decal")
	var ps: Array = o.call("skin_bullet_mark_positions")
	if ps.size() > 0:
		var g := _skin_gap(o, ps[0])
		_ok(g < 0.012, "mark lies on the skin (gap to nearest skin vertex %.4f m)" % g)
		var e: Vector3 = info["entry"]
		_ok((ps[0] as Vector3).distance_to(e) < 0.06, "mark sits at the hit point (%.3f m from ellipsoid entry)" % (ps[0] as Vector3).distance_to(e))


func _check_non_abdomen(o: Node) -> void:
	o.call("reset_interaction")
	var nv := _navel(o)
	var f := _fwd(o)
	# 胸口：肚脐上方约 28 cm
	var chest := nv + Vector3.UP * 0.28
	var info: Dictionary = o.call("apply_ballistic_hit", chest + f * 0.55, -f, PISTOL)
	await _frames(3)
	var n := int(o.call("skin_bullet_mark_count"))
	_ok(not bool(info.get("hit", false)) and n == 1, "chest (non-abdomen) hit → one skin bullet mark (n=%d)" % n)
	var ps: Array = o.call("skin_bullet_mark_positions")
	if ps.size() > 0:
		var g := _skin_gap(o, ps[0])
		_ok(g < 0.012, "chest mark lies on the skin (gap %.4f m)" % g)
		_ok(absf((ps[0] as Vector3).y - chest.y) < 0.08, "chest mark at chest height")
	# 橡胶弹不留弹孔
	o.call("reset_interaction")
	o.call("apply_ballistic_hit", chest + f * 0.55, -f, {"energy": 0.45, "impulse": 0.4, "category": "rubber"})
	await _frames(2)
	_ok(int(o.call("skin_bullet_mark_count")) == 0, "rubber round leaves no skin bullet mark")


func _check_belly(o: Node) -> void:
	o.call("reset_interaction")
	o.call("set_belly_source", "uterus", 0.0)
	o.call("belly_snap")
	var nv := _navel(o)
	var f := _fwd(o)
	o.call("apply_ballistic_hit", nv + f * 0.55, -f, PISTOL)
	await _frames(3)
	var p0: Array = o.call("skin_bullet_mark_positions")
	o.call("set_belly_source", "uterus", 5000.0)
	o.call("belly_snap")
	await _frames(4)
	var p1: Array = o.call("skin_bullet_mark_positions")
	_ok(p0.size() > 0 and p1.size() == p0.size(), "mark kept after inflation")
	if p0.size() > 0 and p1.size() > 0:
		var moved := (p1[0] as Vector3).distance_to(p0[0])
		var g := _skin_gap(o, p1[0])
		_ok(moved > 0.01, "mark follows inflated belly (moved %.3f m)" % moved)
		_ok(g < 0.012, "inflated: mark still on skin (gap %.4f m)" % g)
	# t205u：每帧只蒙皮 + 位移贴图绑定的 3 个顶点（原来整网两遍）——结果必须与整网版一致
	var mk: Array = (o.get("skin_marks") as RefCounted).get("marks")
	if mk.size() > 0:
		var md: Dictionary = mk[0]
		var full: PackedVector3Array = o.call("_skin_posed_visible", md["mi"])
		var tri: PackedVector3Array = o.call("_skin_tri_visible", md["mi"], int(md["i0"]), int(md["i1"]), int(md["i2"]))
		var err := 999.0
		if tri.size() == 3:
			err = maxf((tri[0] - full[int(md["i0"])]).length(), maxf((tri[1] - full[int(md["i1"])]).length(), (tri[2] - full[int(md["i2"])]).length()))
		_ok(err < 1e-4, "3-vertex skinning + belly displacement equals full-mesh result (err %.6f m)" % err)
	o.call("set_belly_source", "uterus", 0.0)
	o.call("belly_snap")
	await _frames(3)


func _check_mesh_hole(o: Node) -> void:
	o.call("reset_interaction")
	var gs := main.get_node_or_null("GameSettings")
	var surg: Node = (o.get_parent() as Node).call("get_surgery") if (o.get_parent() as Node).has_method("get_surgery") else null
	if gs == null or surg == null:
		_ok(false, "settings / surgery available")
		return
	var old: bool = bool(gs.get("bullet_hole_penetrate"))
	gs.set("bullet_hole_penetrate", true)
	var nv := _navel(o)
	var f := _fwd(o)
	var par := PISTOL.duplicate()
	par["cinematic"] = true
	var before := int(surg.get("bullet_holes"))
	o.call("apply_ballistic_hit", nv + f * 0.55, -f, par)
	await _frames(3)
	var punched := int(surg.get("bullet_holes")) > before
	var n := int(o.call("skin_bullet_mark_count"))
	_ok(punched, "cinematic hit punches a real mesh hole")
	_ok(not punched or n == 0, "real mesh hole → no overlapping skin bullet mark (n=%d)" % n)
	gs.set("bullet_hole_penetrate", old)


func _check_clone(o: Node, c: Node) -> void:
	o.call("reset_interaction")
	c.call("reset_interaction")
	var nv := _navel(c)
	var f := _fwd(c)
	c.call("apply_ballistic_hit", nv + f * 0.55, -f, PISTOL)
	_ok(int(c.call("skin_bullet_mark_count")) >= 1 and int(o.call("skin_bullet_mark_count")) == 0,
		"clone marks independent (clone=%d player=%d)" % [int(c.call("skin_bullet_mark_count")), int(o.call("skin_bullet_mark_count"))])
