extends "res://scripts/tests/v0402_check.gd"
## 0.4.63（t153u / t158u）：内脏黑斑兜底（不再写 NORMAL_MAP，真机关 nmap）、扯肠圆角收紧、小肠模式置顶。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0463_check.gd


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	var org: Node = player.call("get_organs")
	await _frames(2)

	# 着色器：不再写 NORMAL_MAP（会触发引擎内置路径的切线 NaN）；有 nmap_on。
	var src := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(src.find("NORMAL_MAP =") < 0 and src.find("\tNORMAL_MAP_DEPTH") < 0, "organ.gdshader does not write NORMAL_MAP")
	_ok(src.find("nmap_on") >= 0, "organ.gdshader has nmap_on")
	var mat: ShaderMaterial = null
	for mi in org.get("organ_meshes"):
		if mi != null and str(mi.get_meta("organ_kind", "")) == "small_intestine":
			mat = mi.material_override as ShaderMaterial
			break
	_ok(mat != null, "SI material found")
	if mat != null:
		_ok(mat.get_shader_parameter("nmap_on") != null, "nmap_on uniform present")
		# 桌面 / headless 默认开；真机在 organ_rig 里关
		_ok(bool(mat.get_shader_parameter("nmap_on")) == (not OS.has_feature("mobile")), "nmap_on matches platform (mobile off)")

	# 扯肠曲线更紧：MULT / LT_MAX 收小
	var Curve = load("res://scripts/organs/gut_pull_curve.gd")
	_ok(float(Curve.MULT) <= 1.6 and float(Curve.LT_MAX) <= 0.16, "pull curve tighter (MULT %.2f LT_MAX %.2f)" % [float(Curve.MULT), float(Curve.LT_MAX)])

	# 小肠模式选项在设置面板顶部附近
	var box: Node = hud.find_child("SiModeBox", true, false)
	var br: Button = hud.find_child("SiModeRealistic", true, false) as Button
	var bc: Button = hud.find_child("SiModeClassic", true, false) as Button
	_ok(box != null and br != null and bc != null, "SiModeBox with Realistic/Classic buttons")
	if br != null and bc != null:
		_ok(str(br.text).find("真实") >= 0 and str(bc.text).find("经典") >= 0, "button labels 真实/经典")
		var vbox: Node = box.get_parent()
		var idx := -1
		if vbox:
			for i in vbox.get_child_count():
				if vbox.get_child(i) == box:
					idx = i
					break
		_ok(idx >= 0 and idx <= 3, "SiModeBox near top of settings (child idx %d)" % idx)
	var hint: Label = hud.find_child("SiModeHint", true, false) as Label
	_ok(hint != null and str(hint.text).find("0.4.46") >= 0, "hint explains classic = pre-0.4.46 model")

	# 经典切换仍可用
	org.call("set_si_mode", "classic", false)
	await _frames(2)
	_ok(str(org.call("get_si_mode")) == "classic", "classic mode switches")
	org.call("set_si_mode", "realistic", false)
	await _frames(2)
	_ok(str(org.call("get_si_mode")) == "realistic", "back to realistic")

	print("v0463_check: fails=", fails)
	quit(1 if fails > 0 else 0)
