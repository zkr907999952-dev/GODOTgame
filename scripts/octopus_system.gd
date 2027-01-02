extends Node3D

const MODEL := preload("res://assets/ocean/octopus/reef_octopus.glb")
# Bind-space search windows. No lower trunk, thighs, face or anterior midline.
const WINDOWS := {
	"L_Forearm_a": Vector3(.37,1.13,.015),
	"R_Forearm_a": Vector3(-.37,1.13,.015),
	"L_Foreleg_a": Vector3(.15,.35,.01),
	"R_Foreleg_a": Vector3(-.15,.35,.01),
	"C_Spine_b": Vector3(.13,1.13,.028),
	"C_Spine_c": Vector3(0,1.23,-.045),
	"C_Head_a": Vector3(0,1.63,-.035),
}
enum Mode { CRAWL, JET, APPROACH, HOLD, FLEE }

class Animal:
	var node: Node3D
	var rig: Skeleton3D
	var meshes: Array[MeshInstance3D] = []
	var joints := PackedInt32Array()
	var angles := PackedFloat32Array()
	var speeds := PackedFloat32Array()
	var size := 1.
	var mode := Mode.CRAWL
	var age := 0.
	var phase := 0.
	var elapsed := 0.
	var anchor := ""
	var effort := 0.
	var escape := Vector3.ZERO
	var home := Vector3.ZERO
	var placed := false
	var paired := false

var animals: Array[Animal] = []
var material := StandardMaterial3D.new()
var quota := Vector2i.ZERO
var contacts := {}
var owner_id := 0
var presses := 0
var options: Dictionary


func _init():
	material.albedo_texture = preload("res://assets/ocean/octopus/skin.png")
	material.normal_enabled = true
	material.normal_texture = preload("res://assets/ocean/octopus/normal.png")
	material.roughness_texture = preload("res://assets/ocean/octopus/rough.png")
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED


func populate(counts: Vector2i):
	if quota == counts:
		return
	quota = counts
	for a in animals:
		a.node.free()
	animals.clear()
	for i in counts.x+counts.y:
		var a := Animal.new()
		a.size = 8. if i >= counts.x else 1.
		a.phase = i*2.4
		a.node = MODEL.instantiate()
		add_child(a.node)
		a.node.hide()
		a.node.scale = Vector3.ONE*a.size
		a.rig = a.node.get_node("Armature/Skeleton3D")
		for k in 3:
			var mesh: MeshInstance3D = a.rig.get_node("LOD%d"%k)
			mesh.material_override = material
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			a.meshes.append(mesh)
		for arm in 8:
			for j in 8:
				a.joints.append(a.rig.find_bone("Arm%d_%d"%[arm,j]))
		a.angles.resize(64)
		a.speeds.resize(64)
		animals.append(a)


# Resolve once per player. Only retain exterior vertices dominated by the specified bone.
func bind_player(sk: Skeleton3D):
	if sk.get_instance_id() == owner_id:
		return
	owner_id = sk.get_instance_id()
	contacts.clear()
	for mesh in sk.get_children():
		if not mesh is MeshInstance3D or not mesh.skin or not mesh.mesh:
			continue
		if not ("_Skin_" in mesh.name or "_Head_" in mesh.name or "_PurpleDress_" in mesh.name):
			continue
		var data: Array = mesh.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
		var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
		var bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
		var width := weights.size()/vertices.size()
		var skin: Skin = mesh.skin
		for key in WINDOWS:
			var target: Vector3 = WINDOWS[key]
			var outward := Vector3.RIGHT*signf(target.x) if target.x else Vector3.FORWARD
			var candidates := []
			for i in vertices.size():
				var error := vertices[i].distance_to(target)
				if error >= .054 or normals[i].dot(outward)<.55:
					continue
				var links := []
				var dominant := false
				for j in range(i*width,(i+1)*width):
					if weights[j] < .00001:
						continue
					var id := sk.find_bone(skin.get_bind_name(bones[j]))
					if id < 0:
						links.clear()
						break
					if sk.get_bone_name(id)==key and weights[j]>.4:
						dominant = true
					links.append([id,skin.get_bind_pose(bones[j]),weights[j]])
				if dominant and not links.is_empty():
					candidates.append({point=vertices[i],normal=normals[i],links=links,error=error})
			if candidates.is_empty():
				continue
			candidates.sort_custom(func(x,y): return x.error<y.error)
			var best: Dictionary = candidates[0]
			if contacts.has(key) and contacts[key].error<=best.error:
				continue
			for other in candidates:
				var gap: float = best.point.distance_to(other.point)
				if gap>.022 and gap<.05 and best.normal.dot(other.normal)>.88:
					best.neighbor = other
					break
			contacts[key] = best


func surface(sk: Skeleton3D, key: String, second := false) -> Transform3D:
	var entry: Dictionary = contacts[key]
	if second:
		entry = entry.neighbor
	var total := 0.
	var p := Vector3.ZERO
	var n := Vector3.ZERO
	for link in entry.links:
		total += link[2]
		var xf: Transform3D = sk.get_bone_global_pose(link[0])*link[1]
		p += (xf*entry.point)*link[2]
		n += (xf.basis*entry.normal)*link[2]
	p = sk.global_transform*(p/total)
	n = (sk.global_basis*n).normalized()
	var axis := (sk.global_basis*sk.get_bone_global_pose(sk.find_bone(key)).basis.y).normalized()
	var tangent := n.cross(axis).normalized()
	return Transform3D(Basis(-n,tangent,(-n).cross(tangent)),p)


func exclusions(sk: Skeleton3D) -> Array:
	var hip := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Hip_a"))
	var belly := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Spine_b"))
	var head := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Head_a"))
	return [[hip*Vector3(0,-.1,0),.25],[belly*Vector3(0,-.055,.07),.115],[head*Vector3(0,.02,.085),.115]]


func safe(sk: Skeleton3D, frame: Transform3D) -> bool:
	var start := frame.origin
	var end := start-frame.basis.x*4.
	for zone in exclusions(sk):
		if Geometry3D.get_closest_point_to_segment(zone[0],start,end).distance_to(zone[0]) < zone[1]:
			return false
	return frame.basis.determinant()>.95


func threshold(a: Animal) -> float:
	return options.graphics_octopus_strength*options.graphics_octopus_difficulty*(2. if a.size>1. else 1.)


func release(a: Animal):
	a.escape = -a.node.global_basis.x.normalized()
	a.anchor = ""
	a.mode = Mode.FLEE
	a.age = 0.


# Curl the distal joints around the outer flank. Solve the base from the exact end
# effector so motion of the swimmer never passes through the spring integrator.
func grip(a: Animal, frame: Transform3D):
	var tip := Vector3.RIGHT*.04
	var bend := 0.
	for j in 8:
		var angle := maxf(0.,j-4.)*.19 if a.size==1. else j*.037
		bend += angle
		var id := a.joints[j]
		# Grip uses the original straight +X chain, independent of the curled bind pose.
		var straight := Quaternion(.5,.5,.5,-.5) if j==0 else Quaternion.IDENTITY
		a.rig.set_bone_pose_rotation(id,straight*Quaternion(Vector3.RIGHT,angle))
		tip += Vector3(cos(bend),sin(bend),0)*.05
	var basis := frame.basis.scaled(Vector3.ONE*a.size)
	a.node.global_transform = Transform3D(basis,frame.origin-frame.basis.x*(.003*a.size)-basis*tip)


# Two equal four-link sections meet on the outside of the limb.
func pair_grip(a: Animal, frame: Transform3D):
	var start := a.rig.get_bone_global_rest(a.joints[8]).origin
	var goal := a.rig.to_local(frame.origin-frame.basis.x*(.003*a.size))
	var line := goal-start
	if line.length()>.3999 or line.length()<.32:
		return
	var side := line.cross(Vector3.UP).normalized()
	var elbow := start+line*.5-side*sqrt(.04-line.length_squared()*.25)
	for j in 8:
		var id := a.joints[8+j]
		var direction := (elbow-start if j<4 else goal-elbow).normalized()
		var rest := a.rig.get_bone_global_rest(id).basis
		var basis := Basis(Quaternion(rest.y.normalized(),direction))*rest
		var origin := (start if j<4 else elbow)+direction*.05*(j%4)
		a.rig.set_bone_global_pose(id,Transform3D(basis,origin))
	a.paired = true


func animate(a: Animal, dt: float, pulse: float):
	var crawl := a.mode==Mode.CRAWL
	var squeeze := .04 if crawl else .2
	a.rig.set_bone_pose_scale(a.rig.find_bone("Mantle"),Vector3(1.-pulse*squeeze,1.+pulse*.08,1.-pulse*squeeze))
	var steps := ceili(dt*60.)
	for k in range((16 if a.paired else 8) if a.mode==Mode.HOLD else 0,64):
		var j := k%8
		var wave := sin(a.phase-k/8*1.71-j*.59)
		var target := wave*(.095 if crawl else .14)
		if j>0:
			target += .33*a.angles[k-1]
		for sub in steps:
			a.speeds[k] += ((target-a.angles[k])*210.-a.speeds[k]*23.)*dt/steps
			a.angles[k] += a.speeds[k]*dt/steps
		var id := a.joints[k]
		var q := a.rig.get_bone_rest(id).basis.get_rotation_quaternion()
		var lift := (.02 if crawl else -.065)*cos(a.phase-j*.52+k/8)
		a.rig.set_bone_pose_rotation(id,q*Quaternion(Vector3.BACK,a.angles[k])*Quaternion(Vector3.RIGHT,lift))


func place(a: Animal, water, eye: Vector3, index: int):
	for j in 8:
		var angle := 2.4*index+j*.76
		var p := eye+Vector3(cos(angle),0,sin(angle))*(4.+index*1.8+j)
		p.y = water._bed_height(p.x,p.z)+.055*a.size
		if p.y+.24*a.size < water.live_sea_level and not water.city_pools.at(p.x,p.z):
			a.home = p
			a.node.global_transform = Transform3D(Basis(Vector3.UP,angle).scaled(Vector3.ONE*a.size),p)
			a.mode = Mode.CRAWL
			a.anchor = ""
			a.age = 0.
			a.placed = true
			return
	a.placed = false


func advance(a: Animal, water, sk: Skeleton3D, dt: float, taps: int, speed: float):
	a.age += dt
	a.phase += dt*4.6
	var pulse := pow(maxf(0.,sin(a.phase)),2.)
	var p := a.node.global_position
	var frame := Transform3D.IDENTITY
	if a.mode in [Mode.APPROACH,Mode.HOLD]:
		if not sk or not contacts.has(a.anchor):
			release(a)
		else:
			frame = surface(sk,a.anchor)
			if not safe(sk,frame) or p.distance_to(frame.origin)>options.graphics_octopus_range+.5*a.size:
				release(a)
	elif a.mode != Mode.FLEE and sk and p.distance_to(sk.global_position)<options.graphics_octopus_range+2.:
		var best: float = options.graphics_octopus_range
		for key in contacts:
			var f := surface(sk,key)
			var d := p.distance_to(f.origin)
			if d < best and (p-f.origin).dot(-f.basis.x)>0. and safe(sk,f):
				best = d
				frame = f
				a.anchor = key
				a.mode = Mode.APPROACH
	if a.mode==Mode.HOLD:
		a.effort += taps+maxf(0.,speed-1.4)*dt*2.
		if a.effort>=threshold(a) or a.age>=options.graphics_octopus_duration:
			release(a)
	var travel := (1.2+2.6*pulse)*dt*(1.6 if a.size>1. else 1.)
	var bed: float = water._bed_height(p.x,p.z)+.055*a.size
	if a.mode==Mode.APPROACH:
		a.node.global_basis = frame.basis.scaled(Vector3.ONE*a.size)
		var goal := frame.origin-frame.basis.x*(.42*a.size)
		p = p.move_toward(goal,travel)
		if p.distance_to(goal)<.035:
			a.mode = Mode.HOLD
			a.age = 0.
			a.effort = 0.
	if a.mode==Mode.HOLD:
		grip(a,frame)
		a.paired = false
		if contacts[a.anchor].has("neighbor"):
			var other := surface(sk,a.anchor,true)
			if safe(sk,other):
				pair_grip(a,other)
	else:
		if a.mode==Mode.FLEE:
			p += a.escape*travel
			if a.age>6.:
				a.mode = Mode.JET
				a.home = p
				a.home.y = bed
				a.node.global_basis = Basis(Vector3.UP,a.phase).scaled(Vector3.ONE*a.size)
				a.age = 0.
		elif a.mode==Mode.CRAWL:
			p += a.node.global_basis.z.normalized()*dt*.16
			p.y = move_toward(p.y,bed,dt)
			if a.age>5.:
				a.mode = Mode.JET
				a.age = 0.
		elif a.mode==Mode.JET:
			p = p.move_toward(a.home+Vector3.UP*(1. if a.age<1. else 0.),travel*.55)
			if a.age>2.5:
				a.mode = Mode.CRAWL
				a.age = 0.
		bed = water._bed_height(p.x,p.z)+.055*a.size
		var high: float = water.live_sea_level-.23*a.size
		if bed>high:
			a.placed = false
			a.node.hide()
			return
		p.y = clampf(p.y,bed,high)
		a.node.global_position = p
	a.elapsed += dt
	var rate: float = options.graphics_octopus_quality*10.
	if a.elapsed>=1./rate:
		animate(a,minf(.12,a.elapsed),pulse)
		a.elapsed = 0.


# Reject a whole pose if any swept arm segment enters a protected volume,
# including the free arms and the approach and retreat phases.
func clear_pose(a: Animal, sk: Skeleton3D) -> bool:
	var zones := exclusions(sk)
	var world := a.rig.global_transform
	for arm in 8:
		var point := world.origin
		for j in 8:
			var xf := world*a.rig.get_bone_global_pose(a.joints[arm*8+j])
			var end := xf*Vector3(0,.05,0)
			var radius := (.042-.005*j)*a.size
			for zone in zones:
				var closest := Geometry3D.get_closest_point_to_segment(zone[0],point,end)
				if closest.distance_squared_to(zone[0])<pow(zone[1]+radius,2.):
					return false
			point = end
	return true


func tick(water, cam: Camera3D, delta: float):
	options = water.core_options
	if not water.deep_bed or not options.get("graphics_octopus_enabled",false):
		populate(Vector2i.ZERO)
		hide()
		return
	var eye := cam.global_position
	if eye.y>water.live_sea_level+12. or water.city_pools.at(eye.x,eye.z) or water._bed_height(eye.x,eye.z)>=water.live_sea_level:
		hide()
		for a in animals:
			a.placed = false
		return
	show()
	populate(Vector2i(int(options.graphics_octopus_count),int(options.graphics_octopus_giants)))
	var game = water.get_parent().get_parent()
	var sk: Skeleton3D
	var taps := 0
	var speed := 0.
	if game.has_method("get_clones") and game._player and not animals.is_empty() and game._player.is_swimming():
		var player = game._player
		sk = player.get_skeleton()
		taps = maxi(0,player.interact_presses-presses)
		presses = player.interact_presses
		speed = player.velocity.length()
		if sk:
			bind_player(sk)
	var planes := cam.get_frustum()
	for i in animals.size():
		var a := animals[i]
		if not a.placed or ((a.node.global_position-eye)*Vector3(1,0,1)).length_squared()>6400.:
			place(a,water,eye,i)
		if not a.placed:
			a.node.hide()
			continue
		var d := a.node.global_position.distance_to(eye)
		var range_scale := sqrt(a.size)
		a.node.visible = d<42.*range_scale
		if a.node.visible:
			for plane in planes:
				if plane.distance_to(a.node.global_position)>.5*a.size:
					a.node.hide()
					break
		if not a.node.visible and d>options.graphics_octopus_range+6. and a.mode not in [Mode.HOLD,Mode.FLEE]:
			continue
		var lod := 0 if d<6.*range_scale else (1 if d<16.*range_scale else 2)
		for k in 3:
			a.meshes[k].visible = k==lod
		advance(a,water,sk,minf(.1,delta),taps,speed)
		if sk and (a.node.visible or a.mode==Mode.HOLD) and a.node.global_position.distance_to(sk.global_position)<2.+.5*a.size and not clear_pose(a,sk):
			a.node.hide()
			if a.mode!=Mode.FLEE:
				release(a)
