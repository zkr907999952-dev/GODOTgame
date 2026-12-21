extends "res://tools/verify_tifa_rig.gd"

const Sense := preload("res://scripts/character/character_sensation.gd")
const State := Sense.State
const DT := 1.0 / 60
var face: FaceExpression
var s: Sense
var worst := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _read(key: String) -> float:
	return face.get_blend_shape(key)


func _frames(count: int, dt := DT) -> void:
	for i in count:
		var before := face._applied.duplicate()
		face.update(dt)
		for key in face._applied:
			var v := _read(key)
			_check(is_finite(v) and v >= 0 and v <= 1, key)
			if dt == DT:
				var change := absf(v - before.get(key, 0.0))
				if change > worst:
					worst = change
					print("largest step ", key, " ", worst)


func _show(label: String) -> Vector4:
	var pose := Vector4(_read("browDownLeft"), _read("eyeSquintLeft"), _read("mouthPressLeft"), _read("jawOpen"))
	print(label, " brow/squint/press/jaw=", pose, " blink=", _read("eyeBlinkLeft"), " upper=", _read("mouthUpperUpLeft"))
	return pose


func _state(flag: int, label: String) -> Vector4:
	s.active_special_states = flag
	_frames(90)
	return _show(label)


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	main.spawn_clone()
	var rig = main.get_node("Player").get_organs()
	var clone = main.get_clones()[0].get_organs()
	face = rig.face_expression
	s = rig.sensation
	var other: FaceExpression = clone.face_expression
	_check(other != face and other.sensation == clone.sensation and other.sensation != s, "separate hooks")
	face.micro_enabled = false
	face.secondary.close_l = 0
	face.secondary.close_r = 0
	face.secondary.breath_in = 0.5
	face.secondary.gaze_eye_blend = 0
	face.secondary.debug_blink = 0
	s.reset()
	# 先让场景启动时的眨眼和注视复位，再测感觉引起的帧差。
	face.update(DT)
	_frames(90)
	for hz in [30, 60]:
		s.pain_tier = 4
		s.pain_value = 1
		_frames(hz / 10, 1.0 / hz)
		print(hz, " Hz 100 ms brow=", _read("browDownLeft"))
		_check(absf(_read("browDownLeft") - 0.95 * (1 - exp(-1.7))) < 0.0001, "delta smoothing")
		s.reset()
		_frames(120)
	var previous := Vector4.ZERO
	for tier in 5:
		for i in 60:
			s.step(DT, null, Sense.UP[tier])
			_frames(1)
		var pose := _show("tier %d" % tier)
		if tier == 0:
			_check(pose.length() < 0.001, "relaxed")
		else:
			_check(pose.x > previous.x + 0.15 and pose.y > previous.y + 0.04, "tier contrast")
		if tier == 2:
			_check(pose.z > 0.35, "tight lips")
		if tier >= 3:
			_check(pose.w > previous.w + 0.08 and _read("mouthUpperUpLeft") > 0.18, "grimace")
		previous = pose
	other.update(DT)
	print("clone brow=", other.get_blend_shape("browDownLeft"))
	_check(other.get_blend_shape("browDownLeft") < 0.01 and clone.sensation.pain_tier == 0, "clone unaffected")
	s.reset()
	_frames(120)
	s.pain_tier = 2
	s.pain_value = 0.5
	var base := _state(0, "steady")
	face.set_external_mouth(0.4)
	s.acute_spike = 1
	s.active_special_states = State.SHOCK
	_frames(1)
	var first := _read("eyeBlinkLeft")
	for i in 8:
		s.step(DT, null, 0.5)
		_frames(1)
	var peak := _read("eyeBlinkLeft")
	_show("shock")
	_check(first > 0 and peak > first and peak > 0.35 and _read("jawOpen") >= 0.399, "scope startle")
	face.set_external_mouth(0)
	for i in 120:
		s.step(DT, null, 0.5)
		_frames(1)
	print("blink first/peak/tail=", first, "/", peak, "/", _read("eyeBlinkLeft"))
	_check(_read("eyeBlinkLeft") < 0.002, "spike decays")
	_check(_state(State.LASER, "laser").y > base.y + 0.09, "laser")
	_check(_state(State.PERFORATION, "breach").w > base.w + 0.09, "breach")
	_check(_state(State.SPASM, "spasm").z > base.z + 0.1, "spasm")
	s.pain_value = 0.85
	s.pain_tier = 3
	var pull := _state(State.PULL | State.EXTRACTED, "D1")
	_check(pull.z > 0.4 and pull.w > 0.18 and _read("eyeBlinkLeft") < 0.01, "sustained pull")
	s.reset()
	_frames(100)
	rig._drag_active = true
	for stage in ["tap", "hold", "release"]:
		if stage == "hold":
			rig._drag_target = Vector3.RIGHT * rig.DRAG_LIMIT
		if stage == "release":
			rig._drag_active = false
		for i in (160 if stage == "release" else 60):
			rig._step_drag(DT)
			s.step(DT, rig)
			_frames(1)
		var contact := _show(stage)
		_check(contact.x > 0.1 if stage == "tap" else (contact.x > 0.4 if stage == "hold" else contact.x < 0.01), stage)
	s.reset()
	s.distension = 1
	var full := _state(State.FULL, "full")
	_check(full.w > 0.07 and full.y > 0.1, "full")
	s.distension = 0
	s.fatigue = 1
	var tired := _state(State.EXERTION, "tired")
	_check(_read("eyeBlinkLeft") > 0.25 and tired.w > 0.05 and _read("mouthFrownLeft") > 0.1, "fatigue")
	for level in [0.0, 0.5, 1.0]:
		s.set_suppression(minf(level, 0.5), 1 if level == 1 else 0)
		for i in 150:
			s.step(DT, null, 1)
			_frames(1)
		var suppressed := _show("suppression %s" % level)
		_check(suppressed.x < previous.x * 0.6 if level > 0 else suppressed.x > 0.9, "suppression")
		previous = suppressed
	_check(_read("eyeBlinkLeft") > 0.99 and previous.x < 0.0001, "unconscious")
	for flag in [0, State.DEAD, State.RAGDOLL, -1]:
		s.reset()
		s.pain_tier = 4
		s.pain_value = 1
		s.acute_spike = 1
		_frames(80)
		s.death = 0.5 if flag == 0 else 0.0
		s.active_special_states = maxi(0, flag)
		face.secondary.corpse_mode = flag == -1
		_frames(120)
		var dead := _show("death %d" % flag)
		_check(dead.is_equal_approx(Vector4(0,0,0,0.1)) and is_equal_approx(_read("eyeBlinkLeft"), 0.58), "lifeless")
		face.secondary.corpse_mode = false
	print("max 60 Hz channel step=", worst)
	_check(worst < 0.25, "bounded transitions")
	main.free()
	print("v0583_expression_special_states_check: fails=", fails)
	quit(int(fails > 0))
