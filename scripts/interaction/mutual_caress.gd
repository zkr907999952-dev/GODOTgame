extends RefCounted

const ID := "mutual_caress_1"


static func install(core, pairs: Dictionary) -> void:
	if pairs.is_empty():
		return
	var config := {"clip":pairs[ID+"_loop"],"enter":pairs[ID+"_enter"],"exit":pairs[ID+"_exit"]}
	for role in ["A","B"]:
		var left: bool = role=="A"
		config[role] = [
			{"side":"L_" if left else "R_", "region":"nipple_r" if left else "nipple_l",
			 "digit":"Middle","stroke":true,"cycles":2,"lag":.2 if left else 2.1},
			{"side":"R_" if left else "L_", "region":"pelvis_front","digit":"Middle",
			 "stroke":true,"cycles":3,"lag":1.4 if left else .1,
			 "aim":Vector3(.6,-.5 if left else -.85,0),
			 "pole":Vector3(-1,-2,0) if left else Vector3(1,1,0)}]
	core.register(ID,"手淫1",config)


const Arm = preload("arm_contact_ik.gd")
const Fingers = preload("finger_pose_solver.gd")


static func knead(secondary, index: int, phase: float, weight: float) -> void:
	if not secondary or not secondary.breasts:
		return
	var physics: BreastPhysics = secondary.breasts
	var t := phase*TAU*2 + (2.1 if index==0 else .2)
	var offset := Vector3(.004*cos(t),.007*sin(t),-.007*(1+cos(t)))
	physics.set_external_knead("L" if index==0 else "R",physics.skeleton.global_basis*offset*weight)


# The cached skinned fit can still describe locomotion in the current frame.
# Transport the rig's mouth and canal rest axis with this clip's pelvic pose.
static func canal(rig) -> PackedVector3Array:
	var hip: Transform3D = rig._anal_pose()
	if rig._canal_rest.is_empty():
		rig.vagina_canal()
	return PackedVector3Array([hip*rig.introitus_rest(),hip*rig._canal_rest.cervix_rest])


static func stroke(sk: Skeleton3D, hand: Dictionary, hit: Dictionary, phase: float, weight: float, rig) -> void:
	var side: String = hand.side
	var sign_x := 1. if side=="L_" else -1.
	var upper: bool = hand.region!="pelvis_front"
	var t: float = TAU*phase*hand.cycles + hand.lag
	var curl := .46+.05*cos(t)
	var pose := {"Thumb":{"opposition":.72,"curl":.34},"Index":{"curl":curl},
		"Middle":{"curl":curl},"Ring":{"curl":curl+.04},"Pinky":{"curl":curl+.08}}
	if not upper:
		pose.Index = {"curl":.04}
		pose.Middle = {"curl":.04}
		pose.Ring.curl = .79
		pose.Pinky.curl = .84
	Fingers.pose(sk,side,pose,weight)
	var inv := sk.get_bone_global_pose(sk.find_bone(side+"Hand_a")).affine_inverse()
	var pad := inv*Fingers.pad(sk,side+"Hand_a")
	var tip := inv*Fingers.pad(sk,side+"Middle_c")
	var index := inv*Fingers.pad(sk,side+"Index_c")
	var forward := inv*sk.get_bone_global_pose(sk.find_bone(side+"Middle_a")).origin
	var across := inv*sk.get_bone_global_pose(sk.find_bone(side+"Index_a")).origin - inv*sk.get_bone_global_pose(sk.find_bone(side+"Pinky_a")).origin
	var palm := forward.cross(across).normalized()*sign_x
	var cfg := {"offset":tip}
	if upper:
		var n: Vector3 = hit.n
		var up := Vector3.UP.slide(n).normalized().rotated(n,-.35)
		var arc := .23 if sign_x>0 else .36
		var apex: Vector3 = hit.p-n*.082
		n = n*cos(arc)+up*sin(arc)
		up = up.slide(n).normalized()
		hit.p = apex+n*.082
		hit.n = n
		var chord := tip-pad
		var half_span := chord.length()*.5
		var center: Vector3 = hit.p + up*.003*sin(t)
		hit.p = center+up*half_span-n*(.082-sqrt(maxf(0,.082*.082-half_span*half_span)))
		cfg.wrist = sk.global_basis.inverse()*Arm.frame(up,-n)*Arm.frame(chord,palm.slide(chord.normalized()).normalized()).transposed()
		cfg.pole = Vector3(sign_x,-.5 if sign_x>0 else 5.,.3)
	else:
		var line: PackedVector3Array = canal(rig)
		var axis := (line[1]-line[0]).normalized()
		var target := line[0]+axis*(.026-.012*cos(t))
		var reach: Vector3 = (axis+sk.global_basis*hand.aim).normalized()
		var normal := Vector3.UP.slide(reach).normalized()
		cfg.offset = (index+tip)*.5
		cfg.wrist = sk.global_basis.inverse()*Arm.frame(reach,normal)*Arm.frame(forward,palm).transposed()
		cfg.pole = hand.pole
		hit.p = target
		hit.n = -axis
	Arm.solve(sk,side,hit,cfg,weight)
	if not upper:
		hit.p += sk.global_basis*cfg.wrist*(tip-cfg.offset)
