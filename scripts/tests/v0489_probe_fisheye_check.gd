extends SceneTree
## t146u：内窥镜画面轻微鱼眼。HUD 小窗 / 全屏（同一个 TextureRect）用共享 canvas ShaderMaterial，无线显示器屏幕用 unshaded spatial
## ShaderMaterial；两者同一个畸变函数 shaders/probe_fisheye.gdshaderinc、同一个强度 probe_fisheye.gd STRENGTH。
## 检查：材质挂上且共享 / 强度一致；屏幕关机黑、开机显示探头纹理；着色器不受光、不碰脏器着色器、不加灯；
## CPU 复刻映射：中心不动、长边中点不动、中心放大（轻微）、径向单调、输出永远在 [0,1]、NaN / 非法宽高比有保护、角落渐暗。
##   godot --headless --path . -s res://scripts/tests/v0489_probe_fisheye_check.gd
const FX := preload("res://scripts/fx/probe_fisheye.gd")
var fails := 0


func _initialize() -> void:
	Engine.max_fps = 60
	call_deferred("_run")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0489: OK   ", m)
	else:
		fails += 1
		push_error("v0489: FAIL " + m)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _lights(n: Node, acc: Dictionary) -> void:
	if n is Light3D:
		acc[n.get_class()] = true
	for c in n.get_children():
		_lights(c, acc)


func _mapping_checks() -> void:
	var k := FX.STRENGTH
	_ok(k > 0.0 and k <= 0.2, "fisheye is subtle (STRENGTH %.2f ∈ (0, 0.2])" % k)
	for a in [4.0 / 3.0, 1.0, 16.0 / 9.0, 3.0 / 4.0]:
		var c := FX.map_uv(Vector2(0.5, 0.5), k, a)
		_ok(absf(c.x - 0.5) < 1e-6 and absf(c.y - 0.5) < 1e-6 and c.z > 0.999, "[aspect %.2f] centre stays at the centre" % a)
		var e := FX.map_uv(Vector2(1.0, 0.5), k, a) if a >= 1.0 else FX.map_uv(Vector2(0.5, 1.0), k, a)
		var ev := e.x if a >= 1.0 else e.y
		_ok(absf(ev - 1.0) < 1e-4, "[aspect %.2f] long-edge midpoint stays on the edge (%.4f)" % [a, ev])
		var n := FX.map_uv(Vector2(0.55, 0.5), k, a)
		var mag := 0.05 / maxf(n.x - 0.5, 1e-9)
		_ok(mag > 1.05 and mag < 1.35, "[aspect %.2f] centre magnified slightly (×%.3f)" % [a, mag])
		var prev := -1.0
		var mono := true
		for i in 101:
			var u := 0.5 + 0.5 * float(i) / 100.0
			var m := FX.map_uv(Vector2(u, 0.5), k, a)
			if m.x < prev - 1e-7:
				mono = false
			prev = m.x
		_ok(mono, "[aspect %.2f] radial mapping monotonic" % a)
		var corner := FX.map_uv(Vector2(1.0, 1.0), k, a)
		_ok(corner.z < 0.7, "[aspect %.2f] corner vignetted (mask %.2f)" % [a, corner.z])
	var bad := 0
	for iy in 41:
		for ix in 41:
			var uv := Vector2(-0.5 + 2.0 * ix / 40.0, -0.5 + 2.0 * iy / 40.0)
			for a in [4.0 / 3.0, 0.0, -1.0, NAN, INF, 1e9]:
				var m := FX.map_uv(uv, k, a)
				if not (is_finite(m.x) and is_finite(m.y) and is_finite(m.z)) or m.x < 0.0 or m.x > 1.0 or m.y < 0.0 or m.y > 1.0 or m.z < 0.0 or m.z > 1.0:
					bad += 1
	_ok(bad == 0, "output uv always finite and inside [0,1], mask in [0,1] (incl. out-of-range uv / bad aspect) — %d bad" % bad)
	var z := FX.map_uv(Vector2(NAN, 0.3), k, 1.0)
	_ok(is_finite(z.x) and is_finite(z.y), "NaN uv input does not propagate (%s)" % str(z))
	var off := FX.map_uv(Vector2(0.8, 0.3), 0.0, 4.0 / 3.0)
	_ok(absf(off.x - 0.8) < 1e-6 and absf(off.y - 0.3) < 1e-6, "STRENGTH 0 = identity")


func _shader_checks() -> void:
	var inc := FileAccess.get_file_as_string("res://shaders/probe_fisheye.gdshaderinc")
	var cv: String = FX.CANVAS_SHADER.code
	var sc: String = FX.SCREEN_SHADER.code
	_ok(cv.contains("probe_fisheye.gdshaderinc") and sc.contains("probe_fisheye.gdshaderinc"), "HUD and monitor shaders share one fisheye function")
	_ok(inc.contains("isnan") and inc.contains("clamp("), "shader function has NaN / clamp guards")
	_ok(sc.contains("unshaded") and not sc.contains("void light()"), "monitor screen shader is unshaded (no light pipeline)")
	_ok(cv.begins_with("shader_type canvas_item") and not cv.contains("void light()"), "HUD shader is a plain canvas_item shader")
	var org := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(not org.contains("probe_fisheye"), "organ shader untouched by the fisheye")


func _run() -> void:
	_mapping_checks()
	_shader_checks()
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	var player = main.get_node("Player")
	var em = player.call("get_endoscope")
	var hud = main.get_node_or_null("HUD")
	var ui = hud.get("endoscope_ui") if hud else null
	var vs = main.get("vehicle_system")
	_ok(em != null and ui != null and vs != null, "endoscope / HUD / vehicle system exist")
	var view := ui.get("view") as TextureRect
	var vm := view.material as ShaderMaterial
	_ok(vm != null and vm == FX.canvas_material() and vm.shader == FX.CANVAS_SHADER, "HUD probe window uses the shared fisheye material")
	_ok(absf(float(vm.get_shader_parameter("strength")) - FX.STRENGTH) < 1e-6, "HUD strength = STRENGTH")
	var mon: Node3D = vs.call("spawn_at_aim", "endo_monitor")
	await _frames(3)
	var sm := (mon.get_node("Screen") as MeshInstance3D).material_override as ShaderMaterial
	_ok(sm != null and sm.shader == FX.SCREEN_SHADER, "monitor screen uses the fisheye screen shader")
	_ok(absf(float(sm.get_shader_parameter("strength")) - FX.STRENGTH) < 1e-6, "monitor strength = STRENGTH")
	_ok(not bool(sm.get_shader_parameter("screen_on")), "monitor black while scope off")
	var before := {}
	_lights(main, before)
	_ok(bool(em.call("enter", "anus")), "enter anus")
	await _frames(4)
	em.call("set_depth_now", float(em.get("path").entry_s) + 0.2)
	await _frames(6)
	_ok(view.texture == em.call("probe_texture") and view.material == vm, "HUD window shows the probe texture through the fisheye")
	_ok(bool(sm.get_shader_parameter("screen_on")) and sm.get_shader_parameter("probe_tex") == em.call("probe_texture"), "monitor shows the probe texture through the fisheye")
	ui.call("set_fullscreen", true)
	await _frames(4)
	_ok(bool(ui.get("fullscreen")) and view.material == vm and view.visible, "fullscreen keeps the fisheye material")
	ui.call("set_fullscreen", false)
	await _frames(2)
	var after := {}
	_lights(main, after)
	var pl = em.call("probe_light")
	var probe_cls: String = pl.get_class() if pl else ""   # 探头灯本身（手机 = OmniLight3D，t140u）
	var new_types := []
	for t in after:
		if not before.has(t) and t != probe_cls:
			new_types.append(t)
	_ok(new_types.is_empty(), "fisheye adds no light — only the probe light (%s) appears (%s)" % [probe_cls, str(new_types)])
	em.call("set_depth_now", 0.0)
	em.call("exit")
	await _frames(4)
	print("v0489_probe_fisheye_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
