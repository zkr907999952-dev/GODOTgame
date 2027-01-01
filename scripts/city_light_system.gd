extends Node3D

const Pole = preload("traffic/light_pole.gd")
var streets_by_index: Array[Pole] = []
const LAMP_SHADER := preload("res://shaders/city_lamps.gdshader")
const DATA := "res://assets/maps/city_lights.json"
const GROUPS := 8
const SHAFT_COUNTS := [60, 110, 160]
var _shafts := MultiMeshInstance3D.new()
var _shaft_material := ShaderMaterial.new()
const NEAR_COUNTS := [0, 4, 8]
const POOL_RANGES := [45., 90., 140.]
const FAR_RANGES := [400., 800., 1200.]

var _quality := -1
var _reserve: Array[OmniLight3D] = []
var _wetness := -1.
var _snow := -1.
var _range_end := -1.
var _sight := -1.
var _cards := Node3D.new()
var _halos: Array[ShaderMaterial] = []
var _sign_positions := PackedVector3Array()
var _billboards: Array[int] = []
var _eye := Vector3.INF
var _sign_dirty := true

var _settings
var _sky
var _player: Node3D
var _active := false
var _glow := Node3D.new()
var _heads := ShaderMaterial.new()
var _pools := ShaderMaterial.new()
var _signs: Array[BaseMaterial3D] = []
var _all_day: Array[bool] = []
var _positions := PackedVector3Array()
var _groups := PackedInt32Array()
var _levels := PackedFloat32Array()
var _lights: Array[OmniLight3D] = []
var _assigned: Array[int] = []
var _wanted: Array[int] = []
var _elapsed := 0.
var _last_time := -1.
var _power := -1.
var _progress := 0.
var _shop_power := -1.
var _late := 0.


var _windows := ShaderMaterial.new()
var _window_levels := PackedFloat32Array()


func _window_group(seed_value: int, residential: bool) -> int:
	if seed_value % 100 >= (46 if residential else 58):
		return -1
	var group := (seed_value >> 8) % 16
	if residential and (seed_value >> 16) % 4 != 0:
		group += 16
	return group


class WindowTriangle extends PrimitiveMesh:
	func _create_mesh_array() -> Array:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(-1./3., -1./3., 0.), Vector3(-1./3., 2./3., 0.),
			Vector3(2./3., -1./3., 0.),
		])
		return arrays


func _build_windows(zones: Dictionary) -> void:
	_windows.shader = preload("res://shaders/city_windows.gdshader")
	_window_levels.resize(32)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _windows
	var triangle_mesh := WindowTriangle.new()
	triangle_mesh.material = _windows
	for zone in zones:
		var quads := []
		var triangles := []
		for row in zones[zone]:
			# Each row stores seed, normal X/Z and panes. Inclined and clipped
			# glass also carries its two transformed UV axes.
			var key := int(row[0])
			var group := _window_group(key, zone == "residential")
			if group < 0:
				continue
			var normal := Vector3(row[1], 0., row[2]).normalized()
			var tint := float((key >> 20) % 256) / 255.
			for pane in row[3]:
				var basis := Basis(Vector3.UP.cross(normal)*pane[3], Vector3.UP*pane[4], normal)
				var clipped: bool = pane.size() == 12
				if pane.size() >= 11:
					var u := Vector3(pane[5], pane[6], pane[7])
					var v := Vector3(pane[8], pane[9], pane[10])
					var outward := u.cross(v).normalized()
					if outward.dot(normal) < 0.:
						outward = -outward
						var swap := u
						u = v
						v = swap
					basis = Basis(u, v, outward)
				var entry := [Transform3D(basis, _point(pane) + basis.z*.025), Color(group/31., tint, 0.)]
				if clipped:
					triangles.append(entry)
				else:
					quads.append(entry)
		_window_batch(quad, quads)
		_window_batch(triangle_mesh, triangles)


func _window_batch(mesh: Mesh, entries: Array) -> void:
	if entries.is_empty():
		return
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = entries.size()
	for index in entries.size():
		batch.set_instance_transform(index, entries[index][0])
		batch.set_instance_custom_data(index, entries[index][1])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = batch
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.add_child(instance)


func _update_windows(minute: float, power: float) -> void:
	# Extend the evening timeline across midnight for direct seeks.
	var time := minute + 1440. if minute < 340. else minute
	var changed := false
	for i in 16:
		var start := 1140. + i*2.6
		var stop := 1455. + i*4.
		var level := power * smoothstep(start, start+6., time)
		var late := level * (1. - smoothstep(stop, stop+15., time))
		if not is_equal_approx(_window_levels[i], level) or not is_equal_approx(_window_levels[i+16], late):
			_window_levels[i] = level
			_window_levels[i+16] = late
			changed = true
	if changed:
		_windows.set_shader_parameter("levels", _window_levels)


func setup(model: Node3D, player: Node3D, settings: Node, sky: Node) -> void:
	_player = player
	_settings = settings
	_sky = sky
	process_priority = 32 # Immediately after DynamicSkySystem.
	add_child(_glow)
	add_child(_cards)
	_heads.shader = LAMP_SHADER
	_pools.shader = LAMP_SHADER
	_pools.set_shader_parameter("pool", true)
	_levels.resize(GROUPS)
	_build(model)
	_sync_gain("graphics_window_gain")
	_sync_gain("graphics_lamp_gain")
	settings.core_setting_changed.connect(_sync_gain)
	for i in NEAR_COUNTS[2]:
		var light := OmniLight3D.new()
		light.shadow_enabled = false
		light.light_cull_mask = 0xFFFFFFFF & ~(1 << 19)
		light.light_color = Color("#ffdaaa")
		light.omni_range = 12.
		light.light_energy = 0.
		light.visible = false
		_reserve.append(light)
	_sync_gain("graphics_lamp_warmth")
	settings.clock.sought.connect(_refresh)
	settings.changed.connect(_refresh)
	set_city_active(model.get_parent().visible)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for light in _reserve:
			light.free()


func _apply_quality() -> void:
	if _quality == _settings.city_light_quality:
		return
	_quality = _settings.city_light_quality
	if _shafts.multimesh:
		_shafts.multimesh.visible_instance_count = mini(SHAFT_COUNTS[_quality], _shafts.multimesh.instance_count)
	var count: int = NEAR_COUNTS[_quality]
	while _lights.size() > count:
		var light: OmniLight3D = _lights.pop_back()
		light.visible = false
		light.light_energy = 0.
		remove_child(light)
		_reserve.append(light)
		_assigned.pop_back()
	while _lights.size() < count:
		var light: OmniLight3D = _reserve.pop_back()
		add_child(light)
		_lights.append(light)
		_assigned.append(-1)
	_pools.set_shader_parameter("range_end", POOL_RANGES[_quality])
	for batch in _glow.get_children():
		var mat = batch.multimesh.mesh.material
		if mat != _windows:
			var ranges := POOL_RANGES if mat == _pools else FAR_RANGES
			batch.visibility_range_end = ranges[_quality] + 50. # Include chunk half-diagonal.


func _update_weather() -> void:
	var state = _sky.state
	var weather = state.weather
	var snow: float = weather.snow_fraction * weather.precipitation
	if _snow != snow:
		_snow = snow
		_pools.set_shader_parameter("snow", snow)
	if _wetness != weather.wetness:
		_wetness = weather.wetness
		_pools.set_shader_parameter("wetness", _wetness)
	var limit := clampf(state.visibility, 1., FAR_RANGES[_quality])
	# Even light rain can attenuate lamps inside the tier cutoff.
	var sight := clampf(state.visibility, 1., FAR_RANGES[_quality] * 2.5)
	if _sight != sight:
		_sight = sight
		_heads.set_shader_parameter("sight", sight)
		_windows.set_shader_parameter("sight", sight)
		_sign_dirty = true
	if _range_end != limit:
		_range_end = limit
		_heads.set_shader_parameter("range_end", limit)
		_windows.set_shader_parameter("range_end", limit)
		_sign_dirty = true


func _point(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])


func _build(model: Node3D) -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	if not data is Dictionary or data.get("version") != 1:
		push_error("Invalid city lighting data")
		return
	var lens := SphereMesh.new()
	lens.radius = .24
	lens.height = .16
	lens.radial_segments = 8
	lens.rings = 3
	lens.material = _heads
	var patch := PlaneMesh.new()
	patch.size = Vector2(10., 15.)
	patch.material = _pools
	var post := CylinderMesh.new()
	post.height = 5.4
	post.top_radius = .055
	post.bottom_radius = .105
	post.radial_segments = 8
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("#535961")
	post.material = metal
	var heights := PackedFloat32Array()
	var signs := []
	for chunk in data.chunks.values():
		for entry in chunk:
			if entry.type == "sign":
				signs.append(entry)
	var models := {}
	for node in model.find_children("LightPole*", "Node3D", true, false):
		if not node is MeshInstance3D:
			models[(node.global_position * 10.).round()] = node
	for chunk in data.chunks.values():
		var streets := []
		var poles := []
		for entry in chunk:
			if entry.type == "sign":
				continue
			var pole := Pole.new(_point(entry.pos), _point(entry.head))
			if not entry.get("procedural", false):
				pole.model = models.get((pole.base * 10.).round())
				# JSON millimetre rounding can cross a spatial bucket boundary.
				if not pole.model:
					for candidate in models.values():
						if pole.base.distance_to(candidate.global_position) < .01:
							pole.model = candidate
							break
			pole.changed = _street_changed.bind(streets_by_index.size())
			entry.pole = pole
			streets_by_index.append(pole)
			streets.append(entry)
			_positions.append(_point(entry.head))
			heights.append(_point(entry.head).y - _point(entry.ground).y)
			_groups.append(int(entry.group))
			if entry.get("procedural", false):
				poles.append(entry)
		_batch(streets, lens, "head", _glow)
		_batch(streets, patch, "ground", _glow, signs)
		_batch(poles, post, "pos", self)
	_build_shafts(heights)
	_build_windows(data.windows)
	_override_signs(model, signs)


func _build_shafts(heights: PackedFloat32Array) -> void:
	# Spread even the low tier across chunks without disturbing gameplay RNG.
	var rng := RandomNumberGenerator.new()
	rng.seed = 639
	var candidates := range(_positions.size())
	var chosen: Array[int] = []
	while not candidates.is_empty() and chosen.size() < SHAFT_COUNTS.back():
		var slot := rng.randi_range(0, candidates.size() - 1)
		var index: int = candidates[slot]
		candidates[slot] = candidates.back()
		candidates.pop_back()
		if heights[index] < 1.:
			continue
		var spaced := true
		for other in chosen:
			if _positions[index].distance_squared_to(_positions[other]) < 18. * 18.:
				spaced = false
				break
		if spaced:
			chosen.append(index)

	var cone := CylinderMesh.new()
	cone.cap_top = false
	cone.cap_bottom = false
	cone.top_radius = .16
	cone.bottom_radius = 3.2
	cone.height = 1.
	cone.radial_segments = 12
	cone.rings = 0
	_shaft_material.shader = preload("res://shaders/city_volumetric.gdshader")
	cone.material = _shaft_material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = cone
	batch.instance_count = chosen.size()
	for i in chosen.size():
		var index := chosen[i]
		var height := heights[index]
		var center := _positions[index] - Vector3.UP * height * .5
		streets_by_index[index].put(batch, i, Transform3D(Basis.from_scale(Vector3(1., height, 1.)), center))
		var cool := .75 if index % 5 == 0 else .0
		batch.set_instance_custom_data(i, Color(float(_groups[index]) / (GROUPS - 1), cool, 0., 1.))
	_shafts.name = "VolumetricShafts"
	_shafts.multimesh = batch
	_shafts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shafts)


func _batch(entries: Array, mesh: Mesh, key: String, parent: Node3D, signs := []) -> void:
	if entries.is_empty():
		return
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = key != "pos"
	batch.mesh = mesh
	batch.instance_count = entries.size()
	for i in entries.size():
		var entry: Dictionary = entries[i]
		var pos := _point(entry[key])
		var basis := Basis.IDENTITY
		if key == "ground":
			pos.y += .045
			if entry.get("procedural", false):
				basis = Basis(Vector3.UP, PI*.5 if entry.axis == 0 else 0.)
			else:
				var arm := _point(entry.head) - _point(entry.pos)
				basis = Basis(Vector3.UP, -atan2(arm.z, arm.x))
		elif key == "pos":
			pos.y += 2.7
		entry.pole.put(batch, i, Transform3D(basis, pos))
		if batch.use_custom_data:
			var custom := Color(float(entry.group)/(GROUPS-1), 0., 0., 0.)
			# Bake nearest sign influence once. Alpha marks shops closing at midnight.
			for sign in signs:
				var weight := 1. - smoothstep(6., 36., pos.distance_to(_point(sign.pos)))
				if weight > custom.g:
					custom.g = weight
					custom.b = float(sign.material == "MAT_BoulevardSigns")
					custom.a = float(not _stays_open(sign))
			batch.set_instance_custom_data(i, custom)
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = batch
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if key == "pos":
		instance.visibility_range_end = 450.
	parent.add_child(instance)


func _is_panel(entry: Dictionary) -> bool:
	# The only standalone two-triangle ads on the commercial atlas.
	return entry.name in ["GasStation_1_MAT_Commercial_Signs_0", "Shopping_Mall_Big_MAT_Commercial_Signs_0"]


func _stays_open(entry: Dictionary) -> bool:
	return _is_panel(entry) or int(entry.seed) % 4 == 0


func _make_halo(entry: Dictionary) -> ShaderMaterial:
	var size := _point(entry.bounds[1]) - _point(entry.bounds[0])
	if minf(size.x, size.z) > .35:
		return null # Multi-wall storefronts cannot use a single rectangular card.
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/city_neon.gdshader")
	var blue: bool = entry.material == "MAT_BoulevardSigns"
	mat.set_shader_parameter("offset", minf(size.x, size.z)*.5 + .015)
	mat.set_shader_parameter("tint", Vector3(.24,.65,1.) if blue else Vector3(1.,.24,.45))
	var quad := QuadMesh.new()
	quad.size = Vector2(maxf(size.x, size.z), size.y) * 1.25
	quad.material = mat
	var card := MeshInstance3D.new()
	card.mesh = quad
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.position = _point(entry.pos)
	if size.x < size.z:
		card.rotation.y = PI*.5
	_cards.add_child(card)
	return mat


func _override_signs(model: Node3D, entries: Array) -> void:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if not mi.mesh:
			continue
		for surface in mi.mesh.get_surface_count():
			var source := mi.get_active_material(surface) as BaseMaterial3D
			if not source or source.resource_name not in ["MAT_Commercial_Signs", "MAT_BoulevardSigns"]:
				continue
			# Imported node names may be sanitized. Match by atlas and world centre.
			var center := mi.to_global(mi.get_aabb().get_center())
			var best := -1
			var distance := INF
			for i in entries.size():
				if entries[i].material != source.resource_name:
					continue
				var d := center.distance_squared_to(_point(entries[i].pos))
				if d < distance:
					best = i
					distance = d
			if best < 0:
				continue
			var entry: Dictionary = entries.pop_at(best)
			var mat := source.duplicate() as BaseMaterial3D
			mat.emission_enabled = true
			mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			mat.emission_texture = source.albedo_texture
			mat.emission = Color.WHITE if source.resource_name == "MAT_BoulevardSigns" else Color("#ffe2bb")
			mat.emission_energy_multiplier = 0.
			mi.set_surface_override_material(surface, mat)
			if _is_panel(entry):
				_billboards.append(_signs.size())
			_signs.append(mat)
			_sign_positions.append(_point(entry.pos))
			_halos.append(_make_halo(entry))
			_all_day.append(_stays_open(entry))


func set_city_active(active: bool) -> void:
	_active = active
	if _settings:
		_refresh()


func _refresh() -> void:
	_pools.set_shader_parameter("neon_enabled", _settings.neon_glow_enabled)
	visible = _active and _settings.city_lights_enabled
	set_process(visible)
	_apply_quality()
	for light in _lights:
		light.omni_range = 14. if _settings.night_atmosphere_enabled else 12.
	_update_weather()
	# On seek the sky has only marked itself dirty. Sample without advancing weather.
	var sample := preload("res://scripts/environment_state.gd").new()
	sample.evaluate(_settings.clock.day, _settings.clock.seconds)
	_update_levels(sample)
	_update_signs()
	_select_nearest()
	_fade(1.)
	_elapsed = 0.


func _sync_gain(key: String) -> void:
	if key.begins_with("graphics_window_gain"):
		_windows.set_shader_parameter("window_gain", _settings.night_value("window_gain"))
	elif key.begins_with("graphics_lamp_warmth"):
		var warmth: float = _settings.night_value("lamp_warmth")
		for mat in [_heads, _pools]:
			mat.set_shader_parameter("warmth", warmth)
		for light in _lights + _reserve:
			light.light_color = Color("#ffdaaa").lerp(Color("#ffb670"), warmth)
	elif key.begins_with("graphics_lamp_gain"):
		_pools.set_shader_parameter("pool_gain", _settings.night_value("lamp_gain"))


func traffic_light_level() -> float:
	var state = _sky.state
	var minute: float = _settings.clock.seconds / 60.
	var night := 1. - smoothstep(300., 340., minute) + smoothstep(1110., 1140., minute)
	return maxf(night, maxf(smoothstep(.25, .75, state.weather.precipitation),
			1. - smoothstep(60., 160., state.visibility)))


func _update_levels(state) -> void:
	_last_time = _settings.clock.seconds
	var minute := _last_time / 60.
	var morning: bool = state.sun_dir.x > 0.
	var dawn := 1. - smoothstep(300., 340., minute)
	var darkness := 1. - smoothstep(-.32, -.04, state.sun_dir.y)
	var brightness: float = _settings.night_brightness if visible else 0.
	var power: float = brightness * (.8 + .2 * darkness - .1 * state.twilight)
	if morning:
		power *= dawn
	var progress := 1. if morning else clampf((minute-1125.)/30., 0., 1.)
	if minute >= 340. and minute <= 1110.:
		power = 0.
		progress = 0.
	var shops := power * (1. if morning else smoothstep(1110., 1140., minute))
	_cards.visible = _settings.neon_glow_enabled and shops > 0.
	# Close ordinary shops gradually across midnight.
	var late := smoothstep(1410., 1470., minute + 1440. if morning else minute)
	if shops != _shop_power or late != _late:
		_shop_power = shops
		if _late != late:
			_late = late
			_pools.set_shader_parameter("closing", late)
		_sign_dirty = true
	if power != 0. or _power != 0.:
		_update_windows(minute, power)
	_shafts.visible = _settings.volumetric_light_enabled and power * progress > 0.
	if power == _power and progress == _progress:
		return
	for mat in [_heads, _pools, _shaft_material]:
		if power != _power:
			mat.set_shader_parameter("power", power)
		if progress != _progress:
			mat.set_shader_parameter("progress", progress)
	_power = power
	_progress = progress
	_glow.visible = power * progress > 0.
	for i in GROUPS:
		var delay := .3*i/(GROUPS-1)
		_levels[i] = power * smoothstep(delay, delay+.7, progress)


func _update_signs() -> void:
	if not _sign_dirty and _shop_power == 0.:
		return
	# Signs use imported StandardMaterial3D textures, so fade their emission on CPU.
	var camera := get_viewport().get_camera_3d()
	var eye := to_local(camera.global_position if camera else _player.global_position)
	if not _sign_dirty and eye == _eye:
		return
	_eye = eye
	_sign_dirty = false
	for i in _signs.size():
		var energy := _shop_power * (1. if _all_day[i] else 1.-_late)
		var distance := eye.distance_to(_sign_positions[i])
		energy *= 1. - smoothstep(.78 * _range_end, _range_end, distance)
		energy *= 1. - smoothstep(.4 * _sight, _sight, distance)
		if i in _billboards:
			energy *= 2.
		elif _signs[i].resource_name == "MAT_BoulevardSigns":
			energy *= 1.6
		if not is_equal_approx(_signs[i].emission_energy_multiplier, energy):
			_signs[i].emission_energy_multiplier = energy
			if _halos[i]:
				_halos[i].set_shader_parameter("energy", energy)


func _street_changed(broken: bool, index: int) -> void:
	if broken:
		_wanted.erase(index)
		var slot := _assigned.find(index)
		if slot >= 0:
			_lights[slot].light_energy = 0.
			_lights[slot].hide()
			_assigned[slot] = -1
	else:
		_select_nearest()


func _select_nearest() -> void:
	_wanted.clear()
	if _lights.is_empty() or not _glow.visible or not visible:
		return
	var eye := to_local(_player.global_position)
	var scores: Array[float] = []
	for i in _positions.size():
		if streets_by_index[i].broken or _levels[_groups[i]] <= 0.:
			continue
		var score := eye.distance_squared_to(_positions[i])
		if i in _assigned:
			score *= .81
		if score > 45.*45.:
			continue
		var rank := scores.bsearch(score)
		if rank >= _lights.size():
			continue
		scores.insert(rank, score)
		_wanted.insert(rank, i)
		if scores.size() > _lights.size():
			scores.pop_back()
			_wanted.pop_back()


func _fade(delta: float) -> void:
	var energy := 1.75 if _settings.night_atmosphere_enabled else 1.5
	for i in _lights.size():
		var light := _lights[i]
		var index := _assigned[i]
		if index not in _wanted:
			light.light_energy = move_toward(light.light_energy, 0., delta*16.)
			if light.light_energy > 0.:
				continue
			index = -1
			for candidate in _wanted:
				if candidate not in _assigned:
					index = candidate
					light.position = _positions[index] - Vector3.UP*.35
					break
			_assigned[i] = index
		light.visible = index >= 0
		if index >= 0:
			light.light_energy = move_toward(light.light_energy, energy*_levels[_groups[index]]*_settings.night_value("lamp_gain"), delta*12.)


func _process(delta: float) -> void:
	_update_weather()
	if _last_time != _settings.clock.seconds:
		_update_levels(_sky.state)
	_update_signs()
	if _lights.is_empty() or (not _glow.visible and _assigned.max() < 0):
		return
	_elapsed += delta
	if _elapsed >= .25:
		_elapsed = fmod(_elapsed, .25)
		_select_nearest()
	_fade(delta)
