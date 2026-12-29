extends SceneTree

const DT := 1.0 / 60.0
var fails := 0
var p
var cam: Camera3D


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func transition():
	var start := cam.global_position
	p.toggle_control_view()
	var last := start
	var peak := 0.
	for i in 12:
		p._process(DT)
		peak = maxf(peak, last.distance_to(cam.global_position))
		last = cam.global_position
	var active: bool = p._view_active
	for i in 50:
		p._process(DT)
	var error := last.distance_to(cam.global_position)
	var span := start.distance_to(cam.global_position)
	print("METRIC transition span=",span," residual_200ms=",error," peak=",peak)
	check(not active and error < .01 and span > .3 and peak < .14 * span, "smooth 200ms switch")


func rotation(display: bool):
	var expected: Vector3
	if display:
		p._tp_orbit_pixels(Vector2(160, 65))
		expected = Vector3(-p._tp_elev_goal, p._tp_yaw_goal, 0)
	else:
		p._yaw += .65
		p._pitch = -.19
		expected = Vector3(p._pitch, p._yaw, 0)
	p._process(DT)
	var error := cam.global_basis.get_rotation_quaternion().angle_to(Basis.from_euler(expected).get_rotation_quaternion())
	print("METRIC display=",display," input_rad=",error)
	check(error < .002 and not p._view_active, "immediate rotation")
	for i in 60:
		p._process(DT)


func shadows() -> Dictionary:
	var modes := {}
	for m in p._body.find_children("*","MeshInstance3D",true,false):
		if m.is_visible_in_tree() and m.cast_shadow != 0:
			modes[m.get_instance_id()] = [m.cast_shadow, m.layers & cam.cull_mask]
	return modes


func motion():
	var sec = p.get_secondary()
	var s: Dictionary = sec.breasts._sides[0]
	var modes := shadows()
	var tip: Vector3 = sec.hair_p.back()
	var pos: Vector3 = s.pos
	var face = p.get_face_expression()
	var body_casts := false
	for mesh in p.get_organs().skin_meshes:
		if modes.has(mesh.get_instance_id()) and (mesh.layers & cam.cull_mask) != 0:
			body_casts = true
	var hair := 0.
	var chest := 0.
	var skipped := 0
	var doubles := 0
	var render := -1
	var stable := true
	Engine.max_fps = 30
	await physics_frame
	sec.breasts.debug_kick(Vector3(.1,.15,0))
	for i in 48:
		var frame: int = face._face_frame
		var prev: Vector3 = s.pos
		await physics_frame
		if Engine.get_process_frames() == render:
			doubles += 1
		render = Engine.get_process_frames()
		if face._face_frame == frame or s.prev_pos != prev:
			skipped += 1
		hair = maxf(hair,tip.distance_to(sec.hair_p.back()))
		chest = maxf(chest,pos.distance_to(s.pos))
		tip = sec.hair_p.back()
		pos = s.pos
		stable = stable and modes == shadows()
	Engine.max_fps = 0
	print("METRIC double_ticks=",doubles," missed=",skipped," hair_m=",hair," chest_m=",chest," casters=",modes.size())
	check(doubles > 10 and skipped == 0,"continuous physics")
	check(hair > 0 and hair < .03 and chest > 0 and chest < .012,"secondary spikes")
	check(stable and body_casts and not p._fp_shadow_proxies.is_empty(),"shadow casters")


func run():
	change_scene_to_file("res://scenes/main.tscn")
	for i in 20: await process_frame
	p = current_scene._player
	cam = p._camera
	current_scene._hud.close_panels()
	p.set_first_person(true)
	for i in 45: await process_frame
	await motion()
	await process_frame
	transition()
	var before := cam.global_position.y
	# Reproduce the root lift and compensation written by _try_step_up.
	p.global_position.y += .2
	p._step_smooth += .2
	for i in 12: p._process(DT)
	var rise := cam.global_position.y - before
	print("METRIC stair_200ms=",rise)
	check(absf(rise-.2)<.015,"stair recovery")
	rotation(false)
	transition()
	p.set_first_person(false)
	for i in 60: p._process(DT)
	rotation(true)
	# Wake a distant paused rig while it still has a pending idle sample.
	current_scene.spawn_clone(p.global_position + Vector3.RIGHT)
	var c = current_scene.get_clones()[0]
	c.global_position = cam.global_position + Vector3.RIGHT * 8
	c._offscreen = true
	c._update_lod()
	check(c.loco.pose_paused and c._far and c._simple_hair, "idle LOD")
	c.loco._pose_delta = DT
	c.organs.clone_paired = true
	c.organs.refresh_clone_sleep()
	c._update_lod()
	check(not c.loco.idle_throttle and not c.loco.pose_paused and c.loco._pose_delta == 0., "partner full tick")
	check(not c._far and not c._simple_hair, "partner LOD")
	for mesh in c._shadow_modes:
		check(mesh.cast_shadow == c._shadow_modes[mesh], "partner shadow restored")
	c.organs.clone_paired = false
	c.organs.refresh_clone_sleep()
	pairs(c)
	for clip in p.get_loco().clips.values():
		check(not clip.bones.has("C_Head_a"),"head track")
	check(current_scene.find_children("*","SpotLight3D",true,false).is_empty(),"lights")
	current_scene.queue_free()
	await process_frame
	await map_checks()
	print("v0634_camera_follow_hair_shadow_check: fails=",fails)
	quit(int(fails>0))


func pair_pose(c) -> Array:
	var pose := []
	for participant in [p,c]:
		var sk: Skeleton3D = participant.get_skeleton()
		for bone in ["L_Hand_a","R_Hand_a","C_Hip_a","C_Head_a"]:
			pose.append(sk.get_bone_global_pose(sk.find_bone(bone)))
	return pose


func pairs(c):
	var sys = current_scene.companion_system
	var core = sys.pair_interactions()
	c.global_position = p.global_position+Vector3.RIGHT
	c._update_lod()
	check(core.begin("mutual_caress_1",c),"direct start")
	check(not c.loco.pose_paused and not c.organs.clone_sleeping,"direct wake")
	core.abort()
	check(not sys.is_companion(c) and not c.organs.clone_paired,"direct release")
	check(sys.set_companion(c,true),"recruit")
	for role in ["actor","receiver"]:
		for fp in [true,false]:
			for manual in [false,true]:
				stomp_view(core,c,role,fp,manual)
	for mode in range(1,4):
		strike_pose(core,c,mode)
	check(core.registry.size()==10,"pair count")
	for id in core.registry:
		var peaks := [0.,0.,0.,0.,0.]
		for fp in [true,false]:
			p.set_first_person(fp)
			c.global_position = p.global_position+Vector3.RIGHT
			if not core.begin(id,c):
				check(false,id)
				return
			for participant in [p,c]:
				var loco = participant.get_loco()
				check(loco.pair_render_pose and not loco.idle_throttle and not loco.pose_paused and loco.pose_interval==0.,id+" full pose")
				check(participant.get_hitboxes().paired,id+" hitbox")
			var carry := 0.
			var history := []
			var active := 0
			var overwritten := 0
			for frame in 240:
				var dt := .008 if frame%2==0 else .033
				carry += dt
				var previous := pair_pose(c)
				while carry>=DT:
					p._physics_process(DT)
					c._physics_process(DT)
					if pair_pose(c)!=previous:
						overwritten += 1
					carry -= DT
				p._process(dt)
				c._process(dt)
				core._process(dt)
				if core.state!=core.State.ACTIVE:
					continue
				active += 1
				if active<25:
					continue
				var sample := [cam.global_position]
				for participant in [p,c]:
					var sk: Skeleton3D = participant.get_skeleton()
					for bone in ["L_Hand_a","R_Hand_a","C_Hip_a","C_Head_a"]:
						sample.append(sk.to_global(sk.get_bone_global_pose(sk.find_bone(bone)).origin))
				# Third divided difference for alternating intervals (8,33,8 or 33,8,33 ms).
				if history.size()==3:
					for i in sample.size():
						var v: Vector3 = (sample[i]-history[2][i])/dt
						var u: Vector3 = (history[2][i]-history[1][i])/(.041-dt)
						var w: Vector3 = (history[1][i]-history[0][i])/dt
						var jerk := (v-2.*u+w).length()*6./(.041*(.041+dt))
						var slot: int = (3 if fp else 4) if i==0 else maxi(0,(i-1)%4-1)
						peaks[slot] = maxf(peaks[slot],jerk)
					history.pop_front()
				history.append(sample)
				if active==120:
					break
			check(active==120,id+" active")
			check(overwritten==0,id+" physics overwrites")
			core.abort()
			for participant in [p,c]:
				check(not participant.get_loco().pair_render_pose and not participant.get_hitboxes().paired,id+" release")
		print("JERK ",id," ",peaks)
		# Peak m/s³ across both rigs. Impact clips include the authored
		# contact reversal, so use separate limits from continuous motions.
		var limits := [110,1,80,80,35]
		if id=="pair_dagger_belly":
			limits[0] = 950
		elif id=="pair_finger_navel":
			limits[0] = 260
		if id=="pair_stomp_belly":
			limits = [23000,1100,6500,4200,1100]
		elif id.begins_with("pair_belly_strike"):
			limits = [20000,13000,15500,15500,6500]
		for i in peaks.size():
			check(peaks[i]<limits[i],id+" jerk "+["hand","hip","head","1P","3P"][i])


func joint(sk: Skeleton3D, key: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(sk.find_bone(key)).origin)


func stomp_view(core,c,role,fp,manual):
	p.set_first_person(fp)
	c.global_position = p.global_position+Vector3.RIGHT
	check(core.begin("pair_stomp_belly",c,role),"stomp")
	core.auto_thrust = not manual
	var sk: Skeleton3D = p.get_skeleton()
	var error := 0.
	var gap := INF
	var up := 1.
	var aim := 1.
	var speed := 0.
	var jerk := 0.
	var orbit := INF
	var history := []
	var last := cam.global_basis
	var entry := 0.
	var lowest := 1.
	for i in 225:
		var dt := .008 if i%2==0 else .033
		if manual:
			core.control_depth = -cos(i*.082)
		p._process(dt)
		c._process(dt)
		core._process(dt)
		var basis := cam.global_basis
		var rate := last.get_rotation_quaternion().angle_to(basis.get_rotation_quaternion())/dt
		last = basis
		if core.state==core.State.ENTER:
			entry = maxf(entry,rate)
			lowest = minf(lowest,basis.y.y)
		if core.state!=core.State.ACTIVE or core._elapsed<.22:
			continue
		var pos := cam.global_position
		speed = maxf(speed,rate)
		up = minf(up,basis.y.y)
		var focus: Vector3 = core.stomp.focus(role=="actor") if fp else p._base_origin()+p.pair_focus
		aim = minf(aim,-basis.z.dot(pos.direction_to(focus)))
		if fp:
			error = maxf(error,pos.distance_to((joint(sk,"L_Eye")+joint(sk,"R_Eye"))*.5))
		else:
			orbit = minf(orbit,pos.distance_to(focus))
		# Bound the entire near rectangle by its circumscribed sphere.
		var center := pos-basis.z*cam.near
		var aspect := root.get_visible_rect().size.aspect()
		var radius := cam.near*tan(deg_to_rad(cam.fov)*.5)*sqrt(1.+aspect*aspect)
		if fp:
			# Layer 19 hides the face. The skin discard sphere protects
			# the neck, including the end of its capsule inside the skull.
			for mat in p.get_organs()._skin_mats:
				check(mat.get_shader_parameter("fp_eye_w").distance_to(pos)<.001 and
					mat.get_shader_parameter("fp_clip_r")>sqrt(radius*radius+cam.near*cam.near),"neck clip coverage")
		for v in p._pair_capsules(sk).slice(2 if fp else 0):
			gap = minf(gap,center.distance_to(Geometry3D.get_closest_point_to_segment(center,v[0],v[1]))-v[2]-radius)
		if history.size()==3:
			var diff: Vector3 = (pos-history[2]+history[1]-history[0])/dt-2.*(history[2]-history[1])/(.041-dt)
			jerk = maxf(jerk,diff.length()*6./(.041*(.041+dt)))
			history.pop_front()
		history.append(pos)
	print("STOMP ",role," fp=",fp," manual=",manual," mm=",error*1000," near=",gap," up=",up," aim=",aim," rad/s=",speed," jerk=",jerk," entry=",entry," low=",lowest," orbit=",orbit)
	check(history.size()==3 and gap>0. and error<.0015,"stomp near plane and eyes")
	check(not fp or not cam.get_cull_mask_value(19),"head and hair hidden")
	check(up>.35 and lowest>.25 and aim>(.9 if role=="receiver" else .74),"stomp upright and framed")
	check(speed<2.6 and entry<6.,"stomp rotation")
	check(fp or orbit>1.5,"stomp orbit clearance")
	# The manual sweep advances on each input event even on 8 ms frames.
	var limit := 2300. if manual else 850.
	if fp and role=="actor":
		limit = 11000. if manual else 4200.
	check(jerk<limit,"stomp uneven frame jerk")
	core.reset_control()
	core.abort()


func strike_pose(core,c,mode):
	c.global_position = p.global_position+Vector3.RIGHT
	check(core.begin("pair_belly_strike_"+str(mode),c,"actor"),"strike")
	for i in 3: core._process(.8)
	core.speed = 0.
	var a: Skeleton3D = core.actor.get_skeleton()
	var b: Skeleton3D = core.receiver.get_skeleton()
	var upper := a.find_bone("L_UpperArm_a")
	var collar := a.find_bone("L_Shoulder_a")
	var axis := a.get_bone_rest(a.find_bone("L_Forearm_a")).origin.normalized()
	var angles := Vector3.ZERO
	var grip := 0.
	var folds := []
	var knees := []
	var gap := INF
	var worst := []
	var palm_gap := INF
	var grip_frame := 0
	for i in 201:
		core.phase = (i%100)*.01
		core._process([.0091,.0124,.0112][mode-1])
		var q := a.get_bone_rest(upper).basis.get_rotation_quaternion().inverse()*a.get_bone_pose_rotation(upper)
		var roll := 2.*atan2(absf(Vector3(q.x,q.y,q.z).dot(axis)),absf(q.w))
		angles = angles.max(Vector3(a.get_bone_rest(collar).basis.get_rotation_quaternion().angle_to(a.get_bone_pose_rotation(collar)),roll,q.angle_to(Quaternion.IDENTITY))*180./PI)
		if core.strike.clinch_error>grip:
			grip = core.strike.clinch_error
			grip_frame = i
		for side in ["L_","R_"]:
			var waist: Dictionary = core.snapshots[1].waist_l if side=="L_" else core.snapshots[1].waist_r
			var palm := b.to_global(preload("../interaction/finger_pose_solver.gd").pad(b,side+"Hand_a"))
			palm_gap = minf(palm_gap,(palm-waist.p).dot(waist.n))
		var fold := Vector3.ZERO
		for j in 3:
			var idx := b.find_bone("C_Spine_"+"abc"[j])
			var parent := b.get_bone_global_rest(b.get_bone_parent(idx)).basis
			fold[j] = rad_to_deg((parent*Basis(b.get_bone_pose_rotation(idx))*b.get_bone_global_rest(idx).basis.inverse()).get_euler().x)
		folds.append(fold)
		knees.append(rad_to_deg((joint(b,"L_Foreleg_a")-joint(b,"L_UpperLeg_a")).angle_to(joint(b,"L_Foot_a")-joint(b,"L_Foreleg_a"))))
		var av: Array = p._pair_capsules(a)
		var bv: Array = p._pair_capsules(b)
		for j in [0,1,2,3,7,8,15,16]:
			for k in [0,1,2,3,7,8,15,16]:
				var pts := Geometry3D.get_closest_points_between_segments(av[j][0],av[j][1],bv[k][0],bv[k][1])
				var d: float = pts[0].distance_to(pts[1])-av[j][2]-bv[k][2]
				if d<gap:
					gap = d
					worst = [i,j,k]
	var fold: Vector3 = folds[55]-folds[20]
	var recovery: float = folds[75].distance_to(folds[61].lerp(folds[89],.5))
	var variation: float = folds[55].distance_to(folds[155])
	print("STRIKE ",mode," angles=",angles," grip=",grip," frame=",grip_frame," palm=",palm_gap," gap=",gap," worst=",worst," fold=",fold," knees=",knees[55]-knees[20]," recovery=",recovery," variation=",variation)
	core.abort()
	check(angles.x<36 and angles.y<45 and angles.z<125,"clavicle and humerus")
	check(grip<.025 and gap>=0. and palm_gap>0.,"grip and clearance")
	check(fold[fold.min_axis_index()]>3. and knees[55]-knees[20]>26.,"distributed fold and flexion")
	check(recovery>1. and variation>.5,"uneven recovery and distinct hits")


func map_checks():
	var city = load("res://scenes/maps/city.tscn").instantiate()
	root.add_child(city)
	await physics_frame
	await physics_frame
	var ocean = city.get_node("OceanWaterSystem")
	var model = city.get_node("Model")
	var space: PhysicsDirectSpaceState3D = city.get_world_3d().direct_space_state
	for site in ["AirPort_Border","Airport_Front","AirPort_Track","BusinessDistrictA_Ground",
			"BusinessDistrictB_Ground","BusinessDistrictC_Ground","Harbor","Harbor_Border",
			"Harbor_Container","Island_Ground","Little_Havana_1","Little_Havana_2",
			"Little_Havana_3","Little_Havana_4"]:
		var airport: bool = site.begins_with("Air") or site.begins_with("Harbor")
		var wall = model.find_child(site+("_MAT_Airport_0" if airport else "_MAT_Miami_Ground_0"),true,false)
		var faces: PackedVector3Array = wall.global_transform * wall.mesh.get_faces()
		var count := 0
		for i in range(0,faces.size(),3):
			var a := faces[i]
			var b := faces[i+1]
			var c := faces[i+2]
			if minf(a.y,minf(b.y,c.y)) >= ocean.SEA or maxf(a.y,maxf(b.y,c.y)) <= ocean.SEA:
				continue
			if absf((b-a).cross(c-a).normalized().y) >= .01:
				continue
			count += 1
			for v in [a,b,c]:
				if v.y < ocean.SEA:
					check(v.y <= ocean.get_seabed_height_at(v.x,v.z)+.03,str(site," wall ",v))
		check(count > 0,site+" vertical faces")
	var repairs = city.get_node("PavingRepairs")
	var material: StandardMaterial3D = repairs.get_active_material(0)
	check(material.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL and material.albedo_color.v > .5
		and not material.no_depth_test and repairs.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"lit paving")
	var patch: PackedVector3Array = repairs.mesh.get_faces()
	var normals: PackedVector3Array = repairs.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	check(patch.size()==463*3 and normals.size()==patch.size(),"repair inventory")
	var body = repairs.find_children("*","StaticBody3D",false,false)[0]
	var unique := {}
	for i in range(0,patch.size(),3):
		var a := patch[i]
		var b := patch[i+1]
		var c := patch[i+2]
		check((c-a).cross(b-a).y > 0 and normals[i].y>.99 and normals[i+1].y>.99 and normals[i+2].y>.99,"upward paving")
		var centre := (a+b+c)/3.
		check(not unique.has(centre),"duplicate paving")
		unique[centre] = true
		var query := PhysicsRayQueryParameters3D.create(centre+Vector3.UP*.002,centre-Vector3.UP*.002,1,[body.get_rid()])
		query.hit_back_faces = false
		check(space.intersect_ray(query).is_empty(),str("coplanar paving ",centre))
	# These four instances used to inherit a reflected transform.
	for site in ["1__3","1__6","3__4","5__3"]:
		var grass = model.find_child("Grass_Trees_Version_"+site+"__MAT_Miami_Ground_0",true,false)
		var faces: PackedVector3Array = grass.global_transform * grass.mesh.get_faces()
		var area := 0.
		for i in range(0,faces.size(),3):
			area += (faces[i+2]-faces[i]).cross(faces[i+1]-faces[i]).y*.5
		check(grass.global_basis.determinant()>0 and area>200 and grass.get_active_material(0).albedo_texture!=null,"grass "+site)
	var pool = ocean.city_pools.at(349.5,-238)
	check(pool != null and pool.outline.size()==76 and pool.body.get_node("Water").mesh.get_faces().size()==300,"Hotel D outline")
	for x in [330.,330.6,349.5,361.9,362.5,370.]:
		var pos := Vector3(x,1,-238.45)
		var wet: bool = x>330.27 and x<362.17
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos,pos-Vector3.UP*4,1))
		check(ocean.is_in_water_bounds(x,pos.z)==wet and ocean.raycast_water_surface(pos,pos-Vector3.UP*4).hit==wet,str("water ",x))
		check(hit and hit.normal.y>.9 and (absf(hit.position.y+2.245)<.01 if wet else hit.position.y>0),str("deck or floor ",x))
	city.queue_free()
	await process_frame
