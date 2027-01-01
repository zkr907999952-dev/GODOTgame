extends SceneTree

const Graph = preload("res://scripts/traffic/road_graph.gd")
const Settings = preload("res://scripts/game_settings.gd")
const HUD = preload("res://scripts/hud.gd")
const Editor = preload("res://scripts/traffic/lane_editor.gd")
const LOCAL := "user://gb202_test_edits.json"
const EXPORT := "user://gb202_test_export.json"
var fails := 0


class Harness extends Node:
	var map_view := preload("res://scripts/map_view.gd").new()
	var settings := Settings.new()
	var _city := Node3D.new()
	var _player := Node3D.new()


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails <= 15:
			push_error("FAIL " + label)


func continuity(g: Graph) -> void:
	var total := 0
	for lane in g.lanes:
		for target in lane.next:
			total += 1
			var c: Dictionary = g.connectors[Vector2i(lane.id, target)]
			check(lane.junction == g.lanes[target].start and c.junction == lane.junction, "junction")
			check(c.points[0] == lane.points[-1] and c.points[-1] == g.lanes[target].points[0], "endpoints")
			check(not lane.closed and not g.lanes[target].closed, "no closed connections")
	check(total == g.connectors.size(), "all connectors indexed")


func geometry(g: Graph) -> void:
	var ped := preload("res://scripts/npc/sidewalk_graph.gd").new()
	check(ped.load_graph(), "pedestrian reference")
	print("traffic ", g.stats)
	check(g.lanes.size() == g.stats.lanes and g.junctions.size() == g.stats.junctions
		and g.connectors.size() == g.stats.connectors and g.stats.main_component > 260, "graph coverage")
	check(g.spawn_points.size() > 100 and g.signals.size() > 0, "spawn and signals")
	for s in g.signals.values():
		check(not s.protected_left.enabled and s.protected_left.connectors.is_empty(), "protected left reserved")
	continuity(g)
	for l in g.lanes + g.connectors.values():
		for p in l.points:
			# Pedestrian forbidden boxes are planar. The high deck passes above them.
			check(p.y > 5 or not ped.is_forbidden(p), "blocked ground %s" % p)
			check(not str(ped.zone_at(p).get("id", "")).begins_with("beach"), "sand %s" % p)
	var seen := {}
	var missed := []
	for w in g.crosswalks:
		check(ped.is_crossing(w.edge[0], w.edge[1]) and not seen.has(str(w.edge)), "pedestrian edge")
		seen[str(w.edge)] = true
		check(w.stops.size() == w.lanes.size() and w.polygon.size() == 4, "crosswalk region")
		if w.lanes.is_empty():
			missed.append(w.edge)
		for p in w.stops:
			check(absf(p[1] - w.y) < 1., "same-level crossing")
	print("crosswalks matched=", seen.size() - missed.size(), " unmatched=", missed)
	check(seen.size() == ped.crossing_count() and seen.size() == 130 and missed.size() == g.stats.unmatched
		and 130 - missed.size() == g.stats.matched and missed.size() <= 2, "crosswalk accounting")
	# Little Havana, eastbound then south. Check physical side against opposing lanes.
	check(g.lanes[26].points[0].z > g.lanes[28].points[-1].z and g.lanes[26].right == 27
		and g.lanes[27].points[0].z > g.lanes[26].points[0].z and g.lanes[27].left == 26, "right-hand east")
	check(g.lanes[38].points[0].x < g.lanes[39].points[-1].x, "right-hand south")
	check(g.route(26, 78) == [26, 38, 78], "main junction to side street")
	var bridge := g.route(106, 88)
	check(bridge == [106, 10, 279, 88], "bridge across north span and down west ramp")
	var path := g.route_points(bridge)
	check(path.size() > 350, "full geometry")
	for i in range(1, path.size()):
		check(path[i-1].distance_to(path[i]) < 4.2 and absf(path[i].y-path[i-1].y) < .95, "continuous slope")
	var at := Vector3(-899, .1, -215.25)
	check(g.nearby(at, 1) == [62] and g.nearby(at + Vector3.UP * 7.7, 1) == [279], "street below deck")
	check(g.route(20, 71) == [20, 62, 71] and not 62 in g.lanes[279].next, "underpass via ramps")
	check(g.nearby(Vector3(400, 0, 200), 10).is_empty() and g.route(-1, 28).is_empty(), "no off-road route")


func edits(g: Graph) -> void:
	check(not g.correct(279, "connect", true, 62), "reject vertical shortcut")
	check(g.correct(26, "closed") and g.route(26, 78).is_empty() and g.undo(), "close undo")
	check(g.correct(26, "one_way") and g.lanes[28].closed and g.lanes[29].closed
		and not g.lanes[27].closed and g.undo(), "one-way opposite side")
	var start: Vector3 = g.lanes[26].points[0]
	check(g.correct(26, "reverse") and g.lanes[26].points[-1] == start
		and not g.lanes[26].next.is_empty(), "reverse and rejoin")
	continuity(g)
	check(g.undo() and g.lanes[26].points[0] == start and g.lanes[26].right == 27, "reverse undo")
	check(g.correct(26, "connect", false, 38) and not 38 in g.lanes[26].next, "disconnect")
	check(g.correct(26, "connect", true, 38) and 38 in g.lanes[26].next, "restore")
	check(g.correct(26, "connect", true, 35) and 35 in g.lanes[26].next, "add checked alternative")
	check(g.correct(26, "stop") and not g.signals.has(7) and g.junctions[7].control == "stop", "stop")
	check(g.correct(26, "signal") and not g.signals[7].protected_left.enabled, "signal")
	check(g.correct(26, "speed", 12.5) and g.export_overrides(EXPORT), "speed and export")
	var saved := Graph.new()
	check(saved.load_graph(LOCAL, "") and saved.lanes[26].speed == 12.5 and saved.undo()
		and saved.lanes[26].speed != 12.5, "reload and undo")
	check(saved.load_graph(LOCAL, EXPORT) and saved.lanes[26].speed == 12.5
		and saved._edits.is_empty() and 35 in saved.lanes[26].next, "merged exactly once")
	var data := Graph._read(EXPORT)
	data.edits[-1].lane.pos[0] += 5
	check(saved._write(EXPORT, data.edits) and saved.load_graph("", EXPORT)
		and saved.unmatched.size() == 1 and saved.lanes[26].speed != 12.5, "stale anchor warned and skipped")


func settings_and_editor() -> void:
	var path := ProjectSettings.globalize_path(Settings.PATH)
	var backup := path + ".traffic-check"
	var existed := FileAccess.file_exists(path)
	if FileAccess.file_exists(backup) or (existed and DirAccess.rename_absolute(path, backup) != OK):
		check(false, "isolate settings")
		return
	var game := Harness.new()
	root.add_child(game)
	var cfg := game.settings
	cfg.name = "GameSettings"
	for node in [cfg, game.map_view, game._city, game._player]:
		game.add_child(node)
	var hud := HUD.new()
	game.add_child(hud)
	var other := VBoxContainer.new()
	hud.add_child(other)
	for def in Settings.CORE_SETTINGS.values():
		if not hud._core_groups.has(def[0]):
			hud._core_groups[def[0]] = other
	hud._build_core_controls(cfg)
	hud._panel_settings.show()
	hud._core_groups.traffic.show()
	hud._build_menu_preferences(cfg)
	var editor := Editor.new()
	editor.setup(game, hud)
	check(not editor.visible and not editor.is_processing() and editor.graph.lanes.is_empty(), "default off")
	cfg.set_numeric_input_mode(true)
	var values := {"traffic_radius": 94., "traffic_speed": 45.}
	for key in values:
		var slider: HSlider = hud._core_controls[key]
		check(slider.get_meta("numeric_setting").key == key and cfg.CORE_SETTINGS[key][0] == "traffic", key)
		var tap := slider.get_node("NumericInputTap")
		tap._open.call()
		if hud.numeric_input._dialog and hud.numeric_input._dialog.visible:
			hud.numeric_input._edit.text = str(values[key])
			hud.numeric_input._confirm()
		check(is_equal_approx(cfg.core_value(key), values[key]), "exact input " + key)
	for key in ["traffic_debug", "traffic_edit"]:
		check(not cfg.core_value(key), key + " default")
		cfg.set_core_value(true, key)
	hud._panel_settings.hide()
	var saved := Settings.new()
	saved.load_cfg()
	check(saved.numeric_input_mode and saved.core_value("traffic_debug") and saved.core_value("traffic_edit")
		and saved.core_value("traffic_radius") == 94 and saved.core_value("traffic_speed") == 45, "settings roundtrip")
	saved.clock.free()
	saved.free()
	DirAccess.remove_absolute(LOCAL)
	check(editor.graph.load_graph(LOCAL, ""), "isolated editor graph")
	var center: Vector3 = editor.graph.lanes[26].points[6]
	game.map_view.open(center, center)
	await process_frame
	await process_frame
	var screen := game.map_view._cam.unproject_position(center)
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.pressed = down
		touch.position = screen
		game.map_view.handle_input(touch)
	check(editor.selected == 26 and game.map_view.marker == null, "map tap selects lane")
	if editor.selected == 26:
		editor._buttons.speed.pressed.emit()
		check(editor.graph.lanes[26].speed == 12.5, "editor km/h conversion")
		editor._buttons.undo.pressed.emit()
		check(editor.graph.lanes[26].speed != 12.5, "editor undo")
		editor._buttons["connect"].pressed.emit()
		var target: Vector3 = editor.graph.lanes[38].points[1]
		game.map_view.pick_at(game.map_view._cam.unproject_position(target))
		check(not editor.linking and 38 not in editor.graph.lanes[26].next, "tap disconnect")
	editor._buttons.exit.pressed.emit()
	check(not cfg.core_value("traffic_edit"), "exit editor")
	game.free()
	DirAccess.remove_absolute(path)
	if existed:
		check(DirAccess.rename_absolute(backup, path) == OK, "restore settings")


func run() -> void:
	for file in [LOCAL, EXPORT]:
		DirAccess.remove_absolute(file)
	var graph := Graph.new()
	check(graph.load_graph(LOCAL, ""), "load bake")
	geometry(graph)
	edits(graph)
	await settings_and_editor()
	for file in [LOCAL, EXPORT]:
		DirAccess.remove_absolute(file)
	print("traffic_graph_check: fails=", fails)
	quit(int(fails > 0))
