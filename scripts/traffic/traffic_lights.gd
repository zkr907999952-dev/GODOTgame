extends Node3D
## Fixed batches for lamps, world-sized indicators and nearby road pools.
const Visuals = preload("traffic_visuals.gd")
var indicators: MultiMesh
var _lit := 0
const Manager = preload("intersection_manager.gd")
const Graph = preload("road_graph.gd")
const Routes = preload("traffic_routes.gd")
var lamps: MultiMesh
var patches: MultiMesh
var signs: Node3D
var lenses: MultiMesh
var approaches := {}
const Pole = preload("light_pole.gd")
var supports := {}
signal supports_changed
var _phase := Vector2i(-1,-1)
var _graph: Graph
var _controller: Manager
var cfg: Dictionary
var _used := 0
var _head := 0.
var _tail := 0.
var _blink := false
var _probes := {}


func _batch(mesh: Mesh, count: int, parent: Node, custom := false) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = custom
	batch.use_colors = not custom
	batch.mesh = mesh
	batch.instance_count = count
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.custom_aabb = Visuals.CITY_BOUNDS
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return batch


func _lamp_mesh() -> Mesh:
	# Local X and Z span -1..1. Encode lamp function in the first UV.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new().get_mesh_arrays()
	for side in [-1., 1.]:
		for spec in [[0,.57,.59,-1.,.30,Color(1.,.94,.8)],
				[1,.57,.70,1.,.30,Color(1.,.012,.005)],
				[4,.34,.70,1.,.13,Color.WHITE]]:
			var offset := Vector3(side*spec[1],spec[2],spec[3]*.974)
			for i in box[Mesh.ARRAY_INDEX]:
				surface.set_uv(Vector2(spec[0],0))
				surface.set_color(spec[5])
				surface.set_normal(box[Mesh.ARRAY_NORMAL][i])
				surface.add_vertex(offset + box[Mesh.ARRAY_VERTEX][i]*Vector3(spec[4],.115,.071))
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/traffic_lamps.gdshader")
	surface.set_material(material)
	return surface.commit()


func build(graph: Graph, routes: Routes, controller: Manager, cap: int) -> void:
	_graph = graph
	_controller = controller
	cfg = controller.cfg
	if not lamps:
		signs = Node3D.new()
		add_child(signs)
		lamps = _batch(_lamp_mesh(), cap + 1, self, true)
		var amber := StandardMaterial3D.new()
		amber.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		amber.albedo_color = Color(1., .32, .01)
		var box := BoxMesh.new()
		box.material = amber
		indicators = _batch(box, 4 * cap, self)
		var plane := PlaneMesh.new()
		plane.size = Vector2.ONE
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/traffic_patch.gdshader")
		plane.material = material
		patches = _batch(plane, 8, self, true)
	for child in signs.get_children():
		child.free()
	approaches.clear()
	_phase = Vector2i(-1,-1)
	for key in routes.turns:
		var turn: Routes.Track = routes.turns[key]
		if graph.signals.has(turn.junction) and not approaches.has(key.x):
			approaches[key.x] = turn
	var housing := BoxMesh.new()
	var dark := StandardMaterial3D.new()
	dark.vertex_color_use_as_albedo = true
	housing.material = dark
	supports.clear()
	var groups := {}
	for lane in approaches:
		groups.get_or_add(controller.signal_support(lane), []).append(lane)
	var poles := _batch(housing, groups.size()*2 + approaches.size(), signs)
	var bulb := SphereMesh.new()
	bulb.radial_segments = 8
	bulb.rings = 4
	var bright := dark.duplicate() as StandardMaterial3D
	bright.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bulb.material = bright
	lenses = _batch(bulb, approaches.size()*3, signs)
	var index := 0
	for outer in groups:
		var track := routes.lanes[outer]
		var xf := track.pose(track.length)
		xf.basis = Basis.looking_at(-xf.basis.z.slide(Vector3.UP))
		var base: Vector3 = xf.origin + xf.basis.x * (graph.lanes[outer].width * .5 + .65)
		var reach := 0.
		for lane in groups[outer]:
			reach = maxf(reach, (base - routes.lanes[lane].points[-1]).dot(xf.basis.x))
		var pole := Pole.new(base, base + Vector3.UP * 5.1 - xf.basis.x * reach)
		pole.lanes = groups[outer]
		supports[outer] = pole
		for part in [[base + Vector3.UP * 2.55, Vector3(.16,5.1,.16)],
				[pole.tip + xf.basis.x * reach * .5, Vector3(reach+.16,.14,.14)]]:
			pole.put(poles, index, Transform3D(xf.basis.scaled_local(part[1]), part[0]))
			poles.set_instance_color(index, Color("535961"))
			index += 1
	var lens := 0
	for lane in approaches:
		var outer := controller.signal_support(lane)
		var pole: Pole = supports[outer]
		var track := routes.lanes[outer]
		var xf := track.pose(track.length)
		xf.basis = Basis.looking_at(-xf.basis.z.slide(Vector3.UP))
		# Project onto the arm even where adjacent stop lines are staggered.
		xf.origin = pole.base + xf.basis.x * (routes.lanes[lane].points[-1] - pole.base).dot(xf.basis.x)
		pole.put(poles, index, xf * Transform3D(Basis.from_scale(Vector3(.46,1.08,.25)), Vector3.UP * 4.56))
		poles.set_instance_color(index, Color("30333a"))
		index += 1
		for i in 3:
			pole.put(lenses, lens, xf * Transform3D(Basis.from_scale(Vector3(.26,.13,.12)),Vector3(0,4.88-.32*i,.13)))
			lens += 1
	poles.visible_instance_count = index
	lenses.visible_instance_count = lens
	supports_changed.emit()


func begin(level: float) -> void:
	_used = 0
	_lit = 0
	_head = cfg.head_gain * maxf(level, .32 if cfg.day_lights else 0.) if cfg.heads else 0.
	_tail = level * cfg.tail_gain if cfg.tails else 0.
	_blink = cfg.indicators and fposmod(_controller.time, cfg.blink) < cfg.blink*.5
	signs.visible = cfg.signals and cfg.junctions
	if not signs.visible:
		return
	var phase := Vector2i(_controller.light(true), _controller.light(false))
	if phase == _phase:
		return
	_phase = phase
	var index := 0
	for turn in approaches.values():
		var active := phase.x if turn.main_phase else phase.y
		for i in 3:
			lenses.set_instance_color(index, [Color.RED,Color.ORANGE,Color.GREEN][i] if i == active else Color("201e20"))
			index += 1


func _indicator(car) -> int:
	if not _blink:
		return 0
	if car.crashed:
		return 3
	var lane: Routes.Track = car.track
	if car.changing:
		return 1 if _graph.lanes[lane.lane].left == car.changing.lane else 2
	var target: int = lane.target
	if target < 0 and car.path.size() > 1 and lane.length - car.s < 20.:
		target = car.path[1]
	if target >= 0:
		var curve: Dictionary = _graph.connectors.get(Vector2i(lane.lane,target), {})
		match curve.get("turn"):
			"left": return 1
			"right": return 2
	return 0


func submit(car, xf: Transform3D, width: float) -> void:
	var reverse: bool = car.body != null and car.body.linear_velocity.dot(xf.basis.z) > .4
	_put(xf, width, car.half, car.braking, _indicator(car), reverse)


func _put(xf: Transform3D, width: float, half: float, brake: bool, turn: int, reverse: bool) -> void:
	var tail := _tail
	if brake and cfg.stops:
		tail = maxf(1., _tail) * cfg.stop_gain
	# Scale only the corner positions with the body. Keep lens depth at 5 cm.
	if turn:
		var edge: float = cfg.indicator_cm * .01
		var height := clampf(width * .53, 1., 1.5)
		for side in [-1, 1]:
			if (turn & (1 if side < 0 else 2)) == 0:
				continue
			for end in [-1, 1]:
				var corner := Vector3(side * width * .39, height * (.59 if end < 0 else .70), end * (half - .03))
				indicators.set_instance_transform(_lit, xf.translated_local(corner).scaled_local(Vector3(edge, edge, .05)))
				_lit += 1
	var power := Color(_head, tail, 0., 0.)
	if reverse and cfg.reverse_lights:
		power.b += 2.
	if power == Color(0,0,0,0):
		return
	lamps.set_instance_transform(_used, xf.scaled_local(Vector3(width*.5,clampf(width*.53,1.,1.5),half)))
	lamps.set_instance_custom_data(_used, power)
	_used += 1


func finish(near: Array, occupied: Node3D) -> void:
	var count := 0
	var slot := 0
	var cap := int(cfg.patch_cap) if cfg.patches and _head > 0. else 0
	if occupied is CarController and occupied.fleet_entry.has("traffic_passenger"):
		var size: Dictionary = occupied.fleet_entry.dimensions_m
		var xf := occupied.global_transform
		_put(xf, size.width, size.length*.5, occupied.brake_in > .05 or occupied.handbrake,
				0, occupied.linear_velocity.dot(xf.basis.z) > .4)
		if cap > 0:
			count += _patch(slot, count, xf, size.length*.5)
			slot += 1
	for car in near:
		if slot >= cap:
			break
		if not car.crashed and not car.barrier:
			count += _patch(slot, count, car.display(), car.half)
			slot += 1
	indicators.visible_instance_count = _lit
	lamps.visible_instance_count = _used
	patches.visible_instance_count = count


func _patch(slot: int, index: int, xf: Transform3D, half: float) -> int:
	var start := xf * Vector3(0,0,-half)
	var forward := -xf.basis.z
	var length: float = cfg.patch_length
	# Cache by slot, invalidating on changes in car, orientation or range.
	var probe: Dictionary = _probes.get(slot,{})
	if probe.is_empty() or _controller.time >= probe.until or probe.start.distance_to(start) > 1.5 or probe.dir.dot(forward) < .995 or probe.range != length:
		probe = {"start":start, "dir":forward, "until":_controller.time+.16, "range":length,
				"length":_clearance(start,forward,length)}
		_probes[slot] = probe
	length = probe.length
	if length < 1.:
		return 0
	var pose := Transform3D(xf.basis.scaled_local(Vector3(5.,1.,length)),start + forward*length*.5 + Vector3.UP*.055)
	patches.set_instance_transform(index, pose)
	patches.set_instance_custom_data(index, Color(_head,0,0,0))
	return 1


func _clearance(start: Vector3, forward: Vector3, length: float) -> float:
	var space := get_world_3d().direct_space_state
	var from := start + Vector3.UP*.42
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from,from+forward*length,1))
	if hit:
		length = maxf(0., from.distance_to(hit.position)-.35)
	for i in range(1,5):
		var p := start + forward*(length*i*.25)
		var road := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*.35,p-Vector3.UP*.35,1))
		if not road or absf(road.position.y-p.y) > .16:
			return length*(i-1)*.25
	return length


func clear() -> void:
	_probes.clear()
	if lamps:
		indicators.visible_instance_count = 0
		lamps.visible_instance_count = 0
		patches.visible_instance_count = 0
		signs.visible = false
