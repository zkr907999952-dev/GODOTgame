extends "res://scripts/tests/v0409b_check.gd"
## 0.4.19：扩张器撑开阴道和阴唇 / 外阴皮肤，体表不再挡住开口，能沿通道看到内壁和宫颈。
##   godot --headless --path . -s res://scripts/tests/v0433_check.gd
##   截图：LIBGL_ALWAYS_SOFTWARE=1 xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --path . --rendering-method gl_compatibility --rendering-driver opengl3 \
##     -s res://scripts/tests/v0433_check.gd

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	if not await _enter_bed():
		print("v0433_check: fails=", fails)
		quit(1)
		return
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	s.call("set_tool", "speculum")
	if s.has_method("debug_finish_speculum_anim"):
		s.call("debug_finish_speculum_anim")
	await _frames(4)
	s.call("set_speculum_angle", 0.0)
	await _frames(3)
	var rig: Node = _rig()
	_ok(rig != null and bool(s.call("is_speculum_inserted")), "speculum is inserted closed")
	if rig == null:
		print("v0433_check: fails=", fails)
		quit(1)
		return
	var spread0 := float(rig.call("vulva_spread"))
	_ok(spread0 >= 0.40, "closed speculum already spreads the labia (spread=%.2f)" % spread0)
	var ext0 := Vector2.ZERO
	if rig.vulva and rig.vulva.has_method("introitus_half_extents"):
		ext0 = rig.vulva.call("introitus_half_extents")
		_ok(ext0.x >= 0.014 and ext0.y >= 0.011, "introitus fits closed blades (hx=%.1f hy=%.1f mm)" % [ext0.x * 1000.0, ext0.y * 1000.0])
	s.call("set_speculum_angle", 24.0)
	await _frames(5)
	var spread1 := float(rig.call("vulva_spread"))
	_ok(spread1 >= 0.70 and spread1 >= spread0 - 0.02, "opened blades spread the labia (closed=%.2f open=%.2f)" % [spread0, spread1])
	var ext1 := Vector2.ZERO
	if rig.vulva and rig.vulva.has_method("introitus_half_extents"):
		ext1 = rig.vulva.call("introitus_half_extents")
		_ok(ext1.y > ext0.y + 0.004, "introitus height follows the blades (hy %.1f -> %.1f mm)" % [ext0.y * 1000.0, ext1.y * 1000.0])
	var cover := 0
	if rig.vulva and rig.vulva.has_method("cover_verts_in_opening"):
		cover = int(rig.vulva.call("cover_verts_in_opening", 0.55))
	_ok(cover == 0, "no vulva/body-skin verts cover the dilated opening (n=%d)" % cover)
	var canal: Dictionary = rig.call("vagina_canal")
	_ok(not canal.is_empty(), "vagina canal is available")
	var opening: Vector3 = canal.get("opening_world", Vector3.ZERO)
	var cervix: Vector3 = canal.get("cervix_world", Vector3.ZERO)
	var ax: Vector3 = cervix - opening
	_ok(ax.length() > 0.04, "cervix sits at the far end of the canal (%.1f mm)" % (ax.length() * 1000.0))
	if ax.length_squared() > 1e-8:
		ax = ax.normalized()
	var up := Vector3.UP
	var up_ab = canal.get("up_ab", Vector3.ZERO)
	if up_ab is Vector3 and (up_ab as Vector3).length_squared() > 1e-8 and rig.has_method("abdomen_frame"):
		var fr: Transform3D = rig.call("abdomen_frame")
		up = (fr.basis * (up_ab as Vector3)).normalized()
	if up.length_squared() < 1e-8 or absf(up.dot(ax)) > 0.9:
		up = Vector3.UP
		if absf(up.dot(ax)) > 0.9:
			up = Vector3.FORWARD
	up = (up - ax * up.dot(ax)).normalized()
	var lumen := _lumen_cover(rig, canal)
	_ok(lumen == 0, "dilated canal lumen is clear to the cervix (n=%d)" % lumen)
	var n: Node3D = s.call("speculum_node")
	var lit := false
	if n:
		var L := n.get_node_or_null("CanalLight") as Light3D
		lit = L != null and L.visible and L.light_energy > 0.10 and L.light_energy < 0.36
	_ok(lit, "speculum shines a light down the canal")
	await _maybe_capture(opening, cervix, ax, up)
	print("v0433 spread %.2f -> %.2f, extents hy %.1f -> %.1f mm, cover=%d lumen=%d, canal %.1f mm" % [spread0, spread1, ext0.y * 1000.0, ext1.y * 1000.0, cover, lumen, opening.distance_to(cervix) * 1000.0])
	print("v0433_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _lumen_cover(rig: Node, canal: Dictionary) -> int:
	if rig == null or not rig.has_method("speculum_offset_ab") or not rig.has_method("abdomen_frame"):
		return 0
	var fr: Transform3D = rig.call("abdomen_frame")
	var o_ab: Vector3 = canal.get("opening_ab", Vector3.ZERO)
	var ax_ab: Vector3 = canal.get("axis_ab", Vector3.ZERO)
	if ax_ab.length_squared() < 1e-8:
		return 0
	ax_ab = ax_ab.normalized()
	var clear_r := 0.008
	if rig.vulva and rig.vulva.has_method("introitus_half_extents"):
		var ext: Vector2 = rig.vulva.call("introitus_half_extents")
		clear_r = minf(ext.x, ext.y) * 0.50
	var n := 0
	for mi in rig.get("organ_meshes"):
		if mi == null or not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
			continue
		var kind := str((mi as MeshInstance3D).get_meta("organ_kind", ""))
		if kind == "colon" or kind == "small_intestine" or kind == "tube" or kind == "ovary":
			continue
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for sidx in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(sidx)
			if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
				continue
			var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			# 器官网格是绑定空间，与腹部局部（相对肚脐）一致。
			for p in pos:
				var p_ab: Vector3 = p - (rig.get("_navel_rest") as Vector3)
				p_ab += rig.call("speculum_offset_ab", p_ab)
				var r := p_ab - o_ab
				var along := r.dot(ax_ab)
				if along < -0.030 or along > 0.040:
					continue
				if (r - ax_ab * along).length() < clear_r:
					n += 1
	return n


func _maybe_capture(opening: Vector3, cervix: Vector3, axis: Vector3, up: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		print("v0433: skip capture (headless)")
		return
	var outd := OS.get_environment("VIEW_OUT")
	if outd == "":
		outd = "/workspace/projects/shots/v0433"
	DirAccess.make_dir_recursive_absolute(outd)
	if hud:
		hud.visible = false
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.current = true
	cam.near = 0.008
	cam.far = 2.0
	cam.fov = 40.0
	var focus := opening.lerp(cervix, 0.18)
	cam.global_position = opening - axis * 0.16
	if up.length_squared() < 1e-8:
		up = Vector3.UP
	cam.look_at(focus, up)
	await _frames(4)
	var tex: ViewportTexture = root.get_texture()
	if tex == null:
		print("v0433: no viewport texture")
		return
	var img: Image = tex.get_image()
	if img == null:
		print("v0433: no image")
		return
	var path := outd.path_join("introitus_front.png")
	img.save_png(path)
	print("CAPTURE %s %dx%d" % [path, img.get_width(), img.get_height()])
