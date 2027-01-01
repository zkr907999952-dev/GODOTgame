extends RefCounted
## 0.4.80 消化道互动物理：在 GutSegments 之上按固定步长推进压力 / 内容物 / 生命值。
## 每个肠段：hp、pressure、gas_ml、fluid_ml、peri_speed、peri_amp、ruptured、perforated。
## 容量：小肠每段 100 ml、大肠每段 400 ml、胃整体 1500 ml（各胃段共享）、食管/口腔/咽每段 50 ml。
## 气体与液体共享上限；压力随占容比升高；扩散守恒（气体远快于液体）；关口正/逆向门槛 60%/80%。
## 持续高壁应力积累疲劳；hp<20 穿孔泄压；hp=0 断裂。本类只管数据步进，形变/HUD 由调用方刷。
class_name GutPhysics

const STEP := 1.0 / 20.0
const CAP_SI := 100.0
const CAP_COLON := 400.0
const CAP_STOMACH_POOL := 1500.0
const CAP_ESO := 50.0
const INJECT_LIMIT := 1.15
const GAS_WEIGHT := 0.85
const RELAX_GAIN := 0.15
const RELAX_TAU := 6.0
const RATE_TAU := 0.15
const RATE_LIMIT := 2.0
const WALL_A := 24.0
const WALL_B := 608.0
const WALL_KNEE := 0.5
const WALL_ETA := 2.0
const P_MAX := 100.0
const HP_MAX := 100.0
const RUPTURE_HP := 20.0
const GAS_CONDUCTANCE := 1.2
const FLUID_CONDUCTANCE := 0.12
const VENT_OPEN := 72.0
const VENT_CLOSE := 40.0
const VENT_GAS_RATE := 55.0
const VENT_FLUID_RATE := 42.0
const SAFE_PRESSURE := 45.0
const FATIGUE_PERF := 1.0
const FATIGUE_BREAK := 1.35
const EXTREME_PRESSURE := 400.0
const LEAK_RATE := 80.0         # 穿孔/断裂泄压：内容物流失 ml/s
const BULLET_HP := 35.0         # 子弹命中一段的生命值打击
const SUCTION_RATE := 60.0      # t183u 内窥镜「抽出」：固定吸取速度 ml/s（充气模式先抽气、灌肠模式先抽液，本段该介质抽空后再抽另一种）
const BALLOON_BLOCK := 0.50     # 0.4.85 气球自身压力 ≥ 50% 最大压力 → 堵住该段（气体 / 液体不进不出）
const BALLOON_MAX_OVER := 1.30  # 气球体积上限 = 段容量 × 1.3
const BALLOON_INIT := 0.08      # 放置时初始体积占段容量比例
## t206u 内窥镜电击 / 钻孔（公式见 HANDOFF §12.35）
const SHOCK_V_MIN := 10.0       # 电压滑条下限（V）
const SHOCK_V_MAX := 300.0      # 上限
const SHOCK_V_DEFAULT := 60.0
const SPASM_TAU := 0.9          # 痉挛强度指数衰减时间常数（秒）
const SHOCK_BOOST_TAU := 6.0    # 电击后蠕动增强衰减时间常数（秒）
const DRILL_TIME := 3.0         # 持续钻 3 秒钻透
const DRILL_DPS := 22.0         # 钻孔中每秒伤害（钻透前 hp 不低于穿孔阈值）
const SHOCK_HP_FLOOR := 1.0     # t208u 电击不会弄断肠子：电击后 hp 最低 1（> 0，断裂前）；hp < 20 仍照常穿孔
const PERF_LEAK_BASE := 0.30    # t208u 穿孔段内充气 / 灌肠：直接漏进腹腔的比例下限
const PERF_LEAK_K := 0.50       # t208u 再按该段压力 / 100 增加（压力越高、孔越容易漏）
const GATE_FWD := 0.60          # 口腔→肛门
const GATE_REV := 0.80          # 肛门→口腔
## 关口：落在「右侧段」route_seg 上（越过该段起点才算过关）。与 endoscope_path GATE_DEFS 对齐并补贲门/肛门。
const GATE_ROUTE := {
	"cardia": true,
	"pylorus": true,
	"ileocecal": true,
	"anus": true,
}

var segments = null              # GutSegments
# 只在 bind 时分配，独立于 GutSegments 的序列化记录。
var _stomach_ids: Array = []
var _relax := PackedFloat64Array()
var _strain := PackedFloat64Array()
var _strain_rate := PackedFloat64Array()
var _d_gas := PackedFloat64Array()
var _d_fluid := PackedFloat64Array()
var _relax_alpha := 1.0 - exp(-STEP / RELAX_TAU)
var _rate_alpha := 1.0 - exp(-STEP / RATE_TAU)
var _acc := 0.0
var balloons := {}                # 0.4.85 seg_id -> {"ml": 体积, "s": 路线弧长}
var _fatigue := PackedFloat64Array()
var _warning := PackedByteArray()
var _vent := PackedByteArray()
var _pressure := PackedFloat64Array()
var _expansion := PackedFloat64Array()
var vented_gas_ml := 0.0
var vented_fluid_ml := 0.0
var last_step_usec := 0
var ok := false
var cavity_fluid_ml := 0.0        # t192u 腹腔游离积液：穿孔 / 破裂泄压漏进腹腔的液体（仍在体内，计入体内总量 / 膨腹）
var cavity_gas_ml := 0.0          # t192u 腹腔游离积气：同上，气体
var gut_breached_ever := false    # t200u 本分身消化道出现过穿孔 / 断裂（破腹喷水前提 A，reset 才清）
var reset_serial := 0             # t200u reset() 计数：OrganRig 据此同步清空腹壁泄漏孔
var drained_external_ml := 0.0    # t200u 经腹壁弹孔 / 手术破口喷出体外的累计量（ml）
var shock_count := 0              # t206u 电击次数（测试 / 调试）
var last_shock := {}              # t206u 最近一次电击：{"s": 路线弧长, "range": 米, "v": 电压, "ids": 受影响段}


func bind(gs) -> bool:
	segments = gs
	ok = gs != null and bool(gs.ok)
	balloons.clear()
	_acc = 0.0
	if ok:
		_stomach_ids = segments.ids("stomach")
		for buffer in [_relax, _strain, _strain_rate, _d_gas, _d_fluid,
				_fatigue, _warning, _vent, _pressure, _expansion]:
			buffer.resize(segments.count())
		_ensure_fields()
		_recompute_all_pressure()
	return ok


func _ensure_fields() -> void:
	_fatigue.fill(0.0)
	_warning.fill(0)
	_vent.fill(0)
	vented_gas_ml = 0.0
	vented_fluid_ml = 0.0
	_relax.fill(0.0)
	_strain.fill(0.0)
	_strain_rate.fill(0.0)
	for r in segments.segs:
		if not r.has("gas_ml"):
			r["gas_ml"] = 0.0
		if not r.has("fluid_ml"):
			r["fluid_ml"] = 0.0
		if not r.has("peri_speed"):
			r["peri_speed"] = 1.0
		if not r.has("peri_amp"):
			r["peri_amp"] = 1.0
		if not r.has("spasm"):
			r["spasm"] = 0.0
		if not r.has("shock_boost"):
			r["shock_boost"] = 0.0
		_sync_content_label(int(r["id"]))


func capacity_of(id: int) -> float:
	var r: Dictionary = segments.record(id)
	if r.is_empty():
		return CAP_SI
	match str(r["kind"]):
		"colon":
			return CAP_COLON
		"stomach":
			# 胃整体共享：单段「名义」容量 = 池 / 胃段数（注入/显示用段容量，扩散用池约束）
			var n := maxi(_stomach_ids.size(), 1)
			return CAP_STOMACH_POOL / float(n)
		"esophagus":
			return CAP_ESO
		_:
			return CAP_SI


func stomach_pool_fill() -> float:
	var t := 0.0
	for id in _stomach_ids:
		t += fill_ml(id)
	return t


func fill_ml(id: int) -> float:
	var r: Dictionary = segments.record(id)
	if r.is_empty():
		return 0.0
	return float(r.get("gas_ml", 0.0)) + float(r.get("fluid_ml", 0.0)) + balloon_ml(id)


func fill_ratio(id: int) -> float:
	var cap := capacity_of(id)
	if cap <= 1e-6:
		return 0.0
	if str(segments.get_value(id, "kind")) == "stomach":
		return clampf(stomach_pool_fill() / CAP_STOMACH_POOL, 0.0, 2.0)
	return clampf(fill_ml(id) / cap, 0.0, 2.0)


func pressure_from_fill(ratio: float) -> float:
	# 占容 0→1 映射到 0→100；超限继续升高但钳到 P_MAX
	return clampf(ratio * P_MAX, 0.0, P_MAX)


func _effective_fill(id: int) -> float:
	var r: Dictionary = segments.segs[id]
	return GAS_WEIGHT * float(r["gas_ml"]) + float(r["fluid_ml"]) + balloon_ml(id)


func _pool_expansion() -> float:
	var total := 0.0
	for id in _stomach_ids:
		total += _effective_fill(id)
	return total / CAP_STOMACH_POOL


func _slope(id: int, strain: float) -> float:
	return clampf((strain - _strain[id]) / STEP, -RATE_LIMIT, RATE_LIMIT)


func _pressure_factor(r: Dictionary) -> float:
	if r["ruptured"]:
		return 0.0
	return 0.35 if r["perforated"] else 1.0


## 真实过载不截顶。子步间的注入/抽吸只预览速率，不重复推进时间。
func raw_pressure(id: int) -> float:
	if not ok or id < 0 or id >= segments.count():
		return 0.0
	var r: Dictionary = segments.segs[id]
	var x := _pool_expansion() if r["kind"] == "stomach" else _effective_fill(id) / capacity_of(id)
	return _wall_pressure(id, x)


func _wall_pressure(id: int, x: float) -> float:
	return _pressure_at_strain(id, x / (1.0 + RELAX_GAIN * _relax[id]))


func _pressure_at_strain(id: int, strain: float) -> float:
	var r: Dictionary = segments.segs[id]
	var rate := clampf(_strain_rate[id] + _rate_alpha * _slope(id, strain), -RATE_LIMIT, RATE_LIMIT)
	var stiff := maxf(strain - WALL_KNEE, 0.0)
	var p := WALL_A * strain + WALL_B * stiff * stiff * stiff + WALL_ETA * rate
	return maxf(p, 0.0) * _pressure_factor(r) if strain > 0.0 else 0.0


func transmural_pressure(id: int) -> float:
	return raw_pressure(id)


func _set_display(id: int, ratio: float) -> void:
	segments.set_value(id, "pressure", pressure_from_fill(ratio) * _pressure_factor(segments.segs[id]))


func _recompute_pressure(id: int) -> void:
	var ratio := fill_ratio(id)
	if segments.segs[id]["kind"] == "stomach":
		for sid in _stomach_ids:
			_set_display(sid, ratio)
	else:
		_set_display(id, ratio)


func _recompute_all_pressure(advance: bool = false) -> void:
	# 所有扩散增量写完后统一采样，胃池只汇总一次。
	var pool_ratio := stomach_pool_fill() / CAP_STOMACH_POOL
	var pool_x := _pool_expansion()
	for r in segments.segs:
		var id := int(r["id"])
		var stomach: bool = r["kind"] == "stomach"
		var cap := CAP_STOMACH_POOL if stomach else capacity_of(id)
		_set_display(id, pool_ratio if stomach else fill_ml(id) / cap)
		if advance:
			var x := pool_x if stomach else _effective_fill(id) / cap
			_relax[id] = lerpf(_relax[id], x, _relax_alpha)
			var strain := x / (1.0 + RELAX_GAIN * _relax[id])
			_strain_rate[id] = lerpf(_strain_rate[id], _slope(id, strain), _rate_alpha)
			_strain[id] = strain


func _sync_content_label(id: int) -> void:
	var r: Dictionary = segments.record(id)
	if r.is_empty():
		return
	var g := float(r.get("gas_ml", 0.0))
	var f := float(r.get("fluid_ml", 0.0))
	var label: String = segments.CONTENT_EMPTY
	if g <= 0.05 and f <= 0.05:
		label = segments.CONTENT_EMPTY
	elif g >= f:
		label = segments.CONTENT_GAS
	else:
		label = segments.CONTENT_FLUID
	if r["content"] != label:
		segments.set_value(id, "content", label)


## gas/fluid 包含其中立即流入腹腔的 cavity_*，各自加 rejected_* 等于非负请求量。
## 向指定段注入；返回实际注入量（受容量钳制）。mark_pressurize 仅保留调用兼容。
@warning_ignore("unused_parameter")
func inject(id: int, gas_ml: float, fluid_ml: float, mark_pressurize: bool = true) -> Dictionary:
	var cg := maxf(gas_ml, 0.0)
	var cf := maxf(fluid_ml, 0.0)
	if not ok or id < 0 or id >= segments.count():
		return {"gas": 0.0, "fluid": 0.0, "cavity_gas": 0.0, "cavity_fluid": 0.0,
			"rejected_gas": cg, "rejected_fluid": cf}
	var r: Dictionary = segments.record(id)
	if bool(r["ruptured"]):
		# 断裂段直通腹腔。
		if cg + cf > 0.0:
			cavity_gas_ml += cg
			cavity_fluid_ml += cf
			gut_breached_ever = true
			segments.revision += 1
			segments.changed.emit(id)
		return {"gas": cg, "fluid": cf, "cavity_gas": cg, "cavity_fluid": cf, "rejected_gas": 0.0, "rejected_fluid": 0.0}
	var g0 := float(r.get("gas_ml", 0.0))
	var f0 := float(r.get("fluid_ml", 0.0))
	var stomach: bool = r["kind"] == "stomach"
	var cap := CAP_STOMACH_POOL if stomach else capacity_of(id)
	var used := stomach_pool_fill() if stomach else fill_ml(id)
	var room := maxf(INJECT_LIMIT * cap - used, 0.0)
	var want := cg + cf
	var scale := room / want if want > room else 1.0
	var dg := cg * scale
	var df := cf * scale
	r["gas_ml"] = g0 + dg
	r["fluid_ml"] = f0 + df
	_sync_content_label(id)
	_recompute_pressure(id)
	segments.revision += 1
	segments.changed.emit(id)
	var cav_g := 0.0
	var cav_f := 0.0
	if bool(r["perforated"]) and dg + df > 1e-9:
		# t208u：穿孔段内注入——比例 PERF_LEAK_BASE + PERF_LEAK_K·压力/100 立即漏进腹腔，段内剩下的再按原泄压速度慢慢漏
		var lf := clampf(PERF_LEAK_BASE + PERF_LEAK_K * float(r.get("pressure", 0.0)) / P_MAX, PERF_LEAK_BASE, PERF_LEAK_BASE + PERF_LEAK_K)
		cav_g = minf(dg * lf, float(r["gas_ml"]))
		cav_f = minf(df * lf, float(r["fluid_ml"]))
		r["gas_ml"] = float(r["gas_ml"]) - cav_g
		r["fluid_ml"] = float(r["fluid_ml"]) - cav_f
		cavity_gas_ml += cav_g
		cavity_fluid_ml += cav_f
		gut_breached_ever = true
		_sync_content_label(id)
		_recompute_pressure(id)
	return {"gas": dg, "fluid": df, "cavity_gas": cav_g, "cavity_fluid": cav_f,
		"rejected_gas": cg - dg, "rejected_fluid": cf - df}


## t183u：从指定段吸出内容物（与 inject 相反）。prefer = "gas" / "fluid"：先抽该介质，余量再抽另一种。返回实际吸出量。
func extract(id: int, ml: float, prefer: String = "gas") -> Dictionary:
	if not ok or id < 0 or id >= segments.count() or ml <= 0.0:
		return {"gas": 0.0, "fluid": 0.0}
	var r: Dictionary = segments.record(id)
	var g0 := float(r.get("gas_ml", 0.0))
	var f0 := float(r.get("fluid_ml", 0.0))
	var dg := 0.0
	var df := 0.0
	if prefer == "fluid":
		df = minf(ml, f0)
		dg = minf(ml - df, g0)
	else:
		dg = minf(ml, g0)
		df = minf(ml - dg, f0)
	if dg + df <= 0.0:
		return {"gas": 0.0, "fluid": 0.0}
	r["gas_ml"] = maxf(g0 - dg, 0.0)
	r["fluid_ml"] = maxf(f0 - df, 0.0)
	_sync_content_label(id)
	_recompute_pressure(id)
	segments.revision += 1
	segments.changed.emit(id)
	return {"gas": dg, "fluid": df}


func inject_gas(id: int, ml: float) -> float:
	return float(inject(id, ml, 0.0)["gas"])


func inject_fluid(id: int, ml: float) -> float:
	return float(inject(id, 0.0, ml)["fluid"])


## ---- 0.4.85 内窥镜膨胀气球：体积(ml)占段容量 → 压力贡献；小肠容量 100 / 大肠 400 → 同体积小肠压力是大肠 4 倍 ----
func balloon_cap(id: int) -> float:
	if segments.record(id).is_empty():
		return CAP_SI
	if str(segments.get_value(id, "kind")) == "stomach":
		return CAP_STOMACH_POOL
	return capacity_of(id)


func has_balloon(id: int) -> bool:
	return balloons.has(id)


func balloon_ml(id: int) -> float:
	return float(balloons[id]["ml"]) if balloons.has(id) else 0.0


## 气球自身压力 0..100（= 体积 / 段容量 × 100，钳到 P_MAX）。
func balloon_pressure(id: int) -> float:
	if not balloons.has(id):
		return 0.0
	return clampf(balloon_ml(id) / maxf(balloon_cap(id), 1e-6) * P_MAX, 0.0, P_MAX)


func balloon_ratio(id: int) -> float:
	if not balloons.has(id):
		return 0.0
	return balloon_ml(id) / maxf(balloon_cap(id), 1e-6)


func balloon_blocks(id: int) -> bool:
	return balloons.has(id) and balloon_pressure(id) + 1e-6 >= P_MAX * BALLOON_BLOCK


## 手动充 / 放气速度（ml/s）：随段容量缩放，保证几秒内可撑满。
func balloon_rate(id: int) -> float:
	return clampf(balloon_cap(id) * 0.2, 10.0, 120.0)


func place_balloon(id: int, s: float, ml: float = -1.0) -> bool:
	if not ok or id < 0 or id >= segments.count() or balloons.has(id) or _blocked(id):
		return false
	var v := balloon_cap(id) * BALLOON_INIT if ml < 0.0 else maxf(ml, 0.0)
	balloons[id] = {"ml": minf(v, balloon_cap(id) * BALLOON_MAX_OVER), "s": s}
	_balloon_changed(id)
	return true


func remove_balloon(id: int) -> bool:
	if not balloons.has(id):
		return false
	balloons.erase(id)
	_balloon_changed(id)
	return true


## 增减体积（ml，可负）；返回实际体积。
func adjust_balloon(id: int, d_ml: float) -> float:
	if not balloons.has(id):
		return 0.0
	var b: Dictionary = balloons[id]
	var v := clampf(float(b["ml"]) + d_ml, 0.0, balloon_cap(id) * BALLOON_MAX_OVER)
	b["ml"] = v
	_balloon_changed(id)
	return v


func _balloon_changed(id: int) -> void:
	_sync_balloon_extra(id)
	_recompute_pressure(id)
	segments.revision += 1
	segments.changed.emit(id)


func _sync_balloon_extra(id: int) -> void:
	var r: Dictionary = segments.record(id)
	if r.is_empty():
		return
	var ex: Dictionary = r["extra"]
	if balloons.has(id):
		ex["balloon_ml"] = balloon_ml(id)
		ex["balloon_p"] = balloon_pressure(id)
		ex["balloon_block"] = balloon_blocks(id)
	else:
		ex.erase("balloon_ml")
		ex.erase("balloon_p")
		ex.erase("balloon_block")


func is_gate_between(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a >= segments.count() or b >= segments.count():
		return false
	var lo := mini(a, b)
	var hi := maxi(a, b)
	if hi != lo + 1:
		return false
	var rs: String = str(segments.get_value(hi, "route_seg"))
	return GATE_ROUTE.has(rs)


func gate_threshold(from_id: int, to_id: int) -> float:
	## 正向（from < to，口腔→肛门）60%；逆向 80%。相对「当前段」最大压力。
	var fwd := to_id > from_id
	return P_MAX * (GATE_FWD if fwd else GATE_REV)


func can_cross(from_id: int, to_id: int) -> bool:
	if not is_gate_between(from_id, to_id):
		return true
	var p := float(segments.get_value(from_id, "pressure"))
	return p + 1e-6 >= gate_threshold(from_id, to_id)


func _blocked(id: int) -> bool:
	var r: Dictionary = segments.record(id)
	return r.is_empty() or bool(r["ruptured"])


# Empty segments may still be recovering from pressure, damage or a shock.
func can_pause_empty() -> bool:
	if not ok or not balloons.is_empty() or cavity_gas_ml > 0. or cavity_fluid_ml > 0. or gut_breached_ever:
		return false
	for id in segments.segs.size():
		var r: Dictionary = segments.segs[id]
		if (r.gas_ml > 0. or r.fluid_ml > 0. or r.hp < HP_MAX or r.ruptured or r.perforated
				or r.pressure > 0. or r.get("spasm", 0.) > 0. or r.get("shock_boost", 0.) > 0.
				or _fatigue[id] > 0. or _relax[id] > 1e-6 or absf(_strain_rate[id]) > 1e-6):
			return false
	return true


## 固定步长推进。dt 可累加；返回本轮执行的子步数。
func step(dt: float) -> int:
	if not ok or dt <= 0.0:
		return 0
	_acc += dt
	var n := 0
	while _acc >= STEP - 1e-9:
		_acc -= STEP
		_substep(STEP)
		n += 1
		if n > 8:
			_acc = 0.0
			break
	last_step_usec = Time.get_ticks_usec()
	return n


# 固定松弛历史时 dP/d有效毫升 的上界。接收侧取候选流入后的最大应变。
func _stiffness(id: int, incoming: float) -> float:
	var cap := balloon_cap(id)
	var ref_scale := 1.0 + RELAX_GAIN * _relax[id]
	var stiff := maxf((_expansion[id] + incoming / cap) / ref_scale - WALL_KNEE, 0.0)
	return (WALL_A + 3.0 * WALL_B * stiff * stiff + WALL_ETA * _rate_alpha / STEP) / (cap * ref_scale)


func _exchange(src: int, dst: int, dp: float) -> void:
	if not can_cross(src, dst):
		return
	var r: Dictionary = segments.segs[src]
	var pool: bool = r.kind == "stomach"
	var gas := float(r.gas_ml)
	var fluid := float(r.fluid_ml)
	if pool:
		gas = 0.0
		fluid = 0.0
		for sid in _stomach_ids:
			if not _blocked(sid) and not balloon_blocks(sid):
				gas += float(segments.segs[sid].gas_ml)
				fluid += float(segments.segs[sid].fluid_ml)
	var total := gas + fluid
	if total <= 0.0:
		return
	# 每个节点至多两条边，各用一半存量和压差预算。
	var dg := minf(0.5 * gas, STEP * dp * GAS_CONDUCTANCE * gas / total)
	var df := minf(0.5 * fluid, STEP * dp * FLUID_CONDUCTANCE * fluid / total)
	var effective := GAS_WEIGHT * dg + df
	if effective <= 0.0:
		return
	var slope := _stiffness(src, 0.0) + _stiffness(dst, 2.0 * effective)
	var scale := minf(1.0, 0.5 * dp / (slope * effective))
	dg *= scale
	df *= scale
	_d_gas[dst] += dg
	_d_fluid[dst] += df
	if pool:
		for sid in _stomach_ids:
			if _blocked(sid) or balloon_blocks(sid):
				continue
			if gas > 0.0:
				_d_gas[sid] -= dg * float(segments.segs[sid].gas_ml) / gas
			if fluid > 0.0:
				_d_fluid[sid] -= df * float(segments.segs[sid].fluid_ml) / fluid
	else:
		_d_gas[src] -= dg
		_d_fluid[src] -= df


func vent_open(id: int) -> bool:
	return id >= 0 and id < _vent.size() and _vent[id] != 0


func _vent_end(id: int, h: float) -> void:
	var p := raw_pressure(id)
	if _blocked(id) or balloon_blocks(id) or p <= VENT_CLOSE:
		_vent[id] = 0
		return
	if maxf(p, _pressure[id]) > VENT_OPEN:
		_vent[id] = 1
	if not vent_open(id):
		return
	var r: Dictionary = segments.segs[id]
	var dg := minf(r.gas_ml, VENT_GAS_RATE * h)
	var df := minf(r.fluid_ml, VENT_FLUID_RATE * h)
	r.gas_ml -= dg
	r.fluid_ml -= df
	vented_gas_ml += dg
	vented_fluid_ml += df
	_sync_content_label(id)
	if raw_pressure(id) <= VENT_CLOSE:
		_vent[id] = 0


func wall_fatigue(id: int) -> float:
	return _fatigue[id] if id >= 0 and id < _fatigue.size() else 0.0


func warning_level(id: int) -> int:
	return _warning[id] if id >= 0 and id < _warning.size() else 0


func max_warning_level() -> int:
	var level := 0
	for value in _warning:
		level = maxi(level, value)
	return level


func _update_wall(id: int, h: float) -> void:
	var r: Dictionary = segments.segs[id]
	if r.ruptured:
		_warning[id] = 3
		return
	var p := _pressure_at_strain(id, _strain[id])
	var safe := 18.0 if r.perforated else SAFE_PRESSURE
	var stress := p * (1.0 + 0.5 * _strain[id])
	if p > safe:
		_fatigue[id] += h * (stress - safe) * (1.0 + maxf(_strain_rate[id], 0.0)) / 800.0
	else:
		_fatigue[id] = maxf(0.0, _fatigue[id] - h * 0.025)
	var f := _fatigue[id]
	var burst := f >= FATIGUE_BREAK or p >= EXTREME_PRESSURE
	if burst or (f >= FATIGUE_PERF and not r.perforated):
		segments.set_hp(id, 0.0 if burst else minf(r.hp, RUPTURE_HP - 1.0))
		_apply_damage_thresholds(id, r.kind == "stomach")
	var old := _warning[id]
	if r.perforated or p >= 120 or f >= 0.85 or (old >= 3 and (p >= 110 or f >= 0.8)):
		_warning[id] = 3
	elif p >= 75 or f >= 0.55 or (old >= 2 and (p >= 68 or f >= 0.5)):
		_warning[id] = 2
	elif p >= 40 or f >= 0.25 or (old >= 1 and (p >= 35 or f >= 0.2)):
		_warning[id] = 1
	else:
		_warning[id] = 0


func _substep(h: float) -> void:
	var n: int = segments.count()
	# 1) 穿孔 / 断裂泄压
	for id in n:
		var r: Dictionary = segments.segs[id]
		if bool(r["ruptured"]) or bool(r["perforated"]):
			var g := float(r.get("gas_ml", 0.0))
			var f := float(r.get("fluid_ml", 0.0))
			var leak := LEAK_RATE * h * (2.5 if bool(r["ruptured"]) else 1.0)
			var total := g + f
			if total > 1e-6:
				var kg := minf(leak, total)
				var sg := kg * (g / total)
				var sf := kg - sg
				r["gas_ml"] = maxf(g - sg, 0.0)
				r["fluid_ml"] = maxf(f - sf, 0.0)
				# t192u：漏出的气 / 液进入腹腔，没有离开人体
				cavity_gas_ml += g - float(r["gas_ml"])
				cavity_fluid_ml += f - float(r["fluid_ml"])
				_sync_content_label(id)
			if r["kind"] != "stomach":
				_recompute_pressure(id)
	var pool_ratio := stomach_pool_fill() / CAP_STOMACH_POOL
	# 2) 同一时刻采样。胃池内部无边，两个出口共享可流动存量。
	var pool_x := _pool_expansion()
	for sid in _stomach_ids:
		_set_display(sid, pool_ratio)
	_d_gas.fill(0.0)
	_d_fluid.fill(0.0)
	for id in n:
		_expansion[id] = pool_x if segments.segs[id].kind == "stomach" else _effective_fill(id) / capacity_of(id)
		_pressure[id] = _wall_pressure(id, _expansion[id])
	# 3) 显式压差交换
	for a in n - 1:
		var b := a + 1
		var dp := _pressure[a] - _pressure[b]
		if absf(dp) < 1e-9 or _blocked(a) or _blocked(b) or balloon_blocks(a) or balloon_blocks(b):
			continue
		if segments.segs[a].kind == "stomach" and segments.segs[b].kind == "stomach":
			continue
		_exchange(a if dp > 0 else b, b if dp > 0 else a, absf(dp))
	for id2 in n:
		var r2: Dictionary = segments.segs[id2]
		r2["gas_ml"] = maxf(float(r2.get("gas_ml", 0.0)) + _d_gas[id2], 0.0)
		r2["fluid_ml"] = maxf(float(r2.get("fluid_ml", 0.0)) + _d_fluid[id2], 0.0)
		_sync_content_label(id2)
	if n > 0:
		_vent_end(0, h)
	if n > 1:
		_vent_end(n - 1, h)
	_recompute_all_pressure(true)
	for id in n:
		_update_wall(id, h)
	pool_ratio = stomach_pool_fill() / CAP_STOMACH_POOL
	for sid in _stomach_ids:
		_set_display(sid, pool_ratio)
	# 4) 蠕动参数：压力越大幅度越弱；t206u 生命值越低越强、电击后增强（指数衰减），痉挛强度衰减
	var k_sp := exp(-h / SPASM_TAU)
	var k_bo := exp(-h / SHOCK_BOOST_TAU)
	for id4 in n:
		var r4: Dictionary = segments.segs[id4]
		var sp := float(r4.get("spasm", 0.0)) * k_sp
		r4["spasm"] = sp if sp > 0.005 else 0.0
		var bo := float(r4.get("shock_boost", 0.0)) * k_bo
		r4["shock_boost"] = bo if bo > 0.005 else 0.0
		var pa := peri_factors(float(r4["pressure"]), float(r4["hp"]), float(r4["shock_boost"]))
		r4["peri_amp"] = pa.x
		r4["peri_speed"] = pa.y
	for bid in balloons:
		_sync_balloon_extra(int(bid))
	segments.revision += 1
	segments.changed.emit(-1)


func _apply_damage_thresholds(id: int, defer_pressure: bool = false) -> void:
	var r: Dictionary = segments.record(id)
	if r.is_empty():
		return
	var hp := float(r["hp"])
	if hp < RUPTURE_HP:
		gut_breached_ever = true
	if hp <= 0.0:
		if not bool(r["ruptured"]):
			segments.set_value(id, "ruptured", true)
			segments.set_value(id, "perforated", true)
			balloons.erase(id)
			_sync_balloon_extra(id)
			var g_r := float(r.get("gas_ml", 0.0))
			var f_r := float(r.get("fluid_ml", 0.0))
			r["gas_ml"] = g_r * 0.15
			r["fluid_ml"] = f_r * 0.15
			cavity_gas_ml += g_r * 0.85
			cavity_fluid_ml += f_r * 0.85
			if not defer_pressure:
				_recompute_pressure(id)
			_sync_content_label(id)
	elif hp < RUPTURE_HP:
		if not bool(r["perforated"]):
			segments.set_value(id, "perforated", true)
			if not defer_pressure:
				_recompute_pressure(id)


## 子弹命中：按世界命中点找最近肠段 along，大幅降 hp。
func apply_bullet(id: int, amount: float = BULLET_HP) -> void:
	if not ok or id < 0 or id >= segments.count():
		return
	var r: Dictionary = segments.record(id)
	if bool(r["ruptured"]):
		return
	segments.set_hp(id, float(r["hp"]) - amount)
	_apply_damage_thresholds(id)
	# 子弹也算一次「加压」标记以外的即时伤；穿破后泄压在下一 step


## t200u 破腹喷水前提 A：消化道已出现过穿孔 / 断裂泄漏（或腹腔已有游离积液 / 积气）。
func has_digestive_leak() -> bool:
	if not ok:
		return false
	if gut_breached_ever or cavity_fluid_ml + cavity_gas_ml > 0.5:
		return true
	for r in segments.segs:
		if bool(r["perforated"]) or bool(r["ruptured"]):
			gut_breached_ever = true
			return true
	return false


## t200u 弹道经过肠道且在腹壁留孔（膨腹高压时）：命中段直接穿孔（hp 压到穿孔阈值以下）。
func force_perforate(id: int) -> void:
	if not ok or id < 0 or id >= segments.count():
		return
	var r: Dictionary = segments.record(id)
	if bool(r["ruptured"]) or bool(r["perforated"]):
		gut_breached_ever = true
		return
	segments.set_hp(id, minf(float(r["hp"]), RUPTURE_HP - 1.0))
	_apply_damage_thresholds(id)


## t200u 腹壁破口喷出体外：先扣腹腔游离积液 / 积气，不足再按各段内容物占比同步泄出（气球不动）。返回实际排出量。
func drain_external(ml: float) -> Dictionary:
	if not ok or ml <= 0.0:
		return {"gas": 0.0, "fluid": 0.0, "total": 0.0}
	var dg := 0.0
	var df := 0.0
	var cav := cavity_fluid_ml + cavity_gas_ml
	if cav > 1e-9:
		var take := minf(ml, cav)
		var tg := take * (cavity_gas_ml / cav)
		var tf := take - tg
		cavity_gas_ml = maxf(cavity_gas_ml - tg, 0.0)
		cavity_fluid_ml = maxf(cavity_fluid_ml - tf, 0.0)
		dg += tg
		df += tf
	var left := ml - dg - df
	if left > 1e-9:
		var sum := 0.0
		for r in segments.segs:
			sum += float(r.get("gas_ml", 0.0)) + float(r.get("fluid_ml", 0.0))
		if sum > 1e-9:
			var k := minf(left / sum, 1.0)
			for r2 in segments.segs:
				var g := float(r2.get("gas_ml", 0.0))
				var f := float(r2.get("fluid_ml", 0.0))
				if g + f <= 0.0:
					continue
				r2["gas_ml"] = maxf(g - g * k, 0.0)
				r2["fluid_ml"] = maxf(f - f * k, 0.0)
				dg += g * k
				df += f * k
				_sync_content_label(int(r2["id"]))
			_recompute_all_pressure()
			segments.revision += 1
			segments.changed.emit(-1)
	drained_external_ml += dg + df
	return {"gas": dg, "fluid": df, "total": dg + df}


func total_contents() -> Dictionary:
	var g := 0.0
	var f := 0.0
	for r in segments.segs:
		g += float(r.get("gas_ml", 0.0))
		f += float(r.get("fluid_ml", 0.0))
	# t192u：腹腔游离积液 / 积气仍在体内
	g += cavity_gas_ml
	f += cavity_fluid_ml
	return {"gas": g, "fluid": f, "total": g + f, "cavity_gas": cavity_gas_ml, "cavity_fluid": cavity_fluid_ml}


func reset() -> void:
	if not ok:
		return
	balloons.clear()
	_acc = 0.0
	cavity_fluid_ml = 0.0
	cavity_gas_ml = 0.0
	gut_breached_ever = false
	drained_external_ml = 0.0
	reset_serial += 1
	for r in segments.segs:
		r["gas_ml"] = 0.0
		r["fluid_ml"] = 0.0
		r["peri_speed"] = 1.0
		r["peri_amp"] = 1.0
		r["spasm"] = 0.0
		r["shock_boost"] = 0.0
	shock_count = 0
	last_shock = {}
	segments.reset()
	_ensure_fields()
	_recompute_all_pressure()


## ---- t206u 内窥镜电击 / 钻孔 ----

## 蠕动系数（纯函数）：x = 幅度倍率，y = 速度倍率。
##   p = 压力 / 100，hpf = 1 − hp / 100（伤得越重越大），boost = 电击增强（0..1.6，指数衰减）
##   幅度 = (1 − 0.75p) × (1 + 0.9·hpf) × (1 + 1.0·boost)，钳 0.15..4
##   速度 = (1 + 0.25p) × (1 + 0.6·hpf) × (1 + 1.2·boost)，钳 0.5..4
static func peri_factors(pressure: float, hp: float, boost: float) -> Vector2:
	var p := clampf(pressure / P_MAX, 0.0, 1.0)
	var hpf := clampf(1.0 - hp / HP_MAX, 0.0, 1.0)
	var b := maxf(boost, 0.0)
	var amp := clampf((1.0 - 0.75 * p) * (1.0 + 0.9 * hpf) * (1.0 + 1.0 * b), 0.15, 4.0)
	var spd := clampf((1.0 + 0.25 * p) * (1.0 + 0.6 * hpf) * (1.0 + 1.2 * b), 0.5, 4.0)
	return Vector2(amp, spd)


## 电击中心段伤害（hp）：14 × (V/100)^1.5 —— 60 V ≈ 6.5，100 V = 14，220 V ≈ 46，300 V ≈ 73。
static func shock_damage(volts: float) -> float:
	var v := clampf(volts, SHOCK_V_MIN, SHOCK_V_MAX)
	return 14.0 * pow(v / 100.0, 1.5)


## 电击影响半径（米，沿肠道弧长，向两侧）：(0.04 + 0.08·V/300) × (1 + 1.5·clamp(液体ml/100, 0, 2))。
## 干燥 60 V ≈ 5.6 cm；液体 100 ml → ×2.5，≥ 200 ml → ×4（水导电，范围变大）。
static func shock_range_m(volts: float, fluid_ml: float) -> float:
	var v := clampf(volts, SHOCK_V_MIN, SHOCK_V_MAX)
	return (0.04 + 0.08 * v / SHOCK_V_MAX) * (1.0 + 1.5 * clampf(maxf(fluid_ml, 0.0) / 100.0, 0.0, 2.0))


## 痉挛强度（中心段，0..1）：0.2 + V/250。
static func spasm_strength(volts: float) -> float:
	return clampf(0.2 + clampf(volts, SHOCK_V_MIN, SHOCK_V_MAX) / 250.0, 0.2, 1.0)


## 蠕动增强（中心段）：0.4 + 1.2·V/300（0.44..1.6）。
static func shock_boost_amount(volts: float) -> float:
	return 0.4 + 1.2 * clampf(volts, SHOCK_V_MIN, SHOCK_V_MAX) / SHOCK_V_MAX


## 在路线弧长 s（落在 id 段内）放一次电：半径内各段按 1 − 距离/半径 衰减承受伤害 / 痉挛 / 蠕动增强。
## 液体量取中心段 fluid_ml。返回 {"ids": [...], "range": 米, "damage": 中心伤害}。
func apply_shock(id: int, s: float, volts: float) -> Dictionary:
	if not ok or id < 0 or id >= segments.count():
		return {}
	var rc: Dictionary = segments.record(id)
	var rng := shock_range_m(volts, float(rc.get("fluid_ml", 0.0)))
	var dmg := shock_damage(volts)
	var sp := spasm_strength(volts)
	var bo := shock_boost_amount(volts)
	var hit: Array = []
	for r in segments.segs:
		var s0 := float(r["s0"])
		var s1 := float(r["s1"])
		var d := 0.0 if (s >= s0 and s <= s1) else minf(absf(s - s0), absf(s - s1))
		if int(r["id"]) == id:
			d = 0.0
		if d >= rng:
			continue
		var k := 1.0 - d / rng
		var sid := int(r["id"])
		hit.append(sid)
		r["spasm"] = maxf(float(r.get("spasm", 0.0)), sp * k)
		r["shock_boost"] = maxf(float(r.get("shock_boost", 0.0)), bo * k)
		if not bool(r["ruptured"]):
			# t208u：电击最多伤到断裂前（hp ≥ SHOCK_HP_FLOOR），已低于下限的不再往下扣
			var hp0 := float(r["hp"])
			segments.set_hp(sid, maxf(hp0 - dmg * k, minf(hp0, SHOCK_HP_FLOOR)))
			_apply_damage_thresholds(sid)
		var pa := peri_factors(float(r["pressure"]), float(r["hp"]), float(r["shock_boost"]))
		r["peri_amp"] = pa.x
		r["peri_speed"] = pa.y
	shock_count += 1
	last_shock = {"s": s, "range": rng, "v": volts, "ids": hit, "id": id}
	segments.revision += 1
	segments.changed.emit(-1)
	return {"ids": hit, "range": rng, "damage": dmg}


## 全身最强的电击蠕动增强（OrganRig 用来加快全局蠕动时钟 / 幅度）。
func max_shock_boost() -> float:
	var m := 0.0
	if not ok:
		return m
	for r in segments.segs:
		m = maxf(m, float(r.get("shock_boost", 0.0)))
	return m


func any_spasm() -> bool:
	if not ok:
		return false
	for r in segments.segs:
		if float(r.get("spasm", 0.0)) > 0.0:
			return true
	return false


## 钻孔一步：累计 dt 的伤害；钻透前 hp 不低于穿孔阈值（不会提前穿孔）。progress ≥ 1 时调用方 drill_through。
func drill_damage(id: int, dt: float) -> void:
	if not ok or id < 0 or id >= segments.count() or dt <= 0.0:
		return
	var r: Dictionary = segments.record(id)
	if bool(r["ruptured"]) or bool(r["perforated"]):
		return
	var floor_hp := RUPTURE_HP + 0.5
	var hp := float(r["hp"])
	if hp > floor_hp:
		segments.set_hp(id, maxf(hp - DRILL_DPS * dt, floor_hp))


## 钻透：记下孔的位置（路线弧长 s、绕肠管切线的角度 ang，0 = 默认腹侧）后走既有穿孔路径（force_perforate）。
func drill_through(id: int, s: float, ang: float = 0.0) -> void:
	if not ok or id < 0 or id >= segments.count():
		return
	var r: Dictionary = segments.record(id)
	if bool(r["ruptured"]) or bool(r["perforated"]):
		return
	var ex: Dictionary = r["extra"]
	ex["perf_s"] = clampf(s, float(r["s0"]), float(r["s1"]))
	ex["perf_ang"] = ang
	ex["drilled"] = true
	force_perforate(id)
