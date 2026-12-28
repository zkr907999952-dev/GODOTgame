extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const Pads = preload("res://scripts/interaction/finger_pose_solver.gd")
var fails := 0
var flips := 0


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
	var sk: Skeleton3D = p.get_skeleton()
	var rig = c.get_organs()
	var surgery = c.get_surgery()
	var was_locked = p.input_locked
	var mode = rig.interact_mode
	var previous
	for index in [5,4,5,4]:
		if previous:
			menu.toggle()
		menu.choices.get_child(index).pressed.emit()
		for frame in 180:
			await process_frame
			if core.state==Core.State.ACTIVE:
				break
		check(core.state==Core.State.ACTIVE and core.navel!=null,"active")
		if not core.navel:
			break
		var driver = core.navel
		check((driver.dagger!=null)==(index==4),"prop")
		if previous and is_instance_valid(previous.dagger):
			check(not previous.dagger.visible,"switch")
		previous = driver
		var low := INF
		var high := -INF
		var error := 0.
		var delta := 0.
		var peak := 0.
		var lean := 0.
		var start: Vector3
		var elbows := {}
		var support := Vector3.ZERO
		var grip_error := 0.
		var lateral := 0.
		var max_step := 0.
		var last_point := Vector3.INF
		var strokes := 0
		var inside := false
		var holes: int = surgery.bullet_holes
		for frame in 190:
			await physics_frame
			if core.navel!=driver:
				check(false,"interrupted")
				break
			var hit: Dictionary = core.snapshots[1].navel
			var pt: Vector3 = sk.to_global((Pads.pad(sk,"R_Index_c")+Pads.pad(sk,"R_Middle_c"))*.5)
			if index==4:
				var prop: MeshInstance3D = driver.dagger
				check(prop.visible and prop.mesh!=null,"dagger")
				pt = prop.to_global(Vector3.UP*.248)
				grip_error = maxf(grip_error,prop.to_global(Vector3.UP*.052).distance_to(sk.to_global(Pads.pad(sk,"R_Hand_a"))))
				check(grip_error<.017 and prop.global_basis.y.dot(-hit.n)>.999,"grip")
			else:
				for finger in ["R_Index_c","R_Middle_c"]:
					var offset: Vector3 = sk.to_global(Pads.pad(sk,finger))-hit.p
					lateral = maxf(lateral,offset.slide(hit.n).length())
			if last_point.is_finite():
				max_step = maxf(max_step,last_point.distance_to(pt))
			last_point = pt
			var d: float = (hit.p-pt).dot(hit.n)
			low = minf(low,d)
			high = maxf(high,d)
			error = maxf(error,pt.distance_to(driver.goal))
			delta = maxf(delta,hit.p.distance_to(rig.navel_world()))
			if d>0 and not inside:
				strokes += 1
			inside = d>0
			check(surgery.bullet_holes==(1 if index==4 and strokes else holes),"wound count")
			var partner: Skeleton3D = c.get_skeleton()
			for arm in [sk,partner]:
				for side in ["R_","L_"]:
					var elbow: Vector3 = arm.get_bone_global_pose(arm.find_bone(side+"Forearm_a")).origin
					var key: String = str(arm.get_instance_id())+side
					check(pt.is_finite() and elbow.is_finite(),"finite")
					if elbows.has(key) and elbows[key].distance_to(elbow)>.04:
						flips += 1
					elbows[key] = elbow
			support = support.max(Vector3(
				sk.to_global(Pads.pad(sk,"L_Middle_c")).distance_to(core.snapshots[1].waist_r.p),
				partner.to_global(Pads.pad(partner,"L_Hand_a")).distance_to(core.snapshots[0].shoulder_r.p),
				partner.to_global(Pads.pad(partner,"R_Hand_a")).distance_to(core.snapshots[0].shoulder_l.p)))
			if frame==0:
				start = hit.p
			lean = maxf(lean,(hit.p-start).dot(hit.n))
			peak = maxf(peak,rig._skin_mats[0].get_shader_parameter("contact_dir_strength")[0].w)
		print("metrics grip=",grip_error," lateral=",lateral," step=",max_step," support=",support)
		check(support[support.max_axis_index()]<.025 and delta<.01 and max_step<.02 and lateral<.016 and rig.interact_mode==mode,"alignment")
		print("metrics ",index," depth=",low,"..",high," error=",error," anchor=",delta," flips=",flips," lean=",lean," peak=",peak," holes=",surgery.bullet_holes," strokes=",strokes)
		check(low<0 and high>(.1 if index==4 else .028) and strokes>=2 and error<.003 and flips==0,"tracking")
		check(lean>.006 and peak>.005 and core.feedback[1].face._curve>.15,"feedback")
	core.finish()
	for i in 90:
		await process_frame
		if core.state==Core.State.IDLE:
			break
	clean(core,p,c,was_locked)
	check(core.begin("pair_dagger_belly",c),"restart")
	for i in 90:
		await process_frame
	check(core.state==Core.State.ACTIVE,"active abort")
	var prop_before_abort = core.navel.dagger
	core.abort()
	check(not prop_before_abort.visible,"abort hides prop")
	clean(core,p,c,was_locked)
	check(core.begin("pair_finger_navel",c),"finger restart")
	for i in 80:
		await process_frame
	check(core.state==Core.State.ACTIVE and surgery.bullet_holes==1,"finger after puncture")
	core.abort()
	clean(core,p,c,was_locked)
	print("v0614_pair_dagger_navel_check: fails=",fails)
	quit(int(fails>0))


func clean(core,p,c,locked) -> void:
	check(core.state==Core.State.IDLE and not core.navel and core._output.is_empty(),"idle")
	check(p.input_locked==locked and core._host.companion_can_follow(c),"release")
	for actor in [p,c]:
		for mat in actor.get_organs()._skin_mats:
			for key in ["contact_pos_rad","contact_dir_strength"]:
				for value in mat.get_shader_parameter(key):
					check(value==Vector4.ZERO,"contacts")
