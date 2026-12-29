extends RefCounted

const Arm = preload("arm_contact_ik.gd")
var press := 0.
var ball := Vector3.ZERO
var navel := Vector3.ZERO
const CONTACT := .62
const SUPPORT := Vector3(.104,.11655,.003)
var depth := .36
var _last_depth := .36
var _force := 1.


static func install(core, pairs: Dictionary) -> void:
	if pairs.has("stomp_belly_loop"):
		core.register("pair_stomp_belly","踩腹",{"stomp":true,"clip":pairs.stomp_belly_loop,
			"enter":pairs.stomp_belly_enter,"exit":pairs.stomp_belly_exit})


func focus(acting: bool) -> Vector3:
	return navel.lerp(ball,.5 if acting else .32)+Vector3.UP*(.04 if acting else .16)


# Solve the knee on the intersection circle of the two fixed-length links.
static func leg(sk: Skeleton3D, side: String, ankle: Vector3, foot: Basis, toe: Basis, weight: float) -> void:
	var thigh := sk.find_bone(side+"UpperLeg_a")
	var shin := sk.find_bone(side+"Foreleg_a")
	var end := sk.find_bone(side+"Foot_a")
	var digit := sk.find_bone(side+"Toe_a")
	var hip := sk.get_bone_global_pose(thigh).origin
	var a := sk.get_bone_global_rest(thigh)
	var b := sk.get_bone_global_rest(shin)
	var c := sk.get_bone_global_rest(end)
	var upper := b.origin-a.origin
	var lower := c.origin-b.origin
	var axis := (ankle-hip).normalized()
	var d := clampf(ankle.distance_to(hip),.04,upper.length()+lower.length()-.00001)
	var along := (upper.length_squared()-lower.length_squared()+d*d)/(2*d)
	var pole := Vector3(.035,0,1) if side=="R_" else Vector3(.12,0,1)
	var bend := pole.slide(axis).normalized()
	var knee := axis*along+bend*sqrt(maxf(0,upper.length_squared()-along*along))
	var calf := axis*d-knee
	var lateral := bend.cross(axis).normalized()
	for link in [[thigh,a,upper,knee],[shin,b,lower,calf]]:
		var rot := Arm.frame(link[3].normalized(),lateral)*Arm.frame(link[2].normalized(),Vector3.RIGHT).transposed()
		Arm.orient(sk,link[0],rot*link[1].basis,weight)
	Arm.orient(sk,end,foot*c.basis,weight)
	Arm.orient(sk,digit,toe*sk.get_bone_global_rest(digit).basis,weight)


# The clock supplies only the timing. Clip, balance, IK and contacts share depth.
func sample(core, manual: float) -> void:
	if core.state==core.State.ACTIVE:
		var t: float = core.phase
		if manual>=0:
			depth = manual
		elif t<.34:
			depth = .36*(1.-smoothstep(0,.31,t))
		elif t<.54:
			depth = smoothstep(.34,.54,t)
		else:
			depth = 1.-.64*smoothstep(.69,.94,t)
		_last_depth = depth
		_force = 1. if manual>=0 else 1.+.45*core.offset.z
	elif core.state==core.State.EXIT:
		depth = lerpf(_last_depth,.36,smoothstep(0,.32,core.phase))
	press = maxf(0.,(depth-CONTACT)/(1.-CONTACT))*_force


# Set pelvis height from the requested support flexion and the fixed ankle.
func balance(sk: Skeleton3D, weight: float) -> void:
	var root := sk.find_bone("C_Hip_a")
	var thigh := sk.find_bone("L_UpperLeg_a")
	var knee := sk.get_bone_global_rest(sk.find_bone("L_Foreleg_a")).origin
	var a := knee.distance_to(sk.get_bone_global_rest(thigh).origin)
	var b := knee.distance_to(sk.get_bone_global_rest(sk.find_bone("L_Foot_a")).origin)
	var flex := deg_to_rad(9.+16.*depth+18.*minf(press,1.))
	var reach_sq := a*a+b*b+2*a*b*cos(flex)
	var hip := sk.get_bone_global_pose(thigh).origin
	var shift := Vector3(.094-.056*depth,0,-.02+.055*depth+.03*press)
	var planar := (hip+shift-SUPPORT).slide(Vector3.UP)
	shift.y = SUPPORT.y+sqrt(reach_sq-planar.length_squared())-hip.y
	var parent := sk.get_bone_parent(root)
	if parent>=0:
		shift = sk.get_bone_global_pose(parent).basis.inverse()*shift
	sk.set_bone_pose_position(root,sk.get_bone_pose_position(root)+shift*weight)


var cover_age := 1.


func arms(core, delta: float) -> void:
	var actor: Skeleton3D = core.surfaces[0].skeleton
	var receiver: Skeleton3D = core.surfaces[1].skeleton
	# The same contact edge that stimulates gaze starts a single reflex,
	# including when a manual press stays held.
	cover_age += delta
	var cover := smoothstep(0.,.13,cover_age)*(1.-smoothstep(.13,.36,cover_age))
	for side in ["L_","R_"]:
		var x := 1. if side=="L_" else -1.
		var shoulder := actor.get_bone_global_pose(actor.find_bone(side+"UpperArm_a")).origin
		var hand := shoulder+Vector3(x*(.16-.06*depth),-.36,.13+x*.06*(1.-depth))
		preload("arm_contact_ik.gd").solve(actor,side,{"p":actor.to_global(hand),"n":actor.global_basis.x*x},
			{"pole":Vector3(x*.5,-.5,-1),"tangent":Vector3(0,-1,.65)},core.weight)
		if cover>0.:
			var target := receiver.to_local(navel)+Vector3(.30*x,.15,.05)
			preload("arm_contact_ik.gd").solve(receiver,side,{"p":receiver.to_global(target),"n":receiver.global_basis.z},
				{"pole":Vector3(x,-.4,-.15),"tangent":Vector3(-x,-.45,0)},core.weight*cover)


func solve(core, hits: Array, delta: float) -> void:
	var sk: Skeleton3D = core.surfaces[0].skeleton
	var hit: Dictionary = core.snapshots[1].navel
	var offset: Vector3 = core.offset
	hit.p += sk.global_basis*Vector3(offset.x,0,-offset.y).limit_length(1.)*.08
	navel = hit.p
	balance(sk,core.weight)
	arms(core,delta)
	var lift := maxf(0.,1.-depth/CONTACT)
	# Ease the deep neck bend at the top so the eye anchor clears the chest.
	var neck := sk.find_bone("C_Neck_a")
	var nod := Quaternion(Vector3.RIGHT,-.12*core.weight)
	sk.set_bone_pose_rotation(neck,nod*sk.get_bone_pose_rotation(neck))
	var yaw := Basis(Vector3.UP,-.04)
	var foot := yaw*Basis(Vector3.RIGHT,.53+.13*press-.35*lift)
	var toe := yaw*Basis(Vector3.RIGHT,.20*lift-.06*press)
	var toe_id := sk.find_bone("R_Toe_a")
	var span := sk.get_bone_global_rest(toe_id).origin-sk.get_bone_global_rest(sk.find_bone("R_Foot_a")).origin
	var target := sk.to_local(navel)+Vector3(-.025*lift,-.021*press,-.053*lift)
	# Chamber with the thigh 18 degrees above horizontal and the shin folded back 14 degrees.
	var hip := sk.get_bone_global_pose(sk.find_bone("R_UpperLeg_a")).origin
	var knee := sk.get_bone_global_rest(sk.find_bone("R_Foreleg_a")).origin
	var femur := knee.distance_to(sk.get_bone_global_rest(sk.find_bone("R_UpperLeg_a")).origin)
	var calf := knee.distance_to(sk.get_bone_global_rest(sk.find_bone("R_Foot_a")).origin)
	var chamber := hip+Basis(Vector3.RIGHT,-PI/10)*Vector3.BACK*femur+Basis(Vector3.RIGHT,.24)*Vector3.DOWN*calf
	var pad := Vector3.DOWN*.042
	var ankle := (target-foot*span-toe*pad).lerp(chamber,lift)
	leg(sk,"L_",SUPPORT,Basis(Vector3.UP,.08),Basis(Vector3.UP,.08),core.weight)
	leg(sk,"R_",ankle,foot,toe,core.weight)
	ball = sk.to_global(sk.get_bone_global_pose(toe_id)*(sk.get_bone_global_rest(toe_id).basis.inverse()*pad))
	if press>0 and ball.distance_to(navel)<.035:
		hits.append({"region":"navel","p":navel,"n":hit.n,"radius":.073,"depth":.031*press})
		hits.append({"region":"navel","p":navel+sk.global_basis*toe.z*.055,"n":hit.n,"radius":.048,"depth":.012*press})
