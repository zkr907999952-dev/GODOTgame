extends Node3D
## 主场景：地图（房间 / 城市大地图）切换、俯视地图传送、统一按键路由。
##
## 按键只在这里处理一次（_unhandled_input）。HUD 控件全部 FOCUS_NONE，不会因为
## 空格 / 回车（ui_accept）、Tab（ui_focus_next）、方向键（ui_left…）抢走按键。
## 持续动作（WASD/方向键、Shift、空格、Ctrl/C）由 player_controller 在 _physics_process
## 里按 InputMap 轮询，且只在「角色控制」模式下生效。

const MapViewScript = preload("res://scripts/map_view.gd")
const LightingRigScript = preload("res://scripts/lighting_rig.gd")
const CloneDollScript = preload("res://scripts/clone_doll.gd")
const GameSettingsScript = preload("res://scripts/game_settings.gd")
const BulletCamScript = preload("res://scripts/weapons/bullet_cam.gd")
const CollisionDebugScript = preload("res://scripts/collision_debug.gd")
const VehicleSystemScript = preload("res://scripts/vehicles/vehicle_system.gd")
const PossessionScript = preload("res://scripts/possession.gd")
## 分身上限（每个分身 = 一套蒙皮网格 + 脏器 + 物理；共享网格 / 贴图资源）
const CLONE_MAX := 8

@onready var _room: Node3D = $Room
@onready var _room_col: Node = $RoomCollision
@onready var _room_mirror: Node3D = $RoomMirror
@onready var _city: Node3D = $City
@onready var _player: CharacterBody3D = $Player
@onready var _hud: CanvasLayer = $HUD
@onready var _lighting: Node3D = $Lighting

const ROOM_SPAWN := Vector3(-0.2, 0.0, 0.3)
## 出生朝向（逻辑 yaw，0 = 面向 -Z）：背对镜子、面向房间，观察相机在房间内正面。
const ROOM_SPAWN_YAW := 0.0
## 房间墙内空间（相机碰撞用，网页 pullCameraOutOfWalls 同款盒子）；+Z 面是镜子。
const ROOM_CAMERA_BOUNDS := AABB(Vector3(-1.98, 0.05, -3.30), Vector3(5.5, 2.27, 4.25))

## 地图与出生点（城市 = 网页 city.glb 大地图，3000m×3000m）。y 由向下射线求地面。
const MAPS := [
	{"id": "room", "label": "房间（家）", "spawns": [
		{"label": "卧室", "x": -0.2, "z": 0.3, "yaw": 0.0},
	]},
	{"id": "city", "label": "城市大地图", "spawns": [
		{"label": "出生点（网页同款）", "x": 42.5, "z": 40.2, "yaw": PI},
		{"label": "林荫大道", "x": 30.0, "z": 120.0, "yaw": PI},
		{"label": "跨海大桥（坡道）", "x": -110.0, "z": 240.0, "yaw": PI * 0.5},
		{"label": "码头栈桥", "x": 290.0, "z": 249.0, "yaw": -PI * 0.5},
		{"label": "机场跑道（空旷）", "x": -1000.0, "z": 300.0, "yaw": 0.0},
	]},
]

## 每个模式的离散按键（与网页 overlay / FP 键位一致）。持续动作见文件头。
const KEYMAP := {
	"common": {
		KEY_I: "pair_menu", KEY_N: "companion_toggle", KEY_TAB: "toggle_mode", KEY_M: "map_menu", KEY_ESCAPE: "escape", KEY_H: "hide_ui",
		KEY_X: "xray", KEY_B: "breath", KEY_T: "interact_mode", KEY_Y: "vagina_mode", KEY_R: "reset",
		KEY_1: "dance", KEY_2: "dance", KEY_3: "dance", KEY_4: "dance",
		KEY_5: "dance", KEY_6: "dance", KEY_7: "dance", KEY_8: "dance",
		KEY_9: "dance_clear", KEY_0: "dance_clear",
	},
	"display": {KEY_F: "focus", KEY_E: "corpse_drag"},
	"control": {KEY_J: "control_view", KEY_Z: "prone", KEY_G: "holster", KEY_Q: "weapon_wheel", KEY_E: "corpse_drag", KEY_P: "possess_aim",
		KEY_1: "weapon_slot", KEY_2: "weapon_slot", KEY_3: "weapon_slot", KEY_4: "weapon_slot", KEY_5: "weapon_slot",
		KEY_6: "weapon_slot", KEY_7: "weapon_slot", KEY_8: "weapon_slot", KEY_9: "weapon_slot"},
	## 俯视地图打开时只响应这两个
	"overhead": {KEY_M: "overhead_close", KEY_ESCAPE: "overhead_close"},
}

var current_map: String = "room"
var map_view: Node3D
var traffic := preload("res://scripts/traffic/city_traffic_system.gd").new()
var lane_editor := preload("res://scripts/traffic/lane_editor.gd").new()
var _overhead_preview: bool = false
var _busy: bool = false
var _clones_root: Node3D
var collision_debug: Node
var light_breakage := preload("res://scripts/traffic/light_breakage.gd").new()
var city_lights := preload("res://scripts/city_light_system.gd").new()
var npc_spawner := preload("res://scripts/npc/npc_spawner.gd").new()
var settings: Node
var bullet_cam: Node
var vehicle_system: Node
var companion_system := preload("res://scripts/companion_system.gd").new()
var possession: Node
var _player_col_layer: int = 2
var _player_col_mask: int = 3


var assets_preloaded: int = 0

const STARTUP_ASSETS: PackedStringArray = [
	"res://assets/surgery/scalpel.glb",
	"res://assets/surgery/retractor.glb",
	"res://assets/surgery/forceps.glb",
	"res://assets/props/arm.glb",
	"res://assets/props/bayonet.glb",
	"res://assets/props/bayonet-long.glb",
	"res://assets/props/bullet_hole.png",
	"res://assets/organs/small_tile_albedo.png",
	"res://assets/organs/small_tile_normal.png",
	"res://scenes/vehicles/car.tscn",
	"res://scenes/vehicles/plane.tscn",
	"res://scenes/vehicles/exam_bed.tscn",
	"res://shaders/surgery_wall.gdshader",
	"res://shaders/incision_trail.gdshader",
	"res://scripts/surgery/surgery_flap_verlet.gd",
]

const ORGAN_PREFERENCES := ["xray_amount", "show_organs", "peristalsis_on", "gut_amp", "gut_speed", "peri_waves", "peri_seg"]


func _apply_organ_preference(rig: Node, key: String) -> void:
	var value: Variant = settings.core_value(key)
	match key:
		"xray_amount":
			var session: Variant = rig.get_meta("xray_session", [])
			if session is Array and session.size() >= 2:
				session[1] = value
			else:
				rig.set_xray_amount(value)
		"show_organs":
			rig.set_show_organs(value)
		_:
			rig.set(key, value)


func _apply_core_world_setting(key: String) -> void:
	if key in ORGAN_PREFERENCES:
		for rig in all_organ_rigs():
			_apply_organ_preference(rig, key)
	if key.begins_with("surgery_tool_") or key.begins_with("surgery_grab_") or key.begins_with("surgery_forceps_") or key in ["surgery_cut_straight", "surgery_cut_ring"]:
		if not settings.core_value(key):
			for host in [_player] + get_clones():
				var surgery := surgery_system_of(host)
				if surgery and surgery.has_method("apply_tool_setting"):
					surgery.apply_tool_setting(key)
	if key.begins_with("room_"):
		_lighting.set_room_lamps(settings)
	if key in ["city_seam_repairs", "city_seam_sink_mm"]:
		_city.set_seam_repairs(settings.core_value("city_seam_repairs"),
			settings.core_value("city_seam_sink_mm"), _city.visible)
	if key == "map_overhead" and not settings.core_value(key):
		close_overhead()
	if key == "map_room_preview" and not settings.core_value(key) and _overhead_preview:
		close_overhead()
	if key == "map_click_teleport" and not settings.core_value(key) and map_view.is_open:
		map_view.set_marker(null)
	if key in ["map_player_pin", "map_destination_pin"] and map_view.is_open:
		map_view._update_cam()
	if key == "xray_viscera_mode" and not settings.core_value(key):
		for rig in all_organ_rigs():
			if rig.viscera_only:
				rig.set_viscera_only(false)
		if _hud:
			_hud.sync_xray_ui()
	if key == "graphics_key_shadows":
		_lighting.set_key_shadows(settings.core_value(key))
	if key == "graphics_mirror" and _room_mirror:
		_room_mirror.visible = _room.visible and settings.core_value(key)
	if key != "surgery_access" and key != "surgery_standing":
		return
	if settings.core_value(key):
		return
	var surgery := surgery_system_of()
	if surgery and surgery.is_active() and (key == "surgery_access" or surgery.standing_session):
		surgery.exit_surgery()


func _apply_npc_settings() -> void:
	npc_spawner.police.configure(settings)
	npc_spawner.vision.configure(settings.npc_vision, settings.npc_vision_angle,
		settings.npc_vision_distance, settings.npc_night_vision, settings.clock,
		settings.npc_night_vision_scale, settings.npc_awareness_radius)
	npc_spawner.vehicle_hits = settings.npc_vehicle_hits
	npc_spawner.vehicle_dodge = settings.npc_vehicle_dodge
	npc_spawner.vehicle_damage_scale = settings.npc_vehicle_damage_scale
	npc_spawner.dodge_min_speed = settings.npc_dodge_min_speed
	npc_spawner.dodge_prediction_time = settings.npc_dodge_prediction_time
	npc_spawner.set_damage(settings.npc_damage, settings.npc_decals)
	npc_spawner.set_reactions(settings.npc_threats, settings.npc_crowd)
	npc_spawner.set_auto_spawn(settings.npc_auto_spawn)
	npc_spawner.set_ratio(settings.npc_male_ratio, settings.npc_female_ratio)
	npc_spawner.set_cap(settings.npc_population_cap)
	map_view.set_npc_heatmap(npc_spawner.graph, settings.npc_heatmap)


func _enter_tree() -> void:
	# The city builds its static collision before the root receives _ready.
	settings = GameSettingsScript.new()
	var cfg := ConfigFile.new()
	if cfg.load(GameSettingsScript.PATH) == OK:
		settings._load_core(cfg)
	$City/OceanWaterSystem.core_options = settings.core_overrides()


func _ready() -> void:
	map_view = MapViewScript.new()
	map_view.name = "MapView"
	add_child(map_view)
	npc_spawner.name = "NPCSpawner"
	add_child(npc_spawner)
	npc_spawner.setup(_player, map_view)
	_clones_root = Node3D.new()
	_clones_root.name = "Clones"
	add_child(_clones_root)
	LightingRigScript.tune_room_shadows(_room)
	_apply_map_visibility("room")
	if _player:
		_player_col_layer = _player.collision_layer
		_player_col_mask = _player.collision_mask
	_place_player(ROOM_SPAWN, ROOM_SPAWN_YAW)
	settings.name = "GameSettings"
	add_child(settings)
	settings.changed.connect(_apply_npc_settings)
	settings.core_setting_changed.connect(_apply_core_world_setting)
	_apply_core_world_setting("graphics_key_shadows")
	_apply_core_world_setting("city_seam_repairs")
	_lighting.set_room_lamps(settings)
	map_view.core_options = settings.core_overrides()
	_apply_core_world_setting("xray_viscera_mode")
	for key in ORGAN_PREFERENCES:
		if settings.core_overrides().has(key):
			_apply_core_world_setting(key)
	_apply_npc_settings()
	npc_spawner.bind_core_settings(settings)
	if _player and _player.has_method("apply_saved_look_settings"):
		_player.bind_core_settings(settings)
		_player.call("apply_saved_look_settings")
		_player.call("apply_screen_orientation")
	collision_debug = CollisionDebugScript.new()
	collision_debug.name = "CollisionDebug"
	add_child(collision_debug)
	bullet_cam = BulletCamScript.new()
	bullet_cam.name = "BulletCam"
	add_child(bullet_cam)
	if _hud and _hud.has_method("setup"):
		_hud.call("setup", _player)
		lane_editor.setup(self, _hud)
	vehicle_system = VehicleSystemScript.new()
	npc_spawner.vehicle_system = vehicle_system
	vehicle_system.name = "VehicleSystem"
	# After the player so occupancy cameras run later in the tree.
	add_child(vehicle_system)
	# Godot runs _process from low to high process_priority. The player is -10;
	# a *higher* value lets occupancy cameras write after the player camera.
	vehicle_system.process_priority = 20
	vehicle_system.process_physics_priority = 20
	vehicle_system.call("setup", self, _player)
	traffic.name = "CityTrafficSystem"
	add_child(traffic)
	traffic.setup(self, lane_editor.graph, map_view)
	vehicle_system.traffic = traffic
	npc_spawner.traffic = traffic
	traffic.horn_requested.connect(_hud.show_traffic_horn)
	var atmosphere := preload("res://scripts/dynamic_sky_system.gd").new()
	atmosphere.name = "DynamicSkySystem"
	add_child(atmosphere)
	var ocean := _city.get_node("OceanWaterSystem")
	ocean.bind_core_settings(settings)
	atmosphere.setup(_lighting, ocean)
	vehicle_system.wheel_effects.weather = atmosphere.fx
	vehicle_system.wheel_effects.ocean = ocean
	city_lights.name = "CityLightSystem"
	_city.add_child(city_lights)
	city_lights.setup(_city.get_node("Model"), _player, settings, atmosphere)
	add_child(light_breakage)
	light_breakage.setup(self)
	traffic.light_level = city_lights.traffic_light_level
	var surfaces := preload("res://scripts/city_surface_system.gd").new()
	surfaces.name = "CitySurfaceSystem"
	_city.add_child(surfaces)
	surfaces.setup(_city.get_node("Model"), settings)
	var streets := preload("res://scripts/city_streets.gd").new()
	_city.add_child(streets)
	streets.setup(settings)
	if _hud and _hud.has_method("setup_vehicles"):
		_hud.call("setup_vehicles", vehicle_system)
	possession = PossessionScript.new()
	possession.name = "Possession"
	possession.process_priority = 30
	add_child(possession)
	possession.call("setup", self, _player)
	add_child(companion_system)
	companion_system.setup(self, _player)
	npc_spawner.social.clones = companion_system
	companion_system.interaction_started.connect(npc_spawner.social.started)
	# City mesh collisions + default vehicles load during init, not on the
	# first map open (that hitch is what 0.2.31 is fixing).
	if _city and _city.has_method("ensure_collisions"):
		_city.call("ensure_collisions")
	_preload_runtime_assets()
	call_deferred("_warmup_city_at_startup")
	call_deferred("_bind_ballistics")
	print("game_root: ready — Tab 模式 · WASD/Shift/空格 · Ctrl/C 蹲 · Z 匍匐 · E 拖尸体 · M 地图 · H 界面 · X 透视")


func _bind_ballistics() -> void:
	if bullet_cam and bullet_cam.has_method("setup"):
		bullet_cam.call("setup", _player, settings)
		if not bullet_cam.is_connected("started", _on_bullet_cam_started):
			bullet_cam.connect("started", _on_bullet_cam_started)
	if _player == null or not _player.has_method("get_weapons"):
		return
	var ws: Node = _player.call("get_weapons")
	if ws == null:
		return
	var bal: Node = ws.get("ballistics")
	if bal and not bal.is_connected("organ_path", _on_organ_path):
		bal.connect("organ_path", _on_organ_path)


func _on_organ_path(info: Dictionary) -> void:
	if bullet_cam:
		bullet_cam.call("consider", info, info.get("projectile", {}))


func _on_bullet_cam_started() -> void:
	if _player and _player.has_method("get_weapons"):
		var ws: Node = _player.call("get_weapons")
		if ws and ws.has_method("interrupt_for_bullet_cam"):
			ws.call("interrupt_for_bullet_cam")


# ------------------------------------------------------------------ input

func key_of(event: InputEventKey) -> int:
	return int(event.physical_keycode) if event.physical_keycode != 0 else int(event.keycode)


func mode_name() -> String:
	if map_view and map_view.is_open:
		return "overhead"
	return "display" if bool(_player.call("is_display_mode")) else "control"


## 当前模式下某个键对应的动作（"" = 无）。测试 / HUD 说明也用它。
func action_for_key(key: int, mode: String = "") -> String:
	var m := mode if mode != "" else mode_name()
	if m == "overhead":
		return str(KEYMAP["overhead"].get(key, ""))
	# F: enter/exit a nearby (or occupied) vehicle; otherwise keep display-mode focus.
	# 靠近已躺在检查床上的分身时，F 与按钮一样进入手术。
	if key == KEY_F and vehicle_system and vehicle_system.get("occupied") == null and has_method("clone_on_nearby_bed") and clone_on_nearby_bed() != null:
		return "surgery_toggle"
	if key == KEY_F and vehicle_system and vehicle_system.has_method("can_toggle") and bool(vehicle_system.call("can_toggle")):
		return "vehicle_toggle"
	var in_veh := vehicle_system != null and vehicle_system.get("occupied") != null
	if in_veh and key == KEY_V:
		return "vehicle_cam"
	# 载具内电脑 Tab 切换第一/第三人称，不切换行走/观察模式，也不影响上下车或聊天。
	# 0.3.8：检查床是特殊载具，Tab 仍是行走 ↔ 观察视角切换（toggle_mode），不走载具一三人称。
	if in_veh and key == KEY_TAB:
		return "toggle_mode" if on_exam_bed() else "vehicle_cam"
	# Occupied G toggles landing gear in the fighter; it must not holster.
	if in_veh and key == KEY_G and vehicle_system and str(vehicle_system.call("kind_of", vehicle_system.get("occupied"))) == "plane":
		return "vehicle_gear"
	var a: String = str(KEYMAP[m].get(key, ""))
	if a == "":
		a = str(KEYMAP["common"].get(key, ""))
	# While driving / on the exam bed, don't steal Q (yaw) or G (holster) from the vehicle.
	if in_veh and a in ["weapon_wheel", "holster", "weapon_slot", "prone", "possess_aim", "companion_toggle"]:
		return ""
	# 检查床上，或靠近已躺在检查床上的分身时，T 进入 / 退出手术模式。
	if key == KEY_Y and (can_toggle_vagina() or can_enter_body_mode_from_observe()):
		return "vagina_toggle"
	if key == KEY_T and can_toggle_surgery():
		return "surgery_toggle"
	# F 优先级：检查床手术 → 载具 → 观察聚焦 → 徒手踢腿。
	if key == KEY_F and a == "" and m == "control" and _player and _player.can_melee():
		return "kick"
	return a


## 0.3.8 设置 →「显示碰撞」。不保存，进游戏默认关闭。
func set_show_collision(on: bool) -> void:
	if collision_debug:
		collision_debug.call("set_enabled", on)


func is_showing_collision() -> bool:
	return collision_debug != null and bool(collision_debug.get("enabled"))


## 0.3.8 设置 →「复原身体」：本体与所有分身满血；尸体复活（布娃娃 → 蹲 → 站起）；
## 清除伤口 / 内脏损伤 / 手术切口 / 腹部弹孔，世界里的弹孔贴花也一并清掉。返回复原的身体数量。
func restore_all_bodies() -> int:
	var n := 0
	for b in get_tree().get_nodes_in_group("health_body"):
		if b.is_queued_for_deletion() or not b.has_method("restore_body"):
			continue
		b.call("restore_body")
		n += 1
	if _player and _player.has_method("get_weapons"):
		var ws: Node = _player.call("get_weapons")
		var bal: Node = ws.get("ballistics") if ws else null
		if bal and bal.has_method("clear_decals"):
			bal.call("clear_decals")
	return n


func on_exam_bed() -> bool:
	if vehicle_system == null or vehicle_system.get("occupied") == null or not vehicle_system.has_method("kind_of"):
		return false
	return str(vehicle_system.call("kind_of", vehicle_system.get("occupied"))) == "exam_bed"


func _unhandled_input(event: InputEvent) -> void:
	if map_view.is_open and (event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag):
		if map_view.handle_input(event):
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	# 松开 Q：轮盘选中
	if not ke.pressed and key_of(ke) == KEY_Q and _hud.call("is_wheel_open"):
		_hud.call("close_weapon_wheel", true)
		get_viewport().set_input_as_handled()
		return
	if not ke.pressed or ke.echo:
		return
	var k := key_of(ke)
	var action := action_for_key(k)
	if action == "":
		return
	run_action(action, k)
	get_viewport().set_input_as_handled()


func run_action(action: String, key: int = 0) -> void:
	match action:
		"kick":
			_player.attack(true)
		"toggle_mode":
			_player.call("toggle_play_mode")
		"map_menu":
			_hud.call("toggle_map_panel")
		"pair_menu":
			_hud.pair_menu.toggle()
		"escape":
			if _hud.pair_menu.stop():
				return
			if _hud.call("close_panels"):
				pass
			else:
				_player.call("escape_mouse")
		"hide_ui":
			_hud.call("toggle_ui_hidden")
		"xray":
			cycle_xray_mode()
		"breath":
			var sec: RefCounted = _player.call("get_secondary")
			if sec:
				sec.set("breath_enabled", not bool(sec.get("breath_enabled")))
		"interact_mode":
			_hud.call("cycle_interact_mode")
		"surgery_toggle":
			toggle_surgery()
		"vagina_toggle":
			toggle_vagina()
		"reset":
			# 角色控制 + 持枪：R = 换弹；否则 R = 复位视角 / 腹部形变（网页 R）
			if _player.call("weapon_armed"):
				_player.call("get_weapons").call("reload")
			else:
				_player.call("reset_view_and_belly")
		"weapon_slot":
			_player.call("get_weapons").call("select_slot", key - KEY_1)
		"control_view":
			_player.call("toggle_control_view")
		"holster":
			var ws: Node = _player.call("get_weapons")
			if ws.call("is_armed"):
				ws.call("holster")
			elif ws.get("defs").size() > 0:
				ws.call("select", ws.get("last_id") if str(ws.get("last_id")) != "" else ws.get("defs")[0].id)
		"weapon_wheel":
			_hud.call("open_weapon_wheel")
		"focus":
			_player.call("cycle_tp_focus")
		"prone":
			_player.call("toggle_prone")
		"dance":
			_player.call("dance", key - KEY_0)
		"dance_clear":
			_player.call("dance", 0)
		"overhead_close":
			close_overhead()
		"corpse_drag":
			# E：切换拖拽尸体。T 仍是腹部互动模式循环，两者并存。
			if _player and _player.has_method("toggle_corpse_drag"):
				_player.call("toggle_corpse_drag")
		"vehicle_toggle":
			if vehicle_system and vehicle_system.has_method("try_toggle"):
				vehicle_system.call("try_toggle")
		"vehicle_cam":
			if vehicle_system and vehicle_system.has_method("toggle_vehicle_cam"):
				vehicle_system.call("toggle_vehicle_cam")
		"vehicle_gear":
			if vehicle_system and vehicle_system.has_method("toggle_occupied_gear"):
				vehicle_system.call("toggle_occupied_gear")
		"companion_toggle":
			var candidate := companion_system.companion_candidate()
			if candidate:
				companion_system.toggle_companion(candidate)
			elif _hud._npc_context.visible:
				var npc = npc_spawner.social.candidate
				if npc:
					var title := "强制招募" if npc.state == npc.State.SURRENDER else "招募伙伴"
					npc_spawner.social.command(npc, "解除伙伴" if npc.recruited else title)
		"possess_aim":
			# 0.4.07：第一人称准星对准分身时按 P 立即附身（与屏幕上的「附身」按钮相同）。
			if possession and possession.get("aimed") != null:
				_hud.call("set_clone_message", str(possession.call("possess_aimed")))
	_hud.call("sync")


# ------------------------------------------------------------------ maps

func get_maps() -> Array:
	return MAPS


func _map_def(id: String) -> Dictionary:
	for m in MAPS:
		if str(m["id"]) == id:
			return m
	return MAPS[0]


func _apply_map_visibility(id: String, notify_vehicles: bool = true) -> void:
	var in_room := id == "room"
	_room.visible = in_room
	if _room_mirror:
		_room_mirror.visible = in_room and (not settings or settings.core_value("graphics_mirror"))
	_city.visible = not in_room
	city_lights.set_city_active(not in_room)
	npc_spawner.set_city_active(not in_room and not _overhead_preview)
	traffic.set_city_active(not in_room and not _overhead_preview, not in_room and _overhead_preview)
	if not in_room and _city.has_method("ensure_collisions"):
		_city.call("ensure_collisions")
	_set_colliders_enabled(_city, not in_room)
	if settings:
		_apply_core_world_setting("city_seam_repairs")
	_set_colliders_enabled(_room_col, in_room)
	_player.set("camera_bounds", ROOM_CAMERA_BOUNDS if in_room else AABB())
	_set_city_env(not in_room)
	# Overhead preview from the room must NOT notify the vehicle system —
	# that was hiding the home exam bed and spawning city vehicles mid-map-open.
	if notify_vehicles and vehicle_system and vehicle_system.has_method("notify_map"):
		vehicle_system.call("notify_map", id)
	elif vehicle_system and vehicle_system.has_method("sync_world_visibility"):
		# Preview / restore must still show or hide already-preloaded city
		# vehicles with the city world, without swapping occupancy / current_map.
		vehicle_system.call("sync_world_visibility")
	if (not in_room) and vehicle_system and vehicle_system.has_method("warmup_city"):
		vehicle_system.call("warmup_city")



func _preload_runtime_assets() -> void:
	## 0.4.06：游戏一打开就把手术器械、载具、武器、肠材质等重资源载入，避免玩到一半卡顿。
	var n := 0
	for p in STARTUP_ASSETS:
		if ResourceLoader.exists(p):
			load(p)
			n += 1
	n += _preload_dir("res://assets/weapons/")
	n += _preload_dir("res://assets/surgery/")
	n += _preload_dir("res://assets/organs/")
	assets_preloaded = n
	print("game_root: preloaded ", n, " startup assets")


func _preload_dir(dir: String) -> int:
	var n := 0
	if not dir.ends_with("/"):
		dir += "/"
	if not DirAccess.dir_exists_absolute(dir):
		return 0
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name.begins_with("."):
			name = d.get_next()
			continue
		var path := dir + name
		if d.current_is_dir():
			n += _preload_dir(path)
		else:
			var ext := name.get_extension().to_lower()
			if ext in ["glb", "gltf", "tscn", "tres", "png", "jpg", "webp", "gdshader", "res", "mesh", "material"]:
				if ResourceLoader.exists(path):
					load(path)
					n += 1
		name = d.get_next()
	d.list_dir_end()
	return n


func _warmup_city_defaults() -> void:
	if vehicle_system and vehicle_system.has_method("warmup_city"):
		vehicle_system.call("warmup_city")


func _warmup_city_at_startup() -> void:
	## Game-open path: city collisions (if not already built) and default
	## vehicles (airport car, runway fighters, etc.) so opening the map the
	## first time does not hitch on this load. Does not change current_map
	## or hide the home exam bed. Map preview still uses notify_vehicles=false.
	if _city and _city.has_method("ensure_collisions"):
		_city.call("ensure_collisions")
	if vehicle_system and vehicle_system.has_method("warmup_city"):
		await vehicle_system.warmup_city()


func set_city_colliders_enabled(enabled: bool) -> void:
	_set_colliders_enabled(_city, enabled)


## 光照 / 环境 / 雾按地图切换（scripts/lighting_rig.gd：房间 = 网页 StudioLights，城市 = CityLights + WorldClip 雾）。
func _set_city_env(on: bool) -> void:
	if _lighting and _lighting.has_method("set_map"):
		_lighting.call("set_map", "city" if on else "room")


## 切换地图并传送到出生点。保持当前模式（展示互动 / 角色控制）。
func switch_map(id: String, spawn_i: int = 0) -> void:
	var m := _map_def(id)
	var spawns: Array = m["spawns"]
	var s: Dictionary = spawns[clampi(spawn_i, 0, spawns.size() - 1)]
	close_overhead(false)
	# Leave any occupied vehicle / exam bed behind; the destination place
	# call puts the player down standing and walkable.
	if vehicle_system and vehicle_system.has_method("release_occupancy"):
		vehicle_system.call("release_occupancy")
	_player.reset_swim()
	npc_spawner.social.depart()
	companion_system.depart()
	_clear_living_clones()
	current_map = str(m["id"])
	_apply_map_visibility(current_map)
	_sync_corpse_maps()
	if current_map == "room":
		_place_player(Vector3(float(s["x"]), 0.0, float(s["z"])), float(s["yaw"]))
	else:
		await _place_on_ground(float(s["x"]), float(s["z"]), float(s["yaw"]))
	if current_map == "room" and (not companion_system.members.is_empty() or npc_spawner.social.count() > 0):
		await get_tree().physics_frame
		await get_tree().physics_frame
	companion_system.arrive()
	npc_spawner.social.arrive()
	print("game_root: map=", current_map, " spawn=", s["label"], " pos=", _player.global_position)
	_hud.call("sync")


func _place_player(p: Vector3, yaw: float) -> void:
	_player.global_position = p
	_player.velocity = Vector3.ZERO
	_player.call("set_facing", yaw)
	_restore_player_collision()
	_player.reset_physics_interpolation()


func _restore_player_collision() -> void:
	if _player == null:
		return
	if _player.collision_layer == 0:
		_player.collision_layer = _player_col_layer
	if _player.collision_mask == 0:
		_player.collision_mask = _player_col_mask


## 向下射线找可站立的地面（跳过天花板 / 朝下的表面）。
## 新建 / 刚启用的碰撞体要等一个物理帧才进入空间。
func ground_at(x: float, z: float, top: float = 320.0) -> Variant:
	if _player == null:
		return null
	var space := get_world_3d().direct_space_state
	var from_y := top
	var exclude: Array = [_player.get_rid()]
	for _i in 12:
		if from_y <= -59.0:
			return null
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, -60.0, z), 1)
		q.exclude = exclude
		q.hit_from_inside = false
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return null
		var pos: Vector3 = hit["position"]
		var nrm: Vector3 = hit.get("normal", Vector3.UP)
		# A floor / ramp faces mostly up. Ceilings and undersides face down.
		if nrm.dot(Vector3.UP) >= 0.5:
			return pos
		# Step just below this hit so the next ray starts inside / past a
		# thick ceiling slab and continues toward the real floor.
		from_y = pos.y - 0.03
	return null


func _place_on_ground(x: float, z: float, yaw: float, top: float = 320.0) -> void:
	_busy = true
	_player.set_physics_process(false)
	# Stay out of the physics world while we wait for the new map's
	# colliders; otherwise the capsule sits at the old coordinates
	# (e.g. the room origin) inside city geometry for two frames.
	_player.collision_layer = 0
	_player.collision_mask = 0
	_player.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	var g: Variant = ground_at(x, z, top)
	var y: float = (g as Vector3).y if g != null else 2.0
	_place_player(Vector3(x, y + 0.02, z), yaw)
	_player.set_physics_process(true)
	_player.set("input_locked", false)
	_busy = false


# ------------------------------------------------------------------ overhead map（网页 CityMapPanel）

func open_overhead() -> void:
	if settings and (not settings.core_value("map_overhead") or (current_map == "room" and not settings.core_value("map_room_preview"))):
		return
	if map_view.is_open:
		return
	if current_map == "room":
		# 网页：在家打开地图时显示城市、以城市出生点为中心
		_overhead_preview = true
		_apply_map_visibility("city", false)
	var s: Dictionary = _map_def("city")["spawns"][0]
	var center := _player.global_position if current_map == "city" else Vector3(float(s["x"]), 0.0, float(s["z"]))
	_player.set("input_locked", true)
	_player.set_physics_process(false)
	map_view.open(center, _player.global_position if current_map == "city" else center)
	_hud.call("set_overhead", true)


func close_overhead(restore: bool = true) -> void:
	if not map_view.is_open:
		return
	map_view.close()
	map_view.set_marker(null)
	if _overhead_preview and restore:
		_apply_map_visibility("room", false)
	_overhead_preview = false
	_player.set("input_locked", false)
	_player.set_physics_process(true)
	_hud.call("set_overhead", false)


## 网页「传送」：到选点（城市）。
func overhead_teleport() -> void:
	if not map_view.is_open or map_view.marker == null or (settings and not settings.core_value("map_click_teleport")):
		return
	var p: Vector3 = map_view.marker
	_overhead_preview = false
	close_overhead(false)
	if vehicle_system and vehicle_system.has_method("release_occupancy"):
		vehicle_system.call("release_occupancy")
	npc_spawner.social.depart()
	companion_system.depart()
	current_map = "city"
	_apply_map_visibility("city")
	_sync_corpse_maps()
	# Keep the capsule locked until it is sitting on the destination floor.
	_player.set("input_locked", true)
	_player.set_physics_process(false)
	await _place_on_ground(p.x, p.z, float(_player.get("_body_logic_yaw")), p.y + 3.0)
	companion_system.arrive()
	npc_spawner.social.arrive()
	_hud.call("sync")


## 网页「回家」
func overhead_go_home() -> void:
	close_overhead(false)
	switch_map("room", 0)


func _set_colliders_enabled(root: Node, enabled: bool) -> void:
	var bodies: Array = root.find_children("*", "StaticBody3D", true, false)
	if root is StaticBody3D:
		bodies.append(root)
	for body in bodies:
		for cs in body.get_children():
			if cs is CollisionShape3D:
				(cs as CollisionShape3D).disabled = not enabled


# ------------------------------------------------------------------ 分身

func clone_count() -> int:
	var n := 0
	for c in _clones_root.get_children():
		if not c.is_queued_for_deletion():
			n += 1
	return n


func get_clones() -> Array:
	return _clones_root.get_children().filter(func(c): return not c.is_queued_for_deletion())


func all_organ_rigs() -> Array:
	var out: Array = []
	if _player and _player.has_method("get_organs"):
		var po: Node = _player.call("get_organs")
		if po:
			out.append(po)
	for c in get_clones():
		if c and c.has_method("get_organs"):
			var co: Node = c.call("get_organs")
			if co:
				out.append(co)
	return out


## t197u：全局透视操作的作用目标。当前控制的身体若透视独立（新放置的分身被附身），只作用于它自己；
## 否则作用于当前身体和所有非独立的身体，跳过透视独立的分身。
func xray_targets() -> Array:
	var cur: Node = _player.call("get_organs") if _player and _player.has_method("get_organs") else null
	var out: Array = []
	if cur != null and "xray_independent" in cur and bool(cur.get("xray_independent")):
		out.append(cur)
		return out
	for o in all_organ_rigs():
		if o == null:
			continue
		if o != cur and "xray_independent" in o and bool(o.get("xray_independent")):
			continue
		out.append(o)
	return out


func apply_xray_enabled(on: bool) -> void:
	for o in xray_targets():
		if o and o.has_method("set_xray_enabled"):
			o.call("set_xray_enabled", on)
		# 0.4.58：设置里直接开关「腹部透视」= 离开内脏模式。
		if o and o.has_method("set_viscera_only"):
			o.call("set_viscera_only", false)


func apply_xray_amount(v: float) -> void:
	for o in xray_targets():
		if o and o.has_method("set_xray_amount"):
			o.call("set_xray_amount", v)


func apply_show_organs(on: bool) -> void:
	for o in all_organ_rigs():
		if o and o.has_method("set_show_organs"):
			o.call("set_show_organs", on)


## 0.4.58（GB-33）：X 键 / 透视按钮四态循环：
## 1 透视+路径 → 2 不透视 → 0 透视·不显示路径 → 3 内脏模式 → 1 …
## 0/1/2 沿用 0.4.51 编号；3 = 内脏模式（隐藏身体表层，只显示不透明内脏，默认不显示路线）。
## 状态由 viscera_only + xray_enabled + gut_route_enabled 推出（设置里的「腹部透视」和「透视显示肠道路线」开关随之同步）。
const XRAY_MODE_NEXT := {1: 2, 2: 0, 0: 3, 3: 1}


func xray_mode_of(org: Node) -> int:
	if org == null:
		return 2
	if "viscera_only" in org and bool(org.get("viscera_only")):
		return 3
	if not bool(org.get("xray_enabled")):
		return 2
	return 1 if bool(org.get("gut_route_enabled")) else 0


func apply_xray_mode(mode: int) -> void:
	if mode < 0 or mode > 3:
		mode = posmod(mode, 4)
	if mode == 3 and settings and not settings.core_value("xray_viscera_mode"):
		return
	var vis := mode == 3
	var on := mode != 2
	for o in xray_targets():
		if o == null:
			continue
		if o.has_method("set_viscera_only"):
			o.call("set_viscera_only", vis)
		if vis:
			# 内脏模式：身体表层整体隐藏，透视开关本身不动；路线默认关。
			if o.has_method("set_gut_route_enabled"):
				o.call("set_gut_route_enabled", false)
			continue
		if o.has_method("set_xray_enabled"):
			o.call("set_xray_enabled", on)
		if o.has_method("set_gut_route_enabled") and mode != 2:
			o.call("set_gut_route_enabled", mode == 1)
	if _hud and _hud.has_method("sync_xray_ui"):
		_hud.call("sync_xray_ui")


func cycle_xray_mode() -> void:
	var org: Node = _player.call("get_organs") if _player and _player.has_method("get_organs") else null
	if org == null:
		return
	var next: int = XRAY_MODE_NEXT.get(xray_mode_of(org), 1)
	if next == 3 and settings and not settings.core_value("xray_viscera_mode"):
		next = 1
	apply_xray_mode(next)
	apply_xray_amount(float(org.get("xray_amount")))
	if org.get("show_organs") != null:
		apply_show_organs(bool(org.get("show_organs")))


func toggle_xray() -> void:
	var org: Node = _player.call("get_organs") if _player and _player.has_method("get_organs") else null
	if org == null:
		return
	org.call("toggle_xray")
	# 尸体分身不再从本体逐帧同步，这里把透视开关同步到所有脏器（含布娃娃尸体）。
	apply_xray_enabled(bool(org.get("xray_enabled")))
	apply_xray_amount(float(org.get("xray_amount")))
	if org.get("show_organs") != null:
		apply_show_organs(bool(org.get("show_organs")))


## 视线（当前相机中心射线）所指的地面位置；没打到东西就取前方 3m 再向下找地面。
func clone_spawn_point() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	var o := cam.global_position
	var d := -cam.global_transform.basis.z
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(o, o + d * 40.0, 1)
	q.exclude = [_player.get_rid()]
	var hit := space.intersect_ray(q)
	var p: Vector3 = o + d * 3.0
	if not hit.is_empty():
		p = hit["position"]
		var n: Vector3 = hit["normal"]
		if n.y < 0.6:
			# 打到墙：退回到墙前 0.35m
			p += n * 0.35
	# 向下找地面
	var q2 := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, p + Vector3.DOWN * 30.0, 1)
	q2.exclude = [_player.get_rid()]
	var g := space.intersect_ray(q2)
	if not g.is_empty():
		p = g["position"]
	else:
		p.y = _player.global_position.y
	return p


## 菜单「创建分身」：返回 HUD 提示文字。
func spawn_clone(at: Variant = null) -> String:
	if clone_count() >= CLONE_MAX:
		return "分身已达上限（%d 个），先「清除所有分身」" % CLONE_MAX
	var p: Vector3 = at if at != null else clone_spawn_point()
	var c := CloneDollScript.new()
	c.name = "Clone%d" % (Time.get_ticks_msec() % 100000)
	c.set("source_player", _player)
	c.set("spawn_map", current_map)
	c.position = _clones_root.to_local(p)
	_clones_root.add_child(c)
	companion_system.register(c)
	var cam := get_viewport().get_camera_3d()
	var to := cam.global_position - p if cam else Vector3.BACK
	to.y = 0.0
	var yaw := atan2(to.x, to.z) if to.length_squared() > 1e-6 else 0.0
	c.global_transform = Transform3D(Basis(Vector3.UP, yaw), p)
	# t197u：新放置的分身默认关闭透视，且透视独立（不继承主角 / 其他分身当前的透视）。
	var co: Node = c.call("get_organs") if c.has_method("get_organs") else null
	if co:
		co.set("xray_independent", true)
		for key in ORGAN_PREFERENCES:
			if settings.core_overrides().has(key):
				_apply_organ_preference(co, key)
		if co.has_method("set_xray_enabled"):
			co.call("set_xray_enabled", false)
		if co.has_method("set_viscera_only"):
			co.call("set_viscera_only", false)
	var n := clone_count()
	print("game_root: clone #", n, " at ", p)
	return "已创建分身 %d / %d" % [n, CLONE_MAX]


func nearby_exam_bed() -> Node:
	if vehicle_system == null:
		return null
	var occ = vehicle_system.get("occupied")
	if occ and str(vehicle_system.call("kind_of", occ)) == "exam_bed":
		return occ
	var near = vehicle_system.get("nearest")
	if near and str(vehicle_system.call("kind_of", near)) == "exam_bed":
		return near
	return null


func can_place_clone_on_bed(bed: Node = null) -> bool:
	if vehicle_system and vehicle_system.has_method("can_place_clone_on_bed"):
		return bool(vehicle_system.call("can_place_clone_on_bed", bed))
	var b := bed if bed else nearby_exam_bed()
	return b != null


func place_clone_on_bed(bed: Node = null) -> String:
	var b := bed if bed else nearby_exam_bed()
	if b == null:
		return "请先对准检查床"
	if not can_place_clone_on_bed(b):
		return "这张检查床已经有人"
	# 优先把已有、未占用的分身放上去；没有就新建一个。
	var c: Node = null
	for ex in get_clones():
		if not companion_system.idle(ex) or companion_system.interacting_with(ex):
			continue
		c = ex
		if not ex.companion:
			break
	var created := false
	if c == null:
		if clone_count() >= CLONE_MAX:
			return "分身已达上限（%d 个）" % CLONE_MAX
		var msg := spawn_clone(b.call("seat_global") if b.has_method("seat_global") else b.global_position)
		if clone_count() < 1:
			return msg
		for ex2 in get_clones():
			if ex2.has_method("is_on_exam_bed") and bool(ex2.call("is_on_exam_bed")):
				continue
			if ex2.has_method("is_dead") and bool(ex2.call("is_dead")):
				continue
			c = ex2
		created = true
		if c == null:
			return msg
	if c.has_method("place_on_exam_bed"):
		if not bool(c.call("place_on_exam_bed", b)):
			return "无法让分身使用检查床"
	if vehicle_system:
		vehicle_system.call("_update_nearest")
		vehicle_system.emit_signal("proximity_changed", vehicle_system.get("nearest"), false)
	return "分身已躺上检查床" if not created else "已创建分身并放到检查床上"


func clone_on_nearby_bed() -> Node:
	var b := nearby_exam_bed()
	if b == null or vehicle_system == null:
		return null
	if vehicle_system.has_method("exam_bed_with_clone"):
		return vehicle_system.call("exam_bed_with_clone", b)
	return null


func surgery_subject() -> Node:
	# 进行中的手术优先。
	if _player and _player.has_method("get_surgery"):
		var ps: Node = _player.call("get_surgery")
		if ps and bool(ps.call("is_active")):
			return _player
	for c in get_clones():
		if c and c.has_method("get_surgery"):
			var cs: Node = c.call("get_surgery")
			if cs and bool(cs.call("is_active")):
				return c
	# t99u：进行中的阴道互动会话的对象其次（会话里切手术 / 工具都作用在同一具身体上）。
	var pvm := _player_vagina()
	if pvm and bool(pvm.call("is_active")) and pvm.has_method("get_subject"):
		var vh: Node = pvm.call("get_subject")
		if vh and is_instance_valid(vh):
			return vh
	# 玩家自己躺在床上时操作本体；否则操作附近床上的分身。
	if _player and str(_player.get("occupancy")) == "exam_bed":
		return _player
	var clone := clone_on_nearby_bed()
	if clone:
		return clone
	return _player


func surgery_system_of(host: Node = null) -> Node:
	var h := host if host else surgery_subject()
	if h and h.has_method("get_surgery"):
		return h.call("get_surgery")
	return null


## t117u：内窥镜进行中不允许再进手术 / 阴道互动（先退出内窥镜）。
func _endoscope_on() -> bool:
	return _player != null and _player.has_method("endoscope_active") and bool(_player.call("endoscope_active"))


## t147u：保持在阴道里的内窥镜占着阴道撑开通道 → 先取出才能进阴道互动。
func _endoscope_blocks_vagina() -> bool:
	if _player == null or not _player.has_method("get_endoscope"):
		return false
	var em: Node = _player.call("get_endoscope")
	return em != null and em.has_method("blocks_vagina_mode") and bool(em.call("blocks_vagina_mode"))


func can_toggle_surgery() -> bool:
	if _endoscope_on():
		return false
	var host := surgery_subject()
	if host == null:
		return false
	var surg := surgery_system_of(host)
	if surg and bool(surg.call("is_active")):
		return true
	if host == _player and str(_player.get("occupancy")) == "exam_bed":
		return true
	if host != _player and host.has_method("is_on_exam_bed") and bool(host.call("is_on_exam_bed")):
		# 靠近床上的分身即可。
		return nearby_exam_bed() != null
	return false


func toggle_surgery() -> bool:
	if _endoscope_on():
		return false
	if not can_toggle_surgery() and can_enter_body_mode_from_observe():
		return enter_mode_from_observe("surgery")
	var host := surgery_subject()
	var surg := surgery_system_of(host)
	if surg == null:
		return false
	surg.call("toggle")
	return bool(surg.call("is_active")) if surg.has_method("is_active") else true


func _player_vagina() -> Node:
	if _player and _player.has_method("get_vagina_mode"):
		return _player.call("get_vagina_mode")
	return null


## t99u：阴道互动会话控制器只有一个（挂在受控角色上，负责镜头 / 工具栏），
## 互动对象（subject）可以是受控角色自己或检查床上的分身；身体状态全在各自的 OrganRig / SurgerySystem 里。
## 控制器正在给别的身体做会话时，对这个 host 返回 null。
func vagina_mode_of(host: Node = null) -> Node:
	var h := host if host else surgery_subject()
	if h == null:
		return null
	var vm := _player_vagina()
	if h != _player and h.is_in_group("clone_dolls"):
		if vm == null:
			return null
		if bool(vm.call("is_active")) and vm.has_method("is_subject") and not bool(vm.call("is_subject", h)):
			return null
		return vm
	if h == _player:
		if vm and bool(vm.call("is_active")) and vm.has_method("is_subject") and not bool(vm.call("is_subject", h)):
			return null
		return vm
	if h.has_method("get_vagina_mode"):
		return h.call("get_vagina_mode")
	return null


func can_toggle_vagina() -> bool:
	if _endoscope_on() or _endoscope_blocks_vagina():
		return false
	var host := surgery_subject()
	if host == null:
		return false
	var vm := vagina_mode_of(host)
	if vm and bool(vm.call("is_active")):
		return true
	if host == _player and str(_player.get("occupancy")) == "exam_bed":
		return true
	if host != _player and host.has_method("is_on_exam_bed") and bool(host.call("is_on_exam_bed")):
		return nearby_exam_bed() != null
	return false


func toggle_vagina() -> bool:
	# 进行中的会话（无论对象是谁）再按一次 = 退出。
	var pvm := _player_vagina()
	if pvm and bool(pvm.call("is_active")):
		pvm.call("exit")
		return false
	if _endoscope_on() or _endoscope_blocks_vagina():
		return false
	if not can_toggle_vagina() and can_enter_body_mode_from_observe():
		return enter_mode_from_observe("vagina")
	var host := surgery_subject()
	var vm := vagina_mode_of(host)
	if vm == null:
		return false
	if vm.has_method("set_subject"):
		vm.call("set_subject", host)
	vm.call("toggle")
	return bool(vm.call("is_active"))


## ---- T-11 / T-15：角色观察视角（展示模式、站在地上）也能直接进入阴道互动 / 手术 ----
## T-15：不再自动躺到检查床上，直接以当前站姿进入；镜头 / 工具 / 取出 / 悬垂物理都按当前姿态计算。
## 退出后回到观察视角。人在检查床上时仍走原来的检查床路径。
var _observe_mode_pending: String = ""


func can_enter_body_mode_from_observe() -> bool:
	if _player == null or vehicle_system == null:
		return false
	if _endoscope_on():
		return false
	if _player.has_method("is_dead") and bool(_player.call("is_dead")):
		return false
	if not bool(_player.call("is_display_mode")):
		return false
	if map_view and map_view.is_open:
		return false
	if vehicle_system.get("occupied") != null:
		return false
	if str(_player.get("occupancy")) != "":
		return false
	if _player.has_method("is_ragdoll") and bool(_player.call("is_ragdoll")):
		return false
	var ps := surgery_system_of(_player)
	if ps and bool(ps.call("is_active")):
		return false
	var pv := _player_vagina()
	if pv and bool(pv.call("is_active")):
		return false
	return true


func enter_mode_from_observe(mode: String) -> bool:
	if not can_enter_body_mode_from_observe():
		return false
	if mode == "vagina":
		var vm := vagina_mode_of(_player)
		if vm and vm.has_method("set_subject"):
			vm.call("set_subject", _player)
		return vm != null and vm.has_method("enter_standing") and bool(vm.call("enter_standing"))
	if mode == "surgery":
		var surg := surgery_system_of(_player)
		return surg != null and surg.has_method("enter_surgery_standing") and bool(surg.call("enter_surgery_standing"))
	return false


## 是否正以站姿（不在检查床上）进行手术 / 阴道互动。
func body_mode_standing() -> bool:
	var ps := surgery_system_of(_player) if _player else null
	if ps and bool(ps.call("is_active")) and bool(ps.get("standing_session")):
		return true
	var pv := _player_vagina()
	return pv != null and bool(pv.call("is_active")) and bool(pv.get("standing_session"))


func observe_mode_pending() -> String:
	return _observe_mode_pending


## 菜单「清除所有分身」
func clear_clones() -> String:
	var n := 0
	for c in _clones_root.get_children():
		if c.is_queued_for_deletion():
			continue
		if c.has_method("leave_exam_bed"):
			c.call("leave_exam_bed")
		_clones_root.remove_child(c)
		c.queue_free()
		n += 1
	return "已清除 %d 个分身" % n if n > 0 else "当前没有分身"


func _clear_living_clones() -> void:
	if _clones_root == null:
		return
	for c in _clones_root.get_children():
		if c.is_queued_for_deletion():
			continue
		if c.has_method("is_dead") and bool(c.call("is_dead")):
			continue
		if c.companion:
			continue
		_clones_root.remove_child(c)
		c.queue_free()


func _sync_corpse_maps() -> void:
	if _clones_root == null:
		return
	for c in _clones_root.get_children():
		if c.is_queued_for_deletion():
			continue
		if not (c.has_method("is_dead") and bool(c.call("is_dead"))):
			continue
		var on := str(c.get("spawn_map")) == current_map
		if c.has_method("set_map_active"):
			c.call("set_map_active", on)
		else:
			c.visible = on
