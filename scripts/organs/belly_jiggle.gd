extends RefCounted
## t195u（0.4.92）膨胀腹部惯性颤动：沿用乳摇（breast_physics.gd）的稳定物理管线。
##
## 旧实现对肚脐世界坐标做「逐帧二阶差分」得到加速度再当外力：物理 60Hz 插值 / 第一人称动作 / 帧时间抖动时，
## 位置序列是阶梯状的 → 速度、加速度在相邻帧间 0 ↔ 2V 来回跳，每帧都顶到限幅 → 腹部在两个位置间闪（= 第一人称「重影」），
## 并且没有任何转身 / 转视角的切向惯性。
## 现在：
##   - 锚点（肚脐前方 LEVER 处的腹壁质点静止点）先过一个 ~14 Hz 临界阻尼跟随器（as）滤掉 60Hz 物理阶梯 / 帧时间抖动，
##     质点「质量 + 弹簧阻尼」在世界空间积分，力 = −k·(p − as) − c·(v − as 速度)；加速度从不被差分，输出 = p − as（弹簧位移），
##     所以锚点位置阶梯既不进力也不进输出，永远有界、帧间连续。
##   - 固定 240Hz 子步、锚点帧内线性插值、子步数封顶（超过则清累计）、传送 / NaN 复位、速度钳位。
##   - 质点在锚点前方 LEVER 处 → 角色转身 / 抬头低头时锚点做圆周运动，自然产生切向惯性（第一、第三人称一致）。
##   - 观察模式转视角（相机环绕角速度）和乳摇一样偏移弹簧平衡点：转动时向一侧甩开，停下后回弹衰减。
##   - 坐载具时在载具局部系里积分（和乳摇 carrier 一致），载具加速度不输入。
## 输出 = 腹部坐标系（ab：x 右 / y 上 / z 前）下的位移，椭球软限幅 × 膨胀度 k（平腹 0），每个 OrganRig 一个实例（分身独立）。

const SUBSTEP := 1.0 / 240.0
const MAX_SUBSTEPS := 24
## 腹壁质点在肚脐前方的距离（m）。
const LEVER := 0.16
const FREQ := 2.2
const DAMPING := 0.65
const OUTPUT_SPEED := 0.12  # m/s，腹部局部坐标
## 位移输出增益 / 椭球限幅（ab：x 侧、y 上下、z 前后，m，乘 k）。
const GAIN := 0.55
const LIM := Vector3(0.013, 0.016, 0.014)
const MAX_REL_SPEED := 3.0
const TELEPORT := 0.6
## 锚点跟随器角频率（≈14 Hz，临界阻尼）：滤阶梯，对 2 Hz 级的弹簧动力学几乎无相位影响。
const FOLLOW_W := TAU * 14.0

## 观察模式转视角带动（比乳摇克制）。0 = 关。
var view_spin_gain: float = 0.8
var _yaw_vel := 0.0
var _pitch_vel := 0.0
var _yaw_f := 0.0
var _pitch_f := 0.0
var _view_off_ab := Vector3.ZERO

var p := Vector3.ZERO
var v := Vector3.ZERO
var _a_prev := Vector3.ZERO
var _as := Vector3.ZERO     # 滤波后的锚点位置
var _asv := Vector3.ZERO    # 滤波后的锚点速度
var _inited := false
var _acc := 0.0
var _pending_ab := Vector3.ZERO
var _carrier_prev: Transform3D = Transform3D.IDENTITY
var _carrier_has := false
## 最近一次输出（ab，m）与帧间峰值调试量。
var disp_ab := Vector3.ZERO
var last_steps := 0


func reset() -> void:
	_inited = false
	_acc = 0.0
	p = Vector3.ZERO
	v = Vector3.ZERO
	disp_ab = Vector3.ZERO
	_yaw_vel = 0.0
	_pitch_vel = 0.0
	_yaw_f = 0.0
	_pitch_f = 0.0
	_view_off_ab = Vector3.ZERO
	_pending_ab = Vector3.ZERO
	_carrier_has = false


## 观察相机环绕角速度（rad/s，同乳摇限幅）。
func push_view_spin(yaw_vel: float, pitch_vel: float) -> void:
	_yaw_vel = clampf(yaw_vel, -12.0, 12.0) if is_finite(yaw_vel) else 0.0
	_pitch_vel = clampf(pitch_vel, -8.0, 8.0) if is_finite(pitch_vel) else 0.0


## 给质点一个速度冲量（ab，m/s）。未初始化时延后到首帧。
func impulse(v_ab: Vector3) -> void:
	if not _inited:
		_pending_ab += v_ab
	else:
		_pending_ab += v_ab   # 在下一次 step 里转世界系加入


func _update_view_offset(dt: float, k: float) -> void:
	var follow := 1.0 - exp(-7.0 * dt)
	_yaw_f += (_yaw_vel - _yaw_f) * follow
	_pitch_f += (_pitch_vel - _pitch_f) * follow
	# 大肚子加大环绕的切向驱动，补偿输出增益和低通；静止、移动惯性及最终限幅不变。
	var j := view_spin_gain * (1.0 + smoothstep(0.3, 1.0, k))
	var tx := -(_yaw_f * 0.007 + _yaw_vel * 0.0015) * j
	var ty := -(_pitch_f * 0.004 + _pitch_vel * 0.001) * j - absf(tx) * 0.2
	var tz := absf(_yaw_f) * 0.002 * j
	# 软限幅（tanh），不会硬顶
	_view_off_ab = Vector3(0.024 * tanh(tx / 0.024), 0.020 * tanh(ty / 0.020), 0.008 * tanh(tz / 0.008))


func debug_view_offset() -> Vector3:
	return _view_off_ab


func _reset_to(a: Vector3) -> void:
	p = a
	v = Vector3.ZERO
	_a_prev = a
	_as = a
	_asv = Vector3.ZERO


## frame：腹部坐标系世界变换（原点肚脐）；k：当前膨胀度 0..1；返回 ab 位移（m）。
func step(frame: Transform3D, k: float, delta: float, carrier: Variant = null) -> Vector3:
	var o := frame.origin
	if not is_finite(k) or k <= 1e-4:
		reset()
		return Vector3.ZERO
	if not is_finite(delta) or delta <= 0.0 or not frame.is_finite() or absf(frame.basis.determinant()) < 1e-8:
		return disp_ab
	var b := frame.basis.orthonormalized()
	var anchor := o + b.z * LEVER
	if not _inited:
		_reset_to(anchor)
		_inited = true
		_acc = 0.0
	var dt := clampf(delta, 0.0, 0.1)
	# 载具里：状态随载具刚体搬运（载具加速度不输入），和乳摇一致
	if carrier is Transform3D:
		var cx: Transform3D = carrier
		cx.basis = cx.basis.orthonormalized()
		if not _carrier_has:
			_carrier_has = true
			_carrier_prev = cx
		var d := cx * _carrier_prev.affine_inverse()
		_carrier_prev = cx
		p = d * p
		_a_prev = d * _a_prev
		_as = d * _as
		_asv = d.basis * _asv
		v = d.basis * v
	else:
		_carrier_has = false
	if _pending_ab.length_squared() > 0.0:
		v += b * _pending_ab
		_pending_ab = Vector3.ZERO
	# 传送 / 换场景 / 异常数值 → 复位，不产生冲击
	if _a_prev.distance_to(anchor) > TELEPORT or not is_finite(p.x + p.y + p.z + v.x + v.y + v.z):
		_reset_to(anchor)
	_update_view_offset(dt, k)
	_acc += dt
	var steps := int(floor(_acc / SUBSTEP))
	if steps > MAX_SUBSTEPS:
		steps = MAX_SUBSTEPS
		_acc = 0.0
	else:
		_acc -= float(steps) * SUBSTEP
	last_steps = steps
	var a0 := _a_prev
	_a_prev = anchor
	if steps > 0:
		var w := TAU * FREQ
		var kk := w * w
		var cc := 2.0 * DAMPING * w
		var eq := b * _view_off_ab
		var wf := FOLLOW_W
		for i in steps:
			var a := a0.lerp(anchor, float(i + 1) / float(steps))
			_asv += (wf * wf * (a - _as) - 2.0 * wf * _asv) * SUBSTEP
			_as += _asv * SUBSTEP
			var rv := v - _asv
			var rl := rv.length()
			if rl > MAX_REL_SPEED:
				rv *= MAX_REL_SPEED / rl
				v = _asv + rv
			var f := -kk * (p - (_as + eq)) - cc * rv
			v += f * SUBSTEP
			p += v * SUBSTEP
	# 输出：ab 位移 → 椭球软限幅 × k
	var d_ab := b.inverse() * (p - _as) * GAIN
	var lim := LIM * clampf(k, 0.0, 1.0)
	var n := Vector3(d_ab.x / lim.x, d_ab.y / lim.y, d_ab.z / lim.z)
	var nl := n.length()
	if nl > 0.75:
		d_ab *= (0.75 + 0.25 * tanh((nl - 0.75) / 0.25)) / nl
	if d_ab.length() < 2e-5 and (v - _asv).length() < 1e-4:
		d_ab = Vector3.ZERO
	# 世界系质点在急转时会瞬间投影到身体另一侧。先在 ab 系平滑，再限制每秒行程。
	# 上帧输出也投到当前椭球内，收腹时两端的凸组合仍满足幅值约束。
	var start := disp_ab / maxf(1.0, (disp_ab / lim).length())
	var target := start.lerp(d_ab, 1.0 - exp(-24.0 * dt))
	disp_ab = start.move_toward(target, OUTPUT_SPEED * dt)
	return disp_ab
