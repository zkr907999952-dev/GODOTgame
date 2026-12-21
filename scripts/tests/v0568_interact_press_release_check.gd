extends "res://tools/verify_tifa_rig.gd"

const DT := 1.0 / 60.0
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")
var rig: OrganRigScript
var breath: SoftSecondary
var face: FaceExpression
var grab: Vector3


func _initialize() -> void:
	_run.call_deferred()


func _step() -> void:
	breath.update(DT)
	rig._step_drag(DT)
	face.update(DT)


func _start() -> void:
	grab = rig._frame.origin
	rig.begin_drag(grab)


func _press(x: float) -> void:
	rig.update_drag(grab + rig._frame.basis.x * x)
	_step()


func _measure(label: String) -> Array[float]:
	var values: Array[float] = [rig.drag_offset_length(), rig._drag_stiffness,
		rig._drag_damping, breath.breath_boost, face._auto.get("mouthFrown", 0.0)]
	print(label, " offset, stiffness, damping, breath, expression = ", values)
	return values


func _release(label: String) -> int:
	rig.end_drag()
	var axis := rig._drag_off.normalized()
	var settle_frame := 0
	var last_offset := rig._drag_off
	var last_velocity := rig._drag_vel
	var last_breath: float = breath.breath_boost
	var last_face: float = face._auto.get("mouthFrown", 0.0)
	var overshoot := 0.0
	var displacement_step := 0.0
	var velocity_step := 0.0
	var breath_step := 0.0
	var expression_step := 0.0
	var rising_cue := false
	for i in 130:
		_step()
		var current_breath: float = breath.breath_boost
		var current_face: float = face._auto.get("mouthFrown", 0.0)
		overshoot = maxf(overshoot, -rig._drag_off.dot(axis))
		displacement_step = maxf(displacement_step, rig._drag_off.distance_to(last_offset))
		velocity_step = maxf(velocity_step, rig._drag_vel.distance_to(last_velocity))
		breath_step = maxf(breath_step, absf(current_breath - last_breath))
		expression_step = maxf(expression_step, absf(current_face - last_face))
		rising_cue = rising_cue or current_breath > last_breath + 0.00001 or current_face > last_face + 0.00001
		if settle_frame == 0 and rig.drag_offset_length() < 0.0001:
			settle_frame = i + 1
		last_offset = rig._drag_off
		last_velocity = rig._drag_vel
		last_breath = current_breath
		last_face = current_face
	_check(overshoot < 0.00005, label + " release does not cross rest")
	_check(displacement_step < 0.012 and velocity_step < 0.40, label + " release has bounded frame-to-frame motion")
	_check(not rising_cue and breath_step < 0.025 and expression_step < 0.008, label + " smooth cue decay")
	_check(settle_frame > 0 and last_breath < 0.0001 and last_face < 0.0001, label + " returns to baseline")
	return settle_frame


func _run() -> void:
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	var player := main.get_node("Player")
	rig = player.get_organs() as OrganRigScript
	var loco: SoftLoco = player.get_loco()
	breath = loco.secondary
	face = loco.face_expression
	face.micro_enabled = false
	face.observe(-1.0, DT)

	_start()
	for i in 6:
		_press(minf((i + 1) * 0.0015, 0.006))
	var light := _measure("light tap")
	var light_settle := _release("light tap")

	_start()
	for i in 12:
		_press(0.04 * (i + 1) / 12.0)
	var slow := _measure("slow drag at 4 cm")
	var slow_speed := rig._drag_speed
	_release("slow drag")

	_start()
	for i in 11:
		_press(0)
	_press(0.04)
	var fast := _measure("fast drag at 4 cm")
	_check(rig._drag_speed > slow_speed * 2.0 and fast[2] > slow[2] * 1.12,
		"fast approach increases damping at matched depth and duration")
	_check(fast[0] < slow[0] and fast[3] > light[3] and fast[4] > light[4]
		and absf(fast[3] - slow[3]) > 0.01 and absf(fast[4] - slow[4]) > 0.002,
		"fast drag has a distinct displacement and reaction")
	_release("moving release")

	_start()
	_press(0.13)
	var brief_stiffness := rig._drag_stiffness
	_release("brief deep press")

	_start()
	var max_offset := 0.0
	for i in 75:
		_press(minf((i + 1) * 0.002, 0.13))
		max_offset = maxf(max_offset, rig.drag_offset_length())
	var deep := _measure("deep hold")
	_check(max_offset <= 0.080001 and deep[0] > 0.075, "offset stays within 8 cm under excess input")
	_check(deep[0] > light[0] * 5.0 and deep[1] > light[1] * 1.4 and deep[2] > light[2] * 1.35,
		"deep sustained press stiffens and damps")
	_check(deep[1] > brief_stiffness * 1.08, "a hold stiffens further at the same depth")
	for i in range(3, 5):
		_check(deep[i] > fast[i] * 1.5 and deep[i] > light[i] * 3.0, "deep hold sustains stronger character cues")
	var deep_settle := _release("deep hold")
	_check(deep_settle > light_settle, "deep press recoils more slowly")

	_start()
	rig.end_drag()
	_step()
	_check(breath.breath_boost > 0.0 and face._auto.get("mouthFrown", 0.0) > 0.0,
		"press and release between steps still register a subtle tap")

	_start()
	breath.set_breath_boost(0.9)
	rig._step_drag(DT)
	_check(is_equal_approx(breath.breath_boost, 0.9), "press preserves higher breath boost")
	rig.end_drag()

	var rod := BallRodTool.new()
	_check(rod._clamp_tilts(PI, PI).is_equal_approx(Vector2(deg_to_rad(55), deg_to_rad(10))),
		"rod anterior and right limits")
	_check(rod._clamp_tilts(-PI, -PI).is_equal_approx(Vector2(deg_to_rad(-10), deg_to_rad(-10))),
		"rod posterior and left limits")
	rod.free()
	main.free()
	print("v0568_interact_press_release_check: fails=", fails)
	quit(int(fails > 0))
