extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
const Fish := preload("res://scripts/reef_fish_system.gd")
const Spa := Fish.Spa
var fails := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		print("FAIL ",label)


func follows_pose(spa: Spa, v: Spa.Visit, p: Vector3) -> bool:
	var sk := spa.skeleton
	var id := sk.find_bone(v.bone)
	var original := sk.get_bone_pose_position(id)
	var parent := sk.global_transform*sk.get_bone_global_pose(sk.get_bone_parent(id))
	var offset := v.normal*.01
	var probe := Spa.Visit.new()
	probe.site = v.site
	sk.set_bone_pose_position(id,original+parent.basis.inverse()*offset)
	var attached := spa.anchor(probe,p)
	sk.set_bone_pose_position(id,original)
	return attached and probe.skin.distance_to(v.skin+offset)<.0001


func simulate(game,water: Ocean):
	var fish := water.fish
	var body = game._player
	var cam := Camera3D.new()
	game.add_child(cam)
	body.global_position = Vector3(-160,-9,332)
	body.swim.active = true
	body.velocity = Vector3.ZERO
	cam.global_position = body.global_position+Vector3(0,1,6)
	cam.look_at(body.global_position+Vector3.UP)
	fish.tick(water,cam,.04)
	var spa := fish.spa
	var school := fish.schools.back() as Fish.School
	check(fish._place(water,school,body.global_position+Vector3(1.65,1,0),false),"school placed")
	var allowed := ["C_Spine_c"]
	for side in ["L_","R_"]:
		for part in ["Hand","Forearm","UpperArm","Shoulder","Foreleg","Foot"]:
			allowed.append(side+part+"_a")
	for part in Spa.SITES:
		check(part=="C_Spine_c" or ("L_"+part in allowed and "R_"+part in allowed),"no excluded target "+part)
	var seen := {}
	var followed := false
	var touches := 0
	var retreats := 0
	var valid := true
	var surface := true
	for frame in 300:
		water.clock += 1./30.
		fish.tick(water,cam,1./30.)
		if frame==5:
			check(spa.visits.is_empty(),"wait before curiosity")
		valid = valid and spa.visits.size()<=3
		for i in spa.visits:
			var v: Spa.Visit = spa.visits[i]
			seen[v.bone] = true
			valid = valid and v.bone in allowed and v.skin.distance_to(spa.center)>=.32
			if v.stage==Spa.Stage.TOUCH:
				touches += 1
				if not followed and v.bone!="C_Spine_c":
					followed = follows_pose(spa,v,fish.pos[i])
				var nose := fish.pos[i]+fish.vel[i].normalized()*float(Fish.LENGTH[fish.membership[i].kind])*.5
				surface = surface and nose.distance_to(v.skin)<.0001 and absf(nose.distance_to(v.axis)-spa.capsules[v.bone].radius)<.0001
			if v.stage==Spa.Stage.RETREAT and fish.pos[i].distance_to(v.skin)>.24:
				retreats += 1
	print("contacts=",touches," retreat=",retreats," sites=",seen)
	check(valid and not seen.is_empty(),"only exterior whitelist, pelvis excluded and cap respected")
	check(touches>0 and retreats>0 and surface,"mouth on capsule and backs away")
	check(followed,"animated capsule follows pose")
	body.velocity = Vector3.RIGHT*.2
	fish.tick(water,cam,.04)
	check(spa.ready and school.flee==0.,"slow movement safe")
	body.velocity = Vector3.RIGHT*4.
	fish.tick(water,cam,.04)
	check(spa.visits.is_empty() and school.flee>0. and fish.vel[school.first].dot(fish.pos[school.first]-spa.center)>0.,"school flees")
	body.velocity = Vector3.ZERO
	body.get_surgery().cut_open = true
	for frame in 90:
		fish.tick(water,cam,1./30.)
	check(spa.cooldown==0. and not spa.ready and spa.visits.is_empty(),"open wound blocks contact")
	body.get_surgery().cut_open = false
	body.swim.active = false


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
	var water: Ocean = game.get_node("City/OceanWaterSystem")
	var cfg: Node = game.settings
	check(cfg.core_value("graphics_fish_spa") and cfg.core_value("graphics_fish_spa_max")==2. and cfg.core_value("graphics_fish_spa_radius")==3.,"legacy low preset")
	cfg.set_numeric_input_mode(true)
	var edits := {"graphics_fish_spa_radius":4.5,"graphics_fish_spa_max":3.,"graphics_fish_spa_still":.6,"graphics_fish_spa_scare":2.2}
	for key in edits:
		var control: Control = game._hud._core_controls[key]
		check(control.get_meta("numeric_setting",{}).get("key")==key and control.get_node("NumericInputTap").visible,"赋值 "+key)
		game._hud.numeric_input._apply_range(edits[key],control)
	game.get_node("City").show()
	simulate(game,water)
	cfg.set_core_value(false,"graphics_fish_spa")
	cfg.load_cfg()
	check(not cfg.core_value("graphics_fish_spa"),"toggle saved")
	for key in edits:
		check(is_equal_approx(cfg.core_value(key),edits[key]),"reload "+key)
	game.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("gb215_fish_spa_check: fails=",fails)
	quit(int(fails>0))
