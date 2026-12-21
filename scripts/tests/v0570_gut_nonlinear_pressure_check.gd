extends SceneTree

const Physics = preload("res://scripts/organs/gut_physics.gd")
const Segments = preload("res://scripts/organs/gut_segments.gd")
var fails := 0


func _check(condition: bool, label: String) -> void:
	if not condition:
		fails += 1
		print("FAIL ", label)


func _fixture(kinds: Array) -> GutPhysics:
	var gs := Segments.new()
	for kind in kinds:
		gs.segs.append({"id": gs.segs.size(), "kind": kind, "route_seg": "test"})
	gs.reset()
	gs.ok = true
	var gp := Physics.new()
	gp.bind(gs)
	return gp


func _limit(kinds: Array, cap: float) -> void:
	var gp := _fixture(kinds)
	gp.place_balloon(0, 0.0, cap * 0.1)
	var accepted := 0.0
	for i in 400:
		var g := cap * 0.002
		var f := cap * 0.005
		var got := gp.inject(i % kinds.size(), g, f)
		_check(absf(got.gas + got.rejected_gas - g) < 1e-8, "gas balance")
		_check(absf(got.fluid + got.rejected_fluid - f) < 1e-8, "fluid balance")
		accepted += got.gas + got.fluid
	_check(is_equal_approx(accepted, cap * 1.05), "fixed cumulative allowance")
	var used := gp.stomach_pool_fill() if kinds.size() > 1 else gp.fill_ml(0)
	_check(absf(used - cap * 1.15) < 1e-7, "balloon counts toward ceiling")
	_check(gp.inject_gas(0, 1.0) < 1e-8, "full refuses extra gas")
	if kinds.size() > 1:
		_check(gp.segments.segs[1].pressure == 100.0, "pool display")
		_check(gp.raw_pressure(0) == gp.raw_pressure(1), "pool wall pressure")


func _leaks() -> void:
	var gp := _fixture(["small_intestine"])
	gp.segments.segs[0].perforated = true
	var got := gp.inject(0, 80.0, 80.0)
	_check(got.cavity_gas > 0 and got.cavity_fluid > 0, "immediate leak")
	_check(is_equal_approx(gp.fill_ml(0) + gp.cavity_gas_ml + gp.cavity_fluid_ml
		+ got.rejected_gas + got.rejected_fluid, 160.0), "leak counted once")
	gp.reset()
	gp.segments.segs[0].ruptured = true
	got = gp.inject(0, 120.0, 150.0)
	_check(gp.fill_ml(0) == 0 and gp.cavity_gas_ml == 120 and gp.cavity_fluid_ml == 150
		and got.rejected_gas + got.rejected_fluid == 0, "rupture bypass")


func _curve() -> void:
	var gp := _fixture(["small_intestine"])
	var prev := 0.0
	var low := 0.0
	var high := 0.0
	for i in range(1, 116):
		gp.inject_fluid(0, 1.0)
		var p := gp.raw_pressure(0)
		_check(is_finite(p) and p > prev, "monotone raw at %d" % i)
		_check(is_equal_approx(gp.segments.segs[0].pressure, minf(i, 100)), "linear display")
		if i == 20:
			low = p - prev
		if i == 95:
			high = p - prev
		prev = p
	_check(low < 0.5 and high > low * 5 and prev > 100, "soft then stiff, overload")
	gp.reset()
	gp.inject_gas(0, 90)
	var gas := gp.raw_pressure(0)
	gp.reset()
	gp.inject_fluid(0, 90)
	var start := gp.raw_pressure(0)
	_check(start > gas + 5, "gas compression")
	prev = start
	for i in 600:
		gp.step(Physics.STEP)
		var p := gp.transmural_pressure(0)
		_check(is_finite(p) and p <= prev + 1e-8 and prev - p < 2, "smooth relaxation")
		prev = p
	_check(prev < start * 0.8 and prev > 0, "sustained relaxation")
	gp.extract(0, 90)
	for i in 1200:
		gp.step(Physics.STEP)
		_check(gp.raw_pressure(0) == 0, "empty wall")
	gp.inject_fluid(0, 90)
	_check(absf(gp.raw_pressure(0) - start) < 0.01, "recovery")
	gp.step(Physics.STEP)
	gp.reset()
	gp.inject_fluid(0, 90)
	_check(gp.raw_pressure(0) == start, "reset clears wall history")


func _init() -> void:
	_limit(["small_intestine"], 100.0)
	_limit(["stomach", "stomach"], 1500.0)
	_leaks()
	_curve()
	var gp := _fixture(["colon", "colon"])
	gp.inject_gas(0, 300)
	gp.step(Physics.STEP)
	_check(gp.raw_pressure(1) > 0 and gp.segments.segs[1].pressure > 0
		and is_equal_approx(gp.fill_ml(0) + gp.fill_ml(1), 300), "post-diffusion pressure")
	print("v0570_gut_nonlinear_pressure_check: fails=", fails)
	quit(1 if fails else 0)
