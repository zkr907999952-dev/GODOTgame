extends SceneTree

var fails := 0
var strokes := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL "+label)

func ticks(count: int):
	for i in count:
		await physics_frame

func run():
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await ticks(25)
	await game.switch_map("city")
	await ticks(6)
	var p = game._player
	var o = get_first_node_in_group("ocean_water")
	p.set_play_mode(1)
	game._hud.close_panels()
	var pools = o.city_pools.basins
	check(pools.size()==17,"inventory")
	var originals = o.get_node("../Model").find_children("*_MAT_Water_reflection_*","MeshInstance3D",true,false)
	check(originals.size()==15,"source inventory")
	for m in originals:
		check(m.mesh==null and m.find_children("*","StaticBody3D",true,false).is_empty(),m.name)
	var space = o.get_world_3d().direct_space_state
	for b in pools:
		var label = b.body.name
		var organic: bool = label.begins_with("HotelD_")
		var solid = o.get_node("../Model").find_child("Hotel_D_Extra_*",true,false) if organic else b.body
		var collider = solid.find_children("*","StaticBody3D",false,false)[0] if organic else b.body
		check(b.depth>=1.6 and b.body.find_children("*","CollisionShape3D",false,false).size()==(0 if organic else 5),label)
		check(b.body.get_node("Water").material_override.shader == preload("res://shaders/pool_water.gdshader"),label)
		var center: Vector3 = b.frame.origin
		check(not o.is_point_underwater(center-Vector3.UP*(b.depth+.2)),label)
		check(is_equal_approx(o.get_water_height_at(center),center.y),"stable level")
		check(is_equal_approx(o.get_seabed_height_at(center.x,center.z),center.y-b.depth),"floor query")
		for direction in [Vector3.RIGHT,Vector3.LEFT,Vector3.BACK,Vector3.FORWARD]:
			var start := center-Vector3.UP*.7
			var end: Vector3 = start+b.frame.basis*(direction*(b.half+Vector3.ONE))
			var wall = space.intersect_ray(PhysicsRayQueryParameters3D.create(start,end,1))
			check(wall and wall.collider==collider,str(label," wall ",direction))
		var shot = o.raycast_water_surface(center+Vector3.UP*3,center-Vector3.UP*4)
		check(shot.hit and shot.position.distance_to(center)<.001,label)
		for x in [-.92,0.,.92]:
			for z in [-.92,0.,.92]:
				var pos: Vector3 = b.frame*(b.half*Vector3(x,0,z)*(0.27 if organic else 1.))
				var hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(pos+Vector3.UP*.48,pos-Vector3.UP*3,1))
				check(hit and hit.collider==collider and absf(hit.position.y-center.y+b.depth)<.01,str(label," floor ",x," ",z," ",hit.get("position")))
	o.stroke_entry.connect(func(actor,_side,_point):
		if actor == p:
			strokes += 1)
	for i in pools.size():
		var b = pools[i]
		p._yaw = -PI/2+b.frame.basis.get_euler().y
		p._pitch = 0.
		p.velocity = Vector3.ZERO
		p.global_position = b.frame.origin+Vector3.UP
		var shot_cursor = o.cursor
		p.get_weapons()._water_impact(b.frame.origin+Vector3.UP*3,Vector3.DOWN,5.)
		check(o.cursor!=shot_cursor and o.pool[o.cursor-1].get_meta("kind","")=="gunshot",str("shot ",i))
		var before = o.cursor
		await ticks(75)
		print("drop ",i," ",p.position," ",p.get_loco().current_clip," cursor ",before," -> ",o.cursor)
		check(p.is_swimming() and p.get_loco().current_clip=="swimTread" and o.cursor!=before,"swim entry")
		var entry := false
		while before != o.cursor:
			var fx = o.pool[before]
			if fx.get_meta("kind")=="entry" and fx.position.distance_to(b.frame.origin)<.01:
				entry = true
			before = (before+1)%o.pool.size()
		check(entry,str("entry splash ",i))
		if i==11:
			game.spawn_clone(b.frame.origin-Vector3.RIGHT*4)
			var follower = game.get_clones()[0]
			game.companion_system.set_companion(follower,true)
			p.touch_move = Vector2.UP
			await ticks(30)
			check(p.get_loco().current_clip=="swimBreast","breast")
			p.touch_sprint = true
			await ticks(110)
			print("strokes ",strokes," companion ",follower.loco.current_clip)
			check(strokes>0 and follower.is_swimming(),"freestyle and follower")
			p.touch_move = Vector2.ZERO
			p.touch_sprint = false
		p.touch_crouch_tap()
		await ticks(48)
		print("dive ",p.position," eye ",p.get_camera().global_position," filter ",o.submerged)
		check(p.is_underwater_diving() and o.submerged and o.overlay.visible and game.get_node("DynamicSkySystem").strength==0.,"dive and sky")
		Input.action_press("jump")
		await ticks(32)
		Input.action_release("jump")
		await ticks(15)
		var exit_x: float = 362.165-b.frame.origin.x if not b.outline.is_empty() else b.half.x
		p.global_position = b.frame.origin+b.frame.basis.x*(exit_x-.6)-Vector3.UP*1.18
		await ticks(5)
		p.touch_move = Vector2.UP
		Input.action_press("jump")
		await ticks(1)
		Input.action_release("jump")
		await ticks(55)
		p.touch_move = Vector2.ZERO
		print("exit ",p.position," clearance ",(b.inverse*p.position).x-exit_x)
		check(not p.is_swimming() and (b.inverse*p.position).x>exit_x and p.position.y>=b.frame.origin.y,str("deck exit ",i))
	var sea: float = o.get_water_level_at(500,100)
	var tide: float = o.tide_offset
	var saved: float = o.clock
	o.clock += 10.
	check(o.horizon.visible and o.is_in_water_bounds(500,100) and not is_equal_approx(tide,o.tide_offset)
		and not is_equal_approx(sea,o.get_water_level_at(500,100)),"ocean tide and horizon")
	for b in pools:
		check(is_equal_approx(o.get_water_height_at(b.frame.origin),b.frame.origin.y),"no tide in pool")
	o.clock = saved
	print("pools=",pools.size()," floor rays=",9*pools.size()," wall rays=",4*pools.size())
	print("v0607_city_pools_check: fails=",fails)
	quit(int(fails>0))
