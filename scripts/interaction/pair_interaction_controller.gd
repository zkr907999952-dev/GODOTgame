extends Node

const Resolver = preload("surface_anchor_resolver.gd")
const Arm = preload("arm_contact_ik.gd")
const Fingers = preload("finger_pose_solver.gd")
const Feedback = preload("contact_feedback.gd")
const Clips = preload("pair_clip_player.gd")
enum State { IDLE, ALIGN, ENTER, ACTIVE, EXIT, ABORT }
signal changed(state: State)

var state := State.IDLE
var registry := {}
var phase := 0.0
var speed := 1.0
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
var _exceptions := []
var _exit_weight := 0.0
var weight := 0.0


func setup(host: Node) -> void:
	_host = host
	process_priority = 900000
	set_process(false)
	host.interaction_ended.connect(_ended)
	preload("mutual_caress.gd").install(self,Clips.load_pairs("res://assets/characters/tifa/pair-clips.json"))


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
			if hand.get("side","") not in ["L_","R_"] or hand.side in sides or not Resolver.Data.TRIANGLES.has(hand.get("region","")):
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


func begin(id: String, partner: Node3D) -> bool:
	if state!=State.IDLE or not registry.has(id) or _host.player.weapon_drawn():
		return false
	var config: Dictionary = registry[id].config
	if not is_instance_valid(partner) or not _host.begin_interaction(partner,id):
		return false
	_config = config
	actors = [_host.player,partner]
	_start = partner.global_transform
	# Overlapping locomotion capsules would shove both actors on every physics tick.
	for i in 2:
		if actors[1-i] not in actors[i].get_collision_exceptions():
			actors[i].add_collision_exception_with(actors[1-i])
			_exceptions.append(i)
	_locked = actors[0].input_locked
	actors[0].input_locked = true
	speed = config.get("speed",1.0)
	for i in 2:
		var actor = actors[i]
		var sk: Skeleton3D = actor.get_skeleton()
		surfaces.append(Resolver.new(sk,actor.get_organs()))
		feedback.append(Feedback.new(actor))
		var owned := {sk.find_bone("C_Spine_d"):true}
		var role: String = ["A","B"][i]
		if config.has("clip"):
			for bone in config.clip[role].bones:
				owned[sk.find_bone(bone)] = true
		for hand in config.get(role,[]):
			for suffix in ["UpperArm_a","Forearm_a","Hand_a","ForearmTwist"]:
				owned[sk.find_bone(hand.side+suffix)] = true
			for digit in Fingers.DIGITS:
				for link in ["a","b","c"]:
					owned[sk.find_bone(hand.side+digit+"_"+link)] = true
		_base.append(owned)
		_output.append({})
	set_process(true)
	_change(State.ALIGN)
	return true


func _change(next: State) -> void:
	state = next
	_elapsed = 0
	changed.emit(next)


func finish() -> void:
	if state in [State.ALIGN, State.ENTER, State.ACTIVE]:
		_exit_weight = weight
		_change(State.EXIT)


func _ended(c, _id, reason) -> void:
	if not actors.is_empty() and actors[1]==c:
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
	for i in 2:
		_restore(i)
		feedback[i].clear()
	if is_instance_valid(actors[0]):
		actors[0].input_locked = _locked
		actors[0].pair_framing = 0
	for i in _exceptions:
		if is_instance_valid(actors[i]) and is_instance_valid(actors[1-i]):
			actors[i].remove_collision_exception_with(actors[1-i])
	_exceptions.clear()
	var partner = actors[1]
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
	if is_instance_valid(_host) and is_instance_valid(partner) and _host.interacting_with(partner):
		_host.end_interaction(partner,reason)
	_change(State.IDLE)


func _process(delta: float) -> void:
	if state==State.IDLE:
		return
	if not is_instance_valid(actors[0]) or not is_instance_valid(actors[1]) or not _host.interacting_with(actors[1]) \
			or not _host._player_ready() or not _host.idle(actors[1]) or actors[0].weapon_drawn() \
			or actors[0].global_position.distance_to(actors[1].global_position)>_config.get("break_distance",2.5):
		abort("unavailable")
		return
	_elapsed += delta
	var clip: Dictionary = _config.get("clip",{})
	var duration: float = _config.get("duration",clip.get("dur",1.0))
	phase = fposmod(phase + delta*speed/maxf(duration,.001),1.0)
	var root_offset: Array = _config.get("offset",clip.get("offset",[0,0,.45]))
	var yaw: float = _config.get("yaw",clip.get("yaw",PI))
	var facing: Basis = surfaces[0].skeleton.global_basis.orthonormalized()
	var root_frame := Transform3D(Basis(Vector3.UP,atan2(facing.z.x,facing.z.z)),actors[0].global_position)
	var goal: Transform3D = root_frame*Transform3D(Basis(Vector3.UP,yaw),Vector3(root_offset[0],root_offset[1],root_offset[2]))
	var stage: Dictionary = _config.get("enter" if state==State.ENTER else "exit",{}) if state in [State.ENTER,State.EXIT] else {}
	var t := clampf(_elapsed/float(stage.get("dur",.22)),0,1)
	if not stage.is_empty():
		clip = stage
		phase = t
	if state==State.ALIGN:
		actors[1].global_transform = _start.interpolate_with(goal,smoothstep(0,1,t))
		if t>=1:
			# Root alignment is scripted displacement, not an impulse.
			var secondary = feedback[1].secondary
			if secondary and secondary.breasts:
				secondary.breasts.reset()
			_change(State.ENTER)
		return
	if state!=State.EXIT:
		actors[1].global_transform = goal
	if state==State.ENTER:
		weight = smoothstep(0,1,t)
		if t>=1:
			if not stage.is_empty():
				phase = 0
				clip = _config.clip
			_change(State.ACTIVE)
	elif state==State.EXIT:
		weight = _exit_weight*(1-smoothstep(0,1,t))
		if not stage.is_empty() and _exit_weight>0:
			actors[1].global_position = goal.origin + root_frame.basis.z*.23*smoothstep(.35,1,t)
		if t>=1:
			_cleanup("finished")
			return
	actors[0].pair_framing = weight
	_solve(clip)


func _solve(clip: Dictionary) -> void:
	var hands := [_config.get("A",[]),_config.get("B",[])]
	var phases := [phase,fposmod(phase+float(_config.get("phase_offset",0)),1.0)]
	for i in 2:
		_restore(i)
		var sk: Skeleton3D = surfaces[i].skeleton
		for bone in _base[i]:
			_base[i][bone] = sk.get_bone_pose(bone)
		if not clip.is_empty():
			Clips.apply(actors[i],clip[["A","B"][i]],phases[i],weight,is_same(clip,_config.get("clip")))
	snapshots.clear()
	for i in 2:
		var sk: Skeleton3D = surfaces[i].skeleton
		var spine := sk.find_bone("C_Spine_d")
		var breath := Quaternion(Vector3.RIGHT,.004*sin(TAU*phases[i])*weight)
		sk.set_bone_pose_rotation(spine,sk.get_bone_pose_rotation(spine)*breath)
	for i in 2:
		var keys := []
		for hand in hands[1-i]:
			keys.append(hand.region)
			keys.append_array(hand.get("pads",{}).values())
		snapshots.append(surfaces[i].snapshot(keys))
	for i in 2:
		for hand in hands[i]:
			if hand.has("stroke"):
				preload("mutual_caress.gd").stroke(surfaces[i].skeleton,hand,snapshots[1-i][hand.region],phase,weight)
			Arm.solve(surfaces[i].skeleton,hand.side,snapshots[1-i][hand.region],hand,weight)
	var hits := [[],[]]
	for i in 2:
		var sk: Skeleton3D = surfaces[i].skeleton
		for hand in hands[i]:
			if not hand.has("stroke"):
				Fingers.pose(sk,hand.side,hand.get("pose",{}),weight)
			var targets: Dictionary = hand.get("pads",{}).duplicate()
			targets[hand.get("digit","Hand")] = hand.region
			for digit in targets:
				var hit: Dictionary = snapshots[1-i][targets[digit]].duplicate()
				var bone: String = hand.side+"Hand_a"
				if digit!="Hand":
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
	for i in 2:
		feedback[i].update(hits[i],surfaces[1-i].coarse("C_Head_a",Vector3.ZERO),weight)
