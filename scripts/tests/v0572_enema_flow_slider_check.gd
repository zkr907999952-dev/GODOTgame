extends SceneTree

const Scope := preload("res://scripts/interact/endoscope_mode.gd")
const ScopeUI := preload("res://scripts/ui/endoscope_ui.gd")

var fails := 0
var scope: EndoscopeMode
var ui: Node
var gp: GutPhysics
var sid: int


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(condition: bool, message: String) -> void:
	if not condition:
		fails += 1
		print("FAIL ", message)


func _near(actual: float, expected: float, message: String) -> void:
	_ok(absf(actual - expected) < 0.0001, "%s: %.6f / %.6f" % [message, actual, expected])


func _defaults() -> void:
	_near(scope.get_gas_flow_rate(), 8.0, "default gas")
	_near(scope.get_fluid_flow_rate(), 6.0, "default fluid")
	_ok(scope.flow_protection_enabled, "protection defaults on")


func _amount(key: String) -> float:
	return float(gp.segments.get_value(sid, key))


func _dose(tool: String, key: String, frames: int, dt: float) -> float:
	gp.reset()
	scope.set_tool(tool)
	scope.set_tool_trigger(true)
	for i in frames:
		scope._tick_tool(dt)
	scope.set_tool_trigger(false)
	return _amount(key)


func _rates() -> void:
	_defaults()
	scope.set_gas_flow_rate(-2.0)
	scope.set_fluid_flow_rate(-2.0)
	_near(scope.get_gas_flow_rate(), 1.0, "gas floors at 1")
	_near(scope.get_fluid_flow_rate(), 1.0, "fluid floors at 1")
	scope.set_gas_flow_rate(INF)
	scope.set_fluid_flow_rate(90.0)
	scope.set_gas_flow_rate(NAN)
	scope.set_fluid_flow_rate(NAN)
	_near(scope.get_gas_flow_rate(), 40.0, "gas cap and NaN")
	_near(scope.get_fluid_flow_rate(), 35.0, "fluid cap and NaN")
	_near(_dose("inflate", "gas_ml", 1, 10.0), 4.0, "gas spike cap")
	_near(_dose("enema", "fluid_ml", 1, 10.0), 3.5, "fluid spike cap")
	_near(_dose("enema", "fluid_ml", 1, -1.0), 0.0, "negative delta")
	scope.reset_flow_rates()
	for setup in [["inflate", "gas_ml", 8.0], ["enema", "fluid_ml", 6.0]]:
		var at_30 := _dose(setup[0], setup[1], 30, 1.0 / 30.0)
		var at_60 := _dose(setup[0], setup[1], 60, 1.0 / 60.0)
		_near(at_30, setup[2], "default flow for one second")
		_near(at_60, at_30, "30/60 fps volumes match")


func _panel() -> void:
	var slider: HSlider = ui.flow_slider
	for setup in [["inflate", 40.0, 8.0, 24.0], ["enema", 35.0, 6.0, 20.0]]:
		scope.set_tool(setup[0])
		ui._refresh_tool_buttons()
		_ok(ui.flow_box.visible, "flow tool shows panel")
		var max_flow: float = setup[1]
		var middle: float = setup[2]
		_near(slider.value, log(middle) / log(max_flow), "default slider inverse")
		var previous := 0.0
		for i in 21:
			var u := i / 20.0
			var q := ScopeUI.flow_from_slider(u, max_flow)
			_ok(q > previous, "monotone log scale")
			_near(ScopeUI.slider_from_flow(q, max_flow), u, "roundtrip")
			previous = q
		_near(ScopeUI.flow_from_slider(0.0, max_flow), 1.0, "mapping min")
		_near(ScopeUI.flow_from_slider(0.5, max_flow), sqrt(max_flow), "mapping midpoint")
		_near(ScopeUI.flow_from_slider(1.0, max_flow), max_flow, "mapping max")
		slider.value = 0.5
		var gas: bool = setup[0] == "inflate"
		_near(scope.get_gas_flow_rate() if gas else scope.get_fluid_flow_rate(), sqrt(max_flow), "slider updates mode")
		for i in 3:
			ui.flow_presets[i].pressed.emit()
			var expected: float = [2.0, middle, setup[3]][i]
			_near(scope.get_gas_flow_rate() if gas else scope.get_fluid_flow_rate(), expected, "preset updates mode")
			_near(slider.value, log(expected) / log(max_flow), "preset updates slider")
	scope.set_tool("inflate")
	ui._refresh_tool_buttons()
	_near(slider.value, log(24.0) / log(40.0), "gas setting recalled")
	scope.set_fluid_flow_rate(10.0)
	scope.set_tool("enema")
	ui._refresh_tool_buttons()
	_near(slider.value, log(10.0) / log(35.0), "setter and tool switch update slider")
	for tool in ["shock", "drill", "balloon"]:
		scope.set_tool(tool)
		ui._refresh_tool_buttons()
		_ok(not ui.flow_box.visible, tool + " hides panel")


func _protection() -> void:
	gp.reset()
	for other in [sid - 1, sid + 1]:
		gp.segments.set_value(other, "ruptured", true)
	var cap := gp.capacity_of(sid)
	scope.set_tool("inflate")
	scope.set_gas_flow_rate(8.0)
	scope.set_tool_trigger(true)
	gp.segments.set_value(sid, "fluid_ml", cap)
	gp.step(GutPhysics.STEP)
	_ok(gp.warning_level(sid) == 2, "module A danger")
	ui._refresh_tool_buttons()
	_ok(ui.flow_pressure_label.text.contains("危险") and ui.flow_label.text.contains("4.0 ml/s"), "danger feedback")
	var danger_color: Color = ui.flow_pressure_label.get_theme_color("font_color")
	_near(scope._spray_strength(), 0.1, "danger spray strength")
	scope._tick_tool(0.1)
	_near(_amount("gas_ml"), 0.4, "danger half flow")
	gp.segments.set_value(sid, "fluid_ml", cap * 1.1)
	gp.step(GutPhysics.STEP)
	_ok(gp.warning_level(sid) == 3, "module A critical")
	ui._refresh_tool_buttons()
	_ok(ui.flow_pressure_label.text.contains("临界") and ui.flow_label.text.contains("0.0 ml/s"), "critical feedback")
	_ok(ui.flow_pressure_label.get_theme_color("font_color") != danger_color, "critical has a distinct color")
	_ok(scope.spray_mode().is_empty(), "critical stops spray")
	scope._tick_tool(0.1)
	_near(_amount("gas_ml"), 0.4, "critical stops injection")
	scope.set_suction(true)
	scope._tick_tool(0.1)
	_near(_amount("gas_ml"), 0.0, "critical preserves suction")
	scope.set_suction(false)
	gp.segments.set_value(sid, "fluid_ml", 0.0)
	gp.step(GutPhysics.STEP)
	_ok(gp.warning_level(sid) == 0, "module A clears warning")
	scope._tick_tool(0.1)
	_near(_amount("gas_ml"), 0.8, "pressure recovery restores flow")
	_near(scope.get_gas_flow_rate(), 8.0, "protection preserves configured rate")
	scope.set_tool_trigger(false)
	scope._tick_tool(0.1)
	_near(_amount("gas_ml"), 0.8, "release stops injection")
	scope.set_tool_trigger(true)
	scope.set_tool("enema")
	scope._tick_tool(0.1)
	_near(_amount("fluid_ml"), 0.0, "tool switch requires another press")
	gp.reset()


func _touch_layout(hud: Node) -> void:
	for resolution_and_scale in [[Vector2i(1280, 720), 1.0], [Vector2i(2400, 1080), 1.0], [Vector2i(1280, 720), 2.0]]:
		root.size = resolution_and_scale[0]
		hud.debug_force_mobile(resolution_and_scale[1])
		await _frames(5)
		var box: Control = ui.flow_box
		var rect := box.get_global_rect()
		_ok(box.is_visible_in_tree(), "flow panel fits touch HUD at %s" % [resolution_and_scale])
		_ok(root.get_visible_rect().encloses(rect), "panel inside logical viewport")
		for control in [ui.btn_fwd, ui.btn_back, ui.btn_tool_trigger, ui.btn_suction,
				ui.btn_extract, ui.btn_view_ctl, ui.tool_box, ui.view_frame]:
			if control.is_visible_in_tree():
				_ok(not rect.intersects(control.get_global_rect()), "flow panel clears " + str(control.name))
		var touch: Control = hud.get_touch_controls()
		for button in touch.call("buttons").values():
			_ok(not rect.intersects(button[0]), "flow panel clears touch chrome")
		for control in [ui.flow_slider] + ui.flow_presets:
			_ok(control.size.y >= 48.0, "touch target at least 48 px")
			_ok(hud.point_over_ui(control.get_global_rect().get_center()), "HUD claims flow input")
	ui.set_fullscreen(true)
	await _frames(3)
	_ok(ui.flow_box.is_visible_in_tree(), "flow panel stays available in fullscreen")
	_ok(not ui.flow_box.get_global_rect().intersects(ui.btn_exit_full.get_global_rect()), "flow panel clears fullscreen exit")
	ui.set_fullscreen(false)


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(20)
	var player: Node = main.get_node("Player")
	var hud: Node = main.get_node("HUD")
	scope = player.get_endoscope()
	ui = hud.endoscope_ui
	_ok(not ui.flow_box.visible, "inactive panel hidden")
	_ok(scope.enter("anus"), "enter scope")
	scope.set_depth_now(scope.path.entry_s + 0.25)
	sid = scope.tip_segment_id()
	gp = scope._gp()
	_ok(sid > 0 and gp != null, "tip in a nonterminal gut segment")
	if sid > 0 and gp != null:
		_rates()
		_panel()
		_protection()
		await _touch_layout(hud)
		scope.set_gas_flow_rate(20.0)
		scope.set_fluid_flow_rate(20.0)
		player.reset_view_and_belly()
		_defaults()
		scope.set_gas_flow_rate(20.0)
		scope.set_fluid_flow_rate(20.0)
		scope.set_tool_trigger(true)
		scope.exit()
		_defaults()
		_ok(not scope.tool_trigger and not ui.flow_box.visible, "exit cancels trigger and hides panel")
		_ok(scope.resume(), "resume inserted scope")
		scope.set_fluid_flow_rate(20.0)
		_ok(scope.extract(), "extract starts")
		_defaults()
		scope.force_off()
	main.queue_free()
	await _frames(3)
	print("v0572_enema_flow_slider_check: fails=", fails)
	quit(1 if fails > 0 else 0)
