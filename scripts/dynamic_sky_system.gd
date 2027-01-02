extends Node3D

const CLOUD_TEXTURE := preload("res://assets/textures/coast/cloud.png")
const ISLANDS := 12
const COUNT := ISLANDS * 5
const PERIOD := 5000.
const WIND := Vector2(5.,1.7) # Clear-weather reference for foliage amplitude.
var rig
var ocean
var foliage
var sky: ShaderMaterial
var puff := ShaderMaterial.new()
var optics := ShaderMaterial.new()
var clouds := MultiMeshInstance3D.new()
var screen := ColorRect.new()
var rest := PackedVector3Array()
var positions := PackedVector3Array()
var centers := PackedVector3Array()
var anchors := PackedVector3Array()
var sizes := PackedVector3Array()
var sectors: Array[Vector2i] = []
var sun: DirectionalLight3D
var sun_dir := Vector3.ZERO
var wind_time := 0.
var cloud_immersion := 0.
var strength := 0.


var clock
var settings
var fx := preload("res://scripts/coast_weather_fx.gd").new()
var low := false
var state := preload("res://scripts/environment_state.gd").new()
var camera_fill := OmniLight3D.new()
var fill: DirectionalLight3D
var drift := Vector2.ZERO
var sky_eye := Vector4.ZERO
var refreshes := 0
var _age := 0.
var _dirty := true
var _last_night := -1.
var _compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
var _forward_plus := RenderingServer.get_current_rendering_method() == "forward_plus"
var _previous_camera: Camera3D


func _seek():
	_dirty = true
	strength = 0.


func _set_city_global(key: StringName, value: float) -> void:
	RenderingServer.global_shader_parameter_set(key, value)


func _sync_quality() -> void:
	_last_night = -1.
	_dirty = true
	var ao: bool = settings.city_ao_enabled
	_set_city_global("city_ao_strength", float(ao))
	_set_city_global("city_terrain_detail", float(settings.terrain_detail_enabled))
	_set_city_global("city_surface_pbr", float(settings.surface_pbr_enabled))
	rig.city_env.ssao_enabled = _forward_plus and ao


# Keep the night sky and shadow caster aligned when the astronomical moon sets.
func _visible_moon() -> Vector3:
	var moon := state.moon_dir
	var night := 1. - smoothstep(-.25, 0., sun_dir.y)
	moon.y = lerpf(moon.y, maxf(.32, moon.y), night)
	return moon.normalized()


func _apply_night(env: Environment) -> void:
	var night := 1. - smoothstep(-.25, 0., sun_dir.y)
	var brightness: float = settings.night_brightness
	var glow := night * brightness if settings.city_lights_enabled and settings.night_atmosphere_enabled else 0.
	_set_city_global("city_night_glow", glow)
	var bounce := minf(glow, 1.25)
	fill.light_energy += .112 * bounce
	fill.light_color = fill.light_color.lerp(Color(.56, .62, .86), minf(bounce, 1.))
	# Mix in a constant diffuse floor when the radiance cube is nearly black.
	env.ambient_light_color = Color(.42,.5,.68)
	env.ambient_light_sky_contribution = 1. - .04 * night if settings.core_value("graphics_night_ambient_enabled") else 1.
	env.ambient_light_energy = lerpf(env.ambient_light_energy, settings.night_value("night_ambient", env.ambient_light_energy + .41 * bounce), night)
	env.tonemap_exposure = lerpf(1.05, settings.night_value("night_exposure", 1.05), night)
	camera_fill.light_energy = night * settings.night_value("camera_fill")
	if night > 0.:
		state.key_dir = _visible_moon()
		sun.global_basis = Basis.looking_at(-state.key_dir, Vector3.UP)
		sun.light_color = Color(.67,.79,1.)
		sun.light_energy = night * settings.night_value("moon_light") + state.energy
		sun.shadow_opacity = .48 * night
		# evaluate() rebuilds both colors each tick. Share the sky tint with
		# distant clouds and nearby puffs, in the renderer's working space.
		var tint := Vector3(.065,.095,.155) if _compatibility else Vector3(.009,.017,.042)
		state.cloud_base += tint * night
		state.cloud_top += tint * night * (1. + .25 * sun.light_energy)
	var haze := Color(.14, .15, .22).lightened(.03 * maxf(0., brightness - 1.))
	env.fog_light_color = env.fog_light_color.lerp(haze, minf(bounce, 1.))
	env.fog_depth_begin *= 1. - .28 * bounce

	if night == _last_night:
		return
	_last_night = night
	var bloom := night * .35 if settings.city_bloom_enabled else 0.
	env.glow_enabled = bloom > .001
	env.glow_intensity = bloom
	var mist := night if settings.volumetric_light_enabled else 0.
	env.fog_height_density = .012 * mist * clampf(brightness, .3, 1.5)
	if _forward_plus:
		env.volumetric_fog_enabled = mist > .001
		env.volumetric_fog_density = .005 * mist


# Cosmetic film never enters weather, wheel splashes or rain ripple state.
var street_finish := Vector4.ZERO
var street_style := Vector4.ZERO


func _street_materials(wet: float, snow: float) -> void:
	var night := 1. - smoothstep(-.22, .02, sun_dir.y)
	var film: float = settings.night_value("night_asphalt") * night * (1. - snow)
	if not settings.core_value("graphics_wet_ground"):
		film = 0.
	var amount: float = film * settings.core_value("weather_puddle_amount") if settings.core_value("weather_puddles") else 0.
	var streak: float = maxf(film, wet * (1. - snow)) * night * settings.night_value("street_reflection")
	var finish := Vector4(film, amount, streak, settings.night_value("paving"))
	var style := Vector4(settings.night_value("tower_glass") * state.daylight,
		settings.night_value("leaf_color"), settings.night_value("violet_haze"), settings.night_value("window_variation"))
	if finish != street_finish:
		street_finish = finish
		RenderingServer.global_shader_parameter_set("street_finish", finish)
	if style != street_style:
		street_style = style
		RenderingServer.global_shader_parameter_set("street_style", style)


func _apply_light(delta: float):
	var eye := Vector3(sky_eye.x-drift.x,sky_eye.y,sky_eye.z-drift.y)
	state.evaluate(clock.day if clock else 1,clock.seconds if clock else 43200.,eye,delta,_dirty)
	sun_dir = state.sun_dir
	sun.global_basis = Basis.looking_at(-state.key_dir,Vector3.UP)
	sun.light_color = state.key_color
	sun.light_energy = state.energy
	sun.shadow_opacity = .78*smoothstep(0.,.05,state.energy)
	if sun_dir.y > 0.:
		sun.shadow_opacity *= lerpf(.48,1.,state.transmission)
	fill.light_energy = .018+.282*state.daylight+fx.flash*.6
	fill.light_color = Color(.45,.56,.83).lerp(Color("#8eb4d8"),state.daylight)
	var env: Environment = rig.city_env
	env.ambient_light_energy = lerpf(.76,.34,state.daylight)
	env.fog_light_color = Color(state.horizon.x,state.horizon.y,state.horizon.z).linear_to_srgb()
	env.fog_depth_end = state.visibility
	env.fog_depth_begin = state.visibility*.065
	if settings:
		sun.light_energy *= 1. + .23 * state.daylight * settings.night_value("day_sun")
		_apply_night(env)
	ocean.apply_environment(state)
	var w := state.weather
	var layer := Vector4(w.base,w.thickness,w.coverage,w.density)
	var water_wind := w.wind * w.gust if not settings or settings.core_value("graphics_water_wind") else Vector2.ZERO
	var wetness := w.wetness if not settings or settings.core_value("graphics_wet_ground") else 0.
	var snow := w.snow_fraction * smoothstep(0., .48, w.precipitation) if not settings or settings.core_value("graphics_snow_ground") else 0.
	if settings:
		_street_materials(wetness, snow)
	fx.sync_surface(w, wetness, snow, low)
	var b := fx.bearing
	RenderingServer.global_shader_parameter_set("coast_layer", layer if not settings or settings.core_value("graphics_far_clouds") else Vector4(w.base, w.thickness, 0., 0.))
	RenderingServer.global_shader_parameter_set("coast_flash",Vector4(b.x,b.y,b.z,fx.flash))
	RenderingServer.global_shader_parameter_set("coast_low",low)
	RenderingServer.global_shader_parameter_set("coast_mist",Vector2(state.visibility,1.-smoothstep(1800.,3400.,w.visibility)))
	RenderingServer.global_shader_parameter_set("coast_weather",Vector4(water_wind.x, water_wind.y, wetness, snow))
	for mat in [puff,optics]:
		mat.set_shader_parameter("cloud_layer",layer)
		mat.set_shader_parameter("cloud_base",state.cloud_base)
		mat.set_shader_parameter("cloud_top",state.cloud_top)
		mat.set_shader_parameter("cloud_drift",drift)
		mat.set_shader_parameter("solar",state.solar)
		mat.set_shader_parameter("sun_dir",state.key_dir if mat == puff else sun_dir)
	RenderingServer.global_shader_parameter_set("coast_sun",Vector4(sun_dir.x,sun_dir.y,sun_dir.z,state.sidereal))
	var m := _visible_moon() if settings else state.moon_dir
	RenderingServer.global_shader_parameter_set("coast_moon",Vector4(m.x,m.y,m.z,state.stars))
	RenderingServer.global_shader_parameter_set("coast_drift",drift)
	RenderingServer.global_shader_parameter_set("coast_zenith",state.zenith)
	RenderingServer.global_shader_parameter_set("coast_horizon",state.horizon)
	RenderingServer.global_shader_parameter_set("coast_glow",state.glow)
	RenderingServer.global_shader_parameter_set("coast_solar",state.solar)
	RenderingServer.global_shader_parameter_set("coast_key_dir",state.key_dir)
	RenderingServer.global_shader_parameter_set("coast_cloud_top",state.cloud_top)
	RenderingServer.global_shader_parameter_set("coast_cloud_base",state.cloud_base)
	RenderingServer.global_shader_parameter_set("coast_water",state.water)
	# Global motion uniforms do not dirty SkyMaterial. Batch local radiance inputs.
	_age += delta
	if _dirty or _age >= (.5 if absf(sun_dir.y)<.32 else 1.):
		_age = 0.
		_dirty = false
		refreshes += 1
		if settings:
			sky.set_shader_parameter("moon_size", settings.core_value("graphics_moon_size"))
			sky.set_shader_parameter("cloud_steps", settings.core_value("graphics_cloud_steps"))
			for key in ["star_pulse", "star_gain", "moon_gain", "sun_halo",
					"sky_depth", "cirrus", "cloud_bank", "cumulus"]:
				sky.set_shader_parameter(key, settings.night_value(key))
			for mat in [sky, puff]:
				mat.set_shader_parameter("cloud_detail", int(settings.core_value("graphics_cloud_detail")))
			puff.set_shader_parameter("cumulus", settings.night_value("cumulus"))
		sky.set_shader_parameter("cloud_base",state.cloud_base)
		sky.set_shader_parameter("cloud_top",state.cloud_top)
		sky.set_shader_parameter("zenith",state.zenith)
		sky.set_shader_parameter("air_horizon",state.horizon)
		sky.set_shader_parameter("air_glow",state.glow)
		sky.set_shader_parameter("solar",state.solar)
		sky.set_shader_parameter("key_dir",state.key_dir)


func setup(lighting, water):
	settings = get_node_or_null("../GameSettings")
	if settings:
		clock = settings.clock
		clock.sought.connect(_seek)
		state.weather = clock.weather.current
	add_child(fx)
	fx.setup(water.get_node_or_null("../Model"), settings, water.get_node_or_null("../SeamRepairs"))
	if settings:
		fx.apply_core_settings(settings)
		settings.core_setting_changed.connect(_apply_core_setting)
	camera_fill.name = "CameraFill"
	camera_fill.light_cull_mask &= ~(1 << 19)
	camera_fill.light_color = Color(.76,.84,1.)
	camera_fill.omni_range = 6.
	camera_fill.omni_attenuation = .65
	camera_fill.light_energy = 0.
	add_child(camera_fill)
	fill = lighting.find_child("SkyFill",true,false)
	process_priority = 31
	rig = lighting
	if settings:
		settings.changed.connect(_sync_quality)
		_sync_quality()
	ocean = water
	foliage = ocean.get_node_or_null("../CityFoliageSystem")
	sun = rig.find_child("Sun", true, false)
	sky = rig.city_env.sky.sky_material
	sky.set_shader_parameter("compatibility_sky", _compatibility)
	puff.shader = preload("res://shaders/volumetric_cloud_3d.gdshader")
	for mat in [sky, puff]:
		mat.set_shader_parameter("cloud_tex", CLOUD_TEXTURE)
	optics.shader = preload("res://shaders/sun_god_rays.gdshader")
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = COUNT
	positions.resize(COUNT)
	clouds.multimesh = batch
	clouds.material_override = puff
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(clouds)
	var rng := RandomNumberGenerator.new()
	rng.seed = 603
	# Toroidal spacing leaves 300 m for two opposing sector displacements.
	for i in ISLANDS:
		var point := Vector2.ZERO
		while true:
			point = Vector2(rng.randf(),rng.randf())*PERIOD
			var valid := true
			for a in anchors:
				if _wrapped(point-Vector2(a.x,a.z)).length()<950.:
					valid = false
					break
			if valid:
				break
		anchors.append(Vector3(point.x,210.+i*25.,point.y))
		sectors.append(Vector2i.MAX)
	centers.resize(ISLANDS)
	sizes.resize(COUNT)
	rest.resize(COUNT)
	var layer := CanvasLayer.new()
	layer.layer = 0
	add_child(layer)
	layer.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.material = optics
	screen.hide()
	rig.map_changed.connect(_map_changed)
	_map_changed(rig.current)
	if settings:
		_apply_core_setting("graphics_clouds")
		_apply_core_setting("graphics_lens")


func _wrapped(v: Vector2) -> Vector2:
	return (v+Vector2.ONE*PERIOD*.5).posmod(PERIOD)-Vector2.ONE*PERIOD*.5


func _place(k: int, cell: Vector2i):
	sectors[k] = cell
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(cell.x,k,cell.y))
	var origin := anchors[k]+Vector3(cell.x,0,cell.y)*PERIOD
	centers[k] = origin+Vector3.RIGHT.rotated(Vector3.UP,rng.randf()*TAU)*rng.randf_range(55,145)
	var radius := rng.randf_range(95,185)
	for j in 5:
		var i := k*5+j
		var spread := Vector3.RIGHT.rotated(Vector3.UP,rng.randf()*TAU)*radius*rng.randf()
		spread.y = rng.randf_range(-28,28)
		rest[i] = centers[k]+spread
		var width := rng.randf_range(265,435)
		sizes[i] = Vector3(width,width*rng.randf_range(.34,.62),1)
		clouds.multimesh.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),1))


func _map_changed(id):
	_dirty = true
	if id == "city":
		_apply_light(0.)
	else:
		_set_city_global("city_night_glow", 0.)
		_clear()


var clouds_enabled := true
var lens_enabled := true


func _apply_core_setting(key: String) -> void:
	if key.begins_with("graphics_"):
		_dirty = true
	if key.begins_with("weather_"):
		fx.apply_core_settings(settings)
	elif key == "graphics_clouds":
		clouds_enabled = settings.core_value(key)
		if not clouds_enabled:
			clouds.hide()
			cloud_immersion = 0.
			optics.set_shader_parameter("cloud_immersion", 0.)
			screen.visible = strength > 0.
	elif key == "graphics_lens":
		lens_enabled = settings.core_value(key)
		if not lens_enabled:
			strength = 0.
			optics.set_shader_parameter("strength", 0.)
			screen.visible = cloud_immersion > 0.


func _clear():
	camera_fill.light_energy = 0.
	fx.clear()
	clouds.hide()
	screen.hide()
	strength = 0.
	cloud_immersion = 0.
	optics.set_shader_parameter("strength", 0.)
	for mat in [puff,optics]:
		mat.set_shader_parameter("cloud_immersion", 0.)


func _process(delta):
	var cam := get_viewport().get_camera_3d()
	if rig.current != "city" or not cam:
		if clouds.visible or screen.visible or fx.visible:
			_clear()
		return
	var eye := cam.global_position
	camera_fill.global_position = eye + cam.global_basis.y*.45 + cam.global_basis.x*.55
	if cam != _previous_camera:
		fx.clear()
		_previous_camera = cam
		strength = 0.
	var w := state.weather
	wind_time += delta
	drift += w.wind*w.gust*delta
	low = settings != null and settings.effective_render_scale() <= .75
	var submerged: bool = ocean.is_camera_underwater() or ocean.is_point_underwater(eye)
	if not submerged and eye.y < w.base+w.thickness:
		fx.storm(delta,w.lightning_interval,not clock or clock.weather.flashes)
	else:
		fx.clear()
	sky_eye = Vector4(eye.x,eye.y,eye.z,wind_time)
	RenderingServer.global_shader_parameter_set("coast_eye",sky_eye)
	_apply_light(delta)
	if foliage:
		var wind_strength := w.wind.length() / WIND.length() * w.gust if not settings or settings.core_value("graphics_foliage_wind") else 0.
		foliage.sync_sky(wind_time, w.wind.normalized(), state.key_dir, state.solar, wind_strength)
	if submerged:
		_clear()
		return
	fx.update(cam,delta,state,low)
	clouds.visible = clouds_enabled and w.coverage > 0.

	var xz := Vector2(eye.x,eye.z)
	cloud_immersion = 0.
	for k in (ISLANDS if clouds.visible else 0):
		var a := anchors[k]
		var cell := Vector2i(((xz-drift-Vector2(a.x,a.z))/PERIOD).round())
		if cell != sectors[k]:
			_place(k,cell)
	# Broaden fair-weather silhouettes without enlarging the flight fog volume.
	var fair := state.daylight * (1. - smoothstep(.32,.75,w.coverage))
	for i in (COUNT if clouds.visible else 0):
		var pos := rest[i]+Vector3(drift.x,0,drift.y)
		pos.y = w.base+(pos.y-140.)*w.thickness/340.
		var offset := Vector2(pos.x,pos.z)-xz
		var size := sizes[i]
		positions[i] = pos
		var horizontal := offset.length()
		var billow := fair * smoothstep(220.,750.,horizontal)
		var visual_size := size + Vector3(.6*size.x,.48*size.y+.27*size.x,0.)*billow
		clouds.multimesh.set_instance_transform(i,Transform3D(Basis.from_scale(visual_size),pos))
		var dist := Vector2(horizontal/size.x,(eye.y-pos.y)/size.y).length()
		cloud_immersion = maxf(cloud_immersion,1.-smoothstep(.06,.53,dist))
	cloud_immersion *= smoothstep(0.,.25,w.coverage)
	for mat in [puff,optics]:
		mat.set_shader_parameter("wind_time",wind_time)
		mat.set_shader_parameter("camera_altitude",eye.y)
		mat.set_shader_parameter("eye_xz",xz)
		mat.set_shader_parameter("cloud_immersion",cloud_immersion)
	_update_optics(cam, delta)


func _update_optics(cam: Camera3D, delta: float) -> void:
	var eye := cam.global_position
	var w := state.weather
	var basis := cam.global_basis
	var facing := -basis.z.dot(sun_dir)
	var target := w.direct*(0. if low or not lens_enabled else 1.)*smoothstep(.48,.96,facing)*smoothstep(0.,.23,sun_dir.y)
	# A fading lens can still be visible when direct light drops to zero.
	if target > 0. or strength > 0.:
		var query := PhysicsRayQueryParameters3D.create(eye,eye+sun_dir*3000.)
		query.hit_from_inside = true
		query.hit_back_faces = true
		if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			strength = 0.
			optics.set_shader_parameter("strength", 0.)
			screen.visible = cloud_immersion > 0.
			return
	if target > 0.:
		var viewport_size := cam.get_viewport().get_visible_rect().size
		optics.set_shader_parameter("sun_uv",cam.unproject_position(eye+sun_dir*100.)/viewport_size)
		var projection := cam.get_camera_projection()
		optics.set_shader_parameter("forward_dir",-basis.z)
		optics.set_shader_parameter("right_span",basis.x*2./projection.x.x)
		optics.set_shader_parameter("up_span",basis.y*2./projection.y.y)
	strength = move_toward(strength,target,delta*7.) if facing>.48 and sun_dir.y>0. else 0.
	optics.set_shader_parameter("strength",strength)
	screen.visible = strength>0. or cloud_immersion>0.
