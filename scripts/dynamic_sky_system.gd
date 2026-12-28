extends Node3D

const ISLANDS := 12
const COUNT := ISLANDS * 5
const PERIOD := 5000.
const WIND := Vector2(5., 1.7)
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


func setup(lighting, water):
	process_priority = 30
	rig = lighting
	ocean = water
	foliage = ocean.get_node_or_null("../CityFoliageSystem")
	sun = rig.find_child("Sun", true, false)
	sky = rig.city_env.sky.sky_material
	puff.shader = preload("res://shaders/volumetric_cloud_3d.gdshader")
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
	rig.map_changed.connect(_map_changed)
	_map_changed(rig.current)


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
	if foliage:
		foliage.sync_sky(wind_time, WIND.normalized(), sun_dir, solar)
	clouds.show()
	var xz := Vector2(eye.x,eye.z)
	cloud_immersion = 0.
	var drift := WIND*wind_time
	for k in ISLANDS:
		var a := anchors[k]
		var cell := Vector2i(((xz-drift-Vector2(a.x,a.z))/PERIOD).round())
		if cell != sectors[k]:
			_place(k,cell)
	for i in COUNT:
		var pos := rest[i]+Vector3(drift.x,0,drift.y)
		var offset := Vector2(pos.x,pos.z)-xz
		var size := sizes[i]
		positions[i] = pos
		clouds.multimesh.set_instance_transform(i,Transform3D(Basis.from_scale(size),pos))
		var dist := Vector2(offset.length()/size.x,(eye.y-pos.y)/size.y).length()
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
			strength = 0.
		var viewport_size := cam.get_viewport().get_visible_rect().size
		optics.set_shader_parameter("sun_uv",cam.unproject_position(eye+sun_dir*100.)/viewport_size)
		var projection := cam.get_camera_projection()
		optics.set_shader_parameter("forward_dir",-basis.z)
		optics.set_shader_parameter("right_span",basis.x*2./projection.x.x)
		optics.set_shader_parameter("up_span",basis.y*2./projection.y.y)
	strength = move_toward(strength,target,delta*7.) if facing>.48 else 0.
	optics.set_shader_parameter("strength",strength)
	screen.visible = strength>0. or cloud_immersion>0.
