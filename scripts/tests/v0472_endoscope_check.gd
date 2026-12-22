extends SceneTree
## t117u：内窥镜第一版（肛门插入）。入口按钮 / 选位置 / 体外起点 / 滚轮与按钮前进后退（单调、到头截止）/ 探头摄像机跟随与朝向 /
## 「切换·控制」转探头 / 肛门与大肠撑开 + 尖端挤压 / 路线显示隐藏 / 画面位置文字 / 体表鼓包 / 退出复原 / 耗时。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0472_endoscope_check.gd

var main: Node
var player: Node
var hud: Node
var organs: Node
var em: Node
var ui: Node
var fails := 0


func _initialize() -> void:
	Engine.max_fps = 60   # 按帧数等待的步骤与机器快慢无关（headless 不开垂直同步，空闲机器能跑到 150 fps）
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _phys(n: int) -> void:
	for i in n:
		await physics_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0472: OK   ", m)
	else:
		fails += 1
		push_error("v0472: FAIL " + m)


func _colon_mat(kind: String) -> ShaderMaterial:
	for mi in organs.call("viscera_meshes", kind):
		var m := (mi as MeshInstance3D).material_override as ShaderMaterial
		if m:
			return m
	return null


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	organs = player.call("get_organs")
	em = player.call("get_endoscope")
	ui = hud.get("endoscope_ui")
	_ok(em != null and ui != null, "endoscope mode + HUD exist")
	if em == null or ui == null:
		_finish()
		return
	# 1) 入口按钮紧挨「阴道互动」
	hud.call("_refresh_surgery_ui")
	await _frames(3)
	var vb: Button = hud.get("_btn_vagina_enter")
	var eb: Button = ui.get("btn_enter")
	_ok(vb.visible and eb.visible, "阴道互动 and 内窥镜 buttons visible in observe view (vagina=%s endo=%s)" % [vb.visible, eb.visible])
	# t147u：入口常驻「透视」左边
	var xb: Control = hud.get("_btn_xray")
	var xrr := xb.get_global_rect()
	var ebr := Rect2(eb.position, eb.size)
	_ok(absf(ebr.position.y - xrr.position.y) < 1.0 and ebr.end.x <= xrr.position.x and xrr.position.x - ebr.end.x < 20.0,
		"内窥镜 button sits right next to 透视 (xray x=%.0f, endo end x=%.0f)" % [xrr.position.x, ebr.end.x])
	_ok(eb.text == "内窥镜", "button text 内窥镜")
	# 2) 选择插入位置
	eb.emit_signal("pressed")
	await _frames(2)
	var picker: Control = ui.get("picker")
	var sb: Dictionary = ui.get("site_buttons")
	_ok(picker.visible, "pressing 内窥镜 opens the insertion-site picker")
	_ok(sb.has("anus") and not (sb["anus"] as Button).disabled, "肛门 is selectable")
	_ok(sb.has("vagina") and not (sb["vagina"] as Button).disabled, "阴道 site enabled (t124u)")
	_ok(sb.has("mouth") and not (sb["mouth"] as Button).disabled, "口腔 is selectable (t121u)")
	_ok(not bool(em.call("is_active")), "picker alone does not start the endoscope")
	# 路线显示：先打开透视 + 路线，进入后应隐藏
	organs.call("set_gut_route_enabled", true)
	var route_before := bool(organs.call("gut_route_should_show"))
	(sb["anus"] as Button).emit_signal("pressed")
	await _frames(3)
	_ok(bool(em.call("is_active")) and not picker.visible, "choosing 肛门 starts the endoscope")
	# 3) 体外起点
	var anus: Vector3 = organs.call("anus_world")
	var ax: Vector3 = organs.call("anus_axis_world")
	var tip: Vector3 = em.call("tip_world")
	_ok(float(em.call("depth_in_body")) < -0.03, "starts outside the body (depth in body %.3f m)" % float(em.call("depth_in_body")))
	_ok((tip - anus).dot(ax) < -0.03, "tip is in front of the anus, outside (%.3f m along axis)" % (tip - anus).dot(ax))
	_ok(str(em.call("location_text")) == "体外", "location text outside = 体外")
	_ok(not bool(organs.call("gut_route_should_show")), "gut route lines / labels hidden while endoscope active (before=%s)" % route_before)
	var gr = organs.call("gut_route")
	var any_vis := false
	for mi in gr.display_meshes():
		if (mi as MeshInstance3D).visible:
			any_vis = true
	_ok(not any_vis, "route display meshes invisible")
	_ok(not bool(player.get("first_person")), "main camera stays in observe mode")
	var vp: SubViewport = em.call("probe_viewport")
	_ok(vp != null and vp.size == Vector2i(320, 240) and vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "probe SubViewport 320x240 updating")
	var vf: Control = ui.get("view_frame")
	_ok(vf.visible and vf.position.x >= 0.0 and vf.position.x + vf.size.x < 1280.0 * 0.5 and vf.position.y < 200.0, "desktop probe window at upper left (%s)" % vf.position)
	# 4) 滚轮（经玩家输入路径）单调前进
	var L := float(em.call("path_length"))
	_ok(L > 2.5 and L < 4.2, "path length anus → mouth exit %.2f m (t121u full route)" % L)
	var prev := float(em.get("depth"))
	var mono := true
	for i in 12:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.position = Vector2(500, 400)
		var handled := bool(player.call("_try_handle_observe_wheel", ev))
		if not handled:
			mono = false
		await _frames(4)
		var d := float(em.get("depth"))
		if d < prev - 1e-6:
			mono = false
		prev = d
	# t144u：深度追目标变慢（0.12 m/s × 深度系数），等追上
	for j in 120:
		await process_frame
		var d2 := float(em.get("depth"))
		if d2 < prev - 1e-6:
			mono = false
		prev = d2
	_ok(mono and prev > 0.12, "wheel-up advances monotonically (depth %.3f m)" % prev)
	var ev2 := InputEventMouseButton.new()
	ev2.button_index = MOUSE_BUTTON_WHEEL_DOWN
	ev2.pressed = true
	ev2.position = Vector2(500, 400)
	player.call("_try_handle_observe_wheel", ev2)
	await _frames(30)
	_ok(float(em.get("depth")) < prev, "wheel-down retracts")
	# 按住按钮：前进 / 后退
	ui.set("force_hold_buttons", true)
	await _frames(2)
	var bf: Button = ui.get("btn_fwd")
	var bk: Button = ui.get("btn_back")
	_ok(bf.visible and bk.visible, "前进 / 后退 buttons shown")
	var fr := Rect2(bf.position, bf.custom_minimum_size)
	var vrect := Rect2(vf.position, vf.size)
	_ok(not fr.intersects(vrect) and fr.position.x > 1280.0 * 0.6, "前进 button on the right, not covered by the probe window")
	var d0 := float(em.get("depth"))
	bf.emit_signal("button_down")
	await _frames(30)
	bf.emit_signal("button_up")
	await _frames(20)
	var d1 := float(em.get("depth"))
	bk.emit_signal("button_down")
	await _frames(30)
	bk.emit_signal("button_up")
	await _frames(20)
	var d2 := float(em.get("depth"))
	_ok(d1 > d0 + 0.02 and d2 < d1 - 0.02, "hold 前进 / 后退 moves the probe (%.3f → %.3f → %.3f)" % [d0, d1, d2])
	ui.set("force_hold_buttons", false)
	# 截止
	em.call("advance", 50.0)
	_ok(absf(float(em.get("depth_goal")) - L) < 1e-5, "advance clamps at the route end")
	em.call("set_depth_now", L + 1.0)
	_ok(absf(float(em.get("depth")) - L) < 1e-5, "depth clamps at route end")
	_ok(str(em.call("location_text")) == "体外", "location at the end = 体外 (out of the mouth) (%s)" % str(em.call("location_text")))
	em.call("advance", -50.0)
	em.call("set_depth_now", -1.0)
	_ok(float(em.get("depth")) == 0.0 and float(em.get("depth_goal")) == 0.0, "retract clamps at the outside start")
	# 5) 沿路径：段顺序 肛管/直肠 → 乙状 → 降 → 横 → 升，位置文字 = 肠段名
	var order := ["anus", "rectum", "sigmoid", "descending", "transverse", "ascending"]
	var last_i := -1
	var seq_ok := true
	var names := {}
	var gs = organs.call("gut_segments")
	var all_names: Dictionary = {}
	for r in gs.segs:
		all_names[str(r["name"])] = true
	var label_ok := true
	var s := 0.06
	while s < L - 0.04:
		em.call("set_depth_now", s)
		var seg := str(em.call("current_segment"))
		var oi := order.find(seg)
		if oi >= 0:
			if oi < last_i:
				seq_ok = false
			last_i = maxi(last_i, oi)
		var lt := str(em.call("location_text"))
		names[lt] = true
		# t126u：回盲部 = 回肠末 1.5 cm（gb39 起 ileocecal 段不再只有 1 个节点），location_text 固定叫「回盲部」
		if not ["盲肠", "回盲部", "十二指肠", "胃", "食管", "咽喉", "口腔", "体外"].has(lt) and not all_names.has(lt):
			label_ok = false
		s += 0.02
	_ok(seq_ok and last_i == order.size() - 1, "route order rectum → sigmoid → descending → transverse → ascending")
	_ok(label_ok and names.has("直肠1") and names.has("乙状结肠1") and names.has("横结肠1"), "location text uses segment names (%d distinct, e.g. 直肠1 / 乙状结肠1 / 横结肠1)" % names.size())
	# 6) 探头摄像机跟随尖端、默认朝切线
	em.call("set_depth_now", 0.45)
	await _frames(2)
	var cam: Camera3D = em.call("probe_camera")
	tip = em.call("tip_world")
	var tan: Vector3 = em.call("tip_tangent")
	_ok(cam.global_position.distance_to(tip) < 0.002, "probe camera at the tip (%.4f m)" % cam.global_position.distance_to(tip))
	_ok((-cam.global_transform.basis.z).dot(tan) > 0.995, "camera looks along the path tangent by default")
	_ok((cam.cull_mask & (1 << 11)) == 0, "probe camera does not render the tube / tip")
	if DisplayServer.get_name() != "headless":
		# 真实渲染（xvfb）：探头画面里能看到肠壁（不是全黑 / 全空）
		await _frames(12)
		var img := vp.get_texture().get_image()
		var lum := 0.0
		var cnt := 0
		for y in range(0, img.get_height(), 8):
			for x in range(0, img.get_width(), 8):
				var c := img.get_pixel(x, y)
				lum += c.r * 0.3 + c.g * 0.59 + c.b * 0.11
				cnt += 1
		lum /= float(maxi(cnt, 1))
		var cc := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
		print("v0472: info probe view mean lum %.3f center %s" % [lum, cc])
		_ok(lum > 0.02 and lum < 0.95, "probe view renders the gut interior (mean lum %.3f)" % lum)
	var lamp: Light3D = em.call("probe_light")
	if lamp is SpotLight3D:
		var spot := lamp as SpotLight3D
		_ok(spot.light_energy <= 1.0 and spot.spot_attenuation <= 0.5 and not spot.shadow_enabled and (-spot.global_transform.basis.z).dot(-cam.global_transform.basis.z) > 0.999, "dim coaxial spot light")
	else:
		# t140u：真机用全向灯（不引入聚光灯管线分支）；同样要暗、近、不投影、在镜头前
		var om := lamp as OmniLight3D
		_ok(om != null and om.light_energy <= 1.0 and om.omni_attenuation <= 0.5 and not om.shadow_enabled and om.global_position.distance_to(cam.global_position) < 0.02, "dim coaxial omni light")
	# 7) 切换·控制 → 转探头
	_ok(not bool(player.call("_try_begin_interact", Vector2(640, 400))), "drag does nothing to the probe without view control")
	player.call("toggle_play_mode")
	await _frames(2)
	_ok(bool(em.get("view_control")) and not bool(player.get("first_person")), "切换·控制 toggles probe view control (no first person)")
	_ok(bool(player.call("_try_begin_interact", Vector2(640, 400))), "drag starts probe rotation in control mode")
	player.call("_update_interact_drag", Vector2(700, 380))
	player.call("_end_interact")
	await _frames(2)
	var vd: Vector3 = em.call("view_dir")
	tan = em.call("tip_tangent")
	_ok(absf(float(em.get("yaw"))) > 0.1 and vd.dot(tan) < 0.99, "view direction rotated (yaw %.2f, dot %.3f)" % [float(em.get("yaw")), vd.dot(tan)])
	_ok((-cam.global_transform.basis.z).dot(vd) > 0.999, "camera follows rotated view")
	player.call("_try_begin_interact", Vector2(640, 400))
	player.call("_update_interact_drag", Vector2(640 + 5000, 400 + 5000))
	player.call("_end_interact")
	_ok(absf(float(em.get("yaw"))) <= deg_to_rad(70.0) + 1e-4 and absf(float(em.get("pitch"))) <= deg_to_rad(60.0) + 1e-4, "rotation clamped")
	player.call("toggle_play_mode")
	em.call("reset_view_dir")
	_ok(not bool(em.get("view_control")), "toggle back to observe")
	# 8) 撑开：肛门 + 大肠 + 尖端挤压 + 体表鼓包
	em.call("set_depth_now", 0.05 + 0.04)
	await _frames(20)
	_ok(float(organs.get("anus_mix")) > 0.5 and float(organs.call("anus_open_radius")) > 0.004, "anus dilated by the probe (open r %.4f)" % float(organs.call("anus_open_radius")))
	em.call("set_depth_now", 0.40)
	await _frames(3)
	var u: Array = organs.call("scope_state_uniforms")
	var cm := _colon_mat("colon")
	var sm := _colon_mat("small_intestine")
	var ct: Vector4 = cm.get_shader_parameter("scope_tube") if cm else Vector4.ZERO
	var st2: Vector4 = sm.get_shader_parameter("scope_tube") if sm else Vector4(1, 1, 1, 1)
	var sph: Vector4 = sm.get_shader_parameter("scope_sph") if sm else Vector4.ZERO
	_ok(ct.w > 0.5 and absf(ct.z - float(em.get("GUT_SHAFT_CLEAR"))) < 1e-4 and absf(ct.y) > 0.01, "colon material gets the tube dilation (%s)" % ct)
	_ok(st2.w == 0.0, "small intestine has no colon tube dilation (along spaces differ)")
	_ok(sph.w > 0.008 and (u[1] as Vector4).w > 0.008, "tip squeeze sphere pushed to gut materials (r %.4f)" % sph.w)
	# 尖端 along 随深度单调（大肠 along 朝肛门增大 → 越深越小）
	var a_prev := 2.0
	var a_mono := true
	for fr2 in [0.3, 0.45, 0.6, 0.75, 0.9]:
		var dd: float = float(fr2) * L
		em.call("set_depth_now", dd)
		var cu: Array = organs.call("scope_state_uniforms")
		var a := (cu[0] as Vector4).x
		if a > a_prev + 1e-4:
			a_mono = false
		a_prev = a
	_ok(a_mono, "tube dilation front follows the probe")
	# 体表鼓包：沿路径找最大鼓起
	var best := 0.0
	var best_d := 0.0
	var best_info := {}
	s = 0.1
	var front_bulge := 0.0
	while s < L:
		em.call("set_depth_now", s)
		var inf: Dictionary = organs.get("scope_skin_info")
		var segn := str(em.call("current_segment"))
		if segn == "transverse" or segn == "ascending" or segn == "descending":
			front_bulge = maxf(front_bulge, float(inf.get("height", 0.0)))
		if s < 0.9:
			print("v0472: info depth %.2f %s skin h %.4f dist %.3f" % [s, segn, float(inf.get("height", 0.0)), float(inf.get("dist", -1.0))])
		if float(inf.get("height", 0.0)) > best:
			best = float(inf.get("height", 0.0))
			best_d = s
			best_info = inf
		s += 0.05
	_ok(best > 0.009 and best <= 0.0201, "skin bulge over the tip, ~1.2 cm high (t121u stronger) (max %.4f m at depth %.2f)" % [best, best_d])
	_ok(front_bulge > 0.002, "bulge also shows over the abdomen for descending / transverse / ascending colon (%.4f)" % front_bulge)
	em.call("set_depth_now", best_d)
	await _frames(1)
	tip = em.call("tip_world")
	var cw: Vector3 = best_info.get("center_world", Vector3.ZERO)
	var nw: Vector3 = best_info.get("normal_world", Vector3.ZERO)
	_ok(cw.distance_to(tip) < 0.08 and (cw - tip).dot(nw) > 0.0, "bulge sits on the body surface right over the tip (%.3f m away)" % cw.distance_to(tip))
	var skm: Array = organs.get("_skin_mats")
	var sk4: Vector4 = (skm[0] as ShaderMaterial).get_shader_parameter("scope_skin") if not skm.is_empty() else Vector4.ZERO
	_ok(sk4.w > 0.003, "skin material gets scope_skin")
	em.call("set_depth_now", 0.0)
	await _frames(2)
	_ok(float((organs.get("scope_skin_info") as Dictionary).get("height", 0.0)) == 0.0, "no bulge while the probe is outside")
	# 9) 耗时
	em.call("set_depth_now", L * 0.5)
	var acc := 0
	var n := 0
	var t0 := Time.get_ticks_usec()
	em.call("hold", 1)
	for i in 60:
		await process_frame
		acc += int(em.get("last_step_usec"))
		n += 1
	em.call("hold", 0)
	var frame_ms := float(Time.get_ticks_usec() - t0) / 60000.0
	_ok(float(acc) / float(n) < 3000.0, "endoscope update %.2f ms / frame" % (float(acc) / float(n) / 1000.0))
	if DisplayServer.get_name() == "headless":
		_ok(frame_ms < 55.0, "whole headless frame %.2f ms while advancing" % frame_ms)
	else:
		print("v0472: info whole frame (software renderer) %.1f ms" % frame_ms)
	# 10) 退出复原
	eb = ui.get("btn_enter")
	_ok(eb.visible and eb.text == "退出内窥镜", "button becomes 退出内窥镜")
	_ok(not vb.visible, "阴道互动 hidden during endoscope")
	eb.emit_signal("pressed")
	await _frames(10)
	# t147u：镜子在体内 → 退出模式只是「保持」，取出后才关机
	_ok(not bool(em.call("is_active")) and bool(em.call("is_inserted")) and bool(em.get("held")), "exit keeps the scope inserted (held)")
	_ok(not bool(player.call("is_body_mode_held")), "held: standing hold released (character free)")
	em.call("extract")
	for i in 60 * 20:
		if not bool(em.call("is_powered")):
			break
		await process_frame
	await _frames(60)
	_ok(not bool(em.call("is_active")) and not bool(em.call("is_powered")), "extract → scope off")
	_ok(float(organs.get("anus_mix")) == 0.0 and float(organs.call("anus_open_radius")) < 0.002, "anus closes (open r %.4f)" % float(organs.call("anus_open_radius")))
	var u2: Array = organs.call("scope_state_uniforms")
	_ok((u2[0] as Vector4) == Vector4.ZERO and (u2[1] as Vector4) == Vector4.ZERO, "scope uniforms cleared")
	var sk5: Vector4 = (skm[0] as ShaderMaterial).get_shader_parameter("scope_skin") if not skm.is_empty() else Vector4.ZERO
	_ok(sk5.w == 0.0, "skin bulge cleared")
	_ok(not (em.get("_rig") as Node3D).visible and vp.render_target_update_mode == SubViewport.UPDATE_DISABLED and not vf.visible, "rig hidden, probe viewport stopped, window hidden")
	_ok(bool(organs.call("gut_route_should_show")) == route_before, "gut route display restored")
	_ok(not bool(player.call("is_body_mode_held")), "standing hold released")
	hud.call("_refresh_surgery_ui")
	await _frames(2)
	_ok(vb.visible, "阴道互动 button back")
	_finish()


func _finish() -> void:
	print("v0472_endoscope_check: fails=", fails)
	quit(1 if fails > 0 else 0)
