extends SceneTree
## 0.4.114：表情预设、张嘴边界、手部姿态，以及眨眼/注视回归。
var main: Node
var player: Node
var fails := 0
var rig: Skeleton3D
var face: RefCounted


func _initialize() -> void:
	call_deferred("_run")


func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("v0554: OK   ", msg)
	else:
		fails += 1
		push_error("v0554: FAIL " + msg)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	player = main.get_node("Player")
	_ok(player != null, "player booted")
	var fe: RefCounted = player.call("get_face_expression") if player.has_method("get_face_expression") else null
	_ok(fe != null, "FaceExpression attached")
	var sec: RefCounted = player.call("get_secondary") if player.has_method("get_secondary") else null
	_ok(sec != null, "SoftSecondary attached")
	if fe == null or sec == null:
		print("v0554_check: fails=", fails)
		quit(1 if fails else 0)
		return

	var presets: PackedStringArray = fe.call("list_presets")
	for need in ["neutral", "idle_micro", "smile", "frown", "pain", "panic", "pant", "surprise", "blink"]:
		_ok(need in presets, "preset " + need)
	_ok(str(fe.call("preset_label", "smile")) == "微笑", "chinese label smile")

	# Exercise actual HUD signal wiring, including side selection and reset.
	var hud := main.get_node("HUD")
	var selector: OptionButton = hud.get("_expr_side")
	selector.select(2)
	selector.item_selected.emit(2)
	hud.get("_expr_spread").value = 0.72
	hud.get("_expr_curve").value = -0.65
	_ok(is_equal_approx(fe.hand_values("R").y, 0.72) and fe.hand_values("L").y == 0, "HUD right spread isolated")
	_ok(is_equal_approx(fe._curve, -0.65), "HUD curve")
	for control in selector.get_parent().get_parent().get_parent().get_children():
		if control is Button and control.text == "重置表情和手脚":
			control.pressed.emit()
	_ok(selector.selected == 0 and fe._curve == 0 and fe.pose_for_side("both") == "relax", "HUD reset")

	face = fe
	rig = fe.skeleton
	fe.micro_enabled = false
	sec.debug_blink = 0
	sec.update(0.016)
	var head := rig.get_parent().find_child("*Head_0", true, false) as MeshInstance3D
	var mouth := rig.get_parent().find_child("*Mouth_0", true, false) as MeshInstance3D
	var skin := rig.get_parent().find_child("*Skin_0", true, false) as MeshInstance3D
	var hair: MeshInstance3D
	for mesh in rig.get_parent().find_children("*","MeshInstance3D",true,false):
		if mesh != head and mesh.find_blend_shape_by_name("eyeBlinkLeft") >= 0:
			hair = mesh
	if not head or not mouth or not skin or not hair:
		_ok(false, "missing rig meshes")
		print("v0554_check: fails=", fails)
		quit(1)
		return
	var speech := ["jawOpen", "mouthClose", "mouthFunnel", "mouthPucker"]
	for vowel in ["aa", "ee", "ih", "oh", "oo", "fv", "mbp"]:
		speech.append("viseme_" + vowel)
	var eyes := ["browInnerUp", "cheekPuff"]
	var feet := []
	for side in ["Left", "Right"]:
		for action in ["Smile", "Frown", "Press", "Stretch", "UpperUp", "LowerDown"]:
			speech.append("mouth" + action + side)
		for action in ["eyeBlink", "eyeSquint", "eyeWide", "eyeLookDown", "eyeLookUp",
				"browDown", "browOuterUp", "cheekSquint"]:
			eyes.append(action + side)
		for action in ["footToeCurl", "footToeSpread", "footToeUp", "footArch"]:
			feet.append(action + side)
	var strands := eyes.filter(func(key): return not key.begins_with("cheek"))
	for pair in [[head, eyes + speech], [mouth, speech], [skin, feet], [hair, strands]]:
		for key in pair[1]:
			_ok(pair[0].find_blend_shape_by_name(key) >= 0, str(pair[0].name) + key)
	_geometry(head, hair)
	for pair in [["smile","mouthSmileLeft"],["frown","browDownLeft"],["pain","eyeSquintLeft"],
			["panic","mouthUpperUpLeft"],["pant","mouthFunnel"],["surprise","eyeWideLeft"]]:
		fe.set_expression(pair[0])
		_settle()
		_ok(_weight(head,pair[1]) > 0.2, pair[0])
		var upper := _weight(head,"mouthUpperUpLeft")
		_ok(upper < 0.25 and (upper > 0.08 if pair[0] in ["smile","pain","panic","surprise"] else upper < 0.01)
			and is_equal_approx(upper,_weight(mouth,"mouthUpperUpLeft")), pair[0]+" upper lip")
	_ok(_weight(hair,"browInnerUp") > 0.8 and is_equal_approx(_weight(head,"browInnerUp"),_weight(hair,"browInnerUp")), "brow coupling")
	sec.blink_now()
	sec.update(0.03)
	_ok(absf(sec.close_l-sec.close_r)>0.01, "blink stagger")
	var opening: float = sec.blink_dur - sec._closing - 0.022
	_ok(sec._closing >= 0.065 and sec._closing <= 0.085 and opening >= 0.13 and opening <= 0.18, "blink timing")
	sec.update(0.03)
	sec.update(sec._closing - 0.06 + 0.012)
	fe.update(0.036)
	_ok(_weight(hair,"eyeBlinkLeft")>0.99 and is_equal_approx(_weight(hair,"eyeBlinkLeft"),_weight(head,"eyeBlinkLeft")) and _weight(head,"eyeWideLeft")<0.01, "closed lids and lashes")
	sec.debug_blink = 0.2
	sec.eye_open_r = 0.25
	sec.update(0.016)
	fe.clear_expression()
	_settle()
	sec.gaze_eye_pitch = -0.15
	sec.gaze_eye_blend = 1
	fe.set_blend_shape("eyeBlinkLeft",0.4)
	_ok(is_equal_approx(_weight(head,"eyeBlinkLeft"),0.4) and is_equal_approx(_weight(head,"eyeBlinkRight"),0.75), "blink max")
	_ok(_weight(hair,"eyeLookUpLeft")>0.4, "gaze tracking")
	fe.clear_expression()
	fe.set_mouth_open(0.25)
	fe.set_external_mouth(1)
	_ok(_weight(head,"jawOpen")==1 and _weight(mouth,"jawOpen")==1, "external opening immediate")
	fe.set_external_mouth(0)
	_settle()
	_ok(absf(fe.get_blend_shape("jawOpen")-0.25)<0.002, "scope release")
	for id in fe.list_visemes():
		fe.set_viseme(id)
		var peak: float = FaceExpression.VISEME_PEAK[id]
		_ok(is_equal_approx(_weight(head,"viseme_"+id),peak) and is_equal_approx(_weight(mouth,"viseme_"+id),peak)
			and _weight(head,"jawOpen")==0, id)
	fe.set_viseme("p",0.5)
	_ok(fe.get_blend_shape("viseme_mbp")==0.5, "alias")
	fe.clear_visemes()
	_ok(fe.get_blend_shape("viseme_mbp")==0, "clear speech")
	await _speech_page(hud,head,mouth)
	_presence(sec)
	var ankle := rig.find_bone("L_Foot_a")
	var toe := rig.find_bone("R_Toe_a")
	var base := rig.get_bone_pose_rotation(ankle)
	var toe_base := rig.get_bone_pose_rotation(toe)
	for id in fe.list_foot_poses():
		hud.get("_foot_buttons")[id].pressed.emit()
		_settle()
		_ok(fe.debug_state().foot == id and rig.get_bone_pose_rotation(ankle).is_finite(), id)
		if id in ["point","flex","invert","evert"]:
			_ok(not base.is_equal_approx(rig.get_bone_pose_rotation(ankle)), "ankle motion")
		var key: String = {"curl":"ToeCurl","spread":"ToeSpread","flex":"ToeUp","point":"Arch"}.get(id,"")
		if key != "":
			_ok(_weight(skin,"foot"+key+"Left")==1, key)
		fe.clear_foot_pose()
		_ok(base.is_equal_approx(rig.get_bone_pose_rotation(ankle)) and toe_base.is_equal_approx(rig.get_bone_pose_rotation(toe)), "restore clip")
	_ok(fe.list_hand_poses().size()>=9 and fe.list_foot_poses().size()>=7,"pose count")
	for id in fe.list_hand_poses():
		hud.get("_hand_buttons")[id].pressed.emit()
		_settle()
		_ok(fe.pose_for_side("both")==id and _tip("L_Index").is_finite(), id)
		if id == "ok":
			for side in ["L_", "R_"]:
				var gap := _tip(side+"Index").distance_to(_tip(side+"Thumb"))
				_ok(gap>0.006 and gap<0.016, side+" OK pads mm "+str(gap*1000))
	for side in ["L_", "R_"]:
		_check_hand(side)
	fe.set_hand_pose("open")
	_settle()
	var right := _tip("R_Index")
	var left := _tip("L_Index")
	fe.set_hand_controls(0.7,0.2,"L")
	_settle()
	var travel := left.distance_to(_tip("L_Index"))
	_ok(travel>0.03 and travel<0.16 and right.is_equal_approx(_tip("R_Index")), "left fine control isolated")
	fe.right_locked = true
	fe.set_hand_pose("fist")
	_settle()
	_ok(right.is_equal_approx(_tip("R_Index")) and left.distance_to(_tip("L_Index"))>travel, "right lock permits left")
	fe.hand_locked = true
	left = _tip("L_Index")
	fe.clear_hand_pose()
	_settle()
	_ok(left.is_equal_approx(_tip("L_Index")), "full lock")
	print("v0554_check: fails=", fails)
	quit(1 if fails else 0)


func _settle() -> void:
	for i in 25:
		face.update(0.05)


# Remove live locomotion/gaze from the measurement, keeping skeleton rest axes.
func _pose(name: String, anchor: String) -> Transform3D:
	var a := rig.find_bone(anchor)
	return rig.get_bone_global_rest(a) * rig.get_bone_global_pose(a).affine_inverse() * rig.get_bone_global_pose(rig.find_bone(name))


func _weight(mesh: MeshInstance3D, key: String) -> float:
	return mesh.get_blend_shape_value(mesh.find_blend_shape_by_name(key))


func _geometry(head: MeshInstance3D, hair: MeshInstance3D) -> void:
	var points: PackedVector3Array = head.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var jaw: PackedVector3Array = head.mesh.surface_get_blend_shape_arrays(0)[head.find_blend_shape_by_name("jawOpen")][Mesh.ARRAY_VERTEX]
	var peak := 0.0
	var chin := 0.0
	var count := 0
	for i in points.size():
		var p := points[i]
		var delta := jaw[i] - p if head.mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED else jaw[i]
		if p.y > 1.50 and p.y < 1.52 and p.z > 0.08 and absf(p.x)<0.05:
			count += 1
			peak = maxf(peak, delta.length())
		if p.y < 1.46 and p.z > 0.11:
			chin = maxf(chin, -delta.y)
	_ok(count>10 and peak<0.0001 and chin>0.005, "midface peak %f chin %f" % [peak,chin])
	points = hair.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var shapes := hair.mesh.surface_get_blend_shape_arrays(0)
	for side in ["Left","Right"]:
		var blink: PackedVector3Array = shapes[hair.find_blend_shape_by_name("eyeBlink"+side)][Mesh.ARRAY_VERTEX]
		# Phase 1 Eye_0 sphere fit, closest point on each moving lash segment.
		var center := Vector3(0.028185 if side=="Left" else -0.028185,1.5419715,0.09873785)
		var gap := INF
		for i in points.size():
			var d := blink[i] - points[i] if hair.mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED else blink[i]
			if d.length_squared() < 1e-12:
				continue
			var r := points[i] - center
			gap = minf(gap,(r+d*clampf(-r.dot(d)/d.length_squared(),0,1)).length()-0.01706063)
		_ok(is_finite(gap) and gap>=0.000219, side+" lash gap mm "+str(gap*1000))


# No end marker. Estimate the pad 17 mm along the last phalanx.
func _tip(name: String) -> Vector3:
	return _pose(name+"_c",name.left(2)+"Hand_a") * (Vector3.UP * 0.017)


func _check_hand(side: String) -> void:
	face.set_hand_controls(0,0)
	_settle()
	var wrist := _pose(side+"Hand_a",side+"Hand_a").origin
	var center := wrist.lerp(_pose(side+"Middle_a",side+"Hand_a").origin,0.7)
	var palm := Vector3(-0.67 if side=="L_" else 0.67,-0.74,0).normalized()
	var digits := ["Index","Middle","Ring","Pinky","Thumb"]
	var start := {}
	for digit in digits:
		start[digit] = _tip(side+digit)
	face.set_hand_pose("fist")
	_settle()
	for digit in digits:
		var tip := _tip(side+digit)
		var before: Vector3 = start[digit]
		if digit == "Thumb":
			_ok(before.z - tip.z > 0.04, side+" thumb opposes across palm")
		_ok(tip.is_finite() and tip.distance_to(center)<before.distance_to(center) and (tip-before).dot(palm)>0.009,side+digit+" curls into palm")
	face.set_hand_pose("open")
	_settle()
	for i in 3:
		var a: String = digits[i]
		var b: String = digits[i+1]
		_ok(_tip(side+a).z-_tip(side+b).z > start[a].z-start[b].z+0.002,side+a+" spreads")


func _speech_page(hud: Node, head: MeshInstance3D, mouth: MeshInstance3D) -> void:
	var status: Label = hud.get("_speech_status")
	var tabs := status.get_parent().get_parent() as TabContainer
	var buttons: Dictionary = hud.get("_viseme_buttons")
	var play: Button = hud.get("_speech_play")
	var repeat: CheckButton = hud.get("_speech_loop")
	var titles := []
	for i in tabs.get_tab_count():
		titles.append(tabs.get_tab_title(i))
	_ok(titles == ["表情","口型","手部","脚部"],"tab order")
	hud._toggle_panel(hud.PanelId.INTERACT)
	tabs.current_tab = 1
	await _frames(3)
	var panel: Control = hud.get("_panel_interact")
	_ok(status.is_visible_in_tree() and buttons.size()==8 and tabs.size.x <= panel.size.x
		and buttons[""].size.y >= 44 and not play.get_global_rect().intersects(repeat.get_global_rect()), "compact speech page")
	face.clear_expression()
	_settle()
	hud.get("_speech_gain").value = 0.65
	for id in face.list_visemes():
		buttons[id].pressed.emit()
		_ok(is_equal_approx(_weight(head,"viseme_"+id),0.65 * FaceExpression.VISEME_PEAK[id]) and status.text == id, "preview "+id)
	hud.get("_upper_lip").value = 0.8
	_ok(_weight(head,"mouthUpperUpRight") > 0 and _weight(head,"mouthUpperUpRight") < 0.8, "speech lift limited")
	buttons[""].pressed.emit()
	hud.get("_upper_lip").value = 0.8
	_ok(is_equal_approx(_weight(head,"mouthUpperUpLeft"),0.8) and is_equal_approx(_weight(mouth,"mouthUpperUpRight"),0.8), "manual upper lip")
	buttons[""].pressed.emit()
	_ok(_weight(head,"mouthUpperUpLeft")<0.001 and _weight(head,"viseme_mbp")==0,"natural reset")
	play.pressed.emit()
	var labels := []
	var previous := {}
	var peak_step := 0.0
	var pause := 0
	var mixed := 0
	var bounded := true
	for tick in 340:
		face.update(0.01)
		hud._refresh_speech()
		if labels.is_empty() or labels[-1] != status.text:
			labels.append(status.text)
		var total := 0.0
		var active := 0
		for id in face.list_visemes():
			var key: String = "viseme_"+id
			var w := _weight(head,key)
			total += w
			active += int(w > 0.01)
			peak_step = maxf(peak_step,absf(w-previous.get(id,0.0)))
			previous[id] = w
			bounded = bounded and is_equal_approx(w,_weight(mouth,key))
		bounded = bounded and total + _weight(head,"jawOpen") <= 1.0001
		if active > 1:
			mixed += 1
		if "停顿" in status.text and total == 0:
			pause += 1
	var expected := []
	for line in ["1 我 wǒ oo oh","2 是 shì ih ee","3 蒂 dì ih ee","4 法 fǎ fv aa","5 洛 luò oo oh",
			"6 克 kè ih aa","7 哈 hā aa","8 特 tè ih ee","8 ， 停顿 自然","9 请 qǐng ee ih",
			"10 多 duō oo oh","11 指 zhǐ ih","12 教 jiào ee aa oo"]:
		var parts: PackedStringArray = line.split(" ")
		for i in range(3,parts.size()):
			expected.append("%s/12  %s %s · %s" % [parts[0],parts[1],parts[2],parts[i]])
	expected.append("自然")
	_ok(labels == expected and FaceExpression.SENTENCE == "我是蒂法·洛克哈特，请多指教","all syllables / pinyin / visemes "+str(labels))
	_ok(bounded and peak_step < 0.16 and mixed > 100 and pause >= 17,"10 ms peak=%.6f mixed=%d pause=%d" % [peak_step,mixed,pause])
	_ok(face.speech_ms < 0 and play.text == "播放例句" and _weight(head,"viseme_oo")==0,"sentence ends cleanly")
	repeat.button_pressed = true
	play.pressed.emit()
	for i in 35:
		face.update(0.1)
	_ok(face.speech_ms > 0 and "我" in face.speech_label and _weight(head,"viseme_oo")>0.5,"loop")
	play.pressed.emit()
	_ok(face.speech_ms < 0 and status.text == "自然" and _weight(head,"viseme_oo")==0,"stop")
	play.pressed.emit()
	buttons["aa"].pressed.emit()
	_ok(face.speech_ms < 0 and is_equal_approx(_weight(head,"viseme_aa"),0.85),"preview interrupts demo")
	face.set_external_mouth(1)
	_ok(_weight(head,"jawOpen")==1 and _weight(head,"viseme_aa")==0,"scope overrides preview")
	face.set_external_mouth(0)
	repeat.button_pressed = false
	tabs.current_tab = 0
	_ok(_weight(head,"viseme_aa")==0, "tab releases speech")
	hud._close_all_panels()


func _presence(sec: RefCounted) -> void:
	sec._rng.seed = 114
	sec.clear_body_look()
	sec.clear_gaze()
	sec.debug_blink = -1
	sec.blink_enabled = true
	sec.eye_open_r = 1
	sec.blink_now()
	var intervals := {}
	var doubles := 0
	var flutters := 0
	for i in 80:
		while sec.blink_t >= 0:
			sec._update_blink(0.01)
		if sec.next_blink < 0.25:
			doubles += 1
		else:
			intervals[roundi(sec.next_blink*100)] = true
		sec.next_blink = 0
		sec._update_blink(0.01)
		if sec._depth < 0.4:
			flutters += 1
	_ok(intervals.size()>30 and doubles>0 and flutters>0,"blink intervals=%d doubles=%d flutters=%d" % [intervals.size(),doubles,flutters])
	sec.blink_t = -1
	sec._double = false
	sec.next_blink = 30
	var spine: Transform3D = sec._bone_world_xform("C_Spine_c")
	var basis := spine.basis.orthonormalized()
	var origin: Vector3 = sec._bone_world_xform("C_Neck_a").origin + basis.y*0.12
	sec.set_gaze_target(origin + basis.z)
	for i in 90:
		sec._update_gaze(1.0/60)
	var shifted := false
	for i in 12:
		sec._blink_cooldown = 0
		sec.set_gaze_target(origin + basis * Vector3(0.75 if i%2==0 else -0.75,0.12,1))
		sec._update_gaze(0.02)
		if i == 0:
			_ok(sec.gaze_eye_yaw > 0.25 and absf(sec.gaze_head_yaw)+absf(sec.gaze_neck_yaw)<0.04,"eyes lead head")
			var previous := 0.0
			var smooth := true
			for j in 45:
				sec._update_gaze(0.02)
				smooth = smooth and sec.gaze_neck_yaw >= previous and sec.gaze_neck_yaw-previous < 0.05
				previous = sec.gaze_neck_yaw
			_ok(smooth and previous > 0.38 and sec.gaze_head_yaw > 0.11 and sec.gaze_head_pitch < -0.005,"damped head and neck")
		if sec.blink_t >= 0:
			shifted = true
			break
	_ok(shifted, "large gaze shift induces blink")
	var micros := {}
	var drift := false
	var returned := false
	for i in 480:
		sec._update_gaze(1.0/60)
		micros[sec._fixation] = true
		if sec._aversion.length() > 0.05:
			drift = true
		elif drift:
			returned = true
	_ok(micros.size()>8 and returned,"fixation microsaccades and aversion return")
	sec.clear_gaze()
