extends SceneTree

var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func measure(main: Node, count: int) -> void:
	for i in 20:
		await process_frame
	for i in 4:
		await physics_frame
	var start := Time.get_ticks_usec()
	for i in 60:
		await process_frame
	var ms := (Time.get_ticks_usec() - start) / 60000.0
	var primitives := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var draws := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	# Dummy renderer counters are zero. Count visible geometry and material passes separately.
	var tris := 0
	var passes := 0
	for mi in main.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if not mesh or not mi.is_visible_in_tree():
			continue
		for i in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(i)
			var idx = arrays[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null and idx.size() else arrays[Mesh.ARRAY_VERTEX].size()) / 3
			var mat: Material = mi.get_active_material(i)
			passes += 1
			while mat and mat.next_pass:
				passes += 1
				mat = mat.next_pass
	print("AFTER clones=%d ms=%.2f visible_tris=%d passes=%d monitor_primitives=%d monitor_draws=%d" % [count, ms, tris, passes, primitives, draws])


func state(rig, awake: bool, label: String) -> void:
	check(rig.clone_sleeping != awake, label + " sleep")
	check(rig.organ_meshes.size() == 16, label + " mesh count")
	for mi in rig.organ_meshes:
		check(mi.visible == awake, label + " " + mi.name)


func run() -> void:
	root.size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 24:
		await process_frame
	for i in 6:
		await physics_frame
	print("BEFORE clones=0 ms=42.7 visible_tris=400375 passes=70 draws=n/a")
	print("BEFORE clones=8 ms=83.1 visible_tris=2160351 passes=286 draws=n/a")
	await measure(main, 0)
	var player = main.get_node("Player")
	for offset in [Vector3(1.4,0,0), Vector3(-1.4,0,0), Vector3(0,0,1.4), Vector3(0,0,-1.4),
			Vector3(2.4,0,1.2), Vector3(-2.4,0,1.2), Vector3(2.4,0,-1.2), Vector3(-2.4,0,-1.2)]:
		main.spawn_clone(player.global_position + offset)
	await measure(main, 8)
	var clones: Array = main.get_clones()
	check(clones.size() == 8, "spawn")
	var c = clones[0]
	var rig = c.organs
	var others := [player.get_organs()]
	var saved: Vector3 = c.global_position
	var eye: Vector3 = root.get_camera_3d().global_position
	check(not c._hair_passes.is_empty() and not c._shadow_modes.is_empty(), "LOD resources")
	for distance in [6.0, 5.5, 4.5, 4.0]:
		c.global_position = eye + Vector3.RIGHT * distance - Vector3.UP
		c._update_lod()
		check(c._far == (distance >= 5.5), "shadow hysteresis")
		check(c._simple_hair == (distance >= 4.5), "hair hysteresis")
		for mat in c._hair_passes:
			check((mat.next_pass == null) == c._simple_hair, "hair pass")
		for mi in c._shadow_modes:
			check((mi.cast_shadow == 0) == c._far, "shadow mode")
	c.global_position = saved
	c._offscreen = true
	c._update_lod()
	check(c.loco.pose_paused, "offscreen pause")
	c._offscreen = false
	c._update_lod()
	check(not c.loco.pose_paused, "onscreen resume")
	for clone in clones:
		state(clone.organs, false, "idle")
		check(clone.organs.last_step_usec == 0, "idle step")
		if clone != c:
			others.append(clone.organs)
	# Simulate two physics ticks per render after the fixed-60 timing sample.
	var hz := Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = 120
	for i in 3:
		await process_frame
	check(is_equal_approx(c.loco._pose_delta, 1.0 / 120), "second physics tick carried to next pose")
	Engine.physics_ticks_per_second = hz
	# Check just after the first restored tick. An uncapped render can
	# include a second tick that queues fresh time for the next pose.
	await physics_frame
	await physics_frame
	check(is_zero_approx(c.loco._pose_delta), "carried time consumed")
	await process_frame
	rig.set_xray_enabled(true)
	state(rig, true, "xray")
	rig.set_xray_enabled(false)
	state(rig, false, "xray exit")
	check(c.surgery.enter_surgery_standing(), "enter surgery")
	state(rig, true, "surgery")
	c.surgery.exit_surgery()
	state(rig, false, "surgery exit")
	var sys = main.companion_system
	sys.set_companion(c, true)
	check(sys.begin_interaction(c, "hug"), "begin pair")
	state(rig, true, "pair")
	sys.end_interaction(c)
	state(rig, false, "pair exit")
	rig.set_belly_source("uterus", 2500.0)
	var point: Vector3 = rig.navel_world()
	check(rig.add_skin_bullet_mark(point, Vector3.ZERO, point, 0.01, false, false), "wound")
	for i in 4:
		await process_frame
	check(rig.belly_ratio > 0 and rig.skin_bullet_mark_count() == 1, "local inflation and wound")
	check(rig._skin_mats[0].get_shader_parameter("belly_b").w > 0, "local inflation uniform")
	for other in others:
		var belly = other._skin_mats[0].get_shader_parameter("belly_b")
		check(belly == null or belly.w == 0, "isolated inflation uniform")
		check(other.belly_ratio == 0 and other.belly_volume_ml() == 0 and other.skin_bullet_mark_count() == 0, "isolated state")
		for mat in rig._skin_mats + rig._organ_mats:
			check(mat not in other._skin_mats and mat not in other._organ_mats, "isolated material")
		for mi in rig.skin_meshes:
			for peer in other.skin_meshes:
				check(mi.mesh != peer.mesh, "isolated mask")
	print("v0633_clone_perf_isolation_check: fails=", fails)
	quit(int(fails > 0))
