extends SceneTree

const Rope := preload("res://scripts/surgery/gut_rope.gd")
const OrganShader := preload("res://shaders/organ.gdshader")
const DT := 1.0 / 60.0
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)


func _rope() -> Rope:
	var r := Rope.new()
	root.add_child(r)
	r.gravity = Vector3.ZERO
	r.fed_len = 0.24
	r.seg = 0.0201
	r.anchor_a = Vector3.LEFT * 0.12
	r.anchor_b = -r.anchor_a
	r.exit_a = Vector3.LEFT * 0.08
	r.exit_b = -r.exit_a
	return r


func _test_organ(profile: String, source: ShaderMaterial) -> void:
	var r := _rope()
	r.apply_profile({"profile": profile})
	var mat := source.duplicate() as ShaderMaterial
	r.use_organ_material(mat)
	r.step(DT)
	var base: Color = source.get_shader_parameter("base_color")
	var mesh := r.mesh
	PerfMetrics.reset()
	r.hold_index = r.point_count() / 2
	r.hold_pos = r.points()[r.hold_index]
	var last := base
	for tension in [0.2, 0.5, 0.9]:
		r._pull_tension = tension
		for frame in 60:
			r.step(DT)
		var c: Color = mat.get_shader_parameter("base_color")
		_check(c.r > last.r and c.g > last.g and c.b > last.b, profile + " monotonic lightening")
		_check(c.b > c.g and c.g > c.r, profile + " reduced red dominance")
		last = c

	r.hold_index = -1
	_check(r.get_pull_tension() == 0.0, profile + " release clears D1 tension")
	var wet: float = mat.get_shader_parameter("wet")
	var rough: float = mat.get_shader_parameter("roughness")
	_check(wet >= 0.44 and wet <= 0.48 and rough >= 0.43 and rough <= 0.45, profile + " wet and roughness bounds")
	var effective := rough * (1.0 - wet * 0.28)
	_check(effective >= 0.37 and effective <= 0.40, profile + " effective roughness")
	var pulse: float = mat.get_shader_parameter("vessel_amp")
	var lo := pulse
	var hi := pulse
	var smooth := true
	for frame in 240:
		r.step(DT)
		var c: Color = mat.get_shader_parameter("base_color")
		var next: float = mat.get_shader_parameter("vessel_amp")
		smooth = smooth and c.b <= last.b and last.b - c.b < 0.015
		smooth = smooth and absf(next - pulse) < 0.0016
		if frame == 0:
			_check(c.b < last.b and c.b > base.b, profile + " release starts gradually")
		last = c
		pulse = next
		lo = minf(lo, pulse)
		hi = maxf(hi, pulse)
	_check(smooth and absf(last.b - base.b) < 0.001, profile + " smooth recovery and pulse")
	_check(lo >= 0.00799 and hi <= 0.03201 and hi - lo > 0.021, profile + " bounded pulse")
	_check(source.get_shader_parameter("base_color") == base and source.get_shader_parameter("wet") == 0.35,
		profile + " body material isolated")
	var metrics := PerfMetrics.snapshot()
	var mesh_stats: Dictionary = metrics.mesh.gut_rope
	print(profile, " rebuilds=", mesh_stats.rebuilds, " vessel=", lo, "..", hi, " effective_roughness=", effective)
	_check(mesh_stats == {"rebuilds": 0, "new_meshes": 0, "clears": 0, "surface_adds": 0}
		and metrics.timings.gut_rope.calls > 0 and r.mesh == mesh and r.mesh.get_surface_count() == 1,
		profile + " fixed topology")
	r.free()


func _test_local_strain() -> void:
	var r := _rope()
	r._init_chain()
	var mat := r.material_override as StandardMaterial3D
	var base := mat.albedo_color
	var rest := r.segment_rest()
	r.hold_index = r.point_count() / 2
	for i in r.point_count():
		r._p[i] = Vector3.RIGHT * i * rest
	for frame in 40:
		r._update_tissue_visual(DT)
	_check(mat.albedo_color == base, "no blanch at rest length")
	r._p[r.hold_index] += Vector3.RIGHT * rest * 0.05
	for frame in 40:
		r._update_tissue_visual(DT)
	_check(r.get_pull_tension() == 0.0 and mat.albedo_color.b > base.b, "one stretched segment blanches with zero D1 tension")
	_check(mat.roughness >= 0.374 and mat.roughness <= 0.386 and is_equal_approx(mat.metallic_specular, 0.45),
		"standard wet highlight bounds")
	r.free()

	var open := _rope()
	open.apply_profile({"open_chain": true, "profile": "adnexa"})
	var original := open.material_override as StandardMaterial3D
	open.step(DT)
	_check(is_equal_approx(original.roughness, 0.32), "open chain keeps original roughness")
	open.free()


func _run() -> void:
	var source := ShaderMaterial.new()
	source.shader = OrganShader
	source.set_shader_parameter("base_color", Color.WHITE)
	source.set_shader_parameter("wet", 0.35)
	PerfMetrics.set_enabled(true)
	_test_organ("small", source)
	_test_organ("colon", source)
	_test_local_strain()
	PerfMetrics.set_enabled(false)
	print("v0578_gut_wet_tension_visual_check: fails=", fails)
	quit(1 if fails else 0)
