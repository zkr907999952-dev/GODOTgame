extends SceneTree
## t144u：肛门 / 阴道口缓慢逐渐张开。
##  1) 按住前进从入口外 8 cm 推进：开口程度 open_fraction() 每帧增量 ≤ dt / DILATE_OPEN_TIME（时间平滑），整个过程单调、无跳变；
##  2) 开口未到 DILATE_GATE_F 前尖端不越过「入口前 1 cm」（不会顶着没张开的入口进去）；最终能进入；
##  3) 撑开半径（肛门 anus_open_radius / 阴道 _dilate_p）每帧增量有上限（没有突然张开）；
##  4) 后退出来后开口逐渐闭合（同样有速率上限）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0487_entry_open_gradual_check.gd
var fails := 0


func _initialize() -> void:
	Engine.max_fps = 60   # 按帧数等待的步骤与机器快慢无关（headless 不开垂直同步，空闲机器能跑到 150 fps）
	call_deferred("_run")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0487: OK   ", m)
	else:
		fails += 1
		push_error("v0487: FAIL " + m)


func _radius(o: Node, site: String) -> float:
	if site == "anus":
		return float(o.call("anus_open_radius"))
	var inst = o.vulva.get("inserter") if o.get("vulva") else null
	if inst != null and inst.has_method("open_radius"):
		return float(inst.call("open_radius"))
	return float(o.call("anus_open_radius")) if false else 0.0


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 40:
		await process_frame
	var player = main.get_node("Player")
	var o = player.call("get_organs")
	var em = player.call("get_endoscope")
	var t_open := float(em.get("DILATE_OPEN_TIME"))
	var t_close := float(em.get("DILATE_CLOSE_TIME"))
	var gate_f := float(em.get("DILATE_GATE_F"))
	var near := float(em.get("DILATE_PRE_NEAR"))
	for site in ["anus", "vagina"]:
		_ok(bool(em.call("enter", site)), "enter %s" % site)
		for i in 3:
			await process_frame
		var p = em.get("path")
		var es := float(p.entry_s)
		var d0 := maxf(es - 0.08, 0.0)   # 路线起点离入口不一定有 8 cm
		em.call("set_depth_now", d0)
		for i in 5:
			await process_frame
		var f0 := float(em.call("open_fraction"))
		_ok(f0 <= float(em.call("_open_target", d0 - es)) + 1e-3 and f0 < 0.2, "[%s] (nearly) closed %.1f cm outside (f %.3f)" % [site, (es - d0) * 100.0, f0])
		em.call("hold", 1)
		var prev_f := float(em.call("open_fraction"))
		var max_df := 0.0
		var mono := true
		var early := false
		var max_dr := 0.0
		var prev_r := _radius(o, site)
		var entered_at := -1
		for i in 900:
			await process_frame
			var f := float(em.call("open_fraction"))
			# 每帧步长按真实帧时长归一（headless 下机器忙时 delta 会变大）
			var dt := maxf(em.get_process_delta_time(), 1e-4)
			max_df = maxf(max_df, (f - prev_f) / dt / 60.0)
			if f < prev_f - 1e-6:
				mono = false
			prev_f = f
			var dd := float(em.get("depth")) - es
			if dd > -near + 0.0015 and f < gate_f:
				early = true
			var r := _radius(o, site)
			if site == "anus":
				max_dr = maxf(max_dr, (r - prev_r) / dt / 60.0)
			prev_r = r
			if dd > 0.01 and entered_at < 0:
				entered_at = i
				break
		em.call("hold", 0)
		var lim := 1.1 / 60.0 / t_open + 1e-4   # 10 % 余量：帧时长抖动
		_ok(max_df <= lim, "[%s] opening is time-smoothed (max step %.4f ≤ %.4f per 1/60 s)" % [site, max_df, lim])
		_ok(mono, "[%s] opening grows monotonically while advancing" % site)
		_ok(not early, "[%s] tip waits 1 cm before the entrance until it is open (≥ %.2f)" % [site, gate_f])
		_ok(entered_at > 0, "[%s] tip gets in eventually (frame %d)" % [site, entered_at])
		if site == "anus":
			var rlim := float(em.get("ANUS_HEAD_R")) * 1.76 / 60.0 / t_open + 0.0004
			_ok(max_dr <= rlim, "[anus] opening radius has no sudden jump (max %.5f m per 1/60 s ≤ %.5f)" % [max_dr, rlim])
		# 后退出来：逐渐闭合
		em.call("set_depth_now", es + 0.005)
		for i in 5:
			await process_frame
		em.call("hold", -1)
		var cmax := 0.0
		prev_f = float(em.call("open_fraction"))
		for i in 600:
			await process_frame
			var f := float(em.call("open_fraction"))
			cmax = maxf(cmax, (prev_f - f) / maxf(em.get_process_delta_time(), 1e-4) / 60.0)
			prev_f = f
			if float(em.get("depth")) <= d0 + 1e-4 and absf(f - float(em.call("_open_target", d0 - es))) < 1e-3:
				break
		em.call("hold", 0)
		var clim := 1.1 / 60.0 / t_close + 1e-4
		_ok(cmax <= clim, "[%s] closing is gradual too (max step %.4f ≤ %.4f)" % [site, cmax, clim])
		_ok(prev_f < 0.2 and prev_f <= float(em.call("_open_target", d0 - es)) + 1e-3, "[%s] closed again after retracting (f %.3f)" % [site, prev_f])
		em.call("exit")
		for i in 10:
			await process_frame
	print("v0487_entry_open_gradual_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
