extends SceneTree
## t170u：透视 + 路径模式下，已插入的内窥镜（模式中 / 保持中）在上层显示插入管体内段 + 头部位置；其它透视状态不显示。
##   godot --headless --path . -s res://scripts/tests/v0530_endoscope_xray_overlay_check.gd
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0530: OK   ", m)
	else:
		fails += 1
		push_error("v0530: FAIL " + m)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	var player = main.get_node("Player")
	var em = player.call("get_endoscope")
	var org: Node = player.call("get_organs")
	main.call("apply_xray_mode", 1)
	await _frames(2)
	_ok(int(main.call("xray_mode_of", org)) == 1, "x-ray + route mode")
	_ok(bool(em.call("enter", "anus")), "enter anus")
	await _frames(4)
	var ov := em.get("_ov_tube") as MeshInstance3D
	var tipm := em.get("_ov_tip") as Node3D
	_ok(ov != null and tipm != null, "overlay nodes built")
	_ok(not ov.visible, "not shown before the tip is inside")
	var mat := ov.material_override as ShaderMaterial
	_ok(mat != null and mat.shader.code.contains("depth_test_disabled") and mat.shader.code.contains("unshaded"), "overlay shader is unshaded + no depth test (drawn on top, no light variants)")
	em.call("set_depth_now", float(em.get("path").entry_s) + 0.25)
	await _frames(6)
	_ok(ov.visible and tipm.visible, "x-ray + route: overlay tube + head shown")
	_ok(tipm.global_position.distance_to(em.call("tip_world")) < 1e-3, "head marker at the tip")
	var pts: PackedVector4Array = em.call("tube_points")
	var nin := 0
	for p in pts:
		if p.w > 0.5:
			nin += 1
	_ok(nin > 10 and pts[pts.size() - 1].w < 0.5, "only the in-body part is flagged (%d pts in, tail out)" % nin)
	for m in [2, 0, 3]:
		main.call("apply_xray_mode", m)
		await _frames(3)
		_ok(not ov.visible and not tipm.visible, "mode %d: overlay hidden" % m)
	main.call("apply_xray_mode", 1)
	await _frames(3)
	_ok(ov.visible, "back to x-ray + route: shown again")
	em.call("exit")
	await _frames(6)
	_ok(bool(em.get("held")) and ov.visible, "held scope still shown in x-ray + route")
	var lights := 0
	for n in em.get("_rig").find_children("*", "Light3D", true, false):
		lights += 1
	_ok(em.get("_ov_tip").find_children("*", "Light3D", true, false).is_empty(), "overlay adds no lights")
	print("v0530_endoscope_xray_overlay_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
