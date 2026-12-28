extends SceneTree

const Core = preload("res://scripts/interaction/pair_interaction_controller.gd")
var fails := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		if fails<12:
			push_error("FAIL "+label)


func run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 30:
		await process_frame
	var p = game._player
	p.set_play_mode(1)
	game._hud.close_panels()
	for i in 5:
		await process_frame
	game.spawn_clone(p.global_position+Vector3.RIGHT)
	for i in 4:
		await process_frame
	var c = game.get_clones()[0]
	var sys = game.companion_system
	check(sys.set_companion(c,true),"recruit")
	var core: Core = sys.pair_interactions()
	var hud = game._hud
	var menu = hud.pair_menu
	menu.refresh(sys)
	check(core.registry.size()==7,"seven")
	for id in core.registry:
		for role in ["actor","receiver"]:
			var label: String = id+" "+role
			if not core.begin(id,c,role):
				check(false,label)
				continue
			core._process(.81)
			core._process(.81)
			menu.refresh(sys)
			var touch: bool = hud._touch.visible
			check(menu.control_button.is_visible_in_tree(),"button")
			menu.observe_button.pressed.emit()
			drag(menu.control_button.get_global_rect().get_center(),Vector2.ZERO,false)
			check(core.interaction_control_mode and menu.indicator.is_visible_in_tree() and menu.depth_slider.is_visible_in_tree() and menu.reset_button.is_visible_in_tree(),"controls")
			check(not hud._root_ui.visible and not hud._touch.visible and not menu.open_button.visible and not menu.observe_button.visible,"minimal")
			var yaw: float = p._tp_yaw_goal
			var angles: Vector3 = p._pair_angles
			var dot: Vector2 = menu.indicator.dot()
			drag(Vector2(120,160),Vector2(45,20),false)
			check(core.control_xy.x>0 and menu.indicator.dot()!=dot,"mouse")
			var before := core.control_xy
			drag(Vector2(120,160),Vector2(20,45),true)
			check(core.control_xy.y>before.y,"touch")
			before = core.control_xy
			drag(menu.depth_slider.get_global_rect().get_center(),Vector2(-180,60),false)
			check(core.control_xy==before and core.control_depth<0,"slider capture")
			drag(menu.depth_slider.get_global_rect().get_center(),Vector2(-180,60),true)
			check(core.control_xy==before,"touch slider capture")
			drag(Vector2(100,120),Vector2(1900,1200),false)
			check(core.control_xy==Vector2.ONE,"clamped")
			check(p._tp_yaw_goal==yaw and p._pair_angles==angles,"camera")
			menu.reset_button.pressed.emit()
			check(clean(core) and menu.indicator.dot()==dot,"reset")
			core.phase = .59
			var base := sample_pose(core)
			core.control_xy = Vector2(.55,-.45)
			var moved := sample_pose(core)
			var rig = core.receiver.get_organs()
			var insertion: float = rig.tools.fist_depth if core.fist else 0.
			menu.depth_slider.value = -.75
			var pressed := sample_pose(core)
			if core.fist:
				check(insertion-rig.tools.fist_depth>.01,label+" rig depth")
			var planar := base.distance_to(moved)*1000
			var depth := moved.distance_to(pressed)*1000
			print(label," xy_mm=",snappedf(planar,.01)," depth_mm=",snappedf(depth,.01))
			check(planar>3 and depth>2,label+" motion")
			menu.depth_slider.value = -.5
			core._solve(core._config.clip,.01,1.)
			var retained := core.offset
			var goal := Vector3(core.control_xy.x,core.control_xy.y,core.control_depth)
			check(retained.distance_to(goal)>.05,label+" smoothing in progress")
			drag(menu.control_button.get_global_rect().get_center(),Vector2.ZERO,false)
			check(core.control_xy==Vector2(.55,-.45) and core.control_depth==goal.z and core.offset==retained,label+" retained")
			check(not core.interaction_control_mode and p.pair_observing and hud._root_ui.visible and hud._touch.visible==touch and menu.observe_button.visible,"restore")
			var watched := sample_pose(core)
			check(core.offset.distance_to(goal)<.001 and watched.distance_to(base)>.003,label+" observe displaced")
			menu.control_button.pressed.emit()
			check(menu.indicator.visible and menu.indicator.xy==core.control_xy and menu.indicator.dot()!=dot and is_equal_approx(menu.depth_slider.value,goal.z),label+" reopen")
			menu.reset_button.pressed.emit()
			check(clean(core) and menu.indicator.dot()==dot and menu.depth_slider.value==0,label+" reset retained")
			core.control_xy = Vector2.ONE
			menu.depth_slider.value = 1
			sample_pose(core)
			if role=="actor":
				core.abort()
			else:
				core.finish()
				core._process(.81)
			check(clean(core) and not core.interaction_control_mode and not menu.indicator.visible and hud._root_ui.visible,"cleanup")
	var ids := core.registry.keys()
	core.begin(ids[0],c)
	menu.refresh(sys)
	menu.control_button.pressed.emit()
	core.control_xy = Vector2.ONE
	core.control_depth = 1
	core._process(.81)
	core._process(.81)
	check(core.offset!=Vector3.ZERO,"switch setup")
	menu.control_button.pressed.emit()
	menu.choose(ids[1])
	core._process(.81)
	check(core.interaction_id==ids[1] and clean(core) and not core.interaction_control_mode,"switch")
	core.abort()
	print("v0620_pair_control_mode_check: fails=",fails)
	quit(int(fails>0))


func clean(core: Core) -> bool:
	return core.control_xy==Vector2.ZERO and core.control_depth==0 and core.offset==Vector3.ZERO


func sample_pose(core: Core) -> Vector3:
	core._solve(core._config.clip,.5,1.)
	if core.stomp:
		return core.stomp.ball
	if core.navel:
		return core.navel.tip
	if core.fist:
		var sk: Skeleton3D = core.actor.get_skeleton()
		return sk.to_global(Core.Fingers.pad(sk,"R_Hand_a"))
	return core.snapshots[1].pelvis_front.p


func drag(pos: Vector2, delta: Vector2, touch: bool) -> void:
	var down: InputEvent = InputEventScreenTouch.new() if touch else InputEventMouseButton.new()
	var motion: InputEvent = InputEventScreenDrag.new() if touch else InputEventMouseMotion.new()
	if not touch:
		down.button_index = MOUSE_BUTTON_LEFT
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	down.position = pos
	down.pressed = true
	root.push_input(down,true)
	motion.position = pos+delta
	motion.relative = delta
	root.push_input(motion,true)
	down.position = pos+delta
	down.pressed = false
	root.push_input(down,true)
