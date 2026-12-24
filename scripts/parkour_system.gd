extends RefCounted

const UP := Vector3.UP
var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/tifa/parkour-clips.json")).clips
var state := ""
var elapsed := 0.
var cooldown := 0.
var edge := Vector3.ZERO
var forward := Vector3.FORWARD
var destination := Vector3.ZERO
var start := Vector3.ZERO
var carry := 0.
var jump_speed := 0.
var launch := INF
var peak := -INF
var release := false
var armed := false
var capsule := CapsuleShape3D.new()
var targets := {}
var plant := 0.


func _init() -> void:
	capsule.height = 1.8
	capsule.radius = .3


func allowed(p) -> bool:
	return p.is_control_mode() and not (p.swim.active or p.input_locked or p.occupancy != "" or p.is_dead() or p.is_ragdoll() or p._getup or p._body_hold_on or p._stance != "stand")


func ray(p, a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a,b,p.collision_mask,[p.get_rid()])
	return p.get_world_3d().direct_space_state.intersect_ray(q)


func clear_path(p, a: Vector3, b: Vector3) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.exclude = [p.get_rid()]
	q.collision_mask = p.collision_mask
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	q.transform = Transform3D(Basis.IDENTITY,b + UP*.906)
	if not space.intersect_shape(q,1).is_empty():
		return false
	q.transform = Transform3D(Basis.IDENTITY,a + UP*.906)
	q.motion = b-a
	return space.cast_motion(q)[0] >= 1.


func supported(p, point: Vector3) -> bool:
	for x in [-.23,.23]:
		var pos := point + forward.cross(UP)*float(x)
		var hit := ray(p,pos+UP*.12,pos-UP*.13)
		if hit.is_empty() or hit.normal.y < .72:
			return false
	return clear_path(p,point,point)


func begin(name: String, pos: Vector3) -> void:
	state = name
	start = pos
	elapsed = 0.
	armed = false


func route(p, pos: Vector3) -> bool:
	var lift := edge - forward*.33 + UP*.025
	var over := destination
	over.y = lift.y
	var hold := lift - UP*1.35
	hold.y = maxf(hold.y,pos.y)
	return clear_path(p,pos,hold) and clear_path(p,hold,lift) and clear_path(p,lift,over) and clear_path(p,over,destination)


func probe(p, facing: Vector3, ground: bool, moving: bool) -> void:
	var pos: Vector3 = p.global_position
	var face := {}
	var distance := INF
	for h in [.26,.84,1.36,1.85]:
		var a := pos + UP*float(h)
		var hit := ray(p,a,a+facing*.91)
		if hit.is_empty():
			continue
		if hit.normal.dot(-facing) < .90:
			return
		if face.is_empty():
			face = hit
			distance = hit.position.distance_to(a)
		elif hit.position.distance_to(a) < distance-.05:
			return
	if face.is_empty():
		return
	forward = -Vector3(face.normal.x,0,face.normal.z).normalized()
	var lip: Vector3 = face.position + forward*.04
	lip.y = (pos.y if ground else launch) + 3.13
	var top := ray(p,lip,lip-UP*3.2)
	if top.is_empty() or top.normal.y < .72:
		return
	edge = face.position
	edge.y = top.position.y
	var height := edge.y - (pos.y if ground else launch)
	if height < .495 or height > 3.105:
		return
	destination = edge + forward*.46
	if ground and height < 1.245:
		if not moving:
			return
		var back := edge + forward*1.155 - UP*.15
		var rear := ray(p,back,edge-UP*.15)
		if rear.is_empty() or rear.normal.dot(forward) < .9:
			return
		var land: Vector3 = edge + forward*((rear.position-edge).dot(forward)+.48)
		var floor_hit := ray(p,land+UP*.05,land-UP*1.65)
		if floor_hit.is_empty() or floor_hit.normal.y < .72 or floor_hit.position.y > edge.y-.35:
			return
		destination = floor_hit.position
	elif not ground and (height < 2.195 or edge.y-pos.y > 1.83 or edge.y-pos.y < 1.22 or (edge-pos).dot(forward) > .54):
		return
	for sign_x in [-1,1]:
		var wrist := edge+forward.cross(UP)*.21*float(sign_x)+forward*.04
		var support := ray(p,wrist+UP*.06,wrist-UP*.06)
		if support.is_empty() or support.normal.y < .72:
			return
	if not supported(p,destination) or not route(p,pos):
		return
	if ground and height > 2.205:
		# Raise the launch only for a verified high lip. Catch still requires airborne reach.
		jump_speed = maxf(jump_speed,sqrt(2.*p.gravity*(height-1.71)))
	elif ground:
		begin("Vault" if height < 1.245 else "Mantle",pos)
	else:
		var hang := edge-forward*.33-UP*1.51
		if clear_path(p,pos,hang):
			begin("HangIdle",pos)


func slide(p, offset: Vector3) -> bool:
	var next := edge+offset
	var side := offset.normalized()*.25
	var wall := ray(p,next+side-UP*.2-forward*.45,next+side-UP*.2+forward*.08)
	var lip := next+side+forward*.06
	var top := ray(p,lip+UP*.08,lip-UP*.08)
	if wall.is_empty() or top.is_empty() or top.normal.y < .72 or absf((wall.position-next).dot(forward)) > .035:
		return false
	if not supported(p,destination+offset) or not clear_path(p,p.global_position,p.global_position+offset):
		return false
	edge = next
	destination += offset
	return true


func tick(p, stick: Vector2, jump: bool, ground: bool, dt: float) -> bool:
	jump_speed = p.jump_velocity
	cooldown = maxf(0.,cooldown-dt)
	if not allowed(p):
		state = ""
		peak = -INF
		launch = INF
		release = false
		return false
	var pos: Vector3 = p.global_position
	var facing := -Basis(Vector3.UP,p._yaw).z
	if state == "":
		var speed: float = p.velocity.dot(facing)
		if ground:
			if peak-pos.y >= 3.5 and speed > .65:
				begin("Roll",pos)
				forward = facing
				carry = speed
			elif jump:
				probe(p,facing,true,stick.y < -.2)
				carry = maxf(speed,1.8)
			launch = pos.y
			peak = pos.y
		else:
			peak = maxf(peak,pos.y)
			if cooldown <= 0 and is_finite(launch) and pos.y-launch > .36:
				probe(p,facing,false,false)
	if state == "":
		return false
	elapsed += dt
	var next := pos
	var done := false
	if hanging():
		if release or Input.is_action_just_pressed("crouch"):
			release = false
			state = ""
			cooldown = .55
			p.velocity = Vector3.DOWN
			return false
		if stick.y > -.35:
			armed = true
		next = start.lerp(edge-forward*.33-UP*1.51,smoothstep(0,.16,elapsed))
		if elapsed >= .16:
			if (jump or (armed and stick.y < -.55)) and route(p,pos):
				begin("ClimbUp",pos)
			elif absf(stick.x) > .2 and slide(p,forward.cross(UP)*stick.x*.86*dt):
				state = "ShimmyL" if stick.x < 0 else "ShimmyR"
				next = edge-forward*.33-UP*1.51
			else:
				state = "HangIdle"
	else:
		var u := elapsed/float(clips["parkour"+state].dur)
		done = u >= 1.
		if state == "Roll":
			next = pos + forward*carry*dt
			if not supported(p,next):
				done = true
				next = pos
		else:
			var lift := edge-forward*.33+UP*.025
			var hold := lift-UP*1.35
			hold.y = maxf(start.y,hold.y)
			var over := destination
			over.y = lift.y
			var cross_end := .75 if state == "Vault" else .97
			next = start.lerp(hold,smoothstep(0,.22,u))
			next = next.lerp(lift,smoothstep(.32,.56,u))
			next = next.lerp(over,smoothstep(.56,cross_end,u))
			next = next.lerp(destination,smoothstep(cross_end,1.,u))
	if not clear_path(p,pos,next):
		state = ""
		cooldown = .55
		return false
	p.global_position = next
	p.velocity = Vector3.ZERO
	p._jump_buf = 0.
	p._coyote = 0.
	p._ledge_support = false
	if done:
		state = ""
		launch = next.y
		peak = next.y
		p.velocity = forward*carry
	return true


func hanging() -> bool:
	return state in ["HangIdle","ShimmyL","ShimmyR"]


func pose(p) -> void:
	var loco = p._loco
	var sk: Skeleton3D = loco.skeleton
	var clip: Dictionary = clips["parkour"+state]
	var u := elapsed/float(clip.dur)
	var loop := hanging()
	var sample: Dictionary = loco.sample_clip(clip,u if loop else u*40./41.,loop)
	var weight := smoothstep(0.,.1,elapsed) if loop else smoothstep(0.,.13,u)*smoothstep(0.,.14,1.-u)
	for bone in sample.poseQ:
		var i: int = loco.bone_idx[bone]
		var q: Quaternion = loco._soft_to_godot_pose(bone,sample.poseQ[bone])
		sk.set_bone_pose_rotation(i,sk.get_bone_pose_rotation(i).slerp(q,weight))
		if bone == "C_Hip_a":
			var origin: Vector3 = loco.rest_origin[bone]
			sk.set_bone_pose_position(i,sk.get_bone_pose_position(i).lerp(origin+UP*sample.hipY,weight))
	plant = 0.
	if state == "Roll":
		return
	plant = weight if loop else smoothstep(.04,.22,u)*smoothstep(.48,.32,u)
	if state == "ClimbUp":
		plant = smoothstep(.48,.32,u)
	for side in ["L","R"]:
		var target := edge+UP*.025+forward.cross(UP)*(.21 if side=="R" else -.21)
		targets[side] = target
		var arm := sk.find_bone(side+"_UpperArm_a")
		var elbow := sk.find_bone(side+"_Forearm_a")
		var hand := sk.find_bone(side+"_Hand_a")
		var parent := sk.global_transform*sk.get_bone_global_pose(sk.get_bone_parent(arm))
		var reach := parent.affine_inverse()*target-sk.get_bone_pose_position(arm)
		var a := sk.get_bone_pose_position(elbow).length()
		var b := sk.get_bone_pose_position(hand).length()
		var d := clampf(reach.length(),absf(a-b)+.001,a+b-.001)
		var along := (a*a-b*b+d*d)/(2*d)
		var pole := parent.basis.inverse()*(-forward-UP*.6+(target-edge)*3.)
		var axis := reach.normalized()
		var link := axis*along+pole.slide(axis).normalized()*sqrt(maxf(0,a*a-along*along))
		var basis: Basis = p.melee._point(sk,Basis.IDENTITY,arm,elbow,link,plant)
		p.melee._point(sk,basis,elbow,hand,axis*d-link,plant)
