extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const Pads = preload("res://scripts/interaction/finger_pose_solver.gd")
const DT := 1./60.
var fails := 0
var jump := 0.
var clips := 0
var gap := INF
var head_gap := INF
var hair_gap := INF
var contact := 0.
var last: Transform3D
var p
var c
var core: Core
var cam: Camera3D


func _init():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL "+label)


func tick() -> float:
	if not p.first_person or core.state==Core.State.IDLE:
		p._process(DT)
	core._process(DT)
	var step := last.origin.distance_to(cam.global_position)
	if step>jump:
		jump = step
		print("peak ",core.interaction_id," ",core.state," ",step)
	var angle := rad_to_deg(last.basis.get_rotation_quaternion().angle_to(cam.global_basis.get_rotation_quaternion()))
	last = cam.global_transform
	if p.first_person and core.state!=Core.State.IDLE:
		var volumes: Array = p._pair_capsules(c.get_skeleton())
		for v in volumes:
			var center := Geometry3D.get_closest_point_to_segment(last.origin,v[0],v[1])
			var d: float = center.distance_to(last.origin)-v[2]
			gap = minf(gap,d)
			if d<.02:
				clips += 1
			if v==volumes[0]:
				head_gap = minf(head_gap,d)
	return angle


func sample_hair():
	var sec = core.receiver.get_secondary()
	var sk: Skeleton3D = sec.skeleton
	var prev: Vector3 = sk.to_global(sec.hair_p[0])
	for i in range(1,sec.hair_names.size()):
		var point := sk.to_global(sk.get_bone_global_pose(sk.find_bone(sec.hair_names[i])).origin)
		var nearest := Geometry3D.get_closest_points_between_segments(prev,point,last.origin,cam.to_global(Vector3.FORWARD*.2))
		hair_gap = minf(hair_gap,nearest[0].distance_to(nearest[1]))
		prev = point


func exercise(id: String, role: String):
	c.global_position = p.global_position+Vector3.RIGHT
	check(core.begin(id,c,role),id)
	for i in 150:
		if core.state==Core.State.ACTIVE:
			break
		tick()
	check(core.state==Core.State.ACTIVE,"active")
	var sk: Skeleton3D = p.get_skeleton()
	var jitter := 0.
	var error := 0.
	for i in 180:
		var angle := tick()
		if i<24:
			continue
		var eyes := sk.to_global((sk.get_bone_global_pose(sk.find_bone("L_Eye")).origin+sk.get_bone_global_pose(sk.find_bone("R_Eye")).origin)*.5)
		error = maxf(error,eyes.distance_to(last.origin))
		jitter = maxf(jitter,angle)
		if id=="mutual_caress_1":
			for j in 2:
				var hand: Skeleton3D = core.surfaces[j].skeleton
				for key in ["nipple_r","pelvis_front"]:
					var pad := hand.to_global(Pads.pad(hand,("L_" if key=="nipple_r" else "R_")+"Middle_c"))
					contact = maxf(contact,pad.distance_to(core.snapshots[1-j][key].p))
		if id=="pair_fisting_1":
			sample_hair()
	print("METRIC ",id," ",role," eye_m=",error," angular_deg=",jitter)
	check(error<.06 and jitter<.75 and is_equal_approx(cam.near,.02),id+role)
	if id=="mutual_caress_1":
		var spacing: float = p.global_position.distance_to(c.global_position)
		var extra := spacing-Vector2(.03276,.39132).length()
		print("METRIC spacing=",spacing," extra=",extra," contact=",contact)
		check(extra>.04 and extra<.06 and contact<.025,"stance")
		var before := cam.global_basis
		p._pair_look(Vector2(20,0),.005)
		var drag := before.get_rotation_quaternion().angle_to(cam.global_basis.get_rotation_quaternion())
		print("METRIC manual_yaw_rad=",drag)
		check(absf(drag-.1)<.002,"drag response")
		core.reset_control()
		for mode in 4:
			var initial := cam.global_position
			if mode<2:
				p.toggle_pair_observe()
			else:
				p.toggle_control_view()
			for frame in 40:
				tick()
			check(p.first_person==(mode%2==1) and initial.distance_to(cam.global_position)>.25,"switch")
	core.finish()
	for frame in 150:
		tick()
		if core.state==Core.State.IDLE:
			break
	check(core.state==Core.State.IDLE,"exit")
	for frame in 40:
		tick()


func run():
	change_scene_to_file("res://scenes/main.tscn")
	for i in 12: await process_frame
	var g = current_scene
	p = g._player
	cam = p._camera
	p.set_first_person(true)
	g._hud.close_panels()
	g.spawn_clone(p.global_position+Vector3.RIGHT)
	c = g.get_clones()[0]
	var sys = g.companion_system
	check(sys.set_companion(c,true),"recruit")
	core = sys.pair_interactions()
	var hud = g._hud
	var touch: bool = hud.touch_ui
	for sc in [hud.pair_menu.choices.get_parent().get_parent(),hud._map_sidebar_list.get_parent().get_parent()]:
		check(sc.get_v_scroll_bar().custom_minimum_size.x==g.get_node("GameSettings").menu_scroll_width,"installed")
		for mode in [true,false]:
			hud.touch_ui = mode
			hud.style_menu_scroll(sc)
			var width: float = sc.get_v_scroll_bar().get_combined_minimum_size().x
			print("METRIC touch=",mode," width=",width)
			check(width>=18 if mode else width>=14,"width")
		hud.touch_ui = touch
		hud.style_menu_scroll(sc)
	for frame in 60: await process_frame
	last = cam.global_transform
	for id in ["mutual_caress_1","pair_stomp_belly","pair_belly_strike_1","pair_belly_strike_2","pair_belly_strike_3","pair_fisting_1"]:
		exercise(id,"actor")
		if id!="pair_fisting_1":
			exercise(id,"receiver")
	# Keep the absolute jump budget for pair motion. The longer DISPLAY
	# flight now takes 12 frames, so verify its entire eased trajectory.
	var pair_jump := jump
	for mode in 2:
		var start := cam.global_position
		var samples: Array[Vector3] = []
		jump = 0.
		if mode==0:
			p.toggle_first_person()
		else:
			p.set_first_person(true)
		for i in 12:
			tick()
			samples.append(cam.global_position)
		check(not p._view_active, "200 ms play mode transition")
		for i in 43:
			tick()
		var error := 0.
		for i in 12:
			var expected := start.lerp(cam.global_position,smoothstep(0.,12.,i+1.))
			error = maxf(error,expected.distance_to(samples[i]))
		print("METRIC display peak_m=",jump," path_error_m=",error)
		check(error<.01, "eased play mode transition")
		check(p.first_person==(mode==1),"play mode")
	print("METRIC clips=",clips," pair_jump=",pair_jump," head_gap=",head_gap," gap=",gap," hair_gap=",hair_gap)
	check(clips==0 and pair_jump<.125 and head_gap>.06 and gap>.06 and hair_gap>.065 and hair_gap<INF,"clearance and transitions")
	print("v0628_camera_smooth_head_1p_check: fails=",fails)
	quit(int(fails>0))
