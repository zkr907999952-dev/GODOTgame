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
		player.touch_sprint = not speeds.is_empty()
		player.touch_move = d.normalized()
		await _phys(27)
		speeds.append(Vector2(player.velocity.x,player.velocity.z).length())
	print("MET walk forward diagonal left right back ", speeds)
	for i in range(1,6):
		_ok(speeds[i] >= speeds[1] * [0.,1.,.93,.85,.85,.76][i] and speeds[i] > speeds[0]*2., "speed %d"%i)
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
