extends SceneTree
## t197u：新放置的分身默认关闭透视（即使主角开着透视），透视独立；附身该分身后可手动开关其透视，不影响主角 / 已有分身。
##   timeout 300 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0541_clone_xray_default_off_check.gd

var main: Node
var player: Node
var pz: Node
var fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0541: OK   ", m)
	else:
		fails += 1
		push_error("v0541: FAIL " + m)


func _org(n: Node) -> Node:
	return n.call("get_organs")


func _xr(n: Node) -> bool:
	return bool(_org(n).get("xray_enabled"))


func _wait_transition() -> void:
	var t0 := Time.get_ticks_msec()
	while bool(pz.call("is_transitioning")) and Time.get_ticks_msec() - t0 < 3000:
		await process_frame


func _possess(c: Node) -> void:
	pz.call("possess", c)
	await _frames(4)
	await _wait_transition()
	await _frames(4)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	player = main.get_node("Player")
	pz = main.get("possession")
	var pp := (player as Node3D).global_position
	# 关闭透视后，空腹不再推进压力模拟，打开透视立即恢复。
	main.call("apply_xray_enabled", false)
	await _frames(6)
	var rig := _org(player)
	var revision: int = rig.gut_segments().revision
	await _frames(6)
	_ok(rig.gut_segments().revision == revision, "hidden idle pressure simulation paused")
	rig.belly_test_ratio = .1
	rig._process(1. / 60.)
	_ok(rig.belly_ratio > 0., "belly effect wakes hidden rig immediately")
	rig.belly_test_ratio = 0.
	rig._step_belly(0.)
	await _frames(6)
	revision = rig.gut_segments().revision
	# 主角开启透视，并放一个旧分身（旧分身沿用原有的跟随行为）
	main.call("apply_xray_enabled", true)
	await _frames(6)
	_ok(rig.gut_segments().revision > revision, "x-ray resumes pressure simulation")
	main.call("spawn_clone", pp + Vector3(-1.5, 0, 0))
	await _frames(20)
	var old_clone: Node = main.call("get_clones")[0]
	main.call("apply_xray_enabled", true)
	await _frames(10)
	_ok(_xr(player), "player x-ray on")

	# 主角开着透视时放置新分身
	main.call("spawn_clone", pp + Vector3(1.5, 0, 0))
	await _frames(30)
	var clones: Array = main.call("get_clones")
	var nc: Node = null
	for c in clones:
		if c != old_clone:
			nc = c
	_ok(nc != null and not _xr(nc), "new clone defaults x-ray off while player x-ray on (new=%s)" % (str(_xr(nc)) if nc else "null"))
	_ok(_xr(player), "player x-ray unchanged after placing new clone")

	# 全局关闭再开启：主角与旧分身跟随，新分身保持关闭
	main.call("apply_xray_enabled", false)
	await _frames(10)
	main.call("apply_xray_enabled", true)
	await _frames(10)
	_ok(_xr(player) and not _xr(nc), "global toggle keeps new clone x-ray off")
	_ok(not _xr(old_clone), "earlier placed clone also stays x-ray off after global toggle")
	main.call("cycle_xray_mode")
	await _frames(6)
	main.call("apply_xray_mode", 1)
	await _frames(10)
	_ok(not _xr(nc) and _xr(player), "X cycle / mode keeps new clone x-ray off")

	# 附身新分身：手动开启 / 关闭只作用于它自己
	await _possess(nc)
	_ok(not _xr(player), "possessed new clone still x-ray off")
	main.call("cycle_xray_mode")
	await _frames(10)
	var mode_now := int(main.call("xray_mode_of", _org(player)))
	if not _xr(player):
		main.call("apply_xray_enabled", true)
		await _frames(6)
	_ok(_xr(player), "manual x-ray on works on possessed new clone (mode after cycle=%d)" % mode_now)
	var others_on := []
	for c in main.call("get_clones"):
		others_on.append(_xr(c))
	print("v0541: other bodies x-ray after new clone on: ", others_on)
	main.call("apply_xray_enabled", false)
	await _frames(10)
	_ok(not _xr(player), "manual x-ray off works on possessed new clone")
	main.call("apply_xray_enabled", true)
	await _frames(10)
	# 附身回原来的分身（主角原来的身体），检查其透视状态未被新分身的操作改变
	var back: Node = null
	for c in main.call("get_clones"):
		if _org(c).get("xray_independent") != true:
			back = c
			break
	_ok(back != null, "original body is now a clone")
	if back:
		var bstate := _xr(back)
		_ok(bstate, "original body kept its x-ray on while new clone was toggled")
		await _possess(back)
		_ok(_xr(player), "back in original body: x-ray still on")
		var indep_clone: Node = null
		for c in main.call("get_clones"):
			if _org(c).get("xray_independent") == true:
				indep_clone = c
		main.call("apply_xray_enabled", false)
		await _frames(10)
		_ok(not _xr(player) and indep_clone != null and _xr(indep_clone), "global off on original body does not change independent new clone (on)")
	print("v0541: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
