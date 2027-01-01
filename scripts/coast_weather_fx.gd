extends Node3D

var rain: MultiMeshInstance3D
var snow: MultiMeshInstance3D
var thunder := AudioStreamPlayer.new()
var ground := {}
var surfaces := []
var damp := false
var rings: Array[MeshInstance3D] = []
var rng := RandomNumberGenerator.new()
var delay := -1.
var strike := 5.
var flash := 0.
var bearing := Vector3.UP
var elapsed := 0.
var displacement := Vector2.ZERO
var roof_age := 0.
var covered := false
var splash_age := 0.
var last_eye := Vector3.INF
var settings
var enhanced := false
var snow_cover := 0.
var surface_rain := Vector3.ZERO
var _rain_initialized := false


# x = retained water, y/z = current rain impact on puddles/open water.
# The driver samples the same state as the ground shader, including quality gates.
func sync_surface(w, wet: float, snow_depth: float, low: bool) -> void:
	snow_cover = snow_depth
	var amount := 0.
	if not settings or settings.core_value("weather_puddles"):
		var scale: float = settings.core_value("weather_puddle_amount") if settings else 1.
		amount = minf(1.3, wet * scale) * (1. - snow_cover)
	var impact: float = w.precipitation * (1. - w.snow_fraction) if precipitation_enabled else 0.
	if settings:
		impact *= settings.core_value("weather_ripple_strength")
	if low:
		impact *= .5
	var water: bool = not settings or settings.core_value("weather_water_rings")
	var rain_state := Vector3(amount, impact if rings_enabled and amount > 0. else 0., impact if water else 0.)
	if _rain_initialized and rain_state == surface_rain:
		return
	_rain_initialized = true
	surface_rain = rain_state
	RenderingServer.global_shader_parameter_set("coast_rain", surface_rain)


# Match puddle_mask in coast_ground.gdshader, in world metres.
func puddle_at(point: Vector3) -> float:
	var amount := surface_rain.x
	if amount <= .15:
		return 0.
	var x := point.x
	var z := point.z
	var h := sin(x * 1.7 + z * .63) + sin(z * 2.2 - x * .48) + .45 * sin(x * 4.7 + z * 3.8)
	return smoothstep(2.45, 2.75, h + amount * 1.8) * smoothstep(.15, .55, amount)


func is_ground(body: Object) -> bool:
	if body is StaticBody3D:
		var surface := body.get_parent() as MeshInstance3D
		return surface != null and surface.has_meta("coast_ground")
	return false


static func owns(mesh: MeshInstance3D, src: StandardMaterial3D) -> bool:
	var site := String(mesh.name).get_slice("_MAT_", 0)
	if mesh.name == &"SeamRepairs":
		return src.albedo_texture == preload("res://assets/maps/city_5.png")
	return not "Fence" in site and (site.contains("_Ground") or site == "AirPort_Track"
		or (site.begins_with("Grass_Trees_") and src.resource_name == "MAT_Miami_Ground"))


func _on_material_setting(key: String) -> void:
	if key.begins_with("graphics_paving") or key.begins_with("graphics_night_asphalt") or key == "graphics_wet_ground":
		_refresh_ground()


func _refresh_ground():
	var active: bool = damp or (settings != null and (settings.terrain_detail_enabled
		or settings.surface_pbr_enabled or settings.city_ao_enabled or settings.night_value("paving") > 0.
		or (settings.core_value("graphics_wet_ground") and settings.night_value("night_asphalt") > 0.)))
	if active == enhanced:
		return
	enhanced = active
	for surface in surfaces:
		surface[0].set_surface_override_material(surface[1], surface[3] if active else surface[2])


# Pin open edges of each indexed surface, including split UV and normal
# vertices. Even a T-junction stays put when the two sides are tessellated
# differently. This is done once on a render copy of the imported mesh.
static func _relief_mask(arrays: Array) -> PackedFloat32Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var mask := PackedFloat32Array()
	mask.resize(vertices.size())
	if indices.is_empty():
		return mask
	var edge_counts := {}
	for i in range(0, indices.size(), 3):
		for side in 3:
			var a := indices[i + side]
			var b := indices[i + (side + 1) % 3]
			var edge := Vector2i(mini(a, b), maxi(a, b))
			edge_counts[edge] = edge_counts.get(edge, 0) + 1
	var pinned := {}
	for edge: Vector2i in edge_counts:
		if edge_counts[edge] != 2:
			pinned[vertices[edge.x]] = true
			pinned[vertices[edge.y]] = true
	for i in vertices.size():
		mask[i] = 0. if pinned.has(vertices[i]) else 1.
	return mask


static func _add_relief_mask(node: MeshInstance3D) -> void:
	var source := node.mesh as ArrayMesh
	if not source:
		return
	var render_mesh: ArrayMesh
	for i in source.get_surface_count():
		var material := node.get_active_material(i) as StandardMaterial3D
		if material and material.albedo_texture and owns(node, material):
			render_mesh = ArrayMesh.new()
			break
	if not render_mesh:
		return
	var overrides: Array[Material] = []
	for i in source.get_surface_count():
		overrides.append(node.get_surface_override_material(i))
		var arrays := source.surface_get_arrays(i)
		var flags := source.surface_get_format(i)
		var material := node.get_active_material(i) as StandardMaterial3D
		if material and material.albedo_texture and owns(node, material):
			arrays[Mesh.ARRAY_CUSTOM0] = _relief_mask(arrays)
			flags |= Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		render_mesh.add_surface_from_arrays(source.surface_get_primitive_type(i), arrays, [], {}, flags)
		render_mesh.surface_set_material(i, source.surface_get_material(i))
		render_mesh.surface_set_name(i, source.surface_get_name(i))
	node.mesh = render_mesh
	for i in overrides.size():
		node.set_surface_override_material(i, overrides[i])


func setup(model: Node, options = null, repairs: MeshInstance3D = null):
	rain = _batch(1200,false)
	snow = _batch(600,true)
	add_child(thunder)
	thunder.volume_db = -8.
	if not model:
		return
	var meshes := model.find_children("*","MeshInstance3D",true,false)
	if repairs:
		meshes.append(repairs)
	for mesh in meshes:
		if not mesh.mesh:
			continue
		if mesh != repairs:
			_add_relief_mask(mesh)
		for i in mesh.mesh.get_surface_count():
			var src := mesh.get_active_material(i) as StandardMaterial3D
			if not src or not src.albedo_texture or not owns(mesh, src):
				continue
			if not ground.has(src):
				var mat := ShaderMaterial.new()
				mat.shader = preload("res://shaders/coast_ground.gdshader")
				mat.set_shader_parameter("city_atlas", src.albedo_texture == preload("res://assets/maps/city_5.png"))
				mat.set_shader_parameter("atlas",src.albedo_texture)
				mat.set_shader_parameter("tint",src.albedo_color)
				for kind in ["grass", "sand", "asphalt", "concrete", "wet", "frost"]:
					for channel in ["normal", "roughness"]:
						var key: String = kind + "_" + channel
						mat.set_shader_parameter(key, load("res://assets/maps/pbr/%s.png" % key))
				ground[src] = mat
			mesh.set_meta("coast_ground", true)
			surfaces.append([mesh,i,mesh.get_surface_override_material(i),ground[src]])
	settings = options
	if settings:
		settings.core_setting_changed.connect(_on_material_setting)
		settings.changed.connect(_refresh_ground)
	_refresh_ground()
	var plane := PlaneMesh.new()
	plane.size = Vector2(.35,.35)
	for i in 8:
		var ring := MeshInstance3D.new()
		ring.mesh = plane
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/coast_splash.gdshader")
		ring.material_override = mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.hide()
		add_child(ring)
		rings.append(ring)


func _batch(count: int, flakes: bool) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = count
	for i in count:
		batch.set_instance_transform(i,Transform3D.IDENTITY)
		batch.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
	node.multimesh = batch
	node.custom_aabb = AABB(Vector3(-11,-8,-11),Vector3(22,16,22))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/coast_precipitation.gdshader")
	mat.set_shader_parameter("snow",flakes)
	node.material_override = mat
	node.hide()
	add_child(node)
	return node


func clear():
	hide()
	rain.hide()
	snow.hide()
	for ring in rings:
		ring.hide()
	delay = -1.
	flash = 0.
	roof_age = 0.
	thunder.stop()


func _rumble() -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.mix_rate = 11025
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	var data := PackedByteArray()
	data.resize(6*wav.mix_rate)
	var low := 0.
	for i in 3*wav.mix_rate:
		var t := float(i)/wav.mix_rate
		low = lerpf(low,rng.randf_range(-1,1),.055)
		var envelope := smoothstep(0.,.04,t)*exp(-1.45*t)*(.66+.31*sin(t*13.))
		data.encode_s16(2*i,int(clampf(low*3.*envelope,-1,1)*32767.))
	wav.data = data
	return wav


var precipitation_enabled := true
var thunder_enabled := true
var rain_enabled := true
var snow_enabled := true
var rings_enabled := true


func apply_core_settings(s: Node) -> void:
	precipitation_enabled = s.core_value("weather_precip_fx")
	thunder_enabled = s.core_value("weather_thunder")
	thunder.volume_db = s.core_value("weather_thunder_db")
	rain_enabled = s.core_value("weather_rain")
	snow_enabled = s.core_value("weather_snow")
	rings_enabled = s.core_value("weather_rings")
	if not rain_enabled:
		rain.hide()
	if not snow_enabled:
		snow.hide()
	if not rings_enabled or not precipitation_enabled:
		for ring in rings:
			ring.hide()
	if not precipitation_enabled:
		hide()
		rain.hide()
		snow.hide()
	if not thunder_enabled:
		delay = -1.
		thunder.stop()


func storm(dt: float, interval: Vector2, enabled: bool):
	flash = maxf(0.,flash-dt*4.5) if enabled else 0.
	if delay >= 0.:
		delay -= dt
		if delay < 0.:
			thunder.pitch_scale = rng.randf_range(.78,1.08)
			thunder.play()
	if interval.x <= 0.:
		strike = 5.
		return
	if thunder_enabled and not thunder.stream:
		thunder.stream = _rumble()
	strike -= dt
	if strike <= 0.:
		strike = rng.randf_range(interval.x,maxf(interval.x,interval.y))
		var travel_time := rng.randf_range(380,1500)/343.
		delay = travel_time if thunder_enabled else -1.
		bearing = Vector3(1,.55,0).normalized().rotated(Vector3.UP,rng.randf()*TAU)
		flash = .62 if enabled else 0.


func update(cam: Camera3D, dt: float, state, low: bool):
	var w = state.weather
	var wet_allowed: bool = not settings or settings.core_value("graphics_wet_ground")
	var snow_allowed: bool = not settings or settings.core_value("graphics_snow_ground")
	var affected: bool = (wet_allowed and w.wetness > 0.) or (snow_allowed and w.precipitation * w.snow_fraction > 0.)
	if affected != damp:
		damp = affected
		_refresh_ground()
	var eye := cam.global_position
	var wind: Vector2 = w.wind*w.gust
	var power: float = w.precipitation*(.5 if low else 1.)
	var light: float = .15+.85*state.daylight+flash
	if not precipitation_enabled or power <= 0. or eye.y >= w.base+w.thickness:
		if visible:
			hide()
			for ring in rings:
				ring.hide()
		roof_age = 0.
		return
	show()
	if eye.distance_to(last_eye)>8.:
		roof_age = 0.
		for ring in rings:
			ring.hide()
	last_eye = eye
	roof_age -= dt
	if roof_age <= 0.:
		var ray := PhysicsRayQueryParameters3D.create(eye,eye+Vector3.UP*100.)
		covered = not get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
		roof_age = .25
	# Speeds in the vertex shader are multiples of 14/140 m/s.
	elapsed = fmod(elapsed+dt,140.)
	displacement = (displacement+wind*dt*.55).posmod(20.)
	for node in [rain,snow]:
		var share: float = w.snow_fraction if node == snow else 1.-w.snow_fraction
		var batch: MultiMesh = node.multimesh
		batch.visible_instance_count = int(batch.instance_count*power*share)
		node.visible = (snow_enabled if node == snow else rain_enabled) and not covered and batch.visible_instance_count>0
		node.global_position = eye
		if node.visible:
			var mat: ShaderMaterial = node.material_override
			mat.set_shader_parameter("wind",wind*.55)
			mat.set_shader_parameter("displacement",displacement)
			mat.set_shader_parameter("elapsed",elapsed)
			mat.set_shader_parameter("light_level",light)
			mat.set_shader_parameter("ceiling",w.base+w.thickness)
	if not rings_enabled:
		return
	var raining := not covered and int(rain.multimesh.instance_count * power * (1. - w.snow_fraction)) > 0
	splash_age -= dt
	for ring in rings:
		var mat: ShaderMaterial = ring.material_override
		if ring.visible:
			var age := float(mat.get_shader_parameter("age"))+dt*3.
			mat.set_shader_parameter("age",age)
			ring.visible = age<1. and raining
		elif raining and splash_age<=0. and not low:
			splash_age = .06/maxf(.15,power)
			var point := eye+Vector3(rng.randf_range(-3,3),0,rng.randf_range(-3,3))
			var ray := PhysicsRayQueryParameters3D.create(point,point+Vector3.DOWN*8.)
			var hit := get_world_3d().direct_space_state.intersect_ray(ray)
			if hit and hit.normal.y>.97 and hit.collider is StaticBody3D:
				# Puddles already have surface-aligned procedural ripples.
				if damp and is_ground(hit.collider) and puddle_at(hit.position) < .1:
					ring.global_position = hit.position+Vector3.UP*.018
					mat.set_shader_parameter("age",0.)
					mat.set_shader_parameter("brightness",light)
					ring.show()
