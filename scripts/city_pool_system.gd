extends RefCounted

# Deck clearance measured from the original water planes, in metres.
const HOTEL_D := "HotelD_Water_MAT_Water_reflection_hotel_0"
const RIMS := {"Radar":.24, "TheFrits":.28, "Zentley":.26, "Villa_1":.19,
	"Villa_3":.06, "Villa_Big_1":.06, "Villa_Big_2":.13, "HotelA":.28,
	"HotelD":.443, "HotelE":.35}

class Basin:
	var frame: Transform3D
	var inverse: Transform3D
	var half: Vector3
	var depth: float
	var rim: float
	var body: StaticBody3D
	var outline := PackedVector2Array()

	func contains(x: float, z: float) -> bool:
		var p := inverse * Vector3(x,0,z)
		if absf(p.x) > half.x or absf(p.z) > half.z:
			return false
		return outline.is_empty() or Geometry2D.is_point_in_polygon(Vector2(p.x,p.z), outline)

var basins: Array[Basin] = []
var tiles := ShaderMaterial.new()
var water := ShaderMaterial.new()


func at(x: float, z: float) -> Basin:
	for basin in basins:
		if basin.contains(x,z):
			return basin
	return null


func build(ocean: Node3D, model: Node3D):
	tiles.shader = preload("res://shaders/pool_basin.gdshader")
	water.shader = preload("res://shaders/pool_water.gdshader")
	var meshes := model.find_children("*","MeshInstance3D",true,false)
	for m in meshes:
		if not "_MAT_Water_reflection_" in m.name:
			continue
		# Two meshes contain disconnected surfaces at different elevations.
		var levels := {}
		for vertex in m.global_transform * m.mesh.get_faces():
			var y := snappedf(vertex.y,.01)
			if not levels.has(y):
				levels[y] = []
			levels[y].append(vertex)
		for points in levels.values():
			_create(ocean,m.name,points)
		m.mesh = null
	for m in meshes:
		if not m.mesh or m.name == "Sea_MAT_Water_0":
			continue
		for basin in basins:
			if basin.outline.is_empty():
				_excavate(m,basin)


func _create(ocean: Node3D, label: String, points: Array):
	var b := Basin.new()
	var site := label.get_slice("_Water",0)
	var y: float = points[0].y
	# Fit irregular outlines to their outer extents in the deck axes.
	var angle := 0.
	if site == "Villa_3":
		angle = deg_to_rad(-15.)
	elif site == "HotelE" and y > 40.:
		angle = deg_to_rad(-2.28)
	var axes := Basis(Vector3.UP,angle)
	var bounds := AABB(points[0]*axes,Vector3.ZERO)
	for point in points:
		bounds = bounds.expand(point*axes)
	b.frame = Transform3D(axes,axes*bounds.get_center())
	b.inverse = b.frame.affine_inverse()
	b.half = bounds.size*.5
	b.depth = 1.6 if y > 5. else 2.
	b.rim = .19 if y > 40. else RIMS[site]
	b.body = StaticBody3D.new()
	b.body.name = label.get_slice("_MAT",0)+"_"+str(basins.size())
	ocean.add_child(b.body)
	b.body.global_transform = b.frame
	basins.append(b)
	if label == HOTEL_D:
		# Hotel_D_Extra already contains the matching walls, floor and deck.
		_hotel_surface(b,points)
		return
	var x := b.half.x
	var z := b.half.z
	_box(b,"Floor",Vector3(0,-b.depth-.05,0),Vector3(2*x,.1,2*z))
	var mid := (b.rim-b.depth)*.5
	for side in [-1,1]:
		_box(b,"X"+str(side),Vector3(side*(x+.1),mid,0),Vector3(.2,b.depth+b.rim,2*z+.4))
		_box(b,"Z"+str(side),Vector3(0,mid,side*(z+.1)),Vector3(2*x,b.depth+b.rim,.2))
	var plane := PlaneMesh.new()
	plane.size = Vector2(2*x,2*z)
	_surface(b,plane)


func _hotel_surface(b: Basin, points: Array):
	# Projected floor triangles share interior edges in opposite directions.
	# Walk the remaining directed boundary once, retaining every concavity.
	var vertices := b.inverse * PackedVector3Array(points)
	var edges := {}
	for i in range(0,vertices.size(),3):
		for j in 3:
			var a := vertices[i+j]
			var c := vertices[i+(j+1)%3]
			if not edges.erase([c,a]):
				edges[[a,c]] = true
	var links := {}
	for edge in edges:
		links[edge[0]] = edge[1]
	var v: Vector3 = links.keys()[0]
	for i in links.size():
		b.outline.append(Vector2(v.x,v.z))
		v = links[v]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_surface(b,mesh)


func _surface(b: Basin, plane: Mesh):
	var surface := MeshInstance3D.new()
	surface.name = "Water"
	surface.mesh = plane
	surface.material_override = water
	surface.set_instance_shader_parameter("depth",b.depth)
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.body.add_child(surface)


func _box(b: Basin, label: String, pos: Vector3, size: Vector3):
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = pos
	collision.name = label
	b.body.add_child(collision)
	var box := BoxMesh.new()
	box.size = size
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	mesh.material_override = tiles
	mesh.set_instance_shader_parameter("level",b.frame.origin.y)
	collision.add_child(mesh)


# Subtract a convex box. At each plane emit the outside fragment and
# pass only the inside polygon on to the next plane. Vertices carry
# barycentric coordinates so cut edges retain the original atlas UVs.
func _excavate(m: MeshInstance3D, b: Basin):
	var t := b.inverse*m.global_transform
	var cut := AABB(Vector3(-b.half.x,-b.depth-.01,-b.half.z),
		Vector3(2*b.half.x,b.depth+.52,2*b.half.z))
	# Overlap the 20 cm wall by 3 mm to absorb imported vertex quantization.
	cut = cut.grow(.003)
	if not cut.intersects(t*m.mesh.get_aabb()):
		return
	# City GLB uses one indexed material surface per mesh.
	var a := m.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	if uv.is_empty():
		uv.resize(v.size())
	var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var local := t*v
	var out := PackedInt32Array()
	var changed := false
	for i in range(0,ids.size(),3):
		var j := ids[i]
		var k := ids[i+1]
		var l := ids[i+2]
		if not cut.intersects(AABB(local[j],Vector3.ZERO).expand(local[k]).expand(local[l])):
			out.append(j)
			out.append(k)
			out.append(l)
			continue
		changed = true
		var tri := Basis(local[j],local[k],local[l])
		var poly := [Vector3.RIGHT,Vector3.UP,Vector3.BACK]
		for axis in [Vector3.RIGHT,Vector3.LEFT,Vector3.BACK,Vector3.FORWARD,Vector3.UP,Vector3.DOWN]:
			var limit := maxf(axis.dot(cut.position),axis.dot(cut.end))
			var outside := []
			var inside := []
			var prev: Vector3 = poly.back()
			var d: float = axis.dot(tri*prev)-limit
			for w in poly:
				var e: float = axis.dot(tri*w)-limit
				if (d>0) != (e>0):
					var cross_point := prev.lerp(w,d/(d-e))
					outside.append(cross_point)
					inside.append(cross_point)
				if e>0:
					outside.append(w)
				else:
					inside.append(w)
				prev = w
				d = e
			if outside.size() >= 3:
				var start := v.size()
				for w in outside:
					v.append(v[j]*w.x+v[k]*w.y+v[l]*w.z)
					n.append((n[j]*w.x+n[k]*w.y+n[l]*w.z).normalized())
					uv.append(uv[j]*w.x+uv[k]*w.y+uv[l]*w.z)
				for h in range(2,outside.size()):
					out.append(start)
					out.append(start+h-1)
					out.append(start+h)
			poly = inside
			if poly.size()<3:
				break
	if not changed:
		return
	if out.is_empty():
		m.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = out
	var replacement := ArrayMesh.new()
	replacement.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	replacement.surface_set_material(0,m.mesh.surface_get_material(0))
	m.mesh = replacement
