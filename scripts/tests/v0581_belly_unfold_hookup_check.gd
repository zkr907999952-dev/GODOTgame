extends "res://scripts/tests/v0472_endoscope_check.gd"
const Rig := preload("res://scripts/organs/organ_rig.gd")
const Rope := preload("res://scripts/surgery/gut_rope.gd")


# 独立复刻 GPU 纹素中心与线性过滤，避免拿 CPU 路线和自身比较。
func _gpu(s, kind: String, a: float) -> Vector3:
	if not s.strips.has(kind):
		return Vector3.ZERO
	var img: Image = s.strips[kind].image
	var x := clampf(a, 0, 1) * 1023
	var c := img.get_pixel(floori(x), 0).lerp(img.get_pixel(ceili(x), 0), x-floorf(x))
	return Vector3(c.r, c.g, c.b)


func _run() -> void:
	for name in ["organ", "gut_route", "section_cut", "section_cap"]:
		var shader: Shader = load("res://shaders/%s.gdshader" % name)
		var found := false
		for param in shader.get_shader_uniform_list():
			if param.name == "gut_unfold_tex":
				found = true
		_ok(found, name + " unfold uniform")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	var rig = player.call("get_organs")
	var gp = rig.gut_physics()
	gp.reset()
	var route = rig.gut_route()
	var s = rig.gut_unfold_solver()
	em = player.call("get_endoscope")
	_ok(em.enter("anus"), "scope")
	await _frames(4)
	main.process_mode = Node.PROCESS_MODE_DISABLED
	var meshes := []
	for mi in rig.organ_meshes:
		meshes.append(mi.mesh)
	var arc: float = route.S[400]
	var sid: int = rig.gut_segments().id_at_arc(arc)
	_ok(gp.place_balloon(sid, arc, 0.0), "balloon")
	var anchor: int = rig.register_gut_anchor("stump", arc)
	var rim: int = rig.register_gut_anchor("rim", route.S[780], 0.7)
	var mat: ShaderMaterial = route._src.small_intestine.material_override
	_ok(mat.get_shader_parameter("gut_unfold_tex") == s.strips.small_intestine.texture, "texture binding")
	var rope := Rope.new()
	rope.use_organ_material(mat.duplicate())
	_ok(rope.material_override.get_shader_parameter("gut_unfold_tex") == null, "rope")
	rope.free()
	for b in [0.0, 1.0]:
		Rig.belly_test_ratio = b
		rig.belly_snap()
		var expected: PackedVector3Array = route._skin_points()
		var posed: PackedVector3Array = route.posed_points()
		var err := 0.0
		for i in posed.size():
			var l: Vector3 = rig._frame.affine_inverse() * expected[i]
			var p: Vector3 = l + rig.belly_gut_offset_ab(l)
			expected[i] = rig._frame * (p + rig.uterus_gut_push_ab(p) + _gpu(s, route.K[i], route.A[i]))
			err = maxf(err, expected[i].distance_to(posed[i]))
		var bake := 0.0
		for kind in s.strips:
			for x in 1024:
				var a := x / 1023.0
				var target: Vector3 = s.offset_along(kind, a)
				if kind == "colon" and a < route.A[783]:
					# 入口共用首点，包括覆盖 A 的两个相邻纹素。
					var t := 0.0 if x <= ceili(route.A[778]*1023) else inverse_lerp(route.A[778],route.A[783],a)
					target = s.offset_at(778).lerp(s.offset_at(783),t)
				bake = maxf(bake, _gpu(s, kind, a).distance_to(target))
		rig._sync_gut_balloons()
		var ball: float = expected[400].distance_to(rig._balloon_nodes[sid].global_position)
		var stump: float = expected[400].distance_to(rig.sample_gut_anchor(anchor, 1.0/60).center)
		var rim_err := expected[780].distance_to(rig.sample_gut_anchor(rim, 1.0/60).center)
		var path = em.path
		path.invalidate_pose()
		var scope := 0.0
		var pts: PackedVector3Array = path.posed()
		for k in path.idx.size():
			scope = maxf(scope, pts[k+2].distance_to(expected[path.idx[k]]))
		var j: int = path.idx.size() / 2 + 2
		em.depth = path.S[j]
		em.depth_goal = em.depth
		em._update(0.0)
		var cam: Vector3 = em.probe_camera().global_position
		var cs: float = em.camera_s()
		var k: int = path._seg_index(cs)
		var center := expected[path.RI[k]].lerp(expected[path.RI[k+1]], path._fraction(k,cs))
		var lens := cam.distance_to(center + em.view_dir() * em.LENS_OFFSET)
		var aim: Dictionary = em.wall_aim()
		var h: int = em._aim_i
		var foot := expected[path.RI[h]].lerp(expected[path.RI[h+1]], path._fraction(h,em._aim_s))
		var wall := foot.distance_to(aim.pos - aim.radial * em._aim_radius)
		print("wall/rim mm=", wall*1000, " ", rim_err*1000)
		_ok(wall < 0.0001 and rim_err < 0.00001, "wall aim and rim")
		print("b=", b, " max mm bake/route/scope/lens/ball/stump ", Vector3(bake,err,scope)*1000, " ", Vector3(lens,ball,stump)*1000, " aim sid=", aim.sid)
		_ok(bake < 0.0001 and err < 0.00001 and scope < 0.00001 and lens < 0.00001 and aim.sid >= 0 and ball < 0.00001 and stump < 0.00001, "parity")
	var a0: float = route.A[778]
	var jump := _gpu(s,"colon",a0-0.000001).distance_to(_gpu(s,"colon",a0+0.000001))
	print("colon A=",a0," jump mm=",jump*1000)
	_ok(jump < 0.00001 and _gpu(s,"colon",a0).distance_to(s.offset_at(778)) < 0.0002, "duplicate A")
	var uploads: int = s.uploads
	var builds: int = s.builds
	rig.gut_unfold_solver()
	Rig.belly_test_ratio = 0.999999
	rig.belly_snap()
	_ok(s.builds > builds and s.uploads == uploads, "jitter")
	Rig.belly_test_ratio = 0.5
	rig.belly_snap()
	print("uploads ",uploads," -> ",s.uploads)
	_ok(s.uploads > uploads, "changed")
	Rig.belly_test_ratio = 0.0
	rig.belly_snap()
	Rig.belly_test_ratio = 0.001
	rig.belly_snap()
	var rectum := 0.0
	for i in route.P.size():
		if route.SEG[i] == "rectum":
			rectum = maxf(rectum, s.offset_at(i).length())
	var rebuilds := 0
	for i in meshes.size():
		if meshes[i] != rig.organ_meshes[i].mesh:
			rebuilds += 1
	print("rectum onset mm=",rectum*1000," rebuilds=",rebuilds)
	_ok(rectum > 0 and rectum < 0.0002 and rebuilds == 0, "onset and topology")
	em.exit()
	Rig.belly_test_ratio = 0.0
	main.queue_free()
	await _frames(3)
	print("v0581_belly_unfold_hookup_check: fails=", fails)
	quit(int(fails > 0))
