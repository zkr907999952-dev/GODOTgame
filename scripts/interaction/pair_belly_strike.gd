extends RefCounted

const Arm = preload("arm_contact_ik.gd")
const Fingers = preload("finger_pose_solver.gd")
const Stance = preload("pair_stomp_belly.gd")
const CONTACT := .65
var variant: int
var depth := .22
var reaction := .22
var press := 0.
var site := Vector3.ZERO
var tip := Vector3.ZERO
var sink := 0.
var clinch_error := 0.
var hook := false
var brace := 0.
var exhale := 0.
var hit_side := 1.
var _previous := 0.
var _grip := Fingers.fist()


static func install(core, pairs: Dictionary) -> void:
	for number in range(1,4):
		var id := "pair_belly_strike_"+str(number)
		if pairs.has(id+"_loop"):
			core.register(id,"腹击交"+str(number),{"strike":number,"clip":pairs[id+"_loop"],
				"enter":pairs[id+"_enter"],"exit":pairs[id+"_exit"]})


func _init(number: int) -> void:
	variant = number


func sample(core, manual: float) -> void:
	if core.state!=core.State.ACTIVE:
		depth = .22
	elif manual>=0.:
		depth = manual
	else:
		var t: float = core.phase
		if variant==1 and t<_previous:
			hook = not hook
		_previous = t
		depth = .22*(1.-smoothstep(0,.25,t))+smoothstep(.255,.52,t)-.78*smoothstep(.61,.94,t)
	press = maxf(0.,(depth-CONTACT)/(1.-CONTACT))
	if manual<0.:
		press *= 1.+.42*core.offset.z
	reaction = minf(depth,CONTACT)+(1.-CONTACT)*minf(1.,press)
	sink = (.046 if variant==2 else .045)*press


static func shift(sk: Skeleton3D, delta: Vector3) -> void:
	var hip := sk.find_bone("C_Hip_a")
	var parent := sk.get_bone_parent(hip)
	if parent>=0:
		delta = sk.get_bone_global_pose(parent).basis.inverse()*delta
	sk.set_bone_pose_position(hip,sk.get_bone_pose_position(hip)+delta)


# Layer the time response over the depth-driven pose. A held manual
# strike stays folded while the initial flinch and breath subside.
func _response(core, sk: Skeleton3D, delta: float) -> void:
	var age: float = core.feedback[1].director.age+delta
	var t: float = core._elapsed
	var weight: float = core.weight
	var force: float = [0.,.85,.68,1.][variant]
	if variant!=2:
		var hip := sk.find_bone("C_Hip_a")
		sk.set_bone_pose_rotation(hip,Quaternion(Vector3.RIGHT,-.16*press*weight)*sk.get_bone_pose_rotation(hip))
	var breath := sin(t*3.1)
	var recoil := smoothstep(0.,.10,age)*(1.-smoothstep(.14,.58,age))
	brace = smoothstep(.23,.61,depth)*(1.-smoothstep(.64,.87,depth))
	exhale = force*recoil*weight
	var sway := .006*sin(t*4.6)+hit_side*exhale*.016
	shift(sk,Vector3(sway*weight,.003*breath*weight-.012*exhale,-.009*brace*weight))
	# The lower back releases before the upper back. Keep the variation
	# tied to actual contacts so scrubbing through a held hit is stable.
	for j in 3:
		var idx := sk.find_bone("C_Spine_"+"abc"[j])
		var tail := smoothstep(.02,.13,age)*(1.-smoothstep(.17,.44+.095*j,age))
		var pitch := (.022+.012*hit_side)*force*tail+.006*brace-.004*breath
		var bend := Basis(Vector3.RIGHT,pitch*weight)*Basis(Vector3.BACK,sway*.45*weight)
		Arm.orient(sk,idx,bend*sk.get_bone_global_pose(idx).basis,1.)
	for side in ["L_","R_"]:
		var idx := sk.find_bone(side+"Shoulder_a")
		var hunch := Basis(Vector3.BACK,(.12*exhale+.035*brace*weight)*(1. if side=="L_" else -1.))
		Arm.orient(sk,idx,hunch*sk.get_bone_global_pose(idx).basis,1.)
	var neck := sk.find_bone("C_Neck_a")
	Arm.orient(sk,neck,Basis(Vector3.RIGHT,.065*brace*weight+.12*exhale)*sk.get_bone_global_pose(neck).basis,1.)


func stance(core, delta: float) -> void:
	var sk: Skeleton3D = core.surfaces[1].skeleton
	_response(core,sk,delta)
	# Yield away from the blow, including lateral weight transfer on flank hits.
	# Allow for the interpolated chest offset between physics samples at rest.
	var clearance := .016 * float(core.weight) * (1.0 - clampf(press, 0.0, 1.0)) if variant == 2 else 0.0
	shift(sk,Vector3(-.032*core.offset.x,0,-.057)*press - Vector3.BACK * clearance)
	for side in ["L_","R_"]:
		var x := .135 if side=="L_" else -.135
		var lift := .041*sin(PI*minf(press,1.)) if variant==3 else 0.
		Stance.leg(sk,side,Vector3(x,.11655+lift,0),Basis(Vector3.RIGHT,lift*6.),Basis.IDENTITY,core.weight)


func elbow(sk: Skeleton3D, goal: Vector3, lift: float, weight: float, aim_offset: Vector3) -> void:
	var upper := sk.find_bone("R_UpperArm_a")
	var fore := sk.find_bone("R_Forearm_a")
	var hand := sk.find_bone("R_Hand_a")
	var a := sk.get_bone_global_pose(upper).origin
	var u := sk.get_bone_global_rest(upper)
	var f := sk.get_bone_global_rest(fore)
	var h := sk.get_bone_global_rest(hand)
	var span := f.origin-u.origin
	# Drive the shoulder with the pelvis so the humerus never stretches.
	var line := (goal-a).normalized().slerp(Vector3(-.86,.24,.45).normalized(),lift)
	# Angle the upper arm toward off-centre hits instead of pulling the grip loose.
	var drive := Vector3(-.49,.28,1).normalized()*span.length()+aim_offset*.85
	line = line.slerp(drive.normalized(),.98*(1.-lift))
	var point := a+line*span.length()
	shift(sk,(goal-point)*(1.-lift)*weight)
	var parent := sk.get_bone_parent(upper)
	var base := sk.get_bone_global_pose(parent).basis*sk.get_bone_global_rest(parent).basis.inverse()
	var swing := Basis(Quaternion((base*span).normalized(),line))*base
	Arm.orient(sk,upper,swing*u.basis,weight)
	var folded := (Vector3(.62,.78,-.32)-line*.4).normalized()
	var lower := Basis(Quaternion((h.origin-f.origin).normalized(),folded))
	Arm.orient(sk,fore,lower*f.basis,weight)
	Arm.orient(sk,hand,lower*h.basis,weight)


func solve(core, hits: Array) -> void:
	var sk: Skeleton3D = core.surfaces[0].skeleton
	var other: Skeleton3D = core.surfaces[1].skeleton
	var hit: Dictionary = core.snapshots[1].navel
	var offset: Vector3 = core.offset
	var weight: float = core.weight
	var lift := maxf(0.,1.-depth/CONTACT)
	var normal: Vector3 = hit.n.normalized()
	var right := sk.global_basis.x.slide(normal).normalized()
	var up := right.cross(normal).normalized()
	if up.y<0.:
		up = -up
	site = hit.p+right*.105*offset.x-up*.105*offset.y-normal*.028*offset.x*offset.x
	var goal := site-normal*sink
	# Step outside the guard so the two heads pass on opposite sides.
	if variant==2:
		var chest := sk.find_bone("C_Spine_d")
		shift(sk,Vector3.FORWARD*(.032+.13*depth)*lift*weight)
		# Roll toward the striking elbow so the opposite shoulder stays up.
		var lean := Basis(Vector3.FORWARD,-.24+.32*lift)*Basis(Vector3.UP,.6-.38*lift)
		lean *= Basis(Vector3.RIGHT,-1.02+.21*lift)
		Arm.orient(sk,chest,lean*sk.get_bone_global_pose(chest).basis,weight)
	else:
		var chest := sk.find_bone("C_Spine_c")
		var turn_back := Basis(Vector3.UP,-.18*depth-.25*sin(PI*minf(1.,press)))
		Arm.orient(sk,chest,turn_back*Basis(Vector3.RIGHT,-.11)*sk.get_bone_global_pose(chest).basis,weight)
		shift(sk,Vector3(.17,.015*(1.-lift) if variant==3 else 0.,-.061+.052*(1.-lift)-.116*press)*weight)
	if variant==2:
		elbow(sk,sk.to_local(goal),lift,weight,sk.global_basis.inverse()*(site-hit.p))
		# Clear the chest as the elbow passes the guard, fading to zero
		# at contact so the planted elbow stays on the abdominal target.
		var arc := .084*sin(PI*lift)*(1.45-lift)
		arc += .008*smoothstep(0.,.12,lift)*(1.-smoothstep(.18,.31,lift))
		shift(sk,Vector3.FORWARD*arc*weight)
	else:
		var rising := variant==3
		var right_collar := sk.find_bone("R_Shoulder_a")
		Arm.orient(sk,right_collar,Basis(Vector3.UP,.49*depth)*sk.get_bone_global_pose(right_collar).basis,weight)
		var chamber := Vector3(-.14,.9,.035) if rising else Vector3(-.31 if hook else -.18,1.22,.23)
		# Keep a bend reserve at full extension, even across the far flank.
		var a := sk.get_bone_global_pose(sk.find_bone("R_UpperArm_a")).origin
		var b := sk.get_bone_global_rest(sk.find_bone("R_Forearm_a")).origin
		var reach := b.distance_to(sk.get_bone_global_rest(sk.find_bone("R_UpperArm_a")).origin)
		reach += b.distance_to(sk.get_bone_global_rest(sk.find_bone("R_Middle_a")).origin)
		var target := sk.to_local(goal).lerp(chamber,lift)
		var span := target-a
		shift(sk,(span-span.limit_length(reach*.989))*weight)
		var pole := Vector3(-1.,-.24,0) if hook else Vector3(-.32,-1.,-.28)
		Arm.solve(sk,"R_",{"p":sk.to_global(target),"n":normal},
			{"punch":true,"pole":pole,"roll":-.7 if rising else .52,"anatomical":true,"distribute_roll":true},weight)
	Fingers.pose(sk,"R_",_grip,weight)
	var endpoint := sk.find_bone("R_Forearm_a" if variant==2 else "R_Middle_a")
	tip = sk.to_global(sk.get_bone_global_pose(endpoint).origin)
	# Compensate for small bind/pose scale differences before planting the feet.
	if lift==0. and weight==1.:
		shift(sk,sk.to_local(goal)-sk.to_local(tip))
		tip = sk.to_global(sk.get_bone_global_pose(endpoint).origin)
	var skin: Dictionary = core.snapshots[1]
	var guard: Dictionary = skin.shoulder_r
	var grab: Vector3 = guard.p+guard.n*.009
	Fingers.pose(sk,"L_",{"Index":{"curl":.6},"Middle":{"curl":.65},"Ring":{"curl":.65},"Pinky":{"curl":.7}},weight)
	var reach_dir := sk.to_local(grab)-sk.get_bone_global_pose(sk.find_bone("L_UpperArm_a")).origin
	# Share the reach with the clavicle, capped at 35 degrees even when
	# the target is almost opposite the bind direction.
	var collar := sk.find_bone("L_Shoulder_a")
	var socket := sk.get_bone_global_pose(collar)
	var span := sk.get_bone_global_pose(sk.find_bone("L_UpperArm_a")).origin-socket.origin
	var protract := lerpf(.22,.61,smoothstep(.31,.52,reach_dir.length()))*weight
	var turn := Quaternion(span.normalized(),reach_dir.normalized())
	Arm.orient(sk,collar,Basis(Quaternion.IDENTITY.slerp(turn,protract/maxf(.61,turn.get_angle())))*socket.basis,1.)
	# As the arm extends, let the palm roll onto the shoulder instead of
	# forcing the wrist to remain flush with the front of the deltoid.
	var line := sk.global_basis*reach_dir.normalized()
	var palm_normal: Vector3 = guard.n
	palm_normal = palm_normal.lerp(palm_normal.slide(line),.36*smoothstep(.44,.54,reach_dir.length())).normalized()
	Arm.solve(sk,"L_",{"p":grab,"n":palm_normal},{"anatomical":true,"tangent":reach_dir.normalized(),"pole":Vector3(.8,-1,-.2),"twist_limit":.75},weight)
	clinch_error = sk.to_global(Fingers.pad(sk,"L_Hand_a")).distance_to(guard.p)
	for side in ["L_","R_"]:
		var sign_x := 1. if side=="L_" else -1.
		var stride := .245 if variant==3 else .155
		Stance.leg(sk,side,Vector3(.164*sign_x,.11655,stride*sign_x),Basis.IDENTITY,Basis.IDENTITY,weight)
		var waist: Dictionary = skin.waist_l if sign_x>0 else skin.waist_r
		Arm.solve(other,side,{"p":waist.p+waist.n*.009,"n":waist.n},
			{"anatomical":true,"pole":Vector3(sign_x,0,-.35),"tangent":Vector3(0,-.5,1)},weight)
	if sink>0. and tip.distance_to(goal)<.02:
		hits.append({"region":"navel","p":tip+normal*sink,"n":normal,"radius":.063 if variant==2 else .087,"depth":sink})
