extends RefCounted

const Surface = preload("surface_anchor_resolver.gd")
const Fingers = preload("finger_pose_solver.gd")


static func orient(sk: Skeleton3D, i: int, basis: Basis, weight: float) -> void:
	var parent := sk.get_bone_global_pose(sk.get_bone_parent(i)).basis
	var local := (parent.inverse()*basis).orthonormalized().get_rotation_quaternion()
	sk.set_bone_pose_rotation(i,sk.get_bone_pose_rotation(i).slerp(local,weight))


static func frame(forward: Vector3, normal: Vector3) -> Basis:
	var x := forward.cross(normal).normalized()
	if x.is_zero_approx():
		x = Vector3.RIGHT.cross(normal).normalized()
		if x.is_zero_approx():
			x = Vector3.UP.cross(normal).normalized()
	return Basis(x,normal.cross(x),normal)


# Work in skeleton space. The wrist offset depends on the limited hand orientation,
# so iterate that offset while keeping the two link lengths exact.
static func solve(sk: Skeleton3D, side: String, anchor: Dictionary, cfg: Dictionary, weight: float) -> float:
	var upper := sk.find_bone(side+"UpperArm_a")
	var fore := sk.find_bone(side+"Forearm_a")
	var hand := sk.find_bone(side+"Hand_a")
	var twist := sk.find_bone(side+"ForearmTwist")
	var a := sk.get_bone_global_pose(upper).origin
	var b := sk.get_bone_global_pose(fore).origin
	var c := sk.get_bone_global_pose(hand).origin
	var l := a.distance_to(b)
	var r := b.distance_to(c)
	var mirror := 1.0 if side=="L_" else -1.0
	var h := sk.get_bone_global_rest(hand)
	var f := sk.get_bone_global_rest(fore)
	var u := sk.get_bone_global_rest(upper)
	# Carry the bind frame with the clavicle before measuring humeral twist.
	var anatomical: bool = cfg.get("anatomical",false)
	var parent := sk.get_bone_parent(upper)
	var shoulder := Basis.IDENTITY
	if anatomical:
		shoulder = (sk.get_bone_global_pose(parent).basis*sk.get_bone_global_rest(parent).basis.inverse()).orthonormalized()
	var rest_axis := (f.origin-u.origin).normalized()
	var fingers := sk.get_bone_global_rest(sk.find_bone(side+"Middle_a")).origin-h.origin
	var across := sk.get_bone_global_rest(sk.find_bone(side+"Index_a")).origin-sk.get_bone_global_rest(sk.find_bone(side+"Pinky_a")).origin
	# A closed fist extends the rigid lower link through the middle knuckle.
	var punch: bool = cfg.get("punch",false)
	if punch:
		h.origin += fingers
		r = h.origin.distance_to(f.origin)
	var palm := fingers.cross(across).normalized()*mirror
	var n: Vector3 = (sk.global_basis.transposed()*anchor.n).normalized()
	var target: Vector3 = sk.to_local(anchor.p)
	var tangent: Vector3 = cfg.get("tangent",Vector3.UP)
	var desired := frame(tangent,-n)*frame(fingers,palm).transposed()*h.basis
	var bone := side+str(cfg.get("digit","Hand"))+("_c" if cfg.has("digit") else "_a")
	var local: Vector3 = sk.get_bone_global_pose(hand).affine_inverse()*Fingers.pad(sk,bone)
	# A rigid grip or two extended digits constrain the entire wrist frame.
	if cfg.has("wrist"):
		desired = cfg.wrist
		local = cfg.offset
	if punch:
		local = Vector3.ZERO
	var pole: Vector3 = cfg.get("pole",Vector3(mirror*.55,-1,0))
	if cfg.get("axial",false):
		# Place the wrist and elbow on the entry line. The clavicle supplies
		# the remaining degree of freedom without stretching either arm link.
		var line := tangent.normalized()
		desired = Basis(Quaternion((desired*local).normalized(),line))*desired
		var goal := target-line*(local.length()+r)
		var collar := sk.find_bone(side+"Shoulder_a")
		var joint := sk.get_bone_global_pose(collar)
		var span := a-joint.origin
		var dir := (goal-joint.origin).normalized()
		var reach := clampf(goal.distance_to(joint.origin),absf(l-span.length())+.0001,l+span.length()-.0001)
		var along := (span.length_squared()+reach*reach-l*l)/(2*reach)
		var next := dir*along+frame(span,dir).y*sqrt(maxf(0,span.length_squared()-along*along))
		orient(sk,collar,Basis(Quaternion(span.normalized(),next.normalized()))*joint.basis,weight)
		a = sk.get_bone_global_pose(upper).origin
		pole = -line
	var hip := sk.get_bone_global_pose(sk.find_bone("C_Hip_a")).origin
	var chest := sk.get_bone_global_pose(sk.find_bone("C_Spine_d")).origin
	var wrist := desired
	var ua: Basis
	var fa: Basis
	var roll := 0.0
	var axis := (h.origin-f.origin).normalized()
	# A fingertip has a longer lever than the palm. Dampen the wrist
	# iteration to avoid alternating across the roll limit.
	var steps := 10 if cfg.has("stroke") else 4
	for iteration in steps:
		var d := target-wrist*local-a
		var length := clampf(d.length(),absf(l-r)+.0001,l+r-.0001)
		var dir := d.normalized() if d.length_squared()>1e-10 else Vector3.BACK
		var along := (l*l-r*r+length*length)/(2*length)
		var bend := frame(pole,dir).y
		var radius := sqrt(maxf(0,l*l-along*along))
		var center := dir*along
		var elbow := center+bend*radius
		# Move the pole away from the torso, then project back onto the
		# elbow circle to keep the wrist target and both link lengths.
		var safe := Surface.outside_capsule(a+elbow,hip,chest,.123)-a
		if not cfg.get("axial",false) and not safe.is_equal_approx(elbow):
			var correction := (safe-center).slide(dir).normalized()
			if not correction.is_zero_approx():
				elbow = center+correction*radius
		var lower := (dir*length-elbow).normalized()
		var arm := elbow.normalized()
		var transport := Basis(Quaternion(shoulder*rest_axis,arm))*shoulder
		if anatomical:
			# The straight bind arm flexes toward skeleton +Z. Align that
			# direction with the solved bend plane without rolling the socket.
			var flex := (transport*Vector3.BACK).slide(arm).normalized()
			var bend_axis := lower.slide(arm)
			var twist_limit: float = cfg.get("twist_limit",deg_to_rad(64.9))
			var turn := flex.signed_angle_to(bend_axis.normalized(),arm)
			transport = Basis(arm,clampf(turn,-twist_limit,twist_limit))*transport
		ua = transport*u.basis
		var swing := Basis(Quaternion(axis,lower))
		fa = swing*f.basis
		if punch:
			roll = cfg.get("roll",0.)
			wrist = Basis(lower,roll)*swing*h.basis
			break
		var q := (desired*h.basis.inverse()*swing.inverse()).orthonormalized().get_rotation_quaternion()
		var angle := wrapf(2*atan2(Vector3(q.x,q.y,q.z).dot(lower),q.w),-PI,PI)
		roll = clampf(angle,-1.65,1.65)
		var limited := desired if cfg.has("wrist") or cfg.get("axial",false) else Basis(lower,roll-angle)*desired
		if (limited*local).distance_squared_to(wrist*local)<1e-8:
			wrist = limited
			break
		wrist = wrist.slerp(limited,.6) if cfg.has("stroke") and iteration+1<steps else limited
	# Pronation belongs on the forearm. Preserve the solved endpoint and
	# leave the twist helper halfway between the elbow and the wrist.
	var local_axis := (f.basis.inverse()*axis).normalized()
	var distributed := roll*.8 if cfg.get("distribute_roll",false) else 0.
	if distributed!=0.:
		fa = fa*Basis(local_axis,distributed)
	orient(sk,upper,ua,weight)
	orient(sk,fore,fa,weight)
	orient(sk,hand,wrist,weight)
	var inherited := distributed if sk.get_bone_parent(twist)==fore else 0.
	sk.set_bone_pose_rotation(twist,Quaternion(local_axis,(roll*.5-inherited)*weight))
	return roll
