extends SceneTree
## 无头检查透视材质、参数与源码约束。有显示时另测膨腹透视窗左右两侧像素。
##   godot --headless --path . --rendering-method mobile -s res://scripts/tests/mobile_xray_check.gd
##   真实渲染时去掉 --headless，按平台选择 --rendering-driver vulkan 或 opengl3。

var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("mxray: OK   ", msg)
	else:
		fails += 1
		push_error("mxray: FAIL " + msg)


func _run() -> void:
	var method := RenderingServer.get_current_rendering_method()
	print("mxray: rendering-method=", method)
	var organ_src := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	var skin_src := FileAccess.get_file_as_string("res://shaders/skin_xray.gdshader")
	_ok(organ_src.find("SSS_STRENGTH") < 0, "no SSS_STRENGTH")
	_ok(organ_src.find("CLEARCOAT") < 0, "no CLEARCOAT")
	_ok(skin_src.find("ALPHA_SCISSOR_THRESHOLD") >= 0, "alpha scissor hole")
	_ok(skin_src.find("if (hole > 0.07) discard") < 0, "hole not discarded")
	var skin_c := FileAccess.get_file_as_string("res://shaders/skin_common.gdshaderinc")
	_ok(skin_c.find("prof_tex") >= 0, "profile uses texture")
	_ok(skin_c.find("uniform float prof_y[24]") < 0, "no float[24] profile arrays")
	_ok(skin_c.find("prof_bias") >= 0 and skin_c.find("prof_scale") >= 0, "RGBA8 bias/scale decode")
	_ok(skin_c.find("xray_hole_analytic") >= 0 and skin_c.find("hole_center") >= 0, "analytic texture-free hole")

	var fade_src := FileAccess.get_file_as_string("res://shaders/skin_xray_fade.gdshader")
	for src in [skin_src, fade_src]:
		_ok(src.contains('#include "res://shaders/skin_common.gdshaderinc"')
			and src.contains("xray_hole(v_ab)") and not src.contains("void vertex("),
			"skin passes share displacement and aperture")
	var vertex := skin_c.get_slice("void vertex() {", 1).get_slice("\n}", 0)
	_ok(not vertex.is_empty() and not vertex.contains("texture(") and not vertex.contains("torso_profile(")
		and vertex.contains("skin_half_width(l.y)"), "no profile lookup or texture in skin vertex")
	_ok(vertex.contains("off += bo;") and vertex.contains("VERTEX += inv_basis * off_w;")
		and not skin_c.contains("IN_SHADOW_PASS"), "unconditional belly displacement across passes")
	_ok(skin_src.contains("!FRONT_FACING && xray > 0.001")
		and skin_src.contains("belly_b.w * smoothstep(") and skin_src.contains("belly_b.x)")
		and skin_src.contains("EMISSION = lining_color * ")
		and not skin_c.contains("albedo = cavity_color"), "inflated xray lining has a light floor")

	# 编译材质：挂到场景里让渲染器实际 set_code
	var world := Node3D.new()
	root.add_child(world)
	var cam := Camera3D.new()
	cam.current = true
	cam.position = Vector3(0, 0, 0.6)
	world.add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, 30, 0)
	world.add_child(light)

	var skin_sh := load("res://shaders/skin_xray.gdshader") as Shader
	var organ_sh := load("res://shaders/organ.gdshader") as Shader
	_ok(skin_sh != null and organ_sh != null, "shaders load")

	var skin_mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.2
	sm.height = 0.4
	skin_mi.mesh = sm
	var skin_mat := ShaderMaterial.new()
	skin_mat.shader = skin_sh
	skin_mat.set_shader_parameter("xray", 0.85)
	skin_mi.material_override = skin_mat
	world.add_child(skin_mi)

	var organ_mi := MeshInstance3D.new()
	organ_mi.mesh = sm.duplicate()
	organ_mi.position = Vector3(0, 0, -0.02)
	var organ_mat := ShaderMaterial.new()
	organ_mat.shader = organ_sh
	organ_mat.set_shader_parameter("base_color", Color(0.77, 0.47, 0.42))
	organ_mat.set_shader_parameter("wet", 0.45)
	organ_mi.material_override = organ_mat
	world.add_child(organ_mi)

	for i in 8:
		await process_frame

	# 无头模式只能验证材质绑定，不能由此推断 GPU 编译成功。
	_ok(skin_mi.material_override is ShaderMaterial, "skin still ShaderMaterial")
	_ok(organ_mi.material_override is ShaderMaterial, "organ still ShaderMaterial")
	var smat := skin_mi.material_override as ShaderMaterial
	var omat := organ_mi.material_override as ShaderMaterial
	_ok(smat.shader == skin_sh, "skin shader stayed bound")
	_ok(omat.shader == organ_sh, "organ shader stayed bound")
	_ok(absf(float(smat.get_shader_parameter("xray")) - 0.85) < 0.01, "xray uniform retained")

	# 编码闭环：用 RGBA8（不是 RGBAF）上传带符号剖面，再用 bias/scale 还原。
	# 若此路径在 Mobile 渲染器下把格式改掉或丢掉负数，真机窗口也会彻底消失。
	var raw := PackedColorArray([
		Color(-0.20, 0.14, 0.08, -0.07),
		Color(-0.02, 0.16, 0.09, -0.08),
		Color(0.12, 0.13, 0.07, -0.06),
	])
	var mn := Vector4(INF, INF, INF, INF)
	var mx := Vector4(-INF, -INF, -INF, -INF)
	for c in raw:
		mn = Vector4(minf(mn.x, c.r), minf(mn.y, c.g), minf(mn.z, c.b), minf(mn.w, c.a))
		mx = Vector4(maxf(mx.x, c.r), maxf(mx.y, c.g), maxf(mx.z, c.b), maxf(mx.w, c.a))
	var bias := Vector4(mn.x - 0.02, mn.y - 0.02, mn.z - 0.02, mn.w - 0.02)
	var scale := Vector4(mx.x - bias.x + 0.02, mx.y - bias.y + 0.02, mx.z - bias.z + 0.02, mx.w - bias.w + 0.02)
	var img := Image.create(24, 1, false, Image.FORMAT_RGBA8)
	for i in raw.size():
		var c: Color = raw[i]
		img.set_pixel(i, 0, Color(
			(c.r - bias.x) / scale.x, (c.g - bias.y) / scale.y,
			(c.b - bias.z) / scale.z, (c.a - bias.w) / scale.w
		))
	_ok(img.get_format() == Image.FORMAT_RGBA8, "created profile is RGBA8 (format=%d)" % img.get_format())
	var tex := ImageTexture.create_from_image(img)
	smat.set_shader_parameter("prof_tex", tex)
	smat.set_shader_parameter("prof_n", raw.size())
	smat.set_shader_parameter("prof_bias", Vector4(bias.x, bias.y, bias.z, bias.w))
	smat.set_shader_parameter("prof_scale", Vector4(scale.x, scale.y, scale.z, scale.w))
	for i in 4:
		await process_frame
	var got := tex.get_image()
	_ok(got != null and got.get_format() == Image.FORMAT_RGBA8, "ImageTexture kept RGBA8 after Mobile bind (format=%s)" % (got.get_format() if got else -1))
	var worst := 0.0
	if got:
		for i in raw.size():
			var e: Color = got.get_pixel(i, 0)
			var dec := Color(
				e.r * scale.x + bias.x, e.g * scale.y + bias.y,
				e.b * scale.z + bias.z, e.a * scale.w + bias.w
			)
			var c: Color = raw[i]
			worst = maxf(worst, maxf(absf(dec.r - c.r), maxf(absf(dec.g - c.g), maxf(absf(dec.b - c.b), absf(dec.a - c.a)))))
	_ok(worst < 0.01, "RGBA8 encode/decode error < 1cm (%.4f m)" % worst)
	_ok(smat.get_shader_parameter("prof_tex") != null, "prof_tex bound on Mobile")

	# 用封闭球壳隔离腹壁背面。黑环境、无灯、无脏器，保留实际 fade 和剖面开孔。
	var fade := smat.duplicate() as ShaderMaterial
	fade.shader = load("res://shaders/skin_xray_fade.gdshader")
	smat.next_pass = fade
	organ_mi.hide()
	light.hide()
	cam.environment = Environment.new()
	cam.environment.background_mode = Environment.BG_COLOR
	cam.environment.background_color = Color.BLACK
	cam.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	cam.set_orthogonal(0.30, 0.01, 2.0)
	sm.radius = 0.12
	sm.height = 0.24
	skin_mi.position.z = -0.09
	for mat: ShaderMaterial in [smat, fade]:
		mat.set_shader_parameter("ab_navel", Vector3.ZERO)
		mat.set_shader_parameter("belly_a", Vector4(-0.02, 0.0, 0.215, 0.175))
		mat.set_shader_parameter("belly_b", Vector4(0.195, 0.205, 0.095, 1.0))
		mat.set_shader_parameter("belly_g", Vector4(0, 0, 1, 1))
		mat.set_shader_parameter("xray", 0.85)
		_ok(mat.get_shader_parameter("prof_tex") != null, "inflated shell profile bound")
	if DisplayServer.get_name() == "headless":
		print("mxray: SKIP dark scene pixel checks (headless)")
	else:
		for enabled in [true, false]:
			smat.next_pass = fade if enabled else null
			for mat: ShaderMaterial in [smat, fade]:
				mat.set_shader_parameter("xray", 0.85 if enabled else 0.0)
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			for side in [-1, 1]:
				var pt := cam.unproject_position(Vector3(side * 0.065, 0, 0))
				var c := frame.get_pixelv(Vector2i(pt))
				_ok((c.r > 0.10 and c.g > 0.04) if enabled else c.r < 0.04,
					"dark shell side=%d xray=%s color=%s" % [side, enabled, c])

	print("mobile_xray_check: fails=%d method=%s" % [fails, method])
	quit(1 if fails > 0 else 0)
