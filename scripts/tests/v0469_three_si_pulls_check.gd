extends "res://scripts/tests/v0411_check.gd"
## t110u：手术小肠最多可扯出三处。
## 根因：手机长按 1 秒触发夹取时，_begin_forceps 新建肠袢会调 _update_guts(0) 初始化绳，_update_guts 又调
## _update_forceps_anim；那里看到长按仍在计时且尚未夹住，于是递归再次 _begin_forceps → 同一次长按新建 4 根
## 同一处（同一 along）的小肠，占满 GUT_MAX_PULLS=4，之后再长按只能重夹旧绳。
## 修复：长按触发前先清掉 _fc_pressing 并加 _fc_begin_guard；GUT_MAX_PULLS 4 → 3。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0469_three_si_pulls_check.gd

func _si_info() -> Array:
	var out := []
	for gp in s.get("_gut_pulls"):
		var g: Dictionary = gp
		if str(g.get("kind", "small")) == "colon":
			continue
		var rp: Node = g["rope"]
		out.append({"along": float(g.get("along", -1.0)), "rope": rp, "fed": float(rp.get("fed_len"))})
	return out


## 模拟一次按下 → 按住 hold 帧 → 往外拖 → 松开。touch=true 走手机长按路径。
func _gesture(o: Vector3, d: Vector3, touch: bool, pull_m: float = 0.12) -> void:
	s.call("set_touch_pick", touch)
	s.call("begin_stroke", o, d)
	if touch:
		await _frames(80)   # > 1 s 长按
	if s.get("_fc_active") and str(s.get("_fc_kind")) == "gut" and int(s.get("_fc_pull")) >= 0:
		var tip0: Vector3 = s.get("_fc_last")
		var ow: Vector3 = s.call("_cavity_outward").normalized()
		for i in 30:
			s.call("debug_forceps_drag_to", tip0 + ow * pull_m * (float(i + 1) / 30.0))
			await process_frame
	s.call("end_stroke")
	await _frames(20)


func _wound_grid() -> Array:
	var rim: PackedVector3Array = s.call("_gut_rim_world")
	var c := Vector3.ZERO
	for q in rim:
		c += q
	c /= float(rim.size())
	var ow: Vector3 = s.call("_cavity_outward").normalized()
	var tx := ow.cross(Vector3.UP).normalized()
	var ty := tx.cross(ow).normalized()
	var rad := 0.0
	for q in rim:
		rad = maxf(rad, (q - c).length())
	var pts := [c]
	for ring in [0.35, 0.7]:
		for k in 12:
			var a := TAU * float(k) / 12.0
			pts.append(c + (tx * cos(a) + ty * sin(a)) * rad * ring)
	return pts


## 在创口里找一个「按下能新增一处小肠扯出」的点并完成手势；找不到返回 false。
func _pull_new_place(touch: bool) -> bool:
	var ow: Vector3 = s.call("_cavity_outward").normalized()
	var organs: Node = s.get("_organs")
	for p in _wound_grid():
		var o: Vector3 = p + ow * 0.3
		var vp: Dictionary = organs.call("ray_pick_viscera", o, -ow)
		if str(vp.get("kind", "")) != "small_intestine":
			continue
		var n0 := _si_info().size()
		await _gesture(o, -ow, touch)
		if _si_info().size() > n0:
			return true
	return false


func _check_three(touch: bool) -> void:
	var tag := "touch" if touch else "pc"
	await _open_wound()
	s.call("ensure_tool", "forceps")
	s.call("set_forceps_mode", "pull")
	var hc: Vector3 = s.call("_wound_center_world")
	var ow: Vector3 = s.call("_cavity_outward").normalized()
	# 1. 一次长按 / 按下只新建一处
	await _gesture(hc + ow * 0.3, -ow, touch)
	var infos := _si_info()
	_ok(infos.size() == 1, "%s: one press creates exactly one SI loop (%d)" % [tag, infos.size()])
	# 2. 继续在创口里找其它小肠，直到三处
	for k in 2:
		var got := await _pull_new_place(touch)
		_ok(got, "%s: SI loop #%d pulled from another place" % [tag, k + 2])
	infos = _si_info()
	_ok(infos.size() == 3, "%s: three SI loops are out (%d)" % [tag, infos.size()])
	var ropes := {}
	var alongs := []
	for it in infos:
		ropes[(it["rope"] as Object).get_instance_id()] = true
		alongs.append(snapped(float(it["along"]), 0.001))
	_ok(ropes.size() == infos.size(), "%s: each loop is its own rope node (%d)" % [tag, ropes.size()])
	var distinct := true
	for i in alongs.size():
		for j in range(i + 1, alongs.size()):
			if absf(alongs[i] - alongs[j]) < 0.05:
				distinct = false
	_ok(distinct, "%s: loops come from distinct points along the SI (along=%s)" % [tag, str(alongs)])
	var organs: Node = s.get("_organs")
	var wins: PackedVector4Array = organs.call("gut_eaten_windows", "small_intestine")
	var nw := 0
	for w in wins:
		if w.z > 0.0 and w.y - w.x > 1e-6:
			nw += 1
	_ok(nw >= 2, "%s: in-body hidden windows per extracted place (%d windows: %s)" % [tag, nw, str(wins)])
	# 3. 第四处被拒绝：数量不变
	var before := _si_info().size()
	var again := await _pull_new_place(touch)
	var after := _si_info().size()
	_ok(not again and after == before and after == 3, "%s: a 4th SI place is refused (loops %d -> %d)" % [tag, before, after])
	_ok(not bool(s.call("debug_begin_si_along", 0.3, 0.1)), "%s: debug_begin_si_along also refuses beyond 3" % tag)
	# 4. 放回一处后又能再扯一处
	var pulls: Array = s.get("_gut_pulls")
	var rope0: Node = (pulls[0] as Dictionary)["rope"]
	rope0.call("start_retract", 0.2)
	await _frames(60)
	_ok(_si_info().size() == 2, "%s: putting one loop back leaves two (%d)" % [tag, _si_info().size()])
	var got2 := await _pull_new_place(touch)
	_ok(got2 and _si_info().size() == 3, "%s: after a put-back a new place can be pulled again (%d)" % [tag, _si_info().size()])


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
		print("v0469_three_si_pulls_check: fails=", fails)
		quit(1)
		return
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	await _check_three(true)
	await _check_three(false)
	print("v0469_three_si_pulls_check: fails=", fails)
	quit(1 if fails > 0 else 0)
