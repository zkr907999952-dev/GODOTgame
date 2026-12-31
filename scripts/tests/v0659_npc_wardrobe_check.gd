extends "res://scripts/tests/v0658_npc_crowd_recruit_check.gd"

const WardrobePanel = preload("res://scripts/ui/npc_wardrobe.gd")


func run() -> void:
	gun.free()
	var settings := preload("res://scripts/game_settings.gd").new()
	var cfg := ConfigFile.new()
	cfg.set_value("core", "npc_drops", false)
	cfg.set_value("core", "npc_undress_step_time", 2.5)
	settings._load_core(cfg)
	check(not settings.core_value("npc_drops") and settings.core_value("npc_undress_step_time") == 2.5, "persisted options")
	check(settings.core_value("npc_drop_lifetime") == 10. and settings.core_value("npc_drop_max") == 12, "drop defaults")
	settings.clock.free()
	settings.free()
	root.add_child(hero)
	root.add_child(sp)
	sp.setup(hero)
	sp.set_physics_process(false)
	sp.graph.load_graph()
	sp.graph._boxes.clear()
	sp.rng.seed = 659
	box(Vector3(0,-.1,0),Vector3(40,.2,40))
	var cam := Camera3D.new()
	hero.add_child(cam)
	cam.position.y = 1.5
	var a := spawn(Vector3(0,0,-2))
	a.recruited = true
	var host := Host.new()
	host.npc_spawner = sp
	root.add_child(host)
	var hud := ContextHud.new()
	host.add_child(hud)
	for key in ["_panel_settings", "_panel_interact", "_panel_camera", "_panel_map", "_panel_weapon"]:
		var sheet := PanelContainer.new()
		hud.add_child(sheet)
		hud.set(key, sheet)
	var panel := WardrobePanel.new()
	hud._wardrobe = panel
	hud.add_child(panel)
	hud.style_menu_scroll(panel.scroll)
	panel.closed.connect(hud.close_panels)
	panel.size = Vector2(560,500)
	await physics_frame
	sp.social.tick(.1)
	check(hud.press("换装") and hud.is_panel_open() and hud.gui_consumes_scroll(Vector2(30,30)), "open and block gameplay")

	await process_frame
	await process_frame
	check(panel.library.size() == 131 and panel.tabs.get_child_count() == 8, "female tabs")
	check(panel.grid.get_child(0).icon != null, "lazy preview")
	var catalog := a.factory.catalog
	for id in panel.library:
		check(ResourceLoader.exists(panel.library[id].thumb) and ResourceLoader.exists(catalog.parts[id].path), id)

	check(not catalog.parts.has("female:Vest"), "no missing vest")
	var rig := a.character.get_node("Skeleton3D")
	var identity := a.pedestrian_name
	for id in ["female:Choker", "female:Chain", "female:Bangle", "female:Stilettos", "female:Gown"]:
		if id not in a.appearance.parts:
			check(a.edit_outfit(id,true), id)
	check(a.appearance.shape_weights.Heel == 1 and a.character.position.y >= 0, "heels")
	check(not a.edit_outfit("female:Gown",true), "no duplicate build")
	check(a.edit_outfit("female:Chain",false) and "female:Choker" in a.appearance.parts, "individual accessory")
	check(a.edit_outfit("female:Bandeau",true) and "female:Gown" not in a.appearance.parts, "swim top replaces dress")
	check(a.edit_outfit("female:Mini",true), "bottom")
	for id in a.appearance.parts:
		if catalog.parts[id].slot == "hair":
			check(not a.edit_outfit(id,false), "hair locked")
	check(a.character.get_node("Skeleton3D") == rig and a.pedestrian_name == identity, "same rig and identity")
	panel._tab("下装")
	panel._select("female:Mini")
	panel._palette()
	panel.actions.get_child(0).pressed.emit()
	check(a.appearance.colors.has("female:Mini"), "color")
	var duplicate := a.factory.build_character(a.appearance)
	var mini := _part(rig, "female:Mini")
	var white := mini.get_active_material(0)
	check(white == _part(duplicate.get_node("Skeleton3D"), "female:Mini").get_active_material(0), "shared tint")
	a.color_item("female:Mini", Color.RED)
	check(mini.get_active_material(0) != white and _part(duplicate.get_node("Skeleton3D"), "female:Mini").get_active_material(0) == white, "local tint")
	duplicate.free()
	a.color_item("female:Mini", null)
	check(a.appearance.colors.is_empty(), "original")
	panel.closed.emit()
	check(not hud.is_panel_open() and not panel.visible, "close")
	a.recruited = false
	a.update_lod(10000.)
	check(a.lod == Agent.LOD.NEAR, "customized after dismissal")
	sp.core_options.merge({"npc_recruit":false, "npc_force_recruit":false, "npc_companion_max":0,
			"npc_drop_max":1, "npc_undress_step_time":.3}, true)
	a.surrender(hero.position)
	sp.social.tick(.1)
	check(sp.social.candidate == a and not sp.social.can_recruit(a), "independent surrender target")
	var before: int = a.appearance.parts.size()
	check(not hud.press("强制招募") and hud.press("脱下衣物"), "surrender button only")
	a._react(5.)
	a.advance_animation(.15)
	check(a.undressing() and a.appearance.parts.size() == before, "timed removal")
	a.advance_animation(.16)
	check(a.state == Agent.State.SURRENDER and not a.recruited and a.appearance.parts.size() == before-1, "one piece")
	a.recruited = true
	a.state = Agent.State.FOLLOW
	a.start_undress(false)
	for step in 8:
		a.advance_animation(.31)
	check(not a.undressing() and a.appearance.masks.is_empty() and a.appearance.shape_weights.Heel == 0, "restore body")
	check("female:Choker" in a.appearance.parts and "female:Bangle" in a.appearance.parts, "retain accessories")
	var drops := get_nodes_in_group("npc_clothing_drops")
	check(drops.size() == 1, "drop cap")
	if drops.size():
		var drop: Node3D = drops.front()
		var piece: MeshInstance3D = drop.get_child(0)
		var bounds := piece.global_transform * piece.get_aabb()
		check(not piece.skin and absf(bounds.position.y - .01) < .005 and bounds.size.y < .08, "flat on ground")
		drop._process(10.1)
		check(drop.is_queued_for_deletion(), "expire")
	var m := sp._acquire()
	var desc := m.factory.build_appearance(659,"male","tourist",{})
	m.activate(sp.graph,sp.rng,Vector3.RIGHT,0,"male","tourist",desc,true)
	sp.agents.append(m)
	m.recruited = true
	for id in desc.parts:
		if catalog.parts[id].slot == "bottom":
			check(m.edit_outfit(id,false) and "male:Genitals" in m.appearance.parts, "male uncovered")
			check(m.edit_outfit(id,true) and "male:Genitals" not in m.appearance.parts, "male covered")
	m.start_undress(false)
	m.set_active(false)
	check(not m.undressing(), "deactivation cancels")
	m.set_active(true)
	m.start_undress(false)
	m.apply_damage(200.,{})
	check(not m.undressing(), "damage cancels")
	sp.clear_all()
	print("v0659_npc_wardrobe_check: fails=", fails)
	quit(int(fails > 0))


func _part(rig: Node, id: String) -> MeshInstance3D:
	for mesh in rig.get_children():
		if mesh.get_meta("part", "") == id:
			return mesh
	return null
