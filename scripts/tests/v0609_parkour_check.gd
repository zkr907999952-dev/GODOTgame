extends "res://scripts/tests/v0608_camera_3p_move_check.gd"

var pk
var gaps := [INF,INF]
var errors := {}
var edge_errors := {}
var depth := 4.
var height := 0.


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
	box(Vector3(0,-.5,0),Vector3(40,1,40))
	for row in [[0,.9,.5],[5,1.7,4],[10,2.6,4],[-5,1.7,4],[15,3.1,4],[-15,5,4],[-10,.9,2]]:
		box(Vector3(row[0],row[1]*.5,-row[2]*.5),Vector3(3,row[1],row[2]))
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
	await setup(5,1.7)
	await wait_move("Mantle")
	await finish_move()
	await _phys(3)
	_ok(player.is_on_floor() and absf(player.global_position.y-51.7)<.03,"supported")
	await setup(10,2.6)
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
	await _phys(45)
	await setup(10,2.6)
	await wait_move("HangIdle")
	await _phys(14)
	player.touch_jump_req = true
	await wait_move("ClimbUp")
	await finish_move()
	_ok(player.global_position.y>52.59,"climb")
	await setup(15,3.1)
	await wait_move("HangIdle")
	player.touch_move = Vector2.ZERO
	await _phys(16)
	player.touch_move = Vector2.UP
	await wait_move("ClimbUp")
	await finish_move()
	_ok(player.global_position.y>53.09,"forward climb at upper limit")
	await setup(-5,1.7)
	var rejected := true
	for i in 50:
		await _phys(1)
		rejected = rejected and pk.state==""
	_ok(rejected,"ceiling")
	for x in [-15,-10]:
		await setup(x,5. if x == -15 else .9)
		var blocked := true
		for i in 50:
			await _phys(1)
			blocked = blocked and pk.state==""
		_ok(blocked,"unbounded wall / deep obstacle "+str(x))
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
	print("MET wrist to geometric edge max cm ",edge_errors)
	print("MET hand max cm ",errors," FP/OTS eye+near clearance m ",gaps)
	for key in ["Vault","Mantle","HangIdle","ShimmyL","ShimmyR","ClimbUp"]:
		_ok(errors.get(key,INF)<3.,key+" IK")
	_ok(gaps.min()>.04 and gaps.max()<INF,"camera")
	print("v0609_parkour_check: fails=",fails)
	quit(int(fails>0))
