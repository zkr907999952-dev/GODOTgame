extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const Pads = preload("res://scripts/interaction/finger_pose_solver.gd")
var fails := 0
var flips := 0
var last := {}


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
	menu.toggle()
	var labels := []
	for b in menu.choices.get_children():
		labels.append(b.text)
	check(labels==["手淫1","拳交1","拳交2","拳交3","匕首刺腹","手指插脐"],"menu")
	check(not FileAccess.get_file_as_string("res://assets/characters/tifa/pair-clips.json").contains("C_Head_a"),"head")
	if p.first_person:
		p.toggle_control_view()
	var rig = c.get_organs()
	core.changed.connect(func(state):
		if state==Core.State.IDLE:
			clean(rig))
	var saved_entry: Vector3 = rig.tools.anus
	var original := Vector2(p._yaw,p._pitch)
	for index in 4:
		if index:
			menu.toggle()
		menu.choices.get_child(index).pressed.emit()
		for i in 125:
			await process_frame
			if core.state==Core.State.ACTIVE:
				break
		check(core.state==Core.State.ACTIVE,"active "+str(index))
		if core.state!=Core.State.ACTIVE:
			break
		if index==0:
			var before: Vector3 = p._pivot_rot
			var touch = game._hud._touch
			var point := Vector2(350,200)
			touch._on_down(41,point)
			check(touch.fingers[41].role=="look","free touch")
			touch._on_drag(41,point+Vector2(44,-19),Vector2(44,-19))
			touch._on_up(41,point)
			var button: Vector2 = menu.finish_button.get_global_rect().get_center()
			touch._on_down(42,button)
			check(touch.fingers[42].role=="ui","button isolation")
			touch._on_up(42,button)
			var after: Vector3 = p._pivot_rot
			for i in 8:
				await process_frame
			check(after.y!=before.y and after.x!=before.x and after.is_equal_approx(p._pivot_rot),"orbit")
			var wall := StaticBody3D.new()
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(3,3,.12)
			shape.shape = box
			wall.add_child(shape)
			game.add_child(wall)
			wall.global_transform = p._pivot.global_transform.translated_local(Vector3.BACK*1.2)
			for i in 3:
				await process_frame
			check(p._arm_fraction<1. and wall.to_local(p._camera.global_position).z<-.06,"wall")
			wall.queue_free()
			var mouse := InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.pressed = true
			p._unhandled_input(mouse)
			var move := InputEventMouseMotion.new()
			move.button_mask = MOUSE_BUTTON_MASK_LEFT
			move.relative = Vector2(3000,-1000)
			p._unhandled_input(move)
			check(p._pair_angles.y<after.y-TAU and is_equal_approx(p._pair_angles.x,deg_to_rad(70)),"mouse")
			mouse.pressed = false
			p._unhandled_input(mouse)
			await process_frame
			check(p._arm_fraction<1. and p._camera.global_position.y>p.global_position.y,"floor")
			p.toggle_control_view()
			p.touch_look(Vector2(13,80))
			await process_frame
			check(p._pivot_rot.is_equal_approx(p._view_angles(0.)),"first person")
			p.toggle_control_view()
			continue
		check(sys._kind=="pair_fisting_%d" % index,"switch")
		var offset: Array = core._config.clip.offset
		var expected: Vector3 = c.global_position+c.get_skeleton().global_basis*Vector3(offset[0],offset[1],offset[2])
		check(expected.distance_to(p.global_position)<.01,"alignment")
		var low := INF
		var high := 0.
		var bulge := 0.
		var opening := 0.
		var contact := Vector2.ZERO
		last.clear()
		for i in 105:
			await physics_frame
			var f = core.fist
			var sk: Skeleton3D = p.get_skeleton()
			low = minf(low,f.depth)
			high = maxf(high,f.depth)
			contact = contact.max(Vector2(f.error,f.support_error))
			bulge = maxf(bulge,rig.tools.fist_wall_over())
			opening = maxf(opening,rig.fist_deform_debug().colon_open)
			var signal_value: Vector4 = rig._skin_mats[0].get_shader_parameter("fist_bulge")
			check(signal_value.w>0 and absf(signal_value.z-rig.tools.fist_wall_over())<.001,"skin sync")
			var palm := sk.to_global(Pads.pad(sk,"R_Hand_a"))
			check(absf((palm-f.origin).dot(f.axis)+.045-rig.tools.fist_depth)<.003,"sync")
			for side in ["L_","R_"]:
				var elbow := sk.get_bone_global_pose(sk.find_bone(side+"Forearm_a")).origin
				check(elbow.is_finite() and palm.is_finite(),"finite")
				if last.has(side) and last[side].distance_to(elbow)>.08:
					flips+=1
				last[side] = elbow
			if i==10:
				for actor in [p,c]:
					var skeleton = actor.get_skeleton()
					var heights := []
					for bone in ["C_Hip_a","L_Foreleg_a","L_Foot_a","L_Toe_a","L_Hand_a","R_UpperArm_a"]:
						heights.append(skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin).y-p.global_position.y)
					print("heights ",heights)
					check(heights[3]>.005 and heights[3]<.08,"toe height")
					if index>1:
						check(heights[4]>.004 and heights[4]<.09 if actor==c else heights[1]<.10,"support")
		print("metrics ",index," depth ",low,"..",high," bulge ",bulge," open ",opening," errors ",contact," flips ",flips)
		check(high-low>.1 and bulge>0 and opening>0 and flips==0 and contact.length()<.025,"motion")
	core.finish()
	for i in 70:
		await process_frame
	check(core.state==0 and not p.input_locked and Vector2(p._yaw,p._pitch).is_equal_approx(original) and p._pair_return==0.,"restore")
	clean(rig)
	check(absf(c.global_position.y-p.global_position.y)<.1,"ground after release")
	check(core.begin("pair_fisting_1",c),"restart")
	for i in 80:
		await process_frame
	check(core.state==Core.State.ACTIVE and rig.tools.fist_enabled,"abort active")
	core.abort()
	clean(rig)
	check(rig.tools.anus.is_equal_approx(saved_entry),"tool anchor restored")
	rig = p.get_organs()
	var mode = rig.interact_mode
	rig.set_interact_mode("fist")
	rig.tool_set_depth01(.7)
	rig._step_tools(1./60.)
	check(rig.tools.fist_enabled and rig.fist_deform_debug().colon_open>0,"standalone tool")
	rig.set_interact_mode(mode)
	print("v0613_pair_fisting_orbit_check: fails=",fails)
	quit(int(fails>0))


func clean(rig) -> void:
	check(not rig.tools.fist_enabled and rig._rod_reach_s==0 and rig.anus_mix==0 and rig._uter_off==Vector3.ZERO,"reset")
	for mat in rig._skin_mats:
		check(mat.get_shader_parameter("belly_follow")==Vector4.ZERO,"belly reset")
		for point in mat.get_shader_parameter("contact_pos_rad"):
			check(point==Vector4.ZERO,"contact reset")
	for mat in rig._skin_mats+rig._organ_mats:
		check(mat.get_shader_parameter("fist_bulge")==Vector4.ZERO,"uniform")
		check(mat.get_shader_parameter("fist_lean")==Vector2.ZERO,"lean")
		check(mat.get_shader_parameter("anus_p") in [null,Vector4.ZERO],"dilation")
	for mat in rig._organ_mats:
		check(mat.get_shader_parameter("rod_m")[0]==Vector4.ZERO,"rod reset")
