extends "res://scripts/tests/v0405_check.gd"
const Rope := preload("res://scripts/surgery/gut_rope.gd")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	if await _enter_bed():
		s = player.call("get_surgery")
		s.call("enter_surgery")
		await _frames(4)
		await _open_wound()
		_organ_rig().call("set_xray_enabled", true)
		_organ_rig().call("set_gut_route_enabled", true)
		await _frames(3)
		await _exercise()
	PerfMetrics.set_enabled(false)
	_check_profile_change()
	print("v0569_gut_rope_zero_rebuild_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _exercise() -> void:
	s.call("set_forceps_mode", "pull")
	if not _begin_cavity_gut(_hole_center() + Vector3.UP * 0.3, Vector3.DOWN):
		_ok(false, "forceps clamp")
		return
	await _frames(2)
	var r: Rope = s.call("gut_ropes")[0]
	var tip := r.hold_pos
	var initial := r.point_count()
	var am := r.mesh
	PerfMetrics.set_enabled(true)
	PerfMetrics.reset()
	var span := Vector2.ZERO
	for i in 24:
		s.call("debug_forceps_drag_to", tip + Vector3(0.12, 0.16, 0.02) * ((i + 1.0) / 24))
		span = Vector2(r.along_a, r.along_b)
		await process_frame
	_ok(r.point_count() > initial and r.mesh == am, "feeding grows the active prefix")
	_measure("pull")
	s.call("debug_forceps_end")
	_check_tubes(r, span)
	var origin := r.points()[r.point_count() / 2] + Vector3.UP * 0.2
	var hit := r.hang_pick(origin, Vector3.DOWN)
	_ok(not hit.is_empty() and r.hang_grab(hit, origin, Vector3.DOWN), "HangGrab picks exposed gut")
	var length := r.fed_len
	for i in 6:
		r.hang_drag(r.hold_pos + Vector3.RIGHT * 0.003)
		await process_frame
	_ok(r.fed_len == length and r.hold_index > 0, "drag without extra feed")
	r.hang_release()
	_measure("drag")

	# A second simultaneous loop needs its own pair of surfaces once.
	if not s.call("debug_begin_si_along", 0.82, 0.24):
		_ok(false, "second extraction")
		return
	await _frames(3)
	var other: Rope = s.call("gut_ropes")[1]
	_ok(other.mesh != am, "independent meshes")
	PerfMetrics.reset()
	other.fed_len = 0.45
	var old := r.point_count()
	r.start_retract(0.4)
	await _frames(11)
	# SurgerySystem syncs the next along span after step(), including during shrink.
	span = Vector2(r.along_a, r.along_b)
	var second_span := Vector2(other.along_a, other.along_b)
	await process_frame
	_ok(r.point_count() < old and r.mesh == am, "shrink in place")
	_check_tubes(r, span)
	_check_tubes(other, second_span)
	await _frames(18)
	_ok(s.call("gut_pull_count") == 1 and not is_instance_valid(r), "retraction removes one loop")
	var other_am := other.mesh
	_ok(s.call("restore_extracted_organs") and s.call("gut_pull_count") == 0, "full reset")
	await _frames(2)
	_ok(s.call("debug_begin_si_along", 0.41, 0.11), "extract after reset")
	await _frames(4)
	var fresh: Rope = s.call("gut_ropes")[0]
	_ok(fresh.mesh == other_am and fresh.hold_index == -1 and not fresh.retracting, "reuse mesh with fresh physics")
	_check_tubes(fresh, Vector2(fresh.along_a, fresh.along_b))
	_measure("multi_retract_reset_reextract")


func _measure(phase: String) -> void:
	var data := PerfMetrics.snapshot()
	print("GUT_ROPE ", phase, " ", data.mesh.gut_rope, " ", data.timings.gut_rope)
	_ok(data.mesh.gut_rope == {"rebuilds": 0, "new_meshes": 0, "clears": 0, "surface_adds": 0} and data.timings.gut_rope.calls > 0, phase)
	PerfMetrics.reset()


func _check_tubes(r: Rope, span: Vector2) -> void:
	if not r.route_show or not r._route or not r._route_mi.visible:
		_ok(false, "route visible")
		return
	var pts := r.points()
	var n := pts.size()
	var total := 0.0
	for i in range(1, n):
		total += pts[i].distance_to(pts[i - 1])
	for route in [false, true]:
		var surface := r._route if route else r._tube
		var width := Rope.ROUTE_SIDES if route else Rope.SIDES + 1
		var sides := Rope.ROUTE_SIDES if route else Rope.SIDES
		_ok(surface.am.get_surface_count() == 1 and surface.rings == r.max_pts, "single fixed surface")
		var a := _gut_surface_arrays(surface)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		_ok(v.size() == r.max_pts * width and a[Mesh.ARRAY_INDEX].size() == (r.max_pts - 1) * sides * 6, "capacity and indices")
		var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var winding := true
		for segment in r.max_pts - 1:
			for k in sides:
				var j := segment * width + k
				var next := segment * width + (k + 1) % width
				var offset := (segment * sides + k) * 6
				var expected := [j, j + width, next, next, j + width, next + width] if route else [j, j + width, j + width + 1, j, j + width + 1, j + 1]
				for q in 6:
					winding = winding and indices[offset + q] == expected[q]
		_ok(winding, "original winding and seam connectivity")
		var valid := true
		var distance := 0.0
		var prev := Vector3.ZERO
		for i in n:
			if i:
				distance += pts[i].distance_to(pts[i - 1])
			var t := pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]
			t = t.normalized() if t.length_squared() >= 1e-12 else Vector3.UP
			if prev == Vector3.ZERO:
				prev = Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT
			prev = prev.slide(t)
			prev = (t.cross(Vector3.RIGHT) if prev.length_squared() < 1e-10 else prev).normalized()
			var rad := r.radius * (0.94 + 0.06 * minf(1, 4 * sin(PI * i / (n - 1))))
			var edge := mini(i, n - 1 - i)
			# 上一帧登记的 along 决定本帧两端截面，独立从体内路线取静息半径。
			if span.x >= 0 and r.profile_id == "small" and edge < r.k_in:
				var endpoint := span.x if i < r.k_in else span.y
				var seam: float = _organ_rig().gut_route().sample_along("small_intestine", endpoint, false).radius
				rad = lerpf(seam / 1.25, rad, float(edge) / r.k_in)
			var flat := 0.0
			if not route and n >= 2 * r.k_in + 1:
				flat = 0.15 * smoothstep(0, r.k_in, edge) * smoothstep(4, 0, edge - r.k_in)
			var radius := Rope.ROUTE_R if route else rad * (1.25 if r.uses_organ_material() else 1.0)
			var along := lerpf(span.x, span.y, distance / total) if span.x >= 0 and span.y >= 0 else distance / Rope.ALONG_UNIT
			for k in width:
				var j := i * width + k
				var d := prev.rotated(t, TAU * k / sides)
				var major := d - prev * d.dot(prev)
				var minor := d - major
				d = minor * (1 - flat) + major * (1 + flat)
				var normal := (minor / (1 - flat) + major / (1 + flat)).normalized()
				valid = valid and v[j].distance_to(pts[i] + d * radius) < 2e-6 and surface.am.custom_aabb.has_point(v[j])
				var col: Color = a[Mesh.ARRAY_COLOR][j]
				var expected := r.route_color if route else Color.YELLOW
				for channel in 4:
					valid = valid and absf(col[channel] - expected[channel]) <= 0.004
				if route:
					continue
				var c: PackedFloat32Array = a[Mesh.ARRAY_CUSTOM0]
				var tan: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
				var b := j * 4
				valid = valid and a[Mesh.ARRAY_NORMAL][j].distance_to(normal) < 0.00015
				valid = valid and Vector3(tan[b], tan[b+1], tan[b+2]).distance_to(t) < 0.00025 and tan[b+3] == 1
				valid = valid and a[Mesh.ARRAY_TEX_UV][j].distance_to(Vector2(distance / (TAU * r.radius), float(k) / sides)) < 0.00001
				valid = valid and absf(c[b] - along) < 0.00001 and Vector3(c[b+1], c[b+2], c[b+3]).distance_to(d * rad * 2) < 1e-6
		_ok(valid, "active rings, endpoints, seam, attributes and bounds (route=%s)" % route)
		var tail := true
		for j in range(n * width, v.size()):
			tail = tail and v[j] == v[j - width]
			if not route:
				for channel in 4:
					tail = tail and a[Mesh.ARRAY_CUSTOM0][4*j + channel] == a[Mesh.ARRAY_CUSTOM0][4*(j-width) + channel]
		_ok(tail, "tail triangles collapse even with shader displacement")


func _check_profile_change() -> void:
	var r := Rope.new()
	root.add_child(r)
	r.route_show = true
	r._p = PackedVector3Array([Vector3.ZERO, Vector3.UP])
	r._build_mesh()
	var small := r.mesh
	r.apply_profile({"profile": "colon", "max_pts": 28, "radius": 0.0148})
	r._p.resize(r.max_pts)
	for i in r.max_pts:
		r._p[i] = Vector3(3.0, i * 0.028, 0.0)
	r._build_mesh()
	_ok(r.mesh != small and r._tube.rings == 28, "capacity change selects colon buffers")
	_check_tubes(r, Vector2(-1, -1))
	var colon := r.mesh as ArrayMesh
	var line := r._route_mi.mesh
	r._p.resize(1)
	r._build_mesh()
	_ok(r.mesh == null and not r._route_mi.visible, "one point renders nothing")
	r._p = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT * 0.03])
	r.route_show = false
	r._build_mesh()
	_ok(r.mesh == colon and not colon.custom_aabb.has_point(Vector3(3, 0, 0)), "reuse surface with tight current bounds")
	r.route_show = true
	r.route_color = Color(0.37, 0.6, 0.85)
	r._build_mesh()
	_ok(r._route_mi.mesh == line, "route toggling retains the surface")
	_check_tubes(r, Vector2(-1, -1))
	r.free()
