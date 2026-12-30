extends Node
## t117u 内窥镜模式（第一版：功能优先，模型是占位几何）。挂在受控角色上（player_controller 创建，get_endoscope()）。
## 流程：HUD「内窥镜」→ 选插入位置（肛门 / 口腔；阴道待开发）→ enter(site) → 探头从体外起点沿路径前进 / 后退。
##  - 路径：endoscope_sites.gd 建 EndoscopePath（体外起点 → 入口 → GutRoute 全部体内节点 → 出口 → 出口外 15 cm，静止弧长 s）。
##    t121u：肛门 → 大肠 → 回盲瓣 → 小肠 → 幽门 → 胃 → 食管 → 喉部 → 嘴里穿出；口腔插入反过来、从肛门穿出。
##  - 关口（回盲瓣 / 幽门 / 喉部）：阻力 + 蓄力 + 突破（_update_gates），两个方向、两个插入位置一致。
##  - 弯曲部（t123u）：转向时插入管最后 BEND_LEN 弯向视线，尖端 / 摄像机 / 灯 / 挤压球 / 体表鼓包都跟弯曲后的尖端。
##  - 张嘴（t121u）：插入管占着口腔时唇骨 / 下巴骨下移（_apply_mouth）。
##  - 输入：电脑滚轮（上 = 前进），手机 HUD 右侧「前进 / 后退」按住连续移动；hold(dir) / wheel(steps) / advance(dm)。
##  - 探头摄像机：SubViewport + Camera3D 跟随尖端，默认朝路径切线；「切换·控制」（toggle_play_mode）在内窥镜里改为
##    切换 view_control，开着时拖动 / 划屏转探头朝向（相对切线 yaw / pitch，有上限）。同轴 SpotLight3D 很暗，只照脏器层。
##  - 形变：肛门 = OrganRig.set_anus_insert（同肛门金属球；口腔插入从肛门穿出时杆在体内一侧）；各肠管 = set_scope_state（scope_tube 按肠管类别撑开已插入段 +
##    scope_sph 尖端挤压球推开肠壁 / 相邻肠袢），不重建网格。
##  - 插入管：endoscope_tube.gdshader，静态圆管网格，中心线每帧写进 uniform 数组（体内沿路径，体外悬垂到显示器）。
class_name EndoscopeMode

const ProbeFisheye := preload("res://scripts/fx/probe_fisheye.gd")
const SitesScript := preload("res://scripts/interact/endoscope_sites.gd")
const EndoscopePathScript := preload("res://scripts/interact/endoscope_path.gd")
const TUBE_SHADER := preload("res://shaders/endoscope_tube.gdshader")
const OVERLAY_SHADER := preload("res://shaders/endoscope_overlay.gdshader")   # t170u 透视+路径上层显示

signal mode_changed(active: bool)
signal view_control_changed(on: bool)
signal gate_breakthrough(label: String)
signal powered_changed(on: bool)

const TUBE_R := 0.0039           # t132u：插入管半径（原 5.5 mm，用户要细 30%）。所有撑开 / 入口扩张 / 体表鼓包 / 净空测试都从这里推出
const TIP_R := 0.0045            # t132u：先端部半径（原 6.5 mm，同比例 −30%）
const TIP_LEN := 0.024           # 先端部长度
const WALL := 0.0015             # 撑开时保留的壁厚
## t132u（用户更正）：撑开 / 入口扩张 / 鼓包强度和管子粗细解耦 —— 管子变细只改外观，撑开保持原来的强度（固定常量），
## 只要求 ≥ 管 / 先端部半径 + 壁厚（净空正确），v0478 守着。
const SHAFT_CLEAR := 0.007       # 插入管处肠壁 / 阴道壁 / 输卵管壁被撑到的半径（= 原 5.5 mm 管 + 1.5 mm 壁厚）
## t170u：肠道膨胀加强——尖端挤压球 = max(管腔 × GUT_SWELL_K, HEAD_CLEAR)（原 ×1.12），已插入段肠管撑到 GUT_SHAFT_CLEAR（原 SHAFT_CLEAR 7 mm）。
const GUT_SWELL_K := 1.4
const GUT_SHAFT_CLEAR := 0.0085
## t170u：输卵管里插入管折线撑开半径（原 SHAFT_CLEAR 7 mm，细弯管里管壁被折线弦切到 → 穿模）与尖端球系数（原 ×1.12）
const TUBE_LINE_R := 0.0095
const TUBE_SWELL_K := 1.6
const HEAD_CLEAR := 0.009        # 先端部处的最小撑开半径（尖端挤压球下限 = 原 6.5 + 2.5 mm；入口扩张的「球」）
const DILATE_PRE_FAR := 0.05      # t139u：入口提前撑开——尖端离入口 5 cm 时开始（t144u 4 → 5 cm，更缓；路线起点就在入口外 5 cm，进内窥镜时入口是闭合的）、1 cm 时已撑到先端部半径（管不会撞上还闭着的肛门 / 阴道口）
## t144u（用户：阴道和肛门缓慢逐渐地张开）：开口程度 f（0..1）随时间平滑跟随按距离算出的目标，满开至少要 DILATE_OPEN_TIME 秒，
## 闭合同样慢（DILATE_CLOSE_TIME）；输出再过一次 smoothstep（起步 / 收尾都缓）。开口没到 DILATE_GATE_F 之前，尖端在入口前 1 cm 等着（不会顶着还没张开的入口进去）。
const DILATE_OPEN_TIME := 1.6
const DILATE_CLOSE_TIME := 1.2
const DILATE_GATE_F := 0.97
const DILATE_PRE_NEAR := 0.01
const DILATE_PRE_HOLD := 0.006    # 尖端进入入口后 6 mm 内由「虚拟球」交棒给真实的先端部球
## t144u（用户：肛门撑开过度）：肛门口单独的撑开半径——先端部 4.5 mm + 2 mm、插入管 3.9 mm + 1.6 mm（原来用 HEAD_CLEAR 9 / SHAFT_CLEAR 7 mm，开口直径 18 mm 太大）。
## 直肠里面仍由 scope_tube（SHAFT_CLEAR）撑开，只有肛门环本身变小。
const ANUS_HEAD_R := 0.0065
const ANUS_SHAFT_R := 0.0055
const CERV_LINE_R := 0.0052   # t132u：宫颈管段插入管折线半径（TUBE_R + 1.3 mm，宫颈壁薄不过度撑开）
const TIP_R_REF := 0.0065        # 先端部面板（镜头 / 导光窗 / 钳道）原尺寸对应的半径，按 TIP_R 等比缩放
const WHEEL_STEP := 0.015        # 滚轮一格（米）
## t144u（用户）：按住不再越按越快（去掉 t121u 的按住加速），整体慢一些，越往深处稍微越慢：
## 速度 = 起步速度 × depth_speed_k()，k 从入口 1.0 线性降到路线末端 DEPTH_SLOW_K（按路线长度比例，肠道 / 阴道都适用）。
const HOLD_SPEED := 0.05         # 消化道按住前进 / 后退（米 / 秒，入口处）
const HOLD_SPEED_VAG := 0.025    # 阴道 / 宫腔（路线短、壁薄，更慢）
const DEPTH_SLOW_K := 0.6        # 路线末端速度 = 起步 × 0.6
const MOVE_SPEED := 0.12         # 实际深度追目标的最大速度（米 / 秒，滚轮 / 按键一格；同样乘 depth_speed_k）
## t121u 关口（回盲瓣 / 幽门 / 喉部，EndoscopePath.gates）：推到关口前 GATE_STOP 停住，继续推的量变成蓄力
const GATE_STOP := 0.006         # 停在关口前多远（米）
const GATE_PUSH := 0.12          # 往深处突破要累计推多少（米：滚轮 8 格 / 按住约 1 秒）
const GATE_BACK_K := 0.45        # 往回退过关口的阻力倍率（更容易）
const GATE_CREEP := 0.006        # 蓄力时尖端最多再往前蹭多少（米）
const GATE_HOLD_REF := 0.08     # t144u：按住蓄力的参考速度（GATE_PUSH / 0.08 ≈ 1.5 秒按住突破，不随推进速度变慢而变久）
const GATE_DECAY := 0.25         # 不推时蓄力每秒衰减
const LENS_OFFSET := 0.0006
const CAM_BACK := 0.002          # t158u：探头相机沿路线退到先端部后面多远（先端部本体在镜头后面，相机不贴着尖端）
const CAM_GATE_CLEAR := 0.012    # t158u：关口还没突破时，相机离关口至少这么远（关口前 GATE_STOP 6 mm + 蓄力蹭进 6 mm 时尖端本身就贴着关口）
const GATE_LURCH := 0.025        # 突破后冲过关口多远（米）
const BURST_SPEED := 1.2         # 突破冲刺速度（米 / 秒）
const POP_TIME := 0.35           # 突破时关口扩张（挤压球放大）持续秒数
const POP_GAIN := 0.6            # 挤压球半径最大放大倍率 +60%
const STRAIN_GAIN := 0.6         # 蓄力满时挤压球 +60%（肠壁 / 括约肌被顶开）
const SHAKE_TIME := 0.3
const SHAKE_AMP := 0.0012        # 探头画面抖动幅度（米）
const FLASH_TIME := 1.3
## t123u 弯曲部：view_control 转向时插入管最后 BEND_LEN 弯向视线方向（等曲率圆弧），先端部 / 摄像机 / 灯在弯曲后的尖端
const BEND_LEN := 0.085
const BEND_PUSH := 0.35          # 弯满（YAW_MAX）时挤压球再加 管腔半径 × BEND_PUSH
const BEND_OFF_K := 0.45         # t132u：弯曲部尖端横向偏离路线最多 = max(管腔半径, SHAFT_CLEAR) × 这个值（尖端和挤压球心留在原肠腔里，
                                 #   挤压球才是「从腔内往外」推；球心一旦到了壁上，壁会被劈成两半、三角形横穿肠腔 = 穿模）
const BEND_OFF_VAG := 0.0015     # 阴道 / 宫颈段：几乎不横移（阴道壁只沿通道轴被撑开），视角原地转
const BEND_VIEW_SHIFT := 0.35    # t132u：挤压球球心往视线方向挪 半径 × 这个值 × 弯曲比例（转向那一侧肠壁被撑得更开）
const SCOPE_LINE_N := 12         # 与 organ_vertex.gdshaderinc / OrganRig.SCOPE_LINE_N 一致
## t121u 张嘴：探头 / 插入管在口腔里时下唇 / 下巴骨骼往下、上唇往上（角色没有下颌骨和口型 blendshape）
const MOUTH_DOWN := 0.013        # 下唇 / 下巴下移（米）
const MOUTH_UP := 0.003          # 上唇上移（米）
const MOUTH_SPEED := 2.5         # 张 / 合速度（每秒）
## t124u 阴道插入：宫腔内自由模式 / 顶起宫壁 / 输卵管自动靠齐 / 顶卵巢
const CAV_MAX := 0.05            # 过宫颈内口后最多再进多远（米，实际还受宫壁距离 + TENT_MAX 限制；t144u 7 → 5 cm）
## t144u（用户：宫腔内还是穿模，再浅一点）：TENT_MAX = 宫腔膜被顶出的最大量（尖端球前缘最多越过原宫壁多少）。
## 以前限制的是「尖端深度 ≤ 壁距 + 15 mm」，尖端球前缘还要再加 HEAD_CLEAR → 宫壁被顶出 24 mm，超过子宫壁厚，外膜被顶穿。
## 现在尖端深度 ≤ 壁距 − HEAD_CLEAR + TENT_MAX，宫壁最多顶出 5 mm。
const TENT_MAX := 0.005
const TENT_R := 0.009            # 顶起宫壁的球半径（球前缘 = 尖端前 2 mm）
const CAV_YAW_MAX := deg_to_rad(110.0)   # 宫腔里视角范围更大
const CAV_PITCH_MAX := deg_to_rad(85.0)
const ALIGN_CONE := deg_to_rad(23.0)     # 视线与「内口 → 输卵管口」夹角在这个锥内、且在推 → 自动靠齐
const ALIGN_RATE := 2.5          # 靠齐速度（每秒）
const OVARY_PUSH_MAX := 0.008    # 输卵管末端（卵巢）继续推能顶进卵巢多远（米）
const VAG_SHAFT_ROOM := 0.001
const SKIN_FADE_VAG := Vector2(0.10, 0.20)   # 体表鼓包淡出区间（子宫 / 输卵管离前腹壁 12–16 cm）    # 阴道撑开半径 = 管 / 先端部半径 + 1 mm
const YAW_MAX := deg_to_rad(70.0)
const PITCH_MAX := deg_to_rad(60.0)
const DRAG_RAD_PER_PX := 0.006
const VIEW_SIZE := Vector2i(320, 240)
const TUBE_LAYER := 1 << 11      # 插入管 / 先端部：探头摄像机不渲染
const ORGAN_LIGHT_LAYER := 1 << 19
const PROBE_FX_LAYER := 1 << 20     # 探头专用特效层（内容物全屏层），主相机默认掩码不含
# Default geometry/FX, viscera-mode body, decal receivers, lit body, and
# first-person head (including mouth meshes). The organ bit also carries the mirror.
const PROBE_CULL_MASK := 1 | (1 << 2) | (1 << 14) | (1 << 17) | (1 << 18) | ORGAN_LIGHT_LAYER | PROBE_FX_LAYER
const NPTS := 256                # 与 endoscope_tube.gdshader 的 NPTS 一致
const NPTS_PATH := 232           # 路径段（尖端 → 体外起点）点数，其余给体外悬垂段
const NPTS_BEND := 28            # 其中尖端最后 BEND_LEN + 2 cm 的加密点数（弯曲部）
const SPOT_ENERGY := 0.8         # t132u：同轴照明能量。配合 SPOT_DECAY 0.4（原 1.2）：距离衰减变缓，近处不再过曝成白盘。
                                 #   等效亮度（能量 × 距离^-衰减）：5 mm ≈ 6.6（原 0.2/1.2 ≈ 116）、3 cm ≈ 3.2（原 13）、8 cm ≈ 2.2（原 4.2）
const SPOT_DECAY := 0.4          # t132u：距离衰减指数（spot_attenuation），越小近远亮度越平
const SPOT_ANGLE := 75.0         # t132u：光锥半角（原 55°）
const SPOT_ANGLE_ATTEN := 0.6    # t132u：锥内角向衰减（<1 = 从中心开始渐暗，没有平顶亮斑）
const PROBE_EXPOSURE := 0.6      # 探头画面曝光倍率
## t191u 气液比液面 + 管腔撑开（见 lumen_metrics）：
const LUMEN_R0 := 0.0065          # 未撑开管腔半径（m）
const LUMEN_EXPAND := 0.6         # 满扩张时半径放大比例（0.0065 → 0.0104 m，截面 ×2.56）
const LUMEN_GAS_DROP := 0.45      # 气体占比把液面额外压低的权重（全是气时液面 ×0.55）
const SCOPE_DIL_GAIN := 0.6       # 探头所在肠段：着色器径向扩张额外放大（仅当前段 + 3 cm 过渡，外轮廓只在该段略鼓）
const SCOPE_DIL_EDGE_M := 0.03
const PROBE_FOV := 100.0
## t193u 内窥镜头部喷射特效（灌肠喷水 / 充气喷气）：强度平滑升降（升 ≈ 0.11 s，落 ≈ 0.18 s），镜头水珠略慢
const SPRAY_RISE := 9.0
const SPRAY_FALL := 5.5
const LENS_WET_FALL := 2.6
const SPRAY_NOZZLE := Vector3(0.0052, -0.0044, -0.0036)   # 探头相机局部：偏右下的工作通道 / 水气喷嘴
const SPRAY_AIM := Vector3(-0.62, 0.46, -1.0)             # 略朝画面中心
const PROBE_FOV_EXPAND := 5.0     # 满扩张时 FOV 只加 5°（极克制，避免眩晕）

var player: Node
var active := false
var site := ""
var path: EndoscopePathScript = null
var depth := 0.0                 # 尖端静止弧长（0 = 体外起点）
var depth_goal := 0.0
var hold_dir := 0
## 0.4.80 互动工具：充气 / 灌肠（实现）；电击 / 钻孔（预留）
const TOOL_INFLATE := "inflate"
const TOOL_ENEMA := "enema"
const TOOL_SHOCK := "shock"
const TOOL_DRILL := "drill"
const TOOL_BALLOON := "balloon"
const TOOLS := [TOOL_INFLATE, TOOL_ENEMA, TOOL_SHOCK, TOOL_DRILL, TOOL_BALLOON]
const TOOL_LABEL := {"inflate": "充气", "enema": "灌肠", "shock": "电击", "drill": "钻孔", "balloon": "气球"}
const TOOL_READY := {"inflate": true, "enema": true, "shock": true, "drill": true, "balloon": true}
## t206u 电击 / 钻孔（伤害 / 范围 / 痉挛公式在 GutPhysics，见 HANDOFF §12.36）
const ToolFxShader := preload("res://shaders/endoscope_tool_fx.gdshader")
const SHOCK_INTERVAL := 0.6      # 按住电击键时每 0.6 秒放一次电（按下立即放第一次）
const ZAP_FALL := 3.0            # 放电特效强度每秒衰减
const AIM_RANGE := 0.06          # 指向肠壁的最远距离（米，几乎顺着管腔看时）
const LASER_FROM := Vector3(0.0, -0.0036, -0.003)   # 探头相机局部：钳道口（激光出口）
var shock_voltage := GutPhysics.SHOCK_V_DEFAULT
var _shock_cd := 0.0
var last_shock_result := {}
var zap := 0.0                   # 放电特效强度 0..1
var sensation_flow := 0  # Accepted injection this tick (+gas / -fluid).
var sensation_laser_hit := false
var drill_t := 0.0               # 当前目标段已连续钻孔秒数
var drill_sid := -1
var drill_done := false
var _zap_mi: MeshInstance3D
var _zap_mat: ShaderMaterial
var _laser_mi: MeshInstance3D
var _laser_mat: ShaderMaterial
var _hot_mi: MeshInstance3D
var _hot_mat: ShaderMaterial
var _lamp_boosted := false
## 0.4.85 气球：触发 = 放置 / 取出；放大(+) / 缩小(-)：触屏按钮 balloon_hold，桌面 = / + / ] 放大，- / [ 缩小（按住）。
var balloon_hold := 0
var balloon_sel := -1            # 当前控制的气球所在肠段（尖端所在段有球时优先控制它）
var tool_id := TOOL_INFLATE
var tool_trigger := false
const FLOW_MIN := 1.0
const GAS_FLOW_MAX := 40.0
const FLUID_FLOW_MAX := 35.0
const GAS_FLOW_DEFAULT := 8.0
const FLUID_FLOW_DEFAULT := 6.0
const MAX_INJECTION_DELTA := 0.1
const DANGER_FLOW_FACTOR := 0.5
var _gas_flow_rate := GAS_FLOW_DEFAULT
var _fluid_flow_rate := FLUID_FLOW_DEFAULT
## 供需要直接验证极端注入的调试和测试使用。
var flow_protection_enabled := true
var force_max_flow := false
## t183u：充气 / 灌肠模式的「抽出」（按住）：按 GutPhysics.SUCTION_RATE 吸当前段内容物，与触发相反。
var suction := false
var tool_flash := ""
var tool_flash_t := 0.0
var view_control := false
var yaw := 0.0
var pitch := 0.0
var last_step_usec := 0
var hold_time := 0.0
# 关口
var gate_charge := 0.0           # 0..1 蓄力
var gate_cur := -1               # 正顶着的关口（path.gates 下标），-1 = 没有
var gate_dir := 0
var bursting := false
var burst_target := 0.0
var pop_t := 0.0
var shake_t := 0.0
var flash_text := ""
var flash_t := 0.0
var breakthroughs := 0           # 本次会话突破次数（测试用）
# 弯曲
var bend_frac := 0.0             # 0..1（弯角 / YAW_MAX）
var _tip_pos := Vector3.ZERO     # 弯曲后的尖端
var _bend_base_s := 0.0
var _bend_delta: Array = []      # 弯曲部每个采样的偏移（世界），u = 0..1 均匀
# 张嘴
var mouth_open := 0.0            # 0..1（平滑后）
var _mouth_bones: Array = []     # [[bone, rest_pos(Vector3), delta_parent(Vector3)], ...]
var _mouth_skel: Skeleton3D = null
var _mouth_applied := false
var _anus_exit_mix := 0.0
# t124u 阴道
var phase := ""                  # 阴道插入："canal"（阴道 / 宫颈，含宫腔自由段）/ "tube_l" / "tube_r"
var _canal_path: EndoscopePathScript = null
var _tube_paths: Dictionary = {}  # "l"/"r" -> 带输卵管的 EndoscopePath（进入时建好）
var _canal_L := 0.0              # 阴道 + 宫颈路径长度（终点 = 宫颈内口）
var align_k := 0.0               # 0..1 视线被吸向输卵管口的程度
var align_side := ""
var tent := 0.0                  # 当前顶起宫壁的量（米）
var ovary_push := 0.0            # 顶进卵巢的量（米）
var _push_t := 0.0               # 最近在往前推（滚轮 / 按住）的余量秒数
var _inserter: RefCounted = null
var _cav_pts_frame := -1
var _cav_pts := PackedVector3Array()
const InserterScript := preload("res://scripts/body/vulva/sphere_inserter.gd")

var _organs: Node = null
var _resume_play_mode := -1
var _standing := false
var _rotating := false
var _rig: Node3D
var _tube: MeshInstance3D
var _tube_mat: ShaderMaterial
## t170u：透视 + 路径模式下上层显示插入管体内段 + 头部位置（unshaded、不测深度，不加灯）
var _ov_tube: MeshInstance3D
var _ov_mat: ShaderMaterial
var _ov_tip: Node3D
var _tip: Node3D
var _content_mi: MeshInstance3D
var _content_mat: ShaderMaterial
var _content_lf := 0.0      # 平滑后的液/气显示量
var _content_gf := 0.0
var _content_press := 0.0
var spray_water := 0.0       # t193u：灌肠喷水强度 0..1（平滑）
var spray_air := 0.0         # t193u：充气喷气强度 0..1（平滑）
var lens_wet := 0.0          # t193u：镜头水珠湿润度（喷水后略慢褪去）
var _spray_nozzle: Node3D
var _spray_water_mi: MeshInstance3D
var _spray_air_mi: MeshInstance3D
var _spray_water_mat: ShaderMaterial
var _spray_air_mat: ShaderMaterial
var _content_ex := 0.0      # t191u：平滑后的管腔扩张度 0..1（撑开半径 / 皱襞展平 / 黏膜绷紧 / FOV 微调共用）
var _scope_dil_key := ""    # t191u：最近一次写进肠壁材质的 scope_dil（只在探头换段 / 开关时重写，不每帧设参）
var _spot: SpotLight3D
## t140u：探头灯类型。真机（mobile）用 OmniLight3D、桌面用 SpotLight3D（见 _build_probe_light）。
## 0.4.70 真机进内窥镜后脏器整体消失：唯一在「进入」那一刻才出现的渲染器级变化 = 场景里第一次出现 SpotLight3D，
## Mobile 渲染器会为每个受它照的脏器材质现编一份带「聚光灯分支」的新管线（场景里原本只有平行光 / 全向灯，聚光灯分支从没编译过），
## 0.4.70 里脏器片元着色器变大（小肠黏膜 t128u），真机驱动编不过这份管线 → 脏器不画。全向灯走的是早就编译过的分支。
var probe_light_omni: bool = OS.has_feature("mobile") or OS.get_environment("ROUCHANG_PROBE_LIGHT") == "omni"
var _lamp: OmniLight3D
var _viewport: SubViewport
var _cam: Camera3D
var _pts := PackedVector4Array()
# ------------------------------------------------------------------ t147u 保持 / 取出 / 无线显示器 / 自回正 / 全屏（HANDOFF §12.12）
## held = 已插入但不在内窥镜模式（退出模式后镜子留在体内继续工作：形变、插入管、画面都在）；
## extracting = 「取出内窥镜」后以 EXTRACT_SPEED 退到体外起点再彻底关机（_shutdown，显示器黑屏）。
## 开机（powered）= active or held。
const EXTRACT_SPEED := 0.3       # 取出速度（米 / 秒，恒速；全程 3.4 m 约 11 秒）
const RECENTER_RATE := 1.6       # 自回正：yaw / pitch 指数回零的速率（每秒，约 1.9 秒回到 5%）
const RECENTER_DELAY := 0.5      # 全屏里停止拖动多久后开始回正（秒）
const TAIL_LEN := 0.12           # 体外尾段长度（米，无线显示器，没有连线；尾端自由下垂）
const TAIL_DROOP := 0.05         # 尾端下垂（米）
const VIEW_SIZE_FULL := Vector2i(640, 480)   # 全屏时探头视口分辨率（平时 VIEW_SIZE）
var held := false
var extracting := false
var fullscreen := false          # 由 endoscope_ui 设置（全屏观察）
var _abdomen_anchor_local := Vector3.ZERO
var _owns_camera := false        # 进入时角色是否处于「观察站立 / 检查床」：只有这时内窥镜接管环绕锚点 / 播放模式
var _since_rotate := 0.0
var recentering := false          # 自回正进行中（退出视角控制 / 全屏停手 / 退出模式 / 取出时触发；开始拖动即停）
var _feed_frame := 0
## 预留（t148u）：将来内窥镜挂在角色身上的移动设备上，尾段末端接到这个节点（set_tail_anchor）。null = 自由尾段。
var tail_anchor: Node3D = null


func setup(p: Node) -> void:
	player = p
	process_priority = 5   # t158u：在动画 / 骨架 / organ_rig.step（priority 0）之后摆放探头，路线用本帧最新的蒙皮点
	add_to_group("endoscope_mode")
	set_process(true)


func is_active() -> bool:
	return active


## t170u：使用对象。null = 受控角色自己（默认）；分身 = 第一人称近距离对准她时在选择框里选「对她使用」。
## 只有镜子没插入（未开机）时能换；取出关机后自动回到自己。
var target: Node = null
const AIM_MAX_DIST := 2.0     # 对准判定：沿视线最远 2 m
const AIM_MAX_OFF := 0.35     # 视线到分身身体（脚 → 头线段）的最近距离 ≤ 35 cm


## 当前被插入的身体（自己或分身）。
func subject() -> Node:
	if target != null and is_instance_valid(target) and not target.is_queued_for_deletion():
		return target
	return player


func organs() -> Node:
	var sb := subject()
	if sb and sb.has_method("get_organs"):
		return sb.call("get_organs")
	return null


func using_on_other() -> bool:
	return subject() != player


## t170u：换使用对象（null / player = 自己）。镜子插着（模式中 / 保持中 / 取出中）时拒绝。
func set_target(t: Node) -> bool:
	if t == player:
		t = null
	if active or held or extracting:
		return t == target
	if t != null and (not is_instance_valid(t) or not t.has_method("get_organs") or t.call("get_organs") == null):
		return false
	if t != null and t.has_method("is_dead") and bool(t.call("is_dead")):
		return false
	target = t
	return true


## t170u：第一人称、视线近距离对准的分身（活着、有脏器），没有 = null。
func aimed_clone() -> Node:
	if player == null or not bool(player.call("is_control_mode")):
		return null
	var cam: Camera3D = player.call("get_camera") if player.has_method("get_camera") else null
	var g := _game()
	if cam == null or g == null or not g.has_method("get_clones"):
		return null
	var o := cam.global_position
	var f := -cam.global_basis.z
	var best: Node = null
	var best_d := INF
	for c in g.call("get_clones"):
		if not (c is Node3D) or not c.has_method("get_organs") or c.call("get_organs") == null:
			continue
		if c.has_method("is_dead") and bool(c.call("is_dead")):
			continue
		var a := (c as Node3D).global_position
		var b: Vector3 = c.call("get_head_world_position") if c.has_method("get_head_world_position") else a + Vector3.UP * 1.6
		# 视线射线与身体线段的最近点
		var best_off := INF
		var best_t := INF
		for k in 9:
			var q := a.lerp(b, float(k) / 8.0)
			var t := (q - o).dot(f)
			if t <= 0.05 or t > AIM_MAX_DIST:
				continue
			var off := (q - (o + f * t)).length()
			if off < best_off:
				best_off = off
				best_t = t
		if best_off <= AIM_MAX_OFF and best_t < best_d:
			best_d = best_t
			best = c
	return best


func _game() -> Node:
	return player.get_parent() if player else null


func _scope_settings() -> Node:
	var host := _game()
	while host:
		var settings := host.get_node_or_null("GameSettings")
		if settings:
			return settings
		host = host.get_parent()
	return null


func _scope_option(key: String, fallback: Variant) -> Variant:
	var settings := _scope_settings()
	return settings.core_value(key) if settings else fallback


func apply_core_setting(key: String) -> void:
	match key:
		"endoscope_gas_flow":
			set_gas_flow_rate(_scope_option(key, GAS_FLOW_DEFAULT))
		"endoscope_fluid_flow":
			set_fluid_flow_rate(_scope_option(key, FLUID_FLOW_DEFAULT))
		"endoscope_shock_voltage":
			set_shock_voltage(_scope_option(key, GutPhysics.SHOCK_V_DEFAULT))
		"endoscope_suction":
			if not suction_available():
				suction = false
		_:
			if key.begins_with("endoscope_tool_"):
				sync_enabled_tools()


func set_flow_preference(rate: float, force_max: bool) -> void:
	var fluid := tool_id == TOOL_ENEMA
	var key := "endoscope_fluid_flow" if fluid else "endoscope_gas_flow"
	var settings := _scope_settings()
	if settings and not force_max:
		settings.set_core_value(rate, key)
		rate = settings.core_value(key)
	if fluid:
		set_fluid_flow_rate(rate)
	else:
		set_gas_flow_rate(rate)
	force_max_flow = force_max


func set_voltage_preference(volts: float) -> void:
	var settings := _scope_settings()
	if settings:
		settings.set_core_value(volts, "endoscope_shock_voltage")
		volts = settings.core_value("endoscope_shock_voltage")
	set_shock_voltage(volts)


func _access_allowed() -> bool:
	return _scope_option("endoscope_access", true)


func tool_enabled(id: String) -> bool:
	return id in TOOLS and _scope_option("endoscope_tool_" + id, true)


func sync_enabled_tools() -> void:
	if tool_id != "" and tool_enabled(tool_id):
		return
	for id: String in TOOLS:
		if tool_enabled(id):
			set_tool(id)
			return
	set_tool("")


func can_enter() -> bool:
	if active or player == null or not _access_allowed():
		return false
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return false
	var sb := subject()
	if sb != player and sb.has_method("is_dead") and bool(sb.call("is_dead")):
		return false
	# t147u：任何状态都能打开（保持中的镜子直接续上；新插入不再要求观察站立 / 检查床，见 _owns_camera）
	if held:
		return not extracting
	return _can_enter_any()


## 旧条件（观察站立 / 检查床、没开阴道互动 / 手术）：满足时内窥镜接管相机（环绕锚点 / 播放模式 / 定身）。
func can_enter_classic() -> bool:
	if active or player == null:
		return false
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return false
	var vm: Node = player.call("get_vagina_mode") if player.has_method("get_vagina_mode") else null
	if vm and bool(vm.call("is_active")):
		return false
	var surg: Node = player.call("active_surgery") if player.has_method("active_surgery") else null
	if surg and bool(surg.call("is_active")):
		return false
	if str(player.get("occupancy")) == "exam_bed":
		return true
	var g := _game()
	return g != null and g.has_method("can_enter_body_mode_from_observe") and bool(g.call("can_enter_body_mode_from_observe"))


func enter(p_site: String = "anus") -> bool:
	sync_enabled_tools()
	if not _access_allowed():
		return false
	if player and player.has_method("finish_pose_transition"):
		player.finish_pose_transition()
	if active:
		return site == p_site
	if held:
		return resume()
	if not SitesScript.is_enabled(p_site) or not can_enter():
		return false
	if SitesScript.block_reason(p_site, organs()) != "":
		return false
	if p_site == "vagina" and _vagina_mode_on():
		return false
	var o := organs()
	var pth = SitesScript.build_path(p_site, o)
	if pth == null:
		return false
	_organs = o
	sensation_flow = 0
	sensation_laser_hit = false
	if o.has_method(&"bind_sensation_scope"):
		o.bind_sensation_scope(self)
	path = pth
	site = p_site
	phase = "canal" if p_site == "vagina" else ""
	_canal_path = pth if p_site == "vagina" else null
	_canal_L = pth.length() if p_site == "vagina" else 0.0
	_tube_paths = {}
	if p_site == "vagina":
		for sd in ["l", "r"]:
			var tp = SitesScript.build_vagina_path(o, sd)
			if tp != null:
				_tube_paths[sd] = tp
	align_k = 0.0
	align_side = ""
	_open_f = 0.0          # t144u：入口从闭合开始，随推进慢慢张开
	_open_snap = false
	tent = 0.0
	ovary_push = 0.0
	_attach_player()
	depth = 0.0
	depth_goal = 0.0
	hold_dir = 0
	yaw = 0.0
	pitch = 0.0
	view_control = false
	_rotating = false
	_reset_fx()
	mouth_open = 0.0
	if o.has_method("set_gut_route_suppressed"):
		o.call("set_gut_route_suppressed", true)
	_ensure_rig()
	_rig.visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	active = true
	held = false
	extracting = false
	if _owns_camera:
		_frame_camera()
	_update(0.0)
	mode_changed.emit(true)
	powered_changed.emit(true)
	view_control_changed.emit(false)
	return true


## t147u：退出内窥镜模式。镜子在体内（尖端过了入口）→ 保持（held，继续工作）；还在体外 → 直接关机。
func exit() -> void:
	if not active:
		return
	if depth_in_body() > 0.0 and not extracting:
		_detach()
		return
	_shutdown()


## 彻底关机：撤掉所有形变、插入管、画面（显示器黑屏）。原 exit() 的全部收尾都在这里。
func _shutdown() -> void:
	if not active and not held:
		return
	ProbeFisheye.reset_optics()
	var was_active := active
	active = false
	reset_flow_rates()
	if _content_mi:
		_content_mi.visible = false
	_content_lf = 0.0
	_content_gf = 0.0
	_content_press = 0.0
	_content_ex = 0.0
	_reset_spray()
	_reset_tool_fx()
	_push_scope_dilate(-1)
	if _cam != null:
		_cam.fov = PROBE_FOV
	held = false
	extracting = false
	fullscreen = false
	hold_dir = 0
	_rotating = false
	view_control = false
	var o := _organs if is_instance_valid(_organs) else null
	mouth_open = 0.0
	_update_mouth(0.0)
	_reset_fx()
	if o:
		if o.has_method("clear_anus_insert"):
			o.call("clear_anus_insert")
		if o.has_method("clear_scope_state"):
			o.call("clear_scope_state")
		if site == "vagina":
			if o.has_method("clear_canal_dilate"):
				o.call("clear_canal_dilate")
			if o.has_method("set_scope_vag_on"):
				o.call("set_scope_vag_on", false)
			if o.has_method("clear_uterus_ball"):
				o.call("clear_uterus_ball")
			if o.get("vulva") and o.vulva.has_method("set_inserter"):
				o.vulva.call("set_inserter", null)
		if o.has_method("set_gut_route_suppressed"):
			o.call("set_gut_route_suppressed", false)
	if _rig:
		_rig.visible = false
	if _viewport:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if was_active:
		_release_player()
	path = null
	_canal_path = null
	_tube_paths = {}
	phase = ""
	_inserter = null
	_uball_on = false
	if is_instance_valid(_organs) and _organs.has_method(&"bind_sensation_scope"):
		_organs.bind_sensation_scope(null)
	_organs = null
	target = null   # t170u：取出关机后回到「对自己使用」
	site = ""
	depth = 0.0
	depth_goal = 0.0
	yaw = 0.0
	pitch = 0.0
	if _viewport:
		_viewport.size = VIEW_SIZE
	if was_active:
		mode_changed.emit(false)
		view_control_changed.emit(false)
	powered_changed.emit(false)


func _reset_fx() -> void:
	hold_time = 0.0
	gate_charge = 0.0
	gate_cur = -1
	gate_dir = 0
	bursting = false
	pop_t = 0.0
	shake_t = 0.0
	flash_text = ""
	flash_t = 0.0
	breakthroughs = 0
	bend_frac = 0.0
	_anus_exit_mix = 0.0


func toggle_view_control() -> void:
	if not active:
		return
	view_control = not view_control
	_rotating = false
	recentering = not view_control   # t147u：退出视角控制 → 慢慢回正
	view_control_changed.emit(view_control)


func set_view_control(on: bool) -> void:
	if active and on != view_control:
		toggle_view_control()


func path_length() -> float:
	if path == null:
		return 0.0
	return path.length() + _extra_len()


## t124u：路径终点之后还能走的量（阴道路径 = 宫腔自由段；输卵管路径 = 顶卵巢）。
func _extra_len() -> float:
	if site != "vagina" or path == null:
		return 0.0
	return CAV_MAX if path == _canal_path else OVARY_PUSH_MAX


## t124u：在宫腔自由段（过了宫颈内口）。
func in_cavity() -> bool:
	return site == "vagina" and path != null and path == _canal_path and depth > _canal_L + 1e-5


func cav_depth() -> float:
	return maxf(depth - _canal_L, 0.0) if in_cavity() else 0.0


## 立即前进 / 后退 dm 米（目标与当前一起动，测试 / 按键用）。
func advance(dm: float) -> void:
	if not active:
		return
	if dm > 0.0:
		_push_t = 0.25
	depth_goal = clampf(depth_goal + dm, 0.0, path_length())


## 滚轮：steps > 0 前进。
func wheel(steps: float) -> void:
	advance(steps * WHEEL_STEP)


## t144u：入口还没张开到 DILATE_GATE_F → 尖端停在入口前 DILATE_PRE_NEAR 等（口腔等到完全张开）。
## 不吞掉用户的推进：目标深度保留（最多领先停止点 10 cm），只把实际深度卡在停止点，张开后以 MOVE_SPEED 继续走。
func _entry_wait_stop() -> float:
	if path != null and site in ["mouth", "anus"] and mouth_open < 1.0:
		var lip_stop: float = path.entry_s - 0.015 if site == "mouth" else path.exit_s - 0.085
		if depth <= lip_stop and depth_goal > lip_stop:
			return lip_stop
	if path == null or not (site == "anus" or site == "vagina") or path != _entry_path():
		return INF
	var stop := float(path.entry_s) - DILATE_PRE_NEAR + 0.001
	if depth <= stop + 1e-5 and depth_goal > stop and _open_f < DILATE_GATE_F:
		return stop
	return INF


func _gate_entry_open() -> void:
	var stop := _entry_wait_stop()
	if stop < INF:
		depth_goal = minf(depth_goal, stop + 0.10)


func _entry_path():
	return _canal_path if site == "vagina" else path


## t144u：深度减速系数（入口 1.0 → 路线末端 DEPTH_SLOW_K，线性）。
func depth_speed_k() -> float:
	var L := path_length()
	if L <= 1e-6:
		return 1.0
	return lerpf(1.0, _scope_option("endoscope_depth_slow", DEPTH_SLOW_K), clampf(depth / L, 0.0, 1.0))


## t144u：按住前进 / 后退的速度（恒速，不随按住时间加速）。
func hold_speed() -> float:
	return (HOLD_SPEED_VAG if site == "vagina" else HOLD_SPEED) * depth_speed_k() * float(_scope_option("endoscope_speed", 1.))


## 手机按钮按住：1 = 前进，-1 = 后退，0 = 停。
func set_tool(id: String) -> bool:
	if id != "" and (not TOOLS.has(id) or not tool_enabled(id)):
		return false
	if id != tool_id:
		_cancel_forced_flow()
		_reset_drill()
		tool_trigger = false
		suction = false
		balloon_hold = 0
	tool_id = id
	if id != "" and not bool(TOOL_READY.get(id, false)):
		tool_flash = "开发中"
		tool_flash_t = 1.2
	return true


func cycle_tool(dir: int = 1) -> String:
	var i := TOOLS.find(tool_id)
	for step in TOOLS.size():
		i = posmod(i + dir, TOOLS.size())
		if tool_enabled(TOOLS[i]):
			set_tool(TOOLS[i])
			break
	return tool_id


func set_tool_trigger(on: bool) -> void:
	if on and (not active or extracting):
		return
	if tool_id == TOOL_BALLOON:
		tool_trigger = false
		if on:
			balloon_toggle()
		return
	var was := tool_trigger
	tool_trigger = on
	if on and not bool(TOOL_READY.get(tool_id, false)):
		tool_flash = "开发中"
		tool_flash_t = 1.2
		tool_trigger = false
		return
	if not on:
		_reset_drill()
	elif not was and tool_id == TOOL_SHOCK and active:
		fire_shock()
		_shock_cd = SHOCK_INTERVAL


func _cancel_forced_flow() -> void:
	if not force_max_flow:
		return
	if tool_id == TOOL_ENEMA:
		set_fluid_flow_rate(_scope_option("endoscope_fluid_flow", FLUID_FLOW_DEFAULT))
	else:
		set_gas_flow_rate(_scope_option("endoscope_gas_flow", GAS_FLOW_DEFAULT))


func set_suction(on: bool) -> void:
	suction = on and active and not extracting and suction_available()
	if suction:
		_cancel_forced_flow()


func flow_tool_selected() -> bool:
	return tool_id == TOOL_INFLATE or tool_id == TOOL_ENEMA


func suction_available() -> bool:
	return flow_tool_selected() and _scope_option("endoscope_suction", true)


func set_gas_flow_rate(v: float) -> void:
	if not is_nan(v):
		if tool_id == TOOL_INFLATE:
			force_max_flow = false
		_gas_flow_rate = clampf(v, FLOW_MIN, GAS_FLOW_MAX)


func get_gas_flow_rate() -> float:
	return _gas_flow_rate


func set_fluid_flow_rate(v: float) -> void:
	if not is_nan(v):
		if tool_id == TOOL_ENEMA:
			force_max_flow = false
		_fluid_flow_rate = clampf(v, FLOW_MIN, FLUID_FLOW_MAX)


func get_fluid_flow_rate() -> float:
	return _fluid_flow_rate


func reset_flow_rates() -> void:
	force_max_flow = false
	_gas_flow_rate = _scope_option("endoscope_gas_flow", GAS_FLOW_DEFAULT)
	_fluid_flow_rate = _scope_option("endoscope_fluid_flow", FLUID_FLOW_DEFAULT)
	flow_protection_enabled = true
	if flow_tool_selected():
		set_tool_trigger(false)
	suction = false


func _protected_flow_rate(level: int) -> float:
	var rate := _fluid_flow_rate if tool_id == TOOL_ENEMA else _gas_flow_rate
	if force_max_flow or not flow_protection_enabled:
		return rate
	if level >= 3:
		return 0.0
	return rate * DANGER_FLOW_FACTOR if level == 2 else rate


## UI 读数依次为 0–100 显示压力（-1 表示镜尖不在消化道内）、预警级别、保护后的流量。
func flow_feedback() -> Vector3:
	var sid := tip_segment_id()
	var gp = _gp()
	if sid < 0 or gp == null:
		return Vector3(-1.0, 0.0, 0.0)
	var level: int = gp.warning_level(sid)
	return Vector3(float(gp.segments.get_value(sid, "pressure")), level, _protected_flow_rate(level))


## 当前对象（自己 / 分身）的体内灌入量文本（内窥镜 UI 显示）。
func belly_text() -> String:
	if _organs != null and _organs.has_method("belly_contents_text"):
		return str(_organs.call("belly_contents_text"))
	return ""


func tool_ready() -> bool:
	return bool(TOOL_READY.get(tool_id, false))


func tip_segment_id() -> int:
	if path == null or _organs == null or not _organs.has_method("gut_segments"):
		return -1
	if depth < path.entry_s - 0.002 or (path.has_exit() and depth > path.exit_s + 0.002):
		return -1
	if site == "vagina":
		return -1
	var gs = _organs.call("gut_segments")
	if gs == null or not bool(gs.ok):
		return -1
	var ra: float = path.route_arc_at(depth)
	return int(gs.id_at_arc(ra))


func _gp():
	if _organs == null or not _organs.has_method("gut_physics"):
		return null
	var gp = _organs.call("gut_physics")
	return gp if gp != null and bool(gp.ok) else null


## 当前被「放大 / 缩小」控制的气球段：尖端所在段有球 → 它；否则最近选中 / 放置的球（还在的话）；再否则任意一个。
func balloon_target() -> int:
	var gp = _gp()
	if gp == null or gp.balloons.is_empty():
		return -1
	var tid := tip_segment_id()
	if tid >= 0 and gp.has_balloon(tid):
		balloon_sel = tid
		return tid
	if gp.has_balloon(balloon_sel):
		return balloon_sel
	balloon_sel = int(gp.balloons.keys()[gp.balloons.size() - 1])
	return balloon_sel


## 尖端所在段已有气球 → 取出，否则在该段放置（路线位置 = 尖端弧长，钳在段内）。
func balloon_toggle() -> bool:
	var gp = _gp()
	var sid := tip_segment_id()
	if gp == null or sid < 0:
		tool_flash = "不在消化道内"
		tool_flash_t = 1.2
		return false
	if gp.has_balloon(sid):
		gp.remove_balloon(sid)
		if balloon_sel == sid:
			balloon_sel = -1
		tool_flash = "已取出气球"
		tool_flash_t = 1.0
		return true
	var gs = _organs.call("gut_segments")
	var ra: float = path.route_arc_at(depth)
	ra = clampf(ra, float(gs.get_value(sid, "s0")), float(gs.get_value(sid, "s1")))
	if gp.place_balloon(sid, ra):
		balloon_sel = sid
		tool_flash = "已放置气球"
		tool_flash_t = 1.0
		return true
	tool_flash = "无法放置"
	tool_flash_t = 1.0
	return false


func set_balloon_hold(d: int) -> void:
	balloon_hold = clampi(d, -1, 1)


func _balloon_key_dir() -> int:
	var d := 0
	if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD) or Input.is_key_pressed(KEY_BRACKETRIGHT):
		d += 1
	if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT) or Input.is_key_pressed(KEY_BRACKETLEFT):
		d -= 1
	return d


func _tick_tool(delta: float) -> void:
	sensation_flow = 0
	sensation_laser_hit = false
	tool_flash_t = maxf(tool_flash_t - delta, 0.0)
	if tool_flash_t <= 0.0:
		tool_flash = ""
	if extracting:
		return
	if tool_id == TOOL_BALLOON and active and delta > 0.0:
		var bd := clampi(balloon_hold + _balloon_key_dir(), -1, 1)
		if bd != 0:
			var bt := balloon_target()
			var bgp = _gp()
			if bt >= 0 and bgp != null:
				bgp.adjust_balloon(bt, float(bd) * float(bgp.balloon_rate(bt)) * delta)
		return
	if suction and not suction_available():
		suction = false
	if suction and active and delta > 0.0:
		var ssid := tip_segment_id()
		var sgp = _gp()
		if ssid >= 0 and sgp != null:
			sgp.extract(ssid, float(sgp.SUCTION_RATE) * delta, "fluid" if tool_id == TOOL_ENEMA else "gas")
		return
	if not tool_trigger or not active or delta <= 0.0:
		return
	if not bool(TOOL_READY.get(tool_id, false)):
		return
	var sid := tip_segment_id()
	if sid < 0:
		return
	var gp = _gp()
	if gp == null:
		return
	match tool_id:
		TOOL_INFLATE, TOOL_ENEMA:
			var ml := _protected_flow_rate(gp.warning_level(sid)) * clampf(delta, 0.0, MAX_INJECTION_DELTA)
			if ml > 0.0:
				if tool_id == TOOL_INFLATE:
					sensation_flow = 1 if gp.inject_gas(sid, ml) > 0.0 else 0
				else:
					sensation_flow = -1 if gp.inject_fluid(sid, ml) > 0.0 else 0
		TOOL_SHOCK:
			_shock_cd -= delta
			if _shock_cd <= 0.0:
				fire_shock()
				_shock_cd = SHOCK_INTERVAL
		TOOL_DRILL:
			_tick_drill(delta)


# ------------------------------------------------------------------ t206u 电击 / 钻孔
func set_shock_voltage(v: float) -> void:
	shock_voltage = clampf(v, GutPhysics.SHOCK_V_MIN, GutPhysics.SHOCK_V_MAX)


# 16 段射线 + 起点 + 两次割线修正。投影只沿相连的蒙皮折线走，不搜索邻近肠袢。
const AIM_STEPS := 16
const AIM_MAX_SAMPLES := AIM_STEPS + 3
var aim_samples := 0
var _aim_i := 0
var _aim_s := 0.0
var _aim_offset := Vector3.ZERO
var _aim_radius := 0.0
var _aim_sid := -1
var _aim_scale := 1.0


# 每个射线采样点在局部折线上取最近截面，线段方向即局部切线。
# 从上一次投影出发，两边各最多两段，在第一个局部极小值停下。
func _aim_field(point: Vector3, gs) -> float:
	aim_samples += 1
	var pts := path.posed()
	var last := pts.size() - (3 if path.has_exit() else 2)
	var start := _aim_i
	var best := INF
	for side in 2:
		var i := start if side == 0 else start - 1
		for j in (3 if side == 0 else 2):
			if i < 1 or i > last:
				break
			var axis := pts[i + 1] - pts[i]
			var v := point - pts[i]
			var u := v.dot(axis) / maxf(axis.length_squared(), 1e-12)
			# 开口外沿端点切线延伸，弧长仍钳在体内。
			var off := v - axis * clampf(u, -INF if i == 1 else 0.0, INF if i == last else 1.0)
			var ds := off.length_squared()
			if ds > best:
				break
			best = ds
			_aim_i = i
			_aim_s = lerpf(path.S[i], path.S[i + 1], clampf(u, 0.0, 1.0))
			_aim_offset = off
			i += 1 if side == 0 else -1
	_aim_s = clampf(_aim_s, path.entry_s, path.exit_s if path.has_exit() else path.length())
	var sid := int(gs.id_at_arc(path.route_arc_at(_aim_s))) if gs != null else -1
	if sid != _aim_sid:
		_aim_sid = sid
		var ck := float(_organs.call("gut_swell_clamp_ratio", sid)) if _organs.has_method("gut_swell_clamp_ratio") else 1.0
		_aim_scale = 1.0 + LUMEN_EXPAND * clampf(float(gs.get_value(sid, "pressure")) * 0.01, 0.0, 1.0) * ck
	_aim_radius = path.lumen_radius_at(_aim_s) * _aim_scale
	return sqrt(best) - _aim_radius


## pos 为世界命中点，radial 是局部腔中心指向壁的世界单位向量，s 是路线弧长。
## 非肠道始终 sid=-1；生殖道可测距但不启用肠道器械。
func wall_aim() -> Dictionary:
	aim_samples = 0
	var out := {"sid": -1, "s": -1.0, "pos": Vector3.ZERO, "radial": Vector3.UP, "dist": 0.0}
	if not active or path == null or path.route == null:
		return out
	var origin := _cam.global_position if _cam != null else tip_world()
	var d := view_dir()
	if in_cavity():
		out.dist = clampf(wall_distance() - cav_depth() - LENS_OFFSET, 0.003, AIM_RANGE)
		out.pos = origin + d * out.dist
		out.radial = d
		return out
	if path.is_outside(depth) and not (site == "vagina" and depth > path.length()):
		return out
	if site != "vagina" and tip_segment_id() < 0:
		return out
	var gs = _organs.call("gut_segments") if site != "vagina" else null
	if path.posed().size() != path.S.size() or path.route.R.is_empty():
		return _straight_aim() if gs != null else out
	_aim_i = clampi(path._seg_index(camera_s()), 1, path.S.size() - (3 if path.has_exit() else 2))
	_aim_sid = -1
	_aim_scale = 1.0
	var f := _aim_field(origin, gs)
	if _aim_radius <= 0.0:
		return _straight_aim() if gs != null else out
	var dist := 0.0
	if f >= 0.0:
		out.pos = origin - _aim_offset.normalized() * f
	else:
		for k in AIM_STEPS:
			var lo := dist
			var fl := f
			var step := (AIM_RANGE - lo) / (AIM_STEPS - k)
			# 窄管入口、贴壁时加密前半程，剩余步数均分余下射程。
			if k < AIM_STEPS / 2:
				step = minf(step, maxf(-fl * 0.8, 0.001))
			dist = AIM_RANGE if k == AIM_STEPS - 1 else lo + step
			f = _aim_field(origin + d * dist, gs)
			if path == _canal_path and _aim_s >= path.length():
				# 射线穿过内口，沿宫腔视线测距，避免把末段圆管无限延长。
				var base := cavity_base_world()
				out.dist = clampf((base - origin).dot(d) + _wall_dist(base, d), 0.003, AIM_RANGE)
				out.pos = origin + d * out.dist
				out.radial = d
				return out
			if f < 0.0:
				continue
			var hi := dist
			var fh := f
			for j in 2:
				dist = lerpf(lo, hi, -fl / (fh - fl))
				f = _aim_field(origin + d * dist, gs)
				if absf(f) < 0.00001:
					break
				if f > 0.0:
					hi = dist
					fh = f
				else:
					lo = dist
					fl = f
			break
		out.pos = origin + d * dist
	out.dist = clampf(dist, 0.003, AIM_RANGE)
	out.radial = _aim_offset.normalized() if _aim_offset.length_squared() > 1e-12 else _view_basis().y
	if gs != null:
		out.sid = _aim_sid
		out.s = path.route_arc_at(_aim_s)
	return out


# 缺少可用截面半径时沿用旧圆管估计。
func _straight_aim() -> Dictionary:
	var out := {"sid": -1, "s": -1.0, "pos": Vector3.ZERO, "radial": Vector3.UP, "dist": 0.0}
	if not active or path == null or tip_segment_id() < 0:
		return out
	var gs = _organs.call("gut_segments")
	var d := view_dir()
	var t := tip_tangent()
	var c := clampf(d.dot(t), -1.0, 1.0)
	var sn := sqrt(maxf(1.0 - c * c, 0.0))
	var R := LUMEN_R0
	var ra0: float = path.route_arc_at(depth)
	var rr = _organs.call("gut_route") if _organs.has_method("gut_route") else null
	if rr != null and ra0 >= 0.0:
		var sm: Dictionary = rr.sample(ra0, false)
		R = maxf(float(sm.get("radius", LUMEN_R0)), 0.004)
	R *= _pressure_swell_k()
	var dist := AIM_RANGE if sn * AIM_RANGE <= R else R / maxf(sn, 1e-4)
	dist = clampf(dist, 0.003, AIM_RANGE)
	var origin := _cam.global_position if _cam != null else tip_world()
	var lo: float = path.entry_s
	var hi: float = path.exit_s if path.has_exit() else path_length()
	var ps := clampf(depth + dist * c, lo, hi)
	var ra: float = path.route_arc_at(ps)
	if ra < 0.0:
		ra = ra0
	var radial := d - t * c
	if radial.length() < 1e-3:
		radial = _view_basis().y
	out["sid"] = int(gs.id_at_arc(ra))
	out["s"] = ra
	out["pos"] = origin + d * dist
	out["radial"] = radial.normalized()
	out["dist"] = dist
	return out


## 放一次电：指向的肠段为中心，范围 / 伤害 / 痉挛按电压与该段液体量（GutPhysics.apply_shock）。
func fire_shock() -> Dictionary:
	var gp = _gp()
	var aim := wall_aim()
	if gp == null or int(aim["sid"]) < 0:
		tool_flash = "不在消化道内"
		tool_flash_t = 1.0
		return {}
	last_shock_result = gp.apply_shock(int(aim["sid"]), float(aim["s"]), shock_voltage)
	zap = 1.0
	shake_t = SHAKE_TIME * clampf(0.4 + shock_voltage / 300.0, 0.4, 1.0)
	tool_flash = "电击 %d V" % int(round(shock_voltage))
	tool_flash_t = 0.6
	return last_shock_result


func _reset_drill() -> void:
	drill_t = 0.0
	drill_sid = -1
	drill_done = false


func drill_progress() -> float:
	return clampf(drill_t / GutPhysics.DRILL_TIME, 0.0, 1.0)


## 按住钻孔：同一肠段连续累计；换段 / 松开清零。钻透前每秒 DRILL_DPS 伤害（hp 不低于穿孔阈值），满 3 秒 drill_through 穿孔。
func _tick_drill(delta: float) -> void:
	var gp = _gp()
	var aim := wall_aim()
	var sid := int(aim["sid"])
	if gp == null or sid < 0:
		return
	sensation_laser_hit = true
	if sid != drill_sid:
		drill_sid = sid
		drill_t = 0.0
		drill_done = false
	var gs = _organs.call("gut_segments")
	if bool(gs.get_value(sid, "perforated")) or bool(gs.get_value(sid, "ruptured")):
		if not drill_done:
			tool_flash = "该段已穿孔"
			tool_flash_t = 1.0
		drill_done = true
		drill_t = GutPhysics.DRILL_TIME
		return
	drill_t += delta
	if drill_t + 1e-6 >= GutPhysics.DRILL_TIME:
		drill_t = GutPhysics.DRILL_TIME
		var ang := 0.0
		if _organs.has_method("gut_wall_angle"):
			ang = float(_organs.call("gut_wall_angle", float(aim["s"]), aim["radial"]))
		gp.drill_through(sid, float(aim["s"]), ang)
		drill_done = true
		shake_t = SHAKE_TIME
		tool_flash = "已钻透"
		tool_flash_t = 1.2
	else:
		gp.drill_damage(sid, delta)


func laser_on() -> bool:
	return active and tool_trigger and tool_id == TOOL_DRILL and not suction


func _build_tool_fx() -> void:
	## 三个固定网格节点挂在探头相机下（PROBE_FX_LAYER，主相机看不到），默认隐藏；之后只改 uniform / 变换。
	var specs := [["ShockZap", 0.0], ["DrillLaser", 1.0], ["DrillHotSpot", 2.0]]
	for sp in specs:
		var mi := MeshInstance3D.new()
		mi.name = str(sp[0])
		if float(sp[1]) == 0.0:
			var q := QuadMesh.new()
			q.size = Vector2(0.0140, 0.0105)
			mi.mesh = q
			mi.position = Vector3(0.0, 0.0, -0.004)
		elif float(sp[1]) == 1.0:
			var cy := CylinderMesh.new()
			cy.top_radius = 1.0
			cy.bottom_radius = 1.0
			cy.height = 1.0
			cy.radial_segments = 6
			cy.rings = 1
			cy.cap_top = false
			cy.cap_bottom = false
			mi.mesh = cy
		else:
			var q2 := QuadMesh.new()
			q2.size = Vector2(1.0, 1.0)
			mi.mesh = q2
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 16384.0
		mi.ignore_occlusion_culling = true
		mi.layers = PROBE_FX_LAYER
		mi.visible = false
		var mat := ShaderMaterial.new()
		mat.shader = ToolFxShader
		mat.render_priority = 70
		mat.set_shader_parameter("mode", float(sp[1]))
		mi.material_override = mat
		_cam.add_child(mi)
		match int(sp[1]):
			0:
				_zap_mi = mi
				_zap_mat = mat
			1:
				_laser_mi = mi
				_laser_mat = mat
			_:
				_hot_mi = mi
				_hot_mat = mat


func _update_tool_fx(delta: float) -> void:
	if _zap_mi == null:
		return
	if delta > 0.0:
		zap = move_toward(zap, 0.0, ZAP_FALL * delta)
	var ph := fmod(float(Time.get_ticks_msec()) * 0.001, 600.0)
	_zap_mi.visible = active and zap > 0.003
	if _zap_mi.visible:
		_zap_mat.set_shader_parameter("intensity", zap)
		_zap_mat.set_shader_parameter("time_phase", ph)
	var lon := laser_on()
	var aim := wall_aim() if lon else {}
	lon = lon and int(aim.get("sid", -1)) >= 0
	_laser_mi.visible = lon
	_hot_mi.visible = lon
	if lon:
		var inv := _cam.global_transform.affine_inverse()
		var hit: Vector3 = inv * (aim["pos"] as Vector3)
		var dv := hit - LASER_FROM
		var L := maxf(dv.length(), 1e-4)
		var y := dv / L
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		var z := x.cross(y).normalized()
		var rb := 0.00035
		_laser_mi.transform = Transform3D(Basis(x * rb, y * L, z * rb), LASER_FROM + dv * 0.5)
		var pk := drill_progress()
		var hs := 0.0035 + 0.0045 * pk
		_hot_mi.transform = Transform3D(Basis().scaled(Vector3(hs, hs, hs)), hit)
		var li := 0.75 + 0.25 * sin(ph * 37.0)
		_laser_mat.set_shader_parameter("intensity", li)
		_laser_mat.set_shader_parameter("time_phase", ph)
		_hot_mat.set_shader_parameter("intensity", clampf(0.55 + 0.45 * pk, 0.0, 1.0))
		_hot_mat.set_shader_parameter("time_phase", ph)
	# 放电时探头灯闪亮偏蓝（不新增灯光）
	var lt := probe_light()
	if lt != null:
		if zap > 0.003:
			lt.light_energy = SPOT_ENERGY * (1.0 + 2.5 * zap * (0.6 + 0.4 * sin(ph * 90.0)))
			lt.light_color = Color(1.0, 0.97, 0.92).lerp(Color(0.6, 0.8, 1.0), zap)
			_lamp_boosted = true
		elif _lamp_boosted:
			lt.light_energy = SPOT_ENERGY
			lt.light_color = Color(1.0, 0.97, 0.92)
			_lamp_boosted = false


func _reset_tool_fx() -> void:
	zap = 0.0
	_shock_cd = 0.0
	_reset_drill()
	for mi in [_zap_mi, _laser_mi, _hot_mi]:
		if mi != null:
			(mi as MeshInstance3D).visible = false
	var lt := probe_light()
	if lt != null and _lamp_boosted:
		lt.light_energy = SPOT_ENERGY
		lt.light_color = Color(1.0, 0.97, 0.92)
	_lamp_boosted = false


## 测试 / 调试：电击 / 钻孔特效节点状态。
func tool_fx_state() -> Dictionary:
	return {
		"zap": zap, "zap_visible": _zap_mi != null and _zap_mi.visible,
		"laser_visible": _laser_mi != null and _laser_mi.visible,
		"hot_visible": _hot_mi != null and _hot_mi.visible,
		"zap_node": _zap_mi, "laser_node": _laser_mi, "hot_node": _hot_mi,
		"drill_t": drill_t, "drill_sid": drill_sid, "drill_done": drill_done,
	}


func hold(dir: int) -> void:
	hold_dir = clampi(dir, -1, 1)


## 直接设深度（测试用，跳过平滑）。
func set_depth_now(d: float) -> void:
	if not active:
		return
	depth = clampf(d, 0.0, path_length())
	depth_goal = depth
	_open_snap = true   # t144u：瞬移时入口开口直接跳到目标
	# 瞬移：关口状态清零
	gate_charge = 0.0
	gate_cur = -1
	gate_dir = 0
	bursting = false
	_update(0.0)


func current_segment() -> String:
	return path.segment_at(depth) if path else ""


## 尖端在入口里多深（米，<0 = 还在体外）。
func depth_in_body() -> float:
	return depth - path.entry_s if path else -1.0


## 探头画面上叠加的位置文字：与路线标签 / 肠段矩阵同一套命名（GutSegments：「乙状结肠2」「空肠1」…）。
## 体外 = 「体外」；大肠起点（回盲瓣口）3 cm 内 = 「盲肠」（路线里盲肠没有单独的段名）。
const CECUM_ARC := 0.03


func location_text() -> String:
	if path == null:
		return ""
	if depth < path.entry_s - 0.002 or (path.has_exit() and depth > path.exit_s + 0.002):
		return "体外"
	if site == "vagina":
		if in_cavity():
			return "子宫腔"
		if depth > path.length() + 1e-5:
			return "卵巢"
		var sg: String = path.segment_at(depth)
		match sg:
			"vagina":
				return "阴道"
			"cervix":
				return "宫颈"
			"cavity":
				return "子宫腔"
		if sg.begins_with("tube_"):
			var lr := "左输卵管" if sg.begins_with("tube_l") else "右输卵管"
			if sg.ends_with("ovary"):
				return "卵巢"
			if sg.ends_with("ampulla"):
				return lr + " 壶腹部"
			if sg.ends_with("fimbria"):
				return lr + " 伞部"
			return lr + " 峡部"
		return sg
	var ra: float = path.route_arc_at(depth)
	var route = path.route
	var seg0: String = path.segment_at(depth)
	var kind0: String = path.kind_at(depth)
	# 上消化道 / 十二指肠：用户要的统一叫法
	if seg0 == "oral_cavity":
		return "口腔"
	if seg0 == "pharynx":
		return "咽喉"
	if seg0.begins_with("esophagus"):
		return "食管"
	if kind0 == "stomach" or seg0 == "pylorus" or seg0 == "cardia":
		return "胃"
	if seg0.begins_with("duodenum"):
		return "十二指肠"
	if seg0 == "ileocecal":
		return "回盲部"
	if kind0 == "colon":
		var c0 := INF
		for i in route.K.size():
			if route.K[i] == "colon":
				c0 = float(route.S[i])
				break
		if ra - c0 < CECUM_ARC:
			return "盲肠"
	var gs = _organs.call("gut_segments") if _organs and _organs.has_method("gut_segments") else null
	if gs != null and bool(gs.ok):
		var rec: Dictionary = gs.record(int(gs.id_at_arc(ra)))
		if not rec.is_empty():
			return str(rec["name"])
	var seg: String = path.segment_at(depth)
	return str(route.SEG_LABEL.get(seg, seg))


## 尖端（弯曲后）世界坐标。
func tip_world() -> Vector3:
	if path == null:
		return Vector3.ZERO
	return _tip_pos if active else path.position_at(depth)


## 不弯时（沿路径）的尖端。
func tip_world_straight() -> Vector3:
	return path.position_at(depth) if path else Vector3.ZERO


## t158u：探头相机的路线弧长：尖端后面 CAM_BACK；尖端还没越过的关口（任何还没突破的关口，含慢慢接近时）再钳到关口前 CAM_GATE_CLEAR，
## 相机永远不会在关口打开之前越到关口另一侧（视野 100° + near 2 mm，贴着关口时会提前看到 / 穿进关口后面）。
func camera_s() -> float:
	if path == null:
		return depth
	var s := maxf(depth - CAM_BACK, 0.0)
	# 尖端还没越过关口 + 突破后冲过 GATE_LURCH 的这一段：相机上限 = 关口前 CAM_GATE_CLEAR，之后随尖端连续放开（斜率 1.4 刚好在 LURCH 末端追上 depth − CAM_BACK）
	var k := 1.0 + (CAM_GATE_CLEAR - CAM_BACK) / GATE_LURCH
	for g in path.gates:
		var g_s := float(g["s"])
		if depth < g_s + GATE_LURCH:
			s = minf(s, g_s - CAM_GATE_CLEAR + k * maxf(depth - g_s, 0.0))
	return maxf(s, 0.0)


## 当前顶着的关口名（没有 = ""）。
func gate_label() -> String:
	if path == null or gate_cur < 0 or gate_cur >= path.gates.size():
		return ""
	return str(path.gates[gate_cur]["label"])


func flash_alpha() -> float:
	return clampf(flash_t / 0.4, 0.0, 1.0) if flash_t > 0.0 else 0.0


func gate_s_list() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if path:
		for g in path.gates:
			out.append(float(g["s"]))
	return out


func tip_tangent() -> Vector3:
	return path.tangent_at(minf(depth, path.length())) if path else Vector3.FORWARD


## 探头朝向（世界单位向量）：切线按 yaw / pitch 转过。
func view_dir() -> Vector3:
	return -_view_basis().z


func probe_camera() -> Camera3D:
	return _cam


func probe_viewport() -> SubViewport:
	return _viewport


func probe_texture() -> Texture2D:
	return _viewport.get_texture() if _viewport else null


# ------------------------------------------------------------------ 探头转向（view_control 时拖动）
func begin_rotate(_screen: Vector2) -> bool:
	if not active or not view_control:
		return false
	_rotating = true
	recentering = false
	return true


func rotate_by_pixels(rel: Vector2) -> void:
	if not active:
		return
	var ym := CAV_YAW_MAX if in_cavity() else YAW_MAX
	var pm := CAV_PITCH_MAX if in_cavity() else PITCH_MAX
	yaw = clampf(yaw - rel.x * DRAG_RAD_PER_PX, -ym, ym)
	pitch = clampf(pitch - rel.y * DRAG_RAD_PER_PX, -pm, pm)


func end_rotate() -> void:
	if _rotating and fullscreen:
		recentering = true           # t150u：全屏里停手 RECENTER_DELAY 秒后回正
	_rotating = false
	_since_rotate = 0.0


func is_rotating() -> bool:
	return _rotating


func reset_view_dir() -> void:
	yaw = 0.0
	pitch = 0.0


# ------------------------------------------------------------------ 每帧
func _exit_tree() -> void:
	if active or held:
		ProbeFisheye.reset_optics()


func _process(delta: float) -> void:
	var perf_start := Time.get_ticks_usec() if PerfMetrics.enabled else -1
	if not active and not held:
		if perf_start >= 0:
			PerfMetrics.finish_timing("endoscope", perf_start)
		return
	if not _session_ok():
		_shutdown()
		if perf_start >= 0:
			PerfMetrics.finish_timing("endoscope", perf_start)
		return
	# 同帧输入 / HUD 可能先于 Player(-10) 和 OrganRig(0) 采样；入口、管线、探头和相机统一重取。
	path.invalidate_pose()
	_update(delta)
	_update_feed()
	if PerfMetrics.enabled:
		PerfMetrics.sample_viewport("endoscope_mode", _viewport)
	if perf_start >= 0:
		PerfMetrics.finish_timing("endoscope", perf_start)


func _session_ok() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return false
	var sb := subject()
	if target != null and sb == player:
		return false   # t170u：分身被删除
	if sb != player and sb.has_method("is_dead") and bool(sb.call("is_dead")):
		return false
	var o := organs()
	if o == null or o != _organs or path == null:
		return false
	if site == "vagina":
		# 脱垂 / 子宫摘除 / 路线重建 → 退出
		return SitesScript.block_reason("vagina", o) == "" and o.call("repro_route") == path.route
	# 小肠布局切换（OrganRig.set_si_mode）会换掉路线对象 → 路径失效，退出
	return not o.has_method("gut_route") or o.call("gut_route") == path.route


func _update_optics(cs: float, offset: Vector3, forward: Vector3, delta: float) -> void:
	if in_cavity():
		# 宫腔自由段沿视线推进，壁距从内口起算。
		ProbeFisheye.update_optics(wall_distance() - cav_depth() - LENS_OFFSET, delta)
		return
	var radius: float = path.lumen_radius_at(cs)
	if radius <= 0.0:
		ProbeFisheye.update_optics(AIM_RANGE, delta)
		return
	# 光学适应保留圆管近似。默认朝向取尖端切线，避免退镜或关口限位在弯道产生假夹角。
	var axis := tip_tangent()
	var sine := forward.cross(axis).length()
	var distance := clampf(radius / maxf(sine, 0.0001), 0.003, AIM_RANGE)
	var lateral := offset.slide(axis).length() / radius
	ProbeFisheye.update_optics(distance, delta, lateral)


func _update(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var L := path_length()
	if hold_dir > 0:
		_push_t = 0.25
	if extracting:
		hold_dir = 0
		depth_goal = 0.0
	if hold_dir != 0 and delta > 0.0:
		hold_time += delta
		var spd := hold_speed()
		depth_goal = clampf(depth_goal + float(hold_dir) * spd * delta, 0.0, L)
	elif hold_dir == 0:
		hold_time = 0.0
	if delta > 0.0:
		if not extracting:
			_update_gates(delta)
		if site == "vagina":
			_update_vagina_phase(delta)
		_gate_entry_open()
		var wait_stop := INF if extracting else _entry_wait_stop()
		depth = move_toward(depth, depth_goal, (EXTRACT_SPEED if extracting else (BURST_SPEED if bursting else MOVE_SPEED * depth_speed_k())) * delta)
		depth = minf(depth, wait_stop)
		_recenter(delta)
		# t124u：按住时目标会越过 burst_target —— 越过（按突破方向）也算结束，否则 bursting 一直挂着、后面的关口被跳过
		if bursting and (absf(depth - burst_target) < 1e-4 or (depth - burst_target) * float(_burst_dir) > 0.0):
			bursting = false
		pop_t = maxf(pop_t - delta, 0.0)
		shake_t = maxf(shake_t - delta, 0.0)
		flash_t = maxf(flash_t - delta, 0.0)
	_push_t = maxf(_push_t - delta, 0.0)
	L = path_length()
	depth = clampf(depth, 0.0, L)
	_compute_bend()
	var tip := _tip_pos
	var basis := _view_basis()
	_tip.global_transform = Transform3D(basis, tip)
	var cam_p := tip - basis.z * LENS_OFFSET
	var cs := camera_s()
	var center := path.position_at(cs)
	if absf(cs - depth) > 1e-6:
		cam_p += center - path.position_at(depth)
	# 取抖动前的镜头偏移，沿用相机被关口钳制后的弧长。留置时显示器仍在播放。
	if delta > 0.0 and ProbeFisheye.optics_enabled():
		_update_optics(cs, cam_p - center, -basis.z, delta)
	var cam_b := basis
	if shake_t > 0.0:
		var k := shake_t / SHAKE_TIME
		var ph := float(Time.get_ticks_msec()) * 0.09
		cam_p += (basis.x * sin(ph * 1.7) + basis.y * cos(ph * 2.3)) * SHAKE_AMP * k
		cam_b = (basis * Basis(Vector3(sin(ph), cos(ph * 1.3), 0.0).normalized(), 0.035 * k)).orthonormalized()
	_cam.global_transform = Transform3D(cam_b, cam_p)
	_tick_tool(delta)
	_update_spray(delta)
	_update_tool_fx(delta)
	_update_content_overlay()
	_update_tube()
	_push_deform(tip)
	_update_mouth(delta)
	if active and _owns_camera and player and player.has_method("set_orbit_anchor_world") and _organs:
		var frame: Transform3D = _organs.get("_frame")
		player.call("set_orbit_anchor_world", frame * _abdomen_anchor_local)
	last_step_usec = int(Time.get_ticks_usec() - t0)
	# t144u：取出时等入口（肛门 / 阴道口）按 DILATE_CLOSE_TIME 慢慢合上再关机（关机会直接清掉撑开）
	if extracting and depth <= 1e-4 and (_open_f <= 0.02 or not (site == "anus" or site == "vagina")):
		_shutdown()


# ------------------------------------------------------------------ 关口：阻力 / 蓄力 / 突破
## 顶着关口时，目标深度被压回「关口前 GATE_STOP + 蓄力蹭进的量」，多推的量按 GATE_PUSH（往回退 × GATE_BACK_K）折成蓄力；
## 蓄满 → 突破：冲过关口 GATE_LURCH，关口扩张（挤压球放大）、画面抖动、「突破 幽门」字样、手机震动。
func _update_gates(delta: float) -> void:
	if bursting or path == null or path.gates.is_empty():
		if not bursting:
			gate_charge = maxf(gate_charge - GATE_DECAY * 4.0 * delta, 0.0)
		return
	var dir := 0
	if depth_goal > depth + 1e-6:
		dir = 1
	elif depth_goal < depth - 1e-6:
		dir = -1
	var gi := -1
	if dir != 0:
		gi = _blocking_gate(dir)
	if gi < 0:
		if dir == 0 and gate_cur >= 0 and gate_dir != 0 and gate_charge > 0.0:
			# 还顶在同一关口、这帧没推：蓄力衰减，尖端慢慢退回停止点
			var stop0 := float(path.gates[gate_cur]["s"]) - float(gate_dir) * GATE_STOP
			gate_charge = maxf(gate_charge - GATE_DECAY * delta, 0.0)
			depth_goal = stop0 + float(gate_dir) * GATE_CREEP * gate_charge
		else:
			gate_charge = maxf(gate_charge - GATE_DECAY * 4.0 * delta, 0.0)
		if gate_charge <= 0.0:
			gate_cur = -1
			gate_dir = 0
		return
	if gi != gate_cur or dir != gate_dir:
		gate_charge = 0.0
	gate_cur = gi
	gate_dir = dir
	var g_s := float(path.gates[gi]["s"])
	var stop := g_s - float(dir) * GATE_STOP
	var held := stop + float(dir) * GATE_CREEP * gate_charge
	var excess := maxf(0.0, float(dir) * (depth_goal - held))
	var need := GATE_PUSH * (1.0 if dir > 0 else GATE_BACK_K)
	if hold_dir != 0:
		# t144u：按住速度变慢后，蓄力需要的「推的量」按同比例缩小——按住约 1.5 秒突破，和速度无关
		need *= clampf(hold_speed() / GATE_HOLD_REF, 0.05, 1.0)
	if excess > 0.0:
		gate_charge += excess / need
	else:
		gate_charge = maxf(gate_charge - GATE_DECAY * delta, 0.0)
	if gate_charge >= 1.0:
		_breakthrough(gi, dir)
		return
	depth_goal = stop + float(dir) * GATE_CREEP * gate_charge


## dir 方向上、从当前深度到目标之间第一个挡路的关口（下标），没有 = -1。
func _blocking_gate(dir: int) -> int:
	var best := -1
	var best_s := 0.0
	for i in path.gates.size():
		var g_s := float(path.gates[i]["s"])
		if dir > 0:
			if depth < g_s and depth_goal > g_s - GATE_STOP and (best < 0 or g_s < best_s):
				best = i
				best_s = g_s
		else:
			if depth > g_s and depth_goal < g_s + GATE_STOP and (best < 0 or g_s > best_s):
				best = i
				best_s = g_s
	return best


func _breakthrough(gi: int, dir: int) -> void:
	var g_s := float(path.gates[gi]["s"])
	var label := str(path.gates[gi]["label"])
	burst_target = clampf(g_s + float(dir) * GATE_LURCH, 0.0, path_length())
	if dir > 0:
		depth_goal = maxf(depth_goal, burst_target)
	else:
		depth_goal = minf(depth_goal, burst_target)
	burst_target = depth_goal if absf(depth_goal - g_s) < GATE_LURCH * 3.0 else burst_target
	bursting = true
	_burst_dir = dir
	gate_charge = 0.0
	gate_cur = -1
	gate_dir = 0
	pop_t = POP_TIME
	shake_t = SHAKE_TIME
	flash_text = "突破 " + label
	flash_t = FLASH_TIME
	breakthroughs += 1
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(60)
	gate_breakthrough.emit(label)


# ------------------------------------------------------------------ 弯曲部（t123u）
## 视线 = 尖端切线转 yaw / pitch（_view_basis）；插入管最后 BEND_LEN 按等曲率圆弧弯到这个方向：
## 起点 B = path(depth - Lb)、起始切线 T_b；末端切线 = 同一个转动作用在 T_b 上。偏移 delta(u) = 圆弧 - 直线，叠加到路径上。
func _compute_bend() -> void:
	# t124u：阴道插入过了路径终点 —— 宫腔自由段（尖端 = 内口 + 视线 × 深度）/ 输卵管末端顶卵巢（沿末端切线）
	if site == "vagina" and depth > path.length() + 1e-6:
		var lp := path.length()
		var b0 := path.position_at(lp)
		_bend_delta = []
		_bend_base_s = depth
		bend_frac = 0.0
		if path == _canal_path:
			_tip_pos = b0 + view_dir() * (depth - lp)
		else:
			_tip_pos = b0 + path.tangent_at(lp) * (depth - lp)
		return
	var straight := path.position_at(depth)
	_bend_delta = []
	_bend_base_s = depth
	bend_frac = 0.0
	# 镜头仍可转向，弯曲段不能把管子拉离狭窄入口。
	var lb := minf(BEND_LEN, depth)
	if site in ["mouth", "anus"]:
		var oral_s: float = depth - path.entry_s if site == "mouth" else path.exit_s - depth
		var anal_s: float = depth - path.entry_s if site == "anus" else path.exit_s - depth
		lb = minf(lb, minf(oral_s - 0.085, anal_s - 0.04))
	if (yaw == 0.0 and pitch == 0.0) or lb < 0.005:
		_tip_pos = straight
		return
	var t_tip := tip_tangent()
	var d_view := view_dir()
	var th := t_tip.angle_to(d_view)
	if th < 1e-3:
		_tip_pos = straight
		return
	bend_frac = clampf(th / YAW_MAX, 0.0, 1.0)
	# t132u：弯曲部不能弯出管腔 —— 等曲率圆弧尖端横向偏移 = lb (1 - cos θ) / θ，限制到 max(管腔半径, SHAFT_CLEAR) × BEND_OFF_K
	# （原来 8.5 cm 弯 70° 横移 4.6 cm，探头 / 摄像机直接到了肠外 → 转视角穿模）。视线照样转满，弯曲段变短。
	var lat_k := (1.0 - cos(th)) / th
	if lat_k > 1e-6:
		var max_off := maxf(path.lumen_radius_at(depth), SHAFT_CLEAR) * BEND_OFF_K
		if site == "vagina" and path.segment_at(depth) in ["vagina", "cervix"]:
			max_off = BEND_OFF_VAG
		lb = clampf(max_off / lat_k, 0.003, lb)
	var axis := t_tip.cross(d_view).normalized()
	var t_b := path.tangent_at(depth - lb)
	var d_b := t_b.rotated(axis, th) if axis.length_squared() > 0.5 else t_b
	var nrm := d_b - t_b * d_b.dot(t_b)
	if nrm.length_squared() < 1e-10:
		_tip_pos = straight
		return
	nrm = nrm.normalized()
	_bend_base_s = depth - lb
	var n := 12
	for k in n + 1:
		var u := float(k) / float(n)
		var a := th * u
		var arc := t_b * (lb * sin(a) / th) + nrm * (lb * (1.0 - cos(a)) / th)
		_bend_delta.append(arc - t_b * (lb * u))
	_tip_pos = straight + (_bend_delta[n] as Vector3)


## s 处的弯曲偏移（弯曲部以外 = 0）。
func _bend_at(s: float) -> Vector3:
	if _bend_delta.is_empty() or s <= _bend_base_s:
		return Vector3.ZERO
	var u := clampf((s - _bend_base_s) / maxf(depth - _bend_base_s, 1e-6), 0.0, 1.0) * float(_bend_delta.size() - 1)
	var i := mini(int(floor(u)), _bend_delta.size() - 2)
	return (_bend_delta[i] as Vector3).lerp(_bend_delta[i + 1], u - float(i))


## 弯曲后的管中心线位置。
func tube_position_at(s: float) -> Vector3:
	if site == "vagina" and s > path.length() + 1e-6 and depth > path.length() + 1e-6:
		var lp := path.length()
		var b0 := path.position_at(lp)
		var u := clampf((s - lp) / maxf(depth - lp, 1e-6), 0.0, 1.0)
		if path == _canal_path:
			# 内口 → 尖端：二次贝塞尔（起点沿宫颈轴，终点朝视线）
			var c := b0 + path.tangent_at(lp) * (depth - lp) * 0.5
			var w := 1.0 - u
			return b0 * (w * w) + c * (2.0 * w * u) + _tip_pos * (u * u)
		return b0.lerp(_tip_pos, u)
	return path.position_at(s) + _bend_at(s)


## 探头基：-Z = 视线（切线转 yaw / pitch），+Y 尽量朝身体前方（腹侧）。
func _view_basis() -> Basis:
	var t := tip_tangent()
	var ref := Vector3.UP
	if _organs and _organs.get("_frame") != null:
		var fr: Transform3D = _organs.get("_frame")
		ref = fr.basis.z.normalized()
		if absf(ref.dot(t)) > 0.92:
			ref = fr.basis.y.normalized()
	if absf(ref.dot(t)) > 0.98:
		ref = Vector3.RIGHT
	var b := Basis.looking_at(t, ref)
	if yaw != 0.0 or pitch != 0.0:
		b = b * Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	# t124u：宫腔里对准输卵管口推时，视线被吸过去（align_k）
	if align_k > 0.0 and align_side != "" and site == "vagina" and path == _canal_path:
		var d0 := -b.z
		var d_o := (_ostium_world(align_side) - _canal_path.position_at(_canal_L)).normalized()
		var d := d0.slerp(d_o, smoothstep(0.0, 1.0, align_k))
		var up := b.y if absf(b.y.dot(d)) < 0.98 else b.x
		b = Basis.looking_at(d, up)
	return b.orthonormalized()


## 把 yaw / pitch 反解成看向世界方向 dir（宫腔范围内夹住）。
func aim_at(dir: Vector3) -> void:
	if not active or dir.length_squared() < 1e-10:
		return
	var a := align_k
	align_k = 0.0
	var keep_y := yaw
	var keep_p := pitch
	yaw = 0.0
	pitch = 0.0
	var b0 := _view_basis()
	yaw = keep_y
	pitch = keep_p
	align_k = a
	var loc := b0.inverse() * dir.normalized()
	var ym := CAV_YAW_MAX if site == "vagina" else YAW_MAX
	var pm := CAV_PITCH_MAX if site == "vagina" else PITCH_MAX
	pitch = clampf(asin(clampf(loc.y, -1.0, 1.0)), -pm, pm)
	yaw = clampf(atan2(-loc.x, -loc.z), -ym, ym)


## 不含输卵管吸附的视线（判定对准用）。
func _raw_view_dir() -> Vector3:
	var keep := align_k
	align_k = 0.0
	var d := view_dir()
	align_k = keep
	return d


# ------------------------------------------------------------------ t124u 阴道：宫腔自由段 / 输卵管
func _ostium_world(side: String) -> Vector3:
	var rr = path.route if path else null
	if rr == null or not rr.has_method("indices"):
		return Vector3.ZERO
	var ids: PackedInt32Array = rr.indices("tube_" + side)
	return rr.skin_indices(PackedInt32Array([ids[0]]))[0]


func ostium_world(side: String) -> Vector3:
	return _ostium_world(side) if active and site == "vagina" else Vector3.ZERO


func cavity_base_world() -> Vector3:
	return _canal_path.position_at(_canal_L) if _canal_path else Vector3.ZERO


## 宫腔壁沿 aim 方向离 base 多远：宫腔网格（蒙皮 + 实例变换，抽样）里落在 aim 周围 15° 锥内的最近点。
func _wall_dist(base: Vector3, aim: Vector3) -> float:
	var f := Engine.get_process_frames()
	if f != _cav_pts_frame:
		_cav_pts_frame = f
		_cav_pts = PackedVector3Array()
		if _organs and _organs.has_method("viscera_meshes"):
			for mi in _organs.call("viscera_meshes", "uterus_cavity"):
				_cav_pts.append_array(_organs.call("_posed_organ_world_step", mi, true, 4))   # t132u：24 → 4，壁距更准
	var best := INF
	var far := 0.0
	var tn := tan(deg_to_rad(15.0))
	for p in _cav_pts:
		var v := p - base
		var al := v.dot(aim)
		if al <= 0.002:
			continue
		far = maxf(far, al)
		var lat := (v - aim * al).length()
		if lat < maxf(al * tn, 0.004) and al < best:
			best = al
	if best == INF:
		return maxf(far, 0.01) if far > 0.0 else 0.03
	return best


func wall_distance() -> float:
	if site == "vagina" and path == _canal_path:
		return _wall_dist(cavity_base_world(), view_dir())
	var hit := wall_aim()
	return hit.dist if hit.dist > 0.0 else -1.0


## 每帧（_update_gates 之后）：宫腔自由段的限位 / 输卵管口吸附 / 切换到输卵管路径；输卵管路径退回宫腔。
func _update_vagina_phase(delta: float) -> void:
	if path == _canal_path:
		phase = "canal"
		if depth_goal <= _canal_L and depth <= _canal_L + 1e-5:
			align_k = move_toward(align_k, 0.0, 3.0 * delta)
			if align_k <= 0.0:
				align_side = ""
			tent = 0.0
			# 离开宫腔：视角收回普通范围
			yaw = clampf(yaw, -YAW_MAX, YAW_MAX)
			pitch = clampf(pitch, -PITCH_MAX, PITCH_MAX)
			return
		var base := _canal_path.position_at(_canal_L)
		var raw := _raw_view_dir()
		var best_side := ""
		var best_ang := ALIGN_CONE
		for sd in _tube_paths:
			var a := raw.angle_to((_ostium_world(sd) - base).normalized())
			if a < best_ang:
				best_ang = a
				best_side = sd
		if best_side != "" and _push_t > 0.0:
			if best_side != align_side:
				align_k = 0.0
			align_side = best_side
			align_k = move_toward(align_k, 1.0, ALIGN_RATE * delta)
		elif _push_t <= 0.0 or best_side == "":
			align_k = move_toward(align_k, 0.0, 1.5 * delta)
			if align_k <= 0.0:
				align_side = ""
		var cd_goal := depth_goal - _canal_L
		if align_side != "":
			# 用输卵管路径上关口的静止弧长（切换后 depth 原样沿用，必须停在关口前）
			var reach := _gate_s_of(_tube_paths[align_side]) - _canal_L - GATE_STOP - 0.001
			if align_k > 0.9 and cd_goal >= reach - 0.0005 and depth - _canal_L >= reach - 0.003:
				_switch_to_tube(align_side)
				return
			cd_goal = minf(cd_goal, reach)
		else:
			cd_goal = minf(cd_goal, maxf(_wall_dist(base, view_dir()) - HEAD_CLEAR + TENT_MAX, 0.0))
		depth_goal = _canal_L + cd_goal
	else:
		var gs := _tube_gate_s()
		if depth < gs - GATE_STOP - 0.0015 and depth_goal <= depth + 1e-6:
			_switch_to_cavity()


func _tube_gate_s() -> float:
	return _gate_s_of(path)


func _gate_s_of(p) -> float:
	for g in p.gates:
		if str(g["id"]).begins_with("tube"):
			return float(g["s"])
	return p.length()


func _switch_to_tube(side: String) -> void:
	var tp = _tube_paths.get(side)
	if tp == null:
		return
	var cd := depth - _canal_L
	var cg := depth_goal - _canal_L
	path = tp
	phase = "tube_" + side
	var stop := _gate_s_of(tp) - GATE_STOP
	depth = minf(_canal_L + cd, stop)
	depth_goal = _canal_L + cg
	yaw = 0.0
	pitch = 0.0
	align_k = 0.0
	align_side = ""
	tent = 0.0
	gate_cur = -1
	gate_charge = 0.0


func _switch_to_cavity() -> void:
	var side := phase.substr(5)
	var cd := maxf(depth - _canal_L, 0.0)
	var cg := maxf(depth_goal - _canal_L, 0.0)
	var base := _canal_path.position_at(_canal_L)
	var d_o := (_ostium_world(side) - base).normalized()
	path = _canal_path
	phase = "canal"
	depth = _canal_L + cd
	depth_goal = _canal_L + minf(cg, cd)
	ovary_push = 0.0
	# 视角指向刚退出来的输卵管口（yaw / pitch 反解）
	aim_at(d_o)
	align_k = 0.0
	align_side = ""
	gate_cur = -1
	gate_charge = 0.0


# ------------------------------------------------------------------ 形变
## 各肠管的 scope_tube：尖端所在的肠管 = 尖端 along + 局部斜率；已整段穿过的肠管 = 整段撑开（along 取极端值）。
func _tube_states(d_in_ok: bool) -> Dictionary:
	var out := {}
	if not d_in_ok:
		return out
	var clear_r := GUT_SHAFT_CLEAR * _pressure_swell_k()
	for kind in path.kind_range:
		var r: Array = path.kind_range[kind]
		var s0 := float(r[0])
		var s1 := float(r[1])
		if depth < s0 - 0.002:
			continue
		var avg_k := 0.0
		if s1 - s0 > 1e-4:
			avg_k = -(float(r[3]) - float(r[2])) / (s1 - s0)   # d along / d 米（朝入口为正）
		if absf(avg_k) < 1e-7:
			continue
		if depth >= s1:
			out[kind] = Vector4(-1.0e3 if avg_k > 0.0 else 1.0e3, avg_k, clear_r, 1.0)
			continue
		var a0: float = path.along_at(depth)
		var a1: float = path.along_at(maxf(depth - 0.01, s0))
		var k := (a1 - a0) / maxf(depth - maxf(depth - 0.01, s0), 1e-4)
		if absf(k) < 1e-6 or signf(k) != signf(avg_k):
			k = avg_k
		out[kind] = Vector4(a0, k, clear_r, 1.0)
	return out


func _push_deform(tip: Vector3) -> void:
	var o := _organs
	if o == null:
		return
	if site == "vagina":
		_push_deform_vagina(tip)
		return
	var d_in := depth - path.entry_s
	var shaft_r := SHAFT_CLEAR
	if o.has_method("set_anus_insert"):
		if site == "anus":
			# 同肛门金属球：球 = 先端部（球心在尖端后 TIP_R），杆 = 插入管
			var eb := _entry_ball(d_in - TIP_R, d_in, ANUS_HEAD_R, _step_open(d_in))
			var mixv := 1.0 if eb.y > 1e-4 else 0.0
			o.call("set_anus_insert", eb.x, eb.y, ANUS_SHAFT_R if d_in >= 0.0 else 0.0, mixv)   # t132u：先端部 = HEAD_CLEAR 的「球」（原 TIP_R < 杆半径，入口看不出被撑开）
		elif path.has_exit():
			# 口腔插入：探头从肛门穿出。球心在尖端「体内一侧」TIP_R，杆在球的体内一侧（着色器负杆半径）
			var in_d := path.exit_s - depth          # 尖端离肛门口的体内深度（<0 = 已穿出）
			# t139u：从体内一侧接近肛门时同样提前撑开（按距离，不做时间平滑：口腔路线没有入口等待）
			var eb := _entry_ball(in_d + TIP_R, -in_d, ANUS_HEAD_R, smoothstep(0.0, 1.0, _open_target(-in_d)))
			var want := 1.0 if in_d < 0.10 else 0.0
			_anus_exit_mix = want
			if want > 0.0:
				o.call("set_anus_insert", eb.x, eb.y, ANUS_SHAFT_R if in_d <= 0.0 else 0.0, 1.0 if eb.y > 1e-4 else 0.0, true)
			elif o.has_method("clear_anus_insert") and float(o.get("anus_mix")) > 0.0:
				o.call("clear_anus_insert")
	if not o.has_method("set_scope_state"):
		return
	var inside := not path.is_outside(depth)
	var tubes := _tube_states(d_in > -0.002)
	if not inside and tubes.is_empty():
		o.call("set_scope_state", {})
		return
	var st := {"tip": tip, "soft": 0.006, "clear_r": shaft_r, "tubes": tubes}
	if inside:
		var lr: float = path.lumen_radius_at(depth)
		var fade := clampf(d_in / 0.01, 0.0, 1.0)
		if path.has_exit():
			fade *= clampf((path.exit_s - depth) / 0.01, 0.0, 1.0)
		var strain := 1.0 + STRAIN_GAIN * gate_charge + POP_GAIN * (pop_t / POP_TIME)
		var r := (maxf(lr * GUT_SWELL_K, HEAD_CLEAR) * strain + maxf(lr, SHAFT_CLEAR) * BEND_PUSH * bend_frac) * _pressure_swell_k()
		st["sph_r"] = r * fade
		# t132u：转向时球心往视线方向挪（那一侧肠壁撑得更开），尖端背面仍留 ≥ HEAD_CLEAR
		var shift := minf(r * BEND_VIEW_SHIFT * bend_frac, minf(maxf(r - HEAD_CLEAR, 0.0), maxf(lr, SHAFT_CLEAR) * 0.25))
		st["sph_c"] = tip + view_dir() * shift
		# 弯曲部的插入管偏离路线中心线：沿管铺折线把肠壁推开（scope_line，肠管材质）
		if not _bend_delta.is_empty():
			st["gut_line"] = _line_points(maxf(_bend_base_s - 0.015, path.entry_s), shaft_r)
		# skin_k：体表鼓包淡入（刚进入的 3 cm 内不鼓，避免肛周皮肤被顶起）；蓄力 / 突破时更鼓
		var sk := clampf((d_in - 0.03) / 0.04, 0.0, 1.0)
		if path.has_exit():
			sk *= clampf((path.exit_s - depth - 0.03) / 0.04, 0.0, 1.0)
		st["skin_k"] = sk * (1.0 + 0.5 * gate_charge + 0.4 * (pop_t / POP_TIME))
	else:
		st["sph_r"] = 0.0
		st["skin_k"] = 0.0
	o.call("set_scope_state", st)


## t139u：入口（肛门 / 阴道口）提前撑开。ball_c = 先端部球心沿通道的位置（入口 = 0，体外为负），d = 尖端越过入口的距离（体外为负），
## R = 先端部球半径。尖端离入口 DILATE_PRE_FAR → DILATE_PRE_NEAR 内，把「虚拟球心」放到让入口（s = 4 mm 处）的开口半径
## = R × smoothstep(…) 平滑从 0 涨到 R 的位置；尖端到入口之前一直保持满开；进入入口后 DILATE_PRE_HOLD 内再平滑交还真实球心。
## 进 / 退用同一条曲线（后退时反过来，入口随之平滑闭合，回缩弹簧再柔化）。
var _open_f := 0.0          # t144u：当前入口开口程度（时间平滑后，0..1）
var _open_snap := true      # set_depth_now / enter 后直接跳到目标（测试 / 瞬移）


## t144u：按距离的目标开口程度（0..1）
func _open_target(d: float) -> float:
	return 1.0 if d >= 0.0 else smoothstep(-DILATE_PRE_FAR, -DILATE_PRE_NEAR, d)


## t144u：每帧推进开口程度（时间平滑），返回平滑后输出的开口比例
func _step_open(d: float) -> float:
	var want := _open_target(d)
	var dt := get_process_delta_time() if is_inside_tree() else 0.016
	if _open_snap:
		_open_f = want
		_open_snap = false
	elif want > _open_f:
		_open_f = minf(want, _open_f + dt / DILATE_OPEN_TIME)
	else:
		_open_f = maxf(want, _open_f - dt / DILATE_CLOSE_TIME)
	return smoothstep(0.0, 1.0, _open_f)


func open_fraction() -> float:
	return _open_f


## t144u：入口「球」（沿通道的球心位置, 半径）。尖端还在体外（d < 0）：球心放在入口平面内侧 ENTRY_S0、半径 = R × 开口比例 fo
## ——任何截面都 ≤ 开口半径，入口从 0 平滑张开，外面不会提前鼓出（t139u 的虚拟球心放在入口外侧，入口平面以外的截面比
## 「入口 4 mm 处」还大，6 cm 外看似闭合时肛门口其实已张开约 6 mm，开口一开就是一跳）。尖端进入后 DILATE_PRE_HOLD 内
## 球心平滑交给真实先端部球（ball_c）。
const ENTRY_S0 := 0.002


func _entry_ball(ball_c: float, d: float, R: float, fo: float) -> Vector2:
	if d < 0.0:
		return Vector2(ENTRY_S0, R * clampf(fo, 0.0, 1.0))
	var t := smoothstep(0.0, DILATE_PRE_HOLD, d)
	return Vector2(lerpf(ENTRY_S0, ball_c, t), R * maxf(clampf(fo, 0.0, 1.0), t))


## t124u 阴道插入：阴道撑开（同金属球 set_canal_dilate + 外口 SphereInserter）+ 生殖道刚体网格的插入管折线 / 尖端球
## （scope_line / scope_sph，rigid 分支）+ 宫腔里顶起宫壁（set_uterus_ball，球在尖端前缘后 TENT_R）+ 体表鼓包。
var _uball_on := false
var _burst_dir := 0


func _push_deform_vagina(tip: Vector3) -> void:
	var o := _organs
	var d_in := depth - path.entry_s
	var shaft_r := SHAFT_CLEAR
	var canal: Dictionary = o.call("vagina_canal") if o.has_method("vagina_canal") else {}
	if not canal.is_empty():
		var open_ab: Vector3 = canal.get("opening_ab", Vector3.ZERO)
		var axis_ab: Vector3 = canal.get("axis_ab", Vector3.UP)
		var up_ab: Vector3 = canal.get("up_ab", Vector3(0, 0, 1))
		var clen := float(canal.get("length", 0.08))
		var fo := _step_open(d_in)
		var eb := _entry_ball(d_in - TIP_R, d_in, HEAD_CLEAR, fo)
		var ball_c := eb.x
		var mixv := 1.0 if eb.y > 1e-4 else 0.0
		# t132u：先端部过阴道时按 HEAD_CLEAR 撑开（同金属球：球过去时撑大、之后箍住插入管）
		# t144u：体外阶段球半径 = HEAD_CLEAR × 开口比例（缓慢逐渐张开），杆不超过球
		var r := eb.y if ball_c < clen else shaft_r
		var sh := shaft_r if d_in >= 0.0 else minf(shaft_r, eb.y)
		var bd := minf(ball_c, clen)
		if mixv > 0.0:
			o.call("set_canal_dilate", open_ab, axis_ab, bd, r + VAG_SHAFT_ROOM, mixv, sh + VAG_SHAFT_ROOM, 0.0, clen)
		else:
			o.call("clear_canal_dilate")
		if o.has_method("set_scope_vag_on"):
			o.call("set_scope_vag_on", mixv > 0.0)   # t170u：宫颈口 os 环不裂（见 OrganRig.set_scope_vag_on）
		if o.get("vulva") and o.vulva.has_method("set_inserter"):
			if _inserter == null:
				_inserter = InserterScript.new()
			_inserter.configure(ball_c, eb.y if ball_c < 0.03 else shaft_r, sh, axis_ab, up_ab, mixv)
			_inserter.call("tick", get_process_delta_time() if is_inside_tree() else 0.016)
			o.vulva.call("set_inserter", _inserter if bool(_inserter.call("is_active")) else null)
	# 宫腔：顶起宫壁。t132u：不再用 set_uterus_ball（只在快到壁时才开、球心在尖端后面，推深了会被尖端穿出）；
	# 改成宫腔里始终开着的尖端球（scope_sph，球心 = 尖端，半径 ≥ HEAD_CLEAR，顶得越深越大）——任何深度 / 任何视角
	# 尖端周围都至少有 HEAD_CLEAR 的净空，宫腔膜和子宫外膜（+ 壁厚）一起被顶起。
	var cav := in_cavity()
	tent = 0.0
	var aim := view_dir()
	var sph_c := tip
	var cav_r := HEAD_CLEAR
	if cav:
		var wall := _wall_dist(cavity_base_world(), aim)
		var cd := cav_depth()
		tent = clampf(cd + HEAD_CLEAR - wall, 0.0, TENT_MAX + 0.002)
		# 球心留在原宫腔里（离壁 ≥ HEAD_CLEAR + 2 mm），半径伸到尖端前 HEAD_CLEAR：前壁被整体顶成帐篷（从腔内往外推），
		# 顶多深都包住尖端（尖端到球面 ≥ HEAD_CLEAR）
		var c_d := clampf(minf(cd, wall - HEAD_CLEAR - 0.002), 0.0, cd)
		sph_c = cavity_base_world() + aim * c_d
		# 半径按真实尖端到球心的距离（自动靠齐输卵管口时尖端沿路线走、不在视线射线上）
		cav_r = maxf(cd - c_d, tip.distance_to(sph_c)) + HEAD_CLEAR
	if _uball_on:
		o.call("clear_uterus_ball")
		_uball_on = false
	# 卵巢：输卵管路径末端继续推
	ovary_push = maxf(depth - path.length(), 0.0) if path != _canal_path else 0.0
	var inside := not path.is_outside(depth)
	if not inside:
		o.call("set_scope_state", {})
		return
	var strain := 1.0 + STRAIN_GAIN * gate_charge + POP_GAIN * (pop_t / POP_TIME)
	var lr: float = path.lumen_radius_at(minf(depth, path.length()))
	var cerv_s := -1.0
	for g in path.gates:
		if str(g["id"]) == "cervix":
			cerv_s = float(g["s"])
	# t132u：插入管折线从尖端一直铺到宫颈外口前 1.5 cm（最多 SCOPE_LINE_N 点，间距 ≥ 8 mm）：
	# 宫颈管 / 宫腔里的那段管 / 整条输卵管都被撑开（以前只有尖端后 6 cm）
	var line := _line_points(maxf(cerv_s - 0.015, path.entry_s) if cerv_s > 0.0 else path.entry_s, shaft_r)
	var fade := clampf(d_in / 0.01, 0.0, 1.0)
	# 尖端球：阴道段不推宫体（阴道壁由 set_canal_dilate 撑开），以前球在阴道里就把宫颈表面往外推、和阴道穹窿脱开。
	# 宫颈管里也不用球：球把内口 / 外口唇一圈压到球面上会折叠翻面（宫颈口「破裂」）；宫颈管只用插入管折线（圆柱，
	# 沿管轴径向推开，外口唇不折叠）。球只在宫腔（顶壁）和输卵管 / 卵巢里用。
	var r_sph := 0.0
	if cav:
		r_sph = cav_r * strain
	elif path != _canal_path:
		r_sph = maxf(lr * TUBE_SWELL_K, HEAD_CLEAR * 1.15) * strain + ovary_push
		if ovary_push > 0.0:
			# 顶卵巢：球心停在输卵管路径末端（卵巢外），半径随推入量变大 → 卵巢表面被顶凹（不被劈开）
			sph_c = path.position_at(path.length())
	var st := {"tip": tip, "soft": 0.005, "clear_r": shaft_r, "tubes": {}, "rigid": true, "line": line,
		"rigid_sph": r_sph > 0.0, "gut": false}
	st["sph_r"] = r_sph * fade
	st["sph_c"] = sph_c
	if not cav and path != _canal_path:
		# 宫腔膜单独的帐篷球（见 organ_rig.set_scope_state）：尖端越过宫腔壁（15° 锥测距；宫角窄角测不到）20 → 35 mm 内淡出（之后膜被藏在宫壁里、镜头看不到）
		var cb := cavity_base_world()
		var cv := tip - cb
		var cl2 := cv.length()
		if cl2 > 1e-4:
			var cdir := cv / cl2
			var cw := _wall_dist(cb, cdir)
			var over := cl2 - cw
			var ck := 1.0 - smoothstep(0.02, 0.035, over)
			# 离输卵管口 15 → 30 mm 也淡出（壁距锥测可能打到远处的宫腔膜，深处 / 卵巢时球会过大）
			var sd_side := str(phase).trim_prefix("tube_")
			if sd_side in ["l", "r"]:
				ck *= 1.0 - smoothstep(0.015, 0.03, tip.distance_to(ostium_world(sd_side)))
			if ck > 0.0:
				var ccd := clampf(cw - HEAD_CLEAR - 0.002, 0.0, cl2)
				st["cav_sph_c"] = cb + cdir * ccd
				st["cav_sph_r"] = ((cl2 - ccd) + HEAD_CLEAR) * ck * fade
			else:
				st["cav_sph_c"] = cb
				st["cav_sph_r"] = 0.0
	var skk := clampf((d_in - 0.03) / 0.04, 0.0, 1.0)
	st["skin_fade"] = SKIN_FADE_VAG
	st["skin_k"] = skk * (1.0 + 0.5 * gate_charge + 0.4 * (pop_t / POP_TIME) + 0.6 * minf(tent / TENT_MAX, 1.0) + 0.4 * ovary_push / OVARY_PUSH_MAX)
	o.call("set_scope_state", st)


## t132u：尖端 → s_lo 的插入管折线（弯曲后的中心线，Vector4 w = 半径），最多 SCOPE_LINE_N 点、间距 ≥ 8 mm。
func _line_points(s_lo: float, radius: float) -> Array:
	var out := []
	var span := depth - s_lo
	if span < 0.002:
		return out
	var n := clampi(int(ceil(span / 0.008)) + 1, 2, SCOPE_LINE_N)
	# 点距向尖端加密（幂 1.6）：输卵管等弯曲细腔里折线弦不会切出腔壁；后段（宫腔/宫颈）较直，点可稀
	var pw := 1.6 if span > 0.008 * float(SCOPE_LINE_N - 1) else 1.0
	for k in n:
		var sk := depth - span * pow(float(k) / float(n - 1), pw)
		var q := tube_position_at(sk)
		var rk := radius
		# 宫颈管壁薄：按 SHAFT_CLEAR 撑开会把子宫外表面一起压扁翻面；这里只撑到 CERV_LINE_R（仍 > TUBE_R）
		if site == "vagina" and path.segment_at(sk) == "cervix":
			rk = minf(radius, CERV_LINE_R)
		elif site == "vagina" and str(path.segment_at(sk)).begins_with("tube_"):
			rk = maxf(radius, TUBE_LINE_R)   # t170u：输卵管撑得更开，避免折线弦切到管壁穿模
		out.append(Vector4(q.x, q.y, q.z, rk))
	return out


func _frame_camera() -> void:
	if player == null or _organs == null or not player.has_method("apply_orbit_pose"):
		return
	var vm: Node = player.call("get_vagina_mode")
	if vm == null:
		return
	var frame: Transform3D = _organs.get("_frame")
	var target: Vector3 = vm.call("organ_group_center")
	var from: Vector3 = vm.call("canal_up_world")
	_abdomen_anchor_local = frame.affine_inverse() * target
	player.call("apply_orbit_pose", target, from, 0.46, true)


# ------------------------------------------------------------------ 张嘴（t121u）
## 角色骨架没有下颌骨、也没有口型 blendshape → 用面部唇骨：下唇 / 下巴骨的 pose position 往「下」挪 MOUTH_DOWN，
## 上唇往「上」挪 MOUTH_UP（方向取 C_Neck_a → C_Head_a 的头部上方向，按父骨骼 rest 换算到父空间）。只在张嘴时写，合上后还原 rest。
const MOUTH_LOWER := ["C_Chin", "C_Dlip", "L_Dlip_A", "L_Dlip_B", "R_Dlip_A", "R_Dlip_B", "C_Dlipin", "L_Dlipin_A", "L_Dlipin_B",
	"R_Dlipin_A", "R_Dlipin_B", "C_Dlipout", "L_Dlipout_A", "L_Dlipout_B", "R_Dlipout_A", "R_Dlipout_B"]
const MOUTH_UPPER := ["C_Ulip", "L_Ulip_A", "L_Ulip_B", "R_Ulip_A", "R_Ulip_B", "C_Ulipin", "L_Ulipin_A", "L_Ulipin_B",
	"R_Ulipin_A", "R_Ulipin_B", "C_Ulipout"]
## t145u：口腔内部网格 PC0002_01_Mouth_0（牙齿 + 舌头，1536 顶点）100% 蒙在 C_Dteeth / C_Uteeth / C_Tongroot / C_Tongtip 上，
## 这四根骨也是 C_FaceBase_a 的子骨骼——以前没有跟着唇骨一起平移，张嘴时只有嘴唇动、牙齿 / 舌头留在原地（口腔不跟着动）。
## 现在随下颌 / 上颌一起：下牙 100%、舌尖 80%、舌根 40%（舌头靠咽喉固定，动得少）；上牙跟上唇。
const MOUTH_LOWER_INNER := {"C_Dteeth": 1.0, "C_Tongtip": 0.8, "C_Tongroot": 0.4}
const MOUTH_UPPER_INNER := {"C_Uteeth": 1.0}


## 插入管是否占着口腔：口腔插入 = 尖端过了唇前；肛门插入 = 尖端进了口腔段。
func mouth_should_open() -> bool:
	if path == null or not (active or held):
		return false
	if site == "mouth":
		return depth >= path.entry_s - 0.035
	if path.seg_range.has("oral_cavity"):
		return depth >= path.exit_s - 0.15
	return false


func _update_mouth(delta: float) -> void:
	var want := 1.0 if mouth_should_open() else 0.0
	if delta > 0.0:
		mouth_open = move_toward(mouth_open, want, MOUTH_SPEED * delta)
	else:
		mouth_open = want
	# 0.4.111：有 FaceExpression 时把张嘴需求交给表情层（与测试滑条/预设取 max），避免互抢唇骨。
	var fe := _face_expression()
	if fe != null and fe.has_method("set_external_mouth"):
		fe.call("set_external_mouth", mouth_open)
	_apply_mouth(mouth_open)


func _face_expression() -> RefCounted:
	if is_instance_valid(_organs):
		return _organs.get("face_expression")
	return null


func _mouth_setup() -> bool:
	var o0 := _organs if _organs else organs()
	var sk0: Skeleton3D = o0.get("_skel") if o0 else null
	if _mouth_skel and is_instance_valid(_mouth_skel) and not _mouth_bones.is_empty() and _mouth_skel == sk0:
		return true
	if _mouth_skel and is_instance_valid(_mouth_skel) and _mouth_applied:
		for e in _mouth_bones:
			_mouth_skel.set_bone_pose_position(int(e[0]), e[1])   # t170u：换了身体 → 旧身体唇骨先回 rest
		_mouth_applied = false
	_mouth_bones = []
	_mouth_skel = null
	var o := _organs if _organs else organs()
	var sk: Skeleton3D = o.get("_skel") if o else null
	if sk == null:
		return false
	var head := sk.find_bone("C_Head_a")
	var neck := sk.find_bone("C_Neck_a")
	if head < 0 or neck < 0:
		return false
	var up_s := (sk.get_bone_global_rest(head).origin - sk.get_bone_global_rest(neck).origin)
	if up_s.length_squared() < 1e-12:
		return false
	# 米 → 骨架空间长度
	var sc := sk.global_transform.basis.get_scale()
	var unit := 1.0 / maxf(absf(sc.y), 1e-6)
	up_s = up_s.normalized()
	var groups: Array = []
	for nm in MOUTH_LOWER:
		groups.append([nm, -MOUTH_DOWN])
	for nm in MOUTH_UPPER:
		groups.append([nm, MOUTH_UP])
	for nm in MOUTH_LOWER_INNER:
		groups.append([nm, -MOUTH_DOWN * float(MOUTH_LOWER_INNER[nm])])
	for nm in MOUTH_UPPER_INNER:
		groups.append([nm, MOUTH_UP * float(MOUTH_UPPER_INNER[nm])])
	# jawOpen 已带动牙齿和嘴唇。舌根仍贴近上腭，只补舌部位移。
	if _face_expression() != null:
		groups = [["C_Tongroot", -0.011], ["C_Tongtip", -0.011]]
		up_s = Vector3.UP
	for grp in groups:
		for nm in [grp[0]]:
			var b := sk.find_bone(nm)
			if b < 0:
				continue
			var par := sk.get_bone_parent(b)
			var pb: Basis = sk.get_bone_global_rest(par).basis if par >= 0 else Basis.IDENTITY
			var d_s: Vector3 = up_s * float(grp[1]) * unit
			_mouth_bones.append([b, sk.get_bone_rest(b).origin, pb.inverse() * d_s])
	_mouth_skel = sk
	return not _mouth_bones.is_empty()


func _apply_mouth(amt: float) -> void:
	if amt <= 0.0:
		if _mouth_applied and _mouth_skel and is_instance_valid(_mouth_skel):
			for e in _mouth_bones:
				_mouth_skel.set_bone_pose_position(int(e[0]), e[1])
		_mouth_applied = false
		return
	if not _mouth_setup():
		return
	var k := smoothstep(0.0, 1.0, amt)
	for e in _mouth_bones:
		_mouth_skel.set_bone_pose_position(int(e[0]), (e[1] as Vector3) + (e[2] as Vector3) * k)
	_mouth_applied = true


## 测试用：某根唇骨当前相对 rest 的位移（骨架空间长度换回米），没有 = -1。
func mouth_bone_offset(bone_name: String) -> float:
	if _mouth_skel == null or not is_instance_valid(_mouth_skel):
		return -1.0
	var b := _mouth_skel.find_bone(bone_name)
	if b < 0:
		return -1.0
	var par := _mouth_skel.get_bone_parent(b)
	var pb: Basis = _mouth_skel.get_bone_global_rest(par).basis if par >= 0 else Basis.IDENTITY
	var d := pb * (_mouth_skel.get_bone_pose_position(b) - _mouth_skel.get_bone_rest(b).origin)
	return d.length() * absf(_mouth_skel.global_transform.basis.get_scale().y)


# ------------------------------------------------------------------ 模型（占位几何）
func _ensure_rig() -> void:
	if _rig:
		return
	_rig = Node3D.new()
	_rig.name = "EndoscopeRig"
	_rig.top_level = true
	_rig.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # t158u：每帧 _process 里按本帧蒙皮路线摆放，不再被二次插值（滞后 / 抖）
	add_child(_rig)
	# 插入管
	_tube = MeshInstance3D.new()
	_tube.name = "Tube"
	_tube.mesh = _build_tube_mesh(8, 2)
	_tube_mat = ShaderMaterial.new()
	_tube_mat.shader = TUBE_SHADER
	_tube_mat.set_shader_parameter("radius", TUBE_R)
	_tube.material_override = _tube_mat
	_tube.layers = TUBE_LAYER
	_tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tube.custom_aabb = AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))
	_rig.add_child(_tube)
	_pts.resize(NPTS)
	_build_overlay()
	# 先端部：黑色圆柱 + 前端面镜头 + 两个导光窗 + 钳道口（-Z = 前）
	_tip = Node3D.new()
	_tip.name = "Tip"
	_rig.add_child(_tip)
	var black := _flat_mat(Color(0.03, 0.03, 0.035), false)
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = TIP_R
	cm.bottom_radius = TIP_R
	cm.height = TIP_LEN
	cm.radial_segments = 16
	cm.rings = 1
	body.mesh = cm
	body.material_override = black
	body.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	body.position = Vector3(0, 0, TIP_LEN * 0.5)
	_tip.add_child(body)
	var face := [
		["Lens", Vector2(0.0, 0.0015), 0.0021, Color(0.05, 0.08, 0.14)],
		["LightL", Vector2(-0.0036, -0.0012), 0.0013, Color(0.95, 0.95, 0.9)],
		["LightR", Vector2(0.0036, -0.0012), 0.0013, Color(0.95, 0.95, 0.9)],
		["Channel", Vector2(0.0, -0.0040), 0.0014, Color(0.0, 0.0, 0.0)],
	]
	var fk := TIP_R / TIP_R_REF
	for f in face:
		var mi := MeshInstance3D.new()
		mi.name = f[0]
		var dm := CylinderMesh.new()
		dm.top_radius = float(f[2]) * fk
		dm.bottom_radius = float(f[2]) * fk
		dm.height = 0.0006
		dm.radial_segments = 12
		dm.rings = 1
		mi.mesh = dm
		mi.material_override = _flat_mat(f[3], true)
		mi.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		mi.position = Vector3((f[1] as Vector2).x * fk, (f[1] as Vector2).y * fk, -0.0002)
		_tip.add_child(mi)
	_set_layers(_tip, TUBE_LAYER)
	_build_content_overlay()
	# 同轴照明：暗、近距离、只照脏器层，不投影
	_build_probe_light()
	# 探头画面
	_viewport = SubViewport.new()
	_viewport.name = "ProbeViewport"
	_viewport.size = VIEW_SIZE
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.positional_shadow_atlas_size = 0
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.handle_input_locally = false
	_viewport.gui_disable_input = true
	add_child(_viewport)
	_cam = Camera3D.new()
	_cam.name = "ProbeCamera"
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # t158u
	_cam.fov = PROBE_FOV
	_cam.near = 0.002
	_cam.far = 3.0
	_cam.cull_mask = PROBE_CULL_MASK
	# 腔内画面整体压暗一点（肠壁本身也受场景灯光照着，不靠这一点就会像开着灯），探头灯仍是主要的近处照明
	var attrs := CameraAttributesPractical.new()
	attrs.exposure_multiplier = PROBE_EXPOSURE
	_cam.attributes = attrs
	_viewport.add_child(_cam)
	_cam.current = true
	_cam.add_child(_content_mi)
	_build_spray_fx()
	_build_tool_fx()
	# t147u / t148u：显示器不再挂在插入管上 → 载具菜单里的「内窥镜显示器」（scripts/props/endoscope_monitor.gd，无线）
	_rig.visible = false


## 探头灯（聚光灯或全向灯，取决于 probe_light_omni）。
func probe_light() -> Light3D:
	return _lamp if probe_light_omni else _spot


func _pressure_swell_k() -> float:
	var sid := tip_segment_id()
	if sid < 0 or _organs == null or not _organs.has_method("gut_segments"):
		return 1.0
	var gs = _organs.call("gut_segments")
	if gs == null or not bool(gs.ok):
		return 1.0
	var p := clampf(float(gs.get_value(sid, "pressure")) / 100.0, 0.0, 1.0)
	return 1.0 + 0.55 * p


func _build_content_overlay() -> void:
	## 0.4.84：内容物 = 探头摄像机前的全屏四边形（专用层，主相机看不到），shader 读深度还原肠壁，
	## 在世界水平液面处解析求交（见 shaders/endoscope_content.gdshader）。网格只建一次，之后只改 uniform。
	const ContentShader := preload("res://shaders/endoscope_content.gdshader")
	var qm := QuadMesh.new()
	qm.size = Vector2(2.0, 2.0)
	_content_mi = MeshInstance3D.new()
	_content_mi.name = "ContentOverlay"
	_content_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_content_mi.mesh = qm
	_content_mi.extra_cull_margin = 16384.0
	_content_mi.ignore_occlusion_culling = true
	_content_mat = ShaderMaterial.new()
	_content_mat.shader = ContentShader
	_content_mat.render_priority = 50
	_content_mi.material_override = _content_mat
	_content_mi.layers = PROBE_FX_LAYER
	_content_mi.visible = false


## t193u：当前这一帧是否在「正向喷射」：灌肠 → "water"，充气 → "air"，否则 ""。
## 抽气 / 抽液（suction）、气球工具、未就绪工具、探头不在肠段内都不喷。
func spray_mode() -> String:
	return _spray_mode_for_strength(_spray_strength())


func _spray_strength() -> float:
	if not active or extracting or suction or not tool_trigger or not flow_tool_selected():
		return 0.0
	var rate := flow_feedback().z
	return rate / (FLUID_FLOW_MAX if tool_id == TOOL_ENEMA else GAS_FLOW_MAX)


func _spray_mode_for_strength(strength: float) -> String:
	if strength <= 0.0:
		return ""
	return "water" if tool_id == TOOL_ENEMA else "air"


func _update_spray(delta: float, snap: bool = false) -> void:
	if _spray_nozzle == null:
		return
	var strength := _spray_strength()
	var tw := strength if tool_id == TOOL_ENEMA else 0.0
	var ta := strength if tool_id == TOOL_INFLATE else 0.0
	if snap:
		spray_water = tw
		spray_air = ta
		lens_wet = tw
	elif delta > 0.0:
		spray_water = move_toward(spray_water, tw, (SPRAY_RISE if tw > spray_water else SPRAY_FALL) * delta)
		spray_air = move_toward(spray_air, ta, (SPRAY_RISE if ta > spray_air else SPRAY_FALL) * delta)
		lens_wet = move_toward(lens_wet, spray_water if spray_water > lens_wet else 0.0, (SPRAY_RISE if spray_water > lens_wet else LENS_WET_FALL) * delta)
	_apply_spray_nodes()


func _apply_spray_nodes() -> void:
	var vw := spray_water > 0.003
	var va := spray_air > 0.003
	if vw or va:
		var aim := wall_aim()
		if aim.sid >= 0:
			var dv: Vector3 = _cam.to_local(aim.pos) - SPRAY_NOZZLE
			var axis := dv.normalized() if dv.length_squared() > 1e-12 else Vector3.FORWARD
			_spray_nozzle.basis = Basis.looking_at(axis, Vector3.UP if absf(axis.y) < 0.99 else Vector3.RIGHT)
			_spray_water_mat.set_shader_parameter("length_m", dv.length())
			_spray_air_mat.set_shader_parameter("length_m", dv.length())
	_spray_water_mi.visible = vw
	_spray_air_mi.visible = va
	var ph := fmod(float(Time.get_ticks_msec()) * 0.001, 600.0)
	if vw:
		_spray_water_mat.set_shader_parameter("intensity", spray_water)
		_spray_water_mat.set_shader_parameter("time_phase", ph)
	if va:
		_spray_air_mat.set_shader_parameter("intensity", spray_air)
		_spray_air_mat.set_shader_parameter("time_phase", ph)


func _reset_spray() -> void:
	spray_water = 0.0
	spray_air = 0.0
	lens_wet = 0.0
	if _spray_water_mi != null:
		_spray_water_mi.visible = false
	if _spray_air_mi != null:
		_spray_air_mi.visible = false
	if _content_mat != null:
		_content_mat.set_shader_parameter("spray_water", 0.0)
		_content_mat.set_shader_parameter("spray_air", 0.0)
		_content_mat.set_shader_parameter("lens_wet", 0.0)


## 固定拓扑的单位锥壳（建一次，之后只改 uniform）：RADIAL 段 × LENGTH 段，UV.x = 周向 0..1，UV.y = 沿射向 0..1。
static func _make_spray_mesh() -> ArrayMesh:
	const RADIAL := 12
	const LENGTH := 20
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in LENGTH + 1:
		var t := float(j) / float(LENGTH)
		for i in RADIAL + 1:
			var u := float(i) / float(RADIAL)
			var a := u * TAU
			verts.append(Vector3(cos(a), sin(a), -t))
			norms.append(Vector3(cos(a), sin(a), 0.0))
			uvs.append(Vector2(u, t))
	for j in LENGTH:
		for i in RADIAL:
			var a0 := j * (RADIAL + 1) + i
			var b0 := a0 + RADIAL + 1
			idx.append_array(PackedInt32Array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _build_spray_fx() -> void:
	## t193u：喷水 / 喷气两个锥壳实例，挂在探头相机的喷嘴节点下（PROBE_FX_LAYER），默认隐藏，共用同一个网格。
	const SprayShader := preload("res://shaders/endoscope_spray.gdshader")
	_spray_nozzle = Node3D.new()
	_spray_nozzle.name = "SprayNozzle"
	_cam.add_child(_spray_nozzle)
	_spray_nozzle.transform = Transform3D(Basis.looking_at(SPRAY_AIM.normalized(), Vector3.UP), SPRAY_NOZZLE)
	var sm := _make_spray_mesh()
	for kind in ["water", "air"]:
		var mi := MeshInstance3D.new()
		mi.name = "SprayWater" if kind == "water" else "SprayAir"
		mi.mesh = sm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 16384.0
		mi.ignore_occlusion_culling = true
		mi.layers = PROBE_FX_LAYER
		mi.visible = false
		var mat := ShaderMaterial.new()
		mat.shader = SprayShader
		mat.render_priority = 60
		if kind == "water":
			mat.set_shader_parameter("mode", 0.0)
			mat.set_shader_parameter("length_m", 0.075)
			mat.set_shader_parameter("r0", 0.0007)
			mat.set_shader_parameter("r1", 0.0075)
			mat.set_shader_parameter("droop", 0.0)
			mat.set_shader_parameter("tint_a", Color(0.90, 0.90, 0.70))
		else:
			mat.set_shader_parameter("mode", 1.0)
			mat.set_shader_parameter("length_m", 0.09)
			mat.set_shader_parameter("r0", 0.0010)
			mat.set_shader_parameter("r1", 0.036)
			mat.set_shader_parameter("droop", 0.0)
			mat.set_shader_parameter("tint_b", Color(0.88, 0.97, 1.0))
		mi.material_override = mat
		_spray_nozzle.add_child(mi)
		if kind == "water":
			_spray_water_mi = mi
			_spray_water_mat = mat
		else:
			_spray_air_mi = mi
			_spray_air_mat = mat


## 测试 / 调试：喷射状态。
func spray_state() -> Dictionary:
	return {
		"mode": spray_mode(), "water": spray_water, "air": spray_air, "lens": lens_wet,
		"water_visible": _spray_water_mi != null and _spray_water_mi.visible,
		"air_visible": _spray_air_mi != null and _spray_air_mi.visible,
	}


func _content_targets(sid: int) -> Dictionary:
	## 当前探头所在肠段的显示目标（t191u：气液比 + 管腔撑开，算法见 lumen_metrics）
	var out := lumen_metrics(0.0, 0.0, 0.0, 0.0)
	if sid < 0 or _organs == null or not _organs.has_method("gut_physics"):
		return out
	var gp = _organs.call("gut_physics")
	var gs = _organs.call("gut_segments")
	if gp == null or gs == null or not bool(gs.ok):
		return out
	# t210u C：肠壁扩张被邻近肠袢夹紧时，管腔扩张度按同一比例缩小（C 关 = 1，与旧版相同）
	var ck := float(_organs.call("gut_swell_clamp_ratio", sid)) if _organs.has_method("gut_swell_clamp_ratio") else 1.0
	return lumen_metrics(float(gs.get_value(sid, "fluid_ml")), float(gs.get_value(sid, "gas_ml")),
		float(gp.capacity_of(sid)), clampf(float(gs.get_value(sid, "pressure")) / 100.0, 0.0, 1.0) * ck)


## t191u：肠段内容物 → 内窥镜液面 / 管腔扩张（纯函数，测试直接调）。
##   ex    = 管腔扩张度 = 压力（占容比，0..1）；有效半径 rad = R0·(1 + 0.6·ex)，截面 ×(1 + 0.6·ex)²
##   share = 液体 / (液 + 气)
##   lf    = (液 / 容量) ÷ 截面放大 × (1 - 0.45·(1 - share))   —— 液体截面占比（再经 _level_height_frac 换成液面高度）
##   注气时：ex↑（截面变大）且 share↓（气体穹顶压液面）→ 同样液量液面平滑、单调下降；抽气 / 放气则回升。
##   fold_flat = 皱襞展平（ex 0.08→0.85 平滑到 1），tension = 黏膜绷紧（高光 / 透红 / 血管显露，ex^1.3）
static func lumen_metrics(fml: float, gml: float, cap: float, press: float) -> Dictionary:
	var ex := clampf(press, 0.0, 1.0)
	var rk := 1.0 + LUMEN_EXPAND * ex
	var out := {"lf": 0.0, "gf": 0.0, "press": ex, "expand": ex, "rad": LUMEN_R0 * rk,
		"share": 1.0, "fold_flat": smoothstep(0.08, 0.85, ex), "tension": pow(ex, 1.3), "level_frac": 0.0}
	fml = maxf(fml, 0.0)
	gml = maxf(gml, 0.0)
	if cap <= 1e-3 or fml + gml <= 1e-3:
		return out
	var share := fml / maxf(fml + gml, 1e-4)
	var lf := (fml / cap) / (rk * rk) * (1.0 - LUMEN_GAS_DROP * (1.0 - share))
	lf = clampf(lf, 0.0, 0.92)
	if fml > 0.05:
		lf = maxf(lf, 0.04)   # 少量液体也要看得见
	out["share"] = share
	out["lf"] = lf
	out["gf"] = clampf(gml / cap, 0.0, 1.0)
	out["level_frac"] = _level_height_frac(lf)
	return out


## 测试 / HUD：当前（平滑后）内窥镜管腔视图状态。
func lumen_view_state() -> Dictionary:
	var tg := _content_targets(tip_segment_id() if active else -1)
	tg["smooth_lf"] = _content_lf
	tg["smooth_ex"] = _content_ex
	tg["fov"] = _cam.fov if _cam != null else PROBE_FOV
	tg["scope_dil_key"] = _scope_dil_key
	return tg


## t191u：探头所在肠段的着色器径向扩张额外放大（organ_vertex.gdshaderinc scope_dil：x/y = 该段 along 区间，z = 过渡宽，w = 增益）。
## 只在换段 / 开关时写一次材质参数；sid < 0 = 关。
func _push_scope_dilate(sid: int) -> void:
	if _organs == null or not is_instance_valid(_organs):
		_scope_dil_key = ""
		return
	var kind := ""
	var v := Vector4.ZERO
	if sid >= 0 and _organs.has_method("gut_segments"):
		var gs = _organs.call("gut_segments")
		if gs != null and bool(gs.ok) and sid < gs.count():
			kind = str(gs.get_value(sid, "kind"))
			var a0 := float(gs.get_value(sid, "along0"))
			var a1 := float(gs.get_value(sid, "along1"))
			var apm := absf(a1 - a0) / maxf(float(gs.get_value(sid, "s1")) - float(gs.get_value(sid, "s0")), 1e-4)
			v = Vector4(minf(a0, a1), maxf(a0, a1), SCOPE_DIL_EDGE_M * apm, SCOPE_DIL_GAIN)
	var key := "%s:%d" % [kind, sid] if kind != "" else ""
	if key == _scope_dil_key:
		return
	_scope_dil_key = key
	var meshes = _organs.get("organ_meshes")
	if not (meshes is Array):
		return
	for mi in meshes:
		if not is_instance_valid(mi):
			continue
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		var k := str((mi as Node).get_meta("organ_kind", ""))
		if k in ["small_intestine", "colon", "stomach", "esophagus"]:
			mat.set_shader_parameter("scope_dil", v if k == kind else Vector4.ZERO)
	if _organs.has_method("mark_gut_clamp_dirty"):
		_organs.call("mark_gut_clamp_dirty")   # t210u C：探头段额外扩张也要算进净空


static func _level_height_frac(area_frac: float) -> float:
	## 圆管截面：液体面积占比 → 液面高度占直径比（近似反函数，0..1）
	var a := clampf(area_frac, 0.0, 1.0)
	if a < 0.5:
		return 0.5 * pow(2.0 * a, 0.67)
	return 1.0 - 0.5 * pow(2.0 * (1.0 - a), 0.67)


func _update_content_overlay(snap: bool = false) -> void:
	if _content_mi == null or _content_mat == null:
		return
	var tg := _content_targets(tip_segment_id() if active else -1)
	var k := 1.0 if snap else clampf(get_process_delta_time() * 4.0, 0.0, 1.0)
	_content_lf = lerpf(_content_lf, float(tg["lf"]), k)
	_content_gf = lerpf(_content_gf, float(tg["gf"]), k)
	_content_press = lerpf(_content_press, float(tg["press"]), k)
	_content_ex = lerpf(_content_ex, float(tg["expand"]), k)
	_push_scope_dilate(tip_segment_id() if active else -1)
	if _cam != null:
		var fov: float = _scope_option("endoscope_fov", PROBE_FOV)
		_cam.fov = fov + PROBE_FOV_EXPAND * smoothstep(0.1, 1.0, _content_ex) if active else fov
	if float(tg["lf"]) < 0.005 and _content_lf < 0.012:
		_content_lf = 0.0
	if float(tg["gf"]) < 0.005 and _content_gf < 0.012:
		_content_gf = 0.0
	var show := active and (_content_lf > 0.0 or _content_gf > 0.0 or _content_ex > 0.02 or spray_water > 0.003 or spray_air > 0.003 or lens_wet > 0.003)
	_content_mi.visible = show
	if not show:
		return
	# 液面 = 世界水平面：镜头所在高度 ± 管腔半径，随液量平滑升高；与视角朝向无关
	var rad := LUMEN_R0 * (1.0 + LUMEN_EXPAND * _content_ex)
	var cy := _cam.global_position.y if _cam != null else _tip.global_position.y
	var level := cy - rad + 2.0 * rad * _level_height_frac(_content_lf)
	_content_mat.set_shader_parameter("liquid_level", level)
	_content_mat.set_shader_parameter("liquid_amt", _content_lf)
	_content_mat.set_shader_parameter("gas_amt", _content_gf)
	_content_mat.set_shader_parameter("pressure", _content_press)
	_content_mat.set_shader_parameter("expand", _content_ex)
	_content_mat.set_shader_parameter("tension", pow(_content_ex, 1.3))
	_content_mat.set_shader_parameter("lumen_rad", rad)
	_content_mat.set_shader_parameter("spray_water", spray_water)
	_content_mat.set_shader_parameter("spray_air", spray_air)
	_content_mat.set_shader_parameter("lens_wet", lens_wet)
	_content_mat.set_shader_parameter("time_phase", fmod(float(Time.get_ticks_msec()) * 0.001, 600.0))


func _build_probe_light() -> void:
	if probe_light_omni:
		# 全向灯：灯放在先端部镜头前方 6 mm（腔内，摄像机看不到灯本身）；范围 / 衰减 / 能量与聚光灯一致
		_lamp = OmniLight3D.new()
		_lamp.name = "ScopeLamp"
		_lamp.light_energy = SPOT_ENERGY
		_lamp.light_color = Color(1.0, 0.97, 0.92)
		_lamp.omni_range = 0.14
		_lamp.omni_attenuation = SPOT_DECAY
		_lamp.shadow_enabled = false
		_lamp.light_cull_mask = ORGAN_LIGHT_LAYER
		_lamp.light_specular = 0.1
		_lamp.position = Vector3(0.0, 0.0, -0.006)
		_tip.add_child(_lamp)
		return
	# 同轴照明：暗、近距离、只照脏器层，不投影
	_spot = SpotLight3D.new()
	_spot.name = "ScopeLight"
	_spot.light_energy = SPOT_ENERGY
	_spot.light_color = Color(1.0, 0.97, 0.92)
	_spot.spot_range = 0.14
	_spot.spot_angle = SPOT_ANGLE
	_spot.spot_attenuation = SPOT_DECAY
	_spot.spot_angle_attenuation = SPOT_ANGLE_ATTEN
	_spot.shadow_enabled = false
	_spot.light_cull_mask = ORGAN_LIGHT_LAYER
	_spot.light_specular = 0.1
	_tip.add_child(_spot)


func _set_layers(n: Node, layers: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = layers
	for c in n.get_children():
		_set_layers(c, layers)


## 占位材质：unshaded（灯窗 / 镜头）或只漫反射（关镜面，避开 Mobile FP16 光照黑块，HANDOFF 第 7 节第 12 条）。
func _flat_mat(c: Color, unshaded: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


## 静态圆管：每个中心线点 sub 圈，每圈 sides+1 个顶点（UV.y = 点序号，UV.x = 圆周）。
func _build_tube_mesh(sides: int, sub: int) -> ArrayMesh:
	var rings := (NPTS - 1) * sub + 1
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var ind := PackedInt32Array()
	for r in rings:
		var t := float(r) / float(sub)
		for k in sides + 1:
			var a := TAU * float(k) / float(sides)
			v.append(Vector3(cos(a), sin(a), t) * 0.001)
			n.append(Vector3(cos(a), sin(a), 0.0))
			uv.append(Vector2(float(k) / float(sides), t))
	for r in rings - 1:
		for k in sides:
			var a0 := r * (sides + 1) + k
			var b0 := a0 + sides + 1
			ind.append_array([a0, a0 + 1, b0, a0 + 1, b0 + 1, b0])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = ind
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## 中心线：[尖端 → 沿路径回到体外起点]（NPTS_PATH 点：最后 BEND_LEN + 2 cm 加密 NPTS_BEND 点，其余均匀）
## + [体外起点 → 显示器接口] 的悬垂曲线（其余点）。长路线（3.4 m）也是固定点数，弯曲部叠加 _bend_at 偏移。
func _update_tube() -> void:
	var near_len := minf(depth, BEND_LEN + 0.02)
	var far_len := depth - near_len
	for k in NPTS_PATH:
		var s: float
		if k < NPTS_BEND:
			s = depth - near_len * float(k) / float(NPTS_BEND)
		else:
			s = depth - near_len - far_len * float(k - NPTS_BEND) / float(NPTS_PATH - 1 - NPTS_BEND)
		var p := tube_position_at(maxf(s, 0.0))
		# t170u：w = 1 = 该点在体内（上层显示只画这一段）
		var inb := 1.0 if (s > path.entry_s + 0.002 and not path.is_outside(s)) else 0.0
		_pts[k] = Vector4(p.x, p.y, p.z, inb)
	# t148u：显示器是无线的 → 体外只剩一小段自由尾段（TAIL_LEN，末端略下垂）；tail_anchor 预留给将来的随身设备
	var s0 := path.position_at(0.0)
	var out_dir: Vector3 = -(path.axis_fn.call() as Vector3)
	var m := tail_end()
	var c1 := s0 + out_dir * TAIL_LEN * 0.4
	var c2 := m + (s0 - m) * 0.3 + Vector3.DOWN * TAIL_DROOP * 0.3
	var n_ext := NPTS - NPTS_PATH
	for k in n_ext:
		var t := float(k + 1) / float(n_ext)
		var u := 1.0 - t
		var p := s0 * (u * u * u) + c1 * (3.0 * u * u * t) + c2 * (3.0 * u * t * t) + m * (t * t * t)
		_pts[NPTS_PATH + k] = Vector4(p.x, p.y, p.z, 0.0)
	_tube_mat.set_shader_parameter("pts", _pts)
	_tube_mat.set_shader_parameter("npts", NPTS)
	_update_overlay()


## t170u：上层显示的条件 = 透视 + 显示路径（不是内脏模式 / 透视关 / 透视不显示路径），且镜子已插入体内（模式中或保持中）。
func overlay_wanted() -> bool:
	var o := _organs
	if o == null or path == null or not (active or held or extracting):
		return false
	if depth <= path.entry_s + 0.002:
		return false
	if bool(o.get("viscera_only")):
		return false
	return bool(o.get("gut_route_enabled")) and bool(o.get("xray_enabled")) and float(o.get("xray_amount")) > 0.05 and bool(o.get("show_organs"))


func _build_overlay() -> void:
	_ov_tube = MeshInstance3D.new()
	_ov_tube.name = "OverlayTube"
	_ov_tube.mesh = _tube.mesh
	_ov_mat = ShaderMaterial.new()
	_ov_mat.shader = OVERLAY_SHADER
	_ov_mat.set_shader_parameter("radius", TUBE_R * 1.15)
	_ov_mat.render_priority = 100
	_ov_tube.material_override = _ov_mat
	_ov_tube.layers = TUBE_LAYER
	_ov_tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ov_tube.custom_aabb = _tube.custom_aabb
	_ov_tube.visible = false
	_rig.add_child(_ov_tube)
	_ov_tip = Node3D.new()
	_ov_tip.name = "OverlayTip"
	_ov_tip.visible = false
	_rig.add_child(_ov_tip)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.no_depth_test = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(1.0, 0.55, 0.12, 0.9)
	sm.render_priority = 101
	var ball := MeshInstance3D.new()
	ball.name = "Head"
	var sp := SphereMesh.new()
	sp.radius = TIP_R * 2.0
	sp.height = TIP_R * 4.0
	sp.radial_segments = 12
	sp.rings = 6
	ball.mesh = sp
	ball.material_override = sm
	ball.layers = TUBE_LAYER
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ov_tip.add_child(ball)
	var lbl := Label3D.new()
	lbl.name = "HeadLabel"
	lbl.text = "镜头"
	lbl.font_size = 24
	lbl.pixel_size = 0.0007
	lbl.no_depth_test = true
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.modulate = Color(1.0, 0.75, 0.35)
	lbl.outline_size = 6
	lbl.render_priority = 102
	lbl.position = Vector3(0, TIP_R * 2.0 + 0.012, 0)
	lbl.layers = TUBE_LAYER
	_ov_tip.add_child(lbl)


func _update_overlay() -> void:
	if _ov_tube == null:
		return
	var on := overlay_wanted()
	_ov_tube.visible = on
	_ov_tip.visible = on
	if not on:
		return
	_ov_mat.set_shader_parameter("pts", _pts)
	_ov_mat.set_shader_parameter("npts", NPTS)
	_ov_tip.global_position = tip_world()


## 测试用：当前写进着色器的中心线点。
func tube_points() -> PackedVector4Array:
	return _pts


## 体外尾段末端（世界）：有 tail_anchor 就接上去，否则从体外起点沿出口方向 TAIL_LEN、略下垂。
func tail_end() -> Vector3:
	if tail_anchor and is_instance_valid(tail_anchor) and tail_anchor.is_inside_tree():
		return tail_anchor.global_position
	var s0 := path.position_at(0.0)
	var out_dir: Vector3 = -(path.axis_fn.call() as Vector3)
	return s0 + out_dir * TAIL_LEN + Vector3.DOWN * TAIL_DROOP


# ------------------------------------------------------------------ t147u：保持 / 取出 / 续上 / 自回正 / 画面更新策略（HANDOFF §12.12）
## 新插入的条件：活着、没开俯视地图。阴道互动进行中时阴道位置由 SitesScript.block_reason 之外再挡（同一个阴道撑开通道会打架）。
func _can_enter_any() -> bool:
	var g := _game()
	if g and g.get("map_view") and bool(g.get("map_view").get("is_open")):
		return false
	return true


## 已插入（含保持中、取出中）。
func is_inserted() -> bool:
	return (active or held) and path != null


## 开机：显示器显示画面；取出完成 / 关机后为 false（显示器黑屏）。
func is_powered() -> bool:
	return is_inserted()


## 退出模式但保持插入：撤掉相机 / 播放模式 / 定身接管，形变 / 插入管 / 画面继续（_process 照常 _update）。
func _detach() -> void:
	if not active:
		return
	active = false
	reset_flow_rates()
	set_tool_trigger(false)
	held = true
	hold_dir = 0
	_rotating = false
	view_control = false
	fullscreen = false
	recentering = true
	_release_player()
	mode_changed.emit(false)
	view_control_changed.emit(false)


## 保持中的镜子重新进入内窥镜模式（位置 / 阶段 / 关口状态原样续上）。
func resume() -> bool:
	if not held or extracting or player == null or not _access_allowed():
		return false
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return false
	_attach_player()
	held = false
	active = true
	depth_goal = depth
	if _viewport:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if _owns_camera:
		_frame_camera()
	_update(0.0)
	mode_changed.emit(true)
	view_control_changed.emit(false)
	return true


## 「取出内窥镜」：较快恒速退回体外起点，然后关机（显示器黑屏）。内窥镜模式里点 → 抽出过程中留在模式里看着它退出来，到底自动退出模式。
func extract() -> bool:
	if not is_inserted() or extracting:
		return false
	extracting = true
	reset_flow_rates()
	set_tool_trigger(false)
	hold_dir = 0
	bursting = false
	gate_charge = 0.0
	gate_cur = -1
	gate_dir = 0
	if view_control:
		view_control = false
		_rotating = false
		view_control_changed.emit(false)
	recentering = true
	depth_goal = 0.0
	return true


## 附身切换 / 测试用：不管在不在体内，立刻关机。
func force_off() -> void:
	_shutdown()


func _attach_player() -> void:
	# t170u：对分身使用时不接管玩家相机 / 姿势（玩家照常第一人称看着她）
	_owns_camera = can_enter_classic() and not using_on_other()
	_standing = _owns_camera and str(player.get("occupancy")) == ""
	_resume_play_mode = -1
	if not _owns_camera:
		return
	_resume_play_mode = int(player.get("play_mode")) if "play_mode" in player else -1
	if player.has_method("set_play_mode") and _resume_play_mode != 0:
		player.call("set_play_mode", 0)
	if _standing and player.has_method("set_body_mode_hold"):
		player.call("set_body_mode_hold", true)


func _release_player() -> void:
	if _owns_camera and player and player.has_method("clear_orbit_anchor"):
		player.call("clear_orbit_anchor")
	if _standing:
		if player and player.has_method("set_body_mode_hold"):
			player.call("set_body_mode_hold", false)
		if player and player.has_method("tp_home") and str(player.get("occupancy")) == "":
			player.call("tp_home", false)
	_standing = false
	if _resume_play_mode > 0 and player and player.has_method("set_play_mode"):
		player.call("set_play_mode", _resume_play_mode)
	_resume_play_mode = -1
	_owns_camera = false


## 预留（t148u）：尾段末端接到 n（null = 自由尾段）。
func set_tail_anchor(n: Node3D) -> void:
	tail_anchor = n


## 全屏 / 拖动转向（不需要 view_control；endoscope_ui 全屏时用）。
func begin_free_rotate() -> bool:
	if not active:
		return false
	_rotating = true
	recentering = false
	_since_rotate = 0.0
	return true


## t147u 自回正：不在视角控制（或全屏里停手 RECENTER_DELAY 秒后）时，yaw / pitch 指数回到 0（路径切线 = 初始朝向）。
func _recenter(delta: float) -> void:
	if _rotating:
		_since_rotate = 0.0
		return
	_since_rotate += delta
	if not recentering or (fullscreen and _since_rotate < RECENTER_DELAY) or (view_control and not fullscreen):
		return
	if yaw == 0.0 and pitch == 0.0:
		recentering = false
		return
	var k := 1.0 - exp(-RECENTER_RATE * delta)
	yaw = lerpf(yaw, 0.0, k)
	pitch = lerpf(pitch, 0.0, k)
	if absf(yaw) < 1e-4:
		yaw = 0.0
	if absf(pitch) < 1e-4:
		pitch = 0.0


## 探头视口更新策略（每帧）：模式里 = 每帧；保持中 = 有「内窥镜显示器」在屏幕上才隔帧更新，否则停（形变仍每帧算）。
func feed_policy() -> String:
	if not is_powered():
		return "off"
	if active:
		return "always"
	for m in get_tree().get_nodes_in_group("endoscope_monitors"):
		if is_instance_valid(m) and m.has_method("is_watched") and bool(m.call("is_watched")):
			return "half"
	return "idle"


func _update_feed() -> void:
	if _viewport == null:
		return
	var want := VIEW_SIZE_FULL if (active and fullscreen) else VIEW_SIZE
	if _viewport.size != want:
		_viewport.size = want
	match feed_policy():
		"always":
			_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		"half":
			_feed_frame += 1
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if _feed_frame % 2 == 0 else SubViewport.UPDATE_DISABLED
		_:
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _vagina_mode_on() -> bool:
	var sb := subject()
	var vm: Node = sb.call("get_vagina_mode") if sb and sb.has_method("get_vagina_mode") else null
	return vm != null and bool(vm.call("is_active"))


## 保持中的阴道内窥镜占着阴道撑开通道（vulva inserter / canal dilate）→ 这时不让进阴道互动（GameRoot.can_toggle_vagina 用）。
func blocks_vagina_mode() -> bool:
	return is_inserted() and site == "vagina" and not using_on_other()   # t170u：插在分身身上时不挡自己的阴道互动
