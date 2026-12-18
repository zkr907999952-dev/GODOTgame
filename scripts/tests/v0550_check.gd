extends SceneTree
## 0.4.107：检查膨腹顶点调用链、半宽插值与透视关闭时生成的手术腹网。
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(condition: bool, message: String) -> void:
	if not condition:
		fails += 1
		push_error("v0550: FAIL " + message)


# 片元保留剖面纹理。沿函数调用检查，避免只搜索 vertex 正文漏掉间接采样。
func _check_chain() -> void:
	var functions := {}
	var definition := RegEx.create_from_string(r"(?ms)^\w+\s+(\w+)\([^;{}]*\)\s*\{(.*?)^\}")
	var call_rx := RegEx.create_from_string(r"\b(\w+)\s*\(")
	var fixed_loop := RegEx.create_from_string(r"for\s*\(int (\w+) = 0; \1 < (4|SURGERY_PULL_MAXP - 1); \1\+\+\)")
	var comments := RegEx.create_from_string("//[^\\n]*")
	for file in ["skin_common", "skin_deform", "organ_common", "organ_common_extra",
			"belly_common", "surgery_pull", "incision_surface"]:
		var src := FileAccess.get_file_as_string("res://shaders/%s.gdshaderinc" % file)
		for fn in definition.search_all(comments.sub(src, "", true)):
			functions[fn.get_string(1)] = fn.get_string(2)
	var pending := ["vertex", "incision_surface_vertex"]
	var visited := {}
	while not pending.is_empty():
		var fn: String = pending.pop_back()
		if visited.has(fn):
			continue
		visited[fn] = true
		var body: String = functions.get(fn, "")
		_ok(not body.is_empty() and not body.contains("break;"), fn + " body and fixed iteration count")
		_ok(fixed_loop.search_all(body).size() == body.count("for ("), fn + " uses fixed bounds")
		for hit in call_rx.search_all(body):
			var callee := hit.get_string(1)
			_ok(not callee.begins_with("texture") and callee not in ["texelFetch", "torso_profile", "while", "inverse"],
				fn + " calls " + callee)
			if functions.has(callee):
				pending.append(callee)
	for fn in ["skin_half_width", "skin_belly_normal", "belly_skin_offset", "strike_offset", "surgery_pull_offset"]:
		_ok(visited.has(fn), "visited " + fn)


func _check_widths(org: Node, mat: ShaderMaterial) -> void:
	var grid = mat.get_shader_parameter("skin_grid")
	if not grid is Vector2 or grid.y <= 0.0:
		_ok(false, "skin_grid missing")
		return
	var widths := PackedFloat32Array()
	for i in 5:
		var pack = mat.get_shader_parameter("skin_hx%d" % i)
		if not pack is Vector4:
			_ok(false, "missing width pack %d" % i)
			return
		for j in 4:
			widths.append(pack[j])
	var worst := 0.0
	for mm in range(-240, 261):
		var y := mm * 0.001
		var x := clampf((y - grid.x) * grid.y, 0.0, 19.0)
		var hx := 0.0
		for i in 20:
			hx += widths[i] * maxf(1.0 - absf(x - i), 0.0)
		var profile: Vector3 = org.call("torso_profile_at_ab", y)
		worst = maxf(worst, absf(hx - profile.x))
	print("v0550: width_error=", worst, " m")
	_ok(worst < 0.0001, "half width agrees with CPU within 0.1 mm")


func _run() -> void:
	_check_chain()
	for file in ["skin_xray", "skin_xray_fade", "incision_preview", "incision_trail"]:
		var shader := load("res://shaders/%s.gdshader" % file) as Shader
		var uniforms := shader.get_shader_uniform_list().map(func(u): return u.name)
		_ok("skin_grid" in uniforms and "skin_hx4" in uniforms, file + " exposes skin widths")
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 24:
		await process_frame
	var player := main.get_node("Player")
	var org: Node = player.call("get_organs")
	var surgery: Node = player.call("get_surgery")
	org.call("set_xray_enabled", false)
	org.call("clear_xray_sphere")
	_ok(surgery.call("_bake_if_needed"), "create surgical abdomen with xray off")
	var mi := surgery.get("_surgical_mi") as MeshInstance3D
	if mi:
		var mat := mi.get_active_material(0) as ShaderMaterial
		_ok(mat != null and mat.next_pass == null, "surgical skin starts without fade")
		if mat:
			_check_widths(org, mat)
			org.call("set_xray_amount", 0.001)
			org.call("set_xray_enabled", true)
			_ok(mat.next_pass == null, "below aperture threshold")
			org.call("set_xray_amount", 0.38)
			_ok(mat.next_pass != null, "surgical skin restores fade")
			org.call("set_xray_enabled", false)
			_ok(mat.next_pass == null, "surgical fade detached")
			surgery.call("restore_body")
			_ok(not org.get("_skin_fades").has(mat), "restored skin releases surgical material")
	else:
		_ok(false, "missing surgical mesh")
	print("v0550_check: fails=", fails)
	quit(1 if fails > 0 else 0)
