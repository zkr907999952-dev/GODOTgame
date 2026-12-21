extends "res://scripts/tests/v0538_uterus_balloon_check.gd"
## t223u 子宫气球 + 膨腹 + 肠压 叠加性能剖析（无头）：HOME=/tmp timeout 900 /home/box/bin/godot --headless --fixed-fps 60 --path . -s res://tools/profile_balloon_stack.gd
var T := {}
var N := {}

func _t(name: String, t0: int) -> void:
	T[name] = int(T.get(name, 0)) + (Time.get_ticks_usec() - t0)
	N[name] = int(N.get(name, 0)) + 1

func _dump(title: String, frames: int) -> void:
	print("== ", title, " (", frames, " frames) ==")
	var keys := T.keys()
	keys.sort_custom(func(a, b): return int(T[a]) > int(T[b]))
	for k in keys:
		print("  %-30s %8.3f ms/frame  (calls %d)" % [k, float(T[k]) / 1000.0 / float(frames), int(N[k])])
	T.clear()
	N.clear()

func _real(org: Node, frames: int, title: String) -> void:
	var tot := 0
	var ls := 0
	var arr: Array = []
	for i in frames:
		var t0 := Time.get_ticks_usec()
		await process_frame
		var d := Time.get_ticks_usec() - t0
		arr.append(d)
		tot += d
		ls += int(org.get("last_step_usec"))
	arr.sort()
	var vf = org.call("vulva_flaps")
	print("  ub_skin_builds=%s ub_rest_builds=%s vulva=%s" % [org.get("ub_skin_builds"), org.get("ub_rest_builds"), (str(vf.call("step_usec_this_frame")) + " us") if vf else "n/a"])
	print("[%s] real frames: avg %.2f ms  p95 %.2f ms  org.step avg %.3f ms" % [title, tot / 1000.0 / frames, arr[int(frames * 0.95)] / 1000.0, ls / 1000.0 / frames])

func _manual(org: Node, ctl: Node, frames: int, dt: float) -> void:
	for i in frames:
		var t0 := Time.get_ticks_usec()
		var t := t0
		ctl.call("_push_balloon"); _t("ctl._push_balloon", t)
		t = Time.get_ticks_usec()
		ctl.call("_update_tube"); _t("ctl._update_tube", t)
		t = Time.get_ticks_usec()
		org.call("_step_gut_physics", dt); _t("_step_gut_physics", t)
		t = Time.get_ticks_usec()
		org.call("_push_gut_spasm", dt); _t("_push_gut_spasm", t)
		t = Time.get_ticks_usec()
		org.call("_update_frame"); _t("_update_frame", t)
		t = Time.get_ticks_usec()
		org.call("_step_belly_jiggle", dt); _t("_step_belly_jiggle", t)
		t = Time.get_ticks_usec()
		org.call("_step_uterus_inflate"); _t("_step_uterus_inflate", t)
		t = Time.get_ticks_usec()
		org.call("_push_belly_uniforms"); _t("_push_belly_uniforms", t)
		t = Time.get_ticks_usec()
		org.call("_step_gut_spread", dt); _t("_step_gut_spread", t)
		t = Time.get_ticks_usec()
		org.call("_sync_belly_fx"); _t("_sync_belly_fx", t)
		t = Time.get_ticks_usec()
		org.call("_count_belly_regions"); _t("_count_belly_regions", t)
		t = Time.get_ticks_usec()
		org.call("_step_belly_hernia", dt); _t("_step_belly_hernia", t)
		t = Time.get_ticks_usec()
		org.call("_sync_gut_balloons"); _t("_sync_gut_balloons", t)
		t = Time.get_ticks_usec()
		org.call("_step_tools", dt); _t("_step_tools", t)
		t = Time.get_ticks_usec()
		org.call("_apply_organ_visibility"); _t("_apply_organ_visibility", t)
		t = Time.get_ticks_usec()
		org.call("_push_uniforms"); _t("_push_uniforms", t)
		t = Time.get_ticks_usec()
		org.call("_update_fx"); _t("_update_fx", t)
		t = Time.get_ticks_usec()
		org.call("_update_props"); _t("_update_props", t)
		t = Time.get_ticks_usec()
		org.call("_tick_gut_route"); _t("_tick_gut_route", t)
		t = Time.get_ticks_usec()
		org.call("_update_skin_bullet_marks"); _t("_update_skin_bullet_marks", t)
		t = Time.get_ticks_usec()
		org.call("_push_gut_press_windows"); _t("_push_gut_press_windows", t)
		_t("ALL(sum)", t0)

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
	var gp = org.call("gut_physics")
	gp.reset()
	org.call("belly_snap")
	var vm := await _enter_vagina(org)
	vm.call("set_tool", "uterus_balloon")
	await _frames(4)
	var ctl: Node = vm.call("tool_controller")
	await _real(org, 120, "baseline vagina mode")
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv + 0.02)
	await _phys(3)
	ctl.call("set_balloon_ml", 3000.0)
	# 肠压 + 膨腹
	for sid in range(0, 60):
		gp.inject(sid, 300.0, 60.0)
	await _real(org, 24, "balloon + gut gas (initial)")
	await _real(org, 120, "balloon + gut gas")
	var scope: Node = player.call("get_endoscope")
	if scope.call("enter", "anus"):
		scope.call("set_depth_now", 0.25)
		await _real(org, 120, "balloon + gut gas + scope")
	_manual(org, ctl, 120, 1.0 / 60.0)
	_dump("manual breakdown balloon+gas (scope if available)", 120)
	ctl.call("set_balloon_ml", 0.0)
	await _real(org, 120, "gut gas (scope if available)")
	_manual(org, ctl, 120, 1.0 / 60.0)
	_dump("manual breakdown gas (scope if available)", 120)
	quit(0)
