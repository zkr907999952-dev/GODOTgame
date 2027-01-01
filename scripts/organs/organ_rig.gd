extends Node
## 体内脏器 + 腹壁透视 + 软组织互动（移植自网页 rouchangmoniqi3 figure.tsx）。
##
## - 资源：tools/bake_organs.py 把网页的 intestines.glb / pelvis.glb 按网页同款流程摆进腹腔，
##   并烘好蒙皮权重（C_Hip_a / C_Spine_a..d）与肠蠕动参数，输出 assets/organs/organs_mesh.bin。
## - 透视：躯干皮肤换成 skin_xray（挖孔）+ skin_xray_fade（半透明覆盖层），与网页 attachXray 一致。
## - 互动：拖拽（setTissueDrag）/ 击腹（BellyStrike + 肠蠕动兴奋）。其余模式（拳头/刺刀/肚脐）仍为占位。

const PACK_PATH := "res://assets/organs/organs_mesh.bin"
const META_PATH := "res://assets/organs/organs_meta.json"
## 0.4.60（GB-32.2）：经典模式小肠（0.4.46 重建前原 Tunntarm）+ 对应中心路线。
const SI_CLASSIC_PACK := "res://assets/organs/si_classic.bin"
const SI_CLASSIC_ROUTE := "res://assets/organs/gut_route_si_classic.json"
const SI_MODE_REALISTIC := "realistic"
const SI_MODE_CLASSIC := "classic"
const SKIN_SHADER := preload("res://shaders/skin_xray.gdshader")
const SKIN_FADE_SHADER := preload("res://shaders/skin_xray_fade.gdshader")
const ORGAN_SHADER := preload("res://shaders/organ.gdshader")
const RING_SHADER := preload("res://shaders/fx_ring.gdshader")
const TEX := {
	0: ["res://assets/organs/colon_tile_albedo.png", "res://assets/organs/colon_tile_normal.png"],
	1: ["res://assets/organs/small_tile_albedo.png", "res://assets/organs/small_tile_normal.png"],
	2: ["res://assets/organs/stomach_tile_albedo.png", "res://assets/organs/stomach_tile_normal.png"],
	3: ["res://assets/organs/esophagus_tile_albedo.png", "res://assets/organs/esophagus_tile_normal.png"],
}
## 0.4.56（GB-29）上消化道：胃 / 食管（tools/gb29_upper_gi.py 程序化生成，双层壁：外浆膜 + 内黏膜，UV.x ≥ 50 = 内壁）
const UPPER_GI_KINDS := ["esophagus", "stomach"]
## 网页默认 abdomenXray = 0.38（X 键在 0 / 0.38 间切换）
const XRAY_DEFAULT := 0.38
## 光照层：腹内补光只照脏器
const ORGAN_LIGHT_LAYER := 1 << 19
const STRIKE_LIFE := 3.6
const InsertTools := preload("res://scripts/organs/insert_tools.gd")
const PropMeshes := preload("res://scripts/organs/prop_meshes.gd")
const SKIN_CULL_MARGIN := VulvaSystem.SKIN_CULL_MARGIN
const SKIN_DECAL_LAYER := 1 << 14  # 伤口贴花只投到躯干皮肤（Decal.cull_mask）
const CHAR_LIGHT_LAYER := 1 << 17  # 只照角色的补光层（= lighting_rig.CHAR_LIGHT_LAYER，CameraFill）
## 网页 findCrotch / findAnus 在本模型上的结果（骨架静止空间）
const CROTCH_REST := Vector3(0.0, 0.9024, 0.105)
const ANUS_REST := Vector3(0.0, 0.8969, -0.0021)
const SPEC_LABIA_SPREAD := 0.92

# --- 公共状态（HUD 读写）
var xray_enabled: bool = true
## t197u：透视独立。新放置的分身为 true：不跟随受控角色的透视同步，全局透视开关也只在它自己被控制时作用于它。
var xray_independent: bool = false
var xray_amount: float = XRAY_DEFAULT
var _xray_sphere_ab: Vector3 = Vector3.ZERO
var _sphere_needs_xray := false
var _xray_sphere_r: float = 0.0
var _xray_sphere_k: float = 1.0
var show_organs: bool = true
## 0.4.58（GB-33）内脏模式：隐藏皮肤 / 头发 / 衣物 / 手术腹网 / 腹腔袋 / 断面壁 / 皮瓣等身体表层，
## 只显示内脏（不透明正常材质，照常蒙皮跟随骨骼）。用渲染层实现：身体表层网格临时只放到
## VISCERA_BODY_LAYER，主视图相机与灯光阴影投射掩码去掉这一层；断面相机只看自己的断面层，不受影响。
const VISCERA_BODY_LAYER := 1 << 2
var viscera_only: bool = false
## 0.4.60：小肠模式（真实=当前重建管；经典=0.4.46 前原模型）。默认真实。
var si_mode: String = SI_MODE_REALISTIC
var _si_mi: MeshInstance3D = null
var _vb_saved_layers: Dictionary = {}   # instance id -> 原 layers
var _vb_saved_nodes: Dictionary = {}    # instance id -> WeakRef
var _vb_cam_saved: Dictionary = {}
var _vb_light_saved: Dictionary = {}
var interact_mode: String = "drag"
var strike_force: float = 0.52
var strike_range: float = 0.32
var strike_rebound: float = 0.72
## 肠蠕动参数（HUD 透视区可调，网页 gutAmp / gutSpeed + Godot 版额外的波密度 / 分节）
const PERI_DEFAULTS := {"gut_amp": 0.3, "gut_speed": 0.5, "peri_waves": 1.55, "peri_seg": 1.0}
var gut_amp: float = 0.3  # 蠕动幅度 0..1
var gut_speed: float = 0.5  # 蠕动速度 0..1
var peri_waves: float = 1.55  # 沿肠管同时存在的蠕动波数（波长 = 1/波数）
var peri_seg: float = 1.0  # 分节收缩（结肠袋 / 混合运动）强度倍数 0..2
var peristalsis_on: bool = true
var _anchor_peri_amp := 0.3
var _peri_clock: Vector3 = Vector3.ZERO

var ready_ok: bool = false
var frozen: bool = false  # 死亡后停止呼吸式蠕动 / 肚脐驱动，网格仍跟随骨骼
var meta: Dictionary = {}
var organ_meshes: Array[MeshInstance3D] = []
var skin_meshes: Array[MeshInstance3D] = []

var _skel: Skeleton3D
var _spine_i: int = -1
var _navel_rest: Vector3 = Vector3(0.0, 1.06, 0.114)
var _prof_tex: ImageTexture
var _pending_widths: Array[ShaderMaterial] = []
var _skin_widths: Dictionary = {}
var _skin_fades: Dictionary[ShaderMaterial, ShaderMaterial] = {}
var _sphere_dirty := false
var _skin_mats: Array[ShaderMaterial] = []
var last_step_usec: int = 0
var _organ_mats: Array[ShaderMaterial] = []
var _all_mats: Array[ShaderMaterial] = []
var _time: float = 0.0
var _gut_exc: float = 0.0
var _waves: Array = []  # {p: Vector3 (ab-local), t, force, range, rebound}
## 弹道通道（ab-local）：{a, d, len, rad}
var _ball_ch: Array = []
const BALL_MAX := 4
## 特写果冻挤开（ab-local）：随弹头穿过推进，停留时缓慢回弹。
var _jello: Dictionary = {}
var _ball_travel: float = 99.0
var _gut_aabb: AABB = AABB()
var _uterus_aabb: AABB = AABB()
## 阴道扩张器形变（ab-local uniforms；w<=0 关闭）
var _spec_o: Vector4 = Vector4.ZERO
## 0.4.11：阴道跟随脱出子宫颈的拉伸参数（ab-local）。
var _canal_stretch_on: float = 0.0
var _hidden_kinds: Dictionary = {}
var _canal_os_rest: Vector3 = Vector3.ZERO
var _canal_os_now: Vector3 = Vector3.ZERO
var _canal_open_rest: Vector3 = Vector3.ZERO
var _spec_d: Vector4 = Vector4.ZERO
var _spec_u: Vector4 = Vector4.ZERO
var _spec_m: Vector4 = Vector4.ZERO
var _spec_spread: float = 0.0
var _spec_labia_ins: RefCounted = null
## 通道扩张环 / 子宫被球撑开（ab-local；dilate_p.x<=0 或 uter_ball.w<=0 关闭）
var _dilate_o: Vector4 = Vector4.ZERO
var _dilate_d: Vector4 = Vector4.ZERO
var _dilate_p: Vector4 = Vector4.ZERO
var _dilate_lat: Vector3 = Vector3.ZERO
var _uter_ball: Vector4 = Vector4.ZERO
var _uter_ball_p: Vector4 = Vector4.ZERO
var _uter_ball_axis: Vector3 = Vector3.ZERO
## 通道扩张延迟回缩：沿轴 32 档显示半径（瞬时扩张，~0.9s 指数回缩）。
const DILATE_BINS := 32
const DILATE_RECOIL_TAU := 0.9
var _dilate_shown: PackedFloat32Array = PackedFloat32Array()
var _dilate_s0: float = 0.0
var _dilate_s1: float = 0.0
var _stir_off: Vector3 = Vector3.ZERO
## 0.4.40（t108u）：阴道休息网格中心线相对外口→宫颈口直线的弓形偏移（ab，8 段）。杆插入时把通道拉回直线。
var _canal_bow := PackedVector3Array()
var _canal_bow_frame := Transform3D()
var _canal_bow_gap := 0.0
var _canal_bow_top := 0.0
var _canal_bow_dbg := {}
var _canal_reach_k := 0.0
var _stir_p: Vector4 = Vector4.ZERO
var _follow_o: Vector4 = Vector4.ZERO
var _follow_ax: Vector3 = Vector3.ZERO
var _follow_off: Vector3 = Vector3.ZERO
var _follow_lat: Vector3 = Vector3.ZERO
var _cervix_os: Vector4 = Vector4.ZERO
var _cervix_ax: Vector3 = Vector3.ZERO
var _cervix_p: Vector4 = Vector4.ZERO
var _uter_str: float = 0.0
var _uter_str_pivot: Vector3 = Vector3.ZERO
var _uter_str_from: Vector3 = Vector3.ZERO
var _uter_str_to: Vector3 = Vector3.ZERO
var _uter_str_len: float = 0.06
var _uter_cerv_follow: Vector3 = Vector3.ZERO
var _uter_cerv_target_w: Vector3 = Vector3.ZERO
var _uter_cerv_follow_on := false
## Cached rest-space canal (opening / cervix / axis), fitted once.
var _canal_rest: Dictionary = {}
var _gut_along_cache: Dictionary = {}
var _viscera_pick_cache: Array = []
var _viscera_pick_ready := false
var _canal_posed: Dictionary = {}
var _canal_posed_stamp := -1
var _canal_posed_builds := 0
var _uterus_phys_on: float = 0.0
var _uterus_phys_cut: float = 2.0
var _uterus_phys_origin: Vector3 = Vector3.ZERO
var _uterus_phys_axis: Vector3 = Vector3(0, 1, 0)
var _uterus_phys_blend: float = 0.007

# 钢球顶到宫底后的轴向顶起（米）；默认 0，与手术取出用的 canal_stretch 分开。
var _fundus_lift: float = 0.0
var _lift_rest_xf := {}  # MeshInstance -> rest local Transform3D
var _uter_belly := Vector4.ZERO  # 与拳交同一套皮肤鼓包：(cx, cy, over, on)
var _uter_belly_lean := Vector2.ZERO
var _uter_belly_par := Vector4(1.4, 0.70, 0.7, 1.0)
var _uter_belly_over_s: float = 0.0  # 时间平滑后的鼓包量
var _uter_belly_hold: bool = false  # 自检探针：不要被每帧的真实顶出量清掉
const INCISION_NEAR := 0.040
const BELLY_SOFT := 0.045  # 宫底接近腹壁前就开始鼓起的距离
const BELLY_SPREAD_MAX := 1.25  # 鼓包半径上限 = 0.16 m × 1.25
const INCISION_FAR := 0.100
const INCISION_GAP := 0.012
const BELLY_RELAX_TAU := 0.65
const BELLY_RISE_TAU := 0.22
var _fundus_open_ab: Vector3 = Vector3.ZERO
var _fundus_cerv_ab: Vector3 = Vector3.ZERO
var _fundus_axis_ab: Vector3 = Vector3(0, 1, 0)
var _lift_owns_stretch := false

# 拳交脏器软体（弹簧）：杆参数与子宫位移滞后于拳头
var _rod_reach_s: float = 0.0
var _rod_dir_s: Vector3 = Vector3(0, 1, 0)
var _rod_tip_s: float = 0.0
var _rod_shaft_s: float = 0.0
var _rod_mix_s: float = 0.0
var _uter_off: Vector3 = Vector3.ZERO
var _uter_off_v: Vector3 = Vector3.ZERO
var _uter_tilt: float = 0.0
var _uter_tilt_v: float = 0.0
var _uter_tilt_ax: Vector3 = Vector3.RIGHT
var _uter_sq: float = 0.0
var _uter_sq_v: float = 0.0
var _uter_sq_ax: Vector3 = Vector3.FORWARD
var _uter_press: float = 0.0
var _fist_depth_prev: float = 0.0
var _fist_depth_vel: float = 0.0
var last_ballistic: Dictionary = {}
const DRAG_LIMIT := 0.08
var _drag_active: bool = false
var _drag_grab: Vector3 = Vector3.ZERO
var _drag_target: Vector3 = Vector3.ZERO
var _drag_off: Vector3 = Vector3.ZERO
var _drag_vel: Vector3 = Vector3.ZERO
var _drag_prev_target := Vector3.ZERO
var _drag_depth := 0.0
var _drag_speed := 0.0
var _drag_hold := 0.0
var _drag_load := 0.0
var _drag_cue := 0.0
var _drag_recoil_rate := 22.0
var _drag_stiffness := 0.0
var _drag_damping := 0.0
var _frame: Transform3D = Transform3D.IDENTITY  # ab-local → world (orthonormal)
var _ellipsoid_c: Vector3 = Vector3(0.0, -0.03, -0.1)
## 透视窗口椭球（腹前壁，肚脐空间）。与拖拽碰撞体分开，保证开孔在看得见的腹部。
var _hole_c: Vector3 = Vector3(0.0, -0.02, 0.03)
var _hole_r: Vector3 = Vector3(0.10, 0.16, 0.10)
var _ellipsoid_r: Vector3 = Vector3(0.13, 0.19, 0.1)
var _ring: MeshInstance3D
var _poke: MeshInstance3D
var _ring_mat: ShaderMaterial
var _poke_mat: ShaderMaterial
var _light: OmniLight3D
## 拳交 / 刺刀 / 长刺刀（insert_tools.gd：网页 FistPlay + BayonetPlay）
var tools: InsertTools = InsertTools.new()
var _tool_grab: bool = false
var _tool_plane_n: Vector3 = Vector3.FORWARD
var _tool_plane_p: Vector3 = Vector3.ZERO
var _arm: MeshInstance3D
var _knife: MeshInstance3D
var _knife_long: MeshInstance3D
var _marker: MeshInstance3D
var _marker_mat: ShaderMaterial
var _decals: Array[Decal] = []
var _colon_end_rest: Variant = null
## 网页 GutHealth：肠道「受损」度 0..1（伤口越多越红，组织更软）
var gut_health: float = 0.0
## 拳交兴奋 → 呼吸加深（网页 arousal → breath boost）；由本体 / 分身设置
var secondary: RefCounted = null
var sensation := preload("res://scripts/character/character_sensation.gd").new()
var sensation_scope: Node = null
var face_expression: RefCounted = null:
	set(value):
		face_expression = value
		if value:
			value.sensation = sensation


func bind_sensation_scope(scope: Node) -> void:
	sensation_scope = scope

## 由分身 / 本体按 RefCounted 共享的已解析脏器网格缓存
static var _organ_cache: Array = []
static var _organ_bones: Array = []
static var _si_mesh_realistic: ArrayMesh = null
static var _si_mesh_classic: ArrayMesh = null
static var _si_route_classic_nodes: Array = []
static var _classic_si_tried: bool = false
static var _colon_cache: Variant = null
static var _navel_plane_cache: Variant = null

## 肚脐互动（网页 interactMode "navel" + pose "navelPoke" + navel-morph.ts）：
## 角色自己的右手食指插入肚脐；插入量 0..1（0.5 = 指尖刚接触），深度比例决定肚脐被撑深 / 撑大多少。
const NAVEL_CONTACT_T := 0.5
const NAVEL_DEPTH_BASE := 0.06
const NAVEL_DIA_BASE := 0.42
var navel_insert: float = 0.0
var navel_depth_ratio: float = 0.7
var navel_thrust: bool = false
var navel_stir: bool = false
var navel_thrust_speed: float = 0.45
var navel_thrust_start: float = 0.5
var navel_stir_speed: float = 0.55
var navel_stir_radius: float = 0.4
var navel_live: float = 0.0
var navel_stir_off: Vector2 = Vector2.ZERO
var _navel_thrust_phase: float = 0.0
var _navel_thrust_on: bool = false
var _navel_stir_phase: float = 0.0
var _navel_grab: bool = false
var _navel_t0: float = 0.0
var _navel_o: Vector3 = Vector3.ZERO
var _navel_plane_z: float = 0.006
## 0.4.06：插肚脐潮红 + 最深处按住超过 2 秒捅穿（小环切并去掉圆心皮瓣）
const NAVEL_PIERCE_HOLD := 2.0
const NAVEL_PIERCE_R := 0.016
var navel_blush: float = 0.0
var navel_pierced: bool = false
var _navel_deep_t: float = 0.0
var _blade_entry_cut: bool = false
var _blade_exit_cut: bool = false


func setup(skel: Skeleton3D) -> bool:
	_skel = skel
	add_to_group("organ_rigs")
	if _skel == null:
		push_warning("organs: no skeleton")
		return false
	_spine_i = _skel.find_bone("C_Spine_a")
	if _spine_i < 0:
		_spine_i = _skel.find_bone("C_Hip_a")
	meta = _load_meta()
	if meta.has("navel"):
		var n: Array = meta["navel"]
		_navel_rest = Vector3(n[0], n[1], n[2])
	_fit_hit_ellipsoid()
	_build_organ_aabbs()
	_install_skin_xray()
	harden_mobile_materials(false)
	_build_vulva_flaps()
	if not _build_organs():
		return false
	_build_fx()
	_setup_tools()
	_navel_plane_z = _compute_navel_plane()
	ready_ok = true
	call_deferred("_apply_saved_si_mode")
	_update_frame()
	# Park hidden FX quads at the navel (tiny) so body AABB checks stay valid.
	for q in [_ring, _poke, _marker, _arm, _knife, _knife_long]:
		q.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.01), _frame.origin)
	_push_uniforms()
	print("organs: ready meshes=", organ_meshes.size(), " skin=", skin_meshes.size(), " navel=", _navel_rest)
	return true


# ------------------------------------------------------------------ 0.4.05 外阴分瓣
const VulvaFlaps := preload("res://scripts/body/vulva/vulva_system.gd")
var vulva = null


func _build_vulva_flaps() -> void:
	var vg = meta.get("vagina", null)
	if not (vg is Dictionary):
		return
	var vs: Array = vg["vulva_skin"]
	var op: Array = vg["opening"]
	var vp := Vector3(vs[0], vs[1], vs[2])
	var best: MeshInstance3D = null
	var bn := 0
	for mi in skin_meshes:
		var m := (mi as MeshInstance3D).mesh
		if m == null or m.get_surface_count() < 1:
			continue
		var pos: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var n := 0
		for p in pos:
			if absf(p.x) < 0.017 and absf(p.y - vp.y) < 0.01 and p.z > 0.03 and p.z < 0.08:
				n += 1
		if n > bn:
			bn = n
			best = mi
	if best == null:
		return
	var ml := PackedVector3Array()
	for q in (vg.get("mouth_loop", []) as Array):
		ml.append(Vector3(q[0], q[1], q[2]))
	var vf = VulvaFlaps.new()
	if vf.build(best, vp, Vector3(op[0], op[1], op[2]), ml):
		vulva = vf
		vf.flaps_mi.add_to_group("vulva_flaps")
		if vf.soft_mat and vf.soft_mat not in _all_mats:
			_all_mats.append(vf.soft_mat)
		var extra := 0
		for mi in skin_meshes:
			if mi != best and vf.has_method("punch_other_skin"):
				extra += int(vf.call("punch_other_skin", mi))
		print("organs: vulva flaps faces=", vf.removed_faces, " slit verts=", vf.slit_verts, " rim=", vf.rim_size(), " vestibule tris=", vf.vest_tris, " holes filled=", vf.holes_filled, " extra punched=", extra)
	else:
		push_warning("organs: vulva flap split failed")


## 外阴拨开（0 = 合拢，1 = 完全拨开）。为之后的拨开工具准备的接口。
func set_vulva_spread(amount: float) -> void:
	if vulva:
		vulva.set_spread(maxf(amount, _spec_spread))


func vulva_spread() -> float:
	return vulva.spread() if vulva else 0.0


func vulva_flaps():
	return vulva


func set_speculum_deform(origin_ab: Vector3, axis_ab: Vector3, up_ab: Vector3, depth: float, half_gap: float, mixv: float, half_closed: float = 0.004, half_width: float = 0.016, corner: float = 0.004) -> void:
	if depth <= 1e-5 or mixv <= 1e-5:
		# 叶片已完全抽出时才清壁变形；阴唇开合由 set_speculum_labia 单独管。
		_spec_o = Vector4.ZERO
		_spec_d = Vector4.ZERO
		_spec_u = Vector4.ZERO
		_spec_m = Vector4.ZERO
		return
	var ax := axis_ab
	if ax.length_squared() < 1e-8:
		_spec_o = Vector4.ZERO
		_spec_d = Vector4.ZERO
		_spec_u = Vector4.ZERO
		_spec_m = Vector4.ZERO
		return
	ax = ax.normalized()
	var up := up_ab - ax * up_ab.dot(ax)
	if up.length_squared() < 1e-8:
		up = Vector3(0, 0, 1)
		up = up - ax * up.dot(ax)
	if up.length_squared() < 1e-8:
		_spec_o = Vector4.ZERO
		_spec_d = Vector4.ZERO
		_spec_u = Vector4.ZERO
		_spec_m = Vector4.ZERO
		return
	up = up.normalized()
	_spec_o = Vector4(origin_ab.x, origin_ab.y, origin_ab.z, depth)
	_spec_d = Vector4(ax.x, ax.y, ax.z, maxf(half_gap, 0.002))
	_spec_u = Vector4(up.x, up.y, up.z, maxf(half_width, 0.006))
	var canal_len := 0.055
	var cn: Dictionary = vagina_canal()
	if not cn.is_empty():
		canal_len = float(cn.get("length", canal_len))
	_spec_m = Vector4(clampf(mixv, 0.0, 1.0), maxf(half_closed, 0.002), maxf(corner, 0.001), canal_len)
	refresh_spec_center(origin_ab, ax, canal_len)


func set_speculum_labia(mixv: float, half_x: float, half_y: float, axis_ab: Vector3, up_ab: Vector3, angle_deg: float = 0.0, blade_sep: float = 0.0) -> void:
	# 阴唇按叶片截面撑开，同时用铰链把外阴皮肤拨开，避免体表挡住扩张口。
	var prev_spec := _spec_spread
	if mixv <= 1e-4:
		_spec_spread = 0.0
	else:
		# 闭合插入也要拨开到能看见叶片；开到最大时接近完全拨开。
		_spec_spread = clampf(mixv, 0.0, 1.0) * lerpf(0.48, 0.92, clampf(angle_deg / 24.0, 0.0, 1.0))
	if vulva == null:
		return
	if vulva.has_method("set_inserter"):
		if _spec_labia_ins == null:
			_spec_labia_ins = preload("res://scripts/body/vulva/envelope_inserter.gd").new()
		_spec_labia_ins.configure(half_x, half_y, clampf(mixv, 0.0, 1.0), axis_ab, up_ab, blade_sep, 0.028)
		if _spec_labia_ins.has_method("tick"):
			var dt := 0.016
			if is_inside_tree():
				dt = get_process_delta_time() if Engine.get_main_loop() else 0.016
			_spec_labia_ins.call("tick", dt)
		vulva.call("set_inserter", _spec_labia_ins if mixv > 1e-4 or bool(_spec_labia_ins.call("is_active")) else null)
	elif vulva.has_method("set_introitus_open"):
		vulva.call("set_introitus_open", half_x, half_y, clampf(mixv, 0.0, 1.0), axis_ab, up_ab, angle_deg, blade_sep)
	# 抽出 / 深度变浅 / 开合变小时必须能回弹；只有「掰开小穴」等其它动作明显更高时才保留。
	var cur := float(vulva.spread())
	if mixv <= 1e-4:
		if vulva.has_method("set_inserter"):
			vulva.call("set_inserter", null)
		_spec_labia_ins = null
	if cur <= prev_spec + 0.04 or cur <= _spec_spread + 0.04:
		vulva.set_spread(_spec_spread)
	else:
		vulva.set_spread(maxf(_spec_spread, cur))


func clear_speculum_deform() -> void:
	_spec_o = Vector4.ZERO
	_spec_d = Vector4.ZERO
	_spec_u = Vector4.ZERO
	_spec_m = Vector4.ZERO
	var keep := _spec_spread
	_spec_spread = 0.0
	_spec_labia_ins = null
	if vulva:
		if vulva.has_method("set_inserter"):
			vulva.call("set_inserter", null)
		elif vulva.has_method("set_introitus_open"):
			vulva.call("set_introitus_open", 0.0, 0.0, 0.0, Vector3(0, 1, 0), Vector3(0, 0, 1))
		if absf(vulva.spread() - keep) < 0.03 or vulva.spread() <= keep + 0.02:
			# 只清掉扩张器留下的铰链残留；「掰开小穴」进行中由动作系统继续驱动。
			if vulva.spread() > 0.0 and vulva.spread() <= maxf(keep, 0.02) + 0.02:
				vulva.set_spread(0.0)


## 通道扩张环：origin/axis 为腹部局部，depth 是球心沿轴距外口的距离，radius 是球半径。
func set_canal_dilate(origin_ab: Vector3, axis_ab: Vector3, depth: float, radius: float, mixv: float, shaft_r: float = 0.004, residual: float = 0.0, cervix_depth: float = 0.0, lateral_ab: Vector3 = Vector3.ZERO) -> void:
	if mixv <= 1e-5 or radius <= 1e-6:
		clear_canal_dilate()
		return
	var ax := axis_ab
	if ax.length_squared() < 1e-8:
		clear_canal_dilate()
		return
	ax = ax.normalized()
	refresh_canal_bow()
	var o := Vector4(origin_ab.x, origin_ab.y, origin_ab.z, depth)
	var d := Vector4(ax.x, ax.y, ax.z, maxf(radius, 0.001))
	var pv := Vector4(clampf(mixv, 0.0, 1.0), maxf(shaft_r, 0.0), clampf(residual, 0.0, 1.0), cervix_depth)
	var lat := lateral_ab - ax * lateral_ab.dot(ax)
	if o.is_equal_approx(_dilate_o) and d.is_equal_approx(_dilate_d) and pv.is_equal_approx(_dilate_p) and lat.is_equal_approx(_dilate_lat):
		return
	_dilate_o = o
	_dilate_d = d
	_dilate_p = pv
	_dilate_lat = lat
	_push_dilate_uniforms()


func clear_canal_dilate() -> void:
	# 关掉瞬时目标，保留轴线，让显示半径按延迟回缩掉。
	if _dilate_p.x <= 1e-5 and _dilate_s1 - _dilate_s0 < 1e-5:
		if _dilate_o == Vector4.ZERO and _dilate_d == Vector4.ZERO and _dilate_lat == Vector3.ZERO:
			return
	_dilate_p = Vector4.ZERO
	_dilate_lat = Vector3.ZERO
	if _dilate_s1 - _dilate_s0 < 1e-5:
		_dilate_o = Vector4.ZERO
		_dilate_d = Vector4.ZERO
	_push_dilate_uniforms()


func _dilate_instant_radius_at(along: float) -> float:
	var mixv := _dilate_p.x
	var R := _dilate_d.w
	if mixv <= 0.001 or R <= 1e-6:
		return 0.0
	var ball_s := _dilate_o.w
	var shaft := maxf(_dilate_p.y, 0.0)
	var residual := clampf(_dilate_p.z, 0.0, 1.0)
	var ds := along - ball_s
	var slice := 0.0
	if absf(ds) <= R:
		slice = sqrt(maxf(R * R - ds * ds, 0.0))
	var target := slice
	if along < ball_s and along > -0.04:
		target = maxf(target, shaft)
	if along < ball_s and residual > 0.001:
		var wake := residual * R * exp(-maxf(ball_s - along, 0.0) / maxf(R * 3.2, 0.01))
		target = maxf(target, shaft + wake)
	return target


func _dilate_shown_at(along: float) -> float:
	if _dilate_shown.size() != DILATE_BINS or _dilate_s1 - _dilate_s0 < 1e-5:
		return 0.0
	var u := clampf((along - _dilate_s0) / (_dilate_s1 - _dilate_s0), 0.0, 1.0)
	var f := u * float(DILATE_BINS - 1)
	var i := clampi(int(floor(f)), 0, DILATE_BINS - 2)
	return lerpf(_dilate_shown[i], _dilate_shown[i + 1], clampf(f - float(i), 0.0, 1.0))


## 与 shader dilate_target_radius 同一公式（含延迟回缩后的显示半径）。
func canal_dilate_radius_at(along: float) -> float:
	return maxf(_dilate_instant_radius_at(along), _dilate_shown_at(along))


func _tick_dilate_recoil(dt: float) -> void:
	if _dilate_shown.size() != DILATE_BINS:
		_dilate_shown.resize(DILATE_BINS)
		_dilate_shown.fill(0.0)
	var R := _dilate_d.w
	var ball_s := _dilate_o.w
	var active := _dilate_p.x > 0.001 and R > 1e-6
	if active:
		var smin := minf(-0.04, ball_s - R - 0.02)
		var smax := maxf(ball_s + R + 0.02, _dilate_p.w + R + 0.02)
		_dilate_s0 = smin
		_dilate_s1 = smax
	elif _dilate_s1 - _dilate_s0 < 1e-5:
		return
	var k_down := 1.0 - exp(-maxf(dt, 0.0) / DILATE_RECOIL_TAU)
	var any := 0.0
	var changed := false
	for i in DILATE_BINS:
		var along := lerpf(_dilate_s0, _dilate_s1, float(i) / float(DILATE_BINS - 1))
		var inst := _dilate_instant_radius_at(along)
		var cur := _dilate_shown[i]
		var nxt := inst if inst >= cur - 1e-7 else lerpf(cur, inst, k_down)
		if absf(nxt - cur) > 1e-6:
			changed = true
		_dilate_shown[i] = nxt
		any = maxf(any, nxt)
	if any < 1e-5 and not active:
		_dilate_shown.fill(0.0)
		_dilate_s0 = 0.0
		_dilate_s1 = 0.0
		_dilate_o = Vector4.ZERO
		_dilate_d = Vector4.ZERO
		changed = true
	if changed:
		_push_dilate_uniforms()


## 平滑下限（与 shader smooth_push 同一公式）：把半径 r 推到不小于 n，在 n±w 内二次过渡（C1、单调）。
## 返回需要增加的径向位移（>= 0）。内外壁共用，只差 n，所以外壁永远不会被内壁追上。
static func smooth_push(r: float, n: float, w: float) -> float:
	if r >= n + w:
		return 0.0
	if r <= n - w:
		return n - r
	var t := n + w - r
	return t * t / (4.0 * w)


## 子宫外膜相对内膜的壁厚（撑开时内外壁同一个场，外壁多加这一层）。
func uterus_shell_wall() -> float:
	var wall := 0.0035
	if meta.get("uterus_cavity") is Dictionary:
		wall = maxf(float((meta["uterus_cavity"] as Dictionary).get("wall_m", wall)), 0.003)
	return maxf(wall, 0.0035)


func vagina_shell_wall() -> float:
	var wall := 0.0035
	if meta.get("vagina") is Dictionary:
		var vg: Dictionary = meta["vagina"]
		if vg.has("wall_m"):
			wall = maxf(float(vg.get("wall_m", wall)), 0.003)
	return maxf(wall, 0.0035)


func vertex_shell_at(p_ab: Vector3, origin_ab: Vector3, axis_ab: Vector3, n_ab: Vector3, classify: bool, wall: float) -> float:
	var w := maxf(wall, 0.0)
	if not classify:
		return w
	if axis_ab.length_squared() < 1e-10 or n_ab.length_squared() < 1e-10:
		return 0.0
	var ax := axis_ab.normalized()
	var radial := (p_ab - origin_ab) - ax * (p_ab - origin_ab).dot(ax)
	if radial.length_squared() < 1e-10:
		return 0.0
	return maxf(w, 0.0035) if n_ab.dot(radial) > 0.0 else 0.0


const ROD_CLEAR_MARGIN := 0.0008

## 与 shader rod_clearance_offset 同一公式（0.4.39 t105u）：杆 / 球的硬下限，壁永远在杆外。
func rod_clearance_offset_at(p: Vector3, shell_wall: float = 0.0) -> Vector3:
	var R := _dilate_d.w
	if _dilate_p.x <= 0.001 or R <= 1e-6:
		return Vector3.ZERO
	var o := Vector3(_dilate_o.x, _dilate_o.y, _dilate_o.z)
	var ax := Vector3(_dilate_d.x, _dilate_d.y, _dilate_d.z)
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	var v := p - o
	var s := v.dot(ax)
	if s < -0.04 or s > _dilate_o.w + R:
		return Vector3.ZERO
	var radial := v - ax * s - _dilate_lat
	var pr := radial.length()
	var tr := _dilate_instant_radius_at(s)
	if tr <= 1e-6:
		return Vector3.ZERO
	tr += shell_wall + ROD_CLEAR_MARGIN
	if pr >= tr:
		return Vector3.ZERO
	var rdir := radial / pr if pr > 1e-6 else ax.cross(Vector3.RIGHT if absf(ax.x) < 0.9 else Vector3.UP).normalized()
	return rdir * (tr - pr)


## 0.4.40：阴道顶点位移的 CPU 镜像，与 organ_vertex.gdshaderinc 阴道分支同序（含内外壁分类）。
## l = 休息姿态顶点（腹部局部），n_ab = 休息法线（腹部局部）。自检与断面共用。
func vagina_offset_ab(l: Vector3, n_ab: Vector3) -> Vector3:
	var off := canal_bow_offset_at(l)
	var stir := canal_stir_offset_at(l + off)
	off += stir
	off += canal_link_offset_ab(l)
	off += speculum_offset_ab(l + off)
	var o := Vector3(_dilate_o.x, _dilate_o.y, _dilate_o.z)
	var ax := Vector3(_dilate_d.x, _dilate_d.y, _dilate_d.z)
	var vw := vagina_shell_wall()
	off += dilate_offset_at(l + off, vertex_shell_at(l + off, o, ax, n_ab, true, vw))
	off += cervix_canal_offset_at(l + off, n_ab, true)
	var po := prolapse_offset_ab(l + off)
	off += Vector3(po.x, po.y, po.z)
	off = canal_deform_ab(l + off) - l
	off += fundus_lift_offset_at(l + off)
	off += canal_reach_offset_at(l, l + off)
	off += rod_clearance_offset_at(l + off, vertex_shell_at(l + off, o, ax, n_ab, true, vw))
	return off


func dilate_offset_at(p: Vector3, shell_wall: float = 0.0) -> Vector3:
	# 与 shader dilate_offset 同一公式，给穿模检测用。
	var mixv := maxf(_dilate_p.x, 0.0)
	var R := _dilate_d.w
	if (mixv <= 0.001 or R <= 1e-6) and _dilate_s1 - _dilate_s0 < 1e-5:
		return Vector3.ZERO
	if R <= 1e-6:
		return Vector3.ZERO
	var o := Vector3(_dilate_o.x, _dilate_o.y, _dilate_o.z)
	var ax := Vector3(_dilate_d.x, _dilate_d.y, _dilate_d.z)
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	var v := p - o
	var s := v.dot(ax)
	var ball_s := _dilate_o.w
	var smin := minf(-0.04, ball_s - R - 0.02)
	var smax := maxf(ball_s + R + 0.02, _dilate_p.w + R + 0.02)
	if s < smin - 0.035 or s > smax + 0.035:
		return Vector3.ZERO
	var along_w := smoothstep(smin - 0.03, smin + 0.004, s) * (1.0 - smoothstep(smax - 0.004, smax + 0.03, s))
	if along_w < 0.01:
		return Vector3.ZERO
	var radial := v - ax * s - _dilate_lat
	var pr := radial.length()
	var rdir := radial / pr if pr > 1e-6 else ax.cross(Vector3.RIGHT if absf(ax.x) < 0.9 else Vector3.UP).normalized()
	var target := canal_dilate_radius_at(s)
	if target <= 1e-6:
		return Vector3.ZERO
	target += shell_wall
	var push := smooth_push(pr, target, 0.012)
	if push <= 0.0:
		return Vector3.ZERO
	var mix_eff := mixv if mixv > 0.001 else 1.0
	return rdir * push * mix_eff * along_w


func set_uterus_ball(center_ab: Vector3, radius: float, mixv: float, wall: float = 0.0028, max_r: float = 0.0, shaft_r: float = 0.0, axis_ab: Vector3 = Vector3.ZERO) -> void:
	if mixv <= 1e-5 or radius <= 1e-6:
		clear_uterus_ball()
		return
	_uter_ball = Vector4(center_ab.x, center_ab.y, center_ab.z, maxf(radius, 0.001))
	_uter_ball_p = Vector4(clampf(mixv, 0.0, 1.0), maxf(wall, 0.0), maxf(max_r, 0.0), maxf(shaft_r, 0.0))
	_uter_ball_axis = axis_ab.normalized() if axis_ab.length_squared() > 1e-8 else Vector3.ZERO
	_push_dilate_uniforms()


func clear_uterus_ball() -> void:
	_uter_ball = Vector4.ZERO
	_uter_ball_p = Vector4.ZERO
	_uter_ball_axis = Vector3.ZERO
	_push_dilate_uniforms()


func uterus_ball_offset_at(p: Vector3, wall_override: float = -1.0) -> Vector3:
	# 与 shader uterus_ball_offset 同一公式。wall_override>=0 时覆盖外膜厚度（宫腔传 0）。
	var R := _uter_ball.w
	var mixv := _uter_ball_p.x
	if R <= 1e-6 or mixv <= 0.001:
		return Vector3.ZERO
	var wall := maxf(_uter_ball_p.y, 0.0)
	if wall_override >= 0.0:
		wall = wall_override
	var cap := _uter_ball_p.z
	var shaft := maxf(_uter_ball_p.w, 0.0)
	var c := Vector3(_uter_ball.x, _uter_ball.y, _uter_ball.z)
	var ax := _uter_ball_axis
	var d: Vector3
	var need := 0.0
	if ax.length_squared() > 1e-10 and shaft > 1e-5:
		ax = ax.normalized()
		var slen := maxf(_dilate_o.w, 0.0) + R
		var a := c
		var b := c - ax * slen
		var ab := b - a
		var tt := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
		var q := a + ab * tt
		d = p - q
		var kball := 1.0 - smoothstep(0.0, maxf(R, 0.010), tt * slen)
		need = lerpf(shaft, R, kball)
	else:
		d = p - c
		need = R
	# 先对内膜半径限幅，再加壁厚：内外壁同一个场，外壁 = 内壁 + wall。
	if cap > 1e-5:
		need = minf(need, cap)
	need += wall
	var dist := d.length()
	if dist < 1e-6:
		var fb := ax * need * 0.25 if ax.length_squared() > 1e-10 else Vector3(0, need * 0.25, 0)
		return fb * mixv
	var push := smooth_push(dist, need, 0.014)
	if push <= 0.0:
		return Vector3.ZERO
	return (d / dist) * push * mixv


func uterus_ball_distend() -> float:
	# 撑开量：有效半径 × 混合。未进入宫腔时为 0。
	if _uter_ball.w <= 1e-6 or _uter_ball_p.x <= 1e-5:
		return 0.0
	return _uter_ball.w * _uter_ball_p.x


func canal_dilate_lateral() -> Vector3:
	return _dilate_lat


func set_canal_stir(offset_ab: Vector3, center_ab: Vector3, radius: float) -> void:
	_stir_off = offset_ab
	_stir_p = Vector4(center_ab.x, center_ab.y, center_ab.z, maxf(radius, 0.0))
	_push_dilate_uniforms()


func clear_canal_stir() -> void:
	_stir_off = Vector3.ZERO
	_stir_p = Vector4.ZERO
	_push_dilate_uniforms()


func canal_stir_offset() -> Vector3:
	return _stir_off


var _insert_axis_ab := Vector3.ZERO


func set_insert_axis_ab(ax: Vector3) -> void:
	if ax.length_squared() < 1e-10:
		_insert_axis_ab = Vector3.ZERO
	else:
		_insert_axis_ab = ax.normalized()


func insert_axis_world() -> Vector3:
	_update_frame()
	if _insert_axis_ab.length_squared() > 1e-10:
		var w: Vector3 = _frame.basis * _insert_axis_ab
		if w.length_squared() > 1e-10:
			return w.normalized()
	return canal_inward_axis_world()


func set_canal_follow(offset_ab: Vector3, opening_ab: Vector3, axis_ab: Vector3, tip_depth: float, lat_ab: Vector3 = Vector3.ZERO) -> void:
	# opening_ab 必须是休息外口。lat_ab 是外口平移，offset_ab 是杆尖处相对休息轴的位移（含平移）。
	if tip_depth <= 1e-5 or (offset_ab.length_squared() < 1e-12 and lat_ab.length_squared() < 1e-12):
		clear_canal_follow()
		return
	_follow_off = offset_ab
	_follow_lat = lat_ab
	_follow_ax = axis_ab.normalized() if axis_ab.length_squared() > 1e-8 else Vector3(0, 1, 0)
	_follow_o = Vector4(opening_ab.x, opening_ab.y, opening_ab.z, maxf(tip_depth, 0.0))
	_push_dilate_uniforms()


func clear_canal_follow() -> void:
	_follow_off = Vector3.ZERO
	_follow_lat = Vector3.ZERO
	_follow_ax = Vector3.ZERO
	_follow_o = Vector4.ZERO
	_push_dilate_uniforms()


func canal_follow_offset() -> Vector3:
	return _follow_off


## 杆上采样点是否都在变形后的阴道管内。axis_world=休息轴，rod_axis_world=当前杆轴（过外口支点）。
func debug_canal_wraps_rod(opening_world: Vector3, axis_world: Vector3, rod_axis_world: Vector3, depth: float, shaft_r: float, ball_r: float, samples: int = 10) -> Dictionary:
	_update_frame()
	var inv := _frame.affine_inverse()
	var rod_open: Vector3 = inv * opening_world
	var rest_ax: Vector3 = inv.basis * axis_world
	var rod_ax: Vector3 = inv.basis * rod_axis_world
	if rest_ax.length_squared() < 1e-10 or rod_ax.length_squared() < 1e-10:
		return {"ok": false, "worst": 99.0, "fail_s": 0.0}
	rest_ax = rest_ax.normalized()
	rod_ax = rod_ax.normalized()
	# 休息外口：优先用跟随场原点（0.4.32 起是休息外口），否则用 canal_rest。
	var rest_open := Vector3(_follow_o.x, _follow_o.y, _follow_o.z)
	if _follow_o.w <= 1e-5:
		var cr: Dictionary = canal_rest() if has_method("canal_rest") else {}
		rest_open = cr.get("opening_ab", rod_open - _follow_lat)
	var worst := 0.0
	var fail_s := 0.0
	var open_err := 0.0
	var ok := true
	var n := maxi(samples, 4)
	for i in n:
		var uu := float(i) / float(n - 1)
		var ss := 0.001 + uu * maxf(depth, 0.01)
		var on_rod: Vector3 = rod_open + rod_ax * ss
		var rest: Vector3 = rest_open + rest_ax * ss
		var moved: Vector3 = rest + canal_follow_offset_at(rest)
		var err := (moved - on_rod).length()
		if i == 0:
			open_err = err
		if err > 0.003:
			ok = false
		if err > worst:
			worst = err
			fail_s = ss
	return {"ok": ok, "worst": worst, "fail_s": fail_s, "open_err": open_err, "follow": _follow_off.length(), "lat": _follow_lat.length()}


func canal_follow_offset_at(p_ab: Vector3) -> Vector3:
	var tip := _follow_o.w
	if tip <= 1e-5:
		return Vector3.ZERO
	if _follow_off.length_squared() < 1e-12 and _follow_lat.length_squared() < 1e-12:
		return Vector3.ZERO
	var ax := _follow_ax
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	var origin := Vector3(_follow_o.x, _follow_o.y, _follow_o.z)
	var s := (p_ab - origin).dot(ax)
	var u := 0.0
	if s <= 0.0:
		u = 0.0
	elif s >= tip:
		if s < tip + 0.045:
			var k := 1.0 - (s - tip) / 0.045
			u = k * k * (3.0 - 2.0 * k)
		else:
			u = 0.0
	else:
		u = s / tip
	var mid := origin + ax * clampf(s, 0.0, tip)
	var rad := (p_ab - mid).length()
	var rw := 1.0 - smoothstep(0.090, 0.170, rad)
	var o := _follow_lat.lerp(_follow_off, u)
	o += follow_section_rotation(p_ab - mid, ax, tip, _follow_off, _follow_lat, s, u)
	return o * rw


## 0.4.38：截面跟杆转（着色器 canal_follow_offset 同一公式）。r = 点相对轴上同深度点的径向向量。
static func follow_section_rotation(r: Vector3, ax: Vector3, tip: float, foff: Vector3, flat: Vector3, s: float, u: float) -> Vector3:
	var nd := ax * tip + foff - flat
	var nl := nd.length()
	if nl <= 1e-5 or s <= 0.0:
		return Vector3.ZERO
	nd /= nl
	var kx := ax.cross(nd)
	var sn := kx.length()
	if sn <= 1e-4:
		return Vector3.ZERO
	kx /= sn
	var cs := ax.dot(nd)
	var rr := r * cs + kx.cross(r) * sn + kx * kx.dot(r) * (1.0 - cs)
	var rotw := smoothstep(0.0, 0.020, s) * (u if s >= tip else 1.0)
	return (rr - r) * rotw


## 0.4.40：按当前骨骼姿态量一次阴道各截面中心相对直线的偏移（只在插杆开始 / 体位变了时算，不逐帧）。
func refresh_canal_bow(force := false) -> void:
	if not force and not _canal_bow.is_empty() and _canal_bow_frame.origin.distance_to(_frame.origin) < 0.01 \
			and _canal_bow_frame.basis.y.dot(_frame.basis.y) > 0.9995:
		return
	var rest := canal_rest()
	_canal_bow = PackedVector3Array()
	_canal_bow_frame = _frame
	if rest.is_empty():
		return
	var o: Vector3 = rest["opening_ab"]
	var ax: Vector3 = rest["axis_ab"]
	var L := float(rest["length"])
	var inv := _frame.affine_inverse()
	var sums := []
	var cnt := []
	for _i in 8:
		sums.append(Vector3.ZERO)
		cnt.append(0)
	for mi in viscera_meshes("vagina"):
		var P: PackedVector3Array = _posed_organ_world_step(mi, true, 2)
		for pw in P:
			var v: Vector3 = inv * pw - o
			var s := v.dot(ax)
			var rad := v - ax * s
			if rad.length() > 0.045:
				continue
			var x := s / L * 7.0
			var i := int(round(x))
			if i < 0 or i > 7 or absf(x - float(i)) > 0.6:
				continue
			sums[i] += rad
			cnt[i] += 1
	# 穹窿缺口：阴道顶环 s 与宫颈（子宫网格靠近通道轴的最低点）之间的轴向空隙。
	var top_s := -1.0
	for mi in viscera_meshes("vagina"):
		for pw in _posed_organ_world_step(mi, true, 2):
			var v2: Vector3 = inv * pw - o
			var s2 := v2.dot(ax)
			if (v2 - ax * s2).length() < 0.045:
				top_s = maxf(top_s, s2)
	var low_s := 9.0
	var low_hist := {}
	for mi in viscera_meshes("uterus"):
		for pw in _posed_organ_world_step(mi, true, 2):
			var v3: Vector3 = inv * pw - o
			var s3 := v3.dot(ax)
			var r3 := (v3 - ax * s3).length()
			if r3 < 0.016:
				low_s = minf(low_s, s3)
				var key := int(s3 * 200.0)
				low_hist[key] = int(low_hist.get(key, 0)) + 1
	_canal_bow_dbg = {"low_s": low_s, "hist": low_hist}
	_canal_bow_top = top_s
	_canal_bow_gap = clampf(low_s - top_s + 0.004, 0.0, 0.03) if top_s > 0.0 and low_s < 1.0 else 0.0
	var b := PackedVector3Array()
	b.resize(8)
	var any := false
	for i in 8:
		if int(cnt[i]) >= 6:
			b[i] = sums[i] / float(cnt[i])
			any = true
		else:
			b[i] = Vector3(INF, 0, 0)
	if not any:
		return
	# 缺样本的段用相邻段补。
	for _pass in 8:
		for i in 8:
			if is_inf(b[i].x):
				if i > 0 and not is_inf(b[i - 1].x):
					b[i] = b[i - 1]
				elif i < 7 and not is_inf(b[i + 1].x):
					b[i] = b[i + 1]
	_canal_bow = b
	_push_dilate_uniforms()


func set_canal_reach(k: float) -> void:
	k = clampf(k, 0.0, 1.0)
	if absf(k - _canal_reach_k) < 1e-3 and not (k == 0.0 and _canal_reach_k != 0.0):
		return
	_canal_reach_k = k
	_push_dilate_uniforms()


func canal_reach_offset_at(l_rest: Vector3, p: Vector3) -> Vector3:
	if _canal_reach_k <= 1e-4 or _canal_bow.size() != 8 or _dilate_p.x <= 0.001:
		return Vector3.ZERO
	var rest := canal_rest()
	if rest.is_empty():
		return Vector3.ZERO
	var s0 := (l_rest - (rest["opening_ab"] as Vector3)).dot(rest["axis_ab"])
	var ft := smoothstep(_canal_bow_top - 0.030, _canal_bow_top, s0)
	if ft <= 1e-4:
		return Vector3.ZERO
	var ax := Vector3(_dilate_d.x, _dilate_d.y, _dilate_d.z).normalized()
	var s := (p - Vector3(_dilate_o.x, _dilate_o.y, _dilate_o.z)).dot(ax)
	var want := _dilate_p.w + 0.013 + 0.5 * maxf(_dilate_d.w - 0.0147, 0.0)  # 大球再多盖一些
	return ax * maxf(want - s, 0.0) * ft * ft * _canal_reach_k


func debug_canal_bow() -> Dictionary:
	return {"gap": _canal_bow_gap, "top": _canal_bow_top, "dbg": _canal_bow_dbg}


func canal_bow_offset_at(p_ab: Vector3) -> Vector3:
	var k := clampf(_dilate_p.x, 0.0, 1.0)
	if k <= 1e-4 or _canal_bow.size() != 8:
		return Vector3.ZERO
	var rest := canal_rest()
	if rest.is_empty():
		return Vector3.ZERO
	var o: Vector3 = rest["opening_ab"]
	var ax: Vector3 = rest["axis_ab"]
	var L := float(rest["length"])
	var s := (p_ab - o).dot(ax)
	var f := (1.0 - smoothstep(0.0, 0.015, -s)) * (1.0 - smoothstep(L, L + 0.015, s))
	if f <= 1e-4:
		return Vector3.ZERO
	var x := clampf(s / L, 0.0, 1.0) * 7.0
	var i0 := mini(int(floor(x)), 6)
	var b := _canal_bow[i0].lerp(_canal_bow[i0 + 1], x - float(i0))
	var mid := o + ax * clampf(s, 0.0, L) + b
	var rw := 1.0 - smoothstep(0.035, 0.070, p_ab.distance_to(mid))
	return -b * f * k * rw


func canal_stir_offset_at(p_ab: Vector3) -> Vector3:
	var off := canal_follow_offset_at(p_ab)
	var R := _stir_p.w
	if R > 1e-5 and _stir_off.length_squared() >= 1e-12:
		var d := p_ab - Vector3(_stir_p.x, _stir_p.y, _stir_p.z)
		var k := exp(-d.length_squared() / (R * R))
		off += _stir_off * k
	return off


func sync_cervix_canal() -> void:
	# 休息网格在宫颈口收成尖点；撑开一条最短宫颈管，让宫腔在断面上连到阴道。
	# 0.4.23：只用休息空间通道，禁止每帧走蒙皮顶点（vagina_canal → _fit_vagina_canal_posed）。
	if _canal_rest.is_empty():
		_canal_rest = _fit_vagina_canal_rest()
	var cerv: Vector3 = _canal_rest.get("cervix_ab", Vector3.ZERO) if not _canal_rest.is_empty() else Vector3.ZERO
	var ax: Vector3 = _canal_rest.get("axis_ab", Vector3(0, 1, 0)) if not _canal_rest.is_empty() else Vector3(0, 1, 0)
	if cerv.length_squared() < 1e-12 or ax.length_squared() < 1e-10:
		if _cervix_os != Vector4.ZERO or _cervix_p != Vector4.ZERO:
			_cervix_os = Vector4.ZERO
			_cervix_ax = Vector3.ZERO
			_cervix_p = Vector4.ZERO
		return
	var r := 0.0035
	if meta.get("uterus_cavity") is Dictionary:
		var osr := float((meta["uterus_cavity"] as Dictionary).get("os_radius_m", 0.0))
		if osr > 1e-4:
			r = clampf(osr * 0.65, 0.0028, 0.0045)
	var os := Vector4(cerv.x, cerv.y, cerv.z, r)
	var p := Vector4(0.012, 0.016, 1.0, 0.0)
	var nax := ax.normalized()
	if os.is_equal_approx(_cervix_os) and nax.is_equal_approx(_cervix_ax) and p.is_equal_approx(_cervix_p):
		return
	_cervix_os = os
	_cervix_ax = nax
	_cervix_p = p
	# 不在这里推 uniforms：step() 随后会 _push_uniforms。


func cervix_canal_offset_at(p_ab: Vector3, n_ab: Vector3 = Vector3.ZERO, classify: bool = false) -> Vector3:
	var R := _cervix_os.w
	var mixv := _cervix_p.z
	if R <= 1e-6 or mixv <= 0.001:
		return Vector3.ZERO
	var ax := _cervix_ax
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	var o := Vector3(_cervix_os.x, _cervix_os.y, _cervix_os.z)
	var v := p_ab - o
	var s := v.dot(ax)
	var smin := -maxf(_cervix_p.x, 0.006)
	var smax := maxf(_cervix_p.y, 0.008)
	if s < smin - 0.008 or s > smax + 0.010:
		return Vector3.ZERO
	var along_w := smoothstep(smin - 0.006, smin + 0.002, s) * (1.0 - smoothstep(smax - 0.002, smax + 0.008, s))
	if along_w < 0.01:
		return Vector3.ZERO
	var radial := v - ax * s
	var pr := radial.length()
	var rdir := radial / pr if pr > 1e-6 else ax.cross(Vector3.RIGHT if absf(ax.x) < 0.9 else Vector3.UP).normalized()
	var wall := vertex_shell_at(p_ab, o, ax, n_ab, classify, vagina_shell_wall() if classify else 0.0)
	var target := R + wall
	var push := smooth_push(pr, target, 0.010)
	if push <= 0.0:
		return Vector3.ZERO
	return rdir * push * mixv * along_w


func debug_cervix_canal_open() -> Dictionary:
	# 沿通道轴从宫腔穿过宫颈口到阴道，看休息+宫颈管变形后中线附近是否留着通路。
	var out := {"ok": false, "min_r": 0.0, "n": 0, "blocked": 0, "r_os": 0.0}
	var canal: Dictionary = vagina_canal() if has_method("vagina_canal") else {}
	if canal.is_empty() or _cervix_os.w <= 1e-6:
		return out
	sync_cervix_canal()
	var o := Vector3(_cervix_os.x, _cervix_os.y, _cervix_os.z)
	var ax := _cervix_ax.normalized()
	var samples := PackedFloat32Array()
	for i in 11:
		var s := lerpf(-0.010, 0.014, float(i) / 10.0)
		# 在轴上取一点，看变形后该截面最小内半径（内膜/阴道顶点）
		var rmin := 99.0
		var n := 0
		for kind in ["uterus_cavity", "vagina"]:
			var arr: Array = viscera_meshes(kind) if has_method("viscera_meshes") else []
			for mi in arr:
				if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
					continue
				var mesh: Mesh = (mi as MeshInstance3D).mesh
				for si in mesh.get_surface_count():
					var a2 = mesh.surface_get_arrays(si)
					if a2.is_empty() or a2[Mesh.ARRAY_VERTEX] == null:
						continue
					var P: PackedVector3Array = a2[Mesh.ARRAY_VERTEX]
					var l2w: Transform3D = (mi as MeshInstance3D).global_transform
					var xf: Transform3D = _frame if _frame != null else Transform3D.IDENTITY
					for j in P.size():
						var pab: Vector3 = xf.affine_inverse() * (l2w * P[j])
						pab += cervix_canal_offset_at(pab)
						pab += speculum_offset_ab(pab) if has_method("speculum_offset_ab") else Vector3.ZERO
						var along := (pab - o).dot(ax)
						if absf(along - s) > 0.003:
							continue
						var pr := ((pab - o) - ax * along).length()
						rmin = minf(rmin, pr)
						n += 1
		if n >= 4:
			samples.append(rmin)
			if absf(s) < 0.003:
				out["r_os"] = rmin
	if samples.is_empty():
		return out
	var mn := 99.0
	var blocked := 0
	for r in samples:
		mn = minf(mn, r)
		if r < 0.0015:
			blocked += 1
	out["min_r"] = mn
	out["n"] = samples.size()
	out["blocked"] = blocked
	out["ok"] = blocked == 0 and mn >= 0.0020 and float(out["r_os"]) >= 0.0020
	return out


func set_uterus_straighten(amount: float, pivot_ab: Vector3, from_ab: Vector3, to_ab: Vector3, length_m: float = 0.06) -> void:
	_uter_str = clampf(amount, 0.0, 1.0)
	_uter_str_pivot = pivot_ab
	_uter_str_from = from_ab
	_uter_str_to = to_ab
	_uter_str_len = maxf(length_m, 0.01)
	_push_dilate_uniforms()


func clear_uterus_straighten() -> void:
	_uter_str = 0.0
	_uter_str_pivot = Vector3.ZERO
	_uter_str_from = Vector3.ZERO
	_uter_str_to = Vector3.ZERO
	_uter_cerv_follow = Vector3.ZERO
	_uter_cerv_target_w = Vector3.ZERO
	_uter_cerv_follow_on = false
	_push_dilate_uniforms()


func uterus_straighten() -> float:
	return _uter_str


func uterus_rest_axis_ab() -> Vector3:
	# 0.4.36：休息宫轴 = 宫颈 → 可见宫腔（蒙皮后、不含拉直/顶升实例变换）的质心。
	# 0.4.34/35 用「当前 global_transform × 未蒙皮顶点里离宫颈最远的点」：
	#  1) 拉直后再量就量到已转过的宫轴，下一帧又按它再转一次，宫体每帧在杆轴附近乱摆
	#     （宫腔质心沿杆轴跳 ±20 mm），触底深度跟着乱跳，看起来球在宫颈外就把子宫顶高了；
	#  2) 未蒙皮顶点和画面里的蒙皮宫体不是同一个姿势，最远点又是一侧宫角，杆轴对不上宫腔。
	_update_frame()
	var canal: Dictionary = canal_rest()
	if canal.is_empty():
		canal = vagina_canal()
	# 与拉直旋转用同一个支点（宫颈），否则方向对不上。
	var cerv: Vector3 = _uter_str_pivot if _uter_str_pivot.length_squared() > 1e-12 else canal.get("cervix_ab", Vector3.ZERO)
	var acc := Vector3.ZERO
	var n := 0
	var arr: Array = viscera_meshes("uterus_cavity")
	if arr.is_empty():
		arr = viscera_meshes("uterus")
	var inv := _frame.affine_inverse()
	for mi in arr:
		if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
			continue
		var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 400)
		var pts := _posed_organ_world_step(mi as MeshInstance3D, false, step)
		# 不含实例变换的蒙皮顶点 → 乘上休息实例变换（相对骨架），即未拉直/未顶升时画面里的位置。
		var rest_extra := Transform3D.IDENTITY
		var rid := (mi as MeshInstance3D).get_instance_id()
		var par := (mi as MeshInstance3D).get_parent() as Node3D
		if par != null and par == _skel:
			var rest_l: Transform3D = _lift_rest_xf.get(rid, (mi as MeshInstance3D).transform)
			var sg := par.global_transform
			rest_extra = sg * rest_l * sg.affine_inverse()
		var m := inv * rest_extra
		for q in pts:
			acc += m * q
			n += 1
	if n > 0:
		var cen := acc / float(n)
		if cen.distance_squared_to(cerv) > 1e-6:
			return (cen - cerv).normalized()
	var canal_ax: Vector3 = canal.get("axis_ab", Vector3(0, 1, 0))
	var up: Vector3 = canal.get("up_ab", Vector3(0, 0, 1))
	var fallback := canal_ax * 0.35 + up * 0.65
	return fallback.normalized() if fallback.length_squared() > 1e-8 else Vector3(0, 1, 0)


func uterus_bend_angle() -> float:
	# 休息宫轴与当前（已拉直混合后的）宫轴之间的夹角，弧度。完全拉直为 0。
	var from := _uter_str_from if _uter_str_from.length_squared() > 1e-8 else uterus_rest_axis_ab()
	var to := _uter_str_to
	if to.length_squared() < 1e-8:
		var canal: Dictionary = vagina_canal() if has_method("vagina_canal") else {}
		to = canal.get("axis_ab", Vector3(0, 1, 0))
	if from.length_squared() < 1e-8 or to.length_squared() < 1e-8:
		return 0.0
	from = from.normalized()
	to = to.normalized()
	var rest := acos(clampf(from.dot(to), -1.0, 1.0))
	return rest * (1.0 - _uter_str)


func uterus_straighten_offset_at(p_ab: Vector3) -> Vector3:
	var a := clampf(_uter_str, 0.0, 1.0)
	if a < 1e-4:
		return Vector3.ZERO
	var from := _uter_str_from
	var to := _uter_str_to
	if from.length_squared() < 1e-10 or to.length_squared() < 1e-10:
		return Vector3.ZERO
	from = from.normalized()
	to = to.normalized()
	var q := p_ab - _uter_str_pivot
	var along := q.dot(from)
	if along < -0.004:
		return Vector3.ZERO
	var w := clampf(along / maxf(_uter_str_len, 0.01), 0.0, 1.0)
	w = w * w * (3.0 - 2.0 * w)
	var ang := acos(clampf(from.dot(to), -1.0, 1.0)) * a * w
	if absf(ang) < 1e-5:
		return Vector3.ZERO
	var rax := from.cross(to)
	if rax.length_squared() < 1e-12:
		return Vector3.ZERO
	rax = rax.normalized()
	var c := cos(ang)
	var s := sin(ang)
	var q2 := q * c + rax.cross(q) * s + rax * q.dot(rax) * (1.0 - c)
	return q2 - q



func set_fundus_lift(lift_m: float, open_ab: Vector3, cerv_ab: Vector3, axis_ab: Vector3) -> void:
	_fundus_lift = maxf(lift_m, 0.0)
	# 外口/宫颈仍取休息通道，避免悬挂残留；顶升轴用调用方传入的杆轴，
	# 与拉直旋转共用同一方向，避免宫体被斜向拉开。
	var rest := canal_rest()
	if not rest.is_empty():
		_fundus_open_ab = rest.get("opening_ab", open_ab)
		_fundus_cerv_ab = rest.get("cervix_ab", cerv_ab)
	else:
		_fundus_open_ab = open_ab
		_fundus_cerv_ab = cerv_ab
	if axis_ab.length_squared() > 1e-10:
		_fundus_axis_ab = axis_ab.normalized()
	elif not rest.is_empty():
		var rax: Vector3 = rest.get("axis_ab", Vector3(0, 1, 0))
		_fundus_axis_ab = rax.normalized() if rax.length_squared() > 1e-10 else Vector3(0, 1, 0)
	else:
		_fundus_axis_ab = Vector3(0, 1, 0)
	_push_dilate_uniforms()


func clear_fundus_lift() -> void:
	_fundus_lift = 0.0
	if _lift_owns_stretch:
		clear_canal_stretch()
		_lift_owns_stretch = false
	_push_dilate_uniforms()


func fundus_lift() -> float:
	return _fundus_lift


func _fundus_lift_kinds(kind: String, mi: MeshInstance3D) -> bool:
	if kind == "uterus" or kind == "uterus_cavity" or kind == "tube" or kind == "ovary":
		return true
	return bool(mi.get_meta("is_uterus", false)) if mi else false


func abdomen_forward_world() -> Vector3:
	_update_frame()
	return _frame.basis.z


func abdomen_wall_is_open() -> bool:
	var surg := _surgery()
	if surg:
		if bool(surg.get("cut_open")) or bool(surg.get("flap_peeled")):
			return true
	if vulva and vulva.has_method("has_dress_face_mask") and bool(vulva.call("has_dress_face_mask")):
		return true
	return false


func abdomen_has_incision() -> bool:
	# 只有真正切开/掀开皮瓣才算切口。单独的换装面罩不算，避免完整腹壁鼓包被压成 0。
	var surg := _surgery()
	if surg and (bool(surg.get("cut_open")) or bool(surg.get("flap_peeled"))):
		return true
	return false


func set_cervix_follow_world(target_w: Vector3) -> void:
	# 记下宫颈要跟到的世界位置；偏移在应用实例变换时按当时的旋转枢轴计算。
	_uter_cerv_target_w = target_w
	_uter_cerv_follow_on = target_w.length_squared() > 1e-12


func clear_cervix_follow() -> void:
	_uter_cerv_follow = Vector3.ZERO
	_uter_cerv_target_w = Vector3.ZERO
	_uter_cerv_follow_on = false


func set_uterus_belly_bulge(over: float, center_ab: Vector2, lean: Vector2 = Vector2.ZERO) -> void:
	if over <= 1e-5:
		clear_uterus_belly_bulge()
		return
	_uter_belly = Vector4(center_ab.x, center_ab.y, over, 1.0)
	_uter_belly_lean = lean
	_uter_belly_over_s = over
	_push_uterus_belly_to_skin()


func debug_hold_uterus_belly(on: bool) -> void:
	_uter_belly_hold = on


func clear_uterus_belly_bulge() -> void:
	if _uter_belly_hold:
		_push_uterus_belly_to_skin()
		return
	_uter_belly = Vector4.ZERO
	_uter_belly_lean = Vector2.ZERO
	_uter_belly_over_s = 0.0
	_push_uterus_belly_to_skin()


func _push_uterus_belly_to_skin() -> void:
	# 只写皮肤，不写脏器材质，避免宫体再叠一层着色器位移。
	# 拳交开启时由 _push_uniforms 的拳头参数覆盖。
	# 0.4.38：与 _push_uniforms 同一判据（拳交开且真的插入才由拳头接管），否则开着拳交开关时鼓包被清零。
	if tools != null and bool(tools.fist_enabled) and float(tools.fist_depth) > 0.01:
		return
	for m in _skin_mats + _shell_mats:
		if m == null:
			continue
		m.set_shader_parameter("fist_bulge", _uter_belly)
		m.set_shader_parameter("fist_lean", _uter_belly_lean)
		m.set_shader_parameter("fist_par", _uter_belly_par)
		m.set_shader_parameter("belly_follow", _uter_belly)
		m.set_shader_parameter("belly_follow_lean", _uter_belly_lean)
		m.set_shader_parameter("belly_follow_par", _uter_belly_par)
	_push_viscera_from_uterus()


func _viscera_follow_kind(kind: String) -> bool:
	return kind == "colon" or kind == "small_intestine" or kind == "bladder" or kind == "other"


func _lifted_uterus_capsule_ab() -> Dictionary:
	# 可见宫体（含实例变换）在腹部坐标里的胶囊：中心、轴、半长、半径。
	var out := {"c": Vector3.ZERO, "ax": Vector3(0, 1, 0), "half": 0.0, "r": 0.0, "n": 0}
	_update_frame()
	var inv := _frame.affine_inverse()
	var ax := _fundus_axis_ab
	if ax.length_squared() < 1e-10:
		ax = Vector3(0, 1, 0)
	ax = ax.normalized()
	var pts_all: Array = []
	for mi in viscera_meshes("uterus"):
		if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
			continue
		var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 140)
		var pts: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, true, step)
		for i in pts.size():
			pts_all.append(inv * pts[i])
	if pts_all.is_empty():
		return out
	var smin := 1.0e9
	var smax := -1.0e9
	var acc := Vector3.ZERO
	for p in pts_all:
		var s := (p as Vector3).dot(ax)
		smin = minf(smin, s)
		smax = maxf(smax, s)
		acc += p
	var n := pts_all.size()
	var mid_s := (smin + smax) * 0.5
	var c := ax * mid_s
	# 横向中心取质心去掉轴向分量后的修正。
	var cent := acc / float(n)
	c = cent - ax * (cent.dot(ax) - mid_s)
	var rmax := 0.0
	for p2 in pts_all:
		var q: Vector3 = p2 - c
		var s2 := clampf(q.dot(ax), smin - mid_s, smax - mid_s)
		var rad := (q - ax * s2).length()
		rmax = maxf(rmax, rad)
	out["c"] = c
	out["ax"] = ax
	out["half"] = maxf((smax - smin) * 0.5, 0.012)
	out["r"] = maxf(rmax, 0.012)
	out["n"] = n
	return out


const VISCERA_PUSH_K := 0.5
const ADNEXA_LAG_MAX := 0.40      # 顶到最高时附件远端最多滞留回原位 40%
const ADNEXA_LAG_LIFT := 0.06     # 顶升 60 mm 时滞留到最大
const ADNEXA_LAG_NEAR := 0.004
const ADNEXA_LAG_FAR := 0.090
const CARRY_NEAR := 0.012
const CARRY_FAR := 0.075
var _uter_carry_ab := Transform3D.IDENTITY
var _uter_carry_inv_ab := Transform3D.IDENTITY
var _uter_cap_c := Vector4.ZERO
var _uter_cap_a := Vector4(0, 1, 0, 0)
var _adnexa_lag_k := 0.0


## 静止宫体（蒙皮、休息实例变换，不含拉直/顶升）在腹部坐标里的胶囊：c.xyz 中心、c.w 半长；a.xyz 轴、a.w 半径（取平均径向距离，不是最大值）。
func _rest_uterus_capsule() -> void:
	_update_frame()
	var inv := _frame.affine_inverse()
	var pts_all := PackedVector3Array()
	for mi in viscera_meshes("uterus"):
		if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
			continue
		var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 140)
		var pts := _posed_organ_world_step(mi as MeshInstance3D, false, step)
		var rest_extra := Transform3D.IDENTITY
		var par := (mi as MeshInstance3D).get_parent() as Node3D
		if par != null and par == _skel:
			var rest_l: Transform3D = _lift_rest_xf.get((mi as MeshInstance3D).get_instance_id(), (mi as MeshInstance3D).transform)
			var sg := par.global_transform
			rest_extra = sg * rest_l * sg.affine_inverse()
		var m := inv * rest_extra
		for q in pts:
			pts_all.append(m * q)
	if pts_all.is_empty():
		_uter_cap_a = Vector4(0, 1, 0, 0)
		return
	var ax := uterus_rest_axis_ab()
	if ax.length_squared() < 1e-10:
		ax = Vector3(0, 1, 0)
	ax = ax.normalized()
	var acc := Vector3.ZERO
	var smin := 1.0e9
	var smax := -1.0e9
	for p in pts_all:
		acc += p
		smin = minf(smin, p.dot(ax))
		smax = maxf(smax, p.dot(ax))
	var cen := acc / float(pts_all.size())
	var mid := (smin + smax) * 0.5
	cen = cen - ax * (cen.dot(ax) - mid)
	var half := maxf((smax - smin) * 0.5, 0.01)
	var rsum := 0.0
	for p2 in pts_all:
		var q2: Vector3 = p2 - cen
		var s2 := clampf(q2.dot(ax), -half, half)
		rsum += (q2 - ax * s2).length()
	var rad := maxf(rsum / float(pts_all.size()), 0.008)
	# 胶囊两端用半径收口，半长扣掉半径。
	_uter_cap_c = Vector4(cen.x, cen.y, cen.z, maxf(half - rad, 0.0))
	_uter_cap_a = Vector4(ax.x, ax.y, ax.z, rad)


func _push_viscera_from_uterus() -> void:
	_viscera_dirty = true
	_ensure_flush_node()


func _push_viscera_from_uterus_now() -> void:
	# 肠子/膀胱跟随腹壁鼓包，并被已顶起的子宫胶囊挤开。宫体和阴道不写这套位移。
	var fist_on := tools != null and bool(tools.fist_enabled) and float(tools.fist_depth) > 0.01
	var follow := Vector4.ZERO
	var lean := Vector2.ZERO
	var par := _uter_belly_par
	if not fist_on and _uter_belly.w > 0.5:
		follow = _uter_belly
		lean = _uter_belly_lean
	# 0.4.38：不再用「子宫胶囊排斥」（vu/vk 关），改为子宫附近的肠管随子宫实例位移一起走（carry）。
	var vu := Vector4.ZERO
	var vax := Vector4(0, 1, 0, 0)
	var vk := Vector3.ZERO
	var carry_on := not fist_on and not _uter_carry_ab.is_equal_approx(Transform3D.IDENTITY)
	if carry_on or _adnexa_lag_k > 1e-4:
		_rest_uterus_capsule()
	var cp := Projection(_uter_carry_ab)
	var cpi := Projection(_uter_carry_ab.affine_inverse())
	var ck := Vector4(1.0 if carry_on else 0.0, CARRY_NEAR, CARRY_FAR, 0.0)
	var al := Vector4(_adnexa_lag_k, ADNEXA_LAG_NEAR, ADNEXA_LAG_FAR, 0.0)
	for mi in organ_meshes:
		if mi == null or not is_instance_valid(mi):
			continue
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		var follow_ok := _viscera_follow_kind(kind)
		if not follow_ok:
			_sanitize_organ_displacement_mat(mat, kind == "vagina", kind == "uterus" or kind == "uterus_cavity")
			if kind == "tube" or kind == "ovary":
				mat.set_shader_parameter("uter_carry", cp)
				mat.set_shader_parameter("uter_carry_inv", cpi)
				mat.set_shader_parameter("uter_cap_c", _uter_cap_c)
				mat.set_shader_parameter("uter_cap_a", _uter_cap_a)
				mat.set_shader_parameter("adnexa_lag", al)
			continue
		if fist_on:
			# 拳交时内脏只跟随腹壁鼓包（由 belly_follow 写入，断面同一套），不再球形扩张。
			var fb_f: Array = _fist_bulge_params() if tools and tools.has_method("fist_bulge_params") else [Vector4.ZERO, Vector2.ZERO]
			var fpar_f := Vector4(float(tools.fist_bulge), float(tools.fist_spread), float(tools.fist_rise), float(tools.fist_lever)) if tools else Vector4(1.4, 1.0, 0.7, 1.0)
			mat.set_shader_parameter("belly_follow", fb_f[0] if fb_f.size() > 0 else Vector4.ZERO)
			mat.set_shader_parameter("belly_follow_lean", fb_f[1] if fb_f.size() > 1 else Vector2.ZERO)
			mat.set_shader_parameter("belly_follow_par", fpar_f)
			mat.set_shader_parameter("viscera_u", Vector4.ZERO)
			mat.set_shader_parameter("viscera_ax", vax)
			mat.set_shader_parameter("viscera_k", Vector3.ZERO)
			mat.set_shader_parameter("carry_k", Vector4.ZERO)
			mat.set_shader_parameter("organ_contain", 0)
		elif kind == "bladder":
			# 0.4.36（t94u）：膀胱完全不受子宫顶升影响（不跟顶升鼓包、不被宫体胶囊挤开）。
			mat.set_shader_parameter("belly_follow", Vector4.ZERO)
			mat.set_shader_parameter("belly_follow_lean", Vector2.ZERO)
			mat.set_shader_parameter("viscera_u", Vector4.ZERO)
			mat.set_shader_parameter("viscera_k", Vector3.ZERO)
			mat.set_shader_parameter("carry_k", Vector4.ZERO)
			mat.set_shader_parameter("organ_contain", 0)
		else:
			mat.set_shader_parameter("belly_follow", follow)
			mat.set_shader_parameter("belly_follow_lean", lean)
			mat.set_shader_parameter("belly_follow_par", par)
			mat.set_shader_parameter("viscera_u", vu)
			mat.set_shader_parameter("viscera_ax", vax)
			mat.set_shader_parameter("viscera_k", vk)
			mat.set_shader_parameter("uter_carry", cp)
			mat.set_shader_parameter("uter_cap_c", _uter_cap_c)
			mat.set_shader_parameter("uter_cap_a", _uter_cap_a)
			mat.set_shader_parameter("carry_k", ck)
			# 0.4.38：去掉体腔约束（contain_inside_skin）：它按一维剖面把肠管钳在中线前表面高度以下，
			# 肠子往腹壁挤时像撞到一堵平墙被压平。肠管本来就跟随腹壁鼓包，不需要再钳。
			mat.set_shader_parameter("organ_contain", 0)
	_sanitize_dirty = true


func belly_follow_offset_at(p_ab: Vector3, bulge: Vector4 = Vector4.ZERO, lean: Vector2 = Vector2.ZERO, par: Vector4 = Vector4.ZERO) -> Vector3:
	# 与着色器 belly_follow_offset / organ_fist_offset 同一套公式。
	if bulge == Vector4.ZERO:
		bulge = _uter_belly
		lean = _uter_belly_lean
		par = _uter_belly_par
	if bulge.w <= 0.0 or bulge.z <= 0.0:
		return Vector3.ZERO
	if par == Vector4.ZERO:
		par = Vector4(1.4, 0.70, 0.7, 1.0)
	var over := bulge.z
	var front := clampf((p_ab.z + 0.124) / 0.11, 0.0, 1.0)
	var d := Vector2(p_ab.x, p_ab.y).distance_to(Vector2(bulge.x, bulge.y))
	var r := 0.16 * maxf(0.2, par.y)
	var t := d / maxf(r, 1e-4)
	var b := 0.0
	if t < 1.0:
		var u := 1.0 - t
		b = u * u * u * (u * (u * 6.0 - 15.0) + 10.0) * front
	var rise := par.z
	var o := Vector3.ZERO
	o.z += over * 0.9 * par.x * rise * b
	o.y += over * 0.26 * par.x * rise * b
	o.x += lean.x * 0.07 * over * b * 6.0 * par.w * rise
	o.z += lean.y * 0.05 * over * b * 6.0 * par.w * rise
	return o


func viscera_uterus_push_at(p_ab: Vector3, vu: Vector4 = Vector4.ZERO, vax: Vector4 = Vector4.ZERO, vk: Vector3 = Vector3.ZERO) -> Vector3:
	# 与着色器 viscera_uterus_push 相同。
	if vu.w <= 1e-5 or vk.x <= 1e-5:
		return Vector3.ZERO
	var c := Vector3(vu.x, vu.y, vu.z)
	var ax := Vector3(vax.x, vax.y, vax.z)
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	var half_l := maxf(vax.w, 0.01)
	var want := vu.w + maxf(vk.z, 0.004)
	var v := p_ab - c
	var along := v.dot(ax)
	var dist := 0.0
	var nrm := Vector3.ZERO
	if absf(along) <= half_l:
		var rad := v - ax * along
		dist = rad.length()
		nrm = rad / dist if dist > 1e-5 else ax.cross(Vector3(0, 0, 1)).normalized()
	else:
		var endp := c + ax * signf(along) * half_l
		var er := p_ab - endp
		dist = er.length()
		nrm = er / dist if dist > 1e-5 else ax * signf(along)
	if dist < want:
		# 只沿径向推到胶囊表面，与着色器一致。
		return nrm * (want - dist)  # 0.4.36：囊内推满，与着色器一致
	var soft := want + 0.016
	if dist < soft:
		var w := 1.0 - smoothstep(want, soft, dist)
		w = w * w
		return nrm * (soft - dist) * 0.22 * vk.x * w + ax * vk.y * 0.35 * w
	return Vector3.ZERO


func debug_fist_viscera() -> Dictionary:
	flush_uniforms()
	# 量肠管材质上的杆/鼓包参数，并用与着色器相同的公式检查没有球形扩张。
	var out := {
		"ok": false, "n": 0, "wall_max": 0.0, "rod_rad": 0.0, "reach": 0.0,
		"max_radial": 0.0, "max_excess": 0.0, "fist_on": 0.0, "has_inflate": false,
	}
	var mat: ShaderMaterial = null
	for kind in ["colon", "small_intestine"]:
		for mi in viscera_meshes(kind):
			if mi and is_instance_valid(mi) and (mi as MeshInstance3D).material_override is ShaderMaterial:
				mat = (mi as MeshInstance3D).material_override
				break
		if mat:
			break
	if mat == null:
		return out
	var bulge = mat.get_shader_parameter("fist_bulge")
	var par = mat.get_shader_parameter("fist_par")
	var lean = mat.get_shader_parameter("fist_lean")
	var ra = mat.get_shader_parameter("rod_a")
	var rd = mat.get_shader_parameter("rod_d")
	var rm = mat.get_shader_parameter("rod_m")
	out["fist_on"] = float(mat.get_shader_parameter("organ_contain") or 0)
	var rod_a := Vector4.ZERO
	var rod_d := Vector4.ZERO
	var rod_m := Vector4.ZERO
	if ra is Array and (ra as Array).size() > 0 and (ra as Array)[0] is Vector4:
		rod_a = (ra as Array)[0]
	elif ra is Vector4:
		rod_a = ra
	if rd is Array and (rd as Array).size() > 0 and (rd as Array)[0] is Vector4:
		rod_d = (rd as Array)[0]
	elif rd is Vector4:
		rod_d = rd
	if rm is Array and (rm as Array).size() > 0 and (rm as Array)[0] is Vector4:
		rod_m = (rm as Array)[0]
	elif rm is Vector4:
		rod_m = rm
	out["reach"] = rod_a.w
	out["rod_rad"] = rod_d.w
	_update_frame()
	var inv := _frame.affine_inverse()
	var origin := Vector3(rod_a.x, rod_a.y, rod_a.z)
	var dir := Vector3(rod_d.x, rod_d.y, rod_d.z)
	if dir.length_squared() > 1e-10:
		dir = dir.normalized()
	var reach := rod_a.w
	var rad := rod_d.w
	var wall_max := 0.0
	var max_rad := 0.0
	var max_excess := 0.0
	var n := 0
	var fb: Vector4 = bulge if bulge is Vector4 else Vector4.ZERO
	var fp: Vector4 = par if par is Vector4 else Vector4(1.4, 1.0, 0.7, 1.0)
	var fl: Vector2 = lean if lean is Vector2 else Vector2.ZERO
	for kind2 in ["colon", "small_intestine"]:
		for mi2 in viscera_meshes(kind2):
			if mi2 == null or not is_instance_valid(mi2) or (mi2 as MeshInstance3D).mesh == null:
				continue
			var step := maxi(1, _organ_vcount(mi2 as MeshInstance3D) / 120)
			var pts: PackedVector3Array = _posed_organ_world_step(mi2 as MeshInstance3D, false, step)
			for i in pts.size():
				var p_ab: Vector3 = inv * pts[i]
				var wall := belly_follow_offset_at(p_ab, fb, fl, fp)
				# 拳交时用 organ_fist_offset，公式与 belly_follow 相同。
				wall_max = maxf(wall_max, wall.length())
				var q := p_ab + wall
				if reach > 0.0 and rad > 1e-5:
					var rel := q - origin
					var ss := clampf(rel.dot(dir), 0.0, reach)
					var mid := origin + dir * ss
					var before := (q - mid).length()
					# 0.4.38：与着色器一致的平滑让位（smoothmax，3 倍半径外为 0）。
					var want := rad + 0.01
					var kk := 0.5 * want
					var nl := 0.5 * (before + want + sqrt((before - want) * (before - want) + kk * kk))
					var fade := 1.0 - smoothstep(2.0 * want, 3.0 * want, before)
					var nrm := (q - mid) / maxf(before, 1e-5)
					q += nrm * (nl - before) * fade
					var after := (q - mid).length()
					# 旧球形扩张会把 rad*2.9 范围内的点继续往外推。
					if before < rad * 2.9 + 0.02:
						max_rad = maxf(max_rad, after)
						max_excess = maxf(max_excess, after - maxf(before, rad + 0.012))
				n += 1
	out["n"] = n
	out["wall_max"] = wall_max
	out["max_radial"] = max_rad
	out["max_excess"] = max_excess
	# 没有球形扩张：进入旧影响球的顶点不会被推到超过杆半径+余量太多。
	out["ok"] = n > 8 and max_excess < 0.016
	out["has_inflate"] = max_excess >= 0.016
	return out


func debug_lift_viscera() -> Dictionary:
	flush_uniforms()
	# 顶升时肠管顶点（着色器同等位移后）应被子宫胶囊挤开，并读到真实材质 uniforms。
	var out := {
		"ok": false, "n": 0, "near": 0, "overlap": 0, "min_gap": 99.0,
		"push_r": 0.0, "follow_on": 0.0, "k": 0.0,
	}
	var mat: ShaderMaterial = null
	for kind in ["colon", "small_intestine"]:
		for mi in viscera_meshes(kind):
			if mi and is_instance_valid(mi) and (mi as MeshInstance3D).material_override is ShaderMaterial:
				mat = (mi as MeshInstance3D).material_override
				break
		if mat:
			break
	var vu := Vector4.ZERO
	var vax := Vector4(0, 1, 0, 0)
	var vk := Vector3.ZERO
	var follow := Vector4.ZERO
	var lean := Vector2.ZERO
	var par := Vector4(1.4, 0.7, 0.7, 1.0)
	if mat:
		var u = mat.get_shader_parameter("viscera_u")
		if u is Vector4:
			vu = u
		var a = mat.get_shader_parameter("viscera_ax")
		if a is Vector4:
			vax = a
		var k = mat.get_shader_parameter("viscera_k")
		if k is Vector3:
			vk = k
		var f = mat.get_shader_parameter("belly_follow")
		if f is Vector4:
			follow = f
		var ln = mat.get_shader_parameter("belly_follow_lean")
		if ln is Vector2:
			lean = ln
		var pr = mat.get_shader_parameter("belly_follow_par")
		if pr is Vector4:
			par = pr
	out["push_r"] = vu.w
	out["follow_on"] = follow.w
	out["k"] = vk.x
	if vu.w <= 1e-5:
		return out
	_update_frame()
	var inv := _frame.affine_inverse()
	var min_gap := 99.0
	var n := 0
	var near := 0
	var overlap := 0
	for kind2 in ["colon", "small_intestine"]:
		for mi2 in viscera_meshes(kind2):
			if mi2 == null or not is_instance_valid(mi2) or (mi2 as MeshInstance3D).mesh == null:
				continue
			var step := maxi(1, _organ_vcount(mi2 as MeshInstance3D) / 120)
			var pts: PackedVector3Array = _posed_organ_world_step(mi2 as MeshInstance3D, false, step)
			for i in pts.size():
				var p_ab: Vector3 = inv * pts[i]
				p_ab += belly_follow_offset_at(p_ab, follow, lean, par)
				p_ab += viscera_uterus_push_at(p_ab, vu, vax, vk)
				# 到胶囊表面的有符号距离。
				var c := Vector3(vu.x, vu.y, vu.z)
				var ax := Vector3(vax.x, vax.y, vax.z)
				if ax.length_squared() < 1e-10:
					continue
				ax = ax.normalized()
				var half_l := maxf(vax.w, 0.01)
				var want := vu.w + maxf(vk.z, 0.004)
				var v := p_ab - c
				var along := v.dot(ax)
				var dist := 0.0
				if absf(along) <= half_l:
					dist = (v - ax * along).length()
				else:
					dist = (p_ab - (c + ax * signf(along) * half_l)).length()
				var gap := dist - want
				min_gap = minf(min_gap, gap)
				if gap < 0.04:
					near += 1
				if gap < -0.003:
					overlap += 1
				n += 1
	out["n"] = n
	out["near"] = near
	out["overlap"] = overlap
	out["min_gap"] = min_gap
	out["ok"] = n > 8 and vu.w > 0.01 and vk.x >= 0.45 and overlap == 0
	return out


func debug_belly_bulge_uniform() -> Dictionary:
	flush_uniforms()
	# 读真正画身体的皮肤材质上的鼓包参数，而不是再套一遍着色器公式。
	var out := {"over": 0.0, "on": 0.0, "center": Vector2.ZERO, "open_wall": abdomen_wall_is_open(), "n": 0, "par": Vector4.ZERO, "lean": Vector2.ZERO, "over_s": _uter_belly_over_s, "weight": 1.0, "dist": 99.0}
	for m in _skin_mats:
		if m == null:
			continue
		var v = m.get_shader_parameter("fist_bulge")
		if v is Vector4:
			out["over"] = float((v as Vector4).z)
			out["on"] = float((v as Vector4).w)
			out["center"] = Vector2((v as Vector4).x, (v as Vector4).y)
			out["n"] = int(out["n"]) + 1
			var par = m.get_shader_parameter("fist_par")
			if par is Vector4:
				out["par"] = par
			var lean = m.get_shader_parameter("fist_lean")
			if lean is Vector2:
				out["lean"] = lean
			break
	if abdomen_wall_is_open():
		var c: Vector2 = out.get("center", Vector2.ZERO)
		var inc: Dictionary = incision_distance_ab(Vector3(c.x, c.y, 0.0))
		out["weight"] = float(inc.get("weight", 0.0))
		out["dist"] = float(inc.get("dist", 0.0))
		out["incision_c"] = inc.get("center_ab", Vector3.ZERO)
	return out


func debug_visible_fundus_world() -> Vector3:
	# 可见宫体（含实例变换）沿当前顶升轴或腹前方向最远的点。
	_update_frame()
	var ax := _frame.basis * (_fundus_axis_ab.normalized() if _fundus_axis_ab.length_squared() > 1e-10 else Vector3(0, 1, 0))
	if ax.length_squared() < 1e-10:
		ax = _frame.basis.z
	else:
		ax = ax.normalized()
	var best_p := Vector3.ZERO
	var best := -1.0e9
	var n := 0
	for mi in viscera_meshes("uterus"):
		if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
			continue
		var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 160)
		var pts: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, true, step)
		for i in pts.size():
			var s := pts[i].dot(ax)
			if s > best or n == 0:
				best = s
				best_p = pts[i]
			n += 1
	return best_p


func debug_uterus_instance_rigid() -> Dictionary:
	# 检查可见宫体实例变换是否刚体（无剪切、各轴尺度近似相等）。
	var out := {"ok": true, "max_shear": 0.0, "scale_ratio": 1.0, "scale": Vector3.ONE, "n": 0}
	for mi in viscera_meshes("uterus"):
		if mi == null or not is_instance_valid(mi):
			continue
		var b: Basis = (mi as MeshInstance3D).transform.basis
		var sx := b.x.length()
		var sy := b.y.length()
		var sz := b.z.length()
		if sx < 1e-6 or sy < 1e-6 or sz < 1e-6:
			out["ok"] = false
			continue
		var xn := b.x / sx
		var yn := b.y / sy
		var zn := b.z / sz
		var shear := maxf(absf(xn.dot(yn)), maxf(absf(xn.dot(zn)), absf(yn.dot(zn))))
		var mn := minf(sx, minf(sy, sz))
		var mx := maxf(sx, maxf(sy, sz))
		var ratio := mx / maxf(mn, 1e-6)
		out["max_shear"] = maxf(float(out["max_shear"]), shear)
		out["scale_ratio"] = maxf(float(out["scale_ratio"]), ratio)
		out["scale"] = Vector3(sx, sy, sz)
		out["n"] = int(out["n"]) + 1
		if shear > 0.02 or ratio > 1.04:
			out["ok"] = false
	return out


func debug_section_uterus_deform() -> Dictionary:
	flush_uniforms()
	# 断面宫体拷贝不应再叠加着色器拉直/顶升（它们已经继承了源网格的实例变换）。
	var out := {"n": 0, "max_str": 0.0, "max_lift": 0.0, "ok": true}
	if get_tree() == null or get_tree().root == null:
		return out
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n == null or not is_instance_valid(n):
			continue
		for c in n.get_children():
			stack.append(c)
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		var nm := str(mi.name).to_lower()
		if nm.find("section") < 0:
			continue
		var src = mi.get_parent()
		var kind := ""
		if src is MeshInstance3D:
			kind = str((src as MeshInstance3D).get_meta("organ_kind", ""))
		if kind != "uterus" and kind != "uterus_cavity" and kind != "tube" and kind != "ovary":
			if nm.find("uter") < 0 and nm.find("cavity") < 0:
				continue
		var mat := mi.material_override as ShaderMaterial
		if mat == null and mi.mesh and mi.mesh.get_surface_count() > 0:
			var am = mi.get_active_material(0)
			if am is ShaderMaterial:
				mat = am
		if mat == null:
			continue
		var st := float(mat.get_shader_parameter("uter_str") or 0.0)
		var lf := float(mat.get_shader_parameter("fundus_lift") or 0.0)
		out["max_str"] = maxf(float(out["max_str"]), st)
		out["max_lift"] = maxf(float(out["max_lift"]), lf)
		out["n"] = int(out["n"]) + 1
		if st > 0.01 or lf > 0.001:
			out["ok"] = false
	return out


func debug_ball_in_lifted_cavity(tip_world: Vector3, radius: float, opening_world: Vector3, axis_world: Vector3) -> Dictionary:
	# 沿已顶起、已拉直的宫腔（含实例变换）检查球心是否仍在内壁之内。
	var out := {"ok": false, "tip_s": 0.0, "wall_s": -1.0, "radius": radius, "clearance": 0.0}
	if axis_world.length_squared() < 1e-10:
		return out
	var ax := axis_world.normalized()
	var tip_s := (tip_world - opening_world).dot(ax)
	var wall := cavity_fundus_along_world(opening_world, ax, true)
	out["tip_s"] = tip_s
	out["wall_s"] = wall
	out["clearance"] = wall - (tip_s + radius)
	out["ok"] = wall > 0.04 and tip_s + radius <= wall + 0.003
	return out


func incision_distance_ab(p_ab: Vector3) -> Dictionary:
	# 腹局部到切口区域（创缘在 xy 上围成的洞）的距离：洞内为 0，洞外为到创缘半径之外的距离。
	var out := {"open": abdomen_has_incision(), "dist": 99.0, "weight": 1.0, "center_ab": Vector3.ZERO, "radius": 0.0, "n": 0}
	if not bool(out["open"]):
		return out
	var surg := _surgery()
	var rim := PackedVector3Array()
	if surg and surg.has_method("incision_rim_world"):
		rim = surg.call("incision_rim_world")
	_update_frame()
	var inv := _frame.affine_inverse()
	var acc := Vector3.ZERO
	var pts := PackedVector3Array()
	for p in rim:
		var q: Vector3 = inv * (p as Vector3)
		pts.append(q)
		acc += q
	if pts.is_empty():
		# 切开了但还没拿到创缘：为避免鼓包盖住未知切口，按贴着切口处理。
		out["dist"] = 0.0
		out["weight"] = 0.0
		return out
	var c := acc / float(pts.size())
	out["center_ab"] = c
	var r := 0.0
	for q in pts:
		r = maxf(r, Vector2(q.x, q.y).distance_to(Vector2(c.x, c.y)))
	out["radius"] = r
	out["n"] = pts.size()
	var d_xy := Vector2(p_ab.x, p_ab.y).distance_to(Vector2(c.x, c.y))
	out["dist"] = maxf(0.0, d_xy - r)
	out["weight"] = _incision_weight(float(out["dist"]))
	return out


func _incision_weight(dist: float) -> float:
	if dist <= INCISION_NEAR:
		return 0.0
	if dist >= INCISION_FAR:
		return 1.0
	var t := (dist - INCISION_NEAR) / (INCISION_FAR - INCISION_NEAR)
	return t * t * (3.0 - 2.0 * t)


func _belly_step_dt(dt: float) -> float:
	if dt >= 0.0 and dt < 10.0:
		return 1.0 / 60.0 if dt <= 1e-5 else dt
	if is_inside_tree():
		var d := get_physics_process_delta_time()
		if d > 1e-5:
			return d
		d = get_process_delta_time()
		if d > 1e-5:
			return d
	return 1.0 / 60.0


func _commit_uterus_belly(desired_over: float, center: Vector2, peak_ab: Vector3, dt: float, spread: float = 0.70) -> Dictionary:
	# 切开时按到切口的距离做 smoothstep 权重，再对鼓包量做时间平滑；半径收缩以免盖住创口。
	var inc: Dictionary = incision_distance_ab(peak_ab)
	var open := bool(inc.get("open", false))
	var weight := 1.0 if not open else float(inc.get("weight", 0.0))
	var dist := 99.0 if not open else float(inc.get("dist", 0.0))
	var par := Vector4(1.4, clampf(spread, 0.70, BELLY_SPREAD_MAX), 0.7, 1.0)
	if open:
		var max_r := maxf(0.032, dist - INCISION_GAP)
		par.y = minf(par.y, max_r / 0.16)
	var target := maxf(0.0, desired_over) * weight
	if open:
		# 切开后靠近切口时慢慢收回；完整腹壁保持即时鼓包（与 0.4.32 一致）。
		dt = _belly_step_dt(dt)
		var tau := BELLY_RELAX_TAU if target < _uter_belly_over_s - 1e-5 else BELLY_RISE_TAU
		var k := 1.0 - exp(-dt / maxf(tau, 1e-3))
		_uter_belly_over_s = lerpf(_uter_belly_over_s, target, k)
	else:
		_uter_belly_over_s = target
	_uter_belly_par = par
	_uter_belly_lean = Vector2.ZERO
	if _uter_belly_over_s <= 1e-4:
		_uter_belly = Vector4.ZERO
	else:
		_uter_belly = Vector4(center.x, center.y, _uter_belly_over_s, 1.0)
	_push_uterus_belly_to_skin()
	return {
		"over": _uter_belly.z,
		"on": _uter_belly.w,
		"over_s": _uter_belly_over_s,
		"target": target,
		"desired": desired_over,
		"weight": weight,
		"dist": dist,
		"open_wall": open,
		"center": center,
		"peak_ab": peak_ab,
		"par": par,
		"incision_c": inc.get("center_ab", Vector3.ZERO),
		"incision_r": inc.get("radius", 0.0),
	}


func debug_apply_belly_probe(peak_ab: Vector3, protrude: float, dt: float = 0.05, hold: bool = false) -> Dictionary:
	# 用给定的顶出点走和真实鼓包同一套切口权重与时间平滑，供切开远/近自检。
	# hold=true 时随后 apply_uterus_belly_from_visible 不会用真实（可能为负的）顶出量把鼓包清掉。
	var P := protrude + 0.008
	var desired := 0.0
	var center := Vector2(peak_ab.x, peak_ab.y)
	if P >= 0.003:
		var k := 0.9 * 1.4 * 0.7
		if k < 1e-4:
			k = 0.882
		desired = P / k
		var oy := desired * 0.26 * 1.4 * 0.7
		center = Vector2(peak_ab.x, peak_ab.y - oy)
	var r: Dictionary = _commit_uterus_belly(desired, center, peak_ab, dt)
	r["protrude"] = protrude
	r["wall_z"] = _profile_at(peak_ab.y).y
	r["outside"] = peak_ab.z > float(r["wall_z"]) - 1e-4
	var ic: Vector3 = r.get("incision_c", Vector3.ZERO)
	r["skin_at_incision"] = belly_follow_offset_at(ic if ic != Vector3.ZERO else peak_ab)
	_uter_belly_hold = hold
	return r


var _belly_probe := PackedVector3Array()
var _belly_memo_sol: Dictionary = {}
var belly_measures := 0
var belly_measure_skips := 0


## 0.4.38：真实皮肤前表面的高度场（腹部坐标 x,y → z），蒙皮一次缓存；骨盆/脊柱相对腹部坐标明显变了才重建。
## 呼吸只让前表面变化约 1 mm（实测），由 8 mm 余量吸收。
const BELLY_HF_X0 := -0.18
const BELLY_HF_Y0 := -0.32
const BELLY_HF_CELL := 0.008
const BELLY_HF_NX := 45
const BELLY_HF_NY := 70
var _belly_hf := PackedFloat32Array()
var _belly_hf_sig := Transform3D()
var belly_hf_builds := 0


func _belly_hf_signature() -> Transform3D:
	if _skel == null:
		return Transform3D.IDENTITY
	var bi := _skel.find_bone("C_Spine_a")
	if bi < 0:
		bi = 0
	return _frame.affine_inverse() * _skel.global_transform * _skel.get_bone_global_pose(bi)


func _ensure_belly_hf() -> void:
	var sig := _belly_hf_signature()
	if not _belly_hf.is_empty() and sig.origin.distance_to(_belly_hf_sig.origin) < 0.004 and sig.basis.x.normalized().dot(_belly_hf_sig.basis.x.normalized()) > 0.9995:
		return
	_belly_hf_sig = sig
	var hf := PackedFloat32Array()
	hf.resize(BELLY_HF_NX * BELLY_HF_NY)
	hf.fill(-1.0e9)
	var inv := _frame.affine_inverse()
	# 躯干前腹壁由所有躯干皮肤网格共同组成（腹部那块其实在 Dress 网格里），
	# 抬起的大腿等远离剖面前缘的顶点不算腹壁。
	for smi in skin_meshes:
		if smi == null or not is_instance_valid(smi) or (smi as MeshInstance3D).mesh == null:
			continue
		var pts: PackedVector3Array = _posed_organ_world_step(smi as MeshInstance3D, true, 1)
		for q in pts:
			var a: Vector3 = inv * q
			var ix := int(floor((a.x - BELLY_HF_X0) / BELLY_HF_CELL))
			var iy := int(floor((a.y - BELLY_HF_Y0) / BELLY_HF_CELL))
			if ix < 0 or iy < 0 or ix >= BELLY_HF_NX or iy >= BELLY_HF_NY:
				continue
			var pr := _profile_at(a.y)
			if a.z < 0.5 * (pr.y + pr.z) or a.z > pr.y + 0.05:
				continue
			var k := iy * BELLY_HF_NX + ix
			hf[k] = maxf(hf[k], a.z)
	# 空格子：用同一行的邻格，再不行用一维剖面。
	for iy2 in BELLY_HF_NY:
		for ix2 in BELLY_HF_NX:
			var k2 := iy2 * BELLY_HF_NX + ix2
			if hf[k2] > -1.0e8:
				continue
			var best := -1.0e9
			for dx in [-1, 1, -2, 2]:
				var jx: int = ix2 + int(dx)
				if jx >= 0 and jx < BELLY_HF_NX and hf[iy2 * BELLY_HF_NX + jx] > -1.0e8:
					best = hf[iy2 * BELLY_HF_NX + jx]
					break
			if best < -1.0e8:
				best = _profile_at(BELLY_HF_Y0 + (iy2 + 0.5) * BELLY_HF_CELL).y
			hf[k2] = best
	_belly_hf = hf
	belly_hf_builds += 1


## 静止（无鼓包）皮肤前表面在 (x, y) 处的高度（腹部坐标）。
func belly_skin_z(x: float, y: float, ensure := true) -> float:
	if ensure or _belly_hf.is_empty():
		_ensure_belly_hf()
	var fx := clampf((x - BELLY_HF_X0) / BELLY_HF_CELL - 0.5, 0.0, BELLY_HF_NX - 1.001)
	var fy := clampf((y - BELLY_HF_Y0) / BELLY_HF_CELL - 0.5, 0.0, BELLY_HF_NY - 1.001)
	var ix := int(fx)
	var iy := int(fy)
	var tx := fx - ix
	var ty := fy - iy
	var a := _belly_hf[iy * BELLY_HF_NX + ix]
	var b := _belly_hf[iy * BELLY_HF_NX + ix + 1]
	var c := _belly_hf[(iy + 1) * BELLY_HF_NX + ix]
	var d := _belly_hf[(iy + 1) * BELLY_HF_NX + ix + 1]
	# 取双线性和四角最低值的较小者：格子边缘（腹侧弯下去）宁可算低一点，鼓包多给一点。
	return minf(lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty), minf(minf(a, b), minf(c, d)) + 0.002)


func _belly_smoother(d: float, r: float) -> float:
	var tt := d / maxf(r, 1e-4)
	if tt >= 1.0:
		return 0.0
	var u := 1.0 - tt
	return u * u * u * (u * (u * 6.0 - 15.0) + 10.0)


## 0.4.38：按每个可见宫体/附件点求「要多大的鼓包才包得住」，取最小的那个中心；半径按需要放大（≤ 0.2 m）。
func _solve_belly_cover(pts: PackedVector3Array, fund_ab: Vector3) -> Dictionary:
	var margin := 0.008
	var K := 0.9 * 1.4 * 0.7
	var req: Array = []
	var max_prot := -1.0e9
	var peak := fund_ab
	_ensure_belly_hf()
	# 先按 4 mm 格子合并（同一格只留最靠前的点）：皮肤高度只随 (x, y) 变，最前的点就是最难盖住的点。
	var cells := {}
	for p0 in pts:
		var ck := Vector2i(int(floor(p0.x / 0.004)), int(floor(p0.y / 0.004)))
		var prev = cells.get(ck)
		if prev == null or p0.z > (prev as Vector3).z:
			cells[ck] = p0
	for pv in cells.values():
		var p: Vector3 = pv
		var prot := p.z - belly_skin_z(p.x, p.y, false)
		var pr := _profile_at(p.y)
		prot = maxf(prot, absf(p.x) - pr.x)
		if prot > max_prot:
			max_prot = prot
			peak = p
		var r := 0.0
		if prot >= 0.0:
			r = prot + margin
		elif prot > -BELLY_SOFT:
			var u := 1.0 - (-prot) / BELLY_SOFT
			u = u * u * (3.0 - 2.0 * u)
			r = (BELLY_SOFT + prot) * 0.55 + margin * u
		if r > 0.0005:
			req.append([Vector2(p.x, p.y), r, p])
	if req.is_empty():
		return {"over": 0.0, "spread": 0.70, "peak": peak, "prot": max_prot}
	req.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	var best_over := 1.0e9
	var best_peak: Vector3 = req[0][2]
	var best_spread := 0.70
	var ncand := mini(req.size(), 6)
	for ci in ncand:
		var c: Vector2 = req[ci][0]
		var dmax := 0.0
		for e in req:
			dmax = maxf(dmax, (e[0] as Vector2).distance_to(c))
		var rad := clampf(dmax * 1.6, 0.16 * 0.70, 0.16 * BELLY_SPREAD_MAX)
		var over := 0.0
		for e2 in req:
			var bb := maxf(_belly_smoother((e2[0] as Vector2).distance_to(c), rad), 0.2)
			over = maxf(over, float(e2[1]) / (K * bb))
		if over < best_over:
			best_over = over
			best_peak = req[ci][2]
			best_spread = rad / 0.16
	return {"over": best_over, "spread": best_spread, "peak": best_peak, "prot": max_prot}


## 0.4.38：附件韧带牵拉的 CPU 镜像（与着色器 adnexa_lag 同式）。输入/输出：腹部坐标（已含宫体实例变换）。
func adnexa_lag_ab(p_ab: Vector3) -> Vector3:
	if _adnexa_lag_k <= 1e-4:
		return p_ab
	var pr: Vector3 = _uter_carry_inv_ab * p_ab
	var k := _adnexa_lag_k * smoothstep(ADNEXA_LAG_NEAR, ADNEXA_LAG_FAR, _uter_cap_dist(pr))
	return p_ab + (pr - p_ab) * k


func _uter_cap_dist(p: Vector3) -> float:
	if _uter_cap_a.w <= 1e-5:
		return 1.0
	var ax := Vector3(_uter_cap_a.x, _uter_cap_a.y, _uter_cap_a.z).normalized()
	var v := p - Vector3(_uter_cap_c.x, _uter_cap_c.y, _uter_cap_c.z)
	var s := clampf(v.dot(ax), -_uter_cap_c.w, _uter_cap_c.w)
	return maxf((v - ax * s).length() - _uter_cap_a.w, 0.0)


func apply_uterus_belly_from_visible(dt: float = -1.0) -> Dictionary:
	# 鼓包中心和顶出量来自可见宫底/宫体的世界位置，而不是 lift*0.9 的另一套公式。
	# 腹壁切开时：离切口远仍鼓起；靠近切口则按距离权重并缓慢收回，子宫从创口顶出。
	var out := {"over": 0.0, "protrude": 0.0, "fundus_ab": Vector3.ZERO, "peak_ab": Vector3.ZERO, "clearance": 0.0, "weight": 1.0, "dist": 99.0}
	if _uter_belly_hold:
		_push_uterus_belly_to_skin()
		out["over"] = _uter_belly.z
		out["on"] = _uter_belly.w
		out["over_s"] = _uter_belly_over_s
		out["open_wall"] = abdomen_wall_is_open()
		out["held"] = true
		return out
	_update_frame()
	var fund_w := debug_visible_fundus_world()
	if fund_w == Vector3.ZERO:
		var c0 := Vector2(_uter_belly.x, _uter_belly.y)
		out.merge(_commit_uterus_belly(0.0, c0, Vector3(c0.x, c0.y, 0.0), dt), true)
		return out
	var inv := _frame.affine_inverse()
	var fund_ab: Vector3 = inv * fund_w
	out["fundus_ab"] = fund_ab
	var max_prot := -1.0e9
	var peak_p := fund_ab
	# 0.4.35：脏标记。宫体/附件（腹部坐标）没动就复用上次的结果，只有平滑/切口收回（_commit_uterus_belly）每帧照走。
	# 0.4.38：突出量改用真实皮肤的二维高度场（_belly_skin_z），以前用的一维剖面只有中线的前表面高度，
	# 偏离中线的宫体/附件按中线算「还在皮内」，实际已经顶出；鼓包又只按最高点定中心和量，
	# 鼓包边缘处的宫体盖不住 → 顶得越深越穿，来回抽插时看起来一会儿包住一会儿穿模（约 1 秒一次）。
	var sets: Array = []
	var probe := PackedVector3Array([fund_ab])
	var all_pts := PackedVector3Array()
	for kind in ["uterus", "tube", "ovary"]:
		for mi in viscera_meshes(kind):
			if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
				continue
			var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 160)
			var pts0: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, true, step)
			sets.append(pts0)
			if not pts0.is_empty():
				probe.append(inv * pts0[0])
				probe.append(inv * pts0[pts0.size() / 2])
				probe.append(inv * pts0[pts0.size() - 1])
			var lag: bool = kind != "uterus"
			for q0 in pts0:
				var pa: Vector3 = inv * q0
				all_pts.append(adnexa_lag_ab(pa) if lag else pa)
	probe.append(Vector3(_adnexa_lag_k, _fundus_lift, 0.0))
	var reuse := probe.size() == _belly_probe.size()
	if reuse:
		for q in probe.size():
			if probe[q].distance_squared_to(_belly_probe[q]) > 2.5e-9:
				reuse = false
				break
	var sol: Dictionary
	if reuse:
		sol = _belly_memo_sol
		belly_measure_skips += 1
	else:
		sol = _solve_belly_cover(all_pts, fund_ab)
		_belly_probe = probe
		_belly_memo_sol = sol
		belly_measures += 1
	max_prot = float(sol.get("prot", -1.0))
	peak_p = sol.get("peak", fund_ab)
	out["protrude"] = max_prot
	out["peak_src_ab"] = peak_p
	var center := Vector2(peak_p.x, peak_p.y)
	var desired := float(sol.get("over", 0.0))
	var spread := float(sol.get("spread", 0.70))
	var P := desired * 0.9 * 1.4 * 0.7
	if desired > 1e-4:
		var oy := desired * 0.26 * 1.4 * 0.7
		center = Vector2(peak_p.x, peak_p.y - oy)
	out.merge(_commit_uterus_belly(desired, center, peak_p, dt, spread), true)
	out["spread"] = spread
	var over_now := float(out.get("over", 0.0))
	var oy2 := over_now * 0.26 * 1.4 * 0.7
	out["peak_ab"] = Vector3(center.x, center.y + oy2, _profile_at(peak_p.y).y + maxf(0.0, P) * float(out.get("weight", 1.0)))
	out["clearance"] = (out["peak_ab"] as Vector3).z - peak_p.z
	return out


func debug_belly_vs_fundus() -> Dictionary:
	# 鼓包峰值（材质参数 + 与着色器相同的位移）是否靠近可见宫底，以及宫体是否还在皮内。
	_update_frame()
	var u: Dictionary = debug_belly_bulge_uniform()
	var fund_w := debug_visible_fundus_world()
	var fund_ab: Vector3 = _frame.affine_inverse() * fund_w
	var par: Vector4 = u.get("par", _uter_belly_par)
	var lean: Vector2 = u.get("lean", _uter_belly_lean)
	var over := float(u.get("over", 0.0))
	var center: Vector2 = u.get("center", Vector2.ZERO)
	var b := 1.0
	var o := Vector3.ZERO
	if float(u.get("on", 0.0)) > 0.5 and over > 0.0:
		o.z += over * 0.9 * par.x * par.z * b
		o.y += over * 0.26 * par.x * par.z * b
		o.x += lean.x * 0.07 * over * b * 6.0 * par.w * par.z
		o.z += lean.y * 0.05 * over * b * 6.0 * par.w * par.z
	var rest_z := _profile_at(fund_ab.y).y
	var peak_ab := Vector3(center.x + o.x, center.y + o.y, rest_z + o.z)
	var peak_xy := Vector2(peak_ab.x, peak_ab.y)
	var fund_xy := Vector2(fund_ab.x, fund_ab.y)
	var max_out := 0.0
	var inv := _frame.affine_inverse()
	for kind2 in ["uterus", "tube", "ovary"]:
		for mi in viscera_meshes(kind2):
			if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
				continue
			var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 160)
			var pts: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, true, step)
			for i in pts.size():
				var p_ab: Vector3 = inv * pts[i]
				if kind2 != "uterus":
					p_ab = adnexa_lag_ab(p_ab)
				# 在鼓包中心附近，用同一套 fist_offset 估皮肤外表面。
				var dxy := Vector2(p_ab.x, p_ab.y).distance_to(center)
				var r := 0.16 * maxf(0.2, par.y)
				var bb := 0.0
				if r > 1e-5 and dxy < r:
					var t := dxy / r
					var uu := 1.0 - t
					bb = uu * uu * uu * (uu * (uu * 6.0 - 15.0) + 10.0)
				var wall := belly_skin_z(p_ab.x, p_ab.y)
				var skin_z := wall
				if float(u.get("on", 0.0)) > 0.5 and over > 0.0:
					skin_z += (over * 0.9 * par.x * par.z + lean.y * 0.05 * over * 6.0 * par.w * par.z) * bb
				max_out = maxf(max_out, p_ab.z - skin_z)
	return {
		"fundus_ab": fund_ab,
		"peak_ab": peak_ab,
		"xy_err": peak_xy.distance_to(fund_xy),
		"z_err": peak_ab.z - fund_ab.z,
		"max_outside": max_out,
		"over": over,
		"on": float(u.get("on", 0.0)),
		"open_wall": u.get("open_wall"),
	}


## 沿子宫自身休息轴，从宫颈到宫腔内壁最深处的长度（米），不含顶升/拉直实例变换。
func cavity_canal_len_from_cervix() -> float:
	_update_frame()
	var canal: Dictionary = canal_rest() if has_method("canal_rest") else {}
	if canal.is_empty() and has_method("vagina_canal"):
		canal = vagina_canal()
	var cerv_ab: Vector3 = canal.get("cervix_ab", Vector3.ZERO)
	var ax := uterus_rest_axis_ab()
	if ax.length_squared() < 1e-10:
		return 0.0
	ax = ax.normalized()
	var inv := _frame.affine_inverse()
	var best := 0.0
	var n := 0
	var kinds := ["uterus_cavity", "uterus"]
	for kind in kinds:
		for mi in viscera_meshes(kind):
			if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
				continue
			var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 80)
			var pts: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, false, step)
			for i in pts.size():
				var p_ab: Vector3 = inv * pts[i]
				var along := (p_ab - cerv_ab).dot(ax)
				if along > best:
					best = along
				n += 1
		if n > 8 and best > 0.02:
			break
	return best


func debug_visible_uterus_axis_world() -> Vector3:
	# 可见宫体（蒙皮 + 实例拉直/顶升）从宫颈指向最远点的方向。
	_update_frame()
	var canal: Dictionary = canal_rest() if has_method("canal_rest") else {}
	if canal.is_empty() and has_method("vagina_canal"):
		canal = vagina_canal()
	var cerv_w: Vector3 = _frame * canal.get("cervix_ab", Vector3.ZERO)
	var acc := Vector3.ZERO
	var n := 0
	var best := -1.0
	var samples: Array = []
	for mi in viscera_meshes("uterus"):
		if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
			continue
		if not (mi as MeshInstance3D).visible:
			continue
		var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 80)
		var pts: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, true, step)
		for i in pts.size():
			var d := pts[i].distance_squared_to(cerv_w)
			samples.append([d, pts[i]])
			if d > best:
				best = d
	if best < 1e-8:
		return Vector3.ZERO
	var cut := best * 0.72
	for s in samples:
		if float(s[0]) >= cut:
			acc += (s[1] as Vector3) - cerv_w
			n += 1
	if n <= 0:
		return Vector3.ZERO
	return (acc / float(n)).normalized()


func debug_visible_uterus_rotated_axis_world() -> Vector3:
	# 休息宫轴经可见实例刚体旋转后的世界方向（不含顶升平移）。
	_update_frame()
	var rest_ax := uterus_rest_axis_ab() if has_method("uterus_rest_axis_ab") else _uter_str_from
	if rest_ax.length_squared() < 1e-10:
		rest_ax = _fundus_axis_ab
	if rest_ax.length_squared() < 1e-10:
		return Vector3.ZERO
	var rest_w := (_frame.basis * rest_ax.normalized()).normalized()
	for mi in viscera_meshes("uterus"):
		if mi == null or not is_instance_valid(mi):
			continue
		var id := (mi as MeshInstance3D).get_instance_id()
		if not _lift_rest_xf.has(id):
			continue
		var rest: Transform3D = _lift_rest_xf[id]
		var parent := (mi as MeshInstance3D).get_parent() as Node3D
		var rest_g: Transform3D = parent.global_transform * rest if parent else rest
		var now_g: Transform3D = (mi as MeshInstance3D).global_transform
		var rot := (now_g.basis.orthonormalized() * rest_g.basis.orthonormalized().inverse()).orthonormalized()
		var v := rot * rest_w
		if v.length_squared() > 1e-10:
			return v.normalized()
	if _uter_str > 0.01 and _uter_str_from.length_squared() > 1e-10 and _uter_str_to.length_squared() > 1e-10:
		var fr := (_frame.basis * _uter_str_from.normalized()).normalized()
		var to := (_frame.basis * _uter_str_to.normalized()).normalized()
		var ax := fr.cross(to)
		var ang := acos(clampf(fr.dot(to), -1.0, 1.0)) * clampf(_uter_str, 0.0, 1.0)
		if ax.length_squared() > 1e-12 and absf(ang) > 1e-5:
			return (Basis(ax.normalized(), ang) * rest_w).normalized()
	return rest_w


## 把顶升写到真正画出来的宫体网格实例上（骨骼蒙皮之后的节点变换）。
## 断面拷贝是这些节点的子节点，会一起走。
func _apply_visible_fundus_lift() -> void:
	# 拉直：绕宫颈把休息宫轴转到杆轴；再沿杆轴整体顶升。都写在可见网格实例上。
	_update_frame()
	_uter_cerv_follow = Vector3.ZERO
	if _uter_cerv_follow_on:
		var pivot_ab := _uter_str_pivot if _uter_str_pivot.length_squared() > 1e-12 else _fundus_cerv_ab
		_uter_cerv_follow = _uter_cerv_target_w - (_frame * pivot_ab)
	var off_world := _uter_cerv_follow
	if _fundus_lift > 1e-6 and _fundus_axis_ab.length_squared() > 1e-10:
		off_world += _frame.basis * _fundus_axis_ab.normalized() * _fundus_lift
	var rot_world := Basis.IDENTITY
	var pivot_world := Vector3.ZERO
	var have_rot := false
	if _uter_str > 0.01 and _uter_str_from.length_squared() > 1e-10 and _uter_str_to.length_squared() > 1e-10:
		var fr := (_frame.basis * _uter_str_from.normalized()).normalized()
		var to := (_frame.basis * _uter_str_to.normalized()).normalized()
		var ax := fr.cross(to)
		var ang := acos(clampf(fr.dot(to), -1.0, 1.0)) * clampf(_uter_str, 0.0, 1.0)
		if ax.length_squared() > 1e-12 and absf(ang) > 1e-5:
			rot_world = Basis(ax.normalized(), ang)
			pivot_world = _frame * _uter_str_pivot
			have_rot = true
	for mi in organ_meshes:
		if mi == null or not is_instance_valid(mi):
			continue
		if not _fundus_lift_kinds(str(mi.get_meta("organ_kind", "")), mi):
			continue
		var id := mi.get_instance_id()
		if not _lift_rest_xf.has(id):
			_lift_rest_xf[id] = mi.transform
		var rest: Transform3D = _lift_rest_xf[id]
		var parent := mi.get_parent() as Node3D
		var xf := rest
		var rest_scale := (rest.basis.x.length() + rest.basis.y.length() + rest.basis.z.length()) / 3.0
		if rest_scale < 1e-6:
			rest_scale = 1.0
		if have_rot and parent:
			var pg := parent.global_transform
			var pivot_l: Vector3 = pg.affine_inverse() * pivot_world
			var rot_l := (pg.basis.orthonormalized().inverse() * rot_world * pg.basis.orthonormalized()).orthonormalized()
			var b := (rot_l * rest.basis.orthonormalized()).orthonormalized() * rest_scale
			xf = Transform3D(b, pivot_l + rot_l * (rest.origin - pivot_l))
		else:
			xf = Transform3D(rest.basis.orthonormalized() * rest_scale, rest.origin)
		var off_local := off_world
		if parent:
			off_local = parent.global_transform.basis.orthonormalized().inverse() * off_world
		mi.transform = Transform3D(xf.basis, xf.origin + off_local)
	# 0.4.38：同一位移的腹部坐标版（肠管随子宫走、附件滞留用）。
	var dw := Transform3D(Basis.IDENTITY, off_world)
	if have_rot:
		dw = Transform3D(rot_world, pivot_world - rot_world * pivot_world).translated(off_world)
	var carry := _frame.affine_inverse() * dw * _frame
	var lag := ADNEXA_LAG_MAX * clampf(_fundus_lift / ADNEXA_LAG_LIFT, 0.0, 1.0)
	if not carry.is_equal_approx(_uter_carry_ab) or absf(lag - _adnexa_lag_k) > 1e-5:
		_uter_carry_ab = carry
		_uter_carry_inv_ab = carry.affine_inverse()
		_adnexa_lag_k = lag
		_push_viscera_from_uterus()
	_sync_vagina_to_lifted_cervix()


func lifted_cervix_world() -> Vector3:
	_update_frame()
	var cerv := _frame * _fundus_cerv_ab
	if _uter_str > 0.01 and _uter_str_pivot.length_squared() > 1e-12:
		cerv = _frame * _uter_str_pivot
	cerv += _uter_cerv_follow
	if _fundus_lift > 1e-6 and _fundus_axis_ab.length_squared() > 1e-10:
		cerv += _frame.basis * _fundus_axis_ab.normalized() * _fundus_lift
	return cerv


func _sync_vagina_to_lifted_cervix() -> void:
	# 0.4.37：阴道顶端连到宫颈改在帧末 flush 里统一算（跟随场/搅动/拉直/顶升都已落定）。
	_link_dirty = true
	_ensure_flush_node()


var _link_dirty := false


func _update_vagina_cervix_link_now() -> void:
	# 0.4.37：阴道顶端连到宫颈。阴道着色器先走跟随场（canal_stir_offset：杆倾斜时整条通道跟杆转），
	# 0.4.36 再用 canal_stretch 把顶端拉到「已顶起宫颈」：
	#  1) 跟随场已经把顶端带走一次，再叠宫颈位移 → 大角度时顶端被推过头（55° 偏 15–17 mm），和宫颈脱开；
	#  2) 拉伸起点是蒙皮阴道顶端、目标却是拉直支点（两者差约 2 cm），一接上就跳。
	# 现在单独一组 canal_link：顶端附近的顶点从「跟随场位移」平滑过渡到「宫颈实际位移」（拉直平移 + 顶升），
	# 宫颈处正好等于宫颈位移；球没到宫颈时过渡从杆尖开始（杆尖以内照样跟杆、包住杆）。
	var link := Vector4.ZERO
	var lo := Vector4.ZERO
	var la := Vector4(0, 1, 0, 0.05)
	var ls := Vector4.ZERO
	if not has_prolapse():
		_update_frame()
		var rest := canal_rest()
		if not rest.is_empty():
			var open_ab: Vector3 = rest.get("opening_ab", Vector3.ZERO)
			var cerv_ab: Vector3 = rest.get("cervix_ab", Vector3.ZERO)
			var tool_len := float(rest.get("length", 0.0))
			# GB-28b：球还在阴道中段（杆尖离修正通道顶端 > 2.6 cm）或已明显过宫颈（球前缘 = 杆尖，超出修正通道长度 0–1.2 cm 渐入）时，link 的区间（顶端 1 cm 一圈）改按阴道网格自己的通道量，
			# 否则顶端一圈落在区间外，跟随场（床上轴差 ~10°）和宫颈位移差 7–18 mm，顶端离开宫颈。球还在穹窿 / 顶着宫颈时仍用修正通道（顶端按跟随场包住球）。
			var mk_past := smoothstep(0.0, 0.012, _follow_o.w - tool_len)
			var mk_far := 1.0 - smoothstep(tool_len - 0.026, tool_len - 0.014, _follow_o.w)  # 球还在阴道中段：离顶端远，不用包球
			var mk := maxf(mk_past, mk_far)
			var ball_past := mk_past > 0.0 and rod_pelvis_fix_active()  # 只影响检查床上的球杆，床外行为不变
			if mk > 0.0 and rod_pelvis_fix_active():
				var rm := canal_rest_mesh()
				if not rm.is_empty():
					var om: Vector3 = rm["opening_ab"]
					open_ab = open_ab.lerp(om, mk)
					var axm: Vector3 = (rm["cervix_ab"] as Vector3) - om
					var lm := axm.length()
					var lf := (cerv_ab - (rest["opening_ab"] as Vector3)).length()
					var ax_mix: Vector3 = ((cerv_ab - (rest["opening_ab"] as Vector3)) / maxf(lf, 1e-6)).lerp(axm / maxf(lm, 1e-6), mk)
					open_ab = cerv_ab - ax_mix.normalized() * lerpf(lf, lm, mk)
			var ax: Vector3 = cerv_ab - open_ab
			var L := ax.length()
			if L >= 0.01:
				ax /= L
				var delta_w := Vector3.ZERO
				if _uter_cerv_follow_on:
					delta_w += _uter_cerv_follow
				if _fundus_lift > 1e-6 and _fundus_axis_ab.length_squared() > 1e-10:
					delta_w += _frame.basis * _fundus_axis_ab.normalized() * _fundus_lift
				var delta_ab: Vector3 = _frame.basis.inverse() * delta_w
				var field := canal_stir_offset_at(cerv_ab)
				# 球已明显过宫颈时，宫颈点上的跟随场正好等于宫颈位移也要开 link（顶端一圈顶点的跟随场不等于宫颈位移）。
				if (delta_ab - field).length_squared() > 1e-10 or (ball_past and delta_ab.length_squared() > 1e-10):
					var start_s := 0.0
					var tip := _follow_o.w
					if tip > 1e-5:
						start_s = clampf(tip, 0.0, L - 0.012) * (1.0 - smoothstep(L - 0.020, L, tip))
					link = Vector4(delta_ab.x, delta_ab.y, delta_ab.z, 1.0)
					ls = Vector4(field.x, field.y, field.z, 0.0)
					lo = Vector4(open_ab.x, open_ab.y, open_ab.z, start_s)
					la = Vector4(ax.x, ax.y, ax.z, L)
	if link != _canal_link or lo != _canal_link_o or la != _canal_link_a or ls != _canal_link_s:
		_canal_link_s = ls
		_canal_link = link
		_canal_link_o = lo
		_canal_link_a = la
		_canal_dirty = true
	# 旧的「顶升占用 canal_stretch」不再使用（手术/脱垂仍可用 canal_stretch）。
	if _lift_owns_stretch:
		clear_canal_stretch()
		_lift_owns_stretch = false


var _canal_link := Vector4.ZERO
var _canal_link_o := Vector4.ZERO
var _canal_link_a := Vector4(0, 1, 0, 0.05)
var _canal_link_s := Vector4.ZERO


func canal_link_world_delta() -> Vector3:
	_update_frame()
	return _frame.basis * Vector3(_canal_link.x, _canal_link.y, _canal_link.z) if _canal_link.w > 0.5 else Vector3.ZERO


## 主场景里所有可能画出子宫的网格：名称、可见性、层、着色器、顶升参数、包围盒。
func debug_enumerate_uterus_renderers() -> Array:
	flush_uniforms()
	_update_frame()
	var out: Array = []
	# --script 自检里 current_scene 常为 null，从 OrganRig 走会漏掉挂在角色骨骼上的宫体。
	var start: Node = self
	if get_tree() and get_tree().root:
		start = get_tree().root
	var all_mi: Array = []
	var seen := {}
	for om in organ_meshes:
		if om is MeshInstance3D and is_instance_valid(om):
			seen[om.get_instance_id()] = true
			all_mi.append(om)
	var stack: Array = [start]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n == null or not is_instance_valid(n):
			continue
		for c in n.get_children():
			stack.append(c)
		if not (n is MeshInstance3D):
			continue
		var mi0 := n as MeshInstance3D
		if seen.has(mi0.get_instance_id()):
			continue
		seen[mi0.get_instance_id()] = true
		all_mi.append(mi0)
	var uter_aabb := AABB()
	var have_uter := false
	for mi in organ_meshes:
		if mi == null or not is_instance_valid(mi) or mi.mesh == null:
			continue
		if str(mi.get_meta("organ_kind", "")) != "uterus":
			continue
		var a: AABB = mi.global_transform * mi.mesh.get_aabb()
		if not have_uter:
			uter_aabb = a
			have_uter = true
		else:
			uter_aabb = uter_aabb.merge(a)
	for mi in all_mi:
		var nm := str(mi.name).to_lower()
		var kind := str(mi.get_meta("organ_kind", ""))
		var matn := str(mi.get_meta("organ_material", "")).to_lower()
		var is_ut := kind == "uterus" or kind == "uterus_cavity" or kind == "tube" or kind == "ovary" or bool(mi.get_meta("is_uterus", false))
		var looks := is_ut or nm.find("uter") >= 0 or nm.find("endometr") >= 0 or matn.find("uter") >= 0 or nm.find("prolapse") >= 0 or nm.find("hang") >= 0 or nm.find("section") >= 0 or kind == "skinfill"
		var aabb := AABB()
		if mi.mesh:
			aabb = mi.global_transform * mi.mesh.get_aabb()
		var overlap := 0.0
		if have_uter and mi.mesh:
			var inter := uter_aabb.intersection(aabb)
			if inter.size.x > 0.0 and inter.size.y > 0.0 and inter.size.z > 0.0:
				var uv := uter_aabb.get_volume()
				overlap = inter.get_volume() / uv if uv > 1e-9 else 0.0
		if not looks and overlap < 0.08:
			continue
		var mat := mi.material_override as ShaderMaterial
		var surf: Material = null
		if mi.mesh and mi.mesh.get_surface_count() > 0:
			surf = mi.get_active_material(0)
		var sh := ""
		var lift_u := -1.0
		var rigid_u := -1.0
		var is_ut_u := false
		var use_mat: ShaderMaterial = mat
		if use_mat == null and surf is ShaderMaterial:
			use_mat = surf as ShaderMaterial
		if use_mat:
			if use_mat.shader:
				sh = str(use_mat.shader.resource_path)
			var lv = use_mat.get_shader_parameter("fundus_lift")
			if lv != null:
				lift_u = float(lv)
			var rv = use_mat.get_shader_parameter("fundus_lift_rigid")
			if rv != null:
				rigid_u = float(rv)
			var iu = use_mat.get_shader_parameter("is_uterus")
			if iu != null:
				is_ut_u = bool(iu)
		var nextp := false
		if use_mat and use_mat.next_pass != null:
			nextp = true
		var vis: bool = bool(mi.visible)
		if mi.is_inside_tree():
			vis = bool(mi.is_visible_in_tree())
		out.append({
			"path": str(mi.get_path()) if mi.is_inside_tree() else str(mi.name),
			"name": str(mi.name),
			"kind": kind,
			"visible": vis,
			"layers": int(mi.layers),
			"in_organ_meshes": organ_meshes.has(mi) if organ_meshes is Array else false,
			"shader": sh,
			"has_override": mat != null,
			"next_pass": nextp,
			"fundus_lift": lift_u,
			"fundus_lift_rigid": rigid_u,
			"is_uterus_uniform": is_ut_u,
			"is_uterus_meta": bool(mi.get_meta("is_uterus", false)),
			"center": aabb.get_center() if mi.mesh else mi.global_position,
			"size": aabb.size if mi.mesh else Vector3.ZERO,
			"local_origin": mi.position,
			"node_lift": _lift_rest_xf.has(mi.get_instance_id()),
			"aabb_overlap": overlap,
			"skeleton": str(mi.skeleton) if str(mi.skeleton) != "" else "",
			"blend_count": mi.mesh.get_blend_shape_count() if mi.mesh and mi.mesh is ArrayMesh else 0,
		})
	return out


func debug_visible_uterus_centroid_world() -> Vector3:
	# 真正画出来的宫体：蒙皮 + 实例变换后的世界质心（不含已关掉的宫体着色器顶升）。
	var acc := Vector3.ZERO
	var n := 0
	for mi in viscera_meshes("uterus"):
		if mi == null or not is_instance_valid(mi) or not (mi as MeshInstance3D).visible:
			continue
		if (mi as MeshInstance3D).mesh == null:
			continue
		var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 80)
		var pts: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, true, step)
		for i in pts.size():
			acc += pts[i]
			n += 1
	return acc / float(n) if n > 0 else Vector3.ZERO


func debug_vagina_lift_offsets() -> Dictionary:
	return debug_vagina_cervix_gap()


func debug_vagina_cervix_gap() -> Dictionary:
	flush_uniforms()
	# 量可见阴道材质上的 canal_stretch，以及拉伸后靠近宫颈的顶点到已顶起宫颈的距离。
	_update_frame()
	var out := {
		"gap": 99.0,
		"open_move": 0.0,
		"lift": _fundus_lift,
		"stretch_on": 0.0,
		"cervix_world": lifted_cervix_world(),
		"fornix_world": Vector3.ZERO,
		"n": 0,
	}
	var rest := canal_rest()
	var open_ab: Vector3 = rest.get("opening_ab", _fundus_open_ab)
	var cerv_ab: Vector3 = rest.get("cervix_ab", _fundus_cerv_ab)
	var axis_ab: Vector3 = rest.get("axis_ab", _fundus_axis_ab)
	if axis_ab.length_squared() < 1e-10:
		axis_ab = Vector3(0, 1, 0)
	axis_ab = axis_ab.normalized()
	var L := maxf((cerv_ab - open_ab).dot(axis_ab), 0.02)
	# 读真正阴道材质上的 uniforms。
	for mi in viscera_meshes("vagina"):
		if mi == null or not is_instance_valid(mi):
			continue
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat:
			out["stretch_on"] = float(mat.get_shader_parameter("canal_stretch_on"))
			var lk = mat.get_shader_parameter("canal_link")
			out["link_on"] = (lk as Vector4).w if lk is Vector4 else 0.0
			var now = mat.get_shader_parameter("canal_os_now")
			if now is Vector3:
				out["os_now_uniform"] = now
			break
	var cerv_w: Vector3 = out["cervix_world"]
	var acc := Vector3.ZERO
	var acc0 := Vector3.ZERO
	var n := 0
	var open_acc := 0.0
	var open_n := 0
	var piv := _uter_str_pivot if _uter_str_pivot.length_squared() > 1e-12 else cerv_ab
	for mi2 in viscera_meshes("vagina"):
		if mi2 == null or not is_instance_valid(mi2) or (mi2 as MeshInstance3D).mesh == null:
			continue
		var step := maxi(1, _organ_vcount(mi2 as MeshInstance3D) / 180)
		var pts: PackedVector3Array = _posed_organ_world_step(mi2 as MeshInstance3D, false, step)
		if pts.is_empty():
			continue
		for i in pts.size():
			var p_ab: Vector3 = _frame.affine_inverse() * pts[i]
			var ss := (p_ab - open_ab).dot(axis_ab)
			# 0.4.37：与阴道着色器同序：跟随场 → 顶端 canal_link → （手术/脱垂的）canal_stretch。
			var moved_ab: Vector3 = canal_deform_ab(p_ab + canal_stir_offset_at(p_ab) + canal_link_offset_ab(p_ab))
			if ss <= 0.012:
				open_acc += (moved_ab - p_ab).length()
				open_n += 1
			if ss >= L - 0.010:
				acc += _frame * moved_ab
				acc0 += p_ab
				n += 1
	if open_n > 0:
		out["open_move"] = open_acc / float(open_n)
	if n > 0:
		var fornix := acc / float(n)
		out["fornix_world"] = fornix
		out["gap"] = fornix.distance_to(cerv_w)
		out["n"] = n
		# 静止时阴道顶端到宫颈支点本来就差约 2 cm（模型）；「连着」= 相对静止时的偏差。
		var a0 := acc0 / float(n)
		out["rest_gap"] = a0.distance_to(piv)
		out["rel_dev"] = (fornix - cerv_w).distance_to(_frame.basis * (a0 - piv))
	elif _canal_stretch_on > 1e-5:
		# 没采到顶点时，退回用材质目标点。
		out["fornix_world"] = canal_os_now_world() if has_method("canal_os_now_world") else cerv_w
		out["gap"] = Vector3(out["fornix_world"]).distance_to(cerv_w)
	return out


func debug_fundus_shift_world() -> Vector3:
	# 可见子宫网格顶点按与着色器相同的刚体顶升公式得到的世界位移。
	var d := debug_visible_uterus_lift()
	return d.get("shift_world", Vector3.ZERO)


func debug_visible_uterus_lift() -> Dictionary:
	flush_uniforms()
	# 量的是画出来的网格：蒙皮 + 实例变换后的质心位移，不再用 CPU 着色器公式顶替。
	_update_frame()
	var out := {
		"shift_world": Vector3.ZERO,
		"node_shift_world": Vector3.ZERO,
		"uniform": 0.0,
		"rigid": 0.0,
		"n": 0,
		"visible": false,
		"lift": _fundus_lift,
	}
	var acc := Vector3.ZERO
	var n := 0
	var node_acc := Vector3.ZERO
	var node_n := 0
	for mi in viscera_meshes("uterus"):
		if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
			continue
		var m := mi as MeshInstance3D
		if m.visible:
			out["visible"] = true
		var mat := m.material_override as ShaderMaterial
		if mat:
			# 宫体着色器顶升已关掉（改走节点变换）；若仍非 0 说明被覆盖。
			out["uniform"] = float(mat.get_shader_parameter("fundus_lift"))
			out["rigid"] = float(mat.get_shader_parameter("fundus_lift_rigid"))
		var lifted: PackedVector3Array = _posed_organ_world(m, true)
		var rest: PackedVector3Array = _posed_organ_world(m, false)
		if lifted.is_empty() or rest.size() != lifted.size():
			continue
		var step := maxi(1, lifted.size() / 80)
		for i in range(0, lifted.size(), step):
			acc += lifted[i] - rest[i]
			n += 1
		var id := m.get_instance_id()
		if _lift_rest_xf.has(id):
			var parent := m.get_parent() as Node3D
			var dlocal: Vector3 = m.transform.origin - _lift_rest_xf[id].origin
			node_acc += parent.global_transform.basis * dlocal if parent else dlocal
			node_n += 1
	out["n"] = n
	if n > 0:
		out["shift_world"] = acc / float(n)
	if node_n > 0:
		out["node_shift_world"] = node_acc / float(node_n)
	return out


## 宫腔内壁沿插入轴最深处（世界），不含当前顶升。用于触壁深度，避免前倾投影把触壁算浅约 30 mm。
func cavity_fundus_along_world(opening_world: Vector3, axis_world: Vector3, include_instance: bool = false) -> float:
	_update_frame()
	if axis_world.length_squared() < 1e-10:
		return -1.0
	var ax := axis_world.normalized()
	var best := -1.0e9
	var n := 0
	var kinds := ["uterus_cavity", "uterus"]
	for kind in kinds:
		for mi in viscera_meshes(kind):
			if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
				continue
			var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 100)
			var pts: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, include_instance, step)
			if pts.is_empty():
				continue
			for i in pts.size():
				var s := (pts[i] - opening_world).dot(ax)
				if s > best:
					best = s
				n += 1
		if n > 8 and kind == "uterus_cavity" and best > 0.04:
			break
	return best if n > 0 else -1.0


## 将休息网格点变到当前插入变形后的腹部坐标（拉直 + 球撑开 + 宫底顶起）。
func _deformed_uterus_ab(p_ab: Vector3, cavity: bool) -> Vector3:
	var q := p_ab
	q += uterus_straighten_offset_at(q) if has_method("uterus_straighten_offset_at") else Vector3.ZERO
	q += canal_stir_offset_at(q)
	q += cervix_canal_offset_at(q)
	q += uterus_ball_offset_at(q, 0.0 if cavity else -1.0)
	q += fundus_lift_offset_at(q)
	return q


## 球心是否还在宫腔内、是否低于外膜宫底，以及内外膜最小壁厚。
func debug_insert_enclosure(tip_world: Vector3, radius: float) -> Dictionary:
	var out := {
		"ok": false,
		"inside_cavity": false,
		"below_outer": false,
		"wall_min": 99.0,
		"tip_along": 0.0,
		"cavity_along": 0.0,
		"outer_along": 0.0,
		"cavity_n": 0,
		"outer_n": 0,
	}
	if _frame == null:
		return out
	var xf: Transform3D = _frame
	var tip_ab: Vector3 = xf.affine_inverse() * tip_world
	var canal: Dictionary = vagina_canal() if has_method("vagina_canal") else {}
	var ax: Vector3 = canal.get("axis_ab", _fundus_axis_ab)
	if ax.length_squared() < 1e-10:
		ax = Vector3(0, 1, 0)
	else:
		ax = ax.normalized()
	var open_ab: Vector3 = canal.get("opening_ab", _fundus_open_ab)
	out["tip_along"] = (tip_ab - open_ab).dot(ax)
	var cav_along := -1e9
	var out_along := -1e9
	var cav_pts: Array = []
	var out_pts: Array = []
	for rec in [[true, "uterus_cavity"], [false, "uterus"]]:
		var cavity: bool = rec[0]
		var kind := str(rec[1])
		var arr: Array = viscera_meshes(kind) if has_method("viscera_meshes") else []
		for mi in arr:
			if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
				continue
			var mesh: Mesh = (mi as MeshInstance3D).mesh
			if mesh.get_surface_count() < 1:
				continue
			var a: Array = mesh.surface_get_arrays(0)
			if a.is_empty() or a[Mesh.ARRAY_VERTEX] == null:
				continue
			var P: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var step := maxi(1, P.size() / 120)
			var gxf: Transform3D = (mi as MeshInstance3D).global_transform
			for i in range(0, P.size(), step):
				var p_ab: Vector3 = xf.affine_inverse() * (gxf * P[i])
				var d: Vector3 = _deformed_uterus_ab(p_ab, cavity)
				var along := (d - open_ab).dot(ax)
				if cavity:
					cav_along = maxf(cav_along, along)
					cav_pts.append(d)
				else:
					out_along = maxf(out_along, along)
					out_pts.append(d)
	out["cavity_along"] = cav_along
	out["outer_along"] = out_along
	out["cavity_n"] = cav_pts.size()
	out["outer_n"] = out_pts.size()
	# 球心沿轴不超过外膜最远点，并留出半径余量，这样球不会顶出宫底。
	out["below_outer"] = out_along > -1e8 and out["tip_along"] + radius < out_along + 0.001
	out["inside_cavity"] = cav_along > -1e8 and out["tip_along"] + 0.001 < cav_along + maxf(radius * 0.15, 0.002)
	out["fundus_wall"] = out_along - cav_along if (out_along > -1e8 and cav_along > -1e8) else 0.0
	var wall_min := 99.0
	var wn := 0
	# 子宫网格常含内外两层。只测宫底/侧壁（朝向开口的锥会落到宫颈口），沿同一射线取外膜最远点。
	for pc0 in cav_pts:
		var pc: Vector3 = pc0
		var dc: Vector3 = pc - tip_ab
		var lc: float = dc.length()
		if lc > radius + 0.012 or lc < radius * 0.6:
			continue
		# 朝向宫口的方向没有闭合外膜，不算穿模。
		if dc.dot(ax) < -radius * 0.2:
			continue
		var dir: Vector3 = dc / lc
		var far_lo := -1.0
		for po0 in out_pts:
			var po: Vector3 = po0
			var d2: Vector3 = po - tip_ab
			var lo := d2.length()
			if lo < 1e-5:
				continue
			if d2.dot(dir) / lo < 0.85:
				continue
			far_lo = lo if far_lo < 0.0 else maxf(far_lo, lo)
		if far_lo >= 0.0:
			var th := far_lo - lc
			wall_min = minf(wall_min, th)
			wn += 1
			if th < 0.0:
				out["wall_neg"] = int(out.get("wall_neg", 0)) + 1
	out["wall_samples"] = wn
	out["wall_min"] = wall_min if wn > 0 else 99.0
	var thick_ok: bool = float(out["fundus_wall"]) >= 0.002 and (wn == 0 or wall_min >= 0.002)
	out["ok"] = bool(out["below_outer"]) and bool(out["inside_cavity"]) and thick_ok
	return out


func fundus_lift_offset_at(p_ab: Vector3, rigid: bool = false) -> Vector3:
	if _fundus_lift <= 1e-6:
		return Vector3.ZERO
	var ax := _fundus_axis_ab
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	if rigid:
		return ax * _fundus_lift
	var L := maxf((_fundus_cerv_ab - _fundus_open_ab).dot(ax), 0.02)
	var s := (p_ab - _fundus_open_ab).dot(ax)
	var tt := 0.0
	if s <= 0.0:
		tt = 0.0
	elif s >= L:
		tt = 1.0
	else:
		var u := s / L
		tt = u * u * (3.0 - 2.0 * u)
	if s >= L - 0.008:
		return ax * _fundus_lift * tt
	var mid := _fundus_open_ab + ax * clampf(s, 0.0, L)
	var rad := p_ab.distance_to(mid)
	var rw := 1.0 - smoothstep(0.055, 0.110, rad)
	if rw <= 1e-5:
		return Vector3.ZERO
	return ax * _fundus_lift * tt * rw


func torso_profile_at_ab(y_rel: float) -> Vector3:
	return _profile_at(y_rel)


func section_profile_params() -> Dictionary:
	flush_uniforms()
	# 给断面填充着色器复用透视窗口同一张 RGBA8 剖面纹理。
	if _prof_tex == null and meta.has("profile"):
		# 确保纹理已建（皮肤安装时会建；若没有，用第一份皮肤材质路径建一次）。
		if not _skin_mats.is_empty() and _skin_mats[0] is ShaderMaterial:
			_set_profile_params(_skin_mats[0])
	if _prof_tex == null:
		return {}
	var m: ShaderMaterial = _skin_mats[0] if (not _skin_mats.is_empty() and _skin_mats[0] is ShaderMaterial) else null
	if m == null:
		return {"prof_tex": _prof_tex, "prof_n": 20}
	return {
		"prof_tex": _prof_tex,
		"prof_n": int(m.get_shader_parameter("prof_n") or 20),
		"prof_bias": m.get_shader_parameter("prof_bias"),
		"prof_scale": m.get_shader_parameter("prof_scale"),
	}


func limb_exclusion_capsules_world() -> Array:
	# 前臂到指尖，不包含上臂近肩段，以免矢状面切掉肩部轮廓。
	var out: Array = []
	if _skel == null:
		return out
	var pairs := [
		["L_Forearm_a", "L_Hand_a", 0.042],
		["R_Forearm_a", "R_Hand_a", 0.042],
		["L_Hand_a", "L_Middle_a", 0.038],
		["R_Hand_a", "R_Middle_a", 0.038],
		["L_Hand_a", "L_Thumb_a", 0.030],
		["R_Hand_a", "R_Thumb_a", 0.030],
		["L_Hand_a", "L_Index_a", 0.030],
		["R_Hand_a", "R_Index_a", 0.030],
	]
	var xf := _skel.global_transform
	for rec in pairs:
		var ia := _skel.find_bone(str(rec[0]))
		var ib := _skel.find_bone(str(rec[1]))
		if ia < 0 or ib < 0:
			continue
		var a: Vector3 = xf * _skel.get_bone_global_pose(ia).origin
		var b: Vector3 = xf * _skel.get_bone_global_pose(ib).origin
		if not a.is_finite() or not b.is_finite():
			continue
		out.append({"a": a, "b": b, "r": float(rec[2])})
		if out.size() >= 8:
			break
	return out


func uterus_section_shape() -> Dictionary:
	# 断面填充用的宫体椭圆：宫颈 + 当前（可已拉直）宫轴 + 休息尺寸。
	var canal: Dictionary = vagina_canal() if has_method("vagina_canal") else {}
	var cerv: Vector3 = canal.get("cervix_ab", Vector3.ZERO)
	var ax := uterus_rest_axis_ab()
	if _uter_str > 0.05 and _uter_str_to.length_squared() > 1e-10:
		ax = ax.lerp(_uter_str_to.normalized(), clampf(_uter_str, 0.0, 1.0))
		if ax.length_squared() > 1e-10:
			ax = ax.normalized()
	var mn := Vector3(-0.023, 0.933, 0.016)
	var mx := Vector3(0.023, 0.992, 0.071)
	if meta.get("uterus") is Dictionary:
		var u: Dictionary = meta["uterus"]
		if u.get("min") is Array and (u["min"] as Array).size() >= 3:
			mn = Vector3(float(u["min"][0]), float(u["min"][1]), float(u["min"][2]))
		if u.get("max") is Array and (u["max"] as Array).size() >= 3:
			mx = Vector3(float(u["max"][0]), float(u["max"][1]), float(u["max"][2]))
	elif _uterus_aabb.size.length() > 1e-4:
		mn = _uterus_aabb.position
		mx = _uterus_aabb.position + _uterus_aabb.size
	var size := mx - mn
	var ulen := maxf(size.length() * 0.72, maxf(size.y, 0.04))
	var ur := maxf(maxf(size.x, size.z) * 0.52, 0.016)
	var wall := 0.006
	if meta.get("uterus_cavity") is Dictionary:
		wall = maxf(float((meta["uterus_cavity"] as Dictionary).get("wall_m", 0.0028)) + 0.003, 0.005)
	return {"cervix_ab": cerv, "axis_ab": ax, "len": ulen, "rad": ur, "wall": wall}


func speculum_offset_ab(p_ab: Vector3) -> Vector3:
	# 与 organ_common.speculum_offset 同一公式（含 0.4.41 的截面中心平移），供包络/位移自检。
	return _speculum_offset_ab_wall(p_ab, 0.0)


func speculum_offset_ab_n(p_ab: Vector3, n_ab: Vector3, classify: bool = true, wall: float = -1.0) -> Vector3:
	# 与着色器同一套：内膜推到叶片截面，外膜再向外加壁厚。
	var base := speculum_offset_ab(p_ab)
	# Recompute with wall: call internal by temporarily using vertex_shell.
	var depth := _spec_o.w
	if depth <= 0.0:
		return Vector3.ZERO
	var o := Vector3(_spec_o.x, _spec_o.y, _spec_o.z)
	var ax := Vector3(_spec_d.x, _spec_d.y, _spec_d.z)
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	var w := vagina_shell_wall() if wall < 0.0 else wall
	var use := vertex_shell_at(p_ab, o, ax, n_ab, classify, w)
	# Fall back to re-evaluating SDF with target_e = use. Duplicate of speculum_offset_ab with wall.
	return _speculum_offset_ab_wall(p_ab, use)


## 0.4.41：扩张器位移的 CPU 镜像（与着色器 spec_station / spec_center_offset / speculum_offset 同序同式）。
func _spec_basis() -> Array:
	var ax := Vector3(_spec_d.x, _spec_d.y, _spec_d.z)
	if ax.length_squared() < 1e-10:
		return []
	ax = ax.normalized()
	var up := Vector3(_spec_u.x, _spec_u.y, _spec_u.z)
	up = up - ax * up.dot(ax)
	if up.length_squared() < 1e-10:
		return []
	up = up.normalized()
	return [ax, up, ax.cross(up).normalized()]


func spec_station_at(s: float) -> Vector4:
	var L := maxf(_spec_m.w, 0.02)
	if _spec_ctr.size() != 8:
		return Vector4(0, 0, 0.004, 0.008)
	var x := clampf(s / L, 0.0, 1.0) * 7.0
	var i0 := mini(int(floor(x)), 6)
	return _spec_ctr[i0].lerp(_spec_ctr[i0 + 1], x - float(i0))


func spec_center_offset_at(p_ab: Vector3) -> Vector3:
	var depth := _spec_o.w
	var L := _spec_m.w
	if depth <= 0.0 or L <= 0.01 or _spec_ctr.size() != 8:
		return Vector3.ZERO
	var bs := _spec_basis()
	if bs.is_empty():
		return Vector3.ZERO
	var s := (p_ab - Vector3(_spec_o.x, _spec_o.y, _spec_o.z)).dot(bs[0])
	var f := (1.0 - smoothstep(0.0, 0.015, -s)) * (1.0 - smoothstep(L, L + 0.015, s))
	if f <= 1e-4:
		return Vector3.ZERO
	var c := spec_station_at(s)
	return -((bs[2] as Vector3) * c.x + (bs[1] as Vector3) * c.y) * f * clampf(_spec_m.x, 0.0, 1.0)


func _speculum_offset_ab_wall(p_ab: Vector3, wall: float) -> Vector3:
	var depth := _spec_o.w
	if depth <= 0.0:
		return Vector3.ZERO
	var ctr := spec_center_offset_at(p_ab)
	var p := p_ab + ctr
	var o := Vector3(_spec_o.x, _spec_o.y, _spec_o.z)
	var ax := Vector3(_spec_d.x, _spec_d.y, _spec_d.z)
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	var up := Vector3(_spec_u.x, _spec_u.y, _spec_u.z)
	up = up - ax * up.dot(ax)
	if up.length_squared() < 1e-10:
		return Vector3.ZERO
	up = up.normalized()
	var side := ax.cross(up)
	if side.length_squared() < 1e-10:
		return Vector3.ZERO
	side = side.normalized()
	var half_tip := maxf(_spec_d.w, 0.002)
	var half_side := maxf(_spec_u.w, 0.008)
	var mixv := clampf(_spec_m.x, 0.0, 1.0)
	var half_closed := maxf(_spec_m.y, 0.002)
	var cr := _spec_m.z
	if cr < 1e-5:
		cr = 0.004
	var v := p - o
	var s := v.dot(ax)
	var smin := -0.012
	var smax := depth + 0.014
	if s < smin - 0.012 or s > smax + 0.025:
		return ctr
	var along_w := smoothstep(smin - 0.010, smin, s) * (1.0 - smoothstep(smax, smax + 0.02, s))
	if along_w < 0.01:
		return ctr
	var along := clampf(s / maxf(depth, 1e-4), 0.0, 1.0)
	var ry := lerpf(half_closed, half_tip, along)
	var rx := half_side * lerpf(1.0, 0.85, along)
	cr = minf(cr, minf(rx, ry) - 0.0004)
	var xu := v.dot(side)
	var yu := v.dot(up)
	var Envelope := preload("res://scripts/body/vulva/envelope_inserter.gd")
	var e: float = Envelope.stadium_sdf(xu, yu, rx, ry, cr)
	if e >= wall:
		var retract0 := 0.0
		if s < 0.0:
			retract0 = -s * (1.0 - smoothstep(-0.003, 0.0, s))
		return ctr + ax * retract0 * mixv * along_w
	var st := spec_station_at(s)
	var hit: Vector2 = Envelope.stadium_project_ring(xu, yu, st.z, st.w, rx, ry, cr, 1.0)
	if wall > 1e-6:
		var gn: Vector2 = Envelope.stadium_grad(hit.x, hit.y, rx, ry, cr)
		if gn.length() > 1e-8:
			hit += gn.normalized() * wall
	var g := hit - Vector2(xu, yu)
	# 0.4.42：开口前方的外膜袖口收回开口平面，避免挡在扩张器视野里。
	var retract := 0.0
	if s < 0.0:
		retract = -s * (1.0 - smoothstep(-0.003, 0.0, s))
	if g.length_squared() < 1e-12:
		return ctr + ax * retract * mixv * along_w
	return ctr + (side * g.x + up * g.y + ax * retract) * mixv * along_w


## 0.4.41 诊断：渲染态阴道（蒙皮 + 全部位移）里，已插入段（距外口 6 mm 到杆长）有多少顶点落进叶片外壳里。
## 返回 {"min_sdf": 最深穿入(米, <0 = 穿进叶片), "n_in": 穿入 > 0.5 mm 的顶点数, "n": 统计顶点数}。
func debug_speculum_clearance() -> Dictionary:
	var out := {"min_sdf": 1.0, "n_in": 0, "n": 0}
	var depth := _spec_o.w
	if depth <= 0.0:
		return out
	var o := Vector3(_spec_o.x, _spec_o.y, _spec_o.z)
	var ax := Vector3(_spec_d.x, _spec_d.y, _spec_d.z).normalized()
	var up := Vector3(_spec_u.x, _spec_u.y, _spec_u.z)
	up = (up - ax * up.dot(ax)).normalized()
	var side := ax.cross(up).normalized()
	var Envelope := preload("res://scripts/body/vulva/envelope_inserter.gd")
	var inv := _frame.affine_inverse()
	for mi in viscera_meshes("vagina"):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		var P: PackedVector3Array = _posed_organ_world_step(mi, true, 1)
		var k := 0
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			for i in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
				var p: Vector3 = inv * P[k]
				k += 1
				p += vagina_offset_ab(p, _frame.basis.inverse() * nor[i])
				var v := p - o
				var sd := v.dot(ax)
				if sd < 0.006 or sd > depth:
					continue
				var al := clampf(sd / maxf(depth, 1e-4), 0.0, 1.0)
				var ry := lerpf(maxf(_spec_m.y, 0.002), maxf(_spec_d.w, 0.002), al)
				var rx := maxf(_spec_u.w, 0.008) * lerpf(1.0, 0.85, al)
				var cr := _spec_m.z if _spec_m.z > 1e-5 else 0.004
				cr = minf(cr, minf(rx, ry) - 0.0004)
				var e: float = Envelope.stadium_sdf(v.dot(side), v.dot(up), rx, ry, cr)
				out["n"] = int(out["n"]) + 1
				out["min_sdf"] = minf(float(out["min_sdf"]), e)
				if e < -0.0005:
					out["n_in"] = int(out["n_in"]) + 1
	return out


## 0.4.42：扩张器开口外沿轴向里打一组射线，跳过片元会丢掉的管腔弦面（sdf < -2 mm）。
## 返回 n/n_clear/n_block/n_deep/center_s/center_kind。n_deep = 中心射线第一可见命中深入口 40 mm 以上，或打到宫体/宫腔。
func debug_aperture_first_hits() -> Dictionary:
	var out := {"n": 0, "n_clear": 0, "n_block": 0, "n_deep": 0, "center_s": -1.0, "center_kind": ""}
	var depth := _spec_o.w
	if depth <= 0.0:
		return out
	var o := Vector3(_spec_o.x, _spec_o.y, _spec_o.z)
	var ax := Vector3(_spec_d.x, _spec_d.y, _spec_d.z)
	if ax.length_squared() < 1e-10:
		return out
	ax = ax.normalized()
	var up := Vector3(_spec_u.x, _spec_u.y, _spec_u.z)
	up = (up - ax * up.dot(ax)).normalized()
	var side := ax.cross(up).normalized()
	var hy := maxf(_spec_m.y, 0.002)
	var hx := maxf(_spec_u.w, 0.008)
	var Envelope := preload("res://scripts/body/vulva/envelope_inserter.gd")
	var inv := _frame.affine_inverse()
	var tris: Array = []  # [a,b,c,kind]
	var fr: Transform3D = _frame
	for mi in viscera_meshes("vagina"):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		var Pw: PackedVector3Array = _posed_organ_world_step(mi, true, 1)
		var k := 0
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var src: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nor: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var W := PackedVector3Array()
			W.resize(src.size())
			for i in src.size():
				var p: Vector3 = inv * Pw[k]
				var nrm := Vector3.UP
				if i < nor.size():
					nrm = fr.basis.inverse() * ((mi as MeshInstance3D).global_transform.basis * nor[i])
				p += vagina_offset_ab(p, nrm)
				W[i] = p
				k += 1
			for t in idx.size() / 3:
				tris.append([W[idx[t * 3]], W[idx[t * 3 + 1]], W[idx[t * 3 + 2]], "vagina"])
	for kind in ["uterus", "uterus_cavity"]:
		for mi2 in viscera_meshes(kind):
			var mesh2: Mesh = (mi2 as MeshInstance3D).mesh
			var P2: PackedVector3Array = _posed_organ_world_step(mi2, true, 1)
			var k2 := 0
			for si2 in mesh2.get_surface_count():
				var arr2 := mesh2.surface_get_arrays(si2)
				var src2: PackedVector3Array = arr2[Mesh.ARRAY_VERTEX]
				var idx2: PackedInt32Array = arr2[Mesh.ARRAY_INDEX]
				var W2 := PackedVector3Array()
				W2.resize(src2.size())
				for i2 in src2.size():
					W2[i2] = inv * P2[k2]
					k2 += 1
				for t2 in idx2.size() / 3:
					tris.append([W2[idx2[t2 * 3]], W2[idx2[t2 * 3 + 1]], W2[idx2[t2 * 3 + 2]], kind])
	var orig := o - ax * 0.16
	var frac := 0.55
	for iy in range(-2, 3):
		for ix in range(-2, 3):
			var u := float(ix) / 2.0 * frac
			var v := float(iy) / 2.0 * frac
			if u * u + v * v > frac * frac + 1e-6:
				continue
			var target := o + side * (u * hx) + up * (v * hy)
			var dir := (target - orig)
			if dir.length_squared() < 1e-10:
				continue
			dir = dir.normalized()
			var best_t := 1e6
			var best_kind := ""
			var best_p := orig
			for tri in tris:
				var tt := _sbm_ray_tri(orig, dir, tri[0], tri[1], tri[2])
				if tt < 0.0 or tt >= best_t:
					continue
				var hp: Vector3 = orig + dir * tt
				if String(tri[3]) == "vagina" and _speculum_lumen_sdf_ab(hp, Envelope, o, ax, up, side, depth) < -0.002:
					continue
				best_t = tt
				best_kind = String(tri[3])
				best_p = hp
			out["n"] = int(out["n"]) + 1
			var sm := (best_p - o).dot(ax) if best_kind != "" else 1.0
			var is_c := (ix == 0 and iy == 0)
			if is_c:
				out["center_s"] = sm if best_kind != "" else 1.0
				out["center_kind"] = best_kind if best_kind != "" else "none"
			if best_kind == "":
				out["n_clear"] = int(out["n_clear"]) + 1
				out["n_deep"] = int(out["n_deep"]) + 1
			elif best_kind == "vagina":
				var e: float = _speculum_lumen_sdf_ab(best_p, Envelope, o, ax, up, side, depth)
				if e < -0.002 and sm < 0.040:
					out["n_block"] = int(out["n_block"]) + 1
				else:
					out["n_clear"] = int(out["n_clear"]) + 1
					if sm >= 0.040:
						out["n_deep"] = int(out["n_deep"]) + 1
			else:
				out["n_clear"] = int(out["n_clear"]) + 1
				out["n_deep"] = int(out["n_deep"]) + 1
	return out


func _speculum_lumen_sdf_ab(p: Vector3, Envelope, o: Vector3, ax: Vector3, up: Vector3, side: Vector3, depth: float) -> float:
	var v := p - o
	var s := v.dot(ax)
	if s < -0.008 or s > depth + 0.014:
		return 1.0
	var along := clampf(s / maxf(depth, 1e-4), 0.0, 1.0)
	var ry := lerpf(maxf(_spec_m.y, 0.002), maxf(_spec_d.w, 0.002), along)
	var rx := maxf(_spec_u.w, 0.008) * lerpf(1.0, 0.85, along)
	var cr := _spec_m.z if _spec_m.z > 1e-5 else 0.004
	cr = minf(cr, minf(rx, ry) - 0.0004)
	return Envelope.stadium_sdf(v.dot(side), v.dot(up), rx, ry, cr)


func _sbm_ray_tri(orig: Vector3, dir: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var e1 := b - a
	var e2 := c - a
	var pvec := dir.cross(e2)
	var det := e1.dot(pvec)
	if absf(det) < 1e-12:
		return -1.0
	var inv_d := 1.0 / det
	var tvec := orig - a
	var u := tvec.dot(pvec) * inv_d
	if u < 0.0 or u > 1.0:
		return -1.0
	var qvec := tvec.cross(e1)
	var v := dir.dot(qvec) * inv_d
	if v < 0.0 or u + v > 1.0:
		return -1.0
	var tt := e2.dot(qvec) * inv_d
	return tt if tt > 1e-5 else -1.0


## 0.4.41：休息（蒙皮后）阴道各截面（8 段）相对扩张器轴的中心偏移和半轴，按姿态缓存。
## 第 0 段的半轴取外口环（vulva.mouth_loop）的，保证外口环和阴道第一圈用同一个摊角。
var _spec_ctr := PackedVector4Array()
var _spec_ctr_frame := Transform3D()
var _spec_ctr_ax := Vector3.ZERO


func refresh_spec_center(origin_ab: Vector3, ax: Vector3, length: float) -> void:
	if not _spec_ctr.is_empty() and _spec_ctr_frame.origin.distance_to(_frame.origin) < 0.01 \
			and _spec_ctr_frame.basis.y.dot(_frame.basis.y) > 0.9995 and _spec_ctr_ax.dot(ax) > 0.9995:
		return
	_spec_ctr_frame = _frame
	_spec_ctr_ax = ax
	var bs := _spec_basis()
	if bs.is_empty():
		return
	var up: Vector3 = bs[1]
	var side: Vector3 = bs[2]
	var inv := _frame.affine_inverse()
	var pts: Array = []
	for _i in 8:
		pts.append(PackedVector2Array())
	for mi in viscera_meshes("vagina"):
		for pw in _posed_organ_world_step(mi, true, 2):
			var v: Vector3 = inv * pw - origin_ab
			var s := v.dot(ax)
			var rad := v - ax * s
			if rad.length() > 0.045:
				continue
			var x := s / length * 7.0
			var i := int(round(x))
			if i < 0 or i > 7 or absf(x - float(i)) > 0.6:
				continue
			(pts[i] as PackedVector2Array).append(Vector2(rad.dot(side), rad.dot(up)))
	var b := PackedVector4Array()
	b.resize(8)
	for i in 8:
		var q: PackedVector2Array = pts[i]
		if q.size() < 6:
			b[i] = Vector4(INF, 0, 0, 0)
			continue
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p2 in q:
			lo = Vector2(minf(lo.x, p2.x), minf(lo.y, p2.y))
			hi = Vector2(maxf(hi.x, p2.x), maxf(hi.y, p2.y))
		# 中心取包围盒中心（顶点密度不均，平均值会偏向密的一侧）；半轴留 0.5 mm 下限。
		var c := (lo + hi) * 0.5
		var hl := (hi - lo) * 0.5
		var cl := c.length()
		if cl > 0.012:
			c = c * (0.012 / cl)
		b[i] = Vector4(c.x, c.y, maxf(hl.x, 0.0005), maxf(hl.y, 0.0005))
	for _pass in 8:
		for i in 8:
			if is_inf(b[i].x):
				if i > 0 and not is_inf(b[i - 1].x):
					b[i] = b[i - 1]
				elif i < 7 and not is_inf(b[i + 1].x):
					b[i] = b[i + 1]
	for i in 8:
		if is_inf(b[i].x):
			b[i] = Vector4(0, 0, 0.004, 0.008)
	# 外口环半轴。
	if vulva != null and vulva.has_method("mouth_loop"):
		var ml: PackedVector3Array = vulva.call("mouth_loop")
		if ml.size() >= 6:
			var mc := Vector3.ZERO
			for q3 in ml:
				mc += q3
			mc /= float(ml.size())
			var ra := 0.0
			var rb := 0.0
			for q4 in ml:
				ra = maxf(ra, absf((q4 - mc).dot(side)))
				rb = maxf(rb, absf((q4 - mc).dot(up)))
			b[0] = Vector4(b[0].x, b[0].y, maxf(ra, 0.0005), maxf(rb, 0.0005))
	_spec_ctr = b
	_push_dilate_uniforms()


func debug_speculum_channel(station: float = 0.010) -> Dictionary:
	# 已插入段某截面上，内膜顶点经扩张器位移后的侧向/开合半宽。竖条 bug 时 hx 仍接近休息缝宽。
	var out := {"ok": false, "hx": 0.0, "hy": 0.0, "n": 0, "n_side": 0, "rx": 0.0, "ry": 0.0}
	if _spec_o.w <= 0.0:
		return out
	var o := Vector3(_spec_o.x, _spec_o.y, _spec_o.z)
	var ax := Vector3(_spec_d.x, _spec_d.y, _spec_d.z)
	if ax.length_squared() < 1e-10:
		return out
	ax = ax.normalized()
	var up := Vector3(_spec_u.x, _spec_u.y, _spec_u.z)
	up = up - ax * up.dot(ax)
	if up.length_squared() < 1e-10:
		return out
	up = up.normalized()
	var side := ax.cross(up).normalized()
	var depth := _spec_o.w
	var along := clampf(station / maxf(depth, 1e-4), 0.0, 1.0)
	var ry := lerpf(maxf(_spec_m.y, 0.002), maxf(_spec_d.w, 0.002), along)
	var rx := maxf(_spec_u.w, 0.008) * lerpf(1.0, 0.85, along)
	out["rx"] = rx
	out["ry"] = ry
	var hx := 0.0
	var hy := 0.0
	var n := 0
	var n_side := 0
	for mi in viscera_meshes("vagina"):
		if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
			continue
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		var a = mesh.surface_get_arrays(0)
		if a.is_empty() or a[Mesh.ARRAY_VERTEX] == null:
			continue
		var P: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var N: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if a[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var xf: Transform3D = _frame if _frame != null else Transform3D.IDENTITY
		var l2w: Transform3D = (mi as MeshInstance3D).global_transform
		for j in P.size():
			var pab: Vector3 = xf.affine_inverse() * (l2w * P[j])
			var nab := Vector3.ZERO
			if j < N.size():
				nab = (xf.basis.inverse() * (l2w.basis * N[j])).normalized()
			pab += speculum_offset_ab_n(pab, nab, true)
			var s := (pab - o).dot(ax)
			if absf(s - station) > 0.006:
				continue
			var xu := (pab - o).dot(side)
			var yu := (pab - o).dot(up)
			hx = maxf(hx, absf(xu))
			hy = maxf(hy, absf(yu))
			n += 1
			if absf(xu) >= rx * 0.45:
				n_side += 1
	out["hx"] = hx
	out["hy"] = hy
	out["n"] = n
	out["n_side"] = n_side
	out["ok"] = n >= 8 and hx >= rx * 0.45 and hy >= ry * 0.45
	return out


func debug_speculum_wall_min() -> Dictionary:
	# 扩张后阴道内外壁沿径向的最小间距（休息网格 + 扩张器位移）。
	var out := {"ok": false, "wall_min": 99.0, "n_in": 0, "n_out": 0, "samples": 0}
	var meshes: Array = viscera_meshes("vagina") if has_method("viscera_meshes") else []
	if meshes.is_empty() or _spec_o.w <= 0.0:
		return out
	var o := Vector3(_spec_o.x, _spec_o.y, _spec_o.z)
	var ax := Vector3(_spec_d.x, _spec_d.y, _spec_d.z)
	if ax.length_squared() < 1e-10:
		return out
	ax = ax.normalized()
	var wall := vagina_shell_wall()
	var bins := 8
	var inn: PackedFloat32Array = PackedFloat32Array()
	var outt: PackedFloat32Array = PackedFloat32Array()
	inn.resize(bins)
	outt.resize(bins)
	var ic: PackedInt32Array = PackedInt32Array()
	var oc: PackedInt32Array = PackedInt32Array()
	ic.resize(bins)
	oc.resize(bins)
	for b in bins:
		inn[b] = 0.0
		outt[b] = 0.0
		ic[b] = 0
		oc[b] = 0
	if _frame == null:
		return out
	var xf: Transform3D = _frame
	for mi in meshes:
		if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
			continue
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
				continue
			var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var N: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var l2w: Transform3D = (mi as MeshInstance3D).global_transform
			for i in P.size():
				var pw: Vector3 = l2w * P[i]
				var pab: Vector3 = xf.affine_inverse() * pw
				var n_ab := Vector3.ZERO
				if N.size() == P.size():
					n_ab = (xf.basis.inverse() * (l2w.basis * N[i])).normalized()
				var off := speculum_offset_ab_n(pab, n_ab, true, wall)
				var q := pab + off
				var s := (q - o).dot(ax)
				if s < -0.02 or s > _spec_o.w + 0.01:
					continue
				var radial := (q - o) - ax * s
				var r := radial.length()
				var bi := int(clampf(s / maxf(_spec_o.w, 0.01) * float(bins), 0.0, float(bins - 1)))
				var is_out := n_ab.length_squared() > 1e-8 and n_ab.dot(radial) > 0.0
				if is_out:
					outt[bi] += r
					oc[bi] += 1
				else:
					inn[bi] += r
					ic[bi] += 1
	var wmin := 99.0
	var samp := 0
	var nin := 0
	var nout := 0
	for b2 in bins:
		nin += int(ic[b2])
		nout += int(oc[b2])
		if int(ic[b2]) < 3 or int(oc[b2]) < 3:
			continue
		var ri := inn[b2] / float(ic[b2])
		var ro := outt[b2] / float(oc[b2])
		wmin = minf(wmin, ro - ri)
		samp += 1
	out["n_in"] = nin
	out["n_out"] = nout
	out["samples"] = samp
	out["wall_min"] = wmin
	out["ok"] = samp > 0 and wmin >= 0.002
	return out


func _dilate_shown_vec4s() -> PackedVector4Array:
	var out := PackedVector4Array()
	out.resize(8)
	if _dilate_shown.size() != DILATE_BINS:
		return out
	for i in 8:
		var b := i * 4
		out[i] = Vector4(_dilate_shown[b], _dilate_shown[b + 1], _dilate_shown[b + 2], _dilate_shown[b + 3])
	return out


## 0.4.35：setter 只标脏，宫体实例变换（顶升/拉直）照旧立即更新；材质 uniform 在帧末（UniformFlush 节点，
## 最高 process_priority）统一写一次，值没变不写。读材质的调试接口/断面先调 flush_uniforms()。
var _dilate_dirty := false
var _sanitize_dirty := false
var _viscera_dirty := false
var _dilate_last_snap: Array = []
var uniform_flushes := 0
var uniform_flush_skips := 0
var _flush_node: Node = null


func _push_dilate_uniforms() -> void:
	_dilate_dirty = true
	_sanitize_dirty = true
	_ensure_flush_node()
	_apply_visible_fundus_lift()


func _ensure_flush_node() -> void:
	if _flush_node != null and is_instance_valid(_flush_node):
		return
	if not is_inside_tree():
		return
	_flush_node = UniformFlushNode.new()
	_flush_node.name = "UniformFlush"
	_flush_node.set("rig", self)
	add_child(_flush_node)


var _stomp_dent: Array = []
var _dent_dirty := false


func set_stomp_dent(point: Vector3, press: float) -> void:
	if press>0.:
		_update_frame()
		var center := _frame.affine_inverse()*point
		_stomp_dent = [center,center-Vector3.BACK*.021*press,.073]
	elif _stomp_dent.is_empty():
		return
	else:
		_stomp_dent.clear()
	_dent_dirty = true


func _flush_dent(nu: float) -> void:
	_dent_dirty = false
	var sq := _stomp_dent if not _stomp_dent.is_empty() else tools.squeeze_target()
	for m in _all_mats:
		if sq.is_empty():
			m.set_shader_parameter("dent", Vector4.ZERO)
		else:
			var g0: Vector3 = sq[0]
			m.set_shader_parameter("dent", Vector4(g0.x, g0.y, g0.z, float(sq[2])))
			m.set_shader_parameter("dent_off", (sq[1] as Vector3) - g0)
	if _stomp_dent.is_empty() and interact_mode == "navel" and nu > 0.04:
		for m in _all_mats:
			m.set_shader_parameter("dent", Vector4(0, 0, 0, 0.036))
			m.set_shader_parameter("dent_off", Vector3(navel_stir_off.x, navel_stir_off.y - 0.003 * nu, -0.028 * nu))


func flush_uniforms() -> void:
	var pair_pose := _pair_pose_active or _pair_pose_dirty
	if pair_pose:
		_pair_pose_dirty = false
		_update_frame()
	if _dent_dirty:
		_flush_dent(navel_insert_morph(navel_live,navel_depth_ratio)["u"])
	if pair_pose or _pair_dirty:
		_pair_dirty = false
		if not clone_sleeping:
			if _ring and pair_pose:
				_update_fx()
			_push_uniforms()
	if _sphere_dirty:
		_sync_xray_windows()
	if _dilate_dirty or _link_dirty:
		_link_dirty = false
		_update_vagina_cervix_link_now()
	if _dilate_dirty:
		_dilate_dirty = false
		var snap := _dilate_snapshot()
		if snap == _dilate_last_snap:
			uniform_flush_skips += 1
		else:
			_dilate_last_snap = snap
			_flush_dilate_uniforms_now()
			uniform_flushes += 1
			_sanitize_dirty = true
	if _canal_dirty:
		_canal_dirty = false
		_flush_canal_stretch_now()
	if _viscera_dirty:
		_viscera_dirty = false
		_push_viscera_from_uterus_now()
		_sanitize_dirty = true
	if _sanitize_dirty:
		_sanitize_dirty = false
		_sanitize_all_uterus_mats_now()
	if pair_pose and not clone_sleeping:
		_tick_gut_route()


func _dilate_snapshot() -> Array:
	return [
		_all_mats.size(), organ_meshes.size(), _dilate_o, _dilate_d, _dilate_p, _dilate_lat, _stir_off, _stir_p,
		_follow_o, _follow_ax, _follow_off, _follow_lat, _cervix_os, _cervix_ax, _cervix_p,
		_uter_str, _uter_str_pivot, _uter_str_from, _uter_str_to, _uter_str_len, _uter_ball, _uter_ball_axis,
		_dilate_shown.duplicate(), _dilate_s0, _dilate_s1, _fundus_open_ab, _fundus_cerv_ab, _fundus_axis_ab, _uter_ball_p,
		uterus_shell_wall(), vagina_shell_wall(), _canal_bow, _canal_bow_gap, _canal_reach_k, _spec_ctr,
	]


func _spec_ctr_uniform() -> Array:
	var arr: Array = []
	for i in 8:
		arr.append(_spec_ctr[i] if _spec_ctr.size() == 8 else Vector4(0, 0, 0.004, 0.008))
	return arr


func _flush_canal_bow(m: ShaderMaterial) -> void:
	var arr: Array = []
	for i in 8:
		var b := _canal_bow[i] if _canal_bow.size() == 8 else Vector3.ZERO
		var w := 0.0
		if i == 0:
			w = _canal_bow_gap
		elif i == 1:
			w = _canal_bow_top
		arr.append(Vector4(b.x, b.y, b.z, w))
	m.set_shader_parameter("canal_bow", arr)
	var rest := canal_rest()
	if not rest.is_empty() and _canal_bow.size() == 8:
		var o: Vector3 = rest["opening_ab"]
		m.set_shader_parameter("canal_bow_o", Vector4(o.x, o.y, o.z, float(rest["length"])))
		m.set_shader_parameter("canal_bow_ax", rest["axis_ab"])
	else:
		m.set_shader_parameter("canal_bow_o", Vector4.ZERO)


func _flush_dilate_uniforms_now() -> void:
	for m in _all_mats:
		if m == null:
			continue
		m.set_shader_parameter("dilate_o", _dilate_o)
		_flush_canal_bow(m)
		m.set_shader_parameter("canal_reach_k", _canal_reach_k)
		m.set_shader_parameter("spec_ctr", _spec_ctr_uniform())
		m.set_shader_parameter("dilate_d", _dilate_d)
		m.set_shader_parameter("dilate_p", _dilate_p)
		m.set_shader_parameter("dilate_lat", _dilate_lat)
		m.set_shader_parameter("stir_off", _stir_off)
		m.set_shader_parameter("stir_p", _stir_p)
		m.set_shader_parameter("follow_o", _follow_o)
		m.set_shader_parameter("follow_ax", _follow_ax)
		m.set_shader_parameter("follow_off", _follow_off)
		m.set_shader_parameter("follow_lat", _follow_lat)
		m.set_shader_parameter("cervix_os", _cervix_os)
		m.set_shader_parameter("cervix_ax", _cervix_ax)
		m.set_shader_parameter("cervix_p", _cervix_p)
		m.set_shader_parameter("uter_str", _uter_str)
		m.set_shader_parameter("uter_str_pivot", _uter_str_pivot)
		m.set_shader_parameter("uter_str_from", _uter_str_from)
		m.set_shader_parameter("uter_str_to", _uter_str_to)
		m.set_shader_parameter("uter_str_len", _uter_str_len)
		m.set_shader_parameter("uter_ball", _uter_ball)
		m.set_shader_parameter("uterus_ball_axis", _uter_ball_axis)
		m.set_shader_parameter("dilate_sh", _dilate_shown_vec4s())
		m.set_shader_parameter("dilate_s01", Vector2(_dilate_s0, _dilate_s1))
		# 宫体顶升走实例变换，阴道拉长走 canal_stretch；着色器 fundus_lift 一律清零，避免叠两次或只沿休息轴拉偏。
		m.set_shader_parameter("fundus_lift", 0.0)
		m.set_shader_parameter("fundus_open_ab", _fundus_open_ab)
		m.set_shader_parameter("fundus_cerv_ab", _fundus_cerv_ab)
		m.set_shader_parameter("fundus_axis_ab", _fundus_axis_ab)
		# 宫腔（内膜）不额外加壁厚，子宫外膜加上壁厚，其它网格关掉球撑开。
		var wall_p := _uter_ball_p
		# 无法在这里按网格区分时先写统一值；下面按网格再覆盖。
		m.set_shader_parameter("uter_ball_p", wall_p)
	for mi in organ_meshes:
		if mi == null or not is_instance_valid(mi):
			continue
		var mat := mi.material_override as ShaderMaterial
		if mat == null:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		var is_cavity := kind == "uterus_cavity" or bool(mi.get_meta("is_cavity", false))
		var is_ut := kind == "uterus" or is_cavity or bool(mi.get_meta("is_uterus", false))
		# 通道扩张 / 扩张器：外膜 = 内膜半径 + 壁厚。阴道是一张含内外表面的网格，按法线分类。
		var wall_u := 0.0
		var classify := 0.0
		if kind == "uterus" and not is_cavity:
			wall_u = uterus_shell_wall()
		elif kind == "vagina":
			wall_u = vagina_shell_wall()
			classify = 1.0
		mat.set_shader_parameter("canal_bow_k", 1.0 if kind == "vagina" else 0.0)
		mat.set_shader_parameter("shell_wall", wall_u)
		mat.set_shader_parameter("shell_classify", classify)
		# 宫体/宫腔/附件：整块刚体顶升。前倾宫底不在休息通道轴上时，旧的轴向/径向衰减会让可见子宫几乎不动。
		var rigid := 1.0 if (is_ut or kind == "tube" or kind == "ovary") else 0.0
		mat.set_shader_parameter("fundus_lift_rigid", rigid)
		if is_ut:
			mat.set_shader_parameter("uterus_live", 1.0)
			if _fundus_cerv_ab.length_squared() > 1e-12:
				mat.set_shader_parameter("uterus_live_c", _fundus_cerv_ab + _fundus_axis_ab * 0.03)
		if not is_ut or _uter_ball.w <= 1e-6:
			mat.set_shader_parameter("uter_ball", Vector4.ZERO)
			mat.set_shader_parameter("uter_ball_p", Vector4.ZERO)
			continue
		var p := _uter_ball_p
		if is_cavity:
			p.y = 0.0
		mat.set_shader_parameter("uter_ball", _uter_ball)
		mat.set_shader_parameter("uter_ball_p", p)
		mat.set_shader_parameter("uterus_ball_axis", _uter_ball_axis)
	# 宫体/宫腔/附件的顶升改走网格实例变换（着色器位移无法被「看起来不动」证伪）。
	# 阴道仍用着色器按深度拉长。这些宫体材质上的 fundus_lift 清零，避免和实例变换叠两次。
	for mi2 in organ_meshes:
		if mi2 == null or not is_instance_valid(mi2):
			continue
		var kind2 := str(mi2.get_meta("organ_kind", ""))
		if kind2 == "uterus" or kind2 == "uterus_cavity" or kind2 == "tube" or kind2 == "ovary" or bool(mi2.get_meta("is_uterus", false)):
			var mat2 := mi2.material_override as ShaderMaterial
			if mat2:
				mat2.set_shader_parameter("fundus_lift", 0.0)
				mat2.set_shader_parameter("fundus_lift_rigid", 0.0)
				mat2.set_shader_parameter("uter_str", 0.0)


func _is_uterus_rigid_kind(kind: String, mi: MeshInstance3D = null) -> bool:
	if kind == "uterus" or kind == "uterus_cavity" or kind == "tube" or kind == "ovary":
		return true
	return bool(mi.get_meta("is_uterus", false)) if mi else false


func _sanitize_organ_displacement_mat(mat: ShaderMaterial, vagina_only: bool = false, keep_ball: bool = false) -> void:
	# 宫体/附件（或阴道）去掉内脏挤开、腹壁跟随、搅动和拳交鼓包路径。
	# 0.4.36：宫体/宫腔保留球撑开（keep_ball），可见宫腔比钢球窄，否则球会穿出宫壁。
	if mat == null:
		return
	mat.set_shader_parameter("fist_bulge", Vector4.ZERO)
	mat.set_shader_parameter("fist_lean", Vector2.ZERO)
	mat.set_shader_parameter("belly_follow", Vector4.ZERO)
	mat.set_shader_parameter("belly_follow_lean", Vector2.ZERO)
	mat.set_shader_parameter("viscera_u", Vector4.ZERO)
	mat.set_shader_parameter("viscera_k", Vector3.ZERO)
	mat.set_shader_parameter("organ_contain", 0)
	if vagina_only:
		return
	mat.set_shader_parameter("stir_off", Vector3.ZERO)
	mat.set_shader_parameter("uter_str", 0.0)
	mat.set_shader_parameter("fundus_lift", 0.0)
	if not keep_ball:
		mat.set_shader_parameter("uter_ball", Vector4.ZERO)
		mat.set_shader_parameter("uter_ball_p", Vector4.ZERO)
	mat.set_shader_parameter("soft_ball", Vector4.ZERO)


func _sanitize_all_uterus_mats() -> void:
	_sanitize_dirty = true
	_ensure_flush_node()


func _sanitize_all_uterus_mats_now() -> void:
	for mi in organ_meshes:
		if mi == null or not is_instance_valid(mi):
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		if kind == "vagina":
			_sanitize_organ_displacement_mat(mat, true)
		elif _is_uterus_rigid_kind(kind, mi as MeshInstance3D):
			_sanitize_organ_displacement_mat(mat, false, kind == "uterus" or kind == "uterus_cavity")


func debug_uterus_shader_deform() -> Dictionary:
	flush_uniforms()
	# 宫体/宫腔/附件材质上，内脏/腹壁/搅动/着色器顶升拉直应全为 0。
	var out := {
		"n": 0, "ok": true, "max_fist": 0.0, "max_follow": 0.0, "max_viscera": 0.0,
		"max_stir": 0.0, "max_str": 0.0, "max_lift": 0.0, "max_ball": 0.0, "live": 0.0,
	}
	for mi in organ_meshes:
		if mi == null or not is_instance_valid(mi):
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		if not _is_uterus_rigid_kind(kind, mi as MeshInstance3D):
			continue
		var mat := (mi as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		out["n"] = int(out["n"]) + 1
		var fb = mat.get_shader_parameter("fist_bulge")
		if fb is Vector4:
			out["max_fist"] = maxf(float(out["max_fist"]), absf((fb as Vector4).z) + absf((fb as Vector4).w))
		var bf = mat.get_shader_parameter("belly_follow")
		if bf is Vector4:
			out["max_follow"] = maxf(float(out["max_follow"]), absf((bf as Vector4).z) + absf((bf as Vector4).w))
		var vu = mat.get_shader_parameter("viscera_u")
		var vk = mat.get_shader_parameter("viscera_k")
		if vu is Vector4:
			out["max_viscera"] = maxf(float(out["max_viscera"]), absf((vu as Vector4).w))
		if vk is Vector3:
			out["max_viscera"] = maxf(float(out["max_viscera"]), (vk as Vector3).x)
		var st = mat.get_shader_parameter("stir_off")
		if st is Vector3:
			out["max_stir"] = maxf(float(out["max_stir"]), (st as Vector3).length())
		out["max_str"] = maxf(float(out["max_str"]), absf(float(mat.get_shader_parameter("uter_str") or 0.0)))
		out["max_lift"] = maxf(float(out["max_lift"]), absf(float(mat.get_shader_parameter("fundus_lift") or 0.0)))
		var ub = mat.get_shader_parameter("uter_ball")
		# 0.4.36：宫体/宫腔保留被球撑开（球必须包在可见宫腔里），单独记；附件仍须为 0。
		if ub is Vector4:
			if kind == "uterus" or kind == "uterus_cavity":
				out["uterus_ball"] = maxf(float(out.get("uterus_ball", 0.0)), absf((ub as Vector4).w))
			else:
				out["max_ball"] = maxf(float(out["max_ball"]), absf((ub as Vector4).w))
		if kind == "tube" or kind == "ovary":
			out["adnexa_n"] = int(out.get("adnexa_n", 0)) + 1
			if not bool(mat.get_shader_parameter("rigid_follow")):
				out["adnexa_not_rigid"] = int(out.get("adnexa_not_rigid", 0)) + 1
			out["adnexa_stretch_k"] = maxf(float(out.get("adnexa_stretch_k", 0.0)), absf(float(mat.get_shader_parameter("canal_stretch_k"))))
		out["live"] = maxf(float(out["live"]), absf(float(mat.get_shader_parameter("uterus_live") or 0.0)))
	var mx := maxf(float(out["max_fist"]), maxf(float(out["max_follow"]), maxf(float(out["max_viscera"]),
			maxf(float(out["max_stir"]), maxf(float(out["max_str"]), maxf(float(out["max_lift"]), float(out["max_ball"])))))))
	out["ok"] = int(out["n"]) > 0 and mx < 1e-4
	return out


func debug_uterus_instance_deform() -> Dictionary:
	# 相对实例变换，宫体可见顶点（不计活体微颤）不应再被着色器挤扭。
	var sh: Dictionary = debug_uterus_shader_deform()
	sh["rigid_ok"] = bool(sh.get("ok", false))
	return sh


func debug_ball_cavity_enclosure(tip_world: Vector3, radius: float, opening_world: Vector3, axis_world: Vector3) -> Dictionary:
	# 用可见宫腔（含实例变换）量钢球是否还包在里面，以及球前表面到宫底内壁的间隙。
	var out := {
		"ok": false, "inside": false, "gap": 99.0, "wall": -1.0, "tip_along": 0.0,
		"radial": 0.0, "cavity_r": 0.0, "n": 0, "min_vert_dist": 99.0,
	}
	if axis_world.length_squared() < 1e-10:
		return out
	var ax := axis_world.normalized()
	var wall := cavity_fundus_along_world(opening_world, ax, true)
	out["wall"] = wall
	var tip_along := (tip_world - opening_world).dot(ax)
	out["tip_along"] = tip_along
	out["gap"] = wall - (tip_along + radius)
	var mid := opening_world + ax * tip_along
	var rad := (tip_world - mid) - ax * (tip_world - mid).dot(ax)
	out["radial"] = rad.length()
	var cav_r := 0.0
	var min_d := 99.0
	var n := 0
	var ns := 0
	var perp_acc := Vector3.ZERO
	var slice: Array = []
	for mi in viscera_meshes("uterus_cavity"):
		if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
			continue
		var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 160)
		var pts: PackedVector3Array = _posed_organ_world_step(mi as MeshInstance3D, true, step)
		for i in pts.size():
			var rel := pts[i] - opening_world
			var s := rel.dot(ax)
			if absf(s - tip_along) <= maxf(radius * 1.6, 0.012):
				var perp := rel - ax * s
				perp_acc += perp
				slice.append(perp)
				ns += 1
			min_d = minf(min_d, pts[i].distance_to(tip_world))
			n += 1
	# 0.4.36：宫腔比钢球窄，侧壁由球撑开（着色器 uterus_ball_offset），不再要求球面离所有顶点 ≥ 半径。
	# 径向：球心要在该截面宫腔中心线附近（≤ 截面平均半径）；轴向：不超过宫底接触深度。
	var center_off := 0.0
	if ns > 0:
		var cmean := perp_acc / float(ns)
		var racc := 0.0
		for pv in slice:
			racc += ((pv as Vector3) - cmean).length()
		cav_r = racc / float(ns)
		center_off = (rad - cmean).length()
	out["n"] = n
	out["cavity_r"] = cav_r
	out["center_off"] = center_off
	out["min_vert_dist"] = min_d
	var cap := cavity_ball_center_cap(opening_world, ax, radius, true)
	out["cap"] = cap
	if cap > 0.0:
		out["gap"] = cap - tip_along
	out["clearance"] = float(out["gap"])
	var along_ok: bool = cap < 0.0 or tip_along <= cap + 0.002
	var rad_ok: bool = ns < 4 or center_off <= maxf(cav_r, 0.004)
	out["inside"] = n > 8 and along_ok and rad_ok
	out["ok"] = bool(out["inside"])
	return out


func visible_fundus_inner_along(opening_world: Vector3, axis_world: Vector3, include_lift: bool = true) -> float:
	# 可见宫腔内壁沿杆轴的深度。include_lift=false 时去掉当前沿杆轴的顶升量。
	var wall := cavity_fundus_along_world(opening_world, axis_world, true)
	if wall < 0.04:
		return wall
	if not include_lift and _fundus_lift > 1e-5:
		wall -= _fundus_lift
	return wall


func cavity_ball_center_cap(opening_world: Vector3, axis_world: Vector3, radius: float, include_instance: bool = true) -> float:
	# 0.4.36：球心沿杆轴最深可到的位置 = 球前表面碰到「可见宫腔宫底」时的球心深度。
	# 可见宫腔是一道窄缝（半径 8–12 mm，比 24 mm 钢球还窄），侧壁/宫颈管由球撑开，不能当硬壁：
	# 0.4.34 的「任何宫腔顶点到球心 ≥ 半径」会被宫颈管顶点卡在宫颈外（约 47 mm，宫颈 51 mm），
	# 球根本进不了宫腔，触壁又被兜底成「宫颈 + 半径 + 8 mm」，于是球停在宫颈外就开始顶升。
	if axis_world.length_squared() < 1e-10 or radius <= 1e-6:
		return -1.0
	var ax := axis_world.normalized()
	var r := radius
	var r2 := r * r
	var sig: Array = [opening_world, ax, r, include_instance]
	var sets: Array = []
	for mi in viscera_meshes("uterus_cavity"):
		if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
			continue
		var step := maxi(1, _organ_vcount(mi as MeshInstance3D) / 400)
		sets.append(_posed_organ_world_step(mi as MeshInstance3D, include_instance, step))
		sig.append(_skin_last_sig)
	if sig == _cap_memo_key:
		return _cap_memo_val
	# 可见宫腔沿杆轴是一条半径 7–9 mm 的细管，顶端在宫底处向两侧宫角张开；轴线上没有顶点，
	# 球-面最近点只会落在侧壁上。所以宫底取「离轴 2.5r 以内宫腔最深的顶点深度」，
	# 球前表面顶到这里时球心深度 = 宫底 - r。
	var max_s := -1.0e9
	var apex_s := -1.0e9
	var core2 := r2 * 6.25
	var n := 0
	for pts_v in sets:
		var pts: PackedVector3Array = pts_v
		for i in pts.size():
			var rel: Vector3 = pts[i] - opening_world
			var s := rel.dot(ax)
			max_s = maxf(max_s, s)
			n += 1
			if s <= apex_s:
				continue
			if maxf(rel.length_squared() - s * s, 0.0) < core2:
				apex_s = s
	var res := -1.0
	if n >= 8 and max_s >= 0.04:
		res = (apex_s if apex_s > -1.0e8 else max_s) - r
	_cap_memo_key = sig
	_cap_memo_val = res
	return res


var _cap_memo_key: Array = []
var _cap_memo_val := -1.0


# ------------------------------------------------------------------ 0.4.12 子宫脱垂
const UniformFlushNode := preload("res://scripts/organs/uniform_flush.gd")
const ProlapseControllerScript := preload("res://scripts/body/prolapse/prolapse_controller.gd")
var _prolapse: Node = null
var _prol_u: Dictionary = {}


## 子宫脱垂控制器（第一次用到时创建）。见 docs/uterine_prolapse.md。
func prolapse() -> Node:
	if _prolapse == null or not is_instance_valid(_prolapse):
		_prolapse = ProlapseControllerScript.new()
		_prolapse.name = "Prolapse"
		add_child(_prolapse)
		_prolapse.call("setup", self)
	return _prolapse


func has_prolapse() -> bool:
	return _prolapse != null and is_instance_valid(_prolapse) and bool(_prolapse.call("is_active"))


## 阴道着色器的脱垂参数（只写给阴道网格；其它网格保持关闭）。
func set_prolapse_deform(open_ab: Vector3, axis_ab: Vector3, canal_len: float, descent: float, tip_sigma: float, uterus_len: float, wall: float, prof: PackedFloat32Array) -> void:
	var r0 := Vector4.ZERO
	var r1 := Vector4.ZERO
	for i in mini(prof.size(), 8):
		if i < 4:
			r0[i] = prof[i]
		else:
			r1[i - 4] = prof[i]
	_prol_u = {
		"prol_o": Vector4(open_ab.x, open_ab.y, open_ab.z, 1.0),
		"prol_a": Vector4(axis_ab.x, axis_ab.y, axis_ab.z, canal_len),
		"prol_p": Vector4(descent, tip_sigma, uterus_len, wall),
		"prol_r0": r0,
		"prol_r1": r1,
	}
	_push_prolapse_uniforms()


func clear_prolapse_deform() -> void:
	_prol_u = {}
	_push_prolapse_uniforms()


func prolapse_uniforms() -> Dictionary:
	return _prol_u


var _prol_others_clear := false


func _push_prolapse_uniforms() -> void:
	# 每帧只写阴道网格；其它网格只在第一次（或清除时）写一次「关」。
	for mi in organ_meshes:
		if mi == null or not is_instance_valid(mi):
			continue
		var mat := mi.material_override as ShaderMaterial
		if mat == null:
			continue
		var is_vag := str(mi.get_meta("organ_kind", "")) == "vagina"
		if is_vag and not _prol_u.is_empty():
			for k in _prol_u.keys():
				mat.set_shader_parameter(k, _prol_u[k])
		elif is_vag or not _prol_others_clear:
			mat.set_shader_parameter("prol_o", Vector4.ZERO)
	_prol_others_clear = true


## CPU 版阴道脱垂位移（与着色器 prolapse_offset4 同一公式），给自检测内翻 / 撑开。
func prolapse_offset_ab(p: Vector3) -> Vector4:
	if _prol_u.is_empty():
		return Vector4.ZERO
	var o4: Vector4 = _prol_u["prol_o"]
	var a4: Vector4 = _prol_u["prol_a"]
	var p4: Vector4 = _prol_u["prol_p"]
	var d := p4.x
	if d <= 1e-5:
		return Vector4.ZERO
	var ramp := clampf(d / 0.01, 0.0, 1.0)
	var o := Vector3(o4.x, o4.y, o4.z)
	var ax := Vector3(a4.x, a4.y, a4.z).normalized()
	var L := a4.w
	var tip := p4.y
	var w := p4.w
	var v := p - o
	var s := v.dot(ax)
	if s < -0.012 or s > L + 0.03:
		return Vector4.ZERO
	var radial := v - ax * s
	var r := radial.length()
	if r > 0.085:
		return Vector4.ZERO
	var rdir := radial / r if r > 1e-6 else ax.cross(Vector3.RIGHT if absf(ax.x) < 0.9 else Vector3.UP).normalized()
	# t68u：与着色器一样只做径向撑开，不再内翻折叠。
	# 0.4.41：内径 = 脱出物截面 + 壁厚（与着色器同）。
	var pc: Node = _prolapse
	var mr := float(pc.call("mass_radius_at", s - tip)) if pc else 0.0
	if mr <= 1e-5:
		return Vector4.ZERO
	var tgt := mr + w
	if tgt <= r:
		return Vector4.ZERO
	var near := 1.0 - smoothstep(tgt, tgt + 0.028, r)
	near = near * near * (3.0 - 2.0 * near)
	var dv2 := rdir * (tgt - r) * near * ramp
	return Vector4(dv2.x, dv2.y, dv2.z, 0.0)


## 阴道开口 / 宫颈 / 轴（朝宫颈），同时给腹部局部和世界坐标。
## 外口优先用 mouth_loop 中心，宫颈端对齐 UterusCavity 的 os_center，与内腔拉链和阴道拉伸兼容。
## GB-28b：阴道网格自身的静止通道（不含床上骨盆修正，canal_rest() 在床上球杆激活时会改成对齐阴唇口的通道）。
func canal_rest_mesh() -> Dictionary:
	if _canal_rest.is_empty():
		_canal_rest = _fit_vagina_canal_rest()
	return _canal_rest


func canal_rest() -> Dictionary:
	if _canal_rest.is_empty():
		_canal_rest = _fit_vagina_canal_rest()
	if _rod_pelvis_fix and not _canal_rest.is_empty():
		var fx := _canal_rest_pelvis_fixed()
		if not fx.is_empty():
			return fx
	return _canal_rest


## GB-28：检查床（截石位）上骨盆相对脊柱骨架（腹部刚体坐标系）有位移，休息外口 = frame * 静止外口会落在阴唇开口后方约 2–3 cm。
## 球杆工具在床上激活时打开本开关：canal_rest() 的外口改用蒙皮后的外口环（阴唇张开处）。
## 宫颈端（os）不动，轴 = 外口 → os。只在球杆工具激活且在检查床上时生效；其它工具 / 非床场景 / 肛门金属球 / 脱垂 / 拉肠都不走这条。
var _rod_pelvis_fix := false
var _pelvis_fix_cache: Dictionary = {}
var _pelvis_fix_stamp := -1
var _mouth_vidx := PackedInt32Array()
var _mouth_pts := PackedVector3Array()
var _mouth_vidx_mesh := 0


func set_rod_pelvis_fix(on: bool) -> void:
	if _rod_pelvis_fix == on:
		return
	_rod_pelvis_fix = on
	_pelvis_fix_stamp = -1
	_pelvis_fix_cache = {}


func rod_pelvis_fix_active() -> bool:
	return _rod_pelvis_fix


## 蒙皮后的外口（世界）：与 _introitus_rest 同一组外口环点（偏前一半），取对应顶点的当前蒙皮位置。失败返回 Vector3.INF。
func introitus_posed_world() -> Vector3:
	if vulva == null or _skel == null or not ("flaps_mi" in vulva) or vulva.flaps_mi == null:
		return Vector3.INF
	var mi: MeshInstance3D = vulva.flaps_mi
	if mi.mesh == null or not meta.has("vagina") or not (meta["vagina"] is Dictionary):
		return Vector3.INF
	var src := _skin_source(mi)
	var P: PackedVector3Array = src["P"]
	var mid := mi.mesh.get_instance_id()
	if _mouth_vidx.is_empty() or _mouth_vidx_mesh != mid:
		_mouth_vidx = PackedInt32Array()
		_mouth_pts = PackedVector3Array()
		_mouth_vidx_mesh = mid
		var mouth := PackedVector3Array()
		for q in ((meta["vagina"] as Dictionary).get("mouth_loop", []) as Array):
			if q is Array and q.size() >= 3:
				mouth.append(Vector3(float(q[0]), float(q[1]), float(q[2])))
		if mouth.size() < 3:
			return Vector3.INF
		var zs: Array = []
		for p in mouth:
			zs.append(p.z)
		zs.sort()
		var med := float(zs[zs.size() / 2])
		for p2 in mouth:
			if p2.z < med - 1e-6:
				continue
			var bi := -1
			var bd := 1.44e-4  # 12 mm
			for i in P.size():
				var d := P[i].distance_squared_to(p2)
				if d < bd:
					bd = d
					bi = i
			if bi >= 0:
				_mouth_vidx.append(bi)
				_mouth_pts.append(p2)
	if _mouth_vidx.is_empty():
		return Vector3.INF
	var pw := _posed_organ_world(mi, false)
	var acc := Vector3.ZERO
	# 外口环点与最近蒙皮顶点有几毫米的绑定偏差：取该顶点的「蒙皮位移」（蒙皮位置 − 刚体框架位置）加到外口环点的框架位置上。
	for k in _mouth_vidx.size():
		var i2 := _mouth_vidx[k]
		if i2 >= pw.size():
			return Vector3.INF
		var rigid_v: Vector3 = _frame * (P[i2] - _navel_rest)
		acc += _frame * (_mouth_pts[k] - _navel_rest) + (pw[i2] - rigid_v)
	return acc / float(_mouth_vidx.size())


func _canal_rest_pelvis_fixed() -> Dictionary:
	var stamp := Engine.get_process_frames()
	if stamp == _pelvis_fix_stamp:
		return _pelvis_fix_cache
	_pelvis_fix_stamp = stamp
	_pelvis_fix_cache = {}
	var w := introitus_posed_world()
	if not w.is_finite():
		return _pelvis_fix_cache
	# 外口移到阴唇开口，宫颈端（宫体 os）不动：杆从阴唇口进、仍打到真正的宫颈 / 子宫，轴 = 外口 → os；
	# 阴道管由原有的跟随场 / 顶端接宫颈（canal_link）贴到杆上。
	var cervix_ab: Vector3 = _canal_rest["cervix_ab"]
	var opening_ab: Vector3 = _frame.affine_inverse() * w
	var axis := cervix_ab - opening_ab
	var length := axis.length()
	if not axis.is_finite() or length < 0.03 or opening_ab.distance_to(_canal_rest["opening_ab"] as Vector3) > 0.08:
		return _pelvis_fix_cache
	axis /= length
	var up := Vector3.RIGHT.cross(axis)
	if up.length_squared() < 1e-6:
		up = Vector3(0, 0, 1) - axis * axis.z
	var d := _canal_rest.duplicate()
	d["opening_ab"] = opening_ab
	d["cervix_ab"] = cervix_ab
	d["axis_ab"] = axis
	d["up_ab"] = up.normalized()
	d["length"] = length
	_pelvis_fix_cache = d
	return d


func canal_inward_axis_ab() -> Vector3:
	var d := canal_rest()
	var ax: Vector3 = d.get("axis_ab", Vector3(0, 1, 0)) if not d.is_empty() else Vector3(0, 1, 0)
	if ax.length_squared() < 1e-10:
		return Vector3(0, 1, 0)
	return ax.normalized()


func canal_inward_axis_world() -> Vector3:
	_update_frame()
	var w: Vector3 = _frame.basis * canal_inward_axis_ab()
	if w.length_squared() < 1e-10:
		return Vector3(0, 1, 0)
	return w.normalized()


func invalidate_posed_canal() -> void:
	_canal_posed_stamp = -1
	_canal_posed = {}


func vagina_canal() -> Dictionary:
	_update_frame()
	var posed := _fit_vagina_canal_posed()
	if _canal_rest.is_empty():
		_canal_rest = _fit_vagina_canal_rest()
	# 0.4.24：蒙皮通道若与休息轴反向（悬挂顶回后常见），改用休息通道，避免插入/顶升朝外口走。
	if not posed.is_empty() and not _canal_rest.is_empty():
		var pax: Vector3 = posed.get("axis_ab", Vector3.ZERO)
		var rax: Vector3 = _canal_rest.get("axis_ab", Vector3.ZERO)
		if pax.length_squared() > 1e-8 and rax.length_squared() > 1e-8 and pax.dot(rax) < 0.0:
			posed = {}
	if not posed.is_empty():
		return posed
	if _canal_rest.is_empty():
		return {}
	var out: Dictionary = _canal_rest.duplicate()
	out["opening_world"] = _frame * out["opening_ab"]
	out["cervix_world"] = _frame * out["cervix_ab"]
	return out


func _fit_vagina_canal_rest() -> Dictionary:
	var out := {}
	if meta.is_empty() or not meta.has("vagina"):
		return out
	var vg = meta["vagina"]
	if not (vg is Dictionary):
		return out
	var op: Array = vg.get("opening", [])
	var cx: Array = vg.get("cervix", [])
	if op.size() < 3 or cx.size() < 3:
		return out
	var opening := _introitus_rest()
	var cervix := Vector3(float(cx[0]), float(cx[1]), float(cx[2]))
	# 宫颈端：优先接到子宫内腔口（os_center），保证通道止于宫颈。
	if meta.has("uterus_cavity") and meta["uterus_cavity"] is Dictionary:
		var os = meta["uterus_cavity"].get("os_center", [])
		if os is Array and os.size() >= 3:
			cervix = Vector3(float(os[0]), float(os[1]), float(os[2]))
	var opening_ab := opening - _navel_rest
	var cervix_ab := cervix - _navel_rest
	var axis := cervix_ab - opening_ab
	var length := axis.length()
	if length < 1e-4:
		return out
	axis /= length
	# 开合方向：矢状面内、朝向腹部前方（耻骨侧叶片，库斯科上瓣）。
	var up := Vector3.RIGHT.cross(axis)
	if up.length_squared() < 1e-6:
		up = Vector3(0, 0, 1) - axis * axis.z
	up = up.normalized()
	out["opening_ab"] = opening_ab
	out["cervix_ab"] = cervix_ab
	out["axis_ab"] = axis
	out["up_ab"] = up
	out["length"] = length
	out["opening_rest"] = opening
	out["cervix_rest"] = cervix
	return out


func _posed_organ_world(mi: MeshInstance3D, include_instance := true) -> PackedVector3Array:
	return _posed_organ_world_step(mi, include_instance, 1)


## 0.4.35：蒙皮结果缓存。网格顶点/骨骼/权重只取一次；同一骨骼姿态（含 _frame）下同一网格同一采样步长只蒙皮一次，
## 宫体刚体顶升（实例变换）在缓存之上用原生 Transform3D * PackedVector3Array 补上。
## step > 1 时只蒙皮 range(0, n, step) 这些顶点（顺序不变），与调用方原来的步进采样逐点一致。
var _skin_src: Dictionary = {}     # mesh instance id -> {P, bones, wts, ok, skin_id, skel_id, bind_bone}
var _skin_cache: Dictionary = {}   # "mesh_id:step" -> {xfs, frame, navel, base, ver}
var _skin_ver_seq := 0
var _skin_last_sig: Array = []     # 最近一次 _posed_organ_world_step 的 [ver, extra]（给碰撞结果缓存做键）


func _skin_source(mi: MeshInstance3D) -> Dictionary:
	var mesh := mi.mesh
	var id := mesh.get_instance_id()
	var skin: Skin = mi.skin
	var skin_id := skin.get_instance_id() if skin else 0
	var skel_id := _skel.get_instance_id() if _skel else 0
	var src: Dictionary = _skin_src.get(id, {})
	if not src.is_empty() and int(src["skin_id"]) == skin_id and int(src["skel_id"]) == skel_id:
		return src
	var arr: Array = mesh.surface_get_arrays(0)
	var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones = arr[Mesh.ARRAY_BONES]
	var wts = arr[Mesh.ARRAY_WEIGHTS]
	var ok: bool = not (_skel == null or skin == null or bones == null or wts == null or bones.size() < P.size() * 4)
	var bind_bone := PackedInt32Array()
	if ok:
		bind_bone.resize(skin.get_bind_count())
		for bi in skin.get_bind_count():
			var bone_i := _skel.find_bone(str(skin.get_bind_name(bi)))
			if bone_i < 0:
				bone_i = skin.get_bind_bone(bi)
			bind_bone[bi] = bone_i
	src = {"P": P, "bones": bones, "wts": wts, "ok": ok, "skin_id": skin_id, "skel_id": skel_id, "bind_bone": bind_bone}
	_skin_src[id] = src
	return src


func _organ_vcount(mi: MeshInstance3D) -> int:
	if mi == null or mi.mesh == null:
		return 0
	return (_skin_source(mi)["P"] as PackedVector3Array).size()


func _posed_organ_world_step(mi: MeshInstance3D, include_instance := true, step := 1) -> PackedVector3Array:
	var empty := PackedVector3Array()
	_skin_last_sig = []
	if mi == null or mi.mesh == null:
		return empty
	step = maxi(1, step)
	var src := _skin_source(mi)
	var P: PackedVector3Array = src["P"]
	if not bool(src["ok"]):
		var xf: Transform3D = mi.global_transform
		var sub := P
		if step > 1:
			sub = PackedVector3Array()
			for i in range(0, P.size(), step):
				sub.append(P[i])
		_skin_last_sig = [-1, xf]
		return xf * sub
	var skin: Skin = mi.skin
	var bind_bone: PackedInt32Array = src["bind_bone"]
	var xfs: Array = []
	xfs.resize(bind_bone.size())
	var skel_xf := _skel.global_transform
	var nb := _skel.get_bone_count()
	for bi in bind_bone.size():
		var bone_i := bind_bone[bi]
		if bone_i >= 0 and bone_i < nb:
			xfs[bi] = skel_xf * _skel.get_bone_global_pose(bone_i) * skin.get_bind_pose(bi)
		else:
			xfs[bi] = skel_xf
	var key := "%d:%d" % [mi.mesh.get_instance_id(), step]
	var ent: Dictionary = _skin_cache.get(key, {})
	var base: PackedVector3Array
	if not ent.is_empty() and ent["xfs"] == xfs and ent["frame"] == _frame and ent["navel"] == _navel_rest:
		base = ent["base"]
	else:
		var bones = src["bones"]
		var wts = src["wts"]
		base = PackedVector3Array()
		base.resize((P.size() + step - 1) / step)
		var o := 0
		for i in range(0, P.size(), step):
			var acc := Vector3.ZERO
			var wsum := 0.0
			for k in 4:
				var w: float = wts[i * 4 + k]
				if w <= 1e-8:
					continue
				var bind_i: int = bones[i * 4 + k]
				if bind_i >= 0 and bind_i < xfs.size():
					acc += w * ((xfs[bind_i] as Transform3D) * P[i])
					wsum += w
			if wsum > 1e-8:
				base[o] = acc / wsum
			else:
				base[o] = _frame * (P[i] - _navel_rest)
			o += 1
		_skin_ver_seq += 1
		ent = {"xfs": xfs, "frame": _frame, "navel": _navel_rest, "base": base, "ver": _skin_ver_seq}
		_skin_cache[key] = ent
	# 蒙皮在骨骼世界里计算；宫体可见顶升写在 MeshInstance 局部变换上，这里补上。
	if include_instance and mi.get_parent() == _skel:
		var extra := mi.global_transform * skel_xf.affine_inverse()
		if extra.origin.length_squared() > 1e-16 or not extra.basis.is_equal_approx(Basis.IDENTITY):
			_skin_last_sig = [int(ent["ver"]), extra]
			return extra * base
	_skin_last_sig = [int(ent["ver"]), Transform3D.IDENTITY]
	return base.duplicate()


func posed_mesh_world(mi: MeshInstance3D) -> PackedVector3Array:
	return _posed_organ_world(mi)


## 各表面蒙皮后的世界坐标顶点 + 索引（断面求交用）。
func posed_surfaces_world(mi: MeshInstance3D) -> Array:
	var out: Array = []
	if mi == null or mi.mesh == null:
		return out
	# 多表面共用同一套骨骼姿态。先按表面 0 的逻辑算绑定矩阵，再对每个表面蒙皮。
	for si in mi.mesh.get_surface_count():
		var arr: Array = mi.mesh.surface_get_arrays(si)
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
			continue
		var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var world := PackedVector3Array()
		world.resize(P.size())
		var bones = arr[Mesh.ARRAY_BONES]
		var wts = arr[Mesh.ARRAY_WEIGHTS]
		var skin: Skin = mi.skin
		if _skel == null or skin == null or bones == null or wts == null or bones.size() < P.size() * 4:
			var xf: Transform3D = mi.global_transform
			for i in P.size():
				world[i] = xf * P[i]
		else:
			var xfs: Array = []
			xfs.resize(skin.get_bind_count())
			var skel_xf := _skel.global_transform
			for bi in skin.get_bind_count():
				var bone_i := _skel.find_bone(str(skin.get_bind_name(bi)))
				if bone_i < 0:
					bone_i = skin.get_bind_bone(bi)
				if bone_i >= 0 and bone_i < _skel.get_bone_count():
					xfs[bi] = skel_xf * _skel.get_bone_global_pose(bone_i) * skin.get_bind_pose(bi)
				else:
					xfs[bi] = skel_xf
			for i2 in P.size():
				var acc := Vector3.ZERO
				var wsum := 0.0
				for k in 4:
					var w: float = wts[i2 * 4 + k]
					if w <= 1e-8:
						continue
					var bind_i: int = bones[i2 * 4 + k]
					if bind_i >= 0 and bind_i < xfs.size():
						acc += w * ((xfs[bind_i] as Transform3D) * P[i2])
						wsum += w
				if wsum > 1e-8:
					world[i2] = acc / wsum
				else:
					world[i2] = mi.global_transform * P[i2]
		if idx.is_empty():
			idx.resize(P.size())
			for j in P.size():
				idx[j] = j
		out.append({"verts": world, "idx": idx})
	return out


## 与器官着色器同一套腹部变形（世界空间位移），给断面求交用。
var _scope_line_cur := PackedVector4Array()   # t170u：当前插入管折线（ab），CPU 复刻 scope_os_w 用
var _scope_vag_on := false                     # t170u：阴道内窥镜开着（同阴道材质 scope_wall 标志）


## t170u：同着色器 scope_os_w（宫颈口 10 → 20 mm 淡出）。
func scope_os_w_at(l: Vector3) -> float:
	if _cervix_os.w <= 1e-6:
		return 0.0
	return 1.0 - smoothstep(0.008, 0.016, l.distance_to(Vector3(_cervix_os.x, _cervix_os.y, _cervix_os.z)))


## t170u：同着色器 scope_line_offset_w（ab）。
func scope_line_offset_ab(p: Vector3, wall: float) -> Vector3:
	var line := _scope_line_cur
	var best := 1e9
	var dir := Vector3.ZERO
	var need := 0.0
	for i in range(line.size() - 1):
		var a: Vector4 = line[i]
		var b: Vector4 = line[i + 1]
		if a.w <= 0.0 or b.w <= 0.0:
			continue
		var pa := Vector3(a.x, a.y, a.z)
		var ab := Vector3(b.x, b.y, b.z) - pa
		var t := clampf((p - pa).dot(ab) / maxf(ab.dot(ab), 1e-10), 0.0, 1.0)
		var d := p - (pa + ab * t)
		var dl := d.length()
		if dl < best:
			best = dl
			dir = d
			need = lerpf(a.w, b.w, t)
	if need <= 0.0 or best < 1e-6:
		return Vector3.ZERO
	need += wall
	if best >= need + 0.003:
		return Vector3.ZERO
	var w := 0.003
	var push := 0.0
	if best <= need - w:
		push = need - best
	else:
		var tt := need + w - best
		push = tt * tt / (4.0 * w)
	return dir / best * push


func deform_offset_world(p_world: Vector3, kind: String) -> Vector3:
	if _frame == Transform3D.IDENTITY:
		_update_frame()
	var l: Vector3 = _frame.affine_inverse() * p_world
	var off := Vector3.ZERO
	if kind == "skin" or kind == "flaps" or kind == "rod" or kind == "prolapse_uterus" or kind == "sleeve":
		return Vector3.ZERO
	# 与 organ.gdshader 顺序接近：搅动 → 扩张 → 宫体胶囊 → 宫底顶起 → 脱垂撑开。
	var os_w := scope_os_w_at(l) if (kind == "vagina" and _scope_vag_on) else 0.0   # t170u：同着色器
	if kind == "vagina":
		off += canal_bow_offset_at(l) * (1.0 - os_w)
	off += canal_stir_offset_at(l + off)
	if kind == "vagina":
		off += canal_link_offset_ab(l)  # 0.4.40：与着色器同序，先平移到宫颈再撑开
	if has_method("speculum_offset_ab"):
		off += speculum_offset_ab(l + off)
	off += cervix_canal_offset_at(l + off)
	var wall := 0.0
	if kind == "uterus":
		wall = uterus_shell_wall()
	elif kind == "vagina":
		wall = vagina_shell_wall()
	# t170u：扩张在宫颈口附近按 scope_os_w 淡出，改由插入管折线推开（同着色器）
	off += dilate_offset_at(l + off, wall) * (1.0 - os_w)
	if os_w > 0.0 and _scope_line_cur.size() >= 2 and _scope_line_cur[0].w > 0.0:
		var lo1 := scope_line_offset_ab(l + off, 0.0)
		lo1 += scope_line_offset_ab(l + off + lo1, 0.0)
		off += lo1 * os_w
	if kind == "uterus" or kind == "uterus_cavity":
		off += uterus_ball_offset_at(l + off)
	off += fundus_lift_offset_at(l + off)
	if kind == "vagina":
		var po := prolapse_offset_ab(l + off)
		off += Vector3(po.x, po.y, po.z)
		off += canal_reach_offset_at(l, l + off)
		off += rod_clearance_offset_at(l + off, wall) * (1.0 - os_w)
	return _frame.basis * off


func debug_canal_posed_builds() -> int:
	return _canal_posed_builds


func debug_lag_probe(iters: int = 80) -> Dictionary:
	# 对照 0.4.19 空闲路径（休息通道）和 0.4.20 起每帧 vagina_canal 蒙皮拟合的耗时。
	var out := {"iters": iters, "rest_us": 0, "posed_us": 0, "step_us": 0, "verts": 0}
	if iters < 1:
		return out
	if _canal_rest.is_empty():
		_canal_rest = _fit_vagina_canal_rest()
	var nverts := 0
	for mi in viscera_meshes("vagina"):
		if mi is MeshInstance3D and (mi as MeshInstance3D).mesh:
			var a = (mi as MeshInstance3D).mesh.surface_get_arrays(0)
			if a and a[Mesh.ARRAY_VERTEX] != null:
				nverts += (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	out["verts"] = nverts
	var t0 := Time.get_ticks_usec()
	for _i in iters:
		_cervix_os = Vector4(1.0, 0.0, 0.0, 0.0)
		sync_cervix_canal()
	out["rest_us"] = int(round(float(Time.get_ticks_usec() - t0) / float(iters)))
	t0 = Time.get_ticks_usec()
	for _j in iters:
		_canal_posed_stamp = -1
		_canal_posed = {}
		vagina_canal()
	out["posed_us"] = int(round(float(Time.get_ticks_usec() - t0) / float(iters)))
	t0 = Time.get_ticks_usec()
	for _k in iters:
		step(1.0 / 60.0)
	out["step_us"] = int(round(float(Time.get_ticks_usec() - t0) / float(iters)))
	return out




func _fit_vagina_canal_posed() -> Dictionary:
	var stamp := Engine.get_process_frames()
	if stamp == _canal_posed_stamp and not _canal_posed.is_empty():
		return _canal_posed
	_canal_posed_stamp = stamp
	_canal_posed_builds += 1
	var meshes: Array = viscera_meshes("vagina")
	var pts := PackedVector3Array()
	for mi in meshes:
		var world: PackedVector3Array = _posed_organ_world(mi as MeshInstance3D)
		for p in world:
			pts.append(p)
	if pts.size() < 24:
		_canal_posed = {}
		return _canal_posed
	if _canal_rest.is_empty():
		_canal_rest = _fit_vagina_canal_rest()
	# 用休息轴向把顶点分箱，质心即当前蒙皮后的通道中线（与画面上的粉管一致）。
	var open_h: Vector3 = _frame * (_introitus_rest() - _navel_rest)
	var cerv_h: Vector3 = open_h + Vector3(0, 0.06, -0.02)
	if not _canal_rest.is_empty():
		open_h = _frame * (_canal_rest["opening_ab"] as Vector3)
		cerv_h = _frame * (_canal_rest["cervix_ab"] as Vector3)
	var axis := cerv_h - open_h
	if axis.length_squared() < 1e-8:
		_canal_posed = {}
		return _canal_posed
	var length := axis.length()
	axis /= length
	var bins := 10
	var acc: Array = []
	var cnt: Array = []
	acc.resize(bins)
	cnt.resize(bins)
	for b in bins:
		acc[b] = Vector3.ZERO
		cnt[b] = 0
	for p2 in pts:
		var t := clampf((p2 - open_h).dot(axis) / length, 0.0, 0.9999)
		var b2 := int(floor(t * float(bins)))
		acc[b2] += p2
		cnt[b2] += 1
	var line := PackedVector3Array()
	for b3 in bins:
		if int(cnt[b3]) >= 6:
			line.append((acc[b3] as Vector3) / float(cnt[b3]))
	if line.size() < 3:
		_canal_posed = {}
		return _canal_posed
	var opening_w: Vector3 = line[0]
	var cervix_w: Vector3 = line[line.size() - 1]
	var axis_w := cervix_w - opening_w
	var len_w := axis_w.length()
	if len_w < 0.02:
		_canal_posed = {}
		return _canal_posed
	axis_w /= len_w
	# 宫颈端仍钉在 UterusCavity os（与宫腔拉链 / 柔体宫颈一致）；只有外口和中段跟蒙皮走。
	if not _canal_rest.is_empty():
		var os_w: Vector3 = _frame * (_canal_rest["cervix_ab"] as Vector3)
		if os_w.distance_to(cervix_w) < 0.008:
			cervix_w = os_w
			if line.size() > 0:
				line[line.size() - 1] = os_w
	var opening_ab: Vector3 = _frame.affine_inverse() * opening_w
	var cervix_ab: Vector3 = _frame.affine_inverse() * cervix_w
	var axis_ab := (cervix_ab - opening_ab).normalized()
	var up_ab := Vector3.RIGHT.cross(axis_ab)
	if up_ab.length_squared() < 1e-6:
		up_ab = Vector3(0, 0, 1) - axis_ab * axis_ab.z
	up_ab = up_ab.normalized()
	_canal_posed = {
		"opening_ab": opening_ab,
		"cervix_ab": cervix_ab,
		"axis_ab": axis_ab,
		"up_ab": up_ab,
		"length": len_w,
		"opening_world": opening_w,
		"cervix_world": cervix_w,
		"centerline": line,
	}
	return _canal_posed


func vagina_centerline_world() -> PackedVector3Array:
	var c := vagina_canal()
	if c.has("centerline") and c["centerline"] is PackedVector3Array:
		return c["centerline"]
	var line2 := PackedVector3Array()
	if c.has("opening_world") and c.has("cervix_world"):
		line2.append(c["opening_world"])
		line2.append(c["cervix_world"])
	return line2


## 可见阴道外口（绑定空间）：不要用外阴皮肤最低点（四联/会阴端，靠近肛门、偏「低」）。
## 优先用阴道通道外口圈（mouth_loop）偏前的一半中心，保证在肛门前方、对准真正的阴道口。
func introitus_rest() -> Vector3:
	return _introitus_rest()


func _introitus_rest() -> Vector3:
	var fallback := Vector3.ZERO
	if meta.has("vagina") and meta["vagina"] is Dictionary:
		var op = (meta["vagina"] as Dictionary).get("opening", [])
		if op is Array and op.size() >= 3:
			fallback = Vector3(float(op[0]), float(op[1]), float(op[2]))
	var mouth: PackedVector3Array = PackedVector3Array()
	if meta.has("vagina") and meta["vagina"] is Dictionary:
		var ml = (meta["vagina"] as Dictionary).get("mouth_loop", [])
		if ml is Array:
			for q in ml:
				if q is Array and q.size() >= 3:
					mouth.append(Vector3(float(q[0]), float(q[1]), float(q[2])))
				elif q is Vector3:
					mouth.append(q)
	if mouth.size() >= 3:
		var zs: Array = []
		for p in mouth:
			zs.append(p.z)
		zs.sort()
		var med := float(zs[zs.size() / 2])
		var acc := Vector3.ZERO
		var n := 0
		for p2 in mouth:
			if p2.z >= med - 1e-6:
				acc += p2
				n += 1
		var c: Vector3 = acc / float(maxi(n, 1)) if n > 0 else _mean3(mouth)
		# 必须明显在肛门前方（+Z）。
		if c.z > ANUS_REST.z + 0.020:
			return c
		if _mean3(mouth).z > ANUS_REST.z + 0.020:
			return _mean3(mouth)
	if fallback.z > ANUS_REST.z + 0.020:
		# 再把最低点往前推到外口圈最前端附近。
		if mouth.size() >= 1:
			var ant := mouth[0]
			for p3 in mouth:
				if p3.z > ant.z:
					ant = p3
			return fallback.lerp(ant, 0.85)
		return fallback
	if vulva != null and vulva.opening.length_squared() > 1e-8 and vulva.opening.z > ANUS_REST.z + 0.025:
		return vulva.opening
	return fallback if fallback.length_squared() > 1e-8 else ANUS_REST + Vector3(0, -0.01, 0.06)


func _mean3(pts: PackedVector3Array) -> Vector3:
	var a := Vector3.ZERO
	for p in pts:
		a += p
	return a / float(maxi(pts.size(), 1))


# 肛环与直肠下端蒙在髋骨上，卧姿时不能使用腹部的脊柱变换。
func _anal_pose() -> Transform3D:
	var hip := _skel.find_bone("C_Hip_a") if _skel else -1
	if hip < 0:
		return Transform3D(_frame.basis, _frame * (-_navel_rest))
	return _skel_world_xf() * _skel.get_bone_global_pose(hip) * _skel.get_bone_global_rest(hip).affine_inverse()


func anus_world() -> Vector3:
	return _anal_pose() * ANUS_REST


# ---- 0.4.46 肛门 / 直肠扩张（复用阴道 dilate 的 smooth_push 径向下限；着色器 anus_dilate_offset）
## 直肠下段方向（绑定空间）：肛门口 → 直肠中心线 6 cm 处（gut_route.json 的直肠段）。
const ANUS_AXIS_TO := Vector3(0.001, 0.960, 0.003)
const ANUS_CANAL_LEN := 0.075
var anus_depth: float = 0.0      # 球心沿轴深度（m，<0 = 在体外）
var anus_ball_r: float = 0.0
var anus_shaft_r: float = 0.0
var anus_mix: float = 0.0
var _anus_open: float = 0.0      # 肛门口弹性张开半径
var _anus_open_v: float = 0.0
var _anus_pushed := false


func anus_axis_ab() -> Vector3:
	return _frame.basis.inverse() * anus_axis_world()


func anus_origin_ab() -> Vector3:
	return _frame.affine_inverse() * anus_world()


func anus_axis_world() -> Vector3:
	return (_anal_pose().basis * (ANUS_AXIS_TO - ANUS_REST)).normalized()


## 工具每帧调用：球心深度、球半径、杆半径、mix（0 = 拔出 / 不在）。
## t121u：shaft_inward = 杆在球的体内一侧（口腔插入的内窥镜从肛门穿出）；着色器里用负的杆半径表示。
var anus_shaft_inward := false


func set_anus_insert(depth: float, ball_r: float, shaft_r: float, mixv: float, shaft_inward: bool = false) -> void:
	anus_depth = clampf(depth, -0.05, ANUS_CANAL_LEN)
	anus_ball_r = maxf(ball_r, 0.0)
	anus_shaft_r = maxf(shaft_r, 0.0)
	anus_shaft_inward = shaft_inward
	anus_mix = clampf(mixv, 0.0, 1.0)


func clear_anus_insert() -> void:
	anus_mix = 0.0
	anus_shaft_inward = false


## 当前物体在肛门口（s≈4 mm）撑开的半径。
func anus_instant_radius(s: float = 0.004) -> float:
	if anus_mix <= 0.001:
		return 0.0
	var t := 0.0
	var ds := s - anus_depth
	if absf(ds) <= anus_ball_r:
		t = sqrt(maxf(anus_ball_r * anus_ball_r - ds * ds, 0.0))
	if anus_shaft_inward:
		if s > anus_depth:
			t = maxf(t, anus_shaft_r)
	elif s < anus_depth:
		t = maxf(t, anus_shaft_r)
	return t * anus_mix


func anus_open_radius() -> float:
	return _anus_open


func _tick_anus(dt: float) -> void:
	# 弹性：被撑开时快速跟上；物体变细 / 拔出后欠阻尼弹簧回到闭合（带一点回弹），像阴道的延迟回缩。
	var inst := anus_instant_radius()
	if inst > _anus_open:
		_anus_open = lerpf(_anus_open, inst, 1.0 - exp(-30.0 * dt))
		_anus_open_v = 0.0
	else:
		var k := 26.0
		var c := 6.0
		_anus_open_v += (-(_anus_open - inst) * k - _anus_open_v * c) * dt
		_anus_open += _anus_open_v * dt
		_anus_open = maxf(_anus_open, inst * 0.0)
		if _anus_open < 0.0:
			_anus_open = 0.0
	var active := anus_mix > 0.001 or _anus_open > 2e-5
	if not active and not _anus_pushed:
		return
	_anus_pushed = active
	_update_frame() # 扩张 uniform 和本帧髋骨使用同一时刻的腹部坐标系
	var o := anus_origin_ab()
	var ax := anus_axis_ab()
	var uo := Vector4(o.x, o.y, o.z, anus_depth)
	var ud := Vector4(ax.x, ax.y, ax.z, anus_ball_r)
	var up := Vector4(anus_mix, -anus_shaft_r if anus_shaft_inward else anus_shaft_r, maxf(_anus_open, 0.0) if active else 0.0, ANUS_CANAL_LEN)
	if not active:
		up = Vector4.ZERO
	for m in _all_mats:
		if m is ShaderMaterial:
			m.set_shader_parameter("anus_o", uo)
			m.set_shader_parameter("anus_d", ud)
			m.set_shader_parameter("anus_p", up)


## ---- t117u 内窥镜：探头撑开大肠 + 尖端挤压周围肠管（着色器 scope_tube / scope_sph，见 organ_vertex.gdshaderinc）。
## st 为空 = 关闭。键：tip（世界）、sph_r（挤压球半径 m，0 = 不挤）、soft、colon_along（尖端在大肠里的 along，<0 = 还没进大肠）、
## along_per_m（d along / d 米，朝肛门为正）、clear_r（插入管撑开半径）。值没变就不重写 uniform。
var _scope_last: Array = []


## t139u：内窥镜状态里任何非有限 / 离谱的数（NaN、inf、> 1e7）都不能进着色器——真机 GPU 对 NaN 零容忍（顶点塌缩 = 脏器消失）。
func _scope_value_ok(v) -> bool:
	match typeof(v):
		TYPE_FLOAT:
			return is_finite(v) and absf(v) < 1.0e7
		TYPE_VECTOR3:
			return _scope_value_ok(v.x) and _scope_value_ok(v.y) and _scope_value_ok(v.z)
		TYPE_VECTOR4:
			return _scope_value_ok(v.x) and _scope_value_ok(v.y) and _scope_value_ok(v.z) and _scope_value_ok(v.w)
		TYPE_ARRAY:
			for q in (v as Array):
				if not _scope_value_ok(q):
					return false
			return true
		TYPE_DICTIONARY:
			for k in (v as Dictionary):
				if not _scope_value_ok((v as Dictionary)[k]):
					return false
			return true
		_:
			return true


## t170u：阴道内窥镜插在阴道里（endoscope_mode._push_deform_vagina 每帧调；变了才写）。阴道材质的 scope_wall 只当这个标志用：
## 宫颈口附近（scope_os_w）的阴道顶点不吃扩张 / 杆净空 / 通道弯曲，os 环和宫体 / 宫腔不裂。
func set_scope_vag_on(on: bool) -> void:
	if on == _scope_vag_on:
		return
	_scope_vag_on = on
	for mi in organ_meshes:
		if not is_instance_valid(mi) or str(mi.get_meta("organ_kind", "")) != "vagina":
			continue
		var mat := mi.material_override as ShaderMaterial
		if mat:
			mat.set_shader_parameter("scope_wall", 1.0 if on else 0.0)


func set_scope_state(st: Dictionary) -> void:
	if not st.is_empty() and not _scope_value_ok(st):
		push_warning("OrganRig.set_scope_state: non-finite scope state ignored")
		st = {}
	_scope_present = not st.is_empty()
	refresh_clone_sleep()
	_update_frame()
	var tube := Vector4.ZERO
	var sph := Vector4.ZERO
	var sphd := Vector4.ZERO
	if not st.is_empty():
		var tip: Vector3 = st.get("tip", Vector3.ZERO)
		var t_ab: Vector3 = _frame.affine_inverse() * tip
		var r := float(st.get("sph_r", 0.0))
		if r > 1e-5:
			var c_ab: Vector3 = _frame.affine_inverse() * (st.get("sph_c", tip) as Vector3)   # t132u：球心可偏离尖端
			sph = Vector4(c_ab.x, c_ab.y, c_ab.z, r)
			sphd = Vector4(0.0, 0.0, 0.0, float(st.get("soft", 0.004)))
		var ca := float(st.get("colon_along", -1.0))
		var k := float(st.get("along_per_m", 0.0))
		if ca >= 0.0 and absf(k) > 1e-6:
			tube = Vector4(ca, k, float(st.get("clear_r", 0.0)), 1.0)
	# t121u：每种肠管各自的 along 空间：tubes = {kind: Vector4(尖端 along, d along/d 米（朝入口为正）, 撑开半径, 1)}
	var tubes: Dictionary = (st.get("tubes", {}) as Dictionary).duplicate() if not st.is_empty() else {}
	if tube.w > 0.5 and not tubes.has("colon"):
		tubes["colon"] = tube
	_set_scope_skin(st)
	# t124u：生殖道（宫体 / 宫腔 / 输卵管 / 卵巢）——st["rigid"] = true 时才写（阴道内窥镜）；line = 尖端后方插入管折线（世界，w = 半径）
	var rigid_on := not st.is_empty() and bool(st.get("rigid", false))
	var line := PackedVector4Array()
	line.resize(SCOPE_LINE_N)
	var rsph := Vector4.ZERO
	if rigid_on:
		line = _scope_line_ab(st.get("line", []))
		if bool(st.get("rigid_sph", true)):
			rsph = sph
	# t132u：肠管的插入管折线（弯曲部），w = 撑开半径；空 = 关
	var gline := _scope_line_ab(st.get("gut_line", []) if not st.is_empty() else [])
	var gut_on := bool(st.get("gut", true))   # t124u 阴道插入：肠管不吃尖端球
	# t132u：输卵管阶段尖端穿出宫腔膜（宫角）：球心在宫腔网格外会把宫腔膜劈开成横跨的长三角形。
	# 宫腔膜改用单独的球（cav_sph_c / cav_sph_r：球心留在原宫腔里、朝尖端，半径包住尖端），宫腔膜被顶成帐篷包住先端部
	var csph := rsph
	if rigid_on and st.has("cav_sph_c"):
		var cc: Vector3 = _frame.affine_inverse() * (st["cav_sph_c"] as Vector3)
		csph = Vector4(cc.x, cc.y, cc.z, float(st.get("cav_sph_r", 0.0)))
	_scope_line_cur = line
	var snap := [tubes, sph, sphd, organ_meshes.size(), line, rsph, gut_on, gline, csph]
	if snap == _scope_last:
		return
	_scope_last = snap
	var shell := uterus_shell_wall()
	for mi in organ_meshes:
		var mat := mi.material_override as ShaderMaterial if mi else null
		if mat == null:
			continue
		if not bool(mat.get_shader_parameter("is_gut")):
			var kind_r := str(mi.get_meta("organ_kind", ""))
			if kind_r == "vagina":
				mat.set_shader_parameter("scope_line", line)   # t170u：宫颈口附近阴道也被插入管折线推开（scope_os_w）
				continue
			if _is_uterus_rigid_kind(kind_r, mi):
				mat.set_shader_parameter("scope_line", line)
				var is_cav_m := kind_r == "uterus_cavity" or bool(mi.get_meta("is_cavity", false))
				mat.set_shader_parameter("scope_sph", csph if is_cav_m else rsph)
				mat.set_shader_parameter("scope_sph_d", sphd if rigid_on else Vector4.ZERO)
				mat.set_shader_parameter("scope_wall", shell if kind_r == "uterus" else 0.0)
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		mat.set_shader_parameter("scope_tube", tubes.get(kind, Vector4.ZERO))
		mat.set_shader_parameter("scope_sph", sph if gut_on else Vector4.ZERO)
		mat.set_shader_parameter("scope_sph_d", sphd)
		mat.set_shader_parameter("scope_line", gline if gut_on else _scope_line_ab([]))


const SCOPE_LINE_N := 12   # 与 organ_vertex.gdshaderinc 的 SCOPE_LINE_N 一致


## 世界坐标折线（Vector4，w = 半径）→ 腹部坐标、补齐 SCOPE_LINE_N（多余的 w = 0 = 不用）。
func _scope_line_ab(src: Array) -> PackedVector4Array:
	var line := PackedVector4Array()
	line.resize(SCOPE_LINE_N)
	var fi := _frame.affine_inverse()
	for k in mini(src.size(), SCOPE_LINE_N):
		var q: Vector4 = src[k]
		var qa: Vector3 = fi * Vector3(q.x, q.y, q.z)
		line[k] = Vector4(qa.x, qa.y, qa.z, q.w)
	return line


## 体表鼓包：在尖端所在高度的躯干截面（椭圆近似，_profile_at）上取离尖端最近的点和外法线；
## 尖端离体表 ≤ 3.5 cm 时满高（SCOPE_SKIN_H），8.5 cm 外淡出为 0；探头在体外 / 刚进入时也是 0。
## t121u：只投到躯干椭圆的前半（腹壁一侧）：骨盆里直肠贴着骶骨，旧版会在屁股 / 背上鼓；现在离前腹壁远就自然淡出。
const SCOPE_SKIN_H := 0.018     # t121u：0.007 → 0.012；t170u：→ 0.018（用户要鼓包更明显）
const SCOPE_SKIN_R := 0.052     # t121u：0.032 → 0.045；t170u：→ 0.052
const SCOPE_SKIN_FADE := Vector2(0.035, 0.085)
const SCOPE_SKIN_FRONT := 0.2   # 椭圆参数角的前向分量下限（t132u 起不再用：改为向前投影）
const SCOPE_SKIN_XMAX := 0.8    # t132u：鼓包中心 x 最多到躯干半宽的 80%
const SCOPE_SKIN_FRONT_N := Vector2(0.4, 0.8)    # t132u：尖端 |x| / 躯干半宽 0.4 → 0.8：鼓包强度 1 → 0（侧腹不鼓）
var _scope_skin_last := [Vector4.ZERO, Vector4.ZERO]
var scope_skin_info: Dictionary = {}


func _set_scope_skin(st: Dictionary) -> void:
	var c4 := Vector4.ZERO
	var n4 := Vector4(0.0, 0.0, 1.0, SCOPE_SKIN_R)
	scope_skin_info = {}
	if not st.is_empty() and float(st.get("skin_k", 1.0)) > 0.0:
		var t: Vector3 = _frame.affine_inverse() * (st.get("tip", Vector3.ZERO) as Vector3)
		var pr := _profile_at(t.y)
		var a := maxf(pr.x, 0.02)
		var zc := 0.5 * (pr.y + pr.z)
		var b := maxf(0.5 * (pr.y - pr.z), 0.02)
		var q := Vector2(t.x / a, (t.z - zc) / b)
		if q.length_squared() < 1e-8:
			q = Vector2(0.0, 1.0)
		q = q.normalized()
		# t132u：鼓包只出现在腹部正面。尖端沿身体前方（+z）投到前腹壁（x = 尖端 x，限在 ±SCOPE_SKIN_XMAX a），
		# 再按离中线的程度加权（|x| ≤ 0.4a 满强度，到 0.8a 淡为 0；侧腹不鼓）。以前「椭圆上最近点」会把盆腔深处 / 靠外侧的尖端
		# 甩到侧腹、胯部（用户截图里左侧腰胯鼓起来）。
		var qx2 := clampf(t.x / a, -SCOPE_SKIN_XMAX, SCOPE_SKIN_XMAX)
		q = Vector2(qx2, sqrt(1.0 - qx2 * qx2))
		var sp := Vector3(q.x * a, t.y, zc + q.y * b)
		var nrm := Vector3(q.x / a, 0.0, q.y / b).normalized()
		var dist := (sp - t).length()
		# t124u：阴道插入（子宫 / 输卵管在盆腔深处，离前腹壁 12–16 cm）给 skin_fade 远一些的淡出区间，skin_k 允许到 1.6
		var fade: Vector2 = st.get("skin_fade", SCOPE_SKIN_FADE)
		var kmax := 1.6 if st.has("skin_fade") else 1.0
		# 正面权重：投影点离中线越远（参数角越偏向侧面）越弱，躯干半宽 40% 内满强度、80% 处为 0
		var front_w := 1.0 - smoothstep(SCOPE_SKIN_FRONT_N.x, SCOPE_SKIN_FRONT_N.y, absf(t.x / a))
		var h := front_w * SCOPE_SKIN_H * (1.0 - smoothstep(fade.x, fade.y, dist)) * clampf(float(st.get("skin_k", 1.0)), 0.0, kmax)
		if h > 1e-5:
			c4 = Vector4(sp.x, sp.y, sp.z, h)
			n4 = Vector4(nrm.x, nrm.y, nrm.z, SCOPE_SKIN_R)
		scope_skin_info = {"center_world": _frame * sp, "normal_world": (_frame.basis * nrm).normalized(), "height": h, "dist": dist, "front_w": front_w, "normal_ab": nrm}
	var snap := [c4, n4]
	if snap == _scope_skin_last:
		return
	_scope_skin_last = snap
	for m in _skin_mats + _shell_mats:
		if m:
			m.set_shader_parameter("scope_skin", c4)
			m.set_shader_parameter("scope_skin_n", n4)


func clear_scope_state() -> void:
	set_scope_state({})


## 当前写进着色器的内窥镜状态（测试用）：[scope_tube, scope_sph, scope_sph_d]。
func scope_state_uniforms() -> Array:
	if _scope_last.is_empty():
		return [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
	return [(_scope_last[0] as Dictionary).get("colon", Vector4.ZERO), _scope_last[1], _scope_last[2]]


## t124u：生殖道 scope 状态（测试用）：{line: PackedVector4Array（ab）, sph: Vector4}
func scope_rigid_uniforms() -> Dictionary:
	if _scope_last.size() < 6:
		return {"line": PackedVector4Array(), "sph": Vector4.ZERO}
	return {"line": _scope_last[4], "sph": _scope_last[5]}


## t121u：各肠管的 scope_tube（测试用）。
func scope_tube_uniforms() -> Dictionary:
	return (_scope_last[0] as Dictionary).duplicate() if not _scope_last.is_empty() else {}


## 玩家看见的阴道外口（世界坐标）：通道外口偏前中心，不是外阴最低点。
func visible_introitus_world() -> Vector3:
	_update_frame()
	var posed := _fit_vagina_canal_posed()
	if not posed.is_empty() and posed.has("opening_world"):
		return posed["opening_world"]
	return _frame * (_introitus_rest() - _navel_rest)


## 0.4.11：按网格名 / 材质把脏器分成可点选的种类。
static func _classify_organ(matname: String, mname: String, is_gut: bool, tex_id: int, is_uter: bool, is_cavity: bool) -> String:
	var ln := (str(matname) + " " + str(mname)).to_lower()
	if is_cavity or ln.find("endometr") >= 0:
		return "uterus_cavity"
	if is_uter or (ln.find("uterus") >= 0 and ln.find("cavity") < 0 and ln.find("endometr") < 0):
		return "uterus"
	if ln.find("vessie") >= 0 or ln.find("bladder") >= 0:
		return "bladder"
	if ln.find("trompe") >= 0 or ln.find("fallopian") >= 0 or (ln.find("tube") >= 0 and ln.find("gut") < 0):
		return "tube"
	if ln.find("ovaire") >= 0 or ln.find("ovary") >= 0:
		return "ovary"
	if ln.find("vagin") >= 0:
		return "vagina"
	if ln.find("stomach") >= 0:
		return "stomach"
	if ln.find("esophag") >= 0:
		return "esophagus"
	if is_gut:
		if tex_id == 0 or ln.find("tjock") >= 0 or ln.find("colon") >= 0:
			return "colon"
		return "small_intestine"
	return "other"


func viscera_meshes(kind: String) -> Array:
	var out: Array = []
	for mi in organ_meshes:
		if str(mi.get_meta("organ_kind", "")) == kind:
			out.append(mi)
	return out


func set_kind_visible(kind: String, vis: bool) -> void:
	if vis:
		_hidden_kinds.erase(kind)
	else:
		_hidden_kinds[kind] = true
	_apply_organ_visibility()


# 仅分身启用。show_organs 保留用户偏好，休眠不改源设置。
var clone_surgery: Node
var clone_paired := false
var clone_sleeping := false
var _scope_present := false


func _needs_organ_updates(surgery: Node) -> bool:
	return (xray_enabled or viscera_only or _xray_sphere_r > 0.0 or has_meta("xray_session")
		or clone_paired or (surgery and surgery.is_active()) or abdomen_has_incision() or has_prolapse()
		or _scope_present or _scope_vag_on or _paired_fist or tools.fist_enabled or tools.blade_enabled
		or _drag_active or _drag_off.length_squared() > 1e-8 or not _waves.is_empty()
		or interact_mode == "navel" or navel_live > 0.0 or anus_mix > 0.0 or _dilate_p.x > 0.0
		or _spec_m.x > 0.0 or _uter_ball_p.x > 0.0 or _anus_open > 2e-5
		or not tools.wounds.is_empty() or not _ball_ch.is_empty() or belly_test_ratio > 0.0
		or _rod_mix_s > 0.0001 or not _gut_pull_state.is_empty() or not gut_anchors.is_empty()
		or belly_volume_ml() > 0.0 or belly_ratio > 0.0 or not skin_marks.marks.is_empty())


func refresh_clone_sleep() -> void:
	if not clone_surgery:
		return
	var sleep := not _needs_organ_updates(clone_surgery)
	if clone_sleeping == sleep:
		return
	clone_sleeping = sleep
	_apply_organ_visibility()
	if sleep:
		_update_props()
		_update_fx()
		last_step_usec = 0
	else:
		_update_frame()
		_push_uniforms()


func _apply_organ_visibility() -> void:
	for mi in organ_meshes:
		var k := str(mi.get_meta("organ_kind", ""))
		var hide := _hidden_kinds.has(k)
		if k == "uterus_cavity" and _hidden_kinds.has("uterus"):
			hide = true
		if bool(mi.get_meta("is_cavity", false)) and _hidden_kinds.has("uterus"):
			hide = true
		mi.visible = show_organs and not clone_sleeping and not hide


func kinds_hidden(kind: String) -> bool:
	var any := false
	for mi in viscera_meshes(kind):
		any = true
		if (mi as MeshInstance3D).visible:
			return false
	return any


func set_canal_stretch(os_now_world: Vector3, amount: float) -> void:
	_update_frame()
	var canal := vagina_canal()
	if canal.is_empty():
		_canal_stretch_on = 0.0
		return
	_canal_open_rest = canal["opening_ab"]
	_canal_os_rest = canal["cervix_ab"]
	_canal_os_now = _frame.affine_inverse() * os_now_world
	_canal_stretch_on = clampf(amount, 0.0, 1.0)
	# 0.4.35：标脏，本帧末 flush_uniforms() 统一写（仍在渲染前，不等下一帧 _push_uniforms）。
	_canal_dirty = true
	_ensure_flush_node()


var _canal_dirty := false
var _canal_last_snap: Array = []


func _flush_canal_stretch_now() -> void:
	var snap := [_all_mats.size(), _canal_stretch_on, _canal_os_rest, _canal_os_now, _canal_open_rest, _canal_link, _canal_link_o, _canal_link_a, _canal_link_s]
	if snap == _canal_last_snap:
		return
	_canal_last_snap = snap
	for m in _all_mats:
		if m == null:
			continue
		m.set_shader_parameter("canal_stretch_on", _canal_stretch_on)
		m.set_shader_parameter("canal_os_rest", _canal_os_rest)
		m.set_shader_parameter("canal_os_now", _canal_os_now)
		m.set_shader_parameter("canal_open_rest", _canal_open_rest)
		m.set_shader_parameter("canal_link", _canal_link)
		m.set_shader_parameter("canal_link_o", _canal_link_o)
		m.set_shader_parameter("canal_link_a", _canal_link_a)
		m.set_shader_parameter("canal_link_s", _canal_link_s)


func clear_canal_stretch() -> void:
	_canal_stretch_on = 0.0
	_canal_dirty = true
	_ensure_flush_node()


func canal_stretch_amount() -> float:
	return _canal_stretch_on


## 沿通道中段检查变形后的阴道网格：环半径不能收成一点，相邻顶点不能大量重叠。
func debug_vagina_collapse(min_ring: float = 0.004, min_edge: float = 0.0006) -> Dictionary:
	_update_frame()
	var out := {"ok": true, "min_ring": 99.0, "min_edge": 99.0, "clustered": 0, "n": 0}
	var canal := vagina_canal()
	if canal.is_empty():
		out["ok"] = false
		return out
	var o: Vector3 = canal["opening_ab"]
	var ax: Vector3 = canal["axis_ab"]
	if ax.length_squared() < 1e-10:
		out["ok"] = false
		return out
	ax = ax.normalized()
	var L: float = float(canal.get("length", 0.08))
	# 按沿轴位置分桶，看中段环半径。
	var bins := 8
	var acc := PackedVector3Array()
	var cnt := PackedInt32Array()
	acc.resize(bins)
	cnt.resize(bins)
	var n := 0
	var short := 0
	for mi in viscera_meshes("vagina"):
		if mi == null or not is_instance_valid(mi) or (mi as MeshInstance3D).mesh == null:
			continue
		var pts: PackedVector3Array = _posed_organ_world(mi as MeshInstance3D) if has_method("_posed_organ_world") else PackedVector3Array()
		if pts.is_empty():
			continue
		var prev := Vector3.ZERO
		var have_prev := false
		var step := maxi(1, pts.size() / 220)
		for i in range(0, pts.size(), step):
			var p_ab: Vector3 = _frame.affine_inverse() * pts[i]
			p_ab += canal_follow_offset_at(p_ab)
			if has_method("prolapse_offset_ab"):
				var po: Vector4 = prolapse_offset_ab(p_ab)
				p_ab += Vector3(po.x, po.y, po.z)
			p_ab = canal_deform_ab(p_ab)
			var s := (p_ab - o).dot(ax)
			var rad := (p_ab - o - ax * s).length()
			# 只看通道中段（避开外口唇和宫颈尖点）。
			if s > L * 0.18 and s < L * 0.82:
				var bi := clampi(int((s / L) * float(bins)), 0, bins - 1)
				acc[bi] += p_ab
				cnt[bi] += 1
				n += 1
			if have_prev:
				var e := p_ab.distance_to(prev)
				if e > 1e-8 and e < out["min_edge"]:
					out["min_edge"] = e
				if e > 1e-8 and e < min_edge:
					short += 1
			prev = p_ab
			have_prev = true
	# 各桶中心到平均中心的横向半径。
	for b in bins:
		if cnt[b] < 4:
			continue
		var c: Vector3 = acc[b] / float(cnt[b])
		# 用桶内点到轴的平均半径近似；没有存点，只能用桶计数门槛。
		# 退一步：若中段有点，取最短径向距离。
	# 重新扫一遍取中段最小径向。
	var min_r := 99.0
	for mi2 in viscera_meshes("vagina"):
		if mi2 == null or not is_instance_valid(mi2) or (mi2 as MeshInstance3D).mesh == null:
			continue
		var pts2: PackedVector3Array = _posed_organ_world(mi2 as MeshInstance3D) if has_method("_posed_organ_world") else PackedVector3Array()
		var step2 := maxi(1, pts2.size() / 220)
		for j in range(0, pts2.size(), step2):
			var p2: Vector3 = _frame.affine_inverse() * pts2[j]
			p2 += canal_follow_offset_at(p2)
			if has_method("prolapse_offset_ab"):
				var po2: Vector4 = prolapse_offset_ab(p2)
				p2 += Vector3(po2.x, po2.y, po2.z)
			p2 = canal_deform_ab(p2)
			var s2 := (p2 - o).dot(ax)
			if s2 > L * 0.18 and s2 < L * 0.82:
				var rad2 := (p2 - o - ax * s2).length()
				if rad2 < min_r:
					min_r = rad2
	out["n"] = n
	# min_r 是到轴的最近距离（管腔里的点可以很小）。挤点看包络：中段最大径向也收掉才算。
	# 改用中段点径向的高分位近似包络：若几乎所有点都贴着轴，则判定为挤点。
	var rads: Array = []
	for mi3 in viscera_meshes("vagina"):
		if mi3 == null or not is_instance_valid(mi3) or (mi3 as MeshInstance3D).mesh == null:
			continue
		var pts3: PackedVector3Array = _posed_organ_world(mi3 as MeshInstance3D) if has_method("_posed_organ_world") else PackedVector3Array()
		var step3 := maxi(1, pts3.size() / 220)
		for k in range(0, pts3.size(), step3):
			var p3: Vector3 = _frame.affine_inverse() * pts3[k]
			p3 += canal_follow_offset_at(p3)
			if has_method("prolapse_offset_ab"):
				var po3: Vector4 = prolapse_offset_ab(p3)
				p3 += Vector3(po3.x, po3.y, po3.z)
			p3 = canal_deform_ab(p3)
			var s3 := (p3 - o).dot(ax)
			if s3 > L * 0.18 and s3 < L * 0.82:
				rads.append((p3 - o - ax * s3).length())
	rads.sort()
	var env := min_r
	if rads.size() >= 4:
		env = float(rads[int(float(rads.size()) * 0.8)])
	out["min_ring"] = env
	out["min_axis"] = min_r
	out["clustered"] = short
	out["ok"] = env >= min_ring
	return out



func set_uterus_phys_cut(cut_m: float, origin_ab: Vector3, axis_ab: Vector3, on: bool, blend_m: float = 0.007) -> void:
	_uterus_phys_on = 1.0 if on else 0.0
	_uterus_phys_cut = cut_m
	_uterus_phys_origin = origin_ab
	var ax := axis_ab
	if ax.length_squared() < 1e-10:
		ax = Vector3(0, 1, 0)
	else:
		ax = ax.normalized()
	_uterus_phys_axis = ax
	_uterus_phys_blend = maxf(blend_m, 0.003)
	_apply_uterus_phys_cut()


func clear_uterus_phys_cut() -> void:
	_uterus_phys_on = 0.0
	_uterus_phys_cut = 2.0
	_apply_uterus_phys_cut()


func _apply_uterus_phys_cut() -> void:
	for mi in organ_meshes:
		var mat := mi.material_override as ShaderMaterial if mi else null
		if mat == null:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		var is_ut := kind == "uterus" or kind == "uterus_cavity" or bool(mi.get_meta("is_cavity", false))
		if is_ut:
			mat.set_shader_parameter("uterus_phys_on", _uterus_phys_on)
			mat.set_shader_parameter("uterus_phys_cut", _uterus_phys_cut)
			mat.set_shader_parameter("uterus_phys_origin", _uterus_phys_origin)
			mat.set_shader_parameter("uterus_phys_axis", _uterus_phys_axis)
			mat.set_shader_parameter("uterus_phys_blend", _uterus_phys_blend)
		else:
			mat.set_shader_parameter("uterus_phys_on", 0.0)


func canal_os_now_world() -> Vector3:
	_update_frame()
	return _frame * _canal_os_now


## 与着色器 canal_stretch 相同的腹部局部位移，方便自检。
## 0.4.37：阴道着色器 canal_link 的 CPU 镜像（输入是静止 ab 坐标）。
func canal_link_offset_ab(p_ab: Vector3) -> Vector3:
	if _canal_link.w <= 1e-5:
		return Vector3.ZERO
	var ax := Vector3(_canal_link_a.x, _canal_link_a.y, _canal_link_a.z)
	if ax.length_squared() < 1e-10:
		return Vector3.ZERO
	ax = ax.normalized()
	var L := maxf(_canal_link_a.w, 0.01)
	var s0 := clampf(_canal_link_o.w, 0.0, L - 0.004)
	var o := Vector3(_canal_link_o.x, _canal_link_o.y, _canal_link_o.z)
	var s := (p_ab - o).dot(ax)
	var s1 := minf(L, maxf(L - 0.010, s0 + 0.008))
	var t := clampf((s - s0) / maxf(s1 - s0, 1e-4), 0.0, 1.0)
	var lin := 1.0 - smoothstep(0.0, 0.02, s0)
	t = lerpf(t * t * (3.0 - 2.0 * t), t, lin)
	var rw := 1.0 - smoothstep(0.055, 0.110, p_ab.distance_to(o + ax * s))
	var apex := smoothstep(s1 - 0.015, s1, s)
	var ref := Vector3(_canal_link_s.x, _canal_link_s.y, _canal_link_s.z).lerp(canal_stir_offset_at(p_ab), apex)
	return (Vector3(_canal_link.x, _canal_link.y, _canal_link.z) - ref) * t * rw * _canal_link.w


func canal_deform_ab(p_ab: Vector3) -> Vector3:
	if _canal_stretch_on <= 1e-5:
		return p_ab
	var axis := _canal_os_rest - _canal_open_rest
	var len2 := axis.length_squared()
	if len2 < 1e-8:
		return p_ab
	var tt := clampf((p_ab - _canal_open_rest).dot(axis) / len2, 0.0, 1.0)
	tt = tt * tt * (3.0 - 2.0 * tt)
	var mid := _canal_open_rest + axis * ((p_ab - _canal_open_rest).dot(axis) / len2)
	var rad := p_ab.distance_to(mid)
	var rw := 1.0 - smoothstep(0.055, 0.110, rad)
	if rw <= 1e-5:
		return p_ab
	return p_ab + (_canal_os_now - _canal_os_rest) * tt * rw * _canal_stretch_on


## 小肠排在子宫 / 输卵管 / 卵巢 / 膀胱之后：射线先擦到前方小肠袢时，仍可选中后方的盆腔器官。
## 大肠与小肠同优先级，点到谁选谁——大肠经常在小肠后方，若也穿透优先则几乎点不到小肠。
const VISCERA_THROUGH := 0.090

func _viscera_priority(kind: String) -> int:
	if kind == "uterus" or kind == "uterus_cavity" or kind == "tube" or kind == "ovary" or kind == "bladder":
		return 2
	if kind == "colon" or kind == "small_intestine":
		return 1
	return 0


## 射线点选腹腔脏器（腹部局部网格）。返回 {kind, side, point, mesh, dist} 或空。
## 小肠必须真正点到其网格才会返回；点到其它器官时小肠不得挡在前面。
func clear_viscera_pick_cache() -> void:
	_viscera_pick_ready = false
	_viscera_pick_cache.clear()


func _ensure_viscera_pick_cache() -> void:
	if _viscera_pick_ready:
		return
	_viscera_pick_cache.clear()
	for mi in organ_meshes:
		var mesh_i := mi as MeshInstance3D
		if mesh_i == null or mesh_i.mesh == null:
			continue
		var kind := str(mesh_i.get_meta("organ_kind", ""))
		if kind == "" or kind == "other" or kind == "uterus_cavity" or kind == "vagina" or kind in UPPER_GI_KINDS:
			continue
		var arr: Array = mesh_i.mesh.surface_get_arrays(0)
		var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if I.is_empty() or P.is_empty():
			continue
		var mn := Vector3(INF, INF, INF)
		var mx := Vector3(-INF, -INF, -INF)
		var Pab := PackedVector3Array()
		Pab.resize(P.size())
		for i in P.size():
			var l: Vector3 = P[i] - _navel_rest
			Pab[i] = l
			mn = mn.min(l)
			mx = mx.max(l)
		var C: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0] if arr[Mesh.ARRAY_CUSTOM0] != null else PackedFloat32Array()
		var along := PackedFloat32Array()
		along.resize(P.size())
		if not C.is_empty():
			var stride := 4 if C.size() >= P.size() * 4 else 1
			for i3 in P.size():
				along[i3] = C[i3 * stride]
		var samples := PackedVector3Array()
		var sample_along := PackedFloat32Array()
		var step := maxi(1, int(ceil(float(Pab.size()) / 500.0)))
		var i2 := 0
		while i2 < Pab.size():
			samples.append(Pab[i2])
			sample_along.append(along[i2] if i2 < along.size() else 0.0)
			i2 += step
		# 保证前后左右上下的极值点被采到，悬停瞄准最前顶点时不会落空。
		var ex := [Pab[0], Pab[0], Pab[0], Pab[0], Pab[0], Pab[0]]
		var exi := [0, 0, 0, 0, 0, 0]
		for pi in Pab.size():
			var p3: Vector3 = Pab[pi]
			if p3.x < ex[0].x:
				ex[0] = p3
				exi[0] = pi
			if p3.x > ex[1].x:
				ex[1] = p3
				exi[1] = pi
			if p3.y < ex[2].y:
				ex[2] = p3
				exi[2] = pi
			if p3.y > ex[3].y:
				ex[3] = p3
				exi[3] = pi
			if p3.z < ex[4].z:
				ex[4] = p3
				exi[4] = pi
			if p3.z > ex[5].z:
				ex[5] = p3
				exi[5] = pi
		for kex in 6:
			samples.append(ex[kex])
			sample_along.append(along[exi[kex]] if exi[kex] < along.size() else 0.0)
		_viscera_pick_cache.append({
			"kind": kind,
			"side": int(mesh_i.get_meta("organ_side", -1)),
			"mesh": mesh_i,
			"Pab": Pab,
			"I": I,
			"along": along,
			"samples": samples,
			"sample_along": sample_along,
			"box": AABB(mn, mx - mn).grow(0.004),
		})
	_viscera_pick_ready = not _viscera_pick_cache.is_empty() or organ_meshes.is_empty()


func ray_pick_viscera_uncached(origin: Vector3, dir: Vector3, kinds: PackedStringArray = PackedStringArray()) -> Dictionary:
	clear_viscera_pick_cache()
	return ray_pick_viscera(origin, dir, kinds)


## 悬停用：缓存采样点对射线的接近距离，避免每帧走完全部三角形。
func ray_pick_viscera_fast(origin: Vector3, dir: Vector3, kinds: PackedStringArray = PackedStringArray()) -> Dictionary:
	_update_frame()
	_ensure_viscera_pick_cache()
	var d := dir.normalized()
	var inv := _frame.affine_inverse()
	var o_ab: Vector3 = inv * origin
	var d_ab: Vector3 = (inv.basis * d).normalized()
	var filter := {}
	for k in kinds:
		filter[str(k)] = true
	var by_kind := {}
	var rad := 0.022
	for rec0 in _viscera_pick_cache:
		var recd: Dictionary = rec0
		var mesh_i: MeshInstance3D = recd["mesh"]
		if mesh_i == null or not is_instance_valid(mesh_i) or not mesh_i.visible:
			continue
		var kind: String = recd["kind"]
		if not filter.is_empty() and not filter.has(kind):
			continue
		var box: AABB = recd["box"]
		if not _seg_aabb(o_ab, d_ab, 2.0, box):
			continue
		var samples: PackedVector3Array = recd["samples"]
		var sample_along: PackedFloat32Array = recd["sample_along"] if recd.has("sample_along") else PackedFloat32Array()
		var t_hit := -1.0
		var best_d := rad
		for si in samples.size():
			if _sample_along_hidden(kind, sample_along, si):
				continue
			var p_ab: Vector3 = samples[si]
			var w: Vector3 = p_ab - o_ab
			var tt := w.dot(d_ab)
			if tt <= 0.0:
				continue
			var dist := (w - d_ab * tt).length()
			if dist < best_d and (t_hit < 0.0 or tt < t_hit or dist < best_d * 0.85):
				best_d = dist
				t_hit = tt
		if t_hit < 0.0:
			continue
		var rec := {
			"kind": kind,
			"side": int(recd["side"]),
			"point": origin + d * t_hit,
			"point_ab": o_ab + d_ab * t_hit,
			"mesh": mesh_i,
			"dist": t_hit,
		}
		if not by_kind.has(kind) or t_hit < float((by_kind[kind] as Dictionary)["dist"]):
			by_kind[kind] = rec
	if by_kind.is_empty():
		return {}
	var first_t := 1e9
	for k2 in by_kind.keys():
		first_t = minf(first_t, float((by_kind[k2] as Dictionary)["dist"]))
	var best := {}
	var best_pr := -1
	var best_t := 1e9
	for k3 in by_kind.keys():
		var rec2: Dictionary = by_kind[k3]
		var tt2: float = rec2["dist"]
		if tt2 > first_t + VISCERA_THROUGH:
			continue
		var pr := _viscera_priority(str(k3))
		if pr > best_pr or (pr == best_pr and tt2 < best_t):
			best_pr = pr
			best_t = tt2
			best = rec2
	return best


func ray_pick_viscera(origin: Vector3, dir: Vector3, kinds: PackedStringArray = PackedStringArray()) -> Dictionary:
	_update_frame()
	_ensure_viscera_pick_cache()
	var d := dir.normalized()
	var inv := _frame.affine_inverse()
	var o_ab: Vector3 = inv * origin
	var d_ab: Vector3 = (inv.basis * d).normalized()
	var filter := {}
	for k in kinds:
		filter[str(k)] = true
	var by_kind := {}
	for rec0 in _viscera_pick_cache:
		var recd: Dictionary = rec0
		var mesh_i: MeshInstance3D = recd["mesh"]
		if mesh_i == null or not is_instance_valid(mesh_i) or not mesh_i.visible:
			continue
		var kind: String = recd["kind"]
		if not filter.is_empty() and not filter.has(kind):
			continue
		var box: AABB = recd["box"]
		if not _seg_aabb(o_ab, d_ab, 2.0, box):
			continue
		var Pab: PackedVector3Array = recd["Pab"]
		var I: PackedInt32Array = recd["I"]
		var along_v: PackedFloat32Array = recd["along"] if recd.has("along") else PackedFloat32Array()
		var t_hit := -1.0
		for f in range(0, I.size() - 2, 3):
			if _triangle_along_hidden(kind, along_v, I[f], I[f + 1], I[f + 2]):
				continue
			var a: Vector3 = Pab[I[f]]
			var b: Vector3 = Pab[I[f + 1]]
			var c: Vector3 = Pab[I[f + 2]]
			var tt := _ray_triangle(o_ab, d_ab, a, b, c)
			if tt >= 0.0 and (t_hit < 0.0 or tt < t_hit):
				t_hit = tt
		if t_hit < 0.0:
			continue
		var rec := {
			"kind": kind,
			"side": int(recd["side"]),
			"point": origin + d * t_hit,
			"point_ab": o_ab + d_ab * t_hit,
			"mesh": mesh_i,
			"dist": t_hit,
		}
		if not by_kind.has(kind) or t_hit < float((by_kind[kind] as Dictionary)["dist"]):
			by_kind[kind] = rec
	if by_kind.is_empty():
		return {}
	var first_t := 1e9
	for k in by_kind.keys():
		first_t = minf(first_t, float((by_kind[k] as Dictionary)["dist"]))
	var best := {}
	var best_pr := -1
	var best_t := 1e9
	for k in by_kind.keys():
		var rec2: Dictionary = by_kind[k]
		var tt: float = rec2["dist"]
		if tt > first_t + VISCERA_THROUGH:
			continue
		var pr := _viscera_priority(str(k))
		if pr > best_pr or (pr == best_pr and tt < best_t):
			best_pr = pr
			best_t = tt
			best = rec2
	return best


## kind -> PackedVector4Array（最多 4 个窗口：x=along 中心，y=半宽，z=强度）
var _gut_eat: Dictionary = {}
var _gut_path_len: Dictionary = {}


func set_gut_eaten(kind: String, windows: Array) -> void:
	var arr := PackedVector4Array()
	arr.resize(4)
	for i in mini(windows.size(), 4):
		var w = windows[i]
		if w is Vector4:
			arr[i] = w
		elif w is Vector3:
			arr[i] = Vector4(w.x, w.y, w.z, 0.0)
		elif w is Vector2:
			arr[i] = Vector4(w.x, w.y, 1.0, 0.0)
	_gut_eat[kind] = arr
	_gc_dirty = true
	_envelope.pressure_dirty = true
	_apply_gut_eat()


## 0.4.47 手术钳拉小肠：体内肠管被扯直（着色器 gut_pull*）。p 为空 = 关闭。
## p: lo / hi = 隐藏窗口两侧的 along 起点（<0 / >1 表示该侧不处理），tail = 直线段长度（along），strength，plen（m / along），
##    a_m / a_p = 两侧锚点（世界），d_m / d_p = 两侧拉直方向（世界单位向量）。
var _gut_pull_state: Dictionary = {}


var _gut_pulls_sorted: Array = []


func set_gut_pull(p: Dictionary) -> void:
	set_gut_pulls([p] if float(p.get("strength", 0.0)) > 0.0001 else [])


func set_gut_pulls(pulls: Array) -> void:
	if pulls.is_empty() and _gut_pulls_sorted.is_empty():
		return
	_gut_pull_state = pulls[0] if not pulls.is_empty() else {}
	_gut_pulls_sorted = pulls.duplicate()
	_gut_pulls_sorted.sort_custom(func(a, b): return a.lo < b.lo)
	var arr: Array = viscera_meshes("small_intestine")
	var xf := Transform3D.IDENTITY
	if not arr.is_empty():
		xf = arr[0].global_transform.affine_inverse()
	# 以相邻窗口的间隙中点分界，各侧扯直长度不越界。第一组方向的 w 存两个分界。
	var data := PackedVector4Array()
	data.resize(15)
	var cuts := Vector2(2, 2)
	for i in _gut_pulls_sorted.size():
		var p: Dictionary = _gut_pulls_sorted[i]
		if i > 0:
			var prev: Dictionary = _gut_pulls_sorted[i - 1]
			var half := (float(p.lo) - float(prev.hi)) * 0.5
			cuts[i - 1] = float(prev.hi) + half
			prev.tail = minf(prev.tail, half)
			p.tail = minf(p.tail, half)
		var am: Vector3 = xf * (p.a_m as Vector3)
		var ap: Vector3 = xf * (p.a_p as Vector3)
		var dm := (xf.basis * (p.d_m as Vector3)).normalized()
		var dp := (xf.basis * (p.d_p as Vector3)).normalized()
		data[i * 5 + 1] = Vector4(am.x, am.y, am.z, p.plen)
		data[i * 5 + 2] = Vector4(ap.x, ap.y, ap.z, p.plen)
		data[i * 5 + 3] = Vector4(dm.x, dm.y, dm.z, 0)
		data[i * 5 + 4] = Vector4(dp.x, dp.y, dp.z, 0)
	for i in _gut_pulls_sorted.size():
		var p: Dictionary = _gut_pulls_sorted[i]
		data[i * 5] = Vector4(p.lo, p.hi, p.tail, p.strength)
	data[3].w = cuts.x
	data[4].w = cuts.y
	_gc_dirty = true
	_envelope.pressure_dirty = true
	for mi in organ_meshes:
		var mat := mi.material_override as ShaderMaterial if mi else null
		if mat == null or str(mi.get_meta("organ_kind", "")) != "small_intestine":
			continue
		mat.set_shader_parameter("gut_pull0", data[0])
		mat.set_shader_parameter("gut_pull_am", data[1])
		mat.set_shader_parameter("gut_pull_ap", data[2])
		mat.set_shader_parameter("gut_pull_dm", data[3])
		mat.set_shader_parameter("gut_pull_dp", data[4])
		mat.set_shader_parameter("gut_pull_extra", data.slice(5))


func gut_pull_state(along := -1.0) -> Dictionary:
	if along >= 0.0:
		for i in range(1, _gut_pulls_sorted.size()):
			if along < (_gut_pulls_sorted[i - 1].hi + _gut_pulls_sorted[i].lo) * 0.5:
				return _gut_pulls_sorted[i - 1]
		if not _gut_pulls_sorted.is_empty():
			return _gut_pulls_sorted.back()
	return _gut_pull_state


func clear_gut_eaten(kind: String = "") -> void:
	if kind == "":
		_gut_eat.clear()
		set_gut_pull({})
	else:
		_gut_eat.erase(kind)
	_apply_gut_eat()


func gut_eaten_windows(kind: String) -> PackedVector4Array:
	if _gut_eat.has(kind):
		return _gut_eat[kind]
	return PackedVector4Array()


func gut_path_length(kind: String) -> float:
	if _gut_path_len.has(kind):
		return float(_gut_path_len[kind])
	var acc := 0.0
	var prev := Vector3.INF
	# 沿 CUSTOM0.x 分箱求中心线长度。
	var bins := {}
	for mi in viscera_meshes(kind):
		if mi == null or mi.mesh == null:
			continue
		var arr: Array = mi.mesh.surface_get_arrays(0)
		var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var C: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0] if arr[Mesh.ARRAY_CUSTOM0] != null else PackedFloat32Array()
		if C.is_empty():
			continue
		# CUSTOM0 is RGBA float: 4 floats per vert
		var stride := 4 if C.size() >= P.size() * 4 else 1
		for i in P.size():
			var along := C[i * stride]
			var b := int(floor(clampf(along, 0.0, 0.9999) * 24.0))
			if not bins.has(b):
				bins[b] = [Vector3.ZERO, 0]
			bins[b][0] += P[i]
			bins[b][1] += 1
	var keys: Array = bins.keys()
	keys.sort()
	for b in keys:
		var rec: Array = bins[b]
		if int(rec[1]) < 3:
			continue
		var c: Vector3 = rec[0] / float(rec[1])
		if prev != Vector3.INF:
			acc += c.distance_to(prev)
		prev = c
	if acc < 0.05:
		acc = 0.80 if kind == "small_intestine" else 0.55
	_gut_path_len[kind] = acc
	return acc


func _ensure_gut_along_cache(kind: String) -> Dictionary:
	if _gut_along_cache.has(kind):
		return _gut_along_cache[kind]
	var P := PackedVector3Array()
	var A := PackedFloat32Array()
	for mi in viscera_meshes(kind):
		if mi == null or mi.mesh == null:
			continue
		var arr: Array = mi.mesh.surface_get_arrays(0)
		var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var C: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0] if arr[Mesh.ARRAY_CUSTOM0] != null else PackedFloat32Array()
		if C.is_empty():
			continue
		var stride := 4 if C.size() >= V.size() * 4 else 1
		# 每 4 个顶点采样一次，足够定位 along，避免每帧拷整网。
		var step := 4
		var i := 0
		while i < V.size():
			P.append(V[i])
			A.append(C[i * stride])
			i += step
	var rec := {"p": P, "a": A}
	_gut_along_cache[kind] = rec
	return rec


func clear_gut_along_cache() -> void:
	_gut_along_cache.clear()


## 从距扯出点最远的体内肠管一端开始隐藏，随 fed_len 向扯出点推进。放回时窗口缩小即反向恢复。
## 返回 Vector4(center, half_width, strength, 0)。
func gut_hide_window(along_hit: float, fed_len: float, path_len: float, rate: float = 1.0) -> Vector4:
	var plen := maxf(path_len, 0.08)
	var w := clampf(fed_len * maxf(rate, 0.01) / plen, 0.0, 1.0)
	if w <= 1e-5:
		return Vector4(0.0, 0.0, 0.0, 0.0)
	var hit := clampf(along_hit, 0.0, 1.0)
	# 路径两端 0 / 1，取离扯出点更远的那一端先消失。
	var far := 1.0 if hit <= 0.5 else 0.0
	var center := 0.0
	var half := w * 0.5
	if far > 0.5:
		center = 1.0 - half
	else:
		center = half
	return Vector4(center, half, 1.0, 0.0)


## 0.4.47：小肠被夹点为中心的隐藏窗口（体内被扯出的那段就是夹点两侧，和体外的肠袢接上），
## 贴到路径端点时整体平移保持宽度。返回 Vector4(center, half_width, strength, 0)。
func gut_hide_window_c(along_hit: float, fed_len: float, path_len: float, rate: float = 1.0) -> Vector4:
	var plen := maxf(path_len, 0.08)
	var w := clampf(fed_len * maxf(rate, 0.01) / plen, 0.0, 1.0)
	if w <= 1e-5:
		return Vector4(0.0, 0.0, 0.0, 0.0)
	var half := w * 0.5
	return Vector4(clampf(along_hit, half, 1.0 - half), half, 1.0, 0.0)


func gut_hide_interval(win: Vector4) -> Vector2:
	if win.z <= 1e-5 or win.y <= 1e-6:
		return Vector2(1.0, 0.0)
	return Vector2(clampf(win.x - win.y, 0.0, 1.0), clampf(win.x + win.y, 0.0, 1.0))


func merge_hide_intervals(ivs: Array) -> Array:
	var raw: Array = []
	for it in ivs:
		var v: Vector2 = it
		if v.y - v.x > 1e-6:
			raw.append(v)
	if raw.is_empty():
		return []
	raw.sort_custom(func(a, b): return (a as Vector2).x < (b as Vector2).x)
	var out: Array = [raw[0]]
	for i in range(1, raw.size()):
		var cur: Vector2 = raw[i]
		var prev: Vector2 = out[out.size() - 1]
		if cur.x <= prev.y + 1e-4:
			out[out.size() - 1] = Vector2(prev.x, maxf(prev.y, cur.y))
		else:
			out.append(cur)
	# 着色器最多 4 个窗口：把最近的缝合掉。
	while out.size() > 4:
		var best := 0
		var gap := 1e9
		for i2 in range(0, out.size() - 1):
			var g: float = (out[i2 + 1] as Vector2).x - (out[i2] as Vector2).y
			if g < gap:
				gap = g
				best = i2
		var a: Vector2 = out[best]
		var b: Vector2 = out[best + 1]
		out[best] = Vector2(a.x, b.y)
		out.remove_at(best + 1)
	return out


func intervals_to_eat_windows(ivs: Array, hard_fade: float = 0.0) -> Array:
	var wins: Array = []
	for it in merge_hide_intervals(ivs):
		var v: Vector2 = it
		# xy = [lo, hi]，与着色器单侧淡出一致；w > 0 = 硬边淡出宽度（along）。
		wins.append(Vector4(v.x, v.y, 1.0, maxf(hard_fade, 0.0)))
	return wins


func grow_hide_interval(prev: Vector2, cur: Vector2) -> Vector2:
	# 未放回时只扩大，不把已隐藏的区间缩回去。
	if cur.y <= cur.x and prev.y <= prev.x:
		return Vector2(1.0, 0.0)
	if prev.y <= prev.x:
		return cur
	if cur.y <= cur.x:
		return prev
	return Vector2(minf(prev.x, cur.x), maxf(prev.y, cur.y))


func gut_hide_mask(kind: String, steps: int = 48) -> PackedFloat32Array:
	var n := maxi(steps, 8)
	var out := PackedFloat32Array()
	out.resize(n)
	var wins: PackedVector4Array = gut_eaten_windows(kind)
	for i in n:
		var along := float(i) / float(n - 1)
		var eat := 0.0
		for w in wins:
			if w.z > 0.0 and w.y - w.x > 1e-6:
				var fade := w.w if w.w > 0.0 else maxf((w.y - w.x) * 0.16, 0.012)
				var k_lo := 1.0 if w.x <= 0.001 else smoothstep(w.x, w.x + fade, along)
				var k_hi := 1.0 if w.y >= 0.999 else (1.0 - smoothstep(w.y - fade, w.y, along))
				eat = maxf(eat, k_lo * k_hi * clampf(w.z, 0.0, 1.0))
		out[i] = eat
	return out


func gut_hide_amount(kind: String, steps: int = 48) -> float:
	var mask := gut_hide_mask(kind, steps)
	var acc := 0.0
	for v in mask:
		acc += v
	return acc / float(maxi(mask.size(), 1))


func is_gut_along_hidden(kind: String, along: float, thresh: float = 0.50) -> bool:
	if kind != "small_intestine" and kind != "colon":
		return false
	return _gut_eat_at(kind, along) >= thresh


func _gut_eat_at(kind: String, along: float) -> float:
	if not _gut_eat.has(kind):
		return 0.0
	var wins: PackedVector4Array = _gut_eat[kind]
	var eat := 0.0
	for w in wins:
		if w.z <= 0.0 or w.y - w.x <= 1e-6:
			continue
		var fade := w.w if w.w > 0.0 else maxf((w.y - w.x) * 0.16, 0.012)
		var k_lo := 1.0 if w.x <= 0.001 else smoothstep(w.x, w.x + fade, along)
		var k_hi := 1.0 if w.y >= 0.999 else (1.0 - smoothstep(w.y - fade, w.y, along))
		eat = maxf(eat, k_lo * k_hi * clampf(w.z, 0.0, 1.0))
	return eat


func _sample_along_hidden(kind: String, sample_along: PackedFloat32Array, i: int) -> bool:
	if sample_along.is_empty() or i < 0 or i >= sample_along.size():
		return false
	return is_gut_along_hidden(kind, sample_along[i])


func _triangle_along_hidden(kind: String, along_v: PackedFloat32Array, ia: int, ib: int, ic: int) -> bool:
	if along_v.is_empty():
		return false
	if ia < 0 or ib < 0 or ic < 0 or ia >= along_v.size() or ib >= along_v.size() or ic >= along_v.size():
		return false
	# 三个顶点都已隐藏才跳过，边界上仍可点到可见部分。
	return is_gut_along_hidden(kind, along_v[ia]) and is_gut_along_hidden(kind, along_v[ib]) and is_gut_along_hidden(kind, along_v[ic])


func gut_along_near(kind: String, world_pt: Vector3, spans: Array = []) -> float:

	_update_frame()
	var p_rest: Vector3 = (_frame.affine_inverse() * world_pt) + _navel_rest
	var rec: Dictionary = _ensure_gut_along_cache(kind)
	var P: PackedVector3Array = rec["p"]
	var A: PackedFloat32Array = rec["a"]
	if P.is_empty():
		return 0.5
	var best_d := 1e9
	var best_a := 0.5 if spans.is_empty() else float(spans[0].x)
	for i in P.size():
		if not spans.is_empty():
			var available := false
			for span in spans:
				if A[i] >= span.x and A[i] <= span.y:
					available = true
					break
			if not available:
				continue
		var d := P[i].distance_squared_to(p_rest)
		if d < best_d:
			best_d = d
			best_a = A[i]
	return clampf(best_a, 0.0, 1.0)


## 旧路径：每帧 surface_get_arrays 全网格扫描，仅用于性能对比。
func gut_along_near_uncached(kind: String, world_pt: Vector3) -> float:
	_update_frame()
	var p_rest: Vector3 = (_frame.affine_inverse() * world_pt) + _navel_rest
	var best_d := 1e9
	var best_a := 0.5
	for mi in viscera_meshes(kind):
		if mi == null or mi.mesh == null:
			continue
		var arr: Array = mi.mesh.surface_get_arrays(0)
		var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var C: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0] if arr[Mesh.ARRAY_CUSTOM0] != null else PackedFloat32Array()
		if C.is_empty():
			continue
		var stride := 4 if C.size() >= P.size() * 4 else 1
		for i in range(0, P.size(), 2):
			var d := P[i].distance_squared_to(p_rest)
			if d < best_d:
				best_d = d
				best_a = C[i * stride]
	return clampf(best_a, 0.0, 1.0)


## 0.4.51 肠段高亮（along 区间 + shader uniform，不重建网格）：kind = small_intestine / colon。
var _gut_hl := {}


func set_gut_highlight(kind: String, along_lo: float, along_hi: float) -> void:
	_gut_hl = {"kind": kind, "lo": minf(along_lo, along_hi), "hi": maxf(along_lo, along_hi)}
	_push_gut_hl()


func clear_gut_highlight() -> void:
	if _gut_hl.is_empty():
		return
	_gut_hl = {}
	_push_gut_hl()


func gut_highlight_state() -> Dictionary:
	return _gut_hl


func _push_gut_hl() -> void:
	var kind_hl := str(_gut_hl.get("kind", ""))
	var v := Vector4.ZERO
	if not _gut_hl.is_empty():
		v = Vector4(float(_gut_hl["lo"]), float(_gut_hl["hi"]), 1.0, 0.0)
	var done := {}
	for mi in organ_meshes:
		var mat := mi.material_override as ShaderMaterial if mi else null
		if mat == null:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		if kind == "colon" or kind == "small_intestine" or kind in UPPER_GI_KINDS:
			mat.set_shader_parameter("gut_hl", v if kind == kind_hl else Vector4.ZERO)
			done[mat] = true
	# 悬挂肠绳共用的小肠材质（可能是副本）：按贴图名判断小肠 / 大肠
	for m in _organ_mats:
		var sm := m as ShaderMaterial
		if sm == null or done.has(sm) or not bool(sm.get_shader_parameter("is_gut")):
			continue
		var tex = sm.get_shader_parameter("albedo_tex")
		var is_small := tex is Texture2D and str((tex as Texture2D).resource_path).find("small") >= 0
		var rope_hl := (kind_hl == "small_intestine" or kind_hl == "colon") and ((kind_hl == "small_intestine") == is_small)
		sm.set_shader_parameter("gut_hl", v if rope_hl else Vector4.ZERO)


func _apply_gut_eat() -> void:
	var empty := PackedVector4Array()
	empty.resize(4)
	for mi in organ_meshes:
		var mat := mi.material_override as ShaderMaterial if mi else null
		if mat == null:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		if kind == "colon" or kind == "small_intestine":
			mat.set_shader_parameter("gut_eat", _gut_eat[kind] if _gut_eat.has(kind) else empty)
		else:
			mat.set_shader_parameter("gut_eat", empty)


func _ray_triangle(o: Vector3, d: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var e1 := b - a
	var e2 := c - a
	var p := d.cross(e2)
	var det := e1.dot(p)
	if absf(det) < 1e-10:
		return -1.0
	var inv := 1.0 / det
	var tvec := o - a
	var u := tvec.dot(p) * inv
	if u < 0.0 or u > 1.0:
		return -1.0
	var q := tvec.cross(e1)
	var v := d.dot(q) * inv
	if v < 0.0 or u + v > 1.0:
		return -1.0
	var tt := e2.dot(q) * inv
	return tt if tt >= 0.0 else -1.0


## 与着色器 drag_offset 相同的腹部局部软位移，用来让插入器械跟着拖拽走。
func soft_offset_ab(p: Vector3) -> Vector3:
	var d := p - _drag_grab
	var s := 0.16 * 0.5
	var w := exp(-d.dot(d) / (2.0 * s * s))
	return _drag_off * w


# ------------------------------------------------------------------ public API
func reset_peristalsis() -> void:
	for k in PERI_DEFAULTS.keys():
		set(k, PERI_DEFAULTS[k])
	peristalsis_on = true


func debug_skin_xray() -> float:
	for m in _skin_mats:
		if m:
			return float(m.get_shader_parameter("xray"))
	return -1.0


## ---- 0.4.58（GB-33）内脏模式 ----

# ------------------------------------------------------------------ 0.4.60 小肠模式（真实 / 经典）
func get_si_mode() -> String:
	return si_mode


func is_si_classic() -> bool:
	return si_mode == SI_MODE_CLASSIC


func _normalize_si_mode(mode: String) -> String:
	var m := str(mode).strip_edges().to_lower()
	if m in ["classic", "经典", "class"]:
		return SI_MODE_CLASSIC
	return SI_MODE_REALISTIC


func _apply_saved_si_mode() -> void:
	var st: Node = get_tree().root.find_child("GameSettings", true, false) if get_tree() else null
	if st == null or not ("si_mode" in st):
		return
	set_si_mode(str(st.get("si_mode")), false)


## 切换小肠网格 + 路线。clear_pulls：运行时切换时清掉已扯出的肠；启动加载时传 false。
func set_si_mode(mode: String, clear_pulls: bool = true) -> void:
	var m := _normalize_si_mode(mode)
	_ensure_classic_si()
	var target: ArrayMesh = _si_mesh_classic if m == SI_MODE_CLASSIC else _si_mesh_realistic
	if m == SI_MODE_CLASSIC and target == null:
		push_warning("organs: classic SI mesh missing, keep realistic")
		m = SI_MODE_REALISTIC
		target = _si_mesh_realistic
	var mesh_same := _si_mi != null and is_instance_valid(_si_mi) and _si_mi.mesh == target
	if m == si_mode and mesh_same and (_gut_route != null and bool(_gut_route.ok)):
		return
	si_mode = m
	if _si_mi != null and is_instance_valid(_si_mi) and target != null:
		_si_mi.mesh = target
	_apply_si_mucosa()
	if clear_pulls:
		clear_gut_eaten()
		var surg := _surgery()
		if surg and surg.has_method("restore_extracted_organs"):
			surg.call("restore_extracted_organs")
	_build_gut_route()
	_tick_gut_route()


## t128u / t144u：消化道腔内黏膜（shaders/gut_mucosa.gdshaderinc；参数表 = scripts/organs/gut_mucosa_params.gd）。
## 小肠按真实 / 经典布局写（经典网格 UV 是贴图图集 → 只出皱襞）；大肠 / 胃 / 食管在建网格时写一次；其它器官 mucosa_on 保持 0。
const GutMucosaParams := preload("res://scripts/organs/gut_mucosa_params.gd")


func _apply_si_mucosa() -> void:
	if _si_mi == null or not is_instance_valid(_si_mi):
		return
	GutMucosaParams.apply(_si_mi.material_override as ShaderMaterial, "small_intestine", si_mode == SI_MODE_CLASSIC)


func _route_dict_for_si_mode() -> Dictionary:
	if not FileAccess.file_exists(GutRouteScript.ROUTE_PATH):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(GutRouteScript.ROUTE_PATH))
	if not (d is Dictionary) or not d.has("nodes"):
		return {}
	if si_mode != SI_MODE_CLASSIC:
		return d
	_ensure_classic_si()
	if _si_route_classic_nodes.is_empty():
		return d
	var out_nodes: Array = []
	var inserted := false
	for n in d["nodes"]:
		if str(n.get("m", "")) == "small_intestine":
			if not inserted:
				out_nodes.append_array(_si_route_classic_nodes)
				inserted = true
			continue
		out_nodes.append(n)
	if not inserted:
		var tmp: Array = []
		for n2 in out_nodes:
			if not inserted and str(n2.get("m", "")) == "colon":
				tmp.append_array(_si_route_classic_nodes)
				inserted = true
			tmp.append(n2)
		if not inserted:
			tmp.append_array(_si_route_classic_nodes)
		out_nodes = tmp
	var out: Dictionary = d.duplicate(true)
	out["nodes"] = out_nodes
	return out


static func _ensure_classic_si() -> void:
	if _classic_si_tried:
		return
	_classic_si_tried = true
	if FileAccess.file_exists(SI_CLASSIC_ROUTE):
		var rd = JSON.parse_string(FileAccess.get_file_as_string(SI_CLASSIC_ROUTE))
		if rd is Dictionary and rd.has("nodes"):
			_si_route_classic_nodes = rd["nodes"]
	if not FileAccess.file_exists(SI_CLASSIC_PACK):
		push_warning("organs: classic SI pack missing " + SI_CLASSIC_PACK)
		return
	var raw := FileAccess.get_file_as_bytes(SI_CLASSIC_PACK)
	if raw.is_empty():
		return
	var buf := raw.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	if buf.size() < 16 or buf.slice(0, 4).get_string_from_ascii() != "ORGN":
		push_warning("organs: bad classic SI pack")
		return
	var rd_s := func(o: int) -> Array:
		var n := buf.decode_u16(o)
		return [buf.slice(o + 2, o + 2 + n).get_string_from_utf8(), o + 2 + n]
	var off := 8
	var nb := buf.decode_u32(off)
	off += 4
	for _i in nb:
		var r: Array = rd_s.call(off)
		off = int(r[1])
	var mesh_count := buf.decode_u32(off)
	off += 4
	if mesh_count < 1:
		return
	var r1: Array = rd_s.call(off)
	off = int(r1[1])
	var r2: Array = rd_s.call(off)
	off = int(r2[1])
	off += 2  # group + tex
	off += 16  # color
	var vc := buf.decode_u32(off)
	var ic := buf.decode_u32(off + 4)
	off += 8
	var pos_f := buf.slice(off, off + vc * 12).to_float32_array()
	off += vc * 12
	var nrm_f := buf.slice(off, off + vc * 12).to_float32_array()
	off += vc * 12
	var tan_f := buf.slice(off, off + vc * 16).to_float32_array()
	off += vc * 16
	var uv_f := buf.slice(off, off + vc * 8).to_float32_array()
	off += vc * 8
	var bone_b := buf.slice(off, off + vc * 4)
	off += vc * 4
	var wt_f := buf.slice(off, off + vc * 16).to_float32_array()
	off += vc * 16
	var cust_f := buf.slice(off, off + vc * 16).to_float32_array()
	off += vc * 16
	var idx_i := buf.slice(off, off + ic * 4).to_int32_array()
	var verts := PackedVector3Array()
	verts.resize(vc)
	var nrms := PackedVector3Array()
	nrms.resize(vc)
	var uvs := PackedVector2Array()
	uvs.resize(vc)
	var bones := PackedInt32Array()
	bones.resize(vc * 4)
	for i in vc:
		var j := i * 3
		verts[i] = Vector3(pos_f[j], pos_f[j + 1], pos_f[j + 2])
		nrms[i] = Vector3(nrm_f[j], nrm_f[j + 1], nrm_f[j + 2])
		uvs[i] = Vector2(uv_f[i * 2], uv_f[i * 2 + 1])
	_scale_si_section(verts, cust_f)
	for i in vc * 4:
		bones[i] = bone_b[i]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = nrms
	arrays[Mesh.ARRAY_TANGENT] = tan_f
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = wt_f
	arrays[Mesh.ARRAY_CUSTOM0] = cust_f
	arrays[Mesh.ARRAY_INDEX] = idx_i
	var am := ArrayMesh.new()
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	_si_mesh_classic = am


func set_viscera_only(on: bool) -> void:
	if viscera_only == on:
		if on:
			_sync_viscera_only()
		return
	viscera_only = on
	refresh_clone_sleep()
	if on:
		_sync_viscera_only()
	else:
		_restore_viscera_only()
	_tick_gut_route()


func is_viscera_only() -> bool:
	return viscera_only


func _vb_shader_path(m: Material) -> String:
	if m is ShaderMaterial and (m as ShaderMaterial).shader:
		return (m as ShaderMaterial).shader.resource_path.get_file()
	return ""


## 身体表层（要在内脏模式隐藏）：皮肤 / 头发 / 头 / 眼 / 嘴 / 饰品 / 外阴 / 手术腹网 / 腹腔袋 / 断面壁 / 皮瓣 / 第一人称只投影副本。
## 内脏（organ.gdshader）、肠道路线、扯出的肠绳、工具、断面拷贝不算。
func _vb_is_body_surface(vi: VisualInstance3D) -> bool:
	var n := String(vi.name)
	if n.begins_with("Section"):
		return false
	if vi is Decal:
		return true
	var mi := vi as MeshInstance3D
	if mi == null:
		return false
	if mi in organ_meshes:
		return false
	var low := n.to_lower()
	if n.begins_with("GutRoute") or n.begins_with("Gut_") or n.begins_with("Pelvis_"):
		return false
	var shaders: Array[String] = []
	shaders.append(_vb_shader_path(mi.material_override))
	if mi.mesh:
		for i in mi.mesh.get_surface_count():
			shaders.append(_vb_shader_path(mi.get_active_material(i)))
	for s in shaders:
		if s == "organ.gdshader" or s == "gut_route.gdshader":
			return false
	for s2 in shaders:
		if s2 == "skin_xray.gdshader" or s2 == "skin_xray_fade.gdshader" or s2 == "surgery_wall.gdshader" or s2 == "vulva_soft.gdshader":
			return true
	if n.ends_with("_ShadowProxy") or n == "FlapMesh" or low.begins_with("incision"):
		return true
	if "hair" in low or "_007_" in n or "_eye" in low or "mouth" in low or "head" in low or "charm" in low:
		return true
	if "purpledress" in low or "_skin_" in low or "vulva" in low:
		return true
	return false


func _vb_roots() -> Array:
	var roots: Array = []
	if _skel:
		roots.append(_skel)
	var host := get_parent()
	if host:
		var par := host.get_parent()
		if par:
			for c in par.get_children():
				if c != host and (String(c.name).begins_with("SurgeryFlap") or c is RigidBody3D and String(c.name).findn("flap") >= 0):
					roots.append(c)
	var surg := _surgery()
	if surg:
		var fn = surg.get("flap_node")
		if fn is Node and is_instance_valid(fn) and fn not in roots:
			roots.append(fn)
	return roots


func _vb_collect() -> Array:
	var out: Array = []
	var seen := {}
	for r in _vb_roots():
		var list: Array = (r as Node).find_children("*", "VisualInstance3D", true, false)
		if r is VisualInstance3D:
			list.append(r)
		for n in list:
			var vi := n as VisualInstance3D
			if vi == null or seen.has(vi.get_instance_id()):
				continue
			seen[vi.get_instance_id()] = true
			if _vb_is_body_surface(vi):
				out.append(vi)
	return out


func _vb_is_section_camera(cam: Camera3D) -> bool:
	var sec := SECTION_LAYER_BITS
	return (int(cam.cull_mask) & ~sec) == 0


const SECTION_LAYER_BITS := (1 << 15) | (1 << 16) | (1 << 13)


func _sync_viscera_only() -> void:
	if not viscera_only:
		return
	for vi in _vb_collect():
		var id: int = vi.get_instance_id()
		if vi.layers == VISCERA_BODY_LAYER:
			continue
		_vb_saved_layers[id] = int(vi.layers)
		_vb_saved_nodes[id] = weakref(vi)
		vi.layers = VISCERA_BODY_LAYER
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	for c in tree.root.find_children("*", "Camera3D", true, false):
		var cam := c as Camera3D
		if cam == null or _vb_is_section_camera(cam):
			continue
		if (int(cam.cull_mask) & VISCERA_BODY_LAYER) != 0:
			_vb_cam_saved[cam.get_instance_id()] = weakref(cam)
			cam.cull_mask = int(cam.cull_mask) & ~VISCERA_BODY_LAYER
	for l in tree.root.find_children("*", "Light3D", true, false):
		var li := l as Light3D
		if li == null:
			continue
		if (int(li.shadow_caster_mask) & VISCERA_BODY_LAYER) != 0:
			_vb_light_saved[li.get_instance_id()] = weakref(li)
			li.shadow_caster_mask = int(li.shadow_caster_mask) & ~VISCERA_BODY_LAYER


func _restore_viscera_only() -> void:
	for id in _vb_saved_nodes.keys():
		var w: WeakRef = _vb_saved_nodes[id]
		var vi = w.get_ref() if w else null
		if vi is VisualInstance3D and is_instance_valid(vi):
			(vi as VisualInstance3D).layers = int(_vb_saved_layers[id])
	_vb_saved_nodes.clear()
	_vb_saved_layers.clear()
	for id2 in _vb_cam_saved.keys():
		var w2: WeakRef = _vb_cam_saved[id2]
		var cam = w2.get_ref() if w2 else null
		if cam is Camera3D and is_instance_valid(cam):
			(cam as Camera3D).cull_mask = int((cam as Camera3D).cull_mask) | VISCERA_BODY_LAYER
	_vb_cam_saved.clear()
	for id3 in _vb_light_saved.keys():
		var w3: WeakRef = _vb_light_saved[id3]
		var li = w3.get_ref() if w3 else null
		if li is Light3D and is_instance_valid(li):
			(li as Light3D).shadow_caster_mask = int((li as Light3D).shadow_caster_mask) | VISCERA_BODY_LAYER
	_vb_light_saved.clear()


func set_xray_enabled(on: bool) -> void:
	xray_enabled = on
	_notify_xray_changed()


func toggle_xray() -> void:
	xray_enabled = not xray_enabled
	_notify_xray_changed()


func set_xray_amount(v: float) -> void:
	xray_amount = clampf(v, 0.0, 1.0)
	_notify_xray_changed()


func _notify_xray_changed() -> void:
	refresh_clone_sleep()
	# A brief on/off within one idle frame may have no full step in between.
	if not gut_route_should_show():
		_tick_gut_route()
	if not _all_mats.is_empty():
		_push_uniforms()
	var surg := _surgery()
	if surg and surg.has_method("sync_lining_xray"):
		surg.call("sync_lining_xray")


func effective_xray() -> float:
	return xray_amount if xray_enabled else 0.0


## 手术断面 / 涂鸦等后加的 ShaderMaterial，跟上腹部柔体位移的同一套 uniform。
func register_shell_material(mat: ShaderMaterial) -> void:
	if mat not in _shell_mats:
		_shell_mats.append(mat)
	bind_skin_widths(mat)
	mat.set_shader_parameter("scope_skin", _scope_skin_last[0])
	mat.set_shader_parameter("scope_skin_n", _scope_skin_last[1])
	register_deform_material(mat)


func register_deform_material(mat: ShaderMaterial, as_skin: bool = false, source: ShaderMaterial = null) -> void:
	if mat == null:
		return
	if mat in _all_mats:
		if as_skin and mat not in _skin_mats:
			_skin_mats.append(mat)
		return
	_all_mats.append(mat)
	if as_skin:
		_skin_mats.append(mat)
		# 手术腹网可在透视关闭时复制，此时 source.next_pass 为空。
		if source and _skin_fades.has(source):
			_skin_fades[mat] = _skin_fades[source]
	_push_uniforms()
	_push_belly_uniforms()


func unregister_surgical_skin(mat: ShaderMaterial) -> void:
	_skin_fades.erase(mat)
	_skin_mats.erase(mat)
	_all_mats.erase(mat)


func _sync_xray_windows() -> void:
	_sphere_dirty = false
	var xr := effective_xray()
	var radius := xray_sphere_radius_ab()
	# fade 是同一网格的第二遍绘制。解绑后连透明队列和深度测试都不会进入。
	var show_fade := xr > 0.001 or radius > 0.001
	for base in _skin_fades:
		var target: ShaderMaterial = _skin_fades[base] if show_fade else null
		if base.next_pass != target:
			base.next_pass = target
	for m in _all_mats:
		m.set_shader_parameter("xray", xr)
		m.set_shader_parameter("xray_sphere_ab", _xray_sphere_ab)
		m.set_shader_parameter("xray_sphere_r", radius)
		m.set_shader_parameter("xray_sphere_k", _xray_sphere_k)


## 第一人称近裁球（世界坐标 + 半径，0 = 关闭）：皮肤 shader 只对隐藏头部图层的相机（第一人称主相机）丢弃。
func set_fp_clip(eye_w: Vector3, radius: float) -> void:
	for m in _skin_mats:
		m.set_shader_parameter("fp_eye_w", eye_w)
		m.set_shader_parameter("fp_clip_r", radius)


## 弹道特写局部透视球（世界坐标）。radius<=0 关闭。不改动腹部透视开关。
func set_xray_sphere_world(world_pos: Vector3, radius: float, amount: float = 1.0, needs_xray := false) -> void:
	if radius <= 0.001:
		clear_xray_sphere()
		return
	_xray_sphere_ab = _frame.affine_inverse() * world_pos
	_sphere_needs_xray = needs_xray
	_xray_sphere_r = radius
	refresh_clone_sleep()
	_xray_sphere_k = clampf(amount, 0.0, 1.0)
	_sphere_dirty = true


func xray_sphere_amount() -> float:
	return _xray_sphere_k


func xray_sphere_radius_ab() -> float:
	return 0.0 if _sphere_needs_xray and not xray_enabled else _xray_sphere_r


func debug_xray_skin_alpha_center() -> float:
	# 与 skin_xray_fade 中心透明度对齐：用于确认皮肤轮廓还在。
	var hole := clampf(_xray_sphere_k, 0.0, 1.0)
	if hole < 0.012:
		return 1.0
	var f := clampf((hole - 0.012) / (1.0 - 0.012), 0.0, 1.0)
	# fade 层：mix(0.96, 0.32, pow(f, 0.72))
	var fade := lerpf(0.96, 0.32, pow(f, 0.72))
	if hole > 0.06:
		pass
	else:
		fade *= clampf((hole - 0.012) / (0.06 - 0.012), 0.0, 1.0)
	return fade


func clear_xray_sphere() -> void:
	_xray_sphere_ab = Vector3.ZERO
	_xray_sphere_r = 0.0
	refresh_clone_sleep()
	_xray_sphere_k = 1.0
	_sphere_dirty = true


func has_xray_sphere() -> bool:
	return xray_sphere_radius_ab() > 0.001


func set_show_organs(on: bool) -> void:
	show_organs = on
	_apply_organ_visibility()


func set_interact_mode(m: String) -> void:
	if m == "bayonet_long":
		tools.set_kind("long")
		m = "bayonet"
	elif m == "bayonet_short":
		tools.set_kind("short")
		m = "bayonet"
	var entering_navel := m == "navel" and interact_mode != "navel"
	var leaving_navel := interact_mode == "navel" and m != "navel"
	interact_mode = m
	if entering_navel:
		navel_insert = 0.0
	if leaving_navel:
		navel_insert = 0.0
		navel_thrust = false
		navel_stir = false
		_navel_grab = false
	if m != "drag":
		end_drag()
	tools.set_fist_enabled(m == "fist")
	tools.set_blade_enabled(m == "bayonet")
	refresh_clone_sleep()
	if m != "fist" and m != "bayonet":
		_tool_grab = false


## 该模式是否已接入脏器互动（网页：拖拽 / 击腹 / 拳交 / 刺刀）
func mode_is_live(m: String = "") -> bool:
	var k := interact_mode if m == "" else m
	return k in ["drag", "strike", "fist", "bayonet", "bayonet_long", "bayonet_short", "navel"]


func is_tool_mode() -> bool:
	return interact_mode == "fist" or interact_mode == "bayonet" or interact_mode == "navel"


## 网页 navelInsertMorph：插入量 → {u, depth, diameter, squeeze}
static func navel_insert_morph(insert: float, ratio: float) -> Dictionary:
	var t := clampf(insert, 0.0, 1.0)
	var r := clampf(ratio, 0.0, 1.2)
	var u := 0.0 if t <= NAVEL_CONTACT_T else (t - NAVEL_CONTACT_T) / (1.0 - NAVEL_CONTACT_T)
	return {"u": u, "depth": NAVEL_DEPTH_BASE + u * r, "diameter": NAVEL_DIA_BASE + u * r * 0.5, "squeeze": u * minf(1.0, r * 0.72)}


## 插肚脐姿势：给 SoftLoco 的插入量（< 0 = 不在肚脐模式）
func navel_pose_t() -> float:
	return navel_live if interact_mode == "navel" else -1.0


## 网页 buildNavelMorph planeZ：肚脐周围 1–2.6cm 环上皮肤顶点的平均 z（相对肚脐）
func _compute_navel_plane() -> float:
	if _navel_plane_cache != null:
		return float(_navel_plane_cache)
	var nz := _navel_rest.z
	var sum := 0.0
	var cnt := 0
	for mi in skin_meshes:
		for si in mi.mesh.get_surface_count():
			var v: PackedVector3Array = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			for p in v:
				if p.z < nz - 0.04:
					continue
				var r := Vector2(p.x - _navel_rest.x, p.y - _navel_rest.y).length()
				if r > 0.01 and r < 0.026:
					sum += p.z
					cnt += 1
	var pz := (sum / cnt - nz) if cnt > 6 else 0.006
	_navel_plane_cache = pz
	return pz


## 工具模式下点击（射线：世界坐标）。返回 true = 已开始按住拖动。
## 拳交：任意命中腹部 / 下身的点击都抓住拳头（网页 FistPlay.drag）。
## 刺刀：还没选入口 → 命中腹部的点作为入口（刀悬停在体外）；已选 → 抓住刀柄推拉。
func tool_begin(origin: Vector3, dir: Vector3, cam_fwd: Vector3) -> bool:
	_update_frame()
	var inv := _frame.affine_inverse()
	if interact_mode == "fist":
		var tipw := _frame * tools.fist_tip
		var hit: Variant = ray_hit_belly(origin, dir)
		var near := _ray_point_dist(origin, dir, tipw) < 0.3
		if hit == null and not near:
			return false
		tools.set_fist_enabled(true)
		_tool_plane_n = cam_fwd.normalized()
		_tool_plane_p = tipw
		_tool_grab = true
		return true
	if interact_mode == "navel":
		var hitn: Variant = ray_hit_belly(origin, dir)
		if hitn == null and _ray_point_dist(origin, dir, _frame.origin) > 0.15:
			return false
		# 网页：过肚脐、法线 = up × 相机方向 的竖直平面；沿身体 z 的拖动量 / 0.09 = 插入量变化
		var n := Vector3.UP.cross(cam_fwd)
		n = Vector3.RIGHT if n.length_squared() < 1e-6 else n.normalized()
		_tool_plane_n = n
		_tool_plane_p = _frame.origin
		var den0 := n.dot(dir)
		var o_w := _frame.origin
		if absf(den0) > 1e-5:
			var t0 := n.dot(_frame.origin - origin) / den0
			if t0 > 0.0:
				o_w = origin + dir * t0
		_navel_o = inv * o_w
		_navel_t0 = navel_insert
		_navel_grab = true
		_tool_grab = true
		return true
	if interact_mode == "bayonet":
		tools.set_blade_enabled(true)
		if not tools.has_entry:
			var hit2: Variant = ray_hit_belly(origin, dir)
			if hit2 == null:
				return false
			var l: Vector3 = inv * (hit2 as Vector3)
			var nrm := ((l - _ellipsoid_c) / (_ellipsoid_r * _ellipsoid_r)).normalized()
			tools.blade_pick(l, nrm)
			return false
		var hw := _frame * tools.handle
		if _ray_point_dist(origin, dir, _frame * tools.entry) > 0.35 and _ray_point_dist(origin, dir, hw) > 0.2:
			return false
		_tool_plane_n = cam_fwd.normalized()
		_tool_plane_p = hw
		_tool_grab = true
		return true
	return false


func tool_drag(origin: Vector3, dir: Vector3) -> void:
	if not _tool_grab:
		return
	var den := _tool_plane_n.dot(dir)
	if absf(den) < 1e-5:
		return
	var t := _tool_plane_n.dot(_tool_plane_p - origin) / den
	if t < 0.0:
		return
	var wp := origin + dir * t
	_update_frame()
	var l := _frame.affine_inverse() * wp
	if interact_mode == "fist":
		tools.fist_drag_to(l)
	elif interact_mode == "bayonet":
		tools.blade_drag_to(l)
	elif interact_mode == "navel" and _navel_grab:
		navel_insert = clampf(_navel_t0 + (_navel_o.z - l.z) / 0.09, 0.0, 1.0)
		_navel_target = l


var _navel_target: Variant = null


func tool_end() -> void:
	_tool_grab = false
	_navel_grab = false
	_navel_target = null


func is_tool_grabbing() -> bool:
	return _tool_grab


## 测试 / HUD：直接设置深度（0..1）。拳交 = 伸入深度；刺刀 = 推入量（自动选默认入口）。
func tool_set_depth01(t: float) -> void:
	if interact_mode == "navel":
		navel_insert = clampf(t, 0.0, 1.0)
		return
	if interact_mode == "fist":
		tools.set_fist_enabled(true)
		tools.fist_set_depth01(t)
	elif interact_mode == "bayonet":
		tools.set_blade_enabled(true)
		if not tools.has_entry:
			var l := Vector3(0.0, -0.02, _profile_at(-0.02).y)
			tools.blade_pick(l, Vector3(0, 0, 1))
		tools.set_pen01(t)


func tool_depth01() -> float:
	if interact_mode == "navel":
		return navel_insert
	if interact_mode == "fist":
		return tools.fist_depth01()
	if interact_mode == "bayonet":
		return tools.pen01()
	return 0.0


func tool_release() -> void:
	tools.release_entry()
	_tool_grab = false


func arousal() -> float:
	return tools.fist_arousal


## 互动目标挑选：射线到本角色的距离（腹部椭球命中，或工具模式下靠近拳头 / 刀的位置），未命中 = INF。
func ray_pick_distance(origin: Vector3, dir: Vector3) -> float:
	if not ready_ok:
		return INF
	var hit: Variant = ray_hit_belly(origin, dir)
	var best := INF
	if hit != null:
		best = origin.distance_to(hit)
	if interact_mode == "fist" and tools.fist_enabled:
		var tw := _frame * tools.fist_tip
		if _ray_point_dist(origin, dir, tw) < 0.3:
			best = minf(best, (tw - origin).dot(dir))
	elif interact_mode == "navel" and _ray_point_dist(origin, dir, _frame.origin) < 0.15:
		best = minf(best, (_frame.origin - origin).dot(dir))
	elif interact_mode == "bayonet" and tools.has_entry:
		var ew := _frame * tools.entry
		var hw := _frame * tools.handle
		if _ray_point_dist(origin, dir, ew) < 0.35 or _ray_point_dist(origin, dir, hw) < 0.2:
			best = minf(best, (ew - origin).dot(dir))
	return best


func _ray_point_dist(o: Vector3, d: Vector3, p: Vector3) -> float:
	var t := maxf(0.0, (p - o).dot(d))
	return (o + d * t).distance_to(p)


## 分身：同步本体的显示 / 互动参数（工具参数全局共享，伤口 / 深度各自独立）
func copy_settings_from(o: Node) -> void:
	if o == null or o == self:
		return
	copy_xray_from(o)
	if show_organs != o.show_organs:
		set_show_organs(o.show_organs)
	strike_force = o.strike_force
	strike_range = o.strike_range
	strike_rebound = o.strike_rebound
	for k in PERI_DEFAULTS.keys():
		set(k, o.get(k))
	peristalsis_on = o.peristalsis_on
	var ot: InsertTools = o.tools
	for k in ["fist_bulge", "fist_spread", "fist_gut", "fist_lever", "fist_max_depth", "fist_rise", "fist_thrust", "fist_stir", "fist_thrust_speed", "fist_stir_speed", "fist_stir_radius", "bayonet_auto", "bayonet_pump"]:
		tools.set(k, ot.get(k))
	for k in ["navel_depth_ratio", "navel_thrust", "navel_stir", "navel_thrust_speed", "navel_thrust_start", "navel_stir_speed", "navel_stir_radius"]:
		set(k, o.get(k))
	if tools.bayonet_kind != ot.bayonet_kind:
		tools.set_kind(ot.bayonet_kind)
	if interact_mode != o.interact_mode:
		set_interact_mode(o.interact_mode)


## t99u：分身跟随受控角色的透视「用户设置」。阴道互动等会话临时推高的透视（meta xray_session）
## 只属于那具身体：源身体在会话中时读它保存的用户值；自己在会话中时不被覆盖。
func copy_xray_from(o: Node) -> void:
	if o == null or o == self or has_meta("xray_session"):
		return
	if xray_independent:
		return
	var on: bool = o.xray_enabled
	var amt: float = o.xray_amount
	if o.has_meta("xray_session"):
		var sv: Variant = o.get_meta("xray_session")
		if sv is Array and (sv as Array).size() >= 2:
			on = bool(sv[0])
			amt = float(sv[1])
	if on != xray_enabled or not is_equal_approx(amt, xray_amount):
		xray_enabled = on
		xray_amount = amt
		_notify_xray_changed()


var _strike_settings: Node


func _strike_setting(key: String, fallback: Variant) -> Variant:
	if not is_instance_valid(_strike_settings) and is_inside_tree():
		_strike_settings = get_tree().root.find_child("GameSettings", true, false)
	return _strike_settings.core_value(key) if _strike_settings else fallback


## Project onto the receiver's posed anterior skin once, then follow its triangle.
func strike_at(world_p: Vector3, force: float = -1.0, rng: float = -1.0) -> void:
	if not _strike_setting("belly_shockwave_enabled", true):
		return
	_update_frame()
	var anterior := _frame.basis.z
	var anchor := skin_locate(world_p + anterior * .08, -anterior, world_p, .065, true, true)
	_add_strike(anchor.get("p", world_p), force, rng, true, anchor)


func _add_strike(world_p: Vector3, force: float, rng: float, belly := false, anchor := {}) -> void:
	_update_frame()
	var f := strike_force if force < 0.0 else force
	var r := strike_range if rng < 0.0 else rng
	_waves.append({
		"p": _frame.affine_inverse() * world_p,
		"t": 0.0,
		"force": clampf(f, 0.08, 1.0),
		"range": clampf(r, 0.05, 1.0),
		"rebound": strike_rebound,
		"belly": belly,
		"anchor": anchor,
	})
	if _waves.size() > 4:
		_waves.pop_front()
	_gut_exc = minf(0.35, _gut_exc + 0.08 + f * 0.14)


func begin_drag(world_p: Vector3) -> void:
	_update_frame()
	_drag_active = true
	_drag_grab = _frame.affine_inverse() * world_p
	_drag_target = _drag_grab
	_drag_off = Vector3.ZERO
	_drag_vel = Vector3.ZERO
	_drag_prev_target = Vector3.ZERO
	_drag_depth = 0.0
	_drag_speed = 0.0
	_drag_hold = 0.0
	_drag_load = 0.0


func update_drag(world_target: Vector3) -> void:
	if not _drag_active:
		return
	_drag_target = _frame.affine_inverse() * world_target


func end_drag() -> void:
	if not _drag_active:
		return
	_drag_active = false
	if _drag_hold == 0.0:
		# A press and release can arrive between two simulation steps.
		_drag_cue = maxf(_drag_cue, 0.009)
	_drag_recoil_rate = lerpf(22.0, 12.0, _drag_load)
	var radius_sq := _drag_off.length_squared()
	if radius_sq > 0.0:
		# Keep incoming velocity while preventing the critical spring from crossing rest.
		_drag_recoil_rate = maxf(_drag_recoil_rate, -_drag_vel.dot(_drag_off) / radius_sq)
	else:
		_drag_vel = Vector3.ZERO


## R 键：清掉拖拽 / 打击形变（网页 resetSim 的腹部部分）。

func _build_organ_aabbs() -> void:
	_gut_aabb = _aabb_from_meta("guts")
	_uterus_aabb = _aabb_from_meta("uterus")


func _aabb_from_meta(key: String) -> AABB:
	if not meta.has(key):
		return AABB()
	var d: Dictionary = meta[key]
	var mn: Array = d["min"]
	var mx: Array = d["max"]
	var a := Vector3(float(mn[0]), float(mn[1]), float(mn[2])) - _navel_rest
	var b := Vector3(float(mx[0]), float(mx[1]), float(mx[2])) - _navel_rest
	return AABB(a, b - a).grow(0.008)


func _seg_aabb(o: Vector3, d: Vector3, length: float, box: AABB) -> bool:
	if box.size == Vector3.ZERO:
		return false
	# 标准 slab
	var inv := Vector3(
		1.0 / d.x if absf(d.x) > 1e-8 else 1e16,
		1.0 / d.y if absf(d.y) > 1e-8 else 1e16,
		1.0 / d.z if absf(d.z) > 1e-8 else 1e16)
	var t0 := (box.position - o) * inv
	var t1 := (box.position + box.size - o) * inv
	var tmin := maxf(0.0, maxf(minf(t0.x, t1.x), maxf(minf(t0.y, t1.y), minf(t0.z, t1.z))))
	var tmax := minf(length, minf(maxf(t0.x, t1.x), minf(maxf(t0.y, t1.y), maxf(t0.z, t1.z))))
	return tmax >= tmin


## 查询弹道是否穿过腹部 / 肠道 / 子宫（不改状态）。origin、dir 为世界坐标。
func ballistic_query(origin: Vector3, dir: Vector3, par: Dictionary = {}) -> Dictionary:
	_update_frame()
	var d := dir.normalized()
	var inv := _frame.affine_inverse()
	var o_ab: Vector3 = inv * origin
	var d_ab: Vector3 = (inv.basis * d).normalized()
	var seg := _ray_ellipsoid_ab(o_ab, d_ab)
	var out := {
		"hit": false, "gut": false, "uterus": false, "overpen": false,
		"entry": null, "exit": null, "thickness": 0.0,
		"entry_ab": Vector3.ZERO, "exit_ab": Vector3.ZERO, "dir_ab": d_ab,
	}
	if seg.is_empty():
		# 没打中腹部椭球：仍报告未击中软组织（身体圆柱由弹道层判定）
		last_ballistic = out
		return out
	var t0: float = seg["t0"]
	var t1: float = seg["t1"]
	var entry_ab: Vector3 = o_ab + d_ab * t0
	var exit_ab: Vector3 = o_ab + d_ab * t1
	var thick := t1 - t0
	out["hit"] = true
	out["entry"] = _frame * entry_ab
	out["exit"] = _frame * exit_ab
	out["entry_ab"] = entry_ab
	out["exit_ab"] = exit_ab
	out["thickness"] = thick
	out["normal_in"] = (_frame.basis * _ellipsoid_normal(entry_ab)).normalized()
	out["normal_out"] = -(_frame.basis * _ellipsoid_normal(exit_ab)).normalized()
	var path_len := thick + 0.02
	out["gut"] = _seg_aabb(entry_ab, d_ab, path_len, _gut_aabb)
	out["uterus"] = _seg_aabb(entry_ab, d_ab, path_len, _uterus_aabb)
	# 贯穿：步枪更容易；手枪看体厚；霰弹丸通常留下
	var over := float(par.get("overpen", 0.4))
	var cat := str(par.get("category", ""))
	if cat == "shotgun":
		out["overpen"] = thick < 0.10 and over > 0.2
	else:
		out["overpen"] = over >= clampf(thick / 0.32, 0.25, 1.15)
	last_ballistic = out
	return out


func _ray_ellipsoid_ab(o: Vector3, d: Vector3) -> Dictionary:
	var on := (o - _ellipsoid_c) / _ellipsoid_r
	var dn := d / _ellipsoid_r
	var a := dn.dot(dn)
	var b := 2.0 * on.dot(dn)
	var c := on.dot(on) - 1.0
	var disc := b * b - 4.0 * a * c
	if disc < 0.0 or a < 1e-9:
		return {}
	var sq := sqrt(disc)
	var t0 := (-b - sq) / (2.0 * a)
	var t1 := (-b + sq) / (2.0 * a)
	if t1 < t0:
		var tmp := t0
		t0 = t1
		t1 = tmp
	if t1 < 0.0:
		return {}
	if t0 < 0.0:
		t0 = 0.0
	return {"t0": t0, "t1": t1}


func _ellipsoid_normal(p_ab: Vector3) -> Vector3:
	var q := (p_ab - _ellipsoid_c) / _ellipsoid_r
	return (q / _ellipsoid_r).normalized()


## 施加第一层弹道毁伤：创口贴花、通道、冲击波、肠道/子宫发红与撕裂。
func apply_ballistic_hit(origin: Vector3, dir: Vector3, par: Dictionary = {}, pre: Dictionary = {}) -> Dictionary:
	var info: Dictionary = pre if not pre.is_empty() else ballistic_query(origin, dir, par)
	if not bool(info.get("hit", false)):
		# 打在身上但不在腹部：仍给一次弱冲击（若有世界命中点）
		if origin != Vector3.ZERO:
			_add_strike(origin, clampf(float(par.get("impulse", 0.3)) * 0.45, 0.12, 0.4), 0.16)
			# t204u：胸 / 背 / 四肢等非腹部皮肤命中没有网格弹孔，补皮肤弹孔贴图（origin = 命中点沿弹道后退 5 cm）
			if origin.is_finite() and dir.length_squared() > 1e-8 and BellyLeakScript.ammo_leaves_wall_hole(par):
				var dd := dir.normalized()
				var esize := clampf(0.046 + float(par.get("energy", 0.5)) * 0.028, 0.048, 0.075)
				add_skin_bullet_mark(origin, dd, origin + dd * 0.05, esize)
		last_ballistic = info
		return info
	var energy := float(par.get("energy", 0.5))
	var impulse := float(par.get("impulse", 0.5))
	var entry_ab: Vector3 = info["entry_ab"]
	var exit_ab: Vector3 = info["exit_ab"]
	var d_ab: Vector3 = info["dir_ab"]
	var thick: float = info["thickness"]
	var rad := clampf(0.0045 + energy * 0.007, 0.005, 0.014)
	var wsize := clampf(0.012 + energy * 0.018, 0.014, 0.032)
	var n_in: Vector3 = info.get("normal_in", -d_ab)
	var d_w := dir.normalized() if dir.length_squared() > 1e-8 else Vector3.FORWARD
	var msize := clampf(0.052 + energy * 0.03, 0.055, 0.085)   # t204u 皮肤弹孔贴图边长
	# 腹部优先打真实网格柱状弹孔（去掉圆心皮瓣）；打不成的位置仍用旧贴花。
	var punched := {"entry": false, "exit": false}
	var host := get_parent()
	if host and host.has_method("get_surgery"):
		var surg: Node = host.call("get_surgery")
		if surg and surg.has_method("apply_bullet_hit"):
			var r: Variant = surg.call("apply_bullet_hit", info, par)
			if r is Dictionary:
				punched = r
	if not bool(punched.get("entry", false)):
		# t204u：没冲出真实网格弹孔 → 贴皮肤弹孔贴图（原来是刺刀伤口样式的贴花）

		var ew: Vector3 = info["entry"]
		add_skin_bullet_mark(ew - d_w * 0.3, d_w, ew, msize)
	if bool(info.get("overpen", false)) and not bool(punched.get("exit", false)):
		var n_out: Vector3 = info.get("normal_out", d_ab)
		var xw: Vector3 = info["exit"]
		add_skin_bullet_mark(xw + d_w * 0.3, -d_w, xw, msize * 1.15, true)
	_ball_ch.append({"a": entry_ab, "d": d_ab, "len": thick, "rad": rad})
	while _ball_ch.size() > BALL_MAX:
		_ball_ch.pop_front()
	_add_strike(info["entry"], clampf(impulse, 0.16, 1.0), clampf(0.14 + impulse * 0.16, 0.14, 0.36))
	# 沿通道再推一下脏器（步枪更明显）
	var leak_segs := {}
	if bool(info.get("gut", false)) or bool(info.get("uterus", false)):
		var mid: Vector3 = info["entry"].lerp(info["exit"], 0.5)
		_add_strike(mid, clampf(impulse * 0.7, 0.14, 0.85), clampf(0.1 + impulse * 0.1, 0.1, 0.28))
		var dmg := clampf(0.28 + energy * 0.55, 0.3, 1.0)
		var steps := maxi(2, int(thick / 0.03))
		var hit_seg_ids := {}
		for i in steps + 1:
			var t := float(i) / float(steps)
			var p: Vector3 = entry_ab.lerp(exit_ab, t)
			var hit_o := (bool(info["gut"]) and _gut_aabb.grow(0.01).has_point(p)) or (bool(info["uterus"]) and _uterus_aabb.grow(0.01).has_point(p))
			if hit_o:
				tools.add_damage(p, dmg)
				if bool(info["gut"]):
					var sid := gut_segment_id_at_world(_frame * p)
					if sid >= 0:
						hit_seg_ids[sid] = true
		if bool(info["gut"]) and not hit_seg_ids.is_empty():
			var gp = gut_physics()
			var bamt := clampf(22.0 + energy * 28.0, 25.0, 55.0)
			for sid2 in hit_seg_ids.keys():
				gp.apply_bullet(int(sid2), bamt)
			leak_segs = hit_seg_ids
			_refresh_gut_damage_visuals()
	_register_ballistic_leak(info, par, leak_segs)
	last_ballistic = info
	return info



func _surgery() -> Node:
	var host := get_parent()
	if host and host.has_method("get_surgery"):
		return host.call("get_surgery")
	return null


func navel_blush_weight(ab: Vector3) -> float:
	if navel_blush <= 0.001:
		return 0.0
	var r := Vector2(ab.x, ab.y).length()
	var k := 1.0 - smoothstep(0.016, 0.068, r)
	k *= smoothstep(-0.025, 0.008, ab.z)
	return clampf(navel_blush * k, 0.0, 1.0)


func _apply_puncture_hole(world_p: Vector3, world_dir: Vector3, radius: float, slit_dir_world := Vector3.ZERO, slit_aspect := 1.0) -> bool:
	var surg := _surgery()
	if surg == null or not surg.has_method("apply_puncture_hole"):
		return false
	return bool(surg.call("apply_puncture_hole", world_p, world_dir, radius, slit_dir_world, slit_aspect))


func _pierce_navel(point := _frame.origin, direction := -_frame.basis.z) -> bool:
	if navel_pierced:
		return false
	navel_pierced = true
	navel_insert = 0.0
	navel_live = 0.0
	_navel_grab = false
	_navel_deep_t = 0.0
	var n := direction
	if n.length_squared() < 1e-8:
		n = Vector3(0, 0, -1)
	return _apply_puncture_hole(point, n.normalized(), NAVEL_PIERCE_R)


func debug_navel_hold_at_depth(t: float, seconds: float) -> void:
	set_interact_mode("navel")
	navel_insert = clampf(t, 0.0, 1.0)
	_navel_deep_t = maxf(0.0, seconds)


func reset_interaction() -> void:
	_drag_active = false
	_drag_off = Vector3.ZERO
	_drag_vel = Vector3.ZERO
	if _drag_cue > 0.0 and face_expression:
		face_expression.react_hit(0.0, true)
	_drag_cue = 0.0
	_waves.clear()
	_tool_grab = false
	tools.fist_reset()
	tools.release_entry()
	tools.clear_marks()
	clear_skin_bullet_marks()
	_ball_ch.clear()
	last_ballistic = {}
	clear_cinematic_jello()
	_reset_fist_soft(true)
	gut_health = 0.0
	navel_insert = 0.0
	navel_live = 0.0
	_navel_grab = false
	navel_blush = 0.0
	navel_pierced = false
	_navel_deep_t = 0.0
	_blade_entry_cut = false
	_blade_exit_cut = false
	# 0.4.12：「复原」同时让子宫脱垂完全回位。
	if _prolapse != null and is_instance_valid(_prolapse):
		_prolapse.call("reset")
	clear_canal_dilate()
	clear_uterus_ball()
	clear_canal_stir()
	clear_uterus_straighten()
	clear_speculum_deform()
	clear_belly_leaks()
	if _rectal_jet:
		_rectal_jet.hide()
		_rectal_jet.material_override.set_shader_parameter("intensity", 0.0)
	clear_belly_hernia()


func is_dragging() -> bool:
	return _drag_active


func drag_grab_world() -> Vector3:
	return _frame * _drag_grab


func drag_offset_length() -> float:
	return _drag_off.length()


func active_waves() -> int:
	return _waves.size()


## 网页 strike 波对一个 ab-local 点的位移（用于自检）
func debug_strike_displacement(local_p: Vector3) -> float:
	var q := local_p
	for w in _waves:
		var t: float = w["t"]
		var force: float = w["force"]
		var rng: float = w["range"]
		var reb: float = w["rebound"]
		var p0: Vector3 = w["p"]
		var rec := 1.05 + (1.0 - clampf(reb, 0.0, 1.0)) * 2.4
		var decay := 0.28 + reb * 0.85
		var dx := q.x - p0.x
		var dy := q.y - p0.y
		var r := sqrt(dx * dx + dy * dy)
		var span := 0.055 + rng * 0.13
		var ring_r := t * (0.18 + rng * 0.15)
		var width := 0.03 + rng * 0.024
		var life := maxf(0.0, 1.0 - t / rec)
		var fade := life * life * (3.0 - 2.0 * life)
		var rr := (r - ring_r) / width
		var ring := exp(-rr * rr)
		var hole := exp(-(r * r) / (span * span * 0.55)) * exp(-t * decay)
		var amp := force * fade
		var inv := 0.0 if r < 1e-4 else 1.0 / r
		var push := amp * (0.03 * ring + 0.026 * hole)
		var crush := amp * (0.062 * hole + 0.018 * ring)
		q.x += dx * inv * push
		q.y += dy * inv * push * 0.7
		q.z -= crush
	return (q - local_p).length()


func set_cinematic_jello(world_entry: Vector3, world_exit: Vector3, world_dir: Vector3, progress: float, radius: float = 0.011, settle: float = 0.0, strength: float = 0.38) -> void:
	# 从世界空间写入特写果冻通道。progress=0 刚入体，1 已穿出；settle 在停留阶段 0→1。
	# 强度默认 0.38（8018f6e 为 1.0 / 半径 0.016），减轻气球般鼓胀，仍保留通道挤开与回弹。
	if not world_entry.is_finite() or not world_dir.is_finite():
		return
	_update_frame()
	var inv := _frame.affine_inverse()
	var a: Vector3 = inv * world_entry
	var d: Vector3 = (inv.basis * world_dir)
	if d.length_squared() < 1e-10:
		if world_exit.is_finite():
			d = inv * world_exit - a
	if d.length_squared() < 1e-10:
		d = Vector3(0, 0, 1)
	d = d.normalized()
	var tot := 0.22
	if world_exit.is_finite():
		tot = maxf(0.06, (inv * world_exit - a).length())
	var u := clampf(progress, 0.0, 1.2)
	var reach := tot * u
	var age := float(_jello.get("age", 0.0)) if not _jello.is_empty() else 0.0
	_jello = {
		"a": a,
		"d": d,
		"reach": reach,
		"rad": maxf(radius, 0.007),
		"strength": clampf(strength, 0.0, 1.0),
		"settle": clampf(settle, 0.0, 1.0),
		"age": age,
		"tot": tot,
	}
	_ball_travel = maxf(reach, 0.0)
	_push_uniforms()


func advance_cinematic_jello(wall_dt: float) -> void:
	if _jello.is_empty():
		return
	_jello["age"] = float(_jello.get("age", 0.0)) + maxf(wall_dt, 0.0)
	_push_uniforms()


func clear_cinematic_jello() -> void:
	_jello.clear()
	_ball_travel = 99.0
	if ready_ok:
		_push_uniforms()


func is_jello_active() -> bool:
	return not _jello.is_empty() and float(_jello.get("strength", 0.0)) > 0.0


func jello_debug() -> Dictionary:
	var out := {
		"active": is_jello_active(),
		"reach": float(_jello.get("reach", 0.0)),
		"tot": float(_jello.get("tot", 0.0)),
		"settle": float(_jello.get("settle", 0.0)),
		"age": float(_jello.get("age", 0.0)),
		"rad": float(_jello.get("rad", 0.0)),
		"strength": float(_jello.get("strength", 0.0)),
		"ball_travel": _ball_travel,
		"a": _jello.get("a", Vector3.ZERO),
		"d": _jello.get("d", Vector3.ZERO),
	}
	return out


## 与 shader jello_offset 对齐的 CPU 位移长度，供特写自检。
func debug_jello_displacement(local_p: Vector3) -> float:
	if _jello.is_empty() or float(_jello.get("strength", 0.0)) <= 1e-5:
		return 0.0
	var a: Vector3 = _jello.get("a", Vector3.ZERO)
	var d: Vector3 = _jello.get("d", Vector3(0, 0, 1))
	if d.length_squared() < 1e-10:
		return 0.0
	d = d.normalized()
	var reach := float(_jello.get("reach", 0.0))
	var rad := maxf(float(_jello.get("rad", 0.011)), 0.007)
	var settle := clampf(float(_jello.get("settle", 0.0)), 0.0, 1.0)
	var age := float(_jello.get("age", 0.0))
	var strength := float(_jello.get("strength", 0.38))
	var v: Vector3 = local_p - a
	var s := v.dot(d)
	if s < -rad * 0.8 or s > reach + rad * 1.15:
		return 0.0
	var t := clampf(s, 0.0, maxf(reach, 0.0))
	var radial: Vector3 = v - d * t
	var dist := radial.length()
	var infl := rad * (3.2 + (1.0 - settle) * 1.2)
	if dist > infl:
		return 0.0
	var nrm := radial / dist if dist > 1e-5 else Vector3(1, 0, 0)
	var shaft := exp(-dist * dist / (rad * rad * 10.0))
	var tip := exp(-((s - reach) * (s - reach)) / (rad * rad * 6.5))
	var wob := 1.0 + (1.0 - settle) * 0.10 * sin(age * 7.2 + dist * 20.0 + s * 11.0)
	wob += settle * 0.04 * sin(age * 3.1 + s * 8.0)
	var live := 1.0 - settle * 0.55
	var k := strength * shaft * live * wob
	var o: Vector3 = nrm * (rad * 1.05 * k + rad * 1.15 * tip * (1.0 - settle) * strength)
	o += d * tip * rad * 0.35 * (1.0 - settle) * strength
	return o.length()


## 校验用：冲击环 / 拖拽标记在腹部局部平面内的半轴长（世界米）
func debug_fx_axes() -> Dictionary:
	var out := {}
	for pair in [["ring", _ring], ["poke", _poke]]:
		var mi: MeshInstance3D = pair[1]
		var bb := mi.global_transform.basis
		out[pair[0]] = Vector3((bb * Vector3.RIGHT).length(), (bb * Vector3.UP).length(), (_frame.basis.z.dot((bb * Vector3.RIGHT).normalized())))
	return out


func navel_world() -> Vector3:
	return _frame.origin


func abdomen_frame() -> Transform3D:
	return _frame


## 射线 vs 腹部椭球（ab-local），命中返回世界坐标点，否则返回 null
## 把世界点投到腹壁皮肤（椭球外表面）上。体内的内脏点会沿前向或径向推到腹前表面。
func project_skin(world_p: Vector3) -> Vector3:
	_update_frame()
	var ab: Vector3 = _frame.affine_inverse() * world_p
	var c := _ellipsoid_c
	var r := _ellipsoid_r
	# 腹前表面：在相近的左右/高度上取椭球 +Z 一侧，避免捂到体内或后腰。
	var qx := (ab.x - c.x) / maxf(r.x, 1e-4)
	var qy := (ab.y - c.y) / maxf(r.y, 1e-4)
	qx = clampf(qx, -0.85, 0.85)
	qy = clampf(qy, -0.85, 0.85)
	var rem := 1.0 - qx * qx - qy * qy
	var qz := sqrt(maxf(rem, 0.04))
	var skin_ab := Vector3(c.x + qx * r.x, c.y + qy * r.y, c.z + qz * r.z)
	# 再沿法线向外 1.2cm，让手按在表皮而不是贴进网格。
	var n_ab := _ellipsoid_normal(skin_ab)
	if n_ab.dot(Vector3(0, 0, 1)) < 0.0:
		n_ab.z = absf(n_ab.z)
		if n_ab.length_squared() > 1e-8:
			n_ab = n_ab.normalized()
	var world: Vector3 = _frame * (skin_ab + n_ab * 0.012)
	return world


func ray_hit_belly(origin: Vector3, dir: Vector3) -> Variant:
	_update_frame()
	var inv := _frame.affine_inverse()
	var o := inv * origin - _ellipsoid_c
	var d := inv.basis * dir
	var on := o / _ellipsoid_r
	var dn := d / _ellipsoid_r
	var a := dn.dot(dn)
	var b := 2.0 * on.dot(dn)
	var c := on.dot(on) - 1.0
	var disc := b * b - 4.0 * a * c
	if disc < 0.0 or a < 1e-9:
		return null
	var sq := sqrt(disc)
	var t := (-b - sq) / (2.0 * a)
	if t < 0.0:
		t = (-b + sq) / (2.0 * a)
	if t < 0.0:
		return null
	return origin + dir * t


func debug_snapshot() -> Dictionary:
	return {
		"ready": ready_ok,
		"xray": effective_xray(),
		"xray_enabled": xray_enabled,
		"organs": organ_meshes.size(),
		"skin": skin_meshes.size(),
		"waves": _waves.size(),
		"drag_off": _drag_off.length(),
		"gut_exc": _gut_exc,
		"navel_w": _frame.origin,
		"mode": interact_mode,
		"fist_depth": tools.fist_depth,
		"blade_pen": tools.penetration,
		"punctured": tools.punctured,
		"wounds": tools.wounds.size(),
		"damage": tools.damage.size(),
		"navel_insert": navel_insert,
		"navel_blush": navel_blush,
		"navel_pierced": navel_pierced,
		"navel_live": navel_live,
		"navel_plane_z": _navel_plane_z,
		"fist_colon_open": _rod_tip_s + (0.01 if _rod_reach_s > 0.02 else 0.0),
		"fist_uterus_off": _uter_off.length(),
	}


# ------------------------------------------------------------------ frame
# Finish one full frame after effects end so their last uniforms and props clear.
var _idle_ready := false


func _can_pause_organs() -> bool:
	if clone_surgery or _warm_stage < 3 or not _strike_setting("organ_idle_pause", true):
		return false
	if _needs_organ_updates(_surgery()) or _pair_pose_active or _pair_pose_dirty or _sphere_dirty:
		return false
	if is_jello_active() or not _stomp_dent.is_empty() or _drag_off != Vector3.ZERO or _drag_vel != Vector3.ZERO \
			or _drag_cue > .0001 or _tool_grab or tools.fist_arousal > .001 or navel_blush > .001 \
			or _canal_stretch_on > 0. or _uterus_phys_on > 0. or _uter_belly_over_s > .00001:
		return false
	if not belly_leak.holes.is_empty() or belly_leak.surgery_open or belly_leak.leak_weight > 0. \
			or belly_hernia.armed or not _gut_tears.is_empty() or _spasm_pushed or gut_deform_active():
		return false
	return (_gut_physics != null and _gut_physics.ok and _gut_phys_rev == _gut_physics.segments.revision
		and _gut_physics.can_pause_empty())


func _process(delta: float) -> void:
	refresh_clone_sleep()
	if clone_sleeping:
		# 交互命中仍需要最新腹部坐标系。
		_update_frame()
		return
	step(delta, true)


func _physics_process(_delta: float) -> void:
	var perf_start := Time.get_ticks_usec() if PerfMetrics.enabled else -1
	# 物理步之后再刷新一次，保证尸体透视窗跟上布娃娃骨骼。
	if ready_ok and frozen and not clone_sleeping:
		_update_frame()
		_push_uniforms()
	if perf_start >= 0:
		PerfMetrics.finish_timing("organ_rig", perf_start)


func step(delta: float, allow_pause := false) -> void:
	var perf_start := Time.get_ticks_usec() if PerfMetrics.enabled else -1
	var t0 := Time.get_ticks_usec()
	if not ready_ok:
		last_step_usec = 0
		if perf_start >= 0:
			PerfMetrics.finish_timing("organ_rig", perf_start)
		return
	var dt := minf(delta, 0.05)
	if _warm_stage < 3:
		_prewarm_skin_step()
	_tick_dilate_recoil(dt)
	if not _paired_fist:
		_tick_anus(dt)
	sync_cervix_canal()
	if frozen:
		_idle_ready = false
		_apply_organ_visibility()
		_update_frame()
		_update_fx()
		_push_uniforms()
		_update_props()
		_update_skin_bullet_marks()
		_update_frame()
		_step_belly(dt, delta)
		sensation.step(delta, self)
		_sync_belly_leak_fx()
		_tick_gut_route()
		_sync_gut_balloons()
		if viscera_only:
			_sync_viscera_only()
		last_step_usec = int(Time.get_ticks_usec() - t0)
		if perf_start >= 0:
			PerfMetrics.finish_timing("organ_rig", perf_start)
		return
	_time += dt
	if not _waves.is_empty():
		var alive: Array = []
		var speed := float(_strike_setting("belly_shockwave_speed", 1.8))
		var enabled := bool(_strike_setting("belly_shockwave_enabled", true))
		for w in _waves:
			var belly: bool = w.get("belly", false)
			if belly and not enabled:
				continue
			w["t"] = float(w["t"]) + dt * (speed if belly else 1.0)
			if float(w["t"]) < STRIKE_LIFE:
				alive.append(w)
		_waves = alive
	_gut_exc += (0.0 - _gut_exc) * (1.0 - exp(-0.42 * dt))
	var s_eff := clampf(gut_speed * (1.0 + _gut_exc * 0.3), 0.0, 1.0)
	# t206u：电击后全局蠕动时钟加快（×(1 + 1.2·最强电击增强)，指数衰减回 1）
	_peri_clock += Vector3(0.03 + s_eff * 0.2, 0.45 + s_eff * 0.9, 0.25 + s_eff * 0.5) * dt * (1.0 + 1.2 * _shock_peri_boost())
	# Keep the hit frame, clocks and sensation live even when hidden.
	var idle := allow_pause and _can_pause_organs()
	var pause := idle and _idle_ready
	_idle_ready = idle
	if pause:
		_update_frame()
		sensation.step(delta, self)
		last_step_usec = int(Time.get_ticks_usec() - t0)
		if perf_start >= 0:
			PerfMetrics.finish_timing("organ_rig", perf_start)
		return
	_step_gut_physics(dt)
	_push_gut_spasm(dt)
	_step_belly_leak(dt)
	_update_frame()   # t195u：颤动用本帧最新的躯干参考系（和皮肤同帧），不再读上一帧
	_step_belly(dt, delta)
	_sync_belly_leak_fx()
	_step_belly_hernia(dt)
	_sync_gut_balloons()
	_step_drag(dt)
	_step_tools(dt)
	_step_navel(dt)
	sensation.step(delta, self)
	_apply_organ_visibility()
	_update_frame()
	if not _pair_pose_active:
		_update_fx()
		if not _paired_fist:
			_push_uniforms()
	_update_props()
	_update_skin_bullet_marks()
	if not _pair_pose_active:
		_tick_gut_route()
	if viscera_only:
		_sync_viscera_only()
	last_step_usec = int(Time.get_ticks_usec() - t0)
	if perf_start >= 0:
		PerfMetrics.finish_timing("organ_rig", perf_start)


## t205u 首枪预热：皮肤网格的顶点 / 权重 / 索引缓存（surface_get_arrays 整网读取）和 16 个弹孔贴图节点 + 材质 + 贴图，
## 原来都在第一次中弹那一帧才建（实测首次 skin_locate 72 ms vs 之后 13 ms）。就绪后每帧只做一步，分 3 帧摊平，节点保持隐藏。
var _warm_stage := 0


func _prewarm_skin_step() -> void:
	var st := _warm_stage
	_warm_stage += 1
	if st < 2:
		if st < skin_meshes.size():
			var mi := skin_meshes[st]
			if mi != null and is_instance_valid(mi) and mi.mesh != null:
				_skin_source(mi)
				_skin_tris(mi)
	else:
		var layers := 1
		for smi in skin_meshes:
			if smi != null and is_instance_valid(smi):
				layers = smi.layers
				break
		skin_marks.ensure_nodes(_skel if _skel else self, layers)


## 网页 figure.tsx 每帧肚脐段：自动抽插（thrust）/ 搅动（stir）
func _step_navel(dt: float) -> void:
	var play := interact_mode == "navel"
	var t := navel_insert
	var sx := 0.0
	var sy := 0.0
	if play and not _navel_grab:
		if navel_thrust:
			if not _navel_thrust_on:
				_navel_thrust_phase = PI
			_navel_thrust_on = true
			_navel_thrust_phase += dt * (0.55 + navel_thrust_speed * 2.2)
			var wave := 0.5 - 0.5 * cos(_navel_thrust_phase)
			var start := clampf(navel_thrust_start, 0.0, 0.98)
			var deep := t if t > start + 0.04 else 1.0
			t = start + (deep - start) * wave
		else:
			_navel_thrust_on = false
		if navel_stir:
			_navel_stir_phase += dt * (0.45 + navel_stir_speed * 2.5)
			var u0: float = navel_insert_morph(t, navel_depth_ratio)["u"]
			var r := (0.004 + navel_stir_radius * 0.014) * u0
			sx = cos(_navel_stir_phase) * r
			sy = sin(_navel_stir_phase) * r
		else:
			_navel_stir_phase = 0.0
	elif not play:
		_navel_thrust_phase = 0.0
		_navel_stir_phase = 0.0
	if navel_pierced:
		play = false
		t = 0.0
		sx = 0.0
		sy = 0.0
		_navel_grab = false
	navel_live = t if play else 0.0
	navel_stir_off = Vector2(sx, sy)
	var want_blush := 0.0
	if play and navel_live > 0.08:
		want_blush = smoothstep(0.08, 0.55, navel_live)
	var blush_k := 5.0 if want_blush > navel_blush else 1.7
	navel_blush += (want_blush - navel_blush) * (1.0 - exp(-blush_k * dt))
	if play and not navel_pierced and navel_live >= 0.98:
		_navel_deep_t += dt
		if _navel_deep_t >= NAVEL_PIERCE_HOLD:
			_pierce_navel()
	else:
		_navel_deep_t = 0.0
	if secondary != null and play and navel_live > NAVEL_CONTACT_T:
		var u1: float = navel_insert_morph(navel_live, navel_depth_ratio)["u"]
		secondary.set("breath_boost", maxf(float(secondary.get("breath_boost")), u1 * 0.4))


var _paired_fist := false
var _pair_dirty := false
var _pair_pose_active := false
var _pair_pose_dirty := false
var _saved_entry: Vector3


# Pair clips write their render pose after the normal organ step. Defer its
# frame-dependent material writes, including the first frame after release.
func set_pair_render_pose(active: bool) -> void:
	_pair_pose_active = active
	_pair_pose_dirty = true
	_ensure_flush_node()


# A straight pelvic axis can pass behind the abdominal frame in reclined
# poses. Transfer deep pressure to the anterior wall without steering the rod.
func _fist_bulge_params() -> Array:
	var params: Array = tools.fist_bulge_params()
	if _paired_fist and tools.fist_enabled:
		var bulge: Vector4 = params[0]
		bulge.z = maxf(bulge.z,.063*smoothstep(.075,.263,tools.fist_depth))
		params[0] = bulge
	return params


func begin_pair_fist() -> void:
	_saved_entry = tools.anus
	_paired_fist = true
	tools.fist_reset()
	_reset_fist_soft()


# The solved palm is the fist centre. Use the same local rod, soft response
# and material path as the handheld tool, without its autonomous motion.
func drive_pair_fist(axis: Vector3, depth: float, dt: float) -> void:
	tools.set_fist_enabled(depth>.012)
	tools.anus = anus_origin_ab()
	tools.fist_dir = (_frame.basis.inverse()*axis).normalized()
	tools.fist_depth = minf(depth,tools._reach())
	tools.fist_tip = tools.anus + tools.fist_dir*(tools.fist_depth-.045)
	var radii := tools.fist_physical_radii()
	set_anus_insert(depth-.045,radii.x,radii.y,smoothstep(.012,.046,depth))
	_tick_anus(dt)
	_step_fist_soft(dt)
	_pair_dirty = true


func end_pair_fist() -> void:
	_paired_fist = false
	tools.anus = _saved_entry
	tools.set_fist_enabled(false)
	tools.fist_reset()
	if interact_mode!="fist":
		tools.fist_depth = 0.
	_rod_dir_s = Vector3.UP
	_uter_tilt_ax = Vector3.RIGHT
	_reset_fist_soft()
	set_anus_insert(0,0,0,0)
	_anus_open = 0.
	_anus_open_v = 0.
	_tick_anus(0.)
	_update_frame()
	_pair_dirty = false
	_push_uniforms()
	tools.set_fist_enabled(interact_mode=="fist")


func _step_tools(dt: float) -> void:
	if not _paired_fist:
		tools.fist_step(dt)
	var gut := clampf(tools.fist_gut, 0.0, 2.0)
	tools.blade_step(dt, _tool_grab, gut)
	if not _paired_fist:
		_step_fist_soft(dt)
	if tools.puncture_event:
		tools.puncture_event = false
		# 网页 puncture：一次无圆环的冲击 + 肠道兴奋
		_waves.append({"p": tools.entry, "t": 0.0, "force": 0.45, "range": 0.22, "rebound": strike_rebound, "ring": false})
		if _waves.size() > 4:
			_waves.pop_front()
		_gut_exc = minf(0.35, _gut_exc + 0.12)
		if not _blade_entry_cut:
			_blade_entry_cut = _apply_puncture_hole(_frame * tools.entry, (_frame.basis * tools.blade_dir).normalized(), 0.016 if tools.bayonet_kind == "long" else 0.018, (_frame * tools.blade_xform()).basis.z, 4.0)
	if tools.punctured and not _blade_exit_cut and bool(tools.get("_back_spawned")):
		var ex: Variant = tools.get("_exit")
		if ex is Dictionary and not (ex as Dictionary).is_empty() and (ex as Dictionary).has("p"):
			var ep: Vector3 = (ex as Dictionary)["p"]
			var en: Vector3 = (ex as Dictionary).get("n", Vector3(0, 0, -1))
			_blade_exit_cut = _apply_puncture_hole(_frame * ep, (_frame.basis * en).normalized(), 0.014, (_frame * tools.blade_xform()).basis.z, 4.0)
	if tools.auto_released:
		tools.auto_released = false
	var h := 0.0
	for d in tools.damage:
		h += (d as Vector4).w
	gut_health = clampf(h / 6.0, 0.0, 1.0)
	if tools.fist_enabled and tools.fist_depth > 0.03:
		_gut_exc = maxf(_gut_exc, tools.fist_arousal * 0.3)
	if secondary != null and tools.fist_arousal > 0.01:
		secondary.set("breath_boost", maxf(float(secondary.get("breath_boost")), clampf(tools.fist_arousal * 0.9, 0.0, 1.0)))


func _step_drag(dt: float) -> void:
	if dt <= 0.0:
		return
	var want_cue := 0.0
	if _drag_active:
		var target := (_drag_target - _drag_grab).limit_length(DRAG_LIMIT)
		_drag_depth = clampf(target.length() / DRAG_LIMIT, 0.0, 1.0)
		_drag_speed = lerpf(_drag_speed, target.distance_to(_drag_prev_target) / dt, 1.0 - exp(-18.0 * dt))
		_drag_prev_target = target
		_drag_hold += dt
		var held := smoothstep(0.12, 0.9, _drag_hold)
		var fast := smoothstep(0.10, 0.65, _drag_speed)
		_drag_load = lerpf(_drag_load, _drag_depth * lerpf(0.38, 1.0, held), 1.0 - exp(-8.0 * dt))
		_drag_stiffness = 195.0 + 185.0 * _drag_depth * _drag_depth + 55.0 * held * _drag_depth
		var zeta := 1.0 + 0.22 * _drag_depth + 0.36 * fast
		_drag_damping = 2.0 * sqrt(_drag_stiffness) * zeta
		var h := dt * 0.25
		for _i in 4:
			_drag_vel += ((target - _drag_off) * _drag_stiffness - _drag_vel * _drag_damping) * h
			_drag_off += _drag_vel * h
		want_cue = 0.035 + _drag_depth * (0.30 + 0.37 * held + 0.25 * fast)
	elif _drag_off != Vector3.ZERO:
		# Exact critically damped step, including the velocity at the moment of release.
		var rate := _drag_recoil_rate
		var transient := (_drag_vel + rate * _drag_off) * dt
		var decay := exp(-rate * dt)
		_drag_off = (_drag_off + transient) * decay
		_drag_vel = (_drag_vel - rate * transient) * decay
		if _drag_off.length_squared() < 1e-10 and _drag_vel.length_squared() < 1e-8:
			_drag_off = Vector3.ZERO
			_drag_vel = Vector3.ZERO
	if _drag_off.length_squared() > DRAG_LIMIT * DRAG_LIMIT:
		var outward := _drag_off.normalized()
		_drag_off = outward * DRAG_LIMIT
		_drag_vel -= outward * maxf(0.0, _drag_vel.dot(outward))
	if want_cue > 0.0 or _drag_cue > 0.0:
		var cue_rate := 15.0 if want_cue > _drag_cue else lerpf(12.0, 5.0, _drag_load)
		_drag_cue = lerpf(_drag_cue, want_cue, 1.0 - exp(-cue_rate * dt))
		if want_cue == 0.0 and _drag_cue < 0.0001:
			_drag_cue = 0.0
		var boost := _drag_cue * 0.48
		if secondary and boost > secondary.breath_boost:
			secondary.set_breath_boost(boost)
		if face_expression:
			face_expression.react_hit(_drag_cue, true)


func _reset_fist_soft(snap: bool = true) -> void:
	_rod_reach_s = 0.0
	_rod_tip_s = 0.0
	_rod_shaft_s = 0.0
	_rod_mix_s = 0.0
	_uter_off = Vector3.ZERO
	_uter_off_v = Vector3.ZERO
	_uter_tilt = 0.0
	_uter_tilt_v = 0.0
	_uter_sq = 0.0
	_uter_sq_v = 0.0
	_uter_press = 0.0
	_fist_depth_vel = 0.0
	_fist_depth_prev = tools.fist_depth if tools else 0.0
	if snap:
		pass


func _fist_rod_smoothed() -> Array:
	if _rod_reach_s <= 0.02:
		return []
	var d := _rod_dir_s
	if d.length_squared() < 1e-8:
		d = tools.fist_dir
	return [tools.anus, d.normalized(), _rod_reach_s, _rod_tip_s, _rod_mix_s, 0.0, _rod_shaft_s]


func _ellip_r(he: Vector3, n: Vector3) -> float:
	var q := Vector3(n.x / maxf(he.x, 1e-4), n.y / maxf(he.y, 1e-4), n.z / maxf(he.z, 1e-4))
	return 1.0 / maxf(q.length(), 1e-4)


func _step_fist_soft(dt: float) -> void:
	var dnow := tools.fist_depth if tools.fist_enabled else 0.0
	var raw_v := (dnow - _fist_depth_prev) / maxf(dt, 1e-4)
	_fist_depth_vel += (raw_v - _fist_depth_vel) * (1.0 - exp(-18.0 * dt))
	_fist_depth_prev = dnow
	var tgt_reach := 0.0
	var tgt_dir := _rod_dir_s if _rod_dir_s.length_squared() > 1e-8 else tools.fist_dir
	var tgt_tip := 0.0
	var tgt_shaft := 0.0
	var tgt_mix := 0.0
	var rod: Array = tools.fist_rod()
	if not rod.is_empty():
		tgt_dir = (rod[1] as Vector3).normalized()
		tgt_reach = float(rod[2])
		tgt_tip = float(rod[3])
		tgt_mix = float(rod[4])
		tgt_shaft = float(rod[6]) if rod.size() > 6 else tgt_tip
	var k := 70.0
	var fade := 1.0 - exp(-k * dt)
	_rod_reach_s = lerpf(_rod_reach_s, tgt_reach, fade)
	_rod_tip_s = lerpf(_rod_tip_s, tgt_tip, fade)
	_rod_shaft_s = lerpf(_rod_shaft_s, tgt_shaft, fade)
	_rod_mix_s = lerpf(_rod_mix_s, tgt_mix, fade)
	if tgt_dir.length_squared() > 1e-8:
		var nd := _rod_dir_s.lerp(tgt_dir, fade * 0.85)
		if nd.length_squared() > 1e-8:
			_rod_dir_s = nd.normalized()
	var tgt_off := Vector3.ZERO
	var tgt_tilt := 0.0
	var tgt_tilt_ax := _uter_tilt_ax
	var tgt_sq := 0.0
	var tgt_sq_ax := _uter_sq_ax
	_uter_press = 0.0
	if tools.fist_enabled and tgt_reach > 0.02 and _uterus_aabb.size.length() > 1e-4:
		var a: Vector3 = tools.anus
		var d: Vector3 = tgt_dir
		var uc := _uterus_aabb.get_center()
		var he := _uterus_aabb.size * 0.5
		var s := clampf((uc - a).dot(d), 0.0, tgt_reach + 0.02)
		var c := a + d * s
		var delta := uc - c
		var ln := delta.length()
		var n := delta / maxf(ln, 1e-6)
		var r_org := _ellip_r(he, n)
		var tt := clampf(s / maxf(tgt_reach, 1e-4), 0.0, 1.0)
		var rad := lerpf(tgt_shaft, tgt_tip, tt)
		var clearance := ln - r_org - rad
		if clearance < 0.02:
			var press := 0.02 - clearance
			var past := clampf((tgt_reach - s) / 0.18, 0.0, 1.0)
			press *= 0.75 + 0.45 * past
			press *= 1.0 + clampf(absf(_fist_depth_vel) * 1.2, 0.0, 0.4)
			var gut := clampf(tools.fist_gut, 0.0, 2.0)
			tgt_off = n * press * (0.62 + 0.28 * gut)
			if tgt_off.length() > 0.05:
				tgt_off = tgt_off.normalized() * 0.05
			var tax := d.cross(n)
			if tax.length_squared() < 1e-8:
				tax = Vector3.RIGHT
			tgt_tilt_ax = tax.normalized()
			tgt_tilt = clampf(press * 8.5, 0.0, 0.42)
			tgt_sq_ax = n
			tgt_sq = clampf(press / maxf(0.035, he.length()), 0.0, 0.38)
			_uter_press = press
	var uk := 55.0
	var uz := 0.82
	var cd := 2.0 * sqrt(uk) * uz
	var nsub := 3
	var h := dt / float(nsub)
	for _i in nsub:
		var acc := (tgt_off - _uter_off) * uk - _uter_off_v * cd
		_uter_off_v += acc * h
		_uter_off += _uter_off_v * h
		_uter_tilt_v += ((tgt_tilt - _uter_tilt) * uk - _uter_tilt_v * cd) * h
		_uter_tilt += _uter_tilt_v * h
		_uter_sq_v += ((tgt_sq - _uter_sq) * uk - _uter_sq_v * cd) * h
		_uter_sq += _uter_sq_v * h
	var uf := 1.0 - exp(-uk * 0.4 * dt)
	if tgt_tilt_ax.length_squared() > 1e-8:
		var ax := _uter_tilt_ax.lerp(tgt_tilt_ax, uf)
		if ax.length_squared() > 1e-8:
			_uter_tilt_ax = ax.normalized()
	if tgt_sq_ax.length_squared() > 1e-8:
		var sax := _uter_sq_ax.lerp(tgt_sq_ax, uf)
		if sax.length_squared() > 1e-8:
			_uter_sq_ax = sax.normalized()
	if tgt_reach <= 0.02 and _uter_off.length() < 2e-4 and absf(_uter_tilt) < 1e-4:
		_uter_off = Vector3.ZERO
		_uter_off_v = Vector3.ZERO
		_uter_tilt = 0.0
		_uter_tilt_v = 0.0
		_uter_sq = 0.0
		_uter_sq_v = 0.0


## 自检 / 对照网页公式：当前杆半径、通道长度、子宫位移。
func fist_deform_debug() -> Dictionary:
	var web := float(tools.call("fist_rod_web_radius"))
	var phys: Vector2 = tools.call("fist_physical_radii")
	var rod: Array = tools.fist_rod()
	return {
		"enabled": tools.fist_enabled,
		"depth": tools.fist_depth,
		"gut": tools.fist_gut,
		"web_rad": web,
		"web_mix": float(tools.call("fist_rod_mix")),
		"tip_rad": phys.x,
		"shaft_rad": phys.y,
		"reach": float(rod[2]) if not rod.is_empty() else 0.0,
		"rod_reach_s": _rod_reach_s,
		"rod_tip_s": _rod_tip_s,
		"colon_open": (_rod_tip_s + 0.01) if _rod_reach_s > 0.02 else 0.0,
		"uterus_off": _uter_off.length(),
		"uterus_off_vec": _uter_off,
		"uterus_press": _uter_press,
		"uterus_tilt": _uter_tilt,
		"uterus_sq": _uter_sq,
		"fist_speed": _fist_depth_vel,
		"dir": _rod_dir_s,
	}


func _skel_world_xf() -> Transform3D:
	return GutRouteScript.interp_xf(_skel)


func _spine_world_from_ragdoll() -> Variant:
	## 布娃娃模拟时 get_bone_global_pose 可能尚未含 PhysicalBone 修改，透视窗会停在死前站姿。
	if _skel == null:
		return null
	var sim := _skel.get_node_or_null("PhysicalBoneSimulator3D")
	if sim == null or not (sim.has_method("is_simulating_physics") and bool(sim.call("is_simulating_physics"))):
		return null
	var pb = sim.get_node_or_null("PhysicalBone_C_Spine_a")
	if pb == null:
		pb = sim.get_node_or_null("PhysicalBone_C_Hip_a")
	if not (pb is PhysicalBone3D) or not is_instance_valid(pb):
		return null
	var body: PhysicalBone3D = pb
	return body.global_transform * body.body_offset.affine_inverse()


func _update_frame() -> void:
	if _skel == null or _spine_i < 0:
		return
	# 用插值后的骨架变换：物理插值开启时与渲染出的皮肤一致（透视窗口 / 互动不抖）
	# 布娃娃尸体优先用物理骨世界变换，让透视窗口和脏器判定跟着身体走。
	var bone_world: Transform3D
	var rd = _spine_world_from_ragdoll()
	if rd is Transform3D:
		bone_world = rd
	else:
		bone_world = _skel_world_xf() * _skel.get_bone_global_pose(_spine_i)
	var m := bone_world * _skel.get_bone_global_rest(_spine_i).affine_inverse()
	var o := m * _navel_rest
	var right := (m.basis * Vector3.RIGHT).normalized()
	var up := (m.basis * Vector3.UP).normalized()
	var fwd := right.cross(up).normalized()
	up = fwd.cross(right).normalized()
	_frame = Transform3D(Basis(right, up, fwd), o)


func _push_uniforms() -> void:
	var b := _frame.basis
	var sp: Array = []
	var spar: Array = []
	var strength := float(_strike_setting("belly_shockwave_strength", 1.35)) if not _waves.is_empty() else 1.0
	var enabled := _waves.is_empty() or bool(_strike_setting("belly_shockwave_enabled", true))
	for i in 4:
		if i < _waves.size() and (enabled or not _waves[i].get("belly", false)):
			var w: Dictionary = _waves[i]
			var p: Vector3 = w["p"]
			sp.append(Vector4(p.x, p.y, p.z, float(w["t"])))
			var gain := strength if w.get("belly", false) else 1.0
			spar.append(Vector4(float(w["force"]) * gain, _strike_span(w, gain), float(w["rebound"]), 0.0))
		else:
			sp.append(Vector4(0, 0, 0, -1))
			spar.append(Vector4(0, 0, 0, 0))
	var xr := effective_xray()
	_sync_xray_windows()
	var g := _gut_exc
	var ba: Array = []
	var bb: Array = []
	for i in BALL_MAX:
		if i < _ball_ch.size():
			var ch: Dictionary = _ball_ch[i]
			var a: Vector3 = ch["a"]
			var d: Vector3 = ch["d"]
			ba.append(Vector4(a.x, a.y, a.z, float(ch["rad"])))
			bb.append(Vector4(d.x, d.y, d.z, float(ch["len"])))
		else:
			ba.append(Vector4.ZERO)
			bb.append(Vector4.ZERO)
	var ja := Vector4.ZERO
	var jb := Vector4.ZERO
	var jp := Vector4.ZERO
	if not _jello.is_empty() and float(_jello.get("strength", 0.0)) > 0.0:
		var ja3: Vector3 = _jello.get("a", Vector3.ZERO)
		var jd3: Vector3 = _jello.get("d", Vector3(0, 0, 1))
		ja = Vector4(ja3.x, ja3.y, ja3.z, float(_jello.get("reach", 0.0)))
		jb = Vector4(jd3.x, jd3.y, jd3.z, float(_jello.get("rad", 0.016)))
		jp = Vector4(float(_jello.get("strength", 1.0)), float(_jello.get("settle", 0.0)), float(_jello.get("age", 0.0)), float(_jello.get("tot", 0.0)))
	for m in _all_mats:
		m.set_shader_parameter("ab_navel", _frame.origin)
		m.set_shader_parameter("ab_right", b.x)
		m.set_shader_parameter("ab_up", b.y)
		m.set_shader_parameter("ab_fwd", b.z)
		m.set_shader_parameter("strike_pos", sp)
		m.set_shader_parameter("strike_par", spar)
		m.set_shader_parameter("drag_grab", _drag_grab)
		m.set_shader_parameter("drag_off", _drag_off)
		m.set_shader_parameter("ball_a", ba)
		m.set_shader_parameter("ball_b", bb)
		m.set_shader_parameter("ball_travel", _ball_travel)
		m.set_shader_parameter("jello_a", ja)
		m.set_shader_parameter("jello_b", jb)
		m.set_shader_parameter("jello_p", jp)
		m.set_shader_parameter("spec_o", _spec_o)
		m.set_shader_parameter("spec_d", _spec_d)
		m.set_shader_parameter("spec_u", _spec_u)
		m.set_shader_parameter("spec_m", _spec_m)
		m.set_shader_parameter("canal_stretch_on", _canal_stretch_on)
		m.set_shader_parameter("canal_os_rest", _canal_os_rest)
		m.set_shader_parameter("canal_os_now", _canal_os_now)
		m.set_shader_parameter("canal_open_rest", _canal_open_rest)
	_apply_uterus_phys_cut()
	_push_dilate_uniforms()
	var nm := navel_insert_morph(navel_live, navel_depth_ratio)
	_flush_dent(nm["u"])
	var n_on := interact_mode == "navel"
	var dia := clampf(float(nm["diameter"]), 0.0, 2.2)
	var nhx := 0.0027 + dia * 0.0078
	var nhy := 0.0051 + dia * 0.0135
	var nD := clampf(float(nm["depth"]), 0.0, 1.0) * 0.092
	var ncap := minf(nhy * 0.85, nD * 0.38)
	for m in _skin_mats + _shell_mats:
		m.set_shader_parameter("navel_on", 1.0 if (n_on and not navel_pierced) else 0.0)
		m.set_shader_parameter("navel_m", Vector4(nhx, nhy, nD, ncap))
		m.set_shader_parameter("navel_s", Vector2(clampf(float(nm["squeeze"]), 0.0, 1.0), _navel_plane_z))
		m.set_shader_parameter("navel_blush", navel_blush)
	var fb := _fist_bulge_params()
	var fpar := Vector4(tools.fist_bulge, tools.fist_spread, tools.fist_rise, tools.fist_lever)
	for m in _skin_mats + _shell_mats:
		m.set_shader_parameter("hole_center", _hole_c)
		m.set_shader_parameter("hole_radius", _hole_r)
		m.set_shader_parameter("fist_bulge", fb[0])
		m.set_shader_parameter("fist_lean", fb[1])
		m.set_shader_parameter("fist_par", fpar)
		m.set_shader_parameter("belly_follow", fb[0])
		m.set_shader_parameter("belly_follow_lean", fb[1])
		m.set_shader_parameter("belly_follow_par", fpar)
	# 阴道顶升鼓包：完整腹壁或离切口较远时鼓起；靠近切口时由 apply_uterus_belly 缓慢收回。
	var fist_on := tools != null and bool(tools.fist_enabled) and float(tools.fist_depth) > 0.01
	if not fist_on:
		_push_uterus_belly_to_skin()
	for m in _organ_mats:
		# 0.4.38：拳交也去掉体腔约束（隐形墙压平）。
		m.set_shader_parameter("organ_contain", 0)
		m.set_shader_parameter("fist_bulge", fb[0])
		m.set_shader_parameter("fist_lean", fb[1])
		m.set_shader_parameter("fist_par", fpar)
		m.set_shader_parameter("contain_margin", 0.008)
	_push_viscera_from_uterus()
	var ra: Array = []
	var rd: Array = []
	var rm: Array = []
	for r in [_fist_rod_smoothed(), tools.blade_rod(clampf(tools.fist_gut, 0.0, 2.0))]:
		if r.is_empty():
			ra.append(Vector4(0, 0, 0, -1))
			rd.append(Vector4(0, 0, 1, 0))
			rm.append(Vector4.ZERO)
		else:
			var a: Vector3 = r[0]
			var d: Vector3 = r[1]
			var shaft := float(r[6]) if r.size() > 6 else 0.0
			ra.append(Vector4(a.x, a.y, a.z, float(r[2])))
			rd.append(Vector4(d.x, d.y, d.z, float(r[3])))
			rm.append(Vector4(float(r[4]), float(r[5]), shaft, 0))
	var dm: Array = []
	for i in 12:
		dm.append(tools.damage[i] if i < tools.damage.size() else Vector4.ZERO)
	_anchor_peri_amp = clampf(gut_amp * (1.0 + g * 0.38) * (1.0 + _shock_peri_boost()), 0.0, 1.0)
	for m in _organ_mats:
		m.set_shader_parameter("peri_amp", _anchor_peri_amp)
		m.set_shader_parameter("peri_on", 1.0 if peristalsis_on else 0.0)
		m.set_shader_parameter("peri_waves", peri_waves)
		m.set_shader_parameter("peri_clock", _peri_clock)
		m.set_shader_parameter("peri_seg", peri_seg)
		# gut_eat is applied per-mesh in _apply_gut_eat()
		m.set_shader_parameter("rod_a", ra)
		m.set_shader_parameter("rod_d", rd)
		m.set_shader_parameter("rod_m", rm)
		m.set_shader_parameter("dmg", dm)
		m.set_shader_parameter("uter_pivot", _uterus_aabb.get_center() + Vector3(0, -_uterus_aabb.size.y * 0.28, 0))
		m.set_shader_parameter("uter_off", _uter_off)
		m.set_shader_parameter("uter_rot", Vector4(_uter_tilt_ax.x, _uter_tilt_ax.y, _uter_tilt_ax.z, _uter_tilt))
		m.set_shader_parameter("uter_sq", Vector4(_uter_sq_ax.x, _uter_sq_ax.y, _uter_sq_ax.z, _uter_sq))
	_apply_gut_eat()
	_apply_gut_press()
	if _light:
		_light.global_position = _frame.origin - b.z * 0.04
		_light.light_energy = (0.05 + xr * 0.06) * 8.0 if (show_organs and xr > 0.08) else 0.0
		# t154u：能量为 0 时也会和脏器配对、占一个全向灯名额 → 不亮就隐藏。
		# 内窥镜探头灯亮着时（同样只照脏器层）也让出名额，保证脏器同时最多配对 1 盏全向灯。
		_light.visible = _light.light_energy > 0.0 and not _probe_lamp_on()



## t154u：本角色的内窥镜探头灯是否亮着（探头灯只照 ORGAN_LIGHT_LAYER）。向上找带 get_endoscope 的宿主，结果缓存。
var _endo_host: Node = null
func _probe_lamp_on() -> bool:
	if _endo_host == null or not is_instance_valid(_endo_host):
		_endo_host = null
		var n: Node = get_parent()
		while n != null and _endo_host == null:
			if n.has_method("get_endoscope"):
				_endo_host = n
			n = n.get_parent()
		if _endo_host == null:
			return false
	var em: Node = _endo_host.call("get_endoscope")
	if em == null or not em.has_method("probe_light"):
		return false
	var pl: Light3D = em.call("probe_light")
	return pl != null and is_instance_valid(pl) and pl.is_visible_in_tree() and pl.light_energy > 0.0


# ------------------------------------------------------------------ build
func _load_meta() -> Dictionary:
	var f := FileAccess.open(META_PATH, FileAccess.READ)
	if f == null:
		push_warning("organs: meta missing")
		return {}
	var d: Variant = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


func _fit_hit_ellipsoid() -> void:
	if not meta.has("profile"):
		return
	var prof: Dictionary = meta["profile"]
	var ys: Array = prof["y"]
	var hx: Array = prof["half_x"]
	var zf: Array = prof["z_front"]
	var zb: Array = prof["z_back"]
	var y := _navel_rest.y
	var best := 0
	for i in ys.size():
		if absf(float(ys[i]) - y) < absf(float(ys[best]) - y):
			best = i
	var rx := maxf(0.1, float(hx[best]) * 0.95)
	var front := float(zf[best])
	var back := float(zb[best])
	_ellipsoid_r = Vector3(rx, 0.2, maxf(0.06, (front - back) * 0.5))
	_ellipsoid_c = Vector3(0.0, -0.03, (front + back) * 0.5 - _navel_rest.z)


func _is_torso_skin(mi: MeshInstance3D) -> bool:
	var low := mi.name.to_lower()
	if "hair" in low or "_007_" in mi.name or "_eye" in low or "mouth" in low or "head" in low or "charm" in low:
		return false
	return "dress" in low or "skin" in low or low == "body"


## 0.4.69（t115u）：Mobile 渲染器 FP16 光照 NaN（上游 godot#124969）→ 光源在表面背后时屏幕上出现纯黑小方块，随相机旋转移动。
## 自定义着色器（皮肤 / 手术壁 / 外阴 / 切口轨迹 / 脏器）已用 shaders/safe_light.gdshaderinc 或 organ.gdshader 的全精度 light()；
## 角色上的 StandardMaterial3D（头 / 发 / 嘴 / 饰品）改不了 light()，真机上把镜面模式设为 SPECULAR_DISABLED（上游确认的规避：
## 内置 light_compute 在 Schlick-GGX 或 Burley 下才算 normalize(V+L)；眼睛保留高光，面积极小）。桌面不动。
## force=true 供测试在桌面模拟；返回被改的材质数。
func harden_mobile_materials(force: bool = false) -> int:
	if _skel == null or not (force or OS.has_feature("mobile")):
		return 0
	var done := {}
	for n in _skel.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or skin_meshes.has(mi):
			continue
		if "eye" in mi.name.to_lower():
			continue
		if mi.material_override is BaseMaterial3D:
			var mo := mi.material_override as BaseMaterial3D
			if mo.specular_mode != BaseMaterial3D.SPECULAR_DISABLED:
				mo.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
				done[mo] = true
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i) as BaseMaterial3D
			if m != null and m.specular_mode != BaseMaterial3D.SPECULAR_DISABLED:
				m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
				done[m] = true
	return done.size()


## 和 skin_deform.gdshaderinc 对应。当前原表恰好 20 点等距，换模型时仍按实际高度范围重采样。
func _build_skin_widths() -> void:
	var ys: Array = meta.get("profile", {}).get("y", [])
	if ys.size() < 2:
		return
	var y0 := float(ys.front()) - _navel_rest.y
	var dy := maxf((float(ys.back()) - float(ys.front())) / 19.0, 1e-5)
	_skin_widths["skin_grid"] = Vector2(y0, 1.0 / dy)
	for i in 5:
		var hx := Vector4.ZERO
		for j in 4:
			hx[j] = _profile_at(y0 + (i * 4 + j) * dy).x
		_skin_widths["skin_hx%d" % i] = hx
	for mat in _pending_widths:
		bind_skin_widths(mat)
	_pending_widths.clear()


func bind_skin_widths(mat: ShaderMaterial) -> void:
	if _skin_widths.is_empty():
		if mat not in _pending_widths:
			_pending_widths.append(mat)
		return
	for key in _skin_widths:
		mat.set_shader_parameter(key, _skin_widths[key])


# Resolve bind slots once per skin. Any non-trunk influence vetoes deformation.
var _trunk_slots := {}
var _shell_mats: Array[ShaderMaterial] = []


func mask_abdomen(arrays: Array, skin: Skin) -> void:
	if not _trunk_slots.has(skin):
		var slots := PackedByteArray()
		slots.resize(skin.get_bind_count() if skin else _skel.get_bone_count())
		for i in slots.size():
			var bone := skin.get_bind_bone(i) if skin else i
			if bone < 0:
				bone = _skel.find_bone(skin.get_bind_name(i))
			if bone >= 0:
				var key := String(_skel.get_bone_name(bone))
				slots[i] = int(key == "C_Hip_a" or key.begins_with("C_Spine_"))
		_trunk_slots[skin] = slots
	var allowed: PackedByteArray = _trunk_slots[skin]
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var b = arrays[Mesh.ARRAY_BONES]
	var w = arrays[Mesh.ARRAY_WEIGHTS]
	var stride := int(b.size() / v.size()) if b != null and w != null else 0
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	if colors.is_empty():
		colors.resize(v.size())
		colors.fill(Color.WHITE)
	for i in v.size():
		var l := v[i] - _navel_rest
		var m := smoothstep(-0.17, -0.095, l.y) * (1.0 - smoothstep(0.095, 0.175, l.y)) * (1.0 - smoothstep(0.095, 0.16, absf(l.x)))
		var trunk := false
		if m > 0.0:
			for j in range(i * stride, (i + 1) * stride):
				if w[j] <= 0.0:
					continue
				trunk = b[j] < allowed.size() and allowed[b[j]] != 0
				if not trunk:
					break
		colors[i].r = m if trunk else 0.0
		colors[i].b = smoothstep(-0.085, -0.035, l.z)
	arrays[Mesh.ARRAY_COLOR] = colors


func masked_skin_offset(world: Vector3, color: Color, mat: ShaderMaterial, depth := 0.0) -> Vector3:
	var l := _frame.affine_inverse() * world
	var grid: Vector2 = mat.get_shader_parameter("skin_grid")
	var x := clampf((l.y - grid.x) * grid.y, 0.0, 19.0)
	var i := int(x)
	var j := mini(19, i + 1)
	var a: Vector4 = mat.get_shader_parameter("skin_hx%d" % (i >> 2))
	var b: Vector4 = mat.get_shader_parameter("skin_hx%d" % (j >> 2))
	var ray := l
	var lift := color.b * maxf(float(_belly_params.cz) + 0.018 - l.z, 0.0) if belly_active() else 0.0
	ray.z += lift
	var off := belly_skin_offset_ab(ray, lerpf(a[i % 4], b[j % 4], x - i), depth)
	off.z += lift * smoothstep(0.0, 0.04, off.z)
	var fb: Vector4 = mat.get_shader_parameter("fist_bulge")
	if fb.w > 0.0:
		off += belly_follow_offset_at(l, fb, mat.get_shader_parameter("fist_lean"), mat.get_shader_parameter("fist_par"))
	return _frame.basis * off * color.r


func _install_skin_xray() -> void:
	_build_skin_widths()
	var xr: Dictionary = meta.get("xray", {})
	for n in _skel.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or not _is_torso_skin(mi) or mi.mesh == null:
			continue
		var src := mi.get_active_material(0) as BaseMaterial3D
		var original := mi.mesh as ArrayMesh
		var masked := ArrayMesh.new()
		masked.blend_shape_mode = original.blend_shape_mode
		for i in original.get_blend_shape_count():
			masked.add_blend_shape(original.get_blend_shape_name(i))
		for i in original.get_surface_count():
			var arrays := original.surface_get_arrays(i)
			mask_abdomen(arrays, mi.skin)
			masked.add_surface_from_arrays(original.surface_get_primitive_type(i), arrays, original.surface_get_blend_shape_arrays(i), {}, original.surface_get_format(i))
			masked.surface_set_material(i, original.surface_get_material(i))
			masked.surface_set_name(i, original.surface_get_name(i))
		mi.mesh = masked
		var base := ShaderMaterial.new()
		base.shader = SKIN_SHADER
		var fade := ShaderMaterial.new()
		fade.shader = SKIN_FADE_SHADER
		for m in [base, fade]:
			_copy_skin_params(src, m)
			m.set_shader_parameter("ab_mask_on", 1.0)
			m.set_shader_parameter("xray_y0", float(xr.get("y0", -0.2)))
			m.set_shader_parameter("xray_y1", float(xr.get("y1", 0.145)))
			m.set_shader_parameter("xray_xmax", float(xr.get("x_max", 0.12)))
			m.set_shader_parameter("xray_zfront", float(xr.get("z_front", -0.01)))
			_set_profile_params(m)
			bind_skin_widths(m)
			_skin_mats.append(m)
			_all_mats.append(m)
		_skin_fades[base] = fade
		mi.set_surface_override_material(0, base)
		mi.layers |= SKIN_DECAL_LAYER
		# t172u：躯干皮肤离开第 1 层，只留补光层（CameraFill 仍照）+ 贴花层；房间吸顶灯 / 台灯的 cull_mask
		# 排除这两层（lighting_rig.SKIN_NO_ROOM_LAMP_MASK）→ 室内皮肤配对全向灯 0 盏，与室外一致。外阴皮瓣 / 前庭建在其后，直接复制 dress.layers。
		mi.layers = (mi.layers & ~1) | CHAR_LIGHT_LAYER
		# t223u：膨腹 / 鼓包在着色器里把腹壁前推最多约 25 cm，超出网格（骨骼）包围盒；加剔除余量，避免机位贴近时整块皮肤被视锥 / 阴影剔掉。
		mi.extra_cull_margin = maxf(mi.extra_cull_margin, SKIN_CULL_MARGIN)
		skin_meshes.append(mi)


## 躯干截面轮廓（相对肚脐）→ 透视窗口只挖前腹壁，不把腰部整个截面挖穿。
func _set_profile_params(m: ShaderMaterial) -> void:
	if not meta.has("profile"):
		return
	var prof: Dictionary = meta["profile"]
	var ys: Array = prof["y"]
	var cnt := mini(ys.size(), 24)
	if _prof_tex == null:
		_prof_tex = ImageTexture.new()
	# 先收集带符号的剖面，再编码进全平台都支持的 RGBA8（0..1），用 bias/scale 还原。
	var raw: Array[Color] = []
	var mn := Vector4(INF, INF, INF, INF)
	var mx := Vector4(-INF, -INF, -INF, -INF)
	for i in 24:
		var j := mini(i, cnt - 1)
		var c := Color(
			float(ys[j]) - _navel_rest.y,
			float(prof["half_x"][j]),
			float(prof["z_front"][j]) - _navel_rest.z,
			float(prof["z_back"][j]) - _navel_rest.z
		)
		raw.append(c)
		mn = Vector4(minf(mn.x, c.r), minf(mn.y, c.g), minf(mn.z, c.b), minf(mn.w, c.a))
		mx = Vector4(maxf(mx.x, c.r), maxf(mx.y, c.g), maxf(mx.z, c.b), maxf(mx.w, c.a))
	var bias := Vector4(mn.x - 0.02, mn.y - 0.02, mn.z - 0.02, mn.w - 0.02)
	var scale := Vector4(
		maxf(0.04, mx.x - bias.x + 0.02),
		maxf(0.04, mx.y - bias.y + 0.02),
		maxf(0.04, mx.z - bias.z + 0.02),
		maxf(0.04, mx.w - bias.w + 0.02)
	)
	var img := Image.create(24, 1, false, Image.FORMAT_RGBA8)
	for i in 24:
		var c: Color = raw[i]
		img.set_pixel(i, 0, Color(
			clampf((c.r - bias.x) / scale.x, 0.0, 1.0),
			clampf((c.g - bias.y) / scale.y, 0.0, 1.0),
			clampf((c.b - bias.z) / scale.z, 0.0, 1.0),
			clampf((c.a - bias.w) / scale.w, 0.0, 1.0)
		))
	_prof_tex.set_image(img)
	m.set_shader_parameter("prof_n", cnt)
	m.set_shader_parameter("prof_tex", _prof_tex)
	m.set_shader_parameter("prof_bias", Vector4(bias.x, bias.y, bias.z, bias.w))
	m.set_shader_parameter("prof_scale", Vector4(scale.x, scale.y, scale.z, scale.w))
	m.set_shader_parameter("hole_center", _hole_c)
	m.set_shader_parameter("hole_radius", _hole_r)


## 校验：透视窗口中心（肚脐附近前腹壁）投影应落在腹部网格上，而不是旁边。
func debug_profile_tex() -> Dictionary:
	var out := {"ok": false, "format": -1, "n": 0, "roundtrip": 99.0}
	if _prof_tex == null or not meta.has("profile"):
		return out
	var img := _prof_tex.get_image()
	if img == null:
		return out
	out["format"] = int(img.get_format())
	out["n"] = mini((meta["profile"]["y"] as Array).size(), 24)
	# RGBA8 才算移动端安全；RGBAF/RH 在许多真机上不可用
	out["ok"] = img.get_format() == Image.FORMAT_RGBA8 and img.get_width() == 24
	return out


func debug_window_on_belly(cam: Camera3D) -> Dictionary:
	_update_frame()
	var out := {"ok": false, "navel": _frame.origin, "window": Vector3.ZERO, "screen": Vector2.ZERO, "navel_screen": Vector2.ZERO, "dist": 99.0, "px": 999.0}
	if cam == null:
		return out
	var xd: Dictionary = meta.get("xray", {})
	var y0 := float(xd.get("y0", -0.2))
	var y1 := float(xd.get("y1", 0.145))
	var local := Vector3(0.0, 0.5 * (y0 + y1), 0.02)
	var world: Vector3 = _frame * local
	out["window"] = world
	out["navel"] = _frame.origin
	# 窗口中心必须就在肚脐附近（腹局部，不是碰撞胶囊侧面）
	var lateral: Vector3 = world - _frame.origin
	lateral -= _frame.basis.y * lateral.dot(_frame.basis.y)
	out["dist"] = lateral.length()
	if cam.is_position_behind(world) or cam.is_position_behind(_frame.origin):
		out["ok"] = out["dist"] < 0.12
		return out
	out["screen"] = cam.unproject_position(world)
	out["navel_screen"] = cam.unproject_position(_frame.origin)
	out["px"] = out["screen"].distance_to(out["navel_screen"])
	# 物理胶囊半径约 30cm，不能用来判断窗口是否偏到腰侧。用腹局部距离 + 屏幕投影。
	out["ok"] = out["dist"] < 0.12 and out["px"] < 90.0
	return out


func debug_skin_xray_state() -> Dictionary:
	## 真机排障：当前皮肤是否真的是 skin_xray，以及椭球开孔参数是否非零。
	var out := {"shader": "", "fade": "", "xray": 0.0, "hole_c": Vector3.ZERO, "hole_r": Vector3.ZERO, "prof_n": 0, "mats": 0, "analytic": 0.0, "ok": false}
	out["xray"] = effective_xray()
	out["hole_c"] = _hole_c
	out["hole_r"] = _hole_r
	out["mats"] = _skin_mats.size()
	if _skin_mats.size() > 0:
		var m: ShaderMaterial = _skin_mats[0]
		var sh: Shader = m.shader
		out["shader"] = sh.resource_path if sh else ""
		out["xray"] = float(m.get_shader_parameter("xray"))
		var hc = m.get_shader_parameter("hole_center")
		var hr = m.get_shader_parameter("hole_radius")
		if hc is Vector3:
			out["hole_c"] = hc
		if hr is Vector3:
			out["hole_r"] = hr
		out["prof_n"] = int(m.get_shader_parameter("prof_n"))
		if m.next_pass is ShaderMaterial and (m.next_pass as ShaderMaterial).shader:
			out["fade"] = (m.next_pass as ShaderMaterial).shader.resource_path
	var belly := Vector3(0.0, -0.02, 0.03)
	out["analytic"] = debug_xray_hole(belly)
	out["ok"] = out["shader"].ends_with("skin_xray.gdshader") and float(out["xray"]) > 0.05 and float(out["analytic"]) > 0.07 and (out["hole_r"] as Vector3).length() > 0.05
	return out


func debug_xray_hole(l: Vector3, xr: float = -1.0) -> float:
	var x := effective_xray() if xr < 0.0 else xr
	return clampf(maxf(_debug_hole_profile(l), _debug_hole_analytic(l)) * x, 0.0, 1.0)


func debug_xray_hole_analytic_only(l: Vector3, xr: float = -1.0) -> float:
	var x := effective_xray() if xr < 0.0 else xr
	return clampf(_debug_hole_analytic(l) * x, 0.0, 1.0)


func _debug_hole_analytic(l: Vector3) -> float:
	var c := _hole_c
	var r := _hole_r
	var q := Vector3(
		(l.x - c.x) / maxf(0.02, r.x),
		(l.y - c.y) / maxf(0.02, r.y),
		(l.z - c.z) / maxf(0.02, r.z)
	)
	var ell := 1.0 - smoothstep(0.72, 1.05, q.length())
	var xd: Dictionary = meta.get("xray", {})
	var y0 := float(xd.get("y0", -0.2))
	var y1 := float(xd.get("y1", 0.145))
	var zf0 := float(xd.get("z_front", -0.01))
	var band := smoothstep(y0, y0 + 0.08, l.y) * (1.0 - smoothstep(y1 - 0.04, y1, l.y))
	var front := smoothstep(zf0 - 0.16, zf0 + 0.04, l.z)
	var mid := 1.0 - smoothstep(0.11, 0.16, absf(l.x))
	return clampf(ell * band * front * mid, 0.0, 1.0)


func _debug_hole_profile(l: Vector3) -> float:
	var xd: Dictionary = meta.get("xray", {})
	var y0 := float(xd.get("y0", -0.2))
	var y1 := float(xd.get("y1", 0.145))
	var xmax := float(xd.get("x_max", 0.12))
	var zf0 := float(xd.get("z_front", -0.01))
	var pr := _profile_at(l.y)
	if pr.x < 0.02:
		return 0.0
	var band := smoothstep(y0, y0 + 0.08, l.y) * (1.0 - smoothstep(y1 - 0.04, y1, l.y))
	var w_out := minf(xmax + 0.1, pr.x - 0.015)
	var w_in := minf(xmax * 0.65, w_out - 0.045)
	var torso := 1.0 - smoothstep(w_in, w_out, absf(l.x))
	var front := smoothstep(zf0 - 0.16, zf0 + 0.04, l.z)
	var zmid := 0.5 * (pr.y + pr.z)
	front *= smoothstep(zmid, zmid + 0.035, l.z)
	return clampf(band * torso * front, 0.0, 1.0)


## 截面轮廓（相对肚脐）：x = 半宽，y = 前表面 z，z = 后表面 z
func _profile_at(y_rel: float) -> Vector3:
	var prof = meta.get("profile")
	if prof == null or prof.is_empty():
		return Vector3(0.15, 0.01, -0.13)
	var ys: Array = prof["y"]
	if y_rel <= float(ys[0]) - _navel_rest.y:
		return _profile_point(prof, 0)
	for i in range(1, ys.size()):
		var yi := float(ys[i]) - _navel_rest.y
		if y_rel <= yi:
			var yp := float(ys[i - 1]) - _navel_rest.y
			return _profile_point(prof, i - 1).lerp(_profile_point(prof, i), (y_rel - yp) / maxf(1e-5, yi - yp))
	return _profile_point(prof, ys.size() - 1)


func _profile_point(prof: Dictionary, i: int) -> Vector3:
	return Vector3(float(prof["half_x"][i]), float(prof["z_front"][i]) - _navel_rest.z, float(prof["z_back"][i]) - _navel_rest.z)


func _copy_skin_params(src: BaseMaterial3D, m: ShaderMaterial) -> void:
	if src == null:
		return
	m.set_shader_parameter("albedo_tex", src.albedo_texture)
	m.set_shader_parameter("albedo_color", src.albedo_color)
	m.set_shader_parameter("metallic", src.metallic)
	m.set_shader_parameter("roughness", src.roughness)
	m.set_shader_parameter("specular", src.metallic_specular)
	var orm: Texture2D = src.roughness_texture
	m.set_shader_parameter("has_orm", orm != null)
	if orm:
		m.set_shader_parameter("orm_tex", orm)
	m.set_shader_parameter("has_normal", src.normal_enabled and src.normal_texture != null)
	if src.normal_texture:
		m.set_shader_parameter("normal_tex", src.normal_texture)
	m.set_shader_parameter("normal_scale", src.normal_scale)


func _read_str(buf: PackedByteArray, off: int) -> Array:
	var n := buf.decode_u16(off)
	return [buf.slice(off + 2, off + 2 + n).get_string_from_utf8(), off + 2 + n]


# 两份资产各解码一次。同步移动顶点与截面向量，使 VERTEX - CUSTOM0.yzw 保持原中心线。
static func _scale_si_section(verts: PackedVector3Array, custom: PackedFloat32Array) -> void:
	for i in verts.size():
		var j := i * 4 + 1
		var r := Vector3(custom[j], custom[j + 1], custom[j + 2])
		verts[i] += r * (GutRouteScript.SI_RADIUS_SCALE - 1.0)
		for k in 3:
			custom[j + k] *= GutRouteScript.SI_RADIUS_SCALE


## 解析 organs_mesh.bin（只做一次，静态缓存 → 分身共用网格，只各自建材质 / 实例）。
static func _parse_organ_pack() -> bool:
	if not _organ_cache.is_empty():
		return true
	var raw := FileAccess.get_file_as_bytes(PACK_PATH)
	if raw.is_empty():
		push_warning("organs: pack missing " + PACK_PATH)
		return false
	var buf := raw.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	if buf.size() < 16 or buf.slice(0, 4).get_string_from_ascii() != "ORGN":
		push_warning("organs: bad pack")
		return false
	var rd := func(o: int) -> Array:
		var n := buf.decode_u16(o)
		return [buf.slice(o + 2, o + 2 + n).get_string_from_utf8(), o + 2 + n]
	var off := 8
	var nb := buf.decode_u32(off)
	off += 4
	var bone_names: Array = []
	for _i in nb:
		var r: Array = rd.call(off)
		bone_names.append(r[0])
		off = r[1]
	var mesh_count := buf.decode_u32(off)
	off += 4
	var entries: Array = []
	# 网页 pickColon：along ≥ 0.9 的顶点平均高度最低的肠管 = 结肠（末端 = 直肠方向）
	var best_y := INF
	var colon: Variant = null
	for _m in mesh_count:
		var r1: Array = rd.call(off)
		var mname: String = r1[0]
		off = r1[1]
		var r2: Array = rd.call(off)
		var matname: String = r2[0]
		off = r2[1]
		var group := buf.decode_u8(off)
		var tex_id := buf.decode_s8(off + 1)
		off += 2
		var col := Color(buf.decode_float(off), buf.decode_float(off + 4), buf.decode_float(off + 8), buf.decode_float(off + 12))
		off += 16
		var vc := buf.decode_u32(off)
		var ic := buf.decode_u32(off + 4)
		off += 8
		var pos_f := buf.slice(off, off + vc * 12).to_float32_array()
		off += vc * 12
		var nrm_f := buf.slice(off, off + vc * 12).to_float32_array()
		off += vc * 12
		var tan_f := buf.slice(off, off + vc * 16).to_float32_array()
		off += vc * 16
		var uv_f := buf.slice(off, off + vc * 8).to_float32_array()
		off += vc * 8
		var bone_b := buf.slice(off, off + vc * 4)
		off += vc * 4
		var wt_f := buf.slice(off, off + vc * 16).to_float32_array()
		off += vc * 16
		var cust_f := buf.slice(off, off + vc * 16).to_float32_array()
		off += vc * 16
		var idx_i := buf.slice(off, off + ic * 4).to_int32_array()
		off += ic * 4

		var verts := PackedVector3Array()
		verts.resize(vc)
		var nrms := PackedVector3Array()
		nrms.resize(vc)
		var uvs := PackedVector2Array()
		uvs.resize(vc)
		var bones := PackedInt32Array()
		bones.resize(vc * 4)
		var tail_sum := 0.0
		var tail_n := 0
		var end_c := Vector3.ZERO
		var end_n := 0
		for i in vc:
			var j := i * 3
			verts[i] = Vector3(pos_f[j], pos_f[j + 1], pos_f[j + 2])
			nrms[i] = Vector3(nrm_f[j], nrm_f[j + 1], nrm_f[j + 2])
			uvs[i] = Vector2(uv_f[i * 2], uv_f[i * 2 + 1])
			if group == 0:
				var along := cust_f[i * 4]
				if along >= 0.9:
					tail_sum += verts[i].y
					tail_n += 1
				if along >= 0.88:
					end_c += verts[i]
					end_n += 1
		if group == 0 and _classify_organ(matname, mname, true, tex_id, false, false) == "small_intestine":
			_scale_si_section(verts, cust_f)
		if group == 0 and tail_n > 20 and end_n > 0 and tail_sum / tail_n < best_y:
			best_y = tail_sum / tail_n
			colon = end_c / float(end_n)
		for i in vc * 4:
			bones[i] = bone_b[i]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = nrms
		arrays[Mesh.ARRAY_TANGENT] = tan_f
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = wt_f
		arrays[Mesh.ARRAY_CUSTOM0] = cust_f
		arrays[Mesh.ARRAY_INDEX] = idx_i
		var am := ArrayMesh.new()
		var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		entries.append({"name": mname, "mat": matname, "group": group, "tex": tex_id, "col": col, "mesh": am})
	_organ_bones = bone_names
	_organ_cache = entries
	_colon_cache = colon
	return true


func _build_organs() -> bool:
	if not _parse_organ_pack():
		return false
	_colon_end_rest = _colon_cache
	# Skin binds copied (by name) from the body's skin so organs share the body's bind space.
	var body_skin: Skin = null
	if not skin_meshes.is_empty():
		body_skin = skin_meshes[0].skin
	var skin := Skin.new()
	for bn in _organ_bones:
		var pose := Transform3D.IDENTITY
		var found := false
		if body_skin:
			for bi in body_skin.get_bind_count():
				if String(body_skin.get_bind_name(bi)) == bn:
					pose = body_skin.get_bind_pose(bi)
					found = true
					break
		if not found:
			var idx := _skel.find_bone(bn)
			if idx >= 0:
				pose = _skel.get_bone_global_rest(idx).affine_inverse()
		skin.add_named_bind(bn, pose)
	# 0.4.56：骨骼表末尾追加的颈 / 头骨只给胃 / 食管用；其它器官仍用只含髋 / 脊柱骨的蒙皮（与以前完全一样）。
	var skin_full := skin
	var n_base := _organ_bones.find("C_Neck_a")
	if n_base > 0:
		skin = Skin.new()
		for bi2 in n_base:
			skin.add_named_bind(skin_full.get_bind_name(bi2), skin_full.get_bind_pose(bi2))
	var tex_cache := {}
	for e in _organ_cache:
		var mname: String = e["name"]
		var matname: String = e["mat"]
		var group: int = e["group"]
		var tex_id: int = e["tex"]
		var col: Color = e["col"]
		var mat := ShaderMaterial.new()
		mat.shader = ORGAN_SHADER
		var is_gut := group == 0
		mat.set_shader_parameter("is_gut", is_gut)
		if tex_id >= 0 and TEX.has(tex_id):
			if not tex_cache.has(tex_id):
				tex_cache[tex_id] = [load(TEX[tex_id][0]), load(TEX[tex_id][1])]
			mat.set_shader_parameter("use_tex", true)
			mat.set_shader_parameter("albedo_tex", tex_cache[tex_id][0])
			mat.set_shader_parameter("normal_tex", tex_cache[tex_id][1])
			# 0.4.63（t153u）：真机 Mobile 关掉内脏法线贴图（黑斑兜底），桌面保留（着色器里已改为手动、带退化保护的 TBN）。
			mat.set_shader_parameter("nmap_on", not OS.has_feature("mobile"))
			var bc := Color(1, 1, 1, 1)
			var ln0 := (str(matname) + " " + str(mname)).to_lower()
			if ln0.find("vagin") >= 0 or ln0.find("vulva") >= 0 or ln0.find("labia") >= 0 or ln0.find("endometr") >= 0:
				bc = Color(0.92, 0.84, 0.82, 1.0)
			mat.set_shader_parameter("base_color", bc)
			mat.set_shader_parameter("roughness", 0.48)
			if ln0.find("stomach") >= 0 or ln0.find("esophag") >= 0:
				# 浆膜粉 + 湿润；内壁黏膜偏红（UV.x ≥ 50 的内层顶点）
				mat.set_shader_parameter("roughness", 0.40)
				mat.set_shader_parameter("wet", 0.55)
				mat.set_shader_parameter("inner_tint", Color(0.86, 0.52, 0.52) if ln0.find("stomach") >= 0 else Color(0.90, 0.62, 0.62))
		else:
			# 网页 polishOrgans：无贴图时颜色向 #c4786a 靠 12%
			var c := Color(col.r, col.g, col.b, 1.0).lerp(Color("#c4786a"), 0.12)
			var ln := (str(matname) + " " + str(mname)).to_lower()
			if ln.find("vagin") >= 0 or ln.find("vulva") >= 0 or ln.find("labia") >= 0 or ln.find("endometr") >= 0:
				# 阴道 / 外阴 / 子宫内壁：从过饱和红收成自然黏膜粉
				c = c.lerp(Color(0.81, 0.60, 0.57), 0.55)
			if ln.find("uterus") >= 0 and ln.find("endometr") < 0 and ln.find("cavity") < 0:
				# 0.4.23：比 0.4.22 再深再红一点点；卵巢不再跟子宫同色。
				c = Color(0.80, 0.37, 0.34, 1.0)
			elif ln.find("vessie") >= 0 or ln.find("bladder") >= 0:
				# 真实膀胱：淡粉偏米白的肉粉色，略湿润，带细微血管。
				c = Color(0.90, 0.82, 0.80, 1.0)
				mat.set_shader_parameter("wet", 0.58)
				mat.set_shader_parameter("vessel_amp", 0.28)
				mat.set_shader_parameter("roughness", 0.38)
			mat.set_shader_parameter("use_tex", false)
			mat.set_shader_parameter("base_color", c)
			if not (ln.find("vessie") >= 0 or ln.find("bladder") >= 0):
				mat.set_shader_parameter("roughness", 0.42)
		mat.set_shader_parameter("strike_k", 1.0 if is_gut else 0.4)
		var is_uter := (str(matname) + " " + str(mname)).to_lower().find("endometr") >= 0
		if not is_uter and not is_gut and _uterus_aabb.size.length() > 1e-4:
			var va0: PackedVector3Array = e["mesh"].surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var mn := Vector3(INF, INF, INF)
			var mx := Vector3(-INF, -INF, -INF)
			for p in va0:
				var l: Vector3 = p - _navel_rest
				mn = mn.min(l)
				mx = mx.max(l)
			var ov := AABB(mn, mx - mn).intersection(_uterus_aabb)
			is_uter = ov.has_volume() and ov.get_volume() > 8.0e-5
		mat.set_shader_parameter("is_uterus", is_uter)
		_organ_mats.append(mat)
		_all_mats.append(mat)

		var mi := MeshInstance3D.new()
		mi.name = ("Gut_" if is_gut else "Pelvis_") + mname.validate_node_name().replace(" ", "_")
		mi.mesh = e["mesh"]
		mi.material_override = mat
		mi.skin = skin_full if (str(matname) + " " + str(mname)).to_lower().find("stomach") >= 0 or (str(matname) + " " + str(mname)).to_lower().find("esophag") >= 0 else skin
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# t154u：只放在 ORGAN_LIGHT_LAYER（不再带第 1 层）。房间吸顶灯 / 台灯等全向灯的 cull_mask 排除这一层，
		# 脏器每个实例配对的全向灯 ≤ 1（只剩 BellyLight / 手机探头灯）→ Mobile 不会切到「多灯」特化管线（见 HANDOFF §7 顶部）。
		mi.layers = ORGAN_LIGHT_LAYER
		mi.extra_cull_margin = 0.5
		mi.set_meta("organ_group", "gut" if is_gut else "pelvis")
		mi.set_meta("organ_material", matname)
		mi.set_meta("is_uterus", bool(mat.get_shader_parameter("is_uterus")))
		mi.set_meta("is_cavity", (str(matname) + " " + str(mname)).to_lower().find("endometr") >= 0)
		var kind := _classify_organ(matname, mname, is_gut, tex_id, is_uter, bool(mi.get_meta("is_cavity")))
		mi.set_meta("organ_kind", kind)
		if _unfold.strips.has(kind):
			mat.set_shader_parameter("gut_unfold_tex", _unfold.strips[kind].texture)
		if kind == "small_intestine":
			_si_mi = mi
			if _si_mesh_realistic == null:
				_si_mesh_realistic = e["mesh"]
			_apply_si_mucosa()
		elif kind in GutMucosaParams.KINDS:
			GutMucosaParams.apply(mat, kind)
		if kind == "uterus" or kind == "tube":
			mat.set_shader_parameter("base_color", Color(0.80, 0.37, 0.34, 1.0))
		# 0.4.36：附件刚体随宫体；阴道顶端拉伸只给阴道。
		mat.set_shader_parameter("rigid_follow", kind == "tube" or kind == "ovary")
		mat.set_shader_parameter("canal_stretch_k", 1.0 if kind == "vagina" else 0.0)
		if kind == "tube" or kind == "ovary":
			var va_s: PackedVector3Array = e["mesh"].surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var cx := 0.0
			for pv in va_s:
				cx += pv.x
			cx /= float(maxi(va_s.size(), 1))
			mi.set_meta("organ_side", 0 if cx >= 0.0 else 1)
		_skel.add_child(mi)
		mi.skeleton = mi.get_path_to(_skel)
		organ_meshes.append(mi)
		_set_profile_params(mat)
	_build_gut_route()
	_build_repro_route()
	return organ_meshes.size() > 0


# ---- 0.4.47 肠道中心路线（肠镜路径前置）：透视时显示，开关默认开
const GutRouteScript := preload("res://scripts/organs/gut_route.gd")
var gut_route_enabled: bool = true
var _gut_route = null


func _build_gut_route() -> void:
	if _gut_route != null:
		if _gut_route.has_method("clear_display"):
			_gut_route.clear_display()
		else:
			for mi in _gut_route.display_meshes():
				if is_instance_valid(mi):
					mi.queue_free()
	_gut_route = GutRouteScript.new()
	_gut_route.deform_rig = self   # t183u：膨腹时路线 / 内窥镜 / 气球跟着肠子位移
	var d := _route_dict_for_si_mode()
	if not d.is_empty() and _gut_route.load_from_dict(d):
		_gut_route.build_display(self, _skel)
		for id in gut_anchors:
			gut_anchors[id].bind(self, _gut_route)
	_gut_segments = null


const GutAnchor := preload("res://scripts/organs/gut_anchor.gd")
var gut_anchors: Dictionary = {}
var _anchor_serial := 0


func register_gut_anchor(kind: String, along: float, theta := 0.0, axial_offset := 0.0, radial_scale := 1.0) -> int:
	if _gut_route == null or not _gut_route.ok or kind not in ["rim", "stump", "emitter"]:
		return 0
	var anchor := GutAnchor.new()
	anchor.kind = kind
	anchor.along = along
	anchor.theta = theta
	anchor.axial_offset = axial_offset
	anchor.radial_scale = radial_scale
	anchor.bind(self, _gut_route)
	_anchor_serial += 1
	gut_anchors[_anchor_serial] = anchor
	return _anchor_serial


func unregister_gut_anchor(id: int) -> void:
	gut_anchors.erase(id)


## 借用该锚点的返回字典，下一次采样会覆盖。无效 id 返回 null。
func sample_gut_anchor(id: int, dt: float, include_wall_deform := true) -> Variant:
	var anchor: GutAnchor = gut_anchors.get(id)
	if anchor == null or _gut_route == null or not _gut_route.ok:
		return null
	return anchor.sample(self, _gut_route, dt, include_wall_deform)


func _bind_gut_overlay(node: MeshInstance3D, kind: String, along: float, theta := 0.0) -> void:
	node.top_level = true
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	(_skel if is_instance_valid(_skel) else self).add_child(node)
	node.set_meta("belly_s", along)
	var id := register_gut_anchor(kind, along, theta)
	node.set_meta("gut_anchor_id", id)
	gut_anchors[id].overlay = node
	node.tree_exiting.connect(unregister_gut_anchor.bind(id), CONNECT_ONE_SHOT)
	_ensure_flush_node()


func _remove_gut_overlay(node: Node) -> void:
	unregister_gut_anchor(node.get_meta("gut_anchor_id", 0))
	node.queue_free()


func gut_route():
	return _gut_route


# ---- 0.4.48 / 0.4.80 肠段分节 + 消化道物理（hp / 压力 / 气液内容物 / 蠕动 / 断裂穿孔）
const GutSegmentsScript := preload("res://scripts/organs/gut_segments.gd")
const GutPhysicsScript := preload("res://scripts/organs/gut_physics.gd")
var _gut_segments = null
var _gut_physics = null
var _gut_tears: Array = []          # 断裂接头处的锯齿破损网格
var _gut_hp_overlays: Dictionary = {}  # seg_id -> {node, mat, hp_key}
var _gut_press_kind: Dictionary = {}   # kind -> PackedVector4Array[4]
var _gut_phys_rev := -1
var _gut_vis_rev := -1


func gut_segments():
	if _gut_segments == null:
		var gs = GutSegmentsScript.new()
		if _gut_route != null:
			gs.build(_gut_route)
		_gut_segments = gs
		_gut_physics = null
	elif not bool(_gut_segments.ok) and _gut_route != null and bool(_gut_route.ok):
		_gut_segments.build(_gut_route)
		_gut_physics = null
	return _gut_segments


func gut_physics():
	var gs = gut_segments()
	if _gut_physics == null:
		_gut_physics = GutPhysicsScript.new()
		_gut_physics.bind(gs)
	elif not bool(_gut_physics.ok):
		_gut_physics.bind(gs)
	return _gut_physics


## 世界命中点 → 最近消化道段 id（-1 = 找不到）。
func gut_segment_id_at_world(world_pt: Vector3) -> int:
	var gs = gut_segments()
	if gs == null or not bool(gs.ok) or _gut_route == null or not bool(_gut_route.ok):
		return -1
	# 优先用路线节点最近点的弧长
	var best_i := -1
	var best_d := 1e9
	var inv := _frame.affine_inverse()
	var p_ab: Vector3 = inv * world_pt
	for i in _gut_route.node_count():
		var sm: Dictionary = _gut_route.sample(float(_gut_route.S[i]), true)
		if sm.is_empty():
			continue
		var q: Vector3 = sm.get("pos", Vector3.ZERO)
		# sample posed 已是世界；比腹部局部
		var d := q.distance_squared_to(world_pt)
		if d < best_d:
			best_d = d
			best_i = i
	if best_i < 0:
		return -1
	var s := float(_gut_route.S[best_i])
	return int(gs.id_at_arc(s))



func _step_gut_physics(dt: float) -> void:
	var gp = gut_physics()
	if gp == null or not bool(gp.ok):
		return
	gp.step(dt)
	var gs = gut_segments()
	if gs == null or not bool(gs.ok):
		return
	var rev := int(gs.revision)
	if rev != _gut_phys_rev:
		_gut_phys_rev = rev
		_push_gut_press_windows()
		_refresh_gut_damage_visuals()


## ---- 0.4.85 内窥镜膨胀气球：共享一个 SphereMesh + 一个材质，每球一个 MeshInstance3D，只改 transform / scale（不重建网格）。
## 球心取路线「蒙皮后」的点（世界坐标，跟骨骼 / 肠管走），所以节点 top_level、每帧只写 global_transform。
var _balloon_nodes: Dictionary = {}   # seg_id -> MeshInstance3D
var _balloon_mesh: SphereMesh = null
var _balloon_mat: StandardMaterial3D = null


func _sync_gut_balloons() -> void:
	var gp = _gut_physics
	var has_any: bool = gp != null and bool(gp.ok) and not gp.balloons.is_empty() and _gut_route != null and bool(_gut_route.ok)
	if not has_any:
		for k in _balloon_nodes.keys():
			var n0: MeshInstance3D = _balloon_nodes[k]
			if is_instance_valid(n0):
				n0.queue_free()
		_balloon_nodes.clear()
		return
	for k2 in _balloon_nodes.keys():
		if not gp.balloons.has(int(k2)):
			var n1: MeshInstance3D = _balloon_nodes[k2]
			if is_instance_valid(n1):
				n1.queue_free()
			_balloon_nodes.erase(k2)
	if _balloon_mesh == null:
		_balloon_mesh = SphereMesh.new()
		_balloon_mesh.radius = 1.0
		_balloon_mesh.height = 2.0
		_balloon_mesh.radial_segments = 24
		_balloon_mesh.rings = 12
		_balloon_mat = StandardMaterial3D.new()
		_balloon_mat.albedo_color = Color(0.35, 0.75, 0.95, 0.55)
		_balloon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_balloon_mat.roughness = 0.18
		_balloon_mat.metallic_specular = 0.9
		_balloon_mat.rim_enabled = true
		_balloon_mat.rim = 0.7
		_balloon_mat.emission_enabled = true
		_balloon_mat.emission = Color(0.1, 0.3, 0.45)
		_balloon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for id in gp.balloons.keys():
		var b: Dictionary = gp.balloons[id]
		var sm: Dictionary = _gut_route.sample(float(b.get("s", 0.0)), true)
		if sm.is_empty():
			continue
		var mi: MeshInstance3D = _balloon_nodes.get(id, null)
		if mi == null or not is_instance_valid(mi):
			mi = MeshInstance3D.new()
			mi.name = "GutBalloon_%d" % int(id)
			mi.mesh = _balloon_mesh
			mi.material_override = _balloon_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.layers = ORGAN_LIGHT_LAYER
			mi.top_level = true
			add_child(mi)
			_balloon_nodes[id] = mi
		var lumen := maxf(float(sm.get("radius", 0.01)), 0.004)
		var ratio: float = gp.balloon_ratio(int(id))
		var rad := lumen * (0.25 + 0.9 * clampf(ratio, 0.0, BALLOON_VIS_MAX))
		var tdir: Vector3 = sm.get("tangent", Vector3.FORWARD)
		var up := Vector3.UP if absf(tdir.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
		var bx := tdir.cross(up).normalized()
		var by := tdir.cross(bx).normalized()
		# 沿肠管方向略拉长（腊肠形），截面半径 = rad
		var bsis := Basis(bx * rad, by * rad, tdir * rad * 1.35)
		mi.global_transform = Transform3D(bsis, sm.get("pos", Vector3.ZERO))


const BALLOON_VIS_MAX := 1.3


## ======================= t183u（0.4.88）真实腹部膨胀 =======================
## 每个 OrganRig（主角 / 分身各一个）独立：膨胀来源 belly_sources（ml）→ 物理膨腹比例 = 总量 / BELLY_MAX_ML（5000 ml = 视觉最大）。
## 来源："gut" = 消化道内气体 + 液体（+ 内窥镜气球体积），每帧从本体的 GutPhysics 汇总；"uterus" = 阶段 2 子宫气球（set_belly_source 写入）。
## 设置面板「腹部膨胀」测试拉条 = 全局预览比例 belly_test_ratio（所有身体），目标 = max(测试, 物理)；拉回 0 即恢复真实量。
## 形变全部是 uniform（shaders/belly_common.gdshaderinc）：皮肤球形外推 + 肠子前移 / 侧向铺开；不重建网格。
const GUT_FX_SHADER := preload("res://shaders/gut_fx.gdshader")
const BELLY_MAX_ML := 5000.0
const BELLY_EASE := 3.5           # 显示比例追目标的速度（1/s）
const BELLY_PROTRUDE := 0.25      # 前 0–45%：前半径增长率（m / k）
const BELLY_PROTRUDE_ROUND := 0.145  # 后段圆球腹的前半径增长率（最大前凸 ≈ 18.5 cm）
const BELLY_UP_R0 := 0.125         # t196u：上腹（脐上）半径起点（原 0.11）
const BELLY_UPPER_BASE := 0.012    # t196u：上腹基础膨胀——球心整体上抬（m，k≥0.3 满额），胃区不再落后于中下腹
const BELLY_GUT_FILL := 0.88      # 肠子前缘追上鼓起腹壁的比例（其余是被撑开的肠腔 / 液体空间）
const BELLY_GUT_MARGIN := 0.025   # 肠子前缘离膨胀腹壁的余量（m）
static var belly_test_ratio := 0.0
var belly_sources := {"gut": 0.0, "uterus": 0.0}
var belly_ratio := 0.0            # 当前显示用膨腹比例 0..1（平滑后）
var belly_target := 0.0
var _belly_params := {}
var _belly_last := []


## 阶段 2 预留：子宫气球等其它来源直接写 ml（"uterus"），同一套腹部膨胀。
func set_belly_source(src: String, ml: float) -> void:
	belly_sources[src] = maxf(ml, 0.0)


func belly_volume_ml() -> float:
	var t := 0.0
	for k in belly_sources:
		t += float(belly_sources[k])
	return t


func belly_physical_ratio() -> float:
	return clampf(belly_volume_ml() / BELLY_MAX_ML, 0.0, 1.0)


## 体内灌入量（内窥镜 UI / HUD 读）：gas / fluid / balloon / total（ml），ratio = 物理膨腹比例。
func belly_contents() -> Dictionary:
	var g := 0.0
	var f := 0.0
	var b := 0.0
	var gp = _gut_physics
	if gp != null and bool(gp.ok):
		var tc: Dictionary = gp.total_contents()
		g = float(tc["gas"])
		f = float(tc["fluid"])
		for k in gp.balloons.keys():
			b += float(gp.balloon_ml(int(k)))
	var ut := float(belly_sources.get("uterus", 0.0))
	return {"gas": g, "fluid": f, "balloon": b, "uterus": ut, "total": g + f + b + ut, "ratio": clampf((g + f + b + ut) / BELLY_MAX_ML, 0.0, 1.0), "max": BELLY_MAX_ML}


func belly_contents_text() -> String:
	var c := belly_contents()
	var t := "体内 气 %d ml · 液 %d ml" % [int(round(float(c["gas"]))), int(round(float(c["fluid"])))]
	if float(c["balloon"]) > 0.5:
		t += " · 球 %d ml" % int(round(float(c["balloon"])))
	if float(c["uterus"]) > 0.5:
		t += " · 宫 %d ml" % int(round(float(c["uterus"])))
	t += "  合计 %d / %d ml" % [int(round(float(c["total"]))), int(BELLY_MAX_ML)]
	return t


func _step_belly(dt: float, motion_dt := 0.0) -> void:
	var c := belly_contents()
	_envelope.cavity_ml = Vector2(_gut_physics.cavity_gas_ml, _gut_physics.cavity_fluid_ml) if _gut_physics != null and _gut_physics.ok else Vector2.ZERO
	_envelope.lumen_ml = Vector2(c.gas, c.fluid) - _envelope.cavity_ml
	belly_sources["gut"] = float(c["gas"]) + float(c["fluid"]) + float(c["balloon"])
	belly_target = maxf(clampf(belly_test_ratio, 0.0, 1.0), belly_physical_ratio())
	_count_belly_regions()
	var bias_t := _belly_region_target()
	if dt <= 0.0:
		belly_bias_dy = bias_t
	else:
		belly_bias_dy += (bias_t - belly_bias_dy) * (1.0 - exp(-BELLY_EASE * dt))
	if dt <= 0.0:
		belly_ratio = belly_target
	else:
		belly_ratio += (belly_target - belly_ratio) * (1.0 - exp(-BELLY_EASE * dt))
		if absf(belly_target - belly_ratio) < 1e-4:
			belly_ratio = belly_target
	_step_belly_jiggle(motion_dt if motion_dt > 0.0 else dt)
	_ub_env_age = _ub_env_age + dt if dt > 0.0 else 1e9
	_push_belly_uniforms()
	_step_uterus_inflate()
	_step_gut_spread(dt)
	# E1/E2 低频采样，快速膨胀和回静息立即跟进。逐帧蒙皮和基础形变照常执行。
	_unfold_age += dt
	if _gut_route != null and _gut_route.ok and (dt <= 0.0 or _unfold._route != _gut_route or
			absf(belly_ratio - _unfold_ratio) >= (0.001 if minf(belly_ratio, _unfold_ratio) < 0.05 else 0.025) or
			(belly_active() != (_unfold_ratio > 0.0001)) or (belly_active() and _unfold_age >= GUT_CLAMP_PERIOD)):
		gut_unfold_solver()
	# 输入和消化道物理可能在本帧姿态定稿前查询过世界路线。
	if _gut_route != null:
		_gut_route.invalidate_pose()


## 立即跳到目标（测试用）。
func belly_snap() -> void:
	_step_belly(0.0)


## k（0..1）→ 膨腹几何（ab 坐标）。与 belly_common.gdshaderinc 的 uniform 一一对应。
## t186u–t188u（0.4.89）：圆润度 round = smoothstep(0.45, 1, k)。后 40% 渐变成孕妇式圆球腹：
## 球心上移到 y≈-0.01、离前腹壁只 2 cm，前半径收小（最大前凸 24 → ≈18.5 cm），上下都按球面 sqrt(1-u²)，
## 下缘遮罩下移 + 下半球略下垂（腹底向下圆润兜起，不在耻骨上方平切）。
func belly_params(k: float) -> Dictionary:
	k = clampf(k, 0.0, 1.0)
	var rd := smoothstep(0.45, 1.0, k)
	var ku := sqrt(k)   # t196u：上腹半径先快后缓，小 / 中膨胀时上腹（胃区）就跟着鼓起
	var cy := lerpf(-0.03 - 0.012 * k, -0.03 + 0.009 * k, rd) + belly_bias_dy + BELLY_UPPER_BASE * smoothstep(0.0, 0.3, k)
	var zf := (_profile_at(cy) as Vector3).y
	return {
		"k": k, "cy": cy, "cz": zf - lerpf(0.06, 0.02, rd), "round": rd,
		"ry_up": lerpf(lerpf(BELLY_UP_R0, 0.245, ku), lerpf(BELLY_UP_R0, 0.215, ku), rd), "ry_lo": lerpf(lerpf(0.09, 0.165, k), lerpf(0.09, 0.203, k), rd),
		"rx": lerpf(0.10, 0.185, k) + 0.016 * rd, "rz_f": lerpf(0.06 + BELLY_PROTRUDE * k, 0.06 + BELLY_PROTRUDE_ROUND * k, rd), "rz_b": 0.055 + 0.055 * rd,
		"skin_on": smoothstep(0.0, 0.03, k), "gut_on": smoothstep(0.0, 0.03, k),
	}


func _push_belly_uniforms() -> void:
	var p := belly_params(belly_ratio)
	_belly_params = p
	var on := belly_ratio > 1e-4
	var a := Vector4(float(p["cz"]), float(p["cy"]), float(p["ry_up"]), float(p["ry_lo"]))
	var b := Vector4(float(p["rx"]), float(p["rz_f"]), float(p["rz_b"]), float(p["skin_on"]) if on else 0.0)
	var g := Vector4(BELLY_GUT_FILL * _belly_gut_share(), BELLY_GUT_MARGIN, float(p["round"]), float(p["gut_on"]) if on else 0.0)
	var msig := 0
	for mm in _all_mats:
		msig += mm.get_instance_id()
	var snap := [a, b, g, belly_jig, _all_mats.size(), msig]
	if snap == _belly_last:
		return
	_belly_last = snap
	for m in _all_mats:
		m.set_shader_parameter("belly_a", a)
		m.set_shader_parameter("belly_b", b)
		m.set_shader_parameter("belly_g", g)
		m.set_shader_parameter("belly_jig", belly_jig)


func belly_active() -> bool:
	return belly_ratio > 1e-4 and not _belly_params.is_empty()


func _belly_f(y: float) -> float:
	var p := _belly_params
	var ry: float = float(p["ry_up"]) if y > float(p["cy"]) else float(p["ry_lo"])
	var u := (y - float(p["cy"])) / maxf(ry, 1e-3)
	var rd := float(p.get("round", 0.0))
	return 0.0 if u * u >= 1.0 else pow(1.0 - u * u, lerpf(0.85, 0.56, rd) if y > float(p["cy"]) else lerpf(0.7, 0.5, rd))


# 乳根与耻骨附近皮肤贴近截面中心。把射线起点往背侧移，避免相邻点向两侧发散。
# 只改射线，不改目标椭圆。前庭不跟随膨腹，皮肤在其上方至下肩之间收束。
func _skin_ray_shift(y: float, dz: float, f: float, rd: float) -> float:
	return 0.065 * f * rd * smoothstep(-0.09, -0.03, dz) * smoothstep(0.09, 0.135, absf(y))


# 解 (t ux / ax)^2 + ((t uz - shift) / az)^2 = 1，取正根。
func _skin_ray_radius(radius: float, shift: float, uz: float, az: float) -> float:
	var b := shift / az
	var h := b * uz * radius / az
	return radius * (h + sqrt(maxf(1.0 - b * b + h * h, 0.0)))


func _belly_low_mask(y: float, a0: float, b0: float) -> float:
	var rd := float(_belly_params.get("round", 0.0))
	return smoothstep(a0 - 0.025 * rd, b0 - 0.04 * rd, y)


## 肠子前移填充比例按来源分：子宫气球占的那部分腹腔由子宫填，肠子不再往前追。
func _belly_gut_share() -> float:
	var g := float(belly_sources.get("gut", 0.0))
	var u := float(belly_sources.get("uterus", 0.0))
	return 1.0 if u <= 1e-3 else g / maxf(g + u, 1e-3)


## CPU 复刻 belly_common.belly_gut_offset（ab 坐标）。
func belly_gut_offset_ab(l: Vector3) -> Vector3:
	if not belly_active():
		return Vector3.ZERO
	var p := _belly_params
	var f := _belly_f(l.y)
	if f <= 0.0:
		return Vector3.ZERO
	var pr := _profile_at(l.y)   # (半宽, 前 z, 后 z)
	var z0 := pr.z + 0.035
	var r := clampf((l.z - z0) / maxf(pr.y - z0, 0.02), 0.0, 1.0) * _belly_low_mask(l.y, -0.17, -0.11) * (1.0 - smoothstep(0.16, 0.23, l.y)) * float(p["gut_on"])
	var t := maxf(float(p["cz"]) + float(p["rz_f"]) * f - BELLY_GUT_MARGIN - pr.y + 0.02, 0.0) * BELLY_GUT_FILL * _belly_gut_share()
	var sx := maxf((float(p["rx"]) * f - 0.03) / maxf(pr.x - 0.015, 0.03) - 1.0, 0.0)
	return (Vector3(l.x * sx, 0.0, t) + belly_jig * f) * r


## CPU 复刻 organ_common_extra.belly_skin_offset（ab 坐标，depth = 体表内侧深度）。
func belly_skin_offset_ab(l: Vector3, hx: float = -1.0, depth: float = 0.0, with_jig := true) -> Vector3:
	if not belly_active():
		return Vector3.ZERO
	var p := _belly_params
	var f := _belly_f(l.y)
	var d := Vector2(l.x, l.z - float(p["cz"]))
	var shift := _skin_ray_shift(l.y, d.y, f, float(p["round"]))
	d.y += shift
	var tp := d.length()
	if f <= 0.0 or tp < 1e-5:
		return Vector3.ZERO
	if hx < 0.0:
		hx = _profile_at(l.y).x
	var u := d / tp
	# 射线到达截面最宽处之前越过 z = cz 才用前半椭圆。
	var axx := maxf(float(p["rx"]) * f, 1e-4)
	var front := u.y * axx > shift * absf(u.x)
	var ax := Vector2(axx, maxf((float(p["rz_f"]) if front else float(p["rz_b"])) * f, 1e-4))
	var q := Vector2(u.x / ax.x, u.y / ax.y)
	var tb := 1.0 / sqrt(maxf(q.dot(q), 1e-8))
	if shift > 0.0:
		tb = _skin_ray_radius(tb, shift, u.y, ax.y)
	var ts := tp + depth
	const W := 0.022
	var h := clampf(0.5 + 0.5 * (ts - tb) / W, 0.0, 1.0)
	var nt := lerpf(tb, ts, h) + W * h * (1.0 - h)
	var m := smoothstep(-0.170, -0.140, l.y) * _belly_low_mask(l.y, -0.19, -0.125) * (1.0 - smoothstep(0.16, 0.23, l.y)) * (1.0 - smoothstep(hx + 0.005, hx + 0.03, absf(l.x))) * float(p["skin_on"])
	var sag := 0.09 * float(p.get("round", 0.0)) * smoothstep(float(p["cy"]), float(p["cy"]) - 0.08, l.y)
	return Vector3(u.x, -sag, u.y) * ((nt - ts) * m) + (belly_jig if with_jig else Vector3.ZERO) * (clampf((nt - ts) / 0.06, 0.0, 1.0) * m)


## t202u：世界坐标版皮肤膨腹位移（手术切割预览 / 射线拾取用，与 belly_skin_offset 着色器同一公式，含 jiggle）。
## 用 _frame（与 _push_uniforms 写入着色器 ab 轴同一份）；本 OrganRig 的膨腹状态，各克隆体互不影响。
func belly_skin_offset_world(p_world: Vector3, hx: float = -1.0, depth: float = 0.0) -> Vector3:
	if not belly_active():
		return Vector3.ZERO
	var l: Vector3 = _frame.affine_inverse() * p_world
	return _frame.basis * belly_skin_offset_ab(l, hx, depth)


## 批量版：posed 世界点 → 位移后的世界点（膨腹不开时原样返回）。公式与 belly_skin_offset_ab 逐项一致，
## 但把参数提到循环外、腹部高度区间外的点直接跳过、躯干半宽限幅只在 |x| 大时才查剖面，手术悬停拾取每帧也够快。
func belly_skin_displace_world(pts: PackedVector3Array) -> PackedVector3Array:
	return _displace_skin(pts, _frame, belly_jig)


func _displace_skin(pts: PackedVector3Array, frame: Transform3D, jig: Vector3) -> PackedVector3Array:
	if not belly_active():
		return pts
	var out := pts.duplicate()
	var inv: Transform3D = frame.affine_inverse()
	var bas: Basis = frame.basis
	var p := _belly_params
	var cy := float(p["cy"])
	var ry_up := float(p["ry_up"])
	var ry_lo := float(p["ry_lo"])
	var cz := float(p["cz"])
	var rx := float(p["rx"])
	var rzf := float(p["rz_f"])
	var rzb := float(p["rz_b"])
	var rd := float(p.get("round", 0.0))
	var skin_on := float(p["skin_on"])
	var e_up := lerpf(0.85, 0.56, rd)
	var e_lo := lerpf(0.7, 0.5, rd)
	var lm_a := -0.19 - 0.025 * rd
	var lm_b := -0.125 - 0.04 * rd
	const W := 0.022
	var y_hi := minf(cy + ry_up, 0.23)
	var y_lo := cy - ry_lo
	for i in pts.size():
		var l: Vector3 = inv * pts[i]
		var y := l.y
		if y >= y_hi or y <= y_lo:
			continue
		var up := y > cy
		var u1 := (y - cy) / maxf(ry_up if up else ry_lo, 1e-3)
		var f := 0.0 if u1 * u1 >= 1.0 else pow(1.0 - u1 * u1, e_up if up else e_lo)
		var dx := l.x
		var shift := _skin_ray_shift(y, l.z - cz, f, rd)
		var dz := l.z - cz + shift
		var tp := sqrt(dx * dx + dz * dz)
		if f <= 0.0 or tp < 1e-5:
			continue
		var ux := dx / tp
		var uz := dz / tp
		var axx := maxf(rx * f, 1e-4)
		var axz := maxf((rzf if uz * axx > shift * absf(ux) else rzb) * f, 1e-4)
		var qx := ux / axx
		var qz := uz / axz
		var tb := 1.0 / sqrt(maxf(qx * qx + qz * qz, 1e-8))
		if shift > 0.0:
			tb = _skin_ray_radius(tb, shift, uz, axz)
		var h := clampf(0.5 + 0.5 * (tp - tb) / W, 0.0, 1.0)
		var nt := lerpf(tb, tp, h) + W * h * (1.0 - h)
		var hx := 1.0
		if absf(dx) > 0.09:
			hx = _profile_at(y).x
		var m := smoothstep(-0.170, -0.140, y) * smoothstep(lm_a, lm_b, y) * (1.0 - smoothstep(0.16, 0.23, y)) * (1.0 - smoothstep(hx + 0.005, hx + 0.03, absf(dx))) * skin_on
		if m <= 0.0:
			continue
		var sag := 0.09 * rd * smoothstep(cy, cy - 0.08, y)
		var o := Vector3(ux, -sag, uz) * ((nt - tp) * m) + jig * (clampf((nt - tp) / 0.06, 0.0, 1.0) * m)
		out[i] = pts[i] + bas * o
	return out


## 世界坐标版（GutRoute 蒙皮后调用：内窥镜路径 / 气球 / 路线标签跟着位移后的肠管）。
func belly_gut_offset_world(p_world: Vector3, kind := "", along := 0.0) -> Vector3:
	if not gut_deform_active():
		return Vector3.ZERO
	var l: Vector3 = _frame.affine_inverse() * p_world
	var o := belly_gut_offset_ab(l)
	o += uterus_gut_push_ab(l + o)
	o += _unfold.baked_offset(kind, along)
	return _frame.basis * o


## 肠子有任何膨腹 / 子宫挤肠位移（GutRoute 路线、内窥镜、气球跟随用）。
func gut_deform_active() -> bool:
	return belly_active() or float(_uinf.get("gut", 0.0)) > 1e-4


## 膨腹后前腹壁中线该高度的 z（ab）：rest = 静止，now = 膨胀后。测试 / 调参用。
func belly_front_z(y: float = 0.0) -> Dictionary:
	var pr := _profile_at(y)
	var l := Vector3(0.0, y, pr.y)
	return {"rest": pr.y, "now": pr.y + belly_skin_offset_ab(l).z}


## 帧末读取本帧最终姿态和压力。直接遍历登记表，避免临时节点列表。
func _sync_belly_fx(dt := 0.0) -> void:
	for id in gut_anchors:
		var anchor: GutAnchor = gut_anchors[id]
		var mi := anchor.overlay
		if not is_instance_valid(mi):
			continue
		var wall = sample_gut_anchor(id, dt)
		if wall == null:
			continue
		# C1 已包含蒙皮和膨腹。局部 XY 是截面，Z 是轴向米数。
		var frame := Transform3D(Basis(wall.b1, wall.b2, wall.tangent), wall.center)
		if mi.global_transform != frame:
			mi.global_transform = frame
		var eat := 0.0 if anchor.on_rope else _gut_eat_at(anchor.tube, anchor.mesh_along)
		var fx := Vector2(maxf(0.0, wall.radius / maxf(anchor._radius, 1e-8) - eat), 1.0 - eat)
		if fx != anchor.last_fx:
			anchor.last_fx = fx
			mi.material_override.set_shader_parameter(&"fx_section", fx)


## ======================= t190u / t195u（0.4.92）膨腹惯性颤动 =======================
## 稳定管线对齐乳摇（见 belly_jiggle.gd）：腹壁质点弹簧阻尼（世界系，240Hz 固定子步，锚点帧内插值）+ 转身 / 转视角切向惯性，
## 不再对肚脐位置做逐帧二阶差分。结果 belly_jig（ab 位移，上限约 3.6 cm × k，平腹 0）按鼓起量叠加到皮肤 / 肠子，
## 且每帧只算一次、同一帧内一次写到所有共享腹部形变的材质（第一 / 第三人称、皮肤、手术壁、断面、肠管）。
const BellyJiggleScript = preload("res://scripts/organs/belly_jiggle.gd")
var belly_jig := Vector3.ZERO
var _bjig = BellyJiggleScript.new()
var _jig_carrier_host: Node = null


func _belly_carrier() -> Variant:
	if _jig_carrier_host == null or not is_instance_valid(_jig_carrier_host):
		_jig_carrier_host = null
		var n: Node = get_parent()
		for _i in 4:
			if n == null:
				break
			if n.has_method("vehicle_carrier"):
				_jig_carrier_host = n
				break
			n = n.get_parent()
	if _jig_carrier_host == null:
		return null
	return _jig_carrier_host.call("vehicle_carrier")


func _step_belly_jiggle(dt: float) -> void:
	if dt <= 0.0 or belly_ratio <= 1e-4:
		_bjig.reset()
		belly_jig = Vector3.ZERO
		_jig_prev_k = belly_ratio
		return
	# 膨胀度变化给一点前后回弹（有界：总量 ≈ Δk × 0.15 m/s）
	var dk := clampf(belly_ratio - _jig_prev_k, -0.05, 0.05)
	_jig_prev_k = belly_ratio
	if absf(dk) > 1e-5:
		_bjig.impulse(Vector3(0.0, 0.0, dk * 0.15))
	belly_jig = _bjig.step(_frame, belly_ratio, dt, _belly_carrier())


var _jig_prev_k := 0.0


## 观察模式相机环绕角速度（player_controller 每帧推，和乳摇 push_view_spin 同源）。
func push_view_spin(yaw_vel: float, pitch_vel: float) -> void:
	_bjig.push_view_spin(yaw_vel, pitch_vel)


## 测试 / 外部冲击：直接给颤动速度（ab，m/s）。
func belly_jiggle_impulse(v_ab: Vector3) -> void:
	_bjig.impulse(v_ab)


## 调试：膨腹颤动物理对象（belly_jiggle.gd）。
func belly_jiggle_state() -> RefCounted:
	return _bjig


## ======================= t189u（0.4.89）膨腹部位偏置 =======================
## 设置拉条 = 整体均匀基值（无偏置）。真实膨胀时按体内各部位的容量占比把膨腹重心上下移：
## 胃 / 食管多 → 上腹（重心上移 BELLY_BIAS_STOMACH）；小肠 / 大肠 → 脐周（0）；体内子宫气球 → 下腹（下移，体积很大时淡出、推满整个腹腔）。
## 只改 belly_a.y（球心高度）这一个已有 uniform，形状仍是同一个圆润场，法线 / 肠子内包络同步。
const BELLY_BIAS_STOMACH := 0.055
const BELLY_BIAS_UTERUS := -0.04
var belly_region_ml := {"stomach": 0.0, "gut": 0.0, "uterus": 0.0}
var belly_bias_dy := 0.0          # 当前（平滑后）的重心偏移（m，+ 上）


func _belly_region_target() -> float:
	var st := float(belly_region_ml["stomach"])
	var gt := float(belly_region_ml["gut"])
	var ut := float(belly_region_ml["uterus"])
	var tot := st + gt + ut
	if tot <= 1e-3:
		return 0.0
	var k_ph := belly_physical_ratio()
	var dy := (BELLY_BIAS_STOMACH * st + BELLY_BIAS_UTERUS * (1.0 - smoothstep(0.5, 1.0, k_ph)) * ut) / tot
	# 测试拉条占主导时回到均匀基值
	return dy * clampf(k_ph / maxf(belly_target, 1e-4), 0.0, 1.0)


func _count_belly_regions() -> void:
	var st := 0.0
	var gt := 0.0
	var gp = _gut_physics
	if gp != null and bool(gp.ok):
		for r in gp.segments.segs:
			var ml := float(r.get("gas_ml", 0.0)) + float(r.get("fluid_ml", 0.0)) + float(gp.balloon_ml(int(r["id"])))
			if str(r["kind"]) == "stomach" or str(r["kind"]) == "esophagus":
				st += ml
			else:
				gt += ml
		gt += float(gp.cavity_gas_ml) + float(gp.cavity_fluid_ml)   # t192u：腹腔游离积液 / 积气按中腹（腹腔整体）计入
	belly_region_ml["stomach"] = st
	belly_region_ml["gut"] = gt
	belly_region_ml["uterus"] = float(belly_sources.get("uterus", 0.0))


## ======================= t183u / t184u（0.4.89）子宫气球巨胀 =======================
## 子宫气球工具（uterus_balloon_tool.gd）每帧调 set_uterus_balloon；这里换算成椭球并写 uinf_* uniform（变了才写）。
## 体内：子宫 + 宫腔重映射到椭球（下端漏斗接宫颈），椭球受当前膨腹腹壁约束（前、侧、上留 3 cm），肠子被挤出椭球；
##   体内体积写入 belly_sources["uterus"] → 同一套圆润膨腹。
## 脱垂：只重映射体外脱垂子宫模型（锚点 = 阴道口颈部，球朝脱出方向长大，宫口在外端）；按体内占比 in_frac 才计入膨腹 / 挤肠。
const UB_STAGE_A_ML := 45.0       # 前一小段：钢球式局部撑开（球径 16 → 44 mm）
const UB_STAGE_B_ML := 150.0      # 到这里完全过渡到椭球巨胀
const UB_VIS_GAIN := 1.35         # 视觉半径 = 1.35 × 等体积球半径
const UB_WALL := 0.006            # 巨胀后子宫外壁厚
var _ub := {}                     # set_uterus_balloon 的输入
var _uinf := {}                   # 当前椭球参数（测试 / CPU 镜像读）
var _uinf_last := []
var _uinf_targets: Array = []     # 当前写了 uinf_a 的材质


func set_uterus_balloon(ml: float, c0_ab: Vector3, anchor_ab: Vector3, prolapse_mode: bool = false, out_dir_ab: Vector3 = Vector3.ZERO, in_frac: float = 1.0, model_mats: Array = []) -> void:
	_ub = {"ml": maxf(ml, 0.0), "c0": c0_ab, "anchor": anchor_ab, "prolapse": prolapse_mode, "out": out_dir_ab, "in": clampf(in_frac, 0.0, 1.0), "mats": model_mats}
	belly_sources["uterus"] = maxf(ml, 0.0) * clampf(in_frac, 0.0, 1.0)


func clear_uterus_balloon() -> void:
	_ub = {}
	belly_sources["uterus"] = 0.0
	_step_uterus_inflate()


func uterus_inflate_params() -> Dictionary:
	return _uinf


static func ub_vis_radius(ml: float) -> float:
	return UB_VIS_GAIN * pow(3.0 * maxf(ml, 0.0) * 1e-6 / (4.0 * PI), 1.0 / 3.0)


func _step_uterus_inflate() -> void:
	var p := {}
	if not _ub.is_empty() and float(_ub["ml"]) > UB_STAGE_A_ML:
		if bool(_ub["prolapse"]):
			p = _uterus_ellipsoid()
		else:
			p = _ub_internal_fit()
	_uinf = p
	var targets: Array = []
	var a := Vector4.ZERO
	var b := Vector4.ZERO
	var e := Vector4.ZERO
	var pp := Vector4.ZERO
	if not p.is_empty():
		var c0: Vector3 = p["c0"]
		var c1: Vector3 = p["c1"]
		var E: Vector3 = p["E"]
		var A: Vector3 = p["anchor"]
		a = Vector4(c0.x, c0.y, c0.z, float(p["w"]))
		b = Vector4(c1.x, c1.y, c1.z, UB_WALL)
		e = Vector4(E.x, E.y, E.z, float(p["gut"]))
		pp = Vector4(A.x, A.y, A.z, float(p["fade"]))
		if bool(p["prolapse"]):
			for m in (_ub.get("mats", []) as Array):
				if m is ShaderMaterial:
					targets.append(m)
		else:
			for k in ["uterus", "uterus_cavity"]:
				for mi in viscera_meshes(k):
					var sm := (mi as MeshInstance3D).material_override as ShaderMaterial
					if sm and not targets.has(sm):
						targets.append(sm)
	var snap := [a, b, e, pp, targets.size(), _all_mats.size()]
	if snap == _uinf_last:
		return
	_uinf_last = snap
	for m in _uinf_targets:
		if is_instance_valid(m) and not targets.has(m):
			(m as ShaderMaterial).set_shader_parameter("uinf_a", Vector4.ZERO)
	for m in _all_mats:
		m.set_shader_parameter("uinf_b", b)
		m.set_shader_parameter("uinf_e", e)
		m.set_shader_parameter("uinf_p", pp)
	for m in targets:
		var sm2 := m as ShaderMaterial
		var cav := false
		for mi2 in viscera_meshes("uterus_cavity"):
			if (mi2 as MeshInstance3D).material_override == sm2:
				cav = true
		sm2.set_shader_parameter("uinf_a", a)
		sm2.set_shader_parameter("uinf_b", Vector4(b.x, b.y, b.z, 0.0 if cav else b.w))
		sm2.set_shader_parameter("uinf_e", e)
		sm2.set_shader_parameter("uinf_p", pp)
	_uinf_targets = targets


## 椭球：c0 源中心、c1 椭球中心、E 半轴、anchor 锚点、w 重映射强度、gut 挤肠强度。
# 只缓存体内腹壁拟合。工具的体积、宫颈和源中心保持原精度。
func _ub_internal_fit() -> Dictionary:
	_ub_skin_samples()
	var key := [_ub["ml"], _ub["c0"], _ub["anchor"], ub_skin_builds]
	if key != _ub_fit_key:
		_ub_fit_cache = _uterus_ellipsoid()
		_ub_fit_key = key
	if not belly_active() or belly_jig.is_zero_approx():
		return _ub_fit_cache
	var p := _ub_fit_cache.duplicate()
	var center: Vector3 = p["c1"]
	var front := Vector3(0.0, center.y, _profile_at(center.y).y)
	var dz := belly_skin_offset_ab(front, -1.0, 0.0, false).z
	p["c1"] = center + belly_jig * clampf(dz / 0.06, 0.0, 1.0)
	return p


func _uterus_ellipsoid() -> Dictionary:
	var ml := float(_ub["ml"])
	var w := smoothstep(UB_STAGE_A_ML, UB_STAGE_B_ML, ml)
	var rv := ub_vis_radius(ml)
	var c0: Vector3 = _ub["c0"]
	var A: Vector3 = _ub["anchor"]
	if bool(_ub["prolapse"]):
		var d: Vector3 = _ub["out"]
		d = d.normalized() if d.length_squared() > 1e-8 else Vector3(0, -1, 0)
		var Ep := Vector3(rv, rv, rv)
		var inf := float(_ub["in"])
		return {"c0": c0, "c1": A + d * rv * 0.95, "E": Ep, "anchor": A, "w": w, "gut": 0.0, "fade": 0.02, "prolapse": true, "rv": rv, "in": inf}
	var ax := uterus_rest_axis_ab()
	if ax.length_squared() < 1e-8:
		ax = Vector3(0, 0.95, 0.3)
	ax = ax.normalized()
	var bp := _belly_params if not _belly_params.is_empty() else belly_params(0.0)
	var fit_c := Vector3(0.0, float(bp["cy"]), float(bp["cz"]) + float(bp["rz_f"]) * 0.45)
	var fd := (fit_c - A).normalized()
	var dirc := ax.lerp(fd, clampf(rv / 0.14, 0.0, 1.0)).normalized()
	var E := Vector3(rv, rv * 1.08, rv)
	var q := Vector3(dirc.x / E.x, dirc.y / E.y, dirc.z / E.z)
	var c1 := A + dirc * (0.92 / maxf(q.length(), 1e-4))
	# 腹壁约束：前 / 侧 / 上离当前（平滑后的）膨胀腹壁至少 3 cm；后不过脊柱前 3 cm。
	var pr := _profile_at(c1.y)
	var fz: float = pr.y + belly_skin_offset_ab(Vector3(0, c1.y, pr.y), pr.x, 0.0, false).z - 0.03
	var bz := pr.z + 0.03
	var zmin := maxf(c1.z - E.z, bz)
	var zmax := minf(c1.z + E.z, fz)
	if zmax - zmin < 0.03:
		zmax = zmin + 0.03
	c1.z = (zmin + zmax) * 0.5
	E.z = (zmax - zmin) * 0.5
	var hx := pr.x
	if belly_active():
		hx = maxf(hx, float(bp["rx"]) * _belly_f(c1.y))
	E.x = clampf(E.x, 0.015, maxf(hx - 0.03, 0.03))
	var ytop := minf(float(bp["cy"]) + float(bp["ry_up"]) * 0.85, 0.15)
	var ymax := minf(c1.y + E.y, ytop)
	var ymin := minf(c1.y - E.y, ymax - 0.03)
	c1.y = (ymin + ymax) * 0.5
	E.y = (ymax - ymin) * 0.5
	# t199u：上面的约束只看椭球中心高度的前腹壁；2000 ml 左右上前壁 / 侧前壁会顶出膨胀腹壁。
	# 用真实子宫顶点走同一重映射（含外壁厚），对照膨胀后皮肤的前 / 侧包络，整体后移并收小前半轴 / 侧半轴，留 UB_SKIN_MARGIN。
	var fit := _fit_uterus_in_belly(c0, c1, E, A, w)
	c1 = fit[0]
	E = fit[1]
	return {"c0": c0, "c1": c1, "E": E, "anchor": A, "w": w, "gut": w, "fade": 0.012, "prolapse": false, "rv": rv, "in": 1.0}


const UB_SKIN_MARGIN := 0.016
const UB_FIT_CELL := 0.012
var _ub_skin_cache: Dictionary = {}      # 变形后皮肤采样（ab），按膨腹状态缓存
var _ub_skin_key := ""
var _ub_uter_cache: PackedVector3Array = PackedVector3Array()   # 休息子宫外表面采样（ab）
var _ub_fit_cache := {}
var _ub_fit_key: Array = []


## t223u（0.4.105）：拟合用的皮肤包络。以前每次膨腹状态变化（键里还含每帧都在变的颤动 belly_jig）都对两块皮肤整网 CPU 蒙皮 +
## 每三角 7 点（约 20 万点）逐点查剖面 / 字典 ≈ 1.1 s；子宫气球巨胀时每帧重采样 → 叠加膨腹 / 颤动时卡成幻灯片。
## 现在：静止皮肤只在躯干姿态变化时采一次（与 _ensure_belly_hf 同一签名判定），并压成外壳——按（高度 5 mm × 绕躯干截面中心角 2.9°）
## 每格只留最外一点（膨腹位移沿截面径向单调外推，最外点推完仍是最外点）；之后每次只把这几千点走一遍解析膨腹位移。
const UB_SHELL_DY := 0.005
const UB_SHELL_DA := 0.05
var _ub_rest_pts := PackedVector3Array()
var _ub_rest_hx := PackedFloat32Array()     # 每点所在高度的躯干剖面 (半宽, 前 z, 后 z)，拆成三组
var _ub_rest_zf := PackedFloat32Array()
var _ub_rest_zb := PackedFloat32Array()
var _ub_rest_sig := Transform3D()
var _ub_rest_n := -1
var ub_rest_builds := 0
var ub_skin_builds := 0
const UB_ENV_PERIOD := 0.1
var _ub_env_age := 1e9
var _ub_env_ratio := 0.0


func _ub_rest_samples() -> PackedVector3Array:
	var sig := _belly_hf_signature()
	if not _ub_rest_pts.is_empty() and _ub_rest_n == skin_meshes.size() and sig.origin.distance_to(_ub_rest_sig.origin) < 0.004 and sig.basis.x.normalized().dot(_ub_rest_sig.basis.x.normalized()) > 0.9995:
		return _ub_rest_pts
	_ub_rest_sig = sig
	_ub_rest_n = skin_meshes.size()
	var best := {}    # Vector2i(高度格, 角度格) -> [半径, 点]
	var inv := _frame.affine_inverse()
	var prow := {}
	for mi in skin_meshes:
		if mi == null or mi.mesh == null:
			continue
		for surf in posed_surfaces_world(mi):
			var sv: PackedVector3Array = (surf as Dictionary)["verts"]
			var si: PackedInt32Array = (surf as Dictionary)["idx"]
			for t in range(0, si.size() - 2, 3):
				var a := sv[si[t]]
				var b := sv[si[t + 1]]
				var c := sv[si[t + 2]]
				for q in [a, b, c, (a + b) * 0.5, (b + c) * 0.5, (c + a) * 0.5, (a + b + c) / 3.0]:
					var l: Vector3 = inv * (q as Vector3)
					if l.y < -0.2 or l.y > 0.17:
						continue
					var ky := floori(l.y / UB_SHELL_DY)
					var pr: Vector3
					if prow.has(ky):
						pr = prow[ky]
					else:
						pr = _profile_at((float(ky) + 0.5) * UB_SHELL_DY)
						prow[ky] = pr
					if absf(l.x) > pr.x + 0.035:
						continue   # 手臂
					var zc := 0.5 * (pr.y + pr.z)
					var dz := l.z - zc
					var ang := atan2(l.x, dz)
					if absf(ang) > 2.3:
						continue   # 背侧：前壁 / 侧壁包络都用不到
					var rr := l.x * l.x + dz * dz
					var key := Vector2i(ky, floori(ang / UB_SHELL_DA))
					var cur = best.get(key)
					if cur == null or rr > float((cur as Array)[0]):
						best[key] = [rr, l]
	_ub_rest_pts = PackedVector3Array()
	_ub_rest_hx = PackedFloat32Array()
	_ub_rest_zf = PackedFloat32Array()
	_ub_rest_zb = PackedFloat32Array()
	for k in best:
		var l2: Vector3 = (best[k] as Array)[1]
		var pr2: Vector3 = prow[(k as Vector2i).x]
		_ub_rest_pts.append(l2)
		_ub_rest_hx.append(pr2.x)
		_ub_rest_zf.append(pr2.y)
		_ub_rest_zb.append(pr2.z)
	ub_rest_builds += 1
	_ub_skin_key = ""
	_ub_skin_cache.clear()
	_ub_uter_cache.clear()
	return _ub_rest_pts


func _ub_skin_samples() -> Dictionary:
	var rest := _ub_rest_samples()
	# 颤动（belly_jig）是瞬时晃动，不进键：拟合按不晃的膨胀腹壁算，再整体跟随颤动。
	# 膨腹比例按 0.004 取整进键（前壁差约 1 mm，远小于 16 mm 余量），渐变过程中不必每帧重算。
	var key := "%d|%d|%d|%d" % [roundi(belly_ratio * 250.0), roundi(belly_bias_dy * 2000.0), rest.size(), ub_rest_builds]
	if key == _ub_skin_key and not _ub_skin_cache.is_empty():
		return _ub_skin_cache
	# 膨大时最多 10 Hz。回缩时立即收紧包络，避免按旧腹壁尺寸拟合。
	if not _ub_skin_cache.is_empty() and _ub_env_age < UB_ENV_PERIOD and belly_ratio >= _ub_env_ratio:
		return _ub_skin_cache
	_ub_env_ratio = belly_ratio
	_ub_env_age = 0.0
	var front := {}    # Vector2i(x, y) -> 最大 z（前腹壁）
	var side := {}     # Vector2i(z, y) -> 最大 |x|（侧腹壁，只取躯干）
	var disp := _displace_skin(rest, Transform3D.IDENTITY, Vector3.ZERO)
	for i in disp.size():
		var l: Vector3 = disp[i]
		var hx := _ub_rest_hx[i]
		if absf(l.x) > hx + 0.035:
			continue   # 推宽后超出剖面的点（与旧版同一判定）
		var ky := int(floor(l.y / UB_FIT_CELL))
		var zb := _ub_rest_zb[i]
		if l.z > zb + 0.5 * (_ub_rest_zf[i] - zb):
			var kf := Vector2i(int(floor(l.x / UB_FIT_CELL)), ky)
			front[kf] = maxf(float(front.get(kf, -1e9)), l.z)
		if absf(l.x) > 0.5 * hx:
			var ks := Vector2i(int(floor(l.z / UB_FIT_CELL)), ky)
			side[ks] = maxf(float(side.get(ks, -1e9)), absf(l.x))
	_ub_skin_cache = {"front": front, "side": side}
	_ub_skin_key = key
	ub_skin_builds += 1
	return _ub_skin_cache


func _ub_uterus_samples() -> PackedVector3Array:
	if not _ub_uter_cache.is_empty():
		return _ub_uter_cache
	var inv := _frame.affine_inverse()
	for mi in viscera_meshes("uterus"):
		var m := mi as MeshInstance3D
		if m == null or m.mesh == null:
			continue
		for surf2 in posed_surfaces_world(m):
			for q in ((surf2 as Dictionary)["verts"] as PackedVector3Array):
				_ub_uter_cache.append(inv * q)
	if _ub_uter_cache.is_empty():
		_ub_uter_cache.append(Vector3(INF, INF, INF))
	return _ub_uter_cache


func _ub_offset(p: Vector3, c0: Vector3, c1: Vector3, E: Vector3, A: Vector3, w: float, thick: float) -> Vector3:
	var n := (p - c0 + Vector3(0, 1e-6, 0)).normalized()
	var t := c1 + n * (E + Vector3(thick, thick, thick))
	var pin := smoothstep(0.55, 0.97, n.dot((A - c0 + Vector3(0, 1e-6, 0)).normalized()))
	t = t.lerp(A + (t - A) * 0.18, pin * pin)
	return (t - p) * w * smoothstep(0.003, 0.012, p.distance_to(A))


## 返回 [超出前壁量, 超出侧壁量]（相对留 UB_SKIN_MARGIN 的内表面，>0 = 太靠外）。
func _ub_violation(c0: Vector3, c1: Vector3, E: Vector3, A: Vector3, w: float) -> Vector2:
	var env := _ub_skin_samples()
	var front: Dictionary = env["front"]
	var side: Dictionary = env["side"]
	var vf := -1e9
	var vs := -1e9
	var pts := _ub_uterus_samples()
	for i in range(0, pts.size(), 2):
		var q := pts[i]
		if not q.is_finite():
			continue
		var m := q + _ub_offset(q, c0, c1, E, A, w, UB_WALL)
		if m.y < -0.15 or m.y > 0.16:
			continue
		var ky := int(floor(m.y / UB_FIT_CELL))
		if m.z > -0.01:
			var kx := int(floor(m.x / UB_FIT_CELL))
			# 本格有前壁采样就用本格；否则用邻格里最靠后的前壁 z（保守，不把旁边更凸的皮肤当成本处腹壁）。
			var fz := -1e9
			var own = front.get(Vector2i(kx, ky))
			if own != null:
				fz = float(own)
			else:
				var fm := 1e9
				for dx in range(-1, 2):
					for dy in range(-1, 2):
						var fv = front.get(Vector2i(kx + dx, ky + dy))
						if fv != null:
							fm = minf(fm, float(fv))
				if fm < 1e8:
					fz = fm
			if fz > -1e8:
				vf = maxf(vf, m.z - (fz - UB_SKIN_MARGIN))
		var kz := int(floor(m.z / UB_FIT_CELL))
		var sx := -1e9
		for dz in range(-1, 2):
			for dy2 in range(-1, 2):
				sx = maxf(sx, float(side.get(Vector2i(kz + dz, ky + dy2), -1e9)))
		if sx > -1e8 and m.z > -0.04:
			vs = maxf(vs, absf(m.x) - (sx - UB_SKIN_MARGIN))
	return Vector2(vf, vs)


func _fit_uterus_in_belly(c0: Vector3, c1: Vector3, E: Vector3, A: Vector3, w: float) -> Array:
	if w < 0.05:
		return [c1, E]
	var v := _ub_violation(c0, c1, E, A, w)
	for it in 14:
		if v.x <= 0.0 and v.y <= 0.0:
			break
		if v.x > 0.0:
			# 一半整体后移，一半收前半轴（前壁回收，后壁基本不动）
			var dz := v.x / maxf(w, 0.2)
			var back := minf(dz * 0.5, 0.03)
			c1.z -= back
			E.z = maxf(E.z - (dz - back), 0.02)
		if v.y > 0.0:
			E.x = maxf(E.x - v.y / maxf(w, 0.2), 0.02)
		v = _ub_violation(c0, c1, E, A, w)
	return [c1, E]


## CPU 复刻 belly_common.uterus_inflate_offset（ab）。
func uterus_inflate_offset_ab(p: Vector3, thick: float = 0.0) -> Vector3:
	if _uinf.is_empty():
		return Vector3.ZERO
	var c0: Vector3 = _uinf["c0"]
	var c1: Vector3 = _uinf["c1"]
	var E: Vector3 = _uinf["E"]
	var A: Vector3 = _uinf["anchor"]
	var n := (p - c0 + Vector3(0, 1e-6, 0)).normalized()
	var t := c1 + n * (E + Vector3(thick, thick, thick))
	var pin := smoothstep(0.55, 0.97, n.dot((A - c0 + Vector3(0, 1e-6, 0)).normalized()))
	t = t.lerp(A + (t - A) * 0.18, pin * pin)
	return (t - p) * float(_uinf["w"]) * smoothstep(0.003, float(_uinf["fade"]), p.distance_to(A))


## CPU 复刻 belly_common.uterus_gut_push（ab）。
func uterus_gut_push_ab(p: Vector3) -> Vector3:
	if _uinf.is_empty() or float(_uinf["gut"]) <= 1e-4:
		return Vector3.ZERO
	var e: Vector3 = (_uinf["E"] as Vector3) + Vector3(0.022, 0.022, 0.022)
	var q: Vector3 = (p - (_uinf["c1"] as Vector3)) / e
	var n := (q * Vector3(1.0, 0.4 if q.y < 0.0 else 1.0, 0.3 if q.z > 0.0 else 1.0) + Vector3(0, 1e-5, 0)).normalized()
	var b := q.dot(n)
	var t := sqrt(maxf(b * b - q.dot(q) + 1.0, 0.0)) - b
	return n * e * maxf(t, 0.0) * float(_uinf["gut"])


## 点（ab）在巨胀子宫椭球里的归一化半径（<1 在内）。
func uterus_ellipsoid_q(p: Vector3) -> float:
	if _uinf.is_empty():
		return INF
	var q: Vector3 = (p - (_uinf["c1"] as Vector3)) / (_uinf["E"] as Vector3)
	return q.length()


var _gut_press_tex: Dictionary = {}   # kind -> ImageTexture
var _gut_press_img: Dictionary = {}   # kind -> Image（CPU 副本，测试读这个；无头 dummy 渲染器读不回贴图像素）
## 0.4.84：1024×2 RGBA8。第 0 行：r 扩张 / g 蠕动减弱 / b 损伤度（1-hp/100，肠壁着色器直接变红 + 裂痕）/ a 断裂缺口；
## 第 1 行：rgb 穿孔孔洞朝向（肠壁径向，0.5+0.5d）/ a 穿孔强度。organ.gdshader 按 along 采样，天然跟随蒙皮与扯肠。
const GUT_PRESS_TEX_W := 1024
const GUT_GAP_HALF := 0.009       # 断裂缺口半宽（沿肠弧长，米）
const GUT_HOLE_HALF := 0.0075     # 穿孔孔洞沿肠半长（米）
const GUT_ANTERIOR := Vector3(0.0, 0.3, 0.95)   # 穿孔默认朝向（腹侧，投影到肠壁径向）


## 该肠段「along 每米」（贴图坐标换算用）。
func _gut_apm(r: Dictionary) -> float:
	return absf(float(r["along1"]) - float(r["along0"])) / maxf(float(r["s1"]) - float(r["s0"]), 1e-4)


## 缺口过渡带宽（米）：至少 6 mm，且不小于 1.6 个贴图像素，保证线性过滤后仍有锯齿边。
func _gut_ramp_m(apm: float) -> float:
	return maxf(0.006, 1.6 / (float(GUT_PRESS_TEX_W - 1) * maxf(apm, 1e-4)))


## 实际切口位置（离接头弧长，米）：着色器在 a+锯齿=0.7 处丢弃片元。
func _gut_gap_edge_m(apm: float) -> float:
	return GUT_GAP_HALF + 0.3 * _gut_ramp_m(apm)


## 以 centre（along）为中心、半宽 half_m 的梯形，返回 [[x, k], ...]（k=1 核心，向外线性降到 0）。
func _gut_tex_span(centre: float, apm: float, half_m: float) -> Array:
	var out: Array = []
	var ramp := _gut_ramp_m(apm)
	var span_al := (half_m + ramp) * apm
	var w1 := float(GUT_PRESS_TEX_W - 1)
	var i0 := clampi(int(floor((centre - span_al) * w1)), 0, GUT_PRESS_TEX_W - 1)
	var i1 := clampi(int(ceil((centre + span_al) * w1)), 0, GUT_PRESS_TEX_W - 1)
	for x in range(i0, i1 + 1):
		var d_m := absf(float(x) / w1 - centre) / maxf(apm, 1e-6)
		var k := clampf((half_m + ramp - d_m) / ramp, 0.0, 1.0)
		if k > 0.0:
			out.append([x, k])
	return out


## 穿孔朝向：腹侧方向投影到肠壁径向（与路线切线垂直），写进贴图 / 画创缘共用。
func _gut_perf_dir(tangent: Vector3) -> Vector3:
	var t := tangent.normalized()
	var d := GUT_ANTERIOR - t * GUT_ANTERIOR.dot(t)
	if d.length() < 0.2:
		d = Vector3.UP - t * Vector3.UP.dot(t)
	if d.length() < 0.2:
		d = Vector3.RIGHT - t * Vector3.RIGHT.dot(t)
	return d.normalized()


## t206u：穿孔位置（路线弧长）。内窥镜钻透的孔记在 extra.perf_s，否则 = 段中点。
func gut_perf_s(r: Dictionary) -> float:
	var ex = r.get("extra", {})
	if ex is Dictionary and (ex as Dictionary).has("perf_s"):
		return float(ex["perf_s"])
	return 0.5 * (float(r["s0"]) + float(r["s1"]))


## t206u：穿孔朝向：默认腹侧（_gut_perf_dir），钻孔时绕切线转 extra.perf_ang（对准探头指着的那面肠壁）。
func gut_perf_dir_of(r: Dictionary, tangent: Vector3) -> Vector3:
	var d := _gut_perf_dir(tangent)
	var ex = r.get("extra", {})
	if ex is Dictionary and (ex as Dictionary).has("perf_ang"):
		var a := float(ex["perf_ang"])
		if absf(a) > 1e-5:
			d = d.rotated(tangent.normalized(), a).normalized()
	return d


## t206u：世界方向 world_dir（肠腔中心 → 肠壁）→ 相对默认腹侧穿孔方向绕切线的角度（钻孔记孔位用）。
## 近似：腹侧参考 GUT_ANTERIOR 经躯干帧 _frame 转到世界，投影到蒙皮后切线的法平面里量角。
func gut_wall_angle(s: float, world_dir: Vector3) -> float:
	if _gut_route == null or not bool(_gut_route.ok):
		return 0.0
	var sm: Dictionary = _gut_route.sample(s, true)
	if sm.is_empty():
		return 0.0
	var t := (sm.get("tangent", Vector3.FORWARD) as Vector3).normalized()
	var ref: Vector3 = _frame.basis * GUT_ANTERIOR
	ref = ref - t * ref.dot(t)
	var d := world_dir - t * world_dir.dot(t)
	if ref.length() < 1e-4 or d.length() < 1e-4:
		return 0.0
	return ref.normalized().signed_angle_to(d.normalized(), t)


## ---- t206u 电击痉挛：gut_spasm uniform（每种肠管一个窗口），只在有痉挛时每帧写，结束时写一次 0 ----
const SPASM_PHASE_RATE := 42.0    # 抽搐相位速度（rad/s，≈ 6.7 Hz）
var _spasm_phase := 0.0
var _spasm_pushed := false
var _spasm_win: Dictionary = {}   # kind -> Vector4（测试读）


func _shock_peri_boost() -> float:
	if _gut_physics == null or not bool(_gut_physics.ok):
		return 0.0
	return float(_gut_physics.max_shock_boost())


func gut_spasm_state() -> Dictionary:
	return _spasm_win.duplicate()


func _push_gut_spasm(dt: float) -> void:
	var gp = _gut_physics
	var on: bool = gp != null and bool(gp.ok) and bool(gp.any_spasm())
	if not on and not _spasm_pushed:
		return
	_spasm_phase = fmod(_spasm_phase + dt * SPASM_PHASE_RATE, TAU * 100.0)
	var win: Dictionary = {}
	if on:
		for r in gp.segments.segs:
			var sp := float(r.get("spasm", 0.0))
			if sp <= 0.02:
				continue
			var kind := str(r["kind"])
			var lo := minf(float(r["along0"]), float(r["along1"]))
			var hi := maxf(float(r["along0"]), float(r["along1"]))
			var w: Vector4 = win.get(kind, Vector4(lo, hi, 0.0, _spasm_phase))
			w.x = minf(w.x, lo)
			w.y = maxf(w.y, hi)
			w.z = maxf(w.z, sp)
			win[kind] = w
	_spasm_win = win
	_spasm_pushed = not win.is_empty()
	var done := {}
	for mi in organ_meshes:
		var mat := mi.material_override as ShaderMaterial if mi else null
		if mat == null or done.has(mat):
			continue
		var kind2 := str(mi.get_meta("organ_kind", ""))
		if kind2 in ["small_intestine", "colon", "stomach", "esophagus"]:
			mat.set_shader_parameter("gut_spasm", win.get(kind2, Vector4.ZERO))
			done[mat] = true
	for m in _organ_mats:
		var sm := m as ShaderMaterial
		if sm == null or done.has(sm) or not bool(sm.get_shader_parameter("is_gut")):
			continue
		var texn = sm.get_shader_parameter("albedo_tex")
		var is_small := texn is Texture2D and str((texn as Texture2D).resource_path).find("small") >= 0
		sm.set_shader_parameter("gut_spasm", win.get("small_intestine" if is_small else "colon", Vector4.ZERO))


## 把该 kind 全部肠段的状态写进 1D 贴图：压力扩张 / 蠕动减弱 / 损伤度 / 断裂缺口 / 穿孔孔洞。
func _push_gut_press_windows() -> void:
	var gs = gut_segments()
	if gs == null or not bool(gs.ok):
		return
	for kind in ["small_intestine", "colon", "stomach", "esophagus"]:
		var img := Image.create(GUT_PRESS_TEX_W, 2, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		img.fill_rect(Rect2i(0, 1, GUT_PRESS_TEX_W, 1), Color(0.5, 0.5, 0.5, 0.0))
		for r in gs.segs:
			if str(r["kind"]) != kind:
				continue
			var ruptured := bool(r["ruptured"])
			var p := float(r.get("pressure", 0.0))
			var dmg := clampf((100.0 - float(r["hp"])) / 100.0, 0.0, 1.0)
			var swell := 0.0
			var damp := 0.0
			if p >= 2.0 and not ruptured:
				var pn := clampf(p / 100.0, 0.0, 1.0)
				swell = pn * 0.55
				damp = clampf(pn * 0.75, 0.0, 0.9)
			if dmg > 0.003 and not ruptured:
				swell = maxf(swell, dmg * 0.14)   # 红肿：受伤肠壁略肿
			if dmg <= 0.003 and swell <= 0.0 and not ruptured and not bool(r["perforated"]):
				continue
			var lo := clampf(minf(float(r["along0"]), float(r["along1"])), 0.0, 1.0)
			var hi := clampf(maxf(float(r["along0"]), float(r["along1"])), 0.0, 1.0)
			var i0 := clampi(int(floor(lo * float(GUT_PRESS_TEX_W - 1))), 0, GUT_PRESS_TEX_W - 1)
			var i1 := clampi(int(ceil(hi * float(GUT_PRESS_TEX_W - 1))), 0, GUT_PRESS_TEX_W - 1)
			for x in range(i0, i1 + 1):
				var prev := img.get_pixel(x, 0)
				img.set_pixel(x, 0, Color(maxf(prev.r, swell), maxf(prev.g, damp), maxf(prev.b, dmg), prev.a))
			var apm := _gut_apm(r)
			if ruptured:
				# 两端接头（有邻段的一侧）各开一个锯齿缺口
				var id := int(r["id"])
				var joints: Array = []
				if id > 0:
					joints.append(float(r["along0"]))
				if id < gs.count() - 1:
					joints.append(float(r["along1"]))
				for jc in joints:
					for kx in _gut_tex_span(float(jc), apm, GUT_GAP_HALF):
						var px := int(kx[0])
						var pv := img.get_pixel(px, 0)
						img.set_pixel(px, 0, Color(pv.r, pv.g, pv.b, maxf(pv.a, float(kx[1]))))
			elif bool(r["perforated"]) and _gut_route != null and bool(_gut_route.ok):
				var ps := gut_perf_s(r)
				var sm: Dictionary = _gut_route.sample(ps, false)
				if not sm.is_empty():
					var dir := gut_perf_dir_of(r, sm.get("tangent", Vector3.FORWARD) as Vector3)
					var enc := Color(0.5 + 0.5 * dir.x, 0.5 + 0.5 * dir.y, 0.5 + 0.5 * dir.z, 1.0)
					var mid := 0.5 * (float(r["along0"]) + float(r["along1"]))
					if str(sm.get("kind", "")) == kind:
						mid = float(sm.get("along", mid))
					for kx2 in _gut_tex_span(mid, apm, GUT_HOLE_HALF):
						var px2 := int(kx2[0])
						var pv2 := img.get_pixel(px2, 1)
						if float(kx2[1]) >= pv2.a:
							img.set_pixel(px2, 1, Color(enc.r, enc.g, enc.b, float(kx2[1])))
		_gut_press_img[kind] = img
		if not gut_spread_clamp:
			_envelope.pressure_dirty = true
		_gc_dirty = true
		var tex: ImageTexture = _gut_press_tex.get(kind, null)
		if tex == null:
			tex = ImageTexture.create_from_image(img)
			_gut_press_tex[kind] = tex
		else:
			tex.update(img)
	_apply_gut_press()


func _apply_gut_press() -> void:
	var done := {}
	for mi in organ_meshes:
		var mat := mi.material_override as ShaderMaterial if mi else null
		if mat == null:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		if _gut_press_tex.has(kind):
			mat.set_shader_parameter("gut_press_tex", _gut_press_tex[kind])
		done[mat] = true
	for m in _organ_mats:
		var sm := m as ShaderMaterial
		if sm == null or done.has(sm) or not bool(sm.get_shader_parameter("is_gut")):
			continue
		var texn = sm.get_shader_parameter("albedo_tex")
		var is_small := texn is Texture2D and str((texn as Texture2D).resource_path).find("small") >= 0
		var kind2 := "small_intestine" if is_small else "colon"
		if _gut_press_tex.has(kind2):
			sm.set_shader_parameter("gut_press_tex", _gut_press_tex[kind2])


## ---- t210u 肠管膨胀散开（方案 A + C，回退见 HANDOFF §12.38）----
## A（gut_spread_center）：膨腹位移在肠管截面中心求值（organ.gdshader 用 VERTEX - CUSTOM0.yzw 求中心，传给 organ_offsets 的 lc），
##    整圈同一位移 → 圆管不被拉扁，肠袢中心间距随腹腔扩张（z 最多约 ×2.5、x 约 ×1.4）。与 GutRoute._apply_belly 的中心线 CPU 镜像一致。
## C（gut_spread_clamp）：每个路线节点按邻近「非相邻肠袢」（弧长 ≥ 3 cm）的中心距算允许的最大压力扩张 ka，
##    写 gut_clear_tex（每种肠管 1024×1，r = ka / 1.5，白 = 不夹紧），着色器 smooth-min(扩张, ka)。A 开且膨腹时用膨腹后的中心距（间距增益）。
##    事件驱动：压力 / 膨腹（变化 > 1%）/ 扯肠 / 被扯出 / 内窥镜所在段变化时置脏，最多 10 Hz 重算；不重建网格。
## 两个开关都是全局 static（设置面板「肠管散开 A」「膨胀限位 C」，不存档，默认开）；关掉 = 着色器走旧代码路径（与 0.4.103 相同）。
static var gut_spread_center := true
static var gut_spread_clamp := true
const GUT_CLAMP_LEX := 0.03         # 弧长 3 cm 以内算同一段肠管，不互相限制
const GUT_CLAMP_MARGIN := 0.0006    # 两管表面至少留 0.6 mm
const GUT_CLAMP_SOFT := 0.04        # 着色器软膝宽度（扩张比例）
const GUT_CLAMP_ENC := 1.5          # 贴图 1.0 = 允许扩张 1.5（> 着色器上限 1.2 = 不夹紧）
const GUT_CLAMP_PAIR_K := 0.9       # 邻居表：静止中心距 < (Ri + Rj)·(1 + 0.9) 才可能相碰
const GUT_CLAMP_CELL := 0.025       # 邻居表空间网格（m）
const GUT_CLAMP_PERIOD := 0.1       # 最快 10 Hz
const GUT_CLAMP_COLON_R := 1.15     # 结肠袋外鼓：路线半径 ×1.15
var _gc_pairs := PackedInt32Array()   # 有向对 [i, j, ...]（j 是 i 附近每条别的肠袢上的最近节点）
var _gc_route: Object = null
var _gc_dirty := true
var _gc_t := 0.0
var _gc_last_b := -1.0
var _gc_allow := PackedFloat32Array()   # 每节点允许扩张（≥ GUT_CLAMP_ENC = 不夹紧）
var _gc_demand := PackedFloat32Array()  # 每节点着色器扩张需求（gut_press r × (1 + scope_dil)）
var _gc_r := PackedFloat32Array()      # 每节点外半径（网格 |CUSTOM0.yzw| 在该 along 附近的最大值；没有网格时 = 路线半径）
var _gc_kind_ids: Dictionary = {}       # kind -> 按 along 排序的节点
var _gc_cen := PackedVector3Array()     # 膨腹后中心（ab）缓存
var _gc_cen_key := Vector4(-1.0, 0.0, 0.0, 0.0)
var _gc_tex: Dictionary = {}            # kind -> ImageTexture
var _gc_img: Dictionary = {}            # kind -> Image（测试读）
var _gs_pushed := Vector4(-1.0, -1.0, -1.0, -1.0)
var _gs_mats := -1
var gut_clamp_last_usec := 0
var gut_clamp_builds := 0


var _unfold_age := 0.0
var _unfold_ratio := 0.0
var _envelope := preload("res://scripts/organs/belly_envelope.gd").new()
var _unfold := preload("res://scripts/organs/gut_unfold.gd").new()


func gut_unfold_solver():
	_unfold_age = 0.0
	_unfold_ratio = belly_ratio
	_unfold.sync(self, belly_envelope())
	return _unfold


func belly_envelope():
	if _gut_route != null and _gut_route.ok and _gc_route != _gut_route:
		_gc_build_pairs()
	_envelope.sync(self)
	return _envelope


func mark_gut_clamp_dirty() -> void:
	_gc_dirty = true


func _step_gut_spread(dt: float) -> void:
	var gsv := Vector4(1.0 if gut_spread_center else 0.0, 1.0 if gut_spread_clamp else 0.0, GUT_CLAMP_SOFT, 0.0)
	if gsv != _gs_pushed or _all_mats.size() != _gs_mats:
		_gs_pushed = gsv
		_gs_mats = _all_mats.size()
		for m in _all_mats:
			if m != null:
				m.set_shader_parameter("gut_spread", gsv)
		_gc_dirty = true
	if not gut_spread_clamp:
		return
	if gut_spread_center and absf(belly_ratio - _gc_last_b) > 0.01:
		_gc_dirty = true
	_gc_t += dt
	if _gc_dirty and (_gc_t >= GUT_CLAMP_PERIOD or dt <= 0.0):
		refresh_gut_clamp()


func _gc_radius(i: int) -> float:
	if i < _gc_r.size() and _gc_r[i] > 0.0:
		return _gc_r[i]
	var r := float(_gut_route.R[i])
	return r * GUT_CLAMP_COLON_R if str(_gut_route.K[i]) == "colon" else r


## 节点外半径：每种肠管网格的顶点按 along 归到最近节点，取 |CUSTOM0.yzw| 最大值（结肠袋 / 胃壁外鼓都算进去）。
func _gc_build_radii() -> void:
	var n: int = _gut_route.P.size()
	_gc_kind_ids = {}
	for i in n:
		var k := str(_gut_route.K[i])
		if not _gc_kind_ids.has(k):
			_gc_kind_ids[k] = []
		(_gc_kind_ids[k] as Array).append(i)
	for k in _gc_kind_ids:
		(_gc_kind_ids[k] as Array).sort_custom(func(x, y): return float(_gut_route.A[x]) < float(_gut_route.A[y]))
	_gc_r = PackedFloat32Array()
	_gc_r.resize(n)
	_gc_r.fill(0.0)
	for mi in organ_meshes:
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() < 1:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		if not _gc_kind_ids.has(kind):
			continue
		var arr: Array = mi.mesh.surface_get_arrays(0)
		var C = arr[Mesh.ARRAY_CUSTOM0]
		if not (C is PackedFloat32Array):
			continue
		var cf: PackedFloat32Array = C
		var ids: Array = _gc_kind_ids[kind]
		var m := ids.size()
		for vi in range(0, cf.size() / 4):
			var rl := Vector3(cf[vi * 4 + 1], cf[vi * 4 + 2], cf[vi * 4 + 3]).length()
			if rl < 0.0008:
				continue
			var a := cf[vi * 4]
			var lo := 0
			var hi := m - 1
			while hi - lo > 1:
				var mid := (lo + hi) >> 1
				if float(_gut_route.A[ids[mid]]) < a:
					lo = mid
				else:
					hi = mid
			var ni: int = ids[lo] if absf(float(_gut_route.A[ids[lo]]) - a) <= absf(float(_gut_route.A[ids[hi]]) - a) else ids[hi]
			if rl > _gc_r[ni]:
				_gc_r[ni] = rl


## 邻居表（每条路线建一次，约几十 ms）：空间网格找静止中心距可能相碰的节点，只保留弧长 ≥ LEX 且是对方肠袢上「局部最近」的节点。
func _gc_build_pairs() -> void:
	_gc_pairs = PackedInt32Array()
	_gc_route = _gut_route
	if _gut_route == null or not bool(_gut_route.ok):
		return
	_gc_build_radii()
	_gc_cen_key = Vector4(-1.0, 0.0, 0.0, 0.0)
	var P: PackedVector3Array = _gut_route.P
	var S: PackedFloat32Array = _gut_route.S
	var n := P.size()
	var grid := {}
	var rmax := 0.0
	for i in n:
		rmax = maxf(rmax, _gc_radius(i))
		var c := Vector3i(floori(P[i].x / GUT_CLAMP_CELL), floori(P[i].y / GUT_CLAMP_CELL), floori(P[i].z / GUT_CLAMP_CELL))
		if grid.has(c):
			(grid[c] as Array).append(i)
		else:
			grid[c] = [i]
	for i in n:
		var ri := _gc_radius(i)
		var reach := (ri + rmax) * (1.0 + GUT_CLAMP_PAIR_K)
		var cr := int(ceil(reach / GUT_CLAMP_CELL))
		var ci := Vector3i(floori(P[i].x / GUT_CLAMP_CELL), floori(P[i].y / GUT_CLAMP_CELL), floori(P[i].z / GUT_CLAMP_CELL))
		for dx in range(-cr, cr + 1):
			for dy in range(-cr, cr + 1):
				for dz in range(-cr, cr + 1):
					var cell = grid.get(ci + Vector3i(dx, dy, dz))
					if cell == null:
						continue
					for j in (cell as Array):
						if absf(S[j] - S[i]) < GUT_CLAMP_LEX:
							continue
						var d := P[i].distance_to(P[j])
						var rr := ri + _gc_radius(j)
						if d >= rr * (1.0 + GUT_CLAMP_PAIR_K) or d - rr < GUT_CLAMP_MARGIN:
							continue   # 太远，或静止就贴着（回盲部 / 幽门等设计上相接处）
						# 只留对方肠袢上离 i 最近的那个节点（两侧邻点都不更近）
						if j > 0 and P[i].distance_to(P[j - 1]) < d:
							continue
						if j < n - 1 and P[i].distance_to(P[j + 1]) < d:
							continue
						_gc_pairs.append(i)
						_gc_pairs.append(j)
	gut_clamp_builds += 1


func _gc_excluded(kind: String, a: float) -> bool:
	if _gut_eat.has(kind):
		for w in (_gut_eat[kind] as PackedVector4Array):
			if w.z > 0.0 and a >= w.x - 0.01 and a <= w.y + 0.01:
				return true
	if kind != "small_intestine":
		return false
	for pull in _gut_pulls_sorted:
		var lo := float(pull.get("lo", -1.0))
		var hi := float(pull.get("hi", 2.0))
		var tail := float(pull.get("tail", 0.0))
		var a0 := lo - tail if lo >= 0.0 else -1.0
		var a1 := hi + tail if hi <= 1.0 else 2.0
		if a >= a0 and a <= a1:
			return true
	return false


## 重算 C 的允许扩张并写 gut_clear_tex。force = 测试直接调。
func refresh_gut_clamp(_force: bool = false) -> void:
	var t0 := Time.get_ticks_usec()
	_gc_dirty = false
	_gc_t = 0.0
	_gc_last_b = belly_ratio
	if _gut_route == null or not bool(_gut_route.ok):
		return
	if _gc_route != _gut_route:
		_gc_build_pairs()
	var n: int = _gut_route.P.size()
	_gc_allow.resize(n)
	_gc_allow.fill(GUT_CLAMP_ENC)
	_gc_demand.resize(n)
	_gc_demand.fill(0.0)
	var any := false
	if gut_spread_clamp:
		# 需求：与着色器同式 gp.x × (1 + scope_dil)，钳 1.2
		var sdil := {}
		for mi in organ_meshes:
			var mat := mi.material_override as ShaderMaterial if mi else null
			if mat != null:
				var sv = mat.get_shader_parameter("scope_dil")
				if sv is Vector4:
					sdil[str(mi.get_meta("organ_kind", ""))] = sv
		var w1 := float(GUT_PRESS_TEX_W - 1)
		var bytes := {}
		for kk in _gut_press_img:
			bytes[kk] = (_gut_press_img[kk] as Image).get_data()
		for i in n:
			var kind := str(_gut_route.K[i])
			var bd = bytes.get(kind, null)
			if bd == null:
				continue
			var a := clampf(float(_gut_route.A[i]), 0.0, 1.0)
			var k := float((bd as PackedByteArray)[clampi(int(round(a * w1)), 0, GUT_PRESS_TEX_W - 1) * 4]) / 255.0
			if k <= 0.0 or _gc_excluded(kind, a):
				continue
			var sv: Vector4 = sdil.get(kind, Vector4.ZERO)
			if sv.w > 0.0:
				var e := maxf(sv.z, 1e-4)
				k *= 1.0 + sv.w * smoothstep(sv.x - e, sv.x, a) * (1.0 - smoothstep(sv.y, sv.y + e, a))
			_gc_demand[i] = minf(k, 1.2)
			any = true
	if any:
		var use_b := gut_spread_center and belly_active()
		var P: PackedVector3Array = _gut_route.P
		if use_b:
			# 膨腹后中心：只在膨腹参数变化时重算（压力变化时复用）
			var key := Vector4(belly_ratio, belly_bias_dy, belly_jig.length(), _belly_gut_share())
			if key != _gc_cen_key or _gc_cen.size() != n:
				_gc_cen_key = key
				_gc_cen.resize(n)
				for i2 in n:
					var l: Vector3 = P[i2] - _navel_rest
					_gc_cen[i2] = l + belly_gut_offset_ab(l)
		for q in range(0, _gc_pairs.size(), 2):
			var i := _gc_pairs[q]
			var j := _gc_pairs[q + 1]
			var ki := _gc_demand[i]
			if ki <= 0.0:
				continue
			var kj := _gc_demand[j]
			var d := _gc_cen[i].distance_to(_gc_cen[j]) if use_b else P[i].distance_to(P[j])
			var ri := _gc_radius(i)
			var rj := _gc_radius(j)
			var gap := d - ri - rj - GUT_CLAMP_MARGIN
			var a2 := 0.0
			if gap > 0.0:
				var di := ri * ki
				var dj := rj * kj
				a2 = (gap - dj) / ri if di + dj <= gap else ki * gap / (di + dj)
			_gc_allow[i] = minf(_gc_allow[i], maxf(a2, 0.0))
	_gc_write_textures()
	_envelope.pressure_dirty = true
	gut_clamp_last_usec = int(Time.get_ticks_usec() - t0)


func _gc_write_textures() -> void:
	var w := GUT_PRESS_TEX_W
	for kind in ["small_intestine", "colon", "stomach", "esophagus"]:
		var ids: Array = _gc_kind_ids.get(kind, [])
		var data := PackedByteArray()
		data.resize(w * 4)
		data.fill(255)
		var clamped := false
		for i0 in ids:
			if _gc_allow[i0] < GUT_CLAMP_ENC - 1e-4:
				clamped = true
				break
		if clamped:
			var p := 0
			for x in w:
				var u := float(x) / float(w - 1)
				while p < ids.size() - 2 and float(_gut_route.A[ids[p + 1]]) < u:
					p += 1
				var a0 := float(_gut_route.A[ids[p]])
				var a1 := float(_gut_route.A[ids[mini(p + 1, ids.size() - 1)]])
				var t := clampf((u - a0) / maxf(a1 - a0, 1e-6), 0.0, 1.0)
				var v := lerpf(_gc_allow[ids[p]], _gc_allow[ids[mini(p + 1, ids.size() - 1)]], t)
				var b := clampi(int(floor(clampf(v / GUT_CLAMP_ENC, 0.0, 1.0) * 255.0)), 0, 255)
				data[x * 4] = b
				data[x * 4 + 1] = b
				data[x * 4 + 2] = b
		var img := Image.create_from_data(w, 1, false, Image.FORMAT_RGBA8, data)
		_gc_img[kind] = img
		var tex: ImageTexture = _gc_tex.get(kind, null)
		if tex == null:
			tex = ImageTexture.create_from_image(img)
			_gc_tex[kind] = tex
		else:
			tex.update(img)
	_apply_gut_clear()


func _apply_gut_clear() -> void:
	var done := {}
	for mi in organ_meshes:
		var mat := mi.material_override as ShaderMaterial if mi else null
		if mat == null:
			continue
		var kind := str(mi.get_meta("organ_kind", ""))
		if _gc_tex.has(kind):
			mat.set_shader_parameter("gut_clear_tex", _gc_tex[kind])
		done[mat] = true
	for m in _organ_mats:
		var sm := m as ShaderMaterial
		if sm == null or done.has(sm) or not bool(sm.get_shader_parameter("is_gut")):
			continue
		var texn = sm.get_shader_parameter("albedo_tex")
		var is_small := texn is Texture2D and str((texn as Texture2D).resource_path).find("small") >= 0
		var kind2 := "small_intestine" if is_small else "colon"
		if _gc_tex.has(kind2):
			sm.set_shader_parameter("gut_clear_tex", _gc_tex[kind2])


## 测试 / 调试：节点 i 的 [需求, 允许]（C 关或未算时允许 = GUT_CLAMP_ENC）。
func gut_clamp_node(i: int) -> Vector2:
	if i < 0 or i >= _gc_allow.size():
		return Vector2(0.0, GUT_CLAMP_ENC)
	return Vector2(_gc_demand[i], _gc_allow[i])


func gut_clamp_pair_count() -> int:
	return _gc_pairs.size() / 2


## 肠段 sid 被 C 夹紧后的扩张比例（允许 / 需求，≤ 1；C 关 = 1）。内窥镜管腔半径 / 液面用它与肠壁保持一致。
func gut_swell_clamp_ratio(sid: int) -> float:
	if not gut_spread_clamp or _gut_route == null or _gc_allow.size() != _gut_route.P.size():
		return 1.0
	var gs = gut_segments()
	if gs == null or not bool(gs.ok) or sid < 0 or sid >= gs.count():
		return 1.0
	var s0 := float(gs.get_value(sid, "s0"))
	var s1 := float(gs.get_value(sid, "s1"))
	var best := 1.0
	for i in _gut_route.P.size():
		var s := float(_gut_route.S[i])
		if s < minf(s0, s1) or s > maxf(s0, s1):
			continue
		var k := _gc_demand[i]
		if k > 1e-4:
			best = minf(best, clampf(_gc_allow[i] / k, 0.0, 1.0))
	return best


## 已废弃：全局平均 peri（0.4.81 改按段 gut_press.w）。保留空实现以免旧调用报错。
func _gut_peri_amp_scale() -> float:
	return 1.0


## 生命值视觉（0.4.84 重做）：变红 / 红肿 / 裂痕 / 穿孔孔洞 / 断裂缺口都由肠壁着色器按 gut_press_tex 的 b / a 通道直接画在肠壁本体上
## （不再叠半透明外壳）。这里只给「穿孔」补一圈外翻创缘 + 渗血 + 泄压喷气（皮肤绑定的小网格，只在穿孔出现时生成一次）。
func _refresh_gut_damage_visuals() -> void:
	var gs = gut_segments()
	if gs == null or not bool(gs.ok) or _gut_route == null:
		return
	var want: Dictionary = {}
	for r in gs.segs:
		if bool(r["perforated"]) and not bool(r["ruptured"]):
			want[int(r["id"])] = r
	for id in _gut_hp_overlays.keys():
		if not want.has(int(id)):
			var old: Dictionary = _gut_hp_overlays[id]
			if old.get("node") and is_instance_valid(old["node"]):
				_remove_gut_overlay(old["node"])
			_gut_hp_overlays.erase(id)
	for id2 in want.keys():
		if _gut_hp_overlays.has(int(id2)) and is_instance_valid((_gut_hp_overlays[id2] as Dictionary).get("node")):
			continue
		var rec: Dictionary = want[id2]
		var ps2 := gut_perf_s(rec)
		var sm: Dictionary = _gut_route.sample(ps2, false)
		if sm.is_empty():
			continue
		var tn := (sm.get("tangent", Vector3.FORWARD) as Vector3).normalized()
		var node := _make_gut_perf_rim_mesh(sm.get("pos", Vector3.ZERO) as Vector3, tn, gut_perf_dir_of(rec, tn), float(sm.get("radius", 0.012)), int(id2))
		_bind_gut_overlay(node, "rim", ps2, _gut_perf_dir(tn).signed_angle_to(gut_perf_dir_of(rec, tn), tn))
		_gut_hp_overlays[int(id2)] = {"node": node}
	_sync_gut_tears()


func _gut_jag(i: int, seed_i: int) -> float:
	return fposmod(sin(float(i) * 12.9898 + float(seed_i) * 78.233) * 43758.5453, 1.0)


## 穿孔创缘：椭圆形外翻肿胀的暗红唇缘 + 黑红孔内壁 + 渗血条 + 半透明泄压喷气锥。点都落在肠壁圆柱面上（u 轴向、th 周向角）。
func _make_gut_perf_rim_mesh(pos: Vector3, tn: Vector3, d: Vector3, radius: float, seed_i: int) -> MeshInstance3D:
	var e := d.cross(tn).normalized()
	var R := maxf(radius, 0.007)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 16
	var a_in := GUT_HOLE_HALF * 1.1
	var th_in := 0.8
	var c_crater := Color(0.06, 0.005, 0.01, 1.0)
	var c_in := Color(0.30, 0.02, 0.04, 1.0)
	var c_lip := Color(0.62, 0.09, 0.10, 1.0)
	var c_out := Color(0.78, 0.30, 0.28, 1.0)
	var rin: Array = []
	var rmid: Array = []
	var rout: Array = []
	var rdeep: Array = []
	for i in n:
		var ph := TAU * float(i) / float(n)
		var j := _gut_jag(i, seed_i)
		var k := 0.85 + 0.3 * j
		var u := cos(ph)
		var th := sin(ph)
		rin.append(pos + tn * (a_in * u * k) + (d * cos(th_in * th * k) + e * sin(th_in * th * k)) * (R * 0.98))
		rmid.append(pos + tn * (a_in * u * k * 1.25) + (d * cos(th_in * th * k * 1.25) + e * sin(th_in * th * k * 1.25)) * (R * (1.12 + 0.1 * j)))
		rout.append(pos + tn * (a_in * u * 1.7) + (d * cos(th_in * th * 1.55) + e * sin(th_in * th * 1.55)) * (R * (1.03 + 0.04 * j)))
		rdeep.append(pos + tn * (a_in * u * k * 0.55) + (d * cos(th_in * th * k * 0.55) + e * sin(th_in * th * k * 0.55)) * (R * 0.72))
	for i2 in n:
		var i3 := (i2 + 1) % n
		# 孔内壁：从创缘向腔内收成黑红凹坑
		_gut_quad(st, rin[i2], rin[i3], rdeep[i2], rdeep[i3], c_in, c_crater)
		# 外翻唇缘：创缘 → 肿起的唇（暗红）→ 扩散的瘀红
		_gut_quad(st, rin[i2], rin[i3], rmid[i2], rmid[i3], c_in, c_lip)
		_gut_quad(st, rmid[i2], rmid[i3], rout[i2], rout[i3], c_lip, c_out)
	# 渗血：从孔缘最低处往下淌的一条暗红细条
	var low: Vector3 = rin[0]
	for q in rin:
		if (q as Vector3).y < low.y:
			low = q
	var cb := Color(0.35, 0.01, 0.02, 1.0)
	var ds := Vector3(0, -1, 0)
	var w := tn * 0.0035
	_gut_quad(st, low - w, low + w, low - w * 0.4 + ds * 0.028, low + w * 0.4 + ds * 0.028, cb, Color(0.25, 0.0, 0.01, 1.0))
	# 泄压喷气：孔口向外的半透明淡粉雾锥
	var ctr := pos + d * (R * 1.1)
	var tip := ctr + d * 0.03
	var cone_c := Color(1.0, 0.86, 0.80, 0.22)
	var cone_t := Color(1.0, 0.86, 0.80, 0.0)
	for i4 in 8:
		var a0 := TAU * float(i4) / 8.0
		var a1 := TAU * float(i4 + 1) / 8.0
		var p0 := ctr + (tn * cos(a0) + e * sin(a0)) * 0.004
		var p1 := ctr + (tn * cos(a1) + e * sin(a1)) * 0.004
		var t0 := tip + (tn * cos(a0) + e * sin(a0)) * 0.014
		var t1 := tip + (tn * cos(a1) + e * sin(a1)) * 0.014
		_gut_quad(st, p0, p1, t0, t1, cone_c, cone_t)
	return _finish_gut_fx_mesh(st, "GutPerforation", pos, tn)


func _gut_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, c_ab: Color, c_cd: Color) -> void:
	st.set_color(c_ab)
	st.add_vertex(a)
	st.set_color(c_cd)
	st.add_vertex(c)
	st.set_color(c_ab)
	st.add_vertex(b)
	st.set_color(c_ab)
	st.add_vertex(b)
	st.set_color(c_cd)
	st.add_vertex(c)
	st.set_color(c_cd)
	st.add_vertex(d)


func _finish_gut_fx_mesh(st: SurfaceTool, node_name: String, pos: Vector3, tn: Vector3) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 一次性从绑定空间转到 C1 静止截面。保留齿尖、血条和雾锥的真实轴向长度。
	var ref := _gut_perf_dir(tn)
	var local := Basis(ref, tn.cross(ref).normalized(), tn).transposed()
	var arrays := st.commit_to_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in verts.size():
		verts[i] = local * (verts[i] - pos)
		normals[i] = local * normals[i]
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mi.mesh = mesh
	mi.extra_cull_margin = 0.1
	var mat := ShaderMaterial.new()
	mat.shader = GUT_FX_SHADER
	mi.material_override = mat
	mi.layers = ORGAN_LIGHT_LAYER   # 脏器层：不进房间灯，透视 / 内窥镜才看得到
	return mi


func _sync_gut_tears() -> void:
	# 断裂接头：肠壁着色器已在贴图 a 通道处丢弃出锯齿缺口；这里在缺口两侧各补一圈「断端」网格（独立、皮肤绑定、只在新断裂时生成）
	var gs = gut_segments()
	if gs == null or not bool(gs.ok) or _gut_route == null:
		return
	var want := {}
	for r in gs.segs:
		if not bool(r["ruptured"]):
			continue
		var id := int(r["id"])
		for side_i in [-1, 1]:
			var side: int = int(side_i)
			var nid: int = id + side
			if nid < 0 or nid >= gs.count():
				continue
			var key := "%d_%d" % [mini(id, nid), maxi(id, nid)]
			var sa := float(r["s0"]) if side < 0 else float(r["s1"])
			var sb := float(gs.get_value(nid, "s1" if side < 0 else "s0"))
			want[key] = {"s": 0.5 * (sa + sb), "edge": _gut_gap_edge_m(_gut_apm(r))}
	var keep: Array = []
	for t in _gut_tears:
		if t is Dictionary and want.has(str(t.get("key", ""))):
			keep.append(t)
			want.erase(str(t["key"]))
		elif t is Dictionary:
			for nd in (t.get("nodes", []) as Array):
				if nd and is_instance_valid(nd):
					_remove_gut_overlay(nd)
	_gut_tears = keep
	for key2 in want.keys():
		var info: Dictionary = want[key2]
		var s: float = float(info["s"])
		var edge: float = float(info["edge"])
		var nodes: Array = []
		for away_i in [-1, 1]:
			var away: int = int(away_i)   # 断端在接头的哪一侧（沿弧长方向）
			var sm: Dictionary = _gut_route.sample(s + float(away) * edge, false)
			if sm.is_empty():
				continue
			var node := _make_gut_stump_mesh(sm.get("pos", Vector3.ZERO) as Vector3, sm.get("tangent", Vector3.FORWARD) as Vector3, float(sm.get("radius", 0.012)), float(away), (hash(key2) & 255) + away)
			_bind_gut_overlay(node, "stump", s + float(away) * edge)
			nodes.append(node)
		_gut_tears.append({"key": key2, "nodes": nodes})


## 断端：环形撕裂切面（有厚度，锯齿齿尖朝缺口伸出）+ 向外翻卷的肿胀唇缘 + 内壁暗红血肉。away=+1 表示该断端在接头弧长增大一侧（缺口在它的 -tangent 方向）。
func _make_gut_stump_mesh(pos: Vector3, tangent: Vector3, radius: float, away: float, seed_i: int) -> MeshInstance3D:
	var tn := tangent.normalized()
	if tn.length() < 1e-4:
		tn = Vector3.FORWARD
	var up := Vector3.UP if absf(tn.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var b1 := tn.cross(up).normalized()
	var b2 := tn.cross(b1).normalized()
	var R := maxf(radius, 0.007)
	var gap := -tn * away   # 指向缺口
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 20
	var c_in := Color(0.22, 0.01, 0.03, 1.0)
	var c_cut := Color(0.66, 0.10, 0.10, 1.0)
	var c_lip := Color(0.46, 0.04, 0.09, 1.0)
	var c_lip_o := Color(0.74, 0.24, 0.24, 1.0)
	var rin: Array = []
	var rcut: Array = []
	var rlip: Array = []
	for i in n:
		var ph := TAU * float(i) / float(n)
		var dir := b1 * cos(ph) + b2 * sin(ph)
		var j := _gut_jag(i, seed_i)
		# 锯齿：隔一齿伸出（2–7 mm），齿间凹进去
		var tooth := (0.0065 if i % 2 == 0 else 0.0015) * (0.4 + 0.6 * j)
		rin.append(pos + dir * (R * 0.82) + gap * (tooth * 0.5))
		rcut.append(pos + dir * (R * (1.0 + 0.06 * j)) + gap * tooth)
		rlip.append(pos + dir * (R * (1.16 + 0.12 * j)) - gap * (0.002 + 0.004 * j))
	for i2 in n:
		var i3 := (i2 + 1) % n
		_gut_quad(st, rin[i2], rin[i3], rcut[i2], rcut[i3], c_in, c_cut)
		_gut_quad(st, rcut[i2], rcut[i3], rlip[i2], rlip[i3], c_lip, c_lip_o)
	return _finish_gut_fx_mesh(st, "GutStump", pos, tn)


func set_gut_route_enabled(on: bool) -> void:
	gut_route_enabled = on
	_tick_gut_route()


## t117u：内窥镜进行中临时隐藏路线显示管和标签（不改用户的路线开关，退出时恢复）。
var gut_route_suppressed := false


func set_gut_route_suppressed(on: bool) -> void:
	gut_route_suppressed = on
	_tick_gut_route()


## 显示条件：开关开 + 腹部透视开（透视量 > 0.05）+ 显示内脏；内窥镜进行中不显示。
func gut_route_should_show() -> bool:
	if gut_route_suppressed:
		return false
	# 0.4.58：内脏模式默认不显示路线（从「透视不显示路径」进入）；设置里的路线开关仍可在内脏模式下打开。
	if viscera_only:
		return gut_route_enabled and show_organs
	return gut_route_enabled and xray_enabled and xray_amount > 0.05 and show_organs


func _tick_gut_route() -> void:
	_tick_repro_route()
	if _gut_route == null or not _gut_route.ok:
		return
	_gut_route.update_display(gut_route_should_show())


# ---- t124u 生殖道中心路线（阴道 / 宫颈 / 子宫腔 / 左右输卵管 → 卵巢），同肠道路线的开关与透视条件，内窥镜时隐藏
const ReproRouteScript := preload("res://scripts/organs/repro_route.gd")
var _repro_route = null


func _build_repro_route() -> void:
	if _repro_route != null:
		_repro_route.clear_display()
	_repro_route = ReproRouteScript.new()
	if _repro_route.load_data():
		_repro_route.build_display(self, _skel)


func repro_route():
	return _repro_route


## 子宫 / 附件当前在体内可见（没被摘除 / 隐藏）。
func uterus_in_body_visible() -> bool:
	if _hidden_kinds.has("uterus"):
		return false
	for mi in viscera_meshes("uterus"):
		if mi and is_instance_valid(mi) and (mi as MeshInstance3D).is_visible_in_tree():
			return true
	return false


func _tick_repro_route() -> void:
	if _repro_route == null or not _repro_route.ok:
		return
	var show := gut_route_should_show()
	_repro_route.update_display(show, uterus_in_body_visible() if show else false)


# ------------------------------------------------------------------ 拳交 / 刺刀
func _setup_tools() -> void:
	var anus_l := ANUS_REST - _navel_rest
	var colon_l: Variant = null
	if _colon_end_rest != null:
		colon_l = (_colon_end_rest as Vector3) - _navel_rest
	var slices: Array = []
	var prof: Dictionary = meta.get("profile", {})
	if not prof.is_empty():
		for i in (prof["y"] as Array).size():
			slices.append([float(prof["y"][i]) - _navel_rest.y, float(prof["half_x"][i])])
	tools.setup(anus_l, colon_l, slices, _profile_at, CROTCH_REST.y + 0.012 - _navel_rest.y, 0.108)
	_arm = _make_prop(PropMeshes.arm_mesh(), "FistArm")
	_knife = _make_prop(PropMeshes.bayonet_mesh(false), "Bayonet")
	_knife_long = _make_prop(PropMeshes.bayonet_mesh(true), "BayonetLong")
	_marker_mat = ShaderMaterial.new()
	_marker_mat.shader = RING_SHADER
	_marker_mat.set_shader_parameter("color", Color(0.85, 0.25, 0.2, 0.85))
	_marker_mat.set_shader_parameter("inner", 0.6)
	_marker = _make_quad(_marker_mat, "BladeMarker")
	for i in InsertTools.MAX_WOUNDS:
		var d := Decal.new()
		d.name = "Wound%d" % i
		d.top_level = true
		d.visible = false
		d.cull_mask = SKIN_DECAL_LAYER
		d.upper_fade = 0.3
		d.lower_fade = 0.3
		d.normal_fade = 0.35
		d.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_skel.add_child(d)
		_decals.append(d)


func _make_prop(mesh: Mesh, nm: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.top_level = true
	mi.visible = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.layers = 1
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_skel.add_child(mi)
	return mi


## 道具 / 入口标记 / 伤口贴花：每帧从 ab-local 摆到世界。
func _update_props() -> void:
	if _arm == null:
		return
	var fist_on := not _paired_fist and interact_mode == "fist" and tools.fist_enabled
	_arm.visible = fist_on and _arm.mesh != null
	if _arm.visible:
		_arm.global_transform = _frame * tools.fist_arm_xform()
	var blade_on := interact_mode == "bayonet" and tools.blade_enabled and tools.has_entry
	var long := tools.bayonet_kind == "long"
	_knife.visible = blade_on and not long and _knife.mesh != null
	_knife_long.visible = blade_on and long and _knife_long.mesh != null
	if blade_on:
		var kx := _frame * tools.blade_xform()
		_knife.global_transform = kx
		_knife_long.global_transform = kx
	_marker.visible = blade_on and not tools.punctured
	if _marker.visible:
		var n := (_frame.basis * tools.entry_normal).normalized()
		var bx := InsertTools._basis_y_to(n)
		# quad 面朝 +Z → 把 Z 对齐法线
		var qb := Basis(bx.z, bx.x, n).orthonormalized() * Basis.from_scale(Vector3(0.016, 0.016, 1.0))
		_marker.global_transform = Transform3D(qb, _frame * (tools.entry + tools.entry_normal * 0.004))
	var tiles: Array = PropMeshes.wound_tiles() if not tools.wounds.is_empty() else []
	for i in _decals.size():
		var d := _decals[i]
		if i >= tools.wounds.size():
			if d.visible:
				d.visible = false
			continue
		var w: Dictionary = tools.wounds[i]
		var n: Vector3 = (_frame.basis * (w["n"] as Vector3)).normalized()
		var along: Vector3 = _frame.basis * (w["dir"] as Vector3)
		along = (along - n * along.dot(n))
		if along.length_squared() < 1e-6:
			along = _frame.basis.y
		along = along.normalized().rotated(n, float(w["twist"]))
		var xb := n.cross(along).normalized()
		d.global_transform = Transform3D(Basis(xb, n, along), _frame * (w["p"] as Vector3))
		# 尺寸/贴图只在变化时写入，避免每帧对 10 个贴花重复提交 RenderingServer 调用。
		var sz := Vector3(float(w["w"]), 0.05, float(w["h"]))
		if not d.size.is_equal_approx(sz):
			d.size = sz
		var tx: Texture2D = tiles[int(w["tile"]) % tiles.size()]
		if d.texture_albedo != tx:
			d.texture_albedo = tx
		if not d.visible:
			d.visible = true


func _build_fx() -> void:
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = RING_SHADER
	_ring_mat.set_shader_parameter("color", Color("#f2efe9"))
	_ring_mat.set_shader_parameter("inner", 0.92)
	_ring = _make_quad(_ring_mat, "StrikeRing")
	_poke_mat = ShaderMaterial.new()
	_poke_mat.shader = RING_SHADER
	_poke_mat.set_shader_parameter("color", Color(0.83, 0.71, 0.63, 0.8))
	_poke_mat.set_shader_parameter("inner", 0.66)
	_poke = _make_quad(_poke_mat, "PokeMarker")
	_light = OmniLight3D.new()
	_light.name = "BellyLight"
	_light.light_color = Color("#a07060")
	_light.omni_range = 0.48
	_light.light_energy = 0.0
	_light.light_cull_mask = ORGAN_LIGHT_LAYER
	_light.shadow_enabled = false
	_skel.add_child(_light)


func _make_quad(mat: ShaderMaterial, nm: String) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = q
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	mi.top_level = true
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # 每帧 _process 摆放
	_skel.add_child(mi)
	return mi


func _strike_span(wave: Dictionary, strength: float) -> float:
	return clampf(float(wave["range"]) * sqrt(strength), .05, 1.0)


## 冲击环和拖拽点都沿身体局部轴缩放。
func _update_fx() -> void:
	var b := _frame.basis
	var ring_visible := false
	for w: Dictionary in _waves:
		var anchor: Dictionary = w.get("anchor", {})
		if not anchor.is_empty():
			var surface := _skin_mark_surface(anchor, -b.z, false)
			if not surface.is_empty():
				w["p"] = _frame.affine_inverse() * surface.p
				anchor["n"] = surface.n
	if not _waves.is_empty():
		var w: Dictionary = _waves.back()
		var belly: bool = w.get("belly", false)
		var t: float = w["t"]
		if w.get("ring", true) and t < 1.2 and (not belly or _strike_setting("belly_shockwave_enabled", true)):
			var strength := float(_strike_setting("belly_shockwave_strength", 1.35)) if belly else 1.0
			var expansion := .18 + _strike_span(w, strength) * .15 if belly else .20 + float(w["range"]) * .16
			var rr := maxf(.02, t * expansion)
			var op := clampf(.85 * float(w["force"]) * strength * (1.0 - t / 1.2), 0.0, 1.0)
			var p: Vector3 = w["p"]
			var normal: Vector3 = w.get("anchor", {}).get("n", b.z)
			var tangent := b.x.slide(normal).normalized()
			var ring_basis := Basis(tangent, normal.cross(tangent), normal)
			var wp := _frame * p
			if belly:
				if not _stomp_dent.is_empty():
					var dent: Vector3 = _stomp_dent[0]
					var displacement: Vector3 = _stomp_dent[1] - dent
					wp += b * displacement * exp(-p.distance_squared_to(dent) / pow(float(_stomp_dent[2]), 2))
				wp += normal * float(_strike_setting("belly_shockwave_offset", 0.0))
			else:
				wp += normal * .012
			_ring.global_transform = Transform3D(ring_basis * Basis.from_scale(Vector3(rr, rr, 1.0)), wp)
			var c := Color("#f2efe9")
			c.a = op
			_ring_mat.set_shader_parameter("color", c)
			ring_visible = op > .02
	_ring.visible = ring_visible
	if _navel_target != null and interact_mode == "navel":
		_poke.global_transform = Transform3D(b * Basis.from_scale(Vector3(0.012, 0.012, 1.0)), _frame * (_navel_target as Vector3))
		_poke.visible = true
	elif _drag_active:
		var tp := _frame * (_drag_grab + _drag_off + Vector3(0, 0, 0.01))
		_poke.global_transform = Transform3D(b * Basis.from_scale(Vector3(0.036, 0.036, 1.0)), tp)
		_poke.visible = true
	else:
		_poke.visible = false



## ======================= t200u 膨胀腹壁弹孔 / 手术破口破腹喷水泄压 =======================
## 逻辑 / 显示见 belly_leak.gd（每个 OrganRig 一份，分身独立）。弹孔存静止腹部局部坐标（ab）+ 外法线，
## 每帧叠加 belly_skin_offset_ab（膨腹 + 颤动）→ 喷口始终贴在当前（回缩中的）膨胀腹壁上，随躯干 _frame 移动旋转。
const BellyLeakScript := preload("res://scripts/organs/belly_leak.gd")
const BELLY_LEAK_SURG_POLL := 0.25
var belly_leak = BellyLeakScript.new()
var _leak_surg_t := 0.0


## 弹道命中腹部后登记腹壁弹孔（apply_ballistic_hit 调用）。只认能在腹壁留孔的子弹；
## 弹道经过肠道（命中段非空）= 前提 B；膨腹高压（> 500 ml）下命中段同时直接穿孔。
func _register_ballistic_leak(info: Dictionary, par: Dictionary, hit_segs: Dictionary) -> void:
	if not bool(info.get("hit", false)) or not BellyLeakScript.ammo_leaves_wall_hole(par):
		return
	var via_gut := bool(info.get("gut", false)) and not hit_segs.is_empty()
	var gp = gut_physics()
	if via_gut and gp != null and bool(gp.ok):
		_sync_leak_serial(gp)
		var tot := float((gp.total_contents() as Dictionary)["total"])
		if tot > BellyLeakScript.RESIDUAL_ML:
			for sid in hit_segs.keys():
				gp.force_perforate(int(sid))
			_refresh_gut_damage_visuals()
	var e_ab: Vector3 = info.get("entry_ab", Vector3.ZERO)
	register_belly_hole(e_ab, _ellipsoid_normal(e_ab), via_gut)
	if bool(info.get("overpen", false)):
		var x_ab: Vector3 = info.get("exit_ab", Vector3.ZERO)
		register_belly_hole(x_ab, _ellipsoid_normal(x_ab), via_gut)


## 直接登记一个腹壁弹孔（ab 坐标 + 外法线）；测试 / 其它武器用。
func register_belly_hole(ab: Vector3, n_ab: Vector3, via_gut: bool = false) -> void:
	var gp = gut_physics()
	if gp != null and bool(gp.ok):
		_sync_leak_serial(gp)
	belly_leak.add_hole(ab, n_ab, via_gut)


func clear_belly_leaks() -> void:
	belly_leak.clear()


func _sync_leak_serial(gp) -> void:
	if int(gp.reset_serial) != int(belly_leak.gp_serial):
		belly_leak.gp_serial = int(gp.reset_serial)
		belly_leak.clear()


func belly_leak_state() -> Dictionary:
	var bl = belly_leak
	return {
		"holes": bl.holes.size(), "active": bl.active_holes, "surgery": bl.surgery_active, "surgery_open": bl.surgery_open,
		"rate": bl.leak_rate, "weight": bl.leak_weight, "excess": bl.excess_ml, "vis": bl.vis, "visible": bl.visible_count(),
		"strength": bl.strength(),
	}


func _step_belly_leak(dt: float) -> void:
	var gp = _gut_physics
	if gp == null or not bool(gp.ok):
		return
	_sync_leak_serial(gp)
	_poll_surgical_breach(dt)
	if belly_leak.holes.is_empty() and not belly_leak.surgery_open and belly_leak.leak_rate <= 0.0 and belly_leak.vis[BellyLeakScript.MAX_HOLES] <= 0.0:
		var any := false
		for i in BellyLeakScript.MAX_HOLES:
			if belly_leak.vis[i] > 0.0:
				any = true
		if not any:
			return
	belly_leak.step(dt, gp)


func _poll_surgical_breach(dt: float) -> void:
	_leak_surg_t -= dt
	if _leak_surg_t > 0.0 and dt > 0.0:
		return
	_leak_surg_t = BELLY_LEAK_SURG_POLL
	var surg := _surgery()
	var open := surg != null and surg.has_method("has_surgical_breach") and bool(surg.call("has_surgical_breach"))
	if open:
		var ab: Vector3 = _frame.affine_inverse() * surg.call("surgical_breach_world")
		# 未烘焙时没有创缘。已知位置必须先判前后，不能把背部投到前壁。
		if not ab.is_finite():
			ab = Vector3(0.0, -0.02, _profile_at(-0.02).y)
		belly_leak.surgery_ab = ab
		belly_leak.surgery_n_ab = _ellipsoid_normal(ab)
		open = belly_leak.surgery_n_ab.z > 0.0
		if not open:
			belly_leak.vis[BellyLeakScript.MAX_HOLES] = 0.0
	belly_leak.surgery_open = open


## 静止腹壁点 → 当前膨胀（含颤动）后的腹壁点（ab）。
func _belly_wall_ab(l: Vector3) -> Vector3:
	return l + belly_skin_offset_ab(l)


## 当前膨胀腹壁在静止点 l 处的外法线（ab）：沿切向有限差分，没膨胀时就是静止法线。
func _belly_wall_normal_ab(l: Vector3, n0: Vector3) -> Vector3:
	if not belly_active():
		return n0
	var t1 := n0.cross(Vector3.UP)
	if t1.length_squared() < 1e-6:
		t1 = Vector3.RIGHT
	t1 = t1.normalized()
	var t2 := n0.cross(t1).normalized()
	const WALL_EPS := 0.012
	var a := _belly_wall_ab(l + t1 * WALL_EPS) - _belly_wall_ab(l - t1 * WALL_EPS)
	var b := _belly_wall_ab(l + t2 * WALL_EPS) - _belly_wall_ab(l - t2 * WALL_EPS)
	var n := a.cross(b)
	if n.length_squared() < 1e-12:
		return n0
	n = n.normalized()
	return -n if n.dot(n0) < 0.0 else n


## 每个喷口当前的世界起点 / 方向（测试 / 显示共用）。i = MAX_HOLES 为手术口。
func belly_leak_emitter(i: int) -> Dictionary:
	var l := Vector3.ZERO
	var n0 := Vector3(0, 0, 1)
	if i == BellyLeakScript.MAX_HOLES:
		l = belly_leak.surgery_ab
		n0 = belly_leak.surgery_n_ab
	elif i >= 0 and i < belly_leak.holes.size():
		l = belly_leak.holes[i]["ab"]
		n0 = belly_leak.holes[i]["n_ab"]
	else:
		return {}
	if n0.z <= 0.0:
		return {}
	var n := _belly_wall_normal_ab(l, n0)
	var p := _belly_wall_ab(l) + n * 0.003
	return {"origin": _frame * p, "dir": (_frame.basis * n).normalized(), "ab": p, "n_ab": n}


var _rectal_jet: MeshInstance3D
var _rectal_id := -1


func _sync_rectal_jet() -> void:
	var gp = gut_physics()
	var power := 0.0
	if gp != null and gp.ok:
		if _rectal_id < 0:
			var ids: Array = gp.segments.ids_of_route_seg("rectum")
			if not ids.is_empty():
				_rectal_id = int(ids.back())
		if _rectal_id >= 0:
			var ratio: float = float(gp.segments.get_value(_rectal_id, "pressure")) / gp.P_MAX
			power = smoothstep(0.85, 1.0, ratio)
	if power <= 0.0 and _rectal_jet == null:
		return
	if _rectal_jet == null:
		_rectal_jet = BellyLeakScript.make_spray(self, "RectalJet", 9.0)
		_rectal_jet.material_override.set_shader_parameter("tint", Color(0.42, 0.23, 0.09))
	if power > 0.0 or _rectal_jet.visible:
		BellyLeakScript.update_spray(_rectal_jet, anus_world(), -(_frame.basis * anus_axis_ab()), true, power, power, _time)


func _sync_belly_leak_fx() -> void:
	_sync_rectal_jet()
	var bl = belly_leak
	var need: bool = float(bl.leak_weight) > 0.0
	if not need:
		for v in bl.vis:
			if v > 0.0:
				need = true
				break
	if not need and bl.nodes.is_empty():
		return
	bl.ensure_nodes(self)
	for i in BellyLeakScript.MAX_HOLES + 1:
		var em: Dictionary = belly_leak_emitter(i) if float(bl.vis[i]) > 0.01 else {}
		if em.is_empty():
			bl.place(i, Vector3(INF, INF, INF), Vector3.FORWARD, false)
		else:
			bl.place(i, em["origin"], em["dir"], i == BellyLeakScript.MAX_HOLES)



## ======================= t201u 腹壁破口高压肠挤出 =======================
## 判定逻辑见 belly_hernia.gd（每个 OrganRig 一份，分身独立）；挤出 / 放回复用 SurgerySystem 手术钳扯肠体系（hernia_extrude）。
## 破口 = 手术腹网上真实的切口 / 洞（SurgerySystem.hernia_breaches：直切口两唇、剥皮瓣的洞、弹孔 / 捅穿冲出的孔）
##      + t200u 记录的腹壁弹孔（belly_leak.holes，与破腹喷水共用同一份弹孔记录；还没在手术腹网上冲出真孔的，触发时在该处冲孔）。
## 与 t200u 破腹喷水互斥：GutPhysics.has_digestive_leak()（消化道穿孔 / 断裂 / 腹腔游离量）为真 → 不挤出（走喷水）。
const BellyHerniaScript := preload("res://scripts/organs/belly_hernia.gd")
const HERNIA_POLL := 0.1
const HERNIA_SAME_HOLE := 0.03   # belly_leak 弹孔与手术腹网真孔相距 < 3 cm 视为同一个孔
var belly_hernia = BellyHerniaScript.new()
var _hernia_t := 0.0


func clear_belly_hernia() -> void:
	belly_hernia.reset()


## 消化道完好（没有穿孔 / 断裂，腹腔也没有游离量）——与 t200u 喷水前提 A 同一个判定；
## 另外弹道经过肠道的弹孔（t200u 前提 B，via_gut）也按「消化道已破」处理，走喷水不挤出，保证两者互斥。
func digestive_intact() -> bool:
	for h in belly_leak.holes:
		if bool((h as Dictionary).get("via_gut", false)):
			return false
	var gp = _gut_physics
	if gp == null or not bool(gp.ok):
		return true
	return not bool(gp.has_digestive_leak())


## 当前破口列表：手术腹网上的真实破口 + 尚未冲出真孔的 belly_leak 弹孔（{"kind": "bullet", "leak_id"}）。
func hernia_breaches() -> Array:
	var out: Array = []
	var surg := _surgery()
	if surg != null and surg.has_method("hernia_breaches"):
		out.append_array(surg.call("hernia_breaches"))
	var real_c: Array = []
	for b in out:
		if (b as Dictionary).has("c_world"):
			real_c.append((b as Dictionary)["c_world"])
	if belly_leak.holes.is_empty():
		belly_hernia.punched.clear()
	for h in belly_leak.holes:
		var hid := int((h as Dictionary)["id"])
		if belly_hernia.punched.has(hid):
			continue
		var w: Vector3 = _frame * ((h as Dictionary)["ab"] as Vector3)
		var dup := false
		for c in real_c:
			if (c as Vector3).distance_to(w) < HERNIA_SAME_HOLE:
				dup = true
				break
		if not dup:
			out.append({"kind": "bullet", "leak_id": hid})
	return out


func hernia_state() -> Dictionary:
	var surg := _surgery()
	var segs := int(surg.call("hernia_segments")) if surg != null and surg.has_method("hernia_segments") else 0
	var loops := int(surg.call("hernia_loop_count")) if surg != null and surg.has_method("hernia_loop_count") else 0
	var bh = belly_hernia
	return {"rolls": bh.rolls, "triggers": bh.triggers, "base": bh.base_ml, "p": bh.last_p, "ml": bh.last_ml, "armed": bh.armed,
		"segments": segs, "loops": loops, "punched": bh.punched.size()}


func _step_belly_hernia(dt: float) -> void:
	_hernia_t -= dt
	if _hernia_t > 0.0:
		return
	_hernia_t = HERNIA_POLL
	var surg := _surgery()
	if surg == null or not surg.has_method("hernia_extrude"):
		return
	var gp = _gut_physics
	if gp != null and bool(gp.ok):
		_sync_leak_serial(gp)
	var br := hernia_breaches()
	if br.is_empty() and not belly_hernia.armed:
		return
	var ml := float(belly_contents()["total"])
	var n: int = belly_hernia.poll(ml, not br.is_empty() and digestive_intact(), br.size())
	for k in n:
		_hernia_fire(surg, br if k == 0 else hernia_breaches())


func _hernia_fire(surg: Node, br: Array) -> bool:
	if br.is_empty():
		return false
	var b: Dictionary = br[belly_hernia.rng.randi() % br.size()]
	if b.has("leak_id"):
		var hid := int(b["leak_id"])
		var h: Dictionary = {}
		for hh in belly_leak.holes:
			if int((hh as Dictionary)["id"]) == hid:
				h = hh
				break
		if h.is_empty():
			return false
		var ab: Vector3 = h["ab"]
		var n_ab: Vector3 = h["n_ab"]
		# 在静止腹网上冲出真孔（手术腹网 CPU 坐标是未膨胀的静止姿态），之后它就是一个真实破口；喷水仍按 belly_leak 记录。
		belly_hernia.punched[hid] = true
		var nb: Variant = surg.call("hernia_punch", _frame * ab, -(_frame.basis * n_ab).normalized())
		if not (nb is Dictionary) or (nb as Dictionary).is_empty():
			return false
		b = nb
	return bool(surg.call("hernia_extrude", b, belly_hernia.rng.randf()))


## ======================= t204u 非网格穿孔皮肤弹孔贴图 =======================
const SkinBulletMarksScript := preload("res://scripts/organs/skin_bullet_marks.gd")
var skin_marks = SkinBulletMarksScript.new()
var _skin_tri_cache: Dictionary = {}   # mesh instance id -> {"idx": PackedInt32Array, "mesh": Mesh}


func skin_bullet_mark_count() -> int:
	var n := 0
	for m in skin_marks.marks:
		if not bool((m as Dictionary).get("hidden", false)):
			n += 1
	return n


func clear_skin_bullet_marks() -> void:
	skin_marks.clear()


func _skin_tris(mi: MeshInstance3D) -> PackedInt32Array:
	var mesh := mi.mesh
	var id := mi.get_instance_id()
	var ent: Dictionary = _skin_tri_cache.get(id, {})
	if not ent.is_empty() and ent["mesh"] == mesh:
		return ent["idx"]
	var idx := PackedInt32Array()
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
			continue
		var base := 0
		for s2 in s:
			base += (mesh.surface_get_arrays(s2)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var ia = arr[Mesh.ARRAY_INDEX]
		if ia != null and (ia as PackedInt32Array).size() >= 3:
			for k in (ia as PackedInt32Array).size():
				idx.append(base + (ia as PackedInt32Array)[k])
		else:
			for k in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
				idx.append(base + k)
		break   # 皮肤网格只有一个表面；多表面时只用第 0 面（与 _skin_source 一致）
	_skin_tri_cache[id] = {"mesh": mesh, "idx": idx}
	return idx


## 皮肤网格当前蒙皮 + 膨腹后的世界顶点（与画面一致）。
## t205u：膨腹位移的结果按「蒙皮版本 + 膨腹参数 + 颤动 + 躯干参考系」缓存（同一状态下一次开枪的入口 / 出口、多个皮肤网格、
## 重复查询只做一次整网 GDScript 位移循环，约 14 ms → 0）。任一输入变化键就不同，所以不会读到旧位置。
var _skin_vis_cache: Dictionary = {}   # mesh instance id -> {"key": Array, "pts": PackedVector3Array}


func _skin_posed_visible(mi: MeshInstance3D) -> PackedVector3Array:
	var p := _posed_organ_world(mi)
	if p.is_empty() or not belly_active():
		return p
	var key := [_skin_last_sig, _belly_params, belly_jig, _frame]
	var mid := mi.get_instance_id()
	var ent: Dictionary = _skin_vis_cache.get(mid, {})
	if not ent.is_empty() and ent["key"] == key:
		return ent["pts"]
	var out := belly_skin_displace_world(p)
	_skin_vis_cache[mid] = {"key": key, "pts": out}
	return out


static func _t204_tri_hit(o: Vector3, d: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	# Möller–Trumbore；返回 (t, u, v)，未命中 t = INF
	var e1 := b - a
	var e2 := c - a
	var pv := d.cross(e2)
	var det := e1.dot(pv)
	if absf(det) < 1e-12:
		return Vector3(INF, 0, 0)
	var inv := 1.0 / det
	var tv := o - a
	var u := tv.dot(pv) * inv
	if u < -1e-5 or u > 1.00001:
		return Vector3(INF, 0, 0)
	var qv := tv.cross(e1)
	var v := d.dot(qv) * inv
	if v < -1e-5 or u + v > 1.00001:
		return Vector3(INF, 0, 0)
	return Vector3(e2.dot(qv) * inv, u, v)


static func _t204_closest_bary(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var ab := b - a
	var ac := c - a
	var ap := p - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return Vector3(1, 0, 0)
	var bp := p - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return Vector3(0, 1, 0)
	var cp := p - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return Vector3(0, 0, 1)
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		var t := d1 / (d1 - d3)
		return Vector3(1 - t, t, 0)
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		var t2 := d2 / (d2 - d6)
		return Vector3(1 - t2, 0, t2)
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		var t3 := (d4 - d3) / ((d4 - d3) + (d5 - d6))
		return Vector3(0, 1 - t3, t3)
	var den := 1.0 / (va + vb + vc)
	var vv := vb * den
	var ww := vc * den
	return Vector3(1 - vv - ww, vv, ww)


## 在可见皮肤上定位：先沿射线找最近交点，找不到再取离 ref 最近的皮肤点（≤ max_d）。
## 返回 {"mi", "i0", "i1", "i2", "bary", "p", "n"}（p / n 为当前可见世界位置与外法线）。
func skin_locate(ray_o: Vector3, ray_d: Vector3, ref: Vector3, max_d: float = 0.12, use_ray: bool = true, limit_to_ref := false) -> Dictionary:
	var best: Dictionary = {}
	var best_t := INF
	var posed_cache: Dictionary = {}
	for smi in skin_meshes:
		var mi := smi as MeshInstance3D
		if mi == null or not is_instance_valid(mi) or mi.mesh == null:
			continue
		var P := _skin_posed_visible(mi)
		var idx := _skin_tris(mi)
		posed_cache[mi.get_instance_id()] = P
		if not use_ray or ray_d.length_squared() < 1e-10:
			continue
		for t in range(0, idx.size() - 2, 3):
			var i0 := idx[t]
			var i1 := idx[t + 1]
			var i2 := idx[t + 2]
			if i0 >= P.size() or i1 >= P.size() or i2 >= P.size():
				continue
			# t205u：Möller–Trumbore 内联（与 _t204_tri_hit 逐项一致）——每次开枪要扫两张皮肤网格共约 5.7 万个三角形，省掉逐三角形的函数调用 / 返回值分配
			var ta: Vector3 = P[i0]
			var e1: Vector3 = P[i1] - ta
			var e2: Vector3 = P[i2] - ta
			var pv: Vector3 = ray_d.cross(e2)
			var det := e1.dot(pv)
			if absf(det) < 1e-12:
				continue
			var inv := 1.0 / det
			var tv: Vector3 = ray_o - ta
			var hu := tv.dot(pv) * inv
			if hu < -1e-5 or hu > 1.00001:
				continue
			var qv: Vector3 = tv.cross(e1)
			var hv := ray_d.dot(qv) * inv
			if hv < -1e-5 or hu + hv > 1.00001:
				continue
			var ht := e2.dot(qv) * inv
			if ht < best_t and ht > 0.0:
				if limit_to_ref and (ray_o + ray_d * ht).distance_squared_to(ref) > max_d * max_d:
					continue
				best_t = ht
				best = {"mi": mi, "i0": i0, "i1": i1, "i2": i2, "bary": Vector3(1.0 - hu - hv, hu, hv)}
	if best.is_empty():
		var bd := max_d * max_d
		for smi2 in skin_meshes:
			var mi2 := smi2 as MeshInstance3D
			if mi2 == null or not posed_cache.has(mi2.get_instance_id()):
				continue
			var P2: PackedVector3Array = posed_cache[mi2.get_instance_id()]
			var idx2 := _skin_tris(mi2)
			for t2 in range(0, idx2.size() - 2, 3):
				var j0 := idx2[t2]
				var j1 := idx2[t2 + 1]
				var j2 := idx2[t2 + 2]
				if j0 >= P2.size() or j1 >= P2.size() or j2 >= P2.size():
					continue
				# 粗筛：三角形任一顶点离 ref 太远就跳过
				if P2[j0].distance_squared_to(ref) > (max_d + 0.05) * (max_d + 0.05):
					continue
				var by := _t204_closest_bary(ref, P2[j0], P2[j1], P2[j2])
				var q := P2[j0] * by.x + P2[j1] * by.y + P2[j2] * by.z
				var dd := q.distance_squared_to(ref)
				if dd < bd:
					bd = dd
					best = {"mi": mi2, "i0": j0, "i1": j1, "i2": j2, "bary": by}
	if best.is_empty():
		return {}
	return _skin_mark_surface(best, ray_d)


## t205u 性能：贴图只依赖自己绑定的一个三角形，所以只蒙皮 + 膨腹位移这 3 个顶点（公式与整网版 _posed_organ_world_step /
## belly_skin_displace_world 逐项一致），不再每帧、每个贴图对整张皮肤网格（数万顶点）做两次 GDScript 蒙皮 + 位移循环。
## 返回 3 个当前可见世界顶点（含宫体顶升实例变换与膨腹位移）；索引越界 / 网格无效返回空。
func _skin_tri_visible(mi: MeshInstance3D, i0: int, i1: int, i2: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	if mi == null or mi.mesh == null:
		return out
	var src := _skin_source(mi)
	var P: PackedVector3Array = src["P"]
	if i0 < 0 or i1 < 0 or i2 < 0 or i0 >= P.size() or i1 >= P.size() or i2 >= P.size():
		return out
	var ids := [i0, i1, i2]
	out.resize(3)
	if not bool(src["ok"]):
		var xf0: Transform3D = mi.global_transform
		for k in 3:
			out[k] = xf0 * P[int(ids[k])]
	else:
		var skin: Skin = mi.skin
		var bind_bone: PackedInt32Array = src["bind_bone"]
		var bones = src["bones"]
		var wts = src["wts"]
		var skel_xf := _skel.global_transform
		var nb := _skel.get_bone_count()
		var xcache := {}
		for k in 3:
			var i: int = ids[k]
			var acc := Vector3.ZERO
			var wsum := 0.0
			for j in 4:
				var w: float = wts[i * 4 + j]
				if w <= 1e-8:
					continue
				var bind_i: int = bones[i * 4 + j]
				if bind_i >= 0 and bind_i < bind_bone.size():
					var bxf: Transform3D
					if xcache.has(bind_i):
						bxf = xcache[bind_i]
					else:
						var bone_i := bind_bone[bind_i]
						bxf = (skel_xf * _skel.get_bone_global_pose(bone_i) * skin.get_bind_pose(bind_i)) if (bone_i >= 0 and bone_i < nb) else skel_xf
						xcache[bind_i] = bxf
					acc += w * (bxf * P[i])
					wsum += w
			out[k] = acc / wsum if wsum > 1e-8 else _frame * (P[i] - _navel_rest)
		if mi.get_parent() == _skel:
			var extra := mi.global_transform * skel_xf.affine_inverse()
			if extra.origin.length_squared() > 1e-16 or not extra.basis.is_equal_approx(Basis.IDENTITY):
				for k2 in 3:
					out[k2] = extra * out[k2]
	return belly_skin_displace_world(out) if belly_active() else out


func _skin_mark_surface(m: Dictionary, dir: Vector3, contacts := true) -> Dictionary:
	var mi: MeshInstance3D = m["mi"]
	if mi == null or not is_instance_valid(mi) or mi.mesh == null:
		return {}
	var i0 := int(m["i0"])
	var i1 := int(m["i1"])
	var i2 := int(m["i2"])
	var T := _skin_tri_visible(mi, i0, i1, i2)
	if T.size() != 3:
		return {}
	if contacts and _flush_node and not _flush_node.centers.is_empty() and _flush_node.centers[0].w > 0:
		for k in 3:
			T[k] = _flush_node.displace_mark(T[k])
	var by: Vector3 = m["bary"]
	var p := T[0] * by.x + T[1] * by.y + T[2] * by.z
	var n := (T[1] - T[0]).cross(T[2] - T[0])
	if n.length_squared() < 1e-14:
		n = -dir if dir.length_squared() > 1e-10 else Vector3.FORWARD
	n = n.normalized()
	# 外法线：背向弹道方向（入射面朝向射手）
	if dir.length_squared() > 1e-10 and n.dot(dir) > 0.0:
		n = -n
	m["p"] = p
	m["n"] = n
	m["tri"] = T
	return m


## 登记一处皮肤弹孔贴图。ray_o / ray_d 世界射线，ref 参考点。exit_side = 出口（贴图略大）。
func add_skin_bullet_mark(ray_o: Vector3, ray_d: Vector3, ref: Vector3, size: float, exit_side: bool = false, use_ray: bool = true) -> bool:
	var loc := skin_locate(ray_o, ray_d, ref, 0.12, use_ray)
	if loc.is_empty():
		return false
	var n: Vector3 = loc["n"]
	if exit_side:
		n = -n
	skin_marks.add({"mi": loc["mi"], "i0": loc["i0"], "i1": loc["i1"], "i2": loc["i2"], "bary": loc["bary"],
		"size": size, "exit": exit_side, "hidden": false, "twist": randf() * TAU,
		"fd": (-ray_d if exit_side else ray_d).normalized() if ray_d.length_squared() > 1e-10 else Vector3.ZERO,
		"mesh": (loc["mi"] as MeshInstance3D).mesh, "last_p": loc["p"]})
	_update_skin_bullet_marks()
	return true


func _real_breach_centers() -> Array:
	var out: Array = []
	var surg := _surgery()
	if surg != null and surg.has_method("hernia_breaches"):
		for b in surg.call("hernia_breaches"):
			if (b as Dictionary).has("c_world"):
				out.append((b as Dictionary)["c_world"])
	return out


## 每帧摆放贴图：三角形当前蒙皮 + 膨腹位置；皮肤不可见（内脏模式）时隐藏；后来被冲出真孔 / 切开的位置隐藏。
func _update_skin_bullet_marks() -> void:
	if skin_marks.marks.is_empty():
		for n0 in skin_marks.nodes:
			if is_instance_valid(n0) and (n0 as MeshInstance3D).visible:
				(n0 as MeshInstance3D).visible = false
		return
	var layers := 1
	var skin_shown := true
	for smi in skin_meshes:
		if smi != null and is_instance_valid(smi):
			layers = (smi as MeshInstance3D).layers
			skin_shown = (smi as MeshInstance3D).is_visible_in_tree() and layers != VISCERA_BODY_LAYER
			break
	var parent: Node = _skel if _skel else self
	skin_marks.ensure_nodes(parent, layers)
	var breaches := _real_breach_centers()
	var k := 0
	for m in skin_marks.marks:
		var md: Dictionary = m
		var node: MeshInstance3D = skin_marks.nodes[k]
		k += 1
		var smi_m := md.get("mi") as MeshInstance3D
		if smi_m != null and is_instance_valid(smi_m) and smi_m.mesh != md.get("mesh"):
			# 手术切开 / 冲孔换了皮肤网格（顶点重新编号）：按上一帧位置在新网格上重新绑定
			var lp: Vector3 = md.get("last_p", Vector3.ZERO)
			var re := skin_locate(Vector3.ZERO, Vector3.ZERO, lp, 0.08, false)
			md["mesh"] = smi_m.mesh
			if re.is_empty():
				md["hidden"] = true
				node.visible = false
				continue
			md["mi"] = re["mi"]
			md["i0"] = re["i0"]
			md["i1"] = re["i1"]
			md["i2"] = re["i2"]
			md["bary"] = re["bary"]
			md["mesh"] = (re["mi"] as MeshInstance3D).mesh
		var s := _skin_mark_surface(md, Vector3.ZERO)
		if not s.is_empty():
			md["last_p"] = s["p"]
		if s.is_empty() or not skin_shown:
			node.visible = false
			continue
		var p: Vector3 = s["p"]
		var hide := false
		for c in breaches:
			if (c as Vector3).distance_to(p) < 0.025:
				hide = true
				break
		md["hidden"] = hide
		if hide:
			node.visible = false
			continue
		# 法线：用三角形面法线，朝外由皮肤外侧决定——取与「从体内中心指向该点」同向的一侧
		var T: PackedVector3Array = md["tri"]   # 本帧 _skin_mark_surface 已算好的 3 个可见顶点，不再整网蒙皮第二遍
		var fn := (T[1] - T[0]).cross(T[2] - T[0]).normalized()
		# 外侧：入射孔 = 逆着弹道，出口孔 = 顺着弹道（四肢 / 头比躯干中心更可靠）
		var fd: Vector3 = md.get("fd", Vector3.ZERO)
		var outward := -fd if fd.length_squared() > 1e-10 else p - _frame.origin
		if fn.dot(outward) < 0.0:
			fn = -fn
		var up := Vector3.UP
		if absf(fn.dot(up)) > 0.95:
			up = Vector3.RIGHT
		var tx := up.cross(fn).normalized().rotated(fn, float(md.get("twist", 0.0)))
		var ty := fn.cross(tx).normalized()
		var sz := float(md["size"])
		node.global_transform = Transform3D(Basis(tx * sz, ty * sz, fn), p + fn * SkinBulletMarksScript.LIFT)
		if node.layers != layers:
			node.layers = layers
		node.visible = true
	for j in range(k, skin_marks.nodes.size()):
		(skin_marks.nodes[j] as MeshInstance3D).visible = false


## 当前各贴图的世界位置（测试用）。
func skin_bullet_mark_positions() -> Array:
	var out: Array = []
	for i in skin_marks.marks.size():
		if i < skin_marks.nodes.size() and (skin_marks.nodes[i] as MeshInstance3D).visible:
			out.append((skin_marks.nodes[i] as MeshInstance3D).global_position)
	return out
