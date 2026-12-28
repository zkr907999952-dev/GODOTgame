extends RefCounted

const ID := "mutual_caress_1"


static func install(core, pairs: Dictionary) -> void:
	if pairs.is_empty():
		return
	var config := {"clip":pairs[ID+"_loop"],"enter":pairs[ID+"_enter"],"exit":pairs[ID+"_exit"]}
	for role in ["A","B"]:
		var left: bool = role=="A"
		# Stagger elbow planes so the two forearms can pass each other.
		config[role] = [
			{"side":"L_" if left else "R_", "region":"nipple_r" if left else "nipple_l",
			 "digit":"Middle","stroke":true,"cycles":2,"lag":.2 if left else 2.1,
			 "pole":Vector3(.43,1.874,.996) if left else Vector3(.1,3.657,-1.475)},
			{"side":"R_" if left else "L_", "region":"pelvis_front","digit":"Middle",
			 "stroke":true,"cycles":3,"lag":1.4 if left else .1,
			 "bias":Vector3(.1184,.0108,.0058) if left else Vector3(.1522,-.2329,.0166),
			 "pole":Vector3(-.465,-.232,-.152) if left else Vector3(-.323,-1.022,1.592)}]
	core.register(ID,"手淫1",config)


const Arm = preload("arm_contact_ik.gd")
const Fingers = preload("finger_pose_solver.gd")


static func knead(secondary, index: int, phase: float, weight: float, depth := 0.) -> void:
	if not secondary or not secondary.breasts:
		return
	var physics: BreastPhysics = secondary.breasts
	var t := phase*TAU*2 + (2.1 if index==0 else .2)
	var offset := Vector3(.004*cos(t),.007*sin(t),-.007*(1+cos(t)))
	physics.set_external_knead("L" if index==0 else "R",physics.skeleton.global_basis*offset*weight*(1.+.4*depth))


# The cached skinned fit can still describe locomotion in the current frame.
# Transport the rig's mouth and canal rest axis with this clip's pelvic pose.
static func canal(rig) -> PackedVector3Array:
	var hip: Transform3D = rig._anal_pose()
	if rig._canal_rest.is_empty():
		rig.vagina_canal()
	return PackedVector3Array([hip*rig.introitus_rest(),hip*rig._canal_rest.cervix_rest])


static func stroke(sk: Skeleton3D, hand: Dictionary, hit: Dictionary, phase: float, weight: float, rig, offset := Vector3.ZERO) -> void:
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
		var shift := (up.cross(n)*offset.x+up*offset.y).limit_length(1.)*.035
		var arc := .23 if sign_x>0 else .36
		var apex: Vector3 = hit.p-n*.082
		n = n*cos(arc)+up*sin(arc)
		up = up.slide(n).normalized()
		if shift != Vector3.ZERO:
			n = (n+shift/.082).normalized()
			up = up.slide(n).normalized()
		hit.p = apex+n*(.082-.009*offset.z)
		hit.n = n
		var chord := tip-pad
		var half_span := chord.length()*.5
		var center: Vector3 = hit.p + up*.003*sin(t)
		hit.p = center+up*half_span-n*(.082-sqrt(maxf(0,.082*.082-half_span*half_span)))
		cfg.wrist = sk.global_basis.inverse()*Arm.frame(up,-n)*Arm.frame(chord,palm.slide(chord.normalized()).normalized()).transposed()
		cfg.pole = hand.pole
	else:
		var line: PackedVector3Array = canal(rig)
		var axis := (line[1]-line[0]).normalized()
		var tangent: Vector3 = rig._anal_pose().basis.z.slide(axis).normalized()
		var travel := .018+.009*sin(t)
		var target := line[0]+tangent*travel-axis*(.0096+.003*cos(t))
		target += (axis.cross(tangent)*offset.x+tangent*offset.y).limit_length(1.)*.022+axis*.009*offset.z
		var shoulder := sk.to_global(sk.get_bone_global_pose(sk.find_bone(side+"UpperArm_a")).origin)
		var reach: Vector3 = ((target-shoulder).normalized()+sk.global_basis*hand.bias).normalized()
		var normal := Vector3.UP.slide(reach).normalized()
		cfg.offset = (index+tip)*.5
		cfg.distribute_roll = true
		cfg.wrist = sk.global_basis.inverse()*Arm.frame(reach,normal)*Arm.frame(forward,palm).transposed()
		cfg.pole = hand.pole
		hit.p = target
		hit.n = -axis
	Arm.solve(sk,side,hit,cfg,weight)
	if not upper:
		# The live rig includes twist helpers and secondary motion. Correct
		# the measured pad residual once, retaining the original contact goal.
		if weight>=.999:
			var actual := sk.to_global((Fingers.pad(sk,side+"Index_c")+Fingers.pad(sk,side+"Middle_c"))*.5)
			var correction: Vector3 = (hit.p-actual).limit_length(.012)
			Arm.solve(sk,side,{"p":hit.p+correction*.3,"n":hit.n},cfg,weight)
		hit.p += sk.global_basis*cfg.wrist*(tip-cfg.offset)
