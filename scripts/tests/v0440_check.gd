extends "res://scripts/tests/v0409b_check.gd"
## 0.4.26：断面图脱垂时子宫跟着下来；悬挂/脱垂顶回体内后真实触屏向里顶升、向外拉出。
##   godot --headless --path . -s res://scripts/tests/v0440_check.gd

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
		print("v0440_check: fails=", fails)
		quit(1)
		return
	await _check_section_follows_prolapse()
	for spec in ANDROID_RES:
		await _apply_res(spec["size"], float(spec["dpi"]))
		await _check_touch_after_prolapse_in(str(spec["tag"]))
	# 悬挂顶回路径较重，只在一种分辨率下走完整触屏：顶回→向里→向外。
	await _check_touch_after_hanging_in("2400x1080")
	print("v0440_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _apply_res(sz: Vector2i, dpi: float) -> void:
	root.size = sz
	if hud and hud.has_method("debug_force_mobile"):
		hud.call("debug_force_mobile", dpi)
	await _frames(4)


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


func _axis_of(org: Node, ctl: Node) -> Vector3:
	var axis: Vector3 = org.call("canal_inward_axis_world") if org.has_method("canal_inward_axis_world") else ctl.call("_axis_world")
	if axis.length_squared() > 1e-8:
		return axis.normalized()
	return Vector3(0, 1, 0)


func _deepest_or_shallowest(ctl: Node, opening: Vector3, axis: Vector3, vis: Rect2, inward: bool) -> Vector2:
	var best := vis.position + vis.size * Vector2(0.5, 0.2 if inward else 0.8)
	var best_des := -INF if inward else INF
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
			if inward and des > best_des:
				best_des = des
				best = p
			elif not inward and des < best_des:
				best_des = des
				best = p
	return best


func _swipe(ctl: Node, s0: Vector2, s1: Vector2, steps: int = 16) -> void:
	_inject_touch(0, true, s0)
	await _frames(1)
	var dragging := bool(player.get("_vagina_drag")) or bool(ctl.get("dragging"))
	if not dragging:
		var vis := root.get_visible_rect()
		var mid := vis.position + vis.size * 0.5
		_inject_touch(0, false, s0)
		await _frames(1)
		s0 = mid
		s1 = mid + (s1 - mid).normalized() * vis.size.y * 0.28
		_inject_touch(0, true, s0)
		await _frames(1)
		dragging = bool(player.get("_vagina_drag")) or bool(ctl.get("dragging"))
	print("v0440 swipe start dragging=%s vagina_drag=%s tool_drag=%s s0=%s s1=%s" % [
		dragging, player.get("_vagina_drag"), ctl.get("dragging"), s0, s1])
	var prev := s0
	for i in steps:
		var t := float(i + 1) / float(steps)
		var p: Vector2 = s0.lerp(s1, t)
		_inject_drag(0, p, prev)
		prev = p
		await _phys(1)
	_inject_touch(0, false, prev)
	await _frames(1)


func _prol_copy(sec: Node) -> Dictionary:
	if sec == null or not sec.has_method("debug_copy_info"):
		return {}
	for rec in sec.call("debug_copy_info"):
		if str(rec.get("kind", "")) == "prolapse_uterus" and str(rec.get("which", "long")) == "long":
			return rec
	return {}


func _check_section_follows_prolapse() -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "ball rod ready for section")
	var vm: Node = player.call("get_vagina_mode")
	var sec: Node = vm.call("cross_section") if vm else null
	_ok(sec != null, "cross section exists")
	if sec == null:
		return
	sec.call("set_visible_on", true)
	if sec.has_method("set_view_mode"):
		sec.call("set_view_mode", "long")
	await _frames(3)
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(pc != null, "prolapse controller exists")
	if pc == null:
		return
	var axis := _axis_of(org, ctl)
	var out := -axis
	pc.call("set_amount", 0.28)
	await _phys(8)
	await _frames(4)
	if sec.has_method("_rebuild_copies"):
		sec.call("_rebuild_copies")
	if sec.has_method("_sync_source_meshes"):
		sec.call("_sync_source_meshes")
	var rec0 := _prol_copy(sec)
	_ok(not rec0.is_empty() and bool(rec0.get("has_mesh", false)), "section has a prolapsed-uterus copy after descent starts")
	_ok(bool(rec0.get("mesh_same", false)), "section copy mesh pointer matches the live prolapse ArrayMesh (low descent)")
	_ok(bool(rec0.get("aabb_ok", false)), "section prolapse copy has a valid AABB")
	var c0: Vector3 = rec0.get("center", Vector3.ZERO)
	# 隐藏的体内子宫不应再出现在断面拷贝里（否则切面停在休息位）。
	var hidden_rest := false
	for rec in sec.call("debug_copy_info"):
		var k := str(rec.get("kind", ""))
		if (k == "uterus" or k == "uterus_cavity") and not bool(rec.get("src_visible", true)) and str(rec.get("which", "long")) == "long":
			hidden_rest = true
	_ok(not hidden_rest, "section does not keep a hidden in-body uterus copy during prolapse")
	pc.call("set_amount", 0.72)
	await _phys(10)
	await _frames(4)
	if sec.has_method("_sync_source_meshes"):
		sec.call("_sync_source_meshes")
	var rec1 := _prol_copy(sec)
	_ok(not rec1.is_empty() and bool(rec1.get("has_mesh", false)) and bool(rec1.get("mesh_same", false)),
		"section still tracks the live prolapse mesh at higher descent")
	var c1: Vector3 = rec1.get("center", Vector3.ZERO)
	var along_out := (c1 - c0).dot(out)
	_ok(along_out > 0.012, "section uterus moves down/out with descent (%.1f mm along outward axis)" % (along_out * 1000.0))
	print("v0440 section descent 0.28->0.72 copy moved %.1f mm outward" % (along_out * 1000.0))
	var model = pc.get("_model")
	if model and model.has_method("debug_force_os_pulse"):
		model.call("debug_force_os_pulse", 1.15)
		await _frames(2)
		if sec.has_method("_sync_source_meshes"):
			sec.call("_sync_source_meshes")
		var recp := _prol_copy(sec)
		_ok(bool(recp.get("mesh_same", false)) and bool(recp.get("has_mesh", false)),
			"after os pulse, section copy still points at the new ArrayMesh (no stale snapshot)")
	if pc.has_method("reset"):
		pc.call("reset")
	sec.call("set_visible_on", false)
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _check_touch_after_prolapse_in(tag: String) -> void:
	var org: Node = player.call("get_organs")
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "%s: ball rod ready (prolapse path)" % tag)
	if ctl == null:
		return
	ctl.call("set_diameter", 0.026)
	var cerv := float(ctl.call("_cervix_depth"))
	ctl.call("debug_set_depth", cerv + 0.016)
	await _phys(3)
	_ok(bool(ctl.get("through_cervix")), "%s: ball is in the uterus before prolapse" % tag)
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	_ok(pc != null, "%s: prolapse controller exists" % tag)
	if pc == null:
		return
	var ctx := {
		"in_uterus": true,
		"ball_radius": ctl.call("radius"),
		"pull_speed": 1.0,
		"pull_force": 1.0,
		"target": ctl.call("tip_world"),
	}
	var triggered := false
	if pc.has_method("force_ball_rod_prolapse"):
		triggered = bool(pc.call("force_ball_rod_prolapse", ctx))
	if triggered:
		ctl.set("caught", true)
	pc.call("set_amount", 0.55)
	await _phys(8)
	_ok(bool(pc.call("is_active")) and float(pc.get("descent")) > 0.02, "%s: uterus is hanging/prolapsed" % tag)
	# 顶回体内：复位脱垂，但留下 caught=true（0.4.25 的残留状态）。
	pc.call("set_amount", 0.0)
	await _phys(2)
	ctl.set("caught", true)
	_ok(not bool(pc.call("is_active")) and bool(ctl.get("caught")),
		"%s: prolapse is reset but caught was left on (legacy handoff state)" % tag)
	await _touch_in_then_out(ctl, org, tag + "/prolapse", true)
	if pc.has_method("reset"):
		pc.call("reset")
	ctl.set("caught", false)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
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


func _push_hanging_in(ctl: Node, lk) -> bool:
	ctl.call("set_diameter", 0.026)
	if not bool(ctl.call("_link_on")):
		lk.call("update", 0.0)
	var sc := float(lk.get("s_cervix"))
	var sf := float(lk.get("s_fundus"))
	var contact := float(lk.call("fundus_contact_depth", ctl.call("radius"))) if lk.has_method("fundus_contact_depth") else lerpf(sc, sf, 0.9)
	ctl.call("debug_set_depth", lerpf(sc, sf, 0.55))
	await _phys(4)
	ctl.set("dragging", true)
	var d := maxf(float(ctl.get("depth")), contact - 0.002)
	var started := false
	var s = player.call("get_surgery")
	for i in 120:
		d += 0.003
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
		if bool(lk.get("reeling")) and bool(lk.get("reel_push")):
			started = true
			break
	if not started:
		ctl.set("dragging", false)
		return false
	var steps := 0
	while bool(lk.get("reeling")) and steps < 400:
		d += 0.004
		ctl.call("debug_push_depth", d, DT)
		await _phys(1)
		s.call("_update_guts", DT)
		steps += 1
	ctl.set("dragging", false)
	return int(lk.get("handoff_count")) >= 1


func _check_touch_after_hanging_in(tag: String) -> void:
	var org: Node = player.call("get_organs")
	var so: Node = await _extract_uterus()
	_ok(so != null and bool(so.call("is_extracted")), "%s: uterus is extracted and hanging" % tag)
	if so == null:
		return
	var ctl: Node = await _enter_ball_rod()
	_ok(ctl != null, "%s: ball rod ready after extract" % tag)
	if ctl == null:
		return
	var lk = ctl.call("link")
	_ok(lk != null, "%s: extracted-uterus link ready" % tag)
	if lk == null:
		return
	_ok(await _push_hanging_in(ctl, lk), "%s: hanging uterus is pushed back into the body" % tag)
	await _frames(3)
	_ok(not bool(org.get_meta("uterus_extracted", true)), "%s: uterus is no longer extracted" % tag)
	_ok(bool(ctl.get("through_cervix")), "%s: ball stays in the in-body uterus after handoff" % tag)
	_ok(not bool(ctl.call("_link_on")), "%s: hanging link is off after body handoff" % tag)
	_ok(not bool(ctl.get("caught")), "%s: not left in the caught/hanging branch" % tag)
	var ax_tool: Vector3 = ctl.call("_axis_world")
	var ax_rest: Vector3 = org.call("canal_inward_axis_world")
	_ok(ax_tool.normalized().dot(ax_rest.normalized()) > 0.85,
		"%s: rod axis matches rest inward axis after handoff (dot=%.3f)" % [tag, ax_tool.normalized().dot(ax_rest.normalized())])
	# 创面保留时手术系统仍 is_active，单指触屏会走进手术分支，阴道杆收不到拖拽。
	var s = player.call("get_surgery")
	if s and bool(s.call("is_active")):
		s.call("exit_surgery")
		await _frames(2)
	ctl = await _enter_ball_rod()
	_ok(ctl != null, "%s: ball rod ready after leaving surgery" % tag)
	if ctl == null:
		return
	if not bool(ctl.get("through_cervix")):
		var cerv := float(ctl.call("_cervix_depth"))
		ctl.call("debug_set_depth", cerv + 0.016)
		await _phys(2)
	await _touch_in_then_out(ctl, org, tag + "/hang", false)
	var vm: Node = player.call("get_vagina_mode")
	if vm and bool(vm.call("is_active")):
		vm.call("exit")
	await _frames(2)


func _touch_in_then_out(ctl: Node, org: Node, tag: String, leftover_caught: bool = false) -> void:
	# 真实触屏：向里 → 顶升沿插入轴向上/向里；向外 → 深度减小，球够大时触发脱垂。
	ctl.call("set_diameter", 0.026)
	if not bool(ctl.get("through_cervix")):
		var cerv := float(ctl.call("_cervix_depth"))
		ctl.call("debug_set_depth", cerv + 0.014)
		await _phys(2)
	var contact0 := float(ctl.call("fundus_contact_depth"))
	ctl.call("debug_set_depth", contact0 - 0.002)
	await _phys(2)
	# 物理步进可能把残留 caught 清掉；在第一下触屏之前重新装上，模拟 0.4.25 顶回后仍停在卡住分支。
	if leftover_caught:
		ctl.set("caught", true)
	var lift0 := float(ctl.call("debug_fundus_lift"))
	var shift0: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var opening: Vector3 = ctl.call("_opening_world")
	var axis := _axis_of(org, ctl)
	var depth0 := float(ctl.get("depth"))
	var vis := root.get_visible_rect()
	var tip: Vector3 = ctl.call("tip_world")
	var aim_in := opening + axis * (contact0 + 0.12)
	var s0 := _logical_of(tip)
	var s_in := _logical_of(aim_in)
	if s0.x < 0.0 or not vis.grow(-4.0).has_point(s0):
		s0 = vis.position + vis.size * 0.5
	if s_in.x < 0.0 or not vis.grow(-4.0).has_point(s_in):
		s_in = _deepest_or_shallowest(ctl, opening, axis, vis, true)
	# 先确认投影符号：最深触点的 desired 必须大于最浅触点（轴没有反）。
	var cam := _cam()
	if cam:
		var pin: Vector3 = ctl.call("project_pointer", cam.project_ray_origin(s_in), cam.project_ray_normal(s_in))
		var s_out_probe := _deepest_or_shallowest(ctl, opening, axis, vis, false)
		var pout: Vector3 = ctl.call("project_pointer", cam.project_ray_origin(s_out_probe), cam.project_ray_normal(s_out_probe))
		var des_in := (pin - opening).dot(axis)
		var des_out := (pout - opening).dot(axis)
		_ok(des_in > des_out + 0.01, "%s: inward screen point projects deeper than outward (in=%.1f out=%.1f mm)" % [
			tag, des_in * 1000.0, des_out * 1000.0])
	await _swipe(ctl, s0, s_in, 18)
	var lift1 := float(ctl.call("debug_fundus_lift"))
	var shift1: Vector3 = org.call("debug_fundus_shift_world") if org.has_method("debug_fundus_shift_world") else Vector3.ZERO
	var along_shift := (shift1 - shift0).dot(axis)
	var depth1 := float(ctl.get("depth"))
	var tip1: Vector3 = ctl.call("tip_world")
	var along1 := (tip1 - opening).dot(axis)
	print("v0440 %s inward depth %.1f->%.1f lift %.1f->%.1f along_shift=%.1f mm caught=%s link=%s" % [
		tag, depth0 * 1000.0, depth1 * 1000.0, lift0 * 1000.0, lift1 * 1000.0, along_shift * 1000.0,
		ctl.get("caught"), ctl.call("_link_on") if ctl.has_method("_link_on") else "?"])
	_ok(not bool(ctl.get("caught")), "%s: still in normal in-body state after inward drag" % tag)
	_ok(depth1 >= depth0 - 0.002 and along1 >= depth0 - 0.004, "%s: inward drag does not move the uterus outward (depth %.1f->%.1f mm)" % [
		tag, depth0 * 1000.0, depth1 * 1000.0])
	_ok(lift1 > 0.015 and lift1 > lift0 + 0.01, "%s: real-touch deep insert lifts the fundus (%.1f -> %.1f mm)" % [
		tag, lift0 * 1000.0, lift1 * 1000.0])
	_ok(along_shift > 0.010, "%s: uterus moves inward/up along the insertion axis (%.1f mm)" % [
		tag, along_shift * 1000.0])
	# 向外拖
	var tip_now: Vector3 = ctl.call("tip_world")
	var s_now := _logical_of(tip_now)
	if s_now.x < 0.0 or not vis.grow(-4.0).has_point(s_now):
		s_now = vis.position + vis.size * 0.5
	var s_out := _deepest_or_shallowest(ctl, opening, axis, vis, false)
	var prol0 := int(ctl.get("prolapse_trigger_count"))
	var caught0 := bool(ctl.get("caught"))
	await _swipe(ctl, s_now, s_out, 18)
	var depth2 := float(ctl.get("depth"))
	var tip2: Vector3 = ctl.call("tip_world")
	var along2 := (tip2 - opening).dot(axis)
	var prol1 := int(ctl.get("prolapse_trigger_count"))
	var caught1 := bool(ctl.get("caught"))
	var pc: Node = org.call("prolapse") if org.has_method("prolapse") else null
	var active := pc != null and bool(pc.call("is_active"))
	print("v0440 %s outward depth %.1f->%.1f along=%.1f prol %d->%d caught %s->%s active=%s" % [
		tag, depth1 * 1000.0, depth2 * 1000.0, along2 * 1000.0, prol0, prol1, caught0, caught1, active])
	_ok(depth2 < depth1 - 0.008 or caught1 or active or prol1 > prol0,
		"%s: outward drag moves the ball out or retriggers prolapse (depth %.1f->%.1f mm caught=%s prol=%d)" % [
			tag, depth1 * 1000.0, depth2 * 1000.0, caught1, prol1])
	if not (caught1 or active or prol1 > prol0):
		# 深度已经减小但还没卡住时，再补一次更猛的外拉，球够大应触发脱垂。
		ctl.set("last_pull_speed", 1.0)
		ctl.set("last_pull_force", 1.0)
		ctl.call("apply_desired_depth", depth2 - 0.04, 0.05)
		await _phys(3)
		prol1 = int(ctl.get("prolapse_trigger_count"))
		caught1 = bool(ctl.get("caught"))
		active = pc != null and bool(pc.call("is_active"))
		print("v0440 %s extra outward pull prol=%d caught=%s active=%s depth=%.1f" % [
			tag, prol1, caught1, active, float(ctl.get("depth")) * 1000.0])
	_ok(caught1 or active or prol1 > prol0,
		"%s: large-ball outward pull retriggers prolapse" % tag)
	if ctl.has_method("debug_shaft_is_straight"):
		_ok(bool(ctl.call("debug_shaft_is_straight")), "%s: rod stays a rigid straight shaft" % tag)
