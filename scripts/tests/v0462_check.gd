extends "res://scripts/tests/v0414_check.gd"
## 0.4.62（t146u）手术扯肠时体内肠管的位移过渡：中心线无尖角（切线折角测试）、两端 C1 衔接、逐帧连续。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0462_check.gd

const PullCurve := preload("res://scripts/organs/gut_pull_curve.gd")
const STEP := 0.003            # 取样弧长步（m）；管中线半径 r 对应单步折角 ≈ STEP / r
const MAX_TURN_DEG := 36.0     # 单步折角上限 ≈ 弯半径 >= 4.8 mm（旧公式最高 100°+）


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
		print("v0462_check: fails=", fails)
		quit(1)
		return
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	await _open_wound()
	await _check_corners()
	await _check_temporal()
	print("v0462_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _si_mat() -> ShaderMaterial:
	var rig: Node = _organ_rig()
	for mi in rig.get("organ_meshes"):
		if mi != null and str(mi.get_meta("organ_kind", "")) == "small_intestine":
			return mi.material_override as ShaderMaterial
	return null


## 取一侧曲线（世界坐标）：t = 0（断端 = 锚点）到 t = 1（原路线）等弧长点 + 其后原路线。折角只统计曲线段 + 接缝（原路线自身的弯不算）。
func _centerline(gr, c: Dictionary, ls: float) -> PackedVector3Array:  # 末尾追加的原路线点只用来检查接缝处的折角
	var pos: PackedVector3Array = c["pos"]
	var tans: PackedVector3Array = c["tan"]
	var lb := float(c["lb"])
	var out := PackedVector3Array()
	var n := maxi(int(lb / STEP), 4)
	for i in n + 1:
		out.append(PullCurve.eval_table(pos, tans, float(i) / float(n))["pos"])
	var ae := float(c["ae"])
	var side := int(c["side"])
	if ae + side * 0.03 / ls > 0.0 and ae + side * 0.03 / ls < 1.0 and ae > 0.0 and ae < 1.0:
		for k in range(1, 11):
			var sm: Dictionary = gr.call("sample_along", "small_intestine", ae + side * float(k) * 0.003 / ls, true)
			out.append(sm["pos"])
	return out


func _turns(pts: PackedVector3Array, last: int) -> Dictionary:
	var worst := 0.0
	var widx := -1
	var rmin := 1e9
	var rev := 0
	for i in range(1, mini(last, pts.size() - 1)):
		var a := pts[i] - pts[i - 1]
		var b := pts[i + 1] - pts[i]
		if a.length() < 1e-6 or b.length() < 1e-6:
			continue
		var ang := a.angle_to(b)
		if ang > deg_to_rad(90.0):
			rev += 1
		if ang > worst:
			widx = i
		worst = maxf(worst, ang)
		rmin = minf(rmin, 0.5 * (a.length() + b.length()) / maxf(ang, 1e-6))
	return {"deg": rad_to_deg(worst), "rmin": rmin, "rev": rev, "idx": widx}


func _check_corners() -> void:
	var rig: Node = _organ_rig()
	var gr = rig.call("gut_route")
	_ok(gr != null and bool(gr.ok), "gut route available")
	var worst_deg := 0.0
	var worst_tag := ""
	var n_curves := 0
	var bad_ends := 0
	var bad_ratio := 0
	for al in [0.15, 0.35, 0.5, 0.65, 0.85]:
		for fed in [0.12, 0.25, 0.45]:
			s.call("restore_extracted_organs")
			await _frames(1)
			if not bool(s.call("debug_begin_si_along", al, 0.05)):
				continue
			var rope: Node = (s.get("_gut_pulls")[0] as Dictionary)["rope"]
			rope.set("fed_len", fed)
			for _i in 8:
				s.call("_update_guts", 1.0 / 60.0)
			var st: Dictionary = rig.call("gut_pull_state")
			if st.is_empty():
				continue
			var ls := float(st["ls"])
			for side in ["m", "p"]:
				var c: Dictionary = st["curve_" + side]
				if c.is_empty():
					continue
				n_curves += 1
				var pts := _centerline(gr, c, ls)
				var tr := _turns(pts, maxi(int(float(c["lb"]) / STEP), 4) + 2)
				var tag := "along %.2f fed %.2f %s: max turn %.1f deg, min radius %.1f mm at %d/%d (lb %.3f lt %.3f h %s)" % [al, fed, side, float(tr["deg"]), float(tr["rmin"]) * 1000.0, int(tr["idx"]), pts.size(), float(c["lb"]), float(c["lt"]), str(c["h"])]
				if float(tr["deg"]) > worst_deg:
					worst_deg = float(tr["deg"])
					worst_tag = tag
				if int(tr["rev"]) > 0:
					print("  reversal: ", tag)
					worst_deg = 999.0
				# 端点衔接：起点 = 锚点且切线 = 拉出方向；终点 = 原路线点且切线 = 路线切线
				var pos: PackedVector3Array = c["pos"]
				var tans: PackedVector3Array = c["tan"]
				var anchor: Vector3 = st["a_" + side]
				var dir: Vector3 = st["d_" + side]
				var e0 := pos[0].distance_to(anchor)
				var c0 := tans[0].dot(dir)
				var sm: Dictionary = gr.call("sample_along", "small_intestine", float(c["ae"]), true)
				var e1 := pos[pos.size() - 1].distance_to(sm["pos"])
				var tt: Vector3 = sm["tangent"]
				if int(c["side"]) < 0:
					tt = -tt
				var c1 := tans[tans.size() - 1].dot(tt)
				if e0 > 0.001 or c0 < 0.999 or e1 > 0.001 or c1 < 0.999:
					bad_ends += 1
					print("  ends: ", tag, " e0=%.4f c0=%.4f e1=%.4f c1=%.4f" % [e0, c0, e1, c1])
				var ratio := float(c["lb"]) / float(c["lt"])
				if float(c["lt"]) > 0.05 and (ratio < 0.30 or ratio > 2.2):
					bad_ratio += 1
					print("  ratio: ", tag, " lb/lt=%.2f" % ratio)
	_ok(n_curves >= 20, "curves built for many pull states (%d)" % n_curves)
	_ok(worst_deg <= MAX_TURN_DEG, "tangent corners: worst per-3mm turn %.1f deg <= %.0f (%s)" % [worst_deg, MAX_TURN_DEG, worst_tag])
	_ok(bad_ends == 0, "curve starts at the wound anchor along the pull direction and rejoins the original route C1 (%d bad)" % bad_ends)
	_ok(bad_ratio == 0, "arc length stays within 0.30~2.2x of the original stretch (%d bad)" % bad_ratio)


## 逐帧连续：fed 以 1 cm/帧 拉出，固定的肠壁点（固定 along）逐帧位移有界（无跳变）。
func _vertex_pos(gr, st: Dictionary, a: float) -> Vector3:
	var lo := float(st["lo"])
	var cm: Dictionary = st["curve_m"]
	if not cm.is_empty() and a < lo:
		var t := (lo - a) / float(cm["tail"])
		if t < 1.0:
			var c: Dictionary = PullCurve.eval_table(cm["pos"], cm["tan"], t)
			var orig: Dictionary = gr.call("sample_along", "small_intestine", a, true)
			var k := float(st["strength"]) * (1.0 - smoothstep(0.85, 1.0, t))
			return (orig["pos"] as Vector3).lerp(c["pos"], k)
	return (gr.call("sample_along", "small_intestine", a, true) as Dictionary)["pos"]


func _check_temporal() -> void:
	var rig: Node = _organ_rig()
	var gr = rig.call("gut_route")
	s.call("restore_extracted_organs")
	await _frames(1)
	_ok(bool(s.call("debug_begin_si_along", 0.5, 0.05)), "temporal: pull begun")
	var rope: Node = (s.get("_gut_pulls")[0] as Dictionary)["rope"]
	var prev := PackedVector3Array()
	var worst := 0.0
	var worst_at := ""
	var fed := 0.06
	while fed <= 0.60:
		rope.set("fed_len", fed)
		s.call("_update_guts", 1.0 / 60.0)
		var st: Dictionary = rig.call("gut_pull_state")
		if not st.is_empty():
			var cur := PackedVector3Array()
			for k in 8:
				cur.append(_vertex_pos(gr, st, 0.33 - 0.012 * float(k)))
			if prev.size() == cur.size():
				for k in 8:
					var dd := cur[k].distance_to(prev[k])
					if dd > 0.012:
						print("  jump fed %.2f k %d dd %.1f mm tail %.3f lo %.4f h %s" % [fed, k, dd * 1000.0, float((st["curve_m"] as Dictionary).get("tail", -1.0)), float(st["lo"]), str((st["curve_m"] as Dictionary).get("h", 0))])
					if dd > worst:
						worst = dd
						worst_at = "fed %.2f k %d" % [fed, k]
			prev = cur
		fed += 0.01
	print("  temporal worst per-frame shift %.1f mm (%s)" % [worst * 1000.0, worst_at])
	_ok(worst < 0.035, "per-frame displacement of the in-body gut wall is bounded (%.1f mm at 1 cm fed/frame)" % [worst * 1000.0])
	s.call("restore_body")
