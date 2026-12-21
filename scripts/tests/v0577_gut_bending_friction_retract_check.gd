extends SceneTree

const Rope := preload("res://scripts/surgery/gut_rope.gd")
const DT := 1.0 / 60.0
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)


func _friction(r: Rope) -> void:
	for hz in [30, 60, 120]:
		var dt: float = 1.0 / hz
		var slow := Vector3(0.01, 0.02, 0) * dt
		var fast := Vector3.RIGHT * 0.4 * dt
		var stuck := r._exit_friction(slow, Vector3.RIGHT, dt, 1.0)
		_check(absf(stuck.x) < 1e-8 and stuck.y == slow.y, "static tangent only")
		var slide := r._exit_friction(fast, Vector3.RIGHT, dt, 1.0)
		_check(slide.x > 0 and slide.x < fast.x, "sliding")
		_check(is_equal_approx(pow(slide.x / fast.x, hz / 10), exp(-1.8)), "drag per second")


# 无重力、等节距直链，隔离出口处单点的切向扰动。
func _perturb(speed: float) -> float:
	var r := Rope.new()
	root.add_child(r)
	r.gravity = Vector3.ZERO
	r.fed_len = 0.24
	r.seg = 0.0201
	r.anchor_a = Vector3.LEFT * 0.12
	r.anchor_b = -r.anchor_a
	r.exit_a = Vector3.LEFT * 0.08
	r.exit_b = -r.exit_a
	r._init_chain()
	var i := r.k_in + 1
	var start := r._p[i]
	r._q[i] -= Vector3.RIGHT * speed * DT
	r.step(DT)
	var slide := r._p[i].x - start.x
	r.free()
	return slide


func _ellipse(r: Rope) -> void:
	var tube := r._tube
	var pts := r.points()
	for side in 2:
		var last := 1.0
		for gap in 6:
			var i := r.k_in + gap
			if side:
				i = pts.size() - 1 - i
			var offset := i * (Rope.SIDES + 1) * tube.vs
			var a := 0.0
			var b := 0.0
			for k in Rope.SIDES:
				var p := Vector3(tube.vertices.decode_float(offset), tube.vertices.decode_float(offset + 4), tube.vertices.decode_float(offset + 8))
				var dist := p.distance_to(pts[i])
				if k == 0:
					a = dist
				b = maxf(b, dist)
				offset += tube.vs
			var diff := (b - a) / r._base_rad(i, pts.size())
			if gap == 0:
				_check(diff > 0.25, "compressed exit")
			else:
				_check(diff <= last + 0.0001 and last - diff < 0.11, "smooth transition")
			if gap >= 4:
				_check(absf(diff) < 0.0001, "round outside")
			last = diff


func _release(r: Rope) -> void:
	r.hold_index = -1
	var angle := 0.0
	var stretch := 0.0
	var motion := 0.0
	for frame in 240:
		var before := r.points()
		r.step(DT)
		var pts := r.points()
		var outside := r.outside_range()
		for i in range(outside.x, outside.y + 1):
			var a := pts[i] - pts[i - 1]
			var b := pts[i + 1] - pts[i]
			stretch = maxf(stretch, maxf(a.length(), b.length()) / r.segment_rest())
			if frame >= 180:
				angle = maxf(angle, rad_to_deg(a.angle_to(b)))
				motion = maxf(motion, pts[i].distance_to(before[i]))
	print("release angle=", angle, " stretch=", stretch, " motion=", motion)
	_check(angle < 105, "rounded bends")
	_check(stretch <= Rope.MAX_STRETCH + 0.00001, "stretch cap")
	_check(motion < 0.0001, "settled")


func _retract(r: Rope) -> void:
	var distance := r.fed_len - Rope.RETRACT_END_LEN
	r.start_retract()
	for i in 60:
		var before := r.fed_len
		r.step(DT)
		var rate := (before - r.fed_len) / (distance * DT)
		_check(rate > 0 and rate <= 1.501, "continuous return")
		if i == 0 or i == 59:
			_check(rate < 0.1, "soft endpoints")
		if i == 30:
			_check(rate > 1.4, "fast middle")
		_check(r.retract_done() == (i == 59), "completion time")
	_check(is_equal_approx(r.fed_len, Rope.RETRACT_END_LEN), "end length")


func _run() -> void:
	var r := Rope.new()
	root.add_child(r)
	r.anchor_a = Vector3.LEFT * 0.022
	r.anchor_b = Vector3.RIGHT * 0.022
	r.exit_a = r.anchor_a + Vector3.DOWN * 0.024
	r.exit_b = r.anchor_b + Vector3.DOWN * 0.024
	r.step(DT)
	_friction(r)
	var slide := _perturb(0.4)
	print("slide=", slide)
	_check(absf(_perturb(0.01)) < 1e-7, "static exit point")
	_check(slide > 0.000001 and slide < 0.4 * DT, "moving exit point")
	var original := r.mesh
	PerfMetrics.set_enabled(true)
	PerfMetrics.reset()
	r.hold_index = r.point_count() / 2
	r.forceps_target(Vector3(0.08, -0.18, 0.03))
	for i in 45:
		r.step(DT)
	_check(r.point_count() >= 17, "pull grew loop")
	_ellipse(r)
	_release(r)
	_retract(r)
	var counts: Dictionary = PerfMetrics.snapshot().mesh.gut_rope
	print("mesh ", counts)
	_check(r.mesh == original and counts.rebuilds == 0 and counts.surface_adds == 0 and counts.new_meshes == 0, "fixed mesh")
	PerfMetrics.set_enabled(false)
	r.free()
	print("v0577_gut_bending_friction_retract_check: fails=", fails)
	quit(1 if fails else 0)
