extends "res://scripts/tests/v0405_check.gd"
## GB-91: sample four steady-state workloads with the runtime tracker.

const SAMPLE_FRAMES := 24


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_ok(not PerfMetrics.is_enabled(), "performance tracking starts disabled")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")

	PerfMetrics.set_enabled(true)
	PerfMetrics.reset()
	await _frames(SAMPLE_FRAMES)
	var single := _baseline("single_idle")
	_ok(single.characters.active == 1 and single.characters.visible == 1, "one visible character at idle")
	for key in ["organ_rig", "soft_loco", "soft_secondary"]:
		_check_timing(single, key)

	main.call("spawn_clone")
	await _frames(12)
	PerfMetrics.reset()
	await _frames(SAMPLE_FRAMES)
	var pair := _baseline("clone_idle")
	_ok(pair.characters.active == 2 and pair.characters.visible == 2, "player and clone both visible")
	_ok(pair.timings.organ_rig.calls > single.timings.organ_rig.calls, "organ timings include the clone")
	var clone: Node3D = main.call("get_clones")[0]
	clone.hide()
	_ok(PerfMetrics.snapshot().characters.visible == 1, "a hidden clone stays active but does not count as visible")
	main.call("clear_clones")
	await _frames(2)

	var scope: Node = player.call("get_endoscope")
	if _ok_phase(bool(scope.call("enter", "anus")), "open the anus probe"):
		var path = scope.get("path")
		scope.call("set_depth_now", path.entry_s + 0.04)
		PerfMetrics.reset()
		await _frames(SAMPLE_FRAMES)
		var probe := _baseline("endoscope_active")
		_ok(float(scope.call("depth_in_body")) > 0.0, "probe advanced inside the entry")
		_ok(probe.viewport_refreshes.endoscope_mode == SAMPLE_FRAMES, "active probe requests one refresh per frame")
		_check_timing(probe, "endoscope")
		scope.call("force_off")
		await _check_surgery()

	var last := PerfMetrics.snapshot()
	PerfMetrics.set_enabled(false)
	await _frames(4)
	_ok(PerfMetrics.snapshot() == last, "disabled tracking leaves the snapshot unchanged")
	PerfMetrics.reset()
	var empty := PerfMetrics.snapshot()
	for key in empty.timings:
		_ok(empty.timings[key] == {"usec": 0, "calls": 0, "frames": 0}, "reset clears " + key + " timings")
	for key in empty.mesh:
		_ok(empty.mesh[key] == {"rebuilds": 0, "new_meshes": 0, "clears": 0, "surface_adds": 0}, "reset clears " + key + " mesh counters")
	_ok(empty.viewport_refreshes == {"endoscope_mode": 0, "cross_section_view": 0}, "reset clears viewport refreshes")
	_ok(empty.characters == {"active": 0, "visible": 0}, "reset clears the frozen character sample")
	_ok(single.timings.organ_rig.calls > 0, "snapshots remain independent after reset")
	_ok(not PerfMetrics.is_enabled(), "reset preserves the disabled state")
	print("v0565_perf_baseline_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_surgery() -> void:
	if not await _enter_bed():
		return
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	await _open_wound()
	s.call("set_forceps_mode", "pull")
	var center := _hole_center()
	PerfMetrics.reset()
	if not _ok_phase(_begin_cavity_gut(center + Vector3.UP * 0.3, Vector3.DOWN), "clamp gut through the open wound"):
		return
	var rope: Node = s.call("gut_ropes")[0]
	await process_frame
	PerfMetrics.reset()
	var initial_tip: Vector3 = rope.get("hold_pos")
	var initial_length: float = rope.get("fed_len")
	for i in SAMPLE_FRAMES:
		s.call("debug_forceps_drag_to", initial_tip + Vector3(0.12, 0.16, 0.02) * (float(i + 1) / SAMPLE_FRAMES))
		await process_frame
	var pulled := _baseline("surgery_gut_pull")
	_ok(float(rope.get("fed_len")) > initial_length + 0.01, "forceps feed more gut outside the wound")
	_ok(pulled.mesh.gut_rope == {"rebuilds": 0, "clears": 0, "surface_adds": 0, "new_meshes": 0}, "gut pulling reuses both surfaces")
	_check_timing(pulled, "surgery")
	_check_timing(pulled, "gut_rope")


func _baseline(scenario: String) -> Dictionary:
	var data := PerfMetrics.snapshot()
	print("PERF_BASELINE ", scenario, ": ", JSON.stringify(data))
	return data


func _check_timing(data: Dictionary, key: String) -> void:
	var timing: Dictionary = data.timings[key]
	_ok(timing.usec > 0 and timing.frames > 0 and timing.calls >= timing.frames, "valid timing for " + key)


func _ok_phase(condition: bool, message: String) -> bool:
	_ok(condition, message)
	return condition
