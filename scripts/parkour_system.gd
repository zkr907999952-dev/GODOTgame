extends RefCounted

const UP := Vector3.UP
var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/tifa/parkour-clips.json")).clips
var options: Dictionary = {}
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
var approaching := false
var roof := preload("res://scripts/vehicles/roof_contact.gd").new()
var action_up := Vector3.UP
const STANDOFF := .38
const LIFT := .085


func _init() -> void:
	capsule.height = 1.8
	capsule.radius = .3


func allowed(p) -> bool:
	return options.get("parkour", true) and p.is_control_mode() and not (p.swim.active or p.input_locked or p.occupancy != "" or p.is_dead() or p.is_ragdoll() or p._getup or p._body_hold_on or p._stance != "stand")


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
	var lift := edge - forward*STANDOFF + UP*LIFT
	var over := destination
	over.y = lift.y
	var hold := lift - UP*1.35
	hold.y = maxf(hold.y,pos.y)
	return clear_path(p,pos,hold) and clear_path(p,hold,lift) and clear_path(p,lift,over) and clear_path(p,over,destination)


# Search upwards in steps shorter than standing clearance. A ray starting
# inside a solid is not evidence of a walkable top.
func find_top(p, lip: Vector3, base: float, vehicle: CarController = null) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(lip,lip,p.collision_mask,[p.get_rid()])
	q.hit_from_inside = true
	q.to = lip - UP*.03
	if vehicle:
		# Search from above so a recessed chassis cannot hide the deck.
		var limit := base + float(options.get("roof_height",3.5))
		q.from = Vector3(lip.x,limit+.01,lip.z)
		if q.from.y <= q.to.y:
			return {}
		var top: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
		if not top.is_empty() and top.collider == vehicle and top.normal.y >= .72 and top.position.y <= limit:
			return top
		return {}
	for rise in [1.35,2.7,4.05]:
		q.from = lip + UP*float(rise)
		var hit := p.get_world_3d().direct_space_state.intersect_ray(q) as Dictionary
		if not hit.is_empty() and hit.normal.y >= .72 and hit.position.y <= base+3.105:
			return hit
		if q.from.y > base+3.11:
			break
	return {}


func probe(p, facing: Vector3, ground: bool, moving: bool) -> void:
	var pos: Vector3 = p.global_position
	var base := pos.y if ground else launch
	var face := {}
	var distance := INF
	var reach := clampf(.95+p.velocity.dot(facing)*.065,.95,1.42) if ground else 1.05
	for h in [.18,.43,.74,1.08,1.42,1.73,1.96,-.12,-.42,-.76,-1.04]:
		if h < 0 and ground:
			break
		var a := pos + UP*float(h)
		var hit := ray(p,a,a+facing*reach)
		if hit.is_empty() or absf(hit.normal.y) > .32 or hit.normal.dot(-facing) < .73:
			continue
		var dist := a.distance_to(hit.position)
		if dist < distance-.015:
			face = hit
			distance = dist
	if face.is_empty():
		return
	var vehicle := face.collider as CarController
	if vehicle and (not options.get("roof_climb",true) or not roof.eligible(vehicle)):
		return
	forward = -Vector3(face.normal.x,0,face.normal.z).normalized()
	# Approach along the wall normal to avoid sideways snapping on oblique hits.
	edge = pos + forward*(face.position-pos).dot(forward)
	edge.y = face.position.y
	var top := find_top(p,edge+forward*.045,base,vehicle)
	if top.is_empty():
		return
	edge.y = top.position.y
	var height := edge.y-base
	var gap: bool = not ground and absf(height)<.32 and moving and p.velocity.y < 0.
	if height < .495 and not gap:
		return
	var high := height > 2.205
	if not ground:
		if high:
			if edge.y-pos.y > 1.83 or edge.y-pos.y < 1.15:
				return
		elif not moving or edge.y-pos.y > 2.22 or pos.y-edge.y > .85:
			return
	destination = edge + forward*.49
	var vault := false
	if height < 1.245 and not gap:
		if not moving:
			return
		var back := edge + forward*1.31 - UP*.09
		var rear := ray(p,back,edge-forward*.05-UP*.09)
		if not rear.is_empty() and rear.normal.dot(forward) > .65:
			var depth: float = (rear.position-edge).dot(forward)
			var land := edge + forward*(depth+.52)
			var floor_hit := ray(p,land+UP*.12,land-UP*1.7)
			if depth >= .07 and not floor_hit.is_empty() and floor_hit.normal.y >= .72 and floor_hit.position.y <= edge.y-.35:
				destination = floor_hit.position
				vault = true
	for sign_x in [-1,1]:
		var wrist := edge+forward.cross(UP)*.21*float(sign_x)+forward*.045
		var support := ray(p,wrist+UP*.09,wrist-UP*.09)
		if support.is_empty() or support.normal.y < .72:
			return
	if not vault:
		var floor_hit := ray(p,destination+UP*.12,destination-UP*.12)
		if floor_hit.is_empty() or floor_hit.normal.y < .72:
			return
		destination = floor_hit.position
	if not supported(p,destination) or not route(p,pos):
		return
	carry = maxf(p.velocity.dot(forward),1.8)
	if not high:
		if options.get("parkour_vault" if vault else "parkour_mantle", true):
			begin("Vault" if vault else "Mantle",pos)
	elif not options.get("parkour_hang", true):
		return
	elif ground:
		jump_speed = maxf(jump_speed,sqrt(2.*p.effective_gravity()*(height-1.66)))
	elif clear_path(p,pos,edge-forward*STANDOFF-action_up*1.51):
		begin("HangIdle",pos)
	if vehicle and state != "":
		roof.attach(vehicle,pos,true)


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
	if not roof.animating:
		action_up = UP
	else:
		if not roof.current(p.global_position) or not options.get("roof_climb",true) or not allowed(p):
			state = ""
			roof.leave(p,false)
			action_up = UP
		else:
			# Transport the entire interpolation frame, including the old pose
			# used for the swept clearance check, by the same rigid transform.
			roof.previous = roof.local
			var motion := roof.car.global_transform * roof.frame.affine_inverse()
			start = motion * start
			edge = motion * edge
			destination = motion * destination
			forward = motion.basis * forward
			action_up = motion.basis * action_up
			p.global_position = roof.car.to_global(roof.local)
	var rolling := state == "Roll"
	var active := _tick(p,stick,jump,ground,dt)
	if roof.animating:
		if state != "":
			roof.attach(roof.car,p.global_position,true)
		elif active:
			p.velocity = Vector3.ZERO
			roof.update_floor(p,options,true)
			p._ledge_support = is_instance_valid(roof.car)
		else:
			roof.leave(p,options.get("roof_inherit",true))
	elif active and (rolling or state == "Roll"):
		roof.update_floor(p,options,true)
	return active


func _tick(p, stick: Vector2, jump: bool, ground: bool, dt: float) -> bool:
	jump_speed = p.jump_velocity * float(options.get("player_jump_scale", 1.))
	cooldown = maxf(0.,cooldown-dt)
	if not allowed(p):
		if hanging() and not options.get("parkour", true):
			p.velocity = Vector3.DOWN
		state = ""
		peak = -INF
		launch = INF
		release = false
		return false
	if not _active_state_enabled():
		state = ""
		p.velocity = Vector3.DOWN
		launch = INF
		approaching = false
		cooldown = .55
	var pos: Vector3 = p.global_position
	var facing := -Basis(Vector3.UP,p._yaw).z
	if state == "":
		var velocity: Vector3 = p.velocity.slide(UP)
		if stick.length() > .2:
			facing = Basis(UP,p._yaw)*Vector3(stick.x,0,stick.y).normalized()
		elif velocity.length() > .65:
			facing = velocity.normalized()
		var speed := velocity.dot(facing)
		var moving := stick.length() > .2 or speed > .65
		if ground:
			if options.get("parkour_roll", true) and peak-pos.y >= float(options.get("parkour_roll_height", 3.5)) and speed > .65:
				begin("Roll",pos)
				forward = facing
				carry = speed
			elif jump and cooldown <= 0:
				probe(p,facing,true,moving)
			approaching = jump and cooldown <= 0
			launch = pos.y
			peak = pos.y
		else:
			peak = maxf(peak,pos.y)
			if jump and p._coyote > 0 and cooldown <= 0:
				approaching = true
				probe(p,facing,true,moving)
			elif cooldown <= 0 and is_finite(launch) and (approaching or moving):
				probe(p,facing,false,moving)
	if state == "":
		return false
	elapsed += dt
	var next := pos
	var done := false
	if hanging():
		if state != "HangIdle" and not options.get("parkour_shimmy", true):
			state = "HangIdle"
		if release or Input.is_action_just_pressed("crouch"):
			release = false
			approaching = false
			launch = INF
			state = ""
			cooldown = .55
			p.velocity = Vector3.DOWN
			return false
		if stick.y > -.35:
			armed = true
		next = start.lerp(edge-forward*STANDOFF-action_up*1.51,smoothstep(0,.16,elapsed))
		if elapsed >= .16:
			if options.get("parkour_climb", true) and (jump or (armed and stick.y < -.55)) and route(p,pos):
				begin("ClimbUp",pos)
			elif options.get("parkour_shimmy", true) and absf(stick.x) > .2 and slide(p,forward.cross(UP)*stick.x*.86*dt):
				state = "ShimmyL" if stick.x < 0 else "ShimmyR"
				next = edge-forward*STANDOFF-action_up*1.51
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
			var lift := edge-forward*STANDOFF+action_up*LIFT
			var hold := lift-action_up*1.35
			hold += action_up*maxf(0.,(start-hold).dot(action_up))
			var over := destination
			over += action_up*(lift-over).dot(action_up)
			var cross_end := .82 if state == "Vault" else .92
			var lift_end := .55
			var rise := smoothstep(.32,lift_end,u)
			if state == "ClimbUp":
				# Transfer weight to the wrists before pushing the hips clear.
				lift_end = .73
				rise = .16*smoothstep(.22,.51,u)+.84*smoothstep(.53,lift_end,u)
			next = start.lerp(hold,smoothstep(0,.22,u))
			next = next.lerp(lift,rise)
			next = next.lerp(over,smoothstep(lift_end,cross_end,u))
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


func _active_state_enabled() -> bool:
	match state:
		"Vault": return options.get("parkour_vault", true)
		"Mantle": return options.get("parkour_mantle", true)
		"Roll": return options.get("parkour_roll", true)
		"ClimbUp": return options.get("parkour_climb", true) and options.get("parkour_hang", true)
	return not hanging() or options.get("parkour_hang", true)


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
	plant = weight if loop else smoothstep(.04,.22,u)*(1.-smoothstep(.32,.53,u))
	if state == "ClimbUp":
		plant = 1.-smoothstep(.525,.69,u)
	elif not loop:
		# A running jump may already have cleared the lip. Reach only
		# when it is still near waist height instead of diving for it.
		plant *= smoothstep(.48,.85,edge.y-start.y)
	if plant <= 0.:
		return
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
		var d := clampf(reach.length(),absf(a-b)+.001,a+b-.006)
		var along := (a*a-b*b+d*d)/(2*d)
		var pole := parent.basis.inverse()*(-forward*.75-UP*.18+(target-edge).slide(UP)*6.)
		var axis := reach.normalized()
		var link := axis*along+pole.slide(axis).normalized()*sqrt(maxf(0,a*a-along*along))
		var basis: Basis = p.melee._point(sk,Basis.IDENTITY,arm,elbow,link,plant)
		p.melee._point(sk,basis,elbow,hand,axis*d-link,plant)
