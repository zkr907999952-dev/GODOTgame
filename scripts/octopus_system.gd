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
enum Mode { CRAWL, JET, APPROACH, HOLD, FLEE, DROP, HOVER }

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
	var dry := 0.
	var cooldown := 0.
	var slap := false
	var fall := 0.

var animals: Array[Animal] = []
var material := StandardMaterial3D.new()
var quota := Vector2i.ZERO
var contacts := {}
var owner_id := 0
var presses := 0
var options: Dictionary
var swimmer = null
var camera: Camera3D


func _init():
	material.albedo_texture = preload("res://assets/ocean/octopus/skin.png")
	material.normal_enabled = true
	material.normal_texture = preload("res://assets/ocean/octopus/normal.png")
	material.roughness_texture = preload("res://assets/ocean/octopus/rough.png")
	material.ao_enabled = true
	material.ao_texture = material.roughness_texture
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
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
			contacts[key] = best


func surface(sk: Skeleton3D, key: String) -> Transform3D:
	var entry: Dictionary = contacts[key]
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
	n = axis.cross(tangent).normalized()
	return Transform3D(Basis(-n,tangent,(-n).cross(tangent)),p)


func exclusions(sk: Skeleton3D) -> Array:
	var hip := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Hip_a"))
	var belly := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Spine_b"))
	var head := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Head_a"))
	var chest := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("C_Spine_d"))
	return [[chest*Vector3(0,.055,.095),.137],[hip*Vector3(0,-.1,0),.25],[belly*Vector3(0,-.055,.07),.115],[head*Vector3(0,.02,.085),.115]]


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
	a.rig.reset_bone_poses()
	a.escape = -a.node.global_basis.x.normalized()
	a.anchor = ""
	a.mode = Mode.FLEE
	a.age = 0.


# Local +Y runs along a link. The textured sucker rows face local -Z.
func link_pose(a: Animal, k: int, start: Vector3, end: Vector3, outward: Vector3):
	var y := (end-start).normalized()
	var reference := Vector3.BACK if absf(y.z)<.9 else Vector3.UP
	var x := y.cross(outward if absf(y.dot(outward))<.96 else reference).normalized()
	var basis := Basis(x,y,x.cross(y))
	a.rig.set_bone_global_pose(a.joints[k],Transform3D(basis.scaled(Vector3.ONE*start.distance_to(end)/.05),start))


func radius(key: String) -> float:
	if "Forearm" in key:
		return .036
	if "Foreleg" in key:
		return .055
	return .13 if key=="C_Spine_b" else .105


func grip(a: Animal, frame: Transform3D):
	var reach := .04*a.size+(.15 if a.size==1. else 1.25)
	a.node.global_transform = Transform3D(frame.basis.scaled(Vector3.ONE*a.size),frame.origin-frame.basis.x*reach)
	var r := radius(a.anchor)
	var limb := "Fore" in a.anchor
	var first := 3 if a.size==1. else 6
	for arm in 2:
		var point := a.rig.get_bone_global_rest(a.joints[arm*8]).origin
		var side := 1.-2.*arm
		var angle := 0.
		var step := .25
		if a.anchor=="C_Spine_b":
			# Both arcs stay on the posterolateral flank.
			side = -1.
			step = .23 if a.size>1. else .15
		for j in 8:
			var t := j+1-first
			var offset := .0025+.005*(7-j)
			if limb:
				# A tangent chord keeps the middle of each 5 cm link on the capsule.
				step = 2.*atan(.025/(r+offset+.0025))
			if t>0:
				angle += side*step
			var normal := Vector3(-cos(angle),sin(angle),0)
			var pitch := (arm*2.-1.)*(.026+maxi(t,0)*.006)
			if not limb:
				pitch *= .56
			var end := (Vector3(reach+r,0,pitch)+normal*((r+offset)/cos(step*.5)))/a.size
			if t<0:
				end.x = lerpf(point.x,end.x,1./(1-t))
				end.y = lerpf(point.y,0.,1./(1-t))
				if a.size>1.:
					end.x = (reach-[.85,.50,.26,.13,.055][j])/a.size
					end.y = lerpf(point.y,0.,.65)
			link_pose(a,arm*8+j,point,end,normal.rotated(Vector3.BACK,side*step*.5) if t>0 else normal)
			point = end


# Arm seven alternates a lateral slap and a straight thrust. Resolve damage
# only after the complete pose passes the swept-volume test.
func strike(a: Animal, sk: Skeleton3D, dt: float):
	a.cooldown = maxf(0.,a.cooldown-dt)
	var f := surface(sk,"C_Spine_b")
	var wind := smoothstep(0.,.36,a.cooldown)
	var contact := f.origin-f.basis.x*(.004+.36*wind)
	if a.slap:
		contact += f.basis.y*.28*wind
	var start := a.rig.get_bone_global_rest(a.joints[56]).origin
	var goal := a.rig.to_local(contact)
	for j in 8:
		var t := 1.-pow(1.-(j+1)/8.,2.)
		var end := start.lerp(goal,t)+Vector3(0,0,.04*sin(PI*t))
		var prev := 1.-pow(1.-j/8.,2.)
		var from := start.lerp(goal,prev)+Vector3(0,0,.04*sin(PI*prev))
		link_pose(a,56+j,from,end,Vector3.UP)
	if dt==0. or a.cooldown>0. or not clear_pose(a,sk):
		return
	a.cooldown = options.graphics_octopus_cooldown
	a.slap = not a.slap
	var taken: float = swimmer.apply_damage(options.graphics_octopus_damage,{zone="body",hit=f.origin,dir=f.basis.x})
	if taken>0. and camera:
		var shake := camera.create_tween()
		shake.tween_property(camera,"v_offset",.035,.045).as_relative()
		shake.tween_property(camera,"v_offset",-.055,.065).as_relative()
		shake.tween_property(camera,"v_offset",.02,.09).as_relative()


func streamline(a: Animal, pulse: float):
	for arm in 8:
		var radial := Vector3.RIGHT.rotated(Vector3.UP,arm*PI/4.)
		var point := radial*.04
		for j in 8:
			var flare := .07+(1.-pulse)*(.21+.12*sin(a.phase-j*.7+arm))
			var trail := Vector3(0,-.11,.092).normalized()
			var end := point+(trail+radial*flare).normalized()*.05
			link_pose(a,arm*8+j,point,end,radial)
			point = end


func fold_free_arms(a: Animal):
	for arm in range(2,7 if a.size>1. else 8):
		var point := a.rig.get_bone_global_rest(a.joints[arm*8]).origin
		var radial := point.normalized()
		for j in 8:
			var wave := .3*sin(a.phase-arm-j*.68)
			var dir := Vector3(-.6+radial.x*.4,radial.y,wave)
			var end := point+dir.normalized()*.05
			link_pose(a,arm*8+j,point,end,Vector3.BACK)
			point = end


func animate(a: Animal, dt: float, pulse: float):
	var crawl := a.mode==Mode.CRAWL
	var squeeze := .04 if crawl else .2
	a.rig.set_bone_pose_scale(a.rig.find_bone("Mantle"),Vector3(1.-pulse*squeeze,1.+pulse*.08,1.-pulse*squeeze))
	if a.mode in [Mode.JET,Mode.FLEE] or a.mode==Mode.APPROACH:
		streamline(a,pulse)
		return
	if a.mode==Mode.HOLD:
		fold_free_arms(a)
		return
	var steps := ceili(dt*60.)
	for k in 64:
		var j := k%8
		var wave := sin(a.phase-k/8*1.71-j*.59)
		var target := wave*(.095 if crawl else .14)
		if j>0:
			target += .33*a.angles[k-1]
		for sub in steps:
			a.speeds[k] += ((target-a.angles[k])*210.-a.speeds[k]*23.)*dt/steps
			a.angles[k] += a.speeds[k]*dt/steps
		var id := a.joints[k]
		var rest := a.rig.get_bone_rest(id)
		a.rig.set_bone_pose_position(id,rest.origin)
		a.rig.set_bone_pose_scale(id,Vector3.ONE)
		var q := rest.basis.get_rotation_quaternion()
		var lift := (.02 if crawl else -.065)*cos(a.phase-j*.52+k/8)
		if crawl or a.mode==Mode.DROP:
			lift = .19*maxf(0.,sin(a.phase+PI*(k/8)-j*.65)) if j<3 else -.035
		elif a.mode==Mode.HOVER:
			lift = .15*pow(j/7.,2.)*sin(a.phase-j+float(k/8))
		a.rig.set_bone_pose_rotation(id,q*Quaternion(Vector3.BACK,a.angles[k])*Quaternion(Vector3.RIGHT,lift))


func offshore(water, p: Vector3) -> bool:
	return water.live_sea_level-water._bed_height(p.x,p.z)>=35.


func place(a: Animal, water, eye: Vector3, index: int):
	for j in 8:
		var angle := 2.4*index+j*.76
		var p := eye+Vector3(cos(angle),0,sin(angle))*(4.+index*1.8+j)
		p.y = water._bed_height(p.x,p.z)+.055*a.size
		if a.size>1.:
			if not offshore(water,p):
				continue
			p.y = maxf(p.y,minf(eye.y-2.,water.live_sea_level-2.))
		if p.y+.24*a.size < water.live_sea_level and not water.city_pools.at(p.x,p.z):
			a.home = p
			a.node.global_transform = Transform3D(Basis(Vector3.UP,angle).scaled(Vector3.ONE*a.size),p)
			a.rig.reset_bone_poses()
			a.mode = Mode.HOVER if a.size>1. else Mode.CRAWL
			a.anchor = ""
			a.age = 0.
			a.placed = true
			return
	a.placed = false


func advance(a: Animal, water, sk: Skeleton3D, dt: float, taps: int, speed: float, wet := true):
	a.age += dt
	a.phase += dt*4.6
	var pulse := pow(maxf(0.,sin(a.phase)),4.)
	var p := a.node.global_position
	var frame := Transform3D.IDENTITY
	var sense: float = options.graphics_octopus_pursuit if a.size>1. else options.graphics_octopus_range
	if a.mode==Mode.DROP:
		a.fall += dt*9.8
		var floor_y: float = swimmer.global_position.y if swimmer else water._bed_height(p.x,p.z)
		p.y = maxf(floor_y+.055*a.size,p.y-a.fall*dt)
		a.node.global_position = p
		a.node.global_basis = Basis(Vector3.RIGHT,.22*sin(a.age*13.)).scaled(Vector3.ONE*a.size)
		animate(a,dt,pulse)
		if a.age>2.5:
			a.node.hide()
			a.placed = false
			a.mode = Mode.CRAWL
		return
	if a.mode in [Mode.APPROACH,Mode.HOLD]:
		if not sk or not contacts.has(a.anchor):
			release(a)
		else:
			frame = surface(sk,a.anchor)
			if not safe(sk,frame) or (a.mode==Mode.APPROACH and (not wet or p.distance_to(frame.origin)>sense+2.)):
				release(a)
	elif a.mode!=Mode.FLEE and sk and wet and p.distance_to(sk.global_position)<sense+2.:
		var best := sense
		for key in contacts:
			if a.size>1. and (key!="C_Spine_b" or not offshore(water,sk.global_position)):
				continue
			var f := surface(sk,key)
			var d := p.distance_to(f.origin)
			if d < best and (a.size>1. or (p-f.origin).dot(-f.basis.x)>0.) and safe(sk,f):
				best = d
				frame = f
				a.anchor = key
				a.mode = Mode.APPROACH
	if a.mode==Mode.HOLD:
		a.dry = 0. if wet else a.dry+dt
		a.effort += taps+(maxf(0.,speed-1.4)*dt*2. if wet else 0.)
		if not wet:
			a.age = 0.
			if a.dry>=options.graphics_octopus_dry or a.effort>=threshold(a):
				release(a)
				a.mode = Mode.DROP
				a.fall = 0.
				return
		elif a.effort>=threshold(a) or a.age>=options.graphics_octopus_duration:
			release(a)
	var travel := (1.2+2.6*pulse)*dt*(1.6 if a.size>1. else 1.)
	var previous := p
	var bed: float = water._bed_height(p.x,p.z)+.055*a.size
	if a.mode==Mode.APPROACH:
		var goal := frame.origin-frame.basis.x*(1.57 if a.size>1. else .19)
		p = p.move_toward(goal,travel)
		if p.distance_to(goal)<.035:
			a.mode = Mode.HOLD
			a.rig.reset_bone_poses()
			a.age = 0.
			a.dry = 0.
			a.cooldown = .55
			fold_free_arms(a)
			a.effort = 0.
	if a.mode==Mode.HOLD:
		grip(a,frame)
		if a.size>1. and swimmer:
			strike(a,sk,dt if wet else 0.)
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
			p = p.move_toward(a.home+Vector3.UP*1.5,travel*.55)
			if a.age>1.:
				a.mode = Mode.HOVER
				a.age = 0.
		elif a.mode==Mode.HOVER:
			p.y += sin(a.phase)*dt*.11
			if a.age>1.5 and a.size==1.:
				a.mode = Mode.CRAWL
				a.age = 0.
		bed = water._bed_height(p.x,p.z)+.055*a.size
		var high: float = water.live_sea_level-.23*a.size
		if bed>high:
			a.placed = false
			a.node.hide()
			return
		if a.mode!=Mode.APPROACH:
			p.y = clampf(p.y,bed,high)
		if a.mode in [Mode.FLEE,Mode.JET,Mode.APPROACH] and previous.distance_squared_to(p)>.000001:
			var axis := (p-previous).normalized()
			var up := Vector3.UP if absf(axis.y)<.98 else Vector3.BACK
			var local := Vector3(0,.11,-.092).normalized()
			var rotation := Basis.looking_at(axis,up)*Basis(Quaternion(local,Vector3.FORWARD))
			a.node.global_basis = rotation.scaled(Vector3.ONE*a.size)
		elif a.mode in [Mode.CRAWL,Mode.HOVER]:
			a.node.global_basis = Basis.IDENTITY.scaled(Vector3.ONE*a.size)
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
		for j in 8:
			var xf := world*a.rig.get_bone_global_pose(a.joints[arm*8+j])
			var point := xf.origin
			var end := xf*Vector3(0,.05,0)
			var thickness := (.042-.005*j)*xf.basis.y.length()
			for zone in zones:
				var closest := Geometry3D.get_closest_point_to_segment(zone[0],point,end)
				if closest.distance_squared_to(zone[0])<pow(zone[1]+thickness,2.):
					return false
	return true


func tick(water, cam: Camera3D, delta: float):
	options = water.core_options
	if not water.deep_bed or not options.get("graphics_octopus_enabled",false):
		populate(Vector2i.ZERO)
		hide()
		return
	var eye := cam.global_position
	camera = cam
	var offshore_view: bool = eye.y<=water.live_sea_level+12. and not water.city_pools.at(eye.x,eye.z) and water._bed_height(eye.x,eye.z)<water.live_sea_level
	show()
	populate(Vector2i(int(options.graphics_octopus_count),int(options.graphics_octopus_giants)))
	var game = water.get_parent().get_parent()
	var sk: Skeleton3D
	var taps := 0
	var speed := 0.
	swimmer = game._player if game.has_method("get_clones") else null
	var wet: bool = swimmer!=null and swimmer.is_swimming()
	if swimmer and not wet and not animals.any(func(a): return a.mode==Mode.HOLD):
		presses = swimmer.interact_presses
	if swimmer and not animals.is_empty() and (wet or animals.any(func(a): return a.mode in [Mode.HOLD,Mode.DROP])):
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
		var carried := a.mode in [Mode.HOLD,Mode.DROP]
		if not carried and (not offshore_view or (a.size>1. and not offshore(water,eye))):
			a.placed = false
			a.node.hide()
			continue
		if not carried and (not a.placed or ((a.node.global_position-eye)*Vector3(1,0,1)).length_squared()>6400.):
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
		if not a.node.visible and d>(options.graphics_octopus_pursuit if a.size>1. else options.graphics_octopus_range)+6. and not carried and a.mode!=Mode.FLEE:
			continue
		var lod := 0 if d<6.*range_scale else (1 if d<16.*range_scale else 2)
		for k in 3:
			a.meshes[k].visible = k==lod
		advance(a,water,sk,minf(.1,delta),taps,speed,wet)
		if sk and (a.node.visible or a.mode==Mode.HOLD) and a.node.global_position.distance_to(sk.global_position)<2.+.5*a.size and not clear_pose(a,sk):
			a.node.hide()
			if a.mode not in [Mode.FLEE,Mode.DROP,Mode.APPROACH,Mode.HOLD]:
				release(a)
