extends SceneTree
## t170u：内窥镜给分身用——第一人称近距离对准分身打开内窥镜：先选「对自己使用（默认）/ 对她使用」，再选插入位置；
## 插着（模式中 / 保持中）不能换对象，取出关机后回到自己；没对准分身时流程不变。
##   godot --headless --path . -s res://scripts/tests/v0531_endoscope_other_clone_check.gd
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0531: OK   ", m)
	else:
		fails += 1
		push_error("v0531: FAIL " + m)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(40)
	var player = main.get_node("Player")
	var em = player.call("get_endoscope")
	var hud = main.get("_hud")
	var ui = em.get("ui") if em.get("ui") != null else null
	if ui == null and hud:
		ui = hud.get("endoscope_ui")
	_ok(ui != null, "endoscope ui found")
	# 第三人称：没有对准 → 原流程
	player.call("set_first_person", false)
	await _frames(5)
	_ok(em.call("aimed_clone") == null, "third person: no aimed clone")
	ui.call("show_picker")
	_ok(str(ui.get("picker_stage")) == "site" and not (ui.get("target_box") as Control).visible, "not aimed: straight to the site list (old flow)")
	(ui.get("picker") as Control).visible = false
	# 第一人称 + 分身在正前方 1 m
	player.call("set_first_person", true)
	await _frames(10)
	var cam: Camera3D = player.call("get_camera")
	var f := -cam.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var at: Vector3 = (player as Node3D).global_position + f * 1.0
	main.call("spawn_clone", at)
	await _frames(30)
	var clones: Array = main.call("get_clones")
	_ok(clones.size() >= 1, "clone spawned")
	var clone = clones[clones.size() - 1]
	var aimed = em.call("aimed_clone")
	_ok(aimed == clone, "first person aiming at a near clone → aimed_clone (%s)" % str(aimed))
	ui.call("show_picker")
	_ok(str(ui.get("picker_stage")) == "target" and (ui.get("target_box") as Control).visible, "picker opens with the target choice first")
	_ok(not (ui.get("site_buttons")["anus"] as Control).visible, "site buttons hidden until a target is chosen")
	_ok(str((ui.get("btn_self") as Button).text).begins_with("对自己使用"), "first option = 对自己使用 (default)")
	ui.call("choose_target", true)
	_ok(str(ui.get("picker_stage")) == "site" and bool(em.call("using_on_other")), "对她使用 → target = clone, then site list")
	_ok(em.call("organs") == clone.call("get_organs"), "scope organs = the clone's organs")
	_ok(bool(ui.call("choose_site", "anus")), "insert into the clone's anus")
	await _frames(4)
	em.call("set_depth_now", float(em.get("path").entry_s) + 0.2)
	await _frames(6)
	_ok(em.get("_organs") == clone.call("get_organs"), "deforming the clone's organs")
	var po: Node = player.call("get_organs")
	_ok(po != clone.call("get_organs") and not bool(po.call("anus_mix") if po.has_method("anus_mix") else false), "own organs are a different rig")
	_ok(not bool(em.call("set_target", null)) and bool(em.call("using_on_other")), "can't switch target while inserted")
	em.call("exit")
	await _frames(6)
	_ok(bool(em.get("held")) and not bool(em.call("set_target", null)) and bool(em.call("using_on_other")), "held: target locked")
	em.call("force_off")
	await _frames(4)
	_ok(not bool(em.call("using_on_other")), "after pulling out → back to self")
	_ok(bool(em.call("set_target", clone)) and bool(em.call("set_target", null)), "target can be changed once pulled out")
	# 自己用：默认
	ui.call("show_picker")
	ui.call("choose_target", false)
	_ok(not bool(em.call("using_on_other")) and em.call("organs") == player.call("get_organs"), "对自己使用 → own organs")
	(ui.get("picker") as Control).visible = false
	print("v0531_endoscope_other_clone_check: fails=%d" % fails)
	quit(1 if fails > 0 else 0)
