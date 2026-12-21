extends "res://scripts/tests/v0472_endoscope_check.gd"
const Rig := preload("res://scripts/organs/organ_rig.gd")


func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		push_error("v0579 FAIL " + m)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	var rig = main.get_node("Player").get_organs()
	var gp = rig.gut_physics()
	gp.reset()
	Rig.belly_test_ratio = 0.0
	rig.belly_snap()
	rig.refresh_gut_clamp()
	var env = rig.belly_envelope()
	var rest: float = env.sample(2, 0).y
	var radii: PackedFloat32Array = env._radii.duplicate()
	_ok(env.route_count > 0 and is_finite(env.min_gap), "route samples")
	_ok(env.HEIGHTS.size() >= 3 and env.AZ >= 8, "coverage")
	var last := PackedFloat32Array()
	last.resize(env.SIZE)
	for index in 21:
		var ratio := index * 0.05
		Rig.belly_test_ratio = ratio
		rig.belly_snap()
		env = rig.belly_envelope()
		for h in env.HEIGHTS.size():
			for a in env.AZ:
				var s: Vector4 = env.sample(h, a)
				var j: int = h * env.AZ + a
				var radius: float = env.local_radius(h, a)
				_ok(s.is_finite() and s.x >= s.y + env.WALL - 1e-6 and s.y > 0, "wall %s" % j)
				_ok(is_equal_approx(s.z, s.y - radius - env.MARGIN), "deductions")
				if a <= env.AZ / 4 or a >= 3 * env.AZ / 4:
					_ok(s.y >= last[j] - 0.0001, "ratio %s cell %s %s -> %s" % [ratio, j, last[j], s.y])
				last[j] = s.y
				var q: Vector4 = env.target(h, a)
				if a == 8:
					_ok(q.z >= rig._profile_at(q.y).z + 0.035 + radius + env.MARGIN - 1e-6, "spine")
				if a == 0 and ratio == 0:
					_ok(is_equal_approx(q.z + radius + env.MARGIN + env.WALL, rig._profile_at(q.y).y), "rest front")
				_ok(q.y <= env.TOP and q.is_finite(), "top")
				if q.w > 0:
					_ok(absf(env.clearance(Vector3(q.x,q.y,q.z),radius)) < 0.0001, "target %s" % j)
	_ok(env.clearance(Vector3(0, env.TOP, 0)) < 0, "diaphragm")
	Rig.belly_test_ratio = 0.0
	gp.cavity_gas_ml = 1200
	gp.cavity_fluid_ml = 900
	rig.belly_snap()
	rig.refresh_gut_clamp()
	env = rig.belly_envelope()
	_ok(env.cavity_ml == Vector2(1200,900) and env.lumen_ml == Vector2.ZERO, "free volumes")
	_ok(env.sample(2,0).y > rest and env._radii == radii, "free volume moves skin only")
	var count: int = env.builds
	for i in 5:
		rig.belly_snap()
		rig.refresh_gut_clamp()
		_ok(is_same(env, rig.belly_envelope()) and count == env.builds and env._skin.size() == env.SIZE and env._radii.size() == radii.size(), "reuse")
	# 注入夹紧后的非零需求，验证只改变压力时也能刷新原节点半径。
	var node := 0
	for i in radii.size():
		if radii[i] > radii[node]:
			node = i
	var old: float = rig._gc_demand[node]
	rig._gc_demand[node] = 0.2
	env.pressure_dirty = true
	env = rig.belly_envelope()
	_ok(env.builds == count + 1 and is_equal_approx(env._radii[node], radii[node] * 1.2), "pressure only")
	rig._gc_demand[node] = old
	rig.refresh_gut_clamp()
	rig.set_uterus_balloon(800, Vector3(0,-0.08,-0.06), Vector3(0,-0.12,-0.07))
	rig.belly_snap()
	env = rig.belly_envelope()
	var c: Vector3 = rig.uterus_inflate_params().c1
	_ok(env.uterus_excluded(c) and env.clearance(c) < 0, "uterus")
	print("v0579_belly_envelope_sampler_check: fails=", fails)
	quit(int(fails > 0))
