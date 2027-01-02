extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Oct := preload("res://scripts/octopus_system.gd")
var fails := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		print("FAIL ",label)


func tip(a: Oct.Animal) -> Vector3:
	return a.rig.global_transform*a.rig.get_bone_global_pose(a.joints[7])*Vector3(0,.05,0)


func behavior(o: Oct, water, sk: Skeleton3D):
	var a := o.animals[0]
	var giant := o.animals.back() as Oct.Animal
	check(a.rig.get_bone_count()==66 and a.joints.size()==64,"rig")
	check(a.rig.find_children("*","MeshInstance3D",true,false).size()==3,"only three LOD meshes")
	for i in 3:
		var m := a.meshes[i]
		var span := m.mesh.get_aabb().size.x
		check(span>=.6 and span<=1. and span*giant.size>=6. and span*giant.size<=10.,"span %d"%i)
		check(m.skin!=null and m.mesh.get_faces().size()/3==[8580,3432,1110][i],"mesh %d"%i)
	var start := a.node.global_position
	for i in 30:
		o.advance(a,water,null,1./60.,0,0.)
	check(a.mode==Oct.Mode.CRAWL and a.node.global_position.distance_to(start)>.04,"crawl")
	a.age = 5.
	for i in 35:
		o.advance(a,water,null,1./60.,0,0.)
	check(a.mode==Oct.Mode.JET and a.node.global_position.y>start.y+.2,"jet")
	o.bind_player(sk)
	print("contacts ",o.contacts.keys())
	check(o.contacts.size()==7,"all regions available")
	var old := sk.global_position
	sk.global_position = start+Vector3.UP
	for key in o.contacts:
		var v: Vector3 = o.contacts[key].point
		check(key in ["L_Forearm_a","R_Forearm_a","L_Foreleg_a","R_Foreleg_a","C_Spine_b","C_Spine_c","C_Head_a"],"allowed")
		check((v.y<.5 or v.y>1.075) and v.distance_to(Vector3(0,1.06,.114))>.115 and (v.y<1.48 or v.z<.02),"excluded "+key)
		var f := o.surface(sk,key)
		a.anchor = key
		o.grip(a,f)
		if "Fore" in key:
			var r := o.radius(key)
			for j in range(3,8):
				var xf := f.affine_inverse()*a.rig.global_transform*a.rig.get_bone_global_pose(a.joints[j])
				var mid := xf*Vector3(0,.025,0)
				var radial := Vector3(mid.x-r,mid.y,0)
				check(absf(radial.length()-r-(.04-.005*j))<.006,"coil radius "+key)
				check(radial.dot(xf.basis.z)>0.,"suckers inward")
			check((f.affine_inverse()*a.rig.global_transform*a.rig.get_bone_global_pose(a.joints[6])).origin.x>r,"wrapped past side")
	a.anchor = ""
	a.mode = Oct.Mode.JET
	check(o.threshold(giant)>o.threshold(a) and giant.size==8.,"giant")
	if o.contacts.has("C_Spine_c"):
		var key := "C_Spine_c"
		var f := o.surface(sk,key)
		a.node.global_position = f.origin-f.basis.x*1.2
		o.advance(a,water,sk,.016,0,0.)
		check(a.mode==Oct.Mode.APPROACH,"detect")
		for i in 90:
			if a.mode==Oct.Mode.HOLD:
				break
			o.advance(a,water,sk,1./60.,0,0.)
		check(a.mode==Oct.Mode.HOLD,"attach")
		if a.mode==Oct.Mode.HOLD:
			var second := a.rig.global_transform*a.rig.get_bone_global_pose(a.joints[15])*Vector3(0,.05,0)
			check(second.distance_to(tip(a))>.08,"second grip")
			check(o.clear_pose(a,sk),"free arms clear")
			var idx := sk.find_bone(a.anchor)
			var before := tip(a)
			var pose := sk.get_bone_pose_position(idx)
			sk.set_bone_pose_position(idx,pose+Vector3.UP*.03)
			o.advance(a,water,sk,.016,0,0.)
			check(tip(a).distance_to(before)>.009,"follow")
			sk.set_bone_pose_position(idx,pose)
			sk.global_position += Vector3.UP*50.
			var eye := o.camera.global_position
			o.camera.global_position = sk.global_position+Vector3.BACK*2.
			o.tick(water,o.camera,.1)
			o.camera.global_position = eye
			check(a.mode==Oct.Mode.HOLD and a.dry>.09 and tip(a).y>before.y+49.,"carry")
			a.dry = 59.95
			o.advance(a,water,sk,.1,0,0.,false)
			check(a.mode==Oct.Mode.DROP,"dry timeout")
			a.age = 2.5
			o.advance(a,water,sk,.1,0,0.,false)
			check(not a.placed,"despawn")
	sk.global_position = Vector3(-1550,-15,1200)
	o.place(giant,water,sk.global_position,6)
	check(giant.placed and o.offshore(water,giant.home),"far spawn")
	var flank := o.surface(sk,"C_Spine_b")
	giant.node.global_position = flank.origin-flank.basis.x*18.
	o.advance(giant,water,sk,.016,0,0.)
	check(giant.mode==Oct.Mode.APPROACH,"long pursuit")
	for i in 600:
		o.advance(giant,water,sk,1./60.,0,0.)
		if giant.mode==Oct.Mode.HOLD:
			break
	check(giant.mode==Oct.Mode.HOLD,"giant wrap")
	var hp: float = o.swimmer.get_hp()
	for i in 40:
		o.advance(giant,water,sk,1./60.,0,0.)
	check(o.clear_pose(giant,sk),"giant clear")
	check(o.swimmer.get_hp()<hp and giant.cooldown>1.,"blunt damage")
	check(o.swimmer.get_health().last_damage.get("hit",Vector3.ZERO).distance_to(flank.origin)<.001,"surface hit")
	hp = o.swimmer.get_hp()
	o.advance(giant,water,sk,.1,0,0.)
	check(o.swimmer.get_hp()==hp,"cooldown")
	o.advance(giant,water,sk,.016,100,0.)
	check(giant.mode==Oct.Mode.FLEE,"shake")
	sk.global_position = old


func run():
	var backup := ConfigFile.new()
	var saved := backup.load(Settings.PATH)==OK
	var old := ConfigFile.new()
	old.set_value("graphics","quality_preset",Settings.Quality.LOW)
	old.save(Settings.PATH)
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 18:
		await physics_frame
	var cfg = game.settings
	check(cfg.core_value("graphics_octopus_count")==1. and cfg.core_value("graphics_octopus_giants")==0.,"migration")
	var water = game.get_node("City/OceanWaterSystem")
	var o: Oct = water.octopus
	var cam := Camera3D.new()
	game.add_child(cam)
	cam.global_position = Vector3(-160,-8,344)
	for tier in 4:
		cfg.apply_quality_preset(tier)
		o.tick(water,cam,.016)
		check(o.animals.size()==[1,3,5,8][tier] and o.animals.all(func(a): return a.placed if a.size==1. else not a.placed),"population %d"%tier)
		check(o.animals.filter(func(a): return a.size>1.).size()==[0,1,1,2][tier],"giants")
	for texture in [o.material.albedo_texture,o.material.normal_texture,o.material.roughness_texture]:
		check(texture.get_size()==Vector2(512,512),"texture size")
	check(o.material.ao_texture==o.material.roughness_texture,"packed AO")
	if o.animals.size()==8:
		behavior(o,water,game._player.get_skeleton())
	cam.global_position = Vector3(-1550,-158,1200)
	o.tick(water,cam,.016)
	if not o.animals.is_empty():
		var deep := o.animals[0]
		check(deep.placed and deep.home.distance_to(cam.global_position)<40.,"offshore recycle")
		deep.age = 2.
		cam.global_position.y = -5.
		o.tick(water,cam,.016)
		check(not deep.node.visible and deep.age==2.,"deep cull without respawn")
	cfg.set_numeric_input_mode(true)
	var edits := {dry=45.,damage=11.,cooldown=3.5,pursuit=29.,count=3.,giants=1.,range=9.,strength=1.5,duration=12.,difficulty=6.,quality=2.}
	for name in edits:
		var key: String = "graphics_octopus_"+name
		var control: Control = game._hud._core_controls.get(key)
		check(control!=null and control.get_node("NumericInputTap").visible,"赋值 "+key)
		if control:
			game._hud.numeric_input._apply_range(edits[name],control)
	cfg.set_core_value(false,"graphics_octopus_enabled")
	o.tick(water,cam,.016)
	check(o.animals.is_empty() and not o.visible,"off")
	cfg.load_cfg()
	for name in edits:
		check(is_equal_approx(cfg.core_value("graphics_octopus_"+name),edits[name]),"reload "+name)
	game.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("gb217_octopus_check: fails=",fails)
	quit(int(fails>0))
