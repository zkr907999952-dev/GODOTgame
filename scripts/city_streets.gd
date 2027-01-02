extends Node3D

# World-space sidewalk sites baked against the pedestrian and traffic graphs.
# Local +Z faces the road. Each site has a 2.5 x 1.5 m clear rectangle.
const SITES := "res://assets/maps/city_streets.json"
const IRON := Color("#283439")
const WOOD := Color("#af6337")
const STONE := Color("#c3b49f")
var settings: Node
var _groups := {}


func setup(options: Node) -> void:
	settings = options
	settings.core_setting_changed.connect(_changed)
	for key in ["street_trees", "furniture"]:
		_refresh(key)


func _changed(key: String) -> void:
	for effect in ["street_trees", "furniture"]:
		if key.begins_with("graphics_" + effect):
			_refresh(effect)


func _refresh(effect: String) -> void:
	var distance: float = settings.night_value(effect)
	if not _groups.has(effect):
		if distance <= 0.:
			return
		_groups[effect] = _build(effect == "street_trees")
	var group: Node3D = _groups[effect]
	group.visible = distance > 0.
	for batch in group.get_children():
		batch.visibility_range_end = distance
		batch.visibility_range_end_margin = 6.


func _build(trees: bool) -> Node3D:
	var group := Node3D.new()
	add_child(group)
	var mesh := _mesh(trees)
	var chunks := {}
	var sites: Array = JSON.parse_string(FileAccess.get_file_as_string(SITES))
	for i in sites.size():
		if (i % 3 != 1) != trees:
			continue
		var row: Array = sites[i]
		var pos := Vector3(row[0],row[1],row[2])
		var basis := Basis(Vector3.UP,row[3])
		if trees:
			basis.y *= .89 + .045 * (i % 7)
		var cell := Vector2i((Vector2(pos.x,pos.z)/64.).floor())
		chunks.get_or_add(cell, []).append(Transform3D(basis,pos))
	for entries in chunks.values():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = entries.size()
		for i in entries.size():
			batch.set_instance_transform(i,entries[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(node)
	return group


# Planter and wood share the opaque surface. Leaves use a second cutout surface.
func _part(st: SurfaceTool, shape: PrimitiveMesh, pos: Vector3, size: Vector3, color: Color, angle := 0.) -> void:
	var arrays := shape.get_mesh_arrays()
	var rotation := Basis(Vector3.BACK,angle)
	for index in arrays[Mesh.ARRAY_INDEX]:
		var v: Vector3 = arrays[Mesh.ARRAY_VERTEX][index]
		var n: Vector3 = arrays[Mesh.ARRAY_NORMAL][index]
		st.set_color(color.lightened(maxf(0.,n.y)*.09))
		st.set_normal(rotation * (n/size).normalized())
		st.add_vertex(pos + rotation * (v*size))


func _branch(st: SurfaceTool, start: Vector3, end: Vector3, radius: float, tip: float) -> void:
	var axis := (end-start).normalized()
	var local_x := axis.cross(Vector3.FORWARD).normalized()
	var basis := Basis(local_x,axis,local_x.cross(axis))
	var shape := CylinderMesh.new()
	shape.top_radius = tip
	shape.bottom_radius = radius
	shape.height = start.distance_to(end)
	shape.radial_segments = 9
	shape.rings = 0
	var data := shape.get_mesh_arrays()
	for i in data[Mesh.ARRAY_INDEX]:
		var v: Vector3 = data[Mesh.ARRAY_VERTEX][i]
		# Vary longitudinal strips of bark, including at the fork.
		var grain := .5+.5*sin(data[Mesh.ARRAY_TEX_UV][i].x*TAU*4.)
		st.set_color(Color("#5c4230").lerp(Color("#967453"),grain))
		st.set_normal(basis * data[Mesh.ARRAY_NORMAL][i])
		st.add_vertex((start+end)*.5 + basis*v)


# The lowest sprays sit directly on their branch tips.
func _spray_center(i: int) -> Vector3:
	var angle := 2.4*i
	var radius := 1.73 if i<9 else 1.32 if i<17 else .86 if i<22 else .3
	return Vector3(cos(angle)*radius,3.95+.118*i+.16*sin(i*3.7),sin(angle)*radius)


func _crown(mesh: ArrayMesh) -> void:
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 214
	# Overlap staggered rings, with steeper outer sprays and tilted infill.
	for i in 24:
		var center := _spray_center(i)
		var outward := Vector3(center.x,0.,center.z).normalized()
		var extent := rng.randf_range(1.03,1.29)
		var shift := Vector2(rng.randf(),rng.randf())
		for plane in 2:
			var right := outward.rotated(Vector3.UP,plane*PI*.5+.26)
			var tilt := rng.randf_range(-.48,.48) if plane == 1 else rng.randf_range(-1.12,1.12)
			var up := Vector3.UP.rotated(right,tilt)
			for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,-1),Vector2(1,1),Vector2(-1,1)]:
				var v: Vector3 = center + extent*(right*corner.x - up*corner.y*.88)
				var light := smoothstep(3.1,7.55,v.y)
				leaves.set_color(Color(.48,.43,.32).lerp(Color(.91,.77,.46),light))
				leaves.set_normal((v-Vector3.UP*4.12).normalized())
				leaves.set_uv(corner*.5+Vector2.ONE*.5)
				leaves.set_uv2(shift+Vector2(.3,.6)*plane)
				leaves.add_vertex(v)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/street_leaves.gdshader")
	mat.set_shader_parameter("leaf_tex",preload("res://assets/textures/foliage/hedge.png"))
	leaves.set_material(mat)
	leaves.index()
	leaves.commit(mesh)


func _mesh(trees: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	if trees:
		_part(st,box,Vector3(0,.16,0),Vector3(1.94,.4,.89),STONE)
		_part(st,box,Vector3(0,.355,0),Vector3(1.8,.045,.79),Color("#514330"))
		_branch(st,Vector3(0,.36,0),Vector3(0,3.26,0),.218,.138)
		_branch(st,Vector3(0,3.16,0),Vector3(.19,6.34,.13),.142,.041)
		for i in 9:
			var tip := _spray_center(i)
			var start := Vector3(0,2.14+.145*i,0)
			var fork := start.lerp(tip,.58) - Vector3.UP*.19
			_branch(st,start,fork,.097,.057)
			_branch(st,fork,tip,.06,.025)
			if i%2 == 0:
				_branch(st,fork,_spray_center(i+8),.05,.016)
	else:
		for side in [-1.,1.]:
			_part(st,box,Vector3(.52*side,.2,0),Vector3(.08,.48,.48),IRON)
			_part(st,box,Vector3(.52*side,.68,-.22),Vector3(.06,.56,.06),IRON)
			_part(st,box,Vector3(side*.99,.32,.34),Vector3(.12,.72,.12),IRON)
			_part(st,box,Vector3(side*.99,.58,.34),Vector3(.127,.068,.127),STONE)
		for i in 3:
			_part(st,box,Vector3(0,.46,i*.17-.17),Vector3(1.5,.065,.15),WOOD)
			_part(st,box,Vector3(0,.62+i*.135,-.17),Vector3(1.5,.11,.05),WOOD)
		_part(st,box,Vector3(.93,1.12,-.29),Vector3(.068,2.32,.068),IRON)
		_part(st,box,Vector3(.82,2.19,-.29),Vector3(.75,.33,.08),Color("#126386"))
		_part(st,box,Vector3(.82,2.19,-.245),Vector3(.46,.044,.012),Color.WHITE)
		for side in [-1.,1.]:
			_part(st,box,Vector3(.99,2.19+.047*side,-.245),Vector3(.16,.045,.012),Color.WHITE,-side*.68)
	st.index()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	st.set_material(mat)
	var mesh := st.commit()
	if trees:
		_crown(mesh)
	return mesh
