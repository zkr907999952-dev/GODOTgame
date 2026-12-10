extends RefCounted
## t146u：内窥镜画面轻微鱼眼（桶形畸变）。
## HUD 探头小窗和全屏共用 canvas_material()（同一个 TextureRect，全局一份）；无线显示器屏幕用 new_screen_material()
## （同一个着色器函数 shaders/probe_fisheye.gdshaderinc、同一个强度）。只改采样坐标，unshaded，不加灯、不进脏器着色器。

## 强度：长边中点不动、中心放大 1 + STRENGTH·L² 倍（4:3 画面约 1.18 倍），角落一小块渐暗。0 = 关。
const STRENGTH := 0.10

const CANVAS_SHADER := preload("res://shaders/probe_fisheye_canvas.gdshader")
const SCREEN_SHADER := preload("res://shaders/probe_fisheye_screen.gdshader")

static var _canvas_mat: ShaderMaterial = null


static func canvas_material() -> ShaderMaterial:
	if _canvas_mat == null:
		_canvas_mat = ShaderMaterial.new()
		_canvas_mat.shader = CANVAS_SHADER
		_canvas_mat.set_shader_parameter("strength", STRENGTH)
	return _canvas_mat


static func new_screen_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SCREEN_SHADER
	m.set_shader_parameter("strength", STRENGTH)
	m.set_shader_parameter("screen_on", false)
	return m


## 显示器屏幕：tex == null → 黑屏。
static func set_screen(m: ShaderMaterial, tex: Texture2D) -> void:
	m.set_shader_parameter("probe_tex", tex)
	m.set_shader_parameter("screen_on", tex != null)


## CPU 复刻（测试用）：与 probe_fisheye_uv 相同的映射，返回 Vector3(u, v, mask)。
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
