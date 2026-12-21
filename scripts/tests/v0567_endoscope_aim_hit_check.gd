extends SceneTree
## GB-93：同帧更新镜头、采样真实蒙皮路线、读回器械落点。
var fails := 0
var peak := 0
var calls := 0
var elapsed := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(value: bool, label: String) -> void:
	if not value:
		fails += 1
		push_error("v0567 FAIL " + label)


func _sample(em, gs) -> Dictionary:
	var start := Time.get_ticks_usec()
	var h: Dictionary = em.wall_aim()
	elapsed += Time.get_ticks_usec() - start
	calls += 1
	peak = maxi(peak, em.aim_samples)
	var label := "%s %.5f %.3f" % [em.site, em.depth, em.yaw]
	_ok(em.aim_samples > 0 and em.aim_samples <= 19, label + " samples")
	_ok(h.pos.is_finite() and h.radial.is_finite() and h.radial.is_normalized() and is_finite(h.dist), label + " finite")
	_ok(h.dist >= 0.003 and h.dist <= em.AIM_RANGE, label + " range")
	var s: float = em._aim_s
	var r: float = em.path.lumen_radius_at(s)
	if em.site == "vagina":
		_ok(h.sid == -1, label + " non-gut")
	else:
		_ok(h.sid == gs.id_at_arc(h.s) and is_equal_approx(h.s, em.path.route_arc_at(s)), label + " arc")
		r *= 1.0 + 0.006 * gs.get_value(h.sid, "pressure") * em._organs.gut_swell_clamp_ratio(h.sid)
	if h.dist > 0.003:
		var ray: Vector3 = em.probe_camera().global_position + em.view_dir() * h.dist
		_ok(ray.distance_to(h.pos) < 0.00001, label + " ray")
	if em.path == em._canal_path and s >= em.path.length():
		var to_base: Vector3 = em.cavity_base_world() - em.probe_camera().global_position
		var expected := clampf(to_base.dot(em.view_dir()) + em.wall_distance(), 0.003, em.AIM_RANGE)
		_ok(is_equal_approx(h.dist, expected), label + " through canal")
	elif h.dist < em.AIM_RANGE:
		var offset: Vector3 = h.pos - em.path.position_at(s)
		_ok(offset.distance_to(h.radial * r) <= 0.001, label + " wall error mm %.3f" % (1000 * offset.distance_to(h.radial * r)))
	return h


func _route(em, site: String, gs) -> void:
	_ok(em.enter(site), "enter " + site)
	var p = em.path
	var lo: float = p.entry_s + 0.018
	var hi: float = (p.exit_s if p.has_exit() else p.length()) - 0.025
	var straight := lo
	var bend := lo
	var least := INF
	var most := -1.0
	for i in 301:
		var s := lerpf(lo, hi, i / 300.0)
		var turn: float = p.tangent_at(s - 0.009).angle_to(p.tangent_at(s + 0.009))
		if turn < least:
			least = turn
			straight = s
		if turn > most:
			most = turn
			bend = s
	print(site, " bend radians=", most, " at ", bend, " straight=", straight)
	for depth in [straight, bend, lerpf(lo, hi, 0.4), lerpf(lo, hi, 0.7)]:
		for angle in [0, 30, 55, 68]:
			var prev := Vector3.INF
			var prev_origin := Vector3.ZERO
			var prev_dist := 0.0
			var prev_open := false
			for j in 5:
				em.yaw = deg_to_rad(angle + j * 0.25)
				em.pitch = deg_to_rad(-18 if angle == 30 else (15 if angle == 55 else 0))
				em.set_depth_now(depth + j * 0.0001)
				var h := _sample(em, gs)
				var origin: Vector3 = em.probe_camera().global_position
				var open: bool = h.dist == em.AIM_RANGE or (p == em._canal_path and em._aim_s >= p.length())
				if j:
					var jump := prev.distance_to(h.pos)
					if prev_open != open:
						# 擦过宫颈口时，远端射程标记与实际壁面可相隔数厘米。比较近侧截面。
						var near := minf(prev_dist, h.dist)
						var a := prev_origin.lerp(prev, near / prev_dist)
						var b := origin.lerp(h.pos, near / h.dist)
						_ok(a.distance_to(b) < 0.002 and jump < 0.03, site + " grazing")
					else:
						_ok(jump < 0.010, "%s jump %.5f angle %d mm %.2f" % [site, depth, angle, jump * 1000])
				prev = h.pos
				prev_origin = origin
				prev_dist = h.dist
				prev_open = open
	em.pitch = 0.0
	var last := INF
	for angle in range(45, 71, 2):
		em.yaw = deg_to_rad(angle)
		em.set_depth_now(straight)
		var h := _sample(em, gs)
		_ok(h.dist <= last + 0.001, site + " sideways")
		last = h.dist
	if site != "vagina":
		var sid: int = em.tip_segment_id()
		var old: float = gs.get_value(sid, "pressure")
		gs.set_value(sid, "pressure", 80.0)
		var expanded := _sample(em, gs)
		_ok(expanded.dist > last, site + " expands")
		gs.set_value(sid, "pressure", old)
	else:
		em.set_depth_now(p.length() + 0.001)
		var cav: Dictionary = em.wall_aim()
		_ok(em.in_cavity() and cav.sid == -1 and cav.pos.is_finite() and cav.dist >= 0.003, "free cavity")
		for side in em._tube_paths:
			em._switch_to_tube(side)
			var gate: float = em._tube_gate_s()
			var old_hit := Vector3.INF
			for j in 5:
				em.set_depth_now(gate + (j - 2) * 0.0001)
				var h: Dictionary = em.wall_aim()
				_ok(h.sid == -1 and h.pos.is_finite() and h.dist >= 0.003 and (not j or h.pos.distance_to(old_hit) < 0.01), "ostium " + side)
				old_hit = h.pos
			em._switch_to_cavity()
	em.set_depth_now(straight)
	for i in 300:
		var t := Time.get_ticks_usec()
		em.wall_aim()
		elapsed += Time.get_ticks_usec() - t
		calls += 1
	em.force_off()


func _tools(em, gs) -> void:
	_ok(em.enter("anus"), "tools")
	em.tool_id = em.TOOL_DRILL
	em.tool_trigger = true
	em.yaw = 0.75
	em.set_depth_now(em.path.entry_s + 0.12)
	var h := _sample(em, gs)
	_ok(is_equal_approx(em.wall_distance(), h.dist), "readout")
	_ok(em._hot_mi.visible and em._hot_mi.global_position.distance_to(h.pos) < 0.00001, "hotspot")
	_ok(em._laser_mi.to_global(Vector3.UP * 0.5).distance_to(h.pos) < 0.00001, "laser")
	for tool in [em.TOOL_ENEMA, em.TOOL_INFLATE]:
		em.tool_id = tool
		em._update_spray(0.0, true)
		var mat = em._spray_water_mat if tool == em.TOOL_ENEMA else em._spray_air_mat
		var end: Vector3 = em._spray_nozzle.to_global(Vector3.FORWARD * mat.get_shader_parameter("length_m"))
		_ok(end.distance_to(h.pos) < 0.00001, "spray")
	em.fire_shock()
	var shock: Dictionary = em._gp().last_shock
	_ok(shock.id == h.sid and is_equal_approx(shock.s, h.s), "shock")
	em._tick_drill(3.1)
	_ok(em.drill_sid == h.sid and is_equal_approx(gs.record(h.sid).extra.perf_s, h.s), "drill")
	em.force_off()


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 40:
		await process_frame
	var em = main.get_node("Player").get_endoscope()
	var gs = main.get_node("Player").get_organs().gut_segments()
	for site in ["anus", "mouth", "vagina"]:
		_route(em, site, gs)
	_tools(em, gs)
	print("wall_aim avg usec=", float(elapsed) / calls, " calls=", calls, " peak=", peak)
	print("v0567_endoscope_aim_hit_check: fails=", fails)
	quit(1 if fails else 0)
