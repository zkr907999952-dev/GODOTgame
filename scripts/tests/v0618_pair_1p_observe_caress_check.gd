extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const Pads = preload("res://scripts/interaction/finger_pose_solver.gd")
var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails<12:
			push_error("FAIL "+label)


func run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	var p = game._player
	p.set_play_mode(1)
	game._hud.close_panels()
	for i in 5:
		await process_frame
	game.spawn_clone(p.global_position+Vector3.RIGHT)
	for i in 4:
		await process_frame
	var c = game.get_clones()[0]
	var sys = game.companion_system
	check(sys.set_companion(c,true),"recruit")
	var core: Core = sys.pair_interactions()
	var menu = game._hud.pair_menu
	menu.refresh(sys)
	if not p.first_person:
		p.toggle_control_view()
	check(core.registry.size()==7,"seven interactions")
	for id in core.registry:
		for role in ["actor","receiver"]:
			var label: String = id+" "+role
			if not core.begin(id,c,role):
				check(false,label)
				continue
			for tick in 120:
				await physics_frame
				if core.state==Core.State.ACTIVE:
					break
			if core.state!=Core.State.ACTIVE:
				check(false,label+" active")
				quit(1)
				return
			var fb = core.feedback.duplicate()
			var low := INF
			var high := 0.
			var error := 0.
			var clearance := INF
			var recoil := 0.
			# Wait for the idle pair solve before sampling at the next physics boundary.
			# Headless frames can run several physics ticks per idle update.
			for j in 12:
				core.phase = j/12.
				await process_frame
				await physics_frame
				var sk: Skeleton3D = p.get_skeleton()
				var cam: Camera3D = p._camera
				var head := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Head_a"))
				var eye := (bone(sk,"L_Eye")+bone(sk,"R_Eye"))*.5
				var expected: Vector3 = p._clear_pair_eye(eye+head.basis.z.normalized()*.043,head.basis.y.normalized())
				error = maxf(error,expected.distance_to(cam.global_position))
				clearance = minf(clearance,(cam.global_position-bone(sk,"C_Neck_a")).dot(head.basis.y.normalized()))
				check(not cam.get_cull_mask_value(20) and not cam.get_cull_mask_value(19),label+" layers")
				check(p.get_organs()._skin_mats[0].get_shader_parameter("fp_eye_w").distance_to(expected)<.0001,label+" clip")
				for i in 2:
					var response: float = fb[i].face.pair_response
					low = minf(low,response)
					high = maxf(high,response)
					check(fb[i].secondary.breath_boost>.1 and fb[i].secondary.gaze_want,label+" reaction")
					var body: Skeleton3D = core.actors[i].get_skeleton()
					var spine := body.find_bone("C_Spine_d")
					recoil = maxf(recoil,body.get_bone_pose_rotation(spine).angle_to(core._base[i][spine].basis.get_rotation_quaternion()))
					if core.navel or id=="mutual_caress_1":
						standing(core,i)
			check(recoil>.005,label+" recoil")
			print(label," recoil=",recoil," error=",error," neck=",clearance," response=",Vector2(low,high))
			check(error<.0001 and clearance>.09 and high-low>.45,label+" eyes and response")
			check(menu.observe_button.is_visible_in_tree(),label+" button")
			var saved: Vector3 = p._tp_target_goal
			var distance: float = p._tp_dist_goal
			menu.observe_button.pressed.emit()
			check(p.pair_observing and not p.first_person,label+" observe")
			var start: Vector3 = p._camera.global_position
			var yaw: float = p._tp_yaw_goal
			var pan: Vector3 = p._tp_target_goal
			var zoom: float = p._tp_dist_goal
			var touch = game._hud._touch
			var pt := root.get_visible_rect().size*Vector2(.35,.4)
			touch._on_down(44,pt)
			touch._on_drag(44,pt+Vector2(30,0),Vector2(30,0))
			touch._on_down(45,pt+Vector2(150,0))
			touch._on_drag(45,pt+Vector2(210,35),Vector2(60,35))
			touch._on_up(45,pt)
			touch._on_up(44,pt)
			await process_frame
			await physics_frame
			check(yaw!=p._tp_yaw_goal and pan!=p._tp_target_goal and zoom!=p._tp_dist_goal,label+" gestures")
			check(start.distance_to(p._camera.global_position)>.001 and core.state==Core.State.ACTIVE,label+" orbit")
			var drag := InputEventMouseMotion.new()
			drag.relative = Vector2(42,12)
			drag.button_mask = MOUSE_BUTTON_MASK_MIDDLE
			pan = p._tp_target_goal
			p._unhandled_input(drag)
			drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
			yaw = p._tp_yaw_goal
			p._unhandled_input(drag)
			check(pan!=p._tp_target_goal and yaw!=p._tp_yaw_goal and p._should_dolly_wheel(),label+" mouse")
			if role=="actor":
				menu.observe_button.pressed.emit()
			core.abort()
			check(p.first_person and not p.pair_observing and p._tp_target_goal==saved and p._tp_dist_goal==distance,label+" restore")
			for f in fb:
				check(f.face.pair_response==0 and f.secondary.breath_boost==f.saved.boost,label+" reset")
			await process_frame
	print("standing ",metrics)
	print("v0618_pair_1p_observe_caress_check: fails=",fails)
	quit(int(fails>0))


var metrics := {}


func standing(core: Core,i: int) -> void:
	var sk: Skeleton3D = core.actors[i].get_skeleton()
	for side in ["L_","R_"]:
		for suffix in ["Foot_a","Toe_a"]:
			var key: String = side+suffix
			var rest := sk.get_bone_global_rest(sk.find_bone(key))
			var err := absf(bone(sk,key).y-core.actors[i].global_position.y-rest.origin.y)
			measure(core.interaction_id+suffix,err,.006)
	if core.navel:
		return
	for key in ["C_Hip_a","C_Spine_a","C_Spine_b","C_Spine_c"]:
		var idx := sk.find_bone(key)
		measure("waist_deg",rad_to_deg(sk.get_bone_pose_rotation(idx).angle_to(sk.get_bone_rest(idx).basis.get_rotation_quaternion())),10.)
	var side := "R_"
	var hand := bone(sk,side+"Hand_a")
	measure("wrist_deg",rad_to_deg((hand-bone(sk,side+"Forearm_a")).angle_to(bone(sk,side+"Middle_a")-hand)),45.)
	var line := preload("res://scripts/interaction/mutual_caress.gd").canal(core.surfaces[1-i].rig)
	var pad := sk.to_global(Pads.pad(sk,side+"Middle_c"))
	var depth := (pad-line[0]).dot((line[1]-line[0]).normalized())
	measure("external_depth",depth,.001)
	measure("external_range",pad.distance_to(line[0]),.04)


func measure(key: String,value: float,limit: float) -> void:
	metrics[key] = maxf(metrics.get(key,-INF),value)
	check(value<limit,key+" "+str(value))


func bone(sk: Skeleton3D, key: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(sk.find_bone(key)).origin)
