extends RefCounted
## One sample per player physics tick. Mesh forward is +Z, left is +X.
const STEP_TIME := 0.29
const STEP_HEIGHT := 0.005
const MAX_DROP := 0.085
const MAX_TILT := 0.34

var actor: CharacterBody3D
var previous := Vector3.ZERO
var heading := 0.0
var grounded := false
var initialized := false
var pitch := 0.0
var roll := 0.0
var lead := 0.0
var brake := 0.0
var brake_rate := 0.0
var impact := 0.0
var compression := 0.0
var head := 0.0
var twist := 0.0
var _pivot_rates := Vector2.ZERO
var turn := 0.0
var side := 1
var phase := 1.0
var lift := 0.0
var shuffle := 0.0
var height := Vector2.ZERO
var normals := [Vector3.UP, Vector3.UP]
var drop := 0.0
var speed := 0.0
var contact := 0.0
var weight := 0.0

func sample(body: CharacterBody3D, velocity: Vector3, yaw: float, floor_now: bool, dt: float, enabled: bool) -> void:
	actor = body
	var basis := Basis(Vector3.UP, yaw)
	if not initialized:
		previous = velocity
		heading = yaw
		grounded = floor_now
		initialized = true
	var change := basis.inverse() * (velocity - previous)
	var accel := change / dt
	var omega := angle_difference(heading, yaw) / dt
	var old := basis.inverse() * previous
	speed = Vector2(velocity.x,velocity.z).length()
	var active := enabled and floor_now
	var stopping := old.z * accel.z < 0 and absf(old.z) > 0.08
	if active and grounded and stopping:
		brake_rate = clampf(brake_rate - change.z * 0.42, -1.6, 1.6)
	if active and not grounded:
		impact = clampf((-previous.y - 1.0) / 5.0, 0, 1)
	previous = velocity
	heading = yaw
	grounded = floor_now
	var drive := clampf(accel.z / 16, -1, 1) if active and not stopping else 0.0
	lead = lerpf(lead, drive * 0.017, 1-exp(-28*dt))
	pitch = lerpf(pitch, drive * 0.066, 1-exp(-12*dt))
	var bank := clampf(-accel.x * 0.004 - omega * old.z * 0.006, -0.072, 0.072)
	roll = lerpf(roll, bank if active and speed > 0.25 else 0.0, 1-exp(-10*dt))
	# Exact underdamped response, also stable on long ticks.
	var b := (brake_rate + 7*brake) / 14
	var c := cos(14*dt)
	var s := sin(14*dt)
	brake_rate = exp(-7*dt) * (brake_rate*c - (14*brake + 7*b)*s)
	brake = exp(-7*dt) * (brake*c + b*s)
	compression = lerpf(compression, impact, 1-exp(-24*dt))
	impact *= exp(-10*dt)
	head = lerpf(head, compression, 1-exp(-9*dt))
	weight = lerpf(weight, float(enabled), 1-exp(-22*dt))
	contact = lerpf(contact, float(active), 1-exp(-24*dt))
	var pivot := active and speed < 0.18
	# Median of three rejects a single hitch in either direction. Keep
	# the actual yaw delta for stepping and the current rate for banking.
	var rate := omega if pivot else 0.0
	var filtered := clampf(rate, minf(_pivot_rates.x, _pivot_rates.y), maxf(_pivot_rates.x, _pivot_rates.y))
	_pivot_rates = Vector2(_pivot_rates.y, rate) if pivot else Vector2.ZERO
	twist = lerpf(twist, clampf(filtered*0.045,-0.14,0.14) if pivot else 0.0, 1-exp(-15*dt))
	if pivot and absf(omega) > 0.18:
		turn = clampf(turn + omega*dt,-0.32,0.32)
	else:
		turn *= exp(-12*dt)
	if phase >= 1 and absf(turn) >= 0.15 and pivot and absf(filtered) > 0.18:
		side = 1-side
		phase = 0
		turn = 0
	phase = minf(1, phase + dt/STEP_TIME) if pivot else 1.0
	# 连续转身才挪脚，慢转减幅，停止后随躯干扭转一起收回。
	shuffle = sin(PI*phase) ** 2 * smoothstep(0.0, 0.09, absf(twist)) if phase < 1.0 else 0.0
	lift = STEP_HEIGHT * shuffle

func apply(sk: Skeleton3D, ids: Dictionary, dt: float, manual: bool) -> void:
	if not actor:
		return
	var body := actor
	actor = null
	if weight < 0.001:
		height = Vector2.ZERO
		normals = [Vector3.UP, Vector3.UP]
		drop = 0
		return
	var feet := [sk.get_bone_global_pose(ids.L_Foot_a), sk.get_bone_global_pose(ids.R_Foot_a)]
	var sx := sk.global_transform
	var blend := 1-exp(-15*dt)
	var offsets := Vector2.ZERO
	for i in 2:
		var foot: Transform3D = feet[i]
		var h := 0.0
		var n := Vector3.UP
		if grounded and not manual and contact > 0.01:
			var p := sx * foot.origin
			p.y = body.global_position.y
			var ray := PhysicsRayQueryParameters3D.create(p+Vector3.UP*0.26,p-Vector3.UP*0.28,body.collision_mask,[body.get_rid()])
			var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit and hit.normal.y > 0.65:
				h = clampf(hit.position.y-p.y,-0.105,0.14)
				n = sx.basis.inverse() * hit.normal
		height[i] = lerpf(height[i],h,blend)
		normals[i] = normals[i].lerp(n,blend).normalized()
		# Animated ankle clearance is the swing phase signal.
		var support := 1.0-smoothstep(0.13,0.22,foot.origin.y)
		offsets[i] = height[i]*contact*support
		var normal: Vector3 = normals[i]
		var axis := Vector3.UP.cross(normal)
		if axis.length_squared() > 1e-8:
			foot.basis = Basis(axis.normalized(),minf(MAX_TILT,Vector3.UP.angle_to(normal))*support*contact)*foot.basis
		feet[i] = foot
	if manual:
		phase = 1
		lift = 0
		shuffle = 0
		turn = 0
		twist = 0
		_pivot_rates = Vector2.ZERO
	drop = clampf(-minf(offsets.x,offsets.y),0,MAX_DROP) if not manual else 0.0
	var hip := sk.get_bone_global_pose(ids.C_Hip_a)
	var yaw := twist*weight
	if not manual:
		var shift := shuffle * weight * (-1.0 if side == 0 else 1.0)
		hip.origin += Vector3(0.004 * shift,-drop-compression*0.078*weight,lead*weight)
		hip.basis = Basis(Vector3.UP,-yaw*0.4)*hip.basis
		sk.set_bone_global_pose(ids.C_Hip_a,hip)
		for i in 2:
			var foot: Transform3D = feet[i]
			foot.origin.y += offsets[i] + (lift*weight if side == i else 0.0)
			# 支撑脚保持落点，另一脚贴地挪开，绕踝而非绕髋旋转。
			var angle := -0.32 * yaw
			if side == i:
				foot.origin.x -= 0.006 * shift
				angle += yaw * 0.85 * shuffle
			foot.basis = Basis(Vector3.UP,angle)*foot.basis
			_leg(sk,ids,"L" if i == 0 else "R",foot)
	var spine := sk.get_bone_global_pose(ids.C_Spine_b)
	spine.basis = Basis.from_euler(Vector3(pitch+brake+compression*0.09,twist,roll)*weight)*spine.basis
	sk.set_bone_global_pose(ids.C_Spine_b,spine)
	# Neck is reset by the clip every tick even with gaze disabled.
	var neck := sk.get_bone_global_pose(ids.C_Neck_a)
	neck.basis = Basis.from_euler(Vector3(head*0.075,twist*0.35,0)*weight)*neck.basis
	sk.set_bone_global_pose(ids.C_Neck_a,neck)

# Rotate the two segments without stretching. Preserve the animated knee
# plane while keeping the pole in the forward hemisphere near extension.
func _leg(sk: Skeleton3D, ids: Dictionary, prefix: String, target: Transform3D) -> void:
	var a: int = ids[prefix+"_UpperLeg_a"]
	var b: int = ids[prefix+"_Foreleg_a"]
	var f: int = ids[prefix+"_Foot_a"]
	var thigh := sk.get_bone_global_pose(a)
	var knee := sk.get_bone_global_pose(b).origin
	var ankle := sk.get_bone_global_pose(f).origin
	var correction := target.origin.distance_to(ankle)
	if correction < 0.00001:
		sk.set_bone_global_pose(f,target)
		return
	var delta := target.origin-thigh.origin
	var l := knee.distance_to(thigh.origin)
	var r := knee.distance_to(ankle)
	var axis := delta.normalized()
	var d := clampf(delta.length(),absf(l-r)+0.001,l+r-0.0001)
	var along := (l*l+d*d-r*r)/(2*d)
	var pole := (knee-thigh.origin).slide((ankle-thigh.origin).normalized())
	pole.z = lerpf(pole.z,maxf(pole.z,0.014),smoothstep(0,0.015,correction))
	pole = pole.slide(axis).normalized()
	var desired := axis*along + pole*sqrt(maxf(0,l*l-along*along))
	thigh.basis = Basis(Quaternion((knee-thigh.origin).normalized(),desired.normalized()))*thigh.basis
	sk.set_bone_global_pose(a,thigh)
	var shin := sk.get_bone_global_pose(b)
	var current := sk.get_bone_global_pose(f).origin-shin.origin
	shin.basis = Basis(Quaternion(current.normalized(),(axis*d-desired).normalized()))*shin.basis
	sk.set_bone_global_pose(b,shin)
	target.origin = sk.get_bone_global_pose(f).origin
	sk.set_bone_global_pose(f,target)
