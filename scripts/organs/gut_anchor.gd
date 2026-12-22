extends RefCounted
## C1。along 是静止路线米数，mesh_along 是着色器 CUSTOM0.x。
## 固定截面在登记时二分定位。每次查询只蒙皮相邻点，无需触发整条路线缓存。
const Route := preload("res://scripts/organs/gut_route.gd")

const Rope := preload("res://scripts/surgery/gut_rope.gd")
var on_rope := false
var overlay: MeshInstance3D
var last_fx := Vector2(-1.0, -1.0)
var kind: String
var tube: String
var along: float
var theta: float
var axial_offset: float
var radial_scale: float
var mesh_along: float
var _i: int
var _t: float
var _radius: float
var _reference: Vector3
var _out := {"center": Vector3.ZERO, "tangent": Vector3.ZERO, "b1": Vector3.ZERO,
	"b2": Vector3.ZERO, "radius": 0.0, "velocity": Vector3.ZERO, "point": Vector3.ZERO,
	"pull": 0.0, "pulse": 0.0, "spasm": 0.0, "expansion": 0.0}

# 两种采样模式分别记历史，帧内重复查询不推进差分基准。
class History:
	var frame := -1
	var previous := Vector3.ZERO
	var current := Vector3.ZERO

	func velocity(center: Vector3, dt: float) -> Vector3:
		var now := Engine.get_process_frames()
		if frame != now:
			previous = current if frame == now - 1 and frame >= 0 else center
			frame = now
		current = center
		return (center - previous) / dt if dt > 0.0 else Vector3.ZERO

var _base := History.new()
var _wall := History.new()

# 窗口跨过锚点时，体内拉直会在边界内侧突然归零，绳的 along 方向也可能掉头。
# 只对交接期间的突变限速，同帧重采使用同一个上一帧截面。
var _prior_pose := Transform3D.IDENTITY
var _pose := Transform3D.IDENTITY
var _prior_radius := 0.0
var _pose_radius := 0.0
var _transition := false
var _prior_transition := false
var _prior_valid := false


func bind(rig, route: Route) -> void:
	along = clampf(along, 0.0, route.length())
	_i = route._index_at(along)
	var j := _i + 1
	_t = clampf((along - route.S[_i]) / maxf(route.S[j] - route.S[_i], 1e-9), 0.0, 1.0)
	tube = route.K[_i]
	mesh_along = lerpf(route.A[_i], route.A[j], _t) if tube == route.K[j] else route.A[_i]
	_radius = lerpf(route.R[_i], route.R[j], _t)
	_reference = rig._gut_perf_dir(route.P[j] - route.P[_i])
	_base.frame = -1
	_wall.frame = -1


func sample(rig, route: Route, dt: float, include_wall_deform: bool) -> Dictionary:
	var x := route.point_skin_transform(_i)
	var y := route.point_skin_transform(_i + 1)
	var a := x * route.P[_i]
	var b := y * route.P[_i + 1]
	var delta := Vector3.ZERO
	var direction := Vector3.ZERO
	_out.pull = 0.0
	_out.pulse = 0.0
	_out.spasm = 0.0
	_out.expansion = 0.0
	if include_wall_deform:
		var p: Dictionary = rig.gut_pull_state(mesh_along)
		if tube == "small_intestine" and not p.is_empty():
			var minus := mesh_along < float(p.lo) and float(p.lo) >= 0.0
			if minus or (mesh_along > float(p.hi) and float(p.hi) <= 1.0):
				var dist := absf(mesh_along - float(p.lo if minus else p.hi))
				var k := float(p.strength) * (1.0 - smoothstep(0.45, 1.0, dist / maxf(p.tail, 0.0001)))
				var d := ((p.d_m if minus else p.d_p) as Vector3).normalized()
				var origin: Vector3 = p.a_m if minus else p.a_p
				if k > 0.0 and not d.is_zero_approx():
					delta = (origin + d * dist * float(p.get("plen", 1.0)) - a.lerp(b, _t)) * k
					direction = -d if minus else d
					_out.pull = k
		_sample_radius(rig, route)
	# 对应 organ.gdshader 的 kpc。先拉直，再在混合后的采样位置求一次膨腹。
	var shift := delta * (float(_out.pull) if rig.gut_spread_center else 1.0)
	a += rig.belly_gut_offset_world(a + shift, route.K[_i], route.A[_i])
	b += rig.belly_gut_offset_world(b + shift, route.K[_i+1], route.A[_i+1])
	var center := a.lerp(b, _t) + delta
	var tangent := (b - a).normalized()
	if tangent.is_zero_approx():
		tangent = Vector3.FORWARD
	var ref := (x.basis * _reference).lerp(y.basis * _reference, _t)
	if _out.pull > 0.0:
		var rot := Quaternion.IDENTITY.slerp(Quaternion(tangent, direction), _out.pull)
		tangent = (rot * tangent).normalized()
		ref = rot * ref
	var b1 := ref.slide(tangent).normalized()
	if b1.is_zero_approx():
		b1 = rig._gut_perf_dir(tangent)
	var b2 := tangent.cross(b1).normalized()
	var radius := _radius * maxf(0.0, 1.0 + _out.expansion - _out.pulse - _out.spasm)
	if include_wall_deform:
		on_rope = false
		var best := -1.0
		var selected: Rope
		var inside := Basis(b1, b2, tangent)
		for item in route.hanging:
			if item.kind != tube or not is_instance_valid(item.rope):
				continue
			var rope := item.rope as Rope
			if rope == null or rope.is_queued_for_deletion():
				continue
			var weight := rope.section_weight(mesh_along, inside)
			if weight > best:
				best = weight
				selected = rope
		if selected != null:
			on_rope = true
			var section := selected.sample_section(mesh_along)
			center = center.lerp(section.center, best)
			radius = lerpf(radius, section.radius, best)
			var outside: Basis = section.basis
			var frame := Basis(inside.get_rotation_quaternion().slerp(outside.get_rotation_quaternion(), best))
			b1 = frame.x
			b2 = frame.y
			tangent = frame.z
		var now := Engine.get_process_frames()
		if _wall.frame != now:
			_prior_valid = _wall.frame >= 0 and _wall.frame == now - 1
			_prior_pose = _pose
			_prior_radius = _pose_radius
			_prior_transition = _transition
		_transition = on_rope or (_out.pull > 0.0 and not route.hanging.is_empty())
		_pose = Transform3D(Basis(b1, b2, tangent), center)
		_pose_radius = radius
		if (_transition or _prior_transition) and _prior_valid and dt > 0.0:
			var step := minf(dt, 1.0 / 30.0)
			var distance := _prior_pose.origin.distance_to(center)
			var angle := _prior_pose.basis.get_rotation_quaternion().angle_to(_pose.basis.get_rotation_quaternion())
			var f := minf(1.0, 1.8 * step / maxf(distance, 1e-6))
			var turn := minf(1.0, 48.0 * step / maxf(angle, 1e-6))
			if f < 1.0 or turn < 1.0:
				_transition = true
				_pose.origin = _prior_pose.origin.lerp(center, f)
				_pose.basis = _prior_pose.basis.slerp(_pose.basis, turn)
				_pose_radius = lerpf(_prior_radius, radius, f)
				center = _pose.origin
				b1 = _pose.basis.x
				b2 = _pose.basis.y
				tangent = _pose.basis.z
				radius = _pose_radius
	_out.center = center
	_out.tangent = tangent
	_out.b1 = b1
	_out.b2 = b2
	_out.radius = radius
	_out.velocity = (_wall if include_wall_deform else _base).velocity(center, dt)
	_out.point = center + (b1 * cos(theta) + b2 * sin(theta)) * radius * radial_scale + tangent * axial_offset
	return _out


# CPU Image 的第 0 行，匹配 filter_linear + repeat_disable 的纹素中心。
func _row(img: Image) -> Color:
	var last := img.get_width() - 1
	var x := clampf(mesh_along * img.get_width() - 0.5, 0.0, last)
	var i := floori(x)
	return img.get_pixel(i, 0).lerp(img.get_pixel(mini(i + 1, last), 0), x - i)


func _lobe(phase: float, width: float) -> float:
	return 1.0 - smoothstep(0.0, width, absf(phase - roundf(phase)))


func _sample_radius(rig, route: Route) -> void:
	var a := mesh_along
	var img: Image = rig._gut_press_img.get(tube)
	var gp := _row(img) if img != null else Color.BLACK
	if rig.peristalsis_on:
		var c: Vector3 = rig._peri_clock
		var n := maxf(0.2, rig.peri_waves)
		var amp: float = rig._anchor_peri_amp
		var seg := 0.45 * smoothstep(-1.0, 1.0, sin(a * 12.0 * PI - c.y)) + 0.25 * smoothstep(-1.0, 1.0, sin(a * 7.0 * PI + c.z))
		var shape := 0.62 * _lobe((a - c.x) * n, 0.34) + 0.28 * _lobe(a * 0.85 - c.x * 0.55, 0.42) + seg * 0.18 * float(rig.peri_seg)
		var pulse := shape * (0.22 + amp * 0.62) * (1.0 + 0.9 * gp.b) + gp.b * 0.3 * _lobe((a - c.x * 2.0) * rig.peri_waves * 1.3, 0.3)
		_out.pulse = minf(pulse * (1.0 - clampf(gp.g, 0.0, 0.95)), 0.9)
	var w: Vector4 = rig._spasm_win.get(tube, Vector4.ZERO)
	if w.z > 0.0:
		var sw := clampf(1.0 - absf(a - (w.x + w.y) * 0.5) / ((w.y - w.x) * 0.5 + 0.004), 0.0, 1.0)
		_out.spasm = w.z * sw * (0.2 + 0.16 * sin(w.w + a * 157.0))
	if gp.r <= 0.0:
		return
	var ks := gp.r
	var src: MeshInstance3D = route._src.get(tube)
	if src != null and src.material_override is ShaderMaterial:
		var sd = src.material_override.get_shader_parameter("scope_dil")
		if sd is Vector4 and sd.z > 0.0:
			ks = minf(1.2, ks * (1.0 + sd.w * smoothstep(sd.x - sd.z, sd.x, a) * (1.0 - smoothstep(sd.y, sd.y + sd.z, a))))
	if rig.gut_spread_clamp and rig._gc_img.has(tube):
		var ka: float = _row(rig._gc_img[tube]).r * rig.GUT_CLAMP_ENC
		var soft: float = rig.GUT_CLAMP_SOFT
		var h := clampf(0.5 + 0.5 * (ka - ks) / soft, 0.0, 1.0)
		ks = maxf(lerpf(ka, ks, h) - soft * h * (1.0 - h), 0.0)
	_out.expansion = ks
