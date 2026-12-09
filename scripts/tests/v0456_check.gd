extends "res://scripts/tests/v0448_check.gd"
## 0.4.56（GB-29）上消化道：胃（内腔 + 皱襞，接十二指肠）/ 食管（贲门 → 膈 → 咽后，沿脊柱前方）/ 口 → 肛门全路线 / 分组 / 标签 / 剖面色。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0456_check.gd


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
		print("v0456_check: fails=", fails)
		quit(1)
		return
	var org: Node = player.call("get_organs")
	_check_meshes(org)
	_check_route(org)
	_check_segments(org)
	_check_highlight(org)
	await _check_hud(org)
	await _check_section(org)
	print("v0456_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _arrays(mi: MeshInstance3D) -> Array:
	return mi.mesh.surface_get_arrays(0)


func _check_meshes(org: Node) -> void:
	var st: Array = org.call("viscera_meshes", "stomach")
	var es: Array = org.call("viscera_meshes", "esophagus")
	_ok(st.size() == 1 and es.size() == 1, "stomach and esophagus meshes exist (%d / %d)" % [st.size(), es.size()])
	if st.is_empty() or es.is_empty():
		return
	var smi: MeshInstance3D = st[0]
	var emi: MeshInstance3D = es[0]
	var skel: Skeleton3D = smi.get_parent() as Skeleton3D
	_ok(str(smi.get_meta("organ_group")) == "gut" and str(emi.get_meta("organ_group")) == "gut" and smi.skin != null and skel != null, "both are skinned gut-group organs")
	var sm := smi.material_override as ShaderMaterial
	_ok(sm != null and bool(sm.get_shader_parameter("use_tex")) and str((sm.get_shader_parameter("albedo_tex") as Texture2D).resource_path).find("stomach") >= 0, "stomach uses its own serosa texture")
	var tint: Variant = sm.get_shader_parameter("inner_tint")
	_ok(tint is Color and (tint as Color).g < 0.7, "stomach lumen gets a mucosa tint")
	# 双层壁：外层 UV.x < 50，内层 UV.x ≥ 50，数量相等；内层在外层之内（壁厚 > 2 mm），胃内有皱襞（内半径起伏）
	var a := _arrays(smi)
	var V: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var UV: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var n_in := 0
	for uv in UV:
		if uv.x > 50.0:
			n_in += 1
	_ok(n_in * 2 == V.size(), "stomach has an outer and an inner wall (%d / %d)" % [n_in, V.size()])
	var gr = org.call("gut_route")
	var cs: PackedVector3Array = PackedVector3Array()
	var rs: PackedFloat32Array = PackedFloat32Array()
	for i in gr.node_count():
		if gr.K[i] == "stomach":
			cs.append(gr.P[i])
			rs.append(gr.R[i])
	var half := V.size() / 2
	var ring := 49
	var mid := (half / ring / 2) * ring
	var min_wall := 1.0
	var var_in := 0.0
	var r_lo := 1.0
	var r_hi := 0.0
	var c := Vector3.ZERO
	for k in 48:
		c += V[mid + k]
	c /= 48.0
	for k in 48:
		var ro := (V[mid + k] - c).length()
		var ri := (V[half + mid + k] - c).length()
		min_wall = minf(min_wall, ro - ri)
		r_lo = minf(r_lo, ri)
		r_hi = maxf(r_hi, ri)
	print("v0456 stomach mid ring: wall min %.1f mm, lumen radius %.1f..%.1f mm" % [min_wall * 1000.0, r_lo * 1000.0, r_hi * 1000.0])
	# t126u：胃整体均匀缩放 0.96（gb39_stomach_medial），壁厚同比 3.6 → 3.4 mm；下限 3.5 → 3.2 mm
	_ok(min_wall > 0.0032, "stomach wall is thick (%.1f mm)" % (min_wall * 1000.0))
	_ok(r_hi - r_lo > 0.003, "stomach lumen has rugae folds (%.1f mm relief)" % ((r_hi - r_lo) * 1000.0))
	# 食管末环 = 胃首环（贲门无缝）
	var ea := _arrays(emi)
	var EV: PackedVector3Array = ea[Mesh.ARRAY_VERTEX]
	var ehalf := EV.size() / 2
	var gap := 0.0
	for k in 49:
		gap = maxf(gap, EV[ehalf - 49 + k].distance_to(V[k]))
	_ok(gap < 1e-5, "esophagus joins the stomach at the cardia without a gap (%.4f mm)" % (gap * 1000.0))
	# 幽门端接十二指肠球部起点
	var duo0 := Vector3.ZERO
	for i in gr.node_count():
		if gr.SEG[i] == "duodenum_bulb":
			duo0 = gr.P[i]
			break
	var pc := Vector3.ZERO
	var last := half - 49
	for k in 48:
		pc += V[last + k]
	pc /= 48.0
	_ok(pc.distance_to(duo0) < 0.004, "pyloric end sits on the duodenal bulb inlet (%.1f mm)" % (pc.distance_to(duo0) * 1000.0))
	# 食管：顶端在口腔后（高于下颌），沿脊柱前方下行，过膈（y≈1.245）后到贲门；顶端跟头骨
	var EC: PackedFloat32Array = ea[Mesh.ARRAY_CUSTOM0]
	var EB: PackedInt32Array = ea[Mesh.ARRAY_BONES]
	var EW: PackedFloat32Array = ea[Mesh.ARRAY_WEIGHTS]
	var top_y := -1.0
	var head_w := 0.0
	for i in ehalf:
		if EV[i].y > top_y:
			top_y = EV[i].y
			head_w = 0.0
			for j in 4:
				if EB[i * 4 + j] == 6:
					head_w += EW[i * 4 + j]
	_ok(top_y > 1.47, "esophagus reaches the back of the mouth (top y %.3f)" % top_y)
	_ok(head_w > 0.5, "esophagus top follows the head bone (w %.2f)" % head_w)
	var neck := skel.get_bone_global_rest(skel.find_bone("C_Neck_a")).origin
	var sd := skel.get_bone_global_rest(skel.find_bone("C_Spine_d")).origin
	var front_ok := true
	var worst := 1.0
	for i in gr.node_count():
		if gr.K[i] != "esophagus" or gr.SEG[i] == "oral_cavity":
			continue
		var p: Vector3 = gr.P[i]
		if p.y < sd.y or p.y > neck.y:
			continue
		var t := (p.y - sd.y) / (neck.y - sd.y)
		var sz := lerpf(sd.z, neck.z, t)
		worst = minf(worst, p.z - sz)
		if p.z - sz < 0.008 or absf(p.x) > 0.02:
			front_ok = false
	_ok(front_ok, "thoracic/cervical esophagus runs just in front of the spine (min %.1f mm)" % (worst * 1000.0))
	# 不穿结肠 / 小肠（十二指肠接口 12 mm 除外）
	var clear := 1.0
	for kind in ["colon", "small_intestine"]:
		for mi in org.call("viscera_meshes", kind):
			var oa := _arrays(mi)
			var OV: PackedVector3Array = oa[Mesh.ARRAY_VERTEX]
			var OC: PackedFloat32Array = oa[Mesh.ARRAY_CUSTOM0]
			for vi in range(0, OV.size(), 3):
				if kind == "small_intestine" and OC[vi * 4] < 0.012:
					continue
				var q := OV[vi]
				if q.y < 1.14:
					continue
				for ci in cs.size():
					clear = minf(clear, q.distance_to(cs[ci]) - (rs[ci] + 0.0042))
	_ok(clear > 0.0, "stomach does not cut into colon / small intestine (clearance %.1f mm)" % (clear * 1000.0))
	# 不进腹腔点选（手术拉肠只认小肠 / 大肠）
	var hit: Dictionary = org.call("ray_pick_viscera", (org.get("_frame") as Transform3D) * (cs[cs.size() / 2] - (org.get("_navel_rest") as Vector3) + Vector3(0, 0, 0.3)), -(org.get("_frame") as Transform3D).basis.z)
	_ok(str(hit.get("kind", "")) != "stomach" and str(hit.get("kind", "")) != "esophagus", "viscera picking ignores stomach / esophagus (got '%s')" % str(hit.get("kind", "")))


func _check_route(org: Node) -> void:
	var gr = org.call("gut_route")
	var names: Array = gr.segment_names()
	_ok(names.size() > 10 and names[0] == "oral_cavity" and names[names.size() - 1] == "anus", "route runs mouth -> anus (%s .. %s)" % [names[0], names[names.size() - 1]])
	var exp := ["oral_cavity", "pharynx", "esophagus_cervical", "esophagus_thoracic", "esophagus_abdominal", "cardia", "fundus", "stomach_body", "antrum", "pylorus", "duodenum_bulb"]
	_ok(names.slice(0, exp.size()) == exp, "upper GI segments in anatomical order")
	var max_step := 0.0
	for i in range(1, gr.node_count()):
		max_step = maxf(max_step, (gr.P[i] as Vector3).distance_to(gr.P[i - 1]))
	_ok(max_step < 0.008, "route is continuous (max step %.1f mm)" % (max_step * 1000.0))
	var eso_len: float = gr.segment_start("cardia") - gr.segment_start("pharynx")
	var sto_len: float = gr.segment_start("duodenum_bulb") - gr.segment_start("cardia")
	print("v0456 route: total %.2f m, esophagus %.0f mm, stomach %.0f mm, nodes %d" % [gr.length(), eso_len * 1000.0, sto_len * 1000.0, gr.node_count()])
	_ok(eso_len > 0.18 and sto_len > 0.10, "esophagus / stomach route lengths are plausible")
	var sm: Dictionary = gr.sample_along("stomach", 0.5, false)
	_ok(str(sm.get("kind", "")) == "stomach", "sample_along works for the stomach")
	var lbl: Dictionary = gr.SEG_LABEL
	_ok(str(lbl.get("fundus", "")) == "胃底" and str(lbl.get("esophagus_thoracic", "")) == "食管胸段", "upper GI labels")
	var col: Dictionary = gr.SEG_COLOR
	_ok(col.get("stomach_body") != col.get("jejunum") and col.get("esophagus_thoracic") != col.get("stomach_body"), "esophagus / stomach have their own route colours")


func _check_segments(org: Node) -> void:
	var gs = org.call("gut_segments")
	var ne: int = gs.count_group("esophagus")
	var ns: int = gs.count_group("stomach")
	print("v0456 segments: esophagus group=%d stomach group=%d duodenum=%d total=%d" % [ne, ns, gs.count_group("duodenum"), gs.count()])
	_ok(ne >= 5 and ns >= 5, "esophagus and stomach groups are split into segments")
	_ok(gs.id_of("胃体1") >= 0 and gs.id_of("食管胸段1") >= 0 and gs.id_of("幽门1") >= 0, "segments named 胃体1 / 食管胸段1 / 幽门1")
	_ok(str(gs.describe(gs.id_of("胃体1"))).find("（胃）") >= 0, "describe shows the organ name")
	var id_a: int = gs.id_at_along("stomach", 0.5)
	_ok(id_a >= 0 and str(gs.record(id_a)["kind"]) == "stomach", "id_at_along works for the stomach")


func _check_highlight(org: Node) -> void:
	var gs = org.call("gut_segments")
	var r: Dictionary = gs.record(gs.id_of("胃体1"))
	org.call("set_gut_highlight", "stomach", float(r["along0"]), float(r["along1"]))
	var hl_s := ((org.call("viscera_meshes", "stomach")[0] as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("gut_hl") as Vector4
	var hl_c := ((org.call("viscera_meshes", "colon")[0] as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("gut_hl") as Vector4
	var others := 0
	for m in org.get("_organ_mats"):
		var smm := m as ShaderMaterial
		if smm == null or not bool(smm.get_shader_parameter("is_gut")):
			continue
		var tex = smm.get_shader_parameter("albedo_tex")
		var p := str((tex as Texture2D).resource_path) if tex is Texture2D else ""
		if p.find("stomach") < 0 and (smm.get_shader_parameter("gut_hl") as Vector4).z > 0.0:
			others += 1
	_ok(hl_s.z > 0.0 and is_equal_approx(hl_s.x, float(r["along0"])) and hl_c.z == 0.0 and others == 0, "highlighting 胃体1 lights only the stomach")
	org.call("clear_gut_highlight")
	var eat: PackedVector4Array = ((org.call("viscera_meshes", "stomach")[0] as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("gut_eat")
	var eat_on := false
	for e in eat:
		if e.z > 0.0:
			eat_on = true
	_ok(not eat_on, "gut pull-out never hides stomach vertices")


func _check_hud(org: Node) -> void:
	var gs = org.call("gut_segments")
	var tgl := hud.find_child("GutSegToggle", true, false) as CheckButton
	if tgl == null:
		_ok(false, "segment toggle")
		return
	tgl.button_pressed = true
	await _frames(3)
	var ge := hud.find_child("GutSegGridEso", true, false) as GridContainer
	var gst := hud.find_child("GutSegGridStomach", true, false) as GridContainer
	_ok(ge != null and gst != null and ge.get_child_count() == gs.count_group("esophagus") and gst.get_child_count() == gs.count_group("stomach"), "HUD has esophagus / stomach matrices (%d / %d)" % [ge.get_child_count() if ge else -1, gst.get_child_count() if gst else -1])
	var total := 0
	for nm in ["GutSegGridEso", "GutSegGridStomach", "GutSegGridDuo", "GutSegGridSmall", "GutSegGridColon"]:
		var g := hud.find_child(nm, true, false) as GridContainer
		total += g.get_child_count() if g else 0
	_ok(total == gs.count(), "every segment has one square (%d / %d)" % [total, gs.count()])
	tgl.button_pressed = false
	await _frames(2)


func _check_section(org: Node) -> void:
	await _prepare_rod()
	await _frames(2)
	var sec := _section()
	if sec == null:
		_ok(false, "cross section exists")
		return
	var d := MeshInstance3D.new()
	var t_s := int(sec.call("_tissue_of", "stomach", d))
	var t_e := int(sec.call("_tissue_of", "esophagus", d))
	var t_i := int(sec.call("_tissue_of", "small_intestine", d))
	d.free()
	_ok(t_s == 10 and t_e == 11 and t_i == 7, "section tissue colours: stomach 10 / esophagus 11")
	sec.call("set_visible_on", true)
	await _frames(4)
	var vc: Dictionary = sec.call("debug_viscera_copies")
	_ok(vc.has("stomach") and vc.has("esophagus"), "section view copies stomach and esophagus (%s)" % str(vc))
	sec.call("set_visible_on", false)
	await _frames(2)
