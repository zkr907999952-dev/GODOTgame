extends RefCounted
## E1，脐相对 ab，单位 m。方位 0 朝前，正角朝 +x。只返回值类型。
const HEIGHTS := [-0.10, -0.05, 0.0, 0.05, 0.10]
const AZ := 16
const WALL := 0.012 # surgery_wall 的体表内侧深度
const MARGIN := 0.004
const TOP := 0.16 # 腹壁上缘遮罩开始衰减
const FLOOR_Y := -0.14
const DEFAULT_R := 0.012 # 空扇区参考小肠
const SIZE := 5 * AZ

var builds := 0
var pressure_dirty := true
var cavity_ml := Vector2.ZERO # x 气、y 液
var lumen_ml := Vector2.ZERO
var min_gap := INF
var route_count := 0
var _skin := PackedFloat32Array()
var _inner := PackedFloat32Array()
var _local := PackedFloat32Array()
var _reach := PackedFloat32Array()
var _center := PackedFloat32Array()
var _back := PackedFloat32Array()
var _radii := PackedFloat32Array()
var _route_id := 0
var _shape := Vector4.ZERO
var _jig := Vector3.ZERO
var _uc := Vector3.ZERO
var _ue := Vector3.ZERO
var _clamp_on := true


func _init() -> void:
	_skin.resize(SIZE)
	_inner.resize(SIZE)
	_local.resize(SIZE)
	_reach.resize(SIZE)
	_center.resize(HEIGHTS.size())
	_back.resize(HEIGHTS.size())


func sync(rig) -> void:
	var u: Dictionary = rig._uinf
	var active := float(u.get("gut", 0.0)) > 0.0001
	var uc: Vector3 = u.c1 if active else rig._uterus_aabb.get_center()
	var ue: Vector3 = u.E if active else rig._uterus_aabb.size * 0.5
	var shape := Vector4(rig.belly_ratio, rig.belly_bias_dy, rig._belly_gut_share(), u.get("gut", 0.0))
	var route = rig._gut_route
	var rid: int = route.get_instance_id() if route != null and route.ok else 0
	var changed := rid != _route_id or _clamp_on != bool(rig.gut_spread_clamp)
	if changed or pressure_dirty:
		pressure_dirty = false
		_route_id = rid
		_clamp_on = rig.gut_spread_clamp
		var n: int = route.P.size() if rid else 0
		if _radii.size() != n:
			_radii.resize(n)
		for i in n:
			var k := 0.0
			var kind: String = route.K[i]
			if kind == "small_intestine" or kind == "colon":
				if _clamp_on and i < rig._gc_demand.size():
					k = minf(rig._gc_demand[i], rig._gc_allow[i])
				elif not _clamp_on and rig._gut_press_img.has(kind):
					var img: Image = rig._gut_press_img[kind]
					k = img.get_pixel(roundi(clampf(route.A[i], 0, 1) * (img.get_width() - 1)), 0).r
				k = rig._gc_radius(i) * (1.0 + k)
				if rig._gc_excluded(kind, route.A[i]):
					k = 0.0
			if not is_equal_approx(_radii[i], k):
				_radii[i] = k
				changed = true
	if not changed and builds and shape == _shape and _jig == rig.belly_jig and uc == _uc and ue == _ue:
		return
	if builds == 0 or shape.x != _shape.x or shape.y != _shape.y or _jig != rig.belly_jig:
		for h in HEIGHTS.size():
			_section(rig, h)
	builds += 1
	_shape = shape
	_jig = rig.belly_jig
	_uc = uc
	_ue = ue
	_local.fill(DEFAULT_R)
	_reach.fill(-1.0)
	min_gap = INF
	route_count = 0
	for i in _radii.size():
		var r := _radii[i]
		if r <= 0.0:
			continue
		var p: Vector3 = route.P[i] - rig._navel_rest
		p += rig.belly_gut_offset_ab(p)
		p += rig.uterus_gut_push_ab(p)
		if p.y < FLOOR_Y or p.y > TOP:
			continue
		route_count += 1
		min_gap = minf(min_gap, clearance(p, r))
		var h := clampi(roundi((p.y - HEIGHTS[0]) / 0.05), 0, HEIGHTS.size() - 1)
		var v := Vector2(p.x, p.z - _center[h])
		var j := h * AZ + posmod(roundi(atan2(v.x, v.y) * AZ / TAU), AZ)
		if v.length() + r > _reach[j]:
			_reach[j] = v.length() + r
			_local[j] = r


func _dir(a: int) -> Vector3:
	var angle := TAU * a / AZ
	return Vector3(sin(angle), 0, cos(angle))


# 从轮廓椭圆取点，逆向修正下垂与颤动造成的层高差。
func _surface(rig, y: float, angle: float) -> Vector3:
	var sy := y
	var q := Vector3.ZERO
	for step in 4:
		var pr: Vector3 = rig._profile_at(sy)
		var p := Vector3(pr.x * sin(angle), sy, (pr.y + pr.z + (pr.y - pr.z) * cos(angle)) * 0.5)
		q = p + rig.belly_skin_offset_ab(p, pr.x)
		if absf(q.y - y) < 0.0001:
			break
		sy += y - q.y
	return q


func _section(rig, h: int) -> void:
	var y: float = HEIGHTS[h]
	var pr: Vector3 = rig._profile_at(y)
	_center[h] = (pr.y + pr.z) * 0.5
	_back[h] = pr.z + 0.035 # 同 belly_gut_offset_ab 的脊柱保护线
	var origin := Vector3(0, y, _center[h])
	for a in AZ:
		var d := _dir(a)
		# 形变后角度也会变。二分求固定射线与体表的交点。
		var lo := TAU * a / AZ - PI * 0.5
		var hi := lo + PI
		var v := Vector3.ZERO
		for step in 14:
			var angle := (lo + hi) * 0.5
			v = _surface(rig, y, angle) - origin
			var cross := v.x * d.z - v.z * d.x
			if absf(cross) < 0.00001:
				break
			if cross < 0:
				lo = angle
			else:
				hi = angle
		var j := h * AZ + a
		_skin[j] = v.dot(d)
		_inner[j] = _skin[j] - WALL
		if d.z < -0.0001:
			_inner[j] = minf(_inner[j], (_center[h] - _back[h]) / -d.z)


func uterus_excluded(p: Vector3, r := 0.0) -> bool:
	return _ue.length_squared() > 0 and ((p - _uc) / (_ue + Vector3.ONE * (r + MARGIN))).length_squared() <= 1.0


# x 体表、y 内壁、z 安全中心半径、w 扇区最外肠袢的径向余隙（空区按参考管在中心计）。
func sample(h: int, a: int) -> Vector4:
	var j := h * AZ + a
	var inner := _inner[j]
	var safe := inner - _local[j] - MARGIN
	return Vector4(_skin[j], inner, safe, inner - _reach[j] - MARGIN if _reach[j] >= 0 else safe)


func occupied(h: int, a: int) -> bool:
	return _reach[h * AZ + a] >= 0.0


func local_radius(h: int, a: int) -> float:
	return _local[h * AZ + a]


# w=0 表示被子宫或上下界阻挡，不可作为铺排目标。
func target(h: int, a: int) -> Vector4:
	var p := Vector3(0, HEIGHTS[h], _center[h]) + _dir(a) * sample(h, a).z
	var r := local_radius(h, a)
	var valid := not uterus_excluded(p, r) and p.y + r + MARGIN <= TOP and p.y - r - MARGIN >= FLOOR_Y
	return Vector4(p.x, p.y, p.z, 1 if valid else 0)


func _slice_radius(h: int, a: float) -> float:
	var j := floori(a)
	return lerpf(_inner[h * AZ + posmod(j, AZ)], _inner[h * AZ + posmod(j + 1, AZ)], a - j)


# 有符号余隙，负数表示越界。椭球用最短半轴折算保守距离。
func clearance(p: Vector3, r := DEFAULT_R) -> float:
	var t := clampf((p.y - HEIGHTS[0]) / 0.05, 0, HEIGHTS.size() - 1)
	var h := floori(t)
	var next := mini(h + 1, HEIGHTS.size() - 1)
	var v := Vector2(p.x, p.z - lerpf(_center[h], _center[next], t - h))
	var a := atan2(v.x, v.y) * AZ / TAU
	var inner := lerpf(_slice_radius(h, a), _slice_radius(next, a), t - h)
	var gap := minf(inner - v.length(), minf(TOP - p.y, p.y - FLOOR_Y)) - r - MARGIN
	if _ue.length_squared() > 0:
		var e := _ue + Vector3.ONE * (r + MARGIN)
		gap = minf(gap, (((p - _uc) / e).length() - 1.0) * e[e.min_axis_index()])
	return gap


# 与 clearance 共用插值截面。先推出子宫，再沿截面半径收回，交界处由外层迭代复核。
func project_center(p: Vector3, r: float) -> Vector3:
	var pad := r + MARGIN + 0.00002
	if uterus_excluded(p, r):
		var e := _ue + Vector3.ONE * pad
		var q := (p - _uc) / e
		p = _uc + e * (q.normalized() if q.length_squared() > 0 else Vector3.BACK)
	p.y = clampf(p.y, FLOOR_Y + pad, TOP - pad)
	var t := clampf((p.y - HEIGHTS[0]) / 0.05, 0, HEIGHTS.size() - 1)
	var h := floori(t)
	var next := mini(h + 1, HEIGHTS.size() - 1)
	var z := lerpf(_center[h], _center[next], t - h)
	p.z = maxf(p.z, lerpf(_back[h], _back[next], t - h) + pad)
	var v := Vector2(p.x, p.z - z)
	var a := atan2(v.x, v.y) * AZ / TAU
	var inner := lerpf(_slice_radius(h, a), _slice_radius(next, a), t - h)
	v = v.limit_length(maxf(0, inner - pad))
	return Vector3(v.x, p.y, z + v.y)
