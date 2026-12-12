extends "res://scripts/tests/v0468_check.gd"
## t144u：黏膜着色器预算 / 参数 / 贴图（HANDOFF §7.14「着色器预算」）。
## 背景：0.4.70 真机脏器整体不显示，根因 = organ.gdshader 因小肠黏膜变大（展开后约 1315 条语句，0.4.69 是 1215），
## 第一次出现 SpotLight3D 时 Mobile Vulkan 编不过那份特化管线。所以这里把「展开后的语句数 / 超越函数 / 循环 / varying / render_mode」
## 钉成上限，谁再往 organ.gdshader 里加东西会在这里失败——先想办法删别的，或者改成贴图 / uniform。
##   1) 预算：organ.gdshader（展开 include）语句数 ≤ 1335（0.4.81 起含 gut_press 压力扩张；无聚光灯路径；原 0.4.70 天花板 1315）、黏膜 include ≤ 75 条语句 / ≤ 6 个超越函数 /
##      无循环 / 无 light() / 无 vertex() / 无 render_mode / 无 varying；organ.gdshader 只有一行 render_mode、varying ≤ 9、无 SpotLight 相关改动；
##   2) FP16 / NaN 防护仍在：light() 的 h2 > 1e-6、黏膜法线扰动的 n2 / 点积 / 导数行列式保护；
##   3) 各器官参数表一致（贴图平铺不接缝：mucosa_circ = 整数 × tile 且是 4 的倍数；纵向皱襞 circ / period 为整数；经典小肠 micro = 0）；
##   4) 黏膜微细节贴图 128×128 RGBA8、上下 / 左右无缝、斜率均值 ≈ 0、遮罩有对比；
##   5) 场景启动时没有任何 SpotLight3D（HANDOFF §12.11：聚光灯首次出现就是 0.4.70 脏器消失的触发条件）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0480_mucosa_budget_check.gd
const Params := preload("res://scripts/organs/gut_mucosa_params.gd")
const MAX_STMTS := 1335
const MAX_INC_STMTS := 75
const MAX_INC_TRANS := 6
const MAX_VARYINGS := 9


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
		out += line + "\n"
	return out


func _strip(src: String) -> String:
	var out := ""
	for line in src.split("\n"):
		var i := line.find("//")
		out += (line.substr(0, i) if i >= 0 else line) + "\n"
	return out


func _count(src: String, pat: String) -> int:
	var rx := RegEx.new()
	rx.compile(pat)
	return rx.search_all(src).size()


func _run() -> void:
	# 1) 预算
	var full := _strip(_expanded("res://shaders/organ.gdshader"))
	var inc := _strip(FileAccess.get_file_as_string("res://shaders/gut_mucosa.gdshaderinc"))
	var stmts := full.count(";")
	var inc_stmts := inc.count(";")
	var trans := _count(inc, "\\b(sin|cos|log|pow|exp|sqrt|inversesqrt|tan|atan)\\(")
	print("v0480: organ.gdshader expanded statements=", stmts, " (0.4.69: 1215, 0.4.70: 1315) mucosa include statements=", inc_stmts, " transcendental=", trans)
	_ok(stmts <= MAX_STMTS, "organ.gdshader expanded statements %d <= %d (0.4.81 gut_press ceiling)" % [stmts, MAX_STMTS])
	_ok(inc_stmts <= MAX_INC_STMTS, "mucosa include statements %d <= %d" % [inc_stmts, MAX_INC_STMTS])
	_ok(trans <= MAX_INC_TRANS, "mucosa include transcendental calls %d <= %d" % [trans, MAX_INC_TRANS])
	_ok(_count(inc, "\\b(for|while)\\s*\\(") == 0, "mucosa include has no loops")
	_ok(_count(inc, "\\b(pow|log|exp)\\(") == 0, "mucosa include uses no pow / log / exp")
	_ok(inc.find("void light()") < 0 and inc.find("void vertex()") < 0 and inc.find("render_mode") < 0 and _count(inc, "(?m)^\\s*varying") == 0, "mucosa include: no light() / vertex() / render_mode / varying")
	_ok(_count(inc, "\\btexture\\(") == 2, "mucosa include: exactly two texture fetches (%d)" % _count(inc, "\\btexture\\("))
	var org_src := _strip(FileAccess.get_file_as_string("res://shaders/organ.gdshader"))
	_ok(_count(org_src, "(?m)^\\s*render_mode") == 1, "organ.gdshader keeps one render_mode line (no new variants)")
	_ok(_count(full, "(?m)^\\s*varying") <= MAX_VARYINGS, "varyings %d <= %d" % [_count(full, "(?m)^\\s*varying"), MAX_VARYINGS])
	_ok(_count(full, "\\bfor\\s*\\(") <= 9, "loops in organ shader stay <= 9 (%d)" % _count(full, "\\bfor\\s*\\("))
	# 2) 防护
	_ok(full.find("h2 > 1e-6") >= 0 and full.find("inversesqrt(h2)") >= 0, "organ light() keeps the V+L guard")
	_ok(inc.find("n2 > 1e-6 && n2 < 1e6") >= 0 and inc.find("dot(nn, nrm) > 0.15") >= 0 and inc.find("abs(det) > 1e-9") >= 0 and inc.find("lu > 1e-10") >= 0 and inc.find("lv > 1e-10") >= 0, "mucosa normal perturbation: finite / degenerate / derivative guards")
	_ok(inc.find("clamp(ms.x") >= 0 and inc.find("clamp(ms.y") >= 0 and inc.find("max(mucosa_len, 1.0)") >= 0, "mucosa slopes clamped, divisions guarded")
	_ok(org_src.find("c = max(c, vec3(0.0));") >= 0, "organ.gdshader still sanitises the final colour")

	# 3) 参数表
	for kind in Params.KINDS:
		for classic in [false, true]:
			if classic and kind != "small_intestine":
				continue
			var p: Dictionary = Params.params(kind, classic)
			var tile := float(p["mucosa_tile"])
			var circ := float(p["mucosa_circ"])
			var n := circ / tile
			_ok(absf(n - roundf(n)) < 1e-3 and int(roundf(n)) % 4 == 0, "%s%s: circ %.1f = %d tiles of %.1f mm (multiple of 4 -> seamless)" % [kind, " (classic)" if classic else "", circ, int(roundf(n)), tile])
			if float(p["mucosa_axis"]) > 0.5:
				var per: float = (p["fold_period"] as Vector2).x
				var folds := circ / per
				_ok(absf(folds - roundf(folds)) < 1e-3, "%s: %d longitudinal folds around the lumen" % [kind, int(roundf(folds))])
			var fh: Vector2 = p["fold_height"]
			var fp: Vector2 = p["fold_period"]
			_ok(fh.x > 0.0 and fh.x <= 3.0 and fh.y > 0.0 and fp.x >= 4.0 and fp.y <= 30.0, "%s: fold height / period in a sane range" % kind)
			var wet := float(p["mucosa_wet"])
			var film := float(p["mucosa_film"])
			_ok(wet >= 0.0 and wet <= 1.0 and film >= 0.0 and film <= 1.0, "%s: wet %.2f / film %.2f in 0..1" % [kind, wet, film])
			var col: Color = p["mucosa_color"]
			_ok(col.r > col.g and col.g > col.b, "%s: pink / salmon hue" % kind)
	_ok(absf(float(Params.params("small_intestine", true)["mucosa_micro"])) < 1e-6, "classic small intestine: no micro detail (UV atlas)")
	_ok(float(Params.params("small_intestine", false)["mucosa_micro"]) > 0.3 and float(Params.params("stomach")["mucosa_micro"]) < 0.0 and float(Params.params("colon")["mucosa_micro"]) < 0.0, "villi (SI) bulge, gastric / colonic pits dent")
	_ok(Params.params("uterus").is_empty() and Params.params("bladder").is_empty() and Params.params("vagina").is_empty(), "non-digestive kinds have no mucosa parameters")

	# 4) 贴图
	var tex: Texture2D = Params.MICRO_TEX
	_ok(tex != null and tex.get_width() == 128 and tex.get_height() == 128, "mucosa_micro is 128x128")
	var img := Image.load_from_file("res://assets/organs/mucosa_micro.png")
	_ok(img != null and img.get_format() == Image.FORMAT_RGBA8, "mucosa_micro.png is RGBA8")
	if img != null:
		var w := img.get_width()
		var h := img.get_height()
		var edge_x := 0.0
		var edge_y := 0.0
		var in_x := 0.0
		var in_y := 0.0
		var sr := 0.0
		var sg := 0.0
		var amin := 255.0
		var amax := 0.0
		for y in h:
			for x in w:
				var c := img.get_pixel(x, y)
				var cx := img.get_pixel((x + 1) % w, y)
				var cy := img.get_pixel(x, (y + 1) % h)
				var dx := absf(c.r - cx.r) + absf(c.g - cx.g) + absf(c.b - cx.b) + absf(c.a - cx.a)
				var dy := absf(c.r - cy.r) + absf(c.g - cy.g) + absf(c.b - cy.b) + absf(c.a - cy.a)
				if x == w - 1:
					edge_x += dx
				else:
					in_x += dx
				if y == h - 1:
					edge_y += dy
				else:
					in_y += dy
				sr += c.r
				sg += c.g
				amin = minf(amin, c.a)
				amax = maxf(amax, c.a)
		edge_x /= float(h)
		edge_y /= float(w)
		in_x /= float((w - 1) * h)
		in_y /= float(w * (h - 1))
		_ok(edge_x <= 2.0 * in_x + 0.02 and edge_y <= 2.0 * in_y + 0.02, "texture wraps seamlessly (edge diff %.3f / %.3f vs interior %.3f / %.3f)" % [edge_x, edge_y, in_x, in_y])
		var n2 := float(w * h)
		_ok(absf(sr / n2 - 0.5) < 0.03 and absf(sg / n2 - 0.5) < 0.03, "slope channels average ~0 (%.3f, %.3f)" % [sr / n2, sg / n2])
		_ok(amax - amin > 0.6, "mucus mask has contrast (%.2f..%.2f)" % [amin, amax])

	# 5) 场景里没有 SpotLight3D（启动时）
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	var spots := main.find_children("*", "SpotLight3D", true, false)
	_ok(spots.is_empty(), "no SpotLight3D in the scene at startup (%d)" % spots.size())
	print("v0480_mucosa_budget_check: fails=", fails)
	quit(1 if fails > 0 else 0)
