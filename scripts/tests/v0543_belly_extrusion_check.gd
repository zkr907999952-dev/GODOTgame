extends "res://scripts/tests/v0411_check.gd"
## t201u（0.4.96）腹壁手术切口 / 弹孔高压肠挤出：
##   无破口不挤出；消化道已破不挤出（走 t200u 喷水）；> 2500 ml 每 +100 ml 判定一次、概率递增、≥ 4000 ml 必触发；
##   挤出点在弹孔 / 手术创面、逐渐扯出、段数随压力增加；压力下降不缩回；手术钳放回 / 放回内脏 / 复原身体都能复原；分身独立。
##   timeout 300 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0543_belly_extrusion_check.gd
const BellyHernia := preload("res://scripts/organs/belly_hernia.gd")
var org: Node
var gp


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0543: OK   ", m)
	else:
		fails += 1
		push_error("v0543: FAIL " + m)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_check_logic()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	main.call("spawn_clone", (player as Node3D).global_position + Vector3(2.0, 0.0, 0.0))
	await _frames(20)
	if not await _enter_bed():
		print("v0543_belly_extrusion_check: fails=", fails)
		quit(1)
		return
	s = player.call("get_surgery")
	org = player.call("get_organs")
	gp = org.call("gut_physics")
	s.call("enter_surgery")
	await _frames(4)
	await _check_no_breach()
	await _check_gut_breached()
	await _check_surgical_extrusion()
	await _check_bullet_extrusion()
	await _check_clone_independent()
	org.call("set_belly_source", "uterus", 0.0)
	print("v0543_belly_extrusion_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _check_logic() -> void:
	var h = BellyHernia.new()
	_ok(h.poll(4500.0, false, 0) == 0 and h.rolls == 0, "logic: no breach / gut broken → never judged even > 4000 ml")
	h.roll_override = 0.999
	h.poll(2400.0, true, 1)
	h.poll(2500.0, true, 1)
	h.poll(2599.0, true, 1)
	_ok(h.rolls == 0, "logic: ≤ 2500 + <100 ml → no judgement (%d)" % h.rolls)
	h.poll(2600.0, true, 1)
	_ok(h.rolls == 1, "logic: 2600 ml → first judgement")
	h.poll(2650.0, true, 1)
	_ok(h.rolls == 1, "logic: +50 ml → no new judgement")
	h.poll(2700.0, true, 1)
	_ok(h.rolls == 2, "logic: +100 ml → one more judgement")
	h.poll(3000.0, true, 1)
	_ok(h.rolls == 5 and h.triggers == 0, "logic: jump 2700→3000 = 3 judgements (%d), none trigger with roll 0.999" % h.rolls)
	h.poll(2800.0, true, 1)
	h.poll(2899.0, true, 1)
	_ok(h.rolls == 5, "logic: pressure drop resets base, +99 ml no judgement")
	h.poll(2900.0, true, 1)
	_ok(h.rolls == 6, "logic: after drop each further +100 ml judges again")
	h.poll(4000.0, true, 1)
	_ok(h.triggers == 1 and is_equal_approx(h.last_p, 1.0), "logic: ≥ 4000 ml → 100%% trigger even with roll 0.999 (trig %d)" % h.triggers)
	var ps := [BellyHernia.chance(2500.0), BellyHernia.chance(2600.0), BellyHernia.chance(3000.0), BellyHernia.chance(3500.0), BellyHernia.chance(3900.0), BellyHernia.chance(4000.0), BellyHernia.chance(4800.0)]
	var inc := true
	for i in range(1, 5):
		inc = inc and ps[i] > ps[i - 1]
	_ok(inc and ps[0] == 0.0 and ps[5] == 1.0 and ps[6] == 1.0, "logic: probability rises with pressure, 1.0 at ≥ 4000 (%s)" % str(ps))
	# 统计：低压与高压的触发率
	var lo = BellyHernia.new()
	lo.rng.seed = 12345
	var hi = BellyHernia.new()
	hi.rng.seed = 6789
	var nlo := 0
	var nhi := 0
	for k in 2000:
		nlo += lo._roll(2600.0)
		nhi += hi._roll(3500.0)
	_ok(nlo > 60 and nlo < 220 and nhi > 1220 and nhi < 1450, "logic: trigger rate ≈ p (2600: %d/2000, 3500: %d/2000)" % [nlo, nhi])
	# 新破口在高压下立即判定一次
	var h2 = BellyHernia.new()
	h2.roll_override = 0.999
	h2.poll(4200.0, true, 1)
	_ok(h2.rolls == 1 and h2.triggers == 1, "logic: breach appearing at 4200 ml judged at once (100%%)")
	h2.poll(4200.0, true, 2)
	_ok(h2.rolls == 2, "logic: another new breach judged at once")


func _set_ml(ml: float, frames: int = 8) -> void:
	org.call("set_belly_source", "uterus", ml)
	await _frames(frames)


func _hs() -> Dictionary:
	return org.call("hernia_state")


func _reset_all() -> void:
	player.call("restore_body")
	gp.reset()
	await _set_ml(0.0, 10)
	if not bool(s.call("is_active")):
		s.call("enter_surgery")
	await _frames(4)


func _check_no_breach() -> void:
	await _reset_all()
	org.get("belly_hernia").roll_override = 0.0
	for ml in [2600.0, 3500.0, 4500.0]:
		await _set_ml(ml)
	var st := _hs()
	_ok(int(st["rolls"]) == 0 and int(s.call("hernia_loop_count")) == 0 and (org.call("hernia_breaches") as Array).is_empty(), "no wall breach: 4500 ml never extrudes (rolls %d)" % int(st["rolls"]))


func _cut() -> void:
	var nav: Vector3 = s.get("_navel_rest")
	var c := nav + Vector3(0.0, 0.035, 0.0)
	s.call("ensure_tool", "scalpel")
	_ok(_straight(c + Vector3(-0.05, 0.0, 0.0), c + Vector3(0.05, 0.004, 0.0)), "surgical straight cut")
	await _frames(6)


func _check_gut_breached() -> void:
	await _reset_all()
	await _cut()
	var gs = org.call("gut_segments")
	var sid := -1
	for r in gs.segs:
		if str(r["kind"]) == "small_intestine":
			sid = int(r["id"])
			break
	gp.inject(sid, 60.0, 0.0, false)
	gp.apply_bullet(sid, 90.0)
	await _frames(10)
	_ok(not bool(org.call("digestive_intact")), "gut perforated → digestive not intact")
	org.get("belly_hernia").roll_override = 0.0
	for ml in [2600.0, 3500.0, 4500.0]:
		await _set_ml(ml)
	_ok(int(_hs()["rolls"]) == 0 and int(s.call("hernia_loop_count")) == 0, "wound + broken gut: no hernia extrusion even at 4500 ml (spray path instead)")


func _check_surgical_extrusion() -> void:
	await _reset_all()
	await _cut()
	var bh = org.get("belly_hernia")
	bh.roll_override = 0.999
	_ok(bool(org.call("digestive_intact")) and (org.call("hernia_breaches") as Array).size() >= 1, "surgical cut counts as wall breach, gut intact")
	await _set_ml(2400.0)
	await _set_ml(2500.0)
	_ok(int(_hs()["rolls"]) == 0 and int(s.call("hernia_loop_count")) == 0, "wound + intact gut: ≤ 2500 ml no judgement")
	var plist := []
	var ml := 2600.0
	while ml < 3999.0:
		await _set_ml(ml)
		plist.append(snapped(float(_hs()["p"]), 0.001))
		ml += 100.0
	var st := _hs()
	var inc := true
	for i in range(1, plist.size()):
		inc = inc and float(plist[i]) > float(plist[i - 1])
	_ok(int(st["rolls"]) == 14 and int(st["triggers"]) == 0 and int(s.call("hernia_loop_count")) == 0, "2600..3900: one judgement per +100 ml (%d), no trigger with roll 0.999" % int(st["rolls"]))
	_ok(inc, "judgement probability rises with pressure %s" % str(plist))
	await _set_ml(4000.0, 2)
	await _frames(6)
	_ok(int(_hs()["triggers"]) == 1 and int(s.call("hernia_loop_count")) == 1, "4000 ml → 100%% trigger, one gut loop extruded (%d)" % int(s.call("hernia_loop_count")))
	var ropes: Array = s.call("hernia_ropes")
	if ropes.is_empty():
		return
	var rope: Node = ropes[0]
	var f0 := float(rope.get("fed_len"))
	await _frames(20)
	var f1 := float(rope.get("fed_len"))
	await _frames(100)
	var f2 := float(rope.get("fed_len"))
	_ok(f0 < 0.075 and f1 > f0 + 0.01 and f2 > f1 and f2 >= 0.095, "gradual pull-out like forceps: fed %.3f → %.3f → %.3f m" % [f0, f1, f2])
	# 挤出点：肠袢出口落在手术创面上
	var em: Vector3 = ((rope.get("exit_a") as Vector3) + (rope.get("exit_b") as Vector3)) * 0.5
	var rim: PackedVector3Array = s.call("_gut_rim_world")
	var dmin := 1e9
	for q in rim:
		dmin = minf(dmin, (s.call("_belly_shift", q) as Vector3).distance_to(em))
	_ok(dmin < 0.03, "extrusion exits at the surgical wound (%.3f m from rim)" % dmin)
	var pts: PackedVector3Array = rope.call("points")
	var ow: Vector3 = s.call("_cavity_outward")
	var out_d := -1e9
	for p in pts:
		out_d = maxf(out_d, (p - em).dot(ow))
	_ok(out_d > 0.01 or _lowest_below(pts, em) > 0.03, "extruded loop lies outside the belly wall (out %.3f m)" % out_d)
	# 压力继续增加 → 段数增加
	var seg0 := int(s.call("hernia_segments"))
	for m2 in [4100.0, 4200.0, 4300.0]:
		await _set_ml(m2)
	await _frames(150)
	var seg1 := int(s.call("hernia_segments"))
	var fed_tot := 0.0
	for r2 in s.call("hernia_ropes"):
		fed_tot += float((r2 as Node).get("fed_len"))
	_ok(seg0 == 1 and seg1 == 4 and fed_tot > f2 + 0.2, "more pressure → more segments (%d → %d), longer gut out (%.2f m)" % [seg0, seg1, fed_tot])
	# 压力下降不缩回
	await _set_ml(1800.0, 120)
	var seg2 := int(s.call("hernia_segments"))
	var fed_tot2 := 0.0
	for r3 in s.call("hernia_ropes"):
		fed_tot2 += float((r3 as Node).get("fed_len"))
	_ok(seg2 == seg1 and fed_tot2 >= fed_tot - 0.005 and int(s.call("hernia_loop_count")) >= 1, "pressure drop: no self reduction (segs %d, fed %.2f m)" % [seg2, fed_tot2])
	# 复原 1：手术钳「放回」
	await _forceps_putback_all()
	_ok(int(s.call("hernia_loop_count")) == 0 and int(s.call("hernia_segments")) == 0, "forceps put-back reduces the extruded gut (loops %d)" % int(s.call("hernia_loop_count")))
	await _set_ml(1800.0, 60)
	_ok(int(s.call("hernia_loop_count")) == 0, "after put-back it stays in while pressure is not rising")
	# 复原 2：「放回内脏」
	bh.roll_override = 0.0
	await _set_ml(2600.0)
	await _set_ml(2700.0, 30)
	_ok(int(s.call("hernia_loop_count")) >= 1, "re-extrudes when pressure rises again (rolls with forced roll)")
	_ok(bool(s.call("restore_extracted_organs")) and int(s.call("hernia_loop_count")) == 0, "「放回内脏」 reduces the extruded gut")
	await _frames(10)
	_ok(int(s.call("hernia_loop_count")) == 0 and bool(s.call("has_open_wound")), "after 放回内脏 the wound stays, gut stays in")
	# 复原 3：「复原身体」
	await _set_ml(2800.0, 30)
	_ok(int(s.call("hernia_loop_count")) >= 1, "re-extrudes again before restore")
	player.call("restore_body")
	await _frames(10)
	var st3 := _hs()
	_ok(int(s.call("hernia_loop_count")) == 0 and (org.call("hernia_breaches") as Array).is_empty() and int(st3["rolls"]) == 0 and float(st3["base"]) == 2500.0, "「复原身体」 clears extrusion, breaches and judgement state")
	bh.roll_override = -1.0


func _lowest_below(pts: PackedVector3Array, em: Vector3) -> float:
	var d := 0.0
	for p in pts:
		d = maxf(d, em.y - p.y)
	return d


func _forceps_putback_all() -> void:
	s.call("ensure_tool", "forceps")
	s.call("set_forceps_mode", "putback")
	for k in 4:
		var ropes: Array = s.call("hernia_ropes")
		if ropes.is_empty():
			break
		var rope: Node = ropes[0]
		var pts: PackedVector3Array = rope.call("points")
		var orr: Vector2i = rope.call("outside_range")
		var hi := clampi(pts.size() / 2, orr.x, maxi(orr.x, orr.y))
		var p: Vector3 = pts[hi]
		var cam_o := p + Vector3(0.0, 0.25, 0.25)
		var got := bool(s.call("debug_forceps_begin", cam_o, (p - cam_o).normalized()))
		_ok(got, "forceps grabs extruded loop #%d" % k)
		if not got:
			break
		var anc: Vector3 = s.call("gut_wound_anchor", rope)
		for i in 10:
			s.call("debug_forceps_drag_to", p.lerp(anc, float(i + 1) / 10.0))
			await process_frame
		s.call("debug_forceps_end")
		await _frames(90)
	s.call("set_forceps_mode", "pull")


func _check_bullet_extrusion() -> void:
	await _reset_all()
	var bh = org.get("belly_hernia")
	bh.roll_override = 0.999
	var y := -0.035
	var pr: Vector3 = org.call("_profile_at", y)
	var ab := Vector3(0.035, y, pr.y)
	org.call("register_belly_hole", ab, Vector3(0.25, 0.0, 1.0).normalized(), false)
	await _set_ml(2400.0)
	_ok((org.call("hernia_breaches") as Array).size() == 1 and int(s.get("bullet_holes")) == 0, "bullet wound recorded as wall breach (not yet punched)")
	var ml := 2600.0
	while ml < 3999.0:
		await _set_ml(ml)
		ml += 100.0
	_ok(int(_hs()["rolls"]) == 14 and int(s.call("hernia_loop_count")) == 0, "bullet hole: judged every +100 ml, no trigger below 4000 with roll 0.999")
	await _set_ml(4050.0, 90)
	_ok(int(s.call("hernia_loop_count")) == 1 and int(s.get("bullet_holes")) >= 1 and int(_hs()["punched"]) == 1 and (org.call("hernia_breaches") as Array).size() == 1, "bullet hole at 4050 ml: real hole punched (shared t200u hole record, no duplicate breach), gut extruded (%d loops)" % int(s.call("hernia_loop_count")))
	var ropes: Array = s.call("hernia_ropes")
	if not ropes.is_empty():
		var rope: Node = ropes[0]
		var em: Vector3 = ((rope.get("exit_a") as Vector3) + (rope.get("exit_b") as Vector3)) * 0.5
		var fr: Transform3D = org.call("abdomen_frame")
		var hole_w: Vector3 = fr * (ab + (org.call("belly_skin_offset_ab", ab) as Vector3))
		_ok(em.distance_to(hole_w) < 0.04, "extrusion exits at the bullet hole on the inflated wall (%.3f m)" % em.distance_to(hole_w))
	_ok(float(org.get("belly_leak").leak_rate) <= 0.0, "intact gut: the bullet hole does not spray (t200u exclusive)")
	# 弹道经过肠道的弹孔（t200u 前提 B）→ 走喷水，不挤出
	await _reset_all()
	bh.roll_override = 0.0
	org.call("register_belly_hole", ab, Vector3(0.25, 0.0, 1.0).normalized(), true)
	for m3 in [2600.0, 3500.0, 4500.0]:
		await _set_ml(m3)
	_ok(not bool(org.call("digestive_intact")) and int(_hs()["rolls"]) == 0 and int(s.call("hernia_loop_count")) == 0, "via-gut bullet hole: spray path, no hernia extrusion")
	bh.roll_override = -1.0


func _check_clone_independent() -> void:
	await _reset_all()
	var clones: Array = main.call("get_clones")
	_ok(clones.size() >= 1, "clone exists")
	if clones.is_empty():
		return
	var c: Node = clones[clones.size() - 1]
	var corg: Node = c.call("get_organs")
	var csurg: Node = c.call("get_surgery")
	_ok(corg != null and corg != org and csurg != null and csurg != s, "clone has its own OrganRig / SurgerySystem")
	if corg == null or csurg == null:
		return
	_ok(corg.get("belly_hernia") != org.get("belly_hernia"), "clone has its own hernia state")
	var y := -0.035
	var pr: Vector3 = corg.call("_profile_at", y)
	corg.get("belly_hernia").roll_override = 0.999
	corg.call("register_belly_hole", Vector3(-0.03, y, pr.y), Vector3(-0.25, 0.0, 1.0).normalized(), false)
	corg.call("set_belly_source", "uterus", 4300.0)
	await _frames(120)
	var cst: Dictionary = corg.call("hernia_state")
	var mst := _hs()
	_ok(int(cst["triggers"]) >= 1 and int(csurg.call("hernia_loop_count")) == 1, "clone: own bullet hole + 4300 ml → its gut extrudes (%d)" % int(csurg.call("hernia_loop_count")))
	_ok(int(mst["rolls"]) == 0 and int(s.call("hernia_loop_count")) == 0 and (org.get("belly_leak").holes as Array).is_empty(), "main body unaffected by the clone's extrusion")
	c.call("restore_body")
	corg.call("set_belly_source", "uterus", 0.0)
	await _frames(10)
	_ok(int(csurg.call("hernia_loop_count")) == 0, "clone restore clears its extrusion")
