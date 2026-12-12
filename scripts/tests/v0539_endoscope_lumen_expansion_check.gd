extends "res://scripts/tests/v0535_gut_physics_check.gd"
## t191u 内窥镜气液比液面 + 肠腔撑开视觉：
##   1) lumen_metrics：同液量注气 → 液面（液体截面占比 / 高度占比）单调明显下降；抽气回升；
##   2) 压力↑ → 扩张度 / 有效半径 / 皱襞展平 / 绷紧单调响应；
##   3) 实机：肛门进镜，当前段灌液后注气液面降、抽气回升；scope_dil 只写当前段；FOV 克制微调；关机复位；
##   4) 着色器：organ.gdshader 展开语句 ≤ 1315、新 uniform / 展平参数在位；压力变化不重建网格。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0539_endoscope_lumen_expansion_check.gd
const EM := preload("res://scripts/interact/endoscope_mode.gd")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_check_metrics()
	_check_shaders()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	var gs = org.call("gut_segments")
	var gp = org.call("gut_physics")
	_ok(gs != null and gp != null and bool(gp.ok), "gut physics bound")
	if gs != null and gp != null and bool(gp.ok):
		await _check_ingame(org, gs, gp)
	print("v0539_endoscope_lumen_expansion_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _m(f: float, g: float, cap: float) -> Dictionary:
	return EM.lumen_metrics(f, g, cap, clampf((f + g) / cap, 0.0, 1.0))


func _check_metrics() -> void:
	var cap := 400.0
	var prev_lf := 2.0
	var prev_h := 2.0
	var mono := true
	var lfs: Array = []
	for g in [0.0, 30.0, 60.0, 120.0, 200.0, 260.0]:
		var d := _m(120.0, g, cap)
		lfs.append(snappedf(float(d["level_frac"]), 0.001))
		if not (float(d["lf"]) < prev_lf and float(d["level_frac"]) < prev_h):
			mono = false
		prev_lf = float(d["lf"])
		prev_h = float(d["level_frac"])
	print("v0539: level_frac vs gas (fluid 120/400) = ", lfs)
	_ok(mono, "same fluid, more gas → level strictly falls %s" % [lfs])
	var h0 := float(_m(120.0, 0.0, cap)["level_frac"])
	var h1 := float(_m(120.0, 260.0, cap)["level_frac"])
	_ok(h1 < h0 * 0.75, "gas drops level clearly (%.3f → %.3f)" % [h0, h1])
	var old_lf := 120.0 / cap
	_ok(float(_m(120.0, 200.0, cap)["lf"]) < old_lf * 0.6, "no longer pinned to fluid/cap (%.3f < %.3f)" % [float(_m(120.0, 200.0, cap)["lf"]), old_lf])
	# 抽气回升 / 继续灌液回升
	_ok(float(_m(120.0, 60.0, cap)["level_frac"]) > float(_m(120.0, 200.0, cap)["level_frac"]), "less gas → level rises back")
	_ok(float(_m(200.0, 60.0, cap)["level_frac"]) > float(_m(120.0, 60.0, cap)["level_frac"]), "more fluid → level rises")
	# 平滑：相邻小步不跳变
	var smooth := true
	var last := float(_m(120.0, 0.0, cap)["level_frac"])
	for i in range(1, 60):
		var hh := float(_m(120.0, float(i) * 4.0, cap)["level_frac"])
		if absf(hh - last) > 0.03:
			smooth = false
		last = hh
	_ok(smooth, "level changes smoothly per 4 ml gas step")
	_ok(float(_m(0.2, 300.0, cap)["lf"]) >= 0.04, "tiny fluid still visible")
	_ok(float(EM.lumen_metrics(0.0, 0.0, cap, 0.0)["lf"]) == 0.0, "empty → no liquid")
	# 扩张参数单调
	var keys := ["expand", "rad", "fold_flat", "tension"]
	var pv := {}
	var ok_mono := true
	for k in keys:
		pv[k] = -1.0
	for i in 11:
		var p := float(i) / 10.0
		var d2: Dictionary = EM.lumen_metrics(50.0, 50.0, cap, p)
		for k2 in keys:
			if float(d2[k2]) + 1e-6 < float(pv[k2]):
				ok_mono = false
			pv[k2] = float(d2[k2])
	_ok(ok_mono, "expand / rad / fold_flat / tension non-decreasing with pressure")
	var lo: Dictionary = EM.lumen_metrics(50.0, 50.0, cap, 0.0)
	var hi: Dictionary = EM.lumen_metrics(50.0, 50.0, cap, 1.0)
	_ok(float(hi["rad"]) > float(lo["rad"]) * 1.5 and float(hi["fold_flat"]) > 0.99 and float(lo["fold_flat"]) < 0.01 and float(hi["tension"]) > 0.99, "full distension: radius ×1.6, folds flat, mucosa taut")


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
	print("v0539: organ.gdshader expanded statements=", stmts)
	_ok(stmts <= 1315, "organ.gdshader statements %d <= 1315" % stmts)
	_ok(full.find("uniform vec4 scope_dil") >= 0 and full.find("gp.x * (1.0 + sdw)") >= 0, "vertex: scope segment extra radial dilation")
	_ok(full.find("fl_k") >= 0 and full.find("(1.0 - 0.75 * fl_k)") >= 0 and full.find("smoothstep(0.04, 0.45, mu_x)") >= 0, "mucosa: folds flatten / widen with distension")
	var cs := FileAccess.get_file_as_string("res://shaders/endoscope_content.gdshader")
	_ok(cs.find("uniform float expand") >= 0 and cs.find("uniform float tension") >= 0 and cs.find("veins") >= 0 and cs.find("dome") >= 0 and cs.find("deep") >= 0, "content shader: taut sheen / vessels / deep lumen / gas dome")
	var em_src := FileAccess.get_file_as_string("res://scripts/interact/endoscope_mode.gd")
	_ok(em_src.find("SpotLight3D.new()") == em_src.rfind("SpotLight3D.new()"), "no new SpotLight3D")


func _check_ingame(org: Node, gs, gp) -> void:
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
	_ok(sid >= 0, "tip in body (%d %s)" % [sid, str(gs.get_value(maxi(sid, 0), "kind"))])
	if sid < 0:
		return
	var cap := float(gp.capacity_of(sid))
	var meshes_before: Array = []
	for mi in org.get("organ_meshes"):
		meshes_before.append((mi as MeshInstance3D).mesh if is_instance_valid(mi) else null)
	gp.inject_fluid(sid, cap * 0.3)
	var s0: Dictionary = em.call("lumen_view_state")
	gp.inject_gas(sid, cap * 0.3)
	var s1: Dictionary = em.call("lumen_view_state")
	gp.inject_gas(sid, cap * 0.3)
	var s2: Dictionary = em.call("lumen_view_state")
	print("v0539: in-game level_frac ", [s0["level_frac"], s1["level_frac"], s2["level_frac"]], " expand ", [s0["expand"], s1["expand"], s2["expand"]])
	_ok(float(s1["level_frac"]) < float(s0["level_frac"]) and float(s2["level_frac"]) < float(s1["level_frac"]), "enema then gas: level falls step by step")
	_ok(float(s2["expand"]) > float(s0["expand"]) and float(s2["fold_flat"]) > float(s0["fold_flat"]) and float(s2["tension"]) > float(s0["tension"]) and float(s2["rad"]) > float(s0["rad"]), "gas raises expansion / fold flattening / tension / radius")
	gp.extract(sid, cap * 0.45, "gas")
	var s3: Dictionary = em.call("lumen_view_state")
	_ok(float(s3["level_frac"]) > float(s2["level_frac"]) and float(s3["expand"]) < float(s2["expand"]), "suction of gas: level rises back, lumen relaxes")
	# 平滑后的显示 + FOV + scope_dil
	gp.inject_gas(sid, cap * 0.5)
	em.call("_update_content_overlay", true)
	var s4: Dictionary = em.call("lumen_view_state")
	_ok(float(s4["smooth_ex"]) > 0.5, "overlay expand uniform follows (%.2f)" % float(s4["smooth_ex"]))
	var fov := float(s4["fov"])
	_ok(fov > 100.5 and fov <= 105.01, "FOV micro-widens with distension (%.2f)" % fov)
	var cm := em.get("_content_mat") as ShaderMaterial
	_ok(cm != null and float(cm.get_shader_parameter("expand")) > 0.5 and float(cm.get_shader_parameter("lumen_rad")) > 0.009, "content shader gets expand / lumen_rad")
	var kind := str(gs.get_value(sid, "kind"))
	var on_ok := false
	var off_ok := true
	for mi in org.get("organ_meshes"):
		if not is_instance_valid(mi):
			continue
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		var k := str((mi as Node).get_meta("organ_kind", ""))
		var v = mat.get_shader_parameter("scope_dil")
		if k == kind and v is Vector4 and (v as Vector4).w > 0.5 and (v as Vector4).x <= (v as Vector4).y:
			on_ok = true
		elif k != kind and k in ["small_intestine", "stomach", "esophagus"] and v is Vector4 and (v as Vector4).w > 0.0:
			off_ok = false
	_ok(on_ok and off_ok, "scope_dil only on the tip segment's gut material")
	var ok_same := true
	var i := 0
	for mi2 in org.get("organ_meshes"):
		if i < meshes_before.size() and is_instance_valid(mi2) and (mi2 as MeshInstance3D).mesh != meshes_before[i]:
			ok_same = false
		i += 1
	_ok(ok_same, "no gut mesh rebuilt by pressure / expansion")
	em.call("exit")
	await _frames(2)
	var cleared := true
	for mi3 in org.get("organ_meshes"):
		if not is_instance_valid(mi3):
			continue
		var mat3 := (mi3 as MeshInstance3D).material_override as ShaderMaterial
		if mat3 == null:
			continue
		var v3 = mat3.get_shader_parameter("scope_dil")
		if v3 is Vector4 and (v3 as Vector4).w > 0.0:
			cleared = false
	_ok(cleared, "exit clears scope_dil")
	gp.reset()
