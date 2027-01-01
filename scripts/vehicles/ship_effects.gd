extends RefCounted

const Ship := preload("ship_controller.gd")

# Both pools use world coordinates. Slots expire in place, with oldest overwritten.
class Pool:
	var mesh := MultiMesh.new()
	var slots := []
	var cursor := 0
	var limit: int
	var tint := Color(.83,.96,1.,.88)

	func _init(parent: Node, capacity: int, spray: bool) -> void:
		limit = capacity
		slots.resize(capacity)
		var quad := QuadMesh.new()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.vertex_color_use_as_albedo = true
		if spray:
			material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			material.billboard_keep_scale = true
		else:
			quad.orientation = PlaneMesh.FACE_Y
		var texture := GradientTexture2D.new()
		texture.gradient = Gradient.new()
		texture.gradient.colors = PackedColorArray([Color.WHITE, Color(1,1,1,0)])
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(.5,.5)
		texture.fill_to = Vector2(1.,.5)
		material.albedo_texture = texture
		quad.material = material
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_colors = true
		mesh.mesh = quad
		mesh.instance_count = capacity
		mesh.visible_instance_count = 0
		var node := MultiMeshInstance3D.new()
		node.top_level = true
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.multimesh = mesh
		parent.add_child(node)

	func put(pos: Vector3, basis: Basis, velocity: Vector3, life: float) -> void:
		slots[cursor] = {"pos": pos, "basis": basis, "velocity": velocity, "life": life, "age": 0.}
		cursor = (cursor + 1) % limit

	func advance(dt: float, water: Node3D, enabled: bool, capacity: int, rising := false) -> void:
		var visible := 0
		for i in limit:
			if slots[i] == null:
				continue
			var slot: Dictionary = slots[i]
			slot.age += dt
			var t: float = slot.age / slot.life
			if t >= 1. or not enabled or i >= capacity:
				slots[i] = null
				mesh.set_instance_color(i, Color.TRANSPARENT)
				continue
			visible = i + 1
			var shape: Basis = slot.basis
			if water:
				slot.pos += slot.velocity * dt
				slot.pos.y = water.get_water_height_at(slot.pos) + .075
				shape = shape.scaled_local(Vector3(1. + t, 1., 1.))
			elif rising:
				slot.pos += slot.velocity * dt
			else:
				slot.velocity.y -= 9.8 * dt
				slot.pos += slot.velocity * dt
			mesh.set_instance_transform(i, Transform3D(shape, slot.pos))
			mesh.set_instance_color(i, Color(tint, tint.a * (1. - t)))
		limit = capacity
		cursor %= limit
		mesh.visible_instance_count = visible


# One live stern plus a distance-sampled history. Keep the stride in sync
# with ocean_water.gdshader. The shader only searches inside each track's box.
const MAX_SHIPS := 4
const STRIDE := 12
const POINTS := [4, 6, 9, STRIDE]
const DROPS := [0, 24, 48, 80]


class Track:
	var history := PackedVector2Array()
	var head := 0
	var count := 0
	var step := 0.
	var credit := 0.
	var flecks := 0.
	var depth := NAN

	func sample(stern: Vector2, spacing: float, capacity: int) -> void:
		if history.size() != capacity or not is_equal_approx(step, spacing) or stern.distance_to(history[head]) > maxf(8., 2. * step):
			history.resize(capacity)
			head = 0
			history[0] = stern
			step = spacing
			count = 1
			return
		# Keep the first segment continuous as a stored point rolls over.
		var delta := stern - history[head]
		if delta.length_squared() >= step * step:
			var point := history[head] + delta.normalized() * step
			head = (head + 1) % capacity
			history[head] = point
			count = mini(count + 1, capacity)


var spray: Pool
var foam: Pool
var tracks := {}
var _nearby := []
var _material: ShaderMaterial
var _bounds := PackedVector4Array()
var _hulls := PackedVector4Array()
var _data := PackedVector4Array()
var _points := PackedVector4Array()


func _init() -> void:
	_bounds.resize(MAX_SHIPS)
	_hulls.resize(MAX_SHIPS)
	_data.resize(MAX_SHIPS)
	_points.resize(MAX_SHIPS * STRIDE)


static func intensity(speed: float, length_m: float) -> float:
	var size := smoothstep(3., 45., length_m)
	return smoothstep(.35, 2., speed) * (.32 + .68 * smoothstep(0., 14., speed)) * (.85 + .55 * size)


func tick(system: Node, dt: float) -> void:
	var options: Dictionary = system.core_options
	var tier := clampi(int(options.get("graphics_ocean_detail", 3)), 1, 4) - 1
	var wake: bool = options.get("ship_wake", true) and options.get("ship_wake_strength", 1.) > 0.
	var drops: bool = tier > 0 and options.get("ship_spray", true) and options.get("ship_spray_amount", 1.) > 0.
	var limit := clampi(int(options.get("ship_wake_count", 3)), 0, MAX_SHIPS)
	_nearby.clear()
	if (wake or drops) and limit and system.current_map == "city" and options.get("ship_enabled", true) and system.player:
		for ship in system.vehicles:
			if not is_instance_valid(ship) or not ship is Ship or not ship.visible or (ship.freeze and not ship.pilot):
				continue
			var d: float = system.player.global_position.distance_squared_to(ship.global_position)
			if d > 220. * 220.:
				continue
			var speed: float = -ship.global_basis.z.slide(Vector3.UP).normalized().dot(ship.linear_velocity)
			if ship.pilot and ship.pilot.far:
				speed = ship.pilot.speed
			if speed > .35:
				_nearby.append([d, ship, speed])
	_nearby.sort_custom(func(a,b): return a[0] < b[0])
	var n := mini(limit, _nearby.size())
	if not n and tracks.is_empty():
		return
	var water: Node3D = _nearby[0][1].ocean if n else null
	var mat: ShaderMaterial = water.water if water and wake else null
	if _material != mat:
		if _material:
			_material.set_shader_parameter("wake_count", 0)
		_material = mat
	if n and tier > 0:
		if drops and not spray:
			spray = Pool.new(system, DROPS[-1], true)
		if wake and not foam:
			foam = Pool.new(system, 192, false)
			foam.tint.a = .54
	if spray:
		spray.advance(dt, null, drops and n > 0, maxi(1, DROPS[tier]))
	if foam:
		foam.advance(dt, water, wake and tier > 0 and n > 0, clampi(int(options.get("ship_wake_limit", 96)), 8, 192))
	if not n:
		tracks.clear()
		return
	var next := {}
	for i in n:
		var ship: Ship = _nearby[i][1]
		var speed: float = _nearby[i][2]
		var id := ship.get_instance_id()
		var track: Track = tracks.get(id)
		if not track:
			track = Track.new()
		next[id] = track
		var power := intensity(speed, ship.profile.length_m)
		if wake:
			_trail(i, ship, track, power, POINTS[tier])
			if tier > 0:
				_flecks(ship, track, speed * dt, _data[i].y)
		else:
			track.history.clear()
		if drops:
			_spray(ship, track, dt, speed, power, tier)
	tracks = next
	if mat:
		mat.set_shader_parameter("wake_bounds", _bounds)
		mat.set_shader_parameter("wake_hulls", _hulls)
		mat.set_shader_parameter("wake_data", _data)
		mat.set_shader_parameter("wake_points", _points)
		mat.set_shader_parameter("wake_count", n)


func _trail(index: int, ship: Ship, track: Track, power: float, points: int) -> void:
	var options := ship.core_options
	var length_m: float = ship.profile.length_m
	var pos := ship.to_global(ship.stern)
	var stern := Vector2(pos.x, pos.z)
	var axis := Vector2(ship.global_basis.z.x, ship.global_basis.z.z).normalized()
	var bow := stern - axis * (ship.stern.z + .5 * length_m)
	var beam: float = ship.profile.beam_m
	var width: float = beam * options.get("ship_wake_width", 1.)
	var reach: float = clampf(length_m * 4.5, 15., 105.) * options.get("ship_wake_length", 1.)
	var strength: float = power * options.get("ship_wake_strength", 1.)
	track.sample(stern, reach / (points - 2), points - 1)
	var base := index * STRIDE
	_points[base] = Vector4(stern.x, stern.y, 0., 0.)
	var box := Rect2(stern, Vector2.ZERO)
	var previous := stern
	var distance := 0.
	for j in track.count:
		var point := track.history[track.head - j]
		var span := previous.distance_to(point)
		distance += span
		_points[base + j + 1] = Vector4(point.x, point.y, distance, 1. / maxf(.0001, span * span))
		box = box.expand(point)
		previous = point
	box = box.grow(width + .42 * distance).merge(Rect2(bow, Vector2.ZERO).grow(beam))
	_bounds[index] = Vector4(box.position.x, box.position.y, box.end.x, box.end.y)
	_data[index] = Vector4(width, strength, 1. / reach, track.count)
	_hulls[index] = Vector4(bow.x, bow.y, beam, options.get("ship_bow_strength", 1.) if options.get("ship_bow", true) else 0.)


# Sparse short-lived bubbles above the central wash reuse the old foam pool.
func _flecks(ship: Ship, track: Track, travel: float, strength: float) -> void:
	track.flecks += travel
	if track.flecks < 1.:
		return
	track.flecks = 0.
	var width := minf(4., ship.profile.beam_m * .55) * minf(1.5, strength)
	var stern := ship.to_global(ship.stern)
	for side in [-1., 1.]:
		var outward: Vector3 = ship.global_basis.x * side * width
		foam.put(stern + outward * .2, Basis.IDENTITY.scaled(Vector3.ONE * width), outward * .42, .7)


func _spray(ship: Ship, track: Track, dt: float, speed: float, power: float, tier: int) -> void:
	var options := ship.core_options
	var bow: bool = options.get("ship_bow", true)
	var tip := ship.to_global(ship.bows[0])
	var depth: float = ship.ocean.get_water_height_at(tip) - tip.y
	var impact := 0. if is_nan(track.depth) else clampf((depth - track.depth) / dt, 0., 3.)
	track.depth = depth
	track.credit += dt * (10. + 8. * tier) * power * options.get("ship_spray_amount", 1.)
	while track.credit >= 1.:
		track.credit -= 1.
		var front := bow and randf() < .45
		var gain := power
		if front:
			gain = minf(2., (power + .18 * impact) * options.get("ship_bow_strength", 1.))
		if gain <= 0.:
			continue
		for marker in ship.bows:
			var side := ship.global_basis.x * signf(marker.x)
			var source := marker if front else Vector3(signf(marker.x) * ship.profile.beam_m * .48, 0., randf_range(-.28, .24) * ship.profile.length_m)
			var pos := ship.to_global(source)
			pos.y = ship.ocean.get_water_height_at(pos)
			var velocity := -ship.global_basis.z * speed * .48 + (side + Vector3.UP) * randf_range(1.4, 3.4) * gain
			spray.put(pos, Basis.IDENTITY.scaled(Vector3.ONE * randf_range(.14,.42) * gain), velocity, .46)
