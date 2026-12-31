extends RefCounted

# start bone, end bone, radius, zone, fraction of segment covered
const LINKS = [
	["pelvis","spine_02",.135,"body",1.],
	["spine_02","spine_03",.125,"body",1.],
	["spine_03","neck_01",.14,"body",.66],
	["neck_01","head",.066,"neck",.68],
	["head","",.107,"head",1.],
	["upperarm_l","lowerarm_l",.058,"arm",1.],
	["lowerarm_l","hand_l",.05,"arm",1.],
	["hand_l","index_01_l",.05,"arm",1.],
	["upperarm_r","lowerarm_r",.058,"arm",1.],
	["lowerarm_r","hand_r",.05,"arm",1.],
	["hand_r","index_01_r",.05,"arm",1.],
	["thigh_l","calf_l",.088,"leg",1.],
	["calf_l","foot_l",.063,"leg",.82],
	["foot_l","ball_l",.061,"foot",1.4],
	["thigh_r","calf_r",.088,"leg",1.],
	["calf_r","foot_r",.063,"leg",.82],
	["foot_r","ball_r",.061,"foot",1.4],
]

static func point(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone(bone)).origin

static func link_vector(sk: Skeleton3D, link: Array) -> Vector3:
	if link[0] == "head":
		return (point(sk,"head") - point(sk,"neck_01")).normalized() * .085
	return (point(sk,link[1]) - point(sk,link[0])) * float(link[4])

# One snapshot per projectile step, shared by its coarse ray and 8 cm substeps.
static func sample_pose(sk: Skeleton3D) -> PackedVector3Array:
	var spheres := PackedVector3Array()
	for index in LINKS.size():
		var link: Array = LINKS[index]
		var start := sk.to_global(point(sk,link[0]))
		var axis := sk.global_basis * link_vector(sk,link)
		var steps := maxi(1,ceili(axis.length() / float(link[2])))
		for i in range(1 if link[0] == "head" else 0, steps+1):
			spheres.append(start + axis * (float(i)/steps))
			spheres.append(Vector3(link[2],index,0.))
	return spheres

# Overlapping spheres along posed links. Compare entry distances, including
# initial overlaps for melee and short ballistic substeps.
static func trace(spheres: PackedVector3Array, a: Vector3, b: Vector3, padding: float) -> Dictionary:
	var length := a.distance_to(b)
	var dir := a.direction_to(b) if length > 0 else Vector3.FORWARD
	var best := length + .00001
	var hit := {}
	for i in range(0,spheres.size(),2):
		var center := spheres[i]
		var radius := spheres[i+1].x + padding
		var offset := center - a
		var t := offset.dot(dir)
		if t < -radius or t > best + radius:
			continue
		var disc := radius*radius - (offset.length_squared() - t*t)
		if disc < 0 or t + sqrt(disc) < 0:
			continue
		var entry := maxf(0., t - sqrt(disc))
		if entry < best:
			best = entry
			var pos := a + dir*entry
			var link: Array = LINKS[int(spheres[i+1].y)]
			hit = {"position":pos,"normal":center.direction_to(pos),"bone":link[0],"part":link[3]}
	return hit

# Separate from live capsules, vehicles and the player corpse stomp query.
const CORPSE_LAYER := 1 << 6
const PUSH_LAYER := 1 << 7
const MAX_ACTIVE := 4
static var active: Array = []
var sim: PhysicalBoneSimulator3D

func start(sk: Skeleton3D, impulse: Vector3, at: Vector3, dead := false, hit_bone := "") -> void:
	while active.size() >= MAX_ACTIVE:
		active.front().freeze()
	active.append(self)
	sim = PhysicalBoneSimulator3D.new()
	sk.add_child(sim)
	var closest: PhysicalBone3D
	var distance := INF
	for link in LINKS:
		if link[3] in ["neck","foot"] or link[0].begins_with("hand"):
			continue
		var pb := PhysicalBone3D.new()
		pb.bone_name = link[0]
		pb.mass = 4. if link[3] == "body" else 1.6
		pb.collision_layer = PUSH_LAYER | (CORPSE_LAYER if dead else 0)
		pb.collision_mask = 1
		pb.angular_damp = 2.
		if link[0] != "pelvis":
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
		var pose := sk.get_bone_global_pose(sk.find_bone(link[0]))
		var axis := pose.basis.inverse() * link_vector(sk,link)
		pb.body_offset = Transform3D(Basis.IDENTITY,axis*.5)
		pb.joint_offset = Transform3D(Basis.IDENTITY,-axis*.5)
		var cs := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = link[2] * .83
		capsule.height = maxf(capsule.radius*2.,axis.length())
		cs.shape = capsule
		cs.basis = Basis(Quaternion(Vector3.UP,axis.normalized()))
		pb.add_child(cs)
		sim.add_child(pb)
		var d := sk.to_global(pose * (axis*.5)).distance_squared_to(at)
		# Hands, feet and neck have no separate body. Fall back to proximity.
		if link[0] == hit_bone:
			d = -1.
		if d < distance:
			closest = pb
			distance = d
	sim.physical_bones_start_simulation()
	if not impulse.is_zero_approx():
		closest.apply_central_impulse(impulse)

func freeze() -> void:
	active.erase(self)
	if not is_instance_valid(sim):
		return
	var sk := sim.get_parent() as Skeleton3D
	var poses := {}
	for pb in sim.get_children():
		poses[sk.find_bone(pb.bone_name)] = sk.global_transform.affine_inverse() * pb.global_transform * pb.body_offset.affine_inverse()
	sim.physical_bones_stop_simulation()
	sim.free()
	sim = null
	for idx in poses:
		sk.set_bone_global_pose(idx, poses[idx])
