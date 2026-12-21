extends "res://scripts/tests/v0472_endoscope_check.gd"
const Rig := preload("res://scripts/organs/organ_rig.gd")


func _ok(c: bool, m: String) -> void:
	if not c:
		fails += 1
		push_error("v0580 FAIL " + m)


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	var rig = main.get_node("Player").get_organs()
	var gp = rig.gut_physics()
	gp.reset()
	Rig.belly_test_ratio = 0.0
	rig.belly_snap()
	var s = rig.gut_unfold_solver()
	var route = rig._gut_route
	var n: int = route.P.size()
	for i in n:
		_ok(s.offset_at(i) == Vector3.ZERO, "rest")
	Rig.belly_test_ratio = 1.0
	rig.belly_snap()
	rig.refresh_gut_clamp()
	s = rig.gut_unfold_solver()
	var env = rig.belly_envelope()
	var gap := 0.0
	for h in env.HEIGHTS.size():
		gap += maxf(0, env.sample(h,0).w) / env.HEIGHTS.size()
	var base := PackedVector3Array()
	var solved := PackedVector3Array()
	var saved := PackedVector3Array()
	var worst := 0.0
	var turn := 1.0
	var count := 0
	var stomach := 0.0
	for i in n:
		var d: Vector3 = s.offset_at(i)
		saved.append(d)
		var l: Vector3 = route.P[i] - rig._navel_rest
		var p: Vector3 = l + rig.belly_gut_offset_ab(l)
		p += rig.uterus_gut_push_ab(p)
		base.append(p)
		solved.append(p+d)
		if route.K[i] == "stomach":
			stomach = maxf(stomach,d.length())
		var r: float = s.radius_at(i)
		if r <= 0:
			continue
		count += 1
		_ok(env.clearance(p+d,r) >= 0 and not env.uterus_excluded(p+d,r) and p.y+d.y+r <= env.TOP, "wall %d" % i)
		if route.A[i] != route.A[i-1]:
			_ok(s.offset_along(route.K[i],route.A[i]).is_equal_approx(d), "along %d" % i)
		if i and s.radius_at(i-1) > 0:
			var jump := d.distance_to(saved[i-1])
			worst = maxf(worst, jump)
			if i > 1 and s.radius_at(i-2) > 0:
				var dot := (solved[i]-solved[i-1]).normalized().dot((solved[i-1]-solved[i-2]).normalized())
				turn = minf(turn, dot)
	var before := 0.0
	var after := 0.0
	var pairs: PackedInt32Array = rig._gc_pairs
	for q in range(0,pairs.size(),2):
		var i := pairs[q]
		var j := pairs[q+1]
		if s.radius_at(i) > 0 and s.radius_at(j) > 0:
			var rr: float = s.radius_at(i)+s.radius_at(j)
			before += maxf(0, rr - base[i].distance_to(base[j]))
			after += maxf(0, rr - solved[i].distance_to(solved[j]))
	print("gap ",gap," -> ",s.front_gap," reduction % ",100*(1-s.front_gap/gap)," overlap ",before," -> ",after," violation ",s.max_violation," nodes ",count," jump ",worst," turn ",turn)
	_ok(count == env.route_count and count > 500 and stomach > 0 and stomach <= 0.00801,"coverage")
	_ok(s.front_gap < gap*0.8 and after <= before+1e-6 and is_equal_approx(after,s.overlap),"metrics")
	_ok(worst < 0.012 and turn > 0,"smooth")
	var mid: float = (route.A[400] + route.A[401]) * 0.5
	_ok(s.offset_along(route.K[400], mid).is_equal_approx(saved[400].lerp(saved[401],0.5)), "interpolate")
	var builds: int = s.builds
	for k in 10:
		_ok(is_same(s,rig.gut_unfold_solver()) and builds == s.builds and s._temp.size() == n and s._offset.size() == n and s._radius.size() == n and s._base.size() == n and s._mob.size() == n,"reuse")
	Rig.belly_test_ratio = 0.5
	rig.belly_snap()
	rig.gut_unfold_solver()
	Rig.belly_test_ratio = 1.0
	rig.belly_snap()
	rig.gut_unfold_solver()
	_ok(s.builds == builds+2,"revision")
	for i in n:
		_ok(s.offset_at(i) == saved[i],"repeat")
	for b in [0.05,0.25,0.5,0.75,1.0]:
		Rig.belly_test_ratio = b
		rig.belly_snap()
		rig.gut_unfold_solver()
		_ok(s.max_violation == 0 and s.overlap < 1e-6, "sweep %s" % b)
		print("sweep ",b," ",s.max_violation," ",s.overlap)
	builds = s.builds
	rig._gc_demand[400] = 0.1
	env.pressure_dirty = true
	rig.gut_unfold_solver()
	_ok(s.builds == builds + 1 and s.radius_at(400) > rig._gc_radius(400), "pressure")
	rig.refresh_gut_clamp()
	rig.set_uterus_balloon(800, Vector3(0,-0.08,-0.06), Vector3(0,-0.12,-0.07))
	rig.belly_snap()
	rig.gut_unfold_solver()
	print("uterus ",s.max_violation," ",s.overlap)
	_ok(s.max_violation == 0, "inflated uterus")
	print("v0580_belly_loop_unfold_check: fails=", fails)
	quit(int(fails > 0))
