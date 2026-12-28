extends RefCounted

const Fingers = preload("finger_pose_solver.gd")
var origin: Vector3
var axis: Vector3
var depth := 0.
var error := 0.
var support_error := 0.
var pulse := 0.
var variant := 1
var cycle := 0.


static func install(core, pairs: Dictionary) -> void:
	for number in range(1,4):
		var id := "pair_fisting_%d" % number
		if not pairs.has(id+"_loop"):
			continue
		var grip := {"Thumb":{"wrap":true,"curl":.91,"opposition":1.09,"splay":-.14}}
		for digit in ["Index","Middle","Ring","Pinky"]:
			grip[digit] = {"curl":1.,"closed":true}
		var knees := []
		if number==1:
			for side in ["L_","R_"]:
				knees.append({"side":side,"region":"knee","tangent":Vector3.DOWN,
					"pole":Vector3(1 if side=="L_" else -1,0,.35),
					"pose":{"Thumb":{"opposition":.6},"Index":{"curl":.22},"Middle":{"curl":.26},
						"Ring":{"curl":.31},"Pinky":{"curl":.36}}})
		core.register(id,"拳交%d" % number,{"clip":pairs[id+"_loop"],"enter":pairs[id+"_enter"],
			"exit":pairs[id+"_exit"],"paired_fist":true,"variant":number,"A":knees,
			"B":[{"side":"R_","region":"insert","pose":grip},
				{"side":"L_","region":"support","pole":Vector3(.65,-1,0)}]})


func targets(rig, sk: Skeleton3D, hands: Array, weight: float, offset := Vector3.ZERO, amount := -1.) -> Dictionary:
	rig._update_frame()
	origin = rig.anus_world()
	var front: Vector3 = rig._frame.basis.z
	axis = rig.anus_axis_world()
	if variant==1:
		axis = axis.slerp(front,.43).normalized()
	var angle := cycle*TAU
	pulse = amount if amount>=0 else .5-.5*cos(angle+.19*sin(angle))
	var right: Vector3 = rig._frame.basis.x
	# Keep diagonal shifts inside the contact radius. Measure depth from the shifted entry.
	var entry := right.slide(axis).normalized()
	var shift := (entry*offset.x+axis.cross(entry)*offset.y).limit_length(1.)*.032
	var side := right if sk.global_basis.x.dot(right)>0 else -right
	hands[0].tangent = sk.global_basis.inverse()*axis
	# Bias the elbow toward the outside continuation of the canal.
	# Keep a lateral component when the upper arm is almost parallel.
	hands[0].pole = -hands[0].tangent+Vector3(-.34,-.20,0)
	if variant in [2,3]:
		hands[0].axial = true
		hands[0].distribute_roll = true
	hands[1].tangent = sk.global_basis.inverse()*rig._frame.basis.y
	var support: Vector3 = origin+side*.135+rig._frame.basis.y*.091
	origin += shift
	var stroke := .21 if variant==2 else .126
	var along := lerpf(-.045,.012+stroke,amount) if amount>=0 else .012+.055*offset.z+stroke*pulse
	return {"insert":{"p":origin+axis*lerpf(-.07,along,weight),"n":side},
		"support":{"p":support,"n":side}}


func drive(rig, sk: Skeleton3D, anchors: Dictionary, weight: float, delta: float) -> void:
	var palm := sk.to_global(Fingers.pad(sk,"R_Hand_a"))
	error = palm.distance_to(anchors.insert.p)
	support_error = sk.to_global(Fingers.pad(sk,"L_Hand_a")).distance_to(anchors.support.p)
	var along := (palm-origin).dot(axis)
	var lateral := (palm-origin).slide(axis).length()
	depth = maxf(0.,along+.045) if lateral<.04 and weight>.5 else 0.
	rig.drive_pair_fist(axis,depth,delta)


func knee(surface, hand: Dictionary, weight: float) -> void:
	var sk: Skeleton3D = surface.skeleton
	var n := sk.global_basis * Vector3(.35 if hand.side=="L_" else -.35,.25,1).normalized()
	var target: Vector3 = surface.coarse(hand.side+"Foreleg_a",Vector3.ZERO)+n*.057
	preload("arm_contact_ik.gd").solve(sk,hand.side,{"p":target,"n":n},hand,weight)


func look_down(sk: Skeleton3D, belly: Vector3, weight: float) -> void:
	# Split sagittal flexion across both joints, without yaw or roll.
	var head := sk.find_bone("C_Head_a")
	for joint in [sk.find_bone("C_Neck_a"),head]:
		var frame := sk.global_transform*sk.get_bone_global_pose(head)
		var aim := frame.affine_inverse()*belly
		var pitch := clampf(atan2(-aim.y,aim.z),0.,1.35)
		var share := .46 if joint!=head else 1.
		sk.set_bone_pose_rotation(joint,sk.get_bone_pose_rotation(joint)*Quaternion(Vector3.RIGHT,pitch*share*weight))
