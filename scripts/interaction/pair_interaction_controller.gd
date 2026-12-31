extends Node

const NpcPair = preload("npc_pair.gd")
var npc_pair: NpcPair
const Strike = preload("pair_belly_strike.gd")
const Stomp = preload("pair_stomp_belly.gd")
const Navel = preload("pair_dagger_navel.gd")
const Fisting = preload("pair_fisting.gd")
const Resolver = preload("surface_anchor_resolver.gd")
const Arm = preload("arm_contact_ik.gd")
const Fingers = preload("finger_pose_solver.gd")
const Feedback = preload("contact_feedback.gd")
const Clips = preload("pair_clip_player.gd")
enum State { IDLE, ALIGN, ENTER, ACTIVE, EXIT, ABORT }
signal changed(state: State)

var interaction_control_mode := false
var auto_thrust := true
var control_xy := Vector2.ZERO:
	set(value):
		control_xy = value.clamp(Vector2(-1,-1),Vector2.ONE)
var control_depth := 0.:
	set(value):
		control_depth = clampf(value,-1,1)
var offset := Vector3.ZERO

var strike: Strike
var stomp: Stomp
var navel: Navel
var fist: Fisting
var state := State.IDLE
var registry := {}
var phase := 0.0
var speed := 1.0
var actor: Node3D
var receiver: Node3D
var partner: Node3D
var interaction_id := ""
# Parallel arrays always follow authored A/B order, including IK and feedback.
var actors := []
var surfaces := []
var feedback := []
var snapshots := []
var _host: Node
var _config := {}
var _elapsed := 0.0
var _start: Transform3D
var _base := []
var _output := []
var _locked := false
var _partner_interpolation: Node.PhysicsInterpolationMode
var _exceptions := []
var _exit_weight := 0.0
var _exit_framing := 0.0
var _landing := Vector3.INF
var weight := 0.0


func setup(host: Node) -> void:
	_host = host
	process_priority = 900000
	set_process(false)
	host.interaction_ended.connect(_ended)
	var pairs := Clips.load_pairs("res://assets/characters/tifa/pair-clips.json")
	preload("mutual_caress.gd").install(self,pairs)
	Fisting.install(self,pairs)
	Navel.install(self,pairs)
	Stomp.install(self,pairs)
	Strike.install(self,pairs)


func list_interactions() -> Array:
	var items := []
	for id in registry:
		items.append({"id":id,"label":registry[id].label})
	return items


func register(id: String, label: String, config: Dictionary) -> bool:
	if id.is_empty():
		return false
	for key in ["clip","enter","exit"]:
		if config.has(key) and (not config.has("clip") or not Clips.valid(config[key])):
			return false
	for role in ["A","B"]:
		var sides := []
		var count := 0
		for hand in config.get(role,[]):
			var region: String = hand.get("region","")
			var dynamic_anchor: bool = config.get("paired_fist",false) and ((role=="B" and region in ["insert","support"]) or (role=="A" and region=="knee"))
			if hand.get("side","") not in ["L_","R_"] or hand.side in sides:
				return false
			if not dynamic_anchor and not Resolver.Data.TRIANGLES.has(region):
				return false
			if hand.has("digit") and hand.digit not in Fingers.DIGITS:
				return false
			for digit in hand.get("pads",{}):
				if digit not in Fingers.DIGITS or digit==hand.get("digit") or not Resolver.Data.TRIANGLES.has(hand.pads[digit]):
					return false
			count += 1+hand.get("pads",{}).size()
			if count>4:
				return false
			sides.append(hand.side)
	registry[id] = {"label":label,"config":config.duplicate(true)}
	return true


func begin(id: String, companion: Node3D, player_role := "actor") -> bool:
	if state!=State.IDLE or not registry.has(id) or _host.player.weapon_drawn():
		return false
	var config: Dictionary = registry[id].config
	if player_role not in ["actor","receiver"] or not is_instance_valid(companion) or not _host.begin_interaction(companion,id):
		return false
	partner = companion
	_partner_interpolation = partner.physics_interpolation_mode
	partner.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if not partner is NpcPair.Agent:
		partner._update_lod()
	interaction_id = id
	actor = _host.player if player_role=="actor" else partner
	receiver = partner if player_role=="actor" else _host.player
	actors = [actor,receiver]
	if partner is NpcPair.Agent:
		npc_pair = NpcPair.new(self)
	elif config.get("paired_fist",false):
		actors.reverse() # These clips put the active hands on B.
		fist = Fisting.new()
		fist.variant = config.variant
		receiver.get_organs().begin_pair_fist()
	elif config.has("strike"):
		strike = Strike.new(config.strike)
	elif config.get("stomp",false):
		stomp = Stomp.new()
	elif config.has("dagger"):
		navel = Navel.new(actor,config.dagger)
	_config = config
	_start = partner.global_transform
	# Overlapping locomotion capsules would shove both actors on every physics tick.
	for i in 2:
		if actors[1-i] not in actors[i].get_collision_exceptions():
			actors[i].add_collision_exception_with(actors[1-i])
			_exceptions.append(i)
	_locked = _host.player.input_locked
	_host.player.input_locked = true
	_host.player.pair_camera_begin(partner)
	speed = config.get("speed",1.0)
	if not npc_pair:
		_setup_contacts(config,id)
	set_process(true)
	_change(State.ALIGN)
	return true


func _setup_contacts(config: Dictionary, id: String) -> void:
	for i in 2:
		var participant = actors[i]
		participant.get_loco().pair_render_pose = true
		participant.get_organs().set_pair_render_pose(true)
		if participant.get_hitboxes():
			participant.get_hitboxes().paired = true
		var sk: Skeleton3D = participant.get_skeleton()
		surfaces.append(Resolver.new(sk,participant.get_organs()))
		feedback.append(Feedback.new(participant))
		# Locked shoulder grips allow only a small amount of extra torso motion.
		if feedback[i].secondary:
			feedback[i].secondary.pair_spine_weight = 1. if stomp else (.18 if strike else 0.)
		var owned := {sk.find_bone("C_Spine_d"):true}
		if strike:
			owned[sk.find_bone("L_Shoulder_a")] = true
			owned[sk.find_bone("R_Shoulder_a")] = true
		if fist and fist.variant==2 and participant==receiver and receiver==partner:
			owned[sk.find_bone("C_Neck_a")] = true
			owned[sk.find_bone("C_Head_a")] = true
		if strike or (stomp and i==0) or navel or id=="mutual_caress_1":
			owned[sk.find_bone("R_Toe_a")] = true
			owned[sk.find_bone("L_Toe_a")] = true
		var role: String = ["A","B"][i]
		if config.has("clip"):
			for bone in config.clip[role].bones:
				owned[sk.find_bone(bone)] = true
		for hand in ([{"side":"L_"},{"side":"R_"}] if strike or stomp else config.get(role,[])):
			for suffix in ["UpperArm_a","Forearm_a","Hand_a","ForearmTwist"]:
				owned[sk.find_bone(hand.side+suffix)] = true
			for digit in Fingers.DIGITS:
				for link in ["a","b","c"]:
					owned[sk.find_bone(hand.side+digit+"_"+link)] = true
		_base.append(owned)
		_output.append({})


func reset_control() -> void:
	auto_thrust = true
	control_xy = Vector2.ZERO
	control_depth = 0.
	offset = Vector3.ZERO


func set_control_mode(enabled: bool) -> void:
	interaction_control_mode = enabled and not npc_pair and state in [State.ALIGN,State.ENTER,State.ACTIVE]


func _change(next: State) -> void:
	if next in [State.EXIT,State.ABORT,State.IDLE]:
		set_control_mode(false)
		reset_control()
	state = next
	_elapsed = 0
	changed.emit(next)


func finish() -> void:
	if state in [State.ALIGN, State.ENTER, State.ACTIVE]:
		_exit_weight = weight
		_exit_framing = _host.player.pair_framing
		_landing = Vector3.INF
		_change(State.EXIT)


func _ended(c, _id, reason) -> void:
	if not actors.is_empty() and partner==c:
		abort(reason)


func abort(reason := "abort") -> void:
	if state not in [State.IDLE,State.ABORT]:
		_change(State.ABORT)
		_cleanup(reason)


func _exit_tree() -> void:
	abort("tree")


# Remove only our own overlay. Locomotion, physics or ragdoll may already have
# supplied a newer local transform since the previous render frame.
func _restore(i: int) -> void:
	var sk: Skeleton3D = surfaces[i].skeleton
	if is_instance_valid(sk):
		for bone in _output[i]:
			if sk.get_bone_pose(bone).is_equal_approx(_output[i][bone]):
				sk.set_bone_pose(bone,_base[i][bone])
	_output[i].clear()


func _cleanup(reason: String) -> void:
	set_process(false)
	if is_instance_valid(partner):
		partner.physics_interpolation_mode = _partner_interpolation
		partner.reset_physics_interpolation()
	if npc_pair:
		npc_pair.clear()
		npc_pair = null
	for i in surfaces.size():
		if is_instance_valid(actors[i]):
			actors[i].get_loco().pair_render_pose = false
			actors[i].get_organs().set_pair_render_pose(false)
			if actors[i].get_hitboxes():
				actors[i].get_hitboxes().paired = false
		_restore(i)
		if interaction_id=="mutual_caress_1" and is_instance_valid(actors[i]):
			preload("mutual_caress.gd").knead(feedback[i].secondary,i,0.,0.)
		if is_instance_valid(actors[i]) and feedback[i].secondary:
			feedback[i].secondary.end_pair_hair()
		feedback[i].clear()
	if is_instance_valid(_host.player):
		_host.player.input_locked = _locked
		_host.player.pair_camera_end()
	if fist and is_instance_valid(surfaces[0].rig):
		surfaces[0].rig.end_pair_fist()
	if stomp and is_instance_valid(surfaces[1].rig):
		surfaces[1].rig.set_stomp_dent(Vector3.ZERO,0.)
	strike = null
	stomp = null
	fist = null
	if navel:
		navel.clear()
		navel = null
	for i in _exceptions:
		if is_instance_valid(actors[i]) and is_instance_valid(actors[1-i]):
			actors[i].remove_collision_exception_with(actors[1-i])
	_exceptions.clear()
	var previous := partner
	partner = null
	actor = null
	receiver = null
	interaction_id = ""
	actors.clear()
	feedback.clear()
	surfaces.clear()
	snapshots.clear()
	_base.clear()
	_output.clear()
	_config = {}
	phase = 0
	weight = 0
	speed = 1
	if is_instance_valid(_host) and is_instance_valid(previous) and _host.interacting_with(previous):
		_host.end_interaction(previous,reason)
	_change(State.IDLE)


func _process(delta: float) -> void:
	if state==State.IDLE:
		return
	if not is_instance_valid(_host.player) or not is_instance_valid(partner) or not _host.interacting_with(partner) \
			or not _host._player_ready() or not _host.idle(partner) or _host.player.weapon_drawn() \
			or _host.player.global_position.distance_to(partner.global_position)>_config.get("break_distance",2.5):
		abort("unavailable")
		return
	partner.velocity = Vector3.ZERO
	_elapsed += delta
	var clip: Dictionary = _config.get("clip",{})
	var duration: float = _config.get("duration",clip.get("dur",1.0))
	phase = fposmod(phase + delta*speed/maxf(duration,.001),1.0)
	var root_offset: Array = _config.get("offset",clip.get("offset",[0,0,.45]))
	var yaw: float = _config.get("yaw",clip.get("yaw",PI))
	var facing: Basis = _host.player.get_skeleton().global_basis.orthonormalized()
	var root_frame := Transform3D(Basis(Vector3.UP,atan2(facing.z.x,facing.z.z)),_host.player._base_origin())
	var relative := Transform3D(Basis(Vector3.UP,yaw),Vector3(root_offset[0],root_offset[1],root_offset[2]))
	var goal := root_frame * (relative if actors[0]==_host.player else relative.affine_inverse())
	if npc_pair:
		# MPFB model is rotated PI under the steering capsule.
		goal.basis = goal.basis * Basis(Vector3.UP,PI)
	var stage: Dictionary = _config.get("enter" if state==State.ENTER else "exit",{}) if state in [State.ENTER,State.EXIT] else {}
	var t := clampf(_elapsed/float(stage.get("dur",.22)),0,1)
	if not stage.is_empty():
		clip = stage
		phase = t
	if state==State.ALIGN:
		if stomp and _elapsed<=delta and not _host.player.first_person:
			_host.player.frame_stomp((root_frame.origin+goal.origin)*.5+Vector3.UP*.62)
		partner.global_transform = _start.interpolate_with(goal,smoothstep(0,1,t))
		if npc_pair:
			npc_pair.focus(smoothstep(0,1,t),delta)
		else:
			_focus_camera(smoothstep(0,1,t),delta)
		if t>=1:
			# Root alignment is scripted displacement, not an impulse.
			var secondary = null if npc_pair else feedback[actors.find(partner)].secondary
			if secondary and secondary.breasts:
				secondary.breasts.reset()
			_host.player._start_view_blend()
			_change(State.ENTER)
		return
	if state!=State.EXIT:
		partner.global_transform = goal
	if state==State.ENTER:
		weight = smoothstep(0,1,t)
		if t>=1:
			if not stage.is_empty():
				phase = 0
				clip = _config.clip
			_host.player._start_view_blend()
			_change(State.ACTIVE)
	elif state==State.EXIT:
		if _elapsed<=delta:
			_host.player._start_view_blend()
		weight = _exit_weight*(1-smoothstep(0,1,t))
		if not stage.is_empty() and _exit_weight>0:
			if _landing == Vector3.INF:
				_landing = goal.origin + (goal.origin-root_frame.origin).normalized()*.23
				if npc_pair or fist or stomp or strike:
					_landing = _release_position(goal.origin)
			partner.global_position = goal.origin.lerp(_landing,smoothstep(.35,1,t))
		if t>=1:
			_cleanup("finished")
			return
	var framing := _exit_framing*(1-smoothstep(0,1,t)) if state==State.EXIT else 1.
	if npc_pair:
		npc_pair.play(self,clip,framing,delta)
	else:
		_solve(clip,delta,framing)


# Behind the player a straight step back can cross a wall or ledge.
# Reuse the companion landing checks once, before releasing the capsules.
func _release_position(at: Vector3) -> Vector3:
	var feet: Vector3 = _host.player.global_position
	var direction := (at-feet).slide(Vector3.UP).normalized()
	for turn in [0,1,-1,2,-2,3,-3,4]:
		var spot: Vector3 = _host._safe(partner,feet+direction.rotated(Vector3.UP,turn*PI/4)*.81)
		if spot.is_finite():
			return spot
	return _start.origin


func _focus_camera(blend: float, delta: float) -> void:
	_host.player.pair_framing = blend
	var a: Vector3 = surfaces[0].coarse("C_Spine_b",Vector3.ZERO)
	var b: Vector3 = surfaces[1].coarse("C_Spine_b",Vector3.ZERO)
	var center: Vector3 = (a+b)*.5-_host.player._base_origin()
	if stomp and state==State.ACTIVE:
		# Dampen the orbit pivot when slider events arrive at uneven intervals.
		center = _host.player.pair_focus.lerp(center,1.-exp(-16.*delta))
	_host.player.pair_focus = center
	if not _host.player.first_person:
		_host.player.update_pair_orbit(delta)
		return
	var other = surfaces[actors.find(partner)]
	var target: Vector3 = other.coarse("C_Head_a",Vector3.ZERO)
	if strike and state!=State.ALIGN:
		_host.player.update_pair_eye(target,true,false,strike.site,delta)
		return
	if stomp:
		var receiving: bool = receiver==_host.player
		var focus: Vector3 = target if state==State.ALIGN else stomp.focus(not receiving)
		if receiving:
			# Track the standing partner until the leg clears the face.
			focus = a.lerp(focus.lerp(stomp.navel,.28),weight)
		_host.player.update_pair_eye(focus,true,true,Vector3.INF,delta,receiving,weight if receiving else 0.)
		return
	if fist:
		target = surfaces[0].coarse("C_Hip_a",Vector3.ZERO)
	elif interaction_id=="mutual_caress_1":
		_host.player.update_pair_eye(other.coarse("C_Head_a",Vector3(0,.045,.056)),true,false,other.coarse("L_Hand_a",Vector3.ZERO),delta)
		return
	elif navel and actor==_host.player:
		target = b
	_host.player.update_pair_eye(target,false,false,Vector3.INF,delta)


func _solve(clip: Dictionary, delta: float, framing: float) -> void:
	var control_target := Vector3(control_xy.x,control_xy.y,control_depth)
	var manual := not auto_thrust and state==State.ACTIVE and (fist!=null or navel!=null or stomp!=null or strike!=null)
	var amount := (control_depth+1.)*.5 if manual else -1.
	if manual:
		offset = control_target
	elif offset != control_target:
		offset = offset.lerp(control_target,1.-exp(-24.*delta))
	var hands := [_config.get("A",[]),_config.get("B",[])]
	# Sample the advancing half of the clip at the commanded depth.
	var pose_phase := acos(1.-2.*amount)/TAU if manual else phase
	if stomp:
		stomp.sample(self,amount)
		if state==State.ACTIVE:
			pose_phase = stomp.depth*.5
	if strike:
		strike.sample(self,amount)
		if state==State.ACTIVE:
			pose_phase = strike.depth*.5
	var phases := [pose_phase,fposmod(pose_phase+float(_config.get("phase_offset",0)),1.0)]
	if strike and state==State.ACTIVE:
		phases[1] = strike.reaction*.5
	for i in 2:
		_restore(i)
		var sk: Skeleton3D = surfaces[i].skeleton
		for bone in _base[i]:
			_base[i][bone] = sk.get_bone_pose(bone)
		if not clip.is_empty():
			Clips.apply(actors[i],clip[["A","B"][i]],phases[i],weight,is_same(clip,_config.get("clip")))
		if (stomp or strike) and feedback[i].secondary:
			feedback[i].secondary.apply_pair_support(weight)
		if navel or interaction_id=="mutual_caress_1":
			for side in ["L_","R_"]:
				var toe := sk.find_bone(side+"Toe_a")
				sk.set_bone_pose_rotation(toe,sk.get_bone_pose_rotation(toe).slerp(sk.get_bone_rest(toe).basis.get_rotation_quaternion(),weight))
	if strike:
		strike.stance(self,delta)
	snapshots.clear()
	var pulse := .5-.5*cos(TAU*pose_phase*(3 if interaction_id=="mutual_caress_1" else 1))
	if stomp:
		pulse = stomp.press
	if strike:
		pulse = strike.press
	if state!=State.ACTIVE:
		pulse = 0.
	for i in 2:
		var sk: Skeleton3D = surfaces[i].skeleton
		var spine := sk.find_bone("C_Spine_d")
		var recoil := (.013 if actors[i]==receiver else -.008)*pulse
		var inhale := .005*sin(TAU*phases[i])
		if stomp and i==1:
			# Match the arm clock on this render, including short/long frames.
			var age := stomp.cover_age+delta
			var catch := smoothstep(0.,.09,age)*(1.-smoothstep(.11,.46,age))
			inhale = inhale*(1.-catch)+.085*catch-.026*sin(PI*clampf((age-.35)/.78,0.,1.))
			for side in ["L_","R_"]:
				var collar := sk.find_bone(side+"Shoulder_a")
				var shrug := Quaternion(Vector3.UP,.105*catch*weight*(1. if side=="L_" else -1.))
				Arm.orient(sk,collar,Basis(shrug)*sk.get_bone_global_pose(collar).basis,1.)
		var breath := Quaternion(Vector3.RIGHT,(inhale+recoil)*weight)
		sk.set_bone_pose_rotation(spine,sk.get_bone_pose_rotation(spine)*breath)
	for i in 2:
		if interaction_id=="mutual_caress_1":
			preload("mutual_caress.gd").knead(feedback[i].secondary,i,phase,weight,offset.z)
		var keys := ["navel"] if (strike or stomp) and i==1 else []
		if strike and i==1:
			keys.append("pelvis_front")
			keys.append_array(["waist_l","waist_r","shoulder_r"])
		for hand in hands[1-i]:
			if Resolver.Data.TRIANGLES.has(hand.region):
				keys.append(hand.region)
			keys.append_array(hand.get("pads",{}).values())
		snapshots.append(surfaces[i].snapshot(keys))
	if fist:
		if state==State.ACTIVE:
			fist.cycle = phase
		snapshots[0].merge(fist.targets(surfaces[0].rig,surfaces[1].skeleton,hands[1],weight,offset,amount))
	for i in 2:
		for hand in hands[i]:
			if navel and hand.region=="navel":
				navel.solve(surfaces[0].skeleton,snapshots[1].navel,hand,phase,weight,state==State.ACTIVE,state==State.EXIT,offset,amount,delta)
				continue
			if hand.region=="knee":
				fist.knee(surfaces[i],hand,weight)
				continue
			if hand.has("stroke"):
				preload("mutual_caress.gd").stroke(surfaces[i].skeleton,hand,snapshots[1-i][hand.region],phase,weight,surfaces[1-i].rig,offset)
				continue
			Arm.solve(surfaces[i].skeleton,hand.side,snapshots[1-i][hand.region],hand,weight)
	var look_down := fist!=null and fist.variant==2 and receiver==partner
	var belly := Vector3.ZERO
	if look_down:
		belly = surfaces[0].snapshot(["navel"]).navel.p
		# Let the eyes lead before releasing the deep authored neck bend.
		var flexion: float = feedback[0].director.flexion(delta)
		fist.look_down(surfaces[0].skeleton,belly,weight*flexion)
	var hits := [[],[]]
	if stomp:
		stomp.solve(self,hits[1],delta)
		surfaces[1].rig.set_stomp_dent(stomp.navel,0. if hits[1].is_empty() else stomp.press*weight)
	if strike:
		strike.solve(self,hits[1])
	for i in 2:
		var sk: Skeleton3D = surfaces[i].skeleton
		for hand in hands[i]:
			if navel and hand.region=="navel":
				navel.contact(surfaces[1].rig,snapshots[1].navel,hits[1],state==State.ACTIVE)
				continue
			if not hand.has("stroke"):
				Fingers.pose(sk,hand.side,hand.get("pose",{}),weight)
			if hand.region=="knee":
				continue
			if fist and hand.side=="R_":
				fist.drive(surfaces[0].rig,sk,snapshots[0],weight,delta)
				continue
			var targets: Dictionary = hand.get("pads",{}).duplicate()
			targets[hand.get("digit","Hand")] = hand.region
			for digit in targets:
				var hit: Dictionary = snapshots[1-i][targets[digit]].duplicate()
				var bone: String = hand.side+"Hand_a"
				if digit!="Hand":
					if not hand.has("stroke"):
						Fingers.refine(sk,hand.side,digit,hit.p,weight)
					bone = hand.side+digit+"_c"
				var error := sk.to_global(Fingers.pad(sk,bone)).distance_to(hit.p)
				if error<.025:
					hit.region = targets[digit]
					hit.radius = .054 if digit=="Hand" else .022
					hit.depth = .003*(1-smoothstep(.005,.025,error))
					hits[1-i].append(hit)
		for bone in _base[i]:
			_output[i][bone] = sk.get_bone_pose(bone)
	if state==State.ACTIVE:
		_detect_stimuli(hits,pulse,belly if look_down else Vector3.INF)
	var eyes := []
	for surface in surfaces:
		eyes.append((surface.coarse("L_Eye",Vector3.ZERO)+surface.coarse("R_Eye",Vector3.ZERO))*.5)
	for i in 2:
		var focus: Vector3 = belly if look_down and i==0 else eyes[1-i]
		var camera: Camera3D = _host.player._camera if actors[i]==partner and state==State.ACTIVE else null
		feedback[i].director.advance(delta,focus,eyes[i],eyes[1-i],camera)
		feedback[i].update(hits[i],weight,pulse,delta,actors[i]==receiver and (strike!=null or stomp!=null or navel!=null or fist!=null))
		if strike and i==1 and feedback[i].face:
			var face = feedback[i].face
			face.pair_gasp = maxf(face.pair_gasp,strike.exhale)
			face.pair_response += .18*strike.brace*weight
	# Solve the hair against the final lens position.
	_focus_camera(framing,delta)
	for i in 2:
		if feedback[i].secondary and ((fist and fist.variant in [1,3]) or (stomp and i==1)):
			var shield: bool = fist and fist.variant==1 and actors[i]==receiver and actor==_host.player and actor.first_person
			feedback[i].secondary.drape_pair_hair(actors[i].global_position.y,stomp!=null,delta,
				feedback[1-i].secondary,actor._camera if shield else null)


func notify_stimulus(character_or_idx, world_pos: Vector3, intensity: float, kind: String) -> void:
	var i: int = character_or_idx if character_or_idx is int else actors.find(character_or_idx)
	if i>=0 and i<feedback.size() and intensity>0.:
		feedback[i].stimulate(world_pos,intensity,kind)


func _impact(point: Vector3, pulse: float, kind: String) -> void:
	notify_stimulus(1,point,1.,kind)
	var intensity := clampf(pulse,0.,1.)
	surfaces[1].rig.strike_at(point,.56+.34*intensity,.22+.10*intensity)


# Contact edges are independent of the persistent wound and of clip time.
func _detect_stimuli(hits: Array, pulse: float, belly: Vector3) -> void:
	if strike:
		if feedback[1].director.crossing(strike.depth,strike.CONTACT,not hits[1].is_empty()):
			strike.hit_side *= -1.
			_impact(strike.tip,pulse,"strike")
	elif stomp:
		if feedback[1].director.crossing(stomp.depth,stomp.CONTACT,stomp.press>0. and not hits[1].is_empty()):
			stomp.cover_age = 0.
			_impact(stomp.ball,pulse,"stomp")
	elif navel:
		var threshold: float = navel.STAB_THRESHOLD if navel.dagger else .95
		var valid: bool = navel.depth>0. and navel.tip.distance_to(navel.goal)<=.012
		if feedback[1].director.crossing(navel.pressure,threshold,valid) or (valid and navel.puncture_started):
			notify_stimulus(1,snapshots[1].navel.p,1.,"puncture")
	elif fist:
		if feedback[0].director.crossing(fist.pulse,.86,fist.depth>0.):
			# In variant 2 the visible stimulus is the abdominal bulge.
			notify_stimulus(0,belly if belly.is_finite() else fist.origin,.78,"bulge" if belly.is_finite() else "thrust")
	elif interaction_id=="mutual_caress_1":
		for i in 2:
			if feedback[i].director.crossing(pulse,.9):
				notify_stimulus(i,snapshots[i].nipple_r.p,.46,"caress")
