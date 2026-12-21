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


func _flow() -> void:
	var gp := _fixture(["small_intestine", "colon"])
	gp.inject(0, 30, 50)
	gp.inject(1, 60, 80)
	gp.step(Physics.STEP)
	_check(gp.segments.segs[1].gas_ml > 60 and gp.segments.segs[1].fluid_ml > 80,
		"pressure overrides both volume gradients")
	for i in 5000:
		gp.step(Physics.STEP)
		var a: Dictionary = gp.segments.segs[0]
		var b: Dictionary = gp.segments.segs[1]
		_check(is_finite(gp.raw_pressure(0)) and minf(a.gas_ml, b.gas_ml) >= 0
			and minf(a.fluid_ml, b.fluid_ml) >= 0 and absf(a.gas_ml + b.gas_ml - 90) < 1e-7
			and absf(a.fluid_ml + b.fluid_ml - 130) < 1e-7, "stable closed balance")
	_check(absf(gp.raw_pressure(0) - gp.raw_pressure(1)) < 0.01, "equilibration %f %f" % [gp.raw_pressure(0), gp.raw_pressure(1)])
	gp.segments.segs[1].route_seg = "ileocecal"
	for src in 2:
		gp.reset()
		var threshold := 60 if src == 0 else 80
		gp.inject_fluid(src, (threshold - 1) * gp.capacity_of(src) / 100)
		gp.step(Physics.STEP)
		_check(gp.fill_ml(1 - src) == 0, "gate shut")
		gp.inject_fluid(src, gp.capacity_of(src) / 100)
		gp.step(Physics.STEP)
		_check(gp.fill_ml(1 - src) > 0, "directional gate opens")
	gp.reset()
	gp.place_balloon(0, 0, 50)
	gp.inject_gas(0, 65)
	gp.step(Physics.STEP)
	_check(gp.fill_ml(1) == 0 and gp.vented_gas_ml == 0, "blocked outlet and edge")
	gp = _fixture(["colon", "stomach", "stomach", "stomach", "colon"])
	gp.inject_gas(2, 1100)
	gp.step(Physics.STEP)
	_check(gp.fill_ml(0) > 0 and gp.fill_ml(0) == gp.fill_ml(4)
		and gp.fill_ml(1) == 0 and gp.fill_ml(3) == 0
		and absf(gp.stomach_pool_fill() + 2 * gp.fill_ml(0) - 1100) < 1e-7, "shared outlets")


func _venting() -> void:
	var gp := _fixture(["colon", "colon", "colon"])
	gp.place_balloon(1, 0, 200)
	gp.inject_gas(0, 460)
	gp.inject_fluid(2, 420)
	gp.step(Physics.STEP)
	_check(gp.vent_open(0) and gp.vent_open(2), "both ends open")
	var band := 0
	for i in 200:
		if gp.raw_pressure(2) > 42 and gp.raw_pressure(2) < 72:
			_check(gp.vent_open(2), "stays open in band")
			band += 1
		gp.step(Physics.STEP)
	_check(band > 2 and not gp.vent_open(2) and gp.raw_pressure(2) <= 40, "closes low")
	_check(gp.vented_gas_ml > 0 and gp.vented_fluid_ml > 0 and not gp.gut_breached_ever
		and gp.cavity_gas_ml + gp.cavity_fluid_ml == 0
		and absf(gp.vented_gas_ml + gp.fill_ml(0) - 460) < 1e-7
		and absf(gp.vented_fluid_ml + gp.fill_ml(2) - 420) < 1e-7, "external relief")
	var out := gp.vented_fluid_ml
	for i in 100:
		if gp.raw_pressure(2) >= 55:
			break
		gp.inject_fluid(2, 2)
	gp.step(Physics.STEP)
	_check(gp.vented_fluid_ml == out, "closed in band")
	gp.inject_fluid(2, 200)
	gp.step(Physics.STEP)
	_check(gp.vent_open(2), "reopens")
	gp.reset()
	_check(not gp.vent_open(2) and gp.vented_gas_ml + gp.vented_fluid_ml == 0
		and gp.wall_fatigue(2) == 0 and gp.max_warning_level() == 0, "reset")


func _damage() -> void:
	var gp := _fixture(["small_intestine"])
	gp.place_balloon(0, 0, 50)
	for i in 200:
		gp.inject_fluid(0, 0.25)
		gp.step(Physics.STEP)
	var f := gp.wall_fatigue(0)
	_check(f > 0 and gp.segments.segs[0].hp == 100, "slow infusion buffer")
	gp.extract(0, 50)
	for i in 20:
		gp.step(Physics.STEP)
	_check(gp.wall_fatigue(0) < f, "recovery")
	gp.reset()
	for i in 4:
		gp.place_balloon(0, 0, 50)
		gp.adjust_balloon(0, [0, 38, 12, 10][i])
		gp.step(Physics.STEP)
		_check(gp.warning_level(0) == i and gp.max_warning_level() == i, "warning %d" % i)
	gp.adjust_balloon(0, -6)
	gp.step(Physics.STEP)
	_check(gp.warning_level(0) == 3, "warning hysteresis")
	gp.remove_balloon(0)
	gp.step(Physics.STEP)
	_check(gp.warning_level(0) == 0, "warning clears")
	gp.reset()
	gp.place_balloon(0, 0, 50)
	gp.inject_fluid(0, 65)
	for i in 300:
		gp.step(Physics.STEP)
		if gp.wall_fatigue(0) >= 0.88:
			break
	gp.extract(0, 65)
	gp.remove_balloon(0)
	gp.step(Physics.STEP)
	_check(gp.raw_pressure(0) == 0 and gp.warning_level(0) == 3
		and not gp.gut_breached_ever, "residual fatigue holds critical warning")
	var last := gp.warning_level(0)
	for i in 800:
		gp.step(Physics.STEP)
		var level := gp.warning_level(0)
		_check(level == last or level == last - 1, "gradual fatigue warning recovery")
		last = level
	_check(last == 0 and gp.wall_fatigue(0) == 0, "fully recovered")
	gp.reset()
	gp.place_balloon(0, 0, 130)
	var perforated := false
	for i in 600:
		gp.step(Physics.STEP)
		if gp.segments.segs[0].ruptured:
			break
		if gp.segments.segs[0].perforated:
			perforated = true
			_check(gp.wall_fatigue(0) >= 1 and gp.raw_pressure(0) < 120, "perforation relief")
	_check(perforated and gp.segments.segs[0].ruptured and gp.wall_fatigue(0) >= 1.35, "fatigue rupture")

	gp.reset()
	gp.inject_fluid(0, 100)
	gp.place_balloon(0, 0, 80)
	gp.step(Physics.STEP)
	_check(gp.segments.segs[0].ruptured and is_equal_approx(gp.cavity_fluid_ml, 85.0),
		"extreme overload uses existing rupture release")


func _init() -> void:
	_flow()
	_venting()
	_damage()
	print("v0571_gut_venting_fatigue_check: fails=", fails)
	quit(1 if fails else 0)
