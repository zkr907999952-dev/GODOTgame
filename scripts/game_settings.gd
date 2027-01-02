extends Node
## 少量持久化设置（user://settings.cfg）。
const PATH := "user://settings.cfg"

signal changed
signal numeric_input_mode_changed(enabled: bool)
signal core_setting_changed(key: String)

# 分组、中文标签、默认值，以及数值设置的最小值、最大值、步长。
const CORE_SETTINGS := {
	"traffic_enabled": ["traffic", "城市车流", true],
	"traffic_spawn": ["traffic", "自动生成", true],
	"traffic_recycle": ["traffic", "自动回收", true],
	"traffic_time": ["traffic", "随时段调整密度", true],
	"traffic_local_density": ["traffic", "附近车流倍率", .65, 0., 1.5, .05],
	"traffic_far_count": ["traffic", "全城远景车辆数（0 关闭）", 180., 0., 1000., 1.],
	"traffic_map_markers": ["traffic", "俯视地图车辆标记", true],
	"traffic_density": ["traffic", "日间密度倍率", 1., 0., 2., .05],
	"traffic_cap": ["traffic", "交通车辆上限", 40., 1., 120., 1.],
	"traffic_min": ["traffic", "最小生成距离（米）", 45., 15., 110., 1.],
	"traffic_distance": ["traffic", "模拟与显示距离（米）", 230., 130., 400., 1.],
	"traffic_spawn_rate": ["traffic", "常规补车速度（辆/秒）", 3., 1., 30., 1.],
	"traffic_follow": ["traffic", "智能跟车", true],
	"traffic_speed_scale": ["traffic", "目标车速倍率", 1., .3, 2., .05],
	"traffic_headway": ["traffic", "跟车时间（秒）", 1.4, .5, 4., .1],
	"traffic_gap": ["traffic", "停车间距（米）", 2., .5, 6., .1],
	"traffic_accel": ["traffic", "加速度（米/秒²）", 2., .5, 5., .1],
	"traffic_brake": ["traffic", "舒适减速度（米/秒²）", 2.5, 1., 5., .1],
	"traffic_emergency": ["traffic", "紧急减速度（米/秒²）", 7.5, 5., 12., .1],
	"traffic_ttc_enabled": ["traffic", "预计碰撞紧急制动", true],
	"traffic_ttc": ["traffic", "紧急制动预警（秒）", 1.5, .5, 4., .1],
	"traffic_horn": ["traffic", "玩家挡路时鸣笛提醒", true],
	"traffic_horn_wait": ["traffic", "鸣笛等待（秒）", 3., .5, 10., .5],
	"traffic_detour_wait": ["traffic", "挡路改道等待（秒）", 8., 2., 30., .5],
	"traffic_junctions": ["traffic", "路口管制", true],
	"traffic_break_lights": ["traffic_light", "车辆可撞倒路灯和信号灯", true],
	"traffic_break_speed": ["traffic_light", "灯杆撞倒速度（米/秒）", 5., 1., 30., .5],
	"traffic_break_delay": ["traffic_light", "灯杆恢复时间（秒）", 45., 5., 300., 1.],
	"traffic_break_cap": ["traffic_light", "同时倒地灯杆上限", 10., 1., 12., 1.],
	"traffic_signals": ["traffic_light", "红绿灯显示与管制", true],
	"traffic_auto_lights": ["traffic_light", "夜间与恶劣天气自动开灯", true],
	"traffic_day_lights": ["traffic_light", "日行灯", false],
	"traffic_heads": ["traffic_light", "前灯", true],
	"traffic_tails": ["traffic_light", "尾灯", true],
	"traffic_stops": ["traffic_light", "刹车灯", true],
	"traffic_indicators": ["traffic_light", "转向灯与事故双闪", true],
	"traffic_reverse_lights": ["traffic_light", "倒车灯", true],
	"traffic_patches": ["traffic_light", "前灯地面光斑", true],
	"traffic_head_gain": ["traffic_light", "前灯亮度", 1., 0., 3., .1],
	"traffic_tail_gain": ["traffic_light", "尾灯亮度", 1., 0., 3., .1],
	"traffic_stop_gain": ["traffic_light", "刹车亮度倍率", 2.5, 1., 5., .1],
	"traffic_patch_length": ["traffic_light", "光斑长度（米）", 12., 4., 14., .5],
	"traffic_patch_cap": ["traffic_light", "光斑车辆上限", 4., 0., 8., 1.],
	"traffic_indicator_cm": ["traffic_light", "转向灯边长（厘米）", 9., 6., 12., .5],
	"traffic_blink": ["traffic_light", "转向周期（秒）", .8, .2, 2., .1],
	"traffic_sound": ["traffic_sound", "交通音效", true],
	"traffic_loop_cap": ["traffic_sound", "发动机循环上限", 6., 0., 12., 1.],
	"traffic_engine": ["traffic_sound", "发动机声", true],
	"traffic_engine_gain": ["traffic_sound", "发动机音量", 1., 0., 2., .05],
	"traffic_honk": ["traffic_sound", "鸣笛声", true],
	"traffic_honk_gain": ["traffic_sound", "鸣笛音量", 1., 0., 2., .05],
	"traffic_squeal": ["traffic_sound", "急刹声", true],
	"traffic_squeal_gain": ["traffic_sound", "急刹音量", 1., 0., 2., .05],
	"traffic_impact": ["traffic_sound", "碰撞声", true],
	"traffic_impact_gain": ["traffic_sound", "碰撞音量", 1., 0., 2., .05],
	"traffic_main_green": ["traffic", "主路绿灯（秒）", 24., 5., 90., 1.],
	"traffic_side_green": ["traffic", "支路绿灯（秒）", 18., 5., 90., 1.],
	"traffic_yellow": ["traffic", "黄灯（秒）", 3., 1., 8., .5],
	"traffic_all_red": ["traffic", "全红（秒）", 1., .5, 5., .5],
	"traffic_stop_signs": ["traffic", "停车标志", true],
	"traffic_stop_wait": ["traffic", "停车标志等待（秒）", 1., .5, 5., .1],
	"traffic_walk_signals": ["traffic", "行人过街信号", true],
	"traffic_yield_walk": ["traffic", "礼让行人", true],
	"traffic_walk_ahead": ["traffic", "行人让行预判（秒）", 2.5, 1., 6., .5],
	"traffic_deadlock": ["traffic", "防堵与死锁恢复", true],
	"traffic_deadlock_wait": ["traffic", "死锁检测等待（秒）", 6., 2., 30., 1.],
	"traffic_reservation": ["traffic", "进路预约超时（秒）", 5., 2., 15., .5],
	"traffic_change": ["traffic", "自动变道超车", true],
	"traffic_cooldown": ["traffic", "变道冷却（秒）", 5., 1., 20., .5],
	"traffic_personality": ["traffic", "司机个性（生成时）", true],
	"traffic_normal": ["traffic", "普通司机权重", 50., 0., 100., 1.],
	"traffic_aggressive": ["traffic", "激进司机权重", 15., 0., 100., 1.],
	"traffic_cautious": ["traffic", "谨慎司机权重", 15., 0., 100., 1.],
	"traffic_novice": ["traffic", "新手司机权重", 10., 0., 100., 1.],
	"traffic_pro": ["traffic", "职业司机权重", 10., 0., 100., 1.],
	"traffic_cache": ["traffic", "路线缓存", true],
	"traffic_cache_size": ["traffic", "路线缓存条数", 128., 1., 512., 1.],
	"traffic_paths": ["traffic", "每帧寻路上限", 2., 1., 8., 1.],
	"traffic_collisions": ["traffic", "交通车与玩家载具碰撞", true],
	"traffic_peer_hits": ["traffic", "交通车互撞", true],
	"traffic_player_hits": ["traffic", "交通车撞伤步行玩家", true],
	"traffic_npc_hits": ["traffic", "交通车撞伤路人", true],
	"traffic_damage": ["traffic", "交通车撞击伤害倍率", 1., .1, 3., .05],
	"traffic_spin": ["traffic", "碰撞失控", true],
	"traffic_impulse": ["traffic", "事故车碰撞冲量倍率", 1., .1, 2., .05],
	"traffic_accidents": ["traffic", "动态事故", true],
	"traffic_recover": ["traffic", "自动清理事故车", true],
	"traffic_accident_time": ["traffic", "事故车保留（秒）", 45., 5., 180., 1.],
	"traffic_physics_cap": ["traffic", "近处物理车上限", 4., 1., 10., 1.],
	"traffic_physics_radius": ["traffic", "物理激活距离（米）", 22., 10., 45., 1.],
	"traffic_enter": ["traffic", "允许进入交通车", true],
	"traffic_carjack": ["traffic", "允许抢车", true],
	"traffic_flee": ["traffic", "被抢司机逃跑", true],
	"traffic_takeover_speed": ["traffic", "抢车最高速度（米/秒）", 2., 0., 8., .1],
	"traffic_abandon_time": ["traffic", "玩家弃车保留（秒）", 120., 10., 600., 5.],
	"traffic_npc_drivers": ["traffic", "中近景 NPC 司机", true],
	"traffic_wheel_rotation": ["traffic", "中近景车轮滚动与转向", true],
	"traffic_drivers": ["traffic", "显示交通司机", true],
	"traffic_driver_cap": ["traffic", "交通司机上限", 4., 1., 10., 1.],
	"traffic_lod": ["traffic", "分距离更新车流", true],
	"traffic_near": ["traffic", "近景距离（米）", 55., 10., 70., 1.],
	"traffic_mid": ["traffic", "中景距离（米）", 120., 75., 125., 1.],
	"traffic_near_hz": ["traffic", "近景更新频率（Hz）", 20., 10., 60., 1.],
	"traffic_mid_hz": ["traffic", "中景更新频率（Hz）", 10., 5., 20., 1.],
	"traffic_far_hz": ["traffic", "远景更新频率（Hz）", 3., 2., 10., 1.],
	"traffic_debug": ["traffic", "显示附近路网", false],
	"traffic_edit": ["traffic", "路网修正模式（点选车道）", false],
	"traffic_radius": ["traffic", "调试绘制距离（米）", 80., 20., 240., 1.],
	"traffic_speed": ["traffic", "修正限速（公里/时）", 50., 5., 180., 1.],
	"breath_enabled": ["secondary", "呼吸", true],
	"blink_enabled": ["secondary", "眨眼", true],
	"breast_enabled": ["secondary", "乳摇物理", true],
	"breast_strength": ["secondary", "乳摇强度", 0.5, 0.0, 1.0, 0.01],
	"hair_enabled": ["secondary", "头发物理", true],
	"xray_amount": ["xray", "腹部半透明", 0.38, 0.0, 1.0, 0.01],
	"belly_shockwave_enabled": ["belly_shockwave", "腹部冲击波效果", true],
	"belly_shockwave_speed": ["belly_shockwave", "冲击波速度", 1.8, 0.5, 4.0, 0.1],
	"belly_shockwave_strength": ["belly_shockwave", "冲击波强度", 1.35, 0.3, 2.5, 0.05],
	"belly_shockwave_offset": ["belly_shockwave", "冲击波位置偏移修正", 0.0, -0.05, 0.05, 0.002],
	"show_organs": ["xray", "显示脏器", true],
	"peristalsis_on": ["peristalsis", "肠蠕动", true],
	"gut_amp": ["peristalsis", "蠕动幅度", 0.3, 0.0, 1.0, 0.01],
	"gut_speed": ["peristalsis", "蠕动速度", 0.5, 0.0, 1.0, 0.01],
	"peri_waves": ["peristalsis", "蠕动波密度", 1.55, 0.4, 4.0, 0.05],
	"peri_seg": ["peristalsis", "分节收缩", 1.0, 0.0, 2.0, 0.01],
	"endoscope_fov": ["endoscope_detail", "内窥镜探头视野（°）", 100.0, 60.0, 125.0, 1.0],
	"endoscope_speed": ["endoscope_detail", "探头按住进退速度倍率", 1.0, 0.25, 2.0, 0.05],
	"endoscope_depth_slow": ["endoscope_detail", "路线末端进退速度倍率", 0.6, 0.25, 1.0, 0.05],
	"endoscope_gas_flow": ["endoscope_detail", "充气流量（ml/s）", 8.0, 1.0, 40.0, 0.1],
	"endoscope_fluid_flow": ["endoscope_detail", "灌肠流量（ml/s）", 6.0, 1.0, 35.0, 0.1],
	"endoscope_shock_voltage": ["endoscope_detail", "电击电压（V）", 60.0, 10.0, 300.0, 1.0],
	"endoscope_suction": ["endoscope_detail", "抽气与抽液", true],
	"endoscope_tool_inflate": ["endoscope_detail", "内窥镜充气工具", true],
	"endoscope_tool_enema": ["endoscope_detail", "内窥镜灌肠工具", true],
	"endoscope_tool_shock": ["endoscope_detail", "内窥镜电击工具", true],
	"endoscope_tool_drill": ["endoscope_detail", "内窥镜钻孔工具", true],
	"endoscope_tool_balloon": ["endoscope_detail", "内窥镜气球工具", true],
	"surgery_tool_scalpel": ["surgery_tools", "手术刀", true],
	"surgery_tool_grab": ["surgery_tools", "拿取工具", true],
	"surgery_tool_retractor": ["surgery_tools", "拉钩", true],
	"surgery_tool_forceps": ["surgery_tools", "手术钳", true],
	"surgery_tool_speculum": ["surgery_tools", "扩张器", true],
	"surgery_forceps_pull": ["surgery_tools", "手术钳牵拉模式", true],
	"surgery_forceps_putback": ["surgery_tools", "手术钳放回模式", true],
	"surgery_cut_straight": ["surgery_tools", "直线切口", true],
	"surgery_cut_ring": ["surgery_tools", "环形切口", true],
	"surgery_grab_organ": ["surgery_tools", "牵拉外露脏器", true],
	"surgery_grab_skin": ["surgery_tools", "牵拉切缘皮肤", true],
	"surgery_grab_flap": ["surgery_tools", "剥离与拖动皮瓣", true],
	"room_ceiling_light": ["graphics_room", "房间吸顶灯", true],
	"room_desk_light": ["graphics_room", "房间台灯", true],
	"room_ceiling_energy": ["graphics_room", "房间吸顶灯亮度", 0.45, 0.05, 1.5, 0.05],
	"room_desk_energy": ["graphics_room", "房间台灯亮度", 0.5, 0.05, 1.5, 0.05],
	"graphics_msaa_samples": ["graphics", "三维 MSAA 采样指数（1/2/3 对应 2×/4×/8×）", 1.0, 1.0, 3.0, 1.0],
	"graphics_night_exposure_enabled": ["graphics_night", "夜间曝光增强", true],
	"graphics_night_exposure": ["graphics_night", "夜间曝光", 1.10, 0.5, 3.0, 0.05],
	"graphics_moon_light_enabled": ["graphics_night", "月光补强", true],
	"graphics_moon_light": ["graphics_night", "月光强度", 0.06, 0.0, 1.5, 0.01],
	"graphics_night_ambient_enabled": ["graphics_night", "夜间环境光增强", true],
	"graphics_night_ambient": ["graphics_night", "夜间环境光", 1.20, 0.0, 3.0, 0.05],
	"graphics_camera_fill_enabled": ["graphics_night", "角色补光", true],
	"graphics_camera_fill": ["graphics_night", "角色补光", 0.15, 0.0, 3.0, 0.05],
	"graphics_star_pulse_enabled": ["graphics_night", "星星闪烁", true],
	"graphics_star_pulse": ["graphics_night", "星星闪烁", 1.0, 0.0, 2.0, 0.05],
	"graphics_star_gain_enabled": ["graphics_night", "星空", true],
	"graphics_star_gain": ["graphics_night", "星空亮度", 1.35, 0.0, 3.0, 0.05],
	"graphics_moon_size": ["graphics_night", "月亮大小", 2.5, 0.5, 5.0, 0.05],
	"graphics_moon_gain_enabled": ["graphics_night", "月亮与月晕", true],
	"graphics_moon_gain": ["graphics_night", "月亮亮度", 1.25, 0.0, 3.0, 0.05],
	"graphics_sun_halo_enabled": ["graphics_night", "太阳光晕", true],
	"graphics_sun_halo": ["graphics_night", "太阳光晕", 1.0, 0.0, 3.0, 0.05],
	"graphics_lamp_gain_enabled": ["graphics_night", "路灯光池", true],
	"graphics_lamp_gain": ["graphics_night", "路灯光池倍率", 1.0, 0.0, 3.0, 0.05],
	"graphics_night_asphalt_enabled": ["graphics_night", "晴夜路面湿润", true],
	"graphics_night_asphalt": ["graphics_night", "晴夜路面湿润强度", .8, 0., 1., .05],
	"graphics_street_reflection_enabled": ["graphics_night", "霓虹与车灯倒影", true],
	"graphics_street_reflection": ["graphics_night", "霓虹与车灯倒影强度", 1., 0., 1.5, .05],
	"graphics_window_variation_enabled": ["graphics_night", "窗光冷暖与明暗变化", true],
	"graphics_window_variation": ["graphics_night", "窗光冷暖与明暗变化强度", 1., 0., 1.5, .05],
	"graphics_violet_haze_enabled": ["graphics_night", "蓝紫夜空辉光", true],
	"graphics_violet_haze": ["graphics_night", "蓝紫夜空辉光强度", 1., 0., 1.5, .05],
	"graphics_day_sun_enabled": ["graphics_coast", "白天日照增强", true],
	"graphics_day_sun": ["graphics_coast", "白天日照增强强度", 1., 0., 1.5, .05],
	"graphics_tower_glass_enabled": ["graphics_coast", "高楼玻璃映天", true],
	"graphics_tower_glass": ["graphics_coast", "高楼玻璃映天强度", 1., 0., 1.5, .05],
	"graphics_paving_enabled": ["graphics_coast", "人行道砖缝与路缘", true],
	"graphics_paving": ["graphics_coast", "人行道砖缝与路缘强度", 1., 0., 1.5, .05],
	"graphics_leaf_color_enabled": ["graphics_coast", "棕榈与绿篱层次", true],
	"graphics_leaf_color": ["graphics_coast", "棕榈与绿篱层次强度", 1., 0., 1.5, .05],
	"graphics_street_trees_enabled": ["graphics_coast", "街边乔木与花池", true],
	"graphics_street_trees": ["graphics_coast", "街边乔木与花池显示距离（米）", 85., 20., 130., 5.],
	"graphics_furniture_enabled": ["graphics_coast", "长椅、路桩与指示牌", true],
	"graphics_furniture": ["graphics_coast", "长椅、路桩与指示牌显示距离（米）", 85., 20., 130., 5.],
	"graphics_lamp_warmth_enabled": ["graphics_night", "暖色路灯", true],
	"graphics_lamp_warmth": ["graphics_night", "路灯暖色强度", 1., 0., 1.5, .05],
	"graphics_window_gain_enabled": ["graphics_night", "窗光", true],
	"graphics_window_gain": ["graphics_night", "窗光倍率", 1.2, 0.0, 3.0, 0.05],
	"graphics_cloud_detail": ["graphics_coast", "云纹细节层级（1 至 3）", 2., 1., 3., 1.],
	"graphics_cloud_steps": ["graphics_coast", "远景积云采样次数", 6., 3., 6., 1.],
	"graphics_far_clouds": ["graphics_coast", "远景天空云层", true],
	"graphics_cumulus_enabled": ["graphics_coast", "积云明暗与细节", true],
	"graphics_cumulus": ["graphics_coast", "积云明暗与细节强度", 1.0, 0.0, 1.5, 0.05],
	"graphics_cloud_bank_enabled": ["graphics_coast", "低空远云", true],
	"graphics_cloud_bank": ["graphics_coast", "低空远云强度", 1.0, 0.0, 1.5, 0.05],
	"graphics_cirrus_enabled": ["graphics_coast", "高空卷云", true],
	"graphics_cirrus": ["graphics_coast", "高空卷云强度", 1.0, 0.0, 1.5, 0.05],
	"graphics_sky_depth_enabled": ["graphics_coast", "晴空蓝调与地平线薄雾", true],
	"graphics_sky_depth": ["graphics_coast", "晴空蓝调与地平线薄雾强度", 1.0, 0.0, 1.5, 0.05],
	"graphics_water_glint": ["graphics_ocean", "水面太阳反光", true],
	"graphics_ocean_deep_bed": ["graphics_ocean", "深海床（下次加载城市生效）", true],
	"graphics_ocean_max_depth": ["graphics_ocean", "最大海深（米，下次加载城市生效）", 160., 80., 160., 10.],
	"graphics_ocean_tide": ["graphics_ocean", "潮汐", true],
	"graphics_ocean_tide_range": ["graphics_ocean", "潮差（米）", .55, 0., 2.5, .05],
	"graphics_ocean_tide_speed": ["graphics_ocean", "潮汐周期速度倍率", 1., .1, 10., .1],
	"graphics_ocean_tide_manual": ["graphics_ocean", "手动指定潮位", false],
	"graphics_ocean_tide_level": ["graphics_ocean", "手动潮位（低潮以上米数）", 0., 0., 2.5, .05],
	"graphics_ocean_surf_width": ["graphics_ocean", "碎浪带宽度（标准岸坡，米）", 12., 4., 24., .5],
	"graphics_ocean_runup": ["graphics_ocean", "上冲距离（标准岸坡，米）", 1.5, 0., 2.5, .1],
	"graphics_ocean_swell": ["graphics_ocean", "海面涌浪幅度倍率", 1.0, 0.0, 2.0, 0.05],
	"graphics_reef_enabled": ["graphics_ocean", "珊瑚礁（需深海床）", true],
	"graphics_reef_count": ["graphics_ocean", "珊瑚数量", 360., 0., 600., 1.],
	"graphics_reef_sway": ["graphics_ocean", "海流摆幅", 1., 0., 2., .05],
	"graphics_reef_fish": ["graphics_ocean", "礁鱼与鱼群（需深海床，礁鱼需珊瑚）", true],
	"graphics_reef_fish_count": ["graphics_ocean", "礁鱼数量", 42., 0., 64., 1.],
	"graphics_school_count": ["graphics_ocean", "群游鱼数量", 176., 0., 320., 1.],
	"graphics_fish_range": ["graphics_ocean", "鱼群活动距离（米）", 36., 12., 60., 1.],
	"graphics_fish_spa": ["graphics_ocean", "鱼疗", true],
	"graphics_fish_spa_radius": ["graphics_ocean", "鱼疗好奇半径（米）", 4., 1., 8., .1],
	"graphics_fish_spa_still": ["graphics_ocean", "鱼疗静候时间（秒）", 2., .2, 10., .1],
	"graphics_fish_spa_max": ["graphics_ocean", "鱼疗鱼数上限", 6., 1., 12., 1.],
	"graphics_fish_spa_scare": ["graphics_ocean", "鱼疗惊逃速度（米/秒）", 2.5, .5, 6., .1],
	"graphics_octopus_dry": ["graphics_ocean", "章鱼离水脱落（秒）", 60.0, 1.0, 180.0, 1.0],
	"graphics_octopus_damage": ["graphics_ocean", "巨型章鱼拍击伤害", 7.0, 0.0, 50.0, 1.0],
	"graphics_octopus_cooldown": ["graphics_ocean", "巨型章鱼攻击间隔（秒）", 2.5, 0.5, 10.0, 0.1],
	"graphics_octopus_pursuit": ["graphics_ocean", "巨型章鱼追踪距离（米）", 32.0, 8.0, 64.0, 1.0],
	"graphics_octopus_quality": ["graphics_ocean", "章鱼触腕物理质量", 3.0, 1.0, 4.0, 1.0],
	"graphics_octopus_difficulty": ["graphics_ocean", "章鱼挣脱难度", 4.0, 1.0, 8.0, 1.0],
	"graphics_octopus_duration": ["graphics_ocean", "章鱼吸附时间（秒）", 8.0, 1.0, 30.0, 1.0],
	"graphics_octopus_strength": ["graphics_ocean", "章鱼吸附强度", 1.0, 0.5, 2.0, 0.1],
	"graphics_octopus_range": ["graphics_ocean", "章鱼感知距离（米）", 10.0, 2.0, 24.0, 1.0],
	"graphics_octopus_giants": ["graphics_ocean", "巨型章鱼数量", 1.0, 0.0, 3.0, 1.0],
	"graphics_octopus_count": ["graphics_ocean", "普通章鱼数量", 4.0, 0.0, 8.0, 1.0],
	"graphics_octopus_enabled": ["graphics_ocean", "章鱼（需深海床）", true],
	"graphics_marine_particles": ["graphics_ocean", "海雪与微泡（海中潜水时）", true],
	"graphics_marine_snow_count": ["graphics_ocean", "海雪数量", 112., 0., 192., 1.],
	"graphics_marine_bubble_count": ["graphics_ocean", "微泡数量", 24., 0., 48., 1.],
	"graphics_underwater_depth_tint": ["graphics_ocean", "海水深度染色", 1., 0., 1.5, .05],
	"graphics_ocean_detail": ["graphics_ocean", "海面细节（1 低至 4 最高）", 3.0, 1.0, 4.0, 1.0],
	"graphics_ocean_weather": ["graphics_ocean", "天气驱动海浪", true],
	"graphics_ocean_speed": ["graphics_ocean", "海浪速度倍率", 1.0, 0.0, 3.0, 0.05],
	"graphics_ocean_shallow": ["graphics_ocean", "浅水透底深度（米）", 0.6, 0.1, 2.0, 0.1],
	"graphics_ocean_deep": ["graphics_ocean", "深水不透明深度（米）", 12.0, 2.5, 20.0, 0.1],
	"graphics_ocean_refraction": ["graphics_ocean", "水面折射（中档及以上）", true],
	"graphics_ocean_refraction_strength": ["graphics_ocean", "水面折射强度", 1.0, 0.0, 2.0, 0.05],
	"graphics_ocean_caustics": ["graphics_ocean", "浅海焦散（中档及以上）", true],
	"graphics_ocean_caustics_strength": ["graphics_ocean", "浅海焦散强度", 1.0, 0.0, 3.0, 0.05],
	"graphics_ocean_normal_strength": ["graphics_ocean", "海面细波法线强度", 1., 0., 2., .05],
	"graphics_ocean_foam": ["graphics_ocean", "浪花与岸边泡沫", true],
	"graphics_ocean_contact_foam": ["graphics_ocean", "水面接触泡沫", true],
	"graphics_ocean_foam_width": ["graphics_ocean", "接触泡沫宽度（米）", .45, .05, 1.5, .05],
	"graphics_ocean_foam_amount": ["graphics_ocean", "泡沫强度", 1.0, 0.0, 2.0, 0.05],
	"graphics_ocean_waterline": ["graphics_ocean", "海面半潜分屏", true],
	"graphics_ocean_meniscus": ["graphics_ocean", "水线折光强度", 1., 0., 2., .05],
	"graphics_underwater": ["graphics_ocean", "水下画面效果", true],
	"graphics_underwater_shafts": ["graphics_ocean", "水下光束（中档及以上）", true],
	"graphics_underwater_caustics": ["graphics_ocean", "水下焦散（中档及以上）", true],
	"graphics_underwater_refraction": ["graphics_ocean", "水下仰视折射（中档及以上）", true],
	"graphics_underwater_fog_density": ["graphics_ocean", "水下雾密度倍率", 1.0, 0.0, 3.0, 0.05],
	"graphics_underwater_visibility": ["graphics_ocean", "水下能见距离（米）", 60.0, 5.0, 150.0, 1.0],
	"graphics_underwater_shaft_quality": ["graphics_ocean", "水下光束密度（1–3 档）", 2., 1., 3., 1.],
	"organ_water_suspension": ["organs", "水下脏器悬浮", true],
	"organ_water_buoyancy": ["organs", "水下浮力倍率", .99, 0., 1.2, .01],
	"organ_water_drag": ["organs", "水下阻力（每秒）", 6., 0., 18., .5],
	"graphics_underwater_shaft_strength": ["graphics_ocean", "水下光束强度", 1.0, 0.0, 3.0, 0.05],
	"graphics_wet_ground": ["graphics_coast", "雨后地面潮湿材质", true],
	"graphics_snow_ground": ["graphics_coast", "地面积雪材质", true],
	"graphics_foliage_wind": ["graphics_coast", "风吹动植被", true],
	"graphics_water_wind": ["graphics_coast", "风影响水面", true],
	"map_overhead": ["map_detail", "允许打开俯视地图", true],
	"map_room_preview": ["map_detail", "房间内预览城市地图", true],
	"map_click_teleport": ["map_detail", "俯视图点选传送", true],
	"map_player_pin": ["map_detail", "俯视图显示当前位置", true],
	"map_destination_pin": ["map_detail", "俯视图显示目的地", true],
	"prop_bed_spawn": ["props", "允许生成检查床", true],
	"prop_monitor_spawn": ["props", "允许生成内窥镜显示器", true],
	"prop_bed_access": ["props", "允许使用检查床", true],
	"prop_bed_actions": ["props", "允许检查床上的专用动作", true],
	"prop_monitor_access": ["props", "内窥镜显示器交互", true],
	"prop_monitor_video": ["props", "内窥镜显示器播放画面", true],
	"weapon_fire_audio": ["combat_feedback", "枪械开火音效", true],
	"weapon_reload_audio": ["combat_feedback", "枪械换弹音效", true],
	"weapon_dry_audio": ["combat_feedback", "空仓扣扳机音效", true],
	"weapon_audio_db": ["combat_feedback", "枪械音效音量（分贝）", 0.0, -40.0, 6.0, 1.0],
	"weapon_magazines": ["combat_feedback", "抛出实体弹匣", true],
	"weapon_pump": ["combat_feedback", "霰弹枪泵动外观动画", true],
	"weapon_impact_sparks": ["combat_feedback", "硬表面命中火花", true],
	"weapon_impact_surface": ["combat_feedback", "硬表面弹痕", true],
	"weapon_impact_blood": ["combat_feedback", "角色命中血迹", true],
	"weapon_water_impact": ["combat_feedback", "弹头命中水花", true],
	"melee_punch_damage": ["combat", "拳击对路人基础伤害", 12.0, 0.0, 60.0, 1.0],
	"npc_kick_ragdoll": ["combat", "踢击击倒路人", true],
	"npc_kick_impulse": ["combat", "踢击击飞力度", 1.0, 0.0, 3.0, 0.1],
	"npc_punch_ragdoll": ["combat", "连续拳击击倒路人", true],
	"npc_punch_ragdoll_count": ["combat", "击倒所需拳数", 3.0, 1.0, 10.0, 1.0],
	"npc_punch_combo_window": ["combat", "连拳计时窗口（秒）", 4.0, 0.5, 6.0, 0.1],
	"npc_melee_push": ["combat", "近战推动路人布娃娃", true],
	"npc_punch_push": ["combat", "拳击推动力度", 0.6, 0.0, 3.0, 0.1],
	"npc_kick_push": ["combat", "踢击推动力度", 1.2, 0.0, 3.0, 0.1],
	"melee_kick_extend": ["combat", "扩大踢击判定", true],
	"melee_kick_reach": ["combat", "踢击额外前伸（米）", 0.25, 0.05, 0.40, 0.01],
	"melee_kick_damage": ["combat", "踢击对路人基础伤害", 23.0, 0.0, 80.0, 1.0],
	"melee_combo": ["combat", "拳脚连击衔接", true],
	"melee_combo_reset": ["combat", "招式完成后连击保留（秒）", 0.9, 0.0, 2.0, 0.05],
	"melee_combo_window": ["combat", "动作内连击窗口宽度倍率", 1.0, 0.2, 2.0, 0.05],
	"npc_gun_hearing": ["npc_reactions", "路人听见枪声", true],
	"npc_gun_hearing_radius": ["npc_reactions", "枪声听觉距离（米）", 45.0, 5.0, 100.0, 1.0],
	"npc_gun_sight": ["npc_reactions", "路人看见开火反应", true],
	"npc_hit_reaction": ["npc_reactions", "路人短时受击动作", true],
	"npc_injury_foot": ["npc_reactions", "路人脚部伤势与步态", true],
	"npc_injury_leg": ["npc_reactions", "路人腿部伤势与跛行", true],
	"npc_injury_body": ["npc_reactions", "路人躯干伤势与步态", true],
	"npc_injury_neck": ["npc_reactions", "路人颈部伤势与步态", true],
	"npc_injury_crawl": ["npc_reactions", "路人重伤倒地与爬行", true],
	"npc_vehicle_getup": ["npc_reactions", "路人撞倒后自动起身", true],
	"npc_vehicle_down_time": ["npc_reactions", "路人撞倒后躺地混合（秒）", 0.32, 0.12, 5.0, 0.01],
	"npc_rest_sit": ["npc_reactions", "沙滩坐地休息", true],
	"npc_rest_lie": ["npc_reactions", "沙滩躺下休息", true],
	"companion_swim_follow": ["companion_detail", "伙伴跟随游泳与潜水", true],
	"companion_stance": ["companion_detail", "伙伴同步地面姿态", true],
	"companion_sprint": ["companion_detail", "伙伴跑步追赶", true],
	"companion_greeting": ["companion_detail", "伙伴靠近时点头", true],
	"pair_style_mutual_caress_1": ["pair_actions", "手部双人互动", true],
	"pair_style_pair_fisting": ["pair_actions", "双人拳交", true],
	"pair_style_pair_belly_strike": ["pair_actions", "双人腹击", true],
	"pair_style_pair_stomp_belly": ["pair_actions", "双人踩腹", true],
	"pair_style_pair_dagger_belly": ["pair_actions", "匕首刺腹", true],
	"pair_style_pair_finger_navel": ["pair_actions", "手指插脐", true],
	"player_step_up": ["locomotion", "自动踏上台阶", true],
	"player_step_down": ["locomotion", "台阶与边缘地面贴合", true],
	"player_step_height": ["locomotion", "自动踏步高度（米）", 0.3, 0.05, 0.55, 0.01],
	"swim_surface_draft": ["swimming", "水面游泳吃水深度（米）", 1.18, 0.85, 1.4, 0.01],
	"swim_entry_depth": ["swimming", "入水切换游泳深度（米）", 1.05, 0.55, 1.5, 0.01],
	"swim_buoyancy": ["swimming", "水面浮力响应", 9.0, 1.0, 18.0, 0.5],
	"swim_climb_shore": ["swimming", "自动攀上浅滩", true],
	"hair_inertia": ["secondary", "头发惯性", 0.55, 0.0, 1.0, 0.01],
	"hair_gravity": ["secondary", "头发重力", -3.0, -10.0, 0.0, 0.1],
	"blink_speed": ["secondary", "单次眨眼速度倍率", 1.0, 0.25, 3.0, 0.05],
	"corpse_stomp": ["interaction", "走过尸体时施加踩踏冲量", true],
	"ship_enabled": ["vehicle_ship", "启用船舶系统", true],
	"ship_deck_distance": ["vehicle_ship", "空船精细甲板碰撞距离（米）", 1000., 850., 5000., 50.],
	"ship_moor": ["vehicle_ship", "码头空船（进入城市时）", true],
	"ship_moor_limit": ["vehicle_ship", "每个码头空船上限", 3., 0., 5., 1.],
	"ship_moor_probability": ["vehicle_ship", "泊位有船概率（%）", 50., 0., 100., 1.],
	"ship_zone": ["vehicle_ship", "分区空船（进入城市时）", true],
	"ship_zone_count": ["vehicle_ship", "分区空船数量", 8., 0., 10., 1.],
	"ship_routes": ["vehicle_ship", "有人航线船", true],
	"ship_route_dock": ["vehicle_ship", "航线船靠港停留", true],
	"ship_route_steal": ["vehicle_ship", "允许夺取航线船", true],
	"ship_route_count": ["vehicle_ship", "航线船总数", 6., 0., 8., 1.],
	"ship_route_speed": ["vehicle_ship", "航线船航速倍率", 1., .25, 1.5, .05],
	"ship_route_distance": ["vehicle_ship", "航线船物理切换距离（米）", 120., 40., 400., 5.],
	"ship_route_avoid": ["vehicle_ship", "航线船避让半径倍率", 1., .75, 2., .05],
	"ship_bow": ["vehicle_ship", "船头水花", true],
	"ship_bow_strength": ["vehicle_ship", "船头水花强度", 1., 0., 3., .05],
	"ship_spray": ["vehicle_ship", "船舷与船头飞沫", true],
	"ship_spray_amount": ["vehicle_ship", "飞沫数量倍率", 1., 0., 3., .05],
	"ship_wake": ["vehicle_ship", "船尾尾流与艏浪", true],
	"ship_wake_strength": ["vehicle_ship", "尾流强度倍率", 1., 0., 3., .05],
	"ship_wake_count": ["vehicle_ship", "最大尾流船数", 3., 0., 4., 1.],
	"ship_wake_length": ["vehicle_ship", "尾流长度倍率", 1., .25, 3., .05],
	"ship_wake_width": ["vehicle_ship", "尾流宽度倍率", 1., .25, 3., .05],
	"ship_wake_limit": ["vehicle_ship", "最大尾流贴片数", 96., 8., 192., 1.],
	"ship_spawn": ["vehicle_ship", "允许菜单生成船舶", true],
	"ship_water_board": ["vehicle_ship", "允许水中登船", true],
	"ship_board_distance": ["vehicle_ship", "水中登船距离（米）", 2.5, .5, 8., .1],
	"ship_board_time": ["vehicle_ship", "登船过渡时间（秒）", .6, .1, 3., .05],
	"ship_carry": ["vehicle_ship", "甲板随船移动", true],
	"ship_inherit": ["vehicle_ship", "离开甲板继承速度", true],
	"ship_leave_scale": ["vehicle_ship", "离开甲板速度倍率", 1., 0., 3., .05],
	"ship_buoyancy": ["vehicle_ship", "浮力倍率", 1., .75, 1.5, .05],
	"ship_wave": ["vehicle_ship", "波浪响应倍率", 1., .1, 2., .05],
	"ship_planing": ["vehicle_ship", "加速抬艏与转弯内倾", true],
	"ship_agility": ["vehicle_ship", "中小船转向灵敏倍率", 1., .5, 2., .05],
	"ship_bank_scale": ["vehicle_ship", "转弯内倾角倍率", 1., 0., 2., .05],
	"ship_arcade": ["vehicle_ship", "灵敏操控（加速、制动与浅水辅助）", true],
	"ship_accel": ["vehicle_ship", "游戏加速倍率", 1., .25, 3., .05],
	"ship_brake": ["vehicle_ship", "制动强度倍率", 1., .25, 3., .05],
	"ship_shallow_floor": ["vehicle_ship", "浅水推力与航速下限", .6, 0., 1., .05],
	"ship_thrust": ["vehicle_ship", "推力倍率", 1., .25, 3., .05],
	"ship_speed": ["vehicle_ship", "最高航速倍率", 1., .25, 2., .05],
	"ship_steering": ["vehicle_ship", "转向倍率", 1., .25, 2., .05],
	"ship_drag": ["vehicle_ship", "水阻倍率", 1., .25, 3., .05],
	"fleet_detail": ["vehicle_fleet", "车队材质细节", true],
	"fleet_detail_normal": ["vehicle_fleet", "车队法线强度", 0.25, 0., 1., 0.01],
	"fleet_detail_roughness": ["vehicle_fleet", "车队粗糙度变化", 0.2, 0., 0.5, 0.01],
	"fleet_bike": ["vehicle_fleet", "自行车双轮平衡（新生成）", true],
	"fleet_lean": ["vehicle_fleet", "自行车最大压弯角（度）", 24., 0., 40., 1.],
	"fleet_pedestrian": ["vehicle_fleet", "自行车允许在行人区骑行", true],
	"fleet_fork": ["vehicle_fleet", "叉车后轮转向（新生成）", true],
	"fleet_rear_angle": ["vehicle_fleet", "叉车后轮转角（度）", 48., 5., 70., 1.],
	"fleet_loader": ["vehicle_fleet", "装载机铰接转向（新生成）", true],
	"fleet_hitch_angle": ["vehicle_fleet", "装载机铰接角（度）", 35., 5., 45., 1.],
	"fleet_tracks": ["vehicle_fleet", "挖掘机履带差速（新生成）", true],
	"fleet_turn_rate": ["vehicle_fleet", "挖掘机转速（度/秒）", 45., 5., 90., 1.],
	"fleet_lift": ["vehicle_fleet", "剪叉车平台升降（新生成）", true],
	"fleet_lift_speed": ["vehicle_fleet", "平台升降速度（米/秒）", 0.6, 0.1, 1.5, 0.05],
	"fleet_lift_height": ["vehicle_fleet", "平台最高高度（米）", 3.14, 1.8, 3.14, 0.01],
	"fleet_parked": ["vehicle_fleet", "停放工程车（下次载入）", true],
	"fleet_airport_count": ["vehicle_fleet", "机场停放数量", 2., 0., 2., 1.],
	"fleet_harbor_count": ["vehicle_fleet", "港口工厂停放数量", 2., 0., 3., 1.],
	"fleet_spawn": ["vehicle_fleet", "允许菜单生成车队载具", true],
	"fleet_boost": ["vehicle_fleet", "车队氮气加速键生效", true],
	"fleet_boost_mult": ["vehicle_fleet", "车队氮气加速键动力倍率", 1.45, 1.0, 2.5, 0.05],
	"fleet_boost_top_mult": ["vehicle_fleet", "车队氮气加速键极速倍率", 1.18, 1.0, 1.6, 0.02],
	"fleet_torque_curve": ["vehicle_fleet", "车队低速扭矩与换挡曲线", true],
	"fleet_anti_roll": ["vehicle_fleet", "车队防倾杆强度倍率", 1.0, 0.0, 2.0, 0.05],
	"fleet_steer_assist": ["vehicle_fleet", "车队转向灵敏与辅助倍率", 1.0, 0.0, 2.0, 0.05],
	"fleet_speed": ["vehicle_fleet", "车队最高速度倍率", 1.0, 0.25, 2.0, 0.05],
	"fleet_accel": ["vehicle_fleet", "车队加速度倍率", 1.0, 0.25, 2.0, 0.05],
	"fleet_stability": ["vehicle_fleet", "车队行驶稳定辅助", true],
	"fleet_stability_strength": ["vehicle_fleet", "车队稳定辅助强度", 1., 0., 2., .05],
	"fleet_grip": ["vehicle_fleet", "车队抓地力倍率", 1.0, 0.25, 2.0, 0.05],
	"fleet_brake": ["vehicle_fleet", "车队制动力倍率", 1.0, 0.25, 2.0, 0.05],
	"car_service_brake": ["vehicle_car", "跑车行车制动", true],
	"car_brake_scale": ["vehicle_car", "跑车行车制动力倍率", 1.0, 0.25, 2.0, 0.05],
	"car_steering": ["vehicle_car", "跑车转向", true],
	"car_steer_scale": ["vehicle_car", "跑车转向幅度倍率", 1.0, 0.3, 1.5, 0.05],
	"car_spring_scale": ["vehicle_car", "跑车悬挂弹簧刚度倍率", 1.0, 0.6, 1.8, 0.05],
	"car_damper_scale": ["vehicle_car", "跑车悬挂阻尼倍率", 1.0, 0.5, 2.0, 0.05],
	"car_doors": ["vehicle_car", "车门上下车动画", true],
	"car_passengers": ["vehicle_car", "伙伴乘坐副驾驶", true],
	"plane_pitch": ["vehicle_plane", "战机俯仰输入", true],
	"plane_roll": ["vehicle_plane", "战机滚转输入", true],
	"plane_yaw": ["vehicle_plane", "战机偏航输入", true],
	"plane_taxi_steer": ["vehicle_plane", "战机地面转向", true],
	"plane_speed_brake": ["vehicle_plane", "战机空中减速板", true],
	"plane_wheel_brake": ["vehicle_plane", "战机地面轮刹", true],
	"plane_pitch_scale": ["vehicle_plane", "战机俯仰输入倍率", 1.0, 0.25, 1.5, 0.05],
	"plane_roll_scale": ["vehicle_plane", "战机滚转输入倍率", 1.0, 0.25, 1.5, 0.05],
	"plane_yaw_scale": ["vehicle_plane", "战机偏航输入倍率", 1.0, 0.25, 1.5, 0.05],
	"plane_spring_scale": ["vehicle_plane", "起落架悬挂刚度倍率", 1.0, 0.6, 1.8, 0.05],
	"plane_damper_scale": ["vehicle_plane", "起落架悬挂阻尼倍率", 1.0, 0.5, 2.0, 0.05],
	"vehicle_cam_recenter": ["vehicle_camera", "载具镜头自动回正", true],
	"vehicle_cam_car_slide": ["vehicle_camera", "跑车镜头跟随行驶方向", true],
	"vehicle_cam_plane_roll": ["vehicle_camera", "战机追踪镜头跟随滚转", true],
	"vehicle_cam_distance": ["vehicle_camera", "追踪镜头距离倍率", 1.0, 0.5, 2.0, 0.05],
	"vehicle_cam_car_fov": ["vehicle_camera", "跑车追踪视野（°）", 55.0, 35.0, 95.0, 1.0],
	"vehicle_cam_plane_fov": ["vehicle_camera", "战机追踪视野（°）", 62.0, 35.0, 95.0, 1.0],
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
	"roof_climb": ["parkour", "车顶攀爬", true],
	"roof_carry": ["parkour", "车顶随车移动", true],
	"roof_inherit": ["parkour", "离开车顶继承速度", true],
	"roof_height": ["parkour", "车顶搜索高度（米）", 3.5, 1.0, 5.0, 0.05],
	"roof_smoothing": ["parkour", "随车插值比例", 1.0, 0.0, 1.0, 0.05],
	"roof_slide": ["parkour", "车顶惯性滑动阈值（米/秒²，0 关闭）", 0.0, 0.0, 30.0, 0.5],
	"parkour_vault": ["parkour", "翻越矮障碍", true],
	"parkour_mantle": ["parkour", "撑上平台", true],
	"parkour_hang": ["parkour", "抓挂边缘", true],
	"parkour_climb": ["parkour", "悬挂攀上", true],
	"parkour_shimmy": ["parkour", "悬挂横移", true],
	"parkour_roll": ["parkour", "落地翻滚", true],
	"parkour_roll_height": ["parkour", "触发翻滚落差（米）", 3.5, 1.0, 8.0, 0.1],
	"player_swim": ["swimming", "游泳", true],
	"player_depth_readout": ["swimming", "显示潜水深度", false],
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
	"vehicle_tyre_tracks": ["vehicle", "轮胎印与雪地车辙", true],
	"vehicle_skid_tracks": ["vehicle", "打滑与手刹轮胎印", true],
	"vehicle_snow_tracks": ["vehicle", "雪地车辙", true],
	"vehicle_mark_slip": ["vehicle", "留印滑移速度（米/秒）", 3.8, .5, 12., .1],
	"vehicle_track_life": ["vehicle", "轮胎印消退时间（秒）", 6., 1., 20., .5],
	"vehicle_wheel_splash": ["vehicle", "车轮水花", true],
	"vehicle_wheel_snow": ["vehicle", "车轮扬雪", true],
	"vehicle_spray_strength": ["vehicle", "车轮水花与扬雪强度", 1., 0., 2., .05],
	"vehicle_water_sinking": ["vehicle", "汽车与战机深水沉没报废", true],
	"vehicle_flood_seconds": ["vehicle", "进水时间（秒）", 7., 1., 30., .5],
	"vehicle_wreck_recycle": ["vehicle", "回收远处沉底残骸（含自有载具）", true],
	"vehicle_wreck_distance": ["vehicle", "残骸回收距离（米）", 150., 50., 1000., 10.],
	"vehicle_wreck_timeout": ["vehicle", "沉底后等待（秒）", 120., 30., 900., 10.],
	"vehicle_water_fx": ["vehicle", "载具入水水花与气泡", true],
	"vehicle_handbrake": ["vehicle", "跑车手刹", true],
	"vehicle_auto_gear": ["vehicle", "战机自动起落架", true],
	"vehicle_nitro": ["vehicle", "跑车氮气加速", true],
	"vehicle_afterburner": ["vehicle", "战机加力", true],
	"vehicle_gear": ["vehicle", "允许切换起落架", true],
	"vehicle_engine_scale": ["vehicle", "跑车引擎功率倍率", 1.0, 0.5, 1.5, 0.05],
	"vehicle_thrust_scale": ["vehicle", "战机推力倍率", 1.0, 0.5, 1.5, 0.05],
	"weather_thunder_db": ["weather", "雷声音量（分贝）", -8.0, -40.0, 0.0, 1.0],
	"organ_idle_pause": ["graphics", "透视关闭时暂停器官更新", true],
	"graphics_water_splashes": ["graphics", "水花特效", true],
	"graphics_water_splash_scale": ["graphics", "水花尺寸倍率", 1.0, 0.25, 2.0, 0.05],
	"graphics_clouds": ["graphics", "近景立体云", true],
	"graphics_lens": ["graphics", "阳光镜头光效", true],
	"graphics_mirror": ["graphics", "房间实时镜面", true],
	"weapon_fire": ["combat", "玩家枪械开火", true],
	"melee_punch": ["combat", "出拳", true],
	"melee_kick": ["combat", "踢击", true],
	"npc_watch": ["npc_watch", "路人围观", true],
	"npc_crowd_radius": ["npc_watch", "围观触发半径（米）", 25, 5, 60, 1],
	"npc_crowd_max": ["npc_watch", "最多围观人数", 8, 1, 20, 1],
	"npc_crowd_ring": ["npc_watch", "围观圈半径（米）", 3.0, 1.5, 8, 0.1],
	"npc_crowd_patience": ["npc_watch", "无新事件后离开时间（秒）", 20, 5, 120, 1],
	"npc_crowd_follow": ["npc_watch", "围观圈跟随玩家", true],
	"npc_recruit": ["npc_recruitment", "路人招募", true],
	"npc_recruit_female_chance": ["npc_recruitment", "女性和平招募几率", 0.40, 0, 1, 0.01],
	"npc_recruit_male_chance": ["npc_recruitment", "男性和平招募几率", 0.30, 0, 1, 0.01],
	"npc_recruit_reveal_bonus": ["npc_recruitment", "女性开放穿着加成", 0.15, 0, 0.5, 0.01],
	"npc_recruit_range": ["npc_recruitment", "招募互动距离（米）", 2.2, 1, 5, 0.1],
	"npc_force_recruit": ["npc_recruitment", "强制招募", true],
	"npc_companion_max": ["npc_recruitment", "路人同伴上限", 4, 0, 8, 1],
	"npc_companion_follow_distance": ["npc_recruitment", "路人同伴跟随距离（米）", 2.5, 1, 8, 0.1],
	"npc_crowd_refresh": ["npc_watch", "持续互动感知间隔（秒）", 2.0, 0.5, 5.0, 0.5],
	"npc_crowd_limit": ["npc_watch", "最远跟随距离（米）", 12.0, 2.0, 40.0, 1.0],
	"npc_crowd_pair": ["npc_watch", "围观双人互动", true],
	"npc_crowd_tools": ["npc_watch", "围观工具互动", true],
	"npc_companion_pair": ["npc_recruitment", "路人同伴分身互动", true],
	"npc_companion_actions": ["npc_recruitment", "路人同伴互动", true],
	"npc_companion_duration": ["npc_recruitment", "互动时长（秒）", 5.0, 1.0, 15.0, 1.0],
	"npc_wardrobe": ["npc_wardrobe", "路人换装", true],
	"npc_undress": ["npc_wardrobe", "同伴脱衣指令", true],
	"npc_force_undress": ["npc_wardrobe", "投降后强制脱衣", true],
	"npc_undress_anim": ["npc_wardrobe", "脱衣动画", true],
	"npc_undress_step_time": ["npc_wardrobe", "每件脱衣耗时（秒）", 1.2, 0.3, 4, 0.1],
	"npc_drops": ["npc_wardrobe", "掉落衣物", true],
	"npc_drop_lifetime": ["npc_wardrobe", "衣物保留时间（秒）", 10.0, 2, 60, 1],
	"npc_drop_max": ["npc_wardrobe", "同屏掉落衣物上限", 12, 0, 40, 1],
	"npc_drop_flatten": ["npc_wardrobe", "衣物厚度比例", 0.05, 0.02, 0.3, 0.01],
	"npc_accessory_limit": ["npc_wardrobe", "配饰同时穿戴上限", 16, 1, 16, 1],
	"npc_show_model_name": ["npc_life", "显示模型名", false],
	"npc_labels": ["npc_life", "显示路人头顶标签", true],
	"npc_label_distance": ["npc_life", "标签淡出距离（米）", 10.0, 3.0, 60.0, 1.0],
	"npc_lod_extended": ["npc_life", "扩展路人精细距离", true],
	"npc_obey_crossings": ["npc_life", "路人沿步道行走并遵守过街信号", true],
	"npc_jaywalk_probability": ["npc_life", "每次选路违规过街概率", 0., 0., 1., .01],
	"npc_walk_phase_sync": ["npc_locomotion", "路人步态相位同步", true],
	"npc_walk_stop_grace": ["npc_locomotion", "路人停步缓冲（秒）", 0.2, 0.0, 0.4, 0.01],
	"npc_step_up": ["npc_locomotion", "路人跳上低障碍", true],
	"npc_step_height": ["npc_locomotion", "路人最大跨越高度（米）", 0.30, 0.10, 0.40, 0.01],
	"npc_skin_pose_sync": ["npc_locomotion", "路人骨骼姿势同步", true],
	"city_seam_repairs": ["city_seams", "城市地面接缝补面", true],
	"city_seam_sink_mm": ["city_seams", "接缝补面额外下沉（毫米）", 0.0, 0.0, 10.0, 1.0],
	"npc_lod_near": ["npc_life", "精细模型距离（米）", 40.0, 15.0, 80.0, 1.0],
	"npc_lod_mid": ["npc_life", "中景距离（米）", 75.0, 30.0, 120.0, 1.0],
	"npc_lod_far": ["npc_life", "远景距离（米）", 110.0, 50.0, 160.0, 1.0],
	"npc_flee_run_anim": ["npc_life", "逃跑使用奔跑动作", true],
	"npc_chat": ["npc_life", "路人聊天", true],
	"npc_rest": ["npc_life", "路人沙滩休息", true],
	"npc_idle_actions": ["npc_life", "路人站姿闲置动作", true],
	"npc_density_apron": ["npc_life", "机场停机坪 / 跑道人口倍率", 1.0, 0., 2., .05],
	"npc_density_terminal": ["npc_life", "航站楼人口倍率", 1.0, 0., 2., .05],
	"npc_density_street": ["npc_life", "街道人口倍率", 1.0, 0., 2., .05],
	"npc_density_commercial": ["npc_life", "广场 / 商业区人口倍率", 1.0, 0., 2., .05],
	"npc_density_residential": ["npc_life", "住宅区人口倍率", 1.0, 0., 2., .05],
	"npc_density_beach": ["npc_life", "海滩人口倍率", 1.0, 0., 2., .05],
	"npc_density_industrial": ["npc_life", "工业区人口倍率", 1.0, 0., 2., .05],
	"npc_density_wilderness": ["npc_life", "荒野人口倍率", 1.0, 0., 2., .05],
	"npc_spawn_rate": ["npc_life", "自动生成频率（次/秒）", 1.0, 0., 2., .05],
	"npc_density_time": ["npc_life", "人口随游戏时间变化", true],
	"npc_swim": ["npc_life", "路人下水游泳", true],
	"traffic_patrol": ["npc_police", "警车巡逻", true],
	"traffic_pursue": ["npc_wanted", "警车追捕", true],
	"traffic_report_theft": ["npc_wanted", "警察目击抢车触发通缉", true],
	"traffic_backup": ["npc_wanted", "警车增援", true],
	"traffic_pursuers": ["npc_wanted", "追捕警车上限", 2., 1., 2., 1.],
	"traffic_backup_time": ["npc_wanted", "警车增援间隔（秒）", 25., 5., 90., 1.],
	"traffic_pursuit_speed": ["npc_wanted", "追捕车速倍率", 1.15, .8, 1.6, .05],
	"traffic_dismount": ["npc_wanted", "警车停车后警察下车", true],
	"traffic_beacons": ["npc_police", "红蓝警灯", true],
	"traffic_yield_police": ["npc_police", "普通车让行亮灯警车", true],
	"traffic_roadblocks": ["npc_wanted", "前方设路障", true],
	"traffic_block_distance": ["npc_wanted", "路障距离（米）", 120., 80., 180., 5.],
	"traffic_block_cap": ["npc_wanted", "路障数量上限", 1., 1., 2., 1.],
	"traffic_block_gap": ["npc_wanted", "路障通行宽度（米）", 3.5, 3.25, 3.75, .05],
	"npc_wanted": ["npc_wanted", "通缉追捕", true],
	"npc_flee": ["npc_life", "路人逃跑", true],
	"npc_surrender": ["npc_life", "路人举手投降", true],
	"npc_panic_spread": ["npc_life", "恐慌在人群中传播", true],
	"npc_peer_avoid": ["npc_life", "路人相互避让", true],
	"npc_bump": ["npc_life", "路人受碰后退", true],
	"npc_death_ragdoll": ["npc_life", "路人死亡布娃娃", true],
	"npc_vehicle_ragdoll": ["npc_life", "路人撞倒布娃娃", true],
	"npc_bullet_push": ["npc_life", "子弹推动路人布娃娃", true],
	"npc_bullet_force": ["npc_life", "子弹冲击力", 1.0, 0.0, 3.0, 0.1],
	"npc_player_push": ["npc_life", "玩家推动路人布娃娃", true],
	"npc_player_force": ["npc_life", "玩家推动力", 1.0, 0.0, 3.0, 0.1],
	"npc_flee_speed": ["npc_life", "路人逃跑峰值速度（米/秒）", 3.2, 2.0, 8.0, 0.1],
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
	"weather_puddles": ["weather", "湿地水洼与天空倒影", true],
	"weather_puddle_amount": ["weather", "水洼覆盖倍率", 1., .25, 1.5, .05],
	"weather_rings": ["weather", "地面雨圈与水洼涟漪", true],
	"weather_water_rings": ["weather", "海面与泳池雨纹", true],
	"weather_ripple_strength": ["weather", "水洼与水面雨纹强度", 1., 0., 2., .05],
	"graphics_key_shadows": ["graphics", "主光源阴影", true],
	"weather_precip_fx": ["weather", "雨雪粒子与雨纹总开关", true],
	"weather_thunder": ["weather", "雷声", true],
	"graphics_msaa": ["graphics", "三维抗锯齿（MSAA）", true],
	"xray_viscera_mode": ["xray", "允许切换到内脏专视", true],
	"surgery_access": ["organs", "允许进入手术模式", true],
	"surgery_cut_speed": ["organs", "切割动画速度倍率", 1.0, 0.25, 3.0, 0.05],
	"surgery_standing": ["organs", "允许站姿手术", true],
}

var _core_values := {}


# Columns correspond to QUALITY_NAMES. Zero keeps the platform render scale.
enum Quality { LOW, MEDIUM, HIGH, ULTRA, CUSTOM }
const QUALITY_NAMES := ["低", "中", "高", "最高", "自定义"]
const QUALITY_VALUES := {
	"graphics_lamp_warmth_enabled": [false, true, true, true],
	"graphics_night_asphalt_enabled": [false, false, true, true],
	"graphics_street_reflection_enabled": [false, false, true, true],
	"graphics_window_variation_enabled": [false, true, true, true],
	"graphics_violet_haze_enabled": [false, false, true, true],
	"graphics_day_sun_enabled": [false, true, true, true],
	"graphics_tower_glass_enabled": [false, true, true, true],
	"graphics_paving_enabled": [false, false, true, true],
	"graphics_leaf_color_enabled": [false, true, true, true],
	"graphics_street_trees_enabled": [false, false, true, true],
	"graphics_street_trees": [40., 55., 85., 115.],
	"graphics_furniture_enabled": [false, false, true, true],
	"graphics_furniture": [40., 55., 85., 115.],
	"traffic_physics_cap": [2., 3., 4., 6.],
	"traffic_patch_cap": [0., 2., 4., 6.],
	"traffic_loop_cap": [2., 4., 6., 8.],
	"traffic_driver_cap": [2., 3., 4., 6.],
	"traffic_local_density": [.45, .55, .65, .75],
	"traffic_far_count": [40., 100., 180., 300.],
	"traffic_cap": [14., 26., 40., 56.],
	"traffic_distance": [160., 195., 230., 300.],
	"render_scale": [.5, .75, 0., 1.],
	"graphics_key_shadows": [false, false, true, true],
	"graphics_msaa": [false, false, true, true],
	"graphics_msaa_samples": [1., 1., 1., 3.],
	"city_ao_enabled": [false, false, true, true],
	"volumetric_light_enabled": [false, false, true, true],
	"night_atmosphere_enabled": [false, true, true, true],
	"city_bloom_enabled": [false, false, true, true],
	"terrain_detail_enabled": [false, false, true, true],
	"surface_pbr_enabled": [false, true, true, true],
	"city_lights_enabled": [true, true, true, true],
	"city_light_quality": [0, 0, 1, 2],
	"neon_glow_enabled": [false, false, true, true],
	"graphics_clouds": [false, false, true, true],
	"graphics_far_clouds": [false, true, true, true],
	"graphics_cirrus_enabled": [false, false, true, true],
	"graphics_cloud_bank_enabled": [false, true, true, true],
	"graphics_cumulus_enabled": [false, true, true, true],
	"graphics_cloud_detail": [1., 1., 2., 3.],
	"graphics_cloud_steps": [3., 4., 6., 6.],
	"graphics_lens": [false, false, true, true],
	"graphics_mirror": [false, false, true, true],
	"graphics_water_splashes": [false, true, true, true],
	"graphics_water_splash_scale": [.5, .75, 1., 1.],
	"graphics_reef_enabled": [true, true, true, true],
	"graphics_reef_count": [72., 180., 360., 600.],
	"graphics_reef_sway": [.5, .8, 1., 1.],
	"graphics_reef_fish": [true, true, true, true],
	"graphics_reef_fish_count": [12., 24., 42., 64.],
	"graphics_school_count": [32., 80., 176., 320.],
	"graphics_fish_range": [20., 28., 36., 44.],
	"graphics_fish_spa": [true, true, true, true],
	"graphics_fish_spa_radius": [3., 3.5, 4., 5.],
	"graphics_fish_spa_still": [2., 2., 2., 2.],
	"graphics_fish_spa_max": [2., 4., 6., 8.],
	"graphics_fish_spa_scare": [2.5, 2.5, 2.5, 2.5],
	"graphics_octopus_dry": [60.0, 60.0, 60.0, 60.0],
	"graphics_octopus_damage": [3.0, 5.0, 7.0, 9.0],
	"graphics_octopus_cooldown": [4.0, 3.0, 2.5, 2.0],
	"graphics_octopus_pursuit": [16.0, 24.0, 32.0, 40.0],
	"graphics_octopus_quality": [1.0, 2.0, 3.0, 4.0],
	"graphics_octopus_difficulty": [2.0, 3.0, 4.0, 5.0],
	"graphics_octopus_duration": [4.0, 6.0, 8.0, 10.0],
	"graphics_octopus_strength": [0.8, 0.9, 1.0, 1.1],
	"graphics_octopus_range": [6.0, 8.0, 10.0, 12.0],
	"graphics_octopus_giants": [0.0, 1.0, 1.0, 2.0],
	"graphics_octopus_count": [1.0, 2.0, 4.0, 6.0],
	"graphics_octopus_enabled": [true, true, true, true],
	"graphics_marine_particles": [false, true, true, true],
	"graphics_marine_snow_count": [0., 48., 112., 192.],
	"graphics_marine_bubble_count": [0., 12., 24., 48.],
	"graphics_underwater_depth_tint": [1., 1., 1., 1.],
	"graphics_ocean_detail": [1., 2., 3., 4.],
	"graphics_water_glint": [false, true, true, true],
	"graphics_underwater": [true, true, true, true],
	"graphics_underwater_shaft_quality": [1., 1., 2., 3.],
	"graphics_underwater_shafts": [false, false, true, true],
	"graphics_wet_ground": [false, true, true, true],
	"graphics_snow_ground": [false, true, true, true],
	"graphics_foliage_wind": [false, true, true, true],
	"weather_puddles": [false, true, true, true],
	"weather_puddle_amount": [.25, .65, 1., 1.],
	"weather_rings": [false, false, true, true],
	"weather_water_rings": [false, false, true, true],
	"weather_ripple_strength": [0., .5, 1., 1.],
	"fleet_detail": [false, false, true, true],
	"vehicle_tyre_tracks": [false, true, true, true],
	"vehicle_wheel_splash": [false, true, true, true],
	"vehicle_wheel_snow": [false, true, true, true],
	"ship_deck_distance": [850., 900., 1000., 5000.],
	"ship_route_count": [2., 4., 6., 8.],
	"ship_bow": [true, true, true, true],
	"ship_spray": [false, true, true, true],
	"ship_wake": [true, true, true, true],
	"ship_wake_count": [1., 2., 3., 4.],
	"ship_wake_limit": [8., 48., 96., 192.],
	"npc_lod_extended": [false, true, true, true],
	"npc_lod_near": [25., 30., 40., 80.],
	"npc_lod_mid": [55., 60., 75., 120.],
	"npc_lod_far": [80., 90., 110., 160.],
	"npc_density_apron": [.6, .8, 1., 1.2],
	"npc_density_terminal": [.6, .8, 1., 1.2],
	"npc_density_street": [.6, .8, 1., 1.2],
	"npc_density_commercial": [.6, .8, 1., 1.2],
	"npc_density_residential": [.6, .8, 1., 1.2],
	"npc_density_beach": [.6, .8, 1., 1.2],
	"npc_density_industrial": [.6, .8, 1., 1.2],
	"npc_density_wilderness": [.6, .8, 1., 1.2],
	"npc_spawn_rate": [.5, .75, 1., 1.5],
	"npc_population_cap": [5, 8, 14, 22],
}
var quality_preset := Quality.HIGH


func apply_quality_preset(index: int) -> void:
	if index < 0 or index >= Quality.CUSTOM:
		return
	# Publish the complete snapshot before notifying listeners. In particular
	# the three LOD distances must never clamp against the previous tier.
	var updated: Array[String] = []
	for key: String in QUALITY_VALUES:
		var value: Variant = QUALITY_VALUES[key][index]
		if not CORE_SETTINGS.has(key):
			set(key, value)
		elif core_value(key) != value:
			_core_values[key] = _core_normalize(key, value)
			updated.append(key)
	quality_preset = index
	if is_inside_tree():
		apply_render_scale()
	save_cfg(false)
	for key in updated:
		core_setting_changed.emit(key)
	changed.emit()


# Old saves keep all overrides. A custom selection stays custom even when
# a later edit happens to restore the last changed value.
func _validate_quality() -> void:
	if quality_preset == Quality.CUSTOM:
		return
	for key: String in QUALITY_VALUES:
		var expected: Variant = QUALITY_VALUES[key][quality_preset]
		var actual: Variant = core_value(key) if CORE_SETTINGS.has(key) else get(key)
		if key == "render_scale" and expected == 0.:
			expected = default_render_scale()
			actual = effective_render_scale()
		if actual is float and is_equal_approx(actual, expected):
			continue
		if actual != expected:
			quality_preset = Quality.CUSTOM
			return


# 运行时控制器共享覆盖值；写入统一经过 set_core_value。
func core_overrides() -> Dictionary:
	return _core_values


func core_value(key: String) -> Variant:
	return _core_values.get(key, CORE_SETTINGS[key][2])


func night_value(effect: String, disabled := 0.) -> float:
	var key := "graphics_" + effect
	return core_value(key) if core_value(key + "_enabled") else disabled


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
	var requested: Variant = normalized
	match key:
		"npc_lod_near":
			normalized = minf(normalized, core_value("npc_lod_mid") - 1.)
		"npc_lod_mid":
			normalized = clampf(normalized, core_value("npc_lod_near") + 1., core_value("npc_lod_far") - 1.)
		"npc_lod_far":
			normalized = maxf(normalized, core_value("npc_lod_mid") + 1.)
	if normalized == core_value(key):
		if requested != normalized:
			core_setting_changed.emit(key)
		return
	_core_values[key] = normalized
	save_cfg(false)
	core_setting_changed.emit(key)

var menu_roomy := true
var menu_collapsible := true
var menu_scroll_width := 34
var menu_spacing := 10
var numeric_input_mode := false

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
var npc_population_cap := 14
var city_ao_enabled := true
var volumetric_light_enabled := true
var night_atmosphere_enabled := true
var city_bloom_enabled := true
var terrain_detail_enabled := true
var surface_pbr_enabled := true
var city_lights_enabled := true
const NIGHT_DEFAULT := 1.35
var night_brightness := NIGHT_DEFAULT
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
	if key in ["graphics_msaa", "graphics_msaa_samples"]:
		var levels := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]
		get_viewport().msaa_3d = levels[int(core_value("graphics_msaa_samples"))] if core_value("graphics_msaa") else Viewport.MSAA_DISABLED


const LEGACY_TRAFFIC := {
	"traffic_local_density": [.75, .8, .85, .9],
	"traffic_far_count": [96., 200., 360., 600.],
	"traffic_cap": [24., 40., 66., 90.],
}


func _load_core(c: ConfigFile) -> void:
	for key: String in CORE_SETTINGS:
		if c.has_section_key("core", key):
			var saved: Variant = c.get_value("core", key)
			if key == "npc_flee_speed" and not c.has_section_key("core", "npc_flee_run_anim") and (saved is float or saved is int) and saved == 4.4:
				saved = CORE_SETTINGS[key][2]
			_core_values[key] = _core_normalize(key, saved)
	# CUSTOM saves lost their original tier. Match each legacy value independently.
	if not c.has_section_key("graphics", "traffic_defaults_213"):
		var tier := clampi(int(c.get_value("graphics", "quality_preset", Quality.HIGH)), 0, Quality.CUSTOM)
		for key in LEGACY_TRAFFIC:
			if not c.has_section_key("core", key):
				continue
			for i in 4:
				if (tier == i or tier == Quality.CUSTOM) and is_equal_approx(core_value(key), LEGACY_TRAFFIC[key][i]):
					_core_values[key] = QUALITY_VALUES[key][i]
					break
	if core_value("npc_lod_mid") <= core_value("npc_lod_near"):
		_core_values["npc_lod_mid"] = core_value("npc_lod_near") + 1.
	if core_value("npc_lod_far") <= core_value("npc_lod_mid"):
		_core_values["npc_lod_far"] = core_value("npc_lod_mid") + 1.


func load_cfg() -> void:
	var c := ConfigFile.new()
	_core_values.clear()
	if c.load(PATH) != OK:
		return
	_load_core(c)
	menu_roomy = bool(c.get_value("menu", "roomy", true))
	menu_collapsible = bool(c.get_value("menu", "collapsible", true))
	menu_scroll_width = clampi(int(c.get_value("menu", "scroll_width", 34)), 26, 48)
	menu_spacing = clampi(int(c.get_value("menu", "spacing", 10)), 6, 18)
	numeric_input_mode = bool(c.get_value("debug", "numeric_input_mode", false))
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
	npc_population_cap = clampi(int(c.get_value("npc", "population_cap", 14)), 0, 60)
	city_light_quality = clampi(int(c.get_value("graphics", "city_light_quality", 1)), 0, 2)
	neon_glow_enabled = bool(c.get_value("graphics", "neon_glow_enabled", true))
	city_ao_enabled = bool(c.get_value("graphics", "city_ao_enabled", true))
	volumetric_light_enabled = bool(c.get_value("graphics", "volumetric_light_enabled", true))
	night_atmosphere_enabled = bool(c.get_value("graphics", "night_atmosphere_enabled", true))
	city_bloom_enabled = bool(c.get_value("graphics", "city_bloom_enabled", true))
	terrain_detail_enabled = bool(c.get_value("graphics", "terrain_detail_enabled", true))
	surface_pbr_enabled = bool(c.get_value("graphics", "surface_pbr_enabled", true))
	city_lights_enabled = bool(c.get_value("graphics", "city_lights_enabled", true))
	night_brightness = clampf(float(c.get_value("graphics", "night_brightness", NIGHT_DEFAULT)), 0., 2.)
	if not c.has_section_key("graphics", "night_v2"):
		if night_brightness == 1.0:
			night_brightness = NIGHT_DEFAULT
		c.set_value("graphics", "night_brightness", night_brightness)
		c.set_value("graphics", "night_v2", true)
		c.save(PATH)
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
	quality_preset = clampi(int(c.get_value("graphics", "quality_preset", Quality.HIGH)), Quality.LOW, Quality.CUSTOM)
	# Older preset saves predate ambient traffic and ocean detail. Preserve their selected tier.
	if quality_preset != Quality.CUSTOM:
		# Only migrate the old tier's exact cap. Preserve custom limits, including zero.
		if not c.has_section_key("graphics", "npc_density_216"):
			if not c.has_section_key("npc", "population_cap") or npc_population_cap == [8, 16, 24, 60][quality_preset]:
				npc_population_cap = QUALITY_VALUES.npc_population_cap[quality_preset]
			for key: String in QUALITY_VALUES:
				if (key.begins_with("npc_density_") or key == "npc_spawn_rate") and not c.has_section_key("core", key):
					_core_values[key] = QUALITY_VALUES[key][quality_preset]
		# The previous low preset disabled both legacy particle effects.
		# It now keeps the two shader effects and gates particles separately.
		if quality_preset == Quality.LOW and not c.has_section_key("core", "ship_wake_count"):
			_core_values.ship_bow = true
			_core_values.ship_wake = true
		for key in [
				"graphics_night_asphalt_enabled", "graphics_street_reflection_enabled", "graphics_window_variation_enabled",
				"graphics_violet_haze_enabled", "graphics_day_sun_enabled", "graphics_tower_glass_enabled",
				"graphics_paving_enabled", "graphics_leaf_color_enabled", "graphics_street_trees_enabled",
				"graphics_street_trees", "graphics_furniture_enabled", "graphics_furniture",
				"graphics_lamp_warmth_enabled", "graphics_cirrus_enabled", "graphics_cloud_bank_enabled", "graphics_cumulus_enabled",
				"graphics_cloud_detail", "graphics_cloud_steps", "ship_route_count", "ship_spray", "ship_wake_count", "graphics_ocean_detail",
				"graphics_reef_enabled", "graphics_reef_count", "graphics_reef_sway",
				"graphics_reef_fish", "graphics_reef_fish_count", "graphics_school_count", "graphics_fish_range",
				"graphics_fish_spa", "graphics_fish_spa_radius", "graphics_fish_spa_still", "graphics_fish_spa_max", "graphics_fish_spa_scare",
				"graphics_octopus_dry",
				"graphics_octopus_damage",
				"graphics_octopus_cooldown",
				"graphics_octopus_pursuit",
				"graphics_octopus_enabled", "graphics_octopus_count", "graphics_octopus_giants", "graphics_octopus_range",
				"graphics_octopus_strength", "graphics_octopus_duration", "graphics_octopus_difficulty", "graphics_octopus_quality",
				"graphics_marine_particles",
				"graphics_marine_snow_count",
				"graphics_marine_bubble_count",
				"graphics_underwater_depth_tint",
				"traffic_local_density", "traffic_far_count", "traffic_cap", "traffic_distance", "traffic_physics_cap", "traffic_driver_cap", "traffic_patch_cap", "traffic_loop_cap"]:
			if not c.has_section_key("core", key):
				_core_values[key] = QUALITY_VALUES[key][quality_preset]
	_validate_quality()


func save_cfg(notify := true) -> void:
	_validate_quality()
	var c := ConfigFile.new()
	c.load(PATH)
	# Mark new saves even when the run toggle is still at its default.
	c.set_value("core", "npc_flee_run_anim", core_value("npc_flee_run_anim"))
	for key: String in _core_values:
		c.set_value("core", key, _core_values[key])
	c.set_value("menu", "roomy", menu_roomy)
	c.set_value("menu", "collapsible", menu_collapsible)
	c.set_value("menu", "scroll_width", menu_scroll_width)
	c.set_value("menu", "spacing", menu_spacing)
	c.set_value("debug", "numeric_input_mode", numeric_input_mode)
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
	c.set_value("graphics", "night_v2", true)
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
	c.set_value("graphics", "traffic_defaults_213", true)
	c.set_value("graphics", "npc_density_216", true)
	c.set_value("graphics", "quality_preset", quality_preset)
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


func set_numeric_input_mode(on: bool) -> void:
	if numeric_input_mode != on:
		numeric_input_mode = on
		save_cfg(false)
		numeric_input_mode_changed.emit(on)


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
