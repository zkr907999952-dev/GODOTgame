extends SceneTree
## t139u：内窥镜进行中脏器必须照常显示（0.4.70 真机反馈「内窥时内脏不显示了」的回归测试）。
## 三条路线（肛门 / 口腔 / 阴道）× 几个深度 / 视角：
##  1) 脏器网格可见、在树里可见、着色器非空、透视开且透视量 > 0；
##  2) 所有脏器材质的 uniform 都是有限数、量级合理（没有 NaN / inf / 巨大半径）——真机 FP16 / 驱动对 NaN 零容忍；
##  3) CPU 复刻着色器形变（scope_clearance.gd）：所有顶点有限、位移 ≤ 8 cm（没有顶点被甩飞 / 塌缩到一点）；
##  4) 有显示设备时（非 headless）：把相机对准腹部，透视开 / 关各渲一帧，腹部区域像素必须明显不同（脏器真的画出来了），
##     内窥镜进行中也一样。headless 下跳过这一项。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0479_endoscope_organs_visible_check.gd
##   xvfb-run -a godot --rendering-driver opengl3 --fixed-fps 60 --path . -s res://scripts/tests/v0479_endoscope_organs_visible_check.gd   # 带渲染
const SC := preload("res://scripts/tests/scope_clearance.gd")
const MAX_DISP := 0.08
const MAX_UNIFORM := 1.0e4

var main: Node
var player: Node
var organs: Node
var em: Node
var cam: Camera3D
var fails := 0
var rendered := false


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0479: OK   ", m)
	else:
		fails += 1
		push_error("v0479: FAIL " + m)


func _finite(v) -> bool:
	match typeof(v):
		TYPE_FLOAT:
			return is_finite(v) and absf(v) < MAX_UNIFORM
		TYPE_VECTOR2:
			return _finite(v.x) and _finite(v.y)
		TYPE_VECTOR3:
			return _finite(v.x) and _finite(v.y) and _finite(v.z)
		TYPE_VECTOR4, TYPE_COLOR, TYPE_QUATERNION:
			return _finite(v[0]) and _finite(v[1]) and _finite(v[2]) and _finite(v[3])
		TYPE_PACKED_VECTOR4_ARRAY:
			for q in (v as PackedVector4Array):
				if not _finite(q):
					return false
			return true
		TYPE_PACKED_VECTOR3_ARRAY:
			for q in (v as PackedVector3Array):
				if not _finite(q):
					return false
			return true
		TYPE_PACKED_FLOAT32_ARRAY:
			for q in (v as PackedFloat32Array):
				if not _finite(q):
					return false
			return true
		TYPE_ARRAY:
			for q in (v as Array):
				if not _finite(q):
					return false
			return true
		TYPE_TRANSFORM3D:
			var t: Transform3D = v
			return _finite(t.basis.x) and _finite(t.basis.y) and _finite(t.basis.z) and _finite(t.origin)
		_:
			return true


func _state_check(tag: String, deform: bool) -> void:
	var n := 0
	var hidden := ""
	var bad_u := ""
	for mi in organs.get("organ_meshes"):
		var m := mi as MeshInstance3D
		n += 1
		if not m.visible or not m.is_visible_in_tree() or m.material_override == null:
			if not (str(m.get_meta("organ_kind", "")) in []):
				hidden += " " + str(m.name)
		var mat := m.material_override as ShaderMaterial
		if mat == null or mat.shader == null:
			continue
		for u in mat.shader.get_shader_uniform_list():
			var v = mat.get_shader_parameter(u["name"])
			if v != null and not _finite(v):
				bad_u += " %s.%s" % [m.name, u["name"]]
	_ok(n >= 12 and hidden == "", "[%s] %d organ meshes visible with a material%s" % [tag, n, (" — hidden:" + hidden) if hidden != "" else ""])
	_ok(bad_u == "", "[%s] all organ shader uniforms finite and bounded%s" % [tag, (" — bad:" + bad_u) if bad_u != "" else ""])
	_ok(bool(organs.get("show_organs")) and float(organs.call("effective_xray")) > 0.0, "[%s] organs shown, x-ray on (amount %.2f)" % [tag, float(organs.call("effective_xray"))])
	if not deform:
		return
	var worst := 0.0
	var nonfinite := 0
	var worst_mesh := ""
	var meshes := []
	for mi in organs.get("organ_meshes"):
		var k := str((mi as MeshInstance3D).get_meta("organ_kind", ""))
		if k in ["colon", "small_intestine", "stomach", "esophagus", "vagina", "uterus", "uterus_cavity", "tube", "ovary"]:
			meshes.append(mi)
	for mi in meshes:
		var rest: PackedVector3Array = organs.call("_posed_organ_world_step", mi, true, 1)
		var def: PackedVector3Array = SC.deformed_world(organs, mi)
		for i in rest.size():
			var d := def[i] - rest[i]
			if not (is_finite(d.x) and is_finite(d.y) and is_finite(d.z)):
				nonfinite += 1
			elif d.length() > worst:
				worst = d.length()
				worst_mesh = str(mi.name)
	_ok(nonfinite == 0 and worst <= MAX_DISP, "[%s] deformed vertices finite, max displacement %.1f mm (%s), non-finite %d" % [tag, worst * 1000.0, worst_mesh, nonfinite])


func _belly_image() -> Image:
	await _frames(6)
	return root.get_texture().get_image()


func _render_check(tag: String) -> void:
	if not rendered or cam == null:
		return
	cam.current = true
	var on: Image = await _belly_image()
	var was := bool(organs.get("xray_enabled"))
	organs.call("set_xray_enabled", false)
	var off: Image = await _belly_image()
	organs.call("set_xray_enabled", was)
	await _frames(2)
	var w := on.get_width()
	var h := on.get_height()
	# 腹部在画面中部偏下（相机对准肚脐下 0.2 m）
	var x0 := int(w * 0.38)
	var x1 := int(w * 0.62)
	var y0 := int(h * 0.30)
	var y1 := int(h * 0.80)
	var diff := 0.0
	var cnt := 0
	for y in range(y0, y1, 3):
		for x in range(x0, x1, 3):
			var a := on.get_pixel(x, y)
			var b := off.get_pixel(x, y)
			if not (is_finite(a.r) and is_finite(a.g) and is_finite(a.b)):
				diff += 10.0
			diff += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
			cnt += 1
	var md := diff / float(maxi(cnt, 1))
	_ok(md > 0.03, "[%s] rendered: x-ray on/off differ over the belly (mean |Δ| %.3f) — organs are drawn" % [tag, md])


## t140u：探头灯。真机（mobile）必须是 OmniLight3D、不能有 SpotLight3D（场景里第一次出现聚光灯 = 脏器材质在真机上现编一份聚光灯分支管线，
## 0.4.70 真机进内窥镜脏器整体消失的头号嫌疑）；桌面保持聚光灯。灯只照脏器层、不投影、在先端部 2 cm 内。
## ROUCHANG_PROBE_LIGHT=omni 可在桌面强制全向灯跑一遍。
func _light_check(tag: String) -> void:
	var lamp: Light3D = em.call("probe_light")
	var omni := bool(em.get("probe_light_omni"))
	_ok(lamp != null and lamp.is_inside_tree(), "[%s] probe light exists" % tag)
	if lamp == null:
		return
	_ok(omni == (lamp is OmniLight3D), "[%s] light kind follows probe_light_omni (%s)" % [tag, "omni" if omni else "spot"])
	if omni:
		_ok(em.get("_spot") == null, "[%s] no SpotLight3D is created in omni mode" % tag)
	_ok(not lamp.shadow_enabled and lamp.light_cull_mask == (1 << 19) and lamp.light_energy <= 1.0, "[%s] probe light: organs only, dim, no shadow" % tag)
	_ok(lamp.global_position.distance_to(em.call("tip_world")) < 0.02, "[%s] probe light sits at the tip" % tag)
	if OS.has_feature("mobile"):
		_ok(omni, "[%s] mobile builds use the omni probe light" % tag)


func _run() -> void:
	rendered = DisplayServer.get_name() != "headless"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	if rendered:
		root.size = Vector2i(640, 360)
	await _frames(40)
	player = main.get_node("Player")
	organs = player.call("get_organs")
	em = player.call("get_endoscope")
	if rendered:
		cam = Camera3D.new()
		root.add_child(cam)
		var fr: Transform3D = organs.get("_frame")
		var tgt: Vector3 = (organs.call("anus_world") as Vector3) + Vector3(0, 0.28, 0)
		cam.global_position = tgt + fr.basis.z * 0.9
		cam.look_at(tgt, Vector3.UP)
		cam.fov = 40.0
		cam.current = true
	organs.call("set_xray_enabled", true)
	_state_check("no endoscope", false)
	await _render_check("no endoscope")
	for site in ["anus", "mouth", "vagina"]:
		_ok(bool(em.call("enter", site)), "enter %s" % site)
		await _frames(4)
		_light_check(site)
		var p = em.get("path")
		var depths: Array = [0.2, 0.9] if site != "vagina" else [0.03, 0.06]
		for k in depths.size():
			em.call("set_depth_now", p.entry_s + float(depths[k]))
			em.call("set_view_control", true)
			em.set("yaw", deg_to_rad(60.0 if k == 1 else 0.0))
			em.set("pitch", 0.0)
			await _frames(6)
			var tag := "%s d=%.2f yaw %d" % [site, float(depths[k]), 60 if k == 1 else 0]
			_state_check(tag, true)
			if k == 0:
				await _render_check(tag)
		if site == "vagina":
			# 宫腔里推到底
			em.call("set_view_control", true)
			em.set("yaw", 0.0)
			em.call("set_depth_now", float(em.get("_canal_L")) + 0.006)
			await _frames(4)
			em.call("hold", 1)
			await _frames(90)
			em.call("hold", 0)
			await _frames(6)
			_state_check("vagina cavity pushed deep", true)
			await _render_check("vagina cavity pushed deep")
		em.call("force_off")
		await _frames(20)
		_state_check("after %s exit" % site, false)
	await _render_check("after exit")
	print("v0479_endoscope_organs_visible_check: fails=%d%s" % [fails, "" if rendered else " (render checks skipped: headless)"])
	quit(1 if fails > 0 else 0)
