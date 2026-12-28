extends RefCounted

const Arm = preload("arm_contact_ik.gd")
var press := 0.
var ball := Vector3.ZERO
var navel := Vector3.ZERO
var _cycle := 0.


static func install(core, pairs: Dictionary) -> void:
	if pairs.has("stomp_belly_loop"):
		core.register("pair_stomp_belly","踩腹",{"stomp":true,"clip":pairs.stomp_belly_loop,
			"enter":pairs.stomp_belly_enter,"exit":pairs.stomp_belly_exit})


func focus(acting: bool) -> Vector3:
	return navel.lerp(ball,.5 if acting else .32)+Vector3.UP*(.04 if acting else .11)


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
	var pole := Vector3(.08,.58,1) if side=="R_" else Vector3(.12,0,1)
	var bend := pole.slide(axis).normalized()
	var knee := axis*along+bend*sqrt(maxf(0,upper.length_squared()-along*along))
	var calf := axis*d-knee
	var lateral := bend.cross(axis).normalized()
	for link in [[thigh,a,upper,knee],[shin,b,lower,calf]]:
		var rot := Arm.frame(link[3].normalized(),lateral)*Arm.frame(link[2].normalized(),Vector3.RIGHT).transposed()
		Arm.orient(sk,link[0],rot*link[1].basis,weight)
	Arm.orient(sk,end,foot*c.basis,weight)
	Arm.orient(sk,digit,toe*sk.get_bone_global_rest(digit).basis,weight)


func solve(core, hits: Array) -> void:
	var sk: Skeleton3D = core.surfaces[0].skeleton
	var hit: Dictionary = core.snapshots[1].navel
	var offset: Vector3 = core.offset
	hit.p += sk.global_basis*Vector3(offset.x,0,-offset.y).limit_length(1.)*.08
	navel = hit.p
	if core.state==core.State.ACTIVE:
		_cycle = core.phase
	var t := _cycle
	var release := 0.
	if core.state==core.State.EXIT:
		release = smoothstep(0,.32,core.phase)
	press = smoothstep(.49,.54,t)*(1-smoothstep(.69,.81,t))*(1-release)
	var lift := smoothstep(0,.32,t)*(1-smoothstep(.34,.51,t))*(1-release)
	var hover := lerpf(1-smoothstep(.34,.51,t)+smoothstep(.78,1,t),1.,release)
	var yaw := Basis(Vector3.UP,-.04)
	var foot := yaw*Basis(Vector3.RIGHT,.53+.13*press-.23*lift)
	var toe := yaw*Basis(Vector3.RIGHT,.20*hover-.06*press)
	var toe_id := sk.find_bone("R_Toe_a")
	var span := sk.get_bone_global_rest(toe_id).origin-sk.get_bone_global_rest(sk.find_bone("R_Foot_a")).origin
	var target := sk.to_local(navel)+Vector3(.025*lift,.15*hover+.46*lift-(.016+.011*offset.z)*press,-.095*lift)
	var pad := Vector3.DOWN*.042
	var ankle := target-foot*span-toe*pad
	leg(sk,"L_",Vector3(.104,.11655,.003),Basis(Vector3.UP,.08),Basis(Vector3.UP,.08),core.weight)
	leg(sk,"R_",ankle,foot,toe,core.weight)
	ball = sk.to_global(sk.get_bone_global_pose(toe_id)*(sk.get_bone_global_rest(toe_id).basis.inverse()*pad))
	var intensity := press*(1.+.45*offset.z)
	if press>0 and ball.distance_to(navel)<.035:
		hits.append({"region":"navel","p":navel,"n":hit.n,"radius":.073,"depth":.024*intensity})
		hits.append({"region":"navel","p":navel+sk.global_basis*toe.z*.055,"n":hit.n,"radius":.048,"depth":.012*intensity})
