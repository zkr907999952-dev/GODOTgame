extends RefCounted

# Only these capsule axes may receive a visit. Spine and shoulders use the rear side.
const SITES := ["Hand_a","Forearm_a","UpperArm_a","Shoulder_a","Foreleg_a","Foot_a","C_Spine_c"]
var capsules := {}


func _init():
	for spec in RagdollSystem.BONES:
		if spec.kind=="capsule":
			capsules[spec.name] = spec


enum Stage { APPROACH, DART, TOUCH, RETREAT }

class Visit:
	var school
	var bone: String
	var axis: Vector3
	var normal: Vector3
	var skin: Vector3
	var stage := Stage.APPROACH
	var age := 0.
	var hold := 0.
	var site: int

var visits := {}
var skeleton: Skeleton3D
var center := Vector3.ZERO
var still := 0.
var cooldown := 0.
var scan := 0.
var last_velocity := Vector3.INF
var cursor := 0
var radius := 4.
var limit := 6
var ready := false


func reset():
	visits.clear()
	skeleton = null
	last_velocity = Vector3.INF
	still = 0.
	cooldown = 0.
	scan = 0.
	ready = false


func pose(key: String) -> Transform3D:
	return skeleton.global_transform*skeleton.get_bone_global_pose(skeleton.find_bone(key))


func sample(body, options: Dictionary, dt: float, schools: Array):
	if not options.get("graphics_fish_spa",true) or not is_instance_valid(body) or not body.is_swimming():
		reset()
		return
	skeleton = body.get_skeleton()
	if not skeleton or skeleton.find_bone("C_Hip_a") < 0 or skeleton.find_bone("C_Spine_d") < 0:
		reset()
		return
	center = pose("C_Hip_a").origin
	radius = options.get("graphics_fish_spa_radius",4.)
	limit = int(options.get("graphics_fish_spa_max",6))
	var threshold: float = options.get("graphics_fish_spa_scare",2.5)
	var velocity: Vector3 = body.velocity
	var speed := velocity.length()
	var violent := speed >= threshold or (last_velocity.is_finite() and velocity.distance_to(last_velocity) >= threshold*.65)
	var sprinting: bool = speed>.3 and (body.touch_sprint or Input.is_action_pressed("sprint"))
	last_velocity = velocity
	cooldown = maxf(0.,cooldown-dt)
	scan -= dt
	if violent or sprinting or body.melee.current != "" or body.get_loco().get_active_swim_clip()=="swimFreestyle":
		cooldown = 1.5
		for g in schools:
			if g.center.distance_to(center) <= radius+2.:
				g.flee = .7
		for i in visits:
			visits[i].school.flee = .7
	var surgery = body.get_surgery()
	var organs = body.get_organs()
	var safe: bool = body.get_hp() >= body.get_max_hp()
	if (surgery and (surgery.is_active() or surgery.has_open_wound())) or (organs and not organs.tools.wounds.is_empty()):
		safe = false
	still = still+dt if safe and cooldown<=0. and speed<=minf(.55,threshold*.6) else 0.
	ready = still >= float(options.get("graphics_fish_spa_still",2.))
	if not ready:
		visits.clear()
	for i in visits.keys():
		if visits.size()>limit or not visits[i].school.draw:
			visits.erase(i)


func anchor(v: Visit, p: Vector3) -> bool:
	var part: String = SITES[v.site%SITES.size()]
	var back := part=="C_Spine_c"
	var side := "L_" if v.site<SITES.size() else "R_"
	var prefix := "" if back else side
	v.bone = prefix+part
	if not capsules.has(v.bone):
		return false
	var spec: Dictionary = capsules[v.bone]
	var tip: String = spec.child
	if skeleton.find_bone(v.bone)<0 or skeleton.find_bone(tip)<0:
		return false
	var a := pose(v.bone).origin
	var b := pose(tip).origin
	var spine := pose("C_Spine_d")
	var out := -spine.basis.z if back or part=="Shoulder_a" else spine.basis.x*(1. if side=="L_" else -1.)
	var axis := a.direction_to(b)
	v.normal = out.slide(axis).normalized()
	if axis.is_zero_approx() or v.normal.is_zero_approx() or v.normal.dot(out)<.3:
		return false
	v.axis = a.lerp(b,.5)
	v.skin = v.axis+v.normal*float(spec.radius)
	# Reject folded limbs near the pelvis or anterior torso and approaches through the body.
	if (p-v.skin).dot(v.normal)<0.:
		return false
	if Geometry3D.get_closest_point_to_segment(center,p,v.skin).distance_to(center)<.32:
		return false
	var abdomen := center.lerp(spine.origin,.48)
	if Geometry3D.get_closest_point_to_segment(abdomen,p,v.skin).distance_to(abdomen)<.15:
		return false
	var chest := spine.origin+spine.basis.z*.085
	return Geometry3D.get_closest_point_to_segment(chest,p,v.skin).distance_to(chest)>.16


func recruit(fish):
	if not ready or scan>0. or visits.size()>=limit:
		return
	scan = .24
	var lo := Vector3i(((center-Vector3.ONE*radius)/fish.CELL).floor())
	var hi := Vector3i(((center+Vector3.ONE*radius)/fish.CELL).floor())
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			for z in range(lo.z,hi.z+1):
				var key := Vector3i(x,y,z)
				var i: int = fish.heads[hash(key)&fish.MASK]
				while i>=0:
					var id := i
					i = fish.links[i]
					var g = fish.membership[id]
					if fish.cells[id]!=key or not g.draw or g.flee>0. or g.kind in [4,5] or visits.has(id) or fish.pos[id].distance_to(center)>radius:
						continue
					var v := Visit.new()
					v.school = g
					for attempt in 4:
						v.site = cursor%(2*SITES.size())
						cursor += 1
						if anchor(v,fish.pos[id]):
							visits[id] = v
							return


func advance(v: Visit, p: Vector3, half: float, dt: float) -> Vector3:
	v.age += dt
	if v.age>11. or p.distance_to(center)>radius+1. or not anchor(v,p):
		return Vector3.INF
	var contact := v.skin+v.normal*half
	var wait := contact+v.normal*.18
	match v.stage:
		Stage.APPROACH:
			var q := p.move_toward(wait,.85*dt)
			if q.distance_to(wait)<.015:
				v.stage = Stage.DART
			return q
		Stage.DART:
			var q := p.move_toward(contact,1.65*dt)
			if q.is_equal_approx(contact):
				v.stage = Stage.TOUCH
			return q
		Stage.TOUCH:
			v.hold += dt
			if v.hold>=.10:
				v.stage = Stage.RETREAT
			return contact
		Stage.RETREAT:
			var q := p.move_toward(wait+v.normal*.18,.95*dt)
			if q.distance_to(contact)>.34:
				return Vector3.INF
			return q
	return Vector3.INF
