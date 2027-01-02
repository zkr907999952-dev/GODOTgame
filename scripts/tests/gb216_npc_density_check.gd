extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
var fails := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var existed := FileAccess.file_exists(Settings.PATH)
	var backup := FileAccess.get_file_as_bytes(Settings.PATH) if existed else PackedByteArray()
	var cfg := Settings.new()
	for tier in 5:
		var old := ConfigFile.new()
		old.set_value("graphics", "quality_preset", tier)
		old.set_value("npc", "population_cap", [8,16,24,60,24][tier])
		check(old.save(Settings.PATH) == OK, "write legacy config")
		cfg.load_cfg()
		check(cfg.npc_population_cap == [5,8,14,22,24][tier], "legacy cap %d" % tier)
		check(cfg.core_value("npc_spawn_rate") == [.5,.75,1.,1.5,1.][tier], "legacy rate")
		old.set_value("npc", "population_cap", 0)
		old.save(Settings.PATH)
		cfg.load_cfg()
		check(cfg.npc_population_cap == 0, "preserve disabled cap")
	cfg.clock.free()
	cfg.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	await check_runtime()
	if existed:
		var file := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		check(file != null and file.store_buffer(backup), "restore config")
		file.close()
	elif FileAccess.file_exists(Settings.PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("%s: fails=%d" % [get_script().resource_path.get_file().get_basename(), fails])
	quit(int(fails > 0))


func check_runtime() -> void:
	check(ProjectSettings.get_setting("application/config/version_code") == 306, "version code")

	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	var cfg = game.settings
	var sp = game.npc_spawner
	var hud = game._hud
	cfg.set_numeric_input_mode(true)
	for key: String in cfg.QUALITY_VALUES:
		if key.begins_with("npc_density_") or key == "npc_spawn_rate":
			var slider: HSlider = hud._core_controls[key]
			check(slider.get_meta("numeric_setting").key == key and slider.get_node("NumericInputTap").visible, key)
	var cap_found := false
	for slider in hud._core_groups.npc_life.find_children("*", "HSlider", true, false):
		if slider.get_meta("numeric_setting", {}).get("key") == "npc_population_cap":
			cap_found = slider.get_node("NumericInputTap").visible
	check(cap_found, "numeric cap")
	for tier in 4:
		cfg.apply_quality_preset(tier)
		check(sp.population_cap == [5,8,14,22][tier], "live cap")
		check(sp.core_options.get("npc_spawn_rate", 1.) == [.5,.75,1.,1.5][tier], "live rate")
		check(is_equal_approx(sp._density("street"), .8 * [.6,.8,1.,1.2][tier]), "tier density")
	cfg.apply_quality_preset(2)
	cfg.clock.seconds = 3600.
	check(sp._density("beach") < .15 and sp._density("street") < .2, "night")
	cfg.clock.seconds = 19. * 3600.
	check(sp._density("commercial") == 1.3 and sp._density("beach") < .6, "evening")
	cfg.set_core_value(false, "npc_density_time")
	check(sp._density("beach") == 1.5, "constant")
	await game.switch_map("city")
	await physics_frame
	await physics_frame
	for id in [2691,3070,3505,4101,4779,2747,3017,3663]:
		var pos: Vector3 = sp.graph.positions[id]
		check(sp._area(pos, sp.graph.zone_at(pos)) == ("terminal" if id in [2747,3017,3663] else "apron"), "node %d" % id)
	check(sp._density("apron") <= .05 and sp._area_limit("apron") == 1, "apron")
	check(sp._area_limit("terminal") == 5, "terminal")
	cfg.set_core_value(.5, "npc_density_terminal")
	check(sp._area_limit("terminal") == 3, "live multiplier")
	sp.clear_all()
	sp._player.global_position = Vector3(-1000,0,300)
	sp.rng.seed = 216
	for i in 60:
		sp._cooldown = 0
		sp._physics_process(1./60)
	check(sp.agents.size() == 1 and sp.agents[0].category == "worker", "runway staff only")
	cfg.set_core_value(0., "npc_density_apron")
	check(sp.agents.is_empty(), "live removal")
	cfg.set_core_value(1., "npc_density_apron")
	cfg.set_core_value(0., "npc_spawn_rate")
	for i in 30:
		sp._cooldown = 0
		sp._physics_process(1./60)
	check(sp.agents.is_empty(), "rate zero")
	cfg.load_cfg()
	check(cfg.core_value("npc_density_terminal") == .5 and not cfg.core_value("npc_density_time"), "round trip")
	game.free()
