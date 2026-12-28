extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
const Pads = preload("res://scripts/interaction/finger_pose_solver.gd")
const Data = preload("res://scripts/interaction/contact_data.gd")
var fails := 0
var rebuilds := 0
var errors := []
var history := []
var flips := 0
var last := {}
var jitter := 0.0
var twist_max := 0.0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails<12:
			push_error("FAIL "+label)


func measure(core: Core, index: int, side: String, digit: bool) -> void:
	var sk: Skeleton3D = core.surfaces[index].skeleton
	var key := "chest_r" if side=="L_" else "chest_l"
	var hit: Dictionary = core.snapshots[1-index][key]
	var bone := side+("Index_c" if digit else "Hand_a")
	var tip := sk.to_global(Pads.pad(sk,bone))
	var elbow := sk.get_bone_global_pose(sk.find_bone(side+"Forearm_a")).origin
	var twist := sk.get_bone_pose_rotation(sk.find_bone(side+"ForearmTwist"))
	check(tip.is_finite() and elbow.is_finite() and twist.is_finite(),"finite pose")
	var err := tip.distance_to(hit.p)*1000
	errors.append(err)
	twist_max = maxf(twist_max,twist.get_angle())
	if last.has(index):
		if elbow.distance_to(last[index].elbow)>.08 or twist.angle_to(last[index].twist)>.25:
			flips += 1
		jitter = maxf(jitter,tip.distance_to(last[index].tip))
	last[index] = {"tip":tip,"elbow":elbow,"twist":twist}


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
	core.changed.connect(func(state): history.append(state))
	var mats := []
	var meshes := {}
	for actor in [p,c]:
		var sk: Skeleton3D = actor.get_skeleton()
		for side in ["L_","R_"]:
			var twist := sk.find_bone(side+"ForearmTwist")
			check(twist>=0 and sk.get_bone_parent(twist)==sk.find_bone(side+"Forearm_a"),"twist parent")
		check(Data.PADS.size()==12,"pad count")
		for bone in Data.PADS:
			var offset := Pads.pad(sk,bone).distance_to(sk.get_bone_global_pose(sk.find_bone(bone)).origin)
			check(offset>.009 and offset<.055,"pad "+bone)
		var rig = actor.get_organs()
		for mi in rig.skin_meshes:
			meshes[mi] = mi.mesh
			mi.mesh.changed.connect(func(): rebuilds+=1)
		mats.append(rig._skin_mats[0])
	check(mats[0]!=mats[1],"unique materials")
	var projected := Core.Resolver.outside_capsule(Vector3.ZERO,Vector3.DOWN,Vector3.UP,.12)
	check(is_equal_approx(projected.length(),.12),"capsule center")
	var lights := root.find_children("*","SpotLight3D",true,false).size()
	for cycle in 24:
		var side := "L_" if cycle%2==0 else "R_"
		var region := "chest_r" if side=="L_" else "chest_l"
		var a := {"side":side,"region":region}
		var b := {"side":side,"region":region,"digit":"Index","pose":{"Index":{"curl":.04}}}
		check(core.register("test","test",{"A":[a],"B":[b],"phase_offset":.25,"duration":2.0}),"register")
		history.clear()
		last.clear()
		if not core.begin("test",c):
			check(false,"begin")
			break
		core._process(.24)
		core._process(.24)
		if core.state!=Core.State.ACTIVE:
			check(false,"active "+str(history))
			break
		if cycle==0:
			for resolver in core.surfaces:
				var sk: Skeleton3D = resolver.skeleton
				var all: Dictionary = resolver.snapshot(Data.TRIANGLES.keys())
				check(all.size()==10,"surface count")
				for key in all:
					var hit: Dictionary = all[key]
					var n: Vector3 = sk.global_basis.inverse()*hit.n
					var pos := sk.to_local(hit.p)
					var out := Vector3.BACK
					if key=="upper_back":
						out = Vector3.FORWARD
					elif key.begins_with("waist"):
						out = Vector3.RIGHT if key.ends_with("_l") else Vector3.LEFT
					print(key," ",pos," ",n)
					check(pos.is_finite() and pos.y>.7 and pos.y<1.6 and n.dot(out)>.05,"anchor "+key)
		for frame in (120 if cycle<2 else 5):
			core._process(1.0/60)
			measure(core,0,side,false)
			measure(core,1,side,true)
		for fb in core.feedback:
			fb.flush.flush_contacts()
		var left: PackedVector4Array = mats[0].get_shader_parameter("contact_pos_rad")
		var right: PackedVector4Array = mats[1].get_shader_parameter("contact_pos_rad")
		check(left[0].w>0 and right[0].w>0 and left[0]!=right[0],"isolated "+str([left,right]))
		if cycle%3==0:
			c.global_position += Vector3.RIGHT*3
			core._process(.02)
			c.global_position -= Vector3.RIGHT*3
			check(history==[1,2,3,5,0],"abort")
		else:
			core.finish()
			core._process(.24)
			check(history==[1,2,3,4,0],"exit")
		check(core.actors.is_empty() and core.phase==0 and not p.input_locked and not sys.interacting_with(c),"released")
		for mat in mats:
			for param in ["contact_pos_rad","contact_dir_strength"]:
				for v in mat.get_shader_parameter(param):
					check(v==Vector4.ZERO,"residual "+param)
	# Exercise real process ordering, including SoftLoco, companion physics and frame-end flush.
	var idle: Dictionary = p.get_loco().clips.standIdle
	var pair := {"A":idle,"B":idle,"offset":[0,0,.45],"yaw":PI,"dur":2.0}
	var invalid := pair.duplicate(true)
	invalid.A.bones["C_Head_a"] = invalid.A.bones["C_Neck_a"]
	invalid.A.bones.erase("C_Neck_a")
	check(not core.register("bad","bad",{"clip":invalid}),"reject head track")
	var cfg := {"clip":pair,"phase_offset":.35,"speed":.75,
		"A":[{"side":"L_","region":"chest_r"}],"B":[{"side":"R_","region":"chest_l"}]}
	if core.register("idle","idle",cfg) and core.begin("idle",c):
		core._process(.25)
		core._process(.25)
		check(is_equal_approx(core.phase,.1875),"clock")
		for i in 6:
			await process_frame
		check(core.state==Core.State.ACTIVE,"live session")
		for mat in mats:
			check(mat.get_shader_parameter("contact_pos_rad")[0].w>0,"frame-end flush")
		sys.end_interaction(c,"external")
		check(core.state==Core.State.IDLE and not p.input_locked,"external cleanup")
	else:
		check(false,"clip session")
	for mi in meshes:
		check(mi.mesh==meshes[mi],"mesh identity")
	check(rebuilds==0,"mesh changed")
	check(root.find_children("*","SpotLight3D",true,false).size()==lights and lights==0,"lights")
	errors.sort()
	var p95: float = errors[int(.95*errors.size())] if errors else INF
	print("samples=",errors.size()," p95_mm=",p95," max_mm=",errors.max()," flips=",flips," max_step_mm=",jitter*1000," twist=",twist_max," rebuilds=",rebuilds)
	check(p95<=10 and errors.size()>=700,"contact")
	check(flips==0 and jitter<.002 and twist_max>.01 and twist_max<=.826,"stable")
	print("v0611_pair_interaction_core_check: fails=",fails)
	quit(int(fails>0))
