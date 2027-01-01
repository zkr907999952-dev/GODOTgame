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


# Merge colored parts once per archetype, with one opaque draw per visible cell.
func _part(st: SurfaceTool, shape: PrimitiveMesh, pos: Vector3, size: Vector3, color: Color, angle := 0.) -> void:
	var arrays := shape.get_mesh_arrays()
	var rotation := Basis(Vector3.BACK,angle)
	for index in arrays[Mesh.ARRAY_INDEX]:
		var v: Vector3 = arrays[Mesh.ARRAY_VERTEX][index]
		var n: Vector3 = arrays[Mesh.ARRAY_NORMAL][index]
		st.set_color(color.lightened(maxf(0.,n.y)*.09))
		st.set_normal(rotation * (n/size).normalized())
		st.add_vertex(pos + rotation * (v*size))


func _mesh(trees: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	var round_shape := SphereMesh.new()
	round_shape.radial_segments = 7
	round_shape.rings = 3
	if trees:
		_part(st,box,Vector3(0,.16,0),Vector3(1.94,.4,.89),STONE)
		_part(st,box,Vector3(0,.49,0),Vector3(1.86,.36,.83),Color("#41692b"))
		_part(st,box,Vector3(0,1.93,0),Vector3(.24,2.8,.24),Color("#614537"))
		for side in [-1.,1.]:
			_part(st,box,Vector3(side*.38,2.89,0),Vector3(.14,1.38,.15),Color("#594234"),-side*.7)
		for i in 7:
			var a := TAU*i/7.
			var center := Vector3(cos(a)*1.02,4.04+.28*(i%3),sin(a)*.87)
			_part(st,round_shape,center,Vector3(2.15,2.34,1.87),Color("#295a27").lerp(Color("#76a337"),(i%3)*.34))
		_part(st,round_shape,Vector3(0,5.24,0),Vector3(2.97,2.32,2.76),Color("#649734"))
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
	return st.commit()
