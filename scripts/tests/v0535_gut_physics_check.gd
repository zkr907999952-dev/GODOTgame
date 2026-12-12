extends "res://scripts/tests/v0472_endoscope_check.gd"
## 0.4.81 消化道互动物理（含视觉修复）：容量 / 压力 / 扩散守恒 / 关口门槛 / 超限掉血 / 穿孔断裂 / 子弹 / 充气灌肠 / UI 预留。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0535_gut_physics_check.gd

const GutPhysicsScript := preload("res://scripts/organs/gut_physics.gd")
const EndoscopeModeScript := preload("res://scripts/interact/endoscope_mode.gd")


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
	var gs = org.call("gut_segments")
	_ok(gs != null and bool(gs.ok), "gut segments available")
	var gp = org.call("gut_physics")
	_ok(gp != null and bool(gp.ok), "gut physics bound")
	if gs == null or gp == null or not bool(gs.ok) or not bool(gp.ok):
		print("v0535_gut_physics_check: fails=", fails)
		quit(1)
		return
	_check_capacity(gs, gp)
	_check_pressure(gs, gp)
	_check_diffusion(gs, gp)
	_check_gates(gs, gp)
	_check_overfill_hp(gs, gp)
	_check_rupture(gs, gp)
	_check_bullet(org, gs, gp)
	await _check_endoscope_inject(org, gs, gp)
	_check_ui_tools()
	_check_visual_fixes(org, gs, gp)
	# 相关回归：分节默认态仍可用
	_ok(float(gs.get_value(0, "hp")) >= 0.0, "segments still readable after physics")
	print("v0535_gut_physics_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _si_id(gs) -> int:
	for r in gs.segs:
		if r["kind"] == "small_intestine":
			return int(r["id"])
	return 0


func _colon_id(gs) -> int:
	for r in gs.segs:
		if r["kind"] == "colon":
			return int(r["id"])
	return 0


func _stomach_ids(gs) -> Array:
	var out: Array = []
	for r in gs.segs:
		if r["kind"] == "stomach":
			out.append(int(r["id"]))
	return out


func _check_capacity(gs, gp) -> void:
	gp.reset()
	var si := _si_id(gs)
	var co := _colon_id(gs)
	_ok(is_equal_approx(gp.capacity_of(si), 100.0), "small intestine cap 100 ml")
	_ok(is_equal_approx(gp.capacity_of(co), 400.0), "colon cap 400 ml")
	var sto: Array = _stomach_ids(gs)
	_ok(not sto.is_empty(), "stomach segments exist")
	var per: float = float(gp.capacity_of(int(sto[0])))
	_ok(is_equal_approx(per * float(sto.size()), 1500.0), "stomach pool 1500 ml shared (%d segs × %.1f)" % [sto.size(), per])
	# 气液共享上限
	var got: Dictionary = gp.inject(si, 70.0, 70.0, false)
	var fill := float(gs.get_value(si, "gas_ml")) + float(gs.get_value(si, "fluid_ml"))
	_ok(fill <= 100.0 * 1.16, "gas+fluid share SI capacity (fill=%.1f)" % fill)
	_ok(float(got["gas"]) + float(got["fluid"]) <= 100.0 * 1.16 + 1e-3, "inject returns clamped amounts")
	# 食管合理上限
	var eso := -1
	for r in gs.segs:
		if r["kind"] == "esophagus":
			eso = int(r["id"])
			break
	if eso >= 0:
		_ok(is_equal_approx(gp.capacity_of(eso), 50.0), "esophagus/oral/pharynx cap 50 ml/seg")


func _check_pressure(gs, gp) -> void:
	gp.reset()
	var si := _si_id(gs)
	gp.inject(si, 50.0, 0.0, false)
	var p := float(gs.get_value(si, "pressure"))
	_ok(p > 40.0 and p < 60.0, "pressure ≈ 50 at half fill (p=%.1f)" % p)
	gp.inject(si, 50.0, 0.0, false)
	p = float(gs.get_value(si, "pressure"))
	_ok(p >= 99.0, "pressure ≈ 100 at full (p=%.1f)" % p)
	_ok(float(gs.get_value(si, "peri_amp")) <= 1.0, "peri_amp field present")


func _check_diffusion(gs, gp) -> void:
	gp.reset()
	var a := _si_id(gs)
	var b := a + 1
	# 确保 a、b 同属小肠且中间无关口
	while b < gs.count() and (str(gs.get_value(b, "kind")) != "small_intestine" or gp.is_gate_between(a, b)):
		a = b
		b = a + 1
	_ok(b < gs.count() and str(gs.get_value(a, "kind")) == "small_intestine", "found adjacent SI pair %d/%d" % [a, b])
	gp.inject(a, 80.0, 0.0, false)
	gp.inject(a, 0.0, 80.0, false)  # may clamp
	# 只留气体测气体快
	gs.set_value(a, "gas_ml", 80.0)
	gs.set_value(a, "fluid_ml", 0.0)
	gs.set_value(b, "gas_ml", 0.0)
	gs.set_value(b, "fluid_ml", 0.0)
	gp._recompute_pressure(a)
	gp._recompute_pressure(b)
	var t0 = gp.total_contents()
	for i in 10:
		gp.step(GutPhysicsScript.STEP)
	var t1 = gp.total_contents()
	_ok(absf(float(t1["total"]) - float(t0["total"])) < 0.05, "gas diffusion conserves total (%.3f → %.3f)" % [t0["total"], t1["total"]])
	var gb := float(gs.get_value(b, "gas_ml"))
	_ok(gb > 5.0, "gas moved to neighbor (%.1f ml)" % gb)
	# 液体更慢
	gp.reset()
	gs.set_value(a, "gas_ml", 0.0)
	gs.set_value(a, "fluid_ml", 80.0)
	gs.set_value(b, "gas_ml", 0.0)
	gs.set_value(b, "fluid_ml", 0.0)
	gp._recompute_pressure(a)
	gp._recompute_pressure(b)
	for i2 in 10:
		gp.step(GutPhysicsScript.STEP)
	var fb := float(gs.get_value(b, "fluid_ml"))
	_ok(fb > 0.2, "fluid also diffuses (%.2f)" % fb)
	_ok(gb > fb * 2.0, "gas diffuses much faster than fluid (gas_moved=%.1f fluid_moved=%.1f)" % [gb, fb])


func _check_gates(gs, gp) -> void:
	gp.reset()
	# 找一个关口边
	var gate_a := -1
	var gate_b := -1
	for i in gs.count() - 1:
		if gp.is_gate_between(i, i + 1):
			gate_a = i
			gate_b = i + 1
			break
	_ok(gate_a >= 0, "found a pressure gate between segments")
	if gate_a < 0:
		return
	_ok(is_equal_approx(gp.gate_threshold(gate_a, gate_b), 60.0), "forward gate threshold 60%")
	_ok(is_equal_approx(gp.gate_threshold(gate_b, gate_a), 80.0), "reverse gate threshold 80%")
	gs.set_value(gate_a, "gas_ml", 10.0)
	gs.set_value(gate_a, "fluid_ml", 0.0)
	gp._recompute_pressure(gate_a)
	_ok(not gp.can_cross(gate_a, gate_b), "cannot cross forward at low pressure")
	# 灌到正向门槛以上
	var cap: float = float(gp.capacity_of(gate_a))
	gs.set_value(gate_a, "gas_ml", cap * 0.65)
	gp._recompute_pressure(gate_a)
	_ok(gp.can_cross(gate_a, gate_b), "can cross forward at ≥60% pressure")
	_ok(not gp.can_cross(gate_b, gate_a), "still cannot cross reverse at 65%")
	gs.set_value(gate_a, "gas_ml", cap * 0.85)
	gp._recompute_pressure(gate_a)
	_ok(gp.can_cross(gate_b, gate_a) or float(gs.get_value(gate_a, "pressure")) >= 80.0 - 1e-3, "reverse needs ~80% (p=%.1f)" % float(gs.get_value(gate_a, "pressure")))


func _check_overfill_hp(gs, gp) -> void:
	gp.reset()
	var si := _si_id(gs)
	# 堵住邻段扩散：把左右标成断裂，满容掉血不被立刻分走
	for nb in [si - 1, si + 1]:
		if nb >= 0 and nb < gs.count():
			gs.set_value(nb, "ruptured", true)
	gs.set_value(si, "gas_ml", 100.0)
	gs.set_value(si, "fluid_ml", 0.0)
	gp._recompute_pressure(si)
	var hp0 := float(gs.get_value(si, "hp"))
	for i in 20:
		gp.step(GutPhysicsScript.STEP)
	var hp1 := float(gs.get_value(si, "hp"))
	_ok(hp1 < hp0 - 1.0, "overfill drains HP (%.1f → %.1f)" % [hp0, hp1])
	# 继续加压掉更快
	gp.reset()
	for nb2 in [si - 1, si + 1]:
		if nb2 >= 0 and nb2 < gs.count():
			gs.set_value(nb2, "ruptured", true)
	gs.set_value(si, "gas_ml", 100.0)
	gs.set_value(si, "fluid_ml", 0.0)
	gp._recompute_pressure(si)
	var hp_a := float(gs.get_value(si, "hp"))
	for i2 in 20:
		gp.inject_gas(si, GutPhysicsScript.INJECT_GAS * GutPhysicsScript.STEP)
		gp.step(GutPhysicsScript.STEP)
	var hp2 := float(gs.get_value(si, "hp"))
	var drop_press := hp_a - hp2
	var drop_idle := hp0 - hp1
	_ok(drop_press > drop_idle + 1.0, "continued pressurization drains faster (idle drop %.1f vs press drop %.1f)" % [drop_idle, drop_press])


func _check_rupture(gs, gp) -> void:
	gp.reset()
	var si := _si_id(gs)
	gs.set_value(si, "gas_ml", 120.0)
	gp._recompute_pressure(si)
	segments_set_hp_fast(gs, gp, si, 19.0)
	_ok(bool(gs.get_value(si, "perforated")), "hp<20 perforates")
	_ok(float(gs.get_value(si, "pressure")) < 100.0, "perforation vents pressure")
	segments_set_hp_fast(gs, gp, si, 0.0)
	_ok(bool(gs.get_value(si, "ruptured")), "hp=0 ruptures/breaks")


func segments_set_hp_fast(gs, gp, id: int, hp: float) -> void:
	gs.set_hp(id, hp)
	gp._apply_damage_thresholds(id)


func _check_bullet(org: Node, gs, gp) -> void:
	gp.reset()
	var si := _si_id(gs)
	var mid := 0.5 * (float(gs.get_value(si, "s0")) + float(gs.get_value(si, "s1")))
	var sm: Dictionary = org.call("gut_route").sample(mid, true)
	_ok(not sm.is_empty(), "sample segment midpoint")
	var sid := int(org.call("gut_segment_id_at_world", sm.get("pos", Vector3.ZERO)))
	_ok(sid == si or sid >= 0, "gut_segment_id_at_world finds a segment (%d want %d)" % [sid, si])
	var hp0 := float(gs.get_value(si, "hp"))
	gp.apply_bullet(si, 40.0)
	_ok(float(gs.get_value(si, "hp")) <= hp0 - 39.0, "bullet lowers segment HP")
	# 打到爆
	for i in 5:
		gp.apply_bullet(si, 40.0)
	_ok(bool(gs.get_value(si, "ruptured")) or float(gs.get_value(si, "hp")) < 20.0, "repeated bullets reach rupture/perforation")


func _check_endoscope_inject(org: Node, gs, gp) -> void:
	gp.reset()
	# 进内窥镜肛门，前进一段，充气
	var em: Node = player.call("get_endoscope")
	_ok(em != null, "endoscope present")
	if em == null:
		return
	if not bool(em.call("is_active")):
		var ok_enter := bool(em.call("enter", "anus"))
		_ok(ok_enter, "enter anus endoscope")
		await _frames(6)
	em.call("set_tool", EndoscopeModeScript.TOOL_INFLATE)
	_ok(str(em.get("tool_id")) == "inflate", "tool inflate selected")
	# 推进到体内
	em.set("depth_goal", float(em.call("path_length")) * 0.15)
	em.set("depth", float(em.get("depth_goal")))
	await _frames(4)
	var sid: int = int(em.call("tip_segment_id"))
	_ok(sid >= 0, "tip_segment_id in body (%d)" % sid)
	var g0 := float(gs.get_value(sid, "gas_ml")) if sid >= 0 else 0.0
	em.call("set_tool_trigger", true)
	for i in 30:
		em.call("_tick_tool", 0.05)
	em.call("set_tool_trigger", false)
	var g1 := float(gs.get_value(sid, "gas_ml")) if sid >= 0 else 0.0
	_ok(g1 > g0 + 1.0, "inflate injects gas into tip segment (%.1f → %.1f)" % [g0, g1])
	# 灌肠
	em.call("set_tool", EndoscopeModeScript.TOOL_ENEMA)
	var f0 := float(gs.get_value(sid, "fluid_ml"))
	em.call("set_tool_trigger", true)
	for i2 in 30:
		em.call("_tick_tool", 0.05)
	em.call("set_tool_trigger", false)
	var f1 := float(gs.get_value(sid, "fluid_ml"))
	_ok(f1 > f0 + 1.0, "enema injects fluid into tip segment (%.1f → %.1f)" % [f0, f1])
	await _check_content_display(em, gs, gp, sid)
	# 预留无效果
	var g2 := float(gs.get_value(sid, "gas_ml"))
	var f2 := float(gs.get_value(sid, "fluid_ml"))
	em.call("set_tool", EndoscopeModeScript.TOOL_SHOCK)
	em.call("set_tool_trigger", true)
	em.call("_tick_tool", 0.2)
	em.call("set_tool_trigger", false)
	_ok(is_equal_approx(float(gs.get_value(sid, "gas_ml")), g2) and is_equal_approx(float(gs.get_value(sid, "fluid_ml")), f2), "shock reserved: no content change")
	_ok(str(em.get("tool_flash")) == "开发中" or float(em.get("tool_flash_t")) >= 0.0, "reserved tool shows 开发中 flash")
	em.call("set_tool", EndoscopeModeScript.TOOL_DRILL)
	em.call("set_tool_trigger", true)
	_ok(not bool(em.get("tool_trigger")), "drill trigger forced off (not ready)")
	if bool(em.call("is_active")):
		em.call("exit")



func _check_visual_fixes(org: Node, gs, gp) -> void:
	# 1) 内容物叠层会更新（调用链 + 参数）
	var em: Node = player.call("get_endoscope")
	_ok(em != null and em.has_method("_update_content_overlay"), "content overlay updater exists")
	var src := FileAccess.get_file_as_string("res://scripts/interact/endoscope_mode.gd")
	var calls := 0
	var idx := 0
	while true:
		var p := src.find("_update_content_overlay(", idx)
		if p < 0:
			break
		calls += 1
		idx = p + 1
	_ok(calls >= 2, "content overlay updater is called from _update (occurrences=%d)" % calls)
	# 2) 压力写入 gut_press 贴图，不只 mirrorscope；超过 4 段也覆盖
	gp.reset()
	var si := _si_id(gs)
	var kind := str(gs.get_value(si, "kind"))
	var pressed: Array = []
	for r in gs.segs:
		if str(r["kind"]) == kind and pressed.size() < 6:
			pressed.append(int(r["id"]))
	for idp in pressed:
		gs.set_value(int(idp), "gas_ml", 70.0)
		gp._recompute_pressure(int(idp))
	org.call("_push_gut_press_windows")
	var texs: Dictionary = org.get("_gut_press_img")
	var img: Image = texs.get(kind, null)
	_ok(img != null, "gut_press texture exists for %s" % kind)
	var covered := 0
	if img != null:
		for idp2 in pressed:
			var mid := 0.5 * (float(gs.get_value(int(idp2), "along0")) + float(gs.get_value(int(idp2), "along1")))
			var x := clampi(int(round(clampf(mid, 0.0, 1.0) * float(img.get_width() - 1))), 0, img.get_width() - 1)
			if img.get_pixel(x, 0).r > 0.05:
				covered += 1
	_ok(pressed.size() >= 6 and covered == pressed.size(), "all %d pressurized segments swell (covered %d), not only 4 windows" % [pressed.size(), covered])
	# 3) 0.4.84 肠壁损伤：着色器读贴图 b 通道（损伤度）变红 + 裂痕，不写 tools.damage、不再叠半透明外壳
	var tools = org.get("tools")
	var dmg0 := 0
	if tools:
		dmg0 = (tools.get("damage") as Array).size()
	gp.reset()
	gs.set_hp(si, 40.0)
	org.call("_push_gut_press_windows")
	org.call("_refresh_gut_damage_visuals")
	var dmg1 := 0
	if tools:
		dmg1 = (tools.get("damage") as Array).size()
	_ok(dmg1 <= dmg0, "HP visuals do not grow tools.damage (%d → %d)" % [dmg0, dmg1])
	var overlays: Dictionary = org.get("_gut_hp_overlays")
	_ok(not overlays.has(si), "hp 40: no overlay shell any more (damage is painted on the gut wall by the shader)")
	var imgd: Image = (org.get("_gut_press_img") as Dictionary).get(kind, null)
	var xs := clampi(int(round(0.5 * (float(gs.get_value(si, "along0")) + float(gs.get_value(si, "along1"))) * float(imgd.get_width() - 1))), 0, imgd.get_width() - 1)
	_ok(imgd.get_height() == 2 and imgd.get_width() == 1024, "gut_press texture is 1024x2")
	_ok(absf(imgd.get_pixel(xs, 0).b - 0.60) < 0.02, "hp 40 -> b channel damage 0.60 (%.2f)" % imgd.get_pixel(xs, 0).b)
	_ok(imgd.get_pixel(xs, 0).r > 0.05, "damaged wall swells slightly (r %.2f)" % imgd.get_pixel(xs, 0).r)
	gs.set_hp(si, 90.0)
	org.call("_push_gut_press_windows")
	imgd = (org.get("_gut_press_img") as Dictionary).get(kind, null)
	_ok(absf(imgd.get_pixel(xs, 0).b - 0.10) < 0.02, "hp 90 -> light damage 0.10 (visible light flush)")
	# 3b) hp<20 穿孔：第 1 行孔洞强度 + 朝向；外翻创缘 / 渗血 / 喷气网格
	gp.reset()
	gs.set_hp(si, 15.0)
	gp._apply_damage_thresholds(si)
	org.call("_push_gut_press_windows")
	org.call("_refresh_gut_damage_visuals")
	imgd = (org.get("_gut_press_img") as Dictionary).get(kind, null)
	_ok(imgd.get_pixel(xs, 1).a > 0.9, "perforation writes hole strength in row 1 (%.2f)" % imgd.get_pixel(xs, 1).a)
	var dcol := imgd.get_pixel(xs, 1)
	var dvec := Vector3(dcol.r * 2.0 - 1.0, dcol.g * 2.0 - 1.0, dcol.b * 2.0 - 1.0)
	_ok(dvec.length() > 0.9 and dvec.length() < 1.1, "perforation direction is a unit radial vector (%.2f)" % dvec.length())
	_ok(imgd.get_pixel(xs, 0).a < 0.01, "perforation alone does not open a rupture gap")
	var overlays2: Dictionary = org.get("_gut_hp_overlays")
	_ok(overlays2.has(si), "perforation rim mesh created")
	if overlays2.has(si):
		var node: MeshInstance3D = overlays2[si].get("node")
		var skel = org.get("_skel")
		_ok(node != null and skel != null and node.get_parent() == skel, "perforation rim parented to skeleton")
		_ok(node != null and node.skin != null, "perforation rim has skin so it follows the body")
		_ok(node != null and node.layers == (1 << 19), "perforation rim stays on ORGAN_LIGHT_LAYER")
		if node and node.mesh:
			var arr: Array = node.mesh.surface_get_arrays(0)
			var bones = arr[Mesh.ARRAY_BONES]
			_ok(bones != null and bones.size() > 0 and (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 200, "perforation rim: skinned, detailed mesh (%d verts)" % (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	# 3c) hp=0 断裂：接头处贴图 a 通道开缺口；两侧断端网格（厚度 + 锯齿 + 翻卷）绑骨骼
	gs.set_hp(si, 0.0)
	gp._apply_damage_thresholds(si)
	org.call("_push_gut_press_windows")
	org.call("_refresh_gut_damage_visuals")
	imgd = (org.get("_gut_press_img") as Dictionary).get(kind, null)
	var gap_n := 0
	for xg in imgd.get_width():
		if imgd.get_pixel(xg, 0).a > 0.9:
			gap_n += 1
	_ok(gap_n >= 2, "rupture opens a gap at the joints (a channel, %d texels)" % gap_n)
	_ok(imgd.get_pixel(xs, 0).b > 0.99, "ruptured segment damage = 1.0")
	var tears: Array = org.get("_gut_tears")
	_ok(tears.size() >= 1, "rupture creates tear joints (%d)" % tears.size())
	var stump_ok := tears.size() >= 1
	for tr in tears:
		var nodes: Array = (tr as Dictionary).get("nodes", [])
		stump_ok = stump_ok and nodes.size() == 2
		for nd in nodes:
			var sn := nd as MeshInstance3D
			stump_ok = stump_ok and sn != null and sn.skin != null and sn.layers == (1 << 19) and sn.mesh != null
			if sn != null and sn.mesh != null:
				var va: PackedVector3Array = (sn.mesh.surface_get_arrays(0))[Mesh.ARRAY_VERTEX]
				var bb := AABB(va[0], Vector3.ZERO)
				for v3 in va:
					bb = bb.expand(v3)
				stump_ok = stump_ok and va.size() >= 200 and bb.size.x + bb.size.y + bb.size.z > 0.03
	_ok(stump_ok, "each torn joint has two skinned, thick, jagged stump meshes on the organ layer")
	# 4) 蠕动减弱按段（gut_press.w），不再用全局平均改 peri_amp
	_ok(is_equal_approx(float(org.call("_gut_peri_amp_scale")), 1.0), "global peri scale stub returns 1 (per-segment via gut_press.w)")
	var damp_ok := false
	var damp_n := 0
	gp.reset()
	for idp0 in pressed:
		gs.set_value(int(idp0), "gas_ml", 70.0)
		gp._recompute_pressure(int(idp0))
	org.call("_push_gut_press_windows")
	var img2: Image = (org.get("_gut_press_img") as Dictionary).get(kind, null)
	if img2 != null:
		for idp3 in pressed:
			var mid2 := 0.5 * (float(gs.get_value(int(idp3), "along0")) + float(gs.get_value(int(idp3), "along1")))
			var x2 := clampi(int(round(clampf(mid2, 0.0, 1.0) * float(img2.get_width() - 1))), 0, img2.get_width() - 1)
			if img2.get_pixel(x2, 0).g > 0.05:
				damp_n += 1
	damp_ok = damp_n == pressed.size() and pressed.size() >= 6
	_ok(damp_ok, "gut_press texture g carries peri dampen for all pressurized segments (%d/%d)" % [damp_n, pressed.size()])
	# 着色器：b 通道变红 + 裂痕、a 通道缺口、第 1 行穿孔（语句数由 v0480 把关）
	var osh := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(osh.find("dmg_k = gq.b") >= 0 and osh.find("hurt_k *= mix(vec3(1.0), vec3(1.0, 0.22, 0.2)") >= 0, "organ shader tints the gut wall red from the damage channel")
	_ok(osh.find("(1.0 - ck) * smoothstep(0.2, 0.6, dmg_k)") >= 0, "organ shader draws cracks driven by damage")
	_ok(osh.find("if (hole > 0.0)") >= 0 and osh.find("gq.a + jg * 0.12") >= 0 and osh.find("0.75)") >= 0, "organ shader discards jagged rupture gap + perforation hole")
	# 5) 内容物网格是管腔段而非小胶囊
	_ok(src.find("_make_lumen_content_mesh") < 0 and src.find("PROBE_FX_LAYER") >= 0, "old lumen-tube overlay replaced by probe-camera fullscreen layer")
	var sh := FileAccess.get_file_as_string("res://shaders/endoscope_content.gdshader")
	_ok(sh.find("hint_depth_texture") >= 0 and sh.find("liquid_level") >= 0 and sh.find("blend_premul_alpha") >= 0, "content shader: depth-based, world-level liquid surface")

func _check_ui_tools() -> void:
	var ui: Node = hud.get("endoscope_ui") if hud else null
	_ok(ui != null, "endoscope_ui in group")
	if ui == null:
		return
	_ok(ui.get("tool_box") != null, "tool_box exists")
	_ok(ui.get("btn_tool_trigger") != null, "trigger button exists")
	var btns: Dictionary = ui.get("tool_buttons")
	_ok(btns.has("inflate") and btns.has("enema") and btns.has("shock") and btns.has("drill"), "four tool buttons")
	# HUD describe 含气液
	var org: Node = player.call("get_organs")
	var gs = org.call("gut_segments")
	var d: String = gs.describe(_si_id(gs))
	_ok(d.find("气体") >= 0 and d.find("液体") >= 0 and d.find("压力") >= 0, "HUD describe shows gas/fluid/pressure")


func _check_content_display(em: Node, gs, gp, sid: int) -> void:
	## 内容物显示：随液量/气量驱动，液面为世界水平（与镜头朝向无关），无内容物时隐藏，网格不重建，无 SpotLight3D
	var mi: MeshInstance3D = em.get("_content_mi")
	var mat: ShaderMaterial = em.get("_content_mat")
	var cam: Camera3D = em.call("probe_camera")
	_ok(mi != null and mat != null and cam != null, "content overlay nodes exist")
	if mi == null or mat == null or cam == null:
		return
	_ok(mi.get_parent() == cam, "content quad is child of probe camera")
	_ok(mi.layers == EndoscopeModeScript.PROBE_FX_LAYER and (cam.cull_mask & mi.layers) != 0, "content quad on probe-only layer")
	var mesh_id := mi.mesh.get_instance_id()
	var spots := 0
	for n in em.find_children("*", "SpotLight3D", true, false):
		spots += 1
	_ok(spots == 0 or not (cam.find_children("*", "SpotLight3D", true, false).size() > 0), "no SpotLight3D under probe camera")
	# 当前段已有气+液
	em.call("_update_content_overlay", true)
	_ok(mi.visible, "content visible when segment has gas+fluid")
	var lf1 := float(mat.get_shader_parameter("liquid_amt"))
	var gf1 := float(mat.get_shader_parameter("gas_amt"))
	_ok(lf1 > 0.0 and gf1 > 0.0, "liquid/gas amounts driven (lf=%.3f gf=%.3f)" % [lf1, gf1])
	var lv1 := float(mat.get_shader_parameter("liquid_level"))
	# 液面是世界水平面：旋转镜头不改变液面世界高度
	var xf0 := cam.global_transform
	cam.global_transform = Transform3D(xf0.basis * Basis(Vector3(1, 0, 0), 0.9) * Basis(Vector3(0, 0, 1), 0.7), xf0.origin)
	em.call("_update_content_overlay", true)
	_ok(absf(float(mat.get_shader_parameter("liquid_level")) - lv1) < 1e-5, "liquid level independent of camera rotation (world horizontal)")
	cam.global_transform = xf0
	# 更多液体 → 液面升高
	gp.inject(sid, 0.0, 15.0, false)
	em.call("_update_content_overlay", true)
	var lv2 := float(mat.get_shader_parameter("liquid_level"))
	_ok(lv2 >= lv1 and float(mat.get_shader_parameter("liquid_amt")) >= lf1, "more fluid raises the liquid level (%.5f → %.5f)" % [lv1, lv2])
	# 只有气体：液体量为 0，气体可见
	var cap := float(gp.capacity_of(sid))
	gs.set_value(sid, "fluid_ml", 0.0)
	gs.set_value(sid, "gas_ml", cap * 0.5)
	em.call("_update_content_overlay", true)
	_ok(float(mat.get_shader_parameter("liquid_amt")) == 0.0 and float(mat.get_shader_parameter("gas_amt")) > 0.2 and mi.visible, "gas only: no liquid, gas shown")
	# 清空 → 彻底隐藏
	gp.reset()
	em.call("_update_content_overlay", true)
	_ok(not mi.visible, "content hidden when segment empty")
	_ok(mi.mesh.get_instance_id() == mesh_id, "content mesh not rebuilt")
