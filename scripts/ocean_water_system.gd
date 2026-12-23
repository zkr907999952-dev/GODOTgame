extends Node3D

const SEA := -4.6
const BOUNDS := Rect2(-1769, -1471, 3000, 3000)
# Eastern beach at y=-4, sampled every 20 m from z=-480.
const EDGE := [
	397,
	419,
	429,
	433,
	437,
	439,
	443,
	439,
	437,
	437,
	437,
	436,
	436,
	438,
	439,
	439,
	439,
	436,
	433,
	431,
	424,
	410,
	393,
	360,
	311,
	293,
	294,
	298,
	298,
	298,
	301,
	301,
	301,
	297,
	297,
	297,
	298,
	299,
	299,
	296,
	290,
	284,
	268,
	237
]
var clock := 0.0
var water := ShaderMaterial.new()
var overlay := ColorRect.new()
var shafts := MeshInstance3D.new()
var camera: Camera3D
var original: Environment
var submerged := false
var fade := 0.0
var tracks := {}
var pool: Array[Node3D] = []
var active_splash_count := 0
var cursor := 0


func _ready():
	_build_basin()
	_build_effects()
	visibility_changed.connect(_visibility)
	_visibility()


func is_in_water_bounds(x: float, z: float) -> bool:
	return BOUNDS.has_point(Vector2(x, z)) and get_seabed_height_at(x, z) < get_water_level_at(x, z)


func get_water_level_at(x: float, z: float) -> float:
	return (
		SEA
		+ .115 * sin(.19 * x + .09 * z + 1.3 * clock)
		+ .052 * sin(-.12 * x + .31 * z + 1.86 * clock)
	)


func get_seabed_height_at(x: float, z: float) -> float:
	var t := clampf((z + 480.) / 20., 0., EDGE.size() - 1.001)
	var i := int(t)
	var shore := lerpf(EDGE[i], EDGE[i + 1], t - i)
	var deep := SEA - 6.65 + .48 * sin(x * .055 + z * .028) + .32 * cos(z * .082 - x * .021)
	var ramp := smoothstep(-4., 42., x - shore)
	var weight := (
		smoothstep(-500., -460., z)
		* (1. - smoothstep(350., 400., z))
		* smoothstep(-35., -8., x - shore)
	)
	return lerpf(deep, lerpf(-3.93, deep, ramp), weight)


func get_submersion_depth(world_pos: Vector3) -> float:
	if not is_in_water_bounds(world_pos.x, world_pos.z):
		return 0.
	return maxf(0., get_water_level_at(world_pos.x, world_pos.z) - world_pos.y)


func is_point_underwater(world_pos: Vector3) -> bool:
	return get_submersion_depth(world_pos) > 0.


func is_camera_underwater() -> bool:
	return submerged


func raycast_water_surface(from: Vector3, to: Vector3) -> Dictionary:
	var dir := from.direction_to(to)
	var start := 0.
	var end := from.distance_to(to)
	if absf(dir.y) > .000001:
		var mid := (SEA - from.y) / dir.y
		var radius := .17 / absf(dir.y)
		start = maxf(start, mid - radius)
		end = minf(end, mid + radius)
	elif absf(from.y - SEA) > .17:
		return {"hit": false}
	while start < end:
		var next := minf(start + .5, end)
		var p := from + dir * start
		var q := from + dir * next
		var high := p.y >= get_water_level_at(p.x, p.z)
		if high != (q.y >= get_water_level_at(q.x, q.z)):
			for j in 15:
				var m := (p + q) * .5
				if high == (m.y >= get_water_level_at(m.x, m.z)):
					p = m
				else:
					q = m
			if is_in_water_bounds(p.x, p.z):
				var dx := get_water_level_at(p.x - .05, p.z) - get_water_level_at(p.x + .05, p.z)
				var dz := get_water_level_at(p.x, p.z - .05) - get_water_level_at(p.x, p.z + .05)
				return {
					"hit": true,
					"position": p,
					"normal": Vector3(dx, .1, dz).normalized(),
					"distance": from.distance_to(p)
				}
		start = next
	return {"hit": false}


func _mesh(label: String, geometry: Mesh, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = geometry
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _build_basin():
	# One continuous indexed grid. Concentrate samples at the beach.
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	plane.subdivide_width = 319
	plane.subdivide_depth = 399
	var arrays := plane.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i in points.size():
		var u := points[i].x
		var v := points[i].z
		var x := 350. + u * 480. + minf(0., u + .25) * 2185.333333 + maxf(0., u - .4) * 668.333333
		var z := -50. + v * 600. + minf(0., v + .8) * 4105. + maxf(0., v - .8) * 4895.
		var y := get_seabed_height_at(x, z)
		points[i] = Vector3(x, y, z)
		uv[i] = Vector2(-y, 0)
		normals[i] = (
			Vector3(
				get_seabed_height_at(x - 1, z) - get_seabed_height_at(x + 1, z),
				2,
				get_seabed_height_at(x, z - 1) - get_seabed_height_at(x, z + 1)
			)
			. normalized()
		)
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var bed := ArrayMesh.new()
	bed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var sand := ShaderMaterial.new()
	sand.shader = preload("res://shaders/underwater_seabed.gdshader")
	_mesh("Seabed", bed, sand).create_trimesh_collision()
	water.shader = preload("res://shaders/ocean_water.gdshader")
	var surface := _mesh("Surface", bed, water)
	surface.extra_cull_margin = 9
	var basalt := sand.duplicate() as ShaderMaterial
	basalt.set_shader_parameter("sand", Vector3(.13, .16, .14))
	var rocks := MultiMesh.new()
	rocks.transform_format = MultiMesh.TRANSFORM_3D
	var stone := SphereMesh.new()
	stone.radial_segments = 6
	stone.rings = 3
	stone.material = basalt
	rocks.mesh = stone
	rocks.instance_count = 640
	var rng := RandomNumberGenerator.new()
	rng.seed = 198
	for i in rocks.instance_count:
		var x := rng.randf_range(330, 730)
		var z := rng.randf_range(-550, 450)
		var y := get_seabed_height_at(x, z)
		if y > SEA - 2:
			x += 200
			y = get_seabed_height_at(x, z)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3(2, .68, 1.45) * rng.randf_range(.35, 1.6)
		)
		rocks.set_instance_transform(i, Transform3D(basis, Vector3(x, y, z)))
	var scatter := MultiMeshInstance3D.new()
	scatter.multimesh = rocks
	add_child(scatter)


func _build_effects():
	var layer := CanvasLayer.new()
	layer.layer = 0
	add_child(layer)
	overlay.name = "Refraction"
	layer.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.material = ShaderMaterial.new()
	overlay.material.shader = preload("res://shaders/underwater_screen.gdshader")
	overlay.hide()
	shafts.name = "LightShafts"
	var card := QuadMesh.new()
	card.size = Vector2(23, 8)
	shafts.mesh = card
	shafts.material_override = ShaderMaterial.new()
	shafts.material_override.shader = preload("res://shaders/underwater_shafts.gdshader")
	shafts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shafts)
	shafts.hide()


func _restore():
	if is_instance_valid(camera):
		camera.environment = original
	camera = null
	original = null
	submerged = false
	fade = 0.
	overlay.hide()
	shafts.hide()


func _exit_tree():
	_restore()


func _visibility():
	set_process(is_visible_in_tree())
	if not is_visible_in_tree():
		_restore()
		tracks.clear()
		for fx in pool:
			fx.hide()
		active_splash_count = 0


func _process(delta):
	clock += delta
	water.set_shader_parameter("clock", clock)
	_update_splashes(delta)
	var cam := get_viewport().get_camera_3d()
	if (camera != cam or not is_instance_valid(camera)) and overlay.visible:
		_restore()
	if not cam:
		return
	var p := cam.global_position
	var depth := get_submersion_depth(p)
	submerged = depth > 0
	if submerged and not camera:
		camera = cam
		original = cam.environment
		var base := original if original else get_world_3d().environment
		var env := base.duplicate() as Environment if base else Environment.new()
		env.fog_enabled = true
		env.fog_light_color = Color(.035, .36, .41)
		env.fog_sky_affect = .92
		cam.environment = env
		overlay.show()
	if camera:
		fade = move_toward(fade, clampf(depth * 5., 0., 1.), delta * 6.)
		if not submerged and fade <= 0:
			_restore()
			return
		cam.environment.fog_density = fade * (.065 + .008 * minf(depth, 8.))
		overlay.material.set_shader_parameter("strength", fade)
		var forward := -cam.global_basis.z
		forward.y = 0
		shafts.visible = forward.length_squared() > .01
		shafts.position = p + forward.normalized() * 7.
		shafts.position.y = SEA - 4.
		shafts.rotation.y = atan2(forward.x, forward.z)


func _make_splash() -> Node3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for uv in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ONE, Vector2.DOWN, Vector2.ZERO]:
		st.set_uv(uv)
		st.add_vertex(Vector3(uv.x - .5, .035, uv.y - .5) * 3.)
	for i in 24:
		var offset := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4) * (.07 + .024 * i)
		var width := .075 if i < 7 else .034
		st.set_uv(Vector2(.45 + .5 * absf(sin(i * 7.)), 2))
		for side in [Vector3.RIGHT, Vector3.BACK]:
			for point in [-side, side, Vector3.UP * (7 if i < 7 else 3)]:
				st.add_vertex(offset + point * width)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/water_splash.gdshader")
	var fx := _mesh("Splash", st.commit(), mat)
	fx.extra_cull_margin = 2.
	return fx


func spawn_splash(world_pos: Vector3, intensity: float = 1., kind: String = "generic") -> void:
	if not is_visible_in_tree() or not is_in_water_bounds(world_pos.x, world_pos.z):
		return
	if pool.size() < 16:
		pool.append(_make_splash())
		pool.back().hide()
	var fx := pool[cursor]
	cursor = (cursor + 1) % 16
	if not fx.visible:
		active_splash_count += 1
	fx.show()
	fx.position = Vector3(world_pos.x, get_water_level_at(world_pos.x, world_pos.z), world_pos.z)
	var tune: Vector3 = (
		{
			"gunshot": Vector3(.78, 1.8, .62),
			"entry": Vector3(1.3, .82, 1.1),
			"swim": Vector3(.63, .24, .84)
		}
		. get(kind, Vector3.ONE)
	)
	fx.scale = Vector3.ONE * tune.x * clampf(intensity, .15, 2.)
	fx.set_meta("age", 0.)
	fx.set_meta("duration", tune.z)
	fx.material_override.set_shader_parameter("age", 0.)
	fx.material_override.set_shader_parameter("height", tune.y)


func _update_splashes(delta: float):
	for fx in pool:
		if not fx.visible:
			continue
		var age: float = fx.get_meta("age") + delta / fx.get_meta("duration")
		fx.set_meta("age", age)
		fx.material_override.set_shader_parameter("age", age)
		fx.position.y = get_water_level_at(fx.position.x, fx.position.z)
		var x := fx.position.x
		var z := fx.position.z
		fx.rotation.z = get_water_level_at(x + .5, z) - get_water_level_at(x - .5, z)
		fx.rotation.x = get_water_level_at(x, z - .5) - get_water_level_at(x, z + .5)
		if age >= 1:
			fx.hide()
			active_splash_count -= 1
	var game = get_parent().get_parent()
	if not game or not game.has_method("get_clones"):
		return
	var actors := [game._player]
	if game.companion_system:
		actors.append_array(game.companion_system.get_companions())
	var next := {}
	for actor in actors:
		if not is_instance_valid(actor) or not actor.is_visible_in_tree():
			continue
		var p: Vector3 = actor.global_position
		var depth := get_submersion_depth(p)
		var id: int = actor.get_instance_id()
		var prev: Dictionary = tracks.get(id, {"wet": false, "time": -1., "pos": p})
		var wet := depth > .04
		if clock - prev.time > .32:
			if wet != prev.wet and absf(p.y - SEA) < 2.:
				spawn_splash(p, 1., "entry")
				prev.time = clock
			elif wet and depth < 1.85 and not actor.is_underwater_diving() and p.distance_to(prev.pos) > .42:
				spawn_splash(p, 1., "swim")
				prev.time = clock
		next[id] = {
			"wet": wet, "time": prev.time, "pos": p if not wet or prev.time == clock else prev.pos
		}
	tracks = next
