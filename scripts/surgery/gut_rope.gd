extends MeshInstance3D
## 0.4.03：用手术钳从开放创口里扯出来的一段小肠袢（Verlet 链条）。
## - 两端锚点在腹腔内（被夹住处附近的体内肠管），由 SurgerySystem 每帧按蒙皮 / 软体重算。
## - 每端前 K_IN 个质点钉在「锚点 → 创口出口」的线段上：肠子先从创口里出来、搭过创缘，再往外垂，不穿腹壁。
## - 出口之外的质点：与腹部皮肤（创口周围外皮顶点采样，带法线）碰撞，只能在皮肤外面；四肢胶囊、床 / 地面碰撞。
## - 长度 = 被扯出的长度，按 SEG 一节一节地增加质点；每 MES_EVERY 节一根高弹性系膜弹簧（数量与节数成正比）。
## - 0.4.04：系膜拉向「创口周围」的锚点（mes_anchors，创缘内侧一圈），肠袢挂在腹部周围而不是全垂下去；
##   肠管之间球-球碰撞（同一根相隔 >2 节、以及不同肠袢之间），碰撞半径随蠕动收缩/鼓起变化。
## - 材质：小肠 organ 材质（无缝平铺贴图），CUSTOM0 = 沿管坐标 + 径向，与体内同一蠕动时钟。

const SIDES := 10
const RADIUS := 0.0053 * GutRoute.SI_RADIUS_SCALE  # 与体内小肠沿用同一静息半径比例
const ITER := 6
const GRAVITY := Vector3(0, -9.8, 0)
const DAMP := 0.96             # 0.4.05：加阻尼（原 0.985），防抖动
const MAX_SPEED := 1.2         # 质点最大速度（m/s），防甩动时惯性过冲
const MAX_STRETCH := 1.05      # 0.4.05：每节最长 1.05 倍静止长度（防惯性拉长）
const SEG := 0.022            # 一节的长度
const MIN_PTS := 7
const MAX_PTS := 64
const K_IN := 2               # 每端钉在创口通道里的质点数
const MES_EVERY := 6          # 0.4.05：每 6 节一根系膜（间距加大，不那么密）
const MES_K := 0.05           # 系膜弹簧每次迭代校正比例（越小越软）
const ALONG_UNIT := 0.5
const SKIN_CELL := 0.02
## 0.4.04：体外蠕动增强——CUSTOM0 径向 ×PERI_GAIN，管径静止时鼓 PERI_BULGE（收缩波过处更细）。
const PERI_GAIN := 2.0
const PERI_BULGE := 0.25
const GUT_CELL := 0.03
const SELF_GAP := 2           # 同一根肠子相隔多于 2 个质点才互相碰撞

## 0.4.11：实例参数（默认 = 小肠）。大肠 / 输卵管链用 apply_profile 覆盖。
var radius: float = RADIUS
var damp: float = DAMP
var seg: float = SEG
var min_pts: int = MIN_PTS
var max_pts: int = MAX_PTS
var k_in: int = K_IN
var mes_every: int = MES_EVERY
var profile_id: String = "small"
## 输卵管等：单锚点直线悬链，末端自由（卵巢挂在尽头），不是两端锚住的袢。
var open_chain: bool = false

func apply_profile(p: Dictionary) -> void:
	if p.has("radius"):
		radius = float(p["radius"])
	if p.has("damp"):
		damp = float(p["damp"])
	if p.has("seg"):
		seg = float(p["seg"])
	if p.has("min_pts"):
		min_pts = int(p["min_pts"])
	if p.has("max_pts"):
		max_pts = int(p["max_pts"])
		_reserve_sections()
	if p.has("k_in"):
		k_in = int(p["k_in"])
	if p.has("mes_every"):
		mes_every = int(p["mes_every"])
	if p.has("profile"):
		profile_id = str(p["profile"])
	elif p.has("profile_id"):
		profile_id = str(p["profile_id"])
	if p.has("open_chain"):
		open_chain = bool(p["open_chain"])
	elif profile_id == "adnexa":
		open_chain = true


var anchor_a: Vector3 = Vector3.ZERO
var anchor_b: Vector3 = Vector3.ZERO
var exit_a: Vector3 = Vector3.ZERO
var exit_b: Vector3 = Vector3.ZERO
var mes_root: Vector3 = Vector3.ZERO
var fed_len: float = 0.06
var max_len: float = 0.9
var floor_y: float = -1e9
## 0.4.08：载具里随载体转动的重力（在载具局部坐标系里积分，见 carry）。
var suspension := preload("res://scripts/surgery/water_suspension.gd").new()
var gravity: Vector3 = GRAVITY
var _asleep := false
var _prev_anchor_a := Vector3.ZERO
var _prev_anchor_b := Vector3.ZERO
var capsules: Array = []
## 皮肤采样（世界坐标）
var skin_p: PackedVector3Array = PackedVector3Array()
var skin_n: PackedVector3Array = PackedVector3Array()
## 被钳子夹住的质点（-1 = 没夹）与目标位置
var _pull_target := Vector3.INF
var _pull_tension := 0.0
var hold_index: int = -1:
	set(value):
		hold_index = value
		if value < 0:
			_pull_target = Vector3.INF
			_pull_tension = 0.0
var hold_pos: Vector3 = Vector3.ZERO

var _p: PackedVector3Array = PackedVector3Array()
var _q: PackedVector3Array = PackedVector3Array()
# 手术系统持有空闲表面，按容量和用途分开。复位只回收渲染数据，物理链随节点释放。
var surface_pool: Dictionary = {}
var _tube: TubeSurface
var _route: TubeSurface
var _inited := false
var _grow_side := 0
var _mat_is_organ := false
const BLANCH_EPS := 0.002
const PULSE_EPS := 0.001
var _visual_organ: ShaderMaterial
var _visual_standard: StandardMaterial3D
var _visual_base := Color(0.86, 0.47, 0.45)
var _blanch := 0.0
var _visual_phase := 0.0
var _written_blanch := -1.0
var _written_pulse := -1.0
var _grid: Dictionary = {}
var capsule_pushes: int = 0
var skin_pushes: int = 0
var mesentery_count: int = 0
## 0.4.04：系膜锚点（世界坐标，创口周围、略向腹腔内）；空则退回 mes_root。
var mes_anchors: PackedVector3Array = PackedVector3Array()
## 其它肠袢：[[points, radii], ...]（上一帧的位置）
var others: Array = []
var gut_pushes: int = 0
var _rad: PackedFloat32Array = PackedFloat32Array()
var _kk: PackedFloat32Array = PackedFloat32Array()
## 0.4.05：放回——一节一节缩回腹腔
var retracting := false
var _retract_start := 0.0
var _retract_elapsed := 0.0
var _retract_duration := 1.0
var _shrink_side := 0
var last_max_stretch := 1.0
## 0.4.47：体外悬挂的肠袢并入肠道路线——透视显示路线时，沿绳画一条与体内路线同样细的彩色线，
## 起点在创口处，和体内被扯直的路线连成一条。
## 0.4.53：体外肠段对应的体内 along（anchor_a 端 → anchor_b 端）。CUSTOM0.x 与蠕动相位都按它算，
## 所以体外这段与体内同一肠段同名、同状态、同蠕动，矩阵点选高亮按 along 精确落到体外段。
var along_a := -1.0
var along_b := -1.0
var seam_radii := Vector2.ZERO


func set_along_span(a: float, b: float) -> void:
	if absf(a - along_a) > 1e-5 or absf(b - along_b) > 1e-5:
		along_a = a
		along_b = b
		_asleep = false


func _along_at(s: float, total: float) -> float:
	if along_a < 0.0 or along_b < 0.0:
		return s / ALONG_UNIT
	return lerpf(along_a, along_b, clampf(s / maxf(total, 1e-5), 0.0, 1.0))

var route_show := false:
	set(v):
		if v != route_show:
			route_show = v
			_asleep = false
var route_color := Color.WHITE:
	set(v):
		if v != route_color:
			route_color = v
			_asleep = false
var _route_mi: MeshInstance3D
const ROUTE_R := 0.0013
const ROUTE_SIDES := 6
const RETRACT_END_LEN := 0.05


func _ready() -> void:
	_reserve_sections()
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if material_override == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = _visual_base
		m.roughness = 0.32
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		material_override = m
		_visual_standard = m
	add_to_group(HangGrab.GROUP)


# ---------------------------------------------------------------- t96u 悬垂器官共享抓取接口（HangGrab）
## 已扯出体外的肠袢段可被普通互动工具抓住拖动 / 甩；和拿取工具一样不从创口里再多拉（上限 = 已扯出长度）。
var _hg_on := false


func hang_pick(origin: Vector3, dir: Vector3) -> Dictionary:
	if retracting or not is_visible_in_tree() or _p.size() < 3:
		return {}
	var pk: Array = ray_pick(origin, dir)
	var idx := int(pk[0])
	if idx <= 0 or idx >= _p.size() - 1 or float(pk[1]) > maxf(radius + 0.006, 0.012):
		return {}
	var d := dir.normalized()
	var t := (_p[idx] - origin).dot(d)
	return {"t": t, "point": origin + d * t, "anchor": _p[idx], "part": "gut", "idx": idx}


func hang_grab(hit: Dictionary, _origin: Vector3, _dir: Vector3) -> bool:
	var idx := int(hit.get("idx", -1))
	if idx <= 0 or idx >= _p.size() - 1:
		return false
	hold_index = idx
	hold_pos = _p[idx]
	_hg_on = true
	return true


const FEED_SPEED := 1.2  # 米 / 秒
const RATE_C := 0.08


func get_pull_tension() -> float:
	return _pull_tension


## x 为受拉长度占上限的比例，xdot 为正向伸长速率（每秒）。
func pull_force(x: float, xdot: float) -> float:
	var k3 := 1.25 if profile_id == "colon" else 0.8
	return 0.2 * x + k3 * x * x * x + RATE_C * maxf(xdot, 0.0)


func forceps_target(target: Vector3, no_feed := false, reach_min := 0.0) -> void:
	if hold_index <= 0 or hold_index >= _p.size() - 1:
		return
	if no_feed:
		_pull_target = Vector3.INF
		_pull_tension = 0.0
		_follow_tip(target, 0.0, reach_min)
	else:
		_pull_target = target


func _follow_tip(target: Vector3, dt: float, reach_min: float) -> void:
	var fa := float(hold_index) / float(_p.size() - 1)
	var fb := 1.0 - fa
	var da := anchor_a.distance_to(exit_a)
	var db := anchor_b.distance_to(exit_b)
	var need := maxf((da + exit_a.distance_to(target)) / maxf(fa, 0.05), (db + exit_b.distance_to(target)) / maxf(fb, 0.05)) * 1.03
	if dt > 0.0 and max_len > 0.0:
		# 解 v = FEED_SPEED / (1 + 2 F(x, v/max_len))，避免上一帧速度反馈引发振荡。
		var b := 1.0 + 2.0 * pull_force(fed_len / max_len, 0.0)
		var speed := 2.0 * FEED_SPEED / (b + sqrt(b * b + 8.0 * RATE_C * FEED_SPEED / max_len))
		var old := fed_len
		fed_len = minf(max_len, minf(maxf(need, old), old + speed * dt))
		_pull_tension = clampf(pull_force(minf(need, fed_len) / max_len, (fed_len - old) / (dt * max_len)), 0.0, 1.0)
	if need > fed_len:
		var em := (exit_a + exit_b) * 0.5
		var reach := maxf(minf(fed_len * fa - da, fed_len * fb - db) / 1.03, maxf(0.01, reach_min))
		if target.distance_to(em) > reach:
			target = em + (target - em).normalized() * reach
	hold_pos = target


func hang_drag(target: Vector3) -> void:
	if _hg_on:
		forceps_target(target, true)


func hang_release() -> void:
	if _hg_on:
		hold_index = -1
	_hg_on = false


## 传入已注册、仅供本绳使用的器官材质副本。
func use_organ_material(mat: ShaderMaterial) -> void:
	material_override = mat
	_mat_is_organ = mat != null
	_visual_organ = mat
	_written_blanch = -1.0
	_written_pulse = -1.0
	if mat:
		# 体外中心已由 Verlet 给出，保留 along 高亮，展开采样退回默认黑。
		mat.set_shader_parameter("gut_unfold_tex", null)
		# 第二根绳复制材质时，体内已有第一处隐藏和拉直。体外不能再施加这两种位移。
		var empty := PackedVector4Array()
		empty.resize(4)
		mat.set_shader_parameter("gut_eat", empty)
		mat.set_shader_parameter("gut_pull0", Vector4.ZERO)
		var extra := PackedVector4Array()
		extra.resize(10)
		mat.set_shader_parameter("gut_pull_extra", extra)
		var base = mat.get_shader_parameter("base_color")
		_visual_base = base if base is Color else Color(0.77, 0.47, 0.42)


func uses_organ_material() -> bool:
	return _mat_is_organ


func _update_tissue_visual(dt: float) -> void:
	var visual_material: Material = _visual_organ if _visual_organ else _visual_standard
	if open_chain or visual_material == null or visual_material != material_override:
		return
	var strain := 0.0
	if hold_index >= 0:
		# 各体外段独立归一化，再求均值。出口内的固定段不参与。
		var rest := segment_rest()
		var end := _p.size() - 1 - k_in
		if rest > 0.0 and end > k_in:
			for i in range(k_in + 1, end + 1):
				var ratio := _p[i].distance_to(_p[i - 1]) / rest
				strain += clampf((ratio - 1.0) / (MAX_STRETCH - 1.0), 0.0, 1.0)
			strain /= float(end - k_in)
	var target := 0.75 * get_pull_tension() + 0.25 * strain
	var tau := 0.12 if target > _blanch else 0.28
	_blanch = lerpf(_blanch, target, 1.0 - exp(-dt / tau))
	_visual_phase = fposmod(_visual_phase + TAU * 0.42 * dt, TAU)
	var wave := sin(_visual_phase)
	var colon := profile_id == "colon"
	if _visual_organ:
		if _written_pulse < 0.0:
			_visual_organ.set_shader_parameter("wet", 0.44 if colon else 0.48)
			_visual_organ.set_shader_parameter("roughness", 0.45 if colon else 0.43)
		var vessel := 0.020 + 0.012 * wave
		if absf(vessel - _written_pulse) >= PULSE_EPS:
			_visual_organ.set_shader_parameter("vessel_amp", vessel)
			_written_pulse = vessel
		if absf(_blanch - _written_blanch) >= BLANCH_EPS:
			# 贴图的基色可为白，适度提升 HDR 乘色以保留贴图细节并减弱红色主导。
			var pale := _visual_base * Color(1.08, 1.24, 1.30)
			_visual_organ.set_shader_parameter("base_color", _visual_base.lerp(pale, _blanch))
			_written_blanch = _blanch
	else:
		if _written_pulse < 0.0:
			_visual_standard.metallic_specular = 0.45
		var rough := (0.40 if colon else 0.38) + 0.006 * wave
		if absf(rough - _written_pulse) >= PULSE_EPS:
			_visual_standard.roughness = rough
			_written_pulse = rough
		if absf(_blanch - _written_blanch) >= BLANCH_EPS:
			_visual_standard.albedo_color = _visual_base.lerp(Color(0.96, 0.77, 0.76), 0.55 * _blanch)
			_written_blanch = _blanch


func point_count() -> int:
	return _p.size()


func points() -> PackedVector3Array:
	return _p


func set_points(pts: PackedVector3Array) -> void:
	_sections_dirty = true
	_p = pts.duplicate()
	if _q.size() != _p.size():
		_q = _p.duplicate()
	else:
		for i in mini(_q.size(), _p.size()):
			_q[i] = _p[i]


# C3。与 TubeSurface 同用世界质点和中心差分切线。按绳共享，首次查询才运输截面。
var _arc := PackedFloat64Array()
var _frames := PackedVector3Array() # 每环连续存 tangent、b1
var _sections_dirty := true
var _seed_t := Vector3.ZERO
var _seed_n := Vector3.ZERO
var _section := {"center": Vector3.ZERO, "radius": 0.0, "basis": Basis.IDENTITY}


func _reserve_sections() -> void:
	_arc.resize(max_pts)
	_frames.resize(2 * max_pts)
	_sections_dirty = true


func _transport(t: Vector3, n: Vector3, next: Vector3) -> Vector3:
	# 反平行时绕原法线回转，避免最短弧的任意轴。
	if t.dot(next) > -0.99999:
		n = Quaternion(t, next) * n
	return n.slide(next).normalized()


func _prepare_sections(reference: Basis) -> void:
	var last := _p.size() - 1
	var t := _seed_t
	var normal := _seed_n
	if t == Vector3.ZERO:
		t = reference.z * signf(along_b - along_a)
		normal = reference.x
	for i in _p.size():
		if i > 0:
			_arc[i] = _arc[i - 1] + _p[i].distance_to(_p[i - 1])
		var next := _p[mini(last, i + 1)] - _p[maxi(0, i - 1)]
		if next.length_squared() > 1e-12:
			next = next.normalized()
			normal = _transport(t, normal, next)
			t = next
		_frames[2 * i] = t
		_frames[2 * i + 1] = normal
	_seed_t = _frames[0]
	_seed_n = _frames[1]
	_sections_dirty = false


# 负值表示不匹配。通道内按两端实际弧长混合，末段回收时即使夹点仍在窗口中央也退回体内。
func section_weight(along: float, reference: Basis) -> float:
	var last := _p.size() - 1
	if last < 1 or along_a < 0.0 or along_b < 0.0 or absf(along_b - along_a) < 1e-7:
		return -1.0
	var u := inverse_lerp(along_a, along_b, along)
	if u < 0.0 or u > 1.0:
		return -1.0
	if _sections_dirty:
		_prepare_sections(reference)
	var total := _arc[last]
	if total < 1e-6:
		return -1.0
	var k := mini(k_in, last)
	var left := smoothstep(0.0, maxf(_arc[k], 0.001), total * u)
	var right := smoothstep(0.0, maxf(total - _arc[last - k], 0.001), total * (1.0 - u))
	return left * right * smoothstep(RETRACT_END_LEN, RETRACT_END_LEN + 0.07, fed_len)


# section_weight 命中后调用。返回借用的截面，方向按递增 mesh_along。
func sample_section(along: float) -> Dictionary:
	var lo := 0
	var hi := _p.size() - 1
	var distance := inverse_lerp(along_a, along_b, along) * _arc[hi]
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if _arc[mid] <= distance:
			lo = mid
		else:
			hi = mid
	var f := clampf((distance - _arc[lo]) / maxf(_arc[hi] - _arc[lo], 1e-9), 0.0, 1.0)
	var t := _frames[2 * lo]
	var n := _frames[2 * lo + 1]
	var next := _frames[2 * hi]
	var turn := Quaternion(t, next) if t.dot(next) > -0.99999 else Quaternion(n, PI)
	var rot := Quaternion.IDENTITY.slerp(turn, f)
	t = (rot * t) * signf(along_b - along_a)
	n = rot * n
	_section.basis = Basis(n, t.cross(n), t)
	_section.center = _p[lo].lerp(_p[hi], f)
	_section.radius = lerpf(radius_at(lo), radius_at(hi), f)
	return _section


func segment_rest() -> float:
	return fed_len / float(maxi(_p.size() - 1, 1))


func outside_range() -> Vector2i:
	if open_chain:
		return Vector2i(k_in + 1, maxi(_p.size() - 1, k_in + 1))
	return Vector2i(k_in + 1, _p.size() - 2 - k_in)


func _want_pts() -> int:
	return clampi(int(ceil(fed_len / seg)) + 1, min_pts, max_pts)


func _init_chain() -> void:
	var n := _want_pts()
	_p.resize(n)
	_q.resize(n)
	if open_chain:
		var tip := exit_a
		if tip.distance_to(anchor_a) < 0.004:
			tip = anchor_a + Vector3(0, 0, 0.04)
		var dir := tip - anchor_a
		if dir.length_squared() < 1e-8:
			dir = Vector3(0, 0, 1)
		else:
			dir = dir.normalized()
		var length := maxf(fed_len, float(n - 1) * seg)
		for i in n:
			var u := float(i) / float(maxi(n - 1, 1))
			var p: Vector3 = anchor_a.lerp(anchor_a + dir * length, u)
			_p[i] = p
			_q[i] = p
		_inited = true
		return
	var mid := (exit_a + exit_b) * 0.5
	for i in n:
		var u := float(i) / float(n - 1)
		var p: Vector3
		if u < 0.5:
			p = anchor_a.lerp(mid, u * 2.0)
		else:
			p = mid.lerp(anchor_b, u * 2.0 - 1.0)
		_p[i] = p
		_q[i] = p
	_inited = true


## 被扯出更多：在两侧出口处交替插入新的一节（肠子从创口里一节节被拉出来）。
func _grow() -> void:
	var want := _want_pts()
	while _p.size() < want:
		if open_chain:
			var n0 := _p.size()
			var tip: Vector3 = _p[n0 - 1]
			var prev: Vector3 = _p[n0 - 2] if n0 > 1 else tip
			var ext := tip * 2.0 - prev
			_p.append(ext)
			_q.append(ext)
			continue
		var side := _grow_side
		var n := _p.size()
		var at := k_in + 1 if side == 0 else n - 1 - k_in
		at = clampi(at, 1, n - 1)
		var src: Vector3 = (_p[at - 1] + _p[at]) * 0.5
		_p.insert(at, src)
		_q.insert(at, src)
		if hold_index >= at:
			hold_index += 1
		_grow_side = 1 - side


## 0.4.08：把所有质点（当前 + 上一帧）随载体刚体搬运，载具运动不再产生惯性 / 拉长。
func carry(xf: Transform3D) -> void:
	_sections_dirty = true
	_seed_t = xf.basis * _seed_t
	_seed_n = xf.basis * _seed_n
	for i in _p.size():
		_p[i] = xf * _p[i]
	for i in _q.size():
		_q[i] = xf * _q[i]
	if hold_index >= 0:
		hold_pos = xf * hold_pos
		if _pull_target.is_finite():
			_pull_target = xf * _pull_target


# D2。沿局部切线消除微滑，滑动时按秒衰减。传入 Verlet 位移。
const STICK_SPEED := 0.018
const SLIDE_DRAG := 18.0
const BEND := 0.055


func _exit_friction(move: Vector3, tangent: Vector3, dt: float, weight: float) -> Vector3:
	var slip := move.dot(tangent)
	var keep := 0.0 if absf(slip) <= STICK_SPEED * dt else exp(-SLIDE_DRAG * weight * dt)
	return move - tangent * (slip * (1.0 - keep))


# 二阶差分的弹性回正，三点反向分摊，避免整条绳链向中心收缩。
func _bend(n: int) -> void:
	for i in range(k_in + 1, n - 1 - k_in):
		var correction := (_p[i - 1] + _p[i + 1] - 2.0 * _p[i]) * BEND
		if not _fixed(i):
			_p[i] += 2.0 * correction
		if not _fixed(i - 1):
			_p[i - 1] -= correction
		if not _fixed(i + 1):
			_p[i + 1] -= correction


func step(dt: float) -> void:
	var perf_start := Time.get_ticks_usec() if PerfMetrics.enabled else -1
	if dt <= 0.0:
		if perf_start >= 0:
			PerfMetrics.finish_timing("gut_rope", perf_start)
		return
	dt = minf(dt, 1.0 / 30.0)
	suspension.sample(self, (exit_a+exit_b)*.5, dt)
	if not _inited:
		_init_chain()
	fed_len = minf(fed_len, max_len)
	if retracting:
		hold_index = -1
		_retract_elapsed = minf(_retract_duration, _retract_elapsed + dt)
		var u := _retract_elapsed / _retract_duration
		fed_len = lerpf(_retract_start, RETRACT_END_LEN, u * u * (3.0 - 2.0 * u))
		_shrink()
		_asleep = false
	elif _pull_target.is_finite() and hold_index > 0 and hold_index < _p.size() - 1:
		_follow_tip(_pull_target, dt, 0.0)
	elif hold_index < 0 and _p.size() >= 2:
		var max_v2 := 0.0
		for i0 in _p.size():
			if i0 < _q.size():
				max_v2 = maxf(max_v2, _p[i0].distance_squared_to(_q[i0]))
		var anchor_moved := anchor_a.distance_squared_to(_prev_anchor_a) > 4e-10 or anchor_b.distance_squared_to(_prev_anchor_b) > 4e-10
		_prev_anchor_a = anchor_a
		_prev_anchor_b = anchor_b
		if suspension.immersion == 0. and not anchor_moved and max_v2 < 4e-10:
			if _asleep:
				_update_tissue_visual(dt)
				if perf_start >= 0:
					PerfMetrics.finish_timing("gut_rope", perf_start)
				return
			_asleep = true
			_grow()
			_update_radii()
			_build_mesh()
			_update_tissue_visual(dt)
			if perf_start >= 0:
				PerfMetrics.finish_timing("gut_rope", perf_start)
			return
	_asleep = false
	_prev_anchor_a = anchor_a
	_prev_anchor_b = anchor_b
	_grow()
	var n := _p.size()
	var rest := fed_len / float(n - 1)
	_pin_a = exit_a
	_pin_b = exit_b
	if not open_chain and profile_id == "small":
		_fit_channel(rest, n)
	_build_grid()
	for i in range(1, n - 1):
		var cur := _p[i]
		var v := (cur - _q[i]) * damp
		var vmax := MAX_SPEED * dt
		if v.length_squared() > vmax * vmax:
			v = v.normalized() * vmax
		v = v * suspension.retention + suspension.drift + gravity * suspension.gravity_scale * dt * dt
		var gap := mini(i, n - 1 - i) - k_in
		if not open_chain and gap >= 1 and gap <= 2 and i != hold_index:
			# 左邻点已经积分，用 _q 取步初位置。
			var tangent := (_p[i + 1] - _q[i - 1]).normalized()
			v = _exit_friction(v, tangent, dt, 1.0 if gap == 1 else 0.5)
		_q[i] = cur
		_p[i] = cur + v
	var mes_len := mesentery_length()
	_update_radii()
	capsule_pushes = 0
	skin_pushes = 0
	mesentery_count = 0
	for _it in ITER:
		_pin_channel()
		var hold_ok := hold_index > 0 and ((hold_index < n - 1) if not open_chain else (hold_index < n))
		if hold_ok:
			_p[hold_index] = hold_pos
		if not open_chain:
			_bend(n)
		for i in n - 1:
			var a := _p[i]
			var b := _p[i + 1]
			var d := b - a
			var l := d.length()
			if l < 1e-7:
				continue
			var corr := d * ((l - rest) / l)
			var wa := 0.0 if _fixed(i) else 0.5
			var wb := 0.0 if _fixed(i + 1) else 0.5
			var ws := wa + wb
			if ws <= 0.0:
				continue
			_p[i] = a + corr * (wa / ws)
			_p[i + 1] = b - corr * (wb / ws)
		var cnt := 0
		for im in range(k_in + mes_every, n - 1 - k_in, mes_every):
			cnt += 1
			if _fixed(im):
				continue
			var root := mesentery_anchor(im)
			var dm := _p[im] - root
			var lm := dm.length()
			if lm > mes_len:
				_p[im] -= dm / lm * mesentery_correction(lm - mes_len)
		mesentery_count = cnt
		_collide_guts()
		if _it % 2 == 1:
			_collide()
	_pin_channel()
	if hold_index > 0 and hold_index < n - 1:
		_p[hold_index] = hold_pos
	_limit_stretch(rest)
	_build_mesh()
	_update_tissue_visual(dt)
	if perf_start >= 0:
		PerfMetrics.finish_timing("gut_rope", perf_start)


# 刚夹住或放回时，固定的两段通道可能比整条绳还长。保留两端锚点，
# 将通道出口限制在可达范围，并给两出口之间的自由段留足长度。
var _pin_a: Vector3
var _pin_b: Vector3


func _fit_channel(rest: float, n: int) -> void:
	var reach := rest * k_in
	_pin_a = anchor_a + (_pin_a - anchor_a).limit_length(reach)
	_pin_b = anchor_b + (_pin_b - anchor_b).limit_length(reach)
	var free := rest * (n - 1 - 2 * k_in)
	var gap := _pin_a.distance_to(_pin_b)
	if gap > free:
		var t := float(k_in) / (n - 1)
		var a := anchor_a.lerp(anchor_b, t)
		var b := anchor_b.lerp(anchor_a, t)
		var weight := clampf((gap - free) / maxf(gap - a.distance_to(b), 1e-7), 0.0, 1.0)
		_pin_a = _pin_a.lerp(a, weight)
		_pin_b = _pin_b.lerp(b, weight)


# 多绳碰撞或快速移动时，有限次松弛可能仍有超长段。逐点同时满足
# 到前一点的限制和到另一出口的剩余长度，避免把误差推到最后一段。
func _bound_free_span(limit: float) -> void:
	var end := _p.size() - 1 - k_in
	for i in range(k_in + 1, end):
		var prev := _p[i - 1]
		var next := _p[i]
		if next.distance_to(prev) > limit:
			next = prev + (next - prev).limit_length(limit)
		var remaining := (end - i) * limit
		if next.distance_to(_p[end]) > remaining:
			var feasible := prev + (_p[end] - prev).limit_length(limit)
			var slack := maxf(0.0, remaining - feasible.distance_to(_p[end]))
			next = feasible.lerp(next, slack / (slack + (next.distance_to(_p[end]) - remaining)))
		_p[i] = next


## 0.4.05：硬性限制每节长度 ≤ MAX_STRETCH × rest（来回多遍直到满足），并记录最大拉伸比。
func _limit_stretch(rest: float) -> void:
	var n := _p.size()
	# 为下方迭代退出容差预留余量，不增加遍数。
	var lim := rest * MAX_STRETCH / (1.0 if open_chain else 1.0005)
	# 前 12 遍钳夹点固定（最多 60 遍）；仍不满足（钳尖拉得比肠管还远）就让钳夹点也被肠管拽回来
	for _pass in 60:
		var worst := 0.0
		var free_hold := _pass >= 12
		for k in n - 1:
			var i := k if _pass % 2 == 0 else n - 2 - k
			var a := _p[i]
			var b := _p[i + 1]
			var d := b - a
			var l := d.length()
			if l <= lim or l < 1e-7:
				continue
			var fa := _fixed(i) and not (free_hold and i == hold_index)
			var fb := _fixed(i + 1) and not (free_hold and i + 1 == hold_index)
			if fa and fb:
				continue
			worst = maxf(worst, l / lim)
			var corr := d * ((l - lim) / l)
			if fa:
				_p[i + 1] = b - corr
			elif fb:
				_p[i] = a + corr
			else:
				_p[i] = a + corr * 0.5
				_p[i + 1] = b - corr * 0.5
		if worst <= 1.0005:
			break
	if not open_chain and profile_id == "small":
		_bound_free_span(lim)
	if hold_index > 0 and hold_index < n - 1:
		hold_pos = _p[hold_index]
	var mx := 0.0
	for i2 in n - 1:
		if _fixed(i2) and _fixed(i2 + 1):
			continue
		var r2 := _p[i2].distance_to(_p[i2 + 1]) / maxf(rest, 1e-6)
		mx = maxf(mx, r2)
	last_max_stretch = mx


## 开始放回：约 t 秒内一节节缩回腹腔。
func start_retract(t: float = 1.0) -> void:
	retracting = true
	hold_index = -1
	_retract_start = clampf(fed_len, RETRACT_END_LEN, max_len)
	_retract_elapsed = 0.0
	_retract_duration = maxf(t, 0.05)


func retract_done() -> bool:
	return retracting and fed_len <= RETRACT_END_LEN + 1e-9 and _p.size() <= _want_pts()


## 缩回：从两侧出口处交替去掉一节（与 _grow 相反）。
func _shrink() -> void:
	var want := _want_pts()
	while _p.size() > want and _p.size() > min_pts:
		var n := _p.size()
		var at := k_in + 1 if _shrink_side == 0 else n - 2 - k_in
		at = clampi(at, 1, n - 2)
		_p.remove_at(at)
		_q.remove_at(at)
		_shrink_side = 1 - _shrink_side


## 系膜松弛长度：随扯出长度增加，但封顶——肠袢挂在创口周围。
func mesentery_length() -> float:
	var slack := minf(0.03 + fed_len * 0.14, 0.11)
	return slack * 0.75 if profile_id == "colon" else slack


func mesentery_correction(excess: float) -> float:
	if excess <= 0.0:
		return 0.0
	if open_chain:
		return excess * MES_K
	var u := minf(excess / (0.055 if profile_id == "colon" else 0.09), 1.0)
	return excess * MES_K * (0.2 + 1.2 * u * u)


## 按体外段相对位置沿创缘分布，连续插值，避免最近点聚集及逐帧建表。
func mesentery_anchor(im: int) -> Vector3:
	var t := clampf(float(im - k_in) / maxi(1, _p.size() - 1 - 2 * k_in), 0.0, 1.0)
	if mes_anchors.is_empty():
		return mes_root + (anchor_b - anchor_a) * (t - 0.5)
	var f := t * (mes_anchors.size() - 1)
	var i := int(f)
	return mes_anchors[i].lerp(mes_anchors[mini(i + 1, mes_anchors.size() - 1)], f - i)


## 每个质点的蠕动收缩量（与 organ.gdshader 的 pulse() 同一公式）和对应的碰撞半径。
func _update_radii() -> void:
	var n := _p.size()
	_rad.resize(n)
	_kk.resize(n)
	var amp := 0.3
	var on := 1.0
	var waves := 1.55
	var clk := Vector3.ZERO
	var segk := 1.0
	var sm := material_override as ShaderMaterial
	if sm:
		var v = sm.get_shader_parameter("peri_amp")
		if v != null: amp = float(v)
		v = sm.get_shader_parameter("peri_on")
		if v != null: on = float(v)
		v = sm.get_shader_parameter("peri_waves")
		if v != null: waves = float(v)
		v = sm.get_shader_parameter("peri_clock")
		if v != null: clk = v
		v = sm.get_shader_parameter("peri_seg")
		if v != null: segk = float(v)
	var s := 0.0
	var total := _total_len() if _mat_is_organ else 0.0
	for i in n:
		if i > 0:
			s += _p[i].distance_to(_p[i - 1])
		var k := pulse(_along_at(s, total), clk, amp, waves, segk) * on if _mat_is_organ else 0.0
		_kk[i] = k
		_rad[i] = _base_rad(i, n) * maxf(0.15, 1.0 + PERI_BULGE - PERI_GAIN * k)


func _total_len() -> float:
	var tot := 0.0
	for i in range(1, _p.size()):
		tot += _p[i].distance_to(_p[i - 1])
	return tot


func _base_rad(i: int, n: int) -> float:
	var u := float(i) / float(maxi(n - 1, 1))
	var base := radius * (0.94 + 0.06 * minf(1.0, sin(PI * u) * 4.0))
	var edge := mini(i, n - 1 - i)
	if edge < k_in and seam_radii.x > 0.0:
		# 管口按所在路线的局部半径接合，抵消体外静息鼓起，向出口平滑过渡。
		var seam := seam_radii.x if i < k_in else seam_radii.y
		return lerpf(seam / (1.0 + PERI_BULGE), base, float(edge) / k_in)
	return base


static func _lobe(frac: float, width: float) -> float:
	var d := minf(frac, 1.0 - frac)
	var t := 1.0 - minf(1.0, d / maxf(1e-4, width))
	return t * t * (3.0 - 2.0 * t)


static func pulse(along: float, clk: Vector3, amp: float, waves: float, segk: float) -> float:
	var n := maxf(0.2, waves)
	var p := fposmod(along * n - clk.x * n, 1.0)
	var perist := _lobe(p, 0.34)
	var p2 := fposmod(along * 0.85 - clk.x * 0.55, 1.0)
	var perist2 := _lobe(p2, 0.42)
	var haustra := 0.5 + 0.5 * sin(along * 12.0 * PI - clk.y)
	var mixv := 0.5 + 0.5 * sin(along * 7.0 * PI + clk.z)
	var hs := haustra * haustra * (3.0 - 2.0 * haustra)
	var ms := mixv * mixv * (3.0 - 2.0 * mixv)
	var seg := hs * 0.45 + ms * 0.25
	var shape := perist * 0.62 + perist2 * 0.28 + seg * 0.18 * segk
	return shape * (0.16 + amp * 0.42)


func radius_at(i: int) -> float:
	return _rad[i] if i >= 0 and i < _rad.size() else radius


func radii() -> PackedFloat32Array:
	return _rad


## 肠管之间的球-球碰撞：同一根（相隔 > SELF_GAP）互推各一半；与其它肠袢只推自己（对方各自步进时推它自己）。
func _collide_guts() -> void:
	var n := _p.size()
	if _rad.size() != n:
		return
	var grid := {}
	for i in n:
		var c := Vector3i(floori(_p[i].x / GUT_CELL), floori(_p[i].y / GUT_CELL), floori(_p[i].z / GUT_CELL))
		if grid.has(c):
			(grid[c] as Array).append(i)
		else:
			grid[c] = [i]
	for i in n:
		var c0 := Vector3i(floori(_p[i].x / GUT_CELL), floori(_p[i].y / GUT_CELL), floori(_p[i].z / GUT_CELL))
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var arr = grid.get(c0 + Vector3i(dx, dy, dz))
					if arr == null:
						continue
					for j in arr:
						if j <= i + SELF_GAP:
							continue
						var d := _p[j] - _p[i]
						var l := d.length()
						var rr := _rad[i] + _rad[j]
						if l >= rr:
							continue
						var dirv := d / l if l > 1e-6 else Vector3.UP
						var wi := 0.0 if _fixed(i) else 1.0
						var wj := 0.0 if _fixed(j) else 1.0
						if wi + wj <= 0.0:
							continue
						var corr := dirv * (rr - l)
						_p[i] -= corr * (wi / (wi + wj))
						_p[j] += corr * (wj / (wi + wj))
						gut_pushes += 1
	for o in others:
		var op: PackedVector3Array = o[0]
		var orr: PackedFloat32Array = o[1]
		for j in op.size():
			var q := op[j]
			var rj: float = orr[j] if j < orr.size() else radius
			for i in n:
				if _fixed(i):
					continue
				var d := _p[i] - q
				var rr := _rad[i] + rj
				if absf(d.x) >= rr or absf(d.y) >= rr or absf(d.z) >= rr:
					continue
				var l := d.length()
				if l >= rr:
					continue
				_p[i] += (d / l if l > 1e-6 else Vector3.UP) * (rr - l)
				gut_pushes += 1


## 不相邻质点之间的最小「表面间距」（负 = 重叠）；含其它肠袢。
func min_gut_clearance() -> float:
	# 只算创口外的质点（通道里钉住的质点在腹腔内，两段肠袢共用同一个创口）。
	var best := 1e9
	var n := _p.size()
	for i in n:
		if _fixed(i):
			continue
		for j in range(i + SELF_GAP + 1, n):
			if _fixed(j):
				continue
			best = minf(best, _p[i].distance_to(_p[j]) - radius_at(i) - radius_at(j))
		for o in others:
			var op: PackedVector3Array = o[0]
			var orr: PackedFloat32Array = o[1]
			for j in range(k_in + 1, op.size() - k_in - 1):
				best = minf(best, _p[i].distance_to(op[j]) - radius_at(i) - (orr[j] if j < orr.size() else radius))
	return best


func _fixed(i: int) -> bool:
	var n := _p.size()
	if open_chain:
		return i <= k_in or i == hold_index
	return i <= k_in or i >= n - 1 - k_in or i == hold_index


func _pin_channel() -> void:
	var n := _p.size()
	if open_chain:
		# 只有宫角一端钉住，末端（卵巢）自由下垂。
		for k in k_in + 1:
			var u := float(k) / float(maxi(k_in, 1))
			_p[k] = anchor_a.lerp(_pin_a, u)
			_q[k] = _p[k]
		return
	for k in k_in + 1:
		var u := float(k) / float(k_in)
		_p[k] = anchor_a.lerp(_pin_a, u)
		_p[n - 1 - k] = anchor_b.lerp(_pin_b, u)
		_q[k] = _p[k]
		_q[n - 1 - k] = _p[n - 1 - k]


func _cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / SKIN_CELL), floori(p.y / SKIN_CELL), floori(p.z / SKIN_CELL))


func _build_grid() -> void:
	_grid.clear()
	for i in skin_p.size():
		var c := _cell(skin_p[i])
		if _grid.has(c):
			(_grid[c] as PackedInt32Array).append(i)
		else:
			_grid[c] = PackedInt32Array([i])


## 皮肤外侧高度（< RADIUS 表示贴着或在皮肤里面），返回 [h, n]。
func _skin_h(p: Vector3) -> Array:
	var c0 := _cell(p)
	var best := 1e9
	var bi := -1
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				var arr = _grid.get(c0 + Vector3i(dx, dy, dz))
				if arr == null:
					continue
				for i in arr:
					var d := p.distance_squared_to(skin_p[i])
					if d < best:
						best = d
						bi = i
	if bi < 0:
		return [1e9, Vector3.UP]
	var nn: Vector3 = skin_n[bi]
	return [(p - skin_p[bi]).dot(nn), nn]


func _collide() -> void:
	var n := _p.size()
	for i in range(1, n - 1):
		if _fixed(i):
			continue
		var p := _p[i]
		var ri := radius_at(i)
		var sh := _skin_h(p)
		var h: float = sh[0]
		# 只处理皮肤附近（内侧 4cm 以内），更深的点说明离开了采样区域
		if h < ri and h > -0.04:
			p += (sh[1] as Vector3) * (ri - h)
			skin_pushes += 1
		for cap in capsules:
			var ca: Vector3 = cap[0]
			var cb: Vector3 = cap[1]
			var cr: float = float(cap[2]) + ri
			var ab := cb - ca
			var t := clampf((p - ca).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
			var cpt := ca + ab * t
			var dv := p - cpt
			var dl := dv.length()
			if dl < cr:
				p = cpt + (dv / dl if dl > 1e-6 else Vector3.UP) * cr
				capsule_pushes += 1
		if p.y < floor_y + ri:
			p.y = floor_y + ri
		_p[i] = p


# 未启用 COMPRESS_ATTRIBUTES。顶点区先存所有 float3，再存交错的 oct16 法线和切线。
# 属性区为 RGBA8、float2 UV、float4 CUSTOM0。路线只有 float3 和 RGBA8。
class TubeSurface:
	var am := ArrayMesh.new()
	var rings: int
	var vertices := PackedByteArray()
	var attributes := PackedByteArray()
	var vs: int
	var ns: int
	var stride: int
	var normal: int
	var tangent: int
	var uv: int
	var custom: int
	var color: int
	var last_color := Color(-1, -1, -1, -1)

	func _init(count: int, route: bool) -> void:
		rings = count
		var sides := ROUTE_SIDES if route else SIDES
		var width := sides if route else sides + 1
		var nv := rings * width
		var indices := PackedInt32Array()
		for i in rings - 1:
			for k in sides:
				var a := i * width + k
				var b := a + width
				var next := i * width + (k + 1) % width
				if route:
					indices.append_array([a, b, next, next, b, next + width])
				else:
					indices.append_array([a, b, b + 1, a, b + 1, a + 1])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_INDEX] = indices
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array()
		arrays[Mesh.ARRAY_VERTEX].resize(nv)
		arrays[Mesh.ARRAY_COLOR] = PackedColorArray()
		arrays[Mesh.ARRAY_COLOR].resize(nv)
		var flags := Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE
		if not route:
			flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array()
			arrays[Mesh.ARRAY_NORMAL].resize(nv)
			arrays[Mesh.ARRAY_NORMAL].fill(Vector3.UP)
			arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array()
			arrays[Mesh.ARRAY_TANGENT].resize(nv * 4)
			arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array()
			arrays[Mesh.ARRAY_TEX_UV].resize(nv)
			arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array()
			arrays[Mesh.ARRAY_CUSTOM0].resize(nv * 4)
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		if PerfMetrics.enabled:
			PerfMetrics.count_mesh("gut_rope", "new_meshes")
			PerfMetrics.count_mesh("gut_rope", "surface_adds")
		var fmt := am.surface_get_format(0)
		vs = RenderingServer.mesh_surface_get_format_vertex_stride(fmt, nv)
		ns = RenderingServer.mesh_surface_get_format_normal_tangent_stride(fmt, nv)
		stride = RenderingServer.mesh_surface_get_format_attribute_stride(fmt, nv)
		color = RenderingServer.mesh_surface_get_format_offset(fmt, nv, Mesh.ARRAY_COLOR)
		vertices.resize(nv * (vs + ns))
		attributes.resize(nv * stride)
		if not route:
			normal = RenderingServer.mesh_surface_get_format_offset(fmt, nv, Mesh.ARRAY_NORMAL)
			tangent = RenderingServer.mesh_surface_get_format_offset(fmt, nv, Mesh.ARRAY_TANGENT)
			uv = RenderingServer.mesh_surface_get_format_offset(fmt, nv, Mesh.ARRAY_TEX_UV)
			custom = RenderingServer.mesh_surface_get_format_offset(fmt, nv, Mesh.ARRAY_CUSTOM0)
			for i in nv:
				attributes.encode_u32(i * stride + color, 0xff00ffff)
				attributes.encode_float(i * stride + uv + 4, float(i % width) / sides)

	func position_at(index: int, point: Vector3) -> void:
		var offset := index * vs
		vertices.encode_float(offset, point.x)
		vertices.encode_float(offset + 4, point.y)
		vertices.encode_float(offset + 8, point.z)

	# 逐字复制最后一圈，含着色器位移输入。每个尾部三角形都有两个完全相同的顶点。
	func repeat_ring(data: PackedByteArray, start: int, size: int, active: int) -> void:
		var dst := start + active * size
		var end := start + rings * size
		while dst + 8 <= end:
			data.encode_u64(dst, data.decode_u64(dst - size))
			dst += 8
		if dst < end:
			data.encode_u32(dst, data.decode_u32(dst - size))

	func upload(active: int, bounds: AABB, tint: Color = Color.WHITE) -> void:
		var width := SIDES + 1 if ns else ROUTE_SIDES
		if active < rings:
			repeat_ring(vertices, 0, width * vs, active)
			if ns:
				repeat_ring(vertices, normal, width * ns, active)
				repeat_ring(attributes, 0, width * stride, active)
		am.surface_update_vertex_region(0, 0, vertices)
		if not ns and tint != last_color:
			last_color = tint
			var c := tint.clamp()
			var rgba := int(c.r * 255) | (int(c.g * 255) << 8) | (int(c.b * 255) << 16) | (int(c.a * 255) << 24)
			for i in rings * width:
				attributes.encode_u32(i * stride + color, rgba)
			am.surface_update_attribute_region(0, 0, attributes)
		elif ns:
			am.surface_update_attribute_region(0, 0, attributes)
		if am.custom_aabb != bounds:
			am.custom_aabb = bounds


func _acquire(route: bool) -> TubeSurface:
	var key := -max_pts if route else max_pts
	if not surface_pool.has(key):
		surface_pool[key] = []
	var available: Array = surface_pool[key]
	if not available.is_empty():
		var cached: TubeSurface = available.pop_back()
		if cached.am.get_surface_count():
			return cached
	return TubeSurface.new(max_pts, route)


func recycle_surfaces() -> void:
	if _tube:
		mesh = null
		surface_pool[_tube.rings].append(_tube)
		_tube = null
	if _route:
		_route_mi.mesh = null
		surface_pool[-_route.rings].append(_route)
		_route = null


# 两半轴对称变化，_rad 仍为平均半径，C3 与碰撞共用。
func _flatten(i: int, n: int) -> float:
	if open_chain or n < 2 * k_in + 1:
		return 0.0
	var edge := mini(i, n - 1 - i)
	return 0.15 * smoothstep(0.0, float(k_in), edge) * (1.0 - smoothstep(0.0, 4.0, edge - k_in))


func _build_mesh() -> void:
	_sections_dirty = true
	var n := _p.size()
	if n < 2:
		mesh = null
		if _route_mi:
			_route_mi.hide()
		return
	if _tube and (_tube.rings != max_pts or not _tube.am.get_surface_count()):
		recycle_surfaces()
	if not _tube:
		_tube = _acquire(false)
	if mesh != _tube.am:
		mesh = _tube.am
	_build_route_line()
	var bounds := AABB(_p[0], Vector3.ZERO)
	var prev_n := Vector3.ZERO
	var s := 0.0
	var circ := TAU * radius
	var total_s := _total_len()
	for i in n:
		if i > 0:
			s += _p[i].distance_to(_p[i - 1])
		var t := (_p[mini(i + 1, n - 1)] - _p[maxi(i - 1, 0)])
		if t.length_squared() < 1e-12:
			t = Vector3.UP
		t = t.normalized()
		var nref := prev_n if prev_n != Vector3.ZERO else (Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT)
		var nn := (nref - t * nref.dot(t))
		if nn.length_squared() < 1e-10:
			nn = t.cross(Vector3.RIGHT)
		nn = nn.normalized()
		prev_n = nn
		var bn := t.cross(nn)
		var u := float(i) / float(n - 1)
		var rad := radius * (0.75 + 0.25 * minf(1.0, sin(PI * u) * 4.0)) if open_chain else _base_rad(i, n)
		var flat := _flatten(i, n)
		var rad_v := rad * (1.0 + PERI_BULGE) if _mat_is_organ else rad
		var rad_c := rad * PERI_GAIN
		bounds = bounds.expand(_p[i])
		var along := _along_at(s, total_s)
		# 切线 w = +1，八面体编码的 y 映射到上半区。
		var oct_t := t.octahedron_encode()
		var packed_t := int(oct_t.x * 65535.0) | (int((oct_t.y * 0.5 + 0.5) * 65535.0) << 16)
		for k in SIDES + 1:
			var ang := TAU * float(k) / float(SIDES)
			var x := nn * cos(ang)
			var y := bn * sin(ang)
			var dir := x * (1.0 - flat) + y * (1.0 + flat)
			var vi := i * (SIDES + 1) + k
			_tube.position_at(vi, _p[i] + dir * rad_v)
			var normal := (x * (1.0 + flat) + y * (1.0 - flat)).normalized()
			var oct := normal.octahedron_encode()
			var offset := vi * _tube.ns
			_tube.vertices.encode_u32(offset + _tube.normal, int(oct.x * 65535.0) | (int(oct.y * 65535.0) << 16))
			_tube.vertices.encode_u32(offset + _tube.tangent, packed_t)
			offset = vi * _tube.stride
			_tube.attributes.encode_float(offset + _tube.uv, s / circ)
			offset += _tube.custom
			_tube.attributes.encode_float(offset, along)
			_tube.attributes.encode_float(offset + 4, dir.x * rad_c)
			_tube.attributes.encode_float(offset + 8, dir.y * rad_c)
			_tube.attributes.encode_float(offset + 12, dir.z * rad_c)
		if route_show:
			for k in ROUTE_SIDES:
				var ang := TAU * float(k) / ROUTE_SIDES
				_route.position_at(i * ROUTE_SIDES + k, _p[i] + (nn * cos(ang) + bn * sin(ang)) * ROUTE_R)
	_tube.upload(n, bounds.grow(radius * (1.0 + PERI_BULGE + PERI_GAIN) + 0.001))
	if route_show:
		_route.upload(n, bounds.grow(ROUTE_R + 0.001), route_color)


func hang_depth() -> float:
	var mid := (anchor_a + anchor_b) * 0.5
	var lo := 0.0
	for p in _p:
		lo = maxf(lo, mid.y - p.y)
	return lo


## 离皮肤外表面最小高度（只算出口以外的质点；负 = 穿进腹壁）。
func min_skin_clearance() -> float:
	_build_grid()
	var best := 1e9
	var r := outside_range()
	for i in range(r.x, r.y + 1):
		var sh := _skin_h(_p[i])
		var h: float = sh[0]
		if h > -0.04:
			best = minf(best, h - radius_at(i))
	return best


func min_capsule_clearance() -> float:
	var best := 1e9
	for i in _p.size():
		var p := _p[i]
		for cap in capsules:
			var ca: Vector3 = cap[0]
			var cb: Vector3 = cap[1]
			var ab := cb - ca
			var t := clampf((p - ca).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
			best = minf(best, p.distance_to(ca + ab * t) - float(cap[2]) - radius_at(i))
	return best


## 射线最近的质点（夹取已扯出的肠袢），返回 [index, dist]。
func ray_pick(origin: Vector3, dir: Vector3) -> Array:
	var d := dir.normalized()
	var best := 1e9
	var bi := -1
	var r := outside_range()
	for i in range(maxi(r.x, 1), mini(r.y, _p.size() - 2) + 1):
		var w := _p[i] - origin
		var t := w.dot(d)
		if t <= 0.0:
			continue
		var dist := (w - d * t).length()
		if dist < best:
			best = dist
			bi = i
	return [bi, best]


func _build_route_line() -> void:
	if not route_show or _p.size() < 2:
		if _route_mi != null and _route_mi.visible:
			_route_mi.visible = false
		return
	if _route_mi == null:
		_route_mi = MeshInstance3D.new()
		_route_mi.name = "RouteLine"
		_route_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_route_mi.extra_cull_margin = 1.0
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.no_depth_test = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.render_priority = 10
		_route_mi.material_override = m
		add_child(_route_mi)
	_route_mi.visible = true
	if not _route or not _route.am.get_surface_count():
		_route = _acquire(true)
		_route_mi.mesh = _route.am
