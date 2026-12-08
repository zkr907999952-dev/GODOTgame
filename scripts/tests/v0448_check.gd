extends "res://scripts/tests/v0452_check.gd"
## 0.4.48 肠段分节框架：段划分 / 命名 / 与路线映射 / 属性读写 / 生命值配色 / 互动面板「肠段状态」矩阵。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0448_check.gd

const GutSegs := preload("res://scripts/organs/gut_segments.gd")
const GutRouteScript := preload("res://scripts/organs/gut_route.gd")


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
		print("v0448_check: fails=", fails)
		quit(1)
		return
	var org: Node = player.call("get_organs")
	var gs = org.call("gut_segments")
	_ok(gs != null and gs.ok, "gut segments built from the route")
	if gs != null and gs.ok:
		_check_layout(org, gs)
		_check_props(gs)
		_check_colors()
		await _check_panel(org, gs)
	print("v0448_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_layout(org: Node, gs) -> void:
	var gr = org.call("gut_route")
	var n_s: int = gs.count("small_intestine")
	var n_c: int = gs.count("colon")
	print("v0448 segments: small=%d colon=%d total=%d" % [n_s, n_c, gs.count()])
	_ok(n_s >= 20 and n_c >= 6 and n_c <= n_s / 2, "small intestine is split denser than the colon (%d vs %d)" % [n_s, n_c])
	# 顺序：从小肠入口到肛管，路线段名顺序 = GutRoute.SEG_ORDER 且与路线一一对应
	var seen: Array = []
	var last_s := -1.0
	var mono := true
	var contiguous := true
	var prev_s1 := 0.0
	for r in gs.segs:
		if seen.is_empty() or seen[seen.size() - 1] != r["route_seg"]:
			seen.append(r["route_seg"])
		if float(r["s0"]) < last_s - 1e-6:
			mono = false
		last_s = float(r["s0"])
		if absf(float(r["s0"]) - prev_s1) > 0.012 and int(r["id"]) > 0:
			contiguous = false
		prev_s1 = float(r["s1"])
	_ok(seen == GutRouteScript.SEG_ORDER, "segment order follows the route order duodenum -> anus (%s)" % str(seen))
	_ok(mono, "segment arc positions increase from the small-intestine inlet to the anus")
	_ok(contiguous, "segments tile the route without gaps")
	# 命名：解剖名词 + 序号，每个名词内从 1 起、连续
	var names: PackedStringArray = gs.names()
	var uniq := {}
	for nm in names:
		uniq[nm] = true
	_ok(uniq.size() == names.size(), "segment names are unique")
	_ok(names[0] == "十二指肠球部1" and names[names.size() - 1] == "肛管1", "first/last segment names (%s .. %s)" % [names[0], names[names.size() - 1]])
	_ok(gs.id_of("空肠1") >= 0 and gs.id_of("回肠1") >= 0 and gs.id_of("升结肠1") >= 0 and gs.id_of("直肠1") >= 0, "jejunum / ileum / ascending colon / rectum are named with numbers")
	var ok_num := true
	for seg_name in GutRouteScript.SEG_ORDER:
		var ids: Array = gs.ids_of_route_seg(seg_name)
		for k in ids.size():
			var want := "%s%d" % [GutRouteScript.SEG_LABEL[seg_name], k + 1]
			if str(gs.get_value(ids[k], "name")) != want:
				ok_num = false
	_ok(ok_num, "numbering restarts at 1 for every anatomical name and runs in order")
	# 路线映射：按弧长 / along 反查
	var mid: Dictionary = gr.call("sample", gr.call("length") * 0.5, false)
	var id_mid: int = gs.id_at_arc(gr.call("length") * 0.5)
	_ok(id_mid >= 0 and gs.get_value(id_mid, "route_seg") == str(mid.get("seg")), "id_at_arc agrees with GutRoute.sample segment (%s)" % str(mid.get("seg")))
	var ia: int = gs.id_at_along("small_intestine", 0.5)
	_ok(ia >= 0 and gs.get_value(ia, "kind") == "small_intestine", "id_at_along finds a small-intestine segment")


func _check_props(gs) -> void:
	var id: int = gs.id_of("空肠3")
	var r: Dictionary = gs.record(id)
	_ok(float(r["hp"]) == 100.0 and float(r["pressure"]) == 0.0 and not r["ruptured"] and not r["perforated"] and r["content"] == "empty", "default segment state: hp 100, no pressure, intact, empty")
	var rev := int(gs.revision)
	var sig := [0]
	gs.changed.connect(func(i): sig[0] = i)
	_ok(gs.set_hp(id, 37.5) and float(gs.get_value(id, "hp")) == 37.5, "hp is writable and readable")
	_ok(int(gs.revision) > rev and sig[0] == id, "writes bump the revision and emit changed")
	gs.set_value(id, "hp", 250.0)
	_ok(float(gs.get_value(id, "hp")) == 100.0, "hp is clamped to 0..100")
	gs.set_value(id, "pressure", 64.0)
	gs.set_value(id, "ruptured", true)
	gs.set_value(id, "perforated", true)
	gs.set_value(id, "content", "gas")
	_ok(float(gs.get_value(id, "pressure")) == 64.0 and gs.get_value(id, "ruptured") == true and gs.get_value(id, "perforated") == true and gs.get_value(id, "content") == "gas", "pressure / ruptured / perforated / content are writable")
	_ok(not gs.set_value(id, "content", "lava") and gs.get_value(id, "content") == "gas", "invalid content state is rejected")
	_ok(not gs.set_value(id, "nope", 1) and not gs.set_value(9999, "hp", 1), "unknown field / id is rejected")
	gs.set_extra(id, "bleed", 3)
	_ok(int(gs.get_extra(id, "bleed", 0)) == 3, "reserved extra dictionary works")
	var other: int = gs.id_of("空肠4")
	_ok(float(gs.get_value(other, "hp")) == 100.0 and gs.get_value(other, "content") == "empty", "other segments are not touched")
	gs.reset()
	_ok(float(gs.get_value(id, "hp")) == 100.0 and gs.get_value(id, "ruptured") == false and (gs.get_value(id, "extra") as Dictionary).is_empty(), "reset restores the defaults")


func _check_colors() -> void:
	var g100: Color = GutSegs.hp_color(100.0)
	var g0: Color = GutSegs.hp_color(0.0)
	_ok(g100.g > g100.r and g100.g > g100.b, "hp 100 is green")
	_ok(g0.r > g0.g and g0.r > g0.b, "hp 0 is red")
	var y: Color = GutSegs.hp_color(66.0)
	var o: Color = GutSegs.hp_color(33.0)
	_ok(y.r > 0.8 and y.g > 0.7, "hp 66 is yellow")
	_ok(o.r > 0.9 and o.g > 0.4 and o.g < 0.65, "hp 33 is orange")
	# 色相随生命值单调（红 0 → 绿 ~0.37）
	var mono := true
	var last_h := -1.0
	for hp in range(0, 101, 5):
		var h: float = GutSegs.hp_color(float(hp)).h
		if h < last_h - 1e-4:
			mono = false
		last_h = h
	_ok(mono, "hue runs red -> orange -> yellow -> green monotonically as hp rises")


func _check_panel(org: Node, gs) -> void:
	var tgl := hud.find_child("GutSegToggle", true, false) as CheckButton
	_ok(tgl != null, "interaction panel has the gut-segment status toggle")
	if tgl == null:
		return
	tgl.button_pressed = true
	await _frames(3)
	var panel := hud.find_child("GutSegPanel", true, false) as Control
	_ok(panel != null and panel.visible, "segment panel opens from the interaction panel")
	var gsm := hud.find_child("GutSegGridSmall", true, false) as GridContainer
	var gco := hud.find_child("GutSegGridColon", true, false) as GridContainer
	_ok(gsm != null and gco != null and gsm != gco, "small and large intestine have separate grids")
	if gsm == null or gco == null:
		return
	var gdu := hud.find_child("GutSegGridDuo", true, false) as GridContainer
	_ok(gdu != null and gdu != gsm and gdu.get_child_count() == gs.count_group("duodenum") and gdu.get_child_count() >= 4, "duodenum has its own group (%d squares)" % (gdu.get_child_count() if gdu else -1))
	_ok(gsm.get_child_count() == gs.count_group("small_intestine") and gco.get_child_count() == gs.count("colon"), "one square per segment (%d + %d)" % [gsm.get_child_count(), gco.get_child_count()])
	_ok(gdu != null and gdu.get_child_count() + gsm.get_child_count() == gs.count("small_intestine"), "duodenum + jejunum/ileum groups add up to the whole small intestine")
	_ok(gsm.columns >= 3 and gco.columns >= 3, "squares are laid out as a matrix (%d / %d columns)" % [gsm.columns, gco.columns])
	var id: int = gs.id_of("回肠2")
	var cell := hud.find_child("Seg_%d" % id, true, false) as Button
	_ok(cell != null and cell.text.find("回肠2") >= 0, "each square carries its segment name")
	if cell == null:
		return
	var c100 := _cell_color(cell)
	gs.set_hp(id, 0.0)
	await _frames(2)
	var c0 := _cell_color(cell)
	_ok(c100.g > c100.r and c0.r > c0.g, "square colour follows hp (green at 100, red at 0)")
	gs.set_hp(id, 50.0)
	await _frames(2)
	var c50 := _cell_color(cell)
	_ok(c50.r > 0.85 and c50.g > 0.5, "mid hp shows yellow/orange (%s)" % str(c50))
	gs.reset()
	tgl.button_pressed = false
	await _frames(2)
	_ok(not panel.visible, "segment panel closes")


func _cell_color(b: Button) -> Color:
	var sb := b.get_theme_stylebox("normal") as StyleBoxFlat
	return sb.bg_color if sb != null else Color.BLACK
