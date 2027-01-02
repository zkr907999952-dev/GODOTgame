# 接手指南（HANDOFF）

给后续接手的机器人：先读完本页再动手，能省掉大量摸索。  
仓库 https://github.com/zkr907999952-dev/GODOTgame，分支 `main`，本地 `/workspace/projects/GODOTgame`。  
每个版本的详细改动史在 README.md（按版本倒序）；本页只讲「现在是什么样、怎么干活、哪里有坑」。

## 0.4.267 · GB-215 水下体积光束与半潜水线（版本码 310）

- 修复相机近裁面切开波浪时海床发白、出现暗带的问题。水线上方保留天空和浪面，下方按距离与深度染色。近裁面完全入水后逐渐切换到全屏水雾。
- 海洋设置新增“海面半潜分屏”（默认开启）和“水线折光强度”（默认 1，范围 0–2，步长 0.05，支持赋值模式）。旧存档自动使用默认值，泳池不启用分屏。
- Waterline 仅在局部浪高上下 0.6 米内显示，复用近裁面四角的实时海面网格高度，只读深度。真机需检查斜视浪峰、缓慢出入水和远海接缝。

- OceanWaterSystem 的 GodRays 共用一个 MultiMesh，密度 1–3 档提交 25 / 49 / 81 个四边形。顶点着色器按世界格点定位，在换格前淡出边缘。LightShafts 仅在投影焦散生效时绘制无细分全屏四边形。
- 保留预设 [1,1,2,3]、日照和浑浊度衰减、80 米截止。真机验收时斜向游过格线并仰视，检查光束视差、边缘淡出、角色遮挡和帧耗。

## 0.4.266 · GB-215 鱼群好奇与鱼疗（版本码 309）

- `reef_fish_system.gd` 复用鱼群空间哈希和原有分频更新。`fish_spa.gd` 每隔 0.24 秒最多招募一条，按玩家实时骨架及 `RagdollSystem.BONES` 胶囊半径计算鱼嘴接触，随后退开。只允许手、前臂、上臂、肩后、小腿、脚和上背。路径避开骨盆、腹部和前胸，手术、开放伤口、工具伤口或生命值未满时暂停。
- 海洋设置 `graphics_fish_spa` 默认开，四档半径 3/3.5/4/5 米、上限 2/4/6/8 条，默认静候 2 秒、惊逃 2.5 米/秒。专项 `gb215_fish_spa_check`，版本入口 `v04266_check`。胶囊近似皮肤，真机需检查游姿变化时的贴合度。

## 0.4.265 · GB-217 章鱼缠绕与远海追击、GB-215 海面与水下悬浮（版本码 308）

- GB-215 海面近层开启深度写入。CPU 与着色器同步将涌浪和岸边冲高在半径 1050～1340 米衰减至零，1430 米完成远海着色，1432～1440 米为同潮位重叠区。远处接触泡沫与碎浪降亮。真机沿浪谷、浅滩及远海交界检查 V 形缺口和透明物遮挡。
- underwater_shafts 沿用焦散合成通道，在固定 96×54 网格上沿视线取 2、5.5、11 米样点，按折射光方向投到实时水面，复用前两组波相和焦散贴图。片元按场景深度和水面裁剪。graphics_underwater_shaft_quality 四档为 1/1/2/3，开关沿用关/关/开/开。待真机复核横移视差、抬头汇聚及 19 FPS 场景耗时。
- scripts/surgery/water_suspension.gd 按链锚点采样可见海洋或泳池，0.32 米内渐入，按时间平滑。以主波估计海流，Verlet 质点相对速度衰减同时抑制摆动。gut_rope、soft_organ（含附件）、adnexa_chain、prolapse_controller 体外链保留原抓取和约束。手术模式 organ_water_suspension 默认开，buoyancy 默认 0.99，drag 默认 6/s。专项 gb215_underwater_check 覆盖预设、赋值、浸没和恢复。
- `scripts/octopus_system.gd` 沿用七个白名单窗口。双腕以蒙皮顶点、表面法线和骨轴建立局部坐标，每帧求触腕骨姿态。前臂和小腿用圆柱近似，躯干限短弧，保护区包含骨盆、腹部正中、胸前和面部。整姿势检查失败时隐藏，攻击也须通过检查。换模型后需重新核验半径、窗口及保护区。
- 巨型按海床水深 ≥35 米投放，悬停在观察者附近水层。只追击游泳者，锁定 C_Spine_b 外侧，腕 7 命中后走玩家 apply_damage。离水按 is_swimming() 退出判定，保留 HOLD，计时独立于水下时限。DROP 扑动 2.5 秒后回收，地面高度用玩家脚下高度近似。
- 海洋类 graphics_octopus_ 新增 dry、damage、cooldown、pursuit。四档依次为 60 秒（各档相同）、3/5/7/9 点、4/3/2.5/2 秒、16/24/32/40 米。沿用预设缺项补齐与赋值模式。rough.png 红通道粗糙度、绿通道近似 AO，远景沿用自动 mipmap。
- v0597_swimming_check 未改断言。本轮同伴下潜 Y=-6.31，上岸玩家 X=304.11，fails=0。此前日志上岸仍在 X=338.11，PM 在 0.4.264 也复现上岸两项失败。入水点和水位跨次有差异，具体触发条件未定位。
- 版本入口 v04265_check 复用 gb217_octopus_check。PM 在沙箱外复核 OpenGL 和真机游泳、出水及受击，尤其检查运动中腕部贴合与保护区遮隐。

## 0.4.264 · GB-217 礁区与远海章鱼（版本码 307）

- `ocean_water_system.gd` 驱动 `octopus_system.gd`。普通与巨型共用 66 根骨骼和 8580／3432／1110 三角面的三级网格，LOD0 静止横跨约 0.762／6.10 米。腕链绑定姿势已卷曲，抓附时第一条腕沿原 +X 直链计算弯曲，每节仍为 0.05 米。八条八节弹簧链按质量分频更新，接触腕单独跟随。按距离切换网格，视锥外裁剪，远距离重放回海床。
- 仅在玩家游泳时按绑定姿势白名单查找皮肤外表顶点。双侧 Forearm、Foreleg、C_Spine_b 侧腰、C_Spine_c 上背、C_Head_a 后脑。按蒙皮权重更新位置与外法线，第二条腕在可达时吸附邻点。禁用骨盆、腹股沟、面部和腹部正中，腕段触及保护体积时隐藏并撤离。换角色网格后复核窗口和安全距离。
- 「互动」按下次数和快速游动累积挣脱量，阈值为强度乘难度，巨型再乘二。旧预设补齐 graphics_octopus_* 缺项。版本入口 v04264_check 复用 gb217_octopus_check，随后串行跑 gb215_fish_check、v0597_swimming_check。
- 三项最终 fails=0。v0597 前两次在同伴刚恢复追赶时采样失败，现将同伴潜泳断言移到原 90 帧等待的第 45 帧，保留潜水状态、蛙泳动作、Y 小于 −5.9 米和总时长。未改同伴行为。
- 源文件和生成脚本保存在仓库外 /workspace/notes/wip/gb217/ 的 fix.blend、fixbuild.py、fixpaint.py、render.py。Blender 复查 GLB 时设 disable_bone_shape=True，避免导入器生成辅助 Icosphere。PM 在沙箱外补跑 OpenGL fix_check，真机确认 ETC2 细节、接触位置、切档和帧率。
- 资产与许可：`assets/ocean/octopus/` 的模型、骨架和三张 1024² PBR 贴图由本项目用 Blender 4.2.3 和 Python 程序原创，沿用项目许可。用户参考图仅供观察，未复制像素或引入第三方模型、贴图。双排吸盘用颜色和法线表现。

## 0.4.263 · GB-216 NPC 分区人口与昼夜变化（版本码 306）

- 人口图将机场铺面归入普通街道、工业和商业区。刷人时按 city.glb 的 AirPort_Track 和 Airport_Front 世界 XZ 轮廓覆盖原分区。换地图后复核边界。原始人口图和热力图未改。
- 手动放置在投影到步道前检查垂直距离，超过 1 米拒绝，防止空中命中点被吸附到地面。
- npc_spawner.gd 每半秒维护人口，按生成区计数，进入飞行区另查工种。高档日间密度依次为飞行区 0.04、航站楼 0.7、街道 0.8、商业 1.3、住宅 0.65、海滩 1.5、工业 0.4、荒野 0.08。分区限额为 max(14, 总上限) × 有效密度 / 2 向上取整，飞行区另限 2 人，总上限仍生效。
- 游戏时间 5–9 点渐增，商业、街道、住宅和航站楼 21–24 点回落，其余 17–20 点回落。低谷取日间的 20%，海滩取 8%。游泳者共享海滩名额，保留最多 2 人。
- GameSettings 以 graphics/npc_density_216 标识迁移。旧预设上限 8/16/24/60 对应 5/8/14/22，自定义上限保留。NPC 生活分类通过 CORE_SETTINGS 自动接入赋值模式。串行检查 gb216_npc_density_check、v0640_npc_check、v0645_npc_life_check。机场帧率待真机确认。

## 0.4.262 · GB-215 潮汐、碎浪与接触泡沫（版本码 305）

- `ocean_water_system.gd` 从 HUD 共用的 `GameSettings.clock` 读取连续游戏小时，第一日零点为低潮。余弦周期为 12.42 游戏小时除以速度倍率。关闭潮汐回到 −4.60 米，手动潮位独立指定 0–2.5 米增量。静水判断用 `live_sea_level`，船舶浮力、泊位和游泳继续取局部波面。泳池水位和疏浚地形保持固定。
- 实测城市朝上的近平面中，Dock 约 760 平方米在 −3.6 米，Island_Ground 约 783 平方米在 −3.7 米。默认潮差 0.55 米，高潮 −4.05 米。2 米潮差时高潮 −2.60 米，低台没水且接近酒店泳池区，需注意浪峰。标准坡度 0.36 将碎浪宽度和上冲距离换算成垂向参数，实际水平距离随岸坡变化。
- `ocean_water.gdshader` 复用吸收计算的场景深度，水下关闭白沫。低、中、高、最高依次为单带、双带、双带叠细泡、三带叠细泡。保留原有泡沫强度键，旧配置缺项沿用默认值。
- `v04262_check` 复用 `gb215_tide_foam_check`。串行回归 `v0604_ocean_tide_horizon_check`、`gb215_underwater_check`、`gb215_bed_check`。PM 在沙箱外跑 OpenGL 的 `fix_check`，Android Vulkan Mobile 待真机确认接触白边、水下切换和码头高潮。

## 0.4.261 · GB-215 远海修复（版本码 304）

- 海面从半径 1340 米开始过渡，1430 米起使用与远海圆盘一致的着色。圆盘从 1436 米起覆盖，海面在 1440 米截止。两层共用水下透射、雾色和密度。完全潜水时天空雾覆盖为 1。海床外沿一次性生成 1200 米视觉延伸带，碰撞和深度查询保持原状。
- 俯视按垂直水深混合四段颜色，远海使用 184 米与旋转的 411 米涌浪。深水降低海床反射和自发光，55 米以下普通淤泥跳过沙石采样。离海面 54 米后关闭屏幕焦散投射，80 米后关闭海中光束。
- 鱼群按上传位置扩展各批次剔除盒。离样礁中心超过 70 米且相机在水下时，复用最多三群银鱼和一对鹦嘴鱼，回到 60 米内恢复锚点。复用空间哈希、相机局部视锥平面和批次计数。没有新增设置。
- 专项入口 `v04261_check` 复用 `gb215_underwater_check`。另测 `gb215_fish_check`、`gb211_ocean_check`、`gb215_bed_check`。日志在 `/workspace/notes/wip/gb215/codex/`。PM 在沙箱外补跑 OpenGL 的 `fix_check`。Android Vulkan Mobile 需复核水上水下拼接、俯视色带、鱼群实际绘制和同机同视角帧耗。

## 0.4.260 · GB-215 D 海水光学与悬粒（版本码 303）

- 海面吸收沿用浅水和不透明阈值，后者新档默认 12 米，保留旧档显式值。色相按光程独立计算，10 米后逐步混入共用离岸蓝。使用 highp，暂未加抖动。
- 晴天潜深 0/10/40/80/160 米对应能见度 60/48/28/18/12 米。环境雾和仰视透射共用密度与底色，近景乘色由 graphics_underwater_depth_tint 控制（0–1.5，默认 1）。泳池走旧曲线。光束高档两层、最高三层，60–80 米淡出。
- 海床、礁、鱼共用潮面下 4–24 米焦散衰减。中档由材质计算，高档以上入水时交叉淡入深度投影。graphics_marine_particles 低档关，其余开。graphics_marine_snow_count 四档 0/48/112/192，graphics_marine_bubble_count 为 0/12/24/48。单个 MultiMesh 固定 240 个槽，按当前相机位置循环，出水清零可见数。仅在海中开启水下效果时可见，不依赖深海床。三个新数值均支持赋值模式，旧预设补对应档，旧自定义档缺键用高档默认。
- 第一人称游泳镜头在波面抬升后，按渲染帧眼点复查头颈净空，沿用原有 7.5 厘米头部阈值。
- 已知：v0597_swimming_check 的上岸位置偶发未通过（本版两次停在 X=305.4 和 308.9，复跑 fails=0）。踩水镜头净空在 0.4.257–0.4.259 也会偶发失败。遇到时重复运行并记录位置，不放宽阈值。
- 专项 gb215_underwater_check，版本入口 v04260_check。PM 在沙箱外补跑 OpenGL3 的 fix_check，核对船舷遮挡、雨天日落色阶、迎光转身、礁鱼焦散与微泡排序。Android Vulkan Mobile 的深度精度、透明覆盖率与分档性能预算待真机确认。

## 0.4.259 · GB-215 C 礁鱼与鱼群（版本码 302）

- `OceanWaterSystem.fish` 由当前相机驱动，独立于水下后处理。开关、数量与画质变化标脏，下一次处理读取 `reef.anchors` 的世界坐标。海葵和珊瑚宿主不足时省略对应鱼种。银鱼沿样板区 X −160 附近三组矩形闭环巡游，关闭礁景时仍保留银鱼配额。关闭深海床停用全部鱼。
- `graphics_reef_fish` 默认开。低 / 中 / 高 / 最高档的 `graphics_reef_fish_count` 为 12/24/42/64，`graphics_school_count` 为 32/80/176/320，`graphics_fish_range` 为 20/28/36/44 米。默认高档。三个数值支持赋值模式，旧预设补齐缺键，旧自定义档沿用已有值。自定义数量按权重分配余数。
- `scripts/reef_fish_system.gd` 用 1.6 米三维网格搜索邻居，最多检查 32 个候选、取 12 尾。按群错开积分，进入 14 米内 30 Hz，退到 16 米外切回中距，中距 15 Hz，超出活动距离冻结，再远 12 米隐藏。视锥外停上传，离屏 1 秒停算。水上只更新 18 米内的群（5 Hz），内陆和泳池每半秒检查一次位置。船用带速度预测的有向盒，礁石和珊瑚用球，玩家用胶囊，狮子鱼对小鱼产生额外排斥。
- 鱼体按 Quaternius（CC0）模型的横截面厚度与侧视原图轮廓重新建网，八种鱼均采用双面侧投影和透明裁剪。银鱼采用 fish_generic2，紫粉花鲈采用 royal_gramma。八张侧视贴图由 AI 生成，未按 CC0 授权。用 Blender 4.2.3 离线去掉骨架和辅助球，减面后沿体长采样厚度，按原图宽高比重建截面并导出 OBJ。Godot 局部 −Z 朝前，+Y 朝上，体长归一到 1。2048×1024 图集按下表顺序排成 4×2。每格 512 像素，原图去白底后整幅缩放至 466×466，四周留 23 像素。UV 由局部 Z 和归一化 Y 线性计算，避免按列扭曲。Blender 验色时将蓝色背景与中性环境光分开，纯蓝环境光会令黄色偏绿。每种一个普通层 MultiMesh，使用导入 LOD，不投影。尾摆由 `shaders/reef_fish.gdshader` 读取 INSTANCE_CUSTOM 的相位、速度比、摆幅和亮度。

| 鱼种 | 模型 | 原图名（省略 .jpg） | 三角面 | 四档尾数 |
|---|---|---|---:|---|
| 小丑鱼 | clownfish | clownfish | 112 | 2/4/8/12 |
| 蓝倒吊 | blue_tang | blue_tang | 124 | 2/4/8/12 |
| 黄三角倒吊 | yellow_tang | yellow_tang | 100 | 2/6/10/16 |
| 角蝶 | moorish_idol | moorish_idol | 148 | 3/6/9/15 |
| 狮子鱼 | lionfish | lionfish | 208 | 1/2/3/5 |
| 鹦嘴鱼 | parrotfish | parrotfish | 172 | 2/2/4/4 |
| 银鱼 | fish_generic2 | silver_schooling_fish | 76 | 16/40/80/144 |
| 紫粉花鲈 | royal_gramma | purple_anthias | 60 | 16/40/96/176 |

专项 `gb215_fish_check`，版本入口 `v04259_check`。固定步长用低档全部 44 尾模拟 60 秒，另验四档数量、赋值模式、旧档与内陆停算。PM 在沙箱外跑 OpenGL3 的 `fix_check`，检查侧面贴图、狮子鱼鳍边、转向和尾摆。Android Vulkan Mobile 密群 CPU/GPU 帧耗、绘制调用、显存和实船穿越待真机确认。

## 0.4.258 · GB-215 B 海床材质与珊瑚礁（版本码 301）

- 海洋节点在泳池和疏浚数据就绪后生成礁景，绑定设置时再同步旧档补齐的预设。开关、数量和摆幅归入 graphics_ocean，默认开、360、1。数值沿用赋值模式。关闭深海床不生成礁景，关闭礁景清空宿主锚点。
- 世界种子 215，按 32 米块和类型合批。区 2–3 的样板区为 X −192 至 −128、Z 320 至 384，中央沿 X 留空 22.4 米。用 8 米网格筛选含海扇陡坡的地块，64 个采样点中有 57 个水深为 4–15 米。船舶泊位、进出通道、固定航线和泳池均避让。岩石为小型装饰，不改海床高度与碰撞。
- 低、中、高、最高档珊瑚分别为 72/180/360/600，草与海带合计 24/60/120/200。原有 640 个球形石块替换为 24/48/72/96 个扫描岩石。切档复用 MultiMesh，调整可见实例数、导入网格 LOD 偏好和 24/32/45/55 米整批裁剪距离。普通层 1，不投动态阴影。批次 C 读取 `OceanWaterSystem.reef.anchors` 的 anemone、coral 世界坐标数组，切档或开关后重新读取。
- 新增颜色图集 1024²、海床砂和礁岩各 512²、海葵 256²。ETC2 含 mip 约 1.04 MiB。保留原砂法线、粗糙度和焦散。红海扇 2 面、鹿角 176 面、脑珊瑚 112 面、海葵 216 面、草与海带各 48 面。专项 `gb215_reef_check`，版本入口 `v04258_check`。PM 在沙箱外跑 OpenGL3 的 `fix_check`，检查贴图接缝、海扇遮罩和摆动。Android Mobile 的绘制调用、显存和帧耗待真机确认。

| 素材 | 作者 | 许可与用途 |
|---|---|---|
| Poly Haven · Coast Sand 01 | Rob Tuytel | CC0，海床砂色 |
| Poly Haven · Boulder 01 | Rico Cilliers | CC0，扫描岩石减面至 396 个三角面 |

未找到合适的写实 CC0 珊瑚模型。本版用 Blender 离线生成鹿角珊瑚、脑珊瑚、海葵、红海扇卡片、海草和海带，配合项目提供的 AI 生成贴图。海扇按白底提取透明度并裁剪，海葵使用立体触手。未使用 CC-BY 模型，AI 贴图不列入上述 CC0 授权。

## 0.4.257 · GB-215 A 深海床、船舶吃水与自由潜水（版本码 300）

- 「环境 / 水面」可选择深海床和 80–160 米最大水深，每次调 10 米，默认 160 米。下次重新加载城市场景生效，房间与城市之间切换会复用已加载场景。关闭后恢复约 6–7.5 米浅海床，无法满足净空的大船会拒绝生成。画质档位不改变海床。
- 沿用自由潜水和上浮操作，无氧气、压力或伤害限制。「游泳与潜水」可打开默认隐藏的深度读数，显示颈部到当地波面的垂直距离。
- 「载具物理与动力」可关闭残骸回收或修改距离、等待时间。默认含玩家自有车、飞机和船，沉底稳定后超过 120 秒、无人乘坐且玩家与相机都离开 150 米外才回收。计算距离时还留出半个车身或船身长度。下沉全程保留碰撞，深于 35 米停止发泡。新增数值均支持赋值模式。

吃水按模型长度和同类船的常用载荷估算。区号 1 为港区、2 为近岸、3 为浅海、4 为远海。航段列是默认 160 米海床下实测的最低静水深度，单位均为米。

|船型|旧吃水|新吃水|校准依据|原区→新区|航段最浅|
|---|---:|---:|---|---|---:|
|支线集装箱船|3.20|6.00|92 米短支线船，取同级 6–8 米下限|4→4|62.90|
|阿姆斯特丹运河游船|0.60|1.00|19.37 米浅底运河客船|1→1|4.20|
|黄浦江游览船|1.05|1.40|26.03 米宽体内河客船，按载客工况|1→1|4.60|
|摩托游艇|0.70|0.80|9.10 米级双机艇，取中等载荷|1→1|5.95|
|港口拖船|3.00|3.60|25.20 米港作拖轮，考虑推进器下伸|1→1|6.80|
|彩色划艇|0.27|0.25|3.65 米轻型人力艇，约船长的 7%|2→2|3.45|
|汉加罗阿渔船|0.55|0.50|8.11 米舷外机小渔船，按轻载|1→1|4.11|
|长艇|0.40|0.35|6.79 米敞口艇，约船长的 5%|2→2|3.36|
|贝尔法斯特号|4.20|6.20|以 187 米原型吃水 6 米按 193.28 米缩放|3→3|9.71|
|跨洋邮轮|3.50|4.60|78 米远洋客船，参照 76.6 米级远洋船并留载荷余量|4→4|61.58|

- 城市原网格 2.5 米，外圈分段 5、10、至多 20 米。按世界距离做两遍岸坡传播，以高差除坡度估计离岸距离。静水深度依次过渡到 3、15、40 米，离岸约 744 米到达盆地。保留泳池优先查询、岸浪带、直立码头和原始陆地。761 × 581 个高度点，静态三角碰撞每块最多 32 × 32 格，按 4 × 4 块合组。显示和碰撞共用三角索引，查询按同一对角线插值。海床在城市实例初始化时一次构建。
- 十船原 GLB 与碰撞源的水线原点保留，整体偏移均为 0。按新吃水与原模型浸深的比例只调整水下顶点及凸包，视觉网格按船型和部件缓存，甲板锚点保持不变。质量和惯量沿用目录值，重心在水线下 0.35 倍吃水处，浮力柱自龙骨向上延伸 1.6 倍吃水，静水浸没 62.5%，总浸没体积为质量除以 1025。对称柱的静浮心在中心线下半吃水处。
- 生成时即时水深至少为吃水加 0.9 米，静水要求另按低潮 0.355、满风浪波谷 1.7346、岸浪 0.245、龙骨余量 0.5 合计加 2.8346 米。港池与进出方向局部疏浚，横向外扩 5 米，再用 10 米过渡。岸坡不足时挪点，本次调整 1 个分区点和 8 个泊位，保留原 600 × 600 分区编码。逐船扫过全区候选格，实际生成再按朝向检查船体与物理盒。
- 表内取通过检查的分区点前后 60 米直航段及 8 条现有客运航线的最小值。航段按约 1 米间隔扫全宽，40 个生成点和 22 个泊位另按 1.25 米以内间隔逐一检查。大船沿用自由驾驶，未添加大型船客运班次。航段最浅值不代表全区、泊位或任意手动航向的最低水深。
- 专项为 `gb215_bed_check`，版本入口 `v04257_check`。Android Mobile 的水下船体接缝、深潜视角、冷启动与内存待真机确认。

## GB-214 · 天空、海洋与街树（未升版）

- 资源见 `assets/textures/coast/CREDITS.md`。四张 512 方形线性数据图均启用 mipmap。`coast_day.gdshaderinc` 供可见天空、海面和楼宇玻璃共用，兼容渲染器单独校正可见晴空色调。未改环境辐照。
- 远云限制边缘侵蚀，保留天气密度场和 CPU 透射探针。低空远云按仰角采环带。晴天近云沿用 60 张面片，220–750 米间逐渐放大相连的云瓣，入云雾仍用原尺寸。低、中、高、最高的云纹层级为 1、1、2、3，远云采样为 3、4、6、6。低档默认无云，中档只开远景。
- `beach_sand.gdshaderinc` 统一岸坡和潮间带的日照沙色。岸线按垂直水深收窄泡沫，另限物体接触距离，避免填满网孔。深海按波面朝向变化亮度。海面细波分别采样 1、2、2、3 层，高档起叠加第二层泡沫与水下深度投影。尾浪复用海面着色器。未改 Gerstner 位移、浮力、潮汐或天气缩放。
- `graphics_cloud_detail` 和 `graphics_ocean_normal_strength` 支持赋值模式与保存。街树沿用开关和距离，各分区用 MultiMesh 共享同一网格。花池与木质分叉共用不透明表面，24 簇共 48 张双面交叉叶卡使用原图 `hedge.png` 和透明度裁剪。关闭动态投影。
- 专项 `gb214_realism_check` 检查材质、树冠尺寸、枝干、分档和赋值模式。PM 在沙箱外用 OpenGL3 串行跑 `fix_check`、`v04253_check`、`v04254_check`，复拍正午晴天高档。原低机位在沙面下，复拍要高于当地地表并朝海，街树避开车辆遮挡。检查云缘、地平线、沙色、岸线、船尾浪和街树。Mobile 色调、叶卡过绘与帧耗待真机确认。

## GB-213 · 城市车流（未升版）

- 四档附近上限 / 平峰目标 / 全城远景分别为 14/6/40、26/14/100、40/26/180、56/42/300。旧档只迁移三项交通默认值，保存时写入 graphics/traffic_defaults_213。自定义档没有原档位，逐项匹配四档旧值，恰好与旧值相同的手调值也会迁移一次。
- traffic_npc_drivers、traffic_wheel_rotation 默认开，共用 traffic_mid。traffic_drivers 和 traffic_driver_cap 控制可见司机总数。关闭 NPC 造型会回退到球形司机。traffic_visuals 通过路人 NPC 工厂加载两种 mid 外观，seated_driver 在绑定空间按骨骼权重烘焙坐姿，丢弃骨骼和蒙皮。抢车仍由 eject_driver 独立生成逃跑 NPC，外观可能不同。
- 车轮按车队目录节点拆分，轴高近似半径，前轮按航向变化估算转角。远景与关闭开关时合批显示静态车轮。所有批次容量固定。PM 在沙箱外跑 OpenGL fix_check，并检查七款车型的座位、玻璃、轮心及中景切换，Mobile 性能待真机确认。

## 0.4.254（297）· GB-212 B 昼夜街景

- 晴夜湿润只影响近处柏油路，沿用湿地总开关、水洼开关和覆盖倍率，不写回天气、车轮或雨滴状态。霓虹与车灯反光复用现有光池和车灯投影。路灯暖色同步已有灯头、光池和近灯。未增加灯源，未改灯杆破坏逻辑、角色和渲染器。
- 高楼按 Villas 图集窗格采样天空渐变。沿街树池与街具由 `tools/build_city_streets.py` 生成 316 个点位，地图或路网更新后重烘 `assets/maps/city_streets.json`。运行时按 64 米分区共享两种 MultiMesh 原型，无碰撞和动态阴影。
- 11 组开关和参数位于「夜景与天体」「海岸与天气材质」，支持赋值模式。低档默认全关，中档开日照、玻璃、叶色、路灯暖色和窗光变化，高与最高全开。按预设补缺失键。街具和树池距离可独立调整。
- 专项 `v04254_check` 有显示时渲染天空与六种材质并读回。相关回归 `v0643_night_surface_quality_check`、`v0639_city_light_check`、`v0610_foliage_wind_check`、`mobile_xray_check -- --rendering-method mobile`。PM 补跑 OpenGL 专项和 fix_check，夜间帧率、反光贴合及点位待真机确认。

## 0.4.253（296）· GB-212 A 天空

- 仅改天空。 `dynamic_sky.gdshader` 在可见天空叠加晴空渐变、卷云细丝与远云带。中层用 `cloud_field.gdshaderinc` 原始密度场估算受光边缘，保留 CPU 太阳透射探针对应的阈值。近景 `volumetric_cloud_3d.gdshader` 复用原 MultiMesh，按光向和噪声调整轮廓与明暗。
- `graphics_coast` 新增 `graphics_sky_depth`、`graphics_cumulus`、`graphics_cirrus`、`graphics_cloud_bank` 及各自的 `_enabled`。强度 0–1.5。远云总开关仍是 `graphics_far_clouds`。低 / 中 / 高 / 最高的 `graphics_cloud_steps` 分别为 3 / 4 / 6 / 6，低档默认跳过远近云，渲染比例 ≤ 75% 时夜间上限为 4。旧预设缺项按原档位补齐。
- `v04253_check` 验证预设、迁移、参数与保存，有显示时比较天空开关前后像素。`v0603_dynamic_sky_check` 更新卷云探针。另跑 `v0654_night_sky_ground_check`、`mobile_xray_check`。OpenGL 命令见 `/workspace/notes/wip/gb212/codex/summary_a.md`，画面与真机帧率待确认。城市街景留给 B。

## 0.4.252（295）· GB-210 A+B

- `ship_routes.gd` 从四处码头生成 8 条往返航道，检查航线中心与两侧的海区、水深和水池。`ship_population.gd` 分开调度空船和有人船，清空载具后暂停补船。`ship_pilot.gd` 以 5 Hz 规划航向、避让和靠港，默认停留 9 秒。近处沿用刚体浮力和精细甲板，远处冻结刚体并插值海面高度与姿态。水中登船后可站在甲板上，到舵位接管才触发夺船、船长让位和目击报警。
- `ship_controller.gd` 按船长在 15–65 米间平滑过渡。中小船提高舵速、偏航响应和转速上限，航线也使用新上限。大船沿用原加速与偏航限制，松油滑行时阻力降至 58%。抬艏和内倾通过有上限的目标角修正回正力矩，甲板与模型仍共用刚体。远距航线用相同目标角插值，不改变水平航向规划。
- `ship_effects.gd` 选择玩家 220 米内最近的前进船，远距船取驾驶员航速。低 / 中 / 高 / 最高默认 1 / 2 / 3 / 4 艘，按海面细节每船 4 / 6 / 9 / 12 个点（含实时船尾），共享 0 / 24 / 48 / 80 个飞沫槽。按距离采样环形轨迹，`ocean_water.gdshader` 在位移后的世界坐标按包围盒筛选，沿折线生成 V 浪、桨流及法线扰动，在艏部生成白浪。中档起复用 MultiMesh 粒子池生成两舷与船头水花、船尾短时泡沫。未改海面查询。
- 「载具 → 船只」沿用 `vehicle_ship` 分类。航线开关 `ship_routes`，`ship_route_*` 控制停靠、夺船、数量（预设 2 / 4 / 6 / 8）、速度、切换距离和避让。沿用 `ship_wake` 和 `ship_bow`，新增 `ship_spray`、`ship_planing`，`ship_wake_count` 0–4，`ship_wake_strength` 和 `ship_spray_amount` 0–3，`ship_agility` 0.5–2，`ship_bank_scale` 0–2。倍率默认 1，数值支持赋值模式，旧预设补齐新增值。
- `v04252_check` 复用 `gb210_ship_wake_check`，另跑 `ship_drive_check`、`gb210_route_ships_check`、`gb211_ocean_check`。记录在 `/workspace/notes/wip/gb210/codex/summary_{a,b}.md`。PM 需在沙箱外跑 OpenGL 检查。Android Vulkan Mobile 的浪形、船长与甲板对齐、转弯连续性和各档帧耗待真机确认。

## 0.4.251（294）· GB-211 A+B

- `ocean_water_system.gd` 与 `ocean_water.gdshader` 同步 Gerstner 波、风雨过渡和潮汐。CPU 在水平位移后的网格三角形内插值。网格只在初始化与切档时创建，海床碰撞独立。低 / 中 / 高 / 最高使用 2 / 3 / 4 / 5 组波，水面顶点 113575 / 263250 / 497421 / 805464。0.4.250 各档共用 673 × 493 的海床网格。
- 水面按深度透底、折射、反射天空，用波峰压缩量和不透明深度差生成泡沫。背面沿用同一波形与细波法线，按临界角混合天空折射和全反射色。折射只取屏幕内信息，全反射为近似着色。透明物体可能缺少交界泡沫。
- 水下在相机副本环境上淡入指数雾，出水或切相机时恢复原环境。接收动态天空的水色、太阳和风雨。低档仅雾、吸收和基础水色，中档起可折射、在沙石上算焦散。高 / 最高把焦散移到光束共用的加色全屏通道，按深度重建世界位置，覆盖写深度的物体与角色。光束按阳光方向近似，无体积步进或阴影追踪，焦散以平均潮位为界。
- 入口「时间与天气 · 夜景照明 → 环境 / 水面」。`graphics_ocean_*` 控制细节、天气、幅度、速度、浅深阈值、折射、焦散、泡沫，另有 `graphics_water_glint`。沿用 `graphics_underwater` 和 `graphics_underwater_shafts`，低中预设关光束，中档可手开。新增同前缀的 `caustics`、`refraction` 开关，`fog_density`（0–3 倍）、`visibility`（5–150 米）、`shaft_strength`（0–3 倍）默认 1、60、1，支持赋值与存档。两个视角共用焦散强度。
- `v04251_check` 复用 `gb211_ocean_check`。回归游泳、潮汐远海及 Mobile 透视。记录见 `/workspace/notes/wip/gb211/codex/summary_b.md`。Android Vulkan Mobile 待真机确认切水、夜间与风暴、船和泳姿交界及各档帧耗。

## GB-209（未升版）

- 交通信号按来车方向共用路边悬臂。损坏只影响显示，IntersectionManager 继续执行原有相位、通行预约和行人过街判断。路网重建时回收旧信号灯碎片。
- game_root 挂载 traffic/light_breakage.gd。16 米网格筛选附近灯杆，按汽车和近场物理交通车的车身范围扫掠。light_pole.gd 记录 MultiMesh 原变换和模型碰撞层，控制灯杆、灯头、光斑和光柱，city_light_system 另行撤销近灯分配。碎片共用盒网格，每组三个阻尼刚体，只检测第 1 层。关闭功能或离开城市即恢复。
- 交通灯光设置 traffic_break_lights / speed / delay / cap（后面三项同用 traffic_break_ 前缀），默认开启、5 米/秒、45 秒、10 组。专项 gb209_lights_check。沙箱外补跑 OpenGL fix_check，真机确认夜间熄灯、恢复和满池帧耗。

## GB-208 第二批（未升版）

- `VehicleSystem._tick_flooding` 只在城市检查 CarController 和 PlaneController，包括车队与抢来的车。水深至少 0.8 米，车身或机腹探针入水后由 `vehicle_flooding.gd` 接管刚体积分，关闭动力、抑制水平速度、跟随波面，再逐渐低头下沉。进水期间可直接离开，进水满时自动脱离，海床或稳定接触处冻结。切图暂停，停车计时器不会冻结下沉中的载具。入水起屏蔽附近提示、旧提示和直接登车。关闭开关不修复已报废的车。
- `vehicle_water_sinking`、`vehicle_water_fx` 默认开，`vehicle_flood_seconds` 默认 7 秒（1～30，步长 0.5），倒扣或深浸加快。水花复用海洋池，气泡复用船舶特效池类的独立 64 槽 MultiMesh，受全局水花开关约束。船只浮力与驾驶不变。
- `TouchLayout.CAR_OFFSETS` 统一 HUD 与编辑器的默认位置。保留 accel、brake 布局码，新增 drift、nitro。加速与氮气分离，反向输入先制动，前向速度降到 0.1 米/秒时逐步倒车。手刹仍走后轮侧滑。窄竖屏默认摇杆上移，旧自定义布局可在编辑器重排。
- `npc_obey_crossings` 默认开，`npc_jaywalk_probability` 默认 0（0～1，步长 0.01）。每次选路只抽一次。普通路线的随机终点与最短路都过滤烘焙代价 4 的非斑马线穿路边及 road 节点。生成时避开过街边，靠近路缘的避让限制在步行路径旁。过街沿用 IntersectionManager.request 的信号、让行和已获准行人的通行保留机制。逃跑、战斗与已招募同伴继续走各自行为。五项设置走 CORE_SETTINGS、赋值模式与存档。
- `traffic_police.gd` 计算车距时先跳过已释放的载具。`traffic_junction_check` 的模拟载具系统补齐空 vehicles 列表，原十分钟车流验收阈值不变。
- 专项 `gb208_batch2_check`。记录见 `/workspace/notes/wip/gb208/codex/batch2_summary.md`。Android Mobile 待真机确认多指操作、窄屏安全区、水下气泡和离车镜头。

## 房间贴图修复、打滑胎印、平滑转弯与全城车流（0.4.248）

- `PlayerController._apply_fp_mesh_visibility()` 只管理相机图层。不可遍历 Body 后对每个网格强制显示。骨架下还有 16 个预热弹孔和两种路线管，空闲暂停会跳过摆放和显隐刷新。退出座位的 `_end_seat`、`_finish_exit` 都会刷新视角。透视关闭时 OrganRig 立即同步路线，保留原有内脏模式和内窥镜条件。
- 载具总开关 `vehicle_tyre_tracks` 下增加 `vehicle_skid_tracks`、`vehicle_snow_tracks` 和 `vehicle_mark_slip`（默认 3.8 米/秒）。胎印池和跑车烧胎带共用 `wheel_marks_road`，按轮检查手刹或横纵滑移，结束打滑后断开轨迹。雪辙允许正常直行。
- 路网按原里程采样三次 Hermite 曲线，连接线两端接相邻车道切线。局部车流继续按 LOD 频率推进，绘制时跨路段插值里程、平滑车头方向，转速上限 135°/秒。车身、车灯、接管及近处碰撞使用同一显示位姿。
- `traffic_local_density` 与原日间、时段倍率相乘，仍受原车辆上限约束。低到最高为 0.75 / 0.8 / 0.85 / 0.9，`traffic_far_count` 为 96 / 200 / 360 / 600，旧档按画质补齐。城市交通的 `traffic_map_markers` 控制地图标记。新增数值复用 CORE_SETTINGS、赋值模式和存档。
- `far_traffic.gd` 按可持续通行车道总长度均匀投放，独立随机源，4 Hz 沿车道与连接线推进。只在俯视图用一个固定容量 MultiMesh 画标记，附近半径内替换成实际交通车。远车不参与寻路、路口仲裁、碰撞、射线、司机或抢车。房间预览不启用本地车流物理。路网编辑会重新分布远车。
- 专项 `gb208_batch1_check`。实测与复验记录见 `/workspace/notes/wip/gb208/codex/batch1_summary.md`。Android 真机复核切视角、抢车退出、低频过弯、缩放地图与胎印。

## 车辆闪烁、抓地、船只操控与器官性能修复（0.4.247）

- 车流各批次统一剔除范围，关闭动态槽位的重复插值，减少车身消失、司机和灯块飞跳。转向灯缩小并贴近车角，「交通灯光」可调尺寸（默认 9 厘米）。
- 车队增强抓地与侧滑、横摆抑制。「车队生成与驾驶」可开关稳定辅助、调节强度（默认开，1 倍）。触屏刹车改为行车制动，空格保留手刹。低帧率时每帧最多补 4 个物理步。
- 「船舶」默认开启灵敏操控。小船、中型船、大船满推达到九成航速约需 3–6、6–10、10–15 秒。摇杆反拉先停车再倒航，可调游戏加速、制动强度（均默认 1 倍）及浅水推力与航速下限（默认 60%）。保留原推力、极速和水阻倍率。
- 「画面与性能 → 透视关闭时暂停器官更新」默认开启。主角空闲时保留命中坐标和体感更新，开启透视、手术、伤口或腹部效果生效时恢复完整更新。新增数值设置均可保存并支持赋值模式。

## 城市警车与路障（0.4.246）

- `npc_police.gd` 继续管理目击、通缉圈与消警。成功抢车在交接前报告，攻击事件先核对攻击者。车内观察复用 NPC 的视角、视距、天气和遮挡。目击时记录位置、行进方向和是否步行，失去视野后冻结这些信息。普通目击犯罪累加 1，致命伤害或袭警累加 2，每经过一次增援间隔再加 1，内部响应强度上限 4。
- `traffic_police.gd` 每 0.5 秒调度。巡逻用车流中的 Saloon，车辆上限低于 40 时默认巡逻一辆，其余两辆。响应 1 派最近一辆，2 可增援并预判直行出口，3 起可设路障。复用右行车道、A* 每帧配额、路口预约、车流总量、近景刚体和司机上限。路网断开时可返回部分路径，部分路径不写入共享缓存。普通车每 0.2 秒检查同向后方警灯。步行目标附近，停车且有安全落脚点、NPC 和警察名额时，通过原有放置接口下车增援。
- 沿最后目击方向寻找 80～180 米内的双车道直路，避开桥面、过街点、路口、镜头内和占用位置。左道警车和护栏共用静态碰撞体，占用车道并增加寻路代价，右侧留 3.25～3.75 米。无合适位置时推迟。消警、关警察、关追捕、关车流、切图或重建路网时取消任务、撤路障并清理占道。警灯仅用预建 MultiMesh 和红蓝自发光材质。
- `traffic_*` 新项注册到既有 npc_police 和 npc_wanted 分组。专项 `traffic_police_check` 覆盖目击与归因、调度、让行、避碰、路障实际碰撞通道、清理、赋值与重载。帧耗和检查记录见 /workspace/notes/wip/gb202/codex/batchG_summary.md。待 Android Mobile 真机确认警灯、追逐、下车增援、冲过通道和密集车流性能。

## 交通灯光与声音（0.4.245）

- `city_light_system.gd` 读取城市时钟、降水和能见度。交通系统按距离排序近车，司机、光斑和发动机共享这份列表。`traffic_lights.gd` 只在初始化时建车灯和光斑网格。车灯用 `traffic_lamps.gdshader` 读取 MultiMesh 实例数据，光斑用 `traffic_patch.gdshader` 渐变叠加，默认 12 米。沿车道姿态低频探测墙和路面落差，不加动态灯。接管后由驾驶中的车队车辆提供制动输入和倒车速度。
- 每条信号入口按 D 批次的 `main_phase` 和 `IntersectionManager.light()` 更新灯色。原 `traffic_signals` 移到夜景照明下的交通灯光，关闭会同时取消车辆和行人的相位限制，保留优先级和冲突预约。
- `traffic_sound.gd` 复用本地生成的单声道 WAV 与空间播放器。引擎循环上限按档为 2/4/6/8，光斑为 0/2/4/6。三类短音各一条通道并带冷却。交通声音开关不影响鸣笛字幕。两个设置组共用 CORE_SETTINGS、赋值模式和存档，旧预设缺项按档补齐。
- 专项测试 `traffic_lighting_check`。待 Android Mobile 真机确认七款车灯位置、坡桥和墙角光斑、夜间信号可读性、空间音量及密集车流帧耗。性能与串行检查见 /workspace/notes/wip/gb202/codex/batchF_summary.md。

## 城市交通碰撞与接管（0.4.244）

- `city_traffic_system.gd` 保留单一 Car 记录和 MultiMesh 显示。物理帧按未来 0.5 秒最近接近距离排序，在近景内且不超过物理激活距离（默认 22 米）时挂接 `traffic_body.gd`。按车队尺寸和质量建立无轮射线的刚体，启用 CCD，正常行驶跟随车道高度。物理车和近景司机两项上限分别随低 / 中 / 高 / 最高切为 2 / 3 / 4 / 6，均可自定义。
- 城市 CarController 和交通刚体用独立的双向 Jolt 碰撞过滤（1 << 23 和 1 << 25），AI 互撞用 1 << 24。保留载具之间碰撞总开关，船、甲板、飞机和路面不参与这组碰撞。实际接触后允许短暂滑动与偏航，约 0.95 秒后冻结。事故仍占车道或路口预约，车道与连接线进入代价增加 60 秒，清空旧路线缓存。后车尝试安全变道，出口堵塞时尝试改道。默认 45 秒后镜头外清理，镜头内最多延迟 5 秒。
- `npc_spawner.gd` 统一玩家和近景交通车的扫掠、相对速度伤害、1.25 秒冷却和最紧迫可见威胁的躲避。AI 通过 32 米行人网格取候选，伤害来源为交通刚体或交通系统，沿用原有目击判定。步行玩家单独判断伤害和击退。保留路人伤害、载具撞伤路人、路人躲避车辆总开关。
- `VehicleSystem` 的 nearest 入口在驾驶门 3 米内提供抢车，操作时再次检查车速、资格与下车空间。司机显示仍是共享头肩网格，抢车时在安全位置生成完整逃跑路人，预留 7 秒后按自动路人规则管理。无安全位置时保留原车与司机。交接时立即撤销占道、刚体碰撞和批量绘制，采用同一 GLB 和原色，进入既有车队驾驶流程。仅接管的非公交交通车新增一个副驾位置，普通车队仍用原规则。弃车离开近景后冻结，至少保留 120 秒，镜头外才回收。灯光、声音及警车留待后续批次。
- 串行专项 `traffic_takeover_check`，回归 `traffic_junction_check`、`v0648_npc_vehicle_check`、`v0601_companion_vehicle_check`、`mobile_xray_check --rendering-method mobile`。高档机场帧耗、限制及复核项目见 /workspace/notes/wip/gb202/codex/batchE_summary.md。真机检查车门提示、司机逃跑、伙伴坐姿、斜坡碰撞和密集车流帧耗。

## 城市交通路口与过街（0.4.243）

- `intersection_manager.gd` 在路网构建或编辑时读连接线冲突表，按入口走向和主路车道数划分两相位。每 0.1 模拟秒仲裁，实际前进前再次检查出口、信号和过街。主绿 24 秒、支绿 18 秒，每相位黄 3 秒、全红 1 秒。停车标志沿用路网编辑器的 stop，停稳约 1 秒。红灯不右转，protected_left 继续禁用。
- 车道按可持续通行的最小长度筛掉过长车辆。可通行时主路直行、右转、左转及支路汇入依次优先，等待提高优先级。未进路口的预约默认 5 秒超时，已进入的保留至车尾离开。每秒检查车辆等待链，排除红灯、行人和玩家等候。循环等待达到阈值时先给一辆车换出口并提高优先级，全堵才尝试回收一辆镜头外且未交互、无预约的车。
- `sidewalk_graph.gd` 的 crossing_gate 仅在城市车流开启时安装。普通步行在 `npc_agent.gd` 的 _steer 请求过街，等候期间不累计卡住时间。130 条无向边与斑马线对应，通过几何相交映射车道和连接线。两条无匹配车道的边沿用自由通行。已获准的行人走完或离开过街状态才释放占用，转弯检查出口。近车用 32 米网格筛选附近路人并检查玩家相对运动，远车用车道跟车和过街数据，无新增射线。
- 城市交通设置复用 CORE_SETTINGS。TTC 默认 1.5 秒。挡路默认 3 秒发 horn_requested 并由 HUD 显示字幕，8 秒后尝试变道或换出口，无安全路线则继续等候。没有新增音频、车灯、物理碰撞、接管或警车。
- 串行检查 `traffic_junction_check`（含 600 模拟秒）、`traffic_flow_check`（含赋值与重载）、`v0648_npc_vehicle_check`、`mobile_xray_check --rendering-method mobile`。高档机场无头对比和限制见 /workspace/notes/wip/gb202/codex/batchD_summary.md。真机复核路口排队、斑马线、鸣笛字幕、驾驶穿城与各档帧耗。

## 城市基础车流（0.4.242）

- 本地实体车流仅在城市激活，房间预览地图只显示虚拟远车。与 lane_editor 共用 RoadGraph，修正后重建索引，清除经过改动车道的缓存。traffic_routes.gd 用 AStar3D 规划短途可达目标，边代价含车道与连接线耗时、转向和车流。默认每帧最多 2 次寻路，缓存 128 条。
- city_traffic_system.gd 按烘焙方向靠右行驶。车道及连接线分别按里程排序，IDM 跟车，关闭跟车仍限制单步前进距离。MOBIL 变道约 2.4 秒，期间同时占用两条车道。司机权重影响新车，出租车偏向职业司机。路口优先权、信号与过街见上方 D 批。
- 默认正午，时段倍率按 0.25 / 0.55 / 1.25 / 0.85 / 1.30 / 0.90 / 0.50 平滑切换，以日间 0.85 归一化。GB-208 加入附近倍率后，高档日间目标 56，深夜 17，上限 66。生成要求车道两端、过街点有余量且在镜头外，默认 45 米以外。驾驶时向速度方向预取。大缺口每帧最多补一辆，平时每秒补 3 辆。车辆离开后到下次补车前，瞬时数量可低于目标。测试分别检查目标、峰值和末帧，并逐帧核对在用与池内总数。正常回收保护近车与交互车，降上限时从最远的非交互车开始裁减。停用和切图清空车流及路线，保留隐藏的共享绘制资源供下次使用。
- GameSettings.CORE_SETTINGS 的 traffic 组沿用赋值模式。QUALITY_VALUES 控制 traffic_cap 和 traffic_distance，低 / 中 / 高 / 最高为 24 / 40 / 66 / 90 辆和 160 / 195 / 230 / 300 米。旧预设缺失这两项时按原档补齐。近中分界 55 / 120 米，向外滞后 5 米。近中远默认 20 / 10 / 3 Hz，绘制帧插值。
- traffic_visuals.gd 首次启用时合并七款车队 GLB 的静态部件，MultiMesh 批量提交，无动态投影、刚体、射线或完整 NPC。近景司机用共享头肩网格，默认最多四名，其余为深色窗。车轮静态。PM 在沙箱外跑 OpenGL fix_check，真机复核车窗、坐姿、桥坡贴地、快速穿城、批量绘制开销和切档帧耗。
- 专项 traffic_flow_check，回归 traffic_graph_check、mobile_perf_presets_check、vehicles_check、mobile_xray_check（--rendering-method mobile）。机场代理数据及限制见 /workspace/notes/wip/gb202/codex/batchC_summary.md。

## 手机性能优化与画质预设（0.4.241）

- 入口在「设置 → 画面与性能」顶部。各档见 README，完整键表见 GameSettings.QUALITY_VALUES。高档 render_scale 存 0，沿用手机 75% / 电脑 100%。最高请求 8× MSAA，实际支持看设备。低档关闭扩展路人距离，采用原来的 25 / 55 / 80 米。
- apply_quality_preset 先更新共享的覆盖字典和普通设置，再统一保存、通知变更项和 changed，避免跨档时三个 LOD 距离互相限幅。graphics/quality_preset 保存枚举 0–4。旧档按高档核对，有差异显示自定义，保留手调值。船头水花与尾流上限继续用 ship_bow、ship_wake_limit。船舶分组新增 ship_deck_distance，支持赋值模式。
- 冻结船跳过浮力积分，仍按波浪高度移动。远处停泊空船只停用甲板子形状，保留刚体船壳。恢复距离为设置值加船长，移出时再加 50 米防反复切换。驾驶、菜单生成船和已离泊船保留完整碰撞。特效池等尾流自然消退后停更。
- 停车冻结仅对车队关闭轮胎射线及重复姿态写入，进入时重开并立即查地。跑车保留原悬挂和车门，旧漂移印迹改为固定 ArrayMesh 更新顶点及属性缓冲。互动按钮只在字号改变时重设主题。另减少标签查询、无云变换、雨量与白天夜灯重复更新。
- 行驶复核发现机场油罐车原位与 Airport_Front_MAT_Airport_0 接触、后轮悬空，换回 fa9c7d0 的车辆控制器也复现。保留原车位，专项用同机场叉车验证行驶。
- 机场默认 120 帧无头均值 50.68 → 12.30 ms，P95 87.87 → 53.71 ms。调试角标刷新仍伴随尖峰。数据与方法见 /workspace/notes/wip/gb206/PROFILE.md。无头不能验证真实绘制和安卓帧率。
- 串行专项 mobile_perf_presets_check，回归 v0652_core_settings_check、ship_population_check、wheel_weather_check、mobile_xray_check（--rendering-method mobile）。v0652 同步六个原先遗漏的设置分组和两处面板归属，保留逐项断言。沙箱显示服务未能启动，PM 在外部跑 OpenGL fix_check，另看跑车漂移印迹，Android Forward Mobile 上复核各档、角标开关、雨夜行车、进出港与远船接近。没有改版本、着色器、玩家动作或交通图。

## 城市交通路网与修正（0.4.240，GB-202 A）

- `python3 tools/build_city_traffic.py` 从 city.glb 重烘焙。复用 build_city_population.py 的图集分类、斑马线和 0.5 米栅格。可加 `--preview /workspace/notes/wip/gb202/codex/lanes.png`。MainBridge 单独栅格化，西侧跨 Little Havana 的桥面在抽骨架前截开，再按高处端点接回，匝道与下层街道独立连接。车道和转弯线按不超过 0.12 米的间距复核沥青与高度。若替换地图，先复核 freeway() 的定位点。
- `assets/maps/city_traffic.json` 有 283 条车道，273 条在最大强连通分量，另 10 条在尽端支路。60 个节点含端点与汇入口，791 条默认连接，50 组信号数据，117 个生成点。1127 条备选曲线供反向或补连。右行，速度单位 m/s，未识别可靠方向箭头的路段保留 `review_one_way`。保护左转默认关闭。130 条行人过街边中 128 条匹配，西南斜路的 [18,19]、[35,36] 未与车道相交，保留待查。
- `scripts/traffic/road_graph.gd` 只读烘焙数据，`load_graph()` 建立空间索引，`nearby()` 按三维距离查车道，`route()` 按连接数寻路，`route_points()` 拼入转向线。LaneEditor 在城市调试开启时才加载图，俯视图沿用 MapView 手势。没有车流、司机或信号控制逻辑。导出预设只增补地图 JSON 收录规则。
- 设置 → 城市交通的 `traffic_debug`、`traffic_edit` 默认关。修正模式自带显示。赋值模式可调 `traffic_radius`（20–240 米，默认 80）和 `traffic_speed`（5–180 公里/时，默认 50）。操作顺序见 README。手机触控和叠层可读性待真机确认。
- 本机操作日志为 `user://city_traffic_edits.json`。导出后取回 `user://city_traffic_overrides.json`，执行 `python3 tools/build_city_traffic.py --merge <导出文件路径>`。按操作 UID 去重合入 `assets/maps/city_traffic_overrides.json`，普通重烘焙保留该文件。运行时按正式修正、本机新增顺序回放，撤销仅作用于本机新增。车道 ID 或原起点位置偏差超过 1 米会告警并跳过，修正记录保留待复核。正式包内资源只读。
- 串行检查 `traffic_graph_check`、`v0640_npc_check`、`v0661_npc_walk_city_seams_check`、`mobile_xray_check --rendering-method mobile`。专项测试故意注入过期位置，预期有一条无法匹配的警告。

## 水洼、雨纹与车轮印迹第 2 批（0.4.239）

DynamicSkySystem 把 coast_weather 使用的湿度和雪量传给 CoastWeatherFX.sync_surface，沿用 graphics_wet_ground 和 graphics_snow_ground。project.godot 的 coast_rain 三分量依次为水洼量、地面雨纹、水面雨纹。雨纹只随液态降水出现，低画质强度减半。coast_ground.gdshader 的 puddle_mask 与 coast_weather_fx.gd 的 puddle_at 使用相同世界坐标公式，修改时同步。倒影根据视角混合地平线与天顶色，65 米外不算水洼。水洼、海面、泳池共用 coast_rain.gdshaderinc 的近景雨纹，22 米外关闭。原地面雨圈池补充水洼外的落点。

VehicleSystem 的 wheel_effects.gd 只读当前城市驾驶车辆的悬挂射线。跑车和车队共用 96 段 MultiMesh 胎印，首次使用生成原创 32×64 胎纹和法线贴图，之后只写变换与颜色。水花、扬雪各复用 ship_effects.gd 的 32 槽粒子池。车轮接触点水深超过 1 厘米且不超过 65 厘米时溅水。离车后淡出，离开城市清空。原跑车材质、操控及 car_skids.gd 打滑轨迹保持不变。

CORE_SETTINGS 的 weather 组含 weather_puddles、weather_puddle_amount、weather_rings、weather_water_rings、weather_ripple_strength，weather_precip_fx 总控粒子和雨纹。vehicle 组含 vehicle_tyre_tracks、vehicle_track_life、vehicle_wheel_splash、vehicle_wheel_snow、vehicle_spray_strength。数值走通用赋值模式和存档。专项 wheel_weather_check 覆盖赋值弹窗、读档、天气开关、浅海与雪地交互、复用和回收。地面起伏处的贴合度、雨纹可见度及性能待 Android Mobile 真机确认。

## 车队材质细节第 1 批（0.4.238）

保留 fleet_model_import.gd 设置的顶点色和 PBR 基值。FleetVisuals 在目录改色后调用 fleet_detail.gd，仅覆盖 fleet/ 下实例的有效材质。Paint、Glass、Rim 分别为车漆、玻璃、金属。Trim 默认塑料，车轮和履带带面按橡胶，履带内部滚轮及链轮按金属。混合在同一表面的部件无法再细分。灯和屏幕沿用原材质。

模型无 UV，使用 StandardMaterial3D 局部三平面投影。固定种子生成原创 CC0 等效 32×32 带 mipmap 贴图，RG 存法线，B 存粗糙度乘数。首次使用和变化幅度改变时生成，两个材质通道分别采样。vehicle_fleet 组的 fleet_detail、fleet_detail_normal、fleet_detail_roughness 走 CORE_SETTINGS，VehicleSystem 通知存量车辆。

专项 fleet_detail_check，设置往返见 fleet_handling_check。PM 在沙箱外补跑 OpenGL fix_check，Android Mobile 的采样成本、玻璃反射和远景闪烁待真机确认。

## 新载具驾驶手感与加速键优化（0.4.234）

车队的动力、阻力、侧向抓地和转向曲线见 `fleet_physics.gd`。`car_controller.gd` 按同轴双轮接地情况施加防倾力，双轮车沿用平衡与压弯。触屏加速在 `vehicle_system.gd` 已附带满油门。车队单按 Shift 由控制器补足油门，倒车与制动优先。关闭 `vehicle_nitro` 或 `fleet_boost` 会禁用增强，触屏仍给普通油门。

新增 `vehicle_fleet` 项均走 CORE_SETTINGS。默认动力 1.45 倍、极速 1.18 倍，扭矩曲线开启，防倾和转向辅助各 1 倍。专项 `fleet_handling_check` 覆盖平地起步、接近限速、急转、制动换向、特殊控制器加速与设置重载。验收时补测真机触屏连续转向、坡道和载人车顶。

---

## 路人步态、越障与踢击（0.4.233）

- GB-199 在 4.7.2 Linux 发布模板加载 0.4.232 APK 解出的资源时复现。0.4.224 引入的 `npc_clothing_drop.gd` 三处裸 `free()` 在发布模板解析失败，导致预加载它的 `npc_agent.gd` 静态初始化未完成。普通走跑在读取 `clips[clip].speed_mps` 时中断，受伤步态在此前已由 `_injured_animation` 采样并返回。仅改用 `queue_free()` 即恢复走跑、名字表和配色表。保留 0.4.226 的两种相位模式、LOD 与停步缓冲。
- 编辑器无头测试漏报此错误。运行 `python3 scripts/tests/npc_release_walk_check.py` 可在本机已安装的 Linux 发布模板中检查真实路人脚骨、相位和静态数据。该测试使用项目已有导入缓存，在 wip 临时目录运行。
- GB-203 仅在贴地且前向受阻时检查静态落脚面、原避障规则及胶囊上方和前方净空，探测间隔至少 0.35 秒。按高度给竖直初速，沿用原重力和碰撞，失败保留原 3 秒卡住恢复。路人步态组 `npc_step_up` 默认开，`npc_step_height` 默认 0.30 米。
- 战斗组 `melee_kick_extend` 默认开，`melee_kick_reach` 默认 0.25 米。额外前伸一半用于前移，一半加到半径。路人、布娃娃和分身共享结果，拳击半径仍为 0.08 米。两个新数值走通用赋值控件。
- 串行跑 `npc_step_kick_check`、`v0661_npc_walk_city_seams_check`（含赋值与重载）、`v0659_npc_wardrobe_check`、`v0657_npc_names_lod_melee_check` 和 `mobile_xray_check`。Android 真机复核近处普通走跑、受伤对照、路沿越障和踢击手感。

## 车队材质细节第 1 批（0.4.238）

- fleet_detail.gd 只处理 assets/vehicles/fleet/。按车漆、玻璃、橡胶、金属、塑料复制材质，同车同类共享。共享 32×32 程序生成贴图：RG 为法线，B 为粗糙度。模型无 UV，使用局部三平面投影。原版跑车、角色和器官贴图不变。
- 车辆设置 → 车队生成与驾驶：fleet_detail 默认开，fleet_detail_normal 默认 0.25（0–1），fleet_detail_roughness 默认 0.20（0–0.5）。数值支持赋值模式并保存。
- 专项 fleet_detail_check。部分轮胎和轮毂共用 Trim，整块按橡胶近似。

## 码头空船、分区停放与船头水花尾流第 4 批（0.4.237）

- `ship_population.gd` 读取导航目录的 placements.json（评估数据 22 个泊位、每种船 4 个分区点）。进入城市时按概率抽泊位，每码头默认上限 3。分区默认 8 艘，每型至多 1 艘，先覆盖各区。每物理帧最多成功放 1 艘，整船复核水域、水深、泳池和碰撞，泊位允许跨水域类型。受阻会跳过，数量可能不足。
- 空船用运动学冻结并按船体中心水位更新高度。接管驾驶清空 berth、恢复浮力并取消默认船标记。切图只清理仍停泊且未占用的自动船。无 NPC 航线。船舶设置沿用 CORE_SETTINGS。
- `ship_effects.gd` 对 180 米内最近 3 艘前进船使用独立 MultiMesh 池。共 36 个水花粒子，尾流默认 96 个贴片、最多 192 个，按船长每 2～8 米从船尾发射点中心向两侧放置，按水位更新高度并淡出。无共享水花池占用。
- 专项 `ship_population_check`。PM 补跑 OpenGL 的 fix_check，真机复核水花、尾流透明排序、波峰穿插及大量船只的加载与碰撞开销。

## 水中登船与甲板随船移动第 3 批（0.4.236）

- 游泳时按船体局部 XZ 轮廓和登船点判距。导航目录的 hull_outlines.json 为逐船 collision.json 中每段 hull 的 XZ 投影外轮廓，扁平 x,z 数对，末点重复首点。船壳变化时离线重烘。默认 F 接管驾驶，HUD 另有「爬上甲板」。过渡期间占用载具、关闭游泳和胶囊碰撞，按局部坐标插值。
- ShipController.captain 可指派 NPC，接管时清空引用，优先移到驾驶位出口，受阻时移到水中。菜单船仍为空船，未加入航行 AI。玩家退出按主出口、备用出口、登船点、舷外水面顺序选择，先探测脚底再检查胶囊，黄浦驾驶舱用蹲姿。
- 刚体保留船壳，随船的 StaticBody3D 使用全部预烘焙形状，玩家与刚体互设碰撞例外。可见船始终保留细碰撞。RoofContact 将甲板映射回船体，用当前变换恢复物理位置、插值变换显示，离开时叠加接触点速度。船舶设置走 vehicle_ship。
- 专项 ship_board_check。PM 真机确认触屏按钮、波浪中上下船、狭窄舱室以及多船碰撞开销。大船原模型没有贯通所有楼层的通道。

## 船舶驾驶第 2 批（0.4.235）

- 城市载具菜单可生成十艘空船。ShipController 使用独立刚体，读取远距船壳凸包、浮力柱和船型参数。模型原点在设计水线，局部 −Z 为船头，惯量按 Godot 的俯仰、偏航、横滚顺序重排。按探针滤波水位和水速计算浮力、阻尼，按前进速度、转弯半径和最大偏航率控制舵效。吃水余量低于 1.2 米开始限速，到 0.2 米停船。
- `ship_spawn.gd` 从 `assets/vehicles/ships/navigation/sea_zones.json` 加载评估目录 map_zones.npz 的 zone 栅格，非 ocean 和 bridge 格清零。每行按区域号与连续格数压缩，原点 (−1769, −1471)，格宽 5 米。沿用船舶子目录 JSON 导出规则。瞄准失败时以当前朝向搜索最近有效格心，按船体矩形采样分区、水深和泳池，再用物理盒排除障碍。生成分区不限制玩家跨区行驶，禁区和过浅水域会停船。
- `VehicleSystem` 在驾驶位检测接近，复用驾驶坐姿、相机和输入。载具设置组 `vehicle_ship` 走 CORE_SETTINGS。关闭系统时解除驾驶、隐藏并冻结船体。
- 专项测试 `ship_drive_check` 使用真实城市和 10 艘船。PM 真机复核触屏、相机、靠岸碰撞和多船性能。

## 船舶资源导入第 1 批（0.4.232）

- `assets/vehicles/ships/catalog.json` 收录 10 艘船，包含模型、驾驶位与退出点、碰撞、浮力、可行走采样和许可署名。模型以米为单位，+Y 向上、船头 −Z、左舷 −X，原点在水平中心的水线处。
- `ship_catalog.gd` 读取目录并实例化视觉模型。船舶导入脚本开启顶点色，保留材质参数、独立活动部件和定位节点。部分船缺少独立螺旋桨或舵模型，对应位置以 `Anchor_*` 标记保存。
- 海域沿用评估数据的 `harbor`、`near_shore`、`shallow_sea` 和 `far_sea`。支线集装箱船和跨大西洋邮轮只分配到 `far_sea`，贝尔法斯特号分配到 `shallow_sea`。驶入限制、生成、上下船、物理和特效留待后续批次接入。
- 专项测试为 `ship_catalog_check`。导出预设包含船舶目录和逐船 JSON。模型署名见 README「船舶模型署名」。

## 特殊车辆操控与工程车停放第 4 批（0.4.231）

- 车辆注册时读取共享的 vehicle_fleet 设置。FleetPhysics 选择控制器，关闭对应开关后新车沿用第 2 批逻辑。自行车用前后各一条射线和滚转稳定，压弯作用在模型。原驾驶无行人区限制，默认畅行。关闭行人区骑行后只对 pedestrian 组和可识别的 Sidewalk、Plaza、Park 节点制动，混合地面无法细分。
- 叉车后轮反打。装载机以单刚体模拟铰接，前部射线、车体和铲斗碰撞随 Steer_Hitch 转。挖掘机左右接地点施加差速力，Track_L/R 保留原履带网格，滚轮随各侧速度转动。
- 剪叉车用 Page Up / Page Down 或按住触屏刹车前推 / 后拉摇杆。甲板从 1.60 米到可设置的上限（默认 3.14 米），初始在上限。剪叉臂纵向缩放，平台保持原尺寸。碰撞、驾驶眼位、实例独立的 walkable 高度和 roof_contact 脚点同步，实心护栏代理仍禁用。
- 城市预载时按数量从下列实测平地依次放置，坐标为世界 (x,z)，高度用 _airport_pad_y 复核。Airport_Front 默认 2 辆，航空加油车 (-814,288)、叉车 (-790,312)。Harbor_Factory 默认 2 辆，装载机 (-669,-325)、挖掘机 (-669,-289)，调到 3 辆再加剪叉车 (-742,-314)。保留原机场跑车。只放置静止空车，未增加交通 AI。菜单召唤仍可使用全部车型。
- 专项 fleet_special_check 使用实地图停车点和模拟广场。回归 roof_carry_check、fleet_drive_check、vehicles_check、mobile_xray_check。真机复核触屏组合操作、压弯和各活动件的视觉对齐。

## 车顶攀爬与随车移动第 3 批（0.4.230）

- 车顶单独从起跳点上方 3.5 米向下找顶，普通障碍保留分段射线。原跑车可攀，车队以 baked.walkable 非空判断资格。剪叉平台的 Collision_Rails 是填满站立区的实心盒，运行时停用，护栏无阻挡。平台升降同步见第 4 批。
- parkour_system.gd 随车更新动作参考系，vehicles/roof_contact.gd 保存脚点，player_controller.gd 在物理移动前恢复、移动后确认支撑，显示时使用车辆插值变换。离开时按质心计算接触点速度。跑酷设置 roof_* 走 CORE_SETTINGS。
- 专项 roof_carry_check 覆盖油罐车和剪叉平台。真机复查转弯、急刹、侧倾时的视角平滑及滑动阈值。

## 车队召唤与驾驶第 2 批（0.4.229）

- 更新碰撞 JSON 后运行 `/home/box/bin/godot --headless --path . -s res://scripts/vehicles/bake_fleet.gd`。各车的 `hulls.tres` 含 BakedHulls 点集、预制 Shape3D、roof 和 walkable。
- `VehicleSystem.spawn_at_aim(id)` 走原车注册、上下车和清理流程。车队分支用 `fleet_visuals.gd` 推算轮位与驾驶员眼位，`fleet_physics.gd` 将目录加速度换算为牵引力，设置走 `vehicle_fleet`。专项测试为 `fleet_drive_check`。
- 仅接管停放的空车。两轮、六轮和履带暂用四射线，工程车部件固定。自行车平衡、叉车后轮转向、装载机铰接、挖掘机差速和剪叉平台升降留到第 4 批。未加入交通、司机或警察响应。

## 车队资源导入第 1 批（0.4.228）

- `assets/vehicles/fleet/catalog.json` 收录 24 台车和 7 个菜单分类。尺寸单位为米，车头朝 −Z，轮轴和转向节点使用导入名称。物理配置记录评估建议值，供后续驾驶接入。挖掘机使用履带节点及原地转向，转向角为空。
- `fleet_catalog.gd` 提供目录读取和视觉实例化。导入时开启顶点色，统一车漆、饰件和玻璃参数，车灯发光默认关闭。随机车色通过实例材质覆盖 Paint 槽。碰撞源 `collision.glb` 与 `collision.json` 随车保留，供下一批烘焙和接入。
- 专项测试为 `fleet_catalog_check`。模型署名见 README「车队模型署名」。

## 路人同伴简化分身互动（0.4.227）

招募后靠近路人同伴，打开互动菜单即可使用手指插脐、踩腹、腹击交 1–3、匕首刺腹和简化的手淫 1。踩腹时，玩家或路人担任主动方都会抬起右脚再踩下，另一方保持躺姿。手脚只做近似动作，匕首只作道具，无穿刺、形变或冲击波，拳交 1–3 不开放。招募设置中的「路人同伴分身互动」默认开启，与交谈等日常互动分开。离线工具 `tools/bake_npc_pair.gd` 生成 `assets/npc/anim/npc_pair.res`，由路人原有 AnimationPlayer 播放。`npc_pair.gd` 按循环进度调整主动方右大腿和小腿方向，保留片段中的脚掌朝向，不求解落点。分身仍走原有腿部 IK。专项测试 `v0662_npc_companion_pair_check` 覆盖双方换位后的抬脚、落脚和路人互动受方躺姿。

## 路人行走动画与城市地面接缝（0.4.226）

- GB-199：路人手动动画改为显式推进并采样步态相位，按物理步维护停步缓冲。两种相位模式均在逃跑且瞬时速度为零时继续播放跑步。三个蒙皮 LOD 入树后检查路径，并在最终姿势更新后刷新骨骼，继续继承根节点物理插值。Android Mobile 的滑步现象待真机确认。
- GB-200：`City/SeamRepairs` 加载预烘焙网格和独立静态地面碰撞。47 处缺少竖面的高度错位加裙边，12 处已有遮挡的高差保留，水平细缝补齐 130 处，另有 3 处由原补面封闭。RichAreaB 与别墅花园之间只补两块地面相向的窄带。水平补面按相邻边界取高并共享顶点，双面裙边覆盖默认 4 mm 与可调 0–10 mm 下沉造成的边界缝。草沙地形恢复内部顶点位移，加载时固定地块和 UV 边界顶点以保持接合。开关及下沉量由城市设置持久化，生成工具为 `tools/build_city_seams.py` 与 `tools/save_city_seams.gd`。专项测试使用仓库内的 `scripts/tests/v0661_city_seams_fixture.json`，用实测网格核对已有遮挡、老补面和低角度封口。

## 1. 项目概览

- **是什么**：Godot 4.7.2 的 3D 沙盒《蒂法的玉腹沙盒》（包名 `com.zkr907999952.rouchang`），由网页原型 rouchangmoniqi3 移植而来。主角蒂法（蒙皮角色），房间 + 城市大地图，核心玩法是**腹部透视 / 体内脏器 / 手术（开腹、扯肠、扯子宫）/ 阴道互动（球杆、扩张器、检查床）/ 肠道消化路线**，另有载具、武器、弹道、布娃娃。
- **平台**：Android（arm64，默认走 **Mobile 渲染器**）和 PC（Forward+）。手机端渲染问题与桌面不同，见第 7 节。
- **当前版本**：看 export_presets.cfg 的 version/name 和 version/code（0.4.248 = vc291）。
- **主要系统**：角色与动画（`soft_loco` / `soft_secondary`）、手术（`surgery/`）、器官（`organs/`）、消化道路线与分节、透视四态、相机（观察 / 第一人称）、设置（`game_settings.gd` + `hud.gd`）、HUD、触屏（`ui/`）、载具、武器。

## 2. 目录与关键文件地图

入口场景：`scenes/main.tscn`（`project.godot` 的 `run/main_scene`），根脚本 `scripts/game_root.gd`。

| 路径 | 作用 |
|---|---|
| `scripts/game_root.gd` | 地图切换（房间 / 城市）、**统一按键路由 KEYMAP**、`cycle_xray_mode` / `apply_xray_mode`（透视四态） |
| `scripts/player_controller.gd`（3400 行） | 展示 / 控制双模式、相机、第一人称、头发影子副本 `_ShadowProxy`、内脏模式的渲染层切换 |
| `scripts/hud.gd`（5700 行） | 全部 HUD 面板：设置 / 互动 / 摄像机 / 地图；肠段状态矩阵；小肠「真实 / 经典」两个大按钮（`SiModeBox`） |
| `scripts/game_settings.gd` | 设置持久化（`user://settings.cfg`），含 `si_mode` |
| `scripts/lighting_rig.gd` | 房间 / 城市光照；移动端阴影 bias 常量 |
| `scripts/organs/organ_rig.gd`（8400 行） | **体内脏器总管**：加载 `organs_mesh.bin`、蒙皮、蠕动、透视窗口、阴道 / 子宫形变、扯肠 uniform（`set_gut_pull` / `set_gut_eaten`）、肠段高亮、`set_si_mode`、`gut_route()` / `gut_segments()` |
| `scripts/organs/gut_route.gd` | 肠道中心路线（口腔→肛门，约 2.5 m）：`sample(s)`、段名、路线显示管 |
| `scripts/organs/gut_segments.gd` | 肠段分节框架（每节 hp / 压力 / 气液 ml / 蠕动 / 断裂 / 穿孔），HUD 矩阵的数据源 |
| `scripts/organs/belly_hernia.gd` | **t201u 腹壁破口高压肠挤出判定**（> 2500 ml 每 +100 ml 随机、≥ 4000 必触发；挤出本身在 `SurgerySystem.hernia_extrude`），见 11.31 |
| `scripts/organs/gut_physics.gd` | **0.4.80 消化道互动物理**：注入/扩散/关口门槛/超限掉血/穿孔断裂；`OrganRig.gut_physics()` |
| `scripts/surgery/surgery_system.gd`（9800 行） | 手术模式：切口、层状腹壁、皮瓣、**扯肠（`_new_gut_pull`、`_update_gut_pull_fx`、`_update_guts`）** |
| `scripts/surgery/gut_rope.gd` | 扯出体外的肠袢（Verlet 链，带路线细管） |
| `scripts/surgery/soft_organ.gd` / `surgery_geom.gd` / `adnexa_chain.gd` / `hang_grab.gd` | 子宫 / 膀胱动态链、腹网格切割、输卵管链、悬垂物抓取 |
| `scripts/interact/` | 球杆工具、肛门球、断面图（`cross_section_view`）、阴道模式 |
| `scripts/body/` | 角色动作表、外阴（`vulva/`、`vulva_flaps.gd`）、子宫脱垂（`prolapse/`） |
| `scripts/vehicles/`、`scripts/weapons/` | 载具（检查床、跑车、战斗机；t147u 起菜单里还有道具「内窥镜显示器」`scripts/props/endoscope_monitor.gd`）；武器 / 弹道 / 弹壳 / 弹道特写 |
| `scripts/ui/` | 触屏控制、触屏布局码、武器轮盘、内窥镜 HUD（`endoscope_ui.gd`） |
| `scripts/interact/endoscope_*.gd`、`shaders/endoscope_tube.gdshader` | 内窥镜（t117u / t121u / t123u），见第 11 节 |
| `scripts/validate_headless.gd` | 无头总自检（角色、相机、碰撞、透视布局） |
| `scripts/tests/` | 自检脚本，见第 3 节 |
| `shaders/organ.gdshader` + `organ_vertex.gdshaderinc` + `organ_common.gdshaderinc` | **内脏着色器**：所有器官形变（蠕动、阴道撑开、子宫、扯肠 `gut_pull_*`、肠段高亮）都在 `organ_vertex.gdshaderinc`；自定义全精度 `light()` 在 `organ.gdshader` |
| `shaders/section_*.gdshader`、`surgery_wall.gdshader` | 断面图 / 手术切口壁 |
| `shaders/gut_route.gdshader` | 肠道路线显示管 |
| `assets/organs/organs_mesh.bin` | **器官网格包**（gzip 的 ORGN 格式，不是 Godot 资源；字段顺序见 `tools/gb25_pack.py` 与 `organ_rig._parse_organ_pack`） |
| `assets/organs/gut_route.json` | 当前（真实模式）肠道中心路线 + 分段 |
| `assets/organs/si_classic.bin`、`gut_route_si_classic.json` | 经典模式小肠网格 + 路线（0.4.46 前原模型，约 1.72 m） |
| `assets/organs/organs_meta.json`、`*_tile_*.png` | 器官元数据（躯干截面轮廓等）；程序化无缝贴图 |
| `android/signing/` | 正式签名与导出脚本，**不要碰密钥**，见第 4 节 |
| `docs/` | 专题设计文档（器官移植、阴道、武器、伤口、触屏等），按需查 |
| `tools/` | 资源生成脚本（Python / Blender），见第 6 节 |

### 阴道互动 / 手术 / 分身 / 断面图 / UI 缩放

| 主题 | 文件 | 说明 |
|---|---|---|
| 阴道互动入口 | `scripts/interact/vagina_mode.gd`、`vagina_tool.gd`、`vagina_tool_registry.gd` | 控制器按「当前受控身体」取对象（`GameRoot.vagina_mode_of(body)`），不要缓存最初那具身体（分身附身 bug 的根源，a83593e 修过） |
| 球杆 / 扩张器 | `scripts/interact/ball_rod_tool.gd`、`scripts/surgery/speculum_tool.gd`、`speculum_mesh.gd`、`scripts/organs/insert_tools.gd` | 球杆刚性杠杆；顶宫底后整只子宫沿轴上推（上限 200 mm，9e509cb）；内外壁同步移动保持壁厚 |
| 外阴 / 阴唇 | `scripts/body/vulva_flaps.gd`、`scripts/body/vulva/*` | 阴唇按插入物实际截面做带滞后的动态撑开；**它每帧会写 Dress 身体网格**，所以手术换网格要避让（见第 8 节 v0426） |
| 子宫脱垂 | `scripts/body/prolapse/*`（控制器 `prolapse_controller.gd`） | 状态机 none / driven / hanging / reducing，设计见 `docs/uterine_prolapse.md` |
| 手术扯出子宫 | `scripts/surgery/soft_organ.gd`、`hang_grab.gd`、`surgery_system.gd`、`scripts/interact/extracted_uterus_link.gd` | 悬挂阴道管从体内阴道顶端穿创口接到宫颈（61d6650、c809d51）；钢球插入联动由 `extracted_uterus_link.gd`（0.4.17）负责 |
| 断面图 | `scripts/interact/cross_section_view.gd`、`shaders/section_*.gdshader`（含 `section_cavity.gdshader`） | 现行方案：GPU 实心切片 + 体腔着色器（ed511a3 起，0.4.16 改为按体表网格判定体腔）。`scripts/interact/section_contour_fill.gd`（CPU 轮廓填充）**当前没有任何引用，是死代码**，要用先确认再恢复 |
| 分身 / 附身 | `scripts/possession.gd`、`scripts/clone_doll.gd` | 附身 = 把 Body / SoftLoco / OrganRig / SurgerySystem / Ragdoll 整体在 Player 与分身间换挂；血量按身份（主角 1000、分身 100）不跟身体走；描边高亮只在附身切换菜单打开时显示（0f28ea7） |
| UI 缩放 | `scripts/game_settings.gd`（`ui_scale`，0=按平台默认：手机 80%、电脑 100%，范围 50–150%）、`scripts/hud.gd` 设置面板滑块、测试 `v0429_ui_scale_check` | 通过 Window.content_scale_factor 生效，不影响 3D 分辨率 |
| 拉钩 | `surgery_system.gd` 的拉钩拖动、测试 `v0427_retractor_grab_check` | 拿取工具 / 互动工具 / 手术空手都能拖已放置的拉钩（25b6c81） |

> `.godot/`、`build/`、`*.apk` 已被忽略，不要提交。`.gd.uid` 文件要随脚本一起提交（Godot 4.7 生成）。

## 3. 环境与工具链

- **Godot 4.7.2**：实际二进制 `/home/box/godot/Godot_v4.7.2-stable_linux.x86_64`，已软链为 `godot`（`/home/box/bin/godot`）。（`/opt/godot` 在当前机器上不存在，导出脚本也会回退到 `/home/box/godot`。）
- **JDK 17**：`/home/box/jdk-17`；**Android SDK**：`/home/box/android-sdk`（build-tools 36.0.0）。一次性加载：`source /home/box/.godot-dev-env.sh`。
- 机器无 GPU：xvfb 下是 llvmpipe 软渲染，只能验证逻辑和大致外观，**复现不了真机 Vulkan Mobile 的半精度问题**。
- 新 worktree 第一次跑要先导入资源：`godot --headless --path . --import`（或直接在已有 `.godot/` 的主工作区跑）。
- **本机跑 Vulkan Mobile**：Debian 的 `mesa-vulkan-drivers` deb 解到用户目录（`dpkg -x`），改 `lvp_icd.json` 的 `library_path`，`VK_ICD_FILENAMES=…/lvp_icd.json xvfb-run -a godot --rendering-method mobile --rendering-driver vulkan …`（lavapipe，慢，一轮约 3 分钟；FP16 光照 NaN 复现不了）。

### 跑测试

```bash
cd <repo>
# 常规：无头（绝大多数断言）
godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0466_check.gd
# 结尾打印 "<name>: fails=N"，退出码 = (N>0)。
# 需要真实渲染（截图 / 着色器）：xvfb
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 -s res://scripts/tests/fix_check.gd
# 模拟手机 Mobile 渲染器（lavapipe；见各脚本头部的用法注释）
xvfb-run -a godot --path . --rendering-method mobile -s res://scripts/tests/mobile_xray_check.gd
# 无头总自检
godot --headless --path . --script res://scripts/validate_headless.gd
```

- 测试脚本是**继承链**：`v0457` extends `v0451` extends … extends `v0402`（共用 `_boot` / `_ok` / `_frames` / `_phys`）。改基类会影响很多测试；新增测试照最近的 `v04xx_check.gd` 抄。
- 每个版本新增一个 `vNNNN_check.gd`（版本号 0.4.NN → `v04NN`）。
- 跑测试很慢（单个几分钟），大批量放后台：`nohup ... > /workspace/notes/xxx.log 2>&1 &`，轮询日志，别让一次工具调用超时。
- **标准回归**：本次改动的聚焦测试 + 2–3 个相关旧测试。常用组合：
  - 肠道 / 路线 / 扯肠：`v0446`（路线）、`v0447`（扯肠拉直）、`v0448`（分节）、`v0450`（透视四态 / 高亮）、`v0451`（扯出缝隙）、`v0456`（胃 / 食管）、`v0460`（真实 / 经典）、`v0461`（小肠排布）、`v0464`–`v0466`、`surgery_check`、`v0403`/`v0405`/`v0411`/`v0413`/`v0414`（手术）
  - 阴道 / 球杆 / 脱垂：`v0445`、`v0449`、`v0452`、`v0443`、`v0433`
  - 渲染 / 阴影 / 光照：`v0454`、`v0457`、`v0465`、`v0459`（第一人称头发影）
  - 内窥镜：`v0472_endoscope_check`（headless；在 xvfb 下非 headless 运行时额外读回探头画面，本机会回退 OpenGL 兼容渲染）、`v0473_endoscope_route_check`（全程路线 / 关口 / 张嘴 / 口腔插入 / 弯曲部）
- **过时的测试要删**（用户要求，避免测试越攒越复杂）：行为被取代后，把断言改成新语义或删掉整个脚本，并在提交信息里说明。

## 4. 发布流程

1. **版本号**：只改 `export_presets.cfg` 的 `version/code`（每版 +1）和 `version/name`（如 `0.4.NN`）；README 顶部加该版本小节；新测试 `scripts/tests/v0467_check.gd`（含 `.uid`）。提交信息格式：`0.4.NN: 简述 (tNNu); vNNNN; vcNNN`。**纯文档提交不改版本号 / versionCode。**
2. **推送**：`git fetch && git rebase origin/main`，取下一个**空闲**版本号和 versionCode，再 `git push origin HEAD:main`。PAT 在 `~/.git-credentials`，**绝不回显**。
3. **只在用户要求时打包 APK**，并把直链发给用户：
   ```bash
   cd <repo>
   android/signing/export-android-release.sh 0.4.NN        # 约几分钟；产物在 build/android/，文件名是中文「蒂法玉腹沙盒-0.4.NN-android-arm64.apk」
   cp "build/android/蒂法玉腹沙盒-0.4.NN-android-arm64.apk" build/android/TifaYufuSandbox-0.4.NN-android-arm64.apk   # 改成英文名再上传
   ```
   脚本结尾会自动打印 `verified ... v1=ok v2=ok v3=true cert=1c0810c2...`。**验收标准**：apksigner 的 v2、v3 都为 true，证书 SHA-256 以 `1c0810c2` 开头（完整 `1c0810c2c165f37f429e05910abf797880de2516a9d5afcc297e1b72c70cba3d`）。不符就不要发布。
4. **发布到 GitHub Release**（tag `android-<ver>`，用 API，token 只在 shell 里读取、不打印）：
   ```bash
   TOK=$(sed -n 's#^https://[^:]*:\([^@]*\)@github.com.*#\1#p' ~/.git-credentials | head -1)
   REPO=zkr907999952-dev/GODOTgame; VER=0.4.NN; SHA=$(git rev-parse HEAD)
   # 先写 payload.json：{"tag_name":"android-0.4.NN","target_commitish":"<SHA>","name":"android-0.4.NN","body":"...","draft":false,"prerelease":false}
   curl -s -X POST -H "Authorization: token $TOK" -H "Accept: application/vnd.github+json" \
     https://api.github.com/repos/$REPO/releases -d @payload.json | jq -r '.id,.upload_url'
   curl -s -X POST -H "Authorization: token $TOK" -H "Content-Type: application/vnd.android.package-archive" \
     --data-binary @build/android/TifaYufuSandbox-$VER-android-arm64.apk \
     "https://uploads.github.com/repos/$REPO/releases/<RELEASE_ID>/assets?name=TifaYufuSandbox-$VER-android-arm64.apk" | jq -r '.browser_download_url'
   ```
   直链格式：`https://github.com/zkr907999952-dev/GODOTgame/releases/download/android-<ver>/TifaYufuSandbox-<ver>-android-arm64.apk`。`gh` 没登录，别用。
5. **签名**：`android/signing/` 的密钥和 `credentials.env` 不要读出来、不要改、不要打印。旧证书（0.2.6–0.2.14）与现证书不同，用户装旧包需先卸载。
   签名密钥字段在 `export_presets.cfg` 里保持为空，密码只通过环境变量（`credentials.env`）传入。导出脚本自带 apksigner 校验（v2 必须通过、META-INF 必须有签名文件、证书指纹必须一致；minSdk 24 下 `v1: false` 正常）。
   ⚠ **安全风险（需用户决定）**：`android/signing/credentials.env` 和 `tifa-yufu-release.keystore` 从 0.2.22（de68a30）起已被提交进公开仓库，任何人都能拿到签名密钥。换密钥会改变证书指纹，已装旧版的用户需先卸载；机器人不要擅自轮换，也不要在文档 / 日志 / 回复里写出密码。
6. **命名**：Release 标题「蒂法玉腹沙盒 X.Y.Z」，正文中文；资产文件名 `TifaYufuSandbox-X.Y.Z-android-arm64.apk`，资产标签 `蒂法玉腹沙盒-X.Y.Z-android-arm64.apk`。正式名称只写「蒂法玉腹沙盒」，不用旧简称「玉腹模拟器」。只打 arm64；安卓包名固定 `com.zkr907999952.rouchang`。**只有用户明确说「打包」才打 APK 并发 Release**，一次许可只管一批。
7. **多人并行**：两个执行者共用仓库时，各开 git worktree（`git worktree add /workspace/projects/GODOTgame-xxx origin/main`），推送前 fetch + rebase，**每次推送前重新取下一个空闲版本号**；冲突时代码以对方已推的为准。纯文档提交不抢版本号。每次提交只 `git add` 自己改的路径：并行时**禁止** `git add -A`，禁止 stash / reset / checkout 别人的改动；**永不 force-push**。不要提交：Godot 乱出的 `.uid` 噪声（新脚本自己的 `.uid` 要提交）、`organs_mesh.pre_*.bin`、`tools/__pycache__`。

## 5. 铁律与用户偏好

**沟通**
- 用中文，简洁，不重复，**不发截图**（省用量）。
- 每推送一个版本就**立刻回复**这版完成了什么，不要攒一批再报。
- 只在用户要求时打包 APK，并给直链。只分析不改的请求，报告结论后让用户决定。
- 真机相关的改动（着色器、Mobile 渲染）请用户在真机确认，别说「已修好」，说「待真机确认」。

**测试**
- 跑聚焦测试 + 2–3 项相关回归；过时 / 无用的测试要删，不要让测试集越来越复杂。
- **新功能不能破坏手术扯肠等已有功能**（用户强调：可以优化，不能出 bug）。
- **省用量（2026-12-14 用户确认）**：
  - 只跑聚焦测试 + 2–3 项相关旧测试；改动碰到手术 / 扯肠代码时，对应测试必跑。
  - 已知老失败（第 8 节）条数一致就直接当老问题，**不再去基线 worktree 重跑**；只有失败变多才对比基线。
  - 只有改了着色器 / 渲染才做 OpenGL（xvfb）编译检查。
  - 测试**逐个串行**跑，不并行（并行负载下会偶发失败、还得重跑）。
  - 大范围回归只在用户要求打包 APK 时跑。
  - 相关改动合在一起做、测试只跑一轮；不相关的需求可以并行。

**游戏规则 / 代码约束**
- 球杆是**刚性杠杆**：角度限制向腹部 **55°**，向背部 / 左 / 右各 **10°**（`ball_rod_tool.gd` 的 `MAX_TILT_ANT/POST/LAT`）。别放宽、别做柔性杆。
- **不做每帧网格重建**：形变走着色器 uniform（脏标记 + `uniform_flush.gd` 帧末统一写入）。
- **手术透视保持 0.4.19 的行为**，不要动。
- Android 渲染器保持 Godot 默认 Mobile，不要重新加 `forward_plus` 设置，也不要重做 HUD 布局提交 d49c3c6，除非用户要求。
- **禁止 skip-recompute**（0.4.43 给球杆 / 阴道 / 脱垂做了「空闲跳过重算」，把物理弄坏，0.4.44 已撤回，永远别再用）。
- **外部参考来源（网址、素材）不放进项目**；只能记在 `/workspace/notes/`。贴图用 `tools/gb29_make_tiles.py` 程序化生成，无外部素材。
- 子执行者读不到私有附件路径：用户发来的图 / 文件先复制到 `/workspace/notes/` 再交给子执行者。
- 不回显 PAT，不碰签名密钥。
- **每次更新都要同步更新文档**（本页、README 版本小节、相关 `docs/*.md`），让下一个机器人能直接接手。
- 成人内容允许。
- **手机上不许出现 `SpotLight3D`（聚光灯），包括运行时才新建 / 才打开的**（用户真机确认：0.4.70 脏器整体消失 = 场景里第一次出现聚光灯时 Mobile Vulkan 编不过变大的脏器着色器；以后不许再发生）。要新灯就用 `OmniLight3D` / `DirectionalLight3D`；手机判定沿用 `endoscope_mode.probe_light_omni` 的写法：`OS.has_feature("mobile") or OS.get_environment("ROUCHANG_PROBE_LIGHT") == "omni"`。当前**全项目唯一**的 `SpotLight3D.new(` 在 `endoscope_mode.gd` 的 `_build_probe_light()` 里、且只在 `probe_light_omni == false`（桌面）时执行；**窥器（speculum_tool.gd）的 CanalLight 已在 0.4.22 取消**（`_ensure_canal_light` 只删不建，t144u 之前 §7.14 说它「仍是 SpotLight3D」是错的）。全项目灯的清单：平行光 = `lighting_rig.gd`（启动时就有）；全向灯 = `lighting_rig.gd`、`player_controller.gd` 补光、`organ_rig.gd` 腹内补光、`weapon_system.gd` 枪口闪光、`jet_exhaust.gd`、手机上的探头灯——**没有其它聚光灯**，场景 / glb 里也没有。新测试 `v0482_no_runtime_spotlight_check` 审计源码（递归扫 `res://scripts` 排除 tests，只允许 endoscope_mode 且必须有 `probe_light_omni` 判断）+ 场景 / 模型文件 + 启动后和放入窥器后的场景树。

## 6. 消化道与小肠

### 6.1 资源与生成
- **路线**：口腔 → 咽 → 食管（颈 / 胸 / 腹段）→ 贲门 → 胃底 → 胃体 → 胃窦 → 幽门 → 十二指肠（球部 / 降部 / 水平部 / 升部）→ 空肠 → 回肠（空:回 ≈ 2:3）→ 回盲部 → 升 / 横 / 降 / 乙状结肠 → 直肠 → 肛管，全长约 2.5 m。`gut_route.json` 存路线点（P / R 半径 / K 类别 / 段名）；`GutRoute.sample(s)` 按弧长取点。
- **分节**（`gut_segments.gd`）：每个解剖名词内从 1 起编号（空肠7、横结肠2）；矩阵分组：食管 8 节、胃 6 节、十二指肠（单独一组）、小肠（空 / 回 / 回盲）、大肠。点矩阵方块 → 模型上对应肠段高亮（`OrganRig.set_gut_highlight`，着色器 uniform，不重建网格）。
- **资源改动只通过脚本**，别手改 `.bin`：
  | 脚本 | 作用 | 状态 |
  |---|---|---|
  | `tools/gb25_pack.py` | ORGN 包读写库 | 在用 |
  | `tools/gb26_rebuild_guts.py` + `gb26_gut_lib.py` | 肠道重建成连续圆管 + 导出路线（0.4.46） | 在用（被其它脚本当库用） |
  | `tools/gb29_upper_gi.py`、`gb29_make_tiles.py` | 程序化生成胃 + 食管、无缝贴图 | 在用 |
  | `tools/gb32_si_natural.py` | 小肠自然密铺（粗控制链 + PBD 压实 + B 样条）；是 `gb36` 的库 | **在用（库）** |
  | `tools/gb36_si_arch.py` | **当前真实模式小肠**：蛋形 / 穹顶掩膜，约 2.10 m、中位 6.3 mm（0.4.66） | **当前生成器** |
  | `tools/gb36_lower_stomach.py` | 胃整体下移到横结肠上方（0.4.66） | 已并入基线资源（02cce7e 里已含）；t126u 起胃位置由 gb39 决定 |
  | `tools/gb39_real_gut_layout.py` + `gb39_stomach_medial.py` | **当前真实布局总管线**（t126u）：从 git `02cce7e` 取 gb38 之前的资源 → 胃 / 食管变换（更低、更靠内）→ 十二指肠紧凑 C 环 + 空回肠单层薄片（复用 gb32/gb36 的绳索压实，掩膜换成前凸薄壳）→ gb38（E0_RING 自动）→ 经典小肠起点跟随新幽门 → gb37。确定性（种子 2），一条命令 `python3 tools/gb39_real_gut_layout.py` | **改真实布局就改它的常量再整条重跑** |
  | `tools/gb38_cecum_ileocecal.py` | 盲肠重做 + 回盲部（回肠末端与大肠共用一圈顶点）+ 阑尾，就地后处理当前包与路线（t112u） | **在用；gb26/32/36 重跑后要重新跑，再跑 gb37** |
  | `shaders/gut_mucosa.gdshaderinc` | 小肠腔内黏膜（t128u）：皱襞 / 绒毛 / 粉橙湿润，被 `organ.gdshader` 引入，见第 7 节第 14 条 | 改外观就改它顶部的默认值 |
  | `tools/gb37_smooth_seams.py` | 平滑管子 UV 缝 / 大肠接口的分裂法线（t111u） | **每次重建网格后必跑** |
  | `tools/gb44_cervix_rezip.py` | 宫颈口拉链重做（外壁 + 宫腔内膜绕序 / 塌缩环 / 内膜整体翻面，t144u，见 §11.12） | **重跑 `build_uterus_cavity.py` 后必跑**；`--check` 只报告 |
  | tools/gb46_junction_smooth.py | t170u：通用关口接口平滑。cardia：食管末 15 点 + 贲门 / 胃侧 9 点做局部圆角（转角 > 9° 的节点小步拉普拉斯，直到都 ≤ 9°），食管 / 胃网格按 CUSTOM0.x 插值位移，食管末节点与胃首节点用同一位移（不裂缝）。ileocecal 可用但**没应用**（见下）。全局最小曲率 / 双调和迭代都试过：两端固定 + 短弦会鼓包或收敛太慢 | **gb39 重跑后要再跑 cardia**；--check 只报告 |
| tools/gb45_pylorus_smooth.py | t170u：幽门 → 十二指肠球部接口双调和平滑（球部前 18 节点，两端各固定 3 点，最大转角 25° → 8°），小肠网格按 CUSTOM0.x 插值同样位移；就地改当前包 / 路线，确定性 | **gb39 重跑后要再跑一次**；--check 只报告 |
| `tools/gb32_export_classic_si.py` | 从 0.4.46 前的包导出经典小肠 | 一次性，已出资源 |
  | `tools/gb27_si_layout.py` | 0.4.53 格点排布（已被取代，印刷电路板式，用户否决） | **过时** |
  | `tools/bake_organs.py`（Blender） | 网页脏器摆进腹腔的最初烘焙 | 极少再跑 |
- ⚠ 这些脚本以 `/workspace/notes/wip/organs_mesh.pre_gb*.bin`、`gut_route.pre_gb*.json`（各阶段备份，不在仓库里）为输入，`gb32_si_natural.py` 在备份不存在时会退回读仓库当前资源（结果叠加在当前资源上）；`gb36_lower_stomach.py` 的用法是 `python3 tools/gb36_lower_stomach.py SRC_PACK SRC_ROUTE OUT_PACK OUT_ROUTE`；重跑前先备份 `assets/organs/` 并看脚本顶部的环境变量（`GB323_SRC_PACK` / `GB323_SRC_ROUTE` 等）。生成后必须跑 `v0446`/`v0448`/`v0456`/`v0461`/`v0466`。
- 生成脚本把「路线节点、分节、网格、权重」一起改，改完总要重跑路线 / 分节测试，别只看外观。

- **关口路线转角（t170u 实测，2026-12-11）**：幽门 / 球部已平滑（≤ 8°）。贲门已平滑（0.4.77，窗口内每节点 ≤ 9°，胃侧原有 16° 不动）；回盲部 772–774 转 16–21°（与回肠盘绕正常弯曲同级，局部平滑会把折角推到固定节点上，未改），升结肠 782 有一处 90°（盲肠重做后的路线点），直肠 → 肛门平顺。

### 6.2 真实 / 经典两种小肠模式
- 设置面板第一屏「触屏操作」正下方两个大按钮「真实（密铺）」/「经典」（`GameSettings.si_mode`，默认真实；`OrganRig.set_si_mode` 只换一次小肠网格并把路线里的 `small_intestine` 节点换成经典路线；食管 / 胃 / 大肠不动；剖面拷贝跟着更新）。
- 经典 = `si_classic.bin`（9878 顶点，约 1.72 m，无十二指肠 C 环，与 0.4.45 一致）。**用户喜欢经典的布局**，真实模式要往经典的「紧凑一团、两侧向内收成弧、填满大肠框」靠。测试 `v0460`、`v0466` 守这个切换。

### 6.3 扯肠机制（以回退后的状态为准）
- 手术钳夹小肠（`SurgerySystem._new_gut_pull`）→ 一段肠袢变成体外 `GutRope`（Verlet 链，两端锚在体内，从创口穿出）；体内对应区间用着色器「隐藏窗口」（`OrganRig.set_gut_eaten`）渐隐，**体外段就是体内对应肠段**（绳的 `CUSTOM0.x` 按被隐藏区间映射到真实沿程位置，所以高亮 / 路线 / 名称都穿过体外段）。
- 夹点两侧的体内肠管沿拉出方向被「逐渐扯直」：`SurgerySystem._update_gut_pull_fx` → `OrganRig.set_gut_pull` → 着色器 `organ_vertex.gdshaderinc` 的 `gut_pull_*` uniform（直线段 + smoothstep 混合；强度随拉出长度平滑增长；不重建网格）。
- **0.4.62 的 Bezier 平滑曲线（`gut_pull_curve.gd`，用户觉得「太诡异」）已在 0.4.67 回退**，回到 0.4.61 的直线 + smoothstep 扯直（0.4.63 对曲线的收紧参数一并去掉）。回退后：`gut_pull_curve.gd` 和 `v0462_check` 已删除，`v0447_check` 恢复旧语义。**体外肠绳半径（`gut_rope.gd`）约 0.0053，与变细后的体内小肠（≈6.2 mm）同径。**不要再引入 CPU 曲线表 / 大圆角方案**，除非用户重新要求。
- 小肠才扯直；大肠沿用原逻辑。多点扯出取最新一处做拉直。放回 / 恢复 / 清空要复位（`clear_gut_eaten`）。
- 缝隙：体内被隐藏段用硬边、锚点往体内重叠 3 mm、绳两端不收细、半径与体内一致（`v0451` 守这条）。

### 6.4 小肠排布：历史上失败过的方案（别重走）
目标：1.35 m 以上、管径 ≈ 19 mm（后来 6–7 mm）的小肠塞进前后只有约 6.4 cm 深的腹腔，还要同时满足弯半径 ≥ 管半径、不互穿、不穿大肠、外缘贴大肠框。
1. **格点路径 + 绕行**（0.4.55，`gb27`）：太规则像印刷电路板 → 否决。
2. **参数曲线扇形 / 线圈 + 松弛**：弯半径 0.5 mm、松弛后穿过结肠。
3. **G1 圆弧链逐段生长**：接缝处出现尖角。
4. **稀疏航点 + 圆角**：航点被碰撞过滤，只剩约 0.3 m。
5. **圆角修补（fillet fix）**：松弛后又出尖角。
6. **随机游走 + 可压缩绳 + 平滑**：平滑把长度缩到 0.66 m，且自距 13.9 mm < 20.2 mm。
7. ✅ **粗控制链（12 mm 节距、转角 ≤ 52°）+ PBD 压实 + 三次 B 样条**（0.4.61，`gb32_si_natural.py`），在放大 1.5 倍的腹腔里随机游走再整体缩回（绳不能穿过自己）；挤的地方用 `clearance_radius` 局部收细。
8. ✅ 0.4.64–0.4.66：更细（中位 6.3–6.6 mm）、更长（≈ 2.0–2.1 m）、**蛋形 + 前方穹顶掩膜**（`gb36_si_arch.py`），上缘贴横结肠，两侧向内收；胃下移 `gb36_lower_stomach.py`。
- 这些根因共通：空间不够。能用的办法是「保持长度，局部收细管径 / 允许小重叠」。

### 6.5 小肠多处扯出（t110u，2026-12-09）
- **需求**：手术里小肠应能扯出**三处**（三根各自独立的体外肠袢，来自小肠沿程的不同位置）。
- **根因（手机）**：手机手术钳要点住满 1 秒才夹取，计时在 `_update_forceps_anim` 里：`_fc_pressing and not _fc_active and touch_pick` 到 1 秒就调 `_begin_forceps`。而 `_begin_forceps` 新建小肠 / 大肠肠袢后会调 `_update_guts(0.0)` 初始化绳，`_update_guts` 开头又调 `_update_forceps_anim`。当时 `_fc_pressing` 还是 true、`_fc_active` 还没被 `_start_forceps_grip` 置 true → **递归再次 `_begin_forceps`**，在同一帧里同一位置连建 4 根 along 相同的小肠（堆栈实测），正好占满旧上限 `GUT_MAX_PULLS = 4`。之后再长按只能重夹旧绳 → 用户看到「只能扯出一次」。电脑是按下即夹，不走长按计时，所以电脑上原本就能多处。
- **修法**：长按到点时**先**清 `_fc_pressing` / `_fc_press_t`，并加 `_fc_begin_guard` 防重入，再调 `_begin_forceps`。`GUT_MAX_PULLS` 4 → **3**（只数小肠，大肠另有「只能一处」逻辑）。
- **选点行为**：`_begin_forceps` 用 `ray_pick_viscera` 取射线打到的**可见**体内小肠，`gut_along_near` 得该处 along → 每根绳有自己的 `along` / `hide_iv`。已被扯出的段在体内被隐藏（`gut_eaten`），射线会穿过它打到更深处的另一段小肠，所以**在同一点反复夹也会扯出不同 along 的段**（实测中心点：0.478 → 0.185）。已扯出的体外肠袢若正好挡在射线上且更靠前，会变成「重夹旧绳」。
- **现状 / 风险**：三根绳的创口出口都取「离夹点最近的创缘顶点」，同一创口里出口几乎重合，三根肠袢从创口同一处出来、靠重力 / 互碰分开；如果用户希望三处从创口不同位置出来，需要按绳序号沿创缘错开锚点（未做）。体内「扯直」效果（`set_gut_pull`）仍只对最新一处生效（单组 uniform）。隐藏窗口着色器最多 4 个，3 处够用；相邻两处的隐藏区间可能合并成一个。
- **测试**：`scripts/tests/v0469_three_si_pulls_check.gd`（手机长按 + 电脑两条路径：一次按只新建 1 处；三处各自独立绳、along 互不相同；第 4 处被拒；放回一处后可再扯一处）。

## 7. 渲染陷阱（手机和桌面不一样）

> **⚠️ 不要重蹈覆辙（t154u 更正，2026-12-10）：脏器（`organ.gdshader`）每个实例同时配对的灯必须保持「全向灯 ≤ 1、聚光灯 = 0」。**
> 依据（Godot 4.7.2 源码 `scene_shader_forward_mobile.h` / `scene_forward_mobile_inc.glsl`）：Mobile 渲染器按**每个实例**配对的全向 / 聚光灯数量 `shader_count_for()` = 0 / 1 / 多 选特化管线；「多」= 循环上限 8 的常量循环，自定义 `light()` 会被内联多份，是最大的变体。
> 0.4.72 实测（v0520 修复前）：**房间**里脏器配对 CeilingLamp + Lamp + BellyLight = 3 盏全向灯（脏器网格带第 1 层、玩家又给它加了 CHAR_LIGHT_LAYER，而房间灯 cull_mask 全层）→「多全向灯」变体；**城市**只有 BellyLight（≤ 1）。真机：城市正常、进房间脏器消失、回城市又出现 = 房间那份大变体驱动编不过。0.4.70「进内窥镜消失」= 房间里再加第一盏聚光灯（又一份更大的变体）；0.4.71 改全向探头灯后仍是已编好的「多全向」变体，所以看起来修好了；0.4.72 黏膜改写后，房间的「多全向」变体本身也编不过了。**之前把根因单独归到「运行时第一次出现 SpotLight3D」不准确**——聚光灯只是触发变体切换的一种方式；真正的规则是不要让脏器进更大的灯光变体。
> **现在的做法（t154u）**：脏器网格 `layers = ORGAN_LIGHT_LAYER`（1<<19）只这一层（`player_controller._apply_fp_mesh_visibility` 不再给它加 CHAR_LIGHT_LAYER）；房间全向灯（`lighting_rig._omni`，`NON_ORGAN_LIGHT_MASK`）、枪口闪光、喷气尾焰的 `light_cull_mask` 排除这一层；BellyLight 不亮（能量 0）或探头灯亮着时 `visible = false`。平行光不受影响（directional 数用运行时计数，不是常量循环）。测试 `v0520_indoor_organ_lights_check`：两张地图 × 四种透视 × 往返切换——脏器在树里 / 跟着角色 / 只在脏器层 / 配对全向灯 ≤ 1 / 无聚光灯。**加新灯时**：不照脏器的灯一律排除 1<<19；要照脏器就保证同时只有一盏。另：用户问的「模型没跟过来」也查了——切图后脏器节点在树里、可见、包围盒中心在角色 1.5 m 内（v0520），不是原因。镜子 `MIRROR_LAYER` 与 `ORGAN_LIGHT_LAYER` 同为 1<<19，镜中相机因此不画脏器（只影响镜子里透视窗口内的脏器，已知限制）。
> **置信度**：中高——室内 / 室外配对灯数差异是实测的，变体机制来自引擎源码，能同时解释 0.4.70 / 0.4.71 / 0.4.72 三次现象；但驱动编译失败本身本机复现不了，待真机确认。若 0.4.73 进房间脏器仍消失：要 `adb logcat | grep -i -E "godot|vulkan|pipeline|shader"`（找 pipeline 创建失败 / VK_ERROR）和机型 / GPU。
>
> **t172u–t174u（0.4.79）同一类问题出现在躯干皮肤上**：真机室内开透视时皮肤完全不开孔（用户截图：按钮「透视」高亮、腹部皮肤完整），室外正常。实测：躯干皮肤（PurpleDress / Skin / VulvaFlaps，`skin_xray`；VulvaVestibule，`vulva_soft`）层 = 第 1 层 | 补光层 1<<17 | 贴花层 1<<14，**室内配对 CeilingLamp + Lamp = 2 盏全向灯，室外 0 盏**；皮肤着色器引入整个 `organ_common.gdshaderinc`，同样是大着色器。注意现象与脏器那次不同：皮肤本身照画（只是不挖孔），不是整个不画。
> **修法**：`organ_rig._install_skin_xray` 把躯干皮肤改成 `(layers & ~1) | CHAR_LIGHT_LAYER`（外阴皮瓣 / 前庭随后复制 dress.layers）；`surgery_system._make_skinned_mi` 的 SurgicalAbdomen 复制 `_dress.layers`；房间两盏全向灯改用 `lighting_rig.SKIN_NO_ROOM_LAMP_MASK`（= 全层 − 脏器层 − 补光层 − 贴花层）。平行光仍照皮肤。结果：第三人称室内 / 室外皮肤配对全向灯都是 0；第一人称只多 CameraFill（1 盏）。主相机 / 镜子相机 cull_mask 含这两层，皮肤照常可见；内脏模式保存 / 还原 layers 不受影响。枪口闪光 / 尾焰仍可照皮肤（只在开火 / 喷气时，且是单盏）。
> **外观代价**：室内躯干皮肤失去两盏暖色全向灯，略暗（GL 读回角色区域平均亮度约 −7%），四肢 / 头等仍在第 1 层的网格和房间不变。测试 `v0533_indoor_skin_lights_check`（两图 × 往返 × 透视开 / 关、分身、第一人称、手术腹网、房间灯仍照第 1 层）。本机无 Vulkan（lavapipe 不可用），只在 GL 验证；**待真机确认**。
>
> 以下是 t140u 时的旧表述（保留作历史；「第一盏聚光灯」只是上面规则的一个特例）：
> **⚠️（旧）手机上运行中绝不能让场景里第一次出现一种新灯光类型（尤其是第一盏 `SpotLight3D`）。**
> Mobile 渲染器按灯光类型 / 数量特化管线：场景里原来只有平行光 + 全向灯时，聚光灯分支从没编译过；一旦运行中加入第一盏聚光灯（0.4.70 的内窥镜探头灯），
> 所有被它照到的材质都要现编新管线。脏器着色器（`organ.gdshader`，0.4.70 加了小肠黏膜后变大）在真机驱动上编不过 → **脏器整个不画**。
> **表现**：进内窥镜前一切正常；进入后透视开时皮肤看起来完全不透明（后面没有脏器）、切「内脏显示」什么都没有、探头小窗里看到的是房间（相机在体内但没有肠壁）。桌面 / lavapipe / GL 兼容全都复现不了。
> **规则**：①运行中新增的灯只用场景里已有的类型（手机上探头灯 = `OmniLight3D`，见 §11.11；桌面才用聚光灯）；②确实要新灯型时，从启动起就让它存在于场景中（让管线在加载时就编好），并真机验证；
> ③脏器 / 皮肤等大着色器每次变大（新分支、新 include、新循环）都会放大这个风险——加东西前先想想管线变体，改完要真机看一遍进内窥镜 / 窥器等会加灯的模式。测试 `v0479`（`_light_check`）守着手机必须是全向灯。

1. **Mobile 渲染器 FP16 light NaN → 内脏纯黑斑**（0.4.65，最难的一个）：Godot 4.5+ Mobile 渲染器把内置 `light_compute()` 改成显式半精度，`H = normalize(V+L)` 在光源位于表面背后、掠射时得 NaN，GGX 高光 NaN → 片元纯黑，NaN×0 仍是 NaN，所以自发光底板、关法线贴图都无效；桌面 / lavapipe 走 FP32 复现不了。**修法：`shaders/organ.gdshader` 里自定义全精度、带保护的 `light()`**（Burley 漫反射 + Schlick-GGX，V+L→0、衰减溢出、结果非有限都兜底）。别删这个 `light()`；测试 `v0465` 守着。新着色器同样要避免依赖引擎内置半精度光照。
2. **法线 / 切线清洗**（0.4.57、0.4.63）：着色器不写 `NORMAL_MAP`（内置路径对插值后的切线 normalize，接缝处为 0 → NaN），改手动 TBN；退化切线保留几何法线；真机 `nmap_on = false`（`organ_rig.gd` 里 `OS.has_feature("mobile")`）。网格法线 / 切线必须有限、单位长、正交（`v0465` 校验）。
3. **室内皮肤层纹 = 阴影痤疮**（0.4.54）：Mobile 阴影图集小、16 位深度、硬阴影，室内主光仰角低。`lighting_rig.gd` 移动端 `shadow_bias` 0.03、`normal_bias` 2.0；室外太阳移动端 0.05 / 2.5。桌面常量不动。
4. **皮瓣外表面不接收阴影**（`disable_receive_shadows`），器官自己 `cast_shadow` 关。
5. **第一人称头发影子**（0.4.59）：头发本体 `cast_shadow` 关（性能，0.4.43）；第一人称时头 / 发对主相机隐藏，所以另建一个**只投影的克隆体**（`_ShadowProxy`，`SHADOWS_ONLY`），第一人称才显示。第三人称无头发影，不增加开销。内脏模式要把它也归入身体表层一起隐藏。
6. 内脏模式（四态之一）靠**渲染层 3** 隐藏身体表层，不改 `visible`；退出时逐个还原 layers 与相机 / 灯光掩码。
7. xvfb 的 OpenGL 兼容渲染 ≠ 真机 Vulkan Mobile；着色器改动只能检查语法 / 逻辑，请用户真机确认。
8. **三角形绕序 vs Godot 正面 → 大肠 / 真实小肠整体偏暗**（t109u）：Godot 的正面是「从相机看顺时针」，与右手叉积 `(b-a)×(c-a)` 的朝向**相反**（已用 FRONT_FACING 着色器实测）。看背面时引擎会把 `NORMAL` 翻到背面一侧，`organ.gdshader` 还有 `if (!FRONT_FACING) c *= 0.55`。0.4.46 重建肠道（`tools/gb26_rebuild_guts.py` `fill_mesh`）把绕序调成「右手叉积朝外」，结果外表面从外面看是背面 → 法线朝管内、再乘 0.55 → 整体发暗。经典小肠（0.4.46 前原模型）绕序相反所以不黑。材质、贴图、顶点法线三者本来就与经典相同（真实 / 经典共用同一个 MeshInstance 的材质）。**修法：只反转大肠两段 + 真实小肠的三角形绕序（索引交换），顶点法线、切线、CUSTOM0 不动**；生成器 `fill_mesh` 同步改为输出这种绕序。实测（Xvfb 兼容渲染，内脏模式，背面机位差分掩膜平均亮度 / 经典小肠）：修复前 大肠 0.42–0.52、真实小肠 0.58；修复后 大肠 ≈0.93–0.95、真实小肠 ≈1.0。测试 `v0468_check`。体外肠绳 `gut_rope.gd` 绕序本来就是外面 = 正面。
   - **t111u 补：胃 / 食管同样中招，已修。** 它们是双层壁（外层 uv.x < 50，法线朝外；内层 uv.x ≥ 50，法线朝腔内）。原先**整个网格全是背面**（正面法向与顶点法线一致的面积占比 0.000），所以从外面看外层是背面、从腔内看内层也是背面（引擎翻法线 + 压暗 0.55）。修法同样是整体反转两层的索引绕序（外层从外面看是正面，内层从腔内看是正面），顶点法线不动；`tools/gb29_upper_gi.py` 在算完法线后反转绕序。胃的平均亮度 / 经典小肠：0.38–0.44 → 1.05–1.08。
   - **判断绕序对不对的通用办法**：`-(b-a)×(c-a)`（Godot 正面法向）与顶点法线之和同向的面积占比应 ≈ 1（`v0468_check` 的 `_front_vs_normal`，不依赖肠道路线，对内层壁也适用）。新生成任何管状网格都先算法线再反转绕序。
9. **UV 缝上的分裂法线**（t111u）：`gb26 tube()` 每圈多放一个重复顶点（th 含 0 和 2π），法线按各自相邻面累加，缝上两侧只看到半边面。真实小肠 703 个环、法线最多差 25°，高光里沿管一条纵线；大肠 / 胃 / 食管也有（大肠最多 54°）；经典小肠是 0。`tools/gb37_smooth_seams.py` 把「位置相同 + 同层 + 夹角 < 60°」的顶点法线取平均、切线重新正交化（大肠两半的接口一起焊）；> 60° 的真折边（胃 / 食管内外层端环）不动。**任何生成器（gb26 / gb29 / gb32 / gb36）重建网格后都要再跑一遍 gb37**，再跑 `v0468_check`（`_seam_normal_split` ≤ 3°）。
10. 消化道全面评估（t111u）结论，免得重复查：食管-胃、大肠两半的接缝间隙 0.00 mm；小肠起点（十二指肠球部）与幽门最近 0.68 mm（设计上重叠）；胃壁内外层最薄处约 0.13 mm（1% 分位 0.86 mm，中位 4 mm，仅贲门 / 小弯附近很薄，深度精度下不会 z-fight，但别再把壁做更薄）；断面图用的 `section_cap` / `section_cavity` 是 `cull_disabled`，与绕序无关；路线显示管是 unshaded；体外肠绳的材质是同一个 organ 着色器实例（带全精度 `light()`），绕序正确；肠段高亮不依赖法线。

11. **回盲部 / 盲肠 / 阑尾**（t112u，`tools/gb38_cecum_ileocecal.py`）：
   - **原问题**：真实小肠末端 `(-0.030, 0.992, 0.074)` 悬在盲肠细尖（半径 11 mm 的斜向小管）旁边，路线靠一段 3.5 mm 的「桥」节点糊过去，模型上并没接上；盲肠比升结肠（17 mm）还细，没有圆钝盲端，也没有阑尾。
   - **做法**（就地后处理，不是重建；生成器输入备份仍不在仓库里）：① 大肠近端（含盲肠的那段，`Tjocktarm…0.001`）丢掉旧第 0–19 圈，沿新中心线重建「圆钝盲端（半球，R 17.8 mm）+ 收到升结肠 17 mm」（t115u：原 21.5 mm 太臃肿，盲端从瓣口下 6 cm 缩到 3.9 cm），第 20 圈起沿用旧顶点；haustra 公式沿用 gb26，三条结肠带向阑尾根部收拢。② 回盲部：在盲肠内侧壁挖孔（射线求交得瓣口，清理成单一边界环），孔边界用 zipper 三角带缝到「小肠末端环 W」（16 点）上，环内是向腔内凸起的回盲瓣乳头圆顶（所以经典小肠模式下盲肠仍是封闭的）。③ 真实小肠第 692 圈之后重建：沿旧路径延续 → 圆弧（Rb 8–10 mm）→ ≥ 8 mm 直线垂直插入盲肠壁，末 12 mm 略喇叭口外翻；**末端环 W 的顶点与大肠网格里的环 W 逐点重合（间隙 0）**，法线取两边平均，skin 权重一致。④ 阑尾：盲肠后内侧（瓣口下约 2.5 cm）长出，4.0 cm、半径 2.5 mm（根部 3.4 mm），尖端圆钝（t115u：原 6.6 cm / 3.6 mm），与盲肠壁同样用 zipper 缝合，并入大肠近端网格（`uv.x ≥ 3` 的顶点就是阑尾）。⑤ `gut_route.json`：小肠末端节点换新路径（最后一个节点 = 环 W 中心，`seg=ileocecal`，`a=1`）；大肠起点 = 瓣口 → 盲肠腔中心（每 ≤ 4 mm 一个过渡节点，路线连续，最大步长 4 mm）→ 盲肠中心线 → 旧第 20 圈；新增顶层字段 `ileocecal {p,n,collar_r}`、`appendix {root,tip,length,radius,path}`；`colon_len / si_len` 重新计算；`note` 含 `gb38`（脚本据此拒绝重复运行）。
   - **t115u 缩小**：`R_POUCH` 21.5→17.8 mm（比升结肠 17 mm 略宽）、`POUCH_BOTTOM` y 0.9435→0.9665（盲端在瓣口下 3.9 cm）、`APP_LEN` 6.6→4.0 cm、`R_APP` 3.6→2.5 mm、`LIFT`（环 W 高出盲肠壁）1.0→0.3 mm（经典小肠模式下领口凸起基本看不出）；路线 `ileocecal.lift` 记录 LIFT，`v0470` 读它。
   - **CUSTOM0 约定**：新环 along 由旧第 20 圈 along 线性外推；小肠新尾巴 along 线性到 1.0；**环 W 的径向 rad 缩到 0.2 倍**（蠕动 / 扯出位移 = rad × k，两个网格的 along 不同，缩小后接缝处最多错开 ≈ 0.3 mm）；大肠里环 W 的 along 取瓣口处的结肠 along（避免被结肠 / 直肠的 gut_eat 窗口 [.., 1.0] 误藏）。
   - **接缝变化的取舍**：旧第 20 圈之后的网格、路线、`gut_route_si_classic.json`（经典小肠，只含 SI 节点，运行时替换路线里的 small_intestine 节点）都没动；经典小肠末端仍贴在升结肠壁上，离新瓣口约 7 mm。
   - **验证**：`v0470_ileocecal_check`（环 W 逐点重合 < 0.05 mm、小肠尾巴不穿进盲肠 ≥ 0.9 mm、与子宫附件 ≥ 1.5 mm、阑尾元数据 / 顶点 / 根部缝合、盲肠比升结肠宽 15% 以上且瓣口下 ≥ 3 cm、路线连续单调、经典模式瓣口封闭）；`v0468_check` 仍全过；`v0466_check` 的「下部两侧内收」排除最后 10 个节点（末端回肠必须伸到盲肠内侧壁，t112u）。
   - **与周围的间隙**（脚本输出）：小肠尾巴到其它小肠袢 ≥ 5.6 mm，盲肠 / 阑尾到右侧卵巢 ≥ 5.1 mm、到输卵管 ≥ 3.6 mm（旧盲肠是 3.8 mm，附件是刚体跟随，不参与肠蠕动）。
   - ⚠ t126u 起由 `gb39_real_gut_layout.py` 统一调用 gb38，见第 13 条；下面的单独用法只适用于旧布局。重跑 `gb26 / gb32 / gb36` 会还原这一步：之后要重新跑 `gb38`（它在路线 note 含 `gb38` 时拒绝再跑）→ `gb37`。**调几何常量重生成**（t115u）：`python3 tools/gb38_cecum_ileocecal.py --rebuild [REV]`，从 git 里 gb38 之前的资源（默认 `02cce7e`）取输入、按当前常量重新生成并覆盖工作区的 `organs_mesh.bin` / `gut_route.json`，然后 `python3 tools/gb37_smooth_seams.py` → `v0468` / `v0470` / `v0446` / `v0448` / `v0456` / `v0466`。脚本里的几何常量（`POUCH_BOTTOM`、`R_POUCH`、`E0_RING`、`APP_*`、`TAIL_*`）是按当前真实小肠布局和附件位置调的，布局变了要重新调。
12. **光源在表面背后时的纯黑小方块**（t115u，上游 godot#124969）：真机上手臂出现边缘锐利、随相机旋转移动的纯黑方块。机理同第 1 条：Mobile 内置 `light_compute()` 在 NdotL 检查之前就算 `normalize(V+L)`（FP16），`L ≈ -V`（相机正对光源方向看）时 NaN，该像素纯黑；位置 = 光源在屏幕上的投影（所以像飘在前面、转视角就移动，不是 3D 物体），只在 Adreno 等 FP16 真机上出现，桌面 / lavapipe 复现不了。0.4.65 只修了脏器；皮肤（手臂在 `PurpleDress` 网格里）、手术壁、外阴、切口轨迹还在用内置光照。**修法**：`shaders/safe_light.gdshaderinc`（先 `#define SAFE_LIGHT_F0 0.16*SPECULAR²` 再 include；着色器里不要再写别的 `light()`）；新增的受光自定义着色器一律引入它（或 `unshaded` / `specular_disabled`）。改不了 `light()` 的 StandardMaterial3D 只能 `specular_mode = SPECULAR_DISABLED`：`OrganRig.harden_mobile_materials()` 仅在真机对角色网格（眼睛除外）做；地图 / 载具 / 武器 / 拳臂刺刀道具的 StandardMaterial3D **未处理**，是残余风险。排查要点（别重走）：网格法线 / 切线 / 顶点都无 NaN 与零向量（`v0471` 校验）；`msaa_3d=1`、环境 glow / SSAO 都关着，不是后处理扩散；场景里没有 Decal / 反射探针 / 可见的小道具方块（无头扫描过所有可见 VisualInstance3D）；Label3D 路线标签是 billboard 文字，不是黑块来源。测试 `v0471_black_square_check`。

13. **真实布局重排：胃更低更靠内 + 十二指肠 C 环 + 小肠单层薄片**（t126u / t127u，`tools/gb39_real_gut_layout.py`）：
   - **入口**：整条链一次跑完、输入固定取 `02cce7e`（gb38 之前），所以**不要再单独跑 `gb38 --rebuild`**（它会把小肠 / 胃还原成旧布局）；改回盲部常量也通过 gb39 重跑。试参数用 `GB39_OUT=/某目录`（不覆盖仓库）+ 环境变量 `LC` / `SI_R` / `SHEET_THICK` / `SHEET_ZF` / `SHEET_DOME` / `GB39_SEED`。
   - **胃**（`gb39_stomach_medial.py`，两种小肠布局**共用**）：以原贲门节点为支点，均匀缩放 0.96、绕 y 转 22°（胃底 / 胃体向后、胃窦在前）、绕 z 转 −2°、平移 (−10, −8, +4) mm；刚体（法线跟转）。参数是网格搜索出来的，约束：贲门在中线左侧 0.8–1.7 cm、与大肠 ≥ 2.5 mm（顶点采样）、侧腹壁 ≥ 20 mm、前 ≥ 20 / 后 ≥ 25 mm、中线 ±1.5 cm 内 z ≥ 0.038（不进脊柱；脊柱骨骼 z ≈ 0.045）。
     | | 之前 | 之后 |
     |---|---|---|
     | 胃网格 x 范围 | −0.013 … 0.092（离左侧腹壁 11 mm） | −0.017 … 0.073（离侧壁 27.6 mm） |
     | 胃网格 y 范围 / 重心 y | 1.152 … 1.272 / 1.204 | 1.147 … 1.261 / 1.196 |
     | 贲门节点 | (0.019, 1.219, 0.066) | (0.009, 1.211, 0.070) |
     | 幽门末节点 | (−0.005, 1.162, 0.075) | (−0.011, 1.157, 0.086) |
     | 胃—大肠最小净距 | 2.7 mm | 2.2 mm |
     **下移量受横结肠限制**：胃大弯本来就贴在横结肠上方，再低就要动大肠（两种布局共用 + gb38 依赖），这次没动。真实 L1（约 y 1.14）比现在的幽门还低约 1.5 cm。胃壁跟着缩 4%，`v0456` 壁厚下限 3.5 → 3.2 mm。
   - **食管**：按沿程 along（不按高度）映射：along ≥ 0.975（贲门环）跟胃一起变换（与胃首环逐点重合，间隙 0）；0.80–0.975 的中心线换成 Hermite 曲线（从原位接到新贲门），每圈按「部分旋转 ∘ 最小旋转对齐新切线」搬过去，管截面不变形；以上不动。之前按高度加权时腹段会先拐到中线右侧再回来（S 弯），别回到那种做法。
   - **十二指肠**（`DUO_REST` 控制点）：幽门 → 球部向后向右 → 降部（x ≈ −0.038，脊柱右侧）→ 水平部（y ≈ 1.087，经脊柱前方 z ≈ 0.05 向左横过中线）→ 升部 → 十二指肠空肠曲 (0.021, 1.107, 0.054)。C 口朝左，在小肠片后方。之前：宽 6.6 × 高 9.7 cm、长 21 cm、水平部低到 y 1.065；之后：5.9 × 7.1 cm、长 15.6 cm。段名 球部 / 降部 / 水平部 / 升部 按 C 环弯曲点切（`v0448` 十二指肠组 ≥ 4 格照旧）。
   - **小肠薄片**：gb36 的冠状蛋形轮廓不变，深度掩膜换成「前表面 z_front(r) = 0.1045 − 0.012 r²，后表面 = 前表面 − 36 mm」；管半径 6.2 mm（局部收细到 ≥ 4.5 mm）、控制链 1.80 m、种子 2；回肠最后 4 cm 的控制点固定成旧布局的末段（gb38 的回盲部尾巴规划是按它调的，不固定时尾巴会撞别的肠袢或规划失败）。
     | | 之前 | 之后 |
     |---|---|---|
     | 小肠总长（含十二指肠）/ 空回肠 | 2.09 / 1.88 m | 1.86 / 1.70 m |
     | 管半径中位 / 最小 | 6.3 / 5.4 mm | 5.6 / 4.5 mm |
     | 空回肠中心线 z 5–95% 跨度 | 52.8 mm | 29.8 mm |
     | 1 cm 网格内前后深度 均值 / 90% | 34.3 / 60.8 mm | 23.0 / 35.1 mm |
   - **回盲部段名**：gb39 跑完 gb38 后把回肠最后 1.5 cm 的节点段名改成 `ileocecal`（`relabel_ileocecal`，共 6 个节点）。原来只有 1 个节点、段长约 3.6 mm，内窥镜按 1 cm 步进时「回盲部」会被跳过（`v0473` 位置文字顺序曾因此失败）；`v0472` 的位置文字白名单相应加了「回盲部」（`location_text` 对 `ileocecal` 段固定返回它）。肠段矩阵里回盲部仍是 1 格。
     「单层」只能做到约 1–2 根管深：要真正一根管厚又保持 ≥ 1.8 m 长，得把管径降到 4 mm 左右或把小肠缩到约 1.2 m（与 `v0461` / `v0466` 的长度、管径下限冲突，也和用户之前要的「更长」冲突），没做。`SHEET_THICK` 0.030 / 0.032 试过：深度再降 10–15%，但中位半径掉到 5.2–5.5 mm、离子宫只剩 1–3 mm。
   - **经典小肠**：`si_classic.bin` / `gut_route_si_classic.json` 起点 6 cm 内（按 CUSTOM0 along）平滑跟随胃的变换，其余不动；幽门 → 经典首节点 7.5 mm（之前 7.8 mm），经典小肠（3 cm 以外）离胃 8.4 mm。
   - **净距**（顶点采样）：小肠—子宫附件 ≥ 6.9 mm（右输卵管）、—子宫 13.3 mm；小肠—前腹壁 19 mm、侧壁 44 mm；十二指肠—大肠 5.0 mm、—胃 5.6 mm；十二指肠过中线处 z ≥ 0.045；胃—侧壁 27.6、前 22.8、后 44.2 mm；回盲部尾巴到其它肠袢 1.9 mm。肝 / 胰 / 脾 / 肾没有模型，无法算。
   - **测试**：新增 `v0475_real_gut_layout_check`（胃位置、十二指肠 C 形、薄片深度、经典起点跟随）；`v0466` 上部半宽上限 0.055 → 0.057（薄片两侧略铺开，0.0554）。内窥镜路线不用改：`EndoscopePath` 运行时从 GutRoute 读节点、按段名识别幽门 / 回盲瓣关口。

14. **消化道腔内黏膜 + 黏液膜**（t128u 小肠 → t144u 全消化道；`shaders/gut_mucosa.gdshaderinc` + `organ.gdshader` 里一个分支 + `scripts/organs/gut_mucosa_params.gd` + 贴图 `assets/organs/mucosa_micro.png`）：
   - **渲染在哪**：腔内壁就是 `organ.gdshader` 里「腔内一侧」——小肠 / 大肠 = **背面**（外表面是正面，v0468 断言绕序；`cull_disabled` 下引擎对背面翻转 NORMAL → 朝腔内），胃 / 食管 = 双层壁的**内层**（`UV.x ≥ 50`，是正面）。分支条件 `mucosa_on > 0.5 && is_gut && (mucosa_mode > 0.5 ? UV.x > 50.0 : !FRONT_FACING)`；子宫 / 膀胱 / 输卵管 / 卵巢 / 阴道 `mucosa_on` 保持 0，外表面照旧。不是 `scope_wall`（那是子宫外膜壁厚 uniform）。**没有改 `endoscope_*`、`scope_*` 着色器和 `organ_vertex.gdshaderinc`**，管壁撑开（`scope_tube` / `scope_sph`）不受影响（只改片元，不动顶点）。
   - **★ 着色器预算（必读，0.4.70 真机脏器整体消失的教训）**：
     - 事故：0.4.70 的 `organ.gdshader` 因小肠黏膜（t128u，+约 130 行）变大，真机 Mobile Vulkan 在**场景里第一次出现 `SpotLight3D`**（内窥镜探头灯）时要现编一份「带聚光灯分支」的新特化管线，驱动编不过 → 脏器不画（皮肤不被聚光灯照 → 管线没变 → 看起来「皮肤不透明、里面空空」）。用户在真机确认就是这个原因（0.4.71 起探头灯在手机上改成 `OmniLight3D`，见 §11.11）。本机（GL / lavapipe）**复现不了**编译失败，所以只能靠预算纪律，不能靠「本机能编」。
     - 台账（`organ.gdshader` 展开全部 include 后的语句数，`;` 计数，`v0480` 会算）：0.4.69（真机正常）**1215** → 0.4.70（真机坏）**1315** → t144u 之后 **1302**。增长几乎全是黏膜（+约 85）。**再往上加就是在赌**：天花板钉成 1315（`v0480` 的 `MAX_STMTS`），想加东西先删别的，或改成贴图 / uniform。黏膜 include 本身 ≤ 75 条语句、超越函数 ≤ 6（现在 71 / 5）、不许有循环 / `pow` / `log` / `exp` / `varying` / `render_mode` / `light()` / `vertex()`（v0480）。
     - t144u 为什么能「效果更好但更小」：①微细节（绒毛 / 小凹 / 黏液斑）全部搬进一张 128×128 平铺贴图（一次采样 3 通道 + 一次采样 alpha），取代原来每像素的哈希 / 六角格圆丘数学（哈希调用 9 → 2、`fwidth` 渐隐删掉——mipmap 自带远处渐隐）；②皱襞环的弯曲 / 缺口改用贴图遮罩（不再 `sin` + 哈希）；③不用 `log`（相位用 x / (p0 + 0.5·s·x) 近似，误差 2%）；④全消化道共用同一段代码，器官之间只差 uniform（`gut_mucosa_params.gd`），**不要给某个器官在着色器里加分支**。
     - 没有新灯型、没有新 `render_mode`（`organ.gdshader` 仍是一行）、没有新 varying（只有 `v_alg`）、没有改 FP16 防护：`light()` 仍是 `organ.gdshader` 自带的全精度带保护版（`h2 > 1e-6`），黏膜里法线扰动有 `n2 / dot > 0.15 / det / lu / lv` 保护、斜率 clamp。
     - **仍有的风险**：①语句数 1302 仍比 0.4.69 的 1215 多约 87，聚光灯那份特化管线没人在真机上验证过——**不要在手机上引入任何新的 `SpotLight3D`**（t144u 复查：窥器 CanalLight 已在 0.4.22 取消，全项目唯一的聚光灯是桌面探头灯，手机上它是 Omni；见第 5 节「手机上不许出现 SpotLight3D」和 `v0482`）；②真要彻底解决，选项是把 organ.gdshader 拆成「非消化道（不含黏膜）」和「消化道」两份着色器（要同步改 `cross_section_view._is_organ_src`、`organ_rig` 里按文件名判断的几处），这次没做。
   - **皱襞**：环形（小肠 Kerckring / 大肠袋）跨 x（沿管 mm = `along × mucosa_len`，`along` = CUSTOM0.x，顶点里写进 `v_alg`）；纵向（胃 / 食管）跨 u（绕圈）。小肠间距 5 → 8 mm、高 1.25 → 0.2 mm、出现比例 1.0 → 0.5（空肠高而密、回肠低而疏，回盲瓣前渐消）；大肠间距 24 mm、高 2.0 → 0.6 mm（直肠端渐低）；胃 12 道纵皱襞、高 2.6 → 0.5 mm（胃底 / 胃体高、胃窦低）；食管 8 道纵褶、高 0.9 mm。每道皱襞高度随机 ±、环弯曲 / 局部缺口来自贴图遮罩。纵向皱襞要求 `mucosa_circ / fold_period.x` 是整数（缝处编号回绕）。
   - **微细节**（`mucosa_micro`，贴图 R/G = 斜率、B = 高度）：真实小肠 0.7 = 绒毛（凸、尖亮根暗）；大肠 −0.35、胃 −0.5 = 凹坑（结肠隐窝 / 胃小凹）；食管 0.2；**经典小肠 0**（它的 UV 是贴图图集，没有绕圈坐标，只出皱襞）。`mucosa_circ` 必须是 `mucosa_tile` 的整数倍且是 4 的倍数（贴图平铺 + 遮罩第二次采样（×0.25）都不接缝）。重生成贴图：`python3 tools/gen_mucosa_tex.py`（确定性），再 `godot --headless --import` 并提交 `.png` + `.png.import`（mipmap 开、`fix_alpha_border` 关——alpha 是数据）。
   - **黏液膜 / 湿润**（`mucosa_film` / `mucosa_wet`）：贴图遮罩 + 积在沟里 → 膜量；膜处法线更平滑（盖住微细节 75%）、粗糙度降到 0.13、镜面更强、略亮略透（`c*1.06+0.025`）、少量自发光，高光是湿亮的一小团；干处粗糙度 0.26–0.40。次表面透光感 = 掠射角暖粉边缘光（`vec3(1, .62, .55)`）。**没有用新的光照输出**（不碰清漆 / 次表面，Mobile 会编译失败）。颜色：小肠粉橙 (0.90, 0.52, 0.45)，大肠偏黄褐 (0.87, 0.56, 0.49)，胃深红粉 (0.84, 0.44, 0.40)、膜最厚 0.85，食管苍白偏粉 (0.88, 0.62, 0.60)。
   - **参数入口**：`gut_mucosa_params.gd`（`params(kind, classic)` / `apply(mat, kind, classic)`）；`organ_rig._apply_si_mucosa()`（建网格时和 `set_si_mode` 里调用，写小肠，真实 `mucosa_len` 1862 / 经典 1720）；建网格时大肠 / 胃 / 食管各写一次。要调外观改这个表（或 `gut_mucosa.gdshaderinc` 顶部默认值）。真实小肠网格 UV.y × 40.08 mm ≈ 路线长度；大肠 704 mm、胃 175 mm、食管 345 mm 是「路线长度 ÷ along 跨度」。
   - **没做 / 限制**：不用顶点位移 / 视差（外表面共用顶点，会连带改外观）；食管只有一层内层的纵褶，没有咽 / 口腔；直肠没有单独的 Houston 瓣（只是大肠袋渐低）；只在腔内（背面 / 内层）可见——透视 / 内脏模式看外表面不变；**未真机验证**（颜色 / 皱襞强度 / 高光大小都可能要调，`fold_strength`、`mucosa_micro`、`mucosa_film`）。
   - **测试**：`v0477_si_mucosa_check`（着色器引入关系 / 分支条件 / uniform / 默认参数 / 各器官材质 mucosa_on、经典 ↔ 真实切换、UV 与路线长度）；`v0480_mucosa_budget_check`（预算天花板、防护、参数表一致、贴图无缝、启动无 SpotLight3D）；`v0481_mucosa_render_check`（只在有画面时：真实网格 + 腔内相机 + 小全向灯，开 / 关像素统计——有限、无黑洞、方差增大、粉橙、不变暗；`xvfb-run -a godot --path . --rendering-driver opengl3 -s …`，`V0481_SPOT=1` 换聚光灯，Vulkan Mobile 用 §11.10 的 lavapipe 做法）。着色器编译错误只出现在 stderr 的 `SHADER ERROR`，测试本身抓不到，GL / lavapipe 跑完请 grep 一下。t144u 实测：GL 兼容、Vulkan Mobile（lavapipe，omni 灯 + `V0481_SPOT=1` 聚光灯各跑一遍）都无 `SHADER ERROR`、像素有限无黑洞——但 lavapipe 编得过不代表真机驱动编得过（0.4.70 就是本机编得过、真机编不过）。

15. **肠蠕动幅度（t170u）**：`organ_vertex.gdshaderinc` 的 pulse() 返回 shape * (0.22 + amp * 0.62)（原 0.16 + amp * 0.42，默认 gut_amp 0.3 时约 ×1.4）。HUD 滑条 / PERI_DEFAULTS 不变；路线显示走同一函数。

16. **透视四态**：`GameRoot.cycle_xray_mode`（X 键与手机按钮共用）：透视 + 显示路线 → 不透视 → 透视不显示路线 → 内脏模式（只显示内脏）→ 回到第一个。按钮文字「透视+路径」「透视关」「透视」「内脏」。设置里「透视显示肠道路线」开关与之同步。手术 X 光保持 0.4.19 行为。

0.4.94（t197u）：新放置的分身默认关闭透视且透视独立——`OrganRig.xray_independent`（`spawn_clone` 置 true 并关透视），`copy_xray_from` 跳过独立身体；`GameRoot.xray_targets()` 限定全局透视操作范围（控制独立分身时只改它自己，控制主角时跳过独立分身）。附身时脏器随身体交换，独立性跟着身体。测试 `v0541_clone_xray_default_off_check`。


## 8. 已知老失败测试（不是新引入的回归）

对比基线时，下列失败与历史完全一致，**不要当成自己引入的**：
- `v0403`：1 条；`v0405`：1 条（xvfb 下再多 1 条时序问题）；`v0411`：4 条；`v0413`：1 条；`v0414`：2 条。
- `validate_headless`：「camera panel」（点摄像机按钮开面板）失败。
- 判断是不是回归：在干净的基线 worktree（`git worktree add .../base <上一个版本提交>`）上同样跑一遍，对比失败清单。
- 修老失败不是当前任务；若顺手修了，要在提交里说明。
- v0469_three_si_pulls_check：手机长按路径 9 条（touch: …，0 根肠袢）——在未改动的 1e294d7 上同样 9 条，电脑路径全过（2026-12-11 实测）。
- v0476_endoscope_mobile_ui_check：2 条「buttons stacked on the right edge」（2400×1080 / 2340×1080），0.4.74 上同样。0.4.106 右边缘对齐修复后该测试为 0 条。
- v0510_endoscope_window_touch_check：约 10 条触摸 / 双击相关（见 11.16，结果混合未查清）。
- 0.4.88 基线（7f71a25，2026-12-12 实测）：v0452 1 条（ball-out 帧耗时）；v0438 4 条（深插子宫抬升）；v0418_uterus_check 2 条（阴道过渡长度）；v0420_prolapse_check 5–6 条（简化网格 / 朝向 / 悬垂 / PiP，耗时项随负载浮动）；v0423_prolapse_color_thigh_check 11 条（色调 / 大腿间隙）。0.4.90 与之一致。
- ⚠ **`v0426_possess_independence_check` 失败 1 条**：「entering it closes B's surgery but keeps the incision」——即用户报告的「子宫扯出 / 手术后再进阴道互动，剖开的腹壁又还原了」（t106u）。原因：外阴软体每帧重写 Dress 网格，把手术换上的「去掉腹部的网格」盖回完整腹壁。旧检出备份里有未提交的修法（手术改为让 `vulva_flaps` 做 `set_body_index_filter` 过滤三角，而不换网格；`restore_body` 清除过滤；`is_body_pristine` 同步），但该补丁所在的备份路径已不存在。0.4.94 时仍剩这 1 条（README）。

## 9. 长任务工作方式

- 执行者大约 **50 分钟会被中断**。长任务要：
  1. 在 `/workspace/notes/gbNN_progress.md` 写进度笔记（做到哪、试过什么失败、下一步、测试结果、提交哈希）；
  2. 每个可用阶段做 **WIP 提交**（`WIP 0.4.NN: ...`），发布前合并成一个版本提交；
  3. 实验脚本放 `/workspace/notes/wip/`，别散在仓库里。
- **接手时先**：`git status`、`git log --oneline -10`、读 `/workspace/notes/` 里最新的 `gb*_progress.md`、`git worktree list`（别删别人的 worktree）、`ps` 看有没有残留进程占 CPU 或互相覆盖日志。
- 工作区里别人（或上一个执行者）的未提交改动**不要动**；需要并行就开新 worktree。
- 诊断脚本（`zdiag_*.gd`）只用于调试，用完删掉，不要提交。

## 10. 待办与可能的后续

- **面部反应**。0.4.118 已做 P0-1、2、3、4、7，见 §11.52。0.4.119 已做 P0-5、P0-6、P1-1 和 P1-8 动态部分，见 §11.53。0.4.120 已做 P1-6、P1-7 和 P1-8 光泽材质，见 §11.54。0.4.121 已做 P1-2 至 P1-5，见 §11.55。0.4.122 已完成第五批 26 段动作审计与精修，见 §11.56。0.4.123 已修复六处头颈偶发抖动，见 §11.57。仍需复核跑跳与舞蹈贴身穿插。待真机复核室内外效果、坡面鞋底与快速上下床车。

- **内窥镜**：肛门 / 口腔插入全程路线、关口突破、张嘴、弯曲部、阴道插入（宫颈 / 宫腔 / 输卵管 / 卵巢，t124u）已做，见第 11 节；待办：真实模型、括约肌单独收缩形变、「冲撞」等交互。
- **透视窗口只显示胃的下部**：透视窗 y 上限 0.15（试过 0.20，乳房下半变透明，已撤回）；要看到整个胃需要另想办法。
- **胃小弯（角切迹）有棱面**：从极近处看内壁有少量折面。
- 请用户真机确认：室内层纹是否消失（0.4.54）、内脏黑斑是否消失（0.4.65）、小肠两侧是否收成弧（0.4.66）。
- 已知残余：床上 24 mm 球 20° / 40° 前倾、深约 5 cm 处阴道壁可能露出球边（0.4.50）。

## 11. 内窥镜（t117u 第一版；t121u 全程路线 / 关口 / 口腔插入 / 张嘴；t123u 弯曲部；t124u 阴道插入 + 生殖道路线。模型仍是占位）

### 11.1 用法
- HUD「透视」左边常驻「内窥镜」（t147u：任何状态都显示，见 11.13；原来在「阴道互动」右侧、只在检查床 / 观察站立时显示）→ 选插入位置：**肛门**、**口腔**、**阴道**（t124u，见 11.7）可用；阴道在子宫脱垂 / 子宫摘除（隐藏）时禁用并显示原因（「阴道（子宫脱垂中）」/「阴道（子宫已摘除）」，每次打开选择框刷新）。探头从入口外 5 cm 开始。
- **全程路线（t121u）**：肛门 → 直肠 → 乙状 / 降 / 横 / 升结肠 → 盲肠 → **回盲瓣（关口）** → 回肠 → 空肠 → 十二指肠 → **幽门（关口）** → 胃 → 食管 → **喉部（关口）** → 咽喉 → 口腔 → 从嘴里穿出最多 15 cm。口腔插入是同一条路线反过来，最后从肛门穿出 15 cm（肛门被从里往外撑开）。路径长约 3.44 m（GutRoute 全长 3.27 m + 体外两段）。小肠用当前生效的布局（真实 / 经典，`organs.gut_route()`）；会话中切换小肠布局会换掉路线对象 → 内窥镜自动退出。
- 前进 / 后退：电脑滚轮（上 = 前进，1.5 cm / 格）；手机右侧「前进 / 后退」大按钮按住：**恒速、不随按住时间加速**（t144u），消化道 5 cm/s、阴道 2.5 cm/s，越深越慢（`depth_speed_k()`：入口 1.0 → 路线末端 0.6）。深度追目标最大 0.12 m/s × 同一系数，路径两端截止。
- **关口**：推到关口前 6 mm 停住，继续推（滚轮 / 按住）的量变成**蓄力**（往深处约 12 cm 推量 ≈ 滚轮 8 格 / 按住约 1.4 秒；往回退阻力 ×0.45），蓄力时尖端最多再蹭 6 mm、挤压球与体表鼓包变大，探头小窗出现收紧的圆环 + 「蓄力 · 幽门」条；不推时蓄力每秒衰减 0.25、尖端慢慢退回。蓄满 → **突破**：以 1.2 m/s 冲过关口 2.5 cm、关口处挤压球瞬间放大 60%（0.35 s 回落）、探头画面抖动 0.3 s、小窗中央闪「突破 幽门」、手机 `Input.vibrate_handheld(60)`。两个方向、两个插入位置规则一致。
- **张嘴**：插入管占着口腔时（肛门插入：尖端进入口腔段；口腔插入：尖端到唇前 2 cm 内）角色张嘴，离开后合上。
- 「切换·控制」（Tab / 手机模式键 → `player.toggle_play_mode`）在内窥镜里改为切换 `view_control`（不进第一人称）；开着时左键拖 / 单指划屏转探头（相对切线 yaw ±70°、pitch ±60°），**插入管最后 8.5 cm 会真的弯过去**（t123u 弯曲部）。小窗旁「探头视角」按钮同一开关。
- 退出：再按入口按钮（此时显示「退出内窥镜」，常驻在「透视」左边）。**t147u：镜子在体内时退出只是「保持」，要「取出内窥镜」才关机，见 11.13**。附身切换前会彻底关机（`force_off`）。内窥镜进行中 `GameRoot.can_toggle_surgery / can_toggle_vagina / can_enter_body_mode_from_observe / toggle_*` 都返回 false。

### 11.2 架构 / 文件
| 文件 | 作用 |
|---|---|
| `scripts/interact/endoscope_mode.gd` | 会话控制器（`player.get_endoscope()`，`player.endoscope_active()`）：enter / exit、depth（静止弧长）/ hold（加速）/ wheel / advance / set_depth_now（瞬移，清关口状态）、关口 `_update_gates` / `_breakthrough`、弯曲 `_compute_bend` / `tube_position_at`、view_control 与 yaw/pitch、每帧 `_update`：尖端 / 摄像机（抖动）/ 插入管 / 显示器 / 形变 / 张嘴 / 环绕锚点；`location_text()`；占位模型与 SubViewport 都在 `_ensure_rig()` 里 |
| `scripts/interact/endoscope_path.gd` | 路径：[体外起点, 入口, GutRoute 节点子集（间距 ≥ 8 mm，段交界两侧必留）…, 出口, 出口外 15 cm]，s = 静止弧长；每帧只蒙皮子集一次（`GutRoute.skin_indices`，约 400 点）；`gates`（关口 s，`GATE_DEFS` 按段交界识别，经典小肠里幽门后直接是 jejunum 也认）、`kind_range`（各肠管在路径上的 s 范围 + 两端 along）、`seg_range`；`position_at / tangent_at / segment_at / along_at / lumen_radius_at / route_arc_at / kind_at / is_outside / has_exit` |
| `scripts/interact/endoscope_sites.gd` | 插入位置表 `SITES` + `build_path(id, organs)`：anus = 全部节点倒序 + 嘴出口；mouth = 正序 + 肛门出口。嘴的点 = 口腔第 0 个节点（蒙皮）沿 0→4 节点反方向外移 `LIP_OUT` 1.4 cm |
| `scripts/props/endoscope_monitor.gd` | t147u「内窥镜显示器」：载具菜单可放置道具（`kind_of` = `endo_monitor`），屏幕 unshaded、直接贴探头 SubViewport 纹理，关机黑屏；`interact()`（t149u）；`is_watched()` 给画面更新策略用。见 11.13 |
| `scripts/ui/endoscope_ui.gd` | HUD：入口按钮、选择框、探头小窗（`TextureRect` 显示 `SubViewport` 纹理，叠加位置 / 深度文字、关口圆环 + 蓄力条 `GateOverlay`、突破闪字 `flash_label`）、手机前进 / 后退、探头视角按钮；控件挂在 HUD 根下 |
| `shaders/endoscope_tube.gdshader` | 插入管：静态圆管网格（256 点 × 2 圈 × 8 边），中心线 `pts[256]`（世界坐标）每帧写入，Catmull-Rom；脚本 `NPTS` 必须同步。路径段 232 点：尖端最后 BEND_LEN + 2 cm 加密 28 点（弯曲部平滑），其余均匀（3.4 m 时约 1.5 cm 一点）；剩下 24 点给体外自由尾段（t148u 无线，`tail_end()` / `tail_anchor`，见 11.13） |
| `shaders/organ_vertex.gdshaderinc` | `scope_tube`（每种肠管材质各自一份：x = 尖端 along，y = d along / d 米（朝入口为正），z = 撑开半径，w = 开）→ `scope_tube_push` 按 CUSTOM0 径向撑开已插入段；整段已穿过的肠管 x = ±1000（整段撑开）；`scope_sph`/`scope_sph_d` → `scope_sphere_offset` 推开尖端附近的肠壁 / 肠袢 |
| `shaders/organ_common.gdshaderinc` | `anus_target_radius`：`anus_p.y < 0` = 杆在球的**体内一侧**（口腔插入的探头从肛门穿出），否则同原来（杆在体外一侧） |
| `shaders/skin_common.gdshaderinc` | `scope_skin` / `scope_skin_n` → `scope_skin_offset`：体表鼓包 |
| `scripts/organs/organ_rig.gd` | `set_scope_state(dict)`（`tubes = {kind: Vector4}` 按 `organ_kind` 写材质；旧键 colon_along / along_per_m 仍可用）/ `clear_scope_state()` / `scope_state_uniforms()`（[大肠 tube, sph, sph_d]）/ `scope_tube_uniforms()`（各肠管）；`set_anus_insert(..., shaft_inward)` + `anus_shaft_inward`；`_set_scope_skin`；`set_gut_route_suppressed` |
| `scripts/organs/gut_route.gd` | `skin_indices(idx)`；路线显示拷 uniform 时**跳过 `scope_*`** |
| `scripts/player_controller.gd` | 创建 `EndoscopeMode`；滚轮、`toggle_play_mode`、拖动三处挂钩 |

- 撑开：肛门插入 = `set_anus_insert(尖端深度 - TIP_R, TIP_R, 管半径 + 壁厚, mix)`；口腔插入在尖端离肛门口 < 10 cm 时 `set_anus_insert(离肛门口体内深度 + TIP_R, ..., shaft_inward = true)`。值不变时 `set_scope_state` 不重写 uniform。
- 层：插入管 / 先端部在 `1 << 11`，探头摄像机 `cull_mask` 去掉它和断面层（13/15/16）；探头灯 `light_cull_mask = ORGAN_LIGHT_LAYER`（1<<19），只照脏器。
- 耗时（headless，3.4 m 全程）：内窥镜每帧 ≈ 0.75 ms（`last_step_usec`，大头是蒙皮约 400 个路线节点），整帧 ≈ 7.3 ms；真机多一个 320×240 的 3D 视口渲染。要更省：调大 `EndoscopePath.NODE_STEP`。

### 11.3 关键常量（`endoscope_mode.gd` 顶部，都有注释）
| 常量 | 值 | 说明 |
|---|---|---|
| `SPOT_ENERGY` / `SPOT_DECAY` / `SPOT_ANGLE` / `SPOT_ANGLE_ATTEN` | 0.8 / 0.4 / 75° / 0.6 | 同轴探头灯（t132u：距离衰减 decay 1.2 → 0.4，贴壁 5 mm 时不再是一团白；`light_specular` 0.1）。有效亮度 ≈ energy × d^-decay：5 mm ≈ 6.6、3 cm ≈ 3.2、8 cm ≈ 2.2 |
| GUT_SWELL_K / GUT_SHAFT_CLEAR | 1.4 / 8.5 mm | t170u：肠道膨胀加强——消化道尖端挤压球 = max(管腔 × 1.4, HEAD_CLEAR)（原 ×1.12），各肠管 scope_tube.z 撑开半径 8.5 mm（原 SHAFT_CLEAR 7） |
| TUBE_LINE_R / TUBE_SWELL_K | 9.5 mm / 1.6 | t170u：输卵管段插入管折线撑开半径（原 7 mm，折线弦切到细弯管壁 → 穿模）、输卵管里尖端球系数 |
| `TUBE_R` / `TIP_R` | 3.9 / 4.5 mm | 插入管 / 先端部**视觉**半径（t132u 细 30%）；先端面贴片按 `TIP_R / TIP_R_REF(6.5 mm)` 缩放 |
| `SHAFT_CLEAR` / `HEAD_CLEAR` / `CERV_LINE_R` | 7 / 9 / 5.2 mm | 撑开半径，**固定、与 TUBE_R 解耦**：插入管处管壁 / 先端部处（入口扩张、尖端球下限）/ 宫颈管段折线。v0478 守净空 |
| `HOLD_SPEED` / `HOLD_SPEED_VAG` / `DEPTH_SLOW_K` / `MOVE_SPEED` | 0.05 / 0.025 / 0.6 / 0.12 | t144u：按住恒速 = 起步 × `depth_speed_k()`（入口 1 → 末端 0.6，按路线长度比例）；不再按住加速 |
| `CAV_MAX` / `TENT_MAX` | 0.05 / 0.005 | t144u：宫腔里尖端深度 ≤ 壁距 − HEAD_CLEAR + TENT_MAX（宫腔膜最多被顶出 5 mm；以前 ≤ 壁距 + 15 mm、球前缘再 + 9 mm → 顶出 24 mm > 子宫壁厚，外膜被顶穿） |
| `GATE_STOP` / `GATE_PUSH` / `GATE_BACK_K` / `GATE_CREEP` / `GATE_DECAY` | 6 mm / 12 cm / 0.45 / 6 mm / 0.25 /s | 关口阻力与蓄力 |
| `GATE_LURCH` / `BURST_SPEED` / `POP_TIME` / `POP_GAIN` / `STRAIN_GAIN` / `SHAKE_*` / `FLASH_TIME` | 2.5 cm / 1.2 m/s / 0.35 s / +60% / +60% / 0.3 s, 1.2 mm / 1.3 s | 突破效果 |
| `BEND_LEN` / `BEND_PUSH` | 8.5 cm / 0.35 | 弯曲部长度；弯满时挤压球再加 管腔半径 × 0.35 |
| `MOUTH_DOWN` / `MOUTH_UP` / `MOUTH_SPEED` | 13 mm / 3 mm / 2.5 /s | 张嘴 |
| `OrganRig.SCOPE_SKIN_H` / `SCOPE_SKIN_R` / `SCOPE_SKIN_FADE` | 18 mm / 52 mm / 3.5–8.5 cm（t170u 加强，原 12 / 45） | 体表鼓包（固定，不随管径缩放；阴道路线 skin_k 最多 1.6） |
| `OrganRig.SCOPE_SKIN_XMAX` / `SCOPE_SKIN_FRONT_N` | 0.8 / (0.4, 0.8) | t132u：鼓包只在腹部正面——尖端沿 +z 投到前腹壁（x 限 ±0.8 半宽），强度 × (1 − smoothstep(0.4, 0.8, \|x\|/半宽))，侧腹 / 胯部不鼓 |

### 11.4 关口 / 弯曲 / 张嘴 / 体表鼓包的实现要点
- **关口**（`_update_gates`）：每帧找「当前深度 → 目标深度」之间第一个关口（`_blocking_gate`）；挡住时目标被压回 `关口 s - 方向 × (GATE_STOP - 蓄力 × GATE_CREEP)`，多出的推量 / `GATE_PUSH`（往回 × `GATE_BACK_K`）加进 `gate_charge`。满 1 → `_breakthrough`：`bursting` 期间用 `BURST_SPEED`、不再判关口；`pop_t` / `shake_t` / `flash_t` 倒计时，UI 读 `gate_charge`、`gate_label()`、`flash_text`、`flash_alpha()`。信号 `gate_breakthrough(label)`。`set_depth_now` 是瞬移，会清关口状态。
- **弯曲部**（t123u，`_compute_bend`）：视线 = 尖端切线转 yaw / pitch；转角 θ、转轴 = 切线 × 视线。弯曲段起点 B = path(depth - BEND_LEN)、起始切线 T_b，末端切线 = T_b 绕同一轴转 θ；等曲率圆弧 − 直线 = 偏移 `delta(u)`（13 个采样），`tube_position_at(s)` = 路径位置 + 偏移。尖端（`tip_world()`）/ 先端部 / 摄像机 / 灯 / 挤压球中心 / 体表鼓包都用弯曲后的尖端；`tip_world_straight()` 是不弯的。挤压球半径 += 管腔半径 × `BEND_PUSH` × 弯曲比例（θ / 70°），所以弯得越多、那一侧肠壁撑得越开（球边缘 `smooth_push` 平滑衰减）。插入管体内段（路径上）不受弯曲影响。
- **张嘴**（`_update_mouth` / `_apply_mouth`）：**角色骨架没有下颌骨，也没有任何 blendshape**。用面部唇骨（`C_Head_a` 的子骨骼，没有任何脚本 / 动画在写）：下唇 / 下巴 16 根（`MOUTH_LOWER`：C_Chin、*_Dlip*、*_Dlipin*、*_Dlipout*）pose position 往头部「下」方向挪 13 mm，上唇 11 根（`MOUTH_UPPER`）往上 3 mm；方向 = `C_Neck_a → C_Head_a`，按父骨骼 rest 基换到父空间，米按骨架缩放换算。只在张嘴时写，合上后写回 rest。**t145u**：口腔内部网格 `PC0002_01_Mouth_0`（牙齿 + 舌头）100% 蒙在 `C_Dteeth` / `C_Uteeth` / `C_Tongroot` / `C_Tongtip`（都是 `C_FaceBase_a` 子骨骼）上，最初只动唇骨导致牙齿舌头不跟着动（用户反馈「口腔和牙齿没有跟着一起动」）。现在这四根骨骼同样平移：`MOUTH_LOWER_INNER`（下牙 ×1.0、舌尖 ×0.8、舌根 ×0.4，往下 13 mm × 系数）、`MOUTH_UPPER_INNER`（上牙 ×1.0，往上 3 mm）。仍是平移近似，不是下颌转动。**新增嘴部骨骼蒙皮的网格时，记得查它蒙在哪些骨骼上（`Skin.get_bind_name`），别只动唇骨。** v0490 检查。
- **口腔插入从肛门穿出**：见 11.2 撑开；`OrganRig.anus_instant_radius()` 同样认 `anus_shaft_inward`（回缩弹簧照旧）。
- **体表鼓包**（`_set_scope_skin`）：只投到躯干截面椭圆的**前半**（`SCOPE_SKIN_FRONT`，腹壁一侧），距离按尖端到体表点的直线距离淡出。直肠 / 乙状结肠（贴骶骨、离前腹壁 > 8.5 cm）不再在屁股 / 背上鼓；蓄力时 `skin_k` 最多 ×1.5、突破瞬间再 ×1.4。食管在胸椎前、离前胸壁远，基本不鼓。

### 11.5 加新的插入位置
1. `endoscope_sites.gd` 的 `SITES` 加一项；在 `build_path()` 里加分支：`EndoscopePath.build(site, route, 节点下标表, 入口静止点, 入口世界点函数, 入口轴函数[, 出口静止点, 出口函数, 出口轴函数])`。route 只要有 `P / A / R / S / K / SEG / ok` 和 `skin_indices(idx)`（GutRoute 或 ReproRoute 都行）。不能用时让 `block_reason(id, organs)` 返回原因。
2. 关口：在 `EndoscopePath.GATE_DEFS` 按段交界加 `{id, label, a: [前段], b: [后段]}`；`"at": "b"` = 关口放在后段第一个节点上（默认在两个节点中点）。
3. `endoscope_mode._push_deform()` 按 site 选择撑开方式；`_frame_camera()` 按 site 取入口取景；`location_text()` 按 site 出文字；`_session_ok()` 按 site 判断路线 / 状态是否还有效。
4. 测试照 `v0473` 的 `_site_checks` / `v0474` 的 `_scope_checks` 写。

### 11.7 阴道插入 + 生殖道路线（t124u）
**路线数据**：`tools/gen_repro_route.gd`（`godot --headless --path . -s res://tools/gen_repro_route.gd`）从 `organs_mesh.bin` 的阴道 / 子宫 / 宫腔 / 输卵管 / 卵巢网格生成 `assets/organs/repro_route.json`：
- `main` 19 节点 0.123 m：阴道外口 → 阴道 8 个分箱质心 → 宫颈外口（os）→ 宫颈管直线插值 2 点 → 宫腔沿 os→宫底分箱质心（t ≥ 0.28 才开始，避免折返）。
- `tube_l` / `tube_r` 各 21 节点约 0.10 m：输卵管口（宫腔里离宫角最近的顶点，seg `ostium`）→ 宫角 → 输卵管网格测地中心线（峡部 < 0.33、壶腹部 < 0.8、其余伞部）→ 末节点 `ovary`（卵巢最近点向伞端 25%）。左 = 绑定 +x = 角色左侧。`ovary_l / ovary_r` = 卵巢质心。
- 每个节点带最近顶点的骨骼 b / w 和所属网格名。

`scripts/organs/repro_route.gd`（`organs.repro_route()`）：
- 三条路线拼成一个数组（P / R / S / K / SEG，段名 `vagina / cervix / cavity / tube_l_ostium / tube_l_isthmus / _ampulla / _fimbria / _ovary` …），`indices(route)`、`ovary_idx`。
- `posed_points()` 每帧缓存一次：按各自网格的蒙皮 + 实例变换（子宫刚体顶起 `set_fundus_lift` / 推宫底会跟着走）；阴道节点再加 `fundus_lift_offset_at` 和脱垂偏移。约 0.13–0.2 ms。
- 显示：`build_display` 建 3 根 `ReproRoute_<route>` 管（`shaders/repro_route.gdshader`，unshaded、不测深度、32 点 Catmull-Rom、按 `pts.w` 分色：阴道 / 宫颈 / 宫腔 / 左管 / 右管 / 卵巢段）+ Label3D「阴道 / 宫颈 / 子宫腔 / 左输卵管 / 右输卵管 / 左卵巢 / 右卵巢」。显示条件同消化道路线（透视 + 路径，`gut_route_should_show()`，所以内窥镜中隐藏），子宫隐藏时不显示。`OrganRig._tick_repro_route()` 在 `_tick_gut_route()` 开头调用。

**插入流程**（`endoscope_mode.gd`，`site == "vagina"`）：
- `endoscope_sites.build_vagina_path(organs, side)`：节点 = main 的阴道 / 宫颈节点 + 第一个宫腔节点（宫颈内口，路径终点 B）；side = "l"/"r" 再接上该侧输卵管。进入时 `_canal_path`（无输卵管）+ `_tube_paths["l"/"r"]` 都建好，三条路径在 B 之前的弧长完全一致，所以切换路径时 depth 原样沿用。
- 阴道段：同金属球——`set_canal_dilate(外口, 轴, 尖端 - TIP_R, TIP_R + 1 mm, mix, 管半径 + 1 mm, 0, 阴道长度)`（尖端过了阴道就只剩管径）+ 外口 `SphereInserter` → `vulva.set_inserter`。
- **宫颈关口**：`GATE_DEFS` 里 vagina → cervix，标签「宫颈」，同一套蓄力 / 突破，往回阻力 ×0.45。
- **宫腔自由段**：`_canal_path` 的 `path_length()` = 路径长 + `CAV_MAX` 5 cm（t144u 由 7 cm 改）。depth > B 时尖端 = B + 视线 × (depth - B)，插入管 B → 尖端是二次贝塞尔。视角范围放大到 ±110° / ±85°（`CAV_YAW_MAX / CAV_PITCH_MAX`，退出宫腔时夹回 ±70° / ±60°）。
- **顶起宫壁**：`_wall_dist(B, aim)` = 宫腔网格（蒙皮 + 实例，每 24 个顶点取 1 个，每帧缓存）在视线 15° 锥内最近点的距离；深度上限 = 壁距 + `TENT_MAX` 12 mm（t124u 原始做法；t132u 改为尖端球顶壁，见 11.9；t144u 起深度 ≤ 壁距 − HEAD_CLEAR + TENT_MAX 5 mm，见 11.3），体表鼓包加量（`tent / TENT_MAX × 0.6`）。
- **输卵管自动靠齐**：宫腔里视线（不含吸附）与「B → 输卵管口（蒙皮后）」夹角 < `ALIGN_CONE` 23° 且正在推（滚轮 / 按住，`_push_t`）→ `align_k` 以 2.5/s 涨到 1，`_view_basis` 把视线 slerp 向输卵管口；不推 / 移开就衰减。对准时深度目标夹在「关口 s - GATE_STOP - 1 mm」（用输卵管路径上关口的**静止**弧长），`align_k > 0.9` 且到位 → 换成 `_tube_paths[side]`（`phase = "tube_l"/"tube_r"`，yaw / pitch 清零）。输卵管口关口（`GATE_DEFS` `tube_l / tube_r`，`at: b`）再蓄力突破「突破 左输卵管」。
- **输卵管 → 卵巢**：沿输卵管路线前进（管腔撑开靠刚体分支的插入管折线 + 尖端球）。路径终点后还能推 `OVARY_PUSH_MAX` 8 mm（沿末端切线），尖端球（半径 += 推入量 × 0.6）把卵巢顶凹 / 推开，位置文字「卵巢」。
- **退回**：输卵管路径上退到关口前（往回也要突破关口）→ 换回 `_canal_path` 宫腔自由段，`aim_at()` 把视角对着刚退出来的输卵管口；再退过 B 就回到宫颈 / 阴道（宫颈往回也是关口）。
- **生殖道形变（新着色器 uniform，只在刚体分支：uterus / uterus_cavity / tube / ovary）**：`scope_line[6]`（尖端往后每 1.2 cm 一点、w = 管半径 + 壁厚，`scope_line_offset` 胶囊推开）+ `scope_sph`（宫颈 / 输卵管 / 卵巢里的尖端球；宫腔里关掉，改用 `set_uterus_ball` 顶壁）+ `scope_wall`（uterus 外膜 = `uterus_shell_wall()`）。`set_scope_state` 新键：`rigid`、`line`、`rigid_sph`、`gut`（false = 肠管不吃尖端球）、`skin_fade`（阴道插入用 10–20 cm 淡出，`skin_k` 允许到 1.6——子宫 / 输卵管离前腹壁 12–16 cm）。
- 位置文字：体外 / 阴道 / 宫颈 / 子宫腔 / 左（右）输卵管 峡部 / 壶腹部 / 伞部 / 卵巢。`_frame_camera` 以阴道外口为锚点从前下方取景。
- **脱垂 / 摘除的处理（决定：禁用，不做适配）**：`block_reason("vagina")` = 子宫脱垂中（`has_prolapse()`，路线跟柔体脱垂模型对不上）/ 子宫已摘除（`uterus_in_body_visible()` 为 false：手术摘除或 kind 隐藏）/ 缺少生殖道路线。会话中出现这些情况 `_session_ok()` 为 false → 自动退出并复原。宫体刚体顶起（金属球推宫底）会跟随（路线按实例变换走），但内窥镜和金属球 / 阴道互动不会同时进行（内窥镜进行中阴道互动入口隐藏）。
- 退出：`clear_canal_dilate`、`clear_uterus_ball`、`vulva.set_inserter(null)`、`clear_scope_state`（含 scope_line）。
- 顺手修：`bursting` 以前只在 depth 与 `burst_target` 相差 < 0.1 mm 时结束，按住越过目标会一直挂着、后面的关口被跳过；现在按突破方向越过也结束（`_burst_dir`）。
- 测试：`v0474_endoscope_vagina_check`（路线 15 项 + 插入 45 项：选择框、入口撑开 / 外口、宫颈两个方向、宫腔自由转向、两个方向顶壁且跟随视线、体表鼓包、耗时 ≈ 1.3 ms / 帧、左右输卵管自动靠齐 + 突破 + 位置文字 + 到卵巢 + 顶卵巢 + 鼓包 + 退回宫腔 / 视角对着输卵管口、退出体外、退出复原、子宫隐藏 → 禁用 + 原因 + 中途退出）。

### 11.8 内窥镜手机 UI（t132u）
只改 `scripts/ui/endoscope_ui.gd`（另一个 worker 同时改形变 / 路线 / 着色器，别碰那些文件）。
- **探头画面 = 可拖拽悬浮窗**：`view_frame` 改为 `MOUSE_FILTER_STOP`，`gui_input → _on_view_gui_input`（鼠标左键 / ScreenTouch / ScreenDrag）。GUI 事件坐标是窗口本地坐标，用 `get_global_transform_with_canvas()` 换到画布坐标再算位移。整个窗口（标题角「⠿ 拖动」和画面本身）都能拖。
  - 始终夹在安全区内（`_safe_rect`，边距 6）。
  - 位置按「可用区域里的比例」存 `view_ratio`（-1 = 用默认）：退出再进入、换分辨率 / 旋转都保持相对位置；本次运行内有效，不写盘。
  - 默认：手机 = 用户图示左侧 `VIEW_MOBILE_RECT` x 4–46%、y 30–85%；电脑 = 原来的右上（326×246）。
  - 窗口被 `move_child(…, 0)` 放到 HudRoot 最底下：拖到其它 HUD 按钮上也不会挡住按钮。手机触控 `touch_controls._input` 会把落在 STOP 控件上的触摸标成 role "ui"，所以在窗口上拖不会转视角。
- **▲前进 / ▼后退**：右侧上下叠放，按屏幕比例：x 86–98%、前进 y 50–65%、后退 y 70–88%（`HOLD_X / HOLD_FWD_Y / HOLD_BACK_Y`），宽度夹 96–300、高度夹 60–240/260，再夹进安全区（边距 8）。旧版放在探头小窗下面，1024×465 时后退被裁掉（y 89–107%）。文字「▲\n前进」「▼\n后退」，字号随按钮高度。
- **左上「退出内窥镜 / 探头视角」**：进行中这两个按钮原来在顶栏那一行（和 设置 / 地图 重合）。现在 `_active_top_left()` 放到 设置 / 地图 / 载具、提示文字 `_status`、触屏「切换·控制」的下缘 + 8。手机上如果这一行和默认探头画面（左侧，从 30% 高开始）相交：先上移 4 px / 缩小高度（≥30）；还放不下（例如安全区把顶栏往下挤）就改放到探头画面右侧（x = 画面右缘 + 8），必要时再上移避开 ▲前进。
- 测试：`v0476_endoscope_mobile_ui_check`：1024×465 / 2400×1080 / 1600×720 / 2340×1080 手机 + 1280×720 电脑的布局矩形（都在屏幕内、默认探头画面在左、前进 / 后退完整可见且在右侧上下叠放、箭头、退出 / 探头视角不与顶栏 / 提示 / 切换·控制 / 探头画面 / 前进后退重合）、手指拖动位移、记住位置 + 重进保留、拖出屏幕夹住、换分辨率保持相对位置、安全区 (90,30,70,40)。

### 11.9 形变 / 穿模修复（t132u）
原则：**径向推开的中心必须在原腔内**——中心落在壁上 / 壁外会把表面劈成两半，三角形横跨管腔（用户看到的「穿模 / 撕裂」）。
- **肠道转向**（`_compute_bend`）：弯曲段长度按 `侧移 ≤ max(管腔半径, SHAFT_CLEAR) × BEND_OFF_K(0.45)` 限（阴道 / 宫颈段 `BEND_OFF_VAG` 1.5 mm），尖端和镜头留在腔内。挤压球中心往视线方向挪 `≤ min(r × BEND_VIEW_SHIFT × 弯曲比例, r − HEAD_CLEAR, 腔半径 × 0.25)`（视线那侧撑得更开、尖端背面仍 ≥ HEAD_CLEAR）。弯曲时加一条**肠管 scope_line**（`gut_line`，弯曲起点前 1.5 cm → 尖端）把偏离路线的那段管周围的肠壁推开（着色器肠管分支：tube_push → line → sphere）。
- **入口撑开**：肛门 `set_anus_insert(…, HEAD_CLEAR, SHAFT_CLEAR)`（原来头半径 6.5 mm < 插入管 → 看不出撑开）；阴道 `set_canal_dilate` 头半径 HEAD_CLEAR + 外口 SphereInserter 头 HEAD_CLEAR，同金属球。
- **阴道路线居中**：`EndoscopePath.post_fn` 把阴道段节点投到 `OrganRig.vagina_canal()` 的通道轴上（和金属球 / set_canal_dilate 同一根轴，入口 = 首段截面形心）；`tools/gen_repro_route.gd` 同样重算并重生成 `assets/organs/repro_route.json`（输卵管中心线按投影重新分箱 2 次；卵巢末端节点离卵巢表面一点）。
- **宫颈**：宫颈段不用尖端球（球会把外口唇压在球面上折叠），只用插入管折线，且折线在宫颈段半径 `CERV_LINE_R` 5.2 mm（宫颈壁薄，7 mm 会把子宫外表面一起压扁翻面）。v0478：宫颈 2 cm 内宫体 / 宫腔三角形 0 退化、翻面 ≤ 1%。
- **宫腔顶壁**：不再用 `set_uterus_ball`；宫腔里始终开着尖端球（scope_sph）：球心 = 宫腔基点 + 视线 × min(推入深度, 壁距 − HEAD_CLEAR − 2 mm)（留在原腔内），半径 = 伸到尖端前 HEAD_CLEAR。任何深度 / 视角尖端到球面 ≥ HEAD_CLEAR，前壁整体被顶成帐篷。`TENT_MAX` 15 mm。rigid 分支顺序：uterus_ball → 球 → 折线 ×2 → 球（折线在球外侧经过时会把顶点推回球心方向，宫角处尖端净空掉到 0.5 mm；再过一遍球补齐）。
- **宫角 / 输卵管口**：输卵管阶段尖端穿出宫腔膜（宫腔网格在宫角有窄角），以尖端为心的球会把宫腔膜劈开。宫腔膜材质改吃单独的球（`set_scope_state` 的 `cav_sph_c` / `cav_sph_r`）：球心 = 宫腔基点 + 朝尖端方向 × min(距离, 壁距 − HEAD_CLEAR − 2 mm)，半径包住尖端 + HEAD_CLEAR；尖端越过壁距 20 → 35 mm 淡出（突破后膜藏在宫壁里）。宫体 / 输卵管 / 卵巢仍用尖端球。
- **折线**：`SCOPE_LINE_N` 12（着色器 / organ_rig / endoscope_mode 三处一致）；阴道路线从宫颈外口前 1.5 cm 铺到尖端，点距按幂 1.6 向尖端加密（输卵管弯处弦不切壁）。`_scope_line_ab` 统一换 ab 空间并补 w = 0。
- **测试**：`scripts/tests/scope_clearance.gd`（CPU 复刻 scope_tube / line / sphere / uterus_ball / 阴道 deform_offset_world → 点到三角形距离、三角形退化 / 翻面）+ `v0478_endoscope_clearance_check`（肠道 3 深度 × 5 视角、阴道、宫颈、宫腔 5 视角 × 推到底、左右输卵管、两个入口撑开、阴道段路线在轴上、鼓包只在正面）。
- **已知限制**：①阴道里插入管点离阴道网格某些三角形 < 1 mm——外口附近的狭缝形阴道撑成圆时，横跨狭缝的粗三角形变成弦（顶点净空正常；要细分网格才能根治）；②输卵管路线离输卵管网格表面只有 0.1–1.7 mm（网格很细、路线中心线没完全居中），尖端后的管点净空、快速突破时的尖端净空可能 < 3 mm（v0478 对管点只报告；尖端在 60 / 400 帧采样点 ≥ 4.5 mm）；③CPU 复刻没算蠕动、宫体颤动；④未真机验证。

### 11.10 入口提前撑开 / 内脏显示回归（t139u）
- **入口提前撑开**：t139u 的 `_pre_dilate_ball` 已被 t144u 的 `_entry_ball`（入口缓慢逐渐张开 + 入口等待）取代，见 11.12。
- **内脏显示（真机「内窥时内脏不显示」）**：t139u 本机排查未复现、未找到根因；后来（t140u / t154u）定位为真机灯光变体问题，见 11.11 与第 7 节顶部。已做防护：`OrganRig.set_scope_state` 忽略含 NaN / inf / > 1e7 的状态。
- 本机跑 Vulkan Mobile（lavapipe）的做法见第 3 节。
- **测试**：`v0479_endoscope_organs_visible_check`（headless：可见性 / uniform 有限 / 形变有限且 ≤ 8 cm，三条路线 × 深度 × 视角 + 宫腔推到底 + 退出后；有显示设备时再渲染对比透视开 / 关：`xvfb-run -a godot --rendering-driver opengl3 --fixed-fps 60 --path . -s res://scripts/tests/v0479_endoscope_organs_visible_check.gd`）。

### 11.11 真机进内窥镜后脏器整体消失（t140u，0.4.70）
- **现象**：进内窥镜前内脏正常；进入后透视开时皮肤完全不透明、内脏不显示，切「内脏显示」什么都没有，探头小窗里是房间。本机（GL 兼容 + lavapipe）复现不了。
- **根因**：0.4.70 脏器着色器因小肠黏膜变大；进内窥镜时新建的探头灯是场景里第一盏 `SpotLight3D`，Mobile 要现编脏器的聚光灯管线变体，真机驱动编不过 → 脏器不画。t154u 更正：聚光灯只是触发条件之一，真正的规则是脏器不能进入更大的灯光特化变体（配对全向灯 ≤ 1、聚光灯 = 0），见第 7 节顶部。
- **缓解**：`EndoscopeMode.probe_light_omni`（`OS.has_feature("mobile")` 时为 true，或环境变量 `ROUCHANG_PROBE_LIGHT=omni` 在桌面强制）→ 探头灯用 `OmniLight3D`（`_lamp`，先端部前 6 mm，范围 0.14、能量 0.8、衰减 0.4，只照脏器层，不投影）；桌面仍是聚光灯。`probe_light()` 返回当前灯。画面几乎一样（探头小窗亮度 / 脏器外观）。真机上若还是没有脏器，需要日志（`adb logcat | grep -i -E "godot|vulkan|pipeline"`）和机型 / GPU。
- **测试**：v0479 加 `_light_check`（每条路线进入后：灯存在、种类与 `probe_light_omni` 一致、omni 模式下没有 SpotLight3D、只照脏器层 / 暗 / 无阴影、在尖端 2 cm 内、mobile 构建必须是 omni）；v0472 / v0473 的灯检查改走 `probe_light()`。v0472–v0479 各跑两遍（默认 + `ROUCHANG_PROBE_LIGHT=omni`）。

### 11.12 t144u：肛门口 / 入口张开 / 速度 / 宫腔深度 / 关口破面
- **肛门口「黏连」根因**：躯干皮肤网格（PurpleDress）在肛门处是**封闭的**（肛门 3 cm 内 0 条边界边，只有一圈褶皱顶点；直肠网格 Tjocktarm 末端倒是开口的）。`anus_dilate_offset` 把皮肤顶点径向推到 ≥ 目标半径，但跨过中心的三角形仍连着对侧顶点 → 一张膜横在开口上，看不见直肠（v0486 用 CPU 复刻测到 29 个跨口命中）。**修法**：`skin_common.gdshaderinc` `anus_hole_cut(v_ab)`——开口窗口内（s ∈ [−4 mm, 管长]）、半径 < 0.7 × `anus_target_radius(s)` 的皮肤片元裁掉（`skin_xray` 走原有 ALPHA_SCISSOR 的 cut、`skin_xray_fade` discard）。被推开后的真实皮肤顶点都 ≥ 目标半径，所以只裁跨口三角形，开口外不会出洞。没改模型拓扑（皮肤是蒙皮导入网格，切洞会牵动权重 / UV / 其它系统）。
- **肛门撑开过度**：肛门环单独用 `ANUS_HEAD_R` 6.5 mm / `ANUS_SHAFT_R` 5.5 mm（原来 HEAD_CLEAR 9 / SHAFT_CLEAR 7 → 开口直径 18 mm）。直肠内仍由 scope_tube（SHAFT_CLEAR）撑开。v0478 / v0486 检查：1 cm 外已 ≥ ANUS_SHAFT_R；插入时开口 ≤ ANUS_HEAD_R + 0.5 mm 且 ≥ 先端部 + 1 mm。

- **入口缓慢逐渐张开**（t144u）：`_entry_ball(ball_c, d, R, fo)` 取代 `_pre_dilate_ball`。t139u 的虚拟球心在入口**外侧**（0.004 − √(R²−r²)），入口平面以外的截面比「入口 4 mm 处」还大：看似闭合时肛门口其实已张开约 6 mm，一进入 DILATE_PRE_FAR 就是一跳。现在体外阶段球心固定在入口内侧 `ENTRY_S0`（2 mm）、半径 = R × fo，任何截面 ≤ 开口半径；体外阶段不加杆（阴道杆 ≤ 球）。fo = `_step_open(d)`：目标 `_open_target(d)`（d ≥ 0 为 1，否则 smoothstep(−`DILATE_PRE_FAR` 5 cm, −1 cm)）按时间平滑跟随——张开每秒最多 1/`DILATE_OPEN_TIME`（1.6 s）、闭合 1/`DILATE_CLOSE_TIME`（1.2 s），输出再过 smoothstep；`set_depth_now` 直接跳到目标，`enter` 从 0 开始。**入口等待**：`_entry_wait_stop()`——肛门 / 阴道插入时开口 < `DILATE_GATE_F`（0.97）则实际深度卡在入口前 1 cm，目标深度保留（最多领先 10 cm），张开后以 MOVE_SPEED 继续。口腔插入从肛门穿出按距离（不做时间平滑、不等待），杆只在穿出后加。`open_fraction()` 给测试 / UI。测试 v0487（每帧开口增量 ≤ dt / 1.6 s、单调、没张开前不越过入口前 1 cm、最终能进、肛门开口半径每帧增量有上限、退出时同样缓慢闭合）。

- **宫颈「破损」根因 + 修复**（t144u，`tools/gb44_cervix_rezip.py`）：问题在 `tools/build_uterus_cavity.py` 的宫颈口拉链，不是着色器。① 子宫外壁 `Object_6`：88 顶点的宫颈口和阴道 12 顶点的环按**角度排序**拼接，整条拉链只用**一个总分**决定朝向 → 100 个袖口三角形里 94 个绕序和相邻子宫面相反（宫颈口 6 mm 内 104 条绕序不一致边 + 1 条非流形边）。organ.gdshader 是 cull_disabled，背面 ×0.55 压暗、引擎再翻法线 → 宫颈一片片发黑、光照反了 =「破损」。② 宫腔内膜 `UterusCavity`：向内收缩把宫颈口压成几个 1–2 mm 的小环（4 / 4 / 13 / 1 个顶点），拉链接到了不在边界上的 15 个顶点 → 有洞 + 交叉三角形；而且**整张内膜绕序与 Godot 正面约定相反**（6764 / 6848 面右手叉积和法线同向；其它所有脏器都是相反，见 §7.8）——从宫腔里看全是背面。**修法**（gb44，就地改 `organs_mesh.bin`，meta 写 `uterus_cavity.cervix_rezip = "gb44"`）：环 = `Object_6` 最后 12 个顶点（阴道环的拷贝），两层都按位置找到环；删掉旧拉链三角形；内膜再删 s ∈ (−6, 3) mm、半径 < 3 mm 的塌缩面（`CAV_CUT_R` 依次试到只剩一个宫颈口环，当前 3 mm、删 222 面）；口环方向取自网格自身的有向边，环按角度 + 同向对齐，按归一化弧长逐步推进拼接，再做一遍朝向传播；内膜大多数面与法线同向时整体翻转；环顶点法线由袖口面重算（切线只改这些顶点）。结果：两层宫颈口 15 mm 内绕序不一致 0、非流形 0、退化 0，边界只剩接阴道的 12 条且与阴道边界顶点重合。`python3 tools/gb44_cervix_rezip.py --check` 只报告。**重建顺序**：任何重跑 `build_uterus_cavity.py` 之后都要再跑 gb44（它会重新生成拉链）。宫腔内膜远离宫颈的子宫角袖口还有 42 条绕序不一致 + 2 条非流形边（旧问题，没动）。测试 v0488（两层拓扑 + 接缝 + 朝向 + 法线；旧包上 10 条 FAIL）。
- **测试帧率**（t144u）：headless 不开垂直同步，空闲机器能跑 ~150 fps、忙时 ~40 fps；按帧数等待的内窥镜测试（v0472 / v0473 / v0474 / v0478 / v0485 / v0487 / v0495）开头设 `Engine.max_fps = 60`，v0487 的每帧增量按真实 delta 归一。之前「换个时间跑就失败」是这个原因，不是回归。

### 11.13 保持 / 取出 / 无线「内窥镜显示器」/ 入口常驻 / 自回正 / 全屏（t147u–t150u）
- **状态**：`active`（内窥镜模式，接管 HUD / 输入）、`held`（**已插入但不在模式里**：形变、插入管、张嘴、画面都照常每帧 `_update`，角色可以移动 / 进手术 / 上载具，镜子沿蒙皮路线跟着身体）、`extracting`（取出中）。`is_inserted()` = (active or held) 且有路径；`is_powered()` 同义（显示器据此亮 / 黑）。
- **退出**：`exit()` —— 尖端过了入口（`depth_in_body() > 0`）→ `_detach()` 进入 held；还在体外 → `_shutdown()`（原来 exit 的全部收尾）。`force_off()` = 立刻 `_shutdown()`（附身切换 `possession.gd` 用、测试用；**旧测试的 `em.call("exit")` 已全改成 `force_off`**，需要完整清理时别再用 exit）。`_session_ok()` 失败（小肠布局切换 / 脱垂 / 子宫摘除 / 器官换掉）也直接 `_shutdown`，held 时同样。
- **取出**：`extract()`（模式里左上「取出内窥镜」按钮，和「探头视角」同一行；held 时也能调）→ 关掉关口逻辑、`depth_goal = 0`，以 `EXTRACT_SPEED` 0.3 m/s 恒速退到体外起点（全程 3.4 m ≈ 11 秒），到底 `_shutdown()`：撤形变、藏插入管、视口停、显示器黑屏、退出模式。取出途中仍在模式里能看着它退出来；阴道输卵管段退回宫腔靠原有的 `_update_vagina_phase` 切换。
- **续上 / 打开**：`enter(site)` 在 held 时等于 `resume()`（不管 site，位置 / 阶段 / 关口状态原样）。新插入的条件放宽为任何状态（`_can_enter_any`：活着、没开俯视地图；阴道位置在阴道互动进行中不可用）。**只有旧条件 `can_enter_classic()`（观察站立 / 检查床、没开手术 / 阴道互动）成立时，内窥镜才接管相机**（`_owns_camera`：播放模式切观察、站立定身、环绕锚点、`_frame_camera`）；其它状态（开车、手术中…）只开探头画面，不动相机。
- **held 与其它系统**：`GameRoot._endoscope_on()` 只看 active，所以 held 时手术 / 阴道互动 / 载具都不被挡；例外：**阴道位置 held 时不能进阴道互动**（`EndoscopeMode.blocks_vagina_mode()` → `GameRoot._endoscope_blocks_vagina()`，两者共用 vulva inserter / canal dilate 会打架），先取出。肛门位置 held 时用肛门球 / 球杆也会共用 `set_anus_insert`（未处理，互相覆盖，见 11.42）。
- **入口按钮常驻**：`endoscope_ui._place_entry()` 放在「透视」（`hud._btn_xray`）左边 8 px，同高；手机载具里「观察」也在透视左边时再往左让。任何状态都显示（只在死亡 / 地图面板 / 透视按钮隐藏（俯视预览）时藏）。文字：「内窥镜」/ held 时「内窥镜·体内」（高亮）/ 模式里「退出内窥镜」。原来左上那一行（`_active_top_left` + 手机避让探头画面的逻辑）现在是「取出内窥镜 + 探头视角」。
- **自回正**：`recentering` 标志——退出视角控制（`toggle_view_control` 关）、全屏里松手、退出模式（detach）、取出时置 true；开始拖动清掉。`_recenter()` 每帧 `yaw / pitch` 按 `RECENTER_RATE` 1.6/s 指数回 0（≈0.33 s 回到 60%，3 s 基本归零）；视角控制开着（非全屏）时不回正；全屏里松手先等 `RECENTER_DELAY` 0.5 s。直接写 `yaw`（测试 / 宫腔 `aim_at`）不会触发回正。
- **全屏（t150u）**：双击 / 双触探头悬浮窗（两次按下 ≤ `DOUBLE_TAP_MS` 350 ms、相距 ≤ 40 px）切换 `endoscope_ui.fullscreen`（同步到 `EndoscopeMode.fullscreen`）。全屏 = 窗口铺满整个视口、`STRETCH_KEEP_ASPECT_CENTERED`、隐藏「拖动」角标和「探头视角」，中上方「退出全屏」按钮（双击也能退出）；**拖动直接转探头**（`begin_free_rotate()` → `rotate_by_pixels` → `end_rotate()`，不需要开视角控制、不移动主相机）。非全屏单指拖窗加了 `DRAG_START_PX` 8 px 起拖阈值，双击时手指的小抖动不会挪窗口。全屏时探头视口升到 `VIEW_SIZE_FULL` 640×480（平时 320×240）。
- **内窥镜显示器（载具）**：`scripts/props/endoscope_monitor.gd`（无 class_name，`vehicle_system.EndoMonitorScript` 预载），载具菜单「生成内窥镜显示器」→ `spawn_at_aim("endo_monitor")`（准星前 2.2 m 地面、互相至少隔 0.9 m、朝向玩家），`kind_of` = `"endo_monitor"`，`enter_radius` 1.6 m，「清除生成的载具」会删它。模型：底座 + 立杆 + 机身，**屏幕 0.56 × 0.42 m**（原占位 0.30 × 0.225），屏幕中心离地 1.32 m，下方 Label3D 名牌。屏幕材质 `StandardMaterial3D` **unshaded**，`albedo_texture` = 探头 `SubViewport` 纹理（`em.probe_texture()`，**不另开摄像机**），关机时 texture = null + 黑色。其它网格 `SPECULAR_DISABLED`；不加任何灯（§7 规则）。原来插入管末端挂着的占位显示器已删掉（`_ensure_rig` 不再建 Monitor）。
- **显示器交互（t149u）**：靠近显示器时 HUD 进出按钮显示「打开内窥镜」，F / 按钮走 `vehicle_system.try_enter()` → `use_endo_monitor()` → `monitor.interact()`：有镜子在体内 → `resume()` 进模式；没有 → `endoscope_ui.open_picker()`（打开插入位置选择）。显示器永远不会被「占用」。
- **无线 + 尾段（t148u）**：显示器和镜子之间没有线。插入管体外段 = 从体外起点沿出口方向 `TAIL_LEN` 12 cm、末端下垂 `TAIL_DROOP` 5 cm 的自由尾段（`tail_end()`）。**预留钩子**：`EndoscopeMode.tail_anchor` / `set_tail_anchor(node)`——将来把镜子接到角色身上的随身设备时，把设备上的接口 Node3D 传进来，尾段末端就接到它的 `global_position`（贝塞尔中间控制点自动跟着），传 null 恢复自由尾段。
- **画面开销**：`_update_feed()` 每帧按 `feed_policy()` 设置探头视口：模式里 `always`（每帧）；held 时只有某台显示器 `is_watched()`（`VisibleOnScreenNotifier3D` 在主相机视野里）才 `half`（隔帧 `UPDATE_ONCE`，≈30 fps），否则 `idle`（`UPDATE_DISABLED`，屏幕停在最后一帧，没人看得到）；关机 `off`。held 时形变 / 蒙皮路线仍每帧算（≈0.75 ms，§11.2）。
- **测试**：`v0495_endoscope_hold_monitor_check`（菜单项 / 生成 / 屏幕尺寸 / unshaded / 无灯 / 黑屏；保持：深度不变、形变在、角色移动镜子跟着、不挡其它模式、视口暂停；入口在透视左边 + 续上；取出按钮；回正；双击全屏 / 全屏拖动转向 / 延迟回正 / 退出全屏 / 小抖动不挪窗 / 单指拖窗；取出速度 0.3 m/s、关机后黑屏 / 清理；held 时取出；体外退出 = 关机；显示器交互开选择框 / 续上；自由尾段 + tail_anchor；灯型不变）。默认 + `ROUCHANG_PROBE_LIGHT=omni` 各跑一遍。v0472 / v0476 跟着新按钮布局改了。

### 11.14 探头画面轻微鱼眼（t146u）
- 只改**显示**，不改探头相机 / 脏器着色器 / 灯光：`shaders/probe_fisheye.gdshaderinc` 的 `probe_fisheye_uv(uv, k, aspect, out mask)`（桶形畸变：长边中点不动、中心放大 1 + k·L²，4:3 约 1.18 倍；角落超出画面的一小块渐暗成黑；NaN → 中心 + 黑；输出 uv 钳到 [0,1]）。
- 两个着色器共用它：`probe_fisheye_canvas.gdshader`（canvas_item）挂在 HUD 探头 TextureRect（`endoscope_ui.gd` 的 `view`，小窗和全屏是同一个控件）；`probe_fisheye_screen.gdshader`（spatial **unshaded**，`probe_tex` + `screen_on`）是无线显示器屏幕材质（`endoscope_monitor.gd`，`ProbeFisheye.set_screen(mat, tex)`，tex == null → 黑屏）。
- `scripts/fx/probe_fisheye.gd`：`STRENGTH`（0.10，0 = 关）、`canvas_material()`（全局一份）、`new_screen_material()`、`map_uv()`（CPU 复刻，测试用；改着色器映射时两边一起改）。
- 测试 v0489（映射性质 + 边界 / NaN、材质挂载与共享、开关机、全屏、没有新增灯光类型）；v0495 的屏幕材质断言已改成 ShaderMaterial（unshaded + `screen_on`）。xvfb 下 GL 兼容渲染编译通过；真机 Vulkan Mobile 未验证。

### 11.16 t152u / t153u：小窗触摸、退出全屏贴顶、内窥镜模式隐藏按键、显示器 ×4
- **小窗单击进全屏 / 拖不动的根因**（已用最小工程复现 GUI 事件顺序）：`emulate_mouse_from_touch` 默认开，真机一次手指在 GUI 上派发两次：触摸模拟的鼠标（`device = DEVICE_ID_EMULATION = -1`，**先到**）+ `ScreenTouch`；拖动时 `MouseMotion(-1)` + `ScreenDrag`；抬起时模拟鼠标抬起 + `ScreenTouch` 抬起。0.4.72 的双击判定把两次「按下」当成双击 → 单击就全屏；第二次按下重置 `_view_drag`、模拟鼠标抬起又结束拖动 → 拖不动。**修法**（`endoscope_ui._on_view_gui_input`）：鼠标事件若 `device == -1`，或距最近一次触摸 < `EMU_IGNORE_MS` 250 ms → 忽略；按指针记账 `_ptr`（鼠标 / 触摸），同一指针重复按下、另一来源在按住期间的事件都忽略。桌面真鼠标 device=32，不受影响。
- **退出全屏**：贴屏幕顶端（y = 安全区顶 `safe.y`），水平居中。
- **内窥镜模式隐藏的 HUD 按键**（`endoscope_ui.HIDE_IN_MODE`，只隐藏进入前可见的，退出时还原并刷新）：地图、载具、摄像机、互动、提示文字、载具进出 / 放分身 / 观察 / 载具视角切换。保留：透视、设置（菜单）、内窥镜自己的按钮。触屏层（摇杆 / 切换·控制 / 动作键）**没隐藏**：它同时处理划屏手势。
- **内窥镜显示器**（t153u → t170u）：SCREEN_LINEAR_SCALE 4.0 **只放大屏幕**（2.24×1.68 m），机身边框 / 厚度 FRAME_SCALE ×2；底座（r 0.22/0.25、高 4 cm）、立杆（r 16 mm）、名牌恢复原尺寸（t170u 用户要求）；立杆顶 = 原屏幕下沿 1.11 m = 机身下沿，屏幕中心 ≈ 2.01 m。v0510 守这些尺寸。
- **测试**：v0510（触摸引擎管线 / 纯触摸 / 鼠标：单击、拖动、双击全屏、全屏拖动转探头；退出全屏位置；隐藏按键；显示器尺寸）——**结果混合、未查清**：单次轻点不进全屏全部通过；引擎管线的拖动 / 双击退出全屏、纯触摸的全屏拖动转探头、鼠标拖动 / 双击有失败，可能是测试坐标 / 时序问题，也可能是残留 bug，需要继续查。v0476、v0495、v0482 通过。
- **t158u 已修（v0500）**：① 路线蒙皮改用 `GutRoute.interp_xf()`（= organ_rig `_skel_world_xf()`：插值后的骨架 / 网格变换，离即时值 > 0.5 m 回退），`gut_route.skin_indices` / `repro_route._mesh_xfs` / `_skin`；`EndoscopeRig`、`ProbeCamera` 设 `PHYSICS_INTERPOLATION_MODE_OFF`；`EndoscopeMode.process_priority = 5`（晚于 priority 0 的 organ_rig.step / 动画）。② `camera_s()`：相机在尖端后 `CAM_BACK` 2 mm，且对每个还没越过的关口钳在关口前 `CAM_GATE_CLEAR` 12 mm，越过后按斜率 1.4 在 `GATE_LURCH` 内连续放开（无跳变）；`_update` 里相机 = 尖端 + (路线(cs) − 路线(depth))。v0500：保持中走 / 跑 240 帧路线点 = 渲染前重新蒙皮点；肛门路线 3 个关口、阴道路线宫颈关口蓄力到突破前相机 s ≤ 关口 − 12 mm 且世界位置在关口前。headless 里插值值与即时值几乎相同，所以「跟随」测试在 headless 只能守住顺序 / 不回退；真机效果未验证。入口（肛门 / 阴道）由 §11.12 的入口等待（尖端 1 cm 外）负责。

### 11.17 透视+路径模式的内窥镜上层显示（t170u，0.4.74）
- endoscope_mode._build_overlay()：OverlayTube（复用插入管网格，shaders/endoscope_overlay.gdshader：unshaded + depth_test_disabled + blend_mix，render_priority 100，半径 TUBE_R × 1.15，青色）+ OverlayTip（unshaded no_depth 橙色球 2×TIP_R + Label3D「镜头」）。都在 TUBE_LAYER（探头相机看不到），不加灯。
- _update_tube() 给 pts.w 写 1 = 该点在体内（s > entry_s 且不 is_outside），上层着色器把 w = 0 的段半径收成 0 → 只画体内段。
- 显示条件 overlay_wanted()：镜子模式中 / 保持中 / 取出中，depth > entry_s，且脏器 gut_route_enabled + xray_enabled + xray_amount > 0.05 + show_organs，且不是 viscera_only（= 四态里的「透视+路径」）。注意原来的消化道路线在内窥镜中被 set_gut_route_suppressed 隐藏，上层显示不受它影响。
- 测试 v0530_endoscope_xray_overlay_check（四态切换、只标体内段、头部位置、保持中仍显示、无灯）；xvfb GL 下无 SHADER ERROR。

### 11.18 内窥镜给分身用（t170u，0.4.75）
- EndoscopeMode.target（null = 自己）/ subject() / organs()（= subject 的脏器）/ using_on_other() / set_target(t)：镜子插着（active / held / extracting）时拒绝换对象；_shutdown 后 target 回到 null。
- aimed_clone()：玩家 first_person、主相机视线 2 m 内（AIM_MAX_DIST）、视线到分身「脚 → 头」线段最近距离 ≤ 35 cm（AIM_MAX_OFF）、分身活着且有脏器。
- endoscope_ui.show_picker()：有对准的分身 → picker_stage "target"（EndoscopeTargetBox：「对自己使用（默认）」获得焦点、「对她使用」）→ choose_target() → "site"（标题「选择插入位置（她）」）；没有 → 直接 "site" 并 set_target(null)。入口按钮和显示器 open_picker 都走它。
- 对分身：_attach_player 不接管相机（_owns_camera = false）；_session_ok 检查分身有效 / 活着；张嘴骨骼缓存按当前身体的骨架刷新（换身体时旧唇骨回 rest）；blocks_vagina_mode 只在插在自己身上时挡阴道互动；_vagina_mode_on 查对象自己的阴道互动。
- 测试 v0531_endoscope_other_clone_check。

### 11.19 宫颈 / 穹窿破面（t170u，0.4.78 已修）
- 静态网格本来就干净：gb44 --check、v0488 全过（os 环 12 边，子宫外壁 / 宫腔 / 两块阴道网格共用同一圈位置）；破面全在形变里。
- **实测（CPU 复刻 scope_clearance.deformed_world，测试 v0532）**：修前阴道 os 环 vs 子宫外壁 / 宫腔环裂 2.7–7.4 mm（尖端在宫颈前 5.5 cm 就有 2.7 mm），关口前 2 mm 子宫外壁 30 个三角形翻面、阴道 1–3 个。
- **原因 1（静态 2.5 mm）**：cervix_canal_offset（宫颈口小通道）只作用阴道，同一圈的子宫外壁 / 宫腔没吃 → 一直裂着。修：着色器刚体分支 is_uterus（外壁 + 宫腔）也加 cervix_canal_offset，scope_clearance.gd 同步。
- **原因 2（内窥镜时再裂 ~6 mm）**：阴道 os 环还吃 dilate_offset（通道扩张，约 8 mm）、rod_clearance_offset（杆净空，约 8.4 mm）、canal_bow_offset（约 1.3 mm），子宫 / 宫腔只吃 scope_line。修：阴道内窥镜开着时（OrganRig.set_scope_vag_on，endoscope_mode._push_deform_vagina 每帧调、变了才写；阴道材质的 scope_wall 只当这个标志），宫颈口附近（scope_os_w = 1 − smoothstep(8 mm, 16 mm, 到 cervix_os 距离)）的阴道顶点这三项按 (1 − os_w) 淡出，改吃和宫腔一样的 scope_line ×2（wall 0）；子宫外壁的 scope_wall 也在 os 附近淡到 0。宽一点的淡出带（10–30 mm）反而让穹窿多 1 个翻面，别改大。金属球 / 窥器不设这个标志，不受影响。
- CPU 同步：OrganRig.deform_offset_world（_scope_vag_on、scope_os_w_at、scope_line_offset_ab）、scope_clearance.gd 刚体分支。三处公式必须一致，否则 v0532 / v0478 看不到效果。
- 结果：整段插入（关口前 5.5 cm → 过宫颈 4 cm）os 环 gap 0.0 mm，阴道 / 子宫外壁宫颈附近 0 翻面；和 gb44 宫颈重缝（v0488）一起通过。宫腔膜在宫颈附近仍有 1–4 个小翻面（原来就有，被尖端球顶起的帐篷，看不到）。

### 11.20 内窥镜肠内内容物显示（t179u，0.4.85）

- `shaders/endoscope_content.gdshader`：探头摄像机子节点的全屏 QuadMesh（`POSITION=vec4(VERTEX.xy,1,1)`，`blend_premul_alpha`，`hint_depth_texture`），层 `PROBE_FX_LAYER = 1<<20`（仅探头相机掩码包含）。
- `endoscope_mode.gd`：`_update_content_overlay(snap=false)` 每帧只改 uniform（`liquid_level` 世界 Y、`liquid_amt`、`gas_amt`、`pressure`、`time_phase`），液/气量来自当前肠段 `gas_ml/fluid_ml/capacity`，平滑后无内容物则 `visible=false`；`_level_height_frac` 把截面积占比换算成液面高度占比；退出内窥镜时复位。
- 液面 = 镜头高度 − 管腔半径 + 2·半径·高度比，是世界平面，与镜头朝向无关。
- 测试：`v0535_gut_physics_check`（`_check_content_display`）。headless 为 Dummy 渲染器，shader 视觉效果需真机/桌面验证。

### 11.21 肠段损伤 / 穿孔 / 断裂显示（t180u / t181u，0.4.86）

- `gut_press_tex`（每种肠管一张，1024×2 RGBA8，`organ_rig._push_gut_press_windows`）：第 0 行 r 扩张 / g 蠕动减弱 / b 损伤度 / a 断裂缺口；第 1 行 rgb 穿孔朝向（肠壁径向 0.5+0.5d）/ a 穿孔强度。顶点着色器采样 y=0.25，片元采样 y=0.25 与 0.75（`hint_default_black`，未绑贴图时无损伤无孔洞）。
- `organ.gdshader` 片元：`dmg_k` 驱动两段染色（0–0.45 发红，0.4–0.95 暗红紫）和裂纹（宽度随损伤增大）；`hole = max(缺口, 穿孔)`，`hole>0` discard，`hole>-0.35` 染创缘暗红。孔洞朝向靠新 varying `v_rad`（CUSTOM0.yzw）；为凑 varying ≤ 9，把 `v_smooth_n` 并进 `v_deform`（0 / 1 / 2）。
- 穿孔朝向由 `_gut_perf_dir`（腹侧投影到肠壁径向）在贴图和创缘网格两边共用。创缘 `GutPerforation`（`_gut_hp_overlays`）、断端 `GutStump`（`_gut_tears`，每接头两个）都是皮肤绑定、`ORGAN_LIGHT_LAYER`、只在状态变化时建一次的网格；断端位置 = 接头 ± `_gut_gap_edge_m`，与着色器切口一致。
- 预算：organ.gdshader 展开语句 1222（腾出办法：无用函数挪到 `organ_common_extra.gdshaderinc`，其它着色器在 `organ_common` 之后 include 它；organ.gdshader 不要 include）。
- 测试：`v0535_gut_physics_check`（损伤通道、穿孔行、断裂缺口、断端网格、着色器源码）。headless 不编译着色器，视觉效果需桌面 / 真机看。
- 本地新 worktree 跑测试前要把主仓库里被 gitignore 的导入资源（`assets/characters/tifa/*_Image_*.png` 等）复制过来再 `godot --import`，否则场景加载失败、测试会卡死。

### 11.22 内窥镜膨胀气球（t182u，0.4.87）

- **数据**：`GutPhysics.balloons`（seg_id → {ml, s}），每段 ≤ 1 个；API：`place_balloon / remove_balloon / adjust_balloon / balloon_pressure / balloon_blocks / balloon_rate`；镜像到 `segments.extra.balloon_*`（HUD / describe 读）。气球体积计入 `fill_ml`（占容、压力、超限掉血、注入余量都含它）。压力 = ml / 段容量 × 100（小肠 100、大肠 400、胃池 1500、食管 50），所以同体积小肠压力远高于大肠。
- **阻断**：`balloon_pressure ≥ 50`（`BALLOON_BLOCK`）时该段不参与相邻段扩散（进出都不行）；< 50 恢复。撑爆（hp 0）时气球自动移除。
- **操作**：`EndoscopeMode.TOOL_BALLOON`，`set_tool_trigger(true)` = `balloon_toggle()`（放置 / 取出）；`set_balloon_hold(±1)` 为触屏 + / - 按钮，桌面键盘 = + ] / - [ 按住；`balloon_target()` 选尖端所在段的球，否则最近的球。UI 在 `endoscope_ui.gd`（`btn_balloon_plus / minus`，在触发键上方）。
- **3D**：`OrganRig._sync_gut_balloons()`（`step` 内、冻结尸体分支也调），共享 SphereMesh + 材质，top_level 节点每帧写 transform；不重建网格。
- 测试：v0536_endoscope_balloon_check。

### 11.23 真实腹部膨胀 第一阶段（t183u / t185u，0.4.88）

- **文件**：`shaders/belly_common.gdshaderinc`（uniform `belly_a`=(Cz, cy, ry_up, ry_lo)、`belly_b`=(rx, rz_f, rz_b, skin_on)、`belly_g`=(fill, margin, 预留子宫推肠, gut_on)；`belly_f(y)`、`belly_gut_offset`）；`organ_common_extra.gdshaderinc` 的 `belly_skin_offset(l, hx, depth)`（W=0.022 smax）；皮肤在 `skin_common` vertex 里加偏移并重算 NORMAL/TANGENT/BINORMAL；`surgery_wall`（depth 0.012）、`section_body`（hx 固定 0.16）也加；`organ_vertex` 肠分支在 scope 推开之前加 `belly_gut_offset`。新 `shaders/gut_fx.gdshader`：穿孔 / 断裂特效改用它，`fx_off` 每帧按路线位置写。
- **坐标**：ab 坐标（肚脐为原点，x 右 y 上 z 前）；躯干截面 `_profile_at(y)` → (hx, zf, zb)，来自 organs_meta.json。
- **参数**（k = belly_ratio）：cy = -0.03-0.012k；Cz = zf(cy)-0.06；ry_up 0.11→0.245；ry_lo 0.09→0.165；rx 0.10→0.185；rz_f = 0.06+0.25k；rz_b 0.055；belly_f = (1-u²)^(上 1.1 / 下 0.7)；遮罩 y∈[-0.19,0.21]、排除手臂。肠：前移 T = max(Cz+rz_f·f-margin-zf+0.02,0)·fill，按深度 zb+0.035→zf 线性，横向放大 sx；BELLY_GUT_FILL 0.88、MARGIN 0.025、EASE 3.5/s、MAX 5000 ml。
- **API（OrganRig，每身体独立）**：`set_belly_source(name, ml)`（gut / uterus）、`belly_volume_ml / belly_physical_ratio / belly_contents / belly_contents_text / belly_snap / belly_params / belly_active / belly_gut_offset_world / belly_front_z`；`static belly_test_ratio` = 设置拉条（全局预览）。uniform 只在快照变化时推给 `_all_mats`。`GutRoute.deform_rig` + `_apply_belly` 让 posed_points / skin_indices 跟着位移。`cross_section_view` 的 `_deform_keys` 含 belly_*。
- **抽出 / 显示**：`GutPhysics.extract(id, ml, prefer)`、`SUCTION_RATE` 60 ml/s；`EndoscopeMode.set_suction / suction_available / belly_text`；UI `EndoscopeSuction`（仅充气 / 灌肠）与 `EndoscopeVolumeLabel`；HUD `BellyInflateSlider`。
- **第二阶段接口**：子宫气球调 `set_belly_source("uterus", ml)`；子宫推肠用 `belly_g.z`（目前 0）。
- **已知限制**：CPU 命中测试 / 手术切割 / x 光开孔 / 内窥镜体表鼓包仍用静止体表；手术壁、断面是近似深度；测试拉条全局不分身体；最大膨胀时肠管深度方向拉伸约 2.6 倍；抽出没有桌面按键；手机效果待真机确认。
- 测试：v0537_belly_inflation_check（继承 v0535）。

### 11.24 内窥镜气液比液面 + 肠腔撑开视觉（t191u，0.4.89）

- **液面**：`EndoscopeMode.lumen_metrics(fml, gml, cap, press)`（static 纯函数，`_content_targets` 调它）返回 lf / gf / expand / rad / share / fold_flat / tension / level_frac。ex = press（占容比）；rad = `LUMEN_R0` 6.5 mm × (1 + `LUMEN_EXPAND` 0.6·ex)；lf = (fml/cap) ÷ (1+0.6ex)² × (1 − `LUMEN_GAS_DROP` 0.45·(1−share))，钳 [0.04（有液时）, 0.92]；液面世界高度 = 镜头高 − rad + 2rad·`_level_height_frac(lf)`（rad 用平滑后的 `_content_ex`）。`lumen_view_state()` 给测试 / 调试。
- **几何**：`organ_vertex.gdshaderinc` uniform `scope_dil`（x/y 当前段 along 区间、z 过渡宽 = 3 cm × along/米、w 增益 `SCOPE_DIL_GAIN` 0.6），压力扩张 `gp.x·(1+sdw)`（仍钳 1.2）。`EndoscopeMode._push_scope_dilate(sid)` 只在段 / 开关变化时写四种肠材质；`_shutdown` 清零。CPU 的 `_pressure_swell_k` 未跟着放大（插入管净空只会更宽，v0478 通过）。
- **黏膜**：`gut_mucosa(..., nrm, fl_k, ...)`，organ.gdshader 传 `smoothstep(0.04, 0.45, gq.r)`（`mu_x`）。注意 GLSL 关键字 `flat` 不能做变量名。黏膜 include 仍 71 条语句 / 5 个超越函数（上限 75 / 6），organ 展开 1238。
- **画面**：`endoscope_content.gdshader` 新 uniform `expand / tension / lumen_rad`，ex > 0.01 时叠加：血管网 + 透红（近处、液面上更明显）、镜面热点 + 掠射光泽、远处变暗（`lumen_rad`×5→×28）、液面上气腔穹顶；overlay 在 ex > 0.02 时也显示。FOV = 100 + 5·smoothstep(0.1, 1, ex)。
- 测试：v0539_endoscope_lumen_expansion_check（继承 v0535）。

### 11.25 子宫气球 + 子宫球形巨胀 + 脱垂子宫膨胀 + 膨腹圆润 / 部位偏置 / 颤动（t183u / t184u / t186u–t190u，0.4.90）

- **工具**：`scripts/interact/uterus_balloon_tool.gd`（继承 ball_rod_tool，注册名 `uterus_balloon`，占原 reserved_3；设置键 `balloon_size`）。ML_MAX 5000、DEFLATED_D 16 mm；`set_balloon_ml / can_inflate / set_hold / inflate_rate / locked / tube_points / balloon_center_world`；直径 = clamp(cbrt(6V/π), 16, 44 mm)（之后由着色器接管）。覆盖 `_sync_visual`、`_hide_bent_shaft` 隐藏杆身（基类会重新显示）。HUD：`UterusBalloonBox`（标签 / 滑条 0–5000 / +− 按住）。`shaders/uterus_balloon.gdshader`：黑橡胶，跟同一映射走。
- **OrganRig API**：`set_uterus_balloon(ml, c0_ab, anchor_ab, prolapse_mode, out_dir_ab, in_frac, model_mats)` / `clear_uterus_balloon` / `uterus_inflate_params` / `ub_vis_radius` / `_uterus_ellipsoid` / CPU 镜像 `uterus_inflate_offset_ab`、`uterus_gut_push_ab`、`uterus_ellipsoid_q`；常量 UB_STAGE_A_ML 45、UB_STAGE_B_ML 150、UB_VIS_GAIN 1.35、UB_WALL 0.006。uniform 只在变化时推，并复位旧目标材质。
- **着色器**：`belly_common` uniform `uinf_a`=(c0, 权重)、`uinf_b`=(c1, 壁厚)、`uinf_e`=(半轴, 推肠强度)、`uinf_p`=(锚点, 漏斗长)；`uterus_inflate_offset(p, thick)`（c0 方向 → 椭球，pin smoothstep 0.55–0.97 回锚点；壁厚只加在外法向面，用 `_shell_n`）、`uterus_gut_push(p)`（射线-椭球求解，前 ×0.3 下 ×0.4）。organ_vertex：肠分支在腹部偏移后加推肠，`return off` 前加子宫映射；organ.gdshader 在 `organ_offsets` 后按椭球梯度混合法线。uinf_a 只设在子宫 / 宫腔材质（脱垂时设在脱垂模型材质）。注意 **`belly_g.z` 已改为圆润度 rd**（不再是「预留子宫推肠」），子宫推肠走 `uinf_e.w`。`gut_route._apply_belly` 用 `gut_deform_active()`。
- **腹形**：rd = smoothstep(0.45, 1, k)；cy = lerp(−0.03−0.012k, −0.03+0.02k, rd) + `belly_bias_dy`；Cz = zf − lerp(0.06, 0.02, rd)；rz_f 满圆时 0.06+0.145k（其余见 `belly_params`）；`belly_f` 指数 上 mix(1.1, 0.62, rd) / 下 mix(0.7, 0.5, rd)；`belly_low_mask` 随 rd 下移底部遮罩；皮肤下半 sag 0.3·rd；肠前移 × gut_share（gut / (gut+uterus)）。最大前凸 18.5 cm，上缘步进约 2.1 cm/cm。
- **部位偏置**：`belly_region_ml` / `_count_belly_regions` / `_belly_region_target`：目标 dy = (0.055·胃 − 0.04·(1−smoothstep(0.5,1,k))·子宫) / 总量 × 实际占比，BELLY_EASE 缓动。
- **颤动**：`belly_jig`（ab vec3）/ `belly_jig_vel` / `_step_belly_jiggle(dt)` / `belly_jiggle_impulse(v_ab)`；K 230、C 10.5、GAIN 0.9、上限 0.016·k；由 `_frame.origin` 加速度驱动；皮肤权重 clamp((nt−ts)/0.06)·m，肠 ·f·r。
- **已知限制**：附件（输卵管 / 卵巢）不跟着映射；CPU 命中测试仍用静止形；脱垂链物理对大球不变（只是视觉膨胀）；巨胀时导管体内段是折线近似；手机效果待真机确认。
- 测试：v0538_uterus_balloon_check（继承 v0537）。

### 11.26 爆肠泄压转入腹腔（t192u，0.4.91）

- `GutPhysics.cavity_fluid_ml` / `cavity_gas_ml`：分身独立。`_substep` 第 1 步穿孔 / 断裂泄压的实际扣减量、`_apply_damage_thresholds` 断裂瞬间 85% 倒出量都累加进去；`reset()` 清零。
- `total_contents()` 返回值新增 `cavity_gas` / `cavity_fluid`，`gas` / `fluid` / `total` 已含腹腔游离量 → `OrganRig.belly_contents()` / `belly_contents_text()` / `_step_belly` 自动计入。`_count_belly_regions` 把腹腔游离量加到 `gut`（中腹）。
- `extract()`（抽出）不写 cavity，照常减少总量。
- 测试：v0537 `_check_cavity_leak`。

### 11.27 退出内窥镜后抽气等按钮残留修复（t194u，0.4.92）

- `endoscope_ui.gd`：`btn_suction` / `btn_balloon_plus` / `btn_balloon_minus` 直接挂在 HUD 根节点，可见性只由 `_refresh_tool_buttons()` 设置，而它只在 `show_tools`（模式中）被调用 → 退出后残留。现在 `_process` 在 `not active` 分支调用 `_hide_tool_extras()` 隐藏这三个按钮并复位 `suction` / `balloon_hold` / `tool_trigger`，同时 `_sync_chrome_hide(false)` 恢复模式中隐藏的 HUD 按键（原来因提前 return 不会执行）。
- 测试：v0537 `_check_exit_ui_cleanup`。

### 11.28 膨腹颤动对齐乳摇 + 上腹基础膨胀（t195u / t196u，0.4.93）

- **颤动（取代 11.25 的旧实现，`belly_jig_vel` 已删）**：`scripts/organs/belly_jiggle.gd`（无 class_name，OrganRig 里 `_bjig` preload 实例；`belly_jiggle_state()` 调试用）。锚点 = 肚脐 + 躯干前向 × LEVER 0.16 m → 14 Hz 临界阻尼跟随器 `_as/_asv`（滤 60Hz 物理阶梯）→ 质点 p/v 弹簧阻尼（FREQ 2.2、DAMPING 0.32，力 −k(p−as)−c(v−asv)）；240Hz 子步、MAX_SUBSTEPS 24（超出清累计）、TELEPORT 0.6 m 复位、相对速度钳 3 m/s、NaN 复位。输出 = (p−as)·GAIN 0.55，椭球软限幅 LIM(0.013,0.016,0.014)·k，k≤1e-4 复位为 0。
- **根因（t195u 重影）**：旧版对 `_frame.origin` 逐帧二阶差分当外力：物理 60Hz 阶梯 / 第一人称动作 / 帧时间抖动 → 加速度 0↔2V 交替并顶限幅（只有 >400 m/s² 才被清零），腹部逐帧在两个位置闪；颤动还在 `_update_frame()` 之前算（读上一帧躯干系）；推送签名对 belly_jig 取 1e-4 量化且只比较材质数量。
- **转视角**：`OrganRig.push_view_spin(yaw, pitch)`，`player_controller._push_spin_to` 与乳摇同时推（观察模式 TP；第一人称推 0，身体转动靠锚点圆周运动）。偏移 = −(yaw_f·0.007 + yaw_v·0.0015)·0.8（x，上限 1.6 cm，tanh）、俯仰 y（1.2 cm）、z 随 |yaw_f|（0.8 cm）；跟随 7 /s。载具：沿父节点链找 `vehicle_carrier()`，在载具局部系积分。`_jig_prev_k` 的 Δk 给 ≤0.05×0.15 m/s 的前后冲量。
- **同步**：`step()` 在 `_step_belly` 前调 `_update_frame()`；`_push_belly_uniforms` 快照 = [a, b, g, belly_jig(精确), 材质数, 材质实例 id 之和]，变了才对 `_all_mats` 全量写。
- **上腹（t196u）**：`BELLY_UP_R0` 0.125（ry_up = lerp(R0→0.245/0.215, √k)）、`BELLY_UPPER_BASE` 0.012·smoothstep(0,0.3,k) 加到 cy、belly_f 上半指数 mix(0.85, 0.56, rd)（shader 与 CPU `_belly_f` 同步）、上缘遮罩 smoothstep(0.16, 0.23)（4 处：belly_common、organ_common_extra、CPU 两处）。
- 测试：v0537 `_check_jiggle_physics`（阶梯输入新旧对照、大 dt / 瞬移 / 抖动、冲刺后归零无振荡、转视角 / 转身、k 缩放 / 平腹 0 / 分身独立、全材质 belly_jig 同步）与 `_check_upper_belly`（脐上 6 / 10 cm 占比、单峰平滑、胸廓不顶）。

### 11.29 内窥镜头部喷水 / 喷气特效（t193u，0.4.95）

- `endoscope_mode.gd`：`spray_mode()` = 激活 + 触发键按住 + 工具为灌肠 / 充气 + 非抽取（`suction`）+ 探头在肠段内 + 肠物理就绪 → `"water"` / `"air"`，否则 `""`。`_update_spray(delta)`（在 `_update` 里 `_tick_tool` 之后）把 `spray_water` / `spray_air` 用 `move_toward` 平滑（升 `SPRAY_RISE`=9/s，落 `SPRAY_FALL`=5.5/s），`lens_wet`（镜头水珠）落得稍慢（`LENS_WET_FALL`=2.6/s）；强度 ≤ 0.003 时节点隐藏。`_shutdown` → `_reset_spray` 清零。
- 节点：探头相机下 `SprayNozzle`（`SPRAY_NOZZLE` / `SPRAY_AIM`，偏右下、朝画面中心）→ `SprayWater` / `SprayAir` 两个 MeshInstance3D，共用 `_make_spray_mesh()` 的 12×20 固定锥壳（建一次），`layers = PROBE_FX_LAYER`，render_priority 60，深度测试开（被肠壁遮挡）。喷射几何（长度 / 半径 / 下垂 / 脉动）全在 `endoscope_spray.gdshader` 顶点着色器里由 uniform 控制，不重建网格。
- `endoscope_content.gdshader` 新 uniform `spray_water` / `spray_air` / `lens_wet`：液面涟漪振幅 + 高频小波、水花泛白 / 泡沫、水中气泡密度与上升速度、镜头边缘水珠。`_update_content_overlay` 在喷射中也显示该全屏层并推 uniform。
- 调参：喷水外形在 `_build_spray_fx` 里（length_m / r0 / r1 / droop），喷气同处；纯 CPU/GL 软渲染只能看大致外观，真机观感待确认。
- 测试：`v0540_endoscope_spray_fx_check`（继承 v0539；节点 / 层 / 平滑升降 / 互斥 / 抽取不喷 / 关机复位；非 headless 时读回探头画面）。

### 11.30 膨胀腹壁破腹喷水泄压（t200u，0.4.96）

- 逻辑 / 显示：`scripts/organs/belly_leak.gd`（无 class_name，OrganRig 里 `belly_leak` preload 实例，分身各一份）。`holes`（≤ MAX_HOLES 5，FIFO 替换）存静止腹部局部坐标 ab + 外法线 + `via_gut`；`surgery_open` / `surgery_ab` 手术口。`step(dt, gp)`：活跃弹孔 = via_gut 或 `gp.has_digestive_leak()`；手术活跃 = 开口且 has_digestive_leak；rate = 权重 × HOLE_K 0.30 × 富余^0.75，扣量 ≤ 富余（富余 < 0.01 视为 0）→ `gp.drain_external`。`ammo_leaves_wall_hole(par)`：pistol / smg / rifle / shotgun / sniper 留孔，rubber / beanbag / blunt / foam / bb / stun / taser / fist / melee / water / paint 不留；`par["wall_hole"]` 可显式指定。
- `GutPhysics`：`gut_breached_ever`（hp < 20 时置位，reset 清）、`has_digestive_leak()`（曾穿孔 / 断裂 或 腹腔游离量 > 0.5 ml 或当前有穿孔段）、`force_perforate(id)`、`drain_external(ml)`（先腹腔再按段占比）、`drained_external_ml`、`reset_serial`（OrganRig 发现变化就清孔）。
- `OrganRig`：`apply_ballistic_hit` 末尾 `_register_ballistic_leak`（入口孔 + 贯穿出口孔；弹道命中段非空 = via_gut，总量 > 1500 时命中段 force_perforate）；`register_belly_hole(ab, n_ab, via_gut)`、`clear_belly_leaks()`（`reset_interaction` 调）、`belly_leak_state()`、`belly_leak_emitter(i)`（i = 5 为手术口）。`step()`：`_step_gut_physics` 后 `_step_belly_leak`，`_step_belly` 后 `_sync_belly_leak_fx`（冻结分支只同步显示）。喷口 = `_belly_wall_ab(l)`（l + belly_skin_offset_ab，含颤动）+ 法线 × 3 mm，法线由膨胀腹壁切向有限差分求得。手术口每 0.25 s 轮询 `SurgerySystem.has_surgical_breach()`，中心 `surgical_breach_world()` 每秒最多重采一次，离谱时退回肚脐下前腹壁。
- `SurgerySystem.surgical_breach`：切口提交 / 剥皮瓣 / 取下游离皮瓣置 true，复原清；弹孔冲压只设 cut_open 不设它。
- 节点：首次需要时 `ensure_nodes` 建 6 个 top_level MeshInstance3D（`BellyLeakSpray_0..4` / `BellyLeakSpray_Surgery`，默认层、custom_aabb 5 m、basis = 单位阵）共用静态 `spray_mesh()`，之后只写 uniform（intensity / strength / dir_w / speed / flight / r0 / r1 / time_phase）与位置。
- 已知限制：入口 ab 取自静止腹部椭球命中点（`ballistic_query` 不含膨腹），膨胀时靠 belly_skin_offset_ab 推到外壁；总量阈值只算气 + 液（含腹腔），不含内窥镜气球 / 子宫气球体积；喷出的液体不落地成滩；软渲染下只看大致外观，真机观感待确认。
- 测试：`v0542_belly_puncture_spray_check`（继承 v0535；前提三类、留孔弹药、5 孔上限与流速、1500 残留与腹部回缩、喷口贴壁、手术口高速、复原 / reset 清孔、分身独立、节点 / 网格复用、源码检查）。

### 11.31 腹壁破口高压肠挤出（t201u，0.4.97）
- 判定：`scripts/organs/belly_hernia.gd`（无 class_name，OrganRig `belly_hernia` 实例，分身各一份）。`poll(ml, eligible, breaches)`：> 2500 ml 每 +100 ml（`base_ml` 阶梯）判定一次，p = `chance(ml)` = (ml − 2500)/1500，≥ 4000 = 1；降压时 base 跟降（≥ 2500）；首次具备条件或破口数增加时按当前压力立即判一次。`roll_override` 供测试固定随机数；`punched` = 已为挤出冲过真孔的 `belly_leak` 弹孔 id。
- `OrganRig`：`_step_belly_hernia`（`_sync_belly_leak_fx` 之后，每 0.1 s 轮询）、`hernia_breaches()`（手术腹网真实破口 + 未冲孔且与真孔相距 ≥ 3 cm 的 `belly_leak.holes`）、`digestive_intact()`（= not `has_digestive_leak()` 且没有 via_gut 弹孔，保证与喷水互斥）、`hernia_state()`、`clear_belly_hernia()`（`reset_interaction` 调）。
- `SurgerySystem`：`hernia_breaches()`（每个 `_hole_loops` 洞环 + 开着的直切口两唇；半径 < 2 cm 记 bullet，否则 surgery）、`hernia_punch(world, dir)`（`apply_puncture_hole` 冲 1.1 cm 孔）、`hernia_extrude(b, u)`（同处延长 `h_target` += 0.10 m / 满了延长任一挤出肠袢 / 新开 `_new_gut_pull(hit, ids_override)`，`g.hernia = true`）、`hernia_segments()` / `hernia_loop_count()` / `hernia_ropes()`。`_update_guts` 里挤出肠袢用自己那圈创缘（`h_ids`，拓扑变化 `_hernia_rebind`）求出口 / 系膜锚点，`_hernia_drive` = 隐形手术钳（fed_len 匀速增长、夹点沿外 + 下平滑移出，到长度 `hold_index = -1` 松开）；被真手术钳夹住或回缩中时不驱动。放回 / 放回内脏 / 复原沿用原有删除路径。
- 膨腹跟随：`_belly_shift(p, depth)` = p + OrganRig.`belly_skin_offset_ab`（`belly_active()` 为假时原样返回），只用在 `_update_guts` 的创缘 / 锚点 / 皮肤采样上（所有体外肠袢共用；未膨胀时行为不变）。手术钳拾取 / `_wound_center_world` 仍是未膨胀坐标（膨腹时手术钳与肠袢可能差几厘米，未处理）。
- 已知限制：挤出只出小肠（大肠 / 子宫不挤出）；与手术钳扯肠共用小肠 3 处上限；手术「环切未剥皮瓣」不算破口；新开肠袢的 along 由创口下方可见小肠决定，多处可能相近。
- 测试：`v0543_belly_extrusion_check`（继承 v0411；纯逻辑 + 主角手术切口 / 弹孔 + 分身）。

### 11.32 手术切割预览贴合膨胀腹壁（t202u，0.4.98）

- 现象：膨腹后预览（虚线 / 手柄 / 切口涂鸦）卡进腹壁，落刀射线也打在里层原腹壁。根因：涂鸦着色器只加 strike/drag/dent/拉扯、没有 `belly_skin_offset`；虚线 / 手柄是不带任何形变的 StandardMaterial；射线用的 `_posed_world()` 是没含膨腹位移的蒙皮腹网。
- 显示：`shaders/incision_surface.gdshaderinc::incision_surface_vertex(vtx, nrm, MODEL_MATRIX, lift)`——与 `skin_common` 顶点同一套（`belly_skin_offset(l, 躯干半宽, 0)` + 位移后切平面叉积法线），再沿新法线外浮 lift。`incision_trail.gdshader`（lift 1.6 mm）、`incision_preview.gdshader`（虚线 2 mm；手柄 lift = 0，因为八面体法线是面法线）都走它。躯干半宽来自 `prof_tex`（`SurgerySystem._ensure_profile_params()` 从 `OrganRig.section_profile_params()` 灌一次，bake 后重置）。新增 include 只给这两个着色器用，**不要 include 进 organ.gdshader**（v0480 语句预算）。
- 材质登记：`_make_preview_shader_mat` 建 `_dash_mat` / `_handles_mat` 并 `register_deform_material`（`_bake_if_needed` 里和 `_trail_mat` 一起重新登记），belly_a/b/g/jig 由 OrganRig 同帧推送；每个手术系统绑定自己的 OrganRig，分身互不影响。着色器加载失败时退回原 StandardMaterial。
- 拾取：`SurgerySystem._pick_world()`（`pick_displace_builds` 是调试计数）；凡是「屏幕射线打腹网」都必须用它而不是 `_posed_world()`（测试里有源码断言：除 `_punch_bullet_hole_world` 外不得再出现 `Geom.ray_hit_mesh(_outer, _posed_world()`）。**例外**：`_punch_bullet_hole_world` / `_closest_mesh_hit_world` 的 world_p 来自弹道（静止腹部椭球命中点，不含膨腹），必须继续对未位移腹网求交，否则 t201u 肠挤出出口会偏离弹孔（v0543_belly_extrusion_check 会挂）。`_approx_world_bind_vis` = `_approx_world_bind` + 膨腹位移，用于手柄拾取 / 切割动画刀尖；`_approx_world_bind` 本身保持原样（皮瓣 / 拉扯几何仍用它）。CPU 位移批量版 `OrganRig.belly_skin_displace_world` 必须与 `belly_skin_offset_ab` / 着色器 `belly_skin_offset` 同步改（v0543 有批量 = 逐点断言）。
- 限制：CPU 位移只含膨腹（含 jiggle），不含 strike / drag / fist / navel 等皮肤其它形变（这些只在着色器里作用于预览，拾取面不含）。预览 lift 在极陡的侧腹壁处沿位移后法线，若再叠加拖拽形变仍可能略陷，真机未验证。
- 测试：`v0544_surgery_preview_belly_check`（继承 v0401_check 取床 / 手术入口）。着色器编译用 `xvfb-run -a godot --path . --rendering-driver opengl3` 加载材质即可看到 SHADER ERROR（已用故意写错的着色器验证过能报错）。

### 11.33 非网格穿孔皮肤弹孔贴图（t204u，0.4.99）

- 贴图：`assets/props/skin_bullet_hole.png`（自绘，非第三方素材；中心深色创口 + 凝血缘 + 擦伤圈 + 血晕，边缘柔和淡出）。
- 逻辑 / 显示：`scripts/organs/skin_bullet_marks.gd`（OrganRig `skin_marks`，分身各一份）。`marks` 存皮肤网格三角形绑定（mi / i0..i2 / 重心坐标 / 尺寸 / 弹道方向 fd）。`OrganRig.apply_ballistic_hit`：腹部命中未冲出真孔 → 入口贴图，贯穿且出口未冲孔 → 出口贴图；没命中腹部椭球但打在身上 → 非腹部皮肤贴图。只对 `BellyLeakScript.ammo_leaves_wall_hole(par)` 为真的弹药贴。`punched.entry/exit` 为真（特写 + 弹孔贯穿）不贴。
- 每帧 `OrganRig._update_skin_bullet_marks()`（`step` 里 `_update_props` 之后）：`_skin_posed_visible` = 蒙皮 + `belly_skin_displace_world`；外法线按 fd 定向；距 `SurgerySystem.hernia_breaches()` 真破口 < 2.5 cm 隐藏；网格被手术替换后按上一帧位置 `skin_locate(..., use_ray=false)` 重新绑定。`reset_interaction` 调 `clear_skin_bullet_marks()`。
- 测试：`v0545_skin_bullet_mark_check`（继承 v0401）。

### 11.34 子宫气球断面 / 导管跟随 / 巨胀防穿腹壁（t198u、t199u，0.4.100）

- 断面：`cross_section_view._rebuild_copies` 为 `UterusBalloon/BalloonTip`（kind `uterus_balloon`）与 `UterusBalloonTube` 各段（kind `uterus_balloon_tube`）建拷贝，横 / 冠状拷贝同步 `_mark_balloon_copy`；`_copies_stale` 在气球晚于首次建拷贝出现时补建。`section_cut/cap.gdshader` 新增 `balloon_inflate` / `balloon_thick`，气球拷贝巨胀时套 `uterus_inflate_offset`。
- 导管：`uterus_balloon_tool.tube_points()` 以气球尾端 `tip + back * radius` 为起点；尾端在阴道口外侧（或脱垂未 caught）时整根在体外向后延伸；进入后经阴道口穿出下垂；巨胀时仍从宫颈锚点出发。
- 防穿腹壁：`organ_rig._fit_uterus_in_belly` 在 `_uterus_ellipsoid` 末尾调用，`_ub_violation` 用 `posed_surfaces_world` 蒙皮后的皮肤 + `belly_skin_offset_ab` 建前 / 侧包络（本格优先，邻格取最小），`UB_SKIN_MARGIN = 0.016`。皮肤网格是骨骼蒙皮的，采样必须用蒙皮后坐标。
- 测试：`v0538` 射线法检查 1000–5000 ml 子宫外壁到膨胀腹壁 ≥ 12 mm。

### 11.35 腹部中弹喷水卡顿优化（t205u，0.4.101）

- **剖析**：`tools/profile_belly_leak.gd`（`timeout 280 godot --headless --fixed-fps 60 --path . -s res://tools/profile_belly_leak.gd`）。腹部膨胀 4000 ml + 3 处弹孔时，持续喷水每帧 OrganRig.step 约 98 ms（真实帧均值 102 ms），其中 `_update_skin_bullet_marks` 占 72 ms；其余（`gp.step` / `_push_gut_press_windows` / `_step_belly_leak` / 腹部着色器 uniform / 喷水节点同步）合计只有约 3 ms，喷水着色器 / 节点本身不是 CPU 瓶颈（无头无法测 GPU 填充）。
- **根因 1（持续卡顿）**：0.4.99 的皮肤弹孔贴图每帧、每个贴图调用 `_skin_posed_visible(mi)` 两次（`_skin_mark_surface` 一次、算法线一次）。它对整张皮肤网格（15.8k + 14.5k 顶点）做 GDScript 蒙皮拷贝 + `belly_skin_displace_world` 整网位移循环，只为取贴图绑定的那 1 个三角形。腹部膨胀时位移循环约 13 ms/网格，所以 3 个贴图 ≈ 72 ms/帧，贴图越多越卡（最多 16 个）。**修复**：新增 `OrganRig._skin_tri_visible(mi, i0, i1, i2)`，只蒙皮 + 位移 3 个顶点（公式、宫体顶升实例变换、权重为 0 的回退与整网版逐项一致，v0545 断言两者误差 < 1e-4 m）；`_skin_mark_surface` 把 3 点结果存进 `m["tri"]`，`_update_skin_bullet_marks` 直接复用，不再算第二遍。每帧 72 ms → 0.1 ms。
- **根因 2（开枪那一帧顿一下）**：`skin_locate` 每次（入口 + 出口各一次）对两张皮肤网格整网蒙皮 + 位移 + 逐三角形 Möller–Trumbore（约 5.7 万个三角形）≈ 55–60 ms / 枪，首枪还要现读 `surface_get_arrays` 并创建 16 个贴图节点（首次 72 ms）。**修复**：`_skin_posed_visible` 的膨腹位移结果按「蒙皮版本 + 膨腹参数 + 颤动 + 躯干参考系」缓存（`_skin_vis_cache`，同状态下入口 / 出口 / 多网格只算一次）；Möller–Trumbore 内联进循环；皮肤网格顶点 / 权重 / 索引缓存 + 弹孔贴图节点 / 材质在就绪后分 3 帧预热（`_prewarm_skin_step`，节点保持隐藏）。每枪 ≈ 55 ms → ≈ 26–33 ms，首枪 72 ms → ≈ 40–46 ms（剩余主要是姿态变化后必须重算的整网蒙皮 + 位移 + 射线扫描）。**没有**用 ref 距离裁剪射线三角形：测试和部分调用方传的 origin 离皮肤很远（v0545 胸口用例）。
- **根因 3（打开「肠段状态」面板时）**：`drain_external` 每帧 `segments.changed.emit(-1)`、各段压力 `set_value` 每帧 `changed(id)`，`hud._paint_gut_seg_cell` 每次对 76 个方块各新建 3 个 `StyleBoxFlat` 并 `add_theme_stylebox_override`。实测 HUD 里任何 theme override / StyleBox 属性变化都会触发一次 THEME_CHANGED 通知，≈ 4.7 ms（同一个 Button 放在 HUD 外只要 0.02 ms），所以一个方块 ≈ 14 ms，整盘 ≈ 2 s / 次，面板打开 + 喷水时几乎卡死。**修复**：`changed` 只记脏位；`_process` 里每帧最多花 `GUT_SEG_BUDGET_US`（2 ms，至少刷一个）刷脏方块，余下的下一帧接着刷；每个方块 3 个 StyleBox 只建一次，之后在 `begin/end_bulk_theme_override` 里原地改属性（一次通知）；颜色量化到 1/64、阴影 alpha 量化到 1/32，签名（颜色 / 边框 / 阴影 / 文字 / tooltip）不变就跳过。面板打开 + 喷水的真实帧从无法完成降到均值约 19 ms（面板关闭约 10 ms）；一次通知 4.7 ms 是 HUD 主题的固有开销，要彻底消除需要改成不走 theme 的绘制（例如 ColorRect 底 + self_modulate），没做。
- **没改**：喷水泄压规则、流速公式、肠挤出（`belly_hernia`）、喷水着色器 / 节点（6 个复用射流，只改 uniform）、`organ.gdshader`（v0480 语句数不变）。
- **测试**：`v0542` 新增 `_check_perf`（3 个贴图 + 喷水每帧 CPU < 12 ms，修复前 ≈ 75 ms）；`v0545` 新增 3 顶点蒙皮与整网版一致性断言。回归 `v0543`、`v0480`、`ballistics_check`、`v0535`、`v0537`、`v0544` 通过。
- **未做 / 后续机会**：无头环境测不了 GPU，喷水半透明射流的片元开销（6 条 × 8×24 的管、5 次 vnoise、alpha 混合）只做了静态分析，没有实机帧时间；开枪那帧仍有约 26–33 ms（可改为顶点→三角形邻接表 + 射线附近顶点预筛，或放到 WorkerThreadPool）；`_push_gut_press_windows` 每帧约 0.45 ms（4 张 Image 重建，可只在压力窗口变化超过阈值时更新）；`drain_external` 每帧对各段 `_recompute_pressure` 会触发 `changed`。

### 11.36 内窥镜电击 / 钻孔（t206u，0.4.102）

- 数据（`gut_physics.gd`）：段记录新增 `spasm`（痉挛 0..1，τ = `SPASM_TAU` 0.9 s）、`shock_boost`（蠕动增强，τ = `SHOCK_BOOST_TAU` 6 s），在 `_substep` 第 4 步衰减；`peri_factors(p, hp, boost)` 算 `peri_amp` / `peri_speed`（低血量、电击都加强，钳 0.15..4 / 0.5..4）。`apply_shock(id, s, V)`：半径 `shock_range_m(V, 中心段 fluid_ml)`，按段到 s 的弧长距离线性衰减施加 `shock_damage(V)` / `spasm_strength` / `shock_boost_amount`，走 `_apply_damage_thresholds`；`last_shock` 记录。`drill_damage`（`DRILL_DPS` 22，hp 不低于 RUPTURE_HP + 0.5）、`drill_through(id, s, ang)`（extra `perf_s` / `perf_ang` / `drilled` → `force_perforate`）。`gut_segments.reset` 也清 spasm / shock_boost。
- 显示（`organ_rig.gd`）：`_push_gut_spasm(dt)`（`step` 里 `_step_gut_physics` 之后）按肠管类别把 spasm > 0.02 的段并成 along 区间写 `gut_spasm`（x/y 区间、z 强度、w 相位 42 rad/s），没有痉挛后写一次 0 就停；organ_meshes 按 `organ_kind`，`_organ_mats` 里的体外肠袢按贴图名推断类别（同 `_apply_gut_press`）。`_shock_peri_boost()` 加快 `_peri_clock`、放大 `peri_amp` uniform。穿孔孔位 `gut_perf_s(r)` / `gut_perf_dir_of(r, tn)`（贴图第 1 行与创缘网格共用），`gut_wall_angle(s, world_dir)` 用 `_frame` 近似把世界方向换成绕切线的角度。
- 着色器（`organ_vertex.gdshaderinc`）：gut_press 采样改 `.rgb`，蠕动 k ×(1 + 0.9·b) + b·0.3·两倍速波，k 钳 0.9；`gut_spasm` 抽搐块。共 +3 条语句（1264 / 1315）。
- 内窥镜（`endoscope_mode.gd`）：`TOOL_READY` 电击 / 钻孔为 true；`wall_aim()` 把管腔当圆管（路线半径 × `_pressure_swell_k`），视线距离 = R / sinθ 钳 3 mm..`AIM_RANGE` 6 cm，返回 sid / 路线弧长 / 世界点 / 径向。`set_shock_voltage`、`fire_shock`（按下立即放、按住 `SHOCK_INTERVAL` 0.6 s 重复）、`_tick_drill`（换段 / 松开 `_reset_drill`）、`drill_progress()`。特效 `_build_tool_fx`：`ShockZap`（镜头前 4 mm 四边形）、`DrillLaser`（6 边无盖圆柱，变换拉伸）、`DrillHotSpot`（公告板四边形）共用 `shaders/endoscope_tool_fx.gdshader`（mode 0/1/2，unshaded add、不测深度），PROBE_FX_LAYER，`_update_tool_fx` 只写 uniform / 变换；放电时临时调高探头灯能量并偏蓝，结束复原。`_shutdown` → `_reset_tool_fx`。
- UI（`endoscope_ui.gd`）：`voltage_box` / `voltage_slider`（HSlider 10–300 步进 5，`set_voltage`）只在电击模式显示，位于触发键上方，`_hide_tool_extras` 退出时隐藏；钻孔按住时触发键显示百分比。
- 已知限制：瞄准点是圆管近似，不做真实射线求交（肠袢弯折、气球、撑开不精确）；孔朝向用躯干帧近似换算到静止网格；电击液体量只看中心段；痉挛窗口每种肠管一个（同时电两处时合并成一个区间）；断面图拷贝不显示痉挛；体外肠袢碰撞半径不含痉挛；真机观感未验证。
- 测试：`v0546_endoscope_shock_drill_check`（继承 v0540）。

### 11.37 电击不断裂 + 断裂 / 穿孔段充气灌肠计入腹腔（t208u，0.4.103）

- 电击：`GutPhysics.apply_shock` 对范围内每段 `hp = max(hp − dmg·k, min(hp, SHOCK_HP_FLOOR))`，`SHOCK_HP_FLOOR = 1.0`；之后仍调 `_apply_damage_thresholds`（hp < 20 穿孔，hp ≤ 0 才断裂，电击到不了）。子弹 / 超压 / 钻孔不受影响。
- 注入：`GutPhysics.inject` 返回值新增 `cavity_gas` / `cavity_fluid`（本次直接进腹腔的量）。断裂段（`ruptured`）：全部请求量加到 `cavity_gas_ml` / `cavity_fluid_ml`，段内不留，置 `gut_breached_ever`，revision+1。穿孔段：注入并按容量钳制后，比例 `clampf(PERF_LEAK_BASE 0.30 + PERF_LEAK_K 0.50 × pressure/100, 0.30, 0.80)` 从刚注入的气 / 液中转入腹腔，然后重算压力。吸出（`extract`）不变。
- 邻段扩散进断裂段仍被 `_blocked` 挡住（扩散不会自己流进断裂段）；扩散进穿孔段的量仍留在段内，按原泄压速度漏。内窥镜充气 / 灌肠只注入探头所在段，走上述规则。
- 喷水 / 挤出：两者都读 `total_contents()`（含腹腔池）和 `has_digestive_leak()`，断裂 / 穿孔本来就满足泄漏前提，所以行为一致。
- 测试：`v0546_endoscope_shock_drill_check` 末尾 `_check_t208u`。

### 11.38 肠管膨胀散开：A 膨腹按中心线 + C 净空软夹紧（t207u 分析 / t210u，0.4.104）

- **问题**：小肠是一层静态网格，相邻肠袢表面只隔 1.2–1.6 mm（中心距 11–14 mm）。压力扩张沿 CUSTOM0.yzw 把管子撑粗（压力 100 → 半径 ×1.55，探头段 ×1.88），间距不变；膨腹位移原来在顶点上求值，只把管子拉扁（z 最多 ×2.5），不改变「谁穿进谁」。
- **A（`OrganRig.gut_spread_center`，默认开）**：`organ.gdshader` 在 `organ_pre_vertex_ax` 前取截面中心 `gc = VERTEX - CUSTOM0.yzw`，扯直段（`gut_pull_eval` 的 kg）按 kpc 混回顶点；`organ_offsets(l, lc, nrm)` 新增参数 lc，肠分支 `belly_gut_offset(lb, organ_torso_profile(lb.y))`，`lb = gut_spread.x > 0.5 ? lc : l`。整圈同一位移：圆管保持圆形，肠袢中心间距随腹腔扩张。CPU 镜像本来就在中心线上求值（`GutRoute._apply_belly` → `belly_gut_offset_world`），所以路线 / 内窥镜路径 / 气球 / 扯肠锚点与肠壁更一致，不用改。断面拷贝（`section_cut` / `section_cap`）同式取中心，`cross_section_view._deform_keys` 拷 `gut_spread`。路线细管（`gut_route.gdshader`）传 l（旧行为）。
- **C（`OrganRig.gut_spread_clamp`，默认开）**：`organ_vertex` 压力扩张 `ks = clamp(gp.x·(1+sdw), 0, 1.2)`，开时 `ks = smooth-min(ks, ka)`（软膝 `GUT_CLAMP_SOFT` 0.04），`ka = gut_clear_tex.r × 1.5`（`hint_default_white` = 不夹紧）。`OrganRig.refresh_gut_clamp()`：
  - 邻居表 `_gc_build_pairs`（每条路线一次，约 3000 个有向对）：空间网格 2.5 cm，静止中心距 < (Ri+Rj)·1.9、弧长 ≥ 3 cm、静止表面间隙 ≥ 0.6 mm（回盲部等设计相接处跳过），只留对方肠袢上局部最近的节点。节点半径 = 网格 |CUSTOM0.yzw| 在该 along 附近的最大值（`_gc_build_radii`）。
  - 需求 = `_gut_press_img` 的 r（含红肿）×（1 + scope_dil），与着色器同式；被扯出（`gut_eat`）/ 扯直（`gut_pull` 的 [lo−tail, hi+tail]）的 along 不参与。
  - 每对：gap = d − Ri − Rj − 0.6 mm（A 开且膨腹时 d 用膨腹后中心，即间距增益）；放得下时允许 = (gap − Rj·kj)/Ri，放不下时按需求比例分 gap。写每种肠管 1024×1 RGBA8 贴图，`_apply_gut_clear` 绑到肠材质（与 gut_press_tex 同路径，GutRope 共用小肠材质）。
  - 事件驱动：压力窗口 / `set_gut_eaten` / `set_gut_pull` / 探头段变化（`EndoscopeMode._push_scope_dilate` 调 `mark_gut_clamp_dirty`）/ 膨腹比例变化 > 1% 时置脏，`_step_gut_spread`（`_step_belly` 末尾）最多 10 Hz 重算。headless 夹紧时约 4–5 ms，无压力时 < 0.1 ms，不重建网格。
  - 内窥镜：`_content_targets` 把压力 × `gut_swell_clamp_ratio(sid)`（该段允许 / 需求的最小值，C 关 = 1）再进 `lumen_metrics`，管腔半径 / 液面 / 展平与夹紧后的肠壁一致。
- **开关 / 回退**：
  - 设置面板「腹部膨胀（测试）」下面两个开关：「肠管散开（A：膨腹按中心线）」`GutSpreadA`、「膨胀限位（C：碰邻肠即停）」`GutSpreadC`，写 `OrganRig.gut_spread_center` / `gut_spread_clamp`（static，全局所有身体，不存档，重启回到默认开）。要改默认值只改 organ_rig.gd 里这两行。
  - 关 = 着色器 uniform `gut_spread` 对应分量为 0，走与 0.4.103 完全相同的表达式（`lb = l`、不夹紧），`gut_swell_clamp_ratio` = 1。uniform 默认值本身就是关，没写过 gut_spread 的材质保持旧行为。
  - 整体回退：附注标签 `pre-gut-spread`（指向 0.4.103 `aa0aae7`）。只看旧版：`git checkout pre-gut-spread`；在主干上撤销：`git revert <0.4.104 提交>` 后推送，再按第 4 节重新打包。
- **实测**（`v0547`，小肠抽样 3531 顶点，全消化道压力 100，穿入别的肠管 > 0.5 mm 的比例 / 最大深度）：两开关全关 49.0% / 11.4 mm；只开 A：膨腹 0.5 → 15.7%，1.0 → 4.6%；只开 C（不膨腹）0.3% / 6.2 mm；A + C：膨腹 0.5 → 1.0% / 6.0 mm，1.0 → 0.7% / 3.2 mm；静止 0%。
- **代价 / 已知限制**：organ.gdshader 展开语句 1264 → 1274（上限 1315），varying 仍 9，无新灯。C 开时，膨腹小（总量少）而单段高压的小肠会被明显限住：单段压力 100、邻圈不胀时扩张只剩约 20%（内窥镜管腔同比例变小）；腹部胀起后 A 让出空间，限制自动放宽。中心用静止径向（未随骨骼旋转），大幅弯腰时中心有几 mm 误差；只改了膨腹位移，子宫气球挤肠（`uterus_gut_push`）仍是逐顶点；残留少量 < 6 mm 穿入（局部最近节点近似、结肠袋）；真机效果与耗时未验证。
- 测试：`v0547_gut_spread_check`（继承 v0535；着色器预算 / 源码、设置开关、A / C / 全关穿模对比、单段夹紧与贴图、内窥镜比例、开关全关 = 旧 uniform、不重建网格）；`v0537` 的源码断言改为 `belly_gut_offset(lb, …)`。

### 11.39 膨腹皮肤缺块与子宫气球叠加性能（t223u，0.4.105，vc148）

- **已确认的开孔路径**：阴道互动腹部预设临时开启全局透视和 18 cm 局部球。旧版关全局窗口后，`xray_hole` 仍取局部球与全局窗口的较大值。内窥镜自身没有开启这个球。现在预设传 `needs_xray=true`，关透视时向皮肤主通道和 fade 都写半径 0，保留弹道特写的独立球。主通道保持 ALPHA_SCISSOR，fade 不写深度。皮肤顶点世界 / 腹部坐标及椭圆除法显式 highp，腹底下垂改为正序 smoothstep，避免反序边界的未定义行为。
- **网格**：`vulva_flaps` 原来每次软体提交都会清空皮瓣、前庭表面，入口撑开时还会重建整个 Dress 和手术挖空版。现在首建时声明动态更新，之后用 `surface_update_vertex_region` 更新非压缩位置流，皮瓣和前庭还同步八面体法线 / 切线。手术改变遮罩时才重建挖空索引。保留逐次物理解算。躯干剔除余量至少 0.30 m，只防整实例误剔除。无头无法确认矩形缺块究竟由哪一项引起，也不能验证真机动态蒙皮缓冲区。
- **性能**：旧版颤动长度参与皮肤缓存键，膨腹渐变反复整网蒙皮、每三角 7 点采样。现在先更新当帧腹部参数，再按躯干姿态缓存蒙皮外壳（高度 5 mm × 角度 0.05 rad）。同姿态膨大期包络最多 10 Hz，回缩优先防穿。体内拟合按体积、源中心、宫颈与包络版本号缓存，颤动按前壁外推量平移，脱垂仍逐次计算。首次建壳、换姿态和持续充放气仍可能有耗时峰值。
- **测量**：`tools/profile_balloon_stack.gd`，Linux headless 固定 60 fps，3000 ml + 60 段肠内充气，0.4.104 与本版前 24 帧平均 1206.53 → 39.83 ms，P95 1337.44 → 74.98 ms，OrganRig.step 1182.670 → 11.608 ms。后续 120 帧平均 24.98 ms，开内窥镜 50.72 ms，保留内窥镜撤掉气球 45.92 ms。手动分项肠管净空 0.515 ms/帧，保留原有脏标记和 10 Hz 上限。
- **验证**：`v0548` 覆盖腹部预设、透视关、肛门内窥镜并用、颤动和四组肠壁抽样。60 fps 下 90 帧为 1.5 秒，10 Hz 上限 15 次，实测 13 次。沙箱外跑 `xvfb-run -a /home/box/bin/godot --path . --rendering-driver opengl3 -s res://scripts/tests/mobile_xray_check.gd`。真机室外站立强膨腹，切腹部视角与透视、开关内窥镜、充放气、移动机位并复查手术切口和入口软体。

### 11.40 内窥镜横屏布局与调试角标、膨腹透视暗斑（t238u / t240u，0.4.106，vc149）

- HUD 默认在右上方显示两行状态，每 0.22 秒采样 `Engine.get_frames_per_second()`，以其倒数显示平均每帧毫秒数，并显示版本、模式、透视和 `OrganRig.last_step_usec`。角标不接收输入。设置写入 `debug/status_overlay`，旧存档缺少该字段时默认开启。全屏探头或探头窗拖至角标位置时让出画面。
- 内窥镜进入及续用时，接管自用环绕相机的路径共用现有腹部预设的目标和方向，距离 0.46 m。目标以腹部坐标保存，随姿态移动。第一人称与载具中的使用及分身观察继续沿用原有相机接管条件。
- 监视器内分开显示肠段、拖动、插入深度和体内气液统计。统计区在底部自动换行。功能键在前进键上方横排，抽气、抽液、电压和气球调节与前进并列，触发与后退并列。
- 主 HUD 提示让出站立模式入口，右上角标让开载具交互键，插入调试让开探头小窗和工具，阴道断面图下移至角标下方。打开设置时暂停显示探头浮窗和控制键，关闭后恢复当前会话。触屏层继续负责划屏，体内模式用不到的走路按键隐藏。
- 无头检查用 `v0549_endoscope_ui_hud_check`、`v0476_endoscope_mobile_ui_check`、`v0538_uterus_balloon_check`、`surgery_check`，串行均为 `fails=0`。聚焦测试另查全屏探头和 1280×720 下的 2 倍 UI 缩放。真机横屏下的字体、安全区、触控和默认取景待确认。

**t240u 膨腹透视窗两侧暗斑**

- §11.39 处理的是关闭透视后的局部球残留。这次截图中透视开启。皮肤主层双面绘制，前腹壁被 ALPHA_SCISSOR 裁开后，未被脏器遮挡的视线可落在皮肤背面。旧 `skin_surface` 将透视背面统一设成暗红 (0.32, 0.09, 0.07)，没有最低亮度。fade 只画正面，中心透明度高，无法遮住后面的暗色。与截图的颜色、位置吻合，归因把握中等，尚未在真机分层验证。
- `OrganRig` 给主层和 next_pass 同步膨腹参数。两层共用顶点位移和形变后的窗口坐标，法线按梯度重算并校正切线。未找到投影专用的位移旁路。皮肤 AO 为 1，场景未开 SSAO。手术袋透视时 alpha 为 0.32，脏器和手术壁都禁收阴影。保留投影、开孔、手术袋和 fade 混合规则。
- 将背面处理从共用采样函数移至主层。仅透视开启时，腹部高度带内的背面随膨腹半宽 10–13 cm 渐入暖色、低光自发光并减弱外皮法线贴图。半宽来自 `belly_params`，只用 `belly_b.w` 会在充气 3% 时就达到最大效果。无新增网格或逐帧更新。
- `mobile_xray_check` 无头检查共用位移、开孔、背面底色及材质参数。有显示时另在无光封闭球壳上用强膨腹和真实 fade 采样左右两侧，以关闭透视作对照。沙箱外用 OpenGL3 跑该测试和 `fix_check`。真机按室外站立、横屏内窥镜、透视开、逐步充放气复验，转动镜头检查腰侧、切口和背面颜色。若仍有暗块，逐层隔离 fade、手术袋及方向光阴影，确认实际贡献后再调整。

### 11.41 Android 膨腹竖条（t246u / t247u，0.4.107，vc150）

- 0.4.106 透视关时仍有屏幕竖条露出肠管，转动相机时沿腹壁扫过。该特征与移动端分块渲染或深度异常相符。没有真机 GPU 捕获，无法确认分箱和绘制阶段是否产生不同顶点。常规 AABB 剔除作用于整个实例，单独不能解释条带。旧 fade 在双窗关闭时本应丢弃全部片元，暗区来源也未证实。
- `OrganRig._build_skin_widths` 按原截面高度范围一次采样 20 点，写入 `skin_grid` 和五个 `vec4`。皮肤主层、fade、切口预览和涂鸦共用 `skin_deform.gdshaderinc` 的连续分段线性插值与变形法线。皮肤透视片元继续用 RGBA8 剖面和椭球兜底。击腹固定 4 项，手术拉扯固定 23 段并过滤无效段。皮肤与贴皮顶点调用链不采纹理，无按剖面或拉扯点数提前结束的循环。
- 场景里 PurpleDress、Skin、皮瓣和前庭的模型缩放为 (1, 1, 1)。坐标和位移按 highp 计算，线性逆有行列式保护，法线按逆转置变换。半径、归一化和幂函数作退化保护，主层与 fade 共用位移。保留动态骨骼 AABB，实例剔除余量至少 0.6 m，覆盖挖空版、手术壁、腹腔和预览。没有新增逐帧网格更新。
- fade 使用同一实例的 `next_pass`。腹窗强度与有效局部球半径都 ≤ 0.001 时解绑，任一开启时恢复，手术腹网在关闭时复制也能恢复。保留 `ALPHA_SCISSOR_THRESHOLD = 0.5`、双面和原深度写入，保证近裁、伤口、肛门开孔和透视背面。关闭透视时仍可能有其他开孔，不按透视开关替换为单面全不透明材质。
- `v0550_check` 查顶点调用链、半宽插值与手术副本，`mobile_xray_check` 查双层和顶点源码，`v0548_balloon_stack_perf_check` 查真实皮肤材质开关与剔除余量。脏器预算 1274/1315 条语句，9/9 个 varying。
- PM 在沙箱外用 OpenGL3 跑 `fix_check` 和 `mobile_xray_check`。Android Mobile Vulkan 待真机确认。按原横屏观察机位，透视关、无局部球，从零逐步膨腹至最大，近距离环绕并充放气，检查竖条、暗带及露肠。再切透视、局部球、手术预览和拉扯，检查开孔、背面及还原。若复现，记录机型、GPU / 驱动、分辨率和渲染比例，抓帧对照皮肤深度与颜色覆盖。

### 11.42 已知限制 / 下一步（原 12.6）
- 模型是占位几何（插入管、先端部、立式显示器）；用户之后会要求做真实模型。
- 位置文字：盲肠没有单独段名，用「大肠起点 3 cm 内 = 盲肠」近似；回盲部节点显示「回盲部」/「回盲部1」（肠段矩阵名）。没有进盲肠囊底 / 阑尾。
- 张嘴是唇骨 + 牙齿 / 舌头骨平移近似（没有下颌骨 / blendshape，t145u 起牙齿舌头跟着动）；牙齿网格上下切缘在静止时互相重叠约 10 mm，张嘴后牙缝只有约 6 mm，而口腔路线中心线（头骨局部 y≈-10 mm）比牙缝中心（≈-15 mm）高约 5 mm、管径 7.8 mm → 插入管穿过牙齿时仍与上牙切缘有约 0.6 mm 的最近距离（会有少量穿插）；真要消除需要把口腔路线节点下移约 5 mm 并加大张嘴量（v0490 打印该最近距离）。
- 体表鼓包用躯干截面椭圆近似（骨盆以下截面数据截断），只作用在皮肤着色器（不含外阴柔体 / 手术壁材质）。
- 插入管体内段沿静止路线（只跟蒙皮），远离尖端处约 1.5 cm 一个中心线点，小肠急弯处管子可能切角；没做肠袢被推着延展（结袢）。
- 关口是在路线段交界的一个点上，括约肌本身没有单独的收缩形变（「收紧」靠挤压球 + 画面圆环表达）。
- 断面图拷贝没写 `scope_*`，断面里看不到内窥镜撑开。
- 使用对象：受控角色自己或第一人称近距离对准的分身（t170u，见 11.18）；分身被附身 / 删除 / 死亡时会话结束。
- t147u 保持中（held）与肛门球 / 球杆同时用会共用 `set_anus_insert`，互相覆盖（未处理）；held 时显示器画面只在显示器在主相机视野里才隔帧刷新。显示器屏幕也带鱼眼（t146u，见 11.14）。显示器是占位几何。
- 阴道插入（t124u）：子宫脱垂 / 摘除时直接禁用（没有沿脱垂柔体模型走的路线）；宫腔「壁距」用宫腔网格抽样（每 24 个顶点 1 个）+ 15° 锥近似，宫角很窄的地方可能偏大几毫米；顶壁是尖端球的径向推开（t132u 见 11.9）；输卵管里的撑开靠插入管折线 12 点（宫颈前 1.5 cm → 尖端）+ 尖端球；卵巢只是被尖端球顶凹，不会整体移位；阴道段插入管沿路线中心，不随阴道互动里的支点平移。
- 真机未验证（Mobile 下的 SubViewport 性能、探头画面亮度、FP16、震动）。本机没有 Vulkan，`xvfb-run ... --rendering-method mobile` 会回退到 OpenGL 兼容渲染（llvmpipe）；在那里着色器（含 256 点插入管、肛门内侧杆分支）能编译。Mobile 渲染器本身没跑过。

### 11.42 移动膨腹闪烁与第一人称急停露颈（0.4.108，vc151）

- BellyJiggle 原有 240 Hz 子步和椭球幅值限制。世界系弹簧转入腹部局部系时，急转会让位移在相邻帧跨越椭球两侧。旧版 40 ms 合成急转实测单帧约 27 mm。阻尼比从 0.32 提到 0.65，局部输出指数平滑，每秒最多移动 0.12 m，随收腹重新约束到当前椭球。OrganRig 单独传入晃动的真实帧间隔（内部最多 100 ms），其他模拟保留 50 ms 上限。手动插值的 Body 使用当前骨架变换。沿用原皮肤半宽、腹部 uniform 和网格。
- 第一人称松开冲刺时身体后移量从 18 cm 回落到 2 cm，眼点和跑姿分别过渡。原水平前距与头骨球距不能保证低头时颈部在画面外。PlayerController._clear_fp_neck_frustum 用颈骨至头骨线段和 75 mm 半径近似颈部，在物理、输入和渲染更新后按实际视锥求水平前推量，不写回平滑眼点。保持原头发图层、皮肤裁剪球和 near。
- v0551_check 覆盖 15–120 FPS 急起、急转、急停、CPU 皮肤位移、材质同步和第一人称视锥。无头几何检查不能验证 GPU 像素覆盖。Android Mobile 待真机确认，重点检查最大膨腹时 25–30 FPS 连续转向、第一人称低头跑停和转头，以及切换观察、手术和内窥镜。

### 11.43 内窥镜跟随与观察模式膨腹惯性（t250u，0.4.109，vc152）

- PlayerController 在物理步移动并应用骨骼姿态，渲染帧以优先级 -10 手动插值 Body。OrganRig 在 0 更新腹部，EndoscopeMode 在 5 更新探头，最后统一提交脏器参数。顺序本身正确。旧 GutRoute 仍无条件读取物理插值缓存，且 GutRoute / EndoscopePath 只按帧号缓存世界点，同帧早读会保留旧姿态。
- OrganRig 与 GutRoute 共用 interp_xf，关闭物理插值时直接取 global_transform。腹部形变完成后使路线缓存失效，内镜更新前重新采样路径。入口、管线、探头、SubViewport 相机共用此姿态，保留相机后退与关口净空、原有管线 custom_aabb 和静态网格。未改着色器。
- PlayerController 已将环绕角速度同时传给乳摇和腹部。原腹部平衡点偏移经过增益及平滑后较弱。BellyJiggle 随膨腹程度增强环绕输入并扩大横向和竖向平衡点范围，保持 240 Hz 子步、0.65 阻尼、椭球限幅和 0.12 m/s 输出限速。
- 串行无头 v0552_check、v0551_check、v0549_endoscope_ui_hud_check、v0500_endoscope_follow_camera_check、v0478_endoscope_clearance_check、v028_check 均 fails=0。v028 改用项目与导出版本一致性及版本码下限，解除旧 0.2.10 / vc12 断言。v0552 在满膨腹、持镜冲刺转向时提前读取缓存，帧末核对 16050 个体内管线采样、入口、探头、镜头及 CPU 腹壁前缘估算，最大同步误差低于 0.1 mm。环绕横向峰值约 10 mm。
- PM 在沙箱外补跑 OpenGL fix_check。无头几何验证不覆盖 GPU 像素、深度闪烁或显示器刷新效果，Android Mobile 跑动急转与观察环绕待真机确认。

### 11.44 膨腹晃动、腹壁泄压、直肠喷射与切口预览（t251u，0.4.110，vc153）

- 皮肤、肠道和预览着色器已有 belly_jig 位移，OrganRig 在位移或材质集合变化时写入。旧增益 0.55、阻尼 0.65、限速 0.12 m/s 及厘米级小限幅叠加削弱输出。现用增益 1.15、阻尼 0.34、限速 0.32 m/s，三轴限幅 33/36/30 mm，提高观察环绕驱动。保留 240 Hz 子步、锚点滤波与局部平滑。25/30 FPS 冲刺急转峰值约 30 mm，连续翻转 0 次，观察模式横向约 29 mm。
- BellyLeak 的富余量改用总量减 500 ml，单步最多扣除富余量。原先所有朝向都能泄压，手术背侧坐标还会回退到前壁。现在按静止外法线 n_ab.z > 0 激活、放置喷口。背侧弹孔仍保留供疝出判定使用。
- 原先直肠末段压力没有对应喷射显示。各 OrganRig 读取 rectum 最末段，压力比例 0.85 至 1.0 平滑增强。使用 anus_world() 与肛管轴反向，共享静态抛物线管网格，材质和显隐独立，复原清零。仅做视觉反馈，不额外扣除肠内容物。
- 切口虚线和涂鸦在绑定空间及着色器重复抬高，手柄原先没有向外抬升。着色器路径改为仅沿变形后法线抬高，虚线 2 mm、涂鸦 1.6 mm、手柄中心 5 mm。新登记材质立即同步膨腹参数，早于半宽表登记的材质延迟补绑。拾取仍使用膨胀后的 CPU 表面。
- 串行无头 v0553_check、v0552_check、v0551_check、v0544_surgery_preview_belly_check、v0542_belly_puncture_spray_check、v0480_mucosa_budget_check、surgery_check、v0447_check、v0537_belly_inflation_check、v0538_uterus_balloon_check 均 fails=0。两个 gdshader 仅更新注释，organ.gdshader 未改，展开 1274 条语句。PM 在沙箱外补跑 OpenGL fix_check，Android Mobile 晃动、创缘深度与喷射显示待真机确认。


### 11.45 面部骨骼表情分析与测试（t254u，0.4.111，vc154）

- **分析**：Blender 4.5.18 副本复查 — 形态键 0；面部骨齐全且 Head/Mouth 有权重；无独立下颌。报告见 notes/wip/gb73/rig_analysis.txt。**GLB 未改**（sha256 65e0a8ec…）。
- **控制**：scripts/face_expression.gd 挂在 SoftLoco，于 SoftSecondary 之后驱动；预设中文：平静、待机微表情、微笑、皱眉、疼痛、喘息、惊讶、眨眼。
- **入口**：顶栏「互动」→「表情测试」。张嘴滑条 0–1；手部：自然/半握/握拳/张开（肚脐点刺时手部锁定让路）。
- **协调**：内窥镜 set_external_mouth 与表情/滑条取 max；眨眼仍走 SoftSecondary.blink_now。
- **测试**：v0554_check + 相关回归。


### 11.46 表情联动与双手精调（0.4.112，vc155）

- **实测骨架**。Godot 4.7.2 无头加载 main.tscn，检查 Skeleton3D 的父链、局部和全局 rest。角色左侧为 +X，上为 +Y，前为 +Z。旧版用颈到头的斜向量作上方，微笑向内、皱眉向外。面部各控制骨是 C_FaceBase_a 的子骨，父基底有旋转。新位移表按骨架空间毫米标定，初始化时转入父空间。GLB 的 SHA-256 仍为 `65e0a8ec0ccb0d86de735c183f36bde2840b63595def0327130502b20138c839`。
- **表情**。旧版切换预设只继承强度，待机固定为弱笑，唇骨和睑骨存在后写覆盖。现按通道交叉淡化，眉眼快于颊唇和下颌。微笑联动颧颊、鼻唇沟和下睑，皱眉压低眉心，疼痛内眉上提并收紧眼周，惊讶抬眉睁眼。平静和待机使用不同幅度的随机缓动与轻微左右差。SoftSecondary 仅空闲时加入微小眼动，保留主动注视；眼睑叠加在当帧眨眼位置上，闭合时撤去表情偏移。喘息和疼痛读取 breath_in，与胸廓共用呼吸节律。
- **口部**。调用 player.get_face_expression() 后用 set_mouth_open(0..1) 和 set_lip_curve(-1..1)。下巴最大下移 13 mm、后移约 3 mm，下唇内外层、下牙和舌根舌尖分幅随动，上牙固定。无独立下颌骨，采用二次后移近似短弧。表情、滑条和内窥镜取最大开度，内窥镜退出也经 set_external_mouth 释放。未开放独立伸舌，需先验证穿模范围。
- **双手**。腕骨 Z 轴不代表掌面，旧版将父空间轴右乘到局部 rest，还缺少实际张指。以腕至中指、尾指至食指推算两侧掌法线，指骨局部 +Y 指向远端。弯曲轴转入各关节自身空间后，左右中指约为 (-0.76, 0, ±0.65)，拇指对掌约为 (0.55, 0, ±0.84)，正号对应左手。缓存 30 关节的轴和静止四元数。set_hand_controls(curl, spread, side) 两个量均为 0..1，side 用 both、L、R。张指作用在指根，握紧时减弱。hand_locked 锁双手，肚脐点按使用 right_locked。每帧仅写骨骼姿态。
- **无头测试**。扩展原 v0554_check，fails=0。覆盖 GLB 哈希、真实 HUD 信号、表情方向与过渡、眨眼和注视、呼吸、内窥镜释放及双手锁定。末节无指尖标记，沿局部 +Y 延伸 17 mm 估计指腹，验证十指内收及相邻四指张开间距。与 0.4.111（64f6ffb）串行逐项对照，touch_navel_check 两版均 fails=11（触控、视角和肚脐拖动），v0472_endoscope_check 两版均 fails=1（窗口在左上，旧断言要求右上）。待真机确认唇齿与指间接触、表情观感及滑条触控。

### 11.47 形态键表情与手脚姿势（0.4.113，vc156）

- **资产**。Phase 1 用 Blender 4.5 和 `tools/rig_upgrade_tifa.py` 生成形态键并平滑踝、趾权重，基础输入用升级前的 GLB。键名可用 `tools/verify_tifa_rig.gd` 初检。Head_0 有 18 个眉眼面颊键和 23 个口部键，Mouth_0 共享口部键，头发网格的 15 个眉眼键带动睫毛和眉毛，Skin_0 有 8 个足部键。旧版 GLB 哈希与下巴位移表不再适用。
- **驱动顺序**。SoftLoco → SoftSecondary → FaceExpression。SoftSecondary 默认用 40–60 ms 闭合、22 ms 停留、120–180 ms 睁开，双眼错开 4–9 ms，随机间隔、浅眨和偶发双眨。各眼取自动眨眼、手动闭眼和形态键输入的最大值。眼睑骨只向前微托，眉骨小幅辅助。眼球俯仰带动 eyeLookUp/Down，挤眼、睁大和抬颊共用剩余开度。初始化缓存各网格的同名键，后建的第一人称投影副本通过 bind_mesh 加入。仅写变化的权重，无逐帧网格重建。
- **口型**。从 player.get_face_expression() 取得控制器。set_mouth_open、set_external_mouth 和表情开度取最大值，set_lip_curve 控制嘴角。jawOpen 同步头部和口腔，不再平移 C_Chin。set_blend_shape(name, value) 设置手动层，get_blend_shape(name) 读取合成值。list_visemes() 返回 aa、ee、ih、oh、oo、fv、mbp。set_viseme(id, amount) 切换单个口型，也接受 a/e/i/o/u、f/v、m/b/p，clear_visemes() 释放。音素已含下颌弧，基础 jawOpen 按剩余权重混合。
- **互动 → 表情测试**。分表情、手部、脚部三页。九种手势复用掌法线缓存，逐指设置弯曲和张开，保留双手或单手滑条及 hand_locked、right_locked。list_foot_poses、foot_label、set_foot_pose(id, strength)、clear_foot_pose 控制七种双脚姿势。踝趾旋转叠加在当帧剪辑上，下次采样前撤回。强度为零、离开脚部页或重置均释放。
- **无头验收**。v0554_check 测得 jawOpen 面中部采样最大位移约 0 mm，下巴下移 16.28 mm。按 Eye_0 拟合球测得左右睫毛眨眼轨迹最小间距均约 0.22 mm。OK 手势按指末节延伸 17 mm 估算，两侧指腹间距均约 10.26 mm。上述几何抽样不覆盖最终渲染，眼睑、唇齿和手指接触、走动中切换脚姿及手机触控待真机确认。

### 11.48 上唇、例句口型、握拳与视线（0.4.114，vc157）

- **资产与运行时**。沿用 Phase 1 的 GLB 和生成脚本。上唇两侧及口腔内衬同步，音素已经带下颌弧。FaceExpression 对音素归一化，给外部张嘴保留优先权，表情嘴部按剩余比例参与。基础开度超过 0.74 后渐弱嘴角、压唇与圆唇，抬唇滑条随开度和音素强度衰减，避免满张嘴叠加撇嘴时过度拉伸。新增 panic（惊慌）。
- **互动 → 表情测试**。表情 / 口型 / 手部 / 脚部。口型页有七个音素、自然、口型强度、上唇微调、播放例句 / 停止和循环。手选音素会中断例句，切走或关闭面板释放预览。入口为 set_viseme、set_speech_gain、set_upper_lip、play_sentence、clear_visemes。只做无声演示，进度和字音取自同一条 SPEECH 时间线，按毫秒平滑插值，循环保留跨帧余量。
- **例句**。「我是蒂法·洛克哈特，请多指教」共 3390 ms。我 wǒ oo→oh，是 shì ih→ee，蒂 dì ih→ee，法 fǎ fv→aa，洛 luò oo→oh，克 kè ih→aa，哈 hā aa，特 tè ih→ee，1970–2140 ms 回到自然，请 qǐng ee→ih，多 duō oo→oh，指 zhǐ ih，教 jiào ee→aa→oo。
- **手势**。握拳保留四指弯曲，拇指三节在局部 rest 上分别转 17°、47°、33°，两手镜像 Z。OK 单独混入捏合轴，食指弯曲量 0.58。切换时先松开手指，避免直穿食指。手部顶点在 PurpleDress_0。验证器从运行时局部姿态与逆绑定矩阵重算蒙皮，按主权重分组，比较拇指自由两节与食指、中指、掌面的三角形，排除与掌面相连的拇指根部。
- **眨眼与注视**。SoftSecondary 默认完整眨眼闭合 65–85 ms、停留 22 ms、睁开 130–180 ms，叠加左右时差、偶发浅颤或双眨。快速转向超过 0.38 rad 有概率触发眨眼，冷却 0.85 s。观察模式按头颈实际已转角求眼球剩余角度，头颈各自临界阻尼跟随，带侧倾、呼吸微动、微扫视和短暂移视。clear_gaze_intent 同步清理跟随速度，保留第一人称、检查床和专用动作优先级。
- **无头几何验收**。tools/verify_tifa_rig.gd 检查 155 组口部姿态、151476 个采样，交叉 0，最小间距 0.071550 mm，40 个内衬接点最大误差 0.000000 mm。九种手势握拳净距左 2.171304 mm、右 2.349410 mm，OK 左 0.985028 mm、右 0.981872 mm。自然到握拳、握拳与 OK 双向过渡各采样 18 帧，最小净距左 0.376120 mm、右 0.447591 mm。v0554_check 覆盖真实 HUD 信号、例句、眨眼与注视，v0555_check 对比 30/60/120 fps 的循环权重与六节拇指局部旋转。真机触控、唇齿与指腹观感、跟随节奏待 PM 确认。

### 11.49 圆唇、微笑与例句表情（0.4.115，vc158）

- **资产与预览**。GLB 的 oh / oo 原键圆度从 0.707 / 0.258 升至 0.962 / 0.927，高宽比从 0.429 / 0.137 升至 0.943 / 1.021。开口宽×高分别为 17.0×16.0、11.0×11.2 mm，上下唇前突分别为 5.77 / 6.33、7.70 / 8.44 mm。FaceExpression 单音峰值按 aa、ee、ih、oh、oo、fv、mbp 依次为 0.85、0.85、0.70、0.98、0.98、1、1。预览隔离表情开口和嘴角，保留强度、上唇滑条与内窥镜优先权。实际 oh / oo 预览圆度 0.962 / 0.926，高宽比 0.914 / 0.966。
- **微笑与连读**。微笑嘴角 0.88、上唇 0.10、下颌 0.045、提颊 0.65、眯眼 0.24、外眉 0.15。上牙可见量 1.19 → 3.16 mm，下牙 0.84 → 0 mm。例句提前过渡到圆唇和唇齿音，取 38 ms 前的开口计算下颌跟随。提颊、抬唇、轻收唇随音素变化，圆唇和闭合时让出嘴角，不额外叠加漏斗唇或噘嘴。SoftSecondary 将点头、侧倾并入注视解算，眼球补偿俯仰，第一人称优先。连读抑制自发眨眼，1970–2140 ms 逗号处轻眨，保留手动眨眼与调试开关。
- **无头验收**。Phase 1 的 Blender 144 组碰撞采样通过。verify_tifa_rig 检查 155 组姿态、145402 个唇缝采样，交叉 0，最小间距 0.056812 mm，40 个内衬接点最大误差 0 mm。v0556_check 复用验证器测运行时露齿和圆唇，七个单音与 12 个连读采样点的唇唇、唇齿相交均为 0。v0555_check 在 30 / 60 / 120 fps 同时刻的口型与表情权重误差为 0。握拳净距左 / 右 2.171 / 2.349 mm，v0554_check 睫毛净距均约 0.220 mm。触控、唇齿观感和头眼节奏待真机确认。

### 11.50 圆唇轮廓与牙舌联动（0.4.116，vc159）

- **资产**。圆唇开口改用一阶连续曲线，扩大口周支撑。Mouth_0 按三角形连通性分为下牙弓、上牙弓、舌头、内衬四块，分别有 655、633、164、84 个顶点。下牙弓静置下移 2.65 mm，上牙固定。五个元音在下颌局部空间调整舌尖和舌背，fv 随下颌轻动，mbp 回到静置位。Phase 1 的 Blender 248 组采样无相交。
- **运行时**。保留微笑嘴角 0.88、抬唇 0.10、下颌 0.045 和 oh / oo 峰值 0.98。微笑、漏斗唇和噘嘴共享音素剩余权重，手动抬唇在圆唇峰值淡出。Head_0 与 Mouth_0 同步写入形态键，不逐帧重建网格。
- **验收**。verify_tifa_rig 以约 0.5 mm 间隔测两侧嘴角之间的上下唇缘。oh / oo / 双侧微笑原键最大边长比分别为 1.337 / 1.338 / 1.320，上唇二阶差分峰值为 1.253 / 0.966 / 0.435 mm⁻¹。157 组姿态、129824 个唇缝采样无交叉，唇、牙弓与舌头之间未检出相交，UV 接缝与 40 个内衬接点偏移均为 0。v0556_check 检查微笑上牙露出 1.5–2.6 mm、下牙每处 ≤ 0.01 mm，实测 2.416 / 0 mm。v0557_check 在 60 fps 逐帧核对两张网格的权重与牙舌位移。唇齿观感待真机确认。

### 11.51 口型强度平衡（0.4.117，vc160）

- 单音峰值按 aa、ee、ih、oh、oo、fv、mbp 依次从 0.85、0.85、0.70、0.98、0.98、1.00、1.00 调至 0.94、0.94、0.81、0.60、0.60、1.00、1.00。
- 例句关键帧按口型分别乘以 0.94 / 0.85（aa / ee）、0.81 / 0.70（ih）、0.60 / 0.98（oh / oo），取四位小数。圆唇帧按时间依次为 85 ms 0.87 → 0.5327，220 / 1090 / 1220 / 2540 / 2680 ms 0.98 → 0.6000，3230 ms 0.69 → 0.4224。755 ms 的 fv 保持 1.00，例句中没有独立的 mbp 帧。
- SPEECH_DETAIL 只改提颊系数，oh / oo 由 0.055 / 0.045 降至 0.025 / 0.020，fv / mbp 由 0.09 / 0.06 升至 0.14 / 0.11。单音 fv / mbp 也应用提颊，保持唇齿接触和闭唇。圆唇保护按新峰值折算，完整圆唇仍淡出嘴角、噘嘴、抬上唇和下颌开口。Head_0 与 Mouth_0 共用同一套运行时权重。
- v0556_check 检查七个单音和 231 个连读采样姿态的唇唇、唇齿、齿齿与舌头相交。v0557_check 逐帧核对双网格权重和牙舌位移，v0558_check 锁定每个关键帧的比例和提颊量。圆唇自然度待真机确认。


### 11.52 第一批面部反应（0.4.118，vc161）

- **情绪**。HitReaction.apply_from_info 调用 FaceExpression.react_hit，SoftLoco 传入冲刺状态。_update_reactions 按注意力、好奇、紧张、疲劳、疼痛分别用 2、4、5、12、9 秒从满值衰减。受惊先短眨与抬眉，再睁大眼，呼吸和嘴角后恢复。reactions_enabled 可关闭，automatic 只允许平静和待机，手动控制、单音、连读、外部张嘴与尸体状态让自动层退出。尸体状态下鼻翼骨骼复位，表情预设、手动形态键、口型及手脚仍按原流程更新。
- **观察与点按**。PlayerController._observe_face 以双眼中点和面向筛选，FaceExpression.observe 在 0.76 m 内进入、0.94 m 外退出，突然靠近阈值 1.65 m/s，惊扰冷却 2.5 秒，停留 4.2 秒后短暂移视。touch_controls.gd 和鼠标只在普通短按释放时调用 try_face_tap，要求射线先命中自己的头部碰撞箱。用局部位置区分侧别与额头，重复点按有冷却和概率衰减。
- **眼睛与微动**。SoftSecondary.convergence 在当前头部基底下求双眼目标角半差，经 _soft_delta 转入父骨空间。单眼上限 0.065 rad，保护距离 0.32 m，2.4 m 起平行。FaceExpression._apply_face 先混入自动层，再按眼睑剩余开度和口型余量限幅。读取 GLB 的 Head_0 蒙皮，左右 Nose_A 各 180 个有效顶点，Nose_B 各 70 个，吸气外扩上限每骨 0.12 mm。模型与着色器未改。
- **占用**。改前检查床和汽车驾驶座都复现例句时钟 6 个物理帧推进 0 ms。VehicleSystem._process_occupied 在姿态之后经 _update_occupied_face 调用 FaceExpression.update_face_only，以物理帧号去重。检查床沿用原有 SoftSecondary，驾驶座单独推进 update_lids。跳过手脚写入，不调用冻结的 SoftLoco.apply_pose。改后 60 Hz 下两处均逐帧推进，共 100 ms。
- **无头验收**。Godot 4.7.2 固定 60 fps 串行运行 v0555_check、v0556_check、v0557_check、v0559_check、v028_check、surgery_check、v0447_check、verify_tifa_rig，均 fails=0。v0556_check 增加 10 个恢复期采样，保留七个单音和 231 个连读采样，唇、牙、舌相交为 0。v0559_check 还验证同帧重复调用不推进、闭眼时自动层不再叠加挤眼和提颊。本次回归修复后，v0559_check 新增尸体状态下微笑渐入、自动层清空和鼻翼复位检查。串行复测 v0559_check、v0555_check、v0556_check、v0557_check 均 fails=0，日志见 /workspace/notes/wip/gb82/<name>.log。
- **待真机确认**。双指快速拉近与平移切换、点按脸颊和额头及 UI 边界、近景双眼落点和鼻翼幅度、手动表情与例句交替、检查床外部张嘴释放及驾驶握持。未跑渲染检查。

### 11.53 第二批身体待机与检查床头发惯性（0.4.119，vc162）

- **呼吸和嘴唇**。scripts/soft_secondary.gd 的 update_exertion 在冲刺 4 秒后达到满值，满值恢复需 9 秒，坐姿也继续恢复。_update_breath 的 VARIABLE_BREATH 控制逐周期变速与深度，每九轮一次深吸气。update 按吸气量后半段抬肩 0.32°–0.55°。scripts/face_expression.gd 的 _apply_face 用第一批 fatigue 驱动 jawOpen，峰值 0.08，受 automatic()、口型余量和外部开口限制。
- **放松站姿**。scripts/soft_loco.gd 的 IDLE_BODY 控制肩、手与重心。_update_balance 每 6–18 秒换一次目标，smoothstep 过渡 1–3 秒。_apply_balance 按 HIP_SHIFT 横移最多 9 mm，C_Hip_a 与 C_Spine_b 反向倾斜，大腿转向原脚踝并恢复双脚的动画变换。player_controller.gd 和 clone_doll.gd 在姿势采样前设置 idle_locked，另检查 weapon_ik、贴腮和肚脐动作。FaceExpression.update 对自然手势的拇指、无名指和小指叠加小幅异步弯曲，SoftLoco.apply_pose 同步腕部。hud.gd 按手势页可见性设置 gesture_preview。
- **床上头发**。scripts/vehicles/vehicle_system.gd 原 1061 行分身、1701 行观察、1708 行其他玩家视角都重置发链。apply_patient_pose 和 _apply_exam_pose 改为推迟头发计算，在头部跟随完成后调用 _update_bed_hair。SoftSecondary.update_bed_hair 按实例记录床和发根世界变换，首次进入、换床、单帧位移超过 BED_SNAP_DISTANCE（0.22 m）或旋转超过 BED_SNAP_ANGLE（0.78 rad）才 snap。_step_hair 保留发根偏移和固定段，降低自由段旋转跟随，床上身体碰撞使用骨架空间。床面按座位至头枕的平面向外 65 mm 估算，约束自由段粒子和实际骨骼。无网格或材质改动。
- **无头验收**。Godot 4.7.2 固定 60 fps 串行运行 v0560_check、v0559_check、v0556_check、v028_check、surgery_check、v0447_check，均 fails=0。v0560_check 复用 verify_tifa_rig 检查 7 个冲刺疲劳采样，唇、牙、舌相交为 0。另测双脚定位、头部反向平衡、自由发段相反扰动、第一人称小幅转头、瞬移、大角度跳变与分身独立历史。日志在 /workspace/notes/wip/gb83/<测试名前缀>.log，XDG_DATA_HOME 指向该目录下的 userdata。加载主场景的测试退出时有 ObjectDB 和 RID 回收提示。
- **待真机确认**。观察冲刺急停后的呼吸和嘴唇、原地换重心时鞋底和头部、手势页与握枪切换、腹部拖动和手术对位。检查玩家及分身上床、第一人称和观察视角切换、连续转头时发梢贴床与肩背间隙。无头检查覆盖骨骼和粒子，未验证全部蒙皮顶点与床垫的可见间隙。

### 11.54 第三批眼球、头部皮肤和头发材质（0.4.120，vc163）

- **入口与回退**。scripts/character_look.gd 的 apply 仍由玩家和分身分别调用。LIFELIKE_EYES、LIFELIKE_FACE、LIFELIKE_HAIR 可独立设为 false。_upgrade 动态加载 shaders/ 下对应文件，缺底色贴图、资源不存在、加载失败或编译后 uniform 列表为空时沿用旧材质处理。非 BaseMaterial3D 表面覆盖优先从原网格取回标准材质走旧流程，两者都不可用则保留原样。运行时驱动管线错误无法靠 uniform 列表探测。无新增灯光、网格、自定义 light() 或屏幕采样。
- **_polish_eyes / eye_lifelike.gdshader**。PC0002_01_Eye_0 单表面，512² 底图的 G 在中心约 28/255，水平离中心 96 像素约 57/255，离开 128 像素后迅速转亮。用中心 (0.5,0.5)、半径 0.21–0.26 软分区，粗糙度虹膜 0.29、眼白 0.43，镜面 0.57 / 0.46，视角边缘最多加 0.045。眼球中线 y=1.53533、1.54197 对应 V=0.2505、0.5，头部下睑中央 y≈1.536，湿润带从 V=0.295 向两侧抬起。眼球转动时该近似随 UV 移动。原眼球无独立法线图，采样器用默认中性法线。AO 固定 1。
- **_tint_scalp / face_lifelike.gdshader**。Head_0 原 1024² 底图、法线（强度约 0.566）、ORM 绿通道（乘 0.5845，下限 0.45），金属 0，镜面 0.45，AO 固定 1。按 SCALP_MASK 混合 SCALP_COLOR (0.12,0.095,0.085)。在 (abs(U−0.5),V) 以 (0.090,0.623)、(0.041,0.496)、(0,0.404)、(0,0.304) 对应眼窝、鼻翼、唇缝、下巴下方，底色分别最多压暗 4.4%、4.5%、5.5%、3.4%。颈部样本 y<1.446 且 z<0.08 的 V 最大 0.2793，局部效果在 V=0.28–0.30 淡入。唇部粗糙度最多减 0.048，面颊和鼻尖红通道最多增加 2.4%。两张地图主光都来自上方，用世界法线 Y 接近 −0.12 的过渡区轻调底色，保留内置光照和阴影，无自发光。
- **_polish_hair / hair_lifelike.gdshader**。发片底图 alpha 相邻像素平均绝对差沿 U 为 22.90、沿 V 为 1.97（0–255），发丝顺 V。用 BINORMAL 与视线点积调制内置镜面带，粗糙度 0.48–0.52，边缘镜面最多加 0.025。保留 HAIR_ALPHA_CUT 0.38、Alpha-to-Coverage 边缘 0.3、双面、不透明深度写入、半透明不写深度 next_pass 和关闭投影。
- **无头验收**。Godot 4.7.2 固定 60 fps 串行运行 v0561_check、mobile_xray_check（mobile）、v0560_check、v028_check、surgery_check、v0447_check，均 fails=0。日志见 /workspace/notes/wip/gb84/，XDG_DATA_HOME 为同目录 userdata。玩家和分身各检出三种独立材质及 3 个 skin_xray 表面。实测上述四个遮罩中心附近符合高度范围的顶点数依次为 647、122、69、17。主场景退出有既有 ObjectDB / RID 提示。
- **待真机确认**。仅无头解析，未测 GPU 编译或像素。室内与城市分别看眼球转动和眨眼时湿润带、头颈接缝、表情拉伸后的唇缝与眼窝、深色头皮、MSAA 开关前后发丝闪烁和发梢排序。PM 可在沙箱外补跑 OpenGL fix_check。

### 11.55 第四批移动惯性、原地转身、双脚接地和上下床车（0.4.121，vc164）

- **P1-2**。scripts/player_controller.gd 的 _physics_process 在 move_and_slide、台阶支撑与站姿锁定后按水平位移取样，另传垂直速度、Body yaw 和接地状态。scripts/visual_motion.gd 的 sample 先求世界速度差，再投影到角色局部（+Z 向前）。起步骨盆前移上限 0.017 m，躯干前倾 0.066 rad，分别以 28、12 /s 跟随。刹停用带符号速度差驱动阻尼回弹（衰减 7 /s，角频率 14 rad/s）。转弯内倾限 0.072 rad。落地前下落速度 1–6 m/s 映射冲击，骨盆下沉系数 0.078 m，躯干、颈部系数 0.09、0.075 rad，缓冲跟随 24 /s，头部跟随 9 /s。
- **P1-3**。水平速度低于 0.18 m/s、身体角速度超过 0.18 rad/s 时累计转角。达到 0.15 rad 后交替抬脚，STEP_TIME 0.24 s，STEP_HEIGHT 0.032 m，sin² 曲线。扭转限 0.14 rad，骨盆反向滞后 40%，胸椎和颈骨分别加 100% 和 35%。支撑脚反向抵消部分旋转，摆动脚随抬高转向。自由观察死区、第一人称眼高和控制代码不变。
- **P1-4**。visual_motion.apply 在每个踝骨的水平位置向下探测，从角色原点高度 +0.26 到 −0.28 m，排除自身，沿用角色碰撞掩码。命中法线 Y > 0.65，高差限 −0.105 至 +0.14 m，高度和法线以 15 /s 平滑。按动画踝高 0.13–0.22 m 降低摆动脚权重。MAX_DROP 0.085 m，MAX_TILT 0.34 rad。_leg 保持两段骨长，用动画膝面和向前极向量保护，目标超出可达范围时限长。检查床腿部求解器保持原样。
- **门控**。scripts/soft_loco.gd 的 apply_pose 在 secondary.update 之后、手动脚姿之前消费一次采样。沿用 idle_locked，另排除持枪 IK、非站姿、布娃娃、起身、肚脐动作和舞蹈。全局权重 22 /s、接地权重 24 /s。腾空停止射线和迈步，手动脚姿直接接管下肢。冻结时清空运动状态，尸体走原有冻结分支。
- **P1-5**。scripts/vehicles/vehicle_system.gd 的 try_enter 和 _finish_exit 在原定位流程前调用 scripts/vehicles/pose_transition.gd 的 begin，汽车仍等待 try_exit 的车门逻辑结束再离座。GetupBlend.capture_world 记录骨骼，render 混合局部姿态和世界髋部，render_camera 在载具相机之后混合视点，smoothstep 时长 BED_TIME 0.62 s、SEAT_TIME 0.48 s。玩家每次物理和渲染更新前 restore 回写原求解值，避免把过渡写回下一次站姿、床姿、驾驶姿态求解。碰撞、Body 变换、退出落点仍由原流程决定。finish_pose_transition 在手术烘焙、腹部互动、阴道模式、内窥镜和床上动作前清除覆盖。切地图释放座位不启动退出混合。
- **无头验收**。Godot 4.7.2，固定 60 fps，串行运行 v0562_check、v0560_check、v0559_check、v028_check、surgery_check、v0447_check，最终各 fails=0。surgery_check 改为等待上床混合结束后记录基准，保留全部原对位容差，增加混合前原求解目标和混合结束后髋骨世界位置差 < 1 mm。v0562_check 另验证过渡中途进入手术、双脚斜坡和膝向、实际蹲爬和步枪 ADS 门控。XDG_DATA_HOME=/workspace/notes/wip/gb85/userdata 在沙箱内只读，日志写入失败，按标准输出及退出码验收，退出时有 RID 泄漏提示。
- **待真机确认**。观察急停回弹、连续转身左右换脚和鞋底滑动、台阶边缘与坡面、低帧率落地和第一人称开镜。检查快速上下床车、移动中上下车、飞机座位、床侧遮挡及过渡中立即互动。当前仅做视觉插值，未规划绕过车门、床沿的手脚路径。

### 11.56 第五批全动画审计与真实化、女性化精修（0.4.122，vc165）

- **复现**。在仓库根目录执行下列命令。只读取 gb86/loco-clips.backup.json（0.4.121，校验 SHA-256）。在内存中导入 Tifa_Web_Skinned.glb，重写 assets/characters/tifa/loco-clips.json 和 docs/anim_audit.md，目录可写时另存 /workspace/notes/wip/gb86/anim_audit.md。保留每段 n、dur、stride、fmt、骨骼集合和原数组布局。Godot 的内禀 XYZ 对应 Blender 的外禀 ZYX，四元数由 xyzw 换为 wxyz。fk 沿父骨累积角色空间旋转，再作用于静息父子向量。

```bash
/workspace/notes/wip/gb72/blender/blender -b --factory-startup --python-exit-code 1 -P tools/refine_tifa_animations.py
```

- **离线处理**。工具 edit 用相邻旋转的球面中点调整当前帧，常规权重 0.12，jump 0.24 且端点不回绕。站姿髋侧倾增加 0.009 rad，Spine_b 绕 Z、X 分别修正 −0.014、−0.018 rad，膝屈增加 0.041 rad，腕向中性回收 54%。步行和跑步用左右踝高差基频定相，髋侧倾振幅 0.021、0.014 rad，偏航 0.046、0.034 rad。三段脊柱各抵消新增偏航的 57%，上臂向周期参考姿态收 8%、4.5%。蹲伏和爬行每侧大腿内收上限 0.018 rad。correct 按相交帧向前后各三帧衰减避让，允许侧走膝距和跳跃肘距适当放宽。舞蹈首尾旋转平滑权重 0.52，髋高只处理两端各两帧，dance8 做三轮，末首高差 64.59→15.79 cm。
- **运行时**。scripts/soft_loco.gd 的 sample_clip 对循环轨使用回绕邻点做球面三次插值及髋高三次插值，jump 保持非循环。apply_pose 通过 SWING_PHASE 对齐支撑侧，走跑分别横移 ±13、±8 mm，_apply_balance 保持踝变换后再交给 visual_motion 的地形 IK。呼气沉肩上限 0.016 rad，在片段混合后写入，避免跨片段缓存干扰吸气。自由手缺轨时腕屈 0.067 rad，俯卧 0.036 rad。持枪、手势预览、占用锁定等排除新增修正。沿用 pick_clip 的侧移选走路、俯卧移动选 proneWalk 规则，保留原速度、步幅和相位推进。
- **驾驶和床位**。scripts/vehicles/seat_pose.gd 的 CAR、PLANE 双大腿局部 Z 绝对值从 0.07、0.10 调至 0.009、0.012 rad。实测原膝距偏窄，汽车 9.77→14.54 cm、飞机 7.51→14.38 cm。保留肩臂 IK 和握点。visual_motion.gd 已读取修正后的踝位置，exam_pose.gd 独立清理后写入床位 FK 与脚托、扶手 IK，两者均无需改动。
- **审计**。见 [26 段对照表](anim_audit.md)。站立脚距 25.62→21.52 cm、肘距 37.94→35.18 cm、腕角 30.09→13.80°。正走脚距 14.35→12.64 cm、髋侧倾极差 9.74→11.72°。contacts 对 884 个关键帧按真实网格权重蒙皮，BVH 相交三角形对数量按片段、类别检查不增加。腿腿 10842→6683，臂身 20928→15960，臂腿 4465→3182。17 段三类均为零。run、jump、dance1/2/4/5/6/7/8 仍有相交。检测不覆盖分区边界、插值帧、姿态叠加及全部衣物。
- **无头验收**。Godot 4.7.2 固定 60 fps 串行运行 v0563_check、v0562_check、v0560_check、v028_check、surgery_check、v0447_check，最终各 fails=0。v0563_check 检查片段名、归一化、周期接缝两侧速度、脚踝锚点、髋胸反向、自由手和持枪门控、驾驶握点及床位髋锚。v0560_check 曾发现沉肩进入过渡缓存后干扰吸气，已移至混合后，旧断言未改。XDG_DATA_HOME=/workspace/notes/wip/gb86/userdata 在本沙箱只读，Godot 启动时报用户目录和日志创建失败，场景测试退出有资源泄漏提示。
- **待真机确认**。近看换重心时肩腕与裙侧，检查低帧率连续横移、转身上坡与急停鞋底，跑跳时肘部、dance5 贴身动作与 dance8 循环落差，驾驶膝距、方向盘握点、开镜和上下床车。留意多人同屏球面三次采样的帧耗。

### 11.57 GB-88 头颈偶发抖动（0.4.123，vc166）

- **视线越界与换边**。镜头绕到身后或突然换边时，跟踪权重突变会带动头颈跳转。soft_secondary.gd 将追视和回正请求都限速到 2.65 rad/s，再交给颈、头弹簧，眼睛先跟随。视野边界单帧峰值 5.67°→0.06°，0.12 s 长帧换边 11.78°→0.43°。
- **近看失焦**。镜头短暂离开对焦范围时，face_expression.gd 原先直接清零好奇侧倾。改为以 0.08 rad/s 接近目标，单帧峰值 2.62°→0.08°。
- **检查床点头**。视线淡出时，头骨从静息姿势切回床姿，一帧恢复约 0.12 rad 的点头。soft_secondary.gd 在当帧 ExamPose 的头骨姿势上叠加视线，床上绕镜峰值 6.92°→1.60°。
- **跳跃缺轨**。jump 缺少 C_Neck_a，进出跳跃时颈部无法连续混合。soft_loco.gd 用静息单位四元数补齐缺轨，切换帧颈部局部转角峰值 4.38°→0.19°。
- **换重心起步**。退出待机时立即清零 balance 会同时撤掉髋和躯干侧倾。soft_loco.gd 单独保留可见的换重心量并逐渐释放，起步峰值 1.06°→0.09°。
- **原地转身长帧**。第 505 帧 dt 增至 0.08 s，偏航增量仍接近前帧，导致 omega = Δyaw / dt 骤降，躯干带着头颈回摆，下一帧又弹回。visual_motion.gd 仅对扭转目标取最近三帧角速度的中值，退出原地转身或手动接管时清空历史。迈步仍累计实际偏航增量，移动侧倾仍使用当帧角速度。走跑、急停、落地和转身组合场景的最大相邻帧反转 0.665°→0.301°，低于原断言 0.5°。
- **无头验收**。Godot 4.7.2 固定 60 fps 串行运行 v0564_check、v0563_check、v0562_check、v0560_check、v0559_check、v028_check、surgery_check、v0447_check，全部 exit=0、fails=0。v0564_check 分别记录头、颈的世界与局部单帧转角、角加速度及相邻帧反转，覆盖追视、移动、八段舞蹈接缝和上下床车。部分场景退出时仍有 RID 和 ObjectDB 泄漏提示。
- **待真机确认**。近距离绕镜换边、床上视线淡出、换重心起步、跳跃落地，以及低帧率下连续转身和反向迈步时的头颈表现。


### 11.58 GB-91 性能基线（0.4.124，vc167）

- `scripts/perf_metrics.gd` 提供静态 API `PerfMetrics.set_enabled(bool)`、`is_enabled()`、`snapshot() -> Dictionary` 和 `reset()`。默认关闭。关闭时冻结计数和最后一次角色采样。重置清零并保留启用状态。快照返回独立字典。
- `timings[module]` 含 `usec`、`calls`、`frames`。模块键为 `endoscope`、`surgery`、`gut_rope`、`adnexa_chain`、`surgery_flap_verlet`、`organ_rig`、`soft_secondary`、`soft_loco`。耗时包含下级调用，各模块不可直接求和。帧数按发生调用的 process 帧去重，多实例和同一帧内的物理步都计入调用次数。
- `mesh[module]` 含 `rebuilds`、`new_meshes`、`clears`、`surface_adds`，模块键为 `gut_rope`、`adnexa_chain`、`surgery_flap_verlet`。一次表面提交计一次重建，并分别记录新建、清空和提交操作，肠袢路线也计入。
- `viewport_refreshes` 含 `endoscope_mode`、`cross_section_view`，按本帧的更新模式及断面容器可见性计数，断面三个小窗分别计入。无头结果统计请求刷新的视口帧数。`characters` 含 `active`、`visible`，启用时快照通过玩家和分身的 `health_body` 组采样，`visible` 为节点树可见性。
- 肠袢及路线管复用顶点、法线、切线、UV、自定义数据、颜色与索引数组中各自使用的项。输卵管复用表面数据、局部标架和半径。Verlet 皮瓣复用每次归零的法线。每次提交的局部参数数组在函数返回时释放对工作缓冲区的引用，ArrayMesh 保存打包后的表面数据。输卵管的已提交状态快照和外部传入点位仍保留独立副本。碰撞网格、探头和 OrganRig 的临时数组沿用原实现。
- 探头 `cull_mask = 0x1E4005`。以下均为从 0 起算的位号。位 0 保留默认几何、掉落物和血液／流体等通用效果。位 2 保留纯内脏模式改层后的身体。位 14 和 17 保留躯干贴花接收面、皮肤和分身网格。位 18 也承载口腔网格。位 19 保留脏器和相关黏膜，镜面与脏器共用这一位。位 20 保留探头工具效果、冲洗喷雾与内容物。位 11 的插入管和位 13、15、16 的断面副本继续排除。另排除在项目场景及运行时可视对象赋值中无用途的位 1、3–10、12。
- `v0565_perf_baseline_check` 输出 `PERF_BASELINE` JSON，覆盖单人、双人、探头推进和手术钳实际扯肠，并验证快照、重置及关闭计数。日志位于 `/workspace/notes/wip/gb91/`。
- 五个指定无头测试均 exit=0、fails=0。v0472 的探头屏蔽插入管图层断言通过，窗口位置仍触发 §11.46 记录的一条已知旧失败。
- 探头画面待真机确认。OpenGL 像素检查由 PM 在沙箱外运行。

### 11.59 GB-92 内窥镜光学（0.4.125，vc168）

- `EndoscopeMode._update_optics` 使用抖动前的镜头位置与朝向。消化道和生殖道的管段保留光学专用的圆管近似，半径 R 取自关口限位后的 `camera_s()`，θ 为视线与尖端切线夹角。沿视线的壁距为 R / sin θ，限制在 3–60 mm，顺轴取 60 mm。镜头相对中心线的偏移投影到切线的垂直平面后除以 R，得到横向偏移比例。居中前视时窄管腔也保持增益 1、柔焦 0。宫腔自由段用已有的 `wall_distance()` 扣除推进深度和镜头前伸量。体外或管段无有效半径时按开阔处理。留置时沿用同一计算，仅影响显示。
- `scripts/fx/probe_fisheye.gd` 的 `update_optics(view_distance, delta, lateral_ratio)` 将视线壁距 6–24 mm 用反向 smoothstep 映射到接近度 1–0，将横向偏移比例 0.5–1 用 smoothstep 映射到 0–1，两者取较大值。进退共用指数缓动，时间常数 0.21 s，每帧接近度最多变 0.08。`exposure_gain` 从 1 降至 0.72，每帧最多变 0.0224。`near_blur` 在接近度 0.45–1 平滑升至 1。
- 两个显示着色器共用 `probe_fisheye.gdshaderinc` 的映射和暗角。保留越界淡出，径向衰减由中心 1 渐降至边缘约 0.8，替代原径向暗角。`probe_sample.gdshaderinc` 在 fragment 内展开，常态单采样，柔焦时最多增加十字四次采样，偏移最大 1.5 纹素、混合权重最高 35%。
- 预加载上述脚本为 `ProbeFisheye`，用 `optics_enabled()` 查询（默认开），`set_optics_enabled(false)` 将 `optics_on` 设为假并恢复旧暗角、增益 1、柔焦 0。小窗和全屏共用画布材质，无线屏幕由 `new_screen_material()` 初始化当前值并登记弱引用。每次广播只写变化的 uniform，顺便清理失效引用。留置仍供图，关机或离树时复位。
- `v0566_endoscope_optics_check` 覆盖两条着色路径、开关、模拟壁距与帧率、采样上限、三条路线各五个深度的居中前视、转向近壁与回正、单独侧向接触、实际推进和多屏同步。待 PM 在沙箱外跑 OpenGL `fix_check`，移动端画面待真机确认。

### 11.60 GB-93 内窥镜器械命中（0.4.126，vc169）

- `EndoscopeMode.wall_aim()` 从当前探头相机沿 `view_dir()` 前进 60 mm。起点投影从 `camera_s()` 所在段开始，`_aim_field()` 每次沿上次命中的蒙皮折线前后各查最多两段，取局部最近截面。各段切线用于投影，沿静止弧长插值得到截面位置，再用 `route_arc_at()` 映射到肠段。端点外按端点切线延伸，弧长钳在体内。
- 有符号距离为径向距离减局部半径。半径取 `path.lumen_radius_at(s)`，肠道再乘 `1 + LUMEN_EXPAND × clamp(pressure / 100, 0, 1) × gut_swell_clamp_ratio(sid)`，与 §11 中的 `lumen_metrics` 扩张倍率一致。相邻采样在同一段时复用倍率。净空仍用原来的 `_pressure_swell_k()`。路径位置、路线节点和半径插值改用标量分数，避免每次分配临时数组。
- 起点加最多 16 步，前 8 步按剩余净空缩短步幅，后 8 步均分余程。首次由内到外时最多两次割线修正，`aim_samples` 上限 19。镜头在壁外时取最近壁点，距离读数钳在 3–60 mm，未碰壁时返回射程端点。有效肠段缺少可用截面时走 `_straight_aim()`。非肠道始终 `sid=-1`，穿过宫颈内口和宫腔自由段使用原有 `_wall_dist()` 网格测距。
- 更新相机后再处理电击、钻孔、激光、热点和水气喷射。它们与肠道 `wall_distance()` 共用求交。钻孔角使用从局部中心指向壁的世界单位向量 `radial`。喷嘴朝向和全强度射程对准命中点，下垂设为零，保留原着色器的起落和摆动。注液、注气、抽吸仍操作探头所在段。光学适应沿用 §11.59。
- `v0567_endoscope_aim_hit_check` 扫描三条路线的切线变化，检查直段、急弯、扩张、近壁、宫腔和两侧输卵管口。检查壁点误差、连续性、转向趋势、器械落点与采样上限，打印平均耗时。擦过开口时可能从近壁切换到远壁或射程端点，测试另查近侧截面的射线间距。无着色器改动，画面和移动端耗时待真机确认。

### 11.61 GB-94 轻触、按压与回弹（0.4.127，vc170）

- `OrganRig` 在腹部拖拽的四子步弹簧中使用钳至 8 cm 的目标位移。刚度随归一化位移的平方和持续时间增加，阻尼随位移和低通后的目标速度增加。实际位移也钳至 8 cm。
- 松手保留当前速度，用临界阻尼的解析步回位。深按和久按积累的负荷降低回位速率。反向移动时根据当前向内速度调整回位速率，避免越过静止点。
- 接触强度平滑衰减并与已有呼吸增益取最大值。`FaceExpression.react_hit()` 的连续接触分支复用自动表情的恢复权重。角色与分身各接自己的呼吸和表情。
- `v0568_interact_press_release_check` 比较轻触、深按和同深度的快慢拖拽，检查回弹、反应恢复、位移上限与球杆限角。

### 11.62 GB-96 体外肠袢固定拓扑（0.4.128，vc171）

- 大肠在节点入树后、首次 step 前才应用 profile。因此首次绘制时按 max_pts 分配主表面，路线首次显示时独立分配。小肠 64 圈、大肠 28 圈，每圈分别为 11 个主顶点（含 UV 接缝）和 6 个路线顶点。索引固定，未使用的圈逐字重复末圈，连同 CUSTOM0 一起退化。
- TubeSurface 从实际格式查询偏移与步长。顶点区先写 float3，再写八面体编码的法线和正手切线（各 2×UNORM16）。属性区为 RGBA8、float2 UV、float4 CUSTOM0。路线只写位置和颜色。每次更新复用字节缓冲并按当前控制点和形变余量刷新 custom_aabb。
- SurgerySystem 在缩回、复原和清场时回收表面，按容量与用途分池，物理节点照常释放。首次增加并发条数需要新表面。v0565 在夹取初始化后采样，v0569 覆盖多点、拖动、收回和再扯出。无头 dummy 不回写区域更新，v0468 的正面与顶点法线一致性检查（≥ 97%）、v0404 的蠕动检查、v0451 的 CUSTOM0 区间检查和 v0569 共用临时 RID，按原格式解码当前上传字节。OpenGL 和真机需确认动态上传、接缝、剔除和帧耗时。

### 11.63 GB-98 消化道 A1 + A2（0.4.129，vc172）

- `GutPhysics.inject()` 按气液请求比例接收，剩余额度为 `max(1.15 × C − (气 + 液 + 气球), 0)`。普通段 C 取段容量，胃池按全部胃段求和，C = 1500 ml。该上限只控制注入，气球调节与扩散保留原规则，已超限时不裁掉存量。
- 每种介质的非负请求量等于接受量加拒绝量（`rejected_gas` / `rejected_fluid`）。接受量 `gas` / `fluid` 已含立即漏入腹腔的 `cavity_*`，段内净增加量要减去该部分。断裂段全部直入腹腔。
- `raw_pressure(id)` 与 `transmural_pressure(id)` 等价。有效充盈 x = (0.85 × 气 + 液 + 气球) / C。每个 20 Hz 子步在扩散后让 relax 指数趋近 x（τ = 6 s），参考容积为 C × (1 + 0.15 × relax)，应变 ε = x / (1 + 0.15 × relax)。内部压 P = max(0, 24ε + 608 × max(ε − 0.5, 0)³ + 2 × 应变率)，可超过 100。应变差分限幅 ±2/s 后指数平滑（τ = 0.15 s）。子步间查询仅预览变化，不推进历史。空腔压力为零。参数为游戏近似值。
- `pressure_from_fill()` 仍为 clamp(100 × 实际占容比, 0, 100)，关口 60/80、HUD、膨腹与内窥镜沿用此值。穿孔时内压和显示均乘 0.35，断裂归零。松弛历史和扩散缓冲在 bind 时预分配，reset 清空历史，不改 GutSegments 序列化。
- 掉血仍按实际占容比达到 1 判定。压差交换、末端排气和疲劳留给 A3/A4。聚焦测试 `v0570_gut_nonlinear_pressure_check`。

### 11.64 GB-100 消化道 A3 + A4（0.4.130，vc173）

- `GutPhysics` 保持 20 Hz。先处理穿孔和断裂泄漏，再统一采样 A2 内压 P，交换、排气后推进松弛和疲劳。显示压力仍为 0–100 线性映射。下列参数均为游戏近似。
- 每条边由高压向低压流动。介质 m 的流量 Qₘ = Gₘ × 来源中该介质体积分数 × |ΔP|，气、液 G 分别为 1.2、0.12 ml/(s·压力单位)。保留 `can_cross` 正向 60、逆向 80，断裂或气球压力 ≥50 的段不参与。胃内不交换，胃出口按未阻断胃段各自的气、液存量比例扣除。
- 每条边各介质候选量取 Qₘ × 0.05 s 和来源该介质半量的较小值。有效量 v = 0.85 × 气 + 液，气液同比缩小到 v ≤ |ΔP| / [2(K源 + K收)]。K 取固定松弛历史下 A2 压力曲线斜率上界，含黏性项，源端取当前应变，接收端按额外 2v 估算。两邻边分摊预算，预分配增量缓冲同步写回。
- 两端交换前或交换后 P > 72 开阀，交换后或排出后 P ≤ 40 关阀，断裂或气球阻断时关闭。气、液分别最多排出 55、42 ml/s。累计体外量 `vented_gas_ml`、`vented_fluid_ml` 与腹腔泄漏、腹壁引流分开记录，`vent_open(id)` 查询阀态。
- 相对壁应力 σ = P × (1 + 0.5ε)，用括号项近似 R/h。安全压 S 为 45，穿孔后薄弱壁取 18。P > S 时每秒疲劳增加 (σ − S) × (1 + max(平滑应变率, 0)) / 800，否则每秒恢复 0.025，最低 0。F ≥ 1 时 HP 降至最多 19 并穿孔，沿用 ×0.35 泄压和腹腔漏出。F ≥ 1.35 或 P ≥ 400 时 HP 归零并断裂。外力仍走原 HP 判定。注入参数 `mark_pressurize` 仅保留调用兼容。
- `wall_fatigue(id)`、`warning_level(id)` 为 O(1)，`max_warning_level()` 线性扫描。每子步缓存 0 正常、1 紧张、2 危险、3 临界。按最高满足级判定，升级 P ≥ 40/75/120 或 F ≥ 0.25/0.55/0.85。降级需 P 和 F 同时低于对应保持线 35/68/110 和 0.20/0.50/0.80。穿孔或断裂保持临界。仅提供查询，HUD 不变。新数组在 bind 预分配，reset 清空疲劳、阀态、累计量和预警，未改 GutSegments 序列化。
- 聚焦测试 `v0571_gut_venting_fatigue_check`。v0535、v0536 的满容即时扣血断言已改为检查疲劳与缓冲期。

### 11.65 模块 B 灌肠 / 充气流量滑条（0.4.131，vc174）

- `EndoscopeMode` 通过 `set_gas_flow_rate` / `get_gas_flow_rate` 和 `set_fluid_flow_rate` / `get_fluid_flow_rate` 分别维护 ml/s。充气 1–40，默认 8。灌肠 1–35，默认 6。设置时限幅，忽略 NaN。单帧注入请求量为保护后流量乘以 clamp(delta, 0, 0.1)，卡顿超出的时间不补注。抽气、抽液沿用 60 ml/s。
- 按住注入，松手、切换工具、退出或开始取镜即停止。两种流量在同一会话内分别保留，退出并保持镜子、关机、取镜或通过相机与腹部复位时恢复默认，不写入存档。
- 充气和灌肠工具显示流量面板，优先放在工具切换行上方，受安全区和现有控件约束。空间紧张时可缩短小窗，在其下方停靠。复用电压面板样式，滑条和慢 / 中 / 快均至少 48 逻辑像素高。滑条按 `Q = Qmin × (Qmax / Qmin)^u` 映射，程序设置和预设通过反函数同步。充气预设 2 / 8 / 24，灌肠 2 / 6 / 20 ml/s。
- 压力显示沿用 0–100，限流读取模块 A 的镜尖段预警。正常、紧张系数为 1，危险为 0.5（橙色），临界为 0（红色）。压力与疲劳均降至模块 A 的解除阈值后自动恢复对应流量，设定值保持，抽出键仍可用。喷射目标强度随保护后流量占该工具上限的比例变化，沿用既有淡入淡出。测试可设 `flow_protection_enabled = false` 验证极端工况，复位时恢复开启。
- 聚焦测试 `v0572_enema_flow_slider_check`。触摸拖动、连按和手机安全区待真机确认。

### 11.66 模块 C 第 1 批 统一截面锚点与采样接口（0.4.132，vc175）

- C1 只登记和查询。孔缘、断端创建时在 OrganRig.gut_anchors 登记，节点 meta 为 gut_anchor_id，移除时立即注销，离树时兜底。现有孔缘喷气属于同一网格，腹壁 belly_leak_emitter 独立。后续肠道喷漏源可用 `register_gut_anchor(kind: String, along: float, theta := 0.0, axial_offset := 0.0, radial_scale := 1.0) -> int`，kind 取 rim / stump / emitter，失败返回 0。销毁调用 `unregister_gut_anchor(id: int) -> void`。
- `scripts/organs/gut_anchor.gd` 保存 kind、tube（肠管种类）、along（当前路线静止弧长，米）、theta（相对绑定腹侧绕正切线的弧度）、axial_offset（米）、radial_scale（无量纲）。登记或切换路线时用 _index_at 二分缓存区间、插值权重和着色器 mesh_along。固定站位需要变更时重新登记。
- `OrganRig.sample_gut_anchor(id: int, dt: float, include_wall_deform := true) -> Variant` 返回该锚点复用的 Dictionary，无效时返回 null。跨调用保留数据需自行复制。center、tangent、b1、b2、point 均在世界空间。radius 为有效半径，point = center + (b1 × cos θ + b2 × sin θ) × radius × radial_scale + tangent × axial_offset。velocity 为相邻 process 帧中心差除以 dt（秒），首帧、断帧或非正 dt 为零。同帧重采沿用上一帧基准，两种模式历史独立。
- 基础模式只蒙皮相邻两点，复用 GutRoute 骨骼变换并逐点叠加 belly_gut_offset_world。默认模式另返回并应用 pull（拉直混合权重）、pulse 和 spasm（收缩比例）、expansion（扩径比例）。读拉直状态、蠕动时钟与同批 uniform 振幅、痉挛窗口、压力和邻管限幅的 CPU Image 第 0 行，含 scope_dil。无 GPU 读回或逐帧网格生成。
- CPU 截面近似不保证逐顶点一致。拉直按世界空间中心插值和四元数旋转，膨腹位移顺序、斜切面、非均匀蒙皮、器械逐点挤压、抽出隐藏和体外绳链仍可能产生差异。C2 再接体内附件显示，C3 再接 GutRope。当前保留原蒙皮、belly_s 和 fx_off，未修断口浮空。聚焦测试 `v0573_gut_anchor_sampler_check`。

### 11.67 模块 C 第 2 批 体内断端和孔缘形变（0.4.133，vc176）

- GutStump 和 GutPerforation 在建网时把绑定空间顶点和法线转入静止截面基。VERTEX.xy 是沿 b1、b2 的径向米数，z 是沿正切线的轴向米数。齿尖、孔缘、血条、半透明喷气锥共用该映射。未发现独立肠道喷漏粒子源，腹壁漏点保持原逻辑。
- 节点 meta gut_anchor_id 对应 C1 登记项，登记项缓存节点及上次写入的参数。uniform_flush.gd 帧末调用 _sync_belly_fx，直接遍历登记表，复用 sample_gut_anchor 的结果。节点采用 top_level，关闭节点物理插值，用已插值蒙皮的世界截面设置 global_transform。移除附件 Skin、骨骼权重和 fx_off，膨腹只在 C1 计算。拉直时按主着色器 kpc 混合膨腹采样位置。
- gut_fx.gdshader 的 fx_section.x 为有效半径与静止半径之比减去 gut_eat 收缩量（最低为零），y 为 1 减收缩量。仅参数变化时写入，顶点只缩放 xy，法线按逆转置方向修正。固定拓扑，无 GPU 读回。organ.gdshader 及其 include 未改。
- 每个附件使用单一截面。强弯曲、非均匀蒙皮、局部器械挤压和拉直过渡区的旋转插值仍可能与肠壁逐顶点结果有差异。抽出时仅收缩淡隐，GutRope 交接留给 C3。
- v0574_gut_stump_sync_check 复算附件顶点世界坐标，对照 C1 极坐标采样、旧静止蒙皮、网格与锚点生命周期。v0573 改验截面世界中心。PM 需在沙箱外跑 OpenGL fix_check，Android Mobile 待真机确认。

### 11.68 模块 C 第 3 批 体外绳链锚点交接（0.4.134，vc177）

- 默认 sample_gut_anchor 复用手术 _update_gut_pull_fx 登记的 GutRoute.hanging，按 kind 与 mesh_along 选择覆盖的绳链。重叠时取混合权重最高者，同权取列表中首个（最新抽出）。基础模式仍只查询体内。_sync_belly_fx 继续驱动同一节点，匹配时不再减 gut_eat，解除后恢复 C2。
- GutRope 按 max_pts 预留累计弧长与截面基缓存，质点更新后首次命中时刷新。用 (mesh_along − along_a) / (along_b − along_a) 反解弧长，二分定位，在世界质点间插值中心及 radius_at。切线取相邻环中心差分，首端从首次命中的体内参考基起步，以最短弧旋转沿绳平行移动，跨帧保留首端参考。反向映射时切线和 b2 同时反向。截面字典和 C1 返回值均为借用，无 GPU 读回。
- 两端按 k_in 通道弧长做 smoothstep，短绳在 fed_len 0.05–0.12 米之间过渡。中心、半径线性混合，旋转用四元数 slerp。沿用 C1 的极坐标与速度公式。窗口跨过拉直边界或两端换向时，交接中心限速 1.8 米/秒，转向限速 48 弧度/秒，单步最多按 1/30 秒计算。快速拖动或突然换向可能短暂滞后，稳定后回到目标截面。
- 未改物理、碰撞、表面上传或着色器。v0575_gut_rope_anchor_handoff_check 覆盖真实手术绳链抽出与回收、截面连续、附件唯一性、网格复用和多绳种类匹配。PM 在沙箱外跑 OpenGL fix_check，Android Mobile 待真机确认。

### 11.69 模块 D 第 1 批 渐进阻力及系膜约束（0.4.135，vc178）

- 手术钳通过 _forceps_hold 提交最新目标。GutRope.step 每步最多计 1/30 秒，按当前夹点两侧所需长度供给。令 x 为抽出长度除以 max_len，F = 0.2x + k3·x³ + 0.08ẋ，小肠 k3 = 0.8，结肠 1.25。将 ẋ = v / max_len 代入 v = 1.2 / (1 + 2F) 取正根（米/秒），实际增量再受需求和硬上限约束。钳尖在已供给范围内直接跟随，超出时沿出口中点到目标方向限距，保留 _limit_stretch。
- 只读 GutRope.get_pull_tension() 返回 0..1。遥测按需求与已供给长度中的较小值、实际供给速率计算，松钳或 no_feed 清零。T-11 保留 reach_min，hang_drag 同样只移动已有段。疝出继续由 _hernia_drive 独立供给。小肠最多 3 处、每处 1.2 米，结肠 1 处、0.58 米。
- 体外段每 6 节（结肠 5 节）按相对位置插值创缘锚点，无创缘时沿两锚点方向围绕 mes_root 分布。松弛长度为 min(0.03 + 0.14·fed_len, 0.11) 米，结肠乘 0.75。超长 e > 0 时每轮校正 e·0.05·(0.2 + 1.2·min(e/d, 1)²)，小肠 d = 0.09 米，结肠 0.055 米。复用原 6 轮约束，去掉最近锚点字典，新增计算只用标量与向量。
- v0576_gut_pull_resistance_check 覆盖阻力曲线、速率、供给、步频、系膜、上限、拿取及网格复用。未改 HUD、着色器或渲染。弯曲、出口摩擦和回收留给 D2，张力视觉留给 D3。

### 11.70 模块 D 第 2 批 弯曲、出口摩擦和回收（0.4.136，vc179）

- 小肠和结肠沿用 6 轮约束。每轮在段长求解前，取 c = 0.055 × (前点 + 后点 − 2 × 中点)，中点加 2c、邻点各减 c，跳过固定点和钳夹点的写入。以直段为静止形状，无需随增减节搬移历史数组。_limit_stretch 为原 1.0005 退出容差预留余量，MAX_STRETCH 仍为 1.05。宫角及卵巢开放链不加弯曲、摩擦或压扁。
- 两出口外第 1、2 点在 Verlet 预测时按步初中心差分切线分解位移，钳夹点除外。切向速率 ≤ 0.018 米/秒时置零，否则分别乘 exp(−18dt)、exp(−9dt)。法向位移及后续碰撞、段长约束保留。D1 供给、上限、系膜及 no_feed 不变。
- 管环沿两正交轴缩放 1−f 和 1+f。f 从锚点到出口用 smoothstep 增至 0.15，向外 4 节降至 0，短袢取最近端。顶点和 CUSTOM0 位移同缩放，法线逆比例归一化。肠管显示与采样共用 _base_rad，端部收 6%。_rad、radius_at 和 C3 sample_section 仍取代表两轴均值的标量，未按附件方位求椭圆交点。沿用 TubeSurface 固定容量和区域上传，新增循环仅用标量与向量，每轮 O(N)，_update_radii 将总弧长提至循环外。
- start_retract 记录起点和时长，按模拟时间占比 u 用 3u²−2u³ 插值到 0.05 米。保留交替减节、retracting 和手术系统完成后移除流程，默认 1 秒。v0577_gut_bending_friction_retract_check 覆盖稳定性、摩擦、截面、回收和网格复用。v0569 的顶点、法线及 CUSTOM0 预期同步到椭圆，重建计数要求不变。湿润及张力视觉留给 D3。

### 11.71 模块 D 第 3 批 湿润表现及张力反馈（0.4.137，vc180）

- 小肠与结肠取约束结束后体外各节的当前长度除以静止节长。夹持时把每节伸长 0–5% 映射到 0–1 后取均值，和 D1 张力按 25% 与 75% 混合。松钳后目标归零。一阶指数阻尼用 0.12 秒响应升高、0.28 秒恢复，变浅量累计变化达 0.002 才写材质。
- 每根肠袢各注册一份器官材质副本，只从体内材质选模板。结肠创建时直接选结肠材质。器官着色器通过 base_color 乘贴图，满量时红、绿、蓝分别乘 1.08、1.24、1.30。基色为白时也能提亮贴图。默认 Standard 材质的颜色向浅粉插值，满量混合 55%。
- 小肠和结肠的器官材质 wet 分别为 0.48、0.44，roughness 为 0.43、0.45。外表面经着色器计算的有效粗糙度约为 0.372、0.395。血管强度为 0.020 + 0.012 × sin(2π × 0.42 × 模拟秒)，使用现有空间纹路。默认 Standard 材质的 metallic_specular 为 0.45，粗糙度以 0.38、0.40 为中心随相位变化 ±0.006。两种脉动参数的累计写入阈值均为 0.001。
- 新增视觉逻辑用标量和现有控制点缓冲，继续复用原管面和属性上传。现有蠕动半径、碰撞、截面采样、宫角和卵巢开放链、系膜路线及着色器保持原样。Android Mobile 光泽及变浅幅度待真机确认。

### 11.72 模块 E 第 1 批 腹壁包络与间隙采样（0.4.138，vc181）

- 每批读取前调用 `OrganRig.belly_envelope()` 同步并取得同一个采样器。坐标为脐相对 ab，单位米。高度依次为 −10、−5、0、5、10 cm，16 个方位从前方朝 +x 递增。按 `_profile_at` 的半宽和前后深度近似静息椭圆，以 `belly_skin_offset_ab` 叠加膨腹、下垂和颤动，迭代修正高度并二分求形变后的射线交点。
- `sample(h,a)` 的四个分量依次是体表半径、内壁半径、安全中心半径和扇区径向空隙。内壁扣 12 mm 组织（参考切口壁深度），后方还受背表面向前 35 mm 的脊柱保护线限制。安全中心再扣 `local_radius(h,a)` 和 4 mm 运动余量。`occupied(h,a)` 为假时采用位于截面中心的参考管，半径 12 mm。前方空隙读 `sample(h,0).w`。
- `target(h,a)` 的 xyz 是候选中心，w 为 0 时不可用。`clearance(p,r)` 双线性插值内壁，首末层外沿用最近截面，负数表示越界。脐上 16 cm（上缘遮罩起点）与脐下 14 cm 分别近似膈肌和骨盆界限。`uterus_excluded(p,r)` 单独检查子宫，静息用包围盒内接椭球，充盈时取有体内排斥的 `_uinf.c1/E`。间隙是采样估计，不能替代精确碰撞检测。
- 复用夹紧邻域的路线、网格外半径和节点需求 / 许可，默认以两者较小值估算扩径，不另算着色器软膝。关闭夹紧时读压力图红通道。排除隐藏和拉出区，叠加膨腹位移和子宫排斥后按最外缘选扇区代表管。`route_count` 和 `min_gap` 统计范围内小肠、结肠节点及最小有符号间隙。`cavity_ml` 和 `lumen_ml` 分别记录游离与管腔的气、液，沿用原总量膨腹，游离量不进入扩径公式。
- `builds` 统计快照重算。仅在路线、有效半径、膨腹或排斥参数变化时刷新，压力单独变化复用腹壁截面。固定采样缓冲，路线缓冲仅在节点数变化时调整，查询返回值类型。未接入铺排、邻圈分离或沿程纹理，原逐帧形变、材质与着色器不变。聚焦测试为 `v0579_belly_envelope_sampler_check`。

### 11.73 模块 E 第 2 批 肠袢展开及邻圈约束（0.4.139，vc182）

- 仅提供 CPU 候选中心线。每批查询先取 `s = rig.gut_unfold_solver()`，在同一 E1 快照上复用结果。按 E1 的 `builds` 识别路线、有效扩径、排斥和膨腹形变变化。没有挂进逐帧流程，既有肠壁、附件、手术、碰撞、内窥镜和断端均不读取 E2。路线长度变化时调整 Packed 缓冲，查询返回值类型。
- `s.offset_at(i)` 是脐相对 ab 空间的增量（米）。先取 `l = route.P[i] - rig._navel_rest`，再取 `p = l + rig.belly_gut_offset_ab(l)`，解为 `p + rig.uterus_gut_push_ab(p) + s.offset_at(i)`。`s.radius_at(i) > 0` 标识 E1 范围内参与约束的肠袢，排除隐藏和拉出段。胃路线仅提供沿 A 正弦衰减的 +x 侧移，上限 8 mm。`s.offset_along(kind, along)` 按 K 的器官顺序和 A 二分线性插值，端点钳制。结肠入口多个节点共用 A=0.06172，精确命中取首点，逐点查询用索引。
- 前移量由膨腹比例、所在高度前扇区余隙、原始深度和局部有效扩径决定，后排也有基础前移。侧移随原始 x 向外，按静息弧长 S 加周期 32 cm 的三轴错层。空回肠活动度 1，横结肠和乙状结肠 0.55，直肠 0.05，其余固定段 0.16，跨段渐变。静息偏移为零。
- 固定 8 轮相邻平滑、按活动度分摊 `_gc_pairs` 分离量（预留 3 mm）、系膜限长（膨腹比例 × (12 + 125 × 活动度) mm）和 E1 投影。安全投影优先于限长。原始直肠在脊柱保护线后，沿乙状结肠向 +x 绕开子宫并压缩末端纵向跨度，再按上下界、脊柱线和内壁收回。
- 遥测 `builds`、`front_gap`（五层正前扇区非负余隙均值）、`overlap`（既有有向邻居对穿透量之和）、`max_violation`（最大负 clearance 的绝对值），长度单位米。聚焦测试 `v0580_belly_loop_unfold_check`。旧邻居表不覆盖展开后新接近的远邻。静息保留原线，E3 需处理开始膨腹时保护线修正的过渡、骨盆界外节点衔接、重复 A 和切口边缘，检查极端压力下残差。连续颤动也会改变 E1 快照，E3 调用方需控制采样频率。

### 11.74 模块 E 第 3 批 沿程纹理及附件统一接入（0.4.140，vc183）

- `_step_belly` 在子宫推移和扩径净空之后同步 E1/E2。膨腹期间通常每 0.1 秒采样，比例累计变化 0.025 即提前更新，前 5% 渐入区阈值为 0.001。切换路线、进出膨腹和 `belly_snap()` 立即同步。逐帧基础形变、蒙皮与姿态失效流程保留。
- `rig.gut_unfold_solver()` 返回的 `s.strips[kind]` 对胃、小肠、结肠各持有 1024×1 RGBAH 的 `image` 和 `texture`。RGB 直接存脐相对 ab 米，食管无展开。切换路线时预计算每纹素左右节点和权重。仅 E2 builds 变化后评估候选，与上次上传的半浮点图逐纹素比较，最大向量差达到 0.2 mm 才整行更新，回静息强制清零。`s.uploads` 按实际更新的行数累计。材质初建绑定，更新沿用原纹理对象。
- `organ_vertex.gdshaderinc` 用宏在 vertex 调用点传入 CUSTOM0.x，在膨腹和子宫推移后按 (clamp(A,0,1) × 1023 + 0.5) / 1024 线性采样。路线显示管和断面 cut/cap 同步源材质参数。GutRope 副本清空采样器，默认黑色，避免在 Verlet 世界中心上再次展开。主着色器预算 1276/1315，varying 9/9。
- CPU 的 `belly_gut_offset_world(p,kind,A)` 将 `s.baked_offset(kind,A)` 加入 ab 位移后转世界。GutRoute 全路线供标签和气球，skin_indices 用原节点下标供 EndoscopePath、相机和 wall_aim。GutAnchor 对两端点应用同一函数后插值，保留 C3 绳交接。结肠入口 778–782 的共享 A 取首点，覆盖该 A 的两纹素都取首点。逐节点原解仍可用 `offset_at` 检查。
- 保护线投影在前 5% 膨腹内 smoothstep 渐入，骨盆下界外向固定肛端衰减。渐入期间允许保留静息线的保护线偏差。离散采样、重复 A、低频更新和 E2 原邻居表仍可能在快速膨胀、极端压力或切口附近产生残差。聚焦测试 `v0581_belly_unfold_hookup_check` 用 CPU Image 复核公式。PM 需在沙箱外检查 OpenGL 编译，Mobile 半浮点采样和手术表现待真机确认。

### 11.75 角色感觉第 1 批 统一感觉与疼痛分级引擎（0.4.141，vc184）

- 每个 OrganRig 各持有一个 `scripts/character/character_sensation.gd` RefCounted，复用现有 step(delta) 的正常与冻结分支，不另设处理节点。FaceExpression.sensation 只接引用，下一批再编排表情。内窥镜在 enter 时绑定实际目标，关机解绑。有效注入按实际接收量区分气液，钻孔激光按有效壁命中判断，电击读目标肠道的 shock_count 增量。
- 取最强刺激，乘 (1 − sedation) × (1 − unconscious)。0 平静、1 不适、2 中痛、3 重痛、4 临界的升档边界依次为 0.12、0.38、0.65、0.90。直接按目标值升档，低于当前档 0.07、0.30、0.55、0.80 对应边界连续 0.35 秒才降一级。死亡或 corpse_mode 立即清痛与急性反应，布娃娃另记标志。
- 肠道读取 raw_pressure 峰值、最高预警、壁疲劳、分段 HP、痉挛及穿孔与断裂。膨腹取物理比例、活动时显示比例及压力归一值的最大值。切口、抽出、夹取、器官拖动和 D1 各绳最大张力通过手术实例读取，直接遍历已有容器。另采集接触弹簧、冲击、穿刺、扩张、脱垂、泄漏、紧张、酸痛、疲劳、运动负荷、角色 HP。存活且 HP ≤ 10% 进入临界。镇静与昏迷仅有外部 set_suppression 接口，默认 0。肠段 blood 标签不表示实时出血。
- pain_value 指数上升/回落时间常数 0.06/0.32 秒，distension、sedation、unconscious 为 0.15 秒，fatigue 为 0.5 秒，acute_spike 即时起峰、0.28 秒衰减。snapshot() 按需覆写同一份遥测字典，跨帧留存请自行复制。has_state(flag) 读 active_special_states 位掩码，reset() 清空输出、滞回计时和外部输入，保留已消费事件的位置以免重放，下一步重新采样。聚焦测试 v0582_character_sensation_tiers_check。

### 11.76 角色感觉第 2 批 全特殊状态表情编排（0.4.142，vc185）

- 每个 FaceExpression 只读所属 OrganRig 的 sensation。自动表情在 neutral / idle_micro 生效，手动预设、口型与形态键保留优先级。内窥镜占用张口时仍可响应眉眼，外部开口量作为下限。没有感觉引用时沿用原有表情逻辑。
- PAIN_POSES 按 pain_tier 给出眉压、眯眼、抿唇和喘息目标，pain_value 在档内细调。0 放松，1 轻皱眉，2 抿紧，3 抬唇眯眼，4 加深眉压与喘息。眉眼、嘴唇、下颌分别按每秒 17、9、8 的速率指数跟随。复用实例目标字典和既有眼睑余量，不新增头颈运动或网格重建。
- _sense_pose 按接触、肠压、痉挛、穿孔断裂、内窥镜操作、手术、冲击、穿刺、扩张、脱垂和损伤调整紧绷、眯眼与吸气。持续按压沿用接触弹簧和感觉滞回。acute_spike 叠加紧眨眼与短促吸气。第 1 批 WOUND / PULL 仅有持续位，因此在切开与起拉上升沿补一次 0.55 强度、0.28 秒时间常数的局部反应。保持不重复触发。
- distension 随呼吸微张嘴唇，fatigue 减慢、减弱微动作并加重眼睑。镇静与昏迷以剩余清醒度削弱面部反应并放松下颌。death ≥ 0.5、DEAD、RAGDOLL 或 corpse_mode 均从最后实际权重向半闭眼 0.58、下颌 0.10 和其余面部通道归零收敛，保留外部开口约束。
- 聚焦测试 v0583_expression_special_states_check 在主场景创建分身，读取实际表情通道，验证分档、帧率、尖峰、特殊状态、抑制、死亡与隔离。回归 v0582_character_sensation_tiers_check、v0564_check、v0568_interact_press_release_check、surgery_check。

### 11.77 GB-112 第 1 批（0.4.143，vc186）

- EndoscopeUI 在对数映射前判断滑条位置 ≥ max_value − 0.001，顶端吸附至气体 40 / 液体 35 ml/s。force_max_flow 仅跳过模块 A 的 2 级减半、3 级停注，独立于调试开关。退回、预设、当前工具的流量 setter、换工具、重置、抽出和退出会清掉强制状态。换工具时仅把原先强制的那一项恢复默认，避免切回时显示满格却受保护。GutPhysics.INJECT_LIMIT 仍为 1.15。
- GutRoute.SI_RADIUS_SCALE = 1.12。真实和经典布局加载时将小肠路线 R、网格 CUSTOM0.yzw 与顶点绕截面中心同步放大。内窥镜、锚点和断面沿用 R，包络与展开沿用 _gc_radius。GutRope 的基础半径从 5.3 调至 5.936 mm，通道端口按路线局部半径补偿静息鼓起。二进制资产未变。
- 手术扯肠按绳保存 hide_iv 和两端方向。重复命中在可用 along 范围重新找最近点。每窗最多占路线的 36%，首尾各留 1%，窗间至少留 3%，给第三处留空间。只合并存活窗口，放回后清除对应悬挂。每根绳复制器官材质后清空 gut_eat、gut_pull0，避免继承第一处体内裁切和拉直。
- OrganRig.set_gut_pulls 按 along 排序，第一组方向 w 存两个分界，gut_pull_extra 存其余两组。organ_vertex.gdshaderinc、路线和 CPU 锚点按间隙中点选窗，扯直尾段不越界。短绳按静止长度限制通道固定点，迭代后同时约束相邻距离和到另一出口的剩余长度。保留零网格重建。
- v0584_flow_override_smallgut_secondpull_check 验证两种工具的临界注入、两份布局的旧半径基线、同位置二次扯出、松钳和放回。共享顶点 include 有改动，PM 在沙箱外跑 OpenGL fix_check，并在 Android Mobile 上确认多处接缝和强制流量提示。

### 11.78 GB-112 第 2 批（0.4.144，vc187）

- 常规、尸体、检查床和分身的乳摇由物理帧推进。BreastPhysics 保存两侧父空间的位移和旋转端点，主角与分身在渲染帧按物理插值分数写回两根骨。重置和传送断开历史。车、飞机仍由 seat_process 直接更新。每步最长 1/240 秒，每次最多 24 步，等分本次有效时长，避免非整数子步时锚点速度与位移错配。
- 膨腹沿用 round 的 0.45 至 1 渐变。满量时上下半径 215 / 203 mm，使上下轮廓指数除以半径平方近似相等，腹顶曲率连续。无偏置时圆心位于脐下 9 mm，半宽 201 mm，后半径 110 mm。organ_common_extra.gdshaderinc 和 OrganRig 单点、批量皮肤位移的下垂系数同步降至 0.09。BellyEnvelope 与 GutUnfold 复用 OrganRig 的场，belly_f 不变。
- VisualMotion 沿用 v0564 的转速中值滤波与头颈响应。挪步按转速和相位渐入渐出，踝部偏航、侧移最多 6 mm，重心向支撑脚移最多 4 mm。v0562 改验交替低挪步。
- GutRope 材质副本单独清空 gut_pull_extra 的 10 个 vec4。v0585_breast_belly_shuffle_check 覆盖插值、衰减、腹壁采样、挪步和材质隔离。PM 在沙箱外补跑 OpenGL fix_check，高刷新率与 Mobile 轮廓待真机确认。

### 11.79 GB-114 膨腹上下缘（0.4.145，vc188）

- 0.4.144 站姿蒙皮实测。下乳缘和躯干是同一表面。乳房骨骼权重跨过 1% 的相邻点靠近椭圆中心，按原径向投影后，满量时下乳缘三角形边最长拉至原长的 3.72 倍。耻骨附近有边跨过投影中心，拉至约 91 倍。没有发现独立乳房材质漏传或需要更改乳摇锚点的证据。
- 躯干与外瓣沿用同一皮肤材质，64 对蒙皮顶点满量时仍重合。外瓣内缘随皮肤外推，前庭首行用 vulva_soft，不接收膨腹。按 _rim_s 插值比较 72 组对应点，最大间距从静息约 0.00017 mm 增至 45.8 mm。
- OrganRig 的单点、批量拾取和 organ_common_extra.gdshaderinc 同步把近轴射线起点向背侧移，按交点选前后半椭圆，保留 §11.78 的椭圆参数、上缘遮罩与下垂系数。只在下肩以外让皮肤和颤动从 −140 mm 至 −170 mm 收束。满量下肩采样到 −139 mm，前庭接合边最高约 −174 mm。这样前庭另一端与内部连接保持原位。belly_common 的肠管公式沿用 0.4.144，BellyEnvelope 继续采样变形皮肤，GutUnfold 沿用该包络。
- v0586 施加乳摇冲量后以 0.05 步长扫描 k，比较外瓣两道连接、跨权重边和耻骨边长、拾取误差、圆顶肩部和斜射线交点。PM 在沙箱外补跑 OpenGL fix_check，Android Mobile 需检查满量及动作中的上下缘。
- 最终无头采样中，外侧间距为 0，前庭最大间距约 0.00021 mm，跨乳房权重边及耻骨采样边最大长度比分别约 2.41、6.02。v0538 的 +10、−10、−13 cm 肩部分别为峰值的 86%、88%、79%，巨胀子宫半轴 133 / 144 / 124 mm，距前壁 30 mm。仅余基线失败 no gut in the uterus core。另测 5000 ml 时，子宫前后半轴由基线 129.7 mm 变为 125.8 mm，腹壁间距检查通过。

### 11.80 GB-115 安卓导入资源瘦身（0.4.146，vc189）

- 按用户要求，人物和内脏贴图完全保留原始无损导入设置。地图和载具的适用颜色贴图用 WebP 0.82、上限 1024。刺刀漫反射及不透明武器颜色贴图用 0.78、上限 512。刺刀法线和打包材质通道采用 512 无损导入。保留原有 mipmaps 和法线导入设置，继续使用 Android Mobile。
- 跑道分类依赖 `city_6.png` 的像素阈值，伤口回退路径会读 `wounds.webp` 的像素。两者保留原尺寸与无损导入，品牌和 UI 图标同样保留无损。
- 12 个非角色 GLB 关闭自动 LOD、影子网格和空动画导入，保持网格压缩开启。导入场景原本已引用外部贴图，无内嵌贴图可移除。对比了导入前后的节点路径、变换、材质引用与主网格三角形位置及绕序。角色 GLB、武器二进制场景及器官网格沿用原文件。为让空缓存检出保留自定义导入设置，55 组非角色 GLB 提取源图及其 `.import` 保留版本控制例外。角色提取贴图沿用忽略规则。
- Godot 4.7.2 重导入实测。13 个 `.scn` 从 52.36 降至 40.08 MiB，145 个可映射 `.ctex` 从 34.43 降至 23.64 MiB，合计 86.79 → 63.72 MiB，节省 23.07 MiB（26.58%）。18 张人物贴图与 13 张内脏贴图的导入体积逐个与基线相同，两类均节省 0 MiB。缓存全量贴图口径为 38.22 → 27.42 MiB，包含 3.78 MiB 的无资源映射旧缓存。
- PM 导出后记录 APK 实际大小，Android Mobile 真机对比角色和工具近景、飞机贴图、房间和城市影子与帧率，实测跑道、车机上下座、检查床和手术工具交互。

### 11.81 GB-116 内窥镜口腔与肛门入口（0.4.147，vc190）

- 当前角色的张嘴由 FaceExpression 的 jawOpen 形态键驱动。旧版仅靠唇骨的说明只适用于回退路径。EndoscopeMode 取实际对象 OrganRig.face_expression，提前 35 mm 开始张口，未全开时停在唇前 15 mm。留置和反向经口穿出也保持开度。牙齿随形态键移动，额外下移舌骨让出通道，不写头颈骨。
- EndoscopeSites 用头骨姿态变换全开唇缘中点，沿牙缝进入、向舌上方抬升并过渡到咽部。肛环最近的一对皮肤顶点由 C_Hip_a 驱动，原 C_Spine_a 坐标系在诊床上偏离约 29 mm。OrganRig 将髋骨上的开口与轴转回腹部坐标系供现有扩张 uniform 使用。肛管前 42 mm 对轴，至 70 mm 渐接回直肠。两端限制弯曲段位移，镜头仍可转向。
- v0588_endoscope_entry_check 复算形态键、蒙皮与管线 Catmull-Rom 环，检查站姿、诊床分身、腹胀、疼痛表情、留置与双向穿出。换模型后复核 Head_0 的唇缘顶点 2178、300 和 OPEN_LIPS。v0490 按当前形态键检查牙舌运动与平滑复位，v0472 对齐桌面探头默认左上布局。
- 无头检查无法验证实际光栅化和皮肤裁孔边缘。PM 在 OpenGL 和 Android Mobile 上复核近景及动作切换。

### 11.82 GB-118 第一人称徒手连击第一批（0.4.148，vc191）

- 第一人称站立并收枪后左键出拳，F 踢腿。GameRoot 统一处理 F，检查床分身手术优先，其次载具、观察聚焦，最后才踢腿。持枪仍走开火路径。触屏布局新增 punch、kick。载具、检查床、手术、拖拽、死亡或布娃娃状态会阻止或中断攻击。
- 在仓库根目录用 Blender 4.5 后台执行 `tools/build_melee_clips.py`。源文件留在工作区 gb118/sources。Quaternius UAL1/2 Standard（CC0）提供 Jab、Cross 和 Hook/Rec，右上勾拳改自 Cross。Carnegie Mellon University Motion Capture Database 的 135_07 提供右回旋踢和下劈基础，144_05 镜像为左前踢。仓库只收录重定向结果。脚本依赖系统 python3 和 Pillow 绘制骨架检查图。
- `melee-clips.json` 用 SoftLoco 的 19 骨局部增量四元数。events.hit 与 cancel 均为秒，limb 指向未来扫掠用的手或脚。取消窗口从片长 72% 开始，收招后 0.9 秒重置。当前无命中判定和分身伤害。
- `melee_combat.gd` 在走跑与武器 IK 后叠加，淡入淡出各 0.1 秒。拳法保留髋腿，腿法锁水平移动，结束恢复双手原目标。头骨与相机不跟随动作。串行检查 `v0589_melee_combat_check`、`v0564_check`、`v0585_breast_belly_shuffle_check`。后续在真机复核冲刺、转身时的手脚取景和触屏手感，再接分身命中扫掠。

### 11.83 GB-118 第一人称徒手连击第二批（0.4.149，vc192）

- 拳法以相机俯仰为目标，限制在 ±0.38 弧度，按 24/s 指数平滑，随原 0.1 秒淡入淡出。脊柱根部分担四分之一，肩部承担其余部分。眼位同步后若腕至中指根线段靠近镜头，从上臂根部转开，目标间距 0.17 m。沿用站姿眼位和无滚转视角，腿法不驱动镜头，近战不写头骨。
- Blender 运行根目录下的 `tools/build_melee_clips.py`，源仍在 gb118/sources，检查图和 `melee_audit.txt` 在 gb118_b2。仅 `kick_spin_axe` 扩大横扫和转体。以 +Z 朝向计算峰值偏航，髋部 39.70° → 45.71°，髋至 C_Spine_c 累计 24.33° → 54.27°。支撑脚最大偏移 0.83 mm，颈部最大相邻帧转角 1.99°。击打仍在 0.45–0.55 秒，取消仍在 0.706–0.98 秒。
- 桌面左键沿用持枪开火优先。徒手按下时捕获鼠标用准星，未捕获用点击点。只执行一次 `_try_begin_interact`，包括原直接拾取与近邻回退，成功即由互动接管，松开照旧结束拖拽。失败且允许近战时当帧出拳。触屏出拳和踢腿直接调用攻击入口。
- 物理帧完成眼位与护手修正后，在 events.hit 内用胶囊覆盖上一帧至当前帧的手腕或脚踝轨迹，起点裁到窗口开头，拳半径 8 cm，脚半径 9.5 cm。只查第 6 层，排除自身 RID，再用 hitbox_host 过滤自身和非 clone_dolls 节点。每次成功起招（含连段）递增 swing_id，按目标实例 ID 去重。
- 玩家信号 `melee_hit(info: Dictionary)` 提供 target（分身）、collider（部位碰撞体）、bone（受击骨）、zone（CombatDamage 分区）、limb（攻击骨全名）、hit（轨迹上靠近碰撞体中心的世界点）、dir（归一化世界运动方向，静止用视线水平朝向）、clip 和 swing_id。暂不调用伤害或受击反应。
- 串行跑 `v0590_melee_hitbox_polish_check`、`v0589_melee_combat_check`、`v0564_check`、`v0583_expression_special_states_check`。冲刺、转身时实际取景及触屏手感待真机确认。

### 11.84 GB-118 第一人称徒手连击第三批（0.4.150，vc193）

- 按左刺拳、右直拳、左摆拳、右上勾拳顺序，片长为 300、360、380、370 ms，到顶为 116.7、133.3、150、133.3 ms。JSON 的 events.contact 是源曲线的归一化采样位置，apex、hit 和 cancel 以秒为单位。保留原采样密度，起手收肩，95 ms 加速伸拳，到顶停 33 ms 再收招。命中从到顶前 30 ms 至后 55 ms，片长 64% 起可接下一拳。
- 出拳前 75 ms 消除站立自由观察的偏航差，之后身体跟随视角。保留源动作转腰，随俯仰调整脊柱前倾。眼位同步后把相机射线变换到胸部局部坐标，按肩位和臂长求射线与可达球的交点，解析求肘位并对齐手腕和中指根。随后仍执行护手避让和第 6 层扫掠。第一人称 FOV 到顶增加 1.25°，100 ms 平滑归零，不改变视角旋转或用户的 FOV 设置。
- 三踢仅重做双侧肩、上臂、前臂和腕轨道。手腕相对前臂保持静息旋转，护手跟胸腔转动。回旋踢和下劈时右臂后下摆，前踢左前臂小幅下摆。脚、髋、躯干、颈部和腿法事件沿用上一版。
- 仓库根目录执行 `MELEE_WORK=/workspace/notes/wip/gb118_b3 MELEE_SRC=/workspace/notes/wip/gb118/sources /workspace/notes/wip/gb72/blender/blender --background --factory-startup --python-exit-code 1 --python tools/build_melee_clips.py`。工作目录默认在 /workspace/notes/wip/melee_audit，保存骨架图和审计记录。
- 串行检查 `v0591_punch_aim_impact_check`、`v0589_melee_combat_check`、`v0590_melee_hitbox_polish_check`、`v0564_check`。新测试用 60 Hz 站立姿势，从第 4 帧到峰值比较手腕沿视线的速度，覆盖俯仰 0°、±35°、±55° 和初始偏航差 0°、45°。手臂与躯干间距用骨段近似。真机复核连续转身出拳、触屏连段、FOV 手感和踢腿时衣物与手臂交叠。

### 11.85 GB-122 伙伴模式第一批（0.4.151，vc194）

- `game_root.gd` 持有 `companion_system.gd`。N 与触屏共用 2.2 m 水平距离和世界层视线检查，列表可操作同地图任意距离的分身。保留 G 收枪和飞机起落架。检查床优先复用普通空闲分身，分身总数仍限 8。
- `clone_doll.gd` 的 companion 留在节点上，附身交换 rig 时不交换身份。持枪伙伴隐藏挂件、保留武器 ID 并解除持枪冻结，解除伙伴恢复持枪外观，重新附身走原武器交接。死亡暂停，复原起身后重新判定资格。
- 切图暂关活伙伴碰撞，在玩家脚边逐圈验证地面高度、视线、胶囊净空（层 1 和 2）和队友间距。无安全点时保留隐藏节点并告警。尸体留在原图，异图禁止附身、复原和伙伴操作。
- 单对互动由 begin_interaction / end_interaction 管理，解除、死亡、附身、切图和移除会发出 interaction_ended。第二批 0.4.152 再接入 WANDER / FOLLOW 移动。串行检查 `v0592_companion_identity_check`、`v0407_check`、`v0426_possess_independence_check`、`v0428_possess_highlight_check`。触屏布局待真机确认。

### 11.86 伙伴模式第二批（0.4.152，vc195）

- 分身根为 CharacterBody3D，body_hit 指向自身。脚底支撑、0.3 m 抬阶和三种姿态胶囊对应玩家实现。附身、复原和传送后由 finish_relocation 同步碰撞、插值与命中箱。
- companion_system 共享最近 128 个地面路点。跟随启动距离 2.8 m，停止距离 1.7 m。移动决策约 8 Hz，远处和待机约 2 Hz。视线与胶囊扫掠决定能否直达，绕行时从最近路点向前探测最多 16 段。连续受阻至少 3 秒才尝试安全落地，失败和切图等待均隔 0.75 秒重试。
- clone_doll 在物理帧推进移动与单次姿态更新，沿用 SoftLoco 冲刺和疲劳链路。互动期间看玩家头部，结束或距离超过 4 m 恢复调度。待真机确认 City 楼梯、护栏、多人挤门、跑后呼吸和八人帧耗。
- 60 Hz 无头串行验证 v0593_companion_follow_check、v0308_check、v030_check、v0564_check、v0592_companion_identity_check 均 exit=0、fails=0。v030 更新了过时的版本断言。v0407_check 为 exit=1、fails=2，与 1e232ba 对照一致（0.4.07 / 50、跑步过渡帧）。退出时仍有 RID 回收提示。
- v0593 实测走跑 1.06 / 4.90 m/s，堵墙 3.03 秒后落在距玩家 1.35 m 处，停跑 1.5 秒疲劳值从 0.7625 降到 0.5958。八人 AI 调度均值 0.0811 ms/次，不含物理、动画和渲染。

### 11.87 Mixamo 全身动作与伙伴间距（0.4.153，vc196）

- 在仓库根目录用 Blender 4.5.18 执行 `blender -b --factory-startup --python-exit-code 1 -P tools/build_melee_clips.py -- <FBX目录>`。输入为 11 个 X Bot 无皮肤 FBX（Blender 读取行走 30 fps、低爬 24 fps，其余 60 fps），沿用 JSON 中的步幅与战斗事件。镜像 Hook、Uppercut。只保留纵向位移，按蒙皮最低点校正地面。
- 五个循环各 40 帧，按 SoftLoco 的周期采样约定省略重复尾帧。两种爬行共用 Low Crawl。12 段均为 19 骨四元数，禁止写 C_Head_a。出拳沿用下身移动遮罩和准星 IK，踢击叠加 hipY。回归见 v0564、v0589–v0591、v0594。
- 伙伴启停 4.2/2.8 米，跑步阈值 7 米或玩家冲刺，避让半径 1.35 米。Room / City 闲逛半径分别为 1.9–2.75 / 2.65–3.85 米。脱困和切图优先选 2–2.8 米落点，空间受限时由近圈补位，保留碰撞与视线检测。回归见 v0593。

### 11.88 拳法节奏、低位打击与肩肘保护（0.4.154，vc197）

- 四拳按左刺拳、右直拳、左勾拳、右上勾拳排序。时长分别为 480、560、600、580 ms，峰值落在 60 Hz 的第 13、16、17、16 帧。构建脚本以峰值时间除以时长定位归一化 contact。沿用 §11.87 的 Blender 命令，在 FBX 目录参数后加 `--punches-only` 只重烘四拳。
- 起手 25% 完成转身与蓄力。腕部沿目标轨迹用 smoothstep 加速、减速，峰值后停留全程的 9%，再平滑收回。命中窗从 35% 至停留结束，59% 起可连击。第一人称视野脉冲仍跟随峰值。
- 按下时确定拳型。俯仰角大于 −18° 走标准四连，−42° 至 −18°（含两端）左右直拳交替打身体，低于 −42° 交替抬肘下砸（540 ms，第 15 帧到顶）。低位复用左右直拳轨道，特殊轨迹由胸部坐标系内的腕部目标和肘部弯曲方向决定。下砸单独复制事件，保留原轨道的 contact。
- 消除胸骨绑定旋转后按解剖轴计算。下视时前倾增加俯角的 40%，程序前倾封顶 30°，三节脊柱分配 40% / 30% / 30%，动捕脊柱旋转保留 12%。肩部沿前方伸展，竖直分量只允许上移，锁骨下压限 12°。伸臂预留 1.2 cm，腕部对准修正限 28°。保留 17 cm 视点避让目标及 15 cm 验收下限。
- v0591 在 60 Hz、偏航差 0° / 45° 下逐帧检查。俯角 25°、35°、55°、70° 时，出拳侧锁骨最大下压 12.00°，肩根未下移，肘部离胸部中线的横向距离至少 2.88 cm，到髋颈轴线的距离至少 20.38 cm，实测最大前倾 33.61°，双手离相机至少 16.85 cm。上述四个角度、平视和仰视 25° 对分身各命中一次。v0590 上下拳高度差 20.28 cm，冲刺净空 16.94 cm。
- Godot 4.7.2 无头串行测试 v0564、v0589、v0590、v0591、v0594、v0595 均为 exit=0、fails=0。v0595 覆盖路由边界及双参数调用。四拳原始轨道最低离地 11.8 cm，近战库无头骨轨道。场景测试退出时仍报告 RID / ObjectDB 资源未释放。受保护文件哈希 189/189 一致。

### 11.89 城市海洋与水下空间（0.4.155，vc198）

- 城市海面中心为 (−269, −4.6, 29)，X 为 −1769 至 1231，Z 为 −1471 至 1529。运行时隐藏 Sea_MAT_Water_0 并排除旧碰撞。东岸按实测地形续接沙坡，外海水深约 5.85–7.45 米。可从 (298, 100) 沿 +X 走向深水。
- OceanWaterSystem（组 ocean_water）提供 is_in_water_bounds、get_water_level_at、get_seabed_height_at、get_submersion_depth、is_point_underwater、raycast_water_surface、spawn_splash、is_camera_underwater。范围沿用原海面投影，陆地下方也可能有水，武器先检查实体遮挡。波高与顶点共用时间和双正弦参数，三角形内部由 GPU 插值。
- 水下相机使用独立 Environment 副本和折射层，出水淡出，切图立即还原。海床与石块共享焦散着色器。水花池上限 16，覆盖枪击、进出水、涉水。游泳动作和移动控制留给 0.4.156。
- 回归入口为 v0596_ocean_water_check、v0564_check、v0593_companion_follow_check。Android Mobile 画面及性能待真机确认。

### 11.90 水面游泳与潜水（0.4.156，vc199）

- 玩家与活同伴共用 `scripts/swim_motor.gd`。仅在城市且海洋可见时查询脚底浸深，1.05 米进入、0.87 米退出。水面跟随波浪，脚底目标在水下 1.18 米。水花复用海洋节点每人 0.32 秒、0.42 米的节流，潜水时关闭尾流。
- C / Ctrl / 触屏下蹲或向下看超过 25° 并前进可下潜，向上游或按住空格上浮。水下冲刺仍用蛙泳。切图时清空游泳状态。通过 `is_swimming()`、`is_underwater_diving()` 和 SoftLoco 的 `get_active_swim_clip()` 查询。
- Blender 4.5.18 用 `-b --factory-startup --python-exit-code 1 -P tools/build_swim_clips.py -- FBX_DIR` 烘焙。三段 60 Hz 源动作各采 40 帧，环形采样不重复终点。蛙泳仅取 Swimming_To_Edge 的 1–76 帧，排除抓边。俯仰叠加在髋骨上，游泳期间停用头骨注视写入。
- 串行回归用 v0597_swimming_check、v0564_check、v0593_companion_follow_check、v0596_ocean_water_check。真机复核触屏操作、头部出水高度与第一、第三人称切换。

### 11.91 蓝海、自然岸坡与出水跳跃（0.4.157，vc200）

- 只读检查城市 GLB 后，按海拔 −4.6 米截取与水面相交的非垂直地面三角形。共 16 个网格、1025 个交面，涵盖 Boulevard A–D、Hotel A–D、BusinessDistrict A/B、Island、Little Havana 1/3、RichArea A–C。按 0.5 米端点容差拼接，得到 9 段，截线总长约 6.16 公里（Hotel 与 Boulevard 合计 2 段，BusinessDistrict 2 段，Island 和 Little Havana 各 1 段，RichArea 3 段）。依据地面节点和面法线识别，跳过垂直墙、机场、桥墩、港口和码头。换地图后需复核分类。
- 海洋初始化时采样交面及相连陡坡，双向传播高度，城市网格间隔 2.5 米。沙底、碰撞和岸边高度查询共用同一网格及三角形对角线。水面双向波与 CPU 查询共用波幅、相位和时钟，片元叠加细波、逆光透射、闪光与泡沫。透光率按海床水深和观察角估计。水下减淡雾与折射，增强焦散及光束。
- 玩家水面跳跃初速 9.2 米/秒，冷却 0.85 秒，上升段避免重新进入游泳。水下跳跃上浮，按住下蹲持续下潜。触屏游泳使用独立下潜长按和上浮按钮。同伴游泳跟随起步 5.2 米，停止 3.6 米（水下 3.5 米），冲刺 8.2 米，分离半径 1.8 米。
- 水花池预建 16 份，共用多层四边形网格。使用 assets/vfx/water 内 Kenney CC0 的七张贴图与随附许可。着色器用亮度与透明度合成遮罩。打包需包含 PNG 及对应 .import。
- 串行测试 v0598_check 遍历海床三角形，v0596_ocean_water_check 抽查 16 处碰撞与贴图，v0597_swimming_check 检查键鼠和触屏按钮、游泳及出水上岸，另跑 v0593_companion_follow_check、v0564_check。OpenGL 兼容模式可用软件渲染检查编译，Android Mobile 的透光、水花、操作与帧率待真机确认。

### 11.92 第一人称游泳视野与蹲伏爬行动作（0.4.158，vc201）

第一人称游泳眼点跟随颈部高度和潜水俯仰，视线略向下，转向和游速保持原逻辑。每种泳姿用实际 Camera3D 采样 40 帧（1280×720，垂直视角 62°）。任一侧手腕或肘关节进入视锥且归一化坐标落在 x 0.05–0.95、y 0.08–0.98 内即计为可见。净距取眼点到两侧肘腕线段的最小距离。

| 泳姿 | 可见帧 | 可见点 x | 可见点 y | 最小净距（米） |
|---|---:|---:|---:|---:|
| 踩水 | 28/40（70%） | 0.127568–0.907993 | 0.595216–0.880648 | 0.17387 |
| 水面蛙泳 | 25/40（62.5%） | 0.073780–0.928895 | 0.482715–0.713604 | 0.17485 |
| 水下蛙泳 | 26/40（65%） | 0.076160–0.925338 | 0.596352–0.828481 | 0.19398 |
| 自由泳 | 20/40（50%） | 0.063385–0.913867 | 0.191504–0.889871 | 0.16526 |

蹲行、低蹲待机和爬行换用 Mixamo X Bot 动作，匍匐待机从爬行第 69 帧加入 4.8 秒呼吸循环。八个更新片段均为 19 条四元数轨道、40 帧，无 C_Head_a。其余 21 个片段与 51289d2 逐字节一致。

| 片段 | 最大首尾角差 | 最低关节离地（米） | 最大模长误差 |
|---|---:|---:|---:|
| crouchWalk | 3.13900° | 0.117916 | 0.000000238 |
| crouchIdle | 0.12511° | 0.166322 | 0.000000119 |
| proneWalk、crawl | 3.77833° | 0.002597 | 0.000000238 |
| proneIdle | 0.05595° | 0.066339 | 0.000000119 |

Godot 4.7.2 无头串行测试 v0597_swimming_check、v0594_mixamo_anim_check、v0564_check、v0593_companion_follow_check、v0599_check 均为 `exit=0`、`fails=0`。日志位于 `/workspace/notes/wip/gb136_04158/`。

- `player_controller.gd` 在水中按 `swim_motor.gd` 提供的身体俯仰计算眼点，沿前方偏移 0.115 米，沿上方偏移 0.042 米，再经过原有平滑与头颈避让。水平观察时镜头下倾 0.14 弧度。水下测试输入俯仰为 −0.65 弧度。头、颈和胸椎关节点均在视锥外。无头投影无法验证实际水面遮挡和皮肤裁切，待真机确认。
- Blender 4.5.18 在仓库根目录运行 `-b --factory-startup -P tools/build_swim_clips.py -- /workspace/notes/wip/mixamo_ocean`，再运行 `-b --factory-startup -P tools/build_crouch_prone_clips.py -- /workspace/notes/wip/mixamo_04158`。两个脚本共用 SoftLoco 静止坐标、重定向和循环编码。自由泳只对上臂和前臂追加平滑，保留交替打腿。重烘焙后的文件哈希一致。
- 蹲伏爬行按蒙皮顶点计算 hipY，关键帧预留 9 毫米，帧间中点最小蒙皮余量 8.218 毫米。表格为 Godot 骨架采样结果，含半帧。v0599_check 按原始 JSON 字节核对未改片段。部分场景测试退出时仍报告资源泄漏。

### 11.93 游泳划手、入水水花与海浪（0.4.159，vc202）

用 Blender 4.5.18 运行 `tools/build_swim_clips.py`，输入目录为 `/workspace/notes/wip/mixamo_ocean`。本版保留 `51289d2` 的 26 段非游泳动作，包括恢复的 `crouchIdle`、`crouchWalk`、`proneIdle`、`proneWalk`、`crawl`。只重烘焙三段游泳，每段 19 骨、40 帧、quat，均无头骨轨道。生成器对序列化数据逐帧和半帧检查，含跨循环插值。

| 动作 | 最小手距 / 横向间距（米） | 接缝（弧度） | 第一人称可见率 | 眼到前臂最小距离（米） |
| --- | --- | --- | --- | --- |
| 蛙泳 | 0.261062 / 0.261061 | 0.043126 | 52.5% | 0.16782 |
| 踩水 | 0.269243 / 0.268734 | 0.050877 | 45% | 0.17634 |
| 自由泳 | — | 0.092685 | 50% | 0.16873 |
| 潜水蛙泳 | 同蛙泳 | 同蛙泳 | 55% | 0.18417 |

v0597 在 1280×720 采样，每组 40 帧。头、颈、胸关节均在视锥外，最近 0.07498 米。自由泳观察 310 个物理帧，包括同伴追到冲刺距离的时间。玩家 LRLRLRLRL（左 5 右 4，交替 8/8），同伴 RLRL（各 2，交替 3/3）。13 次手部触水点与水花中心误差均为 0 米，骨架局部横向绝对偏移 0.07975–0.27627 米。每臂出水 0.025 米后重新允许触发，冷却 0.4 秒，水花寿命 0.46 秒。

上表的手距与接缝来自 Blender。v0599 和 v0594 通过 SoftLoco 对 Godot 骨架各采样 80 次，蛙泳手距 0.260854–0.880532 米，踩水 0.269062–0.900574 米。上臂、肘和手关节到中线的最小横向余量分别为蛙泳 0.127401 米、踩水 0.102007 米。

三组 Gerstner 波振幅 0.205、0.090、0.045 米，合计上限 0.340 米，水平系数 0.8。静水深 0–2.4 米平滑减幅。CPU 反算水平位移三次。v0600 在 XZ=(360,100) 对四档平底深度各取 1200 个样本（60 Hz），正向位移后查询水高的最大误差 0.0000025364 米。6 米深处起伏 −0.293008 至 +0.328707 米，最大水平位移 0.203889 米。0.3 米深处起伏 −0.012590 至 +0.014124 米，零深度无位移。v0598 岸坡 16 个网格、1025 面，最大坡角 26.981428°。

浪尖按高度与坡度混合值 0.12–0.31 渐显，岸沫按水深和场景接触距离中较小者在 0.03–1.25 米渐隐。同一时空采样下，离线复算无额外遮挡的泡沫项，水深 0.1、0.6、6 米时均值分别为 0.334506、0.178942、0.027759，超过 0.3 的样本数分别为 529、286、37。此数据为公式采样，无法反映实际屏幕覆盖率或水面网格三角形内插误差。

日志目录 `/workspace/notes/wip/gb138_04159/`。Godot 4.7.2 串行无头 v0596、v0597、v0598、v0599、v0564、v0594、v0600 最终均 exit=0、fails=0。部分主场景测试退出仍有 RID/ObjectDB 泄漏提示。OpenGL3 Compatibility（Mesa llvmpipe）轻量探针覆盖 ocean_water、underwater_seabed、underwater_shafts、underwater_screen、water_splash，exit=0，编译错误 0。未截图。掌指蒙皮、海面遮挡、岸沫与水花观感及 Mobile 性能待真机确认。

### 11.94 伙伴同步乘车（0.4.160，vc203）

VehicleSystem 按 slot_index 升序选当前地图可行动伙伴。跑车副驾镜像驾驶眼点，复用 SeatPose，手掌 IK 目标在大腿上。战机、检查床无乘客位。开门结束、切图释放、解散、死亡或移除时清座。回归用 v0601_companion_vehicle_check。

### 11.95 蛙泳、海面与站姿（0.4.161，vc204）

- Blender 4.5.18 用 `-b --factory-startup -P tools/build_swim_clips.py -- /workspace/notes/wip/mixamo_ocean --arms-only` 重烘 swimBreast（Swimming_To_Edge）和 standIdle（Catwalk_Idle）。掌向用指骨静止坐标确定。SoftLoco 移除上臂后拉，保留躯干直立修正。v0599 校验其余 27 段不变。
- 海面禁用城市距离雾，自行混合蓝色地平线。水下相机改用指数雾。第一人称游泳 near 0.025 m，水面模式按眼点、邻域及近裁面采样抬升，潜水时释放。低头并前进仍按原操作潜水。
- v0602_check 覆盖双臂、掌向、海色、三档低头和潜水。移动端水色与浪面过渡待真机确认。

### 11.96 动态天空（0.4.162，vc205）

`game_root.gd` 在载具相机之后更新 DynamicSkySystem（优先级 30）。城市天空用 6 步积云采样，140–480 米布置 120 个预分配云片，XZ 周期 2240 米，风速 (5, 1.7) 米/秒。太阳方向取 CityLights/Sun 的全局 +Z，同步海面高光。光束和镜头光斑共用一个加色层。房间或海面下隐藏云片及叠加层。回归用 v0603_dynamic_sky_check，另在真机检查穿云过渡和 GPU 帧耗。

### 11.97 海洋（0.4.163，vc206）

潮汐与岸浪驱动湿沙，水位按位移后三角面采样。半径 23 km 的远海圆盘随相机移动，高空衰减细纹，水下加入斯涅尔窗与全反射。地图外支持水位和浸没查询，武器射线仍限地图内。回归见 `v0604_ocean_tide_horizon_check`。

### 11.98 疏云与蓝天（0.4.164，vc207）

天空和光束共用扭曲噪声云场，远海同步天际色。12 组云岛按扇区重排，复用 60 个实例。覆盖率与跨区间距见 v0603_dynamic_sky_check。

### 11.99 枪械双手与踢腿（0.4.165，vc208）

四枪共用肩父骨空间 IK，瞄具对齐后沿视轴复核可达距离。长枪按护木截面与泵动位移定位，手枪左手包握，右食指按各枪 Trigger_Mesh 定位。换弹、拔收枪仍交还动画。三种踢腿末段混合由 100 ms 增至 210 ms，入场、命中与取消窗口不变。

用 v0606_weapon_grip_kick_check 检查双手骨点与踢腿回位。指尖为末节方向外推，骨点检查不能替代真机蒙皮穿插与机瞄眼距检查。

### 11.100 城市泳池（0.4.166，vc209）

OceanWaterSystem 在地图生成碰撞前调用 city_pool_system.gd。按水面实例和高度拆出 17 处，在池体局部坐标中裁切共享网格的实例副本，异形池取外接矩形。Villa 3 与 Hotel E 顶层按池沿旋转。高层池深 1.6 米，其余 2 米。水面独立于海潮，镜头与角色通过三维浸没深度排除池底以下空间。回归用 v0607_city_pools_check，移动端水面折射与池沿接缝待真机确认。

### 11.101 角色控制视角与全向奔跑（0.4.167，vc210）

控制输入用 is_control_mode()。第一人称隐藏头发、机瞄与肩后持枪分别看 is_control_first_person() / is_control_third_person()。旧 set_first_person(false) 仍进入观察。J 和触屏「切视角」调用 toggle_control_view()，不重置角色或装备。V 留给载具。GameSettings 的 camera 分组保存默认视角与肩后纵向视距，右偏 0.41 米另计。

_clear_camera 从碰撞体中轴扫球，按近面半对角线与 near 计算包围半径，再留 12 毫米。第一人称先做颈部和泳姿水面修正，肩后碰撞立即收臂、离墙平滑恢复。奔跑按输入与前向夹角的余弦连续调速，按实际速度推进步态。

聚焦测试 v0608_camera_3p_move_check。PM 复核手机横屏按钮、贴墙转向、泳池出入水、肩后持枪与载具上下车，尤其关注近墙遮挡和真机手感。

### 11.102 地形跑酷（0.4.168，vc211）

ParkourSystem 独立加载七段动作，跳跃探测低障、中台和空中抓沿。挂沿时左右移动，前进或跳跃上台，下蹲松手。向前高落自动翻滚。回归已由 v0631_parkour_complete_check 接替。

### 11.103 全向奔跑动作与前进奔跑提速（0.4.169，vc212）

- `scripts/soft_loco.gd`：站姿地面走/跑改为八向 2D 同步相位混合。`directional_blend()` 按 `atan2(|side|,|fwd|)` 经死区 `smoothstep(0.10, 0.90)` 得到侧向权重 `blend_lat_w`，正方向保持纯片段，45° 斜向约 50/50。纵向片段在 `phase` 上采样，侧向片段按 `SWING_PHASE` 差对齐摆腿相位后采样，再逐骨 slerp；步幅按同一权重混合为 `effective_stride`，相位按实际速度推进以防滑步。同一走/跑族内主片段切换不再触发 0.5 秒交叉淡化。调试字段：`blend_primary`、`blend_secondary`、`blend_lat_w`、`effective_stride`、`blend_secondary_u`。蹲伏、匍匐、游泳、跳跃、舞蹈不变。
- `scripts/player_controller.gd`：`is_3p_explore_turn()` 为真（3P 控制、空手、未开镜、未近战、未游泳、不在载具）且有移动输入时，`_body_logic_yaw` 以 `13/s` 平滑转向移动方向；其余情况身体仍随镜头 yaw。奔跑速度按镜头相对输入方向计算：前进方向 `sprint_speed * (.88 + .28 * forward)`（正前 5.80），后退方向沿用 `.88 + .10f + .02f²`（横移 4.40、后退 4.00）。
- `v0608_camera_3p_move_check` 增加速度、1P/3P 持枪八向混合、斜向相位与步幅、3P 空手转向与拔枪回正检查。

### 11.104 城市植被与奔跑转向（0.4.170，vc213）

- `scenes/maps/city.tscn` 在 OceanWaterSystem 完成泳池处理后启动 `scripts/city_foliage_system.gd`。它给 99 个 MAT_Trees、17 个 MAT_Airport 和 3 个 MAT_Boulevard_Havana 表面设置实例覆盖，共用 3 份材质。住宅、机场、酒店按网格名和图集 UV 区域筛选，保留树皮、建筑和泳池边缘。更新地图时用 v0610 的独立 UV 扫描复查名单。
- `shaders/foliage_wind.gdshader` 使用双面 alpha 裁剪。棕榈中脉在 U≈0.75，根在 V=0 或 0.021，部分叶尖 V=1.0003。绿篱按静止世界坐标投影。两张自制 RGBA 贴图在 `assets/textures/foliage/`，保留 mipmaps，三个导出预设都包含全部资源。DynamicSkySystem 传入 Sun 方向、线性光色和云层风向、时间。风摆只改顶点与采样坐标，不改碰撞或重建网格。
- `scripts/soft_loco.gd` 在纵向参考片段变化时补偿摆腿相位。角度权重只在两端各 10% 缓入缓出，步幅按同一权重插值。前、后、左、右跑按本骨架落脚轨迹校准为每周期 2.65、1.76、2.56、1.98 米。先对齐两段脚踝轨迹再混合，转动大腿并补偿脚掌和上身，保留武器瞄准。动画源文件不变。
- `scripts/player_controller.gd` 在空手第三人称用前跑配合身体转向，切换控制方式时先按身体相对方向混合，再恢复对应模式。转向上限 14 弧度/秒。v0608 补齐右后方向、反向转身、切第一人称和纯横移相位检查，使用干净 XDG_DATA_HOME 和固定 60 FPS。
- 轻量 OpenGL3 Compatibility 检查覆盖植被、天空、泳池、海面和水下着色器。未截图。Android Mobile 的叶缘远景闪烁、逆光亮度、风摆和跑步接地观感待真机确认。

### 11.105 双人互动核心（0.4.171，vc214）

- 通过 `companion_system.pair_interactions()` 延迟创建控制器。调用 `register(id, label, config)`、`begin(id, clone)`、`finish()` 或 `abort(reason)`。本版不注册具体动作。
- `config.A/B` 是手约束数组，每项含 `side`（L_ / R_）、对方的 `region`，可选 `digit`、`pose`（按指名给 curl、splay、opposition）、骨架空间 pole 与 tangent。默认掌心接触。pads 字典可附加各指目标（指名映射到区域名），每角色合计最多四点。offset 为相对 A 身体朝向的米制三元数组，yaw 为弧度，phase_offset 为 B 的周期偏移，duration 单位秒，speed 为倍率。
- `PairClipPlayer.load_pairs(path)` 读取以 ID 为键的 JSON，各项含 A、B 两套 SoftLoco 19 骨片段和 offset、yaw、dur，可直接作为 config.clip。头部不入轨。注册新 JSON 时记得保证导出包含该文件。
- GLB 共 187 骨。用 Blender 执行 `tools/rig_upgrade_tifa.py -- --contacts --input <原185骨GLB>` 同步生成 contact_data.gd。上身绑定 PurpleDress_0，Skin_0 仅覆盖下身。变更模型需重标定。皮肤压缩由各自 UniformFlush 写入，真机 Mobile 表现待确认。

### 11.106 伙伴互动菜单（0.4.172，vc215）

- HUD 的 pair_menu.gd 每次打开都读控制器的 list_interactions()。新增动作在控制器 setup 中注册，切换时等 EXIT 清理完再开始。I 打开菜单，Esc、移动或结束按钮退出。触摸走 HUD 命中检测，锁定期间保留摇杆退出。
- 在项目根运行 `python3 tools/build_pair_clips.py` 生成 pair-clips.json。三个导出预设都要包含该文件。enter / exit 采样一次，clip 循环。双方间距 0.43 m，相对朝向 π。保留 19 轨，不写头骨。
- mutual_caress.gd 在对方的蒙皮快照切平面生成轨迹，先预弯手指再算腕偏移，最后微调中指指腹。反馈和释放沿用 contact_feedback.gd。镜头过渡使用 player.pair_framing，退出归零。
- 回归跑 v0612_pair_interaction_menu_check 和 v0611_pair_interaction_core_check。真机复核触摸拖出、切换视角、靠墙镜头和接触外观。

### 11.107 双人自由镜头与拳交动作（0.4.173，vc216）

- player_controller.gd 在 ALIGN 前保存当前镜头朝向。互动中的鼠标和触摸只改变独立角度，水平不限，俯仰范围为 ±70°。第三人称以两人脊柱中点为目标，第一人称跟随头部。结束后约 0.36 秒恢复普通视角。切换动作沿用当前伙伴。
- tools/build_pair_clips.py 生成两套角色各 19 骨的三阶段轨道。调整支撑点时看 v0613 的 heights，依次为髋、膝、踝、脚趾、手腕、肩的离地高度（米）。站姿、半躺、四肢支撑都用髋骨位移，角色胶囊留在地面。
- pair_fisting.gd 在骨骼动画后获取入口和腹部坐标，解算右手及支撑手。右手掌垫沿轴投影加 0.045 米为工具深度。organ_rig.gd 的 drive_pair_fist 复用物理半径、扩张、软响应及帧末材质写入。配对期间停用独立工具的自动运动和额外手臂。清理由 end_pair_fist 和 contact_feedback.clear 负责。
- 回归用 v0613_pair_fisting_orbit_check、v0612_pair_interaction_menu_check 和 v0611_pair_interaction_core_check。真机复核多指操作、贴墙视角、支撑外观和动作切换。

### 11.108 双人肚脐互动（0.4.174，vc217）

- 两个动作共用 build_pair_clips.py 生成的 dagger_belly 三阶段站姿轨道。骨盆前倾与大腿反向旋转同步，肩部和腰部由双臂 IK 跟随。
- contact_data.gd 的 navel 三角形首顶点与 organs_meta.json 的肚脐重合。surface_anchor_resolver.gd 用该点的髋和腰椎权重更新位置与腹部朝向，避免凹坑侧壁令法线偏向一边。
- pair_dagger_navel.gd 用短刺刀缓存网格，首次穿过皮肤时调用伙伴的 _apply_puncture_hole。会话标记阻止重复调用，navel_pierced 记录已有穿孔。手指模式以食指、中指指垫中点定位。退出和中止统一由控制器清理。
- 用 v0614_pair_dagger_navel_check 检查切换、握持、进深、开孔与退出。真机复核握姿、双臂间距和腹部压痕。

### 11.109 双人互动分工与第一人称（0.4.175，vc218）

- pair_menu 的模式按钮固定在滚动区上方。切换中的待启动动作在 IDLE 时读取最新 player_role，取消或中断清空待启动动作。
- 控制器的 actor / receiver 表示实施方和接受方。actors、surfaces、feedback、snapshots 始终按素材 A/B 排列。手淫1、匕首和手指由 A 主导，拳交三段由 B 实施。玩家在 B 时对 A→B 根变换求逆，只移动同伴。退出恢复双方骨姿、接触、碰撞和输入，收刀并撤销临时形变，保留穿孔。
- 叠加动作后，第一人称镜头从主控双眼中点沿头骨局部 +Z 前移 55 mm，避障最多回退 15 mm。默认朝向同伴或接触区，可越过竖直向下方向回看。保留头部剔除和皮肤近裁，按头颈沿视线的深度调整近裁面，避免回看时把镜头推入胸部。互动第一人称主相机排除第 20 层脏器，切回第三人称或结束时恢复。两种视角分别处理转向。
- v0615_pair_role_1p_check 覆盖六项双向互动和视角、切换与中止。v0613 按默认攻检查同伴形变。真机复核触控、低姿态视角与近景遮挡。


### 11.110 双人接触修整（0.4.176，vc219）

- 手淫1 使用蒙皮锚点估计乳房曲面，单侧揉动在 BreastPhysics 插值后叠加，清理时撤销。双指以髋骨当前姿势变换外口和通道轴，避免复用本帧动作前的缓存。
- 拳交共用闭拳。站姿受方双手扶自身 Foreleg_a 膝部，半躺沿 anus_axis_world()，四肢支撑错开小腿和肘部。两项脐腹互动共用扶肩指姿。
- 改动作后用 python3 tools/build_pair_clips.py 重新烘焙。v0616_pair_pose_polish_check 采样两种分工的骨骼和接触距离，曲面和肢体净距为几何近似，验收时还需目视检查蒙皮。

### 11.111 踩腹（0.4.177，vc220）

- pair_stomp_belly 使用 A 攻 B 受。tools/build_pair_clips.py 烘焙仰卧展肢、呼吸、冲击回弹及攻方重心变化。运行时双腿 IK 固定支撑脚，右前掌跟随蒙皮肚脐，Toe_a 负责整排脚趾背屈。
- 前掌和趾垫通过 ContactFeedback 写入两个压痕球，表情随按压变化。攻受换位沿用退出和重启流程，第一人称从当前眼位跟随接触点。
- v0617_pair_stomp_belly_check 检查双角色姿势、接触、视角与清理。贴地和净距采用骨骼与脚底偏移估算，真机检查脚底接触和仰卧视野。

### 11.112 互动观察与眼位（0.4.178，vc221）

- PairInteractionController 在 IK 和反馈后按双眼中点与头部 +Z 定位。物理步写入常规姿势后也刷新眼位。无头测试用下一次 physics_frame 读取上一帧末姿势。
- PairMenu 共用观察按钮，保持角色控制锁定，暂存并恢复第三人称参数。ContactFeedback 驱动呼吸、注视和表情。
- 站姿用骨架静止脚底标定，手淫1 改为外部接触。v0618 检查七项双角色，v0616 检查全周期接触与净距。真机复核近裁、触屏和脚底贴地。

### 11.113 双人姿势与第三人称视线（0.4.179，vc222）

- 互动控制器在最终姿势上解算发链，退出恢复常规 Verlet。拳交2 均分腰椎角度，腹壁压力由插入深度补偿，沿用帧末 uniform 刷新。拳交3 使用锁骨参与的轴向 IK。
- 踩腹仰卧腿展每侧 28°，支撑脚固定，前掌跟随实时脐点。第三人称偏航 50° 至 80° 平滑衰减，第一人称直接使用原角度。
- v0619 检查双角色骨骼、材质和视线，v0617 检查踩腹接触及取景。真机复核发片边缘、隆起轮廓、足底及镜头遮挡。

### 11.114 互动控制（0.4.180，vc223）

- PairMenu 接管全屏 GUI 拖动，滑条与按钮独立捕获指针。隐藏 HudRoot 和触控层，退出恢复鼠标捕获与原观察状态。
- PairInteractionController 平滑二维偏移和深度，在接触求解前传给四类动作。拳交按实测掌深驱动原 OrganRig，踩腹同步压痕，抚摸同步揉压。「退出控制」保留偏移和深度，再次进入时圆点和滑条显示保留值。仅「复位」、结束、切换或中止互动时清零。退出控制后继续平滑至目标，进入 EXIT、ABORT 或 IDLE 时清零。
- 回归用 v0620_pair_control_mode_check 覆盖七动作双角色、输入隔离、复位及切换。Android 多指触控和画面待真机确认。

### 11.115 地图、双人视角和交叉抚摸（0.4.181，vc224）

- 地图开关同步刷新床边入口及分身操作。右侧单列桌面 104×34，触屏 112×40，安全区内留 16 像素。
- 双人第一人称固定 near 0.02，按最终骨骼胶囊修正眼点，退出恢复普通近裁面。v0621 测七动作双角色的代理净距，低头与近身画面待真机确认。
- 「手淫1」双方左手揉对方右乳，右手触外阴。肩部以锁骨带动的静止姿势为基准对齐屈肘平面，限制轴向扭转。已重导片段，双方均由右肩配合下探，不含头部轨道。

### 11.116 双人手动深度（0.4.182，vc225）

- 五种插入互动共用控制面板的自动开关。手动深度为 (滑条值 + 1) / 2，同步采样动作前半周期、呼吸、手部 IK 和接触反馈。关闭控制面板保留设置，复位或更换互动恢复自动与零偏移。
- 匕首在偏移点先压陷最多 7 mm，深度达到 0.5 时调用穿孔接口。手指平时只压陷，落点半径 ≤ 0.05 且有效深度 ≥ 0.95 连续 3 秒才进入，离开条件立即清零。
- 拳交2 攻模式按自身脐点分配颈、头俯角，注视目标不叠加周期偏移。拳交3 三段片段 Z 偏移从 -0.75 m 调至 -0.65 m，X 保持 0.12 m。回归见 v0622_manual_depth_puncture_fisting_check。

### 11.117 踩腹重制（0.4.183，vc226）

- 踩腹共用自动开关。自动按时间分段蓄力、下踩、停压和回收，手动将滑条归一化为 0–1。两者按同一深度采样片段前半段、骨盆位移、双腿 IK 和受方反应，0.62 起按压。二维偏移在攻方局部坐标内限幅 8 cm。
- 支撑踝固定，按腿长和屈膝角反求髋高。修改片段后运行 python3 tools/build_pair_clips.py，回归见 v0623_stomp_biomechanics_manual_check。

### 11.118 涉水与双人动作（0.4.184，vc227）

- 涉水按脚趾相对根节点的下降检测落脚，复用水花池。手指开孔沿双指中心法线反投到未压陷腹网，匕首偏移逻辑不变。
- 踩腹按腿长构造水平抬腿，支撑膝从 9° 加深到 43°，攻方眼位在水平面避让。修改片段后重新运行 python3 tools/build_pair_clips.py，回归见 v0624、v0623、v0622。

### 11.119 双人视线与表情（0.4.185，vc228）

- 新动作调用控制器的 `notify_stimulus(角色或 A/B 下标, 世界坐标, 强度, 类型)`。刺激优先于延迟对视和默认注视，眼、头、颈沿用 SoftSecondary。重复冲击用 director.crossing 检测回撤与再次进入，独立于开孔状态。
- 手淫1 双方采用眼部与交叉手部之间的视线，近裁面保持 0.02 m。回归见 v0625_lifelike_gaze_expression_check。

### 11.120 腹击交（0.4.186，vc229）

`pair_belly_strike.gd` 共用三套攻受轨道的深度时钟，右拳或右肘锁定腹部，左手在第二式抓肩。自动击打默认开启，关闭后滑杆直接采样，退出控制保留参数，复位恢复默认值。每次越过接触阈值触发表情与视线。回归见 `v0626_belly_strike_trilogy_check`。

### 11.121 腹壁与穿刺（0.4.187，vc230）

腹壁按绑定骨权重和静止位置限制膨胀。切壁与外皮共用形变，红通道存腹壁权重，绿通道保留伤缘染色，切壁透明通道编码深度。匕首和刺刀沿刃宽切开，手指保留圆孔。 回归见 v0627_belly_inflate_wound_check。

### 11.122 互动镜头（0.4.188，vc231）

互动第一人称在最终骨姿势上采样双眼，平滑后再对同伴胶囊做近面避让。踩腹攻方降低跟转，腹击错开头位，手淫1 站距增约 4.5 cm。拳交1 受方发链绕开攻方视线。HUD 与互动菜单滚动条触屏 22 px、桌面 16 px。回归用 v0628，真机复核发片遮挡与触控。

### 11.123 互动接触（0.4.189，vc232）

手指插脐保留原肩位，右肘外展。踩腹由深度控制抬腿与平衡手位，受方护腹与视线共用接触事件，持续按压也会松手。腹击交三式按受方肩、腰体表采样锁掌。回归用 v0629_pose_contact_fix_check，镜头沿用 v0628。

### 11.124 手腕、踩腹视角与肘击（0.4.190，vc233）

单人第一人称（含游泳）在 _step_view 中先给上一帧镜头补上插值后的角色位移，避免跑跳慢帧误触 0.35 米重置过渡。显式切换仍走 0.4 秒过渡。v0630 在起跳时合并四个物理帧渲染，检查五段眼点误差、头颈胸胶囊间距和落地续跑残差。v0597 同伴划水采样满 310 帧仍不足三次时最多再等 120 帧，交替与间距断言不变。

手指方向按腕到双指垫中点测量，屈腕配合前臂分摊旋转。踩腹双方镜头跟随双眼中点，保留 0.4 秒过渡。SoftSecondary 在片段应用后、体表采样前分配腰背和颈部注视，抓肩时限制腰背增量。护腹与表情共用接触沿，约半秒错时合拢，持续按压也会松开。腹击交 2 减小受方前屈，偏心送肘时补偿抓肩距离。

仅重烘踩腹和腹击交 2 的进场、循环、退场，无头骨轨道。v0630_finger_wrist_stomp_gaze_strike2_check 测量双眼误差、关节转角、掌腹距离和身体胶囊净空。净空是骨骼代理测量，衣物、头发和近裁面待真机确认。

### 11.125 跑酷（0.4.191，vc234）

控制器传入跳跃缓冲，ParkourSystem 按摇杆或水平速度探测，支持土狼时间和空中接近。分段向上找台面，检查双手支点、落脚和 1.8 米胶囊路径。矮障有背面和安全落点才翻越，否则尝试登台。松手清除起跳基准，冷却 0.55 秒。

用 python3 tools/build_parkour_clips.py 重烘七段动作。ClimbUp 分段拉起、推撑、收臂，肘部向后外侧，低栏已在脚下时不强拉手腕。v0631 用骨骼位置测肘角、手腕误差和手臂横向净空，模型表面及手机镜头待真机确认。

Godot 4.7.2 串行无头 v0631、v0628、v0630、v0597、v0564、v0569 均退出 0、fails=0。v0569 固定 60 FPS，重建 0 次。v0631 高攀支撑手误差最大 1.65 厘米，后半段肘角 69.9°–159.2°，末段肩腕连线偏离竖直向下最多 19.5°。第一、第三人称镜头最小净空分别为 6.64、49.30 厘米。部分无头日志退出时有 RID / ObjectDB 泄漏提示。

### 11.126 城市地面（0.4.192，vc235）

- 0.4.192 的 `assets/maps/city.glb` 仅改量化顶点高度、相应访问器下界和部分节点平移。材质、贴图、层级和节点名保留。
- 原桩底按旧水位截断。86 根独立支撑中 60 根悬空（主桥 24、Boulevard 栈桥 20、Harbor 6、两座 SmallDock 6+4）。两座 SmallDock 共享位置数据，另有 2 根已接地的桩同步加深，共 62 根延至 Y=-12.55。另延伸 Dock 连续底墙。港口爬梯保留。
- 检查 39 把伞和 3 座救生亭。下移有小间隙的 6 把伞及 2 座亭，修正 Tiki 平台 3 把大伞与 6 把配套椅子的重复平移。
- `HotelD_Water_MAT_Water_reflection_hotel_0` 中心 XZ 约 (350.79, -238.07)。建海床时用原轮廓填高下方网格，随后只清除此反射面，跳过建池和开挖。Hotel_D_Extra 原凹底从 -1.30 抬至 0.115。v0607 的源节点仍为 15 个，水池由 17 改为 16。
- 以 Godot 导入后的世界坐标投影朝上且最低点低于 1 米的三角形，在 0.1 毫米网格上取并集。检查面积至少 0.04 平方米、最大内切圆半径至少 4 毫米的封闭缺口，排除水域、泳池、房屋内部、桥面遮盖和爬梯开口。机场缺面及地块接缝共 44 处。为避免 GLB 再量化，463 个三角形单独存为 `assets/maps/city_paving.res`，由 city.tscn 引用，沿用 map_collision 构建静态碰撞。v0632 在各缺口内切圆中心分别排除和包含补面碰撞检测，海床命中不算铺装。更换地图后须重新核对这些点位。

### 11.127 分身性能（0.4.193，vc236）

- `OrganRig.refresh_clone_sleep()` 仅用于分身，保留 `show_organs` 用户偏好。睡眠时仅刷新命中用腹部坐标系，跳过常规模拟、感觉和材质刷新。透视、手术信号和双人互动起止同步切换。区分手术烘焙留下的遮罩与真实切口。附身交接时撤销旧分身休眠、姿态限频和外观降级。
- 每渲染帧最多追 2 个物理步，姿态、次级运动、表情按渲染帧合并时间，命中胶囊自动同步每帧一次。空闲分身约 10 Hz 同步设置，透视和互动模式仍逐物理步检查。镜子按 30 Hz 请求 UPDATE_ONCE。
- 空闲分身屏外暂停姿态，重新入镜重置发丝位置。以相机到身体中心距离计算，超过 4.7 m 去掉发丝第二遍，回到 4.2 m 恢复。超过 5.7 m 关闭阴影、空闲姿态降到 30 Hz，回到 5.2 m 恢复。互动时保留完整姿态更新。
- `v0633_clone_perf_isolation_check` 用 `--fixed-fps 60` 比较 0 / 8 分身，并检查当帧切换、距离阈值、屏外恢复及单体膨腹和伤口。无头模式手动切换屏外标记，渲染监视器为零，另报可见三角形和材质遍数。实际绘制调用、镜子、屏幕通知和远近切换需补跑 OpenGL 及 Mobile 真机检查。
- 追帧限制改变了双人互动开始时的插值姿态。腹击交 2 在未施压时留 6 毫米间距，随施压逐渐归零。用 `v0630` 检查碰撞胶囊净空，`v0629` 检查手部接触。
- 本机无头固定 60 Hz 采样 60 帧，0 分身 45.20 ms/帧、400375 三角形、70 材质遍，8 分身 66.07 ms/帧、1423543 三角形、158 材质遍。旧探针 8 分身为 83.1 ms/帧、2160351 三角形、286 材质遍。耗时随主机负载变化。

### 11.128 镜头、双人动作和城市地图（0.4.194，vc237）

- 跟随镜头修复台阶偏移衰减，第三人称即时转向，切换约 200 ms。仅空闲分身限频，双人互动在渲染帧依次处理基础姿态、IK 和镜头。调整手指接触深度、踩腹受方视角、腹击抓肩与受击动作。
- `assets/maps/city.glb` 共 14,272,408 字节，SHA-256 为 `5c518c72dcf0e4cead1bb3b048c032a4c805810624437cfeeb63e8ae384e1beb`。14 个网格跨海平面的垂直岸墙底部共 1,201 个顶点降至约 −12.55 m，保留斜坡、顶面、法线和 UV。Harbor 的六根独立桩在 Z < −462 m。
- 黑块对应四个镜像草坪实例（Grass_Trees_Version 的 1__3、1__6、3__4、5__3）。烘焙局部 X 反射并反转索引，保留共用原网格的其他实例。44 处补洞沿用原有 463 个顺时针三角形及碰撞。
- Hotel D 原反射面只有矩形四角。改用 Hotel_D_Extra 白色池底的 100 个三角形投影，沿 76 段边界判水，池底约 −2.245 m，水位约 −0.244 m。保留原池壁、池底和池外铺地的静态碰撞，跳过矩形开挖。海床在池下保持低于池底、高于高潮位。
- v0634 检查镜头、动作、墙底、草坪、补面和泳池边界，v0632 复核支撑与地面，v0607 实测 17 池。PM 需补跑 OpenGL fix_check，并在 Mobile 真机复查俯视草坪、岸墙和酒店 D 水边。

岸墙节点与网格同名。下表按 GLB 的 POSITION 记录计数，包含 UV 或法线接缝处的重复顶点。

| 节点 | 下移顶点 | 节点 | 下移顶点 |
|---|---:|---|---:|
| `AirPort_Border_MAT_Airport_0` | 36 | `BusinessDistrictA_Ground_MAT_Miami_Ground_0` | 86 |
| `Airport_Front_MAT_Airport_0` | 70 | `BusinessDistrictB_Ground_MAT_Miami_Ground_0` | 30 |
| `AirPort_Track_MAT_Airport_0` | 328 | `BusinessDistrictC_Ground_MAT_Miami_Ground_0` | 34 |
| `Harbor_MAT_Airport_0` | 125 | `Little_Havana_1_MAT_Miami_Ground_0` | 38 |
| `Harbor_Border_MAT_Airport_0` | 107 | `Little_Havana_2_MAT_Miami_Ground_0` | 28 |
| `Harbor_Container_MAT_Airport_0` | 88 | `Little_Havana_3_MAT_Miami_Ground_0` | 14 |
| `Island_Ground_MAT_Miami_Ground_0` | 200 | `Little_Havana_4_MAT_Miami_Ground_0` | 17 |

### 11.129 双人对视与踩腹反馈（0.4.195，vc238）

- 十种互动共用每人独立的 `pair_gaze_director.gd`。默认追踪对方双眼中点，面部停留满 3 秒后才接受新的受击转视，约 1 秒后回到面部。重复接触不会续时。保留眨眼与第二式屈颈动作。
- 踩腹第一人称在进入、循环、退出时跟随眼点，速度修正上限 1.35 mm。仰卧视角沿脚端定向，攻方俯视时限制转速。头部隐藏和颈部裁剪球覆盖近裁面。受方双手从髋侧过渡到护腹，随后回落。
- 仅受方 OrganRig 在帧末写入腹壁 dent，半径 73 mm，深度为 21 mm × press × 动作权重。离脚或中止时恢复原有挤压逻辑。踩腹和三种腹击的接触边沿调用 `strike_at`，力度为 0.32 + 0.58 × u，范围为 0.14 + 0.12 × u，u 为限制在 0 到 1 的接触压力。
- `v0635_gaze_stomp_hit_check` 检查注视、镜头、手距、凹陷和波纹隔离。`v0634` 仍需实时运行。未改动着色器与渲染管线，仅需 Mobile 真机确认颈胸遮挡、视线与腹壁效果。

### 11.130 双人透视与踩腹视野（0.4.196，vc239）

- 配对动作在 OrganRig 常规更新后写入骨骼姿态。配对期间和解除配对当帧，由帧末刷新节点按最终骨骼姿态计算腹部坐标并同步皮肤、fade、脏器与路线材质，覆盖玩家和分身。任一参与者开启透视窗口时，配对相机保留脏器绘制层。透视开关仍由各身体独立管理。
- 踩腹第一人称受方随姿态权重向脚端移 28 mm、抬高 10 mm，并稍微压低注视点。保留脚端定向、镜头转速限制、颈部近裁与原有头颈动作。
- `v0636_check` 检查实际皮肤和脏器材质、蒙皮位置、分身局部透视球以及镜头腹部投影。Android Mobile 待真机确认配对透视与踩腹时的遮挡。
- Godot 4.7.2 无头串行验收通过，`v0636_check`、`v0635_gaze_stomp_hit_check`、`v0633_clone_perf_isolation_check`、`surgery_check` 均为 fails=0。踩腹受方实测前移约 28 mm，肚脐投影向画面中心改善约 9.1% 的视口高度。


### 11.131 晴天昼夜（0.4.197，vc240）

- GameSettings 持有 GameClock，前台单调时钟独立走时。settings.cfg 的 time 分节保存 day、seconds、speed。调时、改倍率、后台、退出和每 60 秒写入，单独存时不广播设置变更。旧档从第 1 日正午开始。室内只走时。
- DynamicSkySystem 在主相机之后求值 EnvironmentState。北纬 25°、春分近似，东 +X、北 −Z。CityLights/Sun 唯一投影，夜间改用月向。真太阳方向供日盘与光束使用。Weather 连续参数供下一版插值，降水、积雪、湿润与闪电尚未启用。
- 保留单 Sky。project.godot 中 coast_* 全局参数传相机、风位移和天体运动。局部材质参数平时每秒最多一次、晨昏两次，跳时和返城立即刷新。无头只统计提交批次。PM 在沙箱外跑 OpenGL fix_check，真机 Mobile 核实实际辐射捕获频率、帧耗、星点稳定性、海天接缝、云上水下、室内返城与夜间透视亮度。
- 每 0.25 秒按共享云场沿日向取六点，平滑衰减主光与阴影。屏幕天空逐帧使用全局色值，避免高倍率下晚霞跳色。水下雾、焦散与光柱也跟随天光。环境亮度会间接影响透视，请 PM 补跑 mobile_xray_check。
- Godot 4.7.2 无头串行 v0637_check、v0603_dynamic_sky_check、v0604_ocean_tide_horizon_check、v0633_clone_perf_isolation_check 均 fails=0。正午、满月与无月主光实测 0.952、0.055、0。海浪高度最大偏差 0.00000345 m，8 分身可见材质 158 passes。

### 11.132 海岸天气（0.4.198，vc241）

- GameSettings 现有存档入口调用 GameClock，时钟持有 WeatherController。weather 分节保存当前过渡两端、进度、风雨相位、湿润、手动覆盖和随机状态。自动驻留 120–300 游戏分钟，过渡 30–90 游戏分钟，最快 5 现实秒。拖动时刻不抽签。0× 仍有风雨运动，手动过渡按 1× 预览。
- DynamicSkySystem 在城市共享天光、云层、风场、雾和闪电。天空可见层走全局参数，辐射仍按普通 1 Hz、晨昏 2 Hz 合并。海面只改法线与泡沫，水高与游泳逻辑未变。地表只对 Model 下 Ground 和机场跑道的白名单表面临时覆盖材质，干燥后恢复。积雪、反射水坑不在本批。
- CoastWeatherFX 复用两组 MultiMesh，顶点着色器按世界坐标循环降水，雨数 + 2 × 雪数 ≤ 1200，8 个地表溅射槽。相机上方 4 Hz 遮挡射线，屋檐边界按相机统一切换。渲染比例 ≤ 0.75 时预算减半、四步云、关闭光束和溅射。雷声由缓存的低通噪声生成，切图清除延迟。
- 回归 v0638_check、v0637_check、v0603_dynamic_sky_check、v0482_no_runtime_spotlight_check。PM 在沙箱外补 OpenGL fix_check 和 Mobile mobile_xray_check，真机验证暴雨过绘、星月遮蔽、屋檐、湿地与雷声时序。720p 30 fps 与晴天基线对照 15 分钟，新增 P95 目标 CPU ≤ 0.5 ms、风暴 GPU ≤ 3 ms。

### 11.133 城市夜灯第一批（0.4.199，vc242）

- 用 `python3 tools/extract_city_lights.py` 从 city.glb 提取到 `assets/maps/city_lights.json`。144 个 64 m 分块包含 421 盏模型路灯、7 盏补灯、43 处招牌。CityLightSystem 用 MultiMesh 绘制灯头、地面光斑和补灯杆，招牌按实例覆盖材质。
- 招牌 18:30–19:00 渐亮，普通商铺 23:30–00:30 渐灭，部分招牌通宵。路灯 18:45–19:15 分 8 组点亮。05:00–05:40 晨间渐灭。跳时立即重算，暂停保留时段，移动仍更新附近灯光。
- 「时间与天气」的「城市夜灯」「夜景亮度」对应 `user://settings.cfg` 的 `[graphics]` 下 `city_lights_enabled`（默认开启）、`night_brightness`（默认 1，0–2，步长 0.05）。setter 经 save_cfg 发出 changed。
- 近景复用 4 盏无阴影 OmniLight3D，排除脏器层（1 << 19），不用 SpotLight3D。室内停用。回归见 `v0639_city_light_check`。PM 补跑 OpenGL fix_check，Mobile 夜景待真机确认。
- 第二批见 §11.135。

### 11.134 城市路人 NPC 第一批（GB-184，0.4.200，vc243）

- 用 `python3 tools/build_city_population.py` 离线生成 `assets/maps/city_population.json`。共 6 个区域、6 类路人、5821 个禁区矩形、2757 个节点、2841 条无向边。25 个连通分量，最大 1375 点。按烘焙规则复查 26 m 内跨分量候选，144 条穿过障碍，另 2 条缺少连续地面。漫游限于当前分量。
- `scripts/npc/sidewalk_graph.gd` 管区域、空间索引和寻路，`npc_spawner.gd` 管抽样、落点检查、对象池和调度，`npc_agent.gd` 管行走、等待、避让和卡住恢复。`scenes/npc/pedestrian.tscn` 用胶囊占位，按类别共享材质。每物理帧最多 6 人更新决策，所有活跃路人持续移动积分。
- `game_settings.gd` 读写 `user://settings.cfg` 的 `[npc]`，默认 `auto_spawn=true`、`male_ratio=1`、`female_ratio=8`（各 0–99，不可同为 0）、`population_cap=24`（0–60）。`game_root.gd` 在启动和 settings.changed 时应用设置。HUD 打开设置前保存中心射线，点击时检测地面，失败显示原因。
- `game_root.npc_spawner` 提供 `set_auto_spawn(on)`、`set_ratio(male, female)`、`set_cap(n)`、`set_tendencies(weights)`（按 JSON 类别顺序传 6 个倍率）、`spawn_manual(sex, hit_pos)`（male/female，返回 `{ok, reason}`）和 `clear_all()`。自动每 0.5 秒最多补 1 人，距离 25–80 m，超过 110 m 回收。手动另限 12 人，切图停用后可恢复，保留至清除或结束游戏。清除不关闭自动生成。
- 自动、手动和对象池复用都在 activate 时调用 `sample_appearance(rng)`。用 `palette_id` 索引 6 套 PALETTES，`outfit_colors` 按上装、下装、点缀顺序引用整套颜色。`skin_tone` 取均匀随机数的平方并限制在 [0, 1]，偏向浅色，0 为最浅，1 为小麦色上限。当前只存数据。
- 回归见 `v0640_npc_check`。第二批见 §11.136，第三批接入正式零件、材质配色和动画重定向，第四批优化人口调度、LOD 和对象池。密集人群性能待真机确认。

### 11.135 城市夜灯第二批（GB-183，0.4.201，vc244）

- `tools/extract_city_lights.py` 调用 `extract_city_windows.py`，烘焙 19,611 扇窗（商业 19,056、住宅 555）。按种子选亮约 58% 和 45%，32 组亮度从 19:00 起错峰渐亮，住宅多数在午夜后陆续熄灭。新增 5 根补灯，合计 421 盏原灯和 12 盏补灯。723 个道路中心距最近灯头最远 23.15 m，覆盖统计仅针对采样中心。
- 保留 43 处招牌原纹理。仅将 MAT_Commercial_Signs 中加油站和大商场两个独立双三角面广告板加倍提亮，18:30–19:00 渐亮，05:00–05:40 渐灭。28 处薄招牌（含两块广告板）用深度测试的局部加法光晕，跳过复杂跨墙招牌。Mobile 不开全屏 Glow。
- `city_light_system.gd` 读取 EnvironmentState。路面按 wetness 沿道路拉长光斑，36 m 内最近招牌按图集提供近似色调，随商铺关灯和路面变干消退。雪量取 snow_fraction × precipitation，扩大光斑并降低亮度和反光。灯头、窗户、招牌及光晕按 visibility 和画质距离淡出。反光为模拟光带，不采样屏幕或实时镜像。网格仅在初始化生成。
- 「时间与天气」写入 `user://settings.cfg` 的 `[graphics]`。沿用 city_lights_enabled、night_brightness，新增 city_light_quality（0 省电、1 标准默认、2 高）、neon_glow_enabled（默认开）。三档近景 Omni 上限 0/4/8，光斑距离 45/90/140 m，远灯距离 400/800/1200 m。预建 8 盏按档复用，关阴影并排除脏器层。
- 回归见 `v0639_city_light_check`。PM 在沙箱外补跑 OpenGL 的 `fix_check`，光晕贴合、雨雪效果及高档性能待真机确认。

### 11.136 路人 NPC 第二批（GB-184，0.4.202，vc245）

- 步行图含 4,929 个节点、6,714 条双向边。Dijkstra 按水平距离计费，粉色人行道和 130 处斑马线乘 1，沿海及岛屿沙滩乘 1.2，草地、广场和公园乘 1.8，普通道路连接乘 4。
- 70 个多边形区域含 30 块沙滩。「路人 NPC」下的「人物生成热力图」默认关闭，持久化到 [npc] heatmap。大地图首次开启图层时生成静态网格，略过荒野。图例按综合密度或六类人物各自的最高加权密度标色。
- 回归见 `v0640_npc_check`。PM 补跑 OpenGL `fix_check`，地图缩放对齐和触屏筛选待真机确认。

### 11.137 路人 NPC 外观框架与分级更新（GB-184，0.4.203，vc246）

- `tools/build_npc_catalog.py` 生成 126 个部件和 53 套预设。生成年龄至少 23 岁，男体仅 Fit，组合上限 20,000 三角面。女套件缺少警服，女性警察请求使用通过校验的女性工作装。
- 六类配色与浅至小麦肤色按种子选取。胶囊与球形头部使用共享材质。25 m、55 m 划分三档，AI 轮转限额，动画更新接口为 30、15、5 Hz。对象池最多 72 个实例。
- `assets/npc/retarget_map.json` 列出 MPFB GameEngine 骨骼映射和忽略项。后续核心工作为接入 GLB、贴图和三角面遮罩，转换及重定向动画片段，组装并验证实际角色。
- 无头回归见 `v0641_npc_catalog_check`、`v0640_npc_check`、`v0639_city_light_check`。

### 11.138 路人 NPC 第三批核心（GB-184，0.4.204，vc247）

- `assets/npc/` 下的 `parts/`、`textures/`、`masks/`、`lod/`、`anim/` 共新增约 18.54 MiB。Godot 导入产物约 17.34 MiB，Deflate 约 16.05 MiB，估计 APK 增加 16–18 MiB，未打包。重建顺序为 `python3 tools/import_npc_kits.py`、`python3 tools/build_npc_catalog.py`、Godot 无头导入。
- 135 个部件、56 套预设，女警使用 police_f / police_f2，女工装含 worker_f。服装共用 53 骨骼，遮罩网格按组合缓存，组装失败才显示胶囊。独立的 `anim/npc_loco.res` 按水平速度调速，超过 2.5 m/s 才跑。转弯、变速和不同身材仍可能滑步。
- 距离向外越过 25 / 55 / 80 m 换档，向内留 1 m 回差。每次物理更新最多切换两名在场路人。全身、中景、远景按 30 / 15 / 5 Hz 推进，复用各自模型并保留相位。更远按性别、类别和姿势共用 MultiMesh，5 Hz 更新变换，静态姿势随人平移。服装和肤色通过实例索引读取线性乘色表。
- 无头回归见 `v0642_npc_assembly_check`、`v0641_npc_catalog_check`、`v0640_npc_check`、`v0639_city_light_check`、`mobile_xray_check`。PM 补跑 OpenGL `fix_check`，真机确认换档、肤色、脚底接触及帧耗。

### 11.139 城市夜景氛围、自然地表与共享 PBR 质感（0.4.205，vc248）

- 夜间氛围与 Mobile 适配：`project.godot` 新增全局着色器参数 `city_night_glow`、`city_ao_strength`、`city_terrain_detail`、`city_surface_pbr`。`shaders/dynamic_sky.gdshader` 加入暖琥珀地平线光污染与靛蓝都市散射穹顶；`dynamic_sky_system.gd` 与 `lighting_rig.gd` 仅在城市环境提升夜间漫反射环境光、都市补光、高度雾与城市专属 Glow（`room_env` 与手术窗口隔离不受影响）。桌面 Forward+ 额外按开关启用 `ssao_enabled` / `volumetric_fog_enabled`，Android Forward Mobile 走着色器缝隙/接地 AO、高度雾与合批体积光束替代方案。
- 体积光束：`shaders/city_volumetric.gdshader` 与 `city_light_system.gd` 初始化一次性静态 `MultiMeshInstance3D`（零每帧重建网格、零 SpotLight3D、排除 `ORGAN_LIGHT_LAYER`），按夜景画质分 60 / 110 / 160 档，带视角菲涅尔软边与 2.5–140 m 距离淡入淡出。
- 自然地表与共享 PBR：`tools/generate_city_pbr.py` 生成 `assets/maps/pbr/` 下 6 组共 12 张 256×256 无缝法线与粗糙度贴图（PNG 合计 665,898 字节 / 650 KiB，磁盘含 `.import` 约 728 KiB）。`shaders/coast_ground.gdshader` 与 `coast_weather_fx.gd` 改为晴雨常驻应用，按颜色分类草地、沙滩、沥青与人行道；干草粗糙度均值 0.9279 消除塑料反光，并对草地与沙滩叠加限幅程序化噪声顶点起伏与多尺度世界空间法线细节。`scripts/city_surface_system.gd` + `shaders/city_surface.gdshader` 复用共享贴图与材质（跳过 `city_light_system` 招牌与 `coast_weather_fx` 地表），关闭对应开关时恢复原始材质跳过额外采样。
- 画质设置：`game_settings.gd`（`[graphics]`）与 `hud.gd` 新增 6 项独立持久化开关（默认全开）：`city_ao_enabled`、`volumetric_light_enabled`、`night_atmosphere_enabled`、`city_bloom_enabled`、`terrain_detail_enabled`、`surface_pbr_enabled`。
- 回归见 `v0643_night_surface_quality_check`、`v0639_city_light_check`、`mobile_xray_check`，并在 OpenGL3 下通过 `fix_check` 与 `v0643_night_surface_quality_check` 着色器编译验证。`shaders/organ.gdshader` SHA-256 保持不变。Android 真机帧率与视觉观感待实机确认。

### 11.140 路人 NPC 模型精修、站立贴地与头顶名字近距渐隐（0.4.206，vc249）

- Blender 女性零件库（`kit_v5`，备份在仓库外 `/workspace/notes/wip/npc_mpfb/backup_v5_pre_fix4/`）：修复 12 个发型的马尾悬空衔接并重刷 `head` 蒙皮权重（最大缝隙 46.02 mm → 0 mm，游离发束岛屿清零，零未绑定顶点）；平滑精修 `Vera` 胸部上坡/下缘与腰臀过渡（208 顶点微调、最大位移 8 mm，头部/面部 2,095 顶点 0.0 m 零改动保留 v4 脸型）；219 组服装配置穿模三角形对由 28,478 降至 72（降幅 99.75%，CoralTop/Ivory/Raven/Knit/Blouse/Patrol/HiVis 均归零）；重导出 101 个女性部件 GLB 并重生成 30 个女性 LOD 替身（30 个男性 LOD 不变）。
- 站立高度贴地：`tools/import_npc_kits.py` 与 `tools/build_npc_catalog.py` 为全部部件与 LOD 替身记录精确 `min_y`；`npc_factory.gd`、`npc_agent.gd` 与 `npc_batches.gd` 对 NEAR（0–97.0 mm）、MID（0–84.1 mm）、FAR（0–99.8 mm）及 STATIC（0 mm）施加垂直地面偏移，修复高跟鞋/厚底鞋/靴子穿地；`tools/bake_npc_loco.gd` 重烘焙 `npc_loco.res`，为待机/走路/跑步增加 4.4 / 8.8 / 11.4 mm 鞋底余量。
- 头顶名字近距显示：`scenes/npc/pedestrian.tscn` 的 `Label` 默认隐藏，`npc_agent.gd` 新增 `update_label(distance_squared)`（7 m 内不透明、7–10 m 平滑渐隐、10 m 外隐藏），由 `npc_spawner.gd` 在生成与每帧调度时更新。
- 回归见 `v0644_npc_ground_label_check`、`v0642_npc_assembly_check`、`v0641_npc_catalog_check`、`v0640_npc_check`（全部 0 失败）。`shaders/organ.gdshader` SHA-256 保持不变。

### 11.141 路人 NPC 男女面部精修（0.4.207，vc250）

- Blender 精修（仓库外 `/workspace/notes/wip/npc_mpfb/`，修改前备份 `backup_pre_face6/`）：女性 `kit_v5` 的 `Vera` 及眉毛、睫毛，男性 `kit_male_v1` 的 `Atlas` 及眉毛。女性：下颌每侧最多内收约 6.4 mm，下巴更柔和，鼻翼内收约 2.3 mm，嘴唇前移约 1.9 mm，外眼角与眼睑上提，眉形更自然。男性：下颌每侧最多内收约 10.2 mm，下巴与颧部更清晰，眼睛不再被眉弓压住，鼻翼收窄，嘴唇略饱满，更显年轻英俊。保留 v4 女性脸型特征，风格写实。
- 仅移动顶点：拓扑、顶点顺序、53 骨骼、蒙皮权重、变形目标相对位移、面部贴图均不变；马尾发型衔接已检查。
- 重新导出 `parts/female/Vera.glb`、`parts/male/Atlas.glb`，重生成 `assets/npc/lod/` 全部 60 个替身；`assets/npc/masks/*.json` 仅三角形位置哈希更新，遮罩三角形列表不变。各部件与 LOD 的 `min_y` 不变，贴地偏移不受影响。
- 回归：`v0642_npc_assembly_check`、`v0644_npc_ground_label_check`、`v0641_npc_catalog_check` 均 fails=0。`shaders/organ.gdshader` SHA-256 不变，未新增 SpotLight3D。

### 11.142 路人 NPC 生活系统第一批：生活动作库与海滩生活（0.4.208，vc251）

- 新增 `tools/bake_npc_life.gd`，沿用 `bake_npc_loco.gd` 的重定向方法，离线烘焙 22 段动作到 `assets/npc/anim/npc_life.res`（+ `npc_life.json`）。来源与许可见 `docs/NPC_ANIM_SOURCES.md`；原始素材在仓库外 `/workspace/notes/wip/gb188/src/`。`npc_loco.res` 未改。
- `npc_agent.gd`：新增 activity 生活动作状态，通过已有的 AnimationPlayer 手动 seek 播放 `life/*`；海滩到达时近处路人有概率坐下或躺下（进入、循环、起身）；游泳路人贴合水面，在锚点附近游动；站立时随机打电话、抱臂、张望，两人可面对面聊天。离开近处档时结束生活动作。
- `npc_spawner.gd`：在海滩附近、水深 1.65–5.5 米的海里生成最多 2 个游泳路人；普通路人不再走进深水；定期尝试两人聊天。
- 计划：`/workspace/notes/wip/city_systems_plan/NPC_LIFE_PLAN.md`，后续批次为威胁反应（枪声逃跑、瞄准投降）和血量、部位伤害、布娃娃、弹孔。
- 测试：`v0645_npc_life_check`、`v0642_npc_assembly_check`、`v0640_npc_check`、`v0644_npc_ground_label_check` 均 fails=0。`shaders/organ.gdshader` SHA-256 不变。

### 11.143 恢复路人 NPC 上一版面部（0.4.209，vc252）

- 应玩家要求，撤回 0.4.207 的男女路人面部精修（face6），恢复为 0.4.206 的面部；保留 0.4.208 的路人生活系统。
- 恢复男女身体模型、60 个 LOD 模型、LOD 清单及身体遮罩。仓库外素材源也已从 backup_pre_face6/ 恢复，重新导入结果与 0.4.206 一致。后续面部修改须从恢复后的版本开始，勿重新导入 face6。
- 测试：v0642_npc_assembly_check、v0644_npc_ground_label_check、v0645_npc_life_check、v0641_npc_catalog_check 均 fails=0。shaders/organ.gdshader SHA-256 不变。

### 11.144 路人 NPC 生活系统第二批：威胁反应（0.4.210，vc253）

- `npc_spawner.gd` 监听玩家 `Weapons.shot_fired`：听觉约 45 米，30 米内检查视线；路人受惊后以随机偏角逃离，避开 forbidden 区域、陡坡和深水，4–6 秒后减速并返回人行道。恐慌在约 8 米内传播。
- 开镜瞄准约 12 米、12° 内且无遮挡的近处路人会程序性举手，停止瞄准约 3 秒后离开。近处路人有被撞反应和人群避让；对象池回收时重置反应状态。
- 设置（默认开）：`npc_threats`、`npc_crowd`，保存在 `npc` 段。
- 测试：`v0646_npc_threat_check`、`v0645_npc_life_check`、`v0642_npc_assembly_check`、`v0640_npc_check`、`v0644_npc_ground_label_check` 均 0 失败。`v0640` 仍有原有的 `coast_weather_fx.gd:49` 空网格报错。`shaders/organ.gdshader` SHA-256 不变。

### 11.145 路人 NPC 生活系统第三批：部位伤害与布娃娃（0.4.211，vc254）

- `scripts/npc/npc_damage.gd` 与 `npc_agent.gd`：路人 HP 100；按弹道和 MPFB 骨骼判定部位，头部枪击秒杀，颈部 2 倍伤害。胸腹捂伤、脚伤拖腿、腿伤跛行，腿部累计伤害 42 后倒地爬行；轻伤在威胁解除后逐渐恢复。
- `ballistics.gd` 使用路人骨骼命中判定；`melee_combat.gd` 增加近处路人拳脚判定（拳 12、踢 23），原有分身逻辑不变。
- 25 米内死亡启用 12 根物理骨骼的布娃娃，最多同时 4 个；中远档播放死亡动作。尸体 18 秒开始淡出，20 秒回收。弹孔与血迹共用最多 64 个的先进先出池。
- 设置（默认开）：`npc_damage`、`npc_decals`。关闭路人伤害会使路人不受伤并清除现存尸体。
- 测试：`v0647_npc_damage_check`、`v0646_npc_threat_check`、`v0645_npc_life_check`、`v0642_npc_assembly_check`、`v0640_npc_check`、`v0644_npc_ground_label_check`、`mobile_xray_check` 均 0 失败。`v0640` 仍有原有的 `coast_weather_fx.gd:49` 空网格报错。`shaders/organ.gdshader` SHA-256 不变。

### 11.146 导入已认可的路人 NPC 面部（0.4.212，vc255）

- face7 imported after user approval
- 从 0.4.206 的面部重新精修，并导入用户已认可的新面部：女性柔化眼下、调整上脸颊、眉毛和睫毛，男性理顺眉毛、调整鼻梁并带放松的微笑。身体其他部位、发型、服装、骨骼、蒙皮、贴图及路人生活系统保持不变。
- 来源：仓库外 /workspace/notes/wip/npc_mpfb/face7/report.md；原始版本备份于 /workspace/notes/wip/npc_mpfb/backup_pre_face7/，导入前备份于 /workspace/notes/wip/npc_mpfb/backup_pre_face7_import_0212/。
- 更新 assets/npc/parts/female/Vera.glb、assets/npc/parts/male/Atlas.glb，用 lod_far/build_lods.py 重新生成 60 个 LOD，运行 tools/import_npc_kits.py。遮罩仅更新三角形位置哈希；LOD 最低点不变。
- 串行测试：v0642_npc_assembly_check、v0644_npc_ground_label_check、v0645_npc_life_check、v0646_npc_threat_check、v0647_npc_damage_check、v0641_npc_catalog_check 均 fails=0。shaders/organ.gdshader SHA-256 不变。

### 11.147 路人载具碰撞与躲避（0.4.213，vc256）

玩家驾驶的汽车撞到路人时，按相对撞击速度计算伤害：低于 2 m/s 不结算，3 m/s 约 11，8 m/s 约 46，14 m/s 以上致死，上限 120。支持倒车和跨帧扫掠，同一路人 1.25 秒内只结算一次。

- 近处路人每次被撞都会进入布娃娃，沿车速方向被撞飞，共用布娃娃上限 4；中距离用简化击退，远距离不处理。生命值归零直接死亡，沿用尸体淡出回收。
- 存活者在布娃娃稳定或最多 3 秒后定格，过渡到倒地姿势，再起身继续逃跑；生命值不高于 35 或腿部重伤时改为爬走。
- 路人看到车速超过 4 m/s、预计 1.5 秒内会撞上且横向偏差小于 2 米的来车时，向侧面躲开，然后逃跑。
- 设置「路人 NPC」新增「载具撞伤路人」「路人躲避车辆」，默认开启并保存。
- 本批只处理汽车，飞机暂未接入。
- 串行测试：v0648_npc_vehicle_check（新增）、v0647_npc_damage_check、v0646_npc_threat_check、v0645_npc_life_check、v0642_npc_assembly_check、v0644_npc_ground_label_check 均 fails=0。未改着色器。shaders/organ.gdshader SHA-256 不变。Codex 模型：gpt-6.3-astra（medium）。

### 11.148 路人视野与发现范围、参数滑条（0.4.214，vc257）

路人新增统一的视野判定（scripts/npc/npc_vision.gd，警察系统会复用）：前方默认总张角 60°、白天视距 30 米，视线需无遮挡；3 米内全向感知。夜间按游戏时间缩短视距，18:00–20:00 和 05:00–07:00 平滑过渡，深夜降到白天的 55%，强降水或低能见度时最低约 45%。

- 枪声仍按约 45 米听觉范围触发逃跑；是否“看见”枪声改由视野判定。车辆躲避也改走视野，背后的车只有在近距感知范围内才会被发现。
- 关闭「路人视野」时退回原来的距离判断，车辆躲避恢复第一批规则。
- 「路人 NPC」新增：开关「路人视野」（默认开）、「夜间视野缩短」（默认开）；滑条「视野角度（°）」30–120 默认 60、「视野距离（米）」10–60 默认 30、「夜间视野系数」0.2–1.0 默认 0.55、「近距全向感知（米）」0–8 默认 3。
- 按新规则给第一批载具功能补参数滑条：「载具撞击伤害倍率」0.1–3.0 默认 1.0、「躲避触发车速（米/秒）」1–15 默认 4、「躲避预判时间（秒）」0.5–3.0 默认 1.5。
- 所有数值滑条都经共享的 _slider_row 创建，并带 numeric_setting 元数据（键、最小、最大、步长），方便之后统一加「赋值模式」。
- 同时推送 docs/PROJECT_RULES.md 长期规则文档。
- 串行测试：v0649_npc_vision_check（新增）、v0648_npc_vehicle_check、v0647_npc_damage_check、v0646_npc_threat_check、v0645_npc_life_check、v0642_npc_assembly_check、v0644_npc_ground_label_check 均 fails=0。未改着色器。shaders/organ.gdshader SHA-256 不变。Codex 模型：视野 gpt-6.3-astra（medium），参数滑条 gpt-6.2-sol（medium）。

### 11.149 警察开火与通缉圈（0.4.215，vc258）

路人警察与 GTA 式通缉圈（scripts/npc/npc_police.gd）：

- 警察识别：预设 female:police_f、female:police_f2、male:Police 或类别 police；血量 100，复用路人受伤、死亡和布娃娃。
- 目击犯罪：玩家用枪击、拳脚或开车撞伤/撞死路人时，附近（近景）警察若能看到受害者或玩家（复用视野判定），即视为目击，拔出手枪。
- 开火：手枪模型挂在右手，程序化摆出拔枪、瞄准、后坐和换弹姿势（未改玩家动作和 soft_loco.gd）。反应延迟 0.8 秒；每次点射 2–3 发，约 2 发/秒；点射间隔 1.5–2.5 秒；散布 4°，随距离增大到 8°（25 米）；单发伤害 8。射线判定，命中后走玩家现有受伤接口。
- 换弹：弹匣 15 发，备弹默认 60，换弹 2 秒，换弹期间不开火。警察平时不逃，只有血量 ≤ 30 或弹匣加备弹为 0 时才逃跑；也不会举手投降。
- 通缉圈：目击犯罪后以犯罪地点为圆心生成固定圆形警戒区，默认半径 90 米；俯视地图上显示红蓝交替闪烁的圆环（0.45 秒切换，地图关闭时不更新）。圈内警察看到玩家才开火，圈外警察不开火但看到玩家会把圆心移到玩家当前位置。玩家在圈内时，每隔约 8 秒在圈边随机可行走位置刷出一名警察增援，警察总数上限默认 6，并受人口上限约束。玩家离开圈外 15 秒后，圈以 6 米/秒缩小直至消失，通缉结束。
- 「路人 NPC」新增设置（默认全开，实时生效并保存）：开关「警察系统」「通缉圈显示」；滑条「警察射速（发/秒）」1–5 默认 2、「警察散布（°）」1–12 默认 4、「警察反应延迟（秒）」0.2–3 默认 0.8、「警察单发伤害」1–20 默认 8、「警察备弹」0–180 默认 60、「警察数量上限」1–12 默认 6、「增援刷出间隔（秒）」3–30 默认 8、「通缉圈半径（米）」20–150 默认 90、「离开后冷却（秒）」3–60 默认 15、「通缉圈缩小速度（米/秒）」1–20 默认 6。数值滑条均经共享 _slider_row 创建，带 numeric_setting 元数据，可供之后的「赋值模式」使用。
- 串行测试：v0650_npc_police_wanted_check（新增）、v0649_npc_vision_check、v0648_npc_vehicle_check、v0647_npc_damage_check、v0646_npc_threat_check、v0645_npc_life_check、v0642_npc_assembly_check、v0644_npc_ground_label_check 均 fails=0。未改着色器，shaders/organ.gdshader SHA-256 不变。Codex 模型：gpt-6.3-astra（medium）。

### 11.150 手机菜单优化与可折叠分组（0.4.216，vc259）

- 设置、互动、摄像机子菜单改用手机友好布局，地图、载具、武器及互动侧栏同步调整。横纵滚动条默认宽 34 像素（原触屏 22、桌面 16），与内容留出间隔；分组标题至少 54 像素，常规操作行至少 50 像素。窄屏自动换行，纵向滑动菜单时不会误触按钮或改变滑条。
- 同类条目归入默认收起的可折叠分组，使用共享 _menu_group()。设置分为玩家与操作、战斗与武器、路人 NPC · 警察与通缉、时间与天气 · 夜景照明、画面与性能、脏器与膨胀、界面与调试。
- 迁移：飞机控制从设置移至「载具 → 飞行控制」；拉扯力度移至「互动 → 互动模式与工具」；断面图厚度移至「摄像机 → 透视与脏器」。原有设置键和存档值保留，武器卡片按当前打开的入口刷新。
- 「设置 → 界面与调试」新增并保存：开关「宽松触屏布局」「允许折叠菜单」（默认开）；滑条「滚动条宽度」26–48 默认 34、「菜单间距」6–18 默认 10。主菜单数值滑条统一经 _slider_row 创建并带 numeric_setting 元数据。
- 串行测试：v0651_settings_menu_check（新增）、v0642_npc_assembly_check、v0646_npc_threat_check、v0647_npc_damage_check、v0648_npc_vehicle_check、v0649_npc_vision_check、v0650_npc_police_wanted_check、mobile_xray_check、surgery_check、v0447_check 均 fails=0。额外旧测试 v0615（2322）和 v0628（2）失败数与基线一致。未改着色器，shaders/organ.gdshader SHA-256 不变。触屏手感待真机确认。Codex 模型：gpt-6.3-astra（medium）。

### 11.151 核心系统独立开关与参数调节（0.4.217（vc260））

- 新增 109 项实时生效并保存的设置（72 个独立开关、37 个数值参数），默认值保持原有行为，旧存档缺少这些项时使用默认值。数值项统一使用 _slider_row，已归入相应菜单的默认折叠分组。
- 玩家与镜头：移动各状态速度、跳跃、蹲伏、匍匐、重力、跑酷各动作、游泳与潜水、生命与受击、次级动画、镜头防穿墙与视野。
- 战斗与载具：枪械开火、出拳、踢击、后坐力、枪口与弹道特效；载具碰撞、动力、加力及飞行相关参数。
- NPC 与警察：聊天、休息、闲置动作、游泳、逃跑、投降、恐慌传播、布娃娃，以及警察开火、换弹、增援、撤退和通缉追捕。
- 环境、画面与互动：时间流逝、雨雪、雷声、云层、水面、阴影、抗锯齿、镜子、器官透视、手术、内窥镜互动和伙伴互动。
- 其余细分项（如载具悬挂、NPC 听觉与伤势、部分命中特效、器官工具参数及部分旧控件的持久化）留待后续补齐。
- 串行测试：v0652_core_settings_check（新增）、v0651_settings_menu_check、v0650_npc_police_wanted_check、mobile_xray_check、surgery_check、v0447_check 均 fails=0。未改着色器，shaders/organ.gdshader SHA-256 不变。画面效果待 Android 真机确认。Codex 模型：gpt-6.2-sol（medium）。

### 11.152 设置菜单续补 135 项核心开关与参数（0.4.218（vc261））

- 设置菜单续补：相对 0.4.217 新增 135 项设置（93 个开关、42 个滑条），CORE_SETTINGS 共 244 项。覆盖玩家与镜头、战斗/互动/伙伴、路人 NPC 听觉与伤势、跑车与战机、环境与画质、透视/蠕动/内窥镜/手术、道具与地图。
- 呼吸、眨眼、头发物理、乳摇、透视、脏器显示、肠蠕动等旧控件迁入统一的核心设置分组，功能保留，默认折叠。
- 次级动画、脏器可见性、透视透明度、蠕动、内窥镜常规流量和电压等改为持久化；默认值保持原行为。
- 修复旧菜单测试对已迁移滑条的引用，补齐眨眼速度生效、战机减速板与轮刹分开、禁用手术工具时释放抓取等。
- 测试：v0652、v0651、v0648、mobile_xray_check（Mobile 与 Forward+）、surgery_check、v0447 全部 fails=0。organ.gdshader 哈希不变。
- 剩余细分项（内窥镜路线与专用工具参数、检查床分项动作、牵拉/皮瓣精度、图形子系统精度）后续补充；「赋值模式」为下一批。
- Codex 模型：gpt-6.2-sol。

### 11.153 夜景、日月星空与海滩材质优化（0.4.219（vc262））

- GB-191：提高夜间月光、环境光和曝光，增加排除脏器层的角色补光，增强路灯与窗户亮度，保留夜晚观感；旧存档中默认夜景亮度 1.0 一次性迁移为 1.35，自定义值保留。
- 恢复太阳光晕，修复太阳被遮挡后残留的光斑黑块；增强月亮、月晕及动态星星闪烁。夜间云层改为柔和的深蓝色。
- 统一海滩两处材质分段的过渡，重新生成全部 8 类生成材质的匹配法线与粗糙度贴图，消除海滩竖向条纹。
- 「画面与性能 → 夜景与天体」新增 11 个数值参数和 10 个开关。
- 同机位 22:00 OpenGL 实测线性平均亮度 0.0564 → 0.1145（约 2.03 倍）。串行测试 v0639、v0643、mobile_xray_check、v0654（无头及 OpenGL）均 fails=0，OpenGL fix_check 完整通过。Android 真机效果待确认。
- Codex 模型：gpt-6.3-astra（medium）。

### 11.154 子弹与玩家可推动路人布娃娃（0.4.220（vc263））

- GB-192：致命枪击和后续射击对命中的路人布娃娃物理骨骼施加冲量；玩家身体碰撞可推动路人布娃娃。近处尸体自然休眠，仍可被推动。
- 保留近战和载具推动，路人活动布娃娃上限仍为 4 个。
- 路人 NPC 设置新增「子弹推动路人布娃娃」「玩家推动路人布娃娃」开关，以及「子弹冲击力」「玩家推动力」滑条，默认 1.0 倍，持久化保存。
- 串行测试 v0655_npc_ragdoll_push_check（新增）、v0647_npc_damage_check、v0648_npc_vehicle_check、v0640_npc_check 均 fails=0。Android 真机手感待确认。
- Codex 模型：gpt-6.3-astra（medium）。

### 11.155 设置菜单新增赋值模式（0.4.221（vc264））

- GB-190：设置菜单的菜单偏好中新增全局「赋值模式」开关，默认关闭并持久化保存。
- 开启后，点击任意数值设置可直接输入精确数值，自动限制在允许范围内并对齐步长；覆盖已创建、动态创建及后续通过 _slider_row 新增的全部数值行，以及其他界面中的数值设置。关闭后恢复原有滑条操作。
- 输入弹窗适配手机键盘，滑动仍可滚动菜单，无效输入会被拒绝。
- 串行测试 v0656_numeric_input_mode_check（新增）、v0651_settings_menu_check、v0652_core_settings_check、v0655_npc_ragdoll_push_check 均 fails=0。Android 真机键盘效果待确认。
- Codex 模型：gpt-6.2-sol（medium）。

### 11.156 ：路人名字、精细距离、逃跑奔跑与近战布娃娃（0.4.222（vc265））

- 路人头顶默认显示随机中文音译名字（女名、男名各 62 个），设置「显示模型名」可切回模型类别名。
- 路人精细/中景/远景默认距离扩大到 40/75/110 米，可调整。
- 受惊路人以 3.2 米/秒奔跑逃跑，保留受伤和游泳动作。
- 踢击一次或连续三拳击中会使路人进入短暂布娃娃，稳定后倒地并起身；拳脚可推动已有布娃娃，踢击力度更大。相关开关和参数见「路人 NPC」和「开火、近战与特效」。
- 测试：v0657 及 v0641、v0642、v0644–v0648、v0655 全部通过。

### 11.157 ：路人围观与招募（0.4.223（vc266））

- 主控角色进行亲密互动时，看到的路人会过来围成一圈观看，跟随玩家一段距离，没有新情况后逐渐散开。
- 路人可和平招募：女性默认 40%，男性默认 30%，女性穿着越开放越容易招募。对举手投降的路人可强制招募。
- 招募的路人跟随玩家、可跨地图传送、始终使用精细模型和动作，可交谈、环顾、抱臂，不能附身；解除后走开恢复日常。
- 测试：v0658 及 v0645、v0646、v0649、v0650、v0657 全部通过。

### 11.158 ：路人同伴换装与脱衣（0.4.224（vc267））

- 瞄准招募的路人同伴可打开换装菜单：按部位分页显示压缩缩略图，可穿上、脱下和换色；发型不能脱下，配饰可同时戴多件。也可命令同伴逐件脱光。
- 对举手投降的路人可逐件命令脱衣，无需招募。脱衣有简单手臂动作，保留发型和配饰；脱下的衣物变成扁平薄片落在地上，10 秒后消失。
- 换装缩略图为 131 张 128×128、128 色 PNG，导入使用有损压缩且不生成 mipmap。已从目录移除缺少模型文件的 female:Vest。
- 测试：v0659 及 v0642、v0644、v0652、v0655、v0656、v0658、mobile_xray_check 全部通过。

### 11.159 菜单滚动条外移、城市高楼窗灯补全与腹部冲击波修复（0.4.225（vc268））

- 菜单滚动条：各折叠与滚动面板右内边距归零，轨道主题与控件宽度统一，衣柜网格随宽度重排；保留触控宽度（默认 34 px，26–48 px），不再遮挡条目。
- 城市高楼窗灯：`tools/extract_city_windows.py` 补齐第四块高楼窗格图集、重复 UV、倾斜与斜切立面及机场材质，`scripts/city_light_system.gd` 分别批量绘制四边形与裁剪三角片。商业窗组 19,056 → 40,864（窗片 30,363 → 63,129，夜间亮窗组 11,010 → 23,612）。
- 腹部冲击波：`pair_interaction_controller.gd` 改用脚掌（`stomp.ball`）/拳端（`strike.tip`）接触点并提高基础力度（0.56）与范围（0.22 m）；`organ_rig.gd` 投影到接收者当前腹部表面并逐帧更新锚点与法线、贴合踩腹凹陷、加快扩散，`shaders/organ.gdshader` SHA-256 保持不变。
- 新增设置：`belly_shockwave_enabled`（默认开）、`belly_shockwave_speed`（1.8）、`belly_shockwave_strength`（1.35）、`belly_shockwave_offset`（0.0 m），三项数值均支持赋值模式。
- 串行测试：v0660_menu_windows_shockwave_check（新增）、v0636_check、v0639_city_light_check、v0651_settings_menu_check、v0656_numeric_input_mode_check、mobile_xray_check 均 fails=0；Codex 模型 gpt-6.2-sol（medium）。

### 11.160 路人行走动画与城市地面接缝修复（0.4.226（vc269））

- GB-199：路人手动动画改为显式推进并采样步态相位，按物理步维护停步缓冲。两种相位模式均在逃跑且瞬时速度为零时继续播放跑步。三个蒙皮 LOD 入树后检查路径，并在最终姿势更新后刷新骨骼，继续继承根节点物理插值。Android Mobile 的滑步现象待真机确认。
- GB-200：`City/SeamRepairs` 加载预烘焙网格和独立静态地面碰撞。47 处缺少竖面的高度错位加裙边，12 处已有遮挡的高差保留，水平细缝补齐 130 处，另有 3 处由原补面封闭。RichAreaB 与别墅花园之间只补两块地面相向的窄带。水平补面按相邻边界取高并共享顶点，双面裙边覆盖默认 4 mm 与可调 0–10 mm 下沉造成的边界缝。草沙地形恢复内部顶点位移，加载时固定地块和 UV 边界顶点以保持接合。开关及下沉量由城市设置持久化，生成工具为 `tools/build_city_seams.py` 与 `tools/save_city_seams.gd`。专项测试使用仓库内的 `scripts/tests/v0661_city_seams_fixture.json`，用实测网格核对已有遮挡、老补面和低角度封口。
- 新增设置：npc_walk_phase_sync（开）、npc_walk_stop_grace（0.20 秒）、npc_skin_pose_sync（开）、city_seam_repairs（开）、city_seam_sink_mm（0 毫米）。两项数值均支持赋值模式。
- 串行测试：v0661_npc_walk_city_seams_check、npc_loco_check、v0655_npc_ragdoll_push_check、v0632_map_ground_fix_check、mobile_xray_check 均通过；OpenGL 轻量检查通过。Codex 模型 gpt-6.2-sol（medium）。

### 11.161 路人同伴简化分身互动（0.4.227（vc270））

招募后靠近路人同伴，打开互动菜单即可使用手指插脐、踩腹、腹击交 1–3、匕首刺腹和简化的手淫 1。踩腹时，玩家或路人担任主动方都会抬起右脚再踩下，另一方保持躺姿。手脚只做近似动作，匕首只作道具，无穿刺、形变或冲击波，拳交 1–3 不开放。招募设置中的「路人同伴分身互动」默认开启，与交谈等日常互动分开。离线工具 `tools/bake_npc_pair.gd` 生成 `assets/npc/anim/npc_pair.res`，由路人原有 AnimationPlayer 播放。`npc_pair.gd` 按循环进度调整主动方右大腿和小腿方向，保留片段中的脚掌朝向，不求解落点。分身仍走原有腿部 IK。专项测试 `v0662_npc_companion_pair_check` 覆盖双方换位后的抬脚、落脚和路人互动受方躺姿。
- 新增设置：npc_companion_pair（路人同伴分身互动，默认开），与原有「路人同伴互动」分开。未新增数值设置。
- 串行测试：v0662_npc_companion_pair_check、npc_loco_check、mobile_xray_check 通过。v0612 fails=1、v0611 fails=2，与 f22ad54 基线相同。Codex 模型 gpt-6.3-astra（medium）。
