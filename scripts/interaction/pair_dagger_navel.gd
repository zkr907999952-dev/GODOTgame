extends RefCounted

const Arm = preload("arm_contact_ik.gd")
const Fingers = preload("finger_pose_solver.gd")
const Props = preload("../organs/prop_meshes.gd")
const LENGTH := .248
const HANDLE := .052
const FINGER_PRESS := .036
const FINGER_EXTRA := .012

var dagger: MeshInstance3D
var pressure := 0.
var pulse := 0.
const STAB_THRESHOLD := .5
const NAVEL_CENTER_EPS := .05
var _navel_hold_sec := 0.
var navel_punctured := false
var puncture_started := false
var punctured := false
var puncture_point := Vector3.ZERO
var penetration := 0.
var indent := 0.
var _shift := Vector2.ZERO
var _above_threshold := false
var _seated := false
var _holes: Array[Vector2] = []
var tip: Vector3
var grip: Vector3
var goal: Vector3
var depth := 0.
var _release := -1.


static func install(core, pairs: Dictionary) -> void:
	if not pairs.has("dagger_belly_loop"):
		return
	var hold := {"Thumb":{"curl":.42,"opposition":.76},"Index":{"curl":.39},
		"Middle":{"curl":.46},"Ring":{"curl":.5},"Pinky":{"curl":.54}}
	for armed in [true,false]:
		var pose := {"Thumb":{"curl":.46,"opposition":.94},"Ring":{"curl":.76},"Pinky":{"curl":.8}}
		if armed:
			pose.Index = {"curl":.78}
			pose.Middle = {"curl":.83}
		else:
			pose.Thumb = {"curl":.54,"opposition":.44}
			pose.Index = {"paired":true}
			# Fold the free fingers at the palm before approaching the skin.
			for digit in ["Ring","Pinky"]:
				pose[digit] = {"curl":.78,"base_bend":1.58}
		core.register("pair_dagger_belly" if armed else "pair_finger_navel","匕首刺腹" if armed else "手指插脐",{
			"clip":pairs.dagger_belly_loop,"enter":pairs.dagger_belly_enter,"exit":pairs.dagger_belly_exit,
			"dagger":armed,"A":[{"side":"R_","region":"navel","pose":pose,"pole":Vector3(-.88,-1,0)},
				{"side":"L_","region":"waist_r","digit":"Middle","tangent":Vector3(0,-.65,1)}],
			"B":[{"side":"L_","pose":hold,"region":"shoulder_r","pole":Vector3(1,-.24,0)},
				{"side":"R_","pose":hold,"region":"shoulder_l","pole":Vector3(-1,-.24,0)}]})


func _init(actor: Node, armed: bool) -> void:
	if armed:
		dagger = MeshInstance3D.new()
		dagger.name = "PairDagger"
		dagger.mesh = Props.bayonet_mesh(false)
		dagger.hide()
		actor.add_child(dagger)


func clear() -> void:
	if is_instance_valid(dagger):
		dagger.hide()
		dagger.queue_free()


func solve(sk: Skeleton3D, hit: Dictionary, hand: Dictionary, phase: float, weight: float, active: bool, exiting: bool, offset := Vector3.ZERO, amount := -1., delta := 0.) -> void:
	if exiting:
		if _release<0:
			_release = pulse
		pulse = _release*(1-smoothstep(0,.32,phase))
	else:
		pulse = amount if amount>=0 else (.5-.5*cos(TAU*phase) if active else 0.)
	_shift = Vector2(offset.x,offset.y).limit_length(1.)
	var axis: Vector3 = -hit.n
	var up := Vector3.UP.slide(axis).normalized()
	hit.p += (axis.cross(up)*offset.x+up*offset.y).limit_length(1.)*.07
	var bias := 0. if amount>=0 else offset.z*(.045 if dagger else .018)
	var reach := .113 if dagger else FINGER_PRESS+FINGER_EXTRA
	pressure = pulse+bias/reach
	# In automatic playback the hand approaches from outside the skin.
	var approach := 0. if amount>=0 else .018*(1.-smoothstep(0.,.15,pressure))
	_above_threshold = dagger!=null and pressure>=STAB_THRESHOLD
	if active and not dagger and _shift.length()<=NAVEL_CENTER_EPS and pressure>=.95:
		_navel_hold_sec += delta
	else:
		_navel_hold_sec = 0.
	puncture_started = not navel_punctured and _navel_hold_sec>=3.-1e-6
	navel_punctured = _navel_hold_sec>=3.-1e-6
	penetration = 0.
	if dagger:
		indent = .007*smoothstep(0.,STAB_THRESHOLD,pressure)
		penetration = maxf(0.,pressure-STAB_THRESHOLD)*(.113-.007)/(1.-STAB_THRESHOLD)
	else:
		indent = FINGER_PRESS*clampf(pressure,0.,1.)
		if navel_punctured:
			penetration = FINGER_EXTRA
	goal = hit.p+axis*(minf(0.,pressure*reach)-approach+indent+penetration-.025*(1-weight))
	Fingers.pose(sk,"R_",hand.pose,weight)
	var wrist := sk.find_bone("R_Hand_a")
	var inv := sk.get_bone_global_pose(wrist).affine_inverse()
	var index := inv*sk.get_bone_global_pose(sk.find_bone("R_Index_a")).origin
	var middle := inv*sk.get_bone_global_pose(sk.find_bone("R_Middle_a")).origin
	var pinky := inv*sk.get_bone_global_pose(sk.find_bone("R_Pinky_a")).origin
	var across := (index-pinky).normalized()
	var palm := across.cross(middle).normalized()
	var local_tip := inv*((Fingers.pad(sk,"R_Index_c")+Fingers.pad(sk,"R_Middle_c"))*.5)
	var cfg := {"pole":hand.pole}
	var target := {"p":goal,"n":hit.n}
	var blade := Arm.frame(axis,Vector3.DOWN.slide(axis).normalized())
	if dagger:
		cfg.offset = inv*Fingers.pad(sk,"R_Hand_a")+palm*.013
		cfg.wrist = sk.global_basis.inverse()*blade*Arm.frame(across,middle.normalized()).transposed()
		target.p -= axis*(LENGTH-HANDLE)
	else:
		cfg.offset = local_tip
		cfg.pole = Vector3(-1,-.58,-.8)
		cfg.anatomical = true
		cfg.distribute_roll = true
		# Aim the wrist-to-pad axis just off normal to leave forearm clearance.
		blade = Basis(up,.337)*blade
		var extended := local_tip.normalized()
		cfg.wrist = sk.global_basis.inverse()*blade*Arm.frame(extended,palm.slide(extended).normalized()).transposed()
	Arm.solve(sk,"R_",target,cfg,weight)
	var world := sk.global_transform*sk.get_bone_global_pose(wrist)
	# Correct residual offset from the posed chain only at full IK weight.
	if weight==1.:
		var contact: Vector3 = target.p
		for iteration in (1 if dagger else 4):
			var residual: Vector3 = contact-world*cfg.offset
			if residual.length_squared()<=(1e-8 if dagger else 1e-12):
				break
			target.p += residual
			Arm.solve(sk,"R_",target,cfg,weight)
			world = sk.global_transform*sk.get_bone_global_pose(wrist)
	grip = world*cfg.offset
	tip = grip
	if dagger:
		var held: Basis = (world.basis*Arm.frame(across,middle.normalized())).orthonormalized()
		dagger.global_transform = Transform3D(held,grip-held.y*HANDLE)
		dagger.visible = weight>.35
		tip = dagger.to_global(Vector3.UP*LENGTH)
	depth = (tip-hit.p).dot(axis)


func contact(rig: Node, hit: Dictionary, hits: Array, active: bool) -> void:
	if not active or not _above_threshold:
		_seated = false
		punctured = false
	if not active or tip.distance_to(goal)>.012:
		_navel_hold_sec = 0.
		navel_punctured = false
		return
	if depth<=0:
		return
	if navel_punctured and not rig.navel_pierced:
		# Project the actual pads back to the unindented contact plane.
		puncture_point = tip+hit.n*depth
		punctured = rig._pierce_navel(puncture_point,-hit.n)
	if _above_threshold:
		puncture_point = hit.p
		# Cut once on entry. Never rebuild the skin while dragging a seated blade.
		if not _seated:
			punctured = _cut(rig,hit)
			_seated = true
	var radius := .045+.009*clampf(penetration/.106,0.,1.) if dagger else .054
	hits.append({"region":"navel","p":hit.p,"n":hit.n,"radius":radius,
		"depth":minf(depth,indent)})


func _cut(rig: Node, hit: Dictionary) -> bool:
	for location in _holes:
		if location.distance_to(_shift)*.07<rig.NAVEL_PIERCE_R:
			return true
	var center := _shift.length()<=NAVEL_CENTER_EPS
	if center and rig.navel_pierced:
		return true
	if not rig._apply_puncture_hole(hit.p,-hit.n,rig.NAVEL_PIERCE_R,dagger.global_basis.z,4.0):
		return false
	_holes.append(_shift)
	if center:
		rig.navel_pierced = true
	return true
