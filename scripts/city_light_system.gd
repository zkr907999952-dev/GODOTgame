extends Node3D

const LAMP_SHADER := preload("res://shaders/city_lamps.gdshader")
const DATA := "res://assets/maps/city_lights.json"
const GROUPS := 8
const NEAR_COUNT := 4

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


func _build_windows(zones: Dictionary) -> void:
	_windows.shader = preload("res://shaders/city_windows.gdshader")
	_window_levels.resize(32)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _windows
	for zone in zones:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		batch.mesh = quad
		var count := 0
		for row in zones[zone]:
			if _window_group(int(row[0]), zone == "residential") >= 0:
				count += row[3].size()
		batch.instance_count = count
		var index := 0
		for row in zones[zone]:
			# Each window stores seed, normal X/Z and glass panes [x,y,z,w,h].
			var key := int(row[0])
			var group := _window_group(key, zone == "residential")
			if group < 0:
				continue
			var normal := Vector3(row[1], 0., row[2]).normalized()
			var tint := float((key >> 20) % 256) / 255.
			for pane in row[3]:
				var basis := Basis(Vector3.UP.cross(normal)*pane[3], Vector3.UP*pane[4], normal)
				var pos := _point(pane) + normal*.025
				batch.set_instance_transform(index, Transform3D(basis, pos))
				batch.set_instance_custom_data(index, Color(group/31., tint, 0.))
				index += 1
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
		if _window_levels[i] != level or _window_levels[i+16] != late:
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
	_heads.shader = LAMP_SHADER
	_pools.shader = LAMP_SHADER
	_pools.set_shader_parameter("pool", true)
	_levels.resize(GROUPS)
	_build(model)
	for i in NEAR_COUNT:
		var light := OmniLight3D.new()
		light.shadow_enabled = false
		light.light_cull_mask = 0xFFFFFFFF & ~(1 << 19)
		light.light_color = Color("#ffdaaa")
		light.omni_range = 12.
		light.light_energy = 0.
		light.visible = false
		add_child(light)
		_lights.append(light)
		_assigned.append(-1)
	settings.clock.sought.connect(_refresh)
	settings.changed.connect(_refresh)
	set_city_active(model.get_parent().visible)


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
	var signs := []
	for chunk in data.chunks.values():
		var streets := []
		var poles := []
		for entry in chunk:
			if entry.type == "sign":
				signs.append(entry)
				continue
			streets.append(entry)
			_positions.append(_point(entry.head))
			_groups.append(int(entry.group))
			if entry.get("procedural", false):
				poles.append(entry)
		_batch(streets, lens, "head", _glow, 800.)
		_batch(streets, patch, "ground", _glow, 90.)
		_batch(poles, post, "pos", self, 400.)
	_build_windows(data.windows)
	_override_signs(model, signs)


func _batch(entries: Array, mesh: Mesh, key: String, parent: Node3D, distance: float) -> void:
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
		batch.set_instance_transform(i, Transform3D(basis, pos))
		if batch.use_custom_data:
			batch.set_instance_custom_data(i, Color(float(entry.group)/(GROUPS-1), 0., 0.))
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = batch
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = distance + 50. # Allow for the half-diagonal of a chunk.
	parent.add_child(instance)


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
			_signs.append(mat)
			_all_day.append(int(entry.seed) % 4 == 0)


func set_city_active(active: bool) -> void:
	_active = active
	if _settings:
		_refresh()


func _refresh() -> void:
	visible = _active and _settings.city_lights_enabled
	set_process(visible)
	# On seek the sky has only marked itself dirty. Sample without advancing weather.
	var sample := preload("res://scripts/environment_state.gd").new()
	sample.evaluate(_settings.clock.day, _settings.clock.seconds)
	_update_levels(sample)
	_select_nearest()
	_fade(1.)
	_elapsed = 0.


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
	# Close ordinary shops gradually across midnight.
	var late := smoothstep(1410., 1470., minute + 1440. if morning else minute)
	if shops != _shop_power or late != _late:
		_shop_power = shops
		_late = late
		for i in _signs.size():
			var energy := shops * (1. if _all_day[i] else 1.-late)
			if _signs[i].resource_name == "MAT_BoulevardSigns":
				energy *= 1.6
			if _signs[i].emission_energy_multiplier != energy:
				_signs[i].emission_energy_multiplier = energy
	_update_windows(minute, power)
	if power == _power and progress == _progress:
		return
	_power = power
	_progress = progress
	_glow.visible = power * progress > 0.
	for mat in [_heads, _pools]:
		mat.set_shader_parameter("power", power)
		mat.set_shader_parameter("progress", progress)
	for i in GROUPS:
		var delay := .3*i/(GROUPS-1)
		_levels[i] = power * smoothstep(delay, delay+.7, progress)


func _select_nearest() -> void:
	_wanted.clear()
	if not _glow.visible or not visible:
		return
	var eye := to_local(_player.global_position)
	var scores: Array[float] = []
	for i in _positions.size():
		if _levels[_groups[i]] <= 0.:
			continue
		var score := eye.distance_squared_to(_positions[i])
		if i in _assigned:
			score *= .81
		if score > 45.*45.:
			continue
		var rank := scores.bsearch(score)
		if rank >= NEAR_COUNT:
			continue
		scores.insert(rank, score)
		_wanted.insert(rank, i)
		if scores.size() > NEAR_COUNT:
			scores.pop_back()
			_wanted.pop_back()


func _fade(delta: float) -> void:
	for i in NEAR_COUNT:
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
			light.light_energy = move_toward(light.light_energy, 1.5*_levels[_groups[index]], delta*12.)


func _process(delta: float) -> void:
	if _last_time != _settings.clock.seconds:
		_update_levels(_sky.state)
	if not _glow.visible and _assigned.max() < 0:
		return
	_elapsed += delta
	if _elapsed >= .25:
		_elapsed = fmod(_elapsed, .25)
		_select_nearest()
	_fade(delta)
