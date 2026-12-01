extends "res://scripts/tests/v0409b_check.gd"
## 0.4.25：真机触屏入口的宫底顶升与穿模钳制、触屏逻辑坐标、手术/阴道双指缩放、刚性直杆。
##   godot --headless --path . -s res://scripts/tests/v0439_check.gd

const DT := 1.0 / 60.0
const ANDROID_RES := [
	{"size": Vector2i(2400, 1080), "dpi": 2.75, "tag": "2400x1080"},
	{"size": Vector2i(2340, 1080), "dpi": 2.75, "tag": "2340x1080"},
	{"size": Vector2i(1080, 2400), "dpi": 2.75, "tag": "1080x2400"},
	{"size": Vector2i(1920, 1080), "dpi": 2.0, "tag": "1920x1080"},
]


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(2400, 1080)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	if not await _enter_bed():
		print("v0439_check: fails=", fails)
		quit(1)
		return
	await _check_pc_pointer_identity()
	for spec in ANDROID_RES:
		await _apply_res(spec["size"], float(spec["dpi"]))
		await _check_pointer_space(str(spec["tag"]))
		await _check_touch_lift_no_clip(str(spec["tag"]))
	# 在最后一种安卓分辨率下检查双指缩放和直杆。
	await _check_pinch("surgery")
	await _check_pinch("vagina")
	await _check_straight_rod()
	print("v0439_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _apply_res(sz: Vector2i, dpi: float) -> void:
	root.size = sz
	if hud and hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", dpi)
	await _frames(4)
	_dump_vp("res %sx%s dpi=%s" % [sz.x, sz.y, dpi])


func _dump_vp(tag: String) -> void:
	var vp := root
	var win := root.get_window() if root else null
	var vis := vp.get_visible_rect() if vp else Rect2()
	var xf := vp.get_final_transform() if vp else Transform2D()
	var csz := win.content_scale_size if win else Vector2i.ZERO
	var cf := win.content_scale_factor if win else 0.0
	print("v0439 vp %s backing=%s vis=%s final_scale=%s content_scale_size=%s factor=%.3f" % [
		tag, vp.size if vp else Vector2i.ZERO, vis, xf.get_scale(), csz, cf])


func _cam() -> Camera3D:
	return player.get("_camera") as Camera3D if player else null


func _logical_of(world: Vector3) -> Vector2:
	var cam := _cam()
	if cam == null or cam.is_position_behind(world):
		return Vector2(-1, -1)
	return cam.unproject_position(world)


func _inject_touch(idx: int, pressed: bool, logical: Vector2) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.pressed = pressed
	ev.position = root.get_final_transform() * logical
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _inject_drag(idx: int, logical: Vector2, prev: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = root.get_final_transform() * logical
	ev.relative = root.get_final_transform().basis_xform(logical - prev)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _check_pc_pointer_identity() -> void:
	# 电脑默认 1280×720、无 DPI 缩放：逻辑 = 物理，映射应是恒等。
	root.size = Vector2i(1280, 720)
	if hud and hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", 1.0)
	# 关强制手机后再把 content_scale 拉回默认：debug_force_mobile(1) 仍会设 content_scale_size。
	# 这里只要求 to_camera_pixel 在 vis 内是恒等或只减 origin。
	await _frames(3)
	var mid := root.get_visible_rect().size * 0.5
	var got: Vector2 = player.call("to_camera_pixel", mid)
	_ok(got.distance_to(mid) < 2.0, "PC 1280x720 to_camera_pixel is identity (in=%.1f,%.1f out=%.1f,%.1f)" % [
		mid.x, mid.y, got.x, got.y])


func _check_pointer_space(tag: String) -> void:
	var cam := _cam()
	_ok(cam != null, "%s: camera ready" % tag)
	if cam == null:
		return
	var org: Node = player.call("get_organs")
	var world := Vector3.ZERO
	if org and org.has_method("abdomen_frame"):
		world = (org.call("abdomen_frame") as Transform3D).origin
	if world == Vector3.ZERO:
		world = cam.global_position + (-cam.global_transform.basis.z) * 0.6
	if cam.is_position_behind(world):
		print("v0439 %s skip pointer: world behind camera" % tag)
		return
	var u: Vector2 = cam.unproject_position(world)
	var px: Vector2 = player.call("to_camera_pixel", u)
	_ok(px.distance_to(u) < 2.0, "%s: to_camera_pixel leaves logical unproject intact (U=%.1f,%.1f px=%.1f,%.1f err=%.2f)" % [
		tag, u.x, u.y, px.x, px.y, px.distance_to(u)])
	var origin: Vector3 = cam.project_ray_origin(u)
	var dir: Vector3 = cam.project_ray_normal(u)
	var hit := origin + dir * origin.distance_to(world)
	var ray_err := (hit - world).length() if dir.dot((world - origin).normalized()) > 0.0 else origin.distance_to(world)
	# 射线过世界点：用到点的垂距。
	var closest := origin + dir * (world - origin).dot(dir)
	_ok(closest.distance_to(world) < 0.01, "%s: logical unproject ray hits the world point (err=%.1f mm)" % [
		tag, closest.distance_to(world) * 1000.0])
	# 错误的 backing 缩放会让射线偏出一米以上（0.4.22/0.4.23 的写法）。
	var vis := root.get_visible_rect().size
	var backing := Vector2(root.size)
	if backing.x > vis.x + 8.0 and vis.x > 1.0:
		var wrong := Vector2(u.x * backing.x / vis.x, u.y * backing.y / vis.y)
		var wdir: Vector3 = cam.project_ray_normal(wrong)
		var wclose := origin + wdir * (world - cam.project_ray_origin(wrong)).dot(wdir)
		print("v0439 %s old to_camera_pixel ray err=%.1f mm (should stay unused)" % [
			tag, wclose.distance_to(world) * 1000.0])



func _deepest_screen_point(ctl: Node, opening: Vector3, axis: Vector3, vis: Rect2) -> Vector2:
	var best := vis.position + vis.size * Vector2(0.5, 0.2)
	var best_des := -INF
	var cam := _cam()
	if cam == null:
		return best
	for iy in 7:
		for ix in 7:
			var p := vis.position + Vector2(vis.size.x * (0.15 + 0.70 * float(ix) / 6.0), vis.size.y * (0.15 + 0.70 * float(iy) / 6.0))
			var origin: Vector3 = cam.project_ray_origin(p)
			var dir: Vector3 = cam.project_ray_normal(p)
			var proj: Vector3 = ctl.call("project_pointer", origin, dir)
			var des := (proj - opening).dot(axis)
			if des > best_des:
				best_des = des
				best = p
	print("v0439 deepest on-screen desired=%.1f mm at %s" % [best_des * 1000.0, best])
	return best


func _enter_ball_rod() -> Node:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
		await _frames(2)
	_ok(bool(vm.call("enter")), "enter vagina mode")
	await _frames(2)
	vm.call("set_tool", "ball_rod")
	await _frames(4)
	return vm.call("tool_controller")


func _check_touch_lift_no_clip(tag: String) -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "%s: ball rod ready" % tag)
	if ctl == null:
		return
	ctl.call("set_diameter", 0.026)
	var cerv := float(ctl.call("_cervix_depth"))
	# 穿过宫颈这一步只做场景准备：用户报告的是已经深插之后顶升不触发、杆穿模。
	# 越过宫底的继续插入必须走触屏事件 → touch_controls → touch_tool_* → organ_rig。
	ctl.call("debug_set_depth", cerv + 0.014)
	await _phys(3)
	var contact0 := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact0 - 0.002)
	await _phys(2)
	_ok(bool(ctl.get("through_cervix")), "%s: ball is through the cervix before touch drag" % tag)
	var lift0 := float(ctl.call("debug_fundus_lift"))
	var shift0: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var opening: Vector3 = ctl.call("_opening_world")
	var axis: Vector3 = org.call("canal_inward_axis_world") if org.has_method("canal_inward_axis_world") else ctl.call("_axis_world")
	if axis.length_squared() > 1e-8:
		axis = axis.normalized()
	var tip: Vector3 = ctl.call("tip_world")
	var aim := opening + axis * (contact0 + 0.12)
	var cam := _cam()
	if cam == null or cam.is_position_behind(tip) or cam.is_position_behind(aim):
		# 镜头若看不到宫底，把目标点拉到镜头前方再投，保证手势沿轴往里。
		print("v0439 %s camera behind tip/aim, still injecting along projected axis" % tag)
	var s0 := _logical_of(tip)
	var s1 := _logical_of(aim)
	var vis := root.get_visible_rect()
	if s0.x < 0.0 or not vis.grow(-4.0).has_point(s0):
		s0 = vis.position + vis.size * 0.5
	if s1.x < 0.0 or not vis.grow(-4.0).has_point(s1):
		# 竖屏等镜头看不到宫底时，在可见区内找「指针投影最深」的点，沿这个方向划（用户也会往更里面拖）。
		s1 = _deepest_screen_point(ctl, opening, axis, vis)
		print("v0439 %s aim off-screen, swipe toward deepest on-screen projection %s -> %s" % [tag, s0, s1])
	_inject_touch(0, true, s0)
	await _frames(1)
	var dragging := bool(player.get("_vagina_drag")) or bool(ctl.get("dragging"))
	if not dragging:
		# 触点若落在 HUD 上，向中心再试一次。
		var mid := vis.position + vis.size * 0.5
		_inject_touch(0, false, s0)
		await _frames(1)
		s0 = mid
		s1 = mid + (s1 - s0).normalized() * vis.size.y * 0.25
		_inject_touch(0, true, s0)
		await _frames(1)
		dragging = bool(player.get("_vagina_drag")) or bool(ctl.get("dragging"))
	_ok(dragging, "%s: ScreenTouch started a vagina tool drag" % tag)
	var steps := 20
	var prev := s0
	for i in steps:
		var t := float(i + 1) / float(steps)
		var p: Vector2 = s0.lerp(s1, t)
		_inject_drag(0, p, prev)
		prev = p
		await _phys(1)
		var depth := float(ctl.get("depth"))
		var desired := float(ctl.call("debug_last_desired"))
		var lift := float(ctl.call("debug_fundus_lift"))
		var tip_now: Vector3 = ctl.call("tip_world")
		var along := (tip_now - opening).dot(axis)
		var cap := contact0 + lift + 0.002
		if i == 0 or i == steps - 1 or i % 5 == 4:
			print("v0439 %s frame %d depth=%.1f desired=%.1f contact=%.1f lift=%.1f tip_along=%.1f cap=%.1f through=%s" % [
				tag, i, depth * 1000.0, desired * 1000.0, contact0 * 1000.0, lift * 1000.0,
				along * 1000.0, cap * 1000.0, ctl.get("through_cervix")])
		# 每一帧杆/球都不能越过「当前宫底 + 已顶升」。
		_ok(along <= cap + 0.004 and depth <= cap + 0.004,
			"%s frame %d: rod/ball clamped at fundus (along=%.1f depth=%.1f cap=%.1f mm)" % [
				tag, i, along * 1000.0, depth * 1000.0, cap * 1000.0])
	_inject_touch(0, false, prev)
	await _frames(1)
	var lift1 := float(ctl.call("debug_fundus_lift"))
	var shift1: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var along_shift := (shift1 - shift0).dot(axis)
	_ok(lift1 > 0.02 and lift1 > lift0 + 0.015, "%s: real-touch deep insert lifts the fundus (%.1f -> %.1f mm)" % [
		tag, lift0 * 1000.0, lift1 * 1000.0])
	_ok(along_shift > 0.015, "%s: uterus moves inward along the insertion axis (%.1f mm)" % [
		tag, along_shift * 1000.0])
	# 顶到上限后再划一次，杆必须停住而不能穿出。
	var lift_max := 0.200
	ctl.call("apply_desired_depth", contact0 + lift_max + 0.08, 0.05)
	await _phys(2)
	var depth_cap := float(ctl.get("depth"))
	var lift_cap := float(ctl.call("debug_fundus_lift"))
	var tip_cap: Vector3 = ctl.call("tip_world")
	var along_cap := (tip_cap - opening).dot(axis)
	_ok(lift_cap <= lift_max + 0.002, "%s: lift capped at max (%.1f mm)" % [tag, lift_cap * 1000.0])
	_ok(depth_cap <= contact0 + lift_cap + 0.003 and along_cap <= contact0 + lift_cap + 0.006,
		"%s: rod stops at lift cap instead of clipping (depth=%.1f along=%.1f contact+lift=%.1f mm)" % [
			tag, depth_cap * 1000.0, along_cap * 1000.0, (contact0 + lift_cap) * 1000.0])
	ctl.call("debug_set_depth", -0.03)
	await _phys(2)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_pinch(kind: String) -> void:
	var vm: Node = player.call("get_vagina_mode")
	var surg = player.call("get_surgery") if player.has_method("get_surgery") else null
	if kind == "surgery":
		if vm and bool(vm.call("is_active")):
			vm.call("exit")
			await _frames(2)
		if surg and not bool(surg.call("is_active")):
			surg.call("enter_surgery")
			await _frames(2)
		if surg:
			surg.call("set_tool", "scalpel")
		await _frames(2)
	else:
		var ctl: Node = await _enter_ball_rod()
		_ok(ctl != null, "vagina pinch: ball rod ready")
	var vis := root.get_visible_rect()
	var a0 := vis.position + vis.size * Vector2(0.42, 0.48)
	var b0 := vis.position + vis.size * Vector2(0.58, 0.48)
	var a1 := vis.position + vis.size * Vector2(0.36, 0.48)
	var b1 := vis.position + vis.size * Vector2(0.64, 0.48)
	# 先单指点一下（可能开始工具），再落下第二指，应取消工具并进入捏合。
	_inject_touch(0, true, a0)
	await _frames(1)
	var held0 := bool(player.get("_interact_held")) or bool(player.get("_vagina_drag"))
	_inject_touch(1, true, b0)
	await _frames(1)
	var held1 := bool(player.get("_interact_held")) or bool(player.get("_vagina_drag"))
	_ok(not held1, "%s pinch: second finger cancels single-finger tool (was_held=%s)" % [kind, held0])
	var dist0 := float(player.get("_tp_dist_goal"))
	# 两指分开 = 旧/新 < 1 → 镜头拉远（touch_dolly scale = old/new）。
	_inject_drag(0, a1, a0)
	_inject_drag(1, b1, b0)
	await _frames(2)
	var dist1 := float(player.get("_tp_dist_goal"))
	_ok(absf(dist1 - dist0) > 0.01, "%s pinch: two-finger pinch changes camera distance (%.3f -> %.3f)" % [
		kind, dist0, dist1])
	_inject_touch(0, false, a1)
	_inject_touch(1, false, b1)
	await _frames(1)
	if kind == "surgery" and surg and bool(surg.call("is_active")):
		surg.call("set_tool", "")
	if kind == "vagina" and vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _open_ring_cut() -> bool:
	var s = player.call("get_surgery")
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
		await _frames(2)
	var nav: Vector3 = s.get("_navel_rest") if "_navel_rest" in s else Vector3.ZERO
	var org: Node = player.call("get_organs")
	if nav == Vector3.ZERO and org:
		nav = org.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	s.call("set_cut_mode", "ring")
	if not bool(s.call("debug_set_ring_preview", c, 0.03, 0.022)):
		return false
	if not bool(s.call("confirm_cut", false)):
		return false
	if s.has_method("debug_finish_cut_anim"):
		s.call("debug_finish_cut_anim")
	if s.has_method("debug_settle_eversion"):
		s.call("debug_settle_eversion")
	await _phys(3)
	await _frames(2)
	return bool(s.get("cut_open"))


func _extract_uterus() -> Node:
	var s = player.call("get_surgery")
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
		await _frames(2)
	if not bool(s.get("cut_open")):
		await _open_ring_cut()
	if s.get("speculum") and s.get("speculum").has_method("force_clear"):
		s.get("speculum").call("force_clear")
	s.call("set_tool", "forceps")
	s.call("debug_begin_extract", "uterus")
	s.call("debug_forceps_end")
	for i in 40:
		s.call("debug_add_extract_charge", "uterus", 1.0, 1.0 / 30.0)
		s.call("_update_guts", DT)
		await _phys(1)
	for i2 in 80:
		s.call("_update_guts", DT)
		await _phys(1)
	s.call("set_tool", "")
	return s.call("soft_organ", "uterus")


func _check_straight_rod() -> void:
	var org: Node = player.call("get_organs")
	var soft: Node = await _extract_uterus()
	_ok(soft != null, "straight rod: hanging uterus extracted")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "straight rod: ball rod ready")
	if ctl == null or soft == null:
		return
	# 让悬挂连杆接上（与 v0438 相同路径）。
	var lk = null
	if ctl.has_method("_ensure_link_ready"):
		ctl.call("_ensure_link_ready")
	lk = ctl.get("_link")
	ctl.call("set_diameter", 0.016)
	if lk and not bool(ctl.call("_link_on")):
		lk.call("update", 0.0)
	if lk:
		var sc := float(lk.get("s_cervix"))
		var sf := float(lk.get("s_fundus"))
		var contact := float(lk.call("fundus_contact_depth", ctl.call("radius"))) if lk.has_method("fundus_contact_depth") else lerpf(sc, sf, 0.9)
		ctl.call("debug_set_depth", lerpf(sc, sf, 0.55))
		await _phys(4)
		ctl.set("dragging", true)
		var d := maxf(float(ctl.get("depth")), contact - 0.002)
		var axis0: Vector3 = ctl.call("debug_shaft_axis")
		for i in 40:
			d += 0.003
			if ctl.has_method("debug_push_depth"):
				ctl.call("debug_push_depth", d, DT)
			await _phys(1)
			_ok(bool(ctl.call("debug_shaft_is_straight")), "straight rod: shaft stays rigid while pushing hanging uterus in (frame %d)" % i)
			var axis: Vector3 = ctl.call("debug_shaft_axis")
			# 刚性杆可以整体转动，但不能出现弯杆网格；轴向应是单位向量。
			_ok(axis.is_finite() and absf(axis.length() - 1.0) < 0.05,
				"straight rod: axis stays finite and unit (frame %d len=%.3f)" % [i, axis.length()])
		# 若已交接，杆仍必须是直的，球不能飞出合理范围。
		_ok(bool(ctl.call("debug_shaft_is_straight")), "straight rod: shaft is straight after push-in / handoff")
		var tip: Vector3 = ctl.call("tip_world")
		_ok(tip.is_finite(), "straight rod: tip stays finite (no fly-off)")
	ctl.call("debug_set_depth", -0.03)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)
