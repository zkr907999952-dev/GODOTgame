extends RefCounted

const Fingers = preload("finger_pose_solver.gd")
var origin: Vector3
var axis: Vector3
var depth := 0.
var error := 0.
var support_error := 0.
var pulse := 0.
var cycle := 0.


static func install(core, pairs: Dictionary) -> void:
	for number in range(1,4):
		var id := "pair_fisting_%d" % number
		if not pairs.has(id+"_loop"):
			continue
		var grip := {"Thumb":{"curl":.54,"opposition":.97},"Index":{"curl":.76},
			"Middle":{"curl":.82},"Ring":{"curl":.85},"Pinky":{"curl":.87}}
		core.register(id,"拳交%d" % number,{"clip":pairs[id+"_loop"],"enter":pairs[id+"_enter"],
			"exit":pairs[id+"_exit"],"paired_fist":true,
			"B":[{"side":"R_","region":"insert","pose":grip},
				{"side":"L_","region":"support","pole":Vector3(.65,-1,0)}]})


func targets(rig, sk: Skeleton3D, hands: Array, weight: float) -> Dictionary:
	rig._update_frame()
	origin = rig.anus_world()
	var front: Vector3 = rig._frame.basis.z
	axis = rig.anus_axis_world().slerp(front,.43).normalized()
	var angle := cycle*TAU
	pulse = .5-.5*cos(angle+.19*sin(angle))
	var right: Vector3 = rig._frame.basis.x
	var side := right if sk.global_basis.x.dot(right)>0 else -right
	hands[0].tangent = sk.global_basis.inverse()*axis
	# Bias the elbow toward the outside continuation of the canal.
	# Keep a lateral component when the upper arm is almost parallel.
	hands[0].pole = -hands[0].tangent+Vector3(-.34,-.20,0)
	hands[1].tangent = sk.global_basis.inverse()*rig._frame.basis.y
	return {"insert":{"p":origin+axis*lerpf(-.07,.028+.157*pulse,weight),"n":side},
		"support":{"p":origin+side*.135+rig._frame.basis.y*.091,"n":side}}


func drive(rig, sk: Skeleton3D, anchors: Dictionary, weight: float, delta: float) -> void:
	var palm := sk.to_global(Fingers.pad(sk,"R_Hand_a"))
	error = palm.distance_to(anchors.insert.p)
	support_error = sk.to_global(Fingers.pad(sk,"L_Hand_a")).distance_to(anchors.support.p)
	var along := (palm-origin).dot(axis)
	var lateral := (palm-origin).slide(axis).length()
	depth = maxf(0.,along+.045) if lateral<.04 and weight>.5 else 0.
	rig.drive_pair_fist(axis,depth,delta)
