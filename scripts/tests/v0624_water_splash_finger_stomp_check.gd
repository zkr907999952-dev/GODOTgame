extends "v0617_pair_stomp_belly_check.gd"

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
	var menu = game._hud.pair_menu
	menu.refresh(sys)
	p.set_first_person(true)
	for id in ["pair_finger_navel","pair_stomp_belly"]:
		c.global_position = p.global_position+Vector3.RIGHT
		check(core.begin(id,c),"begin")
		core._process(.81)
		core._process(.81)
		core.auto_thrust = false
		var sk: Skeleton3D = p.get_skeleton()
		if core.navel:
			core.control_depth = 1.
			core._solve(core._config.clip,3.1,1.)
			var index := sk.to_global(Core.Fingers.pad(sk,"R_Index_c"))
			var middle := sk.to_global(Core.Fingers.pad(sk,"R_Middle_c"))
			var tip := (index+middle)*.5
			var contact: Vector3 = tip+core.snapshots[1].navel.n*(core.navel.indent+core.navel.penetration)
			var err := contact.distance_to(core.navel.puncture_point)
			var parallel := rad_to_deg((index-bone(sk,"R_Index_a")).angle_to(middle-bone(sk,"R_Middle_a")))
			var hand := bone(sk,"R_Hand_a")
			var wrist := rad_to_deg((hand-bone(sk,"R_Forearm_a")).angle_to(bone(sk,"R_Middle_a")-hand))
			var thumb := rad_to_deg((bone(sk,"R_Thumb_b")-bone(sk,"R_Thumb_a")).angle_to(bone(sk,"R_Thumb_c")-bone(sk,"R_Thumb_b")))
			print("finger err=",err," sep=",index.distance_to(middle)," parallel=",parallel," wrist=",wrist," thumb=",thumb," goal=",tip.distance_to(core.navel.goal)," depth=",core.navel.depth)
			var hit: Dictionary = core.snapshots[1].navel
			var measured: float = (hit.p-tip).dot(hit.n)
			check(absf(measured-.048)<.0001,"held pad depth")
			for bone_name in ["Hand","Index","Middle","Ring","Pinky","Thumb"]:
				var gap: float = (bone(sk,"R_"+bone_name+"_a")-hit.p).dot(hit.n)
				check(gap>.015,"held clearance "+bone_name)
			for digit in ["Ring","Pinky","Thumb"]:
				for link in ["_b","_c"]:
					var d: float = (bone(sk,"R_"+digit+link)-hit.p).dot(hit.n)
					print("joint gap ",digit,link," ",d)
					check(d>.008,"folded joint "+digit+link)
			check(core.navel.punctured and c.get_organs().navel_pierced and err<=.005 and tip.distance_to(core.navel.goal)<.005,"puncture")
			check(index.distance_to(middle)<.021 and parallel<6 and wrist<52 and thumb>5 and thumb<75,"pose")
		else:
			var high := 0.
			var support := Vector3.ZERO
			for k in 101:
				core.control_depth = k*.02-1.
				core._solve(core._config.clip,1./60,1.)
				var hip := bone(sk,"R_UpperLeg_a")
				var knee := bone(sk,"R_Foreleg_a")
				var ankle := bone(sk,"L_Foot_a")
				var pelvis := bone(sk,"C_Hip_a").y
				if k==0:
					high = pelvis
					support = ankle
					record("lift",rad_to_deg((knee-hip).angle_to(Vector3.DOWN)),104,112)
				if k==100:
					record("drop",high-pelvis,.05,.1)
					record("compression",core.stomp.navel.y-core.stomp.ball.y,.018,.024)
				record("support",ankle.distance_to(support),0,.001)
				var eye: Vector3 = p._camera.global_position
				record("eye_level",eye.y-(bone(sk,"L_Eye").y+bone(sk,"R_Eye").y)*.5,-.001,.08)
				# Since v0628 the eye anchor lies inside the head/neck proxy.
				record("eye_anchor",eye.distance_to((bone(sk,"L_Eye")+bone(sk,"R_Eye"))*.5),0,.05)
				for body in [sk,c.get_skeleton()]:
					var volumes: Array = p._pair_capsules(body)
					if body==sk:
						volumes.append([hip,knee,.11])
					for v in volumes:
						var gap := eye.distance_to(Geometry3D.get_closest_point_to_segment(eye,v[0],v[1]))-float(v[2])
						if body==sk:
							var head := bone(sk,"C_Head_a")
							if head.distance_to(v[0])<.001 or head.distance_to(v[1])<.001:
								continue
						record("own" if body==sk else "receiver",gap,.025,INF)
				for side in ["L_","R_"]:
					var elbow := bone(sk,side+"Forearm_a")
					record("elbow",rad_to_deg((elbow-bone(sk,side+"UpperArm_a")).angle_to(bone(sk,side+"Hand_a")-elbow)),12,105)
			print("stomp ",metrics)
		core.abort()
	await water_test(game,p)
	print("v0624_water_splash_finger_stomp_check: fails=",fails)
	quit(int(fails>0))


func water_test(game,p):
	await game.switch_map("city")
	var o
	for node in game.find_children("*","",true,false):
		if node.has_method("get_seabed_height_at") and "cursor" in node:
			o = node
			break
	var sk: Skeleton3D = p.get_skeleton()
	var walk_scale := 0.
	for route in ["walk","shore_run","swim"]:
		var fast: bool = route!="walk"
		var x := 300 if route=="swim" else (309 if fast else 307)
		p.global_position = Vector3(x,o.get_seabed_height_at(x,100)+.06,100)
		p.velocity = Vector3.ZERO
		p._yaw = -PI/2 if route=="swim" else (-.14 if fast else 0.)
		p.touch_move = Vector2.ZERO
		# Fix the wave phase as well as the initial animation time.
		var wave := 5. if route=="swim" else 1.5
		await physics_frame
		var cursor: int = o.cursor
		for i in 40:
			o.clock = wave
			await physics_frame
			while cursor!=o.cursor:
				check(o.pool[cursor].get_meta("kind")!="step","idle step")
				cursor = (cursor+1)%o.pool.size()
		if not fast:
			check(o.get_submersion_depth(p.global_position)>0,"idle in water")
		p.get_loco().phase = 0. if fast else .03
		p.touch_move = Vector2.UP
		if fast:
			Input.action_press("sprint")
		var armed := {"L":true,"R":not fast}
		var strikes := []
		var steps := []
		var sequence := ""
		var err := 0.
		var size := 0.
		for i in 220 if route=="swim" else 138:
			o.clock = wave
			await physics_frame
			if p.is_swimming():
				for tick in 12:
					while cursor!=o.cursor:
						check(o.pool[cursor].get_meta("kind")!="step","swimming step")
						cursor = (cursor+1)%o.pool.size()
					await physics_frame
				break
			var depth: float = o.get_submersion_depth(p.global_position)
			var toes := {}
			for side in ["L","R"]:
				var toe := bone(sk,side+"_Toe_a")
				toes[side] = Vector2(toe.x,toe.z)
				# Independent contact bands measured on the city player.
				var h: float = toe.y-p.global_position.y
				if h>(.13 if fast else .09):
					armed[side] = true
				# Ignore the low idle pose until the first sprint swing passes its apex.
				if fast and p.get_loco().phase < .15:
					continue
				if armed[side] and h<=(.09 if fast else .07):
					armed[side] = false
					if depth>0 and toe.y-.042<o.get_water_height_at(toe):
						strikes.append([side,i])
			while cursor!=o.cursor:
				var fx = o.pool[cursor]
				cursor = (cursor+1)%o.pool.size()
				if fx.get_meta("kind")!="step":
					continue
				var pos := Vector2(fx.global_position.x,fx.global_position.z)
				var side := "L" if pos.distance_to(toes.L)<pos.distance_to(toes.R) else "R"
				check(depth>0 and not sequence.ends_with(side),"wet alternating")
				sequence += side
				steps.append([side,i])
				err = maxf(err,pos.distance_to(toes[side]))
				size = fx.scale.x
		Input.action_release("sprint")
		p.touch_move = Vector2.ZERO
		print("water fast=",fast," sequence=",sequence," count=",steps.size(),"/",strikes.size()," steps=",steps," strikes=",strikes," max_xz=",err," scale=",size," swim=",p.is_swimming())
		check(strikes.size()>=(2 if route=="swim" else 4) and steps.size()==strikes.size() and err<=.15,"footfalls")
		for j in mini(steps.size(),strikes.size()):
			check(steps[j][0]==strikes[j][0] and absi(steps[j][1]-strikes[j][1])<=4,"strike timing")
		if fast:
			check(size>walk_scale and (route!="swim" or p.is_swimming()),"run scale and swim")
		else:
			walk_scale = size
			check_directions(o,p,sk)


# Hold the player in shallow water and drive the real directional clips.
# Allow one cycle for blending, then expect four alternating hits in two cycles.
func check_directions(o,p,sk: Skeleton3D):
	var loco = p.get_loco()
	for fast in [false,true]:
		for axis in [Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
			var clip: String = ("run" if fast else "walk") + ("Back" if axis.y else ("Left" if axis.x<0 else "Right"))
			loco.apply_pose(-axis.y,axis.x,1.,false,fast,1./60.,0.)
			check(loco.current_clip==clip,clip)
			var speed: float = loco.effective_stride * 60./48.
			p.velocity = Vector3(axis.x,0.,axis.y)*speed
			var sequence := ""
			var err := 0.
			var high := 0.
			for tick in 144:
				loco.apply_pose(-axis.y,axis.x,1.,false,fast,1./60.,speed)
				var cursor: int = o.cursor
				o._track_steps(p)
				if tick<48 or cursor==o.cursor:
					continue
				var pos: Vector3 = o.pool[cursor].global_position
				var left := bone(sk,"L_Toe_a")
				var right := bone(sk,"R_Toe_a")
				var xz := Vector2(pos.x,pos.z)
				var dl := xz.distance_to(Vector2(left.x,left.z))
				var dr := xz.distance_to(Vector2(right.x,right.z))
				sequence += "L" if dl<dr else "R"
				err = maxf(err,minf(dl,dr))
				high = maxf(high,(left.y if dl<dr else right.y)-p.global_position.y)
			print("water ",clip," ",sequence," max_xz=",err," max_height=",high)
			check(sequence in ["LRLR","RLRL"] and err<=.15,clip+" contacts")
