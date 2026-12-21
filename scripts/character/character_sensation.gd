extends RefCounted
## One per OrganRig. Samples existing state without driving physics or facial animation.
enum State {
	CONTACT = 1, PRESSURE = 2, PERFORATION = 4, RUPTURE = 8, SPASM = 16,
	SCOPE = 32, GAS = 64, FLUID = 128, SHOCK = 256, DRILL = 512, LASER = 1024,
	WOUND = 2048, EXTRACTED = 4096, PULL = 8192, INJURED = 16384, CRITICAL = 32768,
	RAGDOLL = 65536, DEAD = 131072, PROLAPSE = 262144, LEAK = 524288,
	SEDATED = 1048576, UNCONSCIOUS = 2097152, FULL = 4194304,
	IMPACT = 8388608, PUNCTURE = 16777216, STRETCH = 33554432, AROUSAL = 67108864,
	EXERTION = 134217728, TENSE = 268435456, SORE = 536870912,
}
const UP := [0.0, 0.12, 0.38, 0.65, 0.90]
const DOWN := [0.0, 0.07, 0.30, 0.55, 0.80]
const WARNING := [0.0, 0.22, 0.48, 0.75]
const HOLD := 0.35

var pain_value := 0.0
var pain_tier := 0
var distension := 0.0
var fatigue := 0.0
var acute_spike := 0.0
var sedation := 0.0
var unconscious := 0.0
var death := 0.0
var active_special_states := 0
var _below := 0.0
var _pain := 0.0
var _full := 0.0
var _tired := 0.0
var _acute := 0.0
var _sedative := 0.0
var _coma := 0.0
var _shocks := 0
var _serial := -1
var _source_id := 0
var _breaches := 0
var _view := {
	"pain_value": 0.0, "pain_tier": 0, "distension": 0.0, "fatigue": 0.0,
	"acute_spike": 0.0, "sedation": 0.0, "unconscious": 0.0, "death": 0.0,
	"active_special_states": 0,
}


func reset() -> void:
	pain_value = 0.0
	pain_tier = 0
	distension = 0.0
	fatigue = 0.0
	acute_spike = 0.0
	sedation = 0.0
	unconscious = 0.0
	death = 0.0
	active_special_states = 0
	_below = 0.0
	# Keep event cursors so reset cannot replay old shocks or breaches.
	_pain = 0.0
	_full = 0.0
	_tired = 0.0
	_acute = 0.0
	set_suppression(0.0, 0.0)
	snapshot()


## Optional external inputs. No simulated drug or consciousness model.
func set_suppression(sedated: float, out: float) -> void:
	_sedative = clampf(sedated, 0.0, 1.0)
	_coma = clampf(out, 0.0, 1.0)


func has_state(flag: int) -> bool:
	return (active_special_states & flag) != 0


## Borrowed telemetry. Changes to this buffer cannot change the engine.
func snapshot() -> Dictionary:
	_view.pain_value = pain_value
	_view.pain_tier = pain_tier
	_view.distension = distension
	_view.fatigue = fatigue
	_view.acute_spike = acute_spike
	_view.sedation = sedation
	_view.unconscious = unconscious
	_view.death = death
	_view.active_special_states = active_special_states
	return _view


func _stimulus(flag: int, amount: float, acute := 0.0) -> void:
	active_special_states |= flag
	_pain = maxf(_pain, amount)
	_acute = maxf(_acute, minf(acute, 1.0))


func _gut(gp: GutPhysics) -> void:
	if gp == null or not gp.ok or gp.segments == null:
		return
	if gp.get_instance_id() != _source_id or gp.reset_serial != _serial:
		_source_id = gp.get_instance_id()
		_serial = gp.reset_serial
		_shocks = 0
		_breaches = 0
	if gp.shock_count > _shocks:
		_stimulus(State.SHOCK, 0.82, 1.0)
	_shocks = gp.shock_count
	var peak := 0.0
	var breaches := 0
	for i in gp.segments.count():
		var r: Dictionary = gp.segments.segs[i]
		peak = maxf(peak, gp.raw_pressure(i))
		_tired = maxf(_tired, gp.wall_fatigue(i))
		_pain = maxf(_pain, 0.55 * (1.0 - float(r.hp) / gp.HP_MAX))
		if r.ruptured:
			_stimulus(State.RUPTURE, 1.0)
			breaches += 2
		elif r.perforated:
			_stimulus(State.PERFORATION, 0.76)
			breaches += 1
		if r.spasm > 0.0:
			_stimulus(State.SPASM, 0.18 + 0.4 * minf(r.spasm, 1.0))
	if breaches > _breaches:
		_acute = 1.0
	_breaches = breaches
	var level := gp.max_warning_level()
	if level > 0 or peak >= 20.0:
		_stimulus(State.PRESSURE, maxf(WARNING[level], minf(0.86, peak / 180.0)))
	_full = maxf(_full, peak / 120.0)
	_pain = maxf(_pain, 0.78 * _tired)


func _scope(scope) -> void:
	if not is_instance_valid(scope) or not scope.has_method(&"is_inserted") or not scope.is_inserted():
		return
	var depth: float = scope.depth_in_body()
	if depth > 0.0:
		_stimulus(State.SCOPE, 0.14 + 0.3 * minf(depth / 0.6, 1.0))
	if not scope.active:
		return
	if scope.sensation_flow != 0:
		_stimulus(State.GAS if scope.sensation_flow > 0 else State.FLUID, 0.43)
	if scope.laser_on() and scope.sensation_laser_hit:
		_stimulus(State.LASER, 0.68, 0.6)
		if scope.drill_t > 0.0 and not scope.drill_done:
			_stimulus(State.DRILL, 0.78, 0.85)


func _body(rig) -> void:
	_gut(rig._gut_physics)
	_scope(rig.sensation_scope)
	_full = maxf(_full, rig.belly_physical_ratio())
	if rig.belly_active():
		_full = maxf(_full, rig.belly_ratio)
	if _full > 0.0:
		_stimulus(State.FULL, 0.58 * minf(_full, 1.0))
	if rig._drag_cue > 0.0:
		# Fade the touch floor with the release envelope, down to the spring's cutoff.
		var touch := 1.0 if rig._drag_active else minf(1.0, rig._drag_cue / 0.035)
		_stimulus(State.CONTACT, 0.14 * touch + 0.48 * rig._drag_cue)
	if rig.navel_live > 0.001:
		_stimulus(State.CONTACT, 0.14 + 0.32 * rig.navel_live)
	if rig.navel_pierced or (rig.tools and rig.tools.punctured):
		_stimulus(State.PUNCTURE, 0.7)
	if rig.gut_health > 0.0:
		_stimulus(State.INJURED, 0.2 + 0.5 * rig.gut_health)
	if rig.tools and rig.tools.fist_arousal > 0.01:
		active_special_states |= State.AROUSAL
	if rig._canal_stretch_on > 0.001 or rig._dilate_p.x > 0.001 or rig._spec_spread > 0.001:
		_stimulus(State.STRETCH, 0.24)
	if rig.tools and rig.tools.fist_enabled:
		_stimulus(State.STRETCH, 0.14 + 0.4 * minf(rig.tools.fist_depth / 0.2, 1.0))
	for wave in rig._waves:
		if wave.t < 0.2:
			_stimulus(State.IMPACT, 0.16 + 0.6 * wave.force, wave.force)
	if rig.has_prolapse():
		_stimulus(State.PROLAPSE, 0.42)
	if rig.belly_leak and rig.belly_leak.leak_rate > 0.0:
		_stimulus(State.LEAK, 0.5)
	var face = rig.face_expression
	if face:
		_tired = maxf(_tired, face.fatigue)
		if face.tension > 0.0:
			_stimulus(State.TENSE, 0.32 * face.tension)
		if face.soreness > 0.0:
			_stimulus(State.SORE, 0.58 * face.soreness)
	_host(rig.get_parent())
	if rig.secondary:
		if rig.secondary.corpse_mode:
			active_special_states |= State.DEAD
		if rig.secondary.exertion > 0.0:
			active_special_states |= State.EXERTION
			_tired = maxf(_tired, rig.secondary.exertion)


func _host(host: Node) -> void:
	if not is_instance_valid(host):
		return
	if host.has_method(&"get_hit_reaction"):
		var hit = host.get_hit_reaction()
		if is_instance_valid(hit) and hit.has_method(&"is_active") and hit.is_active():
			_stimulus(State.IMPACT, 0.42, 0.4)
	if host.has_method(&"get_surgery"):
		var op = host.get_surgery()
		if is_instance_valid(op) and op.has_method(&"sensation_pull"):
			if op.has_open_wound():
				_stimulus(State.WOUND, 0.41)
			if op.gut_pull_count() or op.has_extracted_organs():
				_stimulus(State.EXTRACTED, 0.45)
			var pull: float = op.sensation_pull()
			if pull > 0.0:
				_stimulus(State.PULL, 0.4 + 0.45 * pull)
	if host.has_method(&"get_health"):
		var health = host.get_health()
		if is_instance_valid(health):
			var life := clampf(health.hp / maxf(1.0, health.max_hp), 0.0, 1.0)
			if health.dead:
				active_special_states |= State.DEAD
			elif life <= 0.1:
				_stimulus(State.CRITICAL | State.INJURED, 0.96, 0.9)
			elif life < 1.0:
				_stimulus(State.INJURED, 0.12 + 0.72 * (1.0 - life))
	if host.has_method(&"is_ragdoll") and host.is_ragdoll():
		active_special_states |= State.RAGDOLL


func _grade(value: float, dt: float) -> void:
	if pain_tier < 4 and value >= UP[pain_tier + 1]:
		while pain_tier < 4 and value >= UP[pain_tier + 1]:
			pain_tier += 1
		_below = 0.0
	elif value < DOWN[pain_tier]:
		_below += dt
		while _below + 1e-8 >= HOLD and value < DOWN[pain_tier]:
			pain_tier -= 1
			_below = maxf(0.0, _below - HOLD)
		if value >= DOWN[pain_tier]:
			_below = 0.0
	else:
		_below = 0.0


func step(delta: float, rig = null, stimulus := 0.0) -> void:
	var dt := maxf(delta, 0.0)
	active_special_states = 0
	_pain = clampf(stimulus, 0.0, 1.0)
	_full = 0.0
	_tired = 0.0
	_acute = 0.0
	if is_instance_valid(rig):
		_body(rig)
	if _sedative > 0.0:
		active_special_states |= State.SEDATED
	if _coma > 0.0:
		active_special_states |= State.UNCONSCIOUS
	var blend := 1.0 - exp(-dt / 0.15)
	sedation = lerpf(sedation, _sedative, blend)
	unconscious = lerpf(unconscious, _coma, blend)
	distension = lerpf(distension, minf(_full, 1.0), blend)
	fatigue = lerpf(fatigue, minf(_tired, 1.0), 1.0 - exp(-dt / 0.5))
	death = 1.0 if has_state(State.DEAD) else 0.0
	if death > 0.0:
		pain_tier = 0
		_below = 0.0
		pain_value = 0.0
		acute_spike = 0.0
		return
	var gain := (1.0 - sedation) * (1.0 - unconscious)
	var target := clampf(_pain, 0.0, 1.0) * gain
	_grade(target, dt)
	pain_value = lerpf(pain_value, target, 1.0 - exp(-dt / (0.06 if target > pain_value else 0.32)))
	acute_spike = maxf(_acute * gain, acute_spike * exp(-dt / 0.28))
