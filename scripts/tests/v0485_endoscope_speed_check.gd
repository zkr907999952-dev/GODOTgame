extends SceneTree
## t144u：内窥镜推进速度——按住不加速（恒速）、整体慢、越深越慢（消化道 + 阴道）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0485_endoscope_speed_check.gd
var fails := 0


func _initialize() -> void:
	Engine.max_fps = 60   # 按帧数等待的步骤与机器快慢无关（headless 不开垂直同步，空闲机器能跑到 150 fps）
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0485: OK   ", m)
	else:
		fails += 1
		push_error("v0485: FAIL " + m)


## 在 d0 处按住 secs 秒，返回平均速度（不过关口：用目标深度的增量）
func _hold_rate(em: Node, d0: float, secs: float) -> float:
	em.call("set_depth_now", d0)
	var g0 := float(em.get("depth_goal"))
	em.call("hold", 1)
	var n := int(secs * 60.0)
	await _frames(n)
	em.call("hold", 0)
	return (float(em.get("depth_goal")) - g0) / secs


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	var player = main.get_node("Player")
	var em: Node = player.call("get_endoscope")
	_ok(not ("HOLD_ACCEL" in em), "no hold-to-accelerate constant left")
	for site in ["anus", "vagina"]:
		_ok(bool(em.call("enter", site)), "enter %s" % site)
		await _frames(4)
		var p = em.get("path")
		var L := float(em.call("path_length"))
		var d_in := float(p.entry_s) + (0.10 if site == "anus" else 0.02)
		em.call("set_depth_now", d_in)
		var s_early := float(em.call("hold_speed"))
		em.call("hold", 1)
		await _frames(30)
		var s_mid := float(em.call("hold_speed"))
		await _frames(150)
		var s_late := float(em.call("hold_speed"))
		em.call("hold", 0)
		var moved := float(em.get("depth")) - d_in
		# 恒速：按住 3 秒里速度只因深度略降，不升
		_ok(s_late <= s_early + 1e-6 and s_mid <= s_early + 1e-6, "[%s] holding does not accelerate (%.4f → %.4f → %.4f m/s)" % [site, s_early, s_mid, s_late])
		var cap := 0.05 if site == "anus" else 0.025
		_ok(s_early <= cap + 1e-6 and s_early > cap * 0.5, "[%s] slow start speed %.4f m/s (≤ %.3f)" % [site, s_early, cap])
		_ok(moved > 0.0 and moved <= cap * 3.0 + 0.01, "[%s] 3 s hold moves %.3f m (≤ %.3f)" % [site, moved, cap * 3.0 + 0.01])
		# 越深越慢
		em.call("set_depth_now", float(p.entry_s) + 0.01)
		var k_sh := float(em.call("depth_speed_k"))
		em.call("set_depth_now", L * 0.9)
		var k_dp := float(em.call("depth_speed_k"))
		_ok(k_dp < k_sh - 0.2 and k_dp >= 0.55, "[%s] deeper is slower (k %.2f → %.2f)" % [site, k_sh, k_dp])
		# 滚轮一格追目标的速度也受限
		em.call("set_depth_now", d_in)
		em.call("wheel", 1.0)
		await _frames(6)
		var step := float(em.get("depth")) - d_in
		_ok(step <= 0.12 * 0.1 + 1e-4, "[%s] wheel step catches up slowly (%.4f m in 0.1 s)" % [site, step])
		em.call("force_off")
		await _frames(10)
	print("v0485_endoscope_speed_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
