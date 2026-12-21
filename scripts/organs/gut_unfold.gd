extends RefCounted
## E2。偏移相对 E1 使用的膨腹 + 子宫推移后中心，脐相对 ab，米。
const Envelope := preload("res://scripts/organs/belly_envelope.gd")
const PASSES := 8
var builds := 0
var front_gap := 0.0
var overlap := 0.0
var max_violation := 0.0
var _revision := -1
var _base := PackedVector3Array()
var _offset := PackedVector3Array()
var _temp := PackedVector3Array()
var _radius := PackedFloat32Array()
var _mob := PackedFloat32Array()
var _front := PackedFloat32Array()
var _route


func offset_at(i: int) -> Vector3:
	return _offset[i] if i >= 0 and i < _offset.size() else Vector3.ZERO


func radius_at(i: int) -> float:
	return _radius[i] if i >= 0 and i < _radius.size() else 0.0


func offset_along(kind: String, along: float) -> Vector3:
	if _offset.is_empty():
		return Vector3.ZERO
	var lo := 0
	var hi := _offset.size() - 1
	# 路线按器官顺序连续，每种器官内 A 单调。
	var rank: int = _route.ROUTE_KINDS.find(kind)
	if rank < 0:
		return Vector3.ZERO
	while lo < hi:
		var mid := (lo + hi) >> 1
		var k: int = _route.ROUTE_KINDS.find(_route.K[mid])
		if k < rank or (k == rank and _route.A[mid] < along):
			lo = mid + 1
		else:
			hi = mid
	if _route.K[lo] != kind:
		return offset_at(lo - 1) if lo and _route.K[lo - 1] == kind else Vector3.ZERO
	if lo == 0 or _route.K[lo - 1] != kind:
		return _offset[lo]
	var a: float = _route.A[lo - 1]
	return _offset[lo - 1].lerp(_offset[lo], clampf((along - a) / maxf(_route.A[lo] - a, 1e-8), 0, 1))


func _mobility(seg: String) -> float:
	match seg:
		"jejunum", "ileum": return 1.0
		"transverse", "sigmoid": return 0.55
		"rectum", "anus": return 0.05
		_: return 0.16


func sync(rig, env: Envelope) -> void:
	if _revision == env.builds:
		return
	_revision = env.builds
	builds += 1
	var rebind: bool = _route != rig._gut_route
	_route = rig._gut_route
	var n := env._radii.size()
	if n != _offset.size():
		_offset.resize(n)
		_base.resize(n)
		_temp.resize(n)
		_radius.resize(n)
		_mob.resize(n)
		_front.resize(env.HEIGHTS.size())
	_offset.fill(Vector3.ZERO)
	_radius.fill(0)
	var b: float = rig.belly_ratio
	# 活动度跨段渐变，避免固定段突然截断邻接肠袢的牵系长度。
	for i in n:
		_mob[i] = _mobility(_route.SEG[i])
	for i in range(1, n):
		_mob[i] = clampf(_mob[i], _mob[i-1]-0.06, _mob[i-1]+0.06)
	for i in range(n-2, -1, -1):
		_mob[i] = lerpf(_mob[i], _mob[i+1], 0.87)

	for i in n:
		var l: Vector3 = _route.P[i] - rig._navel_rest
		if _route.K[i] == "stomach":
			_offset[i].x = 0.008 * b * sin(PI * _route.A[i])
		var r := env._radii[i]
		if r <= 0:
			continue
		var p: Vector3 = l + rig.belly_gut_offset_ab(l)
		p += rig.uterus_gut_push_ab(p)
		if p.y < env.FLOOR_Y or p.y > env.TOP:
			continue
		_base[i] = p
		_radius[i] = r
		var t := clampf((p.y - env.HEIGHTS[0]) / 0.05, 0, env.HEIGHTS.size() - 1)
		var h := floori(t)
		var gap := lerpf(env.sample(h, 0).w, env.sample(mini(env.HEIGHTS.size() - 1, h + 1), 0).w, t - h)
		var fill := clampf(r / rig._gc_radius(i) - 1.0, 0, 1)
		var depth := smoothstep(-0.13, -0.02, l.z)
		var phase: float = TAU * _route.S[i] / 0.32
		var forward := 0.038 + 0.48 * clampf(gap, 0, 0.15) + 0.02 * depth
		_offset[i] = Vector3(0.15 * l.x + 0.004 * cos(phase), 0.003 * sin(phase), forward + 0.005 * sin(phase)) * _mob[i] * b * (1.0 + 0.15 * fill)
	var pairs: PackedInt32Array = rig._gc_pairs
	if b > 0:
		for step in PASSES:
			_relax(env, pairs, b)
		# 腹腔下界外的直肠继续衰减到固定肛端，避免投影量一步归零。
		for i in range(n-1, 0, -1):
			if _route.SEG[i] != "rectum" and _route.SEG[i] != "anus":
				break
			if _radius[i] > 0:
				for j in range(i+1, n):
					if _route.P[j].y - rig._navel_rest.y >= env.FLOOR_Y:
						break
					_offset[j] = _offset[i] * (1.0 - smoothstep(_route.S[i], _route.S[n-1], _route.S[j]))
				break
		# 保护线投影在静息时不成立，前 5% 渐入，避免直肠瞬移。
		if b < 0.05:
			var fade := smoothstep(0.0, 0.05, b)
			for i in n:
				_offset[i] *= fade
	_measure(env, pairs)
	if n == 0:
		return
	for kind in strips:
		var strip: Strip = strips[kind]
		if rebind:
			strip.bind(_route, kind)
		if strip.bake(_offset, b <= 0.0001):
			uploads += 1
			_route.invalidate_pose()


func _relax(env: Envelope, pairs: PackedInt32Array, b: float) -> void:
	for i in _offset.size():
		if _radius[i] <= 0:
			continue
		var d := _offset[i]
		if i > 0 and i+1 < _offset.size():
			d = 0.4 * d + 0.3 * (_offset[i-1] + _offset[i+1])
		_temp[i] = d
	for q in range(0, pairs.size(), 2):
		var i := pairs[q]
		var j := pairs[q+1]
		if _radius[i] <= 0 or _radius[j] <= 0:
			continue
		var v := (_base[i] + _temp[i]) - (_base[j] + _temp[j])
		var dist := v.length()
		var pen := _radius[i] + _radius[j] + 0.003 - dist
		if pen > 0:
			var push := (v.normalized() if dist > 0 else Vector3.RIGHT) * pen / (_mob[i] + _mob[j])
			_temp[i] += push * _mob[i]
			_temp[j] -= push * _mob[j]
	for i in _offset.size():
		if _radius[i] > 0:
			var d := _temp[i].limit_length(b * (0.012 + 0.125 * _mob[i]))
			var p := _base[i] + d
			# 直肠原线在保护线之后。沿乙状结肠向 +x 绕过排斥区，避免投影到椭球两极。
			if _route.SEG[i] == "rectum" or _route.SEG[i] == "sigmoid":
				var l: Vector3 = _base[i]
				var w := smoothstep(0.042, 0.104, -l.z)
				p.x = maxf(p.x, lerpf(-0.01, env._uc.x + env._ue.x + 0.016, w))
				p.y = l.y + 0.013 * smoothstep(0.09, 0.14, -l.y)
			_offset[i] = env.project_center(p, _radius[i]) - _base[i]


func _measure(env: Envelope, pairs: PackedInt32Array) -> void:
	max_violation = 0
	overlap = 0
	front_gap = 0
	if _offset.is_empty():
		return
	_front.fill(0)
	for i in _offset.size():
		var r := _radius[i]
		if r <= 0:
			continue
		var p := _base[i] + _offset[i]
		max_violation = maxf(max_violation, -env.clearance(p, r))
		var h := clampi(roundi((p.y - env.HEIGHTS[0]) / 0.05), 0, env.HEIGHTS.size() - 1)
		var v := Vector2(p.x, p.z - env._center[h])
		if absf(atan2(v.x, v.y)) <= PI / env.AZ:
			_front[h] = maxf(_front[h], v.length() + r)
	for h in _front.size():
		front_gap += maxf(0, env.sample(h, 0).y - env.MARGIN - (_front[h] if _front[h] else env.DEFAULT_R)) / _front.size()
	for q in range(0, pairs.size(), 2):
		var i := pairs[q]
		var j := pairs[q+1]
		if _radius[i] > 0 and _radius[j] > 0:
			overlap += maxf(0, _radius[i] + _radius[j] - (_base[i]+_offset[i]).distance_to(_base[j]+_offset[j]))


# E3。每管一行，RGB = ab 米。只在切换路线时重建 texel → 节点映射。
class Strip:
	const WIDTH := 1024
	const EPS := 0.0002
	var image := Image.create(WIDTH, 1, false, Image.FORMAT_RGBAH)
	var texture := ImageTexture.create_from_image(image)
	var left := PackedInt32Array()
	var right := PackedInt32Array()
	var weight := PackedFloat32Array()
	var pending := PackedVector3Array()
	var nonzero := false

	func _init() -> void:
		left.resize(WIDTH)
		right.resize(WIDTH)
		weight.resize(WIDTH)
		pending.resize(WIDTH)

	func bind(route, kind: String) -> void:
		var i: int = route.K.find(kind)
		var j := i
		for x in WIDTH:
			var u := float(x) / (WIDTH - 1)
			# 重复 A 的整组都取首点，包括从右侧逼近的线段。
			while j >= 0 and route.A[j] < u:
				i = j
				while j + 1 < route.A.size() and route.K[j+1] == kind and route.A[j+1] == route.A[i]:
					j += 1
				if j + 1 >= route.A.size() or route.K[j+1] != kind:
					j = i
					break
				j += 1
			# 入口共享 A 跨两个纹素，右纹素也钉在首点，避免过滤混入下一截面。
			if j > i+1 and u - route.A[i] < 1.0 / (WIDTH-1):
				left[x] = i
				right[x] = i
				weight[x] = 0.0
				continue
			left[x] = i
			right[x] = j
			weight[x] = clampf((u - route.A[i]) / (route.A[j] - route.A[i]), 0, 1) if i != j else 0.0

	func bake(offset: PackedVector3Array, rest: bool) -> bool:
		if rest and not nonzero:
			return false
		var dirty := rest
		for x in WIDTH:
			var d := offset[left[x]].lerp(offset[right[x]], weight[x]) if not rest and left[x] >= 0 else Vector3.ZERO
			pending[x] = d
			if not dirty:
				var c := image.get_pixel(x, 0)
				dirty = d.distance_squared_to(Vector3(c.r, c.g, c.b)) >= EPS * EPS
		if not dirty:
			return false
		for x in WIDTH:
			var d := pending[x]
			image.set_pixel(x, 0, Color(d.x, d.y, d.z))
		texture.update(image)
		nonzero = not rest
		return true

	func sample(along: float) -> Vector3:
		var x := clampf(along, 0, 1) * (WIDTH - 1)
		var i := floori(x)
		var c := image.get_pixel(i, 0).lerp(image.get_pixel(mini(i+1, WIDTH-1), 0), x-i)
		return Vector3(c.r, c.g, c.b)


var strips := {"stomach": Strip.new(), "small_intestine": Strip.new(), "colon": Strip.new()}
var uploads := 0


func baked_offset(kind: String, along: float) -> Vector3:
	var strip: Strip = strips.get(kind)
	return strip.sample(along) if strip != null and strip.nonzero else Vector3.ZERO
