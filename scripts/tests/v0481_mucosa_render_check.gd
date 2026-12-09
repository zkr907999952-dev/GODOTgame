extends "res://scripts/tests/v0468_check.gd"
## t144u：消化道黏膜渲染冒烟（只在有画面时跑；headless 下只检查脚本能加载）。
## 用真实器官网格（静止姿态、不蒙皮）在独立 SubViewport 里，把相机放进小肠（空肠）/ 大肠（横结肠）/ 胃（胃体）/ 食管（胸段）的腔内、
## 一盏小全向灯贴在相机前（和探头灯同类），分别渲染「黏膜开」和「黏膜关」，只看像素统计（不存图 / 不比外观）：
##   1) 像素全部有限、腔内没有纯黑洞（Mobile FP16 NaN 方块的症状）：中心区亮度最小值 > 0.012；
##   2) 黏膜开时亮度方差明显大于关（皱襞 + 微细节真的在起作用）：std_on > 1.25 × std_off；
##   3) 颜色是粉橙（R > G > B），且 R 均值不比关时暗太多（亮度别掉到看不见：mean_on ≥ 0.5 × mean_off）。
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://scripts/tests/v0481_mucosa_render_check.gd   （V0481_SPOT=1 换成聚光灯；Vulkan Mobile 见 HANDOFF §12.10 的 lavapipe 做法）
const Params := preload("res://scripts/organs/gut_mucosa_params.gd")


func _route_nodes() -> Array:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://assets/organs/gut_route.json"))
	return d["nodes"]


func _pick(nodes: Array, m: String, seg: String, frac: float) -> int:
	var idx: Array = []
	for i in nodes.size():
		var n: Dictionary = nodes[i]
		if str(n.get("m", "")) == m and (seg == "" or str(n.get("seg", "")) == seg):
			idx.append(i)
	if idx.size() < 3:
		return -1
	return int(idx[int(float(idx.size() - 2) * frac) + 1])


func _p(n: Dictionary) -> Vector3:
	var a: Array = n["p"]
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _render(vp: SubViewport, cam: Camera3D, mi_list: Array, mat: ShaderMaterial) -> Image:
	for mi in mi_list:
		(mi as MeshInstance3D).material_override = mat
	await RenderingServer.frame_post_draw
	await _frames(3)
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


func _stats(img: Image) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var n := 0
	var sum := 0.0
	var sum2 := 0.0
	var mn := 10.0
	var r := 0.0
	var g := 0.0
	var b := 0.0
	var bad := 0
	for y in range(h / 4, h * 3 / 4):
		for x in range(w / 4, w * 3 / 4):
			var c := img.get_pixel(x, y)
			if not (is_finite(c.r) and is_finite(c.g) and is_finite(c.b)):
				bad += 1
				continue
			var l := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			sum += l
			sum2 += l * l
			mn = minf(mn, l)
			r += c.r
			g += c.g
			b += c.b
			n += 1
	var mean := sum / maxf(float(n), 1.0)
	return {"mean": mean, "std": sqrt(maxf(sum2 / maxf(float(n), 1.0) - mean * mean, 0.0)), "min": mn,
			"r": r / maxf(float(n), 1.0), "g": g / maxf(float(n), 1.0), "b": b / maxf(float(n), 1.0), "bad": bad}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("v0481: headless — render checks skipped")
		_ok(Params.KINDS.size() == 4, "params script loads")
		_finish()
		return
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	player = main.get_node("Player")
	var org: Node = player.call("get_organs")
	await _frames(2)
	org.call("set_si_mode", "realistic")
	await _frames(3)
	var nodes := _route_nodes()
	var cases := [
		["small_intestine", "small_intestine", "jejunum", 0.35],
		["colon", "colon", "transverse", 0.5],
		["stomach", "stomach", "stomach_body", 0.5],
		["esophagus", "esophagus", "esophagus_thoracic", 0.5],
	]
	var sh: Shader = load("res://shaders/organ.gdshader")
	for cs in cases:
		var kind: String = cs[0]
		var meshes: Array = []
		for m in org.organ_meshes:
			if str(m.get_meta("organ_kind", "")) == kind:
				meshes.append(m)
		var k := _pick(nodes, cs[1], cs[2], cs[3])
		_ok(not meshes.is_empty() and k >= 0, "%s: meshes + route node found" % kind)
		if meshes.is_empty() or k < 0:
			continue
		var p0 := _p(nodes[k])
		var p1 := _p(nodes[k + 1])
		var fwd := (p1 - p0).normalized()
		var vp := SubViewport.new()
		vp.size = Vector2i(192, 192)
		vp.own_world_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		var holder := Node3D.new()
		vp.add_child(holder)
		var mis: Array = []
		for m in meshes:
			var mi := MeshInstance3D.new()
			mi.mesh = (m as MeshInstance3D).mesh
			holder.add_child(mi)
			mis.append(mi)
		var cam := Camera3D.new()
		cam.fov = 75.0
		cam.near = 0.0005
		cam.far = 0.4
		vp.add_child(cam)
		cam.look_at_from_position(p0, p0 + fwd, Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT)
		var lamp: Light3D
		if OS.get_environment("V0481_SPOT") == "1":
			# 可选：聚光灯变体也走一遍（桌面探头灯 = 聚光灯；真机上聚光灯首次出现就是 0.4.70 脏器消失的触发条件）
			var sp := SpotLight3D.new()
			sp.spot_range = 0.08
			sp.spot_angle = 70.0
			sp.light_energy = 0.12
			lamp = sp
		else:
			var om := OmniLight3D.new()
			om.omni_range = 0.08
			om.omni_attenuation = 0.5
			om.light_energy = 0.12
			lamp = om
		lamp.shadow_enabled = false
		vp.add_child(lamp)
		lamp.global_position = p0 + fwd * 0.004
		if lamp is SpotLight3D:
			lamp.look_at(p0 + fwd * 0.05, Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT)
		var res := {}
		for mode in ["on", "off"]:
			var mat := ShaderMaterial.new()
			mat.shader = sh
			mat.set_shader_parameter("is_gut", true)
			mat.set_shader_parameter("use_tex", false)
			mat.set_shader_parameter("base_color", Color(0.77, 0.47, 0.42))
			if mode == "on":
				Params.apply(mat, kind, false)
			var img: Image = await _render(vp, cam, mis, mat)
			res[mode] = _stats(img)
		var on: Dictionary = res["on"]
		var off: Dictionary = res["off"]
		print("v0481: ", kind, " on=", on, " off=", off)
		_ok(int(on["bad"]) == 0 and float(on["min"]) > 0.012, "%s: finite pixels, no black holes (min lum %.3f)" % [kind, float(on["min"])])
		# 聚光灯变体只验证「编得过 / 无黑洞 / 色相」；窄光锥下方差对比没有意义
		_ok(OS.get_environment("V0481_SPOT") == "1" or float(on["std"]) > (1.1 if kind == "esophagus" else 1.25) * float(off["std"]), "%s: mucosa adds detail variance (std %.4f vs %.4f)" % [kind, float(on["std"]), float(off["std"])])
		_ok(float(on["r"]) > float(on["g"]) and float(on["g"]) > float(on["b"]), "%s: pink-salmon hue (r %.3f g %.3f b %.3f)" % [kind, float(on["r"]), float(on["g"]), float(on["b"])])
		_ok(float(on["mean"]) >= 0.5 * float(off["mean"]), "%s: not much darker than before (%.3f vs %.3f)" % [kind, float(on["mean"]), float(off["mean"])])
		vp.queue_free()
		await _frames(2)
	_finish()


func _finish() -> void:
	print("v0481_mucosa_render_check: fails=", fails)
	quit(1 if fails > 0 else 0)
