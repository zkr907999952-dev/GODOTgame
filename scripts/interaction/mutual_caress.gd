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
			 "digit":"Middle","stroke":Vector2(.005,.004),"cycles":2,"lag":.2 if left else 2.1},
			{"side":"R_" if left else "L_", "region":"pelvis_front","digit":"Middle",
			 "stroke":Vector2(.004,.009),"cycles":3,"lag":1.4 if left else .1,
			 "tangent":Vector3.DOWN,"pole":Vector3(-1 if left else 1,-.3,0)}]
	core.register(ID,"手淫1",config)


static func stroke(sk: Skeleton3D, hand: Dictionary, hit: Dictionary, phase: float, weight: float) -> void:
	var n: Vector3 = hit.n
	var across := Vector3.UP.cross(n).normalized()
	var up := n.cross(across)
	var t: float = TAU*phase*hand.cycles + hand.lag
	t += .18*sin(t)
	hit.p += (across*hand.stroke.x*cos(t)+up*hand.stroke.y*sin(t))*weight
	var curl := .075+.025*cos(t)
	var pose := {"Thumb":{"opposition":.36,"curl":.11},"Index":{"curl":curl,"splay":.04},
		"Middle":{"curl":curl},"Ring":{"curl":curl+.04},"Pinky":{"curl":curl+.09,"splay":-.07}}
	preload("finger_pose_solver.gd").pose(sk,hand.side,pose,weight)
