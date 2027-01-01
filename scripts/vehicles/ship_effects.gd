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


var spray: Pool
var foam: Pool
var tracks := {}
var _nearby := []
var _drained := true
var _water: Node3D


func tick(system: Node, dt: float) -> void:
	var options: Dictionary = system.core_options
	var active: bool = system.current_map == "city" and options.get("ship_enabled", true)
	var bow: bool = active and options.get("ship_bow", true)
	var wake: bool = active and options.get("ship_wake", true)
	_nearby.clear()
	if (bow or wake) and system.player:
		for ship in system.vehicles:
			if is_instance_valid(ship) and ship is Ship and ship.visible and not ship.freeze and -ship.global_basis.z.dot(ship.linear_velocity) > .6:
				var d: float = system.player.global_position.distance_squared_to(ship.global_position)
				if d < 180. * 180.:
					_nearby.append([d, ship])
	if _nearby.is_empty() and _drained:
		return
	if not foam:
		spray = Pool.new(system, 36, true)
		foam = Pool.new(system, 192, false)
	if not is_instance_valid(_water) or not _water.is_inside_tree():
		_water = system.get_tree().get_first_node_in_group("ocean_water") as Node3D
	foam.advance(dt, _water, wake and _water != null, clampi(int(options.get("ship_wake_limit", 96)), 8, 192))
	spray.advance(dt, null, bow, 36)
	if _nearby.is_empty():
		tracks.clear()
		_drained = foam.mesh.visible_instance_count == 0 and spray.mesh.visible_instance_count == 0
		return
	_drained = false
	_nearby.sort_custom(func(a,b): return a[0] < b[0])
	var next := {}
	for i in mini(3, _nearby.size()):
		var ship: Ship = _nearby[i][1]
		var id := ship.get_instance_id()
		var state: Dictionary = tracks.get(id, {"credit": 0.})
		_emit(ship, state, dt, bow, wake)
		next[id] = state
	tracks = next


func _emit(ship: Ship, state: Dictionary, dt: float, bow: bool, wake: bool) -> void:
	var options := ship.core_options
	var side := ship.global_basis.x
	var speed := -ship.global_basis.z.dot(ship.linear_velocity)
	var stern := ship.to_global(ship.stern)
	var spacing := clampf(ship.profile.length_m * .09, 2., 8.)
	if not wake:
		state.erase("last")
	elif not state.has("last") or stern.distance_squared_to(state.last) >= spacing * spacing:
		state.last = stern
		var life: float = clampf(4. + ship.profile.length_m * .08, 4., 14.) * options.get("ship_wake_length", 1.)
		var width: float = maxf(1.5, ship.profile.beam_m * .7) * options.get("ship_wake_width", 1.)
		for sign_x in [-1., 1.]:
			var outward: Vector3 = side * sign_x * width
			var shape := Basis(Vector3.UP, ship.global_rotation.y + sign_x * .24).scaled_local(Vector3(width, 1., spacing * 2.6))
			foam.put(stern + outward * .35, shape, outward * 1.6 / life, life)
	if not bow:
		return
	var tip := ship.to_global(ship.bows[0])
	var depth: float = ship.ocean.get_water_height_at(tip) - tip.y
	var impact := clampf((depth - state.get("depth", depth)) / dt, 0., 3.)
	state.depth = depth
	var power := clampf((speed * .1 + impact * .25) * options.get("ship_bow_strength", 1.), 0., 2.)
	state.credit += dt * power * 22.
	while state.credit >= 1.:
		state.credit -= 1.
		for marker in ship.bows:
			var pos := ship.to_global(marker)
			pos.y = ship.ocean.get_water_height_at(pos)
			var velocity := ship.linear_velocity * .55 + (side * signf(marker.x) + Vector3.UP) * randf_range(1., 2.5) * power
			spray.put(pos, Basis.IDENTITY.scaled(Vector3.ONE * randf_range(.12,.34)), velocity, .48)
