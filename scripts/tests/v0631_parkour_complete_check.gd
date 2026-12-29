extends "res://scripts/tests/v0608_camera_3p_move_check.gd"

var pk
var gaps := [INF,INF]
var errors := {}
var edge_errors := {}
var depth := 4.
var height := 0.
var min_angle := 180.
var max_angle := 0.
var clearance := INF
var relaxed := 0.
var planted := 0
var recovered := 0
var bend_planes := {}
var max_turn := 0.


func joint(sk: Skeleton3D, name: String) -> Vector3:
	return sk.to_global(sk.get_bone_global_pose(sk.find_bone(name)).origin)


func arms() -> void:
	var u: float = pk.elapsed/pk.clips.parkourClimbUp.dur
	if u < .5:
		bend_planes.clear()
		return
	var sk: Skeleton3D = player._loco.skeleton
	var center: Vector3 = (joint(sk,"L_UpperArm_a")+joint(sk,"R_UpperArm_a"))*.5
	for side in ["L","R"]:
		var shoulder := joint(sk,side+"_UpperArm_a")
		var elbow := joint(sk,side+"_Forearm_a")
		var wrist := joint(sk,side+"_Hand_a")
		var angle := rad_to_deg((shoulder-elbow).angle_to(wrist-elbow))
		var plane := (elbow-shoulder).cross(wrist-elbow).normalized()
		if bend_planes.has(side):
			max_turn = maxf(max_turn,rad_to_deg(plane.angle_to(bend_planes[side])))
		bend_planes[side] = plane
		min_angle = minf(min_angle,angle)
		max_angle = maxf(max_angle,angle)
		var outward: Vector3 = pk.forward.cross(Vector3.UP)*(1 if side=="R" else -1)
		for point in [shoulder,elbow,wrist]:
			clearance = minf(clearance,(point-center).dot(outward))
		if u >= .85:
			recovered += 1
			relaxed = maxf(relaxed,rad_to_deg((wrist-shoulder).angle_to(Vector3.DOWN)))
		if pk.plant >= .999:
			planted += 1


func setup(x: float,h: float) -> void:
	depth = .5 if x == 0 else 4.
	height = h
	player.touch_move = Vector2.ZERO
	player.global_position = BASE+Vector3(x,.02,.48)
	player.velocity = Vector3.ZERO
	player.set_facing(0.)
	await _phys(10)
	player.touch_move = Vector2.UP
	player.touch_jump_req = true


func measure() -> void:
	var eye := cam.global_position-BASE
	var mode := int(not player.first_person)
	var gap := INF
	for point in [eye,cam.project_position(Vector2.ZERO,cam.near)-BASE,cam.project_position(Vector2(1280,720),cam.near)-BASE,cam.project_position(Vector2(0,720),cam.near)-BASE,cam.project_position(Vector2(1280,0),cam.near)-BASE]:
		gap = minf(gap,Vector2(maxf(point.z,-depth-point.z),maxf(point.y-height,0.)).max(Vector2.ZERO).length())
	gaps[mode] = minf(gaps[mode],gap)
	if pk.state == "ClimbUp":
		arms()
	if pk.plant < .999 or pk.state == "Roll":
		return
	var sk: Skeleton3D = player._loco.skeleton
	for side in ["L","R"]:
		var hand := sk.to_global(sk.get_bone_global_pose(sk.find_bone(side+"_Hand_a")).origin)
		var edge_error := Vector2(hand.y-BASE.y-height,hand.z).length()*100.
		edge_errors[pk.state] = maxf(edge_errors.get(pk.state,0.),edge_error)
		var error := hand.distance_to(pk.targets[side])*100.
		errors[pk.state] = maxf(errors.get(pk.state,0.),error)


func wait_move(name: String) -> void:
	for i in 60:
		await _phys(1)
		if pk.state == name:
			print("MET ",name," trigger frame ",i+1," y=",player.global_position.y-BASE.y," elapsed=",pk.elapsed)
			return
	_ok(false,"missing "+name+" got "+pk.state+" pos "+str(player.global_position))


func finish_move() -> void:
	for i in 100:
		if pk.state == "":
			break
		measure()
		await _phys(1)
	_ok(pk.state == "" and player.velocity.z < -.5,"exit momentum")


func crossing(x: float,h: float,d: float,action: String,air := false,yaw := 0.,gap := false) -> void:
	await setup(x,h)
	depth = d
	player.set_facing(deg_to_rad(yaw))
	if air:
		player.touch_move = Vector2.ZERO
		player.touch_jump_req = false
		player.global_position = BASE+Vector3(x,h+.02 if gap else .02,2.6 if gap else 1.68)
		await _phys(10)
		player.touch_sprint = true
		player.velocity = Vector3.FORWARD*5.
		player.touch_move = Vector2.UP
		player.touch_jump_req = true
		await _phys(2)
		_ok(pk.state=="" and player.velocity.y>0,"jump before contact")
	await wait_move(action)
	player.touch_sprint = false
	await finish_move()
	await _phys(3)
	print("MET crossing ",action," air=",air," yaw=",yaw," h/d=",h,"/",d," exit=",player.global_position-BASE)
	_ok(player.is_on_floor() and player.global_position.z < (-d-.3 if action=="Vault" else -.3) and absf(player.global_position.y-BASE.y-(0. if action=="Vault" else h))<.03,"supported landing "+str(x))


func _run() -> void:
	root.size = Vector2i(1280,720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	cam = player.get_camera()
	pk = player.parkour
	player.set_play_mode(1)
	main._hud.close_panels()
	if not player.first_person:
		main.run_action("control_view")
	box(Vector3(0,-.5,0),Vector3(100,1,40))
	for row in [[0,.9,.5],[5,1.7,4],[10,2.5,4],[-5,1.7,4],[15,3.1,4],[-15,5,4],[-10,.9,2],[20,.85,.15],[25,.9,1.],[30,1.1,3],[35,1.5,3],[40,1.9,3],[-20,1.3,3],[-25,2.,3],[-30,1.5,3]]:
		box(Vector3(row[0],row[1]*.5,-row[2]*.5),Vector3(3,row[1],row[2]))
	box(Vector3(-30,.75,3.5),Vector3(3,1.5,3.6))
	box(Vector3(20,3.,-.1),Vector3(3,.2,2))
	box(Vector3(-5,3.3,-2),Vector3(3,.2,4))
	_ok(pk.clips.size()==7,"library")
	for clip in pk.clips.values():
		var normalized := true
		for track in clip.bones.values():
			for q in track:
				var rot := Quaternion(q[0],q[1],q[2],q[3])
				normalized = normalized and rot.is_finite() and rot.is_normalized()
		_ok(normalized,"finite normalized rotations")
		_ok(clip.bones.size()==19 and not clip.bones.has("C_Head_a"),"rig")
	await setup(0,.9)
	await wait_move("Vault")
	await finish_move()
	_ok(player.global_position.z < -.8,"far side")
	main.run_action("control_view")
	await setup(0,.9)
	player.touch_jump_req = false
	player._jump_buf = .09
	player.touch_move = Vector2.ZERO
	player.velocity = Vector3.FORWARD*3.
	await wait_move("Vault")
	await finish_move()
	await setup(0,.9)
	player.set_facing(PI*.5)
	player.touch_move = Vector2.RIGHT
	await wait_move("Vault")
	await finish_move()
	_ok(player.global_position.z<-.8,"3P lateral input")
	await crossing(20,.85,.15,"Vault",false,29.)
	await crossing(25,.9,1.,"Vault",false,39.)
	await crossing(0,.9,.5,"Vault",true)
	await crossing(-10,.9,2.,"Mantle")
	await crossing(-20,1.3,3.,"Mantle")
	await crossing(-25,2.,3.,"Mantle")
	await crossing(30,1.1,3.,"Mantle",true)
	await crossing(35,1.5,3.,"Mantle",true)
	await crossing(40,1.9,3.,"Mantle",true)
	await crossing(-30,1.5,3.,"Mantle",true,0.,true)
	await setup(5,1.7)
	await wait_move("Mantle")
	await finish_move()
	await _phys(3)
	_ok(player.is_on_floor() and absf(player.global_position.y-51.7)<.03,"supported")
	await setup(10,2.5)
	await wait_move("HangIdle")
	player.touch_move = Vector2.ZERO
	await _phys(15)
	measure()
	for sign_x in [-1,1]:
		var before: float = player.global_position.x
		player.touch_move = Vector2(sign_x,0)
		for i in 205:
			await _phys(1)
			measure()
		var moved: float = player.global_position.x-before
		print("MET shimmy ",moved)
		_ok(pk.hanging() and moved*sign_x>1.1 and absf(player.global_position.x-10.)<1.3 and pk.state=="HangIdle","edge stop")
	player.touch_move = Vector2.ZERO
	player.touch_crouch_tap()
	await _phys(2)
	_ok(pk.state=="" and pk.cooldown>.49 and player.velocity.y<0,"release")
	player.touch_move = Vector2.UP
	await _phys(25)
	_ok(pk.state=="","no recatch")
	await _phys(20)
	await setup(10,2.5)
	await wait_move("HangIdle")
	await _phys(14)
	player.touch_jump_req = true
	await wait_move("ClimbUp")
	await finish_move()
	_ok(player.global_position.y>52.49,"climb")
	main.run_action("control_view")
	await setup(15,3.1)
	await wait_move("HangIdle")
	player.touch_move = Vector2.ZERO
	await _phys(16)
	player.touch_move = Vector2.UP
	await wait_move("ClimbUp")
	await finish_move()
	_ok(player.global_position.y>53.09,"forward climb at upper limit")
	main.run_action("control_view")
	await setup(-5,1.7)
	var rejected := true
	for i in 50:
		await _phys(1)
		rejected = rejected and pk.state==""
	_ok(rejected,"ceiling")
	await setup(-15,5.)
	var blocked := true
	for i in 50:
		await _phys(1)
		blocked = blocked and pk.state==""
	_ok(blocked,"unbounded wall")
	for stance in ["crouch","prone"]:
		player._stance = stance
		_ok(not pk.allowed(player),stance)
	player._stance = "stand"
	player.swim.active = true
	_ok(not pk.allowed(player),"swim")
	player.swim.active = false
	player.occupancy = "seat"
	_ok(not pk.allowed(player),"seat")
	player.occupancy = ""
	player.global_position = BASE+Vector3(-12.5,4.2,5)
	player.velocity = Vector3.FORWARD*3.
	await wait_move("Roll")
	await finish_move()
	print("MET elbows deg ",min_angle,"..",max_angle," bend plane step deg ",max_turn," clearance ",clearance," relaxed deg ",relaxed," plant/recovery ",planted,"/",recovered)
	_ok(max_turn<90 and min_angle>20 and max_angle<179.9 and clearance>.09 and relaxed<40 and planted>=4 and recovered>=32,"climb anatomy")
	print("MET wrist to geometric edge max cm ",edge_errors)
	print("MET hand max cm ",errors," FP/OTS eye+near clearance m ",gaps)
	for key in ["Vault","Mantle","HangIdle","ShimmyL","ShimmyR","ClimbUp"]:
		_ok(errors.get(key,INF)<3.,key+" IK")
	_ok(gaps.min()>.04 and gaps.max()<INF,"camera")
	print("v0631_parkour_complete_check: fails=",fails)
	quit(int(fails>0))
