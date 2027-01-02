extends RefCounted

# One set of world-space buffers for the driver, shared across vehicle changes.
const SprayPool := preload("ship_effects.gd").Pool
const TRACKS := 96
const DROPS := 32
const STEP := .45
const Weather := preload("res://scripts/coast_weather_fx.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
var weather: Weather
var ocean: Ocean
var tracks: MultiMesh
var splash: SprayPool
var powder: SprayPool
var cursor := 0
var remaining := PackedFloat32Array()
var colors := PackedColorArray()
var last := PackedVector3Array()
var driver_id := 0
var spray_delay := 0.
var tail := 0.
var rng := RandomNumberGenerator.new()


func _build_tracks(parent: Node) -> void:
	# Tread blocks and two longitudinal grooves. Bake the tangent normal once.
	var tread := Image.create(32, 64, false, Image.FORMAT_RGBA8)
	var height := Image.create(32, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 32:
			var d := absf(x - 15.5)
			var block := absf(d - 6.) > 1. and (y + int(d * .55)) % 12 > 2
			var ink := (1. if block else .34) * (1. - smoothstep(12., 16., d))
			tread.set_pixel(x, y, Color(1., 1., 1., ink))
			height.set_pixel(x, y, Color.WHITE * (1. - ink))
	height.bump_map_to_normal_map(1.4)
	height.generate_mipmaps()
	tread.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = ImageTexture.create_from_image(tread)
	mat.normal_enabled = true
	mat.normal_texture = ImageTexture.create_from_image(height)
	mat.roughness = .78
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.orientation = PlaneMesh.FACE_Y
	quad.material = mat
	tracks = MultiMesh.new()
	tracks.transform_format = MultiMesh.TRANSFORM_3D
	tracks.use_colors = true
	tracks.mesh = quad
	tracks.instance_count = TRACKS
	tracks.visible_instance_count = 0
	remaining.resize(TRACKS)
	colors.resize(TRACKS)
	var node := MultiMeshInstance3D.new()
	node.name = "TyreTracks"
	node.top_level = true
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.multimesh = tracks
	parent.add_child(node)


func _stamp(parent: Node, a: Vector3, b: Vector3, normal: Vector3, snow: bool, width: float) -> void:
	var along := (b - a).slide(normal)
	var span := along.length()
	if span < .05 or span > 3.:
		return
	if not tracks:
		_build_tracks(parent)
	var z := along / span
	var basis := Basis(normal.cross(z) * width, normal, z * (span + .025))
	tracks.set_instance_transform(cursor, Transform3D(basis, (a + b) * .5 + normal * .016))
	colors[cursor] = Color(.29,.36,.44,.83) if snow else Color(.065,.064,.063,.36)
	remaining[cursor] = 1.
	tracks.visible_instance_count = maxi(tracks.visible_instance_count, cursor + 1)
	cursor = (cursor + 1) % TRACKS


func _fade(dt: float, life: float, enabled: bool) -> void:
	var count := 0
	for i in tracks.visible_instance_count:
		if remaining[i] <= 0.:
			continue
		remaining[i] = maxf(0., remaining[i] - dt / life) if enabled else 0.
		tracks.set_instance_color(i, Color(colors[i], colors[i].a * remaining[i]))
		if remaining[i] > 0.:
			count = i + 1
	tracks.visible_instance_count = count
	if count == 0:
		cursor = 0


func _spray(parent: Node, point: Vector3, side: Vector3, velocity: Vector3, snow: bool, gain: float) -> void:
	if snow and not powder:
		powder = SprayPool.new(parent, DROPS, true)
		powder.tint = Color(.95,.97,1.,.76)
	if not snow and not splash:
		splash = SprayPool.new(parent, DROPS, true)
		splash.tint = Color(.59,.84,1.,.81)
	var pool := powder if snow else splash
	var force := clampf(velocity.length() * .16, .65, 3.4) * gain
	for j in 2:
		var size := rng.randf_range(.13,.26) if snow else rng.randf_range(.06,.13)
		var v := side * rng.randf_range(.45,1.1) + Vector3.UP * rng.randf_range(.62,1.2)
		v = v * force + velocity * .12
		pool.put(point, Basis.IDENTITY.scaled(Vector3.ONE * size), v, .47 if snow else .32)
	tail = .5


func tick(system: Node, dt: float) -> void:
	var city: bool = system.current_map == "city"
	var car := system.occupied as CarController if city else null
	if not car and last.is_empty() and tail <= 0. and (not tracks or tracks.visible_instance_count == 0):
		return
	var opts: Dictionary = system.core_options
	var mark: bool = city and opts.get("vehicle_tyre_tracks", true)
	var gain: float = opts.get("vehicle_spray_strength", 1.)
	var water_on: bool = city and gain > 0. and opts.get("vehicle_wheel_splash", true)
	var snow_on: bool = city and gain > 0. and opts.get("vehicle_wheel_snow", true)
	spray_delay -= dt
	if car and car.linear_velocity.length_squared() > .16 and (mark or water_on or snow_on):
		_sample(system, car, mark, water_on, snow_on, gain)
	else:
		last.clear()
	if tracks and tracks.visible_instance_count > 0:
		_fade(dt, opts.get("vehicle_track_life", 6.), mark)
	if tail > 0.:
		if splash:
			splash.advance(dt, null, water_on, DROPS)
		if powder:
			powder.advance(dt, null, snow_on, DROPS)
		tail -= dt


func _sample(parent: Node, car: CarController, mark: bool, water_on: bool, snow_on: bool, gain: float) -> void:
	var opts: Dictionary = parent.core_options
	var velocity := car.linear_velocity
	var emit := spray_delay <= 0. and velocity.length_squared() > 2.25 and (water_on or snow_on)
	if emit:
		spray_delay = .075
	if driver_id != car.get_instance_id() or last.size() != car._wheels.size():
		driver_id = car.get_instance_id()
		last.resize(car._wheels.size())
		last.fill(Vector3.INF)
	var width := clampf(car.visuals.wheel_r * .72, .08, .42)
	for i in car._wheels.size():
		var ray := car._wheels[i]
		if not ray.is_colliding() or not ray.get_collider() is StaticBody3D or ray.get_collision_normal().y < .75:
			last[i] = Vector3.INF
			continue
		var p := ray.get_collision_point()
		var step := last[i].distance_squared_to(p) >= STEP * STEP
		var ground: bool = weather and weather.is_ground(ray.get_collider())
		var snow: bool = ground and weather.snow_cover > .15
		var stamp: bool = mark and (opts.get("vehicle_snow_tracks", true) if snow else car.wheel_marks_road(i, opts))
		if not stamp:
			last[i] = Vector3.INF
		if not emit and (not stamp or not step):
			continue
		var normal := ray.get_collision_normal()
		var depth := 0.
		# Only near the tide or inside a pool do we need the displaced surface.
		if ocean and (p.y < ocean.live_sea_level + 1.5 or ocean.city_pools.at(p.x, p.z)):
			depth = ocean.get_submersion_depth(p)
		if not stamp or depth > .01:
			last[i] = Vector3.INF
		elif not last[i].is_finite():
			last[i] = p
		elif step:
			_stamp(parent, last[i], p, normal, snow, width)
			last[i] = p
		if not emit or depth > .65:
			continue
		var side := car.global_basis.x * signf(ray.position.x)
		if depth > .01:
			if water_on:
				_spray(parent, p + Vector3.UP * depth, side, velocity, false, gain)
		elif snow:
			if snow_on:
				_spray(parent, p, side, velocity, true, gain)
		elif water_on and ground and normal.y > .93 and weather.puddle_at(p) > .25:
			_spray(parent, p, side, velocity, false, gain)
