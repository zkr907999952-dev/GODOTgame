extends "res://scripts/tests/v0539_endoscope_lumen_expansion_check.gd"
## t193u 内窥镜头部灌肠喷水 / 充气喷气视觉特效：
##   1) 着色器：endoscope_spray.gdshader 在位、content 着色器有 spray_water / spray_air / lens_wet；organ.gdshader 语句数 ≤ 1315；无新 SpotLight3D；
##   2) 节点：喷水 / 喷气锥壳挂探头相机下、在 PROBE_FX_LAYER、默认隐藏、主相机看不到；网格固定拓扑、不重建；
##   3) 灌肠按住 → 喷水强度平滑升到 1、松开 ≤ 0.25 s 平滑降到 0 并隐藏；气流不出现；
##   4) 充气按住 → 喷气平滑升 / 降，喷水不出现（两种模式互斥）；
##   5) 抽气 / 抽液按住（即使触发键也按着）、气球工具 → 不喷；
##   6) 退出 / 关机 → 全部隐藏并清零（含镜头水珠）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0540_endoscope_spray_fx_check.gd
const EMS := preload("res://scripts/interact/endoscope_mode.gd")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_check_src()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	var gp = org.call("gut_physics")
	_ok(gp != null and bool(gp.ok), "gut physics bound")
	if gp != null and bool(gp.ok):
		await _check_spray(org, gp)
	print("v0540_endoscope_spray_fx_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_src() -> void:
	var full := _expanded("res://shaders/organ.gdshader")
	var stmts := full.count(";")
	print("v0540: organ.gdshader expanded statements=", stmts)
	_ok(stmts <= 1315, "organ.gdshader statements %d <= 1315" % stmts)
	var sp := FileAccess.get_file_as_string("res://shaders/endoscope_spray.gdshader")
	_ok(sp.find("uniform float intensity") >= 0 and sp.find("uniform float mode") >= 0 and sp.find("vnoise") >= 0 and sp.find("void vertex()") >= 0, "spray shader: intensity / mode / procedural noise / vertex jet shaping")
	var cs := FileAccess.get_file_as_string("res://shaders/endoscope_content.gdshader")
	_ok(cs.find("uniform float spray_water") >= 0 and cs.find("uniform float spray_air") >= 0 and cs.find("uniform float lens_wet") >= 0, "content shader: spray_water / spray_air / lens_wet")
	var src := FileAccess.get_file_as_string("res://scripts/interact/endoscope_mode.gd")
	_ok(src.find("SpotLight3D.new()") == src.rfind("SpotLight3D.new()"), "no new SpotLight3D")
	var i0 := src.find("func _update_spray(")
	var i1 := src.find("func _reset_spray(")
	var body := src.substr(i0, i1 - i0)
	_ok(body.find("ArrayMesh") < 0 and body.find("add_surface_from_arrays") < 0 and body.find("_make_spray_mesh") < 0, "per-frame spray update never builds meshes")


func _step(em: Node, n: int, dt: float = 0.03) -> Array:
	var out: Array = []
	for i in n:
		em.call("_update", dt)
		var st: Dictionary = em.call("spray_state")
		out.append([float(st["water"]), float(st["air"]), float(st["lens"])])
	return out


func _mono(vals: Array, col: int, up: bool) -> bool:
	for i in range(1, vals.size()):
		var d := float(vals[i][col]) - float(vals[i - 1][col])
		if (up and d < -1e-6) or ((not up) and d > 1e-6):
			return false
	return true


func _maxstep(vals: Array, col: int) -> float:
	var m := 0.0
	for i in range(1, vals.size()):
		m = maxf(m, absf(float(vals[i][col]) - float(vals[i - 1][col])))
	return m


func _check_spray(org: Node, gp) -> void:
	gp.reset()
	var em: Node = player.call("get_endoscope")
	_ok(em != null, "endoscope present")
	if em == null:
		return
	if not bool(em.call("is_active")):
		_ok(bool(em.call("enter", "anus")), "enter anus endoscope")
		await _frames(6)
	em.set("depth_goal", float(em.call("path_length")) * 0.15)
	em.set("depth", float(em.get("depth_goal")))
	await _frames(4)
	var sid: int = int(em.call("tip_segment_id"))
	_ok(sid >= 0, "tip in body (%d)" % sid)
	if sid < 0:
		return
	em.call("set_gas_flow_rate", EMS.GAS_FLOW_MAX)
	em.call("set_fluid_flow_rate", EMS.FLUID_FLOW_MAX)
	# --- 节点 ---
	var cam: Camera3D = em.call("probe_camera")
	var wmi := em.get("_spray_water_mi") as MeshInstance3D
	var ami := em.get("_spray_air_mi") as MeshInstance3D
	_ok(cam != null and wmi != null and ami != null, "spray nodes exist")
	if cam == null or wmi == null or ami == null:
		return
	_ok(cam.is_ancestor_of(wmi) and cam.is_ancestor_of(ami), "spray meshes under probe camera")
	_ok(wmi.layers == EMS.PROBE_FX_LAYER and ami.layers == EMS.PROBE_FX_LAYER and (cam.cull_mask & EMS.PROBE_FX_LAYER) != 0, "spray on PROBE_FX_LAYER, probe camera renders it")
	var mc := get_root().get_viewport().get_camera_3d()
	_ok(mc == null or (mc.cull_mask & EMS.PROBE_FX_LAYER) == 0, "main camera does not render the probe FX layer")
	_ok(not wmi.visible and not ami.visible, "hidden by default")
	var wmesh: Mesh = wmi.mesh
	var vcount: int = wmesh.surface_get_array_len(0)
	var icount: int = wmesh.surface_get_array_index_len(0)
	_ok(ami.mesh == wmesh and vcount > 100, "shared fixed-topology cone mesh (%d verts, %d idx)" % [vcount, icount])
	var wmat := wmi.material_override as ShaderMaterial
	var amat := ami.material_override as ShaderMaterial
	_ok(wmat != null and amat != null and wmat.shader == amat.shader and float(wmat.get_shader_parameter("mode")) == 0.0 and float(amat.get_shader_parameter("mode")) == 1.0, "water / air modes of endoscope_spray shader")
	# --- 灌肠 ---
	em.call("set_tool", "enema")
	em.call("set_tool_trigger", true)
	var up: Array = _step(em, 8)
	print("v0540: enema rise water=", up.map(func(v): return snappedf(v[0], 0.01)))
	var st: Dictionary = em.call("spray_state")
	_ok(st["mode"] == "water" and float(up[0][0]) > 0.0 and float(up[0][0]) < 0.5, "enema: starts rising smoothly (%.2f)" % float(up[0][0]))
	_ok(_mono(up, 0, true) and _maxstep(up, 0) < 0.35 and float(up[7][0]) > 0.99, "enema: spray ramps up monotonically to full (max step %.2f)" % _maxstep(up, 0))
	_ok(float(st["air"]) == 0.0 and bool(st["water_visible"]) and not bool(st["air_visible"]), "enema: water only, air hidden")
	em.call("_update_content_overlay", true)
	var cm := em.get("_content_mat") as ShaderMaterial
	_ok(float(cm.get_shader_parameter("spray_water")) > 0.99 and float(cm.get_shader_parameter("lens_wet")) > 0.9 and float(cm.get_shader_parameter("spray_air")) == 0.0, "content shader receives spray_water / lens_wet")
	_ok(float(wmat.get_shader_parameter("intensity")) > 0.99, "spray shader receives intensity")
	em.call("set_tool_trigger", false)
	var dn: Array = _step(em, 10)
	print("v0540: enema fall water=", dn.map(func(v): return snappedf(v[0], 0.01)))
	var t_zero := -1.0
	for i in dn.size():
		if float(dn[i][0]) <= 0.0:
			t_zero = float(i + 1) * 0.03
			break
	_ok(_mono(dn, 0, false) and _maxstep(dn, 0) < 0.35 and t_zero > 0.1 and t_zero <= 0.25, "enema release: smooth fade to 0 in %.2fs" % t_zero)
	_ok(not bool(em.call("spray_state")["water_visible"]), "enema release: hidden when faded")
	_step(em, 20)
	_ok(float(em.call("spray_state")["lens"]) == 0.0, "lens droplets fade out too")
	# --- 充气 ---
	em.call("set_tool", "inflate")
	em.call("set_tool_trigger", true)
	var upa: Array = _step(em, 8)
	st = em.call("spray_state")
	_ok(st["mode"] == "air" and _mono(upa, 1, true) and _maxstep(upa, 1) < 0.35 and float(upa[7][1]) > 0.99, "inflate: air ramps smoothly to full")
	_ok(float(st["water"]) == 0.0 and float(st["lens"]) == 0.0 and bool(st["air_visible"]) and not bool(st["water_visible"]), "inflate: air only (no water, no lens droplets)")
	em.call("_update_content_overlay", true)
	_ok(float(cm.get_shader_parameter("spray_air")) > 0.99 and float(cm.get_shader_parameter("spray_water")) == 0.0, "content shader receives spray_air only")
	em.call("set_tool_trigger", false)
	var dna: Array = _step(em, 10)
	var tz2 := -1.0
	for i2 in dna.size():
		if float(dna[i2][1]) <= 0.0:
			tz2 = float(i2 + 1) * 0.03
			break
	_ok(_mono(dna, 1, false) and tz2 > 0.1 and tz2 <= 0.25 and not bool(em.call("spray_state")["air_visible"]), "inflate release: fades to 0 in %.2fs and hides" % tz2)
	# --- 真实渲染（非 headless，如 xvfb opengl3）：探头画面里喷水 / 喷气确实画出来了，着色器编译零报错 ---
	if DisplayServer.get_name() != "headless":
		await _check_render(em)
	# --- 抽取不触发正向喷射 ---
	for tid in ["enema", "inflate"]:
		em.call("set_tool", tid)
		em.call("set_tool_trigger", true)
		em.call("set_suction", true)
		var sa: Array = _step(em, 6)
		var sst: Dictionary = em.call("spray_state")
		_ok(float(sst["water"]) == 0.0 and float(sst["air"]) == 0.0 and not bool(sst["water_visible"]) and not bool(sst["air_visible"]) and sst["mode"] == "", "%s: suction held (even with trigger) → no spray" % tid)
		em.call("set_suction", false)
		em.call("set_tool_trigger", false)
		_step(em, 12)
	# 气球工具触发键 = 放置 / 取出，不喷
	em.call("set_tool", "balloon")
	em.call("set_tool_trigger", true)
	_step(em, 6)
	var bst: Dictionary = em.call("spray_state")
	_ok(float(bst["water"]) == 0.0 and float(bst["air"]) == 0.0, "balloon tool: no spray")
	em.call("set_tool_trigger", false)
	# 切工具取消按住，旧喷雾淡出；重新按下才启动新工具。
	em.call("set_tool", "enema")
	em.call("set_tool_trigger", true)
	_step(em, 8)
	em.call("set_tool", "inflate")
	var stopped: Dictionary = em.call("spray_state")
	_ok(stopped["mode"] == "" and not bool(em.get("tool_trigger")), "switch stops injection with trigger previously held")
	em.call("set_tool_trigger", true)
	var sw: Array = _step(em, 12)
	_ok(float(sw[11][0]) == 0.0 and float(sw[11][1]) > 0.99, "switch enema → inflate and press again: water out, air in")
	# --- 无网格重建 ---
	_ok(wmi.mesh == wmesh and wmesh.surface_get_array_len(0) == vcount and ami.mesh == wmesh, "cone mesh never rebuilt")
	# --- 退出 / 关机复位 ---
	em.call("exit")
	_step(em, 12)
	st = em.call("spray_state")
	_ok(not bool(st["air_visible"]) and not bool(st["water_visible"]) and float(st["air"]) == 0.0, "exit: spray hidden")
	em.call("_shutdown")
	st = em.call("spray_state")
	_ok(not bool(st["air_visible"]) and not bool(st["water_visible"]) and float(st["water"]) == 0.0 and float(st["air"]) == 0.0 and float(st["lens"]) == 0.0, "shutdown: spray reset")
	_ok(float(cm.get_shader_parameter("spray_water")) == 0.0 and float(cm.get_shader_parameter("spray_air")) == 0.0 and float(cm.get_shader_parameter("lens_wet")) == 0.0, "shutdown: content shader spray uniforms zeroed")
	gp.reset()


func _probe_img(em: Node) -> Image:
	var vp := em.get("_viewport") as SubViewport
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await _frames(4)
	return vp.get_texture().get_image()


func _diff_frac(a: Image, b: Image) -> float:
	if a == null or b == null or a.get_size() != b.get_size():
		return 0.0
	var n := 0
	var w := a.get_width()
	var h := a.get_height()
	for y in range(0, h, 2):
		for x in range(0, w, 2):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.06:
				n += 1
	return float(n) / float((w / 2) * (h / 2))


func _check_render(em: Node) -> void:
	em.call("set_tool_trigger", false)
	_step(em, 20)
	var gpr = (player.call("get_organs") as Node).call("gut_physics")
	gpr.reset()
	em.call("_update_content_overlay", true)
	var base := await _probe_img(em)
	em.call("set_tool", "enema")
	# 灌肠喷水中（用 snap 直接拉满，不被注入量改变背景）
	em.set("tool_trigger", false)
	em.call("_update_spray", 0.0, true)
	em.set("spray_water", 1.0)
	em.set("lens_wet", 1.0)
	em.call("_apply_spray_nodes")
	em.call("_update_content_overlay", true)
	var water := await _probe_img(em)
	em.set("spray_water", 0.0)
	em.set("lens_wet", 0.0)
	em.set("spray_air", 1.0)
	em.call("_apply_spray_nodes")
	em.call("_update_content_overlay", true)
	var air := await _probe_img(em)
	em.set("spray_air", 0.0)
	em.call("_apply_spray_nodes")
	var outd := OS.get_environment("V0540_OUT")
	if outd != "":
		base.save_png(outd + "/base.png")
		water.save_png(outd + "/water.png")
		air.save_png(outd + "/air.png")
	var fw := _diff_frac(base, water)
	var fa := _diff_frac(base, air)
	var fwa := _diff_frac(water, air)
	print("v0540: render diff vs idle water=%.3f air=%.3f water-vs-air=%.3f" % [fw, fa, fwa])
	_ok(fw > 0.01, "probe view shows water jet (%.1f%% pixels changed)" % (fw * 100.0))
	_ok(fa > 0.003, "probe view shows air jet (%.1f%% pixels changed)" % (fa * 100.0))
	_ok(fwa > 0.01, "water and air look clearly different (%.1f%%)" % (fwa * 100.0))
	var vp := em.get("_viewport") as SubViewport
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	em.call("_update_spray", 0.5)
	em.call("_update_content_overlay", true)
