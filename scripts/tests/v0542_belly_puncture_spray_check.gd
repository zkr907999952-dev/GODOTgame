extends "res://scripts/tests/v0535_gut_physics_check.gd"
## t200u 膨胀腹壁弹孔 / 手术破口破腹喷水泄压：前提（消化道已穿孔断裂 或 弹道经过肠道）、留孔弹药、最多 5 孔、
## 流速随孔数 / 富余量、1500 ml 残留、手术破口高速泄压、喷口贴合回缩腹壁、分身独立、喷水网格固定复用、着色器。
##   timeout 300 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0542_belly_puncture_spray_check.gd
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")
const BellyLeakScript := preload("res://scripts/organs/belly_leak.gd")
const PISTOL := {"energy": 0.45, "impulse": 0.4, "overpen": 0.35, "category": "pistol"}
const RUBBER := {"energy": 0.45, "impulse": 0.4, "overpen": 0.0, "category": "rubber"}


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0542: OK   ", m)
	else:
		fails += 1
		push_error("v0542: FAIL " + m)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	OrganRigScript.belly_test_ratio = 0.0
	var org: Node = player.call("get_organs")
	var gp = org.call("gut_physics")
	_ok(gp != null and bool(gp.ok), "gut physics bound")
	main.call("spawn_clone", (player as Node3D).global_position + Vector3(1.5, 0.0, 0.0))
	await _frames(30)
	var clones: Array = main.call("get_clones")
	var corg: Node = clones[clones.size() - 1].call("get_organs") if clones.size() > 0 else null
	_ok(corg != null and corg != org, "clone has its own OrganRig")
	if gp == null or corg == null:
		print("v0542_belly_puncture_spray_check: fails=", fails)
		quit(1)
		return
	_check_ammo_rules()
	_check_no_precondition(org)
	_check_via_gut(org)
	_check_prior_leak(org)
	_check_multi_hole(org, corg)
	await _check_residual(org, corg)
	_check_surgery(org)
	_check_reset(org)
	_check_perf(org)
	_check_sources()
	(org.call("gut_physics")).reset()
	org.call("clear_belly_leaks")
	print("v0542_belly_puncture_spray_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _fill(org: Node, total_ml: float) -> void:
	var gs = org.call("gut_segments")
	var gp = org.call("gut_physics")
	var left := total_ml
	for r in gs.segs:
		if left <= 0.0:
			break
		var k := str(r["kind"])
		if k != "colon" and k != "small_intestine":
			continue
		var id := int(r["id"])
		var room: float = float(gp.capacity_of(id)) * 0.9 - float(gp.fill_ml(id))
		if room <= 1.0:
			continue
		var want := minf(room, left)
		var got: Dictionary = gp.inject(id, want * 0.15, want * 0.85, false)
		left -= float(got["gas"]) + float(got["fluid"])


func _total(org: Node) -> float:
	return float(((org.call("gut_physics")).total_contents() as Dictionary)["total"])


func _fresh(org: Node, ml: float) -> void:
	var gp = org.call("gut_physics")
	gp.reset()
	org.call("clear_belly_leaks")
	_fill(org, ml)
	org.call("_step_belly_leak", 0.0)
	org.call("belly_snap")


func _perforate_one(org: Node) -> int:
	var gs = org.call("gut_segments")
	var gp = org.call("gut_physics")
	for r in gs.segs:
		if str(r["kind"]) == "small_intestine" and float(r.get("fluid_ml", 0.0)) > 30.0:
			var sid := int(r["id"])
			gs.set_hp(sid, 19.0)
			gp._apply_damage_thresholds(sid)
			return sid
	return -1


## 腹前正对肚脐：弹道穿过肠道。
func _gut_shot(org: Node, par: Dictionary) -> Dictionary:
	var ab: Transform3D = org.call("abdomen_frame")
	var o: Vector3 = ab.origin + ab.basis.z.normalized() * 0.55
	var d: Vector3 = (ab.origin - o).normalized()
	var q: Dictionary = org.call("ballistic_query", o, d, par)
	org.call("apply_ballistic_hit", o, d, par, q)
	return q


## 打中腹部但不经过肠道的弹道（侧缘 / 上缘斜切）；找不到真实弹道时把查询结果的 gut 置 false（只测逻辑）。
var _wall_ray := {}
func _wall_shot(org: Node, par: Dictionary, k: int = 0) -> Dictionary:
	var ab: Transform3D = org.call("abdomen_frame")
	var X := ab.basis.x.normalized()
	var Y := ab.basis.y.normalized()
	var Z := ab.basis.z.normalized()
	var q := {}
	var o := Vector3.ZERO
	var d := Vector3.ZERO
	if _wall_ray.is_empty():
		for sx in [0.16, -0.16, 0.14, -0.14, 0.12, -0.12, 0.18, -0.18]:
			for sy in [0.0, 0.06, -0.06, 0.12, -0.12]:
				var oo: Vector3 = ab.origin + X * sx + Y * sy + Z * 0.55
				var qq: Dictionary = org.call("ballistic_query", oo, -Z, par)
				if bool(qq.get("hit", false)) and not bool(qq.get("gut", false)):
					_wall_ray = {"sx": sx, "sy": sy}
					break
			if not _wall_ray.is_empty():
				break
		if _wall_ray.is_empty():
			_wall_ray = {"sx": 0.0, "sy": 0.0, "forced": true}
		print("v0542: wall-only ray ", _wall_ray)
	var jit := float(k) * 0.006
	o = ab.origin + X * float(_wall_ray["sx"]) + Y * (float(_wall_ray["sy"]) + jit) + Z * 0.55
	d = -Z
	q = org.call("ballistic_query", o, d, par)
	if bool(_wall_ray.get("forced", false)):
		q["gut"] = false
	org.call("apply_ballistic_hit", o, d, par, q)
	return q


func _st(org: Node) -> Dictionary:
	return org.call("belly_leak_state")


func _run_leak(org: Node, secs: float, dt: float = 0.1) -> void:
	var n := int(ceil(secs / dt))
	for i in n:
		org.call("_step_belly_leak", dt)


func _check_ammo_rules() -> void:
	_ok(BellyLeakScript.ammo_leaves_wall_hole(PISTOL) and BellyLeakScript.ammo_leaves_wall_hole({"category": "rifle", "energy": 1.0}) and BellyLeakScript.ammo_leaves_wall_hole({"category": "smg"}) and BellyLeakScript.ammo_leaves_wall_hole({"category": "shotgun", "energy": 0.7}), "pistol / rifle / smg / shotgun leave wall holes")
	_ok(not BellyLeakScript.ammo_leaves_wall_hole(RUBBER) and not BellyLeakScript.ammo_leaves_wall_hole({"category": "beanbag"}) and not BellyLeakScript.ammo_leaves_wall_hole({"category": "blunt"}), "rubber / beanbag / blunt cannot leave wall holes")


## 前提测试 1：满腹 4000 ml、消化道完好、弹孔不经过肠道 → 不喷水、总量不降
func _check_no_precondition(org: Node) -> void:
	_fresh(org, 4000.0)
	var t0 := _total(org)
	_ok(absf(t0 - 4000.0) < 2.0, "filled 4000 ml (%.0f)" % t0)
	var q := _wall_shot(org, PISTOL)
	_ok(bool(q.get("hit", false)) and not bool(q.get("gut", true)), "wall-only shot hits abdomen without crossing gut")
	var gp = org.call("gut_physics")
	_ok(not bool(gp.has_digestive_leak()), "gut intact (no perforation / rupture)")
	_run_leak(org, 3.0)
	org.call("_sync_belly_leak_fx")
	var s := _st(org)
	_ok(int(s["holes"]) == 1 and int(s["active"]) == 0 and float(s["rate"]) == 0.0, "hole recorded but inactive (holes %d active %d rate %.2f)" % [s["holes"], s["active"], s["rate"]])
	_ok(absf(_total(org) - t0) < 1e-3, "no leak: total unchanged (%.3f → %.3f)" % [t0, _total(org)])
	_ok(int(s["visible"]) == 0, "no spray visible")


## 前提测试 2：弹道经过肠道 → 喷水泄漏（命中段同时穿孔）
func _check_via_gut(org: Node) -> void:
	_fresh(org, 4000.0)
	var gp = org.call("gut_physics")
	var q := _gut_shot(org, PISTOL)
	_ok(bool(q.get("gut", false)), "front shot crosses the gut")
	_ok(bool(gp.has_digestive_leak()), "gut-crossing shot perforates the hit segment under high pressure")
	var t0 := _total(org)
	_run_leak(org, 2.0)
	org.call("_sync_belly_leak_fx")
	var s := _st(org)
	_ok(int(s["active"]) >= 1 and float(s["rate"]) > 10.0, "via-gut hole sprays (active %d, %.1f ml/s)" % [s["active"], s["rate"]])
	_ok(_total(org) < t0 - 20.0, "total drops (%.0f → %.0f)" % [t0, _total(org)])
	_ok(int(s["visible"]) >= 1, "spray visible (%d)" % s["visible"])


## 前提测试 3：消化道已穿孔后，留孔子弹打膨胀腹壁 → 喷水；不能留孔的弹药不触发
func _check_prior_leak(org: Node) -> void:
	_fresh(org, 4000.0)
	var sid := _perforate_one(org)
	_ok(sid >= 0, "pre-perforated small-intestine segment %d" % sid)
	_wall_shot(org, RUBBER)
	_run_leak(org, 1.0)
	var s := _st(org)
	_ok(int(s["holes"]) == 0 and float(s["rate"]) == 0.0 and absf(_total(org) - 4000.0) < 2.0, "rubber round: no hole, no leak (holes %d, total %.0f)" % [s["holes"], _total(org)])
	_wall_shot(org, PISTOL)
	var t0 := _total(org)
	_run_leak(org, 2.0)
	s = _st(org)
	_ok(int(s["active"]) == 1 and float(s["rate"]) > 10.0 and _total(org) < t0 - 20.0, "pistol hole after prior perforation sprays (rate %.1f, %.0f → %.0f)" % [s["rate"], t0, _total(org)])


## 多孔与上限：7 个有效孔 → 活跃 5；5 孔流速 ≫ 单孔；高内容物 ≫ 低内容物
func _check_multi_hole(org: Node, corg: Node) -> void:
	_fresh(org, 4000.0)
	_perforate_one(org)
	_wall_shot(org, PISTOL, 0)
	org.call("_step_belly_leak", 0.0)
	var r1 := float(_st(org)["rate"])
	for k in range(1, 7):
		_wall_shot(org, PISTOL, k)
	org.call("_step_belly_leak", 0.0)
	var s := _st(org)
	_ok(int(s["holes"]) == 5 and int(s["active"]) == 5, "7 holes → capped at 5 active (holes %d active %d)" % [s["holes"], s["active"]])
	var r5 := float(s["rate"])
	_ok(r5 > r1 * 4.5 and r1 > 0.0, "5 holes leak much faster than 1 (%.1f vs %.1f ml/s)" % [r5, r1])
	_ok(BellyLeakScript.rate_for(4000.0, 1.0) > BellyLeakScript.rate_for(2000.0, 1.0) * 2.5 and BellyLeakScript.rate_for(1500.0, 5.0) == 0.0, "more contents → faster (4000: %.1f vs 2000: %.1f ml/s)" % [BellyLeakScript.rate_for(4000.0, 1.0), BellyLeakScript.rate_for(2000.0, 1.0)])
	var cs: Dictionary = corg.call("belly_leak_state")
	_ok(int(cs["holes"]) == 0 and float(cs["rate"]) == 0.0 and int(cs["visible"]) == 0, "clone B has no holes / no spray")


## 1500 ml 残留：5 孔持续泄压 → 平滑下降、腹部回缩、停在 1500（< 1 ml）、水流归零隐藏；再灌入可再次喷水
func _check_residual(org: Node, corg: Node) -> void:
	var bl = org.get("belly_leak")
	org.call("_sync_belly_leak_fx")
	await _frames(3)   # 让 opengl3 实际渲染一次喷水（着色器编译）
	var nodes0: Array = (bl.nodes as Array).duplicate()
	var mesh0: Mesh = (nodes0[0] as MeshInstance3D).mesh if nodes0.size() > 0 else null
	_ok(nodes0.size() == BellyLeakScript.MAX_HOLES + 1, "6 fixed spray instances (5 holes + surgery)")
	_ok(int(_st(org)["visible"]) == 5, "5 sprays visible (%d)" % _st(org)["visible"])
	var mat0: ShaderMaterial = (nodes0[0] as MeshInstance3D).material_override
	var sp_hi := float(mat0.get_shader_parameter("speed"))
	var cmesh_nodes: Array = corg.get("belly_leak").nodes
	_ok(cmesh_nodes.is_empty(), "clone B never built spray nodes")
	var prev := _total(org)
	var prev_k := float(org.get("belly_ratio"))
	var mono := true
	var below := false
	var k_mono := true
	var follow_err := 0.0
	var z_first := -1.0
	var z_last := -1.0
	var mid_sp := -1.0
	for i in 900:
		org.call("_step_belly_leak", 0.1)
		org.call("_step_belly", 0.1)
		org.call("_sync_belly_leak_fx")
		var t := _total(org)
		if t > prev + 1e-4:
			mono = false
		if t < 1500.0 - 1e-3:
			below = true
		var k := float(org.get("belly_ratio"))
		if k > prev_k + 1e-4:
			k_mono = false
		prev_k = k
		prev = t
		var em: Dictionary = org.call("belly_leak_emitter", 0)
		if not em.is_empty():
			var hole: Dictionary = bl.holes[0]
			var want: Vector3 = org.call("_belly_wall_ab", hole["ab"])
			follow_err = maxf(follow_err, ((em["ab"] as Vector3) - want).length())
			if z_first < 0.0:
				z_first = (em["ab"] as Vector3).z
			z_last = (em["ab"] as Vector3).z
		if i == 40:
			mid_sp = float(mat0.get_shader_parameter("speed"))
		if absf(t - 1500.0) < 1e-6 and i > 50 and float(_st(org)["vis"][0]) <= 0.0:
			break
	org.call("belly_snap")
	org.call("_sync_belly_leak_fx")
	var s := _st(org)
	_ok(mono and not below, "total falls monotonically and never below 1500")
	_ok(absf(_total(org) - 1500.0) < 1.0, "stops at 1500 ml residual (%.3f)" % _total(org))
	_ok(k_mono and absf(float(org.get("belly_ratio")) - 0.3) < 0.01, "belly retracts smoothly to 1500/5000 = 0.30 (%.3f)" % float(org.get("belly_ratio")))
	_ok(float(s["rate"]) == 0.0 and int(s["visible"]) == 0 and float(s["vis"][0]) == 0.0, "spray strength 0 and hidden at 1500 (rate %.4f visible %d vis0 %.4f excess %.5f)" % [s["rate"], s["visible"], s["vis"][0], s["excess"]])
	_ok(follow_err < 0.0045 and z_last < z_first - 0.03, "emitter hugs the retracting wall (err %.1f mm, z %.3f → %.3f)" % [follow_err * 1000.0, z_first, z_last])
	_ok(mid_sp > 0.0 and mid_sp < sp_hi, "jet weakens as pressure drops (speed %.2f → %.2f)" % [sp_hi, mid_sp])
	var same := (bl.nodes as Array).size() == nodes0.size()
	for i2 in nodes0.size():
		if not same or bl.nodes[i2] != nodes0[i2] or (bl.nodes[i2] as MeshInstance3D).mesh != mesh0:
			same = false
	var cnt := 0
	for c in org.get_children():
		if str(c.name).begins_with("BellyLeakSpray"):
			cnt += 1
	_ok(same and cnt == 6 and mesh0 == BellyLeakScript.spray_mesh(), "spray nodes / shared mesh reused, never rebuilt (%d nodes)" % cnt)
	# 再灌入超过 1500 → 再次喷水泄回 1500
	_fill(org, 800.0)
	org.call("_step_belly_leak", 0.0)
	_ok(float(_st(org)["rate"]) > 1.0, "refill above 1500 → leaks again (%.1f ml/s)" % float(_st(org)["rate"]))
	_run_leak(org, 120.0)
	_ok(absf(_total(org) - 1500.0) < 1.0, "drains back to 1500 (%.3f)" % _total(org))
	var cc: Dictionary = corg.call("belly_contents")
	_ok(float(cc["total"]) < 1e-3, "clone B untouched (total %.3f)" % float(cc["total"]))


## 手术破损：消化道有泄漏且 > 1500 ml → 手术破口喷水，流速 ≫ 单弹孔，同样停在 1500
func _check_surgery(org: Node) -> void:
	var surg: Node = player.call("get_surgery")
	_ok(surg != null and surg.has_method("has_surgical_breach"), "surgery system exposes has_surgical_breach")
	if surg == null:
		return
	_fresh(org, 4000.0)
	var was_open := bool(surg.get("cut_open"))
	surg.set("surgical_breach", true)
	surg.set("cut_open", true)
	org.call("_step_belly_leak", 0.0)
	var s := _st(org)
	_ok(bool(s["surgery_open"]) and not bool(s["surgery"]) and float(s["rate"]) == 0.0, "surgical breach without gut leak: no spray")
	_perforate_one(org)
	org.call("_step_belly_leak", 0.0)
	s = _st(org)
	var rs := float(s["rate"])
	var r1 := BellyLeakScript.rate_for(_total(org), 1.0)
	_ok(bool(s["surgery"]) and rs >= r1 * 3.5, "surgical breach sprays %.1f ml/s ≥ 3.5× single hole %.1f" % [rs, r1])
	org.call("_step_belly_leak", 0.1)
	org.call("_sync_belly_leak_fx")
	var bl = org.get("belly_leak")
	var smi: MeshInstance3D = bl.nodes[BellyLeakScript.MAX_HOLES]
	_ok(smi.visible and float((smi.material_override as ShaderMaterial).get_shader_parameter("r0")) > 0.006, "surgery spray visible and thicker than bullet jets")
	var t := 0.0
	while t < 120.0 and _total(org) > 1500.0 + 1e-6:
		org.call("_step_belly_leak", 0.1)
		t += 0.1
	_ok(absf(_total(org) - 1500.0) < 1.0 and t < 40.0, "surgical breach drains to 1500 fast (%.1f s, %.3f ml)" % [t, _total(org)])
	surg.set("surgical_breach", false)
	surg.set("cut_open", was_open)
	org.call("_step_belly_leak", 0.0)
	_ok(not bool(_st(org)["surgery_open"]), "closing the breach stops surgery spray")


func _check_reset(org: Node) -> void:
	_fresh(org, 4000.0)
	_perforate_one(org)
	_wall_shot(org, PISTOL)
	org.call("_step_belly_leak", 0.1)
	org.call("_sync_belly_leak_fx")
	_ok(int(_st(org)["visible"]) >= 1, "spray on before reset")
	(org.call("gut_physics")).reset()
	org.call("_step_belly_leak", 0.1)
	org.call("_sync_belly_leak_fx")
	var s := _st(org)
	_ok(int(s["holes"]) == 0 and int(s["visible"]) == 0 and float(s["rate"]) == 0.0, "gut reset clears holes and hides sprays")
	_fill(org, 3000.0)
	_perforate_one(org)
	_wall_shot(org, PISTOL)
	org.call("reset_interaction")
	org.call("_step_belly_leak", 0.1)
	org.call("_sync_belly_leak_fx")
	s = _st(org)
	_ok(int(s["holes"]) == 0 and int(s["visible"]) == 0, "reset_interaction (复原) clears holes")


## t205u 性能回归：喷水期间（皮肤弹孔贴图 + 破腹喷水 + 肠压窗口）每帧的 CPU 开销。
## 修复前每个贴图每帧对整张皮肤网格蒙皮 + 膨腹位移两遍（3 个贴图 ≈ 72 ms/帧）；现在只算贴图绑定的 3 个顶点（< 0.2 ms）。阈值留足余量。
func _check_perf(org: Node) -> void:
	_fresh(org, 4000.0)
	_perforate_one(org)
	_gut_shot(org, PISTOL)
	for k in 3:
		_wall_shot(org, PISTOL, k)
	var marks := int(org.call("skin_bullet_mark_count"))
	_ok(marks >= 2, "skin bullet marks present for perf check (%d)" % marks)
	var gp = org.call("gut_physics")
	var t0 := Time.get_ticks_usec()
	var n := 30
	for i in n:
		gp.step(1.0 / 60.0)
		org.call("_step_gut_physics", 1.0 / 60.0)
		org.call("_step_belly_leak", 1.0 / 60.0)
		org.call("_sync_belly_leak_fx")
		org.call("_update_skin_bullet_marks")
	var avg := float(Time.get_ticks_usec() - t0) / 1000.0 / float(n)
	_ok(avg < 12.0, "leak + marks per-frame cost %.2f ms/frame < 12 ms (was ~75 ms before t205u)" % avg)
	_ok(int(_st(org)["active"]) >= 1, "leak still active during perf run")
	_fresh(org, 0.0)


func _check_sources() -> void:
	var sh := FileAccess.get_file_as_string("res://shaders/belly_leak_spray.gdshader")
	_ok(sh.find("dir_w") >= 0 and sh.find("gravity") >= 0 and sh.find("intensity") >= 0, "belly_leak_spray.gdshader present (parabolic jet)")
	var shader: Shader = load("res://shaders/belly_leak_spray.gdshader")
	_ok(shader != null and shader.get_mode() == Shader.MODE_SPATIAL, "spray shader loads")
	var src := FileAccess.get_file_as_string("res://scripts/organs/belly_leak.gd")
	_ok(src.find("SpotLight3D") < 0 and src.find("OmniLight3D") < 0, "no runtime lights added")
	var rig := FileAccess.get_file_as_string("res://scripts/organs/organ_rig.gd")
	var i0 := rig.find("func _sync_belly_leak_fx")
	var body := rig.substr(i0, 900)
	_ok(i0 >= 0 and body.find("ArrayMesh") < 0 and body.find("add_surface_from_arrays") < 0, "per-frame spray sync never builds meshes")
	var organ := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(organ.find("belly_leak") < 0, "organ.gdshader untouched by leak spray")
