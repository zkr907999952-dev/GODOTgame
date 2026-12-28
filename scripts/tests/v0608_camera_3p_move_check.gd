extends "res://scripts/tests/v0472_endoscope_check.gd"

const BASE := Vector3(0, 50, 0)
var cam: Camera3D


func box(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	col.shape.size = size
	body.add_child(col)
	main.add_child(body)
	body.global_position = BASE + pos


func margin() -> float:
	var gap := cam.global_position.z + 5.
	for x in [0, 1280]:
		for y in [0, 720]:
			gap = minf(gap, cam.project_position(Vector2(x,y),cam.near).z + 5.)
	return gap


func _run() -> void:
	root.size = Vector2i(1280,720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	cam = player.get_camera()
	var settings = main.get_node("GameSettings")
	var old_distance: float = settings.ots_distance
	var old_default: bool = settings.default_third_person
	settings.default_third_person = false
	player.set_play_mode(1)
	main._hud.close_panels()
	box(Vector3(0,-.5,0),Vector3(40,1,40))
	box(Vector3(0,2,-5.1),Vector3(20,5,.2))
	player.global_position = BASE
	player.set_facing(0.)
	await _phys(12)
	var speeds := []
	for d in [Vector2.UP, Vector2.UP, Vector2(1,-1), Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
		# 0.4.169：每段从起点重新出发，避免前一段跑到北墙前被挡住导致测速偏低。
		player.touch_move = Vector2.ZERO
		player.velocity = Vector3.ZERO
		player.global_position = BASE
		await _phys(10)
		player.touch_sprint = not speeds.is_empty()
		player.touch_move = d.normalized()
		await _phys(27)
		speeds.append(Vector2(player.velocity.x,player.velocity.z).length())
	print("MET walk forward diagonal left right back ", speeds)
	for i in range(1,6):
		# 0.4.169：前进奔跑 5.80；斜前 ~5.39；横移 4.40；后退 4.00（其他方向不加速）。
		_ok(absf(speeds[i] - [0.,5.80,5.39,4.40,4.40,4.00][i]) < .06 and speeds[i] > speeds[0]*2., "speed %d"%i)
	player.touch_move = Vector2.ZERO
	player.touch_sprint = false
	player.velocity = Vector3.ZERO
	player.global_position = BASE + Vector3(0,0,-5.+player._shape_r()+.001)
	await _phys(6)
	var hidden := 0
	for mesh in player._body.find_children("*","MeshInstance3D",true,false):
		if player._fp_should_hide_mesh(mesh) and not mesh.name.ends_with("_ShadowProxy"):
			hidden += 1
			_ok(mesh.visible and mesh.layers == player.FP_HEAD_LAYER,"head/hair layer")
	_ok(hidden>0,"head and hair meshes")
	var gap := INF
	for yaw in range(-180,181,15):
		player._yaw = deg_to_rad(yaw)
		for pitch in [-85,-45,0,45,85]:
			player._pitch = deg_to_rad(pitch)
			player._fp_pan.x = .5 * signf(sin(player._yaw))
			player._apply_camera()
			gap = minf(gap,margin())
	print("MET FP gap ",gap)
	_ok(gap > 0. and (cam.cull_mask & player.FP_HEAD_LAYER)==0,"FP clearance and head")
	player._fp_pan = Vector3.ZERO
	player.set_facing(PI)
	_ok(main.action_for_key(KEY_J) == "control_view","J mapping")
	main.run_action("control_view")
	print("MET OTS gap ",margin())
	_ok(margin()>0. and (cam.cull_mask & player.FP_HEAD_LAYER)!=0,"OTS wall and head")
	player.global_position = BASE
	player.set_facing(0.)
	var slider := main.find_child("OTSDistance",true,false) as HSlider
	_ok(slider != null,"camera slider")
	if slider:
		for d in [1.4,2.4,4.5]:
			slider.value = d
			await _phys(45)
			print("MET OTS ",cam.position)
			_ok(absf(cam.position.z-d)<.03,"distance")
		slider.value = old_distance
	var pref := main.find_child("DefaultControlView",true,false) as OptionButton
	_ok(pref != null,"default view menu")
	if pref:
		pref.select(1)
		pref.item_selected.emit(1)
		settings.default_third_person = false
		settings.ots_distance = 1.8
		settings.load_cfg()
		_ok(is_equal_approx(settings.ots_distance,old_distance),"persisted distance")
	player.set_play_mode(0)
	player.set_play_mode(1)
	_ok(player.is_control_third_person(),"default")
	settings.default_third_person = old_default
	settings.save_cfg()
	player.set_facing(0.)
	var ws = player.get_weapons()
	ws.select(ws.weapon_ids()[0])
	for i in 6:
		ws.debug_finish_state()
		await process_frame
	var before := cam.position.z
	ws.set_ads(true)
	await _phys(28)
	_ok(main._hud.reticle_mode()=="cross","OTS ADS reticle")
	var target: Vector3 = ws._tp_aim_point(Vector3.FORWARD,player.global_position)
	print("MET ADS ",cam.position," target ",target)
	_ok(cam.position.z < before*.7 and absf(target.z+5.)<.02 and cam.unproject_position(target).distance_to(Vector2(640,360))<1.,"ADS center")
	var bore: Dictionary = ws.debug_bore_aim()
	_ok(bore.ok and bore.miss < .04,"OTS bore convergence")
	var state := [player.global_position,player._yaw,player._pitch,ws.current,ws.ammo.duplicate(),true]
	player.toggle_control_view()
	_ok(player.is_control_first_person(),"return FP")
	player.toggle_control_view()
	_ok(state == [player.global_position,player._yaw,player._pitch,ws.current,ws.ammo,ws.ads],"switch state")
	# ---- 0.4.169 全向奔跑：前进 5.80，横移/后退不变；八向 2D 混合；3P 空手转向移动方向 ----
	ws.set_ads(false)
	ws.holster()
	for i in 6:
		ws.debug_finish_state()
		await process_frame
	_ok(not player.weapon_drawn(),"holstered for loco check")
	var loco = player.get_loco()
	var dirs := {"F":Vector2.UP,"FL":Vector2(-1,-1).normalized(),"L":Vector2.LEFT,"BL":Vector2(-1,1).normalized(),"B":Vector2.DOWN,"BR":Vector2(1,1).normalized(),"R":Vector2.RIGHT,"FR":Vector2(1,-1).normalized()}
	var order := ["F","FL","L","BL","B","BR","R","FR"]
	for fp in [true,false]:
		if player.first_person != fp:
			player.toggle_control_view()
		if not fp:
			ws.select(ws.weapon_ids()[0])
			for i in 6:
				ws.debug_finish_state()
				await process_frame
			_ok(player.weapon_drawn(),"3P armed")
		for d in order:
			player.global_position = BASE
			player.velocity = Vector3.ZERO
			player.set_facing(0.)
			player.touch_move = Vector2.ZERO
			await _phys(20)
			player.touch_sprint = true
			player.touch_move = dirs[d]
			await _phys(50)
			var spd := Vector2(player.velocity.x,player.velocity.z).length()
			var tag: String = ("1P " if fp else "3P armed ") + d
			print("MET 04169 ",tag," speed=",snappedf(spd,0.001)," clip=",loco.current_clip," prim=",loco.blend_primary," sec=",loco.blend_secondary," lat_w=",snappedf(loco.blend_lat_w,0.001)," stride=",snappedf(loco.effective_stride,0.001)," bodyYaw=",snappedf(player._body_logic_yaw,0.01))
			if d == "F":
				_ok(spd > 5.5 and absf(spd-5.8)<.05 and loco.current_clip=="run" and loco.blend_lat_w < .01, tag+" forward sprint")
			elif d in ["L","R"]:
				_ok(spd <= 4.55 and spd > 4.2 and loco.current_clip==("runLeft" if d=="L" else "runRight") and loco.blend_lat_w > .99, tag+" strafe sprint")
			elif d == "B":
				_ok(spd <= 4.15 and spd > 3.8 and loco.current_clip=="runBack" and loco.blend_lat_w < .01, tag+" back sprint")
			else:
				var want_lat: String = "runLeft" if d in ["FL","BL"] else "runRight"
				var want_lon: String = "run" if d in ["FL","FR"] else "runBack"
				_ok(loco.blend_lat_w > .35 and loco.blend_lat_w < .65 and loco.blend_primary==want_lon and loco.blend_secondary==want_lat, tag+" diagonal blend")
				var ls: float = float(loco.clips[want_lon].stride)
				var rs: float = float(loco.clips[want_lat].stride)
				_ok(absf(loco.effective_stride - lerpf(ls,rs,loco.blend_lat_w)) < .001, tag+" blended stride")
				var du: float = fposmod(loco.blend_secondary_u - fposmod(loco.phase,1.0) - (loco.SWING_PHASE[want_lon]-loco.SWING_PHASE[want_lat])/TAU + .5, 1.0) - .5
				_ok(absf(du) < .001, tag+" phase sync")
			_ok(absf(wrapf(player._body_logic_yaw, -PI, PI)) < .02, tag+" body faces camera")
		if not fp:
			ws.holster()
			for i in 6:
				ws.debug_finish_state()
				await process_frame
	player.touch_move = Vector2.ZERO
	player.touch_sprint = false
	# 3P 空手探索
	if player.first_person:
		player.toggle_control_view()
	_ok(player.is_control_third_person() and not player.weapon_drawn(),"3P unarmed")
	var want_yaw := {"F":0.0,"FL":PI*.25,"L":PI*.5,"BL":PI*.75,"B":PI,"BR":-PI*.75,"R":-PI*.5,"FR":-PI*.25}
	for d in order:
		player.global_position = BASE
		player.velocity = Vector3.ZERO
		player.set_facing(0.)
		player.touch_move = Vector2.ZERO
		await _phys(20)
		player.touch_sprint = true
		player.touch_move = dirs[d]
		await _phys(50)
		var spd := Vector2(player.velocity.x,player.velocity.z).length()
		var lv: Vector3 = player._body.global_transform.basis.inverse() * Vector3(player.velocity.x,0,player.velocity.z)
		var fwd_ratio := lv.z / maxf(spd,.01)
		var yaw_err: float = absf(wrapf(player._body_logic_yaw - float(want_yaw[d]), -PI, PI))
		print("MET 04169 3P unarmed ",d," speed=",snappedf(spd,0.001)," clip=",loco.current_clip," fwd_ratio=",snappedf(fwd_ratio,0.001)," bodyYaw=",snappedf(player._body_logic_yaw,0.01)," yawErr=",snappedf(yaw_err,0.001))
		_ok(loco.current_clip=="run" and fwd_ratio > .85 and yaw_err < .05, "3P unarmed "+d+" turns to move and runs forward")
		if d == "F":
			_ok(spd > 5.5, "3P unarmed forward sprint")
		elif d in ["L","R","B"]:
			_ok(spd <= (4.15 if d=="B" else 4.55), "3P unarmed "+d+" keeps directional cap")
	# Reverse under continuous input. Neither reversal nor switching to
	# first person may snap the body through 180 degrees in a single tick.
	player.touch_move = -dirs.FR
	var peak := 0.
	var stayed_forward := true
	for i in 26:
		var previous_yaw: float = player._body_logic_yaw
		await physics_frame
		peak = maxf(peak, absf(angle_difference(previous_yaw, player._body_logic_yaw)))
		stayed_forward = stayed_forward and loco.current_clip == "run"
	_ok(peak < .25 and stayed_forward and absf(angle_difference(player._body_logic_yaw, want_yaw.BL)) < .05, "bounded reverse")
	player.toggle_control_view()
	for i in 26:
		var previous_yaw: float = player._body_logic_yaw
		await physics_frame
		peak = maxf(peak, absf(angle_difference(previous_yaw, player._body_logic_yaw)))
	_ok(peak < .25 and absf(player._body_logic_yaw) < .02, "bounded FP handoff")
	player.toggle_control_view()
	# 中途拔枪：回到面向镜头的八向奔跑
	player.global_position = BASE
	player.velocity = Vector3.ZERO
	player.set_facing(0.)
	player.touch_move = Vector2.LEFT
	player.touch_sprint = true
	await _phys(40)
	ws.select(ws.weapon_ids()[0])
	for i in 6:
		ws.debug_finish_state()
		await process_frame
	await _phys(20)
	print("MET 04169 3P draw while strafing clip=",loco.current_clip," bodyYaw=",snappedf(player._body_logic_yaw,0.01)," lat_w=",loco.blend_lat_w)
	_ok(player.weapon_drawn() and loco.current_clip=="runLeft" and absf(wrapf(player._body_logic_yaw,-PI,PI))<.02,"draw weapon returns to camera-facing strafe")
	ws.set_ads(true)
	await _phys(20)
	_ok(absf(wrapf(player._body_logic_yaw,-PI,PI))<.02,"ADS keeps camera facing")
	ws.set_ads(false)
	ws.holster()
	for i in 6:
		ws.debug_finish_state()
		await process_frame
	player.touch_move = Vector2.ZERO
	player.touch_sprint = false
	for side in [-1., 1.]:
		# Freeze time and cross the forward/back boundary at pure strafe.
		loco.apply_pose(.0001,side,1.,false,true,0.,0.)
		var u: float = loco.blend_secondary_u
		loco.apply_pose(-.0001,side,1.,false,true,0.,0.)
		_ok(absf(wrapf(loco.blend_secondary_u-u,-.5,.5)) < .0001, "continuous strafe phase")
	await main.switch_map("city")
	await _phys(6)
	player.set_play_mode(1)
	if player.first_person:
		player.toggle_control_view()
	player.global_position = Vector3(500,-5.8,100)
	player.velocity = Vector3.ZERO
	player.set_facing(0.)
	await _phys(55)
	var ocean := get_first_node_in_group("ocean_water")
	_ok(player.is_swimming() and not ocean.is_camera_underwater(),"OTS surface")
	player.touch_descend = true
	await _phys(65)
	player.touch_descend = false
	_ok(player.is_underwater_diving() and ocean.is_camera_underwater(),"OTS dive")
	player.toggle_control_view()
	_ok(player.is_underwater_diving() and player.is_control_first_person(),"switch during dive")
	for clip in player.get_loco().clips.values():
		_ok(not clip.bones.has("C_Head_a"),"head track")
	_ok(main.find_children("*","SpotLight3D",true,false).is_empty(),"lights")
	print("v0608_camera_3p_move_check: fails=",fails)
	quit(int(fails>0))
