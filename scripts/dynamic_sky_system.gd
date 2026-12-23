extends Node3D

const COUNT := 120
const PERIOD := 2240.
const WIND := Vector2(5., 1.7)
var rig
var ocean
var sky: ShaderMaterial
var puff := ShaderMaterial.new()
var optics := ShaderMaterial.new()
var clouds := MultiMeshInstance3D.new()
var screen := ColorRect.new()
var positions := PackedVector3Array()
var centers := PackedVector3Array()
var sun: DirectionalLight3D
var sun_dir := Vector3.ZERO
var wind_time := 0.
var cloud_immersion := 0.
var strength := 0.


func setup(lighting, water):
	process_priority = 30
	rig = lighting
	ocean = water
	sun = rig.find_child("Sun", true, false)
	sky = rig.city_env.sky.sky_material
	puff.shader = preload("res://shaders/volumetric_cloud_3d.gdshader")
	optics.shader = preload("res://shaders/sun_god_rays.gdshader")
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = QuadMesh.new()
	batch.instance_count = COUNT
	positions.resize(COUNT)
	clouds.multimesh = batch
	clouds.material_override = puff
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(clouds)
	var rng := RandomNumberGenerator.new()
	rng.seed = 603
	for i in COUNT / 4:
		var center := Vector3(rng.randf()*PERIOD, 175.+130.*(i%3), rng.randf()*PERIOD)
		for j in 4:
			centers.append(center+Vector3(rng.randf_range(-85,85),rng.randf_range(-35,35),rng.randf_range(-85,85)))
	var layer := CanvasLayer.new()
	layer.layer = 0
	add_child(layer)
	layer.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.material = optics
	rig.map_changed.connect(_map_changed)
	_map_changed(rig.current)


func _map_changed(id):
	if id != "city":
		_clear()


func _clear():
	clouds.hide()
	screen.hide()
	strength = 0.
	cloud_immersion = 0.
	optics.set_shader_parameter("strength", 0.)
	for mat in [sky,puff,optics]:
		mat.set_shader_parameter("cloud_immersion", 0.)


func _process(delta):
	var cam := get_viewport().get_camera_3d()
	if rig.current != "city" or not cam:
		if clouds.visible:
			_clear()
		return
	var eye := cam.global_position
	sun_dir = sun.global_basis.z.normalized()
	var color := sun.light_color.srgb_to_linear()
	var solar := Vector3(color.r,color.g,color.b)*sun.light_energy
	ocean.set_sun(sun_dir,solar)
	if ocean.is_camera_underwater() or ocean.is_point_underwater(eye):
		_clear()
		return
	wind_time += delta
	clouds.show()
	var xz := Vector2(eye.x,eye.z)
	cloud_immersion = 0.
	for i in COUNT:
		var c := centers[i]
		var offset := (Vector2(c.x,c.z)+WIND*wind_time-xz+Vector2.ONE*PERIOD*.5).posmod(PERIOD)-Vector2.ONE*PERIOD*.5
		var pos := Vector3(eye.x+offset.x,c.y,eye.z+offset.y)
		var size := Vector3(280, 55 if c.y<210 else 135, 1)
		positions[i] = pos
		clouds.multimesh.set_instance_transform(i,Transform3D(Basis.from_scale(size),pos))
		var dist := Vector2(offset.length()/size.x,(eye.y-c.y)/size.y).length()
		cloud_immersion = maxf(cloud_immersion,1.-smoothstep(.06,.53,dist))
	for mat in [sky,puff,optics]:
		mat.set_shader_parameter("sun_dir",sun_dir)
		mat.set_shader_parameter("solar",solar)
		mat.set_shader_parameter("wind_time",wind_time)
		mat.set_shader_parameter("camera_altitude",eye.y)
		mat.set_shader_parameter("eye_xz",xz)
		mat.set_shader_parameter("cloud_immersion",cloud_immersion)
	var basis := cam.global_basis
	var facing := -basis.z.dot(sun_dir)
	var target := smoothstep(.48,.96,facing)*smoothstep(0.,.23,sun_dir.y)
	if target>0.:
		var query := PhysicsRayQueryParameters3D.create(eye,eye+sun_dir*3000.)
		query.hit_from_inside = true
		if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			target = 0.
		var viewport_size := cam.get_viewport().get_visible_rect().size
		optics.set_shader_parameter("sun_uv",cam.unproject_position(eye+sun_dir*100.)/viewport_size)
		var projection := cam.get_camera_projection()
		optics.set_shader_parameter("forward_dir",-basis.z)
		optics.set_shader_parameter("right_span",basis.x*2./projection.x.x)
		optics.set_shader_parameter("up_span",basis.y*2./projection.y.y)
	strength = move_toward(strength,target,delta*7.) if facing>.48 else 0.
	optics.set_shader_parameter("strength",strength)
	screen.visible = strength>0. or cloud_immersion>0.
