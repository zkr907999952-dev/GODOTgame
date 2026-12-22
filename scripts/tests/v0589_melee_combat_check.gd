extends "res://scripts/tests/v0472_endoscope_check.gd"

const Combat := preload("res://scripts/melee_combat.gd")


func _ok(condition: bool, label: String) -> void:
	if not condition:
		fails += 1
		push_error("v0589 FAIL " + label)


func _assets(loco) -> void:
	_ok(Combat.clips.size() == 7, "clip count")
	var limbs := ["L_Hand","R_Hand","L_Hand","R_Hand","R_Foot","L_Foot","R_Foot"]
	for id in Combat.PUNCH + Combat.KICK:
		var c: Dictionary = Combat.clips[id]
		var e: Dictionary = c.events
		_ok(e.limb == limbs.pop_front() and 0 < e.hit[0] and e.hit[0] < e.hit[1]
			and e.hit[1] < e.cancel[0] and e.cancel[0] < e.cancel[1] and e.cancel[1] <= c.dur, id + " events")
		_ok(c.bones.size() == 19 and not c.bones.has("C_Head_a") and c.hipY.size() == c.n, id)
		for bone in loco.clips.dance1.bones:
			var track: Array = c.bones[bone]
			_ok(track.size() == c.n, bone)
			var prev := Quaternion.IDENTITY
			for i in track.size():
				var v: Array = track[i]
				var q := Quaternion(v[0],v[1],v[2],v[3])
				_ok(absf(q.length()-1) < 0.00001, id + bone)
				if i > 0 and bone == "C_Neck_a":
					_ok(prev.angle_to(q) < deg_to_rad(5), id + " neck")
				prev = q


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	var loco = player.get_loco()
	var m = player.melee
	var face = loco.face_expression
	_assets(loco)
	ui = preload("res://scripts/ui/touch_controls.gd").new()
	main.add_child(ui)
	ui.setup(player,null,main)
	player.set_play_mode(0)
	_ok(not ui.buttons().has("punch"), "display touch")
	_ok(not player.attack(false), "display")
	player.set_play_mode(1)
	player.occupancy = "car"
	_ok(not player.attack(false), "vehicle")
	player.occupancy = ""
	player.get_weapons().current = "test"
	player.get_weapons().state = "ready"
	_ok(ui.buttons().has("fire") and not ui.buttons().has("kick"), "armed touch")
	_ok(not player.attack(true), "armed")
	player.get_weapons().state = "holstered"
	player.get_weapons().current = ""
	_ok(ui.buttons().has("punch") and ui.buttons().has("kick"), "unarmed touch")
	player.active_surgery().active = true
	_ok(not player.attack(false), "surgery")
	player.active_surgery().active = false
	player._interact_held = true
	_ok(not player.attack(true), "drag")
	player._interact_held = false
	var vehicles = main.vehicle_system
	if vehicles.can_toggle():
		_ok(main.action_for_key(KEY_F,"control") == "vehicle_toggle", "vehicle before kick")
	main.vehicle_system = null
	_ok(main.action_for_key(KEY_F,"display") == "focus", "focus")
	_ok(main.action_for_key(KEY_F,"control") == "kick", "kick priority")
	main.vehicle_system = vehicles
	face.set_hand_pose("open",0.6,"L")
	var saved = face.capture_hand_targets()
	loco.set_dance("dance1")
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	player._unhandled_input(click)
	_ok(m.current == "punch_jab_l", "jab")
	_ok(not player.attack(false), "early press")
	_ok(face.pose_for_side("both") == "fist" and loco.dance_override == "", "fist")
	var sk: Skeleton3D = loco.skeleton
	for i in 10:
		loco.apply_pose(1,0,1,false,false,1.0/60,1.65)
		m.tick(loco,1.0/60,true)
	var leg := sk.find_bone("L_UpperLeg_a")
	var arm := sk.find_bone("L_UpperArm_a")
	var before := sk.get_bone_pose_rotation(leg)
	var shoulder := sk.get_bone_pose_rotation(arm)
	m.apply(loco)
	_ok(before == sk.get_bone_pose_rotation(leg) and shoulder != sk.get_bone_pose_rotation(arm), "walk mask")
	for id in ["punch_cross_r","punch_hook_l","punch_uppercut_r","punch_jab_l"]:
		m.tick(loco,Combat.clips[m.current].dur*0.8-m.elapsed,true)
		_ok(player.attack(false) and m.current == id, id)
	m.tick(loco,1,true)
	_ok(saved == face.capture_hand_targets(), "restore")
	m.tick(loco,1,true)
	_ok(player.attack(false) and m.current == "punch_jab_l", "timeout")
	m.tick(loco,1,true)
	for id in Combat.KICK:
		main.run_action("kick")
		_ok(m.current == id and m.kicking, id)
		m.tick(loco,1,true)
	ui._button("kick",true)
	ui._button("kick",false)
	player.touch_move = Vector2.UP
	await _phys(6)
	_ok(m.current == "kick_roundhouse_r" and Vector2(player.velocity.x,player.velocity.z).length() < 0.001, "touch kick locks movement")
	player._interact_held = true
	await _phys(2)
	_ok(m.current == "" and saved == face.capture_hand_targets(), "interrupt")
	main.queue_free()
	await _frames(3)
	print("v0589_melee_combat_check: fails=",fails)
	quit(int(fails > 0))
