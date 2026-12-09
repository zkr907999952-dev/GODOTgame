extends "res://scripts/tests/v0468_check.gd"
## t144u 追加：手机上「运行时第一次出现 SpotLight3D」→ Mobile Vulkan 编不过变大的脏器着色器 → 脏器整体消失（0.4.70，用户已在真机确认）。
## 约定：手机上不许出现聚光灯（探头灯在手机上是 OmniLight3D，t140u）；桌面可以是聚光灯。
##   1) 源码审计（递归扫 res://scripts，排除 res://scripts/tests）：唯一允许 `SpotLight3D.new(` 的是 scripts/interact/endoscope_mode.gd，
##      而且它所在函数里必须有 `probe_light_omni` 判断（手机 / ROUCHANG_PROBE_LIGHT=omni 时走 OmniLight3D）。其它文件出现 SpotLight3D.new → 失败；
##      场景文件（.tscn/.scn/.glb）里也不许有 SpotLight3D 节点。
##   2) 手机探测约定：endoscope_mode 里 `probe_light_omni: bool = OS.has_feature("mobile") or OS.get_environment("ROUCHANG_PROBE_LIGHT") == "omni"`（本测试只读源码，不改该文件）。
##   3) 运行时：主场景启动后树里没有 SpotLight3D；
##   4) 窥器（speculum_tool）：旧 CanalLight 在 0.4.22 已取消（_ensure_canal_light 只删不建）；放入窥器（debug_insert_speculum）后整棵树里仍然没有 SpotLight3D。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0482_no_runtime_spotlight_check.gd

func _walk_gd(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for s in d.get_directories():
		_walk_gd(dir.path_join(s), out)


func _strip(src: String) -> String:
	var out := ""
	for line in src.split("\n"):
		var i := line.find("##")
		out += (line.substr(0, i) if i >= 0 else line) + "\n"
	return out


func _func_of(src: String, pos: int) -> String:
	var head := src.substr(0, pos)
	var i := head.rfind("\nfunc ")
	if i < 0:
		return ""
	var j := src.find("\nfunc ", i + 1)
	return src.substr(i, (j - i) if j >= 0 else -1)


func _scene_has_spot(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var data := f.get_buffer(f.get_length())
	return data.get_string_from_utf8().find("SpotLight3D") >= 0 or data.hex_encode().find("53706f744c696768743344".to_lower()) >= 0


func _count_spots(n: Node) -> int:
	return n.find_children("*", "SpotLight3D", true, false).size()


func _run() -> void:
	# 1) 源码审计
	var files: Array = []
	_walk_gd("res://scripts", files)
	var offenders: Array = []
	var allowed_ok := false
	for p in files:
		if str(p).begins_with("res://scripts/tests/"):
			continue
		var src := _strip(FileAccess.get_file_as_string(p))
		var pos := src.find("SpotLight3D.new(")
		while pos >= 0:
			if str(p) == "res://scripts/interact/endoscope_mode.gd":
				var body := _func_of(src, pos)
				allowed_ok = body.find("probe_light_omni") >= 0
				if not allowed_ok:
					offenders.append(str(p) + " (no probe_light_omni guard in the creating function)")
			else:
				offenders.append(str(p))
			pos = src.find("SpotLight3D.new(", pos + 1)
	_ok(offenders.is_empty(), "no SpotLight3D.new() outside the guarded probe light (offenders: %s)" % str(offenders))
	_ok(allowed_ok, "endoscope probe light spot creation is guarded by probe_light_omni (mobile / ROUCHANG_PROBE_LIGHT=omni -> OmniLight3D)")

	# 场景 / 资源里的灯节点
	var scene_spots: Array = []
	var dirs: Array = ["res://scenes", "res://assets"]
	while not dirs.is_empty():
		var dp: String = dirs.pop_back()
		var dd := DirAccess.open(dp)
		if dd == null:
			continue
		for f in dd.get_files():
			var full := dp.path_join(f)
			if f.ends_with(".tscn") or f.ends_with(".scn") or f.ends_with(".glb") or f.ends_with(".gltf"):
				if _scene_has_spot(full):
					scene_spots.append(full)
		for s in dd.get_directories():
			dirs.append(dp.path_join(s))
	_ok(scene_spots.is_empty(), "no SpotLight3D nodes in scene / model files (%s)" % str(scene_spots))

	# 2) 探测约定
	var em := _strip(FileAccess.get_file_as_string("res://scripts/interact/endoscope_mode.gd"))
	_ok(em.find("var probe_light_omni: bool = OS.has_feature(\"mobile\") or OS.get_environment(\"ROUCHANG_PROBE_LIGHT\") == \"omni\"") >= 0, "probe_light_omni detection = mobile feature or ROUCHANG_PROBE_LIGHT=omni")

	# 3) 运行时启动
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	_ok(_count_spots(root) == 0, "no SpotLight3D in the tree after startup (%d)" % _count_spots(root))

	# 4) 窥器
	player = main.get_node("Player")
	var s: Node = player.call("get_surgery") if player.has_method("get_surgery") else null
	var placed := false
	if s != null:
		if s.has_method("enter_surgery"):
			s.call("enter_surgery")
			await _frames(6)
		if s.has_method("debug_insert_speculum"):
			placed = bool(s.call("debug_insert_speculum"))
		await _frames(10)
	_ok(_count_spots(root) == 0, "speculum present (inserted=%s): still no SpotLight3D anywhere (%d)" % [str(placed), _count_spots(root)])
	if s != null:
		var canal: Dictionary = s.call("debug_canal_light") if s.has_method("debug_canal_light") else {}
		_ok(not bool(canal.get("visible", false)) and float(canal.get("energy", 0.0)) <= 0.001, "speculum has no canal light (%s)" % str(canal))
	print("v0482_no_runtime_spotlight_check: fails=", fails)
	quit(1 if fails > 0 else 0)
