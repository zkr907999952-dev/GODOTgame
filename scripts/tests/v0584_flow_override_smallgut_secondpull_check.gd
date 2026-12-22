extends "res://scripts/tests/v0405_check.gd"

const SI := "small_intestine"
const STEP := 1.0 / 60.0
var peak_ratio := 0.0


func _run() -> void:
	root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	_check_injection(player.get_endoscope(), hud.endoscope_ui)
	var rig = _organ_rig()
	# 0.4.142 两份资产的路线均值、CUSTOM0.yzw 长度均值（米）。
	_check_layout(rig, "classic", 0.00784770, 0.00762387)
	_check_layout(rig, "realistic", 0.00561093, 0.00558593)
	if await _enter_bed():
		s = player.get_surgery()
		s.enter_surgery()
		await _frames(4)
		await _open_wound()
		rig.set_xray_enabled(true)
		rig.set_gut_route_enabled(true)
		await _frames(3)
		_second_pull(rig)
	print("v0584_flow_override_smallgut_secondpull_check: fails=", fails)
	quit(1 if fails else 0)


func _check_injection(em: EndoscopeMode, ui) -> void:
	_ok(em.enter("anus"), "scope entry")
	em.set_depth_now(em.path.entry_s + 0.25)
	var sid := em.tip_segment_id()
	var gp = em._gp()
	for tool in ["inflate", "enema"]:
		var maximum := 40.0 if tool == "inflate" else 35.0
		var key := "gas_ml" if tool == "inflate" else "fluid_ml"
		em.set_tool(tool)
		ui._refresh_tool_buttons()
		ui.flow_slider.value = 0.9989
		var rate := em.get_gas_flow_rate() if tool == "inflate" else em.get_fluid_flow_rate()
		_ok(em._protected_flow_rate(2) == rate * 0.5 and em._protected_flow_rate(3) == 0, tool + " protected below threshold")
		for u in [0.999, 1.0]:
			ui.flow_slider.value = 0.5
			ui.flow_slider.value = u
			_ok(em._protected_flow_rate(2) == maximum and em._protected_flow_rate(3) == maximum and ui.flow_label.text.contains("强制"), tool + " forced at top")
		gp.reset()
		for other in [sid - 1, sid + 1]:
			gp.segments.set_value(other, "ruptured", true)
		var cap: float = gp.capacity_of(sid)
		gp.segments.set_value(sid, "fluid_ml", cap * 1.1)
		gp.step(GutPhysics.STEP)
		var before := float(gp.segments.get_value(sid, key))
		var dt := minf(0.01, 0.02 * cap / maximum)
		em.set_tool_trigger(true)
		em._tick_tool(dt)
		em.set_tool_trigger(false)
		_ok(gp.warning_level(sid) == 3 and absf(float(gp.segments.get_value(sid, key)) - before - maximum * dt) < 0.0001, tool + " actual critical dose")
		ui.flow_slider.value = 0.998
		_ok(em._protected_flow_rate(3) == 0 and not em.force_max_flow, "back below maximum")
		ui.flow_slider.value = 1.0
		ui.flow_presets[2].pressed.emit()
		_ok(em._protected_flow_rate(3) == 0, "preset protected")
		ui.flow_slider.value = 1.0
		em.set_suction(true)
		_ok(not em.force_max_flow and em._protected_flow_rate(3) == 0, "suction resets override")
		em.set_suction(false)
		ui._refresh_tool_buttons()
		ui.flow_slider.value = 1.0
		em.set_tool("shock")
		_ok(not em.force_max_flow, "switch resets override")
	gp.reset()
	em.set_tool("inflate")
	ui._refresh_tool_buttons()
	ui.flow_slider.value = 1.0
	em.extract()
	_ok(not em.force_max_flow, "withdrawal resets override")
	em.exit()


func _check_layout(rig, mode: String, old_route: float, old_mesh: float) -> void:
	rig.set_si_mode(mode)
	var gr = rig.gut_route()
	rig._gc_build_radii()
	var lumen := 0.0
	var outer := 0.0
	var count := 0
	for i in gr.P.size():
		if gr.K[i] == SI:
			lumen += gr.R[i]
			outer += rig._gc_radius(i)
			count += 1
	var custom: PackedFloat32Array = rig._si_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	var wall := 0.0
	for j in range(1, custom.size(), 4):
		wall += Vector3(custom[j], custom[j+1], custom[j+2]).length()
	wall *= 4.0 / custom.size()
	lumen /= count
	outer /= count
	print(mode, " lumen=", lumen, " mesh=", wall, " outer=", outer)
	_ok(absf(lumen / old_route - 1.12) < 0.001 and absf(wall / old_mesh - 1.12) < 0.001, mode + " route and wall +12%")
	_ok(outer >= wall * 0.95 and outer < 0.0148 and absf(lumen - wall) < 0.001, mode + " envelope radius below colon")
	_ok(absf(GutRopeScript.RADIUS / 0.0053 - 1.12) < 0.001, "rope +12%")


func _connected(rig, r: GutRopeScript) -> bool:
	var pts := r.points()
	if pts[0] != r.anchor_a or pts[-1] != r.anchor_b:
		return false
	for i in pts.size() - 1:
		peak_ratio = maxf(peak_ratio, pts[i].distance_to(pts[i+1]) / r.segment_rest())
	if r.fed_len < 0.08:
		return true
	var state: Dictionary = rig.gut_pull_state((r.along_a + r.along_b) * 0.5)
	if state.is_empty() or state.strength < 0.999:
		return false
	var a: Vector3 = state.a_m if r.along_a < r.along_b else state.a_p
	var b: Vector3 = state.a_p if r.along_a < r.along_b else state.a_m
	return a.distance_to(pts[0]) <= 0.00301 and b.distance_to(pts[-1]) <= 0.00301


func _second_pull(rig) -> void:
	if not s.debug_begin_si_along(0.45, 0.31):
		_ok(false, "first pull")
		return
	s._update_guts(STEP)
	var first: GutRopeScript = s.gut_ropes()[0]
	if not s.debug_begin_si_along(0.45, 0.05):
		_ok(false, "second pull at same hit")
		return
	s._update_guts(STEP)
	var second: GutRopeScript = s.gut_ropes()[1]
	var mat := second.material_override as ShaderMaterial
	_ok(mat != null and mat.get_shader_parameter("gut_pull0") == Vector4.ZERO and mat.get_shader_parameter("gut_eat")[0].z == 0, "no inherited body deformation")
	second.hold_index = second.point_count() / 2
	var valid := true
	var target := second.anchor_a + Vector3(0.25, 0.37, 0.18)
	for tick in 135:
		if tick < 70:
			second.forceps_target(target)
		elif tick == 70:
			second.hold_index = -1
			_ok(second.fed_len > 0.3, "second loop fed")
			var seam: float = rig.gut_route().sample_along(SI, second.along_a, false).radius
			_ok(absf(second._base_rad(0, second.point_count()) * (1.0 + second.PERI_BULGE) - seam) < 0.00001, "seam matches local lumen")
		elif tick == 90:
			second.start_retract(0.5)
		s._update_guts(STEP)
		valid = _connected(rig, first) and valid
		if s.gut_pull_count() == 2:
			var iv: Vector2 = s._gut_pulls[0].hide_iv
			var other: Vector2 = s._gut_pulls[1].hide_iv
			valid = _connected(rig, second) and valid and (iv.y < other.x or other.y < iv.x) and rig.gut_route().hanging_count() == 2
	print("peak segment / rest including pinned channels=", peak_ratio)
	_ok(valid and peak_ratio <= GutRopeScript.MAX_STRETCH + 0.0001, "continuous during drag, release and retraction")
	_ok(s.gut_pull_count() == 1 and rig.gut_route().hanging_count() == 1 and _connected(rig, first), "first loop survives")
	_ok(s.debug_begin_si_along(0.45, 0.4) and s.debug_begin_si_along(0.45, 0.4), "three simultaneous loops")
	s._update_guts(STEP)
	_ok(not s.debug_begin_si_along(0.45, 0.1) and rig.gut_route().hanging_count() == 3, "three-loop limit")
	for rope in s.gut_ropes():
		_ok(_connected(rig, rope), "independent seam")
		rope.start_retract(0.35)
	for i in 30:
		s._update_guts(STEP)
	_ok(s.gut_pull_count() == 0 and rig.gut_pull_state().is_empty() and rig.gut_route().hanging_count() == 0, "fully restored")
