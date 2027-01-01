extends SceneTree

const Settings = preload("res://scripts/game_settings.gd")
const Agent = preload("res://scripts/npc/npc_agent.gd")
const PlaneController = preload("res://scripts/vehicles/plane_controller.gd")
const GROUP_TITLES := {
	"vehicle_ship": "船舶", "vehicle_fleet": "车队生成与驾驶",
	"npc_locomotion": "步态与骨骼", "belly_shockwave": "腹部冲击波",
	"traffic_light": "交通灯光", "traffic_sound": "交通声音",
	"traffic": "城市交通", "city_seams": "城市地图 · 地面接缝",
	"locomotion": "地面移动与跳跃", "parkour": "跑酷", "swimming": "游泳与潜水",
	"health": "生命与受击", "secondary": "次级动画参数", "companions": "伙伴与双人互动", "camera": "镜头行为", "interaction": "互动模式与工具",
	"combat": "开火、近战与特效", "npc_life": "人口与日常行为",
	"npc_watch": "围观", "npc_recruitment": "招募与路人同伴",
	"npc_wardrobe": "换装与脱衣",
	"npc_police": "警察与增援", "npc_wanted": "通缉与追捕",
	"vehicle": "载具物理与动力", "weather": "天气效果", "graphics": "画面与性能",
	"organs": "手术模式", "xray": "透视与脏器",
	"vehicle_car": "跑车制动、转向与乘坐", "vehicle_plane": "战机操纵与悬挂",
	"vehicle_camera": "载具镜头", "combat_feedback": "枪械与命中反馈",
	"npc_reactions": "听觉、伤势与休息", "companion_detail": "伙伴细分行为",
	"pair_actions": "双人动作", "graphics_room": "室内灯光", "graphics_night": "夜景与天体", "graphics_coast": "海岸与天气材质",
	"map_detail": "俯视地图选项", "props": "道具生成与使用", "endoscope_detail": "内窥镜功能",
	"surgery_tools": "手术工具与切口", "peristalsis": "肠道蠕动",
}

var fails := 0
var main: Node
var settings: Node
var player: Node
var hud: Node


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)


func put(key: String, value: Variant) -> void:
	var control: Control = hud._core_controls[key]
	if control is BaseButton:
		control.button_pressed = value
	else:
		control.value = value


func check_controls() -> void:
	check(hud._core_controls.size() == Settings.CORE_SETTINGS.size(), "all definitions have controls")
	var panels := {
		"vehicle_ship": hud._panel_vehicle, "vehicle_fleet": hud._panel_vehicle,
		"interaction": hud._panel_interact, "camera": hud._panel_camera, "vehicle": hud._panel_vehicle,
		"xray": hud._panel_camera, "companions": hud._panel_interact,
		"pair_actions": hud._panel_interact, "companion_detail": hud._panel_interact,
		"vehicle_car": hud._panel_vehicle, "vehicle_plane": hud._panel_vehicle,
		"vehicle_camera": hud._panel_vehicle, "props": hud._panel_vehicle,
		"map_detail": hud._panel_map, "endoscope_detail": hud._panel_interact,
		"peristalsis": hud._panel_camera,
	}
	for key: String in Settings.CORE_SETTINGS:
		var def: Array = Settings.CORE_SETTINGS[key]
		var group: String = def[0]
		var control: Control = hud._core_controls.get(key)
		if not control:
			check(false, "missing control " + key)
			continue
		var box := control.get_parent()
		check(box.get_parent().get_meta("menu_group", "") == GROUP_TITLES.get(group, "") and not box.visible, "collapsed group " + key)
		var panel: Control = panels.get(group, hud._panel_settings)
		check(panel.is_ancestor_of(control), "panel " + key)
		check(settings.core_value(key) == def[2], "old save default " + key)
		if control is BaseButton:
			check(control.text == def[1] and control.button_pressed == def[2], "toggle " + key)
		else:
			var numeric: Dictionary = control.get_meta("numeric_setting", {})
			check(numeric.get("key") == key and numeric.get("min") == def[3] and numeric.get("max") == def[4]
				and numeric.get("step") == def[5] and is_equal_approx(control.value, def[2]), "slider " + key)


func check_player() -> void:
	check(is_equal_approx(player.effective_gravity(), player.gravity), "default gravity")
	put("player_gravity_scale", 1.5)
	check(is_equal_approx(player.effective_gravity(), player.gravity * 1.5), "live gravity")
	player._jump_buf = 0.1
	put("player_jump", false)
	check(player._jump_buf == 0., "clear buffered jump")
	player.parkour.state = "Vault"
	put("parkour", false)
	check(not player.parkour.tick(player, Vector2.ZERO, false, false, 1.0 / 60.0)
		and player.parkour.state.is_empty(), "active parkour ends")
	player.swim.active = true
	player.swim.diving = true
	put("player_dive", false)
	check(player.swim.active and not player.swim.diving, "surface while keeping swimming")
	put("player_swim", false)
	check(not player.swim.active, "leave swimming")
	check(is_equal_approx(player.swim.launch_velocity(Vector2.ZERO, 0.).y, 9.2), "default swim jump")
	put("swim_leap_speed", 12.)
	check(is_equal_approx(player.swim.launch_velocity(Vector2.ZERO, 0.).y, 12.), "live swim jump")
	var health: Node = player.get_health()
	check(health.apply_damage(5.) == 5., "default damage")
	put("player_damage_scale", 2.)
	check(health.apply_damage(5.) == 10., "live damage multiplier")
	check(health.max_hp == 1000., "default health capacity")
	put("player_max_hp", 2000.)
	check(is_equal_approx(health.hp, 1970.) and health.max_hp == 2000., "preserve health fraction")
	put("player_damage", false)
	check(health.apply_damage(10.) == 0., "live invulnerability")
	put("camera_collision", false)
	var goal: Vector3 = player.global_position + Vector3(0., 25., -25.)
	player._clear_camera(goal)
	check(player.get_camera().global_position.is_equal_approx(goal), "camera bypasses obstruction")
	put("camera_fp_fov", 75.)
	check(player.fp_fov == 75., "live first-person FOV")
	put("camera_tp_fov", 50.)
	player.tp_home()
	check(player.tp_fov == 50., "retain saved observe FOV at home")
	put("camera_observe_collision", false)
	check(player._tp_collide(player.global_position, Vector3.BACK, 25.) == 25., "observe collision bypass")
	put("camera_ots_fov", 80.)
	player._update_ots(0.)
	check(is_equal_approx(player.get_camera().fov, 80.), "live shoulder FOV")
	put("organ_pointer_tools", false)
	check(not player._try_begin_interact(Vector2.ZERO), "pointer gate")
	put("endoscope_access", false)
	check(not player.get_endoscope().enter(), "endoscope gate")
	put("vagina_mode_access", false)
	check(not player.get_vagina_mode().enter_standing(), "special interaction gate")
	put("corpse_drag", false)
	check(not player._corpse_drag.can_start(), "corpse drag gate")
	put("blink_rate", 30.)
	check(player.get_secondary().blink_rate == 30., "live blink cadence")
	put("pair_access", false)
	check(not main.companion_system.can_interact(null), "pair gate")
	put("melee_kick", false)
	check(not player.attack(true), "kick gate")
	var weapons: Node = player.get_weapons()
	put("weapon_fire", false)
	check(weapons._cam_blocks_fire() and not weapons.trigger, "fire gate and trigger clearing")
	weapons.flash.show()
	weapons.flash_light.show()
	put("weapon_flash", false)
	check(not weapons.flash.visible and weapons.flash_light.visible, "independent muzzle flash")
	put("weapon_flash_light", false)
	check(not weapons.flash_light.visible, "muzzle light")
	weapons.recoil = Vector2.ONE
	put("weapon_recoil_scale", 0.)
	check(weapons.recoil == Vector2.ZERO, "clear recoil")
	var flight: Dictionary = weapons.ballistics.fire_projectile(goal, Vector3.UP, "test-pistol")
	weapons.ballistics._place(flight)
	check(flight.tracer.visible, "tracer visible by default")
	put("weapon_tracer", false)
	check(not flight.tracer.visible and flight.alive, "hide tracer during flight")
	weapons.ballistics.clear_all()


func check_npcs() -> void:
	var sp: Node = main.npc_spawner
	var police = sp.police
	var civilian: Agent = sp._acquire()
	civilian._graph = sp.graph
	sp.agents.append(civilian)
	civilian.state = Agent.State.FLEE
	put("npc_flee", false)
	check(civilian.state != Agent.State.FLEE, "active civilian fleeing ends")
	civilian.flee(Vector3.ONE)
	check(civilian.state != Agent.State.FLEE, "new civilian fleeing blocked")
	civilian.state = Agent.State.WALK
	put("npc_surrender_time", 5.)
	civilian.surrender(Vector3.ONE)
	check(civilian.state == Agent.State.SURRENDER and civilian._reaction_left == 5., "live surrender time")
	put("npc_surrender", false)
	check(civilian.state != Agent.State.SURRENDER, "active surrender ends")
	civilian.state = Agent.State.AVOID
	civilian._avoiding_peer = true
	put("npc_peer_avoid", false)
	check(civilian.state == Agent.State.WALK, "end peer avoidance separately")
	civilian.officer = true
	civilian.reload_left = 1.5
	put("police_reload", false)
	check(civilian.reload_left == 0., "cancel reload")
	police.remaining = 80.
	police.spawn_time = 2.
	put("police_reinforce", false)
	check(police.spawn_time == 0. and not police.reinforce(), "stop reinforcements")
	put("police_fire", false)
	civilian.magazine = 5
	civilian.draw_time = police.delay + 1.
	police._engage(civilian, Vector3.BACK * 4.)
	check(civilian.magazine == 5, "police won't fire")
	put("npc_wanted", false)
	check(police.remaining == 0. and not civilian.drawn, "clear wanted pursuit")
	sp.clear_all()


func check_world() -> void:
	var vs: Node = main.vehicle_system
	var a := RigidBody3D.new()
	var b := RigidBody3D.new()
	vs.add_child(a)
	vs.add_child(b)
	vs.vehicles.append(a)
	vs.vehicles.append(b)
	check(not a.get_collision_exceptions().has(b), "vehicles collide by default")
	put("vehicle_peer_collision", false)
	check(a.get_collision_exceptions().has(b), "vehicle collision disabled")
	put("vehicle_peer_collision", true)
	check(not a.get_collision_exceptions().has(b), "vehicle collision restored")
	vs.vehicles.erase(a)
	vs.vehicles.erase(b)
	a.free()
	b.free()
	var plane := PlaneController.new()
	plane.core_options = settings.core_overrides()
	plane.set_throttle(1.)
	var full := plane.thrust_newtons()
	put("vehicle_afterburner", false)
	plane.set_throttle(1.)
	var dry := plane.thrust_newtons()
	check(plane.thrust == 0.8 and dry < full, "afterburner limit")
	put("vehicle_thrust_scale", 1.25)
	check(is_equal_approx(plane.thrust_newtons(), dry * 1.25), "live thrust")
	plane.free()
	var sky := main.get_node("DynamicSkySystem")
	sky.fx.delay = 2.
	var seconds: float = settings.clock.seconds
	put("clock_progress", false)
	settings.clock.advance(1.)
	check(settings.clock.seconds == seconds, "pause daylight progression")
	put("weather_thunder", false)
	check(sky.fx.delay < 0. and not sky.fx.thunder.playing, "pending thunder cancelled")
	put("weather_thunder_db", -20.)
	check(sky.fx.thunder.volume_db == -20., "live thunder volume")
	put("weather_precip_fx", false)
	check(not sky.fx.precipitation_enabled and not sky.fx.visible, "hide precipitation")
	put("graphics_clouds", false)
	check(not sky.clouds_enabled and not sky.clouds.visible, "hide near clouds")
	put("graphics_key_shadows", false)
	check(not main.get_node("Lighting/RoomLights/Key").shadow_enabled
		and not main.get_node("Lighting/CityLights/Sun").shadow_enabled, "live key shadows")
	put("graphics_msaa", false)
	check(root.msaa_3d == Viewport.MSAA_DISABLED, "live MSAA")
	var ocean: Node = sky.ocean
	ocean.pool[0].show()
	ocean.active_splash_count = 1
	put("graphics_water_splashes", false)
	check(ocean.active_splash_count == 0 and not ocean.pool[0].visible, "clear existing splashes")
	put("graphics_mirror", false)
	check(not main.get_node("RoomMirror").visible, "live mirror")


func check_surgery() -> void:
	var surgery: Node = player.get_surgery()
	var organs: Node = player.get_organs()
	main.apply_xray_mode(3)
	check(organs.viscera_only, "default viscera mode")
	put("xray_viscera_mode", false)
	check(not organs.viscera_only, "restore body surface")
	main.apply_xray_mode(3)
	check(not organs.viscera_only, "block entering disabled viscera mode")
	put("surgery_standing", false)
	check(not surgery.enter_surgery_standing(), "prevent standing surgery")
	put("surgery_standing", true)
	check(surgery.enter_surgery_standing(), "default standing surgery")
	put("surgery_cut_speed", 2.)
	check(surgery._surgery_options.get("surgery_cut_speed") == 2., "active surgery sees live speed")
	put("surgery_standing", false)
	check(not surgery.is_active(), "exit active standing surgery")
	put("surgery_access", false)
	check(not surgery.enter_surgery(), "surgery gate")


func check_more() -> void:
	put("blink_enabled", false)
	put("blink_speed", 1.5)
	check(not player.get_secondary().blink_enabled and player.get_secondary().blink_speed == 1.5,
		"secondary preferences apply live")
	var secondary: RefCounted = player.get_secondary()
	secondary._rng.seed = 10
	secondary._start_blink(true)
	var fast_duration: float = secondary.blink_dur
	put("blink_speed", 1.)
	secondary._rng.seed = 10
	secondary._start_blink(true)
	check(is_equal_approx(secondary.blink_dur, fast_duration * 1.5), "blink speed changes animation duration")
	put("breast_enabled", false)
	put("breast_strength", 0.7)
	check(not secondary.breasts.enabled and is_equal_approx(secondary.breasts.strength, 0.7), "secondary motion preferences")
	put("swim_buoyancy", 13.)
	check(player.swim.options.get("swim_buoyancy") == 13., "swim motor reads the live option")
	put("player_step_up", false)
	check(not player._try_step_up(Vector3.FORWARD), "automatic stair step gate")
	var weapons: Node = player.get_weapons()
	var sound := AudioStreamWAV.new()
	weapons._play(sound, "weapon_fire_audio")
	put("weapon_fire_audio", false)
	check(not weapons._audio.playing, "disabling shots stops an active sound")
	weapons._play(sound, "weapon_fire_audio")
	check(not weapons._audio.playing, "disabled firing sound stays stopped")
	put("weapon_audio_db", -12.)
	check(weapons._audio.volume_db == -12., "weapon volume applies immediately")
	put("pair_style_pair_belly_strike", false)
	check(not main.companion_system.interaction_enabled("pair_belly_strike_2")
		and main.companion_system.interaction_enabled("pair_stomp_belly"), "pair action family gates are independent")
	var car := preload("res://scripts/vehicles/car_controller.gd").new()
	car.core_options = settings.core_overrides()
	put("car_service_brake", false)
	car.set_driver_input(0., 1., 1., true, false)
	check(car.brake_in == 0. and car.handbrake and car.steer_in == 1., "independent car service brake")
	car.free()
	var plane := PlaneController.new()
	plane.core_options = settings.core_overrides()
	put("plane_roll", false)
	put("plane_yaw_scale", 0.5)
	put("plane_wheel_brake", false)
	plane.set_pilot_input(0.7, 0.8, 1., 0., 1., 0.7)
	check(plane.ctrl_roll == 0. and is_equal_approx(plane.ctrl_pitch, 0.7)
		and is_equal_approx(plane.ctrl_yaw, 0.5), "independent flight axes")
	check(plane.wheel_brake == 0. and plane.speed_brake == 1., "wheel and aerodynamic braking are independent")
	plane.free()
	put("room_desk_light", false)
	check(not main.get_node("Lighting/RoomLights/Lamp").visible
		and main.get_node("Lighting/RoomLights/CeilingLamp").visible, "independent room lights")
	put("graphics_msaa_samples", 2.)
	put("graphics_msaa", true)
	check(root.msaa_3d == Viewport.MSAA_4X, "MSAA sample level")
	main.open_overhead()
	check(main.map_view.is_open, "map opens with saved defaults")
	put("map_player_pin", false)
	check(not main.map_view._player_mi.visible, "hide player map marker live")
	put("map_click_teleport", false)
	main.map_view.set_marker(Vector3.ZERO)
	check(main.map_view.marker == null, "map selection gate")
	put("map_overhead", false)
	check(not main.map_view.is_open and player.is_physics_processing(), "close map and restore player")
	put("prop_bed_spawn", false)
	check(main.vehicle_system.spawn_at_aim("exam_bed") == null, "bed spawn gate")
	put("xray_amount", 0.52)
	put("peristalsis_on", false)
	put("gut_speed", 0.63)
	var organs: Node = player.get_organs()
	check(is_equal_approx(organs.xray_amount, 0.52) and not organs.peristalsis_on
		and is_equal_approx(organs.gut_speed, 0.63), "live organ preferences")
	var scope: Node = player.get_endoscope()
	put("endoscope_tool_inflate", false)
	check(not scope.set_tool("inflate") and scope.tool_id == "enema", "endoscope disables the current tool and selects the next available one")
	scope.set_flow_preference(12., false)
	check(is_equal_approx(settings.core_value("endoscope_fluid_flow"), 12.), "scope UI writes persistent flow preference")
	scope.set_flow_preference(35., true)
	scope.reset_flow_rates()
	check(not scope.force_max_flow and is_equal_approx(scope.get_fluid_flow_rate(), 12.), "reset restores preferred flow and clears temporary override")
	put("endoscope_suction", false)
	check(scope.flow_tool_selected() and not scope.suction_available(), "suction independent of injection")
	put("endoscope_shock_voltage", 120.)
	check(is_equal_approx(scope.shock_voltage, 120.), "scope voltage live update")
	put("endoscope_speed", 2.)
	check(is_equal_approx(scope.hold_speed(), 0.1), "endoscope movement speed")
	var surgery: Node = player.get_surgery()
	put("surgery_access", true)
	put("surgery_standing", true)
	check(surgery.enter_surgery_standing(), "standing surgery starts for independent tool checks")
	surgery.set_tool("grab")
	put("surgery_tool_grab", false)
	check(surgery.current_tool().is_empty(), "disabled surgery tool is stowed")
	surgery.set_tool("grab")
	check(surgery.current_tool().is_empty(), "disabled surgery tool cannot be selected")
	surgery._lock_pose_for_stroke(true)
	put("breath_enabled", false)
	put("breath_enabled", true)
	put("breath_amp", 0.4)
	check(not secondary.breath_enabled and is_zero_approx(secondary.breath_amp), "breathing settings respect surgery pose lock")
	surgery._lock_pose_for_stroke(false)
	check(secondary.breath_enabled and is_equal_approx(secondary.breath_amp, 0.18), "breathing preferences resume during surgery")
	surgery.set_tool("forceps")
	put("surgery_forceps_pull", false)
	check(surgery.current_tool().is_empty() and surgery.get_forceps_mode() == "putback", "disabling pull selects safe forceps mode")
	surgery.set_forceps_mode("pull")
	check(surgery.get_forceps_mode() == "putback", "disabled forceps mode cannot be selected")
	surgery.exit_surgery()


func run() -> void:
	var existed := FileAccess.file_exists(Settings.PATH)
	var original := FileAccess.get_file_as_bytes(Settings.PATH) if existed else PackedByteArray()
	var legacy := ConfigFile.new()
	legacy.set_value("menu", "collapsible", true)
	legacy.save(Settings.PATH)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 25:
		await process_frame
	settings = main.settings
	player = main.get_node("Player")
	hud = main.get_node("HUD")
	check_controls()
	check_player()
	check_npcs()
	check_world()
	check_surgery()
	check_more()
	var saved := Settings.new()
	saved.load_cfg()
	for key: String in Settings.CORE_SETTINGS:
		check(saved.core_value(key) == settings.core_value(key), "round-trip " + key)
	saved.clock.free()
	saved.free()
	main.free()
	if existed:
		var file := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		file.store_buffer(original)
		file.close()
	else:
		DirAccess.remove_absolute(Settings.PATH)
	print("v0652_core_settings_check: fails=", fails)
	quit(int(fails > 0))
