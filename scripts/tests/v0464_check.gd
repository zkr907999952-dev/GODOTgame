extends "res://scripts/tests/v0402_check.gd"
## 0.4.64：小肠更细更长密铺 + 设置里「小肠模式」第一屏可见（两大按钮）。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0464_check.gd


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	await _frames(2)

	# 设置面板：小肠模式在内容区前 3 项内，有真实/经典按钮与说明
	var panel: PanelContainer = hud.get("_panel_settings") as PanelContainer
	_ok(panel != null, "settings panel exists")
	# 打开设置并确认滚到顶
	hud.call("_toggle_panel", hud.get("PanelId").SETTINGS if false else 0)  # fallback below
	# PanelId.SETTINGS 通常是枚举；直接设 visible + scroll
	if panel:
		panel.visible = true
		var sc: ScrollContainer = hud.call("_panel_scroll", panel) as ScrollContainer
		if sc:
			sc.scroll_vertical = 0
	var box: Control = hud.find_child("SiModeBox", true, false) as Control
	var br: Button = hud.find_child("SiModeRealistic", true, false) as Button
	var bc: Button = hud.find_child("SiModeClassic", true, false) as Button
	var hint: Label = hud.find_child("SiModeHint", true, false) as Label
	_ok(box != null and br != null and bc != null, "SiModeBox + two buttons present")
	_ok(hint != null and str(hint.text).find("0.4.46") >= 0, "hint mentions pre-0.4.46 classic model")
	if box != null:
		var vbox: Node = box.get_parent()
		var idx := -1
		for i in vbox.get_child_count():
			if vbox.get_child(i) == box:
				idx = i
				break
		_ok(idx >= 1 and idx <= 3, "SiModeBox is among the first items under 设置 (idx %d, after title/touch)" % idx)
		_ok(br.custom_minimum_size.y >= 36.0 and bc.custom_minimum_size.y >= 36.0, "mode buttons are large enough to tap")

	# 经典切换
	hud.call("_on_si_mode_selected", 1)
	await _frames(3)
	_ok(str(org.call("get_si_mode")) == "classic", "classic button switches mode")
	hud.call("_on_si_mode_selected", 0)
	await _frames(3)
	_ok(str(org.call("get_si_mode")) == "realistic", "realistic button switches back")

	# 真实模式更细更长
	var gr = org.call("gut_route")
	var L := 0.0
	var rmin := 9.0
	var n := 0
	for i in gr.P.size():
		if str(gr.K[i]) != "small_intestine":
			continue
		n += 1
		rmin = minf(rmin, float(gr.R[i]))
		if i + 1 < gr.P.size() and str(gr.K[i + 1]) == "small_intestine":
			L += (gr.P[i] as Vector3).distance_to(gr.P[i + 1])
	_ok(L >= 1.70, "realistic SI length >= 1.70 m (%.3f)" % L)
	_ok(rmin <= 0.0075, "realistic SI is thinner (min r %.1f mm)" % (rmin * 1000.0))

	print("v0464_check: fails=", fails)
	quit(1 if fails > 0 else 0)
