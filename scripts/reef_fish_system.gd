extends Node3D

const Ship := preload("res://scripts/vehicles/ship_controller.gd")
const Reef := preload("res://scripts/reef_scatter.gd")
const ATLAS := preload("res://assets/ocean/fish/atlas.png")
const NAMES := ["clownfish","blue_tang","yellow_tang","moorish_idol","lionfish","parrotfish","fish_generic2","royal_gramma"]
const LENGTH := [.12,.26,.18,.22,.34,.55,.28,.10]
const MIN_SPEED := [.18,.4,.3,.3,.08,.25,.8,.3]
const SPEED := [.42,.9,.65,.7,.25,.8,1.6,.85]
const RADIUS := [.8,5.,4.,4.,2.,4.,10.,2.]
const GROUP_SIZE := [2,4,4,5,1,2,16,16]
const QUOTA := [[2,2,2,3,1,2,16,16],[4,4,6,6,2,2,40,40],
	[8,8,10,9,3,4,80,96],[12,12,16,15,5,4,144,176]]
const CELL := 1.6
const LOOP := [Vector3(-5,0,-4),Vector3(5,-.5,-4),Vector3(5,0,4),Vector3(-5,.5,4)]

const Spa := preload("res://scripts/fish_spa.gd")
var spa := Spa.new()
var swimmer
var sample_time := 0.

class School:
	var flee := 0.
	var first: int
	var end: int
	var kind: int
	var anchor: Vector3
	var slot := -1
	var roaming := false
	var home: Vector3
	var center: Vector3
	var waypoint := 0
	var elapsed := 0.
	var offscreen := 0.
	var interval := 0.
	var near := false
	var draw := false
	var due := false

var schools: Array[School] = []
var batches: Array[MultiMesh] = []
var pos := PackedVector3Array()
var vel := PackedVector3Array()
var next_pos := PackedVector3Array()
var next_vel := PackedVector3Array()
var previous_vel := PackedVector3Array()
var previous := PackedVector3Array()
var membership: Array[School] = []
# Preallocated spatial hash. Collisions are resolved by matching cell IDs.
const MASK := 2047
const EMPTY := []
const LATERAL := [0.,-5.,6.,3.]
var heads := PackedInt32Array()
var links := PackedInt32Array()
var cells: Array[Vector3i] = []
var counts := PackedInt32Array()
var bounds: Array[AABB] = []
var hull_pool: Array[Array] = []
var projection := Projection()
var planes: Array[Plane] = []
var open_water := false
var last_eye := Vector3.INF
var relocate_delay := 0.
var rocks := {}
var hulls: Array[Array] = []
var player := Vector3.INF
var material := ShaderMaterial.new()
var swim_time := 0.
var phase := PackedFloat32Array()
var dirty := true
var distance_limit := 36.
var updates := 0
var uploads := 0
var sleep_time := 0.
var offsets: Array[Vector3i] = [Vector3i.ZERO]


func _ready():
	heads.resize(MASK+1)
	counts.resize(8)
	bounds.resize(8)
	planes.resize(6)
	for x in range(-1,2):
		for y in range(-1,2):
			for z in range(-1,2):
				if x or y or z:
					offsets.append(Vector3i(x,y,z))
	material.shader = preload("res://shaders/reef_fish.gdshader")
	material.set_shader_parameter("atlas", ATLAS)
	for species in NAMES:
		var node := MultiMeshInstance3D.new()
		node.layers = 1
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.custom_aabb = AABB(Vector3(-193,-30,319),Vector3(66,30,66))
		node.extra_cull_margin = .15
		node.material_override = material
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = load("res://assets/ocean/fish/%s.obj" % species)
		node.multimesh = mm
		add_child(node)
		batches.append(mm)


# Allocate exact totals even for a manually entered count.
func _quotas(total: int, start: int, end: int, tier: int) -> Array[int]:
	var weights: Array = QUOTA[tier]
	for row in QUOTA:
		if (row[0]+row[1]+row[2]+row[3]+row[4]+row[5] if start == 0 else row[6]+row[7]) == total:
			weights = row
	var sum := 0
	for k in range(start,end):
		sum += weights[k]
	var counts: Array[int] = []
	var remainder := []
	var left := total
	for k in range(start,end):
		var share: float = float(total)*weights[k]/sum
		counts.append(floori(share))
		remainder.append(share-floorf(share))
		left -= counts.back()
	for n in left:
		var index := remainder.find(remainder.max())
		counts[index] += 1
		remainder[index] = -1.
	return counts


func configure(water: Node3D):
	dirty = false
	spa.reset()
	sample_time = 0.
	sleep_time = 0.
	hide()
	schools.clear()
	membership.clear()
	pos.clear()
	vel.clear()
	rocks.clear()
	open_water = false
	relocate_delay = 0.
	for mm in batches:
		mm.visible_instance_count = 0
	var options: Dictionary = water.core_options
	if not options.get("graphics_reef_fish",true):
		return
	var reef: Reef = water.reef
	var tier := int(options.get("graphics_ocean_detail",3))-1
	distance_limit = options.get("graphics_fish_range",36.)
	var counts := _quotas(int(options.get("graphics_reef_fish_count",42)),0,6,tier)
	counts.append_array(_quotas(int(options.get("graphics_school_count",176)),6,8,tier))
	if reef.visible:
		for node in reef.batches:
			var batch: Vector2i = reef.batches[node]
			var k := batch.x
			if k in [0,4,5]:
				continue
			for n in node.multimesh.visible_instance_count:
				var t: Transform3D = reef.population[k][batch.y+n][1]
				var center: Vector3 = t.origin+t.basis.y*Reef.HEIGHT[k]*.5
				var r: float = Reef.RADIUS[k]*t.basis.y.length()+.3
				# Insert into all intersecting cells, including a steering margin.
				for offset in offsets:
					var key := Vector3i((center/4.).floor())+offset
					if not AABB(Vector3(key)*4.,Vector3.ONE*4.).grow(r+1.).has_point(center):
						continue
					if not rocks.has(key):
						rocks[key] = []
					rocks[key].append(Vector4(center.x,center.y,center.z,r))
	for k in 8:
		var hosts: PackedVector3Array = reef.anchors.anemone if k == 0 else reef.anchors.coral
		if k != 6 and hosts.is_empty():
			continue
		var mm := batches[k]
		if mm.instance_count < counts[k]:
			mm.instance_count = counts[k]
			mm.visible_instance_count = 0
		for n in range(0,counts[k],GROUP_SIZE[k]):
			var g := School.new()
			g.kind = k
			g.first = pos.size()
			g.elapsed = fmod(schools.size()*.013,.033)
			var group_id := floori(float(n)/GROUP_SIZE[k])
			if k == 6:
				g.home = Vector3(-160,water.SEA-3.2,332+group_id%3*18)
				g.waypoint = group_id%4
			else:
				g.home = hosts[(group_id+(0 if k==0 else k-1))%hosts.size()]
				g.home.y += [.38,1.,.9,1.,.65,.8,0.,1.45][k]
			g.anchor = g.home
			if k == 6 and group_id < 3:
				g.slot = group_id
			elif k == 5 and group_id == 0:
				g.slot = 3
			g.center = g.home
			if k == 6:
				g.center += LOOP[g.waypoint]
				g.waypoint = (g.waypoint+1)%4
			for j in mini(GROUP_SIZE[k],counts[k]-n):
				var angle := (j+1)*2.4+k
				var p := g.center+Vector3(cos(angle),.35*sin(angle*4.),sin(angle))*sqrt(j+1.)*(.38 if k==6 else .16)
				p.y = maxf(p.y,water._bed_height(p.x,p.z)+.25+LENGTH[k]*.5)
				if p.y > water.get_water_height_at(p)-.45-LENGTH[k]*.5:
					continue
				pos.append(p)
				vel.append(Vector3(-sin(angle),0,cos(angle))*MIN_SPEED[k])
				membership.append(g)
			g.end = pos.size()
			if g.end > g.first:
				schools.append(g)
	links.resize(pos.size())
	cells.resize(pos.size())
	phase.resize(pos.size())
	for i in pos.size():
		phase[i] = fmod(i*2.4,TAU)
	previous_vel = vel.duplicate()
	previous = pos.duplicate()
	next_pos.resize(pos.size())
	next_vel.resize(pos.size())


# Reuse the existing silver schools and one cruising pair. Validate a
# complete formation before publishing it, including on return to the reef.
func _place(water: Node3D, g: School, center: Vector3, roaming: bool) -> bool:
	var margin: float = LENGTH[g.kind]*.5
	for i in range(g.first,g.end):
		var j := i-g.first+1
		var angle := j*2.4+g.kind
		var p := center+Vector3(cos(angle),.35*sin(angle*4.),sin(angle))*sqrt(j)*(.38 if g.kind==6 else .16)
		var low: float = water._bed_height(p.x,p.z)+.25+margin
		var high: float = water.get_water_height_at(p)-.5-margin
		if low > high or (roaming and (p.y < low-1. or p.y > high+1.)):
			return false
		p.y = clampf(p.y,low,high)
		for hull in hulls:
			if _hull_push(p,hull,0.).length_squared() > .25:
				return false
		next_pos[i] = p
	for i in range(g.first,g.end):
		spa.visits.erase(i)
		pos[i] = next_pos[i]
		previous[i] = pos[i]
		previous_vel[i] = vel[i]
	g.home = center
	g.center = center
	g.roaming = roaming
	g.offscreen = 0.
	return true


func _relocate(water: Node3D, eye: Vector3, forward: Vector3, above: bool, delta: float) -> bool:
	var reef_distance := eye.distance_squared_to(Vector3(-160,water.SEA-5.,352))
	var away := reef_distance > (3600. if open_water else 4900.)
	if not away and not open_water:
		return false
	if away and above:
		return false
	relocate_delay -= delta
	if away == open_water and relocate_delay > 0. and last_eye.distance_squared_to(eye)<100.:
		return false
	last_eye = eye
	relocate_delay = .5
	open_water = away
	var sampled := false
	for g in schools:
		if g.slot < 0 or (not away and not g.roaming):
			continue
		if away and g.roaming and eye.distance_to(g.center)<minf(distance_limit,16.) and g.offscreen<2.:
			continue
		if not sampled:
			_obstacles(water,eye)
			sampled = true
		if not away:
			if not _place(water,g,g.anchor,false):
				open_water = true
			continue
		var side := forward.cross(Vector3.UP).normalized()
		var reach := minf(distance_limit*.75,7.+g.slot*2.)
		for attempt in 4:
			var direction := forward.rotated(Vector3.UP,attempt*1.57)
			var center := eye+direction*reach+side*float(LATERAL[g.slot])
			var low: float = water._bed_height(center.x,center.z)+1.6
			var high: float = water.live_sea_level-2.
			if low > high:
				continue
			center.y = clampf(center.y,low,high)
			if _place(water,g,center,true):
				break
	return sampled


func tick(water: Node3D, cam: Camera3D, delta: float):
	if dirty:
		configure(water)
	if schools.is_empty():
		return
	sample_time += delta
	sleep_time -= delta
	if sleep_time > 0.:
		return
	var eye := cam.global_position
	if eye.y > water.live_sea_level+60. or water.city_pools.at(eye.x,eye.z) or water._bed_height(eye.x,eye.z) >= water.live_sea_level:
		sleep_time = .5
		spa.reset()
		sample_time = 0.
		hide()
		return
	var above: bool = eye.y > water.get_water_height_at(eye)
	var sampled := _relocate(water,eye,-cam.global_basis.z,above,delta)
	var nearby := false
	for g in schools:
		if g.center.distance_squared_to(eye) <= (distance_limit+12.)*(distance_limit+12.):
			nearby = true
			break
	if not nearby:
		sleep_time = .5
		spa.reset()
		sample_time = 0.
		hide()
		return
	# Cache camera-local planes instead of allocating get_frustum() each frame.
	var current := cam.get_camera_projection()
	if current != projection:
		projection = current
		for i in 6:
			planes[i] = projection.get_projection_plane(i)
	var view := cam.get_camera_transform().affine_inverse()
	var active := false
	var due := false
	for g in schools:
		var d := eye.distance_to(g.center)
		var extent := 4. if g.kind >= 6 else float(RADIUS[g.kind])+1.
		g.draw = d < distance_limit+12. and (not above or d < 18.)
		if g.draw:
			var local := view*g.center
			for plane in planes:
				if plane.distance_to(local) > extent:
					g.draw = false
					break
		g.offscreen = 0. if g.draw else g.offscreen+delta
		active = active or g.draw
		g.due = false
		if d > distance_limit or g.offscreen >= 1. or (above and d >= 18.):
			continue
		g.near = d < (16. if g.near else 14.)
		g.interval = .2 if above else (1./30. if g.near else 1./15.)
		g.elapsed += delta
		if g.elapsed >= g.interval:
			g.elapsed = minf(g.elapsed-g.interval,g.interval)
			g.due = true
			due = true
	if not active and not due:
		hide()
		return
	if due and not sampled:
		_obstacles(water,eye)
	if due:
		spa.sample(swimmer,water.core_options,sample_time,schools)
		sample_time = 0.
		_step(water)
	visible = active
	if active:
		swim_time += delta
		material.set_shader_parameter("swim_time",swim_time)
		_upload()


func _obstacles(water: Node3D, eye: Vector3):
	var game = water.get_parent().get_parent()
	player = Vector3.INF
	swimmer = null
	var used := 0
	if not game or not game.has_method("get_clones"):
		hulls.clear()
		return
	if is_instance_valid(game._player):
		player = game._player.global_position
		swimmer = game._player
	if game.vehicle_system:
		for body in game.vehicle_system.vehicles:
			if body is Ship and body.is_inside_tree() and body.global_position.distance_to(eye)<distance_limit+body.profile.length_m+15.:
				var half := Vector3(body.profile.beam_m,body.profile.draft_m*2.,body.profile.length_m)*.5
				if used == hull_pool.size():
					hull_pool.append([Transform3D.IDENTITY,Vector3.ZERO,Vector3.ZERO])
				var hull := hull_pool[used]
				hull[0] = body.global_transform
				hull[1] = half+Vector3.ONE*1.2
				hull[2] = body.linear_velocity
				if used == hulls.size():
					hulls.append(hull)
				else:
					hulls[used] = hull
				used += 1
	if hulls.size() != used:
		hulls.resize(used)


func _step(water: Node3D):
	heads.fill(-1)
	for g in schools:
		if not g.due and not g.draw:
			continue
		for i in range(g.first,g.end):
			var key := Vector3i((pos[i]/CELL).floor())
			var bucket := hash(key)&MASK
			cells[i] = key
			links[i] = heads[bucket]
			heads[bucket] = i
	spa.recruit(self)
	for g in schools:
		if not g.due:
			continue
		var target := g.home
		if g.kind == 6:
			if g.center.distance_to(g.home+LOOP[g.waypoint]) < 1.5:
				g.waypoint = (g.waypoint+1)%4
			target += LOOP[g.waypoint]
		var surface: float = water.get_water_height_at(g.center)
		for i in range(g.first,g.end):
			_integrate(water,g,i,target,surface)
			updates += 1
	for g in schools:
		if g.due:
			g.flee = maxf(0.,g.flee-g.interval)
			g.center = Vector3.ZERO
			for i in range(g.first,g.end):
				# Offset the shader clock when frequency changes.
				var change: float = (vel[i].length()-next_vel[i].length())/SPEED[g.kind]
				phase[i] = fmod(phase[i]+swim_time*TAU*3.6*change,TAU)
				previous_vel[i] = vel[i]
				previous[i] = pos[i]
				pos[i] = next_pos[i]
				vel[i] = next_vel[i]
				g.center += pos[i]
			g.center /= g.end-g.first


func _flock(g: School, i: int) -> Vector3:
	var p := pos[i]
	var key := Vector3i((p/CELL).floor())
	var separate := Vector3.ZERO
	var alignment := Vector3.ZERO
	var cohesion := Vector3.ZERO
	var peers := 0
	var checked := 0
	var near := 0
	for offset in offsets:
		if checked >= 32 or near >= 12:
			break
		var cell := key+offset
		var cursor := heads[hash(cell)&MASK]
		while cursor >= 0 and checked < 32 and near < 12:
			var j := cursor
			cursor = links[j]
			if cells[j] != cell:
				continue
			checked += 1
			if j == i:
				continue
			var gap := p-pos[j]
			var d := gap.length()
			if d > CELL:
				continue
			near += 1
			var other := membership[j]
			var space: float = .65*(LENGTH[g.kind]+LENGTH[other.kind])
			if other.kind == 4 and (g.kind == 0 or g.kind == 7):
				space = 1.5
			if d < space:
				separate += gap.normalized()*(1.-d/space)
			if other == g and g.kind != 4:
				alignment += vel[j]
				cohesion -= gap
				peers += 1
	var force := separate.limit_length()*2.2
	if peers:
		force += (alignment/peers-vel[i])*(1.6 if g.kind==6 else 1.) + (cohesion/peers).limit_length()*.7
	return force


# Signed displacement to nearest box face, including points inside the hull.
func _hull_push(point: Vector3, hull: Array, lookahead: float) -> Vector3:
	var frame: Transform3D = hull[0]
	var local: Vector3 = frame.basis.transposed()*(point-frame.origin-hull[2]*lookahead)
	var gap: Vector3 = local.abs()-hull[1]
	var axis := gap.max_axis_index()
	var push := Vector3.ZERO
	push[axis] = maxf(0.,.5-gap[axis])*(1. if local[axis]>=0. else -1.)
	return frame.basis*push


func _clear_contact(water: Node3D, point: Vector3, margin: float) -> bool:
	if point.y<water._bed_height(point.x,point.z)+.19+margin or point.y>water.get_water_height_at(point)-.4-margin:
		return false
	for hull in hulls:
		if not _hull_push(point,hull,0.).is_zero_approx():
			return false
	for sphere: Vector4 in rocks.get(Vector3i((point/4.).floor()),EMPTY):
		if point.distance_to(Vector3(sphere.x,sphere.y,sphere.z))<sphere.w+margin:
			return false
	return true


func _integrate(water: Node3D, g: School, i: int, target: Vector3, surface: float):
	var p := pos[i]
	var v := vel[i]
	var k := g.kind
	var dt := g.interval
	var margin: float = LENGTH[k]*.5
	var visit: Spa.Visit = spa.visits.get(i)
	if visit:
		var point := spa.advance(visit,p,margin,dt)
		if point.is_finite() and _clear_contact(water,point,margin):
			next_pos[i] = point
			next_vel[i] = -visit.normal*.18 if visit.stage!=Spa.Stage.APPROACH else p.direction_to(point)*.85
			return
		spa.visits.erase(i)
	var force := _flock(g,i)
	var home := target-p
	var radius: float = RADIUS[k]
	var time: float = water.clock+i*2.4
	if k == 6:
		force += home.normalized()*1.3
	else:
		force += home.normalized()*1.3*smoothstep(.6,1.,home.length()/radius)
		force += Vector3(home.z,0,-home.x).normalized()*.22
	force += Vector3(sin(time),.5*cos(time*.7),cos(time))*(.35 if k==7 else .15)
	var ahead := p+v*.45
	var avoid := Vector3.ZERO
	if ahead.y < water._bed_height(ahead.x,ahead.z)+.45+margin:
		avoid.y += 1.
	if ahead.y > surface-.7-margin:
		avoid.y -= 1.
	for sphere: Vector4 in rocks.get(Vector3i((ahead/4.).floor()),EMPTY):
		var gap := ahead-Vector3(sphere.x,sphere.y,sphere.z)
		if gap.length() < sphere.w+margin+.25:
			avoid += gap.normalized()*(sphere.w+margin+.25-gap.length())*2.
	if player.is_finite():
		var gap := ahead-player
		gap.y -= clampf(gap.y,0.,1.7)
		if gap.length() < 1.5+margin:
			avoid += gap.normalized()*2.
	for hull in hulls:
		var push := _hull_push(ahead,hull,.45)
		avoid += push+push.cross(Vector3.UP)*.45
	var cap := 2.5
	if not avoid.is_zero_approx():
		force = force*.25+avoid*5.
		cap = 5.
	var desired := v+force.limit_length(cap)*dt
	var speed := clampf(desired.length(),MIN_SPEED[k],SPEED[k])
	var heading := v.normalized()
	if not desired.is_zero_approx():
		var axis := heading.cross(desired)
		if axis.length_squared() > .000000001:
			heading = heading.rotated(axis.normalized(),minf(PI*dt,heading.angle_to(desired)))
	v = heading*speed
	if g.flee>0. and spa.skeleton:
		var away := spa.center.direction_to(p)
		v = (away+avoid*.3).normalized()*(1.4+g.flee*2.)
	var q := p+v*dt
	# A fast ship can cross the avoidance margin between two school ticks.
	for hull in hulls:
		var correction := _hull_push(q,hull,dt)
		if correction.length() > .5:
			var normal := correction.normalized()
			q += correction-normal*.5
			if v.dot(normal) < 0.:
				v = v.bounce(normal)
	var bottom: float = water._bed_height(q.x,q.z)+.19+margin
	if q.y > surface-1.5 or q.y > water.live_sea_level-2.8:
		surface = water.get_water_height_at(q)
	var top := surface-.4-margin
	if bottom > top:
		q = p
		v = -v
	elif q.y < bottom or q.y > top:
		q.y = clampf(q.y,bottom,top)
		v.y *= -.5
		if v.length_squared() < .000001:
			v = Vector3.RIGHT*MIN_SPEED[k]
	next_pos[i] = q
	next_vel[i] = v


func _upload():
	counts.fill(0)
	for g in schools:
		if not g.draw:
			continue
		var k := g.kind
		var mm := batches[k]
		var fraction := minf(1.,g.elapsed/g.interval) if g.interval > 0. else 1.
		for i in range(g.first,g.end):
			var index: int = counts[k]
			var heading := previous_vel[i].lerp(vel[i],fraction).normalized()
			if heading.is_zero_approx():
				heading = vel[i].normalized()
			var basis := Basis.looking_at(heading,Vector3.RIGHT if absf(heading.y)>.99 else Vector3.UP)
			var turn := previous_vel[i].normalized().cross(vel[i].normalized()).y
			basis = basis.rotated(heading,clampf(turn,-.2,.2))
			var t := Transform3D(basis.scaled(Vector3.ONE*LENGTH[k]),previous[i].lerp(pos[i],fraction))
			bounds[k] = AABB(t.origin,Vector3.ZERO) if index==0 else bounds[k].expand(t.origin)
			mm.set_instance_transform(index,t)
			var ratio: float = vel[i].length()/SPEED[k]
			mm.set_instance_custom_data(index,Color(phase[i],ratio,.5+.5*ratio,.88+.035*(i%7)))
			counts[k] += 1
			uploads += 1
	for k in 8:
		if counts[k]:
			var node := get_child(k) as MultiMeshInstance3D
			if not node.custom_aabb.encloses(bounds[k].grow(.8)):
				node.custom_aabb = bounds[k].grow(3.)
		if batches[k].visible_instance_count != counts[k]:
			batches[k].visible_instance_count = counts[k]
