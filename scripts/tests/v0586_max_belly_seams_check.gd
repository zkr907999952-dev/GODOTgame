extends "res://scripts/tests/v0472_endoscope_check.gd"

func _ok(value: bool, label: String) -> void:
	if not value:
		fails += 1
		push_error("v0586 FAIL " + label)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	var rig = main.get_node("Player").get_organs()
	main.get_node("Player").get_secondary().breasts.apply_impulse(Vector3(0.13, 0.18, 0))
	await _frames(4)
	var v = rig.vulva
	var body: MeshInstance3D = v._dress_mi
	var world: PackedVector3Array = rig.posed_mesh_world(body)
	var inv: Transform3D = rig._frame.affine_inverse()
	var flap: Array = rig.posed_surfaces_world(v.flaps_mi)
	var edges := PackedVector3Array()
	for i in v._seam_pair_dress.size():
		var si: int = v._seam_pair_flap[2*i]
		var vi: int = v._seam_pair_flap[2*i+1]
		edges.append(inv * world[v._seam_pair_dress[i]])
		edges.append(inv * flap[si].verts[vi])
	_ok(edges.size() >= 64, "paired flap boundary")
	var vest: PackedVector3Array = rig.posed_mesh_world(v.vest_mi)
	var rim := PackedVector3Array()
	for e in v._rim:
		rim.append(inv * flap[e[0]].verts[e[1]])
	_ok(v._rim_s.size() == 72 and vest.size() >= 72, "vestibule first row")
	for si in flap.size():
		_ok(v.flaps_mi.get_active_material(si) == body.get_active_material(0), "shared skin shader")
	_ok(v.vest_mi.get_active_material(0).shader == preload("res://shaders/vulva_soft.gdshader"), "fixed vestibule")

	# 同一表面。找跨越乳房权重边界的实际三角形边，不把权重区整体移动当作开缝。
	var a := body.mesh.surface_get_arrays(0)
	var breast := {}
	for i in world.size():
		var p: Vector3 = inv * world[i]
		if p.y < 0.10 or p.y > 0.17 or absf(p.x) > 0.16:
			continue
		for j in range(i*4, i*4+4):
			if a[Mesh.ARRAY_WEIGHTS][j] > 0.01 and "Breast" in body.skin.get_bind_name(a[Mesh.ARRAY_BONES][j]):
				breast[i] = true
				break
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var chest := PackedVector3Array()
	var pelvis := PackedVector3Array()
	var sides := {}
	for k in idx.size():
		var i := idx[k]
		var j := idx[k-2 if k%3 == 2 else k+1]
		var p := inv * world[i]
		var q := inv * world[j]
		if p.distance_to(q) < 0.0001:
			continue
		if breast.has(i) != breast.has(j) and maxf(p.y,q.y) < 0.16:
			chest.append(p)
			chest.append(q)
			sides[signf(p.x)] = true
		if p.y < -0.16 and absf(p.x) < 0.04:
			pelvis.append(p)
			pelvis.append(q)
	_ok(sides.has(-1.0) and sides.has(1.0) and not pelvis.is_empty(), "bilateral and pelvic edges")
	var shader := FileAccess.get_file_as_string("res://shaders/organ_common_extra.gdshaderinc")
	_ok(shader.contains("0.065 * f * belly_g.z * smoothstep(-0.09, -0.03, d.y) * smoothstep(0.09, 0.135, abs(l.y))")
		and shader.contains("u.y * axx > shift * abs(u.x)")
		and shader.contains("smoothstep(-0.170, -0.140, l.y) * belly_low_mask"), "shader ray and skin transition")
	var samples := PackedVector3Array()
	for p in chest + pelvis + edges + rim:
		samples.append(rig._frame * p)
	for mm in range(-210, 207):
		var y := mm * 0.001
		samples.append(rig._frame * Vector3(0, y, rig._profile_at(y).y))
	var batch_error := 0.0
	var gap := 0.0
	var inner := 0.0
	var stretch := Vector2.ZERO
	for step in 21:
		rig.belly_ratio = step / 20.0
		rig._push_belly_uniforms()
		var param: Dictionary = rig._belly_params
		var mat: ShaderMaterial = body.get_active_material(0)
		_ok(mat.get_shader_parameter("belly_a") == Vector4(param.cz,param.cy,param.ry_up,param.ry_lo), "GPU radii")
		_ok(mat.get_shader_parameter("belly_b") == Vector4(param.rx,param.rz_f,param.rz_b,param.skin_on), "GPU axes")
		for i in range(0, edges.size(), 2):
			gap = maxf(gap, _move(rig, edges[i]).distance_to(_move(rig, edges[i+1])))
		for i in v._rim_s.size():
			var s: Array = v._rim_s[i]
			var r := _move(rig, rim[s[0]]).lerp(_move(rig, rim[s[1]]), s[2])
			inner = maxf(inner, r.distance_to(inv * vest[i]))
		stretch.x = maxf(stretch.x, _stretch(rig, chest))
		stretch.y = maxf(stretch.y, _stretch(rig, pelvis))
		var moved: PackedVector3Array = rig.belly_skin_displace_world(samples)
		if step == 0:
			_ok(moved == samples, "rest unchanged")
		for i in samples.size():
			batch_error = maxf(batch_error, moved[i].distance_to(samples[i] + rig.belly_skin_offset_world(samples[i])))
	print("outer/inner gaps m ", gap, " / ", inner, " max edge ratios ", stretch, " batch error ", batch_error)
	_ok(gap < 0.00001 and inner < 0.00001, "paired skin/flap and flap/vestibule gaps")
	_ok(stretch.x < 3 and stretch.y < 8, "no radial splitting across adjacent vertices")
	_ok(batch_error < 0.000002, "matching pick surface")
	var cy: float = rig._belly_params.cy
	var peak := _front(rig, cy)
	_ok(peak > 0.18 and _front(rig, cy+0.10) > peak*0.84, "full upper shoulder")
	_ok(_front(rig, cy-0.10) > peak*0.86 and _front(rig, cy-0.13) > peak*0.77, "full lower shoulder")
	# 满量时从内部沿斜射线求交，检查前后半椭圆和侧面交界。
	var b: Dictionary = rig._belly_params
	for y in [-0.135, 0.135]:
		var f: float = rig._belly_f(y)
		for dz in [-0.055, -0.04, -0.03, 0.01]:
			var q := _move(rig, Vector3(0.045, y, b.cz + dz))
			var rz: float = b.rz_f if q.z > b.cz else b.rz_b
			var radius := Vector2(q.x / b.rx, (q.z - b.cz) / rz).length()
			_ok(absf(radius - f) < 0.00001, "same ellipse along oblique ray")
	print("v0586_max_belly_seams_check: fails=", fails)
	quit(int(fails > 0))


func _move(rig, p: Vector3) -> Vector3:
	return p + rig.belly_skin_offset_ab(p)


func _stretch(rig, pts: PackedVector3Array) -> float:
	var result := 0.0
	for i in range(0, pts.size(), 2):
		var a := pts[i]
		var b := pts[i+1]
		result = maxf(result, _move(rig,a).distance_to(_move(rig,b)) / a.distance_to(b))
	return result


func _front(rig, y: float) -> float:
	var z: Dictionary = rig.belly_front_z(y)
	return z.now - z.rest
