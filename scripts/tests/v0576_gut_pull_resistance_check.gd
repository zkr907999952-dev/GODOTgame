extends SceneTree

const Rope := preload("res://scripts/surgery/gut_rope.gd")
const Surgery := preload("res://scripts/surgery/surgery_system.gd")
var fails := 0
var surgery := Surgery.new()


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)


func _rope(colon := false) -> Rope:
	var r := Rope.new()
	if colon:
		r.apply_profile({"profile": "colon", "seg": Surgery.COLON_SEG, "max_pts": Surgery.COLON_MAX_PTS,
			"mes_every": Surgery.COLON_MES_EVERY, "radius": Surgery.COLON_RADIUS, "damp": Surgery.COLON_DAMP})
	r.max_len = Surgery.COLON_PULL_MAX if colon else Surgery.GUT_PULL_MAX
	r.fed_len = 0.06
	r.mes_anchors = PackedVector3Array([Vector3.LEFT * 0.02, Vector3.RIGHT * 0.02])
	root.add_child(r)
	r.step(1.0 / 60)
	r.hold_index = r.point_count() / 2
	return r


func _distance(hz: int) -> float:
	var r := _rope()
	surgery._forceps_hold(r, Vector3.UP)
	for i in hz / 2:
		r.step(1.0 / hz)
	var fed := r.fed_len
	r.free()
	return fed


func _exercise(r: Rope) -> void:
	var original := r.mesh
	var dt := 1.0 / 60
	for i in 30:
		surgery._forceps_hold(r, Vector3.UP * (0.03 + 0.001 * i))
		r.step(dt)
	_check(r.fed_len >= 0.118 and r.fed_len < 0.18, "slow pull")
	var before := r.fed_len
	for i in 10:
		surgery._forceps_hold(r, Vector3.UP * 2.0)
	r.step(dt)
	var first := r.fed_len - before
	_check(first > 0.0 and first <= Rope.FEED_SPEED * dt, "one feed budget per step")
	before = r.fed_len
	surgery._forceps_hold(r, Vector3.UP, true, 0.15)
	_check(is_equal_approx(r.hold_pos.length(), 0.15), "T-11 reach_min")
	r.step(dt)
	_check(r.fed_len == before, "no_feed cancels pending feed")
	surgery._forceps_hold(r, Vector3.UP * 2.0)
	var late := 0.0
	var stable := true
	for i in 180:
		before = r.fed_len
		r.step(dt)
		if before < r.max_len * 0.8:
			late = r.fed_len - before
		stable = stable and r.hold_pos.is_finite() and r.fed_len <= r.max_len and r.fed_len >= before
	_check(stable and r.fed_len == r.max_len and r.hold_pos.length() <= r.max_len * 0.5, "hard stop")
	_check(late > 0.0 and late < first * 0.8, "progressively slower feed")
	_check(is_equal_approx(r.get_pull_tension(), 1.0), "normalized tension at cap")
	_check(r.mesentery_count >= 2 and r.mesentery_anchor(r.k_in + r.mes_every).x < r.mesentery_anchor(r.k_in + 2 * r.mes_every).x, "distributed roots")
	r.hold_index = -1
	_check(r.get_pull_tension() == 0.0 and r.mesh == original, "release and surface reuse")


func _run() -> void:
	var small := _rope()
	var colon := _rope(true)
	var a := small.pull_force(0.2, 0.0)
	var b := small.pull_force(0.4, 0.0)
	var c := small.pull_force(0.6, 0.0)
	_check(b > a and c - b > b - a and small.pull_force(0.4, 1.0) > b, "cubic tension and rate")
	_check(colon.pull_force(0.6, 0.0) > c, "colon relative tension")
	var m := small.mesentery_correction(0.02)
	_check(small.mesentery_correction(-0.01) == 0.0 and m > 0.0 and small.mesentery_correction(0.04) > 2.0 * m, "slack and progressive stiffness")
	_check(colon.mesentery_length() < small.mesentery_length() and colon.mesentery_correction(0.02) > m, "colon tether")
	_check(absf(_distance(30) - _distance(120)) < 0.005, "30 vs 120 Hz")
	PerfMetrics.set_enabled(true)
	PerfMetrics.reset()
	_exercise(small)
	_exercise(colon)
	var data := PerfMetrics.snapshot()
	print("GUT_ROPE D1 ", data.mesh.gut_rope)
	_check(data.mesh.gut_rope.rebuilds == 0 and data.timings.gut_rope.calls >= 420, "zero rebuilds")
	PerfMetrics.set_enabled(false)
	small.free()
	colon.free()
	surgery.free()
	print("v0576_gut_pull_resistance_check: fails=", fails)
	quit(1 if fails > 0 else 0)
