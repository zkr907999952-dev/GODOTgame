extends RefCounted

const Arm = preload("arm_contact_ik.gd")
const Fingers = preload("finger_pose_solver.gd")
const Props = preload("../organs/prop_meshes.gd")
const LENGTH := .248
const HANDLE := .052

var dagger: MeshInstance3D
var pulse := 0.
var _puncture_attempted := false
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


func solve(sk: Skeleton3D, hit: Dictionary, hand: Dictionary, phase: float, weight: float, active: bool, exiting: bool, offset := Vector3.ZERO) -> void:
	if exiting:
		if _release<0:
			_release = pulse
		pulse = _release*(1-smoothstep(0,.32,phase))
	else:
		pulse = .5-.5*cos(TAU*phase) if active else 0.
	var axis: Vector3 = -hit.n
	var up := Vector3.UP.slide(axis).normalized()
	hit.p += (axis.cross(up)*offset.x+up*offset.y).limit_length(1.)*.07
	goal = hit.p+axis*(lerpf(-.018,.113 if dagger else .032,pulse)+offset.z*(.045 if dagger else .018)-.025*(1-weight))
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
		var extended := (local_tip-(index+middle)*.5).normalized()
		cfg.wrist = sk.global_basis.inverse()*blade*Arm.frame(extended,palm).transposed()
	Arm.solve(sk,"R_",target,cfg,weight)
	var world := sk.global_transform*sk.get_bone_global_pose(wrist)
	# Correct residual offset from the posed chain only at full IK weight.
	if weight==1.:
		var residual: Vector3 = target.p-world*cfg.offset
		if residual.length_squared()>1e-8:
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
	if depth<=0 or tip.distance_to(goal)>.012:
		return
	if active and dagger and not _puncture_attempted:
		_puncture_attempted = true
		if not rig.navel_pierced:
			rig.navel_pierced = rig._apply_puncture_hole(hit.p,-hit.n,rig.NAVEL_PIERCE_R)
	hits.append({"region":"navel","p":hit.p,"n":hit.n,"radius":.045 if dagger else .054,
		"depth":minf(depth,.007 if dagger else .024)})
