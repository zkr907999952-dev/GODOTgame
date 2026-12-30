extends Node
## 少量持久化设置（user://settings.cfg）。
const PATH := "user://settings.cfg"

signal changed
signal core_setting_changed(key: String)

# 分组、中文标签、默认值，以及数值设置的最小值、最大值、步长。
const CORE_SETTINGS := {
	"player_move": ["locomotion", "地面移动", true],
	"player_jump": ["locomotion", "地面跳跃", true],
	"player_crouch": ["locomotion", "允许主动蹲下", true],
	"player_prone": ["locomotion", "允许主动匍匐", true],
	"player_sprint": ["locomotion", "冲刺", true],
	"player_accel": ["locomotion", "地面加速度系数", 12.0, 4.0, 24.0, 0.1],
	"player_air_accel": ["locomotion", "空中加速度系数", 3.4, 0.0, 12.0, 0.1],
	"player_friction": ["locomotion", "地面制动系数", 6.4, 1.0, 15.0, 0.1],
	"player_jump_buffer": ["locomotion", "跳跃输入缓冲（秒）", 0.14, 0.02, 0.4, 0.01],
	"player_coyote_time": ["locomotion", "离地跳跃宽限（秒）", 0.14, 0.0, 0.4, 0.01],
	"player_walk_scale": ["locomotion", "步行速度倍率", 1.0, 0.25, 3.0, 0.05],
	"player_sprint_scale": ["locomotion", "冲刺速度倍率", 1.0, 0.25, 3.0, 0.05],
	"player_crouch_scale": ["locomotion", "蹲行速度倍率", 1.0, 0.25, 3.0, 0.05],
	"player_prone_scale": ["locomotion", "匍匐速度倍率", 1.0, 0.25, 3.0, 0.05],
	"player_ads_scale": ["locomotion", "瞄准步行速度倍率", 1.0, 0.25, 3.0, 0.05],
	"player_jump_scale": ["locomotion", "跳跃初速度倍率", 1.0, 0.25, 2.0, 0.05],
	"player_gravity_scale": ["locomotion", "角色重力倍率", 1.0, 0.25, 3.0, 0.05],
	"breath_amp": ["secondary", "呼吸幅度", 0.28, 0.0, 0.6, 0.01],
	"breath_speed": ["secondary", "呼吸速度", 0.3, 0.0, 1.0, 0.01],
	"blink_rate": ["secondary", "眨眼频率（次/分）", 21.0, 4.0, 45.0, 1.0],
	"hair_damp": ["secondary", "头发阻尼", 0.01, 0.0, 0.3, 0.01],
	"parkour": ["parkour", "跑酷系统", true],
	"parkour_vault": ["parkour", "翻越矮障碍", true],
	"parkour_mantle": ["parkour", "撑上平台", true],
	"parkour_hang": ["parkour", "抓挂边缘", true],
	"parkour_climb": ["parkour", "悬挂攀上", true],
	"parkour_shimmy": ["parkour", "悬挂横移", true],
	"parkour_roll": ["parkour", "落地翻滚", true],
	"parkour_roll_height": ["parkour", "触发翻滚落差（米）", 3.5, 1.0, 8.0, 0.1],
	"player_swim": ["swimming", "游泳", true],
	"player_dive": ["swimming", "潜水", true],
	"swim_leap": ["swimming", "跃出水面", true],
	"swim_freestyle": ["swimming", "自由泳", true],
	"swim_speed": ["swimming", "蛙泳与潜泳速度（米/秒）", 2.05, 0.5, 6.0, 0.05],
	"swim_fast_speed": ["swimming", "自由泳速度（米/秒）", 3.3, 0.5, 8.0, 0.05],
	"swim_leap_speed": ["swimming", "出水初速度（米/秒）", 9.2, 5.0, 16.0, 0.1],
	"player_damage": ["health", "玩家承受伤害", true],
	"player_hit_reaction": ["health", "玩家受击动作", true],
	"player_death_ragdoll": ["health", "玩家死亡布娃娃", true],
	"player_max_hp": ["health", "玩家生命值上限", 1000.0, 25.0, 2000.0, 1.0],
	"player_damage_scale": ["health", "玩家承伤倍率", 1.0, 0.1, 3.0, 0.05],
	"camera_fp_fov": ["camera", "第一人称视野（°）", 62.0, 45.0, 95.0, 1.0],
	"camera_tp_fov": ["camera", "观察镜头视野（°）", 34.0, 20.0, 75.0, 1.0],
	"camera_observe_collision": ["camera", "观察镜头防穿墙", true],
	"camera_collision": ["camera", "第一人称与肩后镜头防穿墙", true],
	"camera_melee_fov": ["camera", "近战视野冲击", true],
	"camera_ots_fov": ["camera", "肩后视角视野（°）", 68.0, 45.0, 100.0, 1.0],
	"camera_ots_ads_fov": ["camera", "肩后瞄准视野（°）", 47.0, 25.0, 75.0, 1.0],
	"organ_pointer_tools": ["interaction", "腹部指针工具", true],
	"pair_access": ["companions", "允许双人互动", true],
	"companion_wander": ["companions", "伙伴闲逛", true],
	"companion_speed_scale": ["companions", "伙伴地面跟随速度倍率", 1.0, 0.5, 1.5, 0.05],
	"endoscope_access": ["interaction", "允许开启内窥镜", true],
	"vagina_mode_access": ["interaction", "允许进入阴道互动", true],
	"corpse_drag": ["interaction", "拖动尸体", true],
	"weapon_tracer": ["combat", "弹道拖尾", true],
	"melee_damage_scale": ["combat", "近战伤害倍率", 1.0, 0.1, 3.0, 0.05],
	"weapon_flash": ["combat", "枪口闪焰", true],
	"weapon_flash_light": ["combat", "枪口照明", true],
	"weapon_shells": ["combat", "抛出弹壳", true],
	"weapon_recoil_scale": ["combat", "枪械镜头后坐倍率", 1.0, 0.0, 2.0, 0.05],
	"vehicle_handbrake": ["vehicle", "跑车手刹", true],
	"vehicle_auto_gear": ["vehicle", "战机自动起落架", true],
	"vehicle_nitro": ["vehicle", "跑车氮气加速", true],
	"vehicle_afterburner": ["vehicle", "战机加力", true],
	"vehicle_gear": ["vehicle", "允许切换起落架", true],
	"vehicle_engine_scale": ["vehicle", "跑车引擎功率倍率", 1.0, 0.5, 1.5, 0.05],
	"vehicle_thrust_scale": ["vehicle", "战机推力倍率", 1.0, 0.5, 1.5, 0.05],
	"weather_thunder_db": ["weather", "雷声音量（分贝）", -8.0, -40.0, 0.0, 1.0],
	"graphics_water_splashes": ["graphics", "水花特效", true],
	"graphics_water_splash_scale": ["graphics", "水花尺寸倍率", 1.0, 0.25, 2.0, 0.05],
	"graphics_clouds": ["graphics", "近景立体云", true],
	"graphics_lens": ["graphics", "阳光镜头光效", true],
	"graphics_mirror": ["graphics", "房间实时镜面", true],
	"weapon_fire": ["combat", "玩家枪械开火", true],
	"melee_punch": ["combat", "出拳", true],
	"melee_kick": ["combat", "踢击", true],
	"npc_chat": ["npc_life", "路人聊天", true],
	"npc_rest": ["npc_life", "路人沙滩休息", true],
	"npc_idle_actions": ["npc_life", "路人站姿闲置动作", true],
	"npc_swim": ["npc_life", "路人下水游泳", true],
	"npc_wanted": ["npc_wanted", "通缉追捕", true],
	"npc_flee": ["npc_life", "路人逃跑", true],
	"npc_surrender": ["npc_life", "路人举手投降", true],
	"npc_panic_spread": ["npc_life", "恐慌在人群中传播", true],
	"npc_peer_avoid": ["npc_life", "路人相互避让", true],
	"npc_bump": ["npc_life", "路人受碰后退", true],
	"npc_death_ragdoll": ["npc_life", "路人死亡布娃娃", true],
	"npc_vehicle_ragdoll": ["npc_life", "路人撞倒布娃娃", true],
	"npc_flee_speed": ["npc_life", "路人逃跑峰值速度（米/秒）", 4.4, 2.0, 8.0, 0.1],
	"npc_surrender_time": ["npc_life", "举手持续时间（秒）", 3.0, 0.5, 10.0, 0.1],
	"police_fire": ["npc_police", "警察开火", true],
	"police_reload": ["npc_police", "警察换弹", true],
	"police_reinforce": ["npc_police", "警察自动增援", true],
	"police_retreat": ["npc_police", "警察伤重或缺弹撤退", true],
	"police_reload_time": ["npc_police", "警察换弹耗时（秒）", 2.0, 0.5, 8.0, 0.1],
	"vehicle_peer_collision": ["vehicle", "载具之间碰撞", true],
	"clock_progress": ["weather", "昼夜时间流逝", true],
	"weather_rain": ["weather", "雨滴粒子", true],
	"weather_snow": ["weather", "雪花粒子", true],
	"weather_rings": ["weather", "地面雨圈", true],
	"graphics_key_shadows": ["graphics", "主光源阴影", true],
	"weather_precip_fx": ["weather", "雨雪粒子与地面雨圈", true],
	"weather_thunder": ["weather", "雷声", true],
	"graphics_msaa": ["graphics", "三维抗锯齿（2× MSAA）", true],
	"xray_viscera_mode": ["xray", "允许切换到内脏专视", true],
	"surgery_access": ["organs", "允许进入手术模式", true],
	"surgery_cut_speed": ["organs", "切割动画速度倍率", 1.0, 0.25, 3.0, 0.05],
	"surgery_standing": ["organs", "允许站姿手术", true],
}

var _core_values := {}


# 运行时控制器共享覆盖值；写入统一经过 set_core_value。
func core_overrides() -> Dictionary:
	return _core_values


func core_value(key: String) -> Variant:
	return _core_values.get(key, CORE_SETTINGS[key][2])


func _core_normalize(key: String, value: Variant) -> Variant:
	var definition: Array = CORE_SETTINGS[key]
	if definition.size() == 3:
		return value if value is bool else definition[2]
	if not (value is float or value is int) or not is_finite(float(value)):
		return definition[2]
	var low: float = definition[3]
	var high: float = definition[4]
	var normalized := clampf(low + snappedf(float(value) - low, definition[5]), low, high)
	return definition[2] if is_equal_approx(normalized, definition[2]) else normalized


func set_core_value(value: Variant, key: String) -> void:
	if not CORE_SETTINGS.has(key):
		return
	var normalized: Variant = _core_normalize(key, value)
	if normalized == core_value(key):
		return
	_core_values[key] = normalized
	save_cfg(false)
	core_setting_changed.emit(key)

var menu_roomy := true
var menu_collapsible := true
var menu_scroll_width := 34
var menu_spacing := 10

var default_third_person := false
var ots_distance := 2.4

var bullet_cam_enabled: bool = true
var bullet_cam_chance: float = 0.20  # 0..1
## PC 鼠标视角灵敏度（弧度 / 像素）。默认保持原值。
var mouse_sensitivity: float = 0.0025
## 手机划屏视角灵敏度（弧度 / 像素）。默认明显高于鼠标，接近主流手机 FPS。
const TOUCH_LOOK_DEFAULT := 0.014
const TOUCH_LOOK_LEGACY_DEFAULT := 0.009
var touch_look_sensitivity: float = TOUCH_LOOK_DEFAULT
## 举枪瞄准：true = 切换，false = 长按。手机默认切换。
var ads_toggle: bool = true
## 无限备弹：备弹显示为 ∞，弹匣打空后仍需换弹，换弹不消耗备弹。默认开启。
var infinite_reserve: bool = true
## 武器无需换弹：弹匣不会打空，开火不必做换弹动作。与无限备弹独立。
var no_reload: bool = false
var npc_auto_spawn := true
var npc_threats := true
var npc_crowd := true
var npc_decals := true
var npc_police := true
var npc_wanted_map := true
var npc_police_rate := 2.0
var npc_police_spread := 4.0
var npc_police_delay := 0.8
var npc_police_damage := 8
var npc_police_reserve := 60
var npc_police_cap := 6
var npc_police_interval := 8.0
var npc_wanted_radius := 90
var npc_wanted_cooldown := 15.0
var npc_wanted_shrink := 6.0
var npc_vision := true
var npc_vision_angle := 60
var npc_vision_distance := 30
var npc_night_vision := true
var npc_vehicle_hits := true
var npc_vehicle_dodge := true
var npc_vehicle_damage_scale := 1.0
var npc_dodge_min_speed := 4.0
var npc_dodge_prediction_time := 1.5
var npc_night_vision_scale := 0.55
var npc_awareness_radius := 3.0
var npc_damage := true
var npc_heatmap := false
var npc_male_ratio := 1
var npc_female_ratio := 8
var npc_population_cap := 24
var city_ao_enabled := true
var volumetric_light_enabled := true
var night_atmosphere_enabled := true
var city_bloom_enabled := true
var terrain_detail_enabled := true
var surface_pbr_enabled := true
var city_lights_enabled := true
var night_brightness := 1.0
var city_light_quality := 1
var neon_glow_enabled := true
## 3D 渲染分辨率倍率（0 = 按平台默认：手机 75%，PC 100%）。只缩放 3D，不影响 HUD 点击。
var render_scale: float = 0.0
## UI 缩放（0 = 按平台默认：手机 80%，PC 100%）。50%..150%，步进 5%。
## 通过 Window.content_scale_factor 缩放全部 HUD / 触屏按键 / 菜单 / 断面图窗口，不影响 3D 分辨率。
const UI_SCALE_MIN := 0.50
const UI_SCALE_MAX := 1.50
const UI_SCALE_STEP := 0.05
const UI_SCALE_DEFAULT_MOBILE := 0.80
const UI_SCALE_DEFAULT_PC := 1.00
var ui_scale: float = 0.0
## 断面图盖面厚度倍率。1.0 = 0.4.19 实心默认（宫壁 20 mm、宫腔 14 mm、阴道 18 mm）。
const SECTION_CAP_SCALE_DEFAULT := 1.00
const SECTION_CAP_SCALE_MIN := 0.40
const SECTION_CAP_SCALE_MAX := 2.00
const SECTION_CAP_SCALE_STEP := 0.05
var section_cap_scale: float = SECTION_CAP_SCALE_DEFAULT

## 布娃娃受击力度（0.35..2.0）。1.0 = 0.2.12 默认，比 0.2.11 明显更强，但不会把尸体打飞出地图。
const HIT_FORCE_DEFAULT := 1.0
var hit_force: float = HIT_FORCE_DEFAULT
## 尸体拖拽拉扯力度（0.35..2.5）。1.0 = 加强后的默认拉力，可在设置里再调。
const PULL_FORCE_DEFAULT := 1.0
var pull_force: float = PULL_FORCE_DEFAULT
## 弹孔贯穿：仅在触发弹道特写时冲压柱状网格通道。默认关闭；关闭时特写也只留旧贴花。
var bullet_hole_penetrate: bool = false
## 手机飞机控制： "slider"（滑块，默认）、"stick"（摇杆）或 "buttons"（按键）。仅影响触屏布局。
const FLIGHT_MODE_SLIDER := "slider"
const FLIGHT_MODE_STICK := "stick"
const FLIGHT_MODE_BUTTONS := "buttons"
var flight_control_mode: String = FLIGHT_MODE_SLIDER
## 钢球插入调试叠层（默认关）：显示状态分支、深度、触壁、顶升，方便截图排查。
var debug_status_overlay := true
var debug_lift_overlay: bool = false
## 0.4.60（GB-32.2）小肠模式：realistic（真实，默认）/ classic（经典，0.4.46 前原模型）。
const SI_MODE_REALISTIC := "realistic"
const SI_MODE_CLASSIC := "classic"
var si_mode: String = SI_MODE_REALISTIC


var clock := preload("res://scripts/game_clock.gd").new()


func _save_time():
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	clock.write_config(cfg)
	cfg.save(PATH)


func _exit_tree():
	_save_time()


func _ready() -> void:
	clock.core_options = _core_values
	clock.name = "GameClock"
	add_child(clock)
	clock.checkpoint.connect(_save_time)
	load_cfg()
	core_setting_changed.connect(_apply_core_graphics)
	_apply_core_graphics("graphics_msaa")
	call_deferred("apply_render_scale")
	call_deferred("apply_ui_scale")


func _apply_core_graphics(key: String) -> void:
	if key == "graphics_msaa":
		get_viewport().msaa_3d = Viewport.MSAA_2X if core_value(key) else Viewport.MSAA_DISABLED


func load_cfg() -> void:
	var c := ConfigFile.new()
	_core_values.clear()
	if c.load(PATH) != OK:
		return
	for key: String in CORE_SETTINGS:
		if c.has_section_key("core", key):
			_core_values[key] = _core_normalize(key, c.get_value("core", key, CORE_SETTINGS[key][2]))
	menu_roomy = bool(c.get_value("menu", "roomy", true))
	menu_collapsible = bool(c.get_value("menu", "collapsible", true))
	menu_scroll_width = clampi(int(c.get_value("menu", "scroll_width", 34)), 26, 48)
	menu_spacing = clampi(int(c.get_value("menu", "spacing", 10)), 6, 18)
	clock.read_config(c)
	npc_auto_spawn = bool(c.get_value("npc", "auto_spawn", true))
	npc_threats = bool(c.get_value("npc", "threats", true))
	npc_crowd = bool(c.get_value("npc", "crowd", true))
	npc_decals = bool(c.get_value("npc", "decals", true))
	npc_police = bool(c.get_value("npc", "police", true))
	npc_wanted_map = bool(c.get_value("npc", "wanted_map", true))
	npc_police_rate = clampf(float(c.get_value("npc", "police_rate", 2.0)), 1.0, 5.0)
	npc_police_spread = clampf(float(c.get_value("npc", "police_spread", 4.0)), 1.0, 12.0)
	npc_police_delay = clampf(float(c.get_value("npc", "police_delay", 0.8)), 0.2, 3.0)
	npc_police_damage = clampi(roundi(c.get_value("npc", "police_damage", 8)), 1, 20)
	npc_police_reserve = clampi(roundi(c.get_value("npc", "police_reserve", 60)), 0, 180)
	npc_police_cap = clampi(roundi(c.get_value("npc", "police_cap", 6)), 1, 12)
	npc_police_interval = clampf(float(c.get_value("npc", "police_interval", 8.0)), 3.0, 30.0)
	npc_wanted_radius = clampi(roundi(c.get_value("npc", "wanted_radius", 90)), 20, 150)
	npc_wanted_cooldown = clampf(float(c.get_value("npc", "wanted_cooldown", 15.0)), 3.0, 60.0)
	npc_wanted_shrink = clampf(float(c.get_value("npc", "wanted_shrink", 6.0)), 1.0, 20.0)
	npc_vision = bool(c.get_value("npc", "vision", true))
	npc_vision_angle = clampi(int(c.get_value("npc", "vision_angle", 60)), 30, 120)
	npc_vision_distance = clampi(int(c.get_value("npc", "vision_distance", 30)), 10, 60)
	npc_night_vision = bool(c.get_value("npc", "night_vision", true))
	npc_vehicle_hits = bool(c.get_value("npc", "vehicle_hits", true))
	npc_vehicle_dodge = bool(c.get_value("npc", "vehicle_dodge", true))
	npc_vehicle_damage_scale = clampf(float(c.get_value("npc", "vehicle_damage_scale", 1.0)), 0.1, 3.0)
	npc_dodge_min_speed = clampf(float(c.get_value("npc", "dodge_min_speed", 4.0)), 1.0, 15.0)
	npc_dodge_prediction_time = clampf(float(c.get_value("npc", "dodge_prediction_time", 1.5)), 0.5, 3.0)
	npc_night_vision_scale = clampf(float(c.get_value("npc", "night_vision_scale", 0.55)), 0.2, 1.0)
	npc_awareness_radius = clampf(float(c.get_value("npc", "awareness_radius", 3.0)), 0.0, 8.0)
	npc_damage = bool(c.get_value("npc", "damage", true))
	npc_heatmap = bool(c.get_value("npc", "heatmap", false))
	npc_male_ratio = clampi(int(c.get_value("npc", "male_ratio", 1)), 0, 99)
	npc_female_ratio = clampi(int(c.get_value("npc", "female_ratio", 8)), 0, 99)
	if npc_male_ratio + npc_female_ratio == 0:
		npc_male_ratio = 1
		npc_female_ratio = 8
	npc_population_cap = clampi(int(c.get_value("npc", "population_cap", 24)), 0, 60)
	city_light_quality = clampi(int(c.get_value("graphics", "city_light_quality", 1)), 0, 2)
	neon_glow_enabled = bool(c.get_value("graphics", "neon_glow_enabled", true))
	city_ao_enabled = bool(c.get_value("graphics", "city_ao_enabled", true))
	volumetric_light_enabled = bool(c.get_value("graphics", "volumetric_light_enabled", true))
	night_atmosphere_enabled = bool(c.get_value("graphics", "night_atmosphere_enabled", true))
	city_bloom_enabled = bool(c.get_value("graphics", "city_bloom_enabled", true))
	terrain_detail_enabled = bool(c.get_value("graphics", "terrain_detail_enabled", true))
	surface_pbr_enabled = bool(c.get_value("graphics", "surface_pbr_enabled", true))
	city_lights_enabled = bool(c.get_value("graphics", "city_lights_enabled", true))
	night_brightness = clampf(float(c.get_value("graphics", "night_brightness", 1.0)), 0., 2.)
	bullet_cam_enabled = bool(c.get_value("bullet_cam", "enabled", true))
	bullet_cam_chance = clampf(float(c.get_value("bullet_cam", "chance", 0.20)), 0.0, 1.0)
	mouse_sensitivity = clampf(float(c.get_value("look", "mouse", 0.0025)), 0.0005, 0.02)
	var touch_raw := float(c.get_value("look", "touch", TOUCH_LOOK_DEFAULT))
	# 旧默认 0.009 在真机上偏钝；未手动改过的存档跟到新默认。
	if is_equal_approx(touch_raw, TOUCH_LOOK_LEGACY_DEFAULT):
		touch_raw = TOUCH_LOOK_DEFAULT
	touch_look_sensitivity = clampf(touch_raw, 0.001, 0.04)
	default_third_person = bool(c.get_value("camera", "third", false))
	ots_distance = clampf(float(c.get_value("camera", "distance", 2.4)), 1.4, 4.5)
	ads_toggle = bool(c.get_value("ads", "toggle", true))
	infinite_reserve = bool(c.get_value("ammo", "infinite_reserve", true))
	no_reload = bool(c.get_value("ammo", "no_reload", false))
	if c.has_section_key("graphics", "render_scale"):
		render_scale = clampf(float(c.get_value("graphics", "render_scale", 0.0)), 0.0, 1.0)
	if c.has_section_key("graphics", "ui_scale"):
		var raw_ui := float(c.get_value("graphics", "ui_scale", 0.0))
		ui_scale = snap_ui_scale(raw_ui) if raw_ui >= UI_SCALE_MIN - 0.001 else 0.0
	if c.has_section_key("graphics", "section_cap_scale"):
		section_cap_scale = snap_section_cap_scale(float(c.get_value("graphics", "section_cap_scale", SECTION_CAP_SCALE_DEFAULT)))
	else:
		section_cap_scale = SECTION_CAP_SCALE_DEFAULT
	hit_force = clampf(float(c.get_value("combat", "hit_force", HIT_FORCE_DEFAULT)), 0.35, 2.0)
	pull_force = clampf(float(c.get_value("combat", "pull_force", PULL_FORCE_DEFAULT)), 0.35, 2.5)
	bullet_hole_penetrate = bool(c.get_value("combat", "bullet_hole_penetrate", false))
	var fm := str(c.get_value("controls", "flight_mode", FLIGHT_MODE_SLIDER))
	# Keep a previously saved 摇杆 / 按键 / 滑块 choice. Missing or unknown → 滑块.
	if fm == FLIGHT_MODE_BUTTONS or fm == FLIGHT_MODE_STICK or fm == FLIGHT_MODE_SLIDER:
		flight_control_mode = fm
	else:
		flight_control_mode = FLIGHT_MODE_SLIDER
	debug_status_overlay = bool(c.get_value("debug", "status_overlay", true))
	debug_lift_overlay = bool(c.get_value("debug", "lift_overlay", false))


	var sm := str(c.get_value("organs", "si_mode", SI_MODE_REALISTIC)).strip_edges().to_lower()
	si_mode = SI_MODE_CLASSIC if sm in ["classic", "经典", "class"] else SI_MODE_REALISTIC


func save_cfg(notify := true) -> void:
	var c := ConfigFile.new()
	c.load(PATH)
	for key: String in _core_values:
		c.set_value("core", key, _core_values[key])
	c.set_value("menu", "roomy", menu_roomy)
	c.set_value("menu", "collapsible", menu_collapsible)
	c.set_value("menu", "scroll_width", menu_scroll_width)
	c.set_value("menu", "spacing", menu_spacing)
	clock.write_config(c)
	c.set_value("npc", "auto_spawn", npc_auto_spawn)
	c.set_value("npc", "threats", npc_threats)
	c.set_value("npc", "crowd", npc_crowd)
	c.set_value("npc", "decals", npc_decals)
	c.set_value("npc", "police", npc_police)
	c.set_value("npc", "wanted_map", npc_wanted_map)
	c.set_value("npc", "police_rate", npc_police_rate)
	c.set_value("npc", "police_spread", npc_police_spread)
	c.set_value("npc", "police_delay", npc_police_delay)
	c.set_value("npc", "police_damage", npc_police_damage)
	c.set_value("npc", "police_reserve", npc_police_reserve)
	c.set_value("npc", "police_cap", npc_police_cap)
	c.set_value("npc", "police_interval", npc_police_interval)
	c.set_value("npc", "wanted_radius", npc_wanted_radius)
	c.set_value("npc", "wanted_cooldown", npc_wanted_cooldown)
	c.set_value("npc", "wanted_shrink", npc_wanted_shrink)
	c.set_value("npc", "vision", npc_vision)
	c.set_value("npc", "vision_angle", npc_vision_angle)
	c.set_value("npc", "vision_distance", npc_vision_distance)
	c.set_value("npc", "night_vision", npc_night_vision)
	c.set_value("npc", "vehicle_hits", npc_vehicle_hits)
	c.set_value("npc", "vehicle_dodge", npc_vehicle_dodge)
	c.set_value("npc", "vehicle_damage_scale", npc_vehicle_damage_scale)
	c.set_value("npc", "dodge_min_speed", npc_dodge_min_speed)
	c.set_value("npc", "dodge_prediction_time", npc_dodge_prediction_time)
	c.set_value("npc", "night_vision_scale", npc_night_vision_scale)
	c.set_value("npc", "awareness_radius", npc_awareness_radius)
	c.set_value("npc", "damage", npc_damage)
	c.set_value("npc", "heatmap", npc_heatmap)
	c.set_value("npc", "male_ratio", npc_male_ratio)
	c.set_value("npc", "female_ratio", npc_female_ratio)
	c.set_value("npc", "population_cap", npc_population_cap)
	c.set_value("graphics", "city_light_quality", city_light_quality)
	c.set_value("graphics", "neon_glow_enabled", neon_glow_enabled)
	c.set_value("graphics", "city_ao_enabled", city_ao_enabled)
	c.set_value("graphics", "volumetric_light_enabled", volumetric_light_enabled)
	c.set_value("graphics", "night_atmosphere_enabled", night_atmosphere_enabled)
	c.set_value("graphics", "city_bloom_enabled", city_bloom_enabled)
	c.set_value("graphics", "terrain_detail_enabled", terrain_detail_enabled)
	c.set_value("graphics", "surface_pbr_enabled", surface_pbr_enabled)
	c.set_value("graphics", "city_lights_enabled", city_lights_enabled)
	c.set_value("graphics", "night_brightness", night_brightness)
	c.set_value("bullet_cam", "enabled", bullet_cam_enabled)
	c.set_value("bullet_cam", "chance", bullet_cam_chance)
	c.set_value("look", "mouse", mouse_sensitivity)
	c.set_value("look", "touch", touch_look_sensitivity)
	c.set_value("camera", "third", default_third_person)
	c.set_value("camera", "distance", ots_distance)
	c.set_value("ads", "toggle", ads_toggle)
	c.set_value("ammo", "infinite_reserve", infinite_reserve)
	c.set_value("ammo", "no_reload", no_reload)
	c.set_value("graphics", "render_scale", render_scale)
	c.set_value("graphics", "ui_scale", ui_scale)
	c.set_value("graphics", "section_cap_scale", section_cap_scale)
	c.set_value("combat", "hit_force", hit_force)
	c.set_value("combat", "pull_force", pull_force)
	c.set_value("combat", "bullet_hole_penetrate", bullet_hole_penetrate)
	c.set_value("controls", "flight_mode", flight_control_mode)
	c.set_value("debug", "status_overlay", debug_status_overlay)
	c.set_value("debug", "lift_overlay", debug_lift_overlay)
	c.set_value("organs", "si_mode", si_mode)
	c.save(PATH)
	if notify:
		changed.emit()


func set_npc_auto_spawn(on: bool) -> void:
	if npc_auto_spawn != on:
		npc_auto_spawn = on
		save_cfg()


func set_npc_threats(on: bool) -> void:
	if npc_threats != on:
		npc_threats = on
		save_cfg()


func set_npc_crowd(on: bool) -> void:
	if npc_crowd != on:
		npc_crowd = on
		save_cfg()


func set_npc_heatmap(on: bool) -> void:
	if npc_heatmap != on:
		npc_heatmap = on
		save_cfg()


func set_npc_ratio(male: int, female: int) -> void:
	male = clampi(male, 0, 99)
	female = clampi(female, 0, 99)
	if male + female > 0 and (male != npc_male_ratio or female != npc_female_ratio):
		npc_male_ratio = male
		npc_female_ratio = female
		save_cfg()


func set_npc_population_cap(value: int) -> void:
	value = clampi(value, 0, 60)
	if npc_population_cap != value:
		npc_population_cap = value
		save_cfg()


func set_city_ao_enabled(on: bool) -> void:
	if city_ao_enabled != on:
		city_ao_enabled = on
		save_cfg()


func set_volumetric_light_enabled(on: bool) -> void:
	if volumetric_light_enabled != on:
		volumetric_light_enabled = on
		save_cfg()


func set_night_atmosphere_enabled(on: bool) -> void:
	if night_atmosphere_enabled != on:
		night_atmosphere_enabled = on
		save_cfg()


func set_city_bloom_enabled(on: bool) -> void:
	if city_bloom_enabled != on:
		city_bloom_enabled = on
		save_cfg()


func set_terrain_detail_enabled(on: bool) -> void:
	if terrain_detail_enabled != on:
		terrain_detail_enabled = on
		save_cfg()


func set_surface_pbr_enabled(on: bool) -> void:
	if surface_pbr_enabled != on:
		surface_pbr_enabled = on
		save_cfg()


func set_city_lights_enabled(on: bool) -> void:
	if city_lights_enabled != on:
		city_lights_enabled = on
		save_cfg()


func set_city_light_quality(value: int) -> void:
	value = clampi(value, 0, 2)
	if city_light_quality != value:
		city_light_quality = value
		save_cfg()


func set_neon_glow_enabled(on: bool) -> void:
	if neon_glow_enabled != on:
		neon_glow_enabled = on
		save_cfg()


func set_night_brightness(value: float) -> void:
	value = clampf(value, 0., 2.)
	if night_brightness != value:
		night_brightness = value
		save_cfg()


func set_bullet_cam_enabled(on: bool) -> void:
	if bullet_cam_enabled == on:
		return
	bullet_cam_enabled = on
	save_cfg()


func set_bullet_cam_chance(v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	if is_equal_approx(bullet_cam_chance, v):
		return
	bullet_cam_chance = v
	save_cfg()


func set_mouse_sensitivity(v: float) -> void:
	v = clampf(v, 0.0005, 0.02)
	if is_equal_approx(mouse_sensitivity, v):
		return
	mouse_sensitivity = v
	save_cfg()


func set_touch_look_sensitivity(v: float) -> void:
	v = clampf(v, 0.001, 0.04)
	if is_equal_approx(touch_look_sensitivity, v):
		return
	touch_look_sensitivity = v
	save_cfg()


func set_ads_toggle(on: bool) -> void:
	if ads_toggle == on:
		return
	ads_toggle = on
	save_cfg()


func set_infinite_reserve(on: bool) -> void:
	if infinite_reserve == on:
		return
	infinite_reserve = on
	save_cfg()


func set_no_reload(on: bool) -> void:
	if no_reload == on:
		return
	no_reload = on
	save_cfg()


func set_hit_force(v: float) -> void:
	v = clampf(v, 0.35, 2.0)
	if is_equal_approx(hit_force, v):
		return
	hit_force = v
	save_cfg()


func set_pull_force(v: float) -> void:
	v = clampf(v, 0.35, 2.5)
	if is_equal_approx(pull_force, v):
		return
	pull_force = v
	save_cfg()


func set_bullet_hole_penetrate(on: bool) -> void:
	if bullet_hole_penetrate == on:
		return
	bullet_hole_penetrate = on
	save_cfg()


func is_flight_slider_mode() -> bool:
	return flight_control_mode == FLIGHT_MODE_SLIDER


func is_flight_stick_mode() -> bool:
	return flight_control_mode == FLIGHT_MODE_STICK


func is_flight_buttons_mode() -> bool:
	return flight_control_mode == FLIGHT_MODE_BUTTONS


func set_flight_control_mode(mode: String) -> void:
	var m := FLIGHT_MODE_SLIDER
	if mode == FLIGHT_MODE_BUTTONS:
		m = FLIGHT_MODE_BUTTONS
	elif mode == FLIGHT_MODE_STICK:
		m = FLIGHT_MODE_STICK
	elif mode == FLIGHT_MODE_SLIDER:
		m = FLIGHT_MODE_SLIDER
	if flight_control_mode == m:
		return
	flight_control_mode = m
	save_cfg()


func is_mobile_os() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.get_name() == "Android"


func default_render_scale() -> float:
	return 0.75 if is_mobile_os() else 1.0


func effective_render_scale() -> float:
	if render_scale >= 0.49:
		return clampf(render_scale, 0.5, 1.0)
	return default_render_scale()


func apply_render_scale(vp: Viewport = null) -> void:
	if vp == null:
		vp = get_viewport()
	if vp == null:
		return
	vp.scaling_3d_scale = effective_render_scale()


func set_render_scale(v: float) -> void:
	v = clampf(v, 0.5, 1.0)
	if is_equal_approx(render_scale, v):
		apply_render_scale()
		return
	render_scale = v
	apply_render_scale()
	save_cfg()


func snap_ui_scale(v: float) -> float:
	v = clampf(v, UI_SCALE_MIN, UI_SCALE_MAX)
	return clampf(round(v / UI_SCALE_STEP) * UI_SCALE_STEP, UI_SCALE_MIN, UI_SCALE_MAX)


func default_ui_scale() -> float:
	return UI_SCALE_DEFAULT_MOBILE if is_mobile_os() else UI_SCALE_DEFAULT_PC


func effective_ui_scale() -> float:
	if ui_scale >= UI_SCALE_MIN - 0.001:
		return snap_ui_scale(ui_scale)
	return default_ui_scale()


func apply_ui_scale(win: Window = null) -> void:
	if win == null:
		win = get_window()
	if win == null:
		return
	win.content_scale_factor = effective_ui_scale()


func set_ui_scale(v: float) -> void:
	v = snap_ui_scale(v)
	if is_equal_approx(ui_scale, v):
		apply_ui_scale()
		return
	ui_scale = v
	apply_ui_scale()
	save_cfg()


func snap_section_cap_scale(v: float) -> float:
	v = clampf(v, SECTION_CAP_SCALE_MIN, SECTION_CAP_SCALE_MAX)
	return snappedf(v, SECTION_CAP_SCALE_STEP)


func set_section_cap_scale(v: float) -> void:
	v = snap_section_cap_scale(v)
	if is_equal_approx(section_cap_scale, v):
		return
	section_cap_scale = v
	save_cfg()



func set_debug_status_overlay(on: bool) -> void:
	if debug_status_overlay == on:
		return
	debug_status_overlay = on
	save_cfg()


func set_debug_lift_overlay(on: bool) -> void:
	if debug_lift_overlay == on:
		return
	debug_lift_overlay = on
	save_cfg()


func set_si_mode(mode: String) -> void:
	var m := str(mode).strip_edges().to_lower()
	var n := SI_MODE_CLASSIC if m in ["classic", "经典", "class"] else SI_MODE_REALISTIC
	if si_mode == n:
		return
	si_mode = n
	save_cfg()
	changed.emit()


func set_npc_police(value: bool) -> void:
	var bounded := bool(value)
	if npc_police != bounded:
		npc_police = bounded
		save_cfg()


func set_npc_wanted_map(value: bool) -> void:
	var bounded := bool(value)
	if npc_wanted_map != bounded:
		npc_wanted_map = bounded
		save_cfg()


func set_npc_police_rate(value: float) -> void:
	var bounded := clampf(float(value), 1.0, 5.0)
	if npc_police_rate != bounded:
		npc_police_rate = bounded
		save_cfg()


func set_npc_police_spread(value: float) -> void:
	var bounded := clampf(float(value), 1.0, 12.0)
	if npc_police_spread != bounded:
		npc_police_spread = bounded
		save_cfg()


func set_npc_police_delay(value: float) -> void:
	var bounded := clampf(float(value), 0.2, 3.0)
	if npc_police_delay != bounded:
		npc_police_delay = bounded
		save_cfg()


func set_npc_police_damage(value: float) -> void:
	var bounded := clampi(roundi(value), 1, 20)
	if npc_police_damage != bounded:
		npc_police_damage = bounded
		save_cfg()


func set_npc_police_reserve(value: float) -> void:
	var bounded := clampi(roundi(value), 0, 180)
	if npc_police_reserve != bounded:
		npc_police_reserve = bounded
		save_cfg()


func set_npc_police_cap(value: float) -> void:
	var bounded := clampi(roundi(value), 1, 12)
	if npc_police_cap != bounded:
		npc_police_cap = bounded
		save_cfg()


func set_npc_police_interval(value: float) -> void:
	var bounded := clampf(float(value), 3.0, 30.0)
	if npc_police_interval != bounded:
		npc_police_interval = bounded
		save_cfg()


func set_npc_wanted_radius(value: float) -> void:
	var bounded := clampi(roundi(value), 20, 150)
	if npc_wanted_radius != bounded:
		npc_wanted_radius = bounded
		save_cfg()


func set_npc_wanted_cooldown(value: float) -> void:
	var bounded := clampf(float(value), 3.0, 60.0)
	if npc_wanted_cooldown != bounded:
		npc_wanted_cooldown = bounded
		save_cfg()


func set_npc_wanted_shrink(value: float) -> void:
	var bounded := clampf(float(value), 1.0, 20.0)
	if npc_wanted_shrink != bounded:
		npc_wanted_shrink = bounded
		save_cfg()


func set_npc_vision(on: bool) -> void:
	if npc_vision != on:
		npc_vision = on
		save_cfg()


func set_npc_vision_angle(value: float) -> void:
	var bounded := clampi(roundi(value), 30, 120)
	if npc_vision_angle != bounded:
		npc_vision_angle = bounded
		save_cfg()


func set_npc_vision_distance(value: float) -> void:
	var bounded := clampi(roundi(value), 10, 60)
	if npc_vision_distance != bounded:
		npc_vision_distance = bounded
		save_cfg()


func set_npc_night_vision(on: bool) -> void:
	if npc_night_vision != on:
		npc_night_vision = on
		save_cfg()


func set_npc_vehicle_hits(on: bool) -> void:
	if npc_vehicle_hits != on:
		npc_vehicle_hits = on
		save_cfg()


func set_npc_vehicle_dodge(on: bool) -> void:
	if npc_vehicle_dodge != on:
		npc_vehicle_dodge = on
		save_cfg()


func set_npc_vehicle_damage_scale(value: float) -> void:
	var bounded := clampf(value, 0.1, 3.0)
	if npc_vehicle_damage_scale != bounded:
		npc_vehicle_damage_scale = bounded
		save_cfg()


func set_npc_dodge_min_speed(value: float) -> void:
	var bounded := clampf(value, 1.0, 15.0)
	if npc_dodge_min_speed != bounded:
		npc_dodge_min_speed = bounded
		save_cfg()


func set_npc_dodge_prediction_time(value: float) -> void:
	var bounded := clampf(value, 0.5, 3.0)
	if npc_dodge_prediction_time != bounded:
		npc_dodge_prediction_time = bounded
		save_cfg()


func set_npc_night_vision_scale(value: float) -> void:
	var bounded := clampf(value, 0.2, 1.0)
	if npc_night_vision_scale != bounded:
		npc_night_vision_scale = bounded
		save_cfg()


func set_npc_awareness_radius(value: float) -> void:
	var bounded := clampf(value, 0.0, 8.0)
	if npc_awareness_radius != bounded:
		npc_awareness_radius = bounded
		save_cfg()


func set_npc_damage(on: bool) -> void:
	if npc_damage != on:
		npc_damage = on
		save_cfg()


func set_npc_decals(on: bool) -> void:
	if npc_decals != on:
		npc_decals = on
		save_cfg()
