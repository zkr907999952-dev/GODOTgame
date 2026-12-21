# CODE_MAP — 核心代码索引（自动生成）

由 `python3 tools/gen_code_map.py` 生成；改动核心文件后请重新生成。先在这里定位文件 / 函数行号，再去大文件精确跳转，避免全库盲搜。

格式：`文件 (行数, 函数数) — 职责`；下一行是关键函数 `名称:行号`（按全库引用次数挑选，最多 8 个）。

- **scripts/organs/organ_rig.gd** (11410 行, 504 函数) — 体内脏器 + 腹壁透视 + 软组织互动（移植自网页 rouchangmoniqi3 figure.tsx）。
  - setup:284, prolapse:4171, vagina_canal:4418, viscera_meshes:5277, set_xray_enabled:6580, abdomen_frame:7440, step:7530, belly_snap:8940
- **scripts/surgery/surgery_system.gd** (10262 行, 532 函数) — 手术模式：检查床上进入 / 退出，直线/环状预览切口、层状腹壁、可剥离皮瓣。
  - setup:192, is_active:218, toggle:1073, enter_surgery:1083, restore_body:1150, set_tool:1268, debug_forceps_end:6526, cervix_world:7175
- **scripts/hud.gd** (6090 行, 277 函数) — 中文 HUD：设置 / 互动 / 摄像机 面板（对齐网页 overlay 结构，精简版）。
  - setup:248, sync:2930, close_panels:2935, reticle_mode:3319, set_touch_ui:3629, debug_force_mobile:3656, is_map_open:3920, is_wheel_open:3954
- **scripts/player_controller.gd** (3517 行, 215 函数) — player_controller
  - get_weapons:323, get_surgery:337, get_vagina_mode:341, get_organs:379, is_dead:395, restore_body:603, get_camera:752, set_play_mode:1792
- **scripts/interact/endoscope_mode.gd** (2903 行, 152 函数) — t117u 内窥镜模式（第一版：功能优先，模型是占位几何）。挂在受控角色上（player_controller 创建，get_endoscope
  - is_active:290, organs:308, enter:407, exit:468, wheel:608, set_tool:647, hold:1054, tip_world:1150
- **scripts/ui/endoscope_ui.gd** (1070 行, 37 函数) — t117u 内窥镜 HUD：「内窥镜」入口按钮（紧挨「阴道互动」右侧）、插入位置选择框、探头画面小窗（右上，叠加位置文字）、
  - setup:116, endoscope:378, is_active:385, show_picker:423, choose_target:450, set_fullscreen:473, refresh_site_buttons:493, choose_site:507
- **scripts/interact/cross_section_view.gd** (2733 行, 96 函数) — 断面图辅助小窗。默认在选中长柄金属球时于右上角打开。
  - setup:78, set_visible_on:91, toggle:121, set_view_mode:125, longitudinal_plane:132, debug_section_state:570, debug_cap_thickness:664, deactivate:2707
- **scripts/body/vulva_flaps.gd** (2772 行, 94 函数) — 0.4.05：外阴皮肤分瓣（为之后「拨开外阴露出阴道通道」做准备）。
  - build:95, spread:398, introitus_opening:453, introitus_half_extents:465, hinge:503, contact:851, mouth_loop:879, debug_mesh_quality:2556
- **scripts/interact/vagina_mode.gd** (755 行, 58 函数) — 阴道互动模式：检查床上进入（T-15：观察视角也可以当前站姿直接进入，不上床），镜头飞到外阴，
  - setup:52, is_active:62, enter:175, exit:218, toggle:259, set_tool:266, tool_controller:343, cervix_world:529
- **scripts/ui/touch_controls.gd** (1254 行, 80 函数) — 触屏操作（移植网页 scene.tsx 触摸手势 + overlay.tsx 第一人称虚拟摇杆 / 按钮 + fp-control.ts Cro
  - setup:72, set_enabled:78, vp:112, flight_stick_center:255, flight_yaw_slider_rect:268, stick_center:332, buttons:519, zoom_rect:613
- **scripts/game_settings.gd** (332 行, 32 函数) — 少量持久化设置（user://settings.cfg）。
  - save_cfg:107, set_bullet_cam_enabled:131, set_bullet_cam_chance:138, set_no_reload:176, set_bullet_hole_penetrate:199, set_render_scale:254, effective_ui_scale:273, set_si_mode:325
- **scripts/game_root.gd** (1100 行, 66 函数) — 主场景：地图（房间 / 城市大地图）切换、俯视地图传送、统一按键路由。
  - action_for_key:192, on_exam_bed:253, switch_map:461, open_overhead:549, close_overhead:564, get_clones:621, apply_xray_enabled:656, spawn_clone:767
- **scripts/surgery/surgery_geom.gd** (3049 行, 74 函数) — 手术腹网格：从蒂法上半身 Dress 取出腹部、生成腹腔内壁，
  - make_cavity:778, skin_vertex:835, world_positions:865, sync_twin_faces:1068, ray_hit_mesh:1559, simplify_path:1791, resample_index_loop:2208, tri_quality:2866
- **scripts/surgery/soft_organ.gd** (3023 行, 157 函数) — 0.4.12（t63u / t64u）：子宫 / 膀胱扯出改为真正的动态段链，不再沿固定轨道整体平移。
  - level:270, is_extracted:288, cervix_world:301, fundus_world:307, tube_chain_active:400, setup:666, carry:1789, step:2039
- **scripts/interact/uterus_balloon_tool.gd** (404 行, 28 函数) — t183u / t184u（0.4.89）阴道互动「子宫气球」：黑色乳胶气球 + 细软导管。
  - setup:29, activate:79, deactivate:91, set_diameter:124, set_balloon_ml:142, locked:171, begin_drag:175, update_drag:182
- **scripts/interact/ball_rod_tool.gd** (2237 行, 131 函数) — 长柄金属球：镀铬圆杆 + 末端圆球，直径滑条同时改外形和碰撞。
  - setup:105, radius:206, tip_world:214, set_diameter:257, debug_set_depth:375, debug_fundus_lift:426, fundus_contact_depth:430, rod_axis_world:829
- **scripts/body/prolapse/prolapse_controller.gd** (1793 行, 111 函数) — 子宫脱垂系统（中央控制器）。
  - setup:91, is_active:98, amount:102, cervix_world:201, model:214, trigger:491, reset:671, step:1055
- **scripts/organs/gut_physics.gd** (764 行, 49 函数) — 0.4.80 消化道互动物理：在 GutSegments 之上按固定步长推进压力 / 内容物 / 生命值。
  - bind:65, capacity_of:94, inject:175, extract:234, balloon_ml:281, step:393, total_contents:607, reset:619
- **scripts/organs/uniform_flush.gd** (15 行, 2 函数) — 0.4.35：帧末把 organ_rig 标脏的材质 uniform 统一写一次（最高 process_priority，排在所有 _proce
  - _ready:7, _process:13
- **shaders/skin_xray.gdshader** (51 行, 1 函数) — 躯干皮肤（PurpleDress / Skin）：复刻导入的 StandardMaterial3D + 腹壁透视挖孔（网页 attachXray
  - fragment:14
- **shaders/skin_xray_fade.gdshader** (23 行, 1 函数) — 腹壁透视半透明覆盖层（网页 attachXray fade overlay）：只画孔洞区域，越靠中心越透明
  - fragment:11
- **shaders/skin_common.gdshaderinc** (299 行, 16 函数) — 皮肤材质参数（从导入的 StandardMaterial3D 拷贝）+ 透视区域 + 皮肤凹陷
  - fp_clipped:37, torso_profile:58, xray_hole_analytic:74, xray_hole:111, smoother:132, fist_offset:139, vertex:229, anus_hole_cut:267
- **shaders/organ.gdshader** (330 行, 3 函数) — 体内脏器（大肠/小肠/子宫/膀胱/卵巢…）：湿润、微透光的粉红组织。
  - vertex:42, fragment:130, light:284
- **shaders/organ_common.gdshaderinc** (986 行, 40 函数) — 腹部透视 / 脏器互动 公共代码（移植自网页 figure.tsx injectXray + belly-strike.ts + perista
  - to_ab:19, ab_dir_to_world:24, strike_offset:29, drag_offset:63, dent_offset:120, stadium_sdf:137, smooth_push:394, canal_stretch:686
- **shaders/organ_vertex.gdshaderinc** (552 行, 24 函数) — 0.4.37：脏器（阴道/子宫/宫腔/附件/肠/膀胱）顶点位移，organ.gdshader 与断面 section_cap/section_c
  - organ_torso_profile:22, organ_fist_offset:38, pulse:126, scope_sphere_offset:180, scope_os_w:197, scope_line_offset_w:204, gut_pull_rot1:266, organ_offsets:438
- **shaders/vulva_soft.gdshader** (42 行, 2 函数) — 0.4.41：扩张器的位移全部由 CPU（vulva_flaps 前庭行）算好，这里不再叠加 speculum_offset（以前双重位移，接缝
  - vertex:19, fragment:33
- **shaders/uterus_balloon.gdshader** (34 行, 2 函数) — t183u / t184u（0.4.89）：子宫气球（黑色乳胶）。小阶段是普通球；巨胀阶段（uinf_a.w > 0）顶点走与子宫同一个椭球重映
  - vertex:16, fragment:30

## 其他脚本（按行数，前 22）
- scripts/weapons/weapon_system.gd (3383 行) — 武器模块（第一人称 / 角色控制模式）。
- scripts/vehicles/vehicle_system.gd (2400 行) — Vehicle manager: city/room default spawns, menu spawn/clear, enter/exit,
- scripts/validate_headless.gd (1377 行) — Headless self-check: load main, sample walk, exercise blink + hair Verle
- scripts/soft_secondary.gd (1135 行) — Hair Verlet + eyelid blink + chest/belly breath (from soft-skeleton.ts).
- **scripts/face_expression.gd** — 0.4.111 / t254u：面部骨骼表情层（预设/张嘴/手部），SoftLoco 在 SoftSecondary 之后调用；HUD「表情测试」。
- scripts/weapons/ballistics.gd (1095 行) — 弹道：真实弹头网格按速度 / 重力 / 阻力飞行，扫掠检测避免高速穿透。
- scripts/weapons/bullet_cam.gd (984 行) — 狙击精英式弹道特写：判定本发将命中肠道 / 子宫后，慢动作从枪口跟随弹头，
- scripts/surgery/gut_rope.gd (927 行) — 0.4.03：用手术钳从开放创口里扯出来的一段小肠袢（Verlet 链条）。
- scripts/vehicles/plane_visuals.gd (878 行) — Fighter visual rig ported from rouchangmoniqi3 vehicles.tsx preparePlane
- scripts/soft_loco.gd (862 行) — Drive Skeleton3D from web loco-clips.json (same pick/sample/apply as sof
- scripts/hit_reaction.gd (819 行) — 活体受击反馈：在命中部位叠加短暂的局部骨骼抖动，再回弹到动画姿势。
- scripts/ragdoll_system.gd (731 行) — Godot 4 PhysicalBoneSimulator3D 布娃娃：运行时按蒂法骨架生成胶囊 / 盒子碰撞，
- scripts/interact/section_contour_fill.gd (680 行) — 用剖切面与「变形后的真实网格」求交，把截面围成的区域涂成该网格的切面色。
- scripts/body/prolapse/prolapse_uterus_model.gd (676 行) — 脱垂专用的简化子宫 + 宫颈模型（t68u）：脱垂期间替换原子宫 / 宫颈网格。
- scripts/vehicles/car_controller.gd (661 行) — Sports-car physics: RigidBody3D + per-wheel RayCast3D suspension, ported
- scripts/corpse_drag.gd (639 行) — 第一人称尸体拖拽：收起武器且准星指向尸体时，在原开火键位置显示切换按钮；E 同样切换。
- scripts/vehicles/plane_controller.gd (633 行) — Rewritten 0.2.22 aerodynamic flight model on a Jolt RigidBody3D.
- scripts/interact/extracted_uterus_link.gd (619 行) — 0.4.17（t5u）：手术把子宫从腹部创口扯出体外后，阴道互动模式插入长柄钢球。
- scripts/vehicles/vehicle_common.gd (611 行) — Shared helpers for vehicle models (facing, AABB, name search, mesh utils
- scripts/organs/insert_tools.gd (573 行) — 拳交 / 刺刀 / 长刺刀（移植自网页 rouchangmoniqi3 src/lib/softbody/fist-play.ts + bayo
- scripts/clone_doll.gd (543 行) — 分身人偶：与本体同一模型（网格 / 贴图 / 动画 JSON / 脏器网格全部共享资源），站立待机、
- scripts/vehicles/car_visuals.gd (515 行) — Sports-car visual rig. Wheels and steering wheel follow the raycast-car
- scripts/surgery/speculum_tool.gd (510 行) — 手术模式「阴道扩张器」：沿阴道轴闭合插入、滑条开合、柔体撑开阴道壁，

## 测试
- `scripts/tests/`：175 个测试；最新版本测试：v0549_endoscope_ui_hud_check, v0550_check, v0551_check, v0552_check
- 精简运行：`python3 tools/run_test_brief.py <test_name>`（完整日志在 `/workspace/notes/wip/test-logs/`）
