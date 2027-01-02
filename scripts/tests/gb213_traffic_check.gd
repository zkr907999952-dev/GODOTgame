extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const Traffic = preload("res://scripts/traffic/city_traffic_system.gd")
var fails := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL ", label)
		fails += 1


func settings() -> void:
	var cfg := Settings.new()
	var expected := {"traffic_cap":[14,26,40,56], "traffic_local_density":[.45,.55,.65,.75],
			"traffic_far_count":[40,100,180,300]}
	for key in expected:
		check(cfg.core_value(key) == expected[key][2], "fresh " + key)
	for tier in 4:
		var old := ConfigFile.new()
		old.set_value("graphics", "quality_preset", tier)
		for key in expected:
			old.set_value("core", key, Settings.LEGACY_TRAFFIC[key][tier])
			check(Settings.QUALITY_VALUES[key][tier] == expected[key][tier], "preset " + key)
		old.save(Settings.PATH)
		cfg.load_cfg()
		for key in expected:
			check(cfg.core_value(key) == expected[key][tier], "migration " + key)
	var custom := ConfigFile.new()
	custom.set_value("graphics", "quality_preset", 4)
	custom.set_value("core", "traffic_cap", 51.)
	custom.set_value("core", "traffic_far_count", 360.)
	custom.set_value("core", "traffic_local_density", .7)
	custom.save(Settings.PATH)
	cfg.load_cfg()
	check(cfg.core_value("traffic_cap") == 51. and cfg.core_value("traffic_far_count") == 180.
			and is_equal_approx(cfg.core_value("traffic_local_density"), .7), "mixed save")
	cfg.set_numeric_input_mode(true)
	cfg.set_core_value(false, "traffic_npc_drivers")
	cfg.set_core_value(false, "traffic_wheel_rotation")
	for key in expected:
		cfg.set_core_value(Settings.LEGACY_TRAFFIC[key][2], key)
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode and not saved.core_value("traffic_npc_drivers")
			and not saved.core_value("traffic_wheel_rotation"), "toggles")
	for key in expected:
		check(is_equal_approx(saved.core_value(key), Settings.LEGACY_TRAFFIC[key][2]), "restore " + key)
	cfg.clock.free()
	saved.clock.free()
	cfg.free()
	saved.free()


func visuals() -> void:
	var t := Traffic.new()
	var v := t.visuals
	t.add_child(v)
	t.add_child(t.lights)
	t.add_child(t.sounds)
	v.build(8, 4, Traffic.Visuals.Driver.Factory.new())
	t._cfg = {"mid":120., "npc_drivers":true, "wheel_rotation":true}
	var car := Traffic.Car.new()
	car.barrier = StaticBody3D.new() # Skip unrelated light system.
	car.half = 2.
	car.speed = 6.
	car.interval = .1
	car.pose.basis = Basis(Vector3.UP, .05)
	car.roll(.1)
	check(is_equal_approx(car.wheel_travel, .6) and car.steer > 0. and car.steer <= .6, "speed/yaw")
	for batch in v._seated:
		var mesh := batch.mesh.mesh
		print(mesh.resource_name, " seated ", mesh.get_aabb())
		for eye: Vector3 in Traffic.Visuals.EYES.values():
			check(eye.y + mesh.get_aabb().position.y > .1, "feet above ground")
		check(mesh is ArrayMesh and mesh.get_aabb().size.y < 1.45 and mesh.get_aabb().size.z > .55
				and mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES] == null, "seated static NPC")
	for node in v.get_children():
		check(node is MultiMeshInstance3D and node.layers == 1 and not node.cast_shadow, "exterior only")
	var meshes := v._batches.map(func(b): return b.mesh.mesh)
	for i in v.models.size():
		car.model = i
		check(v._wheels[i].size() == 4, "wheel groups")
		for distance in [10.,90.,150.]:
			car.distance_sq = distance * distance
			t._submit(car, true)
			v.flush()
			var far: bool = distance > 120.
			check(v.driver_count() == 1 and v._drivers[0][0].mesh.visible_instance_count == int(far), "driver LOD")
			check(v._fixed_wheels[i].mesh.visible_instance_count == int(far), "static wheel group")
			for wheel in v._wheels[i]:
				check(wheel.batch.mesh.visible_instance_count == int(not far), "wheel instance")
				var spin: Basis = wheel.pose(.6, 0.).basis
				check(wheel.center.y > .1 and spin.is_equal_approx(Basis(Vector3.RIGHT, -.6 / wheel.center.y)), "spin")
				check(spin.is_equal_approx(wheel.pose(.6, car.steer).basis) == (wheel.center.z > 0.), "steer front")
	check(meshes == v._batches.map(func(b): return b.mesh.mesh), "mesh reuse")
	car.barrier.free()
	t.free()


func _initialize() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".gb213.%d" % OS.get_process_id()
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "backup")
	else:
		settings()
		DirAccess.remove_absolute(path)
		if existed:
			check(DirAccess.rename_absolute(backup, path) == OK, "restore settings")
	visuals()
	print("gb213_traffic_check: fails=", fails)
	quit(int(fails > 0))
