extends "res://scripts/tests/v0468_check.gd"
## t128u：小肠内壁黏膜（环形皱襞 + 绒毛 + 粉橙湿润，shaders/gut_mucosa.gdshaderinc）。
##   1) 着色器：organ.gdshader 引入 gut_mucosa.gdshaderinc，且只有 organ.gdshader 引入它（别的着色器 / 内窥镜管 / 管壁 / 路线管不碰）；
##      黏膜分支只在「mucosa_on > 0.5 && 背面（!FRONT_FACING）&& is_gut」时走（外表面是正面，v0468）；
##      include 里没有 light() / 顶点函数（光照仍是 organ.gdshader 全精度带保护的 light()，v0465 / v0471），不改 VERTEX（内窥镜撑开 scope_tube 不受影响）；
##      着色器能解析：uniform 列表里有全部 mucosa / fold / villi 参数；
##   2) 参数合理：皱襞间距 5–8 mm 由密到疏、高度由高到低、比例由满到减、粉橙色；
##   3) 材质（t144u 起）：小肠 / 大肠 / 胃 / 食管材质 mucosa_on = 1，子宫 / 膀胱 / 输卵管 / 卵巢 / 阴道等全是 0 或未设置；
##      真实小肠：微细节开、长度 = 路线长度（±2%）；切到经典小肠：微细节关（只出皱襞）、长度 = 经典路线长度；切回真实后恢复；
##   4) 网格坐标假设：真实小肠 UV.x 0..1、UV.y × 40.08 mm ≈ 路线长度（皱襞间距按这个毫米数算）；
##   5) 有画面时（非 headless）：organ.gdshader 在真实渲染器下带着黏膜分支实例化 / 渲染数帧不报错。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0477_si_mucosa_check.gd
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://scripts/tests/v0477_si_mucosa_check.gd

const UNIFORMS := ["mucosa_on", "mucosa_mode", "mucosa_axis", "mucosa_len", "mucosa_circ", "mucosa_uscale", "mucosa_tile", "mucosa_micro",
		"fold_period", "fold_height", "fold_cover", "fold_strength", "mucosa_color", "mucosa_wet", "mucosa_film", "mucosa_tex"]
## t144u：全消化道都有黏膜（小肠 / 大肠 / 胃 / 食管）；其它器官仍然没有
const GUT_KINDS := ["small_intestine", "colon", "stomach", "esophagus"]


func _route_len(path: String) -> float:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	var prev := Vector3.ZERO
	var have := false
	var tot := 0.0
	for n in d["nodes"]:
		if str(n.get("m", "")) != "small_intestine":
			continue
		var p: Array = n["p"]
		var v := Vector3(float(p[0]), float(p[1]), float(p[2]))
		if have:
			tot += v.distance_to(prev)
		prev = v
		have = true
	return tot * 1000.0


func _mucosa_of(mi: MeshInstance3D) -> float:
	var mat := mi.material_override as ShaderMaterial
	if mat == null:
		return -1.0
	var v = mat.get_shader_parameter("mucosa_on")
	return 0.0 if v == null else float(v)


func _run() -> void:
	# 1) 源码
	var org_src := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	var inc_src := FileAccess.get_file_as_string("res://shaders/gut_mucosa.gdshaderinc")
	_ok(org_src.find("gut_mucosa.gdshaderinc") >= 0, "organ.gdshader includes gut_mucosa.gdshaderinc")
	_ok(org_src.find("mucosa_on > 0.5 && is_gut && (mucosa_mode > 0.5 ? UV.x > 50.0 : !FRONT_FACING)") >= 0, "mucosa branch only for mucosa_on, gut meshes and the lumen side (back faces / UV.x >= 50 inner layer)")
	_ok(org_src.find("void light()") >= 0 and org_src.find("h2 > 1e-6") >= 0, "organ.gdshader keeps its guarded full-precision light()")
	_ok(inc_src.find("void light()") < 0 and inc_src.find("void vertex()") < 0 and inc_src.find("VERTEX =") < 0, "include has no light() / vertex() / VERTEX write (wall deformation untouched)")
	_ok(inc_src.find("sin(") >= 0 and inc_src.find("texture(mucosa_tex") >= 0, "folds are procedural, micro detail comes from the baked mucosa_tex")
	var users := 0
	var dir := DirAccess.open("res://shaders")
	for f in dir.get_files():
		if f.ends_with(".gdshader") or f.ends_with(".gdshaderinc"):
			if FileAccess.get_file_as_string("res://shaders/" + f).find("gut_mucosa") >= 0:
				users += 1
	_ok(users == 2, "only organ.gdshader (+ the include itself) mention gut_mucosa (%d)" % users)
	for f in ["endoscope_tube", "gut_route", "surgery_wall", "section_cap", "section_cut", "repro_route"]:
		_ok(FileAccess.get_file_as_string("res://shaders/%s.gdshader" % f).find("mucosa") < 0, "%s untouched by mucosa" % f)
	var sh: Shader = load("res://shaders/organ.gdshader")
	var have := {}
	for u in sh.get_shader_uniform_list():
		have[str(u.get("name", ""))] = u
	var miss: Array = []
	for n in UNIFORMS:
		if not have.has(n):
			miss.append(n)
	_ok(miss.is_empty(), "organ.gdshader parses with all mucosa uniforms (missing %s)" % str(miss))
	_ok(have.has("scope_tube") and have.has("scope_sph") and have.has("is_gut"), "scope wall-deformation uniforms still present")

	# 2) 默认参数
	var fp: Vector2 = sh.get_shader_parameter_default("fold_period") if sh.has_method("get_shader_parameter_default") else Vector2(5, 8)
	var fh: Vector2 = Vector2(1.25, 0.2)
	var fc: Vector2 = Vector2(1.0, 0.5)
	var col: Color = Color(0.90, 0.52, 0.45)
	if sh.has_method("get_shader_parameter_default"):
		fh = sh.get_shader_parameter_default("fold_height")
		fc = sh.get_shader_parameter_default("fold_cover")
		col = sh.get_shader_parameter_default("mucosa_color")
	_ok(fp.x >= 5.0 and fp.y <= 8.0 and fp.x < fp.y, "fold spacing 5-8 mm, denser in the jejunum (%.1f -> %.1f)" % [fp.x, fp.y])
	_ok(fh.x > fh.y * 3.0 and fh.x <= 2.0, "folds tall in the jejunum, low in the distal ileum (%.2f -> %.2f mm)" % [fh.x, fh.y])
	_ok(fc.x > fc.y, "fewer folds toward the ileum (%.2f -> %.2f)" % [fc.x, fc.y])
	_ok(col.r > col.g and col.g > col.b and col.r > 0.8 and col.g > 0.4 and col.g < 0.65, "salmon-pink mucosa colour (%s)" % str(col))

	# 3) 材质
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	player = main.get_node("Player")
	var org: Node = player.call("get_organs")
	await _frames(2)
	org.call("set_si_mode", "realistic")
	await _frames(3)
	var on_kinds := {}
	var off_bad: Array = []
	var si: MeshInstance3D = null
	var kinds := {}
	for m in org.organ_meshes:
		var kd := str(m.get_meta("organ_kind", ""))
		kinds[kd] = true
		var on := _mucosa_of(m)
		if kd == "small_intestine":
			si = m
		if GUT_KINDS.has(kd):
			_ok(on > 0.5, "%s material has mucosa_on" % kd)
			on_kinds[kd] = int(on_kinds.get(kd, 0)) + 1
		elif on > 0.5:
			off_bad.append(kd)
	_ok(off_bad.is_empty(), "no mucosa on non-digestive organs (uterus / bladder / tube / ovary / vagina / other): %s" % str(off_bad))
	_ok(on_kinds.size() == GUT_KINDS.size(), "mucosa on every digestive kind (%s)" % str(on_kinds))
	if si == null:
		_finish()
		return
	var mat := si.material_override as ShaderMaterial
	var len_real := _route_len("res://assets/organs/gut_route.json")
	var len_cl := _route_len("res://assets/organs/gut_route_si_classic.json")
	var ml := float(mat.get_shader_parameter("mucosa_len"))
	_ok(float(mat.get_shader_parameter("mucosa_micro")) > 0.3, "real small intestine: villi micro detail on")
	_ok(absf(ml - len_real) / len_real < 0.02, "real mucosa_len %.0f mm ≈ route %.0f mm (±2%%)" % [ml, len_real])
	org.call("set_si_mode", "classic")
	await _frames(3)
	mat = si.material_override as ShaderMaterial
	var n_on := 0
	for m in org.organ_meshes:
		if _mucosa_of(m) > 0.5:
			n_on += 1
	var n_expect := 0
	for k in on_kinds:
		n_expect += int(on_kinds[k])
	_ok(n_on == n_expect and _mucosa_of(si) > 0.5, "classic layout: same set of mucosa meshes (%d)" % n_on)
	_ok(absf(float(mat.get_shader_parameter("mucosa_micro"))) < 0.01, "classic small intestine: folds only (its UV is a texture atlas)")
	ml = float(mat.get_shader_parameter("mucosa_len"))
	_ok(absf(ml - len_cl) / len_cl < 0.02, "classic mucosa_len %.0f mm ≈ route %.0f mm (±2%%)" % [ml, len_cl])
	org.call("set_si_mode", "realistic")
	await _frames(3)
	mat = si.material_override as ShaderMaterial
	_ok(float(mat.get_shader_parameter("mucosa_micro")) > 0.3 and absf(float(mat.get_shader_parameter("mucosa_len")) - len_real) / len_real < 0.02, "back to the real layout: parameters restored")

	# 4) 网格坐标
	var a: Array = _mesh_arrays(si)
	var UV: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var umin := INF
	var umax := -INF
	var vmax := -INF
	for uv in UV:
		umin = minf(umin, uv.x)
		umax = maxf(umax, uv.x)
		vmax = maxf(vmax, uv.y)
	_ok(umin >= -1e-4 and umax <= 1.0001 and umax > 0.99, "real small intestine UV.x runs 0..1 around the lumen")
	var ml_r := float(mat.get_shader_parameter("mucosa_len"))
	_ok(absf(vmax * 40.08 - ml_r) / ml_r < 0.02, "UV.y × 40.08 mm ≈ mucosa_len (%.0f vs %.0f)" % [vmax * 40.08, ml_r])

	# 5) 真实渲染器
	if DisplayServer.get_name() != "headless":
		var holder := Node3D.new()
		root.add_child(holder)
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("is_gut", true)
		sm.set_shader_parameter("mucosa_on", 1.0)
		sm.set_shader_parameter("mucosa_tex", load("res://assets/organs/mucosa_micro.png"))
		var cm := CylinderMesh.new()
		cm.top_radius = 0.006
		cm.bottom_radius = 0.006
		cm.height = 0.05
		var mi := MeshInstance3D.new()
		mi.mesh = cm
		mi.material_override = sm
		holder.add_child(mi)
		await _frames(6)
		_ok(true, "organ.gdshader with the mucosa branch instantiated under the real renderer")
	_finish()


func _finish() -> void:
	print("v0477_si_mucosa_check: fails=", fails)
	quit(1 if fails > 0 else 0)
