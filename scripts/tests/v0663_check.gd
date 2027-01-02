extends SceneTree
## GB-215: isolate the additive beam pass against black for an OpenGL smoke test.

func _initialize():
	run.call_deferred()


func run():
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/underwater_beams.gdshader")
	var fails := int(mat.shader.get_shader_uniform_list().is_empty())
	if DisplayServer.get_name() != "headless":
		var cam := Camera3D.new()
		cam.environment = Environment.new()
		cam.environment.background_mode = Environment.BG_COLOR
		cam.environment.background_color = Color.BLACK
		root.add_child(cam)
		var rays := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = QuadMesh.new()
		mm.instance_count = 49
		mm.custom_aabb = AABB(Vector3(-40,-40,-40),Vector3(80,80,80))
		rays.multimesh = mm
		rays.material_override = mat
		root.add_child(rays)
		mat.set_shader_parameter("surface_y",8.)
		mat.set_shader_parameter("to_sun",Vector3.UP)
		for strength in [1.,0.]:
			mat.set_shader_parameter("shaft_strength",strength)
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			var lit := 0
			for x in frame.get_width():
				if frame.get_pixel(x,frame.get_height()/2).b > .05:
					lit += 1
			if (lit>0) != (strength>0.):
				print("FAIL beam pixels ",lit," at strength ",strength)
				fails += 1
	print("v0663_check: fails=",fails)
	quit(int(fails>0))
