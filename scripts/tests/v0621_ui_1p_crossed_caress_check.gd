extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const Pads = preload("res://scripts/interaction/finger_pose_solver.gd")
var fails := 0
var gaps := [INF,INF]
var contact := [0.,0.]
var knead := INF
var twist := 0.
var drop := INF
var wrist := [0.,0.]


func _init():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		if fails<16:
			push_error("FAIL "+label)


func ui(g,p,c):
	var hud = g._hud
	var m = hud.pair_menu
	var group := [m.control_button,m.observe_button,m.open_button,m.finish_button,hud._possess_aim_btn,hud._near_companion]
	var touch: bool = hud.touch_ui
	for mode in [true,false]:
		hud.touch_ui = mode
		hud._refresh_possess_aim(0.)
		var boxes := []
		for b in group:
			var rect: Rect2 = b.get_global_rect()
			check(rect.size==group[0].size and rect.size.x<=120 and rect.size.y<=44,"size "+str(rect))
			check(absf(rect.end.x-hud.get_viewport().get_visible_rect().size.x+hud._safe.z+16)<1,"right")
			for box in boxes:
				check(not rect.intersects(box),"overlap")
			boxes.append(rect)
		print("METRIC touch=",mode," size=",group[0].size)
	hud.touch_ui = touch
	g.possession.aimed = c
	p.occupancy = "exam_bed"
	hud._refresh_map_actions()
	var actions := group+[hud._btn_surgery_enter,hud._btn_vagina_enter]
	var before := actions.map(func(b): return b.is_visible_in_tree())
	check(before[4] and before[6] and before[7],"entry setup "+str(before))
	hud.set_overhead(true)
	for b in actions+[m.panel,m.indicator]:
		check(not b.is_visible_in_tree(),b.name)
	hud.set_overhead(false)
	check(before==actions.map(func(b): return b.is_visible_in_tree()),"restore")
	p.occupancy = ""
	g.possession.aimed = null


func arm(core: Core,i: int):
	var sk: Skeleton3D = core.surfaces[i].skeleton
	var response := 0.
	for state in core.feedback[i].secondary.breasts._sides:
		if state.side=="R":
			response = state.knead.length()
	knead = minf(knead,response)
	for j in 2:
		var side: String = ["L_","R_"][j]
		var u := sk.find_bone(side+"UpperArm_a")
		var f := sk.find_bone(side+"Forearm_a")
		var h := sk.find_bone(side+"Hand_a")
		var a := sk.get_bone_global_pose(u)
		var b := sk.get_bone_global_pose(f)
		var hand := sk.get_bone_global_pose(h).origin
		var axis := (b.origin-a.origin).normalized()
		var zero := sk.get_bone_global_pose(sk.get_bone_parent(u))*sk.get_bone_rest(u)
		var rest_dir := (zero.basis*sk.get_bone_rest(f).origin).normalized()
		var swing := Basis(Quaternion(rest_dir,axis))
		twist = maxf(twist,rad_to_deg((swing*zero.basis).get_rotation_quaternion().angle_to(a.basis.get_rotation_quaternion())))
		drop = minf(drop,(sk.global_basis*(a.origin-b.origin)).y)
		var finger := sk.get_bone_global_pose(sk.find_bone(side+"Middle_a")).origin
		wrist[j] = maxf(wrist[j],rad_to_deg((hand-b.origin).angle_to(finger-hand)))
		var pad := sk.to_global(Pads.pad(sk,side+"Middle_c"))
		var hit = core.snapshots[1-i][["nipple_r","pelvis_front"][j]]
		contact[j] = maxf(contact[j],pad.distance_to(hit.p))
		if j==1:
			var line := preload("res://scripts/interaction/mutual_caress.gd").canal(core.surfaces[1-i].rig)
			check(pad.distance_to(line[0])<.04 and (pad-line[0]).dot((line[1]-line[0]).normalized())<.001,"external")


func run():
	change_scene_to_file("res://scenes/main.tscn")
	for i in 12: await process_frame
	var g = current_scene
	var p = g._player
	p.set_first_person(true)
	g._hud.close_panels()
	g.spawn_clone(p.global_position+Vector3.RIGHT)
	var c = g.get_clones()[0]
	var sys = g.companion_system
	check(sys.set_companion(c,true),"recruit")
	var core: Core = sys.pair_interactions()
	ui(g,p,c)
	var combos := 0
	for id in core.registry:
		for role in ["actor","receiver"]:
			c.global_position = p.global_position+Vector3.RIGHT
			if not core.begin(id,c,role):
				check(false,id+role)
				continue
			core._process(.3)
			core._process(2.)
			check(core.state==Core.State.ACTIVE,"active "+id)
			if combos==0:
				var hud = g._hud
				var menu = hud.pair_menu
				hud._refresh_possess_aim(0.)
				menu.toggle()
				for overlay in [menu.panel,menu.indicator]:
					check(overlay.is_visible_in_tree(),"overlay setup")
					hud.set_overhead(true)
					check(not menu.is_visible_in_tree() and not overlay.is_visible_in_tree(),"hide menu")
					hud.set_overhead(false)
					check(overlay.is_visible_in_tree(),"restore overlay")
					if overlay==menu.panel:
						menu.close()
					menu._toggle_control()
			for k in 12:
				core.phase = k/12.
				core._process(.001)
				var cam: Camera3D = p._camera
				check(cam.near<=.025 and (cam.cull_mask & (3<<18))==0,"camera "+id)
				for i in 2:
					for v in p._pair_capsules([p,c][i].get_skeleton()):
						var center := Geometry3D.get_closest_point_to_segment(cam.global_position,v[0],v[1])
						gaps[i] = minf(gaps[i],center.distance_to(cam.global_position)-v[2])
					if id=="mutual_caress_1":
						arm(core,i)
			core.abort()
			check(p._camera.near>.025,"restore near")
			combos += 1
	print("METRIC combos=",combos," gaps=",gaps," contact=",contact," twist=",twist," drop=",drop," wrist=",wrist," knead=",knead)
	check(combos==20 and gaps[0]>.02 and gaps[1]>.06,"clearance")
	check(knead>0 and contact.max()<.025 and twist<=65 and drop>0 and wrist.max()<45,"arms")
	print("v0621_ui_1p_crossed_caress_check: fails=",fails)
	quit(int(fails>0))
