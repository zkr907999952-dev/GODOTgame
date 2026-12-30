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
	menu.toggle()
	await process_frame
	check(menu.player_role=="actor" and "攻" in menu.role_button.text,"default")
	check(menu.role_button.get_parent()==menu.panel.get_child(0) and menu.role_button.get_index()<menu.choices.get_parent().get_parent().get_index(),"fixed header")
	var touch = game._hud._touch
	var point = menu.role_button.get_global_rect().get_center()
	touch._on_down(41,point)
	check(touch.fingers[41].role=="ui","touch isolation")
	touch._on_up(41,point)
	menu.role_button.pressed.emit()
	check(menu.player_role=="receiver" and "受" in menu.role_button.text,"receiver")
	menu.role_button.pressed.emit()
	check(menu.player_role=="actor","actor")
	if not p.first_person:
		p.toggle_control_view()
	# Inspect IDLE before the menu synchronously starts its pending action.
	core.changed.disconnect(menu._changed)
	core.changed.connect(func(state):
		if state==Core.State.IDLE:
			clean(core,p,c))
	core.changed.connect(menu._changed)
	for index in 6:
		for swap in 2:
			if not menu.panel.visible:
				menu.toggle()
			if swap:
				menu.role_button.pressed.emit()
			else:
				menu.choices.get_child(index).pressed.emit()
			check(not menu.panel.visible and core.state!=0,"immediate")
			for i in 180:
				await process_frame
				if core.state==Core.State.ACTIVE:
					break
			var label: String = core.list_interactions()[index].id+" "+menu.player_role
			check(core.state==Core.State.ACTIVE and core.interaction_id==core.list_interactions()[index].id,label)
			if core.state!=Core.State.ACTIVE:
				quit(1)
				return
			var a = p if menu.player_role=="actor" else c
			var b = c if a==p else p
			check(core.actor==a and core.receiver==b,label+" roles")
			var fist := index in [1,2,3]
			check(core.actors==([b,a] if fist else [a,b]),label+" tracks")
			var rig = b.get_organs()
			var peak := 0.
			var mins := PackedFloat32Array([INF,INF,INF,INF,INF,INF])
			var default_look := Vector3.ZERO
			var aim := -1.
			# Sample after the late pair overlay and before physics rewrites locomotion.
			for frame in 76:
				await physics_frame
				if index==0:
					var lead: Skeleton3D = a.get_skeleton()
					var pad := lead.to_global(Pads.pad(lead,"L_Middle_c"))
					check(pad.distance_to(core.snapshots[1].nipple_r.p)<.025,"leading hand")
					for participant in [a,b]:
						var mat = participant.get_organs()._skin_mats[0]
						check(mat.get_shader_parameter("contact_dir_strength")[0].w>0,"mutual contact")
				if fist:
					check(rig._paired_fist and not a.get_organs()._paired_fist and core.fist.error<.025,"arm")
					peak = maxf(peak,rig.fist_deform_debug().colon_open)
				if index>=4:
					check(core.surfaces[1].rig==rig and core.navel.tip.distance_to(core.navel.goal)<.012,"navel target")
					peak = maxf(peak,rig._skin_mats[0].get_shader_parameter("contact_dir_strength")[0].w)
				var cam: Camera3D = p._camera
				var sk: Skeleton3D = p.get_skeleton()
				var pos := cam.global_position
				var eyes := (bone(sk,"L_Eye")+bone(sk,"R_Eye"))*.5
				var head := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Head_a"))
				var neck := bone(sk,"C_Neck_a")
				var chest := bone(sk,"C_Spine_d")
				var values := [(pos-eyes).dot(head.basis.z.normalized()),pos.y-p.global_position.y,
					pos.distance_to(head.origin),pos.distance_to(neck),pos.distance_to(chest),
					pos.distance_to(Geometry3D.get_closest_point_to_segment(pos,neck,chest))]
				for j in values.size():
					mins[j] = minf(mins[j],values[j])
				check(not cam.get_cull_mask_value(20) and (cam.cull_mask & p.FP_HEAD_LAYER)==0,"layers")
				check(pos.distance_to(eyes+head.basis.z.normalized()*.055)<.016,label+" eye anchor")
				var gaze := -cam.global_basis.z
				var depth := maxf(gaze.dot(head.origin-pos),gaze.dot(neck-pos))
				check(cam.near+.001>=depth+p.FP_HEAD_CLEAR,label+" neck clip")
				if frame==20:
					for mesh in c.find_children("*","MeshInstance3D",true,false):
						if mesh.is_visible_in_tree() and mesh.layers == (1 << 19):
							check(mesh.has_meta("organ_group"),label+" hidden "+mesh.name)
					var target := bone(c.get_skeleton(),"C_Head_a")
					if fist:
						target = bone(b.get_skeleton(),"C_Hip_a")
					elif index>=4 and a==p:
						target = bone(b.get_skeleton(),"C_Spine_b")
					default_look = gaze
					check(gaze.dot(target-pos)>cam.near,label+" target beyond near plane")
					aim = default_look.dot((target-pos).normalized())
					print("view ",label," head=",head.basis.z," aim=",(target-pos).normalized()," look=",-cam.global_basis.z," offset=",pos-eyes)
					p.touch_look(Vector2(1400,1500))
				if frame==42:
					check(default_look.dot(-cam.global_basis.z)<.99,label+" free look")
					p.touch_look(Vector2(-2200,-2100))
			print("audit ",label," min=",mins," aim=",aim," peak=",peak)
			check(mins[0]>.035 and mins[1]>.16 and mins[2]>.09 and mins[3]>.1 and mins[4]>.14 and mins[5]>.1,label+" clearance")
			check(aim>.75,label+" aim")
			if index>0:
				check(peak>0,label+" response")
			if index==4:
				check(core.navel.dagger.get_parent()==a and rig.navel_pierced and b.get_surgery().bullet_holes==1,label+" puncture")
			p.toggle_control_view()
			await process_frame
			check(not p.first_person and p._camera.get_cull_mask_value(20)==p._pair_organs_visible,"3P")
			p.toggle_control_view()
			await process_frame
			check(p.first_person and not p._camera.get_cull_mask_value(20),"1P")
	core.finish()
	for i in 90:
		await process_frame
	check(core.state==0 and not p.input_locked and p.pair_partner==null,"exit")
	for id in ["pair_fisting_1","pair_dagger_belly"]:
		check(core.begin(id,c,"receiver"),"restart")
		for i in 90:
			await process_frame
		core.abort()
		check(core.state==0,"abort")
	print("v0615_pair_role_1p_check: fails=",fails)
	quit(int(fails>0))


func bone(sk: Skeleton3D, key: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(sk.find_bone(key)).origin)


func clean(core,p,c) -> void:
	check(p._camera.get_cull_mask_value(20)==p._pair_organs_visible,"exit layer 20")
	check(not core.navel and not core.fist,"drivers")
	for participant in [p,c]:
		var rig = participant.get_organs()
		check(not rig._paired_fist and not rig.tools.fist_enabled and rig.anus_mix==0,"reset")
		for child in participant.get_children():
			if child.name=="PairDagger":
				check(not child.visible and child.is_queued_for_deletion(),"prop")
		for mat in rig._skin_mats:
			var bulge = mat.get_shader_parameter("fist_bulge")
			check(bulge==null or bulge==Vector4.ZERO,"bulge reset")
			for key in ["contact_pos_rad","contact_dir_strength"]:
				for value in mat.get_shader_parameter(key):
					check(value==Vector4.ZERO,"contacts")
