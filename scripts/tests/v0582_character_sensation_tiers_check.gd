extends SceneTree

const EngineScript = preload("res://scripts/character/character_sensation.gd")
const State = EngineScript.State
const Rig = preload("res://scripts/organs/organ_rig.gd")
const Rope = preload("res://scripts/surgery/gut_rope.gd")
const DT := 1.0 / 60.0
var fails := 0


# Only replace geometry queries. Exercise the real tool tick and GutPhysics.
class Probe extends EndoscopeMode:
	var hit := true

	func tip_segment_id() -> int:
		return 0

	func wall_aim() -> Dictionary:
		return {"sid": 0 if hit else -1, "s": 0.05}


class Body extends Node:
	var hp := CharacterHealth.new()
	var op := SurgerySystem.new()
	var fallen := false

	func get_health():
		return hp

	func get_surgery():
		return op

	func is_ragdoll():
		return fallen


func _check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL ", label)
		fails += 1


func _tiers() -> void:
	var s := EngineScript.new()
	var view := s.snapshot()
	for i in 5:
		s.step(DT, null, EngineScript.UP[i])
		print("input=", EngineScript.UP[i], " tier=", s.pain_tier, " value=", s.pain_value)
		_check(s.pain_tier == i, "rise")
		if i == 0:
			continue
		for j in 90:
			s.step(DT, null, EngineScript.UP[i] + (0.01 if j % 2 else -0.01))
			_check(s.pain_tier == i, "upper jitter")
		for j in 90:
			s.step(DT, null, EngineScript.DOWN[i] + (0.01 if j % 2 else -0.01))
			_check(s.pain_tier == i, "lower jitter")
	for i in range(4, 0, -1):
		for j in 20:
			s.step(DT)
		_check(s.pain_tier == i, "hold")
		s.step(DT)
		print("release tier=", s.pain_tier, " value=", s.pain_value)
		_check(s.pain_tier == i - 1, "drop")
	_check(s.pain_value > 0.0 and s.pain_value < 0.02, "tail")
	var stable := is_same(view, s.snapshot())
	print("same snapshot=", stable)
	_check(stable, "stable buffer")
	s.reset()
	var slow := EngineScript.new()
	for i in 60:
		s.step(DT, null, 0.7)
	for i in 30:
		slow.step(2 * DT, null, 0.7)
	_check(is_equal_approx(s.pain_value, slow.pain_value), "delta smoothing")


func _sample(rig, label: String, tier: int, flags: int) -> void:
	var s: EngineScript = rig.sensation
	s.step(DT, rig)
	print(label, " ", s.snapshot())
	_check(s.pain_tier == tier and (s.active_special_states & flags) == flags, label)


func _body() -> void:
	var host := Body.new()
	var rig := Rig.new()
	host.add_child(rig)
	host.add_child(host.hp)
	host.add_child(host.op)
	var s := rig.sensation
	rig.face_expression = FaceExpression.new()
	rig.secondary = SoftSecondary.new()
	_check(rig.face_expression.sensation == s, "face hook")
	var gs := GutSegments.new()
	gs.segs.append({"id": 0, "kind": "colon", "route_seg": "test", "s0": 0.0, "s1": 0.1})
	gs.reset()
	gs.ok = true
	var gp := GutPhysics.new()
	gp.bind(gs)
	rig._gut_segments = gs
	rig._gut_physics = gp
	_sample(rig, "quiet", 0, 0)
	gp.inject_fluid(0, 1.1 * gp.capacity_of(0))
	gp.step(GutPhysics.STEP)
	print("pressure=", gp.raw_pressure(0), " warning=", gp.max_warning_level(), " wall=", gp.wall_fatigue(0))
	_sample(rig, "pressure", 3, State.PRESSURE)
	_check(s.fatigue > 0 and gp.max_warning_level() >= 2, "wall fatigue")
	gp.reset()
	s.reset()
	gp.force_perforate(0)
	_sample(rig, "perforation", 3, State.PERFORATION)
	gs.set_hp(0, 0.0)
	gp._apply_damage_thresholds(0)
	_sample(rig, "rupture", 4, State.RUPTURE)
	gp.reset()
	s.reset()
	rig.belly_sources.gut = Rig.BELLY_MAX_ML
	_sample(rig, "belly", 2, State.FULL)
	_check(s.distension > 0, "full")
	rig.belly_sources.gut = 0.0
	s.reset()
	var scope := Probe.new()
	scope._organs = rig
	host.add_child(scope)
	scope.path = EndoscopePath.new()
	scope.depth = scope.path.entry_s + 0.1
	scope.active = true
	rig.bind_sensation_scope(scope)
	_sample(rig, "insert", 1, State.SCOPE)
	scope.tool_trigger = true
	scope._tick_tool(DT)
	_sample(rig, "gas", 2, State.GAS)
	scope.tool_id = scope.TOOL_ENEMA
	scope._tick_tool(DT)
	_sample(rig, "fluid", 2, State.FLUID)
	scope.tool_id = scope.TOOL_SHOCK
	scope.shock_voltage = 60.0
	scope._tick_tool(DT)
	_sample(rig, "shock", 3, State.SHOCK | State.SPASM)
	_check(s.acute_spike == 1.0, "spike")
	s.reset()
	s.step(DT, rig)
	_check(not s.has_state(State.SHOCK) and s.acute_spike == 0.0, "reset does not replay shock")
	gp.reset()
	s.reset()
	scope.tool_id = scope.TOOL_DRILL
	scope.hit = false
	scope._tick_tool(DT)
	_sample(rig, "miss", 1, State.SCOPE)
	scope.hit = true
	scope._tick_tool(DT)
	_sample(rig, "drill", 3, State.LASER | State.DRILL)
	var clone := Rig.new()
	_sample(clone, "isolated", 0, 0)
	clone.free()
	scope.free()
	s.reset()
	host.op.cut_open = true
	_sample(rig, "incision", 2, State.WOUND)
	var rope := Rope.new()
	host.add_child(rope)
	host.op._gut_pulls.append({"rope": rope})
	rope.set_points(PackedVector3Array([Vector3.ZERO, Vector3.UP, Vector3.ZERO]))
	rope.hold_index = 1
	rope.fed_len = rope.max_len
	rope._follow_tip(Vector3.UP, DT, 0.0)
	print("pull tension=", rope.get_pull_tension())
	_sample(rig, "D1", 3, State.PULL | State.EXTRACTED)
	host.op._gut_pulls.clear()
	host.op.cut_open = false
	s.reset()
	rig._drag_active = true
	rig._step_drag(DT)
	_sample(rig, "touch", 1, State.CONTACT)
	rig._drag_target = Vector3.RIGHT * Rig.DRAG_LIMIT
	for i in 60:
		rig._step_drag(DT)
		s.step(DT, rig)
	_sample(rig, "press", 2, State.CONTACT)
	rig._drag_active = false
	var before := s.pain_value
	for i in 120:
		rig._step_drag(DT)
		s.step(DT, rig)
	_sample(rig, "release", 0, 0)
	_check(s.pain_value < before and not s.has_state(State.CONTACT), "release decay")
	s.reset()
	rig.face_expression.fatigue = 0.8
	rig.face_expression.tension = 0.6
	_sample(rig, "tension", 1, State.TENSE)
	_check(s.fatigue > 0.0, "fatigue")
	rig.face_expression.soreness = 0.9
	_sample(rig, "sore", 2, State.SORE)
	host.hp.apply_damage(94.0)
	_sample(rig, "critical", 4, State.CRITICAL)
	s.set_suppression(0.5, 1.0)
	for i in 150:
		s.step(DT, rig)
	_sample(rig, "external", 0, State.UNCONSCIOUS | State.SEDATED)
	s.reset()
	host.fallen = true
	rig.secondary.corpse_mode = true
	_sample(rig, "corpse", 0, State.DEAD | State.RAGDOLL)
	rig.secondary.corpse_mode = false
	host.hp.apply_damage(6.0)
	_sample(rig, "dead", 0, State.DEAD)
	_check(s.death == 1 and s.acute_spike == 0 and s.pain_value == 0, "override")
	s.reset()
	for value in s.snapshot().values():
		_check(value == 0, "reset")
	host.free()


func _initialize() -> void:
	_tiers()
	_body()
	print("v0582_character_sensation_tiers_check: fails=", fails)
	quit(int(fails > 0))
