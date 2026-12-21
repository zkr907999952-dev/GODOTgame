extends RefCounted
## t146u：内窥镜画面轻微鱼眼（桶形畸变）。
## HUD 探头小窗和全屏共用 canvas_material()（同一个 TextureRect，全局一份）；无线显示器屏幕用 new_screen_material()
## （同一个着色器函数 shaders/probe_fisheye.gdshaderinc、同一个强度）。只改显示层，unshaded，不加灯、不进脏器着色器。

## 强度：长边中点不动、中心放大 1 + STRENGTH·L² 倍（4:3 画面约 1.18 倍），角落一小块渐暗。0 = 关。
const STRENGTH := 0.10

const CANVAS_SHADER := preload("res://shaders/probe_fisheye_canvas.gdshader")
const SCREEN_SHADER := preload("res://shaders/probe_fisheye_screen.gdshader")

static var _canvas_mat: ShaderMaterial = null


# GB-92：所有屏幕共用一个探头。只在状态改变时写材质，弱引用不延长屏幕寿命。
const ADAPT_TIME := 0.21
const MAX_STEP := 0.08
static var _enabled := true
static var _proximity := 0.0
static var _gain_blur := Vector2.RIGHT
static var _screens: Array[WeakRef] = []


static func optics_enabled() -> bool:
	return _enabled


static func set_optics_enabled(on: bool) -> void:
	if on != _enabled:
		_enabled = on
		_proximity = 0.0
		_broadcast(true)


static func reset_optics() -> void:
	if _proximity != 0.0:
		_proximity = 0.0
		_broadcast(false)


static func update_optics(view_distance: float, delta: float, lateral_ratio := 0.0) -> void:
	if not _enabled or delta <= 0.0:
		return
	var target := 1.0 - smoothstep(0.006, 0.024, view_distance)
	target = maxf(target, smoothstep(0.5, 1.0, lateral_ratio))
	var change := (target - _proximity) * (1.0 - exp(-delta / ADAPT_TIME))
	var value := _proximity + clampf(change, -MAX_STEP, MAX_STEP)
	if absf(target - value) < 0.00001 and absf(target - _proximity) <= MAX_STEP:
		value = target
	if value != _proximity:
		_proximity = value
		_broadcast(false)


static func _apply(m: ShaderMaterial, include_flag: bool, previous := Vector2(-1, -1)) -> void:
	if include_flag:
		m.set_shader_parameter(&"optics_on", _enabled)
	if previous.x != _gain_blur.x:
		m.set_shader_parameter(&"exposure_gain", _gain_blur.x)
	if previous.y != _gain_blur.y:
		m.set_shader_parameter(&"near_blur", _gain_blur.y)


static func _broadcast(include_flag: bool) -> void:
	var previous := _gain_blur
	_gain_blur = Vector2(1.0 - 0.28 * _proximity, smoothstep(0.45, 1.0, _proximity))
	if not include_flag and previous == _gain_blur:
		return
	if _canvas_mat:
		_apply(_canvas_mat, include_flag, previous)
	for i in range(_screens.size() - 1, -1, -1):
		var m := _screens[i].get_ref() as ShaderMaterial
		if m == null:
			_screens.remove_at(i)
		else:
			_apply(m, include_flag, previous)


static func canvas_material() -> ShaderMaterial:
	if _canvas_mat == null:
		_canvas_mat = ShaderMaterial.new()
		_canvas_mat.shader = CANVAS_SHADER
		_canvas_mat.set_shader_parameter("strength", STRENGTH)
		_apply(_canvas_mat, true)
	return _canvas_mat


static func new_screen_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SCREEN_SHADER
	m.set_shader_parameter("strength", STRENGTH)
	m.set_shader_parameter("screen_on", false)
	_apply(m, true)
	_screens.append(weakref(m))
	return m


## 显示器屏幕：tex == null → 黑屏。
static func set_screen(m: ShaderMaterial, tex: Texture2D) -> void:
	m.set_shader_parameter("probe_tex", tex)
	m.set_shader_parameter("screen_on", tex != null)


## CPU 复刻（测试用，mask 保留关闭光学时的旧值）：与 probe_fisheye_uv 相同的映射，返回 Vector3(u, v, mask)。
static func map_uv(uv: Vector2, k: float, aspect: float) -> Vector3:
	var a := aspect if (aspect > 0.01 and aspect < 100.0) else 1.0
	var kk := clampf(k, 0.0, 1.0)
	var c := uv * 2.0 - Vector2.ONE
	c.x *= maxf(a, 1.0)
	c.y *= maxf(1.0 / a, 1.0)
	var r2 := minf(c.dot(c), 8.0)
	var L := maxf(a, 1.0 / a)
	var s := c * (1.0 + kk * r2) / (1.0 + kk * L * L)
	s.x /= maxf(a, 1.0)
	s.y /= maxf(1.0 / a, 1.0)
	var o := s * 0.5 + Vector2(0.5, 0.5)
	var bad := is_nan(o.x) or is_nan(o.y) or is_inf(o.x) or is_inf(o.y)
	if bad:
		o = Vector2(0.5, 0.5)
	var edge := maxf(maxf(maxf(-o.x, o.x - 1.0), maxf(-o.y, o.y - 1.0)), 0.0)
	var mask := 0.0 if bad else 1.0 - smoothstep(0.0, 0.02, edge)
	if not is_nan(r2):
		mask *= 1.0 - 0.35 * smoothstep(1.0, 1.45, sqrt(maxf(r2, 0.0)))
	return Vector3(clampf(o.x, 0.0, 1.0), clampf(o.y, 0.0, 1.0), mask)
