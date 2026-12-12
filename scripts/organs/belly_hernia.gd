extends RefCounted
## t201u（0.4.96）腹壁破口高压肠挤出：每个 OrganRig（主角 / 分身）各持一个，状态完全独立。
## 前提：腹壁有手术切口 / 弹孔（破口），且消化道没有破损断裂（消化道已破 → 走 t200u 破腹喷水，两者互斥）。
## 判定：腹腔压力内容物 = OrganRig.belly_contents().total（消化道气液 + 腹腔游离量 + 内窥镜气球 + 子宫气球，与膨腹同口径）。
##   > 2500 ml 后每再增加 100 ml 判定一次随机；概率 = (ml − 2500) / 1500（2600 ml ≈ 7%，线性递增，≥ 4000 ml = 100%）。
##   base_ml = 上次判定的阶梯；压力下降时 base 跟着降（不低于 2500），之后每再升 100 ml 又判定一次。
##   新出现破口（破口数增加）且已 > 2500 ml 时按当前压力立即判定一次。
## 挤出本身（体外肠袢、逐渐扯出、段数增加、放回）由 SurgerySystem.hernia_extrude 复用手术钳扯肠体系完成。
const THRESH_ML := 2500.0
const FULL_ML := 4000.0
const STEP_ML := 100.0
const MAX_STEPS_PER_POLL := 12

var rng := RandomNumberGenerator.new()
## 已为挤出在手术腹网上冲过真孔的 t200u 弹孔 id（belly_leak.holes[i].id）；弹孔记录本身与破腹喷水共用。
var punched: Dictionary = {}
var base_ml := THRESH_ML
var armed := false
var breach_count := 0
var rolls := 0
var triggers := 0
var last_p := 0.0
var last_ml := 0.0
var roll_override := -1.0       # 测试：≥ 0 时代替随机数（< p 触发）


func _init() -> void:
	rng.randomize()


static func chance(ml: float) -> float:
	return clampf((ml - THRESH_ML) / (FULL_ML - THRESH_ML), 0.0, 1.0)


func reset() -> void:
	punched.clear()
	base_ml = THRESH_ML
	armed = false
	breach_count = 0
	rolls = 0
	triggers = 0
	last_p = 0.0
	last_ml = 0.0


func _roll(ml: float) -> int:
	rolls += 1
	last_p = chance(ml)
	var r := roll_override if roll_override >= 0.0 else rng.randf()
	if last_p >= 1.0 or r < last_p:
		triggers += 1
		return 1
	return 0


## 每次轮询：返回本次需要挤出的次数。eligible = 有破口且消化道完好；breaches = 当前破口数。
func poll(ml: float, eligible: bool, breaches: int = 1) -> int:
	last_ml = ml
	if not eligible:
		armed = false
		breach_count = 0
		base_ml = maxf(ml, THRESH_ML)
		return 0
	var n := 0
	if not armed or breaches > breach_count:
		var fresh := not armed
		armed = true
		breach_count = breaches
		if ml > THRESH_ML:
			n += _roll(ml)
		if fresh:
			base_ml = maxf(ml, THRESH_ML)
			return n
	breach_count = breaches
	if ml < base_ml:
		base_ml = maxf(ml, THRESH_ML)
	var k := 0
	while ml >= base_ml + STEP_ML - 1e-6 and k < MAX_STEPS_PER_POLL:
		base_ml += STEP_ML
		n += _roll(base_ml)
		k += 1
	if ml >= base_ml + STEP_ML:
		base_ml = ml
	return n
