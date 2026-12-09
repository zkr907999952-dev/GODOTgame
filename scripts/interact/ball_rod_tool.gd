extends Node
## 长柄金属球：镀铬圆杆 + 末端圆球，直径滑条同时改外形和碰撞。
## 拖拽插入阴道，通道被球环弹性撑开；宫颈是阻力闸门，突破后宫腔和子宫被撑开。
class_name BallRodTool

const ChromeScript := preload("res://scripts/surgery/speculum_mesh.gd")
const InserterScript := preload("res://scripts/body/vulva/sphere_inserter.gd")
const LinkScript := preload("res://scripts/interact/extracted_uterus_link.gd")
const AdnexaChain := preload("res://scripts/surgery/adnexa_chain.gd")

const DIAMETER_MIN := 0.012
const DIAMETER_MAX := 0.044  # 0.4.39：32 → 44 mm
const DIAMETER_DEFAULT := 0.020
const SHAFT_RADIUS := 0.004
const SHAFT_CLEARANCE := 0.0065  # 杆半径 + 2.5 mm，管壁始终包住杆
const MAX_TILT_ANT := 0.9599310885968813  # 55°，向腹壁
const MAX_TILT_POST := 0.17453292519943295  # 10°，向背部
const MAX_TILT_LAT := 0.17453292519943295  # 10°，左右
const INIT_TILT_AP := 0.3490658503988659  # 20°：刚插入 / 精确控制「复位」后的初始前倾（向腹壁）
const MAX_SLIDE := 0.009  # 9 mm，支点/外口允许的侧向平移
const LIFT_CONTACT_RAISE := 0.008  # 公式回退时再往宫底提 8 mm
const BALL_FUNDUS_GAP := 0.0008  # 顶升时球前表面到可见宫底内壁的目标间隙
const SHAFT_LEN := 0.18
const OS_REST_R := 0.0049

signal diameter_changed(diameter: float)
signal breakthrough(entered: bool)
## 0.4.12：大球在宫腔里被强行扯出 → 宫颈卡住球，子宫跟着脱垂（caught = true）；released = 球最终脱出宫颈。
signal prolapse_caught(caught: bool)

var mode: Node
var organs: Node
var player: Node

var diameter: float = DIAMETER_DEFAULT
var depth: float = -0.04
var lateral: Vector3 = Vector3.ZERO
var dragging := false
var through_cervix := false
var cervix_pressure := 0.0
var cervix_pulse := 0.0
var residual := 0.0
var last_step_usec := 0
var breakthrough_count := 0
var last_breakthrough_in := false
var jolt := Vector3.ZERO
var jolt_time := 0.0
var uterus_distend := 0.0
# 0.4.12 子宫脱垂触发 #1
var caught := false                 # 球卡在宫颈里，正拖着子宫
var last_pull_speed := 0.0          # 往外扯的速度（m/s，按期望深度的变化）
var last_pull_force := 0.0          # 被宫颈挡住的行程（m）
var prolapse_trigger_count := 0
var _last_desired := INF
var _caught_target := Vector3.ZERO
var _clamp_reason := "无"
# 0.4.27：拖拽用屏幕增量映射到插入轴，顶到宫底后再往同一方向拖仍能增加 desired。
var _drag_screen_on := false
var _drag_screen0 := Vector2.ZERO
var _drag_depth0 := 0.0
var _drag_screen_in := Vector2.ZERO
var _drag_mpp := 0.0
# 脱垂滞回：只有明确悬挂过再被顶回，才切回体内，避免刚触发就复位造成闪烁。
var _prolapse_latch := false
var approach_on := true
const APPROACH_LEN := 0.035  # 0.4.40：球前缘离宫颈 35 mm 起，宫颈/子宫逐渐摆到杆轴上（预插入同轴）
const VAG_ROOM := 0.002  # 0.4.40：阴道整体更宽敞：撑开半径 = 球半径 + 2 mm + 6%·球半径
const VAG_ROOM_K := 0.06
const UTER_BALL_GAIN := 0.10  # 0.4.40：球撑开子宫加强：撑开半径 = 球半径 ×(1+10%) + 1.5 mm
const UTER_BALL_ADD := 0.0015
const PULL_SHIFT_K := 0.3  # 0.4.39：快脱开时球最多沿宫颈轴向外口挪动 0.3 个半径
const PROLAPSE_LATCH := 0.018
const PROLAPSE_RELEASE := 0.005

var _root: Node3D
var _tip_mi: MeshInstance3D
var _shaft_mi: MeshInstance3D
var _sphere_mesh: SphereMesh
var _cyl_mesh: CylinderMesh
var _area: Area3D
var _shape: SphereShape3D
var _inserter: RefCounted
var _parked := true
var _prev_tip: Vector3 = Vector3.ZERO
var _have_prev_tip := false
var _stir_world: Vector3 = Vector3.ZERO
var _straighten := 0.0
var _fundus_lift := 0.0
const FUNDUS_LIFT_MAX := 0.200
var _debug_dt := 0.0
var precision_mode := false
var angle_lock := true
var _tilt_ap := 0.0  # 弧度，+ 向腹壁，- 向背部
var _tilt_lr := 0.0  # 弧度，+ 向模型右侧
var _pivot_slide := Vector3.ZERO
## 0.4.36：插入点（阴道口支点）是否允许平移。默认关闭：只绕外口转角度，不平移。
var pivot_move_enabled := false
var _lat_applied := Vector3.ZERO
var _tilts_from_input := false
## 0.4.17（t5u）：子宫被手术扯出体外时，杆经阴道 → 过渡管 → 宫颈进到体外子宫，并可把它带回接脱垂。
var _link: RefCounted = null
var _bent_shaft: MeshInstance3D = null


func setup(p_mode: Node, p_organs: Node, p_player: Node) -> void:
	mode = p_mode
	organs = p_organs
	player = p_player
	_build_mesh()
	_link = LinkScript.new(self)
	set_physics_process(true)


func activate() -> void:
	_parked = true
	through_cervix = false
	cervix_pressure = 0.0
	cervix_pulse = 0.0
	residual = 0.0
	uterus_distend = 0.0
	depth = -0.04 - radius()
	lateral = Vector3.ZERO
	_tilt_ap = 0.0
	_tilt_lr = 0.0
	_pivot_slide = Vector3.ZERO
	_lat_applied = Vector3.ZERO
	_tilts_from_input = false
	_update_pelvis_fix()
	_set_initial_pose()
	dragging = false
	_have_prev_tip = false
	_stir_world = Vector3.ZERO
	_straighten = 0.0
	_fundus_lift = 0.0
	precision_mode = false
	angle_lock = true
	_update_pelvis_fix()
	if _root:
		_root.visible = true
	_sync_pose(0.0)
	_apply_deform()


## GB-28：检查床上把休息外口对到阴唇张开处（见 OrganRig.set_rod_pelvis_fix）；非床场景保持原样。
func _update_pelvis_fix() -> void:
	if organs == null or not organs.has_method("set_rod_pelvis_fix"):
		return
	var on := false
	if mode and mode.has_method("_on_bed"):
		on = bool(mode.call("_on_bed"))
	organs.call("set_rod_pelvis_fix", on)


func deactivate() -> void:
	if organs and is_instance_valid(organs) and organs.has_method("set_rod_pelvis_fix"):
		organs.call("set_rod_pelvis_fix", false)
	if caught:
		_release_catch(false)
	if _link:
		if bool(_link.get("reeling")):
			_link.call("cancel_reel")
		_link.call("clear")
	if _bent_shaft:
		_bent_shaft.visible = false
	dragging = false
	through_cervix = false
	cervix_pressure = 0.0
	residual = 0.0
	uterus_distend = 0.0
	_fundus_lift = 0.0
	_tilt_ap = 0.0
	_tilt_lr = 0.0
	_pivot_slide = Vector3.ZERO
	_lat_applied = Vector3.ZERO
	_tilts_from_input = false
	precision_mode = false
	angle_lock = true
	if organs:
		if organs.has_method("clear_uterus_belly_bulge"):
			organs.call("clear_uterus_belly_bulge")
		if organs.has_method("clear_canal_dilate"):
			organs.call("clear_canal_dilate")
		if organs.has_method("clear_uterus_ball"):
			organs.call("clear_uterus_ball")
		if organs.has_method("clear_canal_stir"):
			organs.call("clear_canal_stir")
		if organs.has_method("clear_canal_follow"):
			organs.call("clear_canal_follow")
		if organs.has_method("clear_uterus_straighten"):
			organs.call("clear_uterus_straighten")
		if organs.has_method("clear_fundus_lift"):
			organs.call("clear_fundus_lift")
		if organs.get("vulva") and organs.vulva.has_method("set_inserter") and not _prolapse_owns_introitus():
			organs.vulva.call("set_inserter", null)
	if _root:
		_root.visible = false


func _exit_tree() -> void:
	deactivate()
	if _root and is_instance_valid(_root):
		_root.queue_free()
		_root = null


func radius() -> float:
	return diameter * 0.5


func collider_radius() -> float:
	return _shape.radius if _shape else radius()


func tip_world() -> Vector3:
	return _root.global_position if _root else Vector3.ZERO


func is_in_uterus() -> bool:
	return through_cervix and depth > _gate_depth()


## 0.4.17：杆正走在通往体外子宫的路径上（插入阶段，不含带回）。
func _link_on() -> bool:
	return _ensure_link_ready() and not bool(_link.get("reeling"))


## 子宫正悬挂在体外：必要时立刻重建路径，避免第一帧 path 为空时把球当普通体内宫颈弹出。
func _ensure_link_ready() -> bool:
	if _link == null:
		return false
	if _link.call("soft") == null:
		return false
	if (_link.get("path") as PackedVector3Array).size() < 2:
		_link.call("update", 0.0)
	return (_link.get("path") as PackedVector3Array).size() >= 2


func _link_reeling() -> bool:
	return _link != null and bool(_link.get("reeling"))


func link() -> RefCounted:
	return _link


## 宫颈闸门的深度：平时 = 阴道长；子宫在体外时 = 路径上体外宫颈口的位置。
func _gate_depth() -> float:
	if _link_on():
		return float(_link.get("s_cervix"))
	return _cervix_depth()


func _axis_world_canal() -> Vector3:
	return _axis_world()


func set_diameter(d: float) -> void:
	diameter = clampf(d, DIAMETER_MIN, DIAMETER_MAX)
	_sync_visual()
	diameter_changed.emit(diameter)
	if _link_reeling() and not bool(_link.get("reel_push")):
		var pc0 := _prolapse()
		var pp0: Resource = pc0.get("params") if pc0 else null
		var cap0 := float(pp0.get("cervix_capacity_r")) * float(pp0.get("catch_ratio")) if pp0 else 0.0105 * 1.08
		if radius() < cap0:
			_link.call("cancel_reel")
	# 卡住时把球缩到宫颈能放过的大小：球从宫颈滑出，子宫停在当前脱垂等级。
	if caught:
		var pc := _prolapse()
		var pp: Resource = pc.get("params") if pc else null
		var cap := float(pp.get("cervix_capacity_r")) * float(pp.get("catch_ratio")) if pp else 0.0
		if radius() < cap:
			_release_catch(true)
			return
	_apply_deform()


func begin_drag(_screen: Vector2, origin: Vector3, dir: Vector3) -> bool:
	if _root == null or not _root.visible:
		activate()
	dragging = true
	_last_desired = INF
	_begin_screen_drag(_screen)
	if caught:
		if _should_leave_caught_to_body():
			_finish_prolapse_to_body()
		else:
			var pc := _prolapse()
			if pc:
				pc.call("begin_drive", "ball_rod", 0, _caught_pointer(origin, dir), true)
			_drive_caught(origin, dir)
			return true
	if _link_reeling():
		_link.call("reel_to", _desired_for_drag(_screen, origin, dir), 0.016)
		_update_bent_shaft()
		return true
	_move_from_ray(origin, dir, 1.0, _screen)
	return true


func update_drag(_screen: Vector2, origin: Vector3, dir: Vector3) -> void:
	if not dragging:
		return
	if caught:
		if _should_leave_caught_to_body():
			_finish_prolapse_to_body()
		else:
			_drive_caught(origin, dir)
			return
	if _link_reeling():
		var dt0 := 0.016
		if Engine.get_main_loop() and Engine.get_main_loop().root:
			dt0 = clampf(float(Engine.get_main_loop().root.get_process_delta_time()), 0.004, 0.05)
		_link.call("reel_to", _desired_for_drag(_screen, origin, dir), dt0)
		_update_bent_shaft()
		return
	_move_from_ray(origin, dir, 1.0, _screen)


func end_drag() -> void:
	dragging = false
	_last_desired = INF
	_drag_screen_on = false
	if caught:
		# 松手：子宫停在已达到的等级挂着甩，球仍卡在宫颈里，可以再拖。
		var pc := _prolapse()
		if pc:
			pc.call("end_drive")


## 预设计算拖拽点（自检 / 输入共用）。
func project_pointer(origin: Vector3, dir: Vector3) -> Vector3:
	var opening := _opening_world()
	var axis := _axis_world()
	var up := _up_world()
	var preset := str(mode.call("current_preset")) if mode and mode.has_method("current_preset") else "free"
	if opening.length_squared() < 1e-12 or axis.length_squared() < 1e-12 or dir.length_squared() < 1e-12:
		return tip_world()
	var d := dir.normalized()
	if preset == "introitus":
		# 视线与阴道轴线的最近点：屏幕中央是深处，四周是外口，拖向中心即插入。
		return _closest_on_canal(origin, d, opening, axis, up)
	# 小腹 / 自由：投到含轴线、尽量侧对相机的平面上。
	# 0.4.21：投影平面要能落在宫底再往里（顶升行程内）。以前只允许到阴道长度+6 cm，
	# 并且平面钉在当前深度上，指针再往里拖也增加不了沿轴深度，所以真拖时顶升几乎不发生。
	var cam_fwd := d
	if player and player.has_method("get_camera"):
		var cam: Camera3D = player.call("get_camera")
		if cam:
			cam_fwd = -cam.global_transform.basis.z
	var n := axis.cross(cam_fwd.cross(axis))
	if n.length_squared() < 1e-8:
		n = up
	n = n.normalized()
	var plane_p := opening + axis * clampf(depth + 0.06, -0.05, _pointer_max_along())
	var den := d.dot(n)
	if absf(den) < 1e-5:
		return _closest_on_canal(origin, d, opening, axis, up)
	var t := (plane_p - origin).dot(n) / den
	t = clampf(t, 0.02, 2.4)
	return origin + d * t


func apply_desired_depth(desired: float, dt: float = 0.016) -> void:
	if _link_reeling():
		_link.call("reel_to", desired, dt)
		if _link_reeling():
			_apply_deform()
		return
	_apply_depth_gate(desired, dt)
	_sync_pose(dt)
	_apply_deform()


func debug_set_depth(s: float) -> void:
	# 测试布置：直接放到该深度，不走宫颈闸门。
	depth = s
	lateral = Vector3.ZERO
	_tilt_ap = 0.0
	_tilt_lr = 0.0
	_pivot_slide = Vector3.ZERO
	_lat_applied = Vector3.ZERO
	_tilts_from_input = false
	if _link and not _link_reeling():
		_link.call("update", 0.0)
	var cerv := _gate_depth()
	through_cervix = s > cerv + radius() * 0.4
	cervix_pressure = 0.0
	_have_prev_tip = false
	_stir_world = Vector3.ZERO
	_debug_dt = 0.5
	_sync_pose(0.0)
	_apply_deform()
	_debug_dt = 0.0


func debug_step_lateral(offset_world: Vector3, dt: float = 0.016) -> void:
	_debug_dt = maxf(dt, 1e-4)
	_prev_tip = tip_world()
	_have_prev_tip = true
	var axis := _inward_axis_world()
	var lat := offset_world - axis * offset_world.dot(axis)
	lateral = lat
	_sync_pose(0.0)
	_apply_deform()
	_debug_dt = 0.0


func debug_settle(dt: float = 0.25) -> void:
	# 杆停下后让搅动位移回弹（目标速度为 0）。
	_debug_dt = maxf(dt, 1e-4)
	_prev_tip = tip_world()
	_have_prev_tip = true
	_apply_deform()
	_debug_dt = 0.0


func debug_stir_offset() -> Vector3:
	return _stir_world


func debug_straighten() -> float:
	return _straighten


func debug_fundus_lift() -> float:
	return _fundus_lift


func fundus_contact_depth() -> float:
	return _fundus_contact_depth()


func _in_uterine_cavity() -> bool:
	# 必须已经突破宫颈，并且球心已经进到宫腔内（过宫颈一个可见余量）。
	if not through_cervix or caught:
		return false
	return depth > _cervix_depth() + maxf(radius() * 0.35, 0.006)


func debug_push_depth(desired: float, dt: float = 0.05) -> void:
	# 测试：走闸门之后的深度逻辑（含宫底顶起），可连推多帧。
	_debug_dt = maxf(dt, 1e-4)
	apply_desired_depth(desired, _debug_dt)
	_debug_dt = 0.0


func debug_fundus_lift_m() -> float:
	return _fundus_lift


func debug_last_desired() -> float:
	return _last_desired


func debug_shaft_is_straight() -> bool:
	if _bent_shaft and is_instance_valid(_bent_shaft) and _bent_shaft.visible:
		return false
	if _shaft_mi and not _shaft_mi.visible:
		return false
	return true


func debug_shaft_axis() -> Vector3:
	if _root and is_instance_valid(_root):
		return _root.global_transform.basis.z.normalized()
	return _axis_world()



func debug_visible_uterus_center() -> Vector3:
	# 透视里能看到的体内静态子宫网格的世界质心（不是隐藏代理）。
	if organs == null or not organs.has_method("viscera_meshes"):
		return Vector3.ZERO
	var acc := Vector3.ZERO
	var n := 0
	for mi in organs.call("viscera_meshes", "uterus"):
		if mi is MeshInstance3D and (mi as MeshInstance3D).mesh and (mi as MeshInstance3D).visible:
			var xf: Transform3D = (mi as MeshInstance3D).global_transform
			var ab: AABB = (mi as MeshInstance3D).mesh.get_aabb()
			acc += xf * ab.get_center()
			n += 1
	return acc / float(n) if n > 0 else Vector3.ZERO


func _inward_axis_world() -> Vector3:
	# 插入正向：休息通道外口→宫颈（朝体内），不跟悬挂路径或反转的蒙皮轴。
	# 不要回退到 _axis_world()，避免与体内轴统一后互相递归。
	if organs and organs.has_method("canal_inward_axis_world"):
		var ax: Vector3 = organs.call("canal_inward_axis_world")
		if ax.length_squared() > 1e-8:
			return ax.normalized()
	return Vector3(0, 1, 0)


func _fundus_contact_depth() -> float:
	# 球前表面碰到「已拉直、未顶升」的可见宫腔内壁时的球心深度。
	# 宫腔顶点就是内壁，不再另减壁厚。
	var r := radius()
	if _link_on():
		return float(_link.call("fundus_contact_depth", r))
	var opening := _opening_world() + pivot_slide_world()
	var axis := rod_axis_world()
	var cap := -1.0
	if organs and organs.has_method("cavity_ball_center_cap"):
		cap = float(organs.call("cavity_ball_center_cap", opening, axis, r, true))
		if cap > 0.04 and _fundus_lift > 1e-5:
			cap -= _fundus_lift
	if cap > 0.04:
		return maxf(cap - BALL_FUNDUS_GAP, _cervix_depth() + r + 0.008)
	var wall := -1.0
	if organs and organs.has_method("visible_fundus_inner_along"):
		wall = float(organs.call("visible_fundus_inner_along", opening, axis, false))
	elif organs and organs.has_method("cavity_fundus_along_world"):
		wall = float(organs.call("cavity_fundus_along_world", opening, axis, true))
		if wall > 0.04 and _fundus_lift > 1e-5:
			wall -= _fundus_lift
	if wall > 0.04:
		return maxf(wall - r - BALL_FUNDUS_GAP, _cervix_depth() + r + 0.008)
	# 回退：拉直后的休息宫腔长度。
	var wall_t := 0.0032
	if organs and organs.get("meta") is Dictionary and (organs.meta as Dictionary).has("uterus_cavity"):
		var uc = organs.meta["uterus_cavity"]
		if uc is Dictionary:
			wall_t = maxf(float(uc.get("wall_m", wall_t)), 0.0025) + 0.0006
	var cerv := _cervix_depth()
	var uter_len := 0.0
	if organs and organs.has_method("cavity_canal_len_from_cervix"):
		uter_len = float(organs.call("cavity_canal_len_from_cervix"))
	if uter_len < 0.025:
		uter_len = maxf(_uterus_rest_len(), 0.04)
	return cerv + uter_len - wall_t - r - 0.003 + LIFT_CONTACT_RAISE


func _update_fundus_lift(desired: float, dt: float) -> void:
	# 先按当前拉直把宫体摆到杆轴上，再量可见宫底，避免用未拉直的前倾宫底把触壁算浅。
	if not _link_on() and through_cervix and not caught:
		_nudge_straighten_for_contact(dt)
	var contact0 := _fundus_contact_depth()
	if _link_on():
		# 体外悬挂阶段：柔体沿杆顶回，体内静态顶升先清掉，避免两套位移叠在一起。
		_fundus_lift = 0.0
		if organs and organs.has_method("clear_fundus_lift"):
			organs.call("clear_fundus_lift")
		var push := 0.0
		if through_cervix and not caught and desired > contact0:
			push = clampf(desired - contact0, 0.0, FUNDUS_LIFT_MAX)
		if _link.has_method("set_fundus_push"):
			_link.call("set_fundus_push", push)
		return
	# 0.4.24：正常体内、悬挂顶回交接后，都走同一套宫底顶升（沿休息插入轴朝体内）。
	var want := 0.0
	# 0.4.36：球必须整个过了宫颈（球心 ≥ 宫颈 + 半径）并碰到可见宫底才顶升；位移 = 超出触底点的深度。
	if _in_uterine_cavity() and depth >= _cervix_depth() + radius() - 0.001 and desired > contact0:
		want = clampf(desired - contact0, 0.0, FUNDUS_LIFT_MAX)
	if dt <= 1e-5:
		dt = 0.016
	# 顶升要紧跟球，避免插值落后在宫底前留下可见空隙。
	if dt >= 0.08 or want >= _fundus_lift - 1e-6:
		_fundus_lift = want
	else:
		var k := 1.0 - exp(-dt * 28.0)
		_fundus_lift = lerpf(_fundus_lift, want, k)
	if _fundus_lift < 1e-5:
		_fundus_lift = 0.0
	# 先把可见宫体实例移到本帧的顶升位置，再按已位移的宫腔内壁钳制球深。
	_push_visible_fundus_pose()
	if _in_uterine_cavity():
		var wall_d := contact0 + _fundus_lift
		var opening := _opening_world() + pivot_slide_world()
		var axis := rod_axis_world()
		if organs and organs.has_method("cavity_ball_center_cap"):
			var cap := float(organs.call("cavity_ball_center_cap", opening, axis, radius(), true))
			if cap > 0.04:
				wall_d = cap - BALL_FUNDUS_GAP
		elif organs and organs.has_method("cavity_fundus_along_world"):
			var lifted_wall := float(organs.call("cavity_fundus_along_world", opening, axis, true))
			if lifted_wall > 0.04:
				wall_d = lifted_wall - radius() - BALL_FUNDUS_GAP
		if _fundus_lift > 1e-5 and desired >= contact0 - 0.002:
			# 顶升过程中球前表面始终贴住可见宫底内壁。
			depth = wall_d
			_clamp_reason = "顶升中"
		elif depth > wall_d:
			depth = wall_d
			_clamp_reason = "宫底+顶升"
		else:
			_clamp_reason = "无" if desired <= contact0 else "待顶升"
		_sync_pose(0.0)
		if _fundus_lift > 1e-5 and organs.has_method("debug_ball_cavity_enclosure"):
			var enc2: Dictionary = organs.call("debug_ball_cavity_enclosure", tip_world(), radius(), opening, axis)
			var clr := float(enc2.get("clearance", enc2.get("gap", 0.0)))
			# 若最近内壁余量略大，再沿杆补进，保持贴住（不超过 1 mm）。
			if clr > 0.001:
				depth = minf(wall_d + (clr - 0.0007), depth + (clr - 0.0007))
				_sync_pose(0.0)
	elif not through_cervix:
		_clamp_reason = "未过宫颈"


func _nudge_straighten_for_contact(dt: float) -> void:
	if organs == null:
		return
	var cerv_s := _cervix_depth()
	var r := radius()
	if depth <= cerv_s - r * 0.2:
		return
	# 进宫腔后尽快拉直，触壁前只旋转不对宫体做轴向平移。
	if dt <= 1e-5:
		dt = 0.016
	var want := 1.0 if (_fundus_lift > 1e-4 or depth >= cerv_s + 0.012) else clampf((depth - cerv_s) / 0.012, 0.0, 1.0)
	if dt >= 0.08:
		_straighten = want
	else:
		var ks := 1.0 - exp(-dt * 10.0)
		_straighten = lerpf(_straighten, want, ks)
	if _straighten > 0.01 and organs.has_method("set_uterus_straighten"):
		var canal: Dictionary = organs.call("canal_rest") if organs.has_method("canal_rest") else {}
		var xf: Transform3D = organs.get("_frame") if organs.get("_frame") != null else Transform3D.IDENTITY
		var cerv_ab: Vector3 = canal.get("cervix_ab", Vector3.ZERO)
		var rest_ax: Vector3 = organs.call("uterus_rest_axis_ab") if organs.has_method("uterus_rest_axis_ab") else Vector3(0, 1, 0)
		var rod_w := rod_axis_world()
		var rod_ax := xf.basis.inverse() * rod_w if rod_w.length_squared() > 1e-8 else rest_ax
		if rod_ax.length_squared() > 1e-8:
			rod_ax = rod_ax.normalized()
		if organs.has_method("set_cervix_follow_world"):
			organs.call("set_cervix_follow_world", _opening_world() + pivot_slide_world() + rod_w.normalized() * cerv_s if rod_w.length_squared() > 1e-8 else _opening_world())
		organs.call("set_uterus_straighten", _straighten, cerv_ab, rest_ax, rod_ax, maxf(_uterus_rest_len(), 0.04))
		# 拉直后先不要带着旧的顶升；真正的顶升量在下面重算后再推。
		if _fundus_lift <= 1e-5 and organs.has_method("clear_fundus_lift"):
			# 只刷新实例旋转/跟随，保持 lift=0。
			pass


func _push_visible_fundus_pose() -> void:
	if organs == null:
		return
	if _fundus_lift > 1e-5 and organs.has_method("set_fundus_lift"):
		var opening_ab := Vector3.ZERO
		var cerv_ab := Vector3.ZERO
		var axis_ab := Vector3(0, 1, 0)
		var canal: Dictionary = organs.call("canal_rest") if organs.has_method("canal_rest") else {}
		if canal.is_empty() and organs.has_method("vagina_canal"):
			canal = organs.call("vagina_canal")
		opening_ab = canal.get("opening_ab", opening_ab)
		cerv_ab = canal.get("cervix_ab", cerv_ab)
		var xf: Transform3D = organs.get("_frame") if organs.get("_frame") != null else Transform3D.IDENTITY
		var rod_ab: Vector3 = xf.basis.inverse() * rod_axis_world()
		if rod_ab.length_squared() > 1e-10:
			axis_ab = rod_ab.normalized()
		else:
			axis_ab = canal.get("axis_ab", axis_ab)
		organs.call("set_fundus_lift", _fundus_lift, opening_ab, cerv_ab, axis_ab)
	elif organs.has_method("clear_fundus_lift"):
		organs.call("clear_fundus_lift")


func _clamp_ball_in_visible_cavity() -> void:
	# 任意摆角下把球限制在可见宫腔内：轴向贴宫底；若已穿入侧壁则沿杆收回。
	if organs == null or not organs.has_method("debug_ball_cavity_enclosure"):
		return
	var opening := _opening_world() + pivot_slide_world()
	var axis := rod_axis_world()
	if axis.length_squared() < 1e-10:
		return
	var r := radius()
	for _i in 8:
		_sync_pose(0.0)
		var tip := tip_world() if _root else (opening + axis * depth)
		var enc: Dictionary = organs.call("debug_ball_cavity_enclosure", tip, r, opening, axis)
		var wall := float(enc.get("wall", -1.0))
		if wall > 0.04:
			var along_cap := wall - r - BALL_FUNDUS_GAP
			if depth > along_cap + 1e-5:
				depth = along_cap
				continue
		var min_d := float(enc.get("min_vert_dist", 99.0))
		var cav_r := float(enc.get("cavity_r", 0.0))
		var radial := float(enc.get("radial", 0.0))
		var need := 0.0
		if min_d < r - 0.0008:
			need = maxf(need, r - min_d)
		if cav_r > 0.004 and radial + r > cav_r + 0.0008:
			need = maxf(need, radial + r - cav_r)
		if need <= 1e-5:
			break
		depth = maxf(_cervix_depth() + r * 0.4, depth - need)


func debug_ball_fundus_gap() -> Dictionary:
	var opening := _opening_world() + pivot_slide_world()
	var axis := rod_axis_world()
	var tip := tip_world() if _root else (opening + axis * depth)
	var out := {"gap": 99.0, "wall": -1.0, "tip_along": 0.0, "radius": radius(), "lift": _fundus_lift, "contact0": _fundus_contact_depth(), "inside": false}
	if organs and organs.has_method("debug_ball_cavity_enclosure"):
		var enc: Dictionary = organs.call("debug_ball_cavity_enclosure", tip, radius(), opening, axis)
		out.merge(enc, true)
	return out


func debug_add_pressure(p: float) -> void:
	cervix_pressure += p


func debug_reset_gate() -> void:
	through_cervix = false
	cervix_pressure = 0.0
	breakthrough_count = 0


func cervix_threshold() -> float:
	# 随球直径明显变高：12 mm 约 1.7 cm 被挡住的行程，44 mm 约 5.1 cm。
	return 0.010 + 1.15 * radius()


func canal_radius_at_ball() -> float:
	if organs and organs.has_method("canal_dilate_radius_at"):
		return float(organs.call("canal_dilate_radius_at", depth))
	return 0.0


func consume_breakthrough() -> bool:
	if breakthrough_count > 0:
		return true
	return false


func _build_mesh() -> void:
	_root = Node3D.new()
	_root.name = "BallRod"
	if organs:
		organs.add_child(_root)
	else:
		add_child(_root)
	var mat: StandardMaterial3D = ChromeScript.chrome_material()
	_sphere_mesh = SphereMesh.new()
	_sphere_mesh.radial_segments = 16
	_sphere_mesh.rings = 8
	_tip_mi = MeshInstance3D.new()
	_tip_mi.name = "Tip"
	_tip_mi.mesh = _sphere_mesh
	_tip_mi.material_override = mat
	_tip_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(_tip_mi)
	_cyl_mesh = CylinderMesh.new()
	_cyl_mesh.radial_segments = 12
	_cyl_mesh.rings = 1
	_cyl_mesh.top_radius = SHAFT_RADIUS
	_cyl_mesh.bottom_radius = SHAFT_RADIUS
	_cyl_mesh.height = SHAFT_LEN
	_shaft_mi = MeshInstance3D.new()
	_shaft_mi.name = "Shaft"
	_shaft_mi.mesh = _cyl_mesh
	_shaft_mi.material_override = mat
	_shaft_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 局部 +Z 朝宫颈；杆沿 -Z 向外。Cylinder 默认沿 +Y，先转到 -Z。
	_shaft_mi.rotation_degrees = Vector3(90, 0, 0)
	_root.add_child(_shaft_mi)
	_area = Area3D.new()
	_area.name = "TipCollider"
	_area.monitorable = false
	_area.monitoring = false
	_shape = SphereShape3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = _shape
	_area.add_child(cs)
	_root.add_child(_area)
	_sync_visual()
	_root.visible = true


func _sync_visual() -> void:
	var r := radius()
	if _sphere_mesh:
		_sphere_mesh.radius = r
		_sphere_mesh.height = r * 2.0
	if _shape:
		_shape.radius = r
	if _shaft_mi:
		_shaft_mi.position = Vector3(0, 0, -(r * 0.12 + SHAFT_LEN * 0.5))


func fill_insert() -> Dictionary:
	# 断面填充用的钢球+杆解析截形（球心、向内轴、杆半径/长度）。
	var ax := Vector3.ZERO
	if _root and is_instance_valid(_root):
		ax = _root.global_transform.basis.z.normalized()
	else:
		ax = _axis_world()
		if ax.length_squared() > 1e-12:
			ax = ax.normalized()
	return {
		"center": tip_world(),
		"radius": radius(),
		"axis": ax,
		"shaft_radius": SHAFT_RADIUS,
		"shaft_len": SHAFT_LEN,
	}


func _rest_opening_world() -> Vector3:
	# 休息外口（腹部坐标系），不跟悬挂/脱垂后仍外翻的蒙皮外口。
	if organs and organs.has_method("canal_rest") and organs.has_method("abdomen_frame"):
		var d: Dictionary = organs.call("canal_rest")
		if not d.is_empty() and d.has("opening_ab"):
			var xf: Transform3D = organs.call("abdomen_frame")
			return xf * (d["opening_ab"] as Vector3)
	if mode and mode.has_method("introitus_world"):
		return mode.call("introitus_world")
	return Vector3.ZERO


func _opening_world() -> Vector3:
	# 杆的深度/投影一律用休息外口，避免顶回后蒙皮外口把 (p-opening)·axis 的符号弄反。
	var rest := _rest_opening_world()
	if rest.length_squared() > 1e-12:
		return rest
	if mode and mode.has_method("introitus_world"):
		return mode.call("introitus_world")
	return Vector3.ZERO


func _axis_world() -> Vector3:
	# 体内与顶回交接后一律用休息插入轴（外口→宫颈）。悬挂路径的位姿由 link.point_at / tangent_at 给出。
	return _inward_axis_world()


## 刚性直杆当前朝向：以阴道口为支点，按非对称摆角限制转向。
func rod_axis_world() -> Vector3:
	var rest := _inward_axis_world()
	return _axis_from_tilts(rest, _tilt_ap, _tilt_lr)


func rod_tilt_angle() -> float:
	var rest := _inward_axis_world()
	var rod := rod_axis_world()
	if rest.length_squared() < 1e-10 or rod.length_squared() < 1e-10:
		return 0.0
	return acos(clampf(rest.normalized().dot(rod.normalized()), -1.0, 1.0))


## 支点相对休息外口的侧向平移（世界，垂直于休息插入轴），长度 ≤ MAX_SLIDE。
func pivot_slide_world() -> Vector3:
	if not pivot_move_enabled:
		return Vector3.ZERO
	return _clamped_slide(_inward_axis_world(), _pivot_slide)


func _slide_from_lateral(rest: Vector3, lat: Vector3) -> Vector3:
	return _clamped_slide(rest, lat) if pivot_move_enabled else Vector3.ZERO


## 0.4.36：「插入点可移动」开关。关掉时平移清零，侧向输入全部变成绕外口的摆角。
func set_pivot_move_enabled(on: bool) -> void:
	if pivot_move_enabled == on:
		return
	pivot_move_enabled = on
	if not on:
		_pivot_slide = Vector3.ZERO
	_rebuild_lateral_from_tilts()


## 精确控制：插入点平移（mm，前后=朝腹壁为正，左右=朝右为正），钳在 MAX_SLIDE 内。开关关闭时忽略。
func set_pivot_slide_mm(ap_mm: float, lr_mm: float) -> void:
	if not pivot_move_enabled:
		_pivot_slide = Vector3.ZERO
		_rebuild_lateral_from_tilts()
		return
	var rest := _inward_axis_world()
	var axes: Array = _abdomen_axes(rest)
	var v: Vector3 = (axes[0] as Vector3) * ap_mm * 0.001 + (axes[1] as Vector3) * lr_mm * 0.001
	_pivot_slide = _clamped_slide(rest, v)
	_rebuild_lateral_from_tilts()


func pivot_slide_mm() -> Vector2:
	var s := pivot_slide_world()
	if s.length_squared() < 1e-14:
		return Vector2.ZERO
	var axes: Array = _abdomen_axes(_inward_axis_world())
	return Vector2(s.dot(axes[0]) * 1000.0, s.dot(axes[1]) * 1000.0)


func _rebuild_lateral_from_tilts() -> void:
	var rest := _inward_axis_world()
	var axis := _axis_from_tilts(rest, _tilt_ap, _tilt_lr)
	var dep := depth
	if absf(dep) < 0.02:
		dep = 0.02 if dep >= -1e-6 else -0.02
	lateral = (_pivot_slide if pivot_move_enabled else Vector3.ZERO) + (axis * dep - rest * dep)
	_tilts_from_input = true
	_lat_applied = lateral
	if _root:
		_sync_pose(0.0)
		_apply_deform()


func _clamped_slide(rest: Vector3, lat: Vector3) -> Vector3:
	if rest.length_squared() < 1e-10:
		return Vector3.ZERO
	rest = rest.normalized()
	var lat_p := lat - rest * lat.dot(rest)
	if lat_p.length_squared() < 1e-16:
		return Vector3.ZERO
	return lat_p.limit_length(MAX_SLIDE)


func _abdomen_axes(rest: Vector3) -> Array:
	if rest.length_squared() < 1e-10:
		rest = Vector3(0, 1, 0)
	rest = rest.normalized()
	var ant := Vector3(0, 0, 1)
	if organs and organs.has_method("abdomen_forward_world"):
		ant = organs.call("abdomen_forward_world")
	ant = ant - rest * ant.dot(rest)
	if ant.length_squared() < 1e-10:
		ant = _up_world()
		ant = ant - rest * ant.dot(rest)
	if ant.length_squared() < 1e-10:
		ant = Vector3.FORWARD
	ant = ant.normalized()
	var right := rest.cross(ant)
	if right.length_squared() < 1e-10:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	ant = right.cross(rest)
	if ant.length_squared() > 1e-10:
		ant = ant.normalized()
	return [ant, right]


func _axis_from_tilts(rest: Vector3, ap: float, lr: float) -> Vector3:
	if rest.length_squared() < 1e-10:
		rest = Vector3(0, 1, 0)
	rest = rest.normalized()
	var axes: Array = _abdomen_axes(rest)
	var ant: Vector3 = axes[0]
	var right: Vector3 = axes[1]
	var axis := rest.rotated(right, ap)
	if absf(lr) > 1e-8:
		axis = axis.rotated(ant, -lr)
	if axis.length_squared() < 1e-12:
		return rest
	return axis.normalized()


func _tilts_from_axis(rest: Vector3, axis: Vector3) -> Vector2:
	if rest.length_squared() < 1e-10 or axis.length_squared() < 1e-10:
		return Vector2.ZERO
	rest = rest.normalized()
	axis = axis.normalized()
	var axes: Array = _abdomen_axes(rest)
	var ant: Vector3 = axes[0]
	var right: Vector3 = axes[1]
	var ap := atan2(axis.dot(ant), axis.dot(rest))
	var lr := atan2(axis.dot(right), axis.dot(rest))
	return Vector2(ap, lr)


func _clamp_tilts(ap: float, lr: float) -> Vector2:
	return Vector2(clampf(ap, -MAX_TILT_POST, MAX_TILT_ANT), clampf(lr, -MAX_TILT_LAT, MAX_TILT_LAT))


func rod_tilt_ap() -> float:
	return _tilt_ap


func rod_tilt_lr() -> float:
	return _tilt_lr


func set_tilt_angles(ap: float, lr: float) -> void:
	var c := _clamp_tilts(ap, lr)
	_tilt_ap = c.x
	_tilt_lr = c.y
	var rest := _inward_axis_world()
	_pivot_slide = _slide_from_lateral(rest, _pivot_slide)
	var axis := _axis_from_tilts(rest, _tilt_ap, _tilt_lr)
	var dep := depth
	if absf(dep) < 0.02:
		dep = 0.02 if dep >= -1e-6 else -0.02
	lateral = _pivot_slide + (axis * dep - rest * dep)
	_tilts_from_input = true
	_lat_applied = lateral
	_sync_pose(0.0)
	_apply_deform()


## 初始姿态：前倾 20°（向腹壁）、左右 0°、插入点不平移。刚插入和「复位」共用。深度不变。
func _set_initial_pose() -> void:
	_tilt_ap = INIT_TILT_AP
	_tilt_lr = 0.0
	_pivot_slide = Vector3.ZERO
	var rest := _inward_axis_world()
	var axis := _axis_from_tilts(rest, _tilt_ap, _tilt_lr)
	var dep := depth
	if absf(dep) < 0.02:
		dep = 0.02 if dep >= -1e-6 else -0.02
	lateral = axis * dep - rest * dep
	_tilts_from_input = true
	_lat_applied = lateral


## 0.4.38（t97u）：精确控制「复位」；0.4.39（t101u）起回到初始姿态：前倾 20°、左右 0°、平移 0 mm，深度不变。
func reset_precision_pose() -> void:
	_set_initial_pose()
	_sync_pose(0.0)
	_apply_deform()


func set_precision_mode(on: bool) -> void:
	precision_mode = on
	if on:
		angle_lock = true


func set_angle_lock(on: bool) -> void:
	angle_lock = on


func set_precision_depth(s: float) -> void:
	apply_desired_depth(s, 0.05)


func precision_state() -> Dictionary:
	return {
		"on": precision_mode,
		"lock": angle_lock,
		"ap": _tilt_ap,
		"lr": _tilt_lr,
		"depth": depth,
		"pivot_move": pivot_move_enabled,
		"slide_mm": pivot_slide_mm(),
	}


func _sync_tilts_from_lateral() -> void:
	var rest := _inward_axis_world()
	_pivot_slide = _slide_from_lateral(rest, lateral)
	var leftover := lateral - _pivot_slide
	if leftover.length_squared() < 1e-12:
		_tilt_ap = 0.0
		_tilt_lr = 0.0
		return
	var dep := depth
	if absf(dep) < 0.02:
		dep = 0.02 if dep >= -1e-6 else -0.02
	var offset := rest * dep + leftover
	if offset.length_squared() < 1e-12:
		_tilt_ap = 0.0
		_tilt_lr = 0.0
		return
	var axis := offset.normalized() if dep >= -1e-6 else -offset.normalized()
	if axis.dot(rest) < 0.0:
		_tilt_ap = 0.0
		_tilt_lr = 0.0
		return
	var raw := _tilts_from_axis(rest, axis)
	var c := _clamp_tilts(raw.x, raw.y)
	_tilt_ap = c.x
	_tilt_lr = c.y


func _clamped_rod_axis(rest: Vector3, lat: Vector3, dep: float) -> Vector3:
	# 仍给旧调用用：由侧向偏移算出并钳制摆角。
	var saved := lateral
	lateral = lat
	var saved_d := depth
	depth = dep
	_sync_tilts_from_lateral()
	var axis := _axis_from_tilts(rest, _tilt_ap, _tilt_lr)
	depth = saved_d
	lateral = saved
	return axis


func _up_world() -> Vector3:
	if mode and mode.has_method("canal_up_world"):
		return mode.call("canal_up_world")
	return Vector3.UP


func _canal_length() -> float:
	# GB-28：床上修正打开时，外口→宫颈 os 的长度以修正后的休息通道为准（外口移到了阴唇开口）。
	if organs and organs.has_method("rod_pelvis_fix_active") and bool(organs.call("rod_pelvis_fix_active")) and organs.has_method("canal_rest"):
		var fx: Dictionary = organs.call("canal_rest")
		if fx.has("length"):
			return maxf(float(fx["length"]), 0.03)
	var d := {}
	if organs and organs.has_method("vagina_canal"):
		d = organs.call("vagina_canal")
	if d.has("length"):
		return maxf(float(d["length"]), 0.03)
	var o := _opening_world()
	var c := _cervix_world()
	return maxf(o.distance_to(c), 0.03)


func _pointer_max_along() -> float:
	# 指针沿轴最深：宫底触壁 + 整颗子宫可被顶起的行程。
	return maxf(_canal_length() + 0.06, _fundus_contact_depth() + FUNDUS_LIFT_MAX + 0.04)


func _cervix_world() -> Vector3:
	if organs and organs.has_method("rod_pelvis_fix_active") and bool(organs.call("rod_pelvis_fix_active")) and organs.has_method("canal_rest") and organs.has_method("abdomen_frame"):
		var fx: Dictionary = organs.call("canal_rest")
		if fx.has("cervix_ab"):
			return (organs.call("abdomen_frame") as Transform3D) * (fx["cervix_ab"] as Vector3)
	if mode and mode.has_method("cervix_world"):
		return mode.call("cervix_world")
	return _opening_world() + _axis_world() * 0.055


func _cervix_depth() -> float:
	return _canal_length()


func _fundus_world() -> Vector3:
	# 宫底大约在宫颈沿子宫长轴再往里数厘米。
	var c := _cervix_world()
	var axis := _axis_world()
	if organs and organs.has_method("viscera_meshes"):
		var arr: Array = organs.call("viscera_meshes", "uterus")
		if arr.is_empty():
			arr = organs.call("viscera_meshes", "uterus_cavity")
		var acc := Vector3.ZERO
		var n := 0
		for mi in arr:
			if mi is MeshInstance3D and (mi as MeshInstance3D).mesh:
				var xf: Transform3D = (mi as MeshInstance3D).global_transform
				var ab: AABB = (mi as MeshInstance3D).mesh.get_aabb()
				acc += xf * ab.get_center()
				n += 1
		if n > 0:
			var mid := acc / float(n)
			var far := mid + (mid - c)
			if (far - c).dot(axis) > 0.0:
				return c + axis * maxf((far - c).dot(axis), 0.03)
			return mid
	return c + axis * 0.05


func _closest_on_canal(origin: Vector3, dir: Vector3, opening: Vector3, axis: Vector3, up: Vector3) -> Vector3:
	# 两条直线最近点，再限制侧向偏移。
	var w0 := origin - opening
	var a := 1.0
	var b := dir.dot(axis)
	var c := 1.0
	var d := dir.dot(w0)
	var e := axis.dot(w0)
	var denom := a * c - b * b
	var t: float
	var s: float
	if absf(denom) < 1e-8:
		t = 0.12
		s = e
	else:
		t = (b * e - c * d) / denom
		s = (a * e - b * d) / denom
	t = clampf(t, 0.02, 2.4)
	var p_ray := origin + dir * t
	var along := (p_ray - opening).dot(axis)
	along = clampf(along, -0.08, _pointer_max_along())
	var lat := p_ray - (opening + axis * along)
	var slack := _lateral_slack(along)
	if lat.length() > slack:
		var side := axis.cross(up)
		if side.length_squared() < 1e-8:
			lat = lat.limit_length(slack)
		else:
			lat = lat.limit_length(slack)
	return opening + axis * along + lat


func _lateral_slack(along: float) -> float:
	# 0.4.20：侧向余量按球的实际深度算，不能用指针沿轴坐标（穿过宫颈后再平移时 along 会变成负的，余量一下子放到 45 mm，球就穿出宫壁）。
	var s := depth if (through_cervix or depth > radius()) else along
	if s < -0.01:
		return 0.045
	if s < radius() + 0.004:
		return 0.008
	if through_cervix:
		return 0.028
	return 0.018


func _move_from_ray(origin: Vector3, dir: Vector3, _k: float, _move_screen: Vector2 = Vector2(INF, INF)) -> void:
	if _link_on():
		var dtl := 0.016
		if Engine.get_main_loop() and Engine.get_main_loop().root:
			dtl = clampf(float(Engine.get_main_loop().root.get_process_delta_time()), 0.004, 0.05)
		var opening_l := _opening_world()
		var axis_l := _axis_world()
		var p_l := project_pointer(origin, dir)
		var desired_l := float(_link.call("project", origin, dir))
		var lat_l := p_l - (opening_l + axis_l * (p_l - opening_l).dot(axis_l)) if axis_l.length_squared() > 1e-8 else Vector3.ZERO
		if not (precision_mode and angle_lock):
			lateral = lat_l
			_sync_tilts_from_lateral()
		_apply_depth_gate(desired_l, dtl)
		_sync_pose(dtl)
		_apply_deform()
		return
	var p := project_pointer(origin, dir)
	var opening := _opening_world()
	var axis := _axis_world()
	var desired := _desired_for_drag(_move_screen, origin, dir)
	var lat := p - (opening + axis * (p - opening).dot(axis))
	if not (precision_mode and angle_lock):
		lateral = lat
		_sync_tilts_from_lateral()
	var dt := 0.016
	if Engine.get_main_loop():
		dt = clampf(float(Engine.get_main_loop().root.get_process_delta_time()) if Engine.get_main_loop().root else 0.016, 0.004, 0.05)
	_apply_depth_gate(desired, dt)
	_sync_pose(dt)
	_apply_deform()


func _apply_depth_gate(desired: float, dt: float) -> void:
	# 往外扯的速度（期望深度的变化率，按住时才算）。
	if _last_desired != INF and dt > 0.0:
		last_pull_speed = maxf((_last_desired - desired) / dt, 0.0)
	else:
		last_pull_speed = 0.0
	_last_desired = desired
	last_pull_force = 0.0
	var cerv := _gate_depth()
	var r := radius()
	var contact0 := _fundus_contact_depth()
	# 0.4.23：悬挂子宫也要能顶过宫底足够深，才能把整颗子宫顶回体内。
	var max_in := contact0 + FUNDUS_LIFT_MAX + 0.002
	var min_out := -0.06 - r
	desired = clampf(desired, min_out, max_in)
	var gate_start := cerv - r * 0.85
	var gate_end := cerv + r * 0.55
	var pushing := desired > depth + 1e-5
	var pulling := desired < depth - 1e-5
	if not through_cervix:
		if pushing and desired > gate_start and depth >= gate_start - r * 0.2:
			# 顶在宫颈上：深度几乎不动，攒压力。已攒够就突破，不必再等深度精确落到闸门上。
			var blocked := maxf(desired - gate_start, 0.0)
			cervix_pressure += blocked * clampf(dt * 2.8, 0.0, 0.12)
			depth = _approach(depth, minf(depth, gate_start) + 0.002, dt, 3.0)
			if cervix_pressure >= cervix_threshold():
				_do_breakthrough(true, cerv, r)
		else:
			# 未到闸门，或正在往外退：跟手。
			var cap := desired
			if desired > gate_start and not through_cervix:
				cap = gate_start + 1e-4
			depth = _approach(depth, cap, dt, 14.0)
			if desired <= gate_start or not pushing:
				cervix_pressure = maxf(cervix_pressure - dt * 1.8, 0.0)
			# 若调用方已经把压力加满，这一帧也可以突破。
			if pushing and desired > gate_start and cervix_pressure >= cervix_threshold():
				_do_breakthrough(true, cerv, r)
	else:
		# 0.4.23：悬挂子宫顶回只看插入深度。顶到宫底再往里，无论球多大，都把子宫逐步顶回体内。
		if _link_on() and _ensure_link_ready() and (pushing or desired >= contact0 - 0.006):
			if desired >= contact0 - 0.006 or depth >= contact0 - 0.006:
				if _link.has_method("try_push_in") and bool(_link.call("try_push_in")):
					cervix_pressure = 0.0
					_link.call("reel_to", desired, dt)
					return
		if pulling and depth <= gate_end + r * 0.35:
			var blocked_out := maxf(gate_end - desired, 0.0)
			last_pull_force = blocked_out
			# 体内子宫：球够大 + 扯得够狠 → 宫颈卡住球，触发脱垂。
			# 悬挂子宫外拉只是把杆抽出，子宫留在体外，不靠球径卡住带回。
			if not _link_on() and _try_prolapse_trigger(desired):
				return
			cervix_pressure += blocked_out * clampf(dt * 2.8, 0.0, 0.12)
			depth = _approach(depth, maxf(depth, gate_end), dt, 3.0)
			if cervix_pressure >= cervix_threshold() * 0.85:
				_do_breakthrough(false, cerv, r)
		else:
			depth = _approach(depth, desired, dt, 10.0)
			# 往外扯时宫颈挡着：一帧扯得再快也不能直接越过闸门（先卡住，再按压力弹出或触发脱垂）。
			if pulling:
				depth = maxf(depth, gate_end)
			if desired >= gate_end or pushing:
				cervix_pressure = maxf(cervix_pressure - dt * 1.8, 0.0)
			if pulling and desired < gate_start and cervix_pressure >= cervix_threshold() * 0.85:
				_do_breakthrough(false, cerv, r)
	depth = clampf(depth, min_out, max_in)
	_update_fundus_lift(desired, dt)
	depth = clampf(depth, min_out, minf(max_in, _fundus_contact_depth() + _fundus_lift + 1e-4))
	# 球过后通道慢慢回缩。
	var target_res := 0.35 if (depth > r * 0.5 or through_cervix) else 0.0
	residual = lerpf(residual, target_res, clampf(dt * 2.2, 0.0, 1.0))
	if cervix_pulse > 0.0:
		cervix_pulse = maxf(cervix_pulse - dt * 3.5, 0.0)


func _link_catchable() -> bool:
	return through_cervix and radius() >= 0.0105 * 1.08


func _reel_catch_ctx(blocked_out: float) -> Dictionary:
	var ctx := _trigger_ctx()
	# 慢速外拉也要能卡住：压力和被挡住的行程都算作拉力，不必再要求 0.16 m/s 的甩手。
	var boosted := maxf(maxf(float(ctx.get("pull_force", 0.0)), blocked_out), cervix_pressure * 0.2)
	if _link_catchable() and (last_pull_speed > 0.0 or blocked_out > 0.0):
		boosted = maxf(boosted, 0.03)
	ctx["pull_force"] = boosted
	ctx["pulling"] = true
	if through_cervix:
		ctx["in_uterus"] = true
	return ctx


func debug_reel_policy(ball_r: float, pull_speed: float, pull_force: float, pressure: float, on_link: bool) -> Dictionary:
	# 0.4.23：悬挂子宫顶回不看球径。球径只决定体内往外拉会不会触发脱垂。
	var catchable := ball_r >= 0.0105 * 1.08
	var force := maxf(pull_force, pressure * 0.2)
	var would_prolapse := (not on_link) and catchable and (pull_speed >= 0.16 or force >= 0.03)
	return {
		"catchable": catchable,
		"would_catch": false if on_link else would_prolapse,
		"would_push_in": on_link,
		"would_pop": false if on_link else (not would_prolapse),
	}


func debug_push_in_policy() -> Dictionary:
	return {
		"depends_on_radius": false,
		"starts_at_fundus": true,
		"handoff_to_body": true,
	}


func _do_breakthrough(entering: bool, cerv: float, r: float) -> void:
	through_cervix = entering
	cervix_pressure = 0.0
	cervix_pulse = 1.0
	residual = 0.7
	breakthrough_count += 1
	last_breakthrough_in = entering
	if entering:
		depth = cerv + r * 0.95 + 0.006
	else:
		depth = cerv - r * 0.9 - 0.004
		uterus_distend = 0.0
	# 组织 / 镜头短促一震。
	var axis := _axis_world()
	jolt = axis * (0.014 if entering else -0.010)
	jolt_time = 0.14
	breakthrough.emit(entering)


func _approach(cur: float, goal: float, dt: float, k: float) -> float:
	return lerpf(cur, goal, clampf(k * dt, 0.0, 1.0))


func _sync_pose(dt: float) -> void:
	if _root == null:
		return
	var opening := _opening_world()
	var rest := _inward_axis_world()
	var up := _up_world()
	if opening.length_squared() < 1e-12 or rest.length_squared() < 1e-12:
		return
	if _link_reeling():
		_update_bent_shaft()
		return
	# 0.4.32：支点可小幅平移（MAX_SLIDE），摆角向腹壁 55°、向背 10°、左右 10°。杆始终刚直。
	if lateral.distance_squared_to(_lat_applied) > 1e-16:
		_tilts_from_input = false
	if not _tilts_from_input and not (precision_mode and angle_lock and dragging):
		_sync_tilts_from_lateral()
	_lat_applied = lateral
	var slide := pivot_slide_world()
	var z := rod_axis_world()
	var pos := opening + slide + z * depth
	if jolt_time > 0.0 and dt > 0.0:
		jolt_time = maxf(jolt_time - dt, 0.0)
		var w := jolt_time / 0.14
		pos += jolt * w
		if player and player.has_method("apply_orbit_pose") == false:
			pass
		# 镜头微震：只在突破瞬间推一下观察锚点。
		if mode and w > 0.4 and mode.has_method("fly_to_genitals") == false:
			pass
	var x := up.cross(z)
	if x.length_squared() < 1e-8:
		x = Vector3.RIGHT.cross(z)
	x = x.normalized()
	var y := z.cross(x).normalized()
	_root.global_transform = Transform3D(Basis(x, y, z), pos)
	_update_bent_shaft()
	if not pos.is_finite() or not x.is_finite():
		push_warning("ball_rod: non-finite pose")
	# 突破时把一小段震动交给模式，让相机跟着晃一下。
	if jolt_time > 0.08 and mode and mode.has_method("add_view_jolt"):
		mode.call("add_view_jolt", jolt * 0.55)


func _apply_deform() -> void:
	if organs == null or not organs.has_method("vagina_canal"):
		return
	if caught:
		# 球在脱出的子宫里：通道 / 宫腔撑开交给脱垂系统（原子宫已隐藏），外口由脱出物占用。
		if organs.has_method("clear_canal_dilate"):
			organs.call("clear_canal_dilate")
		if organs.has_method("clear_uterus_ball"):
			organs.call("clear_uterus_ball")
		if organs.has_method("clear_canal_stir"):
			organs.call("clear_canal_stir")
		if organs.has_method("clear_canal_follow"):
			organs.call("clear_canal_follow")
		if organs.has_method("clear_uterus_straighten"):
			organs.call("clear_uterus_straighten")
		if organs.has_method("clear_fundus_lift"):
			organs.call("clear_fundus_lift")
		uterus_distend = 0.0
		_stir_world = Vector3.ZERO
		_straighten = 0.0
		_fundus_lift = 0.0
		return
	# 杆的支点是休息外口；跟随/扩张也必须用休息通道，不能用蒙皮拟合外口，否则平移时会偏出二十多毫米。
	var canal: Dictionary = organs.call("canal_rest") if organs.has_method("canal_rest") else {}
	if canal.is_empty() and organs.has_method("vagina_canal"):
		canal = organs.call("vagina_canal")
	if canal.is_empty():
		return
	var opening_ab: Vector3 = canal.get("opening_ab", Vector3.ZERO)
	var rest_ab: Vector3 = canal.get("axis_ab", Vector3(0, 1, 0))
	if rest_ab.length_squared() < 1e-8:
		return
	rest_ab = rest_ab.normalized()
	var xf0: Transform3D = organs.get("_frame") if organs.get("_frame") != null else Transform3D.IDENTITY
	var rod_ab: Vector3 = (xf0.basis.inverse() * rod_axis_world())
	if rod_ab.length_squared() < 1e-10:
		rod_ab = rest_ab
	else:
		rod_ab = rod_ab.normalized()
	if organs.has_method("set_insert_axis_ab"):
		organs.call("set_insert_axis_ab", rod_ab)
	# 扩张 / 宫腔沿当前杆轴（过已平移的阴道口支点）。
	var axis_ab := rod_ab
	var up_ab: Vector3 = canal.get("up_ab", Vector3(0, 0, 1))
	var cerv_s := _cervix_depth()
	var r := radius()
	var mixv := 1.0
	if depth < -r:
		mixv = clampf((depth + r + 0.008) / 0.016, 0.0, 1.0)
	var slide_w := pivot_slide_world()
	var lat_ab: Vector3 = xf0.basis.inverse() * slide_w
	lat_ab = lat_ab - rest_ab * lat_ab.dot(rest_ab)
	# 跟随场：休息外口为原点，follow_lat 带走外口平移，杆尖位移含平移+倾斜。
	var tip_s := maxf(depth, 0.01)
	var follow_off := lat_ab + (rod_ab - rest_ab) * tip_s
	var follow_open := opening_ab + lat_ab
	if organs.has_method("set_canal_dilate"):
		var res := residual + cervix_pulse * 0.45
		organs.call("set_canal_dilate", follow_open, axis_ab, depth, r + VAG_ROOM + VAG_ROOM_K * r, mixv, SHAFT_CLEARANCE + 0.001, res, cerv_s, lat_ab)
	# 阴唇 / 外口：VulvaInserter。扩张器在位时由叶片包络占用外口，避免每帧和扩张器抢写（否则会反复重建皮瓣）。
	if organs.get("vulva") and organs.vulva.has_method("set_inserter"):
		if _inserter == null:
			_inserter = InserterScript.new()
		# 外口阴唇按杆的撑开半径（杆 + 余量）推开，不要只用金属杆的几何半径。
		_inserter.configure(depth, r, SHAFT_CLEARANCE, axis_ab, up_ab, mixv, lat_ab)
		# debug_set_depth 用 0.5 s 布置姿态，不把这段时间算进外口回缩。
		var tick_dt := 0.0
		if _debug_dt > 1e-5 and _debug_dt <= 0.05:
			tick_dt = _debug_dt
		elif _debug_dt <= 1e-5:
			tick_dt = get_physics_process_delta_time() if is_inside_tree() else 0.016
		if _inserter.has_method("tick"):
			_inserter.call("tick", tick_dt)
		if not _prolapse_owns_introitus() and not _speculum_owns_introitus():
			var keep := mixv > 0.02
			if _inserter.has_method("is_active"):
				keep = bool(_inserter.call("is_active"))
			organs.vulva.call("set_inserter", _inserter if keep else null)
	# 0.4.17：子宫在体外（柔体）：体内子宫网格已隐藏，宫腔撑开由柔体骨骼放大 + 过渡管半径负责。
	if _link_on() or _link_reeling():
		for m in ["clear_uterus_ball", "clear_uterus_straighten", "clear_fundus_lift"]:
			if organs.has_method(m):
				organs.call(m)
		uterus_distend = r * mixv if through_cervix else 0.0
		_straighten = 0.0
		_fundus_lift = 0.0
		_push_canal_follow(opening_ab, rest_ab, follow_off, mixv, lat_ab)
		return
	# 进入宫腔后撑开子宫和 UterusCavity。
	uterus_distend = 0.0
	if through_cervix and depth > cerv_s - r * 0.2 and organs.has_method("set_uterus_ball"):
		var xf2: Transform3D = organs.get("_frame") if organs.get("_frame") != null else Transform3D.IDENTITY
		var center_ab: Vector3 = xf2.affine_inverse() * tip_world() if _root else (opening_ab + axis_ab * depth)
		var wall := 0.0035
		if organs.get("meta") is Dictionary and (organs.meta as Dictionary).has("uterus_cavity"):
			var uc = organs.meta["uterus_cavity"]
			if uc is Dictionary:
				wall = maxf(float(uc.get("wall_m", wall)), 0.003)
		wall = maxf(wall, 0.0035)
		# 不设半径上限（否则球加壁厚会顶穿宫壁）；外膜至少再厚 3.5 mm，避免内膜先膨胀穿出。
		organs.call("set_uterus_ball", center_ab, r * (1.0 + UTER_BALL_GAIN) + UTER_BALL_ADD, mixv, wall, 0.0, SHAFT_CLEARANCE, axis_ab)
		uterus_distend = r * mixv
	elif organs.has_method("clear_uterus_ball"):
		organs.call("clear_uterus_ball")
	_push_canal_follow(opening_ab, rest_ab, follow_off, mixv, lat_ab)
	_apply_stir_and_straighten(opening_ab, axis_ab, cerv_s, r, mixv, lat_ab)
	_update_belly_bulge()


func _push_canal_follow(opening_ab: Vector3, rest_ab: Vector3, follow_off: Vector3, mixv: float, lat_ab: Vector3 = Vector3.ZERO) -> void:
	if organs == null or not organs.has_method("set_canal_follow"):
		return
	# follow_off = lat + (rod-rest)*tip_s，opening_ab 为休息外口。
	var tip_s := maxf(depth, 0.01)
	if mixv > 0.05 and depth > -radius() * 0.4 and (follow_off.length_squared() > 1e-12 or lat_ab.length_squared() > 1e-12):
		organs.call("set_canal_follow", follow_off, opening_ab, rest_ab, tip_s, lat_ab)
	elif organs.has_method("clear_canal_follow"):
		organs.call("clear_canal_follow")


func _apply_stir_and_straighten(opening_ab: Vector3, axis_ab: Vector3, cerv_s: float, r: float, mixv: float, lat_ab: Vector3) -> void:
	if organs == null:
		return
	# 脱垂进行中不跟球杆抢子宫姿态。
	if organs.has_method("has_prolapse") and bool(organs.call("has_prolapse")):
		var pc = organs.call("prolapse")
		if pc and pc.has_method("amount") and float(pc.call("amount")) > 0.02:
			if organs.has_method("clear_uterus_straighten"):
				organs.call("clear_uterus_straighten")
			if organs.has_method("clear_canal_stir"):
				organs.call("clear_canal_stir")
			if organs.has_method("clear_canal_follow"):
				organs.call("clear_canal_follow")
			if organs.has_method("set_canal_reach"):
				organs.call("set_canal_reach", 0.0)
			_straighten = 0.0
			_stir_world = Vector3.ZERO
			return
	var tip := tip_world()
	var dt := _debug_dt if _debug_dt > 1e-5 else get_physics_process_delta_time()
	if dt <= 1e-5:
		dt = 1.0 / 60.0
	var vel := Vector3.ZERO
	if _have_prev_tip:
		vel = (tip - _prev_tip) / dt
	_prev_tip = tip
	_have_prev_tip = true
	# 跟随速度：杆在动时组织被带着走；停下后目标为 0，弹簧回弹。
	# 0.4.39（t105u）：顶升时手抖 / 顶升位姿更新的速度噪声会被这条弹簧放大成阴道「自己蠕动」。
	# 去掉 3 cm/s 以下的速度（死区），增益和上限减半，弹簧也慢一点（回弹更柔和）。
	var vl := vel.length()
	var vdead := maxf(vl - 0.03, 0.0)
	var target := (vel / vl) * vdead * 0.02 if vl > 1e-6 else Vector3.ZERO
	if target.length() > 0.005:
		target = target.normalized() * 0.005
	var k := 1.0 - exp(-dt * 9.0)
	_stir_world = _stir_world.lerp(target, k)
	var xf: Transform3D = organs.get("_frame") if organs.get("_frame") != null else Transform3D.IDENTITY
	var stir_ab: Vector3 = xf.basis.inverse() * _stir_world
	var tip_ab: Vector3 = xf.affine_inverse() * tip if tip.is_finite() else (opening_ab + axis_ab * depth + lat_ab)
	var influence := maxf(r * 4.5, 0.05)
	if organs.has_method("set_canal_stir"):
		if mixv > 0.05 and _stir_world.length() > 1e-5:
			organs.call("set_canal_stir", stir_ab, tip_ab, influence)
		elif organs.has_method("clear_canal_stir"):
			organs.call("clear_canal_stir")
	# 进入宫腔后把前倾子宫绕宫颈顶直到杆轴；到触壁/顶升时应已基本拉直。
	var want := 0.0
	if through_cervix and depth > cerv_s - r * 0.2:
		var contact0 := _fundus_contact_depth()
		var into := maxf(depth - cerv_s, 0.0)
		var span := maxf(contact0 - cerv_s, 0.02)
		var t := clampf(into / span, 0.0, 1.0)
		want = t * t * (3.0 - 2.0 * t)
		if _fundus_lift > 1e-4 or depth >= cerv_s + 0.012:
			want = 1.0
	elif approach_on and not through_cervix and depth > -r:
		# 0.4.40（t108u）：球前缘靠近宫颈时，子宫/宫颈逐渐摆到杆轴上（预插入同轴位），
		# 阴道顶端随宫颈一起到杆上，球在穹窿处始终被阴道包住；退出时再慢慢回到原位。
		var u_app := clampf((depth + r - (cerv_s - APPROACH_LEN)) / APPROACH_LEN, 0.0, 1.0)
		want = u_app * u_app * (3.0 - 2.0 * u_app)
	var ks := 1.0 - exp(-dt * 10.0)
	_straighten = lerpf(_straighten, want, ks)
	if organs.has_method("set_canal_reach"):
		# 未过宫颈：穹窿随宫颈摆正程度拉长接上宫颈；过宫颈后由宫腔包住球，这里淡出。
		organs.call("set_canal_reach", _straighten if not through_cervix else 0.0)
	if want >= 0.999 and through_cervix:
		_straighten = 1.0
	if organs.has_method("set_uterus_straighten") and _straighten > 0.01:
		var canal2: Dictionary = organs.call("canal_rest") if organs.has_method("canal_rest") else {}
		var cerv_ab: Vector3 = canal2.get("cervix_ab", opening_ab + axis_ab * cerv_s)
		var rest_ax: Vector3 = organs.call("uterus_rest_axis_ab") if organs.has_method("uterus_rest_axis_ab") else axis_ab
		var rod_ax := axis_ab
		var rod_w := rod_axis_world()
		if rod_w.length_squared() > 1e-8:
			rod_ax = xf.basis.inverse() * rod_w
			if rod_ax.length_squared() > 1e-8:
				rod_ax = rod_ax.normalized()
		if organs.has_method("set_cervix_follow_world"):
			var target_c := _opening_world() + pivot_slide_world() + rod_axis_world() * cerv_s
			if not through_cervix:
				# 未过宫颈：按靠近程度从休息宫颈位置过渡到杆轴上的宫颈位置。
				target_c = (xf * cerv_ab).lerp(target_c, clampf(_straighten, 0.0, 1.0))
			organs.call("set_cervix_follow_world", target_c)
		organs.call("set_uterus_straighten", _straighten, cerv_ab, rest_ax, rod_ax, maxf(_uterus_rest_len(), 0.04))
	elif organs.has_method("clear_uterus_straighten"):
		if organs.has_method("clear_cervix_follow"):
			organs.call("clear_cervix_follow")
		organs.call("clear_uterus_straighten")



func _update_belly_bulge() -> void:
	if organs == null:
		return
	# 完整腹壁或离切口较远时鼓起；靠近切口时由 apply 按距离缓慢收回。不要在切开时立刻清掉。
	if organs.has_method("apply_uterus_belly_from_visible"):
		organs.call("apply_uterus_belly_from_visible")
		return
	if organs.has_method("clear_uterus_belly_bulge"):
		organs.call("clear_uterus_belly_bulge")


func _uterus_rest_len() -> float:
	var c := _cervix_world()
	# 用子宫网格中心到宫颈的距离估计宫腔长度，保留前倾弯折，不投影到阴道轴上。
	if organs and organs.has_method("viscera_meshes"):
		var arr: Array = organs.call("viscera_meshes", "uterus")
		if arr.is_empty():
			arr = organs.call("viscera_meshes", "uterus_cavity")
		var acc := Vector3.ZERO
		var n := 0
		for mi in arr:
			if mi is MeshInstance3D and (mi as MeshInstance3D).mesh:
				var xf: Transform3D = (mi as MeshInstance3D).global_transform
				acc += xf * (mi as MeshInstance3D).mesh.get_aabb().get_center()
				n += 1
		if n > 0:
			var mid := acc / float(n)
			var L := c.distance_to(mid)
			if L > 0.02:
				return L * 1.35
	return maxf(_opening_world().distance_to(_fundus_world()) * 0.7, 0.04)


func _ball_wall_clearance() -> float:
	# 宫腔内球心到（拉直 + 撑开后）宫壁的最小余量。负值表示穿模。
	if organs == null or not through_cervix:
		return 0.0
	var r := radius()
	var xf: Transform3D = organs.get("_frame") if organs.get("_frame") != null else Transform3D.IDENTITY
	var tip_ab: Vector3 = xf.affine_inverse() * tip_world()
	var worst := 1e9
	var n := 0
	if organs.has_method("viscera_meshes"):
		var arr: Array = organs.call("viscera_meshes", "uterus_cavity")
		if arr.is_empty():
			arr = organs.call("viscera_meshes", "uterus")
		for mi in arr:
			if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
				continue
			var mesh: Mesh = (mi as MeshInstance3D).mesh
			if mesh.get_surface_count() < 1:
				continue
			var a: Array = mesh.surface_get_arrays(0)
			if a.is_empty() or a[Mesh.ARRAY_VERTEX] == null:
				continue
			var P: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var step := maxi(1, P.size() / 80)
			var gxf: Transform3D = (mi as MeshInstance3D).global_transform
			for i in range(0, P.size(), step):
				var p_ab: Vector3 = xf.affine_inverse() * (gxf * P[i])
				if organs.has_method("uterus_straighten_offset_at"):
					p_ab += organs.call("uterus_straighten_offset_at", p_ab)
				if organs.has_method("fundus_lift_offset_at"):
					p_ab += organs.call("fundus_lift_offset_at", p_ab)
				# 与 uterus_ball_offset 相同：球内点被推到 need 半径。
				var need := r
				var d := p_ab - tip_ab
				var dist := d.length()
				var def := p_ab
				if dist < 1e-6:
					def = tip_ab + Vector3(0, need * 0.25, 0)
				elif dist < need:
					def = tip_ab + d / dist * need
				var cl := def.distance_to(tip_ab) - r
				worst = minf(worst, cl)
				n += 1
	if n == 0:
		return 0.0
	return worst


func _physics_process(delta: float) -> void:

	if _root == null or not _root.visible:
		return
	var t0 := Time.get_ticks_usec()
	if _link and not caught:
		if _link_reeling():
			_link.call("step_reel", delta)
			if _link_reeling():
				_apply_deform()
				last_step_usec = int(Time.get_ticks_usec() - t0)
				return
		else:
			_link.call("update", delta)
	if caught:
		_follow_cervix()
		last_step_usec = int(Time.get_ticks_usec() - t0)
		return
	if not dragging:
		# 松手后位置跟着活中线，残留慢慢回。
		residual = lerpf(residual, 0.22 if (depth > radius() or through_cervix) else 0.0, clampf(delta * 1.6, 0.0, 1.0))
		if cervix_pulse > 0.0:
			cervix_pulse = maxf(cervix_pulse - delta * 3.5, 0.0)
		_sync_pose(delta)
		_apply_deform()
	else:
		# 拖拽中 _move_from_ray 已经写过；这里只补中线跟随。
		_sync_pose(delta)
	last_step_usec = int(Time.get_ticks_usec() - t0)


# ------------------------------------------------------------------ 0.4.12 子宫脱垂（触发 #1）

func _prolapse() -> Node:
	if organs == null or not organs.has_method("prolapse"):
		return null
	return organs.call("prolapse")


func _prolapse_owns_introitus() -> bool:
	if organs == null or not organs.has_method("has_prolapse") or not bool(organs.call("has_prolapse")):
		return false
	var pc := _prolapse()
	return pc != null and bool(pc.call("owns_introitus"))


func _speculum_owns_introitus() -> bool:
	var s = null
	if mode != null:
		s = mode.get("surgery")
	if s == null and organs != null:
		var p = organs.get("player")
		if p and p.has_method("get_surgery"):
			s = p.call("get_surgery")
	if s == null:
		return false
	if s.has_method("is_speculum_inserted"):
		return bool(s.call("is_speculum_inserted"))
	if s.has_method("is_speculum_present"):
		return bool(s.call("is_speculum_present"))
	return false


func is_caught() -> bool:
	return caught


func _trigger_ctx() -> Dictionary:
	return {
		"in_uterus": is_in_uterus(),
		"ball_radius": radius(),
		"pull_speed": last_pull_speed,
		"pull_force": last_pull_force,
		"target": tip_world(),
	}


func _try_prolapse_trigger(_desired: float) -> bool:
	return _try_prolapse_trigger_ctx(_trigger_ctx())


func _try_prolapse_trigger_ctx(ctx: Dictionary) -> bool:
	var pc := _prolapse()
	if pc == null:
		return false
	if not bool(pc.call("try_trigger", "ball_rod", ctx)):
		return false
	caught = true
	pc.call("set_ball_floor", radius(), radius() + 0.003, radius() * PULL_SHIFT_K)
	prolapse_trigger_count += 1
	cervix_pressure = 0.0
	cervix_pulse = 1.0
	_caught_target = tip_world()
	if not dragging:
		pc.call("end_drive")
	jolt = -_axis_world() * 0.008
	jolt_time = 0.14
	prolapse_caught.emit(true)
	_apply_deform()
	return true


## 卡住时的拖拽点：过球心、尽量正对相机的平面。
func _caught_pointer(origin: Vector3, dir: Vector3) -> Vector3:
	var d := dir.normalized() if dir.length_squared() > 1e-12 else Vector3.FORWARD
	var n := d
	if player and player.has_method("get_camera"):
		var cam: Camera3D = player.call("get_camera")
		if cam:
			n = -cam.global_transform.basis.z
	var p0 := tip_world()
	var den := d.dot(n)
	if absf(den) < 1e-5:
		return p0
	var t := clampf((p0 - origin).dot(n) / den, 0.02, 2.0)
	return origin + d * t


func _drive_caught(origin: Vector3, dir: Vector3) -> void:
	var tgt := _caught_pointer(origin, dir)
	drive_caught_to(tgt)


## 卡住时直接给目标点（世界坐标），自检 / 输入共用。拉过最大脱垂再多 release_over_pull 球就从宫颈脱出。
func drive_caught_to(target: Vector3) -> void:
	var pc := _prolapse()
	if pc == null or not caught:
		return
	_caught_target = target
	if not bool(pc.call("is_driving")):
		pc.call("begin_drive", "ball_rod", 0, target, true)
	pc.call("drive_to", target)
	var dmax := float(pc.call("descent_max"))
	var pp: Resource = pc.get("params")
	var over := float(pp.get("release_over_pull")) if pp else 0.03
	if float(pc.get("descent")) >= dmax - 1e-4:
		var c: Vector3 = pc.call("cervix_world")
		var od := target.distance_to(c)
		# 0.4.39（t106u）：过拉量 / 脱开阈值 → 宫口逐渐张开、球逐渐外移、宫颈端被扯长，到阈值才脱开。
		pc.call("set_pull_progress", clampf(od / maxf(over, 1e-4), 0.0, 1.0))
		if od > over:
			_release_catch(true)
			return
	else:
		pc.call("set_pull_progress", 0.0)
	_update_prolapse_latch()
	if _should_leave_caught_to_body():
		_finish_prolapse_to_body()
		return
	_follow_cervix()


func _follow_cervix() -> void:
	var pc := _prolapse()
	_update_prolapse_latch()
	if _should_leave_caught_to_body():
		_finish_prolapse_to_body()
		return
	if pc == null or not bool(pc.call("is_active")):
		return
	var nodes: PackedVector3Array = pc.call("node_positions")
	if nodes.size() < 2 or _root == null:
		return
	var c := nodes[0]
	var din := (nodes[1] - nodes[0]).normalized()
	if not din.is_finite() or din.length_squared() < 0.5:
		din = _axis_world()
	# 球卡在宫颈时，沿宫体链向宫底（宫腔里面）再偏一个半径，不要沿通道轴往肚脐/体外走。
	# 上次用通道轴指向肚脐，脱垂时宫体朝外下垂，球反而被放到子宫外面。
	var along := din
	if along.length_squared() < 1e-8:
		along = _axis_world()
	along = along.normalized()
	var pp := float(pc.call("pull_progress"))
	var shift_k := pp * pp * (3.0 - 2.0 * pp)
	var pos := c + along * (radius() + 0.003 - radius() * PULL_SHIFT_K * shift_k)
	var z := din
	var up := _up_world()
	var x := up.cross(z)
	if x.length_squared() < 1e-8:
		x = Vector3.RIGHT.cross(z)
	x = x.normalized()
	var y := z.cross(x).normalized()
	_root.global_transform = Transform3D(Basis(x, y, z), pos)
	# 深度只作参考（沿阴道轴的投影，体外为负）。
	depth = (c - _opening_world()).dot(_axis_world())


## 球离开宫颈：slipped = 往外扯过头 / 缩小后滑出（球到体外）；否则（复原 / 退出）球回到普通状态。
func _release_catch(slipped: bool) -> void:
	if not caught:
		return
	caught = false
	var pc := _prolapse()
	if pc:
		pc.call("end_drive")
		if slipped:
			pc.call("on_ball_released")
		else:
			pc.call("set_pull_progress", 0.0)
			pc.call("clear_ball_floor")
	if slipped:
		through_cervix = false
		cervix_pressure = 0.0
		cervix_pulse = 1.0
		uterus_distend = 0.0
		# 球已经在体外：深度放到外面（沿通道轴最外），位置跟手。
		depth = -0.06 - radius()
		lateral = Vector3.ZERO
		if _root:
			var z := _axis_world()
			var up := _up_world()
			var x := up.cross(z)
			if x.length_squared() < 1e-8:
				x = Vector3.RIGHT.cross(z)
			x = x.normalized()
			_root.global_transform = Transform3D(Basis(x, z.cross(x).normalized(), z), _caught_target)
		# 0.4.39（t106u）：突破感——更大的一震（球弹出去），配合子宫回弹和宫口过冲。
		jolt = -_axis_world() * 0.024
		jolt_time = 0.14
		breakthrough.emit(false)
	prolapse_caught.emit(false)
	_apply_deform()


# ------------------------------------------------------------------ 0.4.17（t5u）体外子宫：路径 / 弯杆 / 带回交接

## 带回阶段：球由子宫位姿给出（卡在宫颈里，跟宫颈走）。depth 记为球在阴道轴上的投影（阴道撑开用）。
func _link_place_ball(ball: Vector3, dir_in: Vector3) -> void:
	if _root == null:
		return
	# 0.4.25：杆永远沿一条直线（外口通向球），不用悬挂路径切线 dir01，避免弯折和乱飞。
	var opening := _opening_world()
	var inward := _inward_axis_world()
	var to_ball := ball - opening
	var z: Vector3
	if to_ball.length_squared() > 1e-10 and to_ball.normalized().dot(inward) > 0.15:
		z = to_ball.normalized()
	elif dir_in.length_squared() > 1e-10 and dir_in.normalized().dot(inward) > 0.0:
		z = dir_in.normalized()
	elif inward.length_squared() > 1e-10:
		z = inward
	else:
		z = Vector3(0, 1, 0)
	var up := _up_world()
	var x := up.cross(z)
	if x.length_squared() < 1e-8:
		x = Vector3.RIGHT.cross(z)
	x = x.normalized()
	_root.global_transform = Transform3D(Basis(x, z.cross(x).normalized(), z), ball)
	through_cervix = true
	lateral = Vector3.ZERO
	depth = (ball - opening).dot(z)
	_hide_bent_shaft()


func _update_prolapse_latch() -> void:
	var pc := _prolapse()
	if pc and bool(pc.call("is_active")) and float(pc.get("descent")) >= PROLAPSE_LATCH:
		_prolapse_latch = true


func _should_leave_caught_to_body() -> bool:
	# 刚触发时 descent 仍接近 0，不能当成「已顶回」立刻复位（0.4.26 闪烁的根因）。
	_update_prolapse_latch()
	var pc := _prolapse()
	if _prolapse_latch:
		if pc == null or not bool(pc.call("is_active")):
			return true
		return float(pc.get("descent")) <= PROLAPSE_RELEASE
	if caught and (pc == null or not bool(pc.call("is_active"))):
		return true
	return false


func _prolapse_fully_in() -> bool:
	return _should_leave_caught_to_body()


## 脱垂/卡住已完全回到体内：结束脱垂状态机，接正常体内杆逻辑。
func _finish_prolapse_to_body() -> void:
	var pc := _prolapse()
	if pc and bool(pc.call("is_active")):
		if pc.has_method("reset"):
			pc.call("reset")
		elif pc.has_method("end_drive"):
			pc.call("end_drive")
	var was_caught := caught
	_leave_hanging_to_body()
	if was_caught:
		prolapse_caught.emit(false)


## 悬挂或脱垂顶回后：彻底离开悬挂/卡住分支，按休息插入轴重算深度并摆直杆。
func _leave_hanging_to_body() -> void:
	# 回收完成的这一帧完整切到正常钢球模式，只保留当前球位。
	# 清掉悬挂路径、脱垂 descent、外翻/拉长着色器、柔体顶升，避免和正常顶升叠在一起把子宫往下带。
	through_cervix = true
	caught = false
	_prolapse_latch = false
	_drag_screen_on = false
	lateral = Vector3.ZERO
	_fundus_lift = 0.0
	_straighten = 0.0
	_stir_world = Vector3.ZERO
	var pc := _prolapse()
	if pc and pc.has_method("reset"):
		pc.call("reset")
	if _link and _link.has_method("clear"):
		_link.call("clear")
	if organs:
		organs.set_meta("uterus_extracted", false)
		for m in [
			"clear_canal_stretch", "clear_prolapse_deform", "clear_uterus_phys_cut",
			"clear_fundus_lift", "clear_uterus_straighten", "clear_canal_stir",
			"clear_canal_follow", "invalidate_posed_canal",
		]:
			if organs.has_method(m):
				organs.call(m)
		if organs.has_method("set_kind_visible"):
			for k in ["uterus", "uterus_cavity", "tube", "ovary"]:
				organs.call("set_kind_visible", k, true)
	_hide_bent_shaft()
	var tip := tip_world()
	var opening := _opening_world()
	var axis := _inward_axis_world()
	var cerv := _cervix_depth()
	var contact := _fundus_contact_depth()
	if axis.length_squared() > 1e-8:
		depth = (tip - opening).dot(axis)
	depth = clampf(depth, cerv + radius() * 0.95 + 0.006, contact)
	_sync_pose(0.0)
	_apply_deform()


## 子宫已回到静止位：球仍在宫腔内，接正常体内状态（此刻不触发脱垂）。
func _link_handoff_to_body() -> void:
	_leave_hanging_to_body()


func _link_handoff_to_prolapse() -> void:
	through_cervix = true
	depth = maxf(depth, _cervix_depth() + radius() * 0.55)
	var ctx := {
		"in_uterus": true,
		"ball_radius": radius(),
		"pull_speed": maxf(last_pull_speed, 1.0),
		"pull_force": 1.0,
		"target": tip_world(),
	}
	var ok := _try_prolapse_trigger_ctx(ctx)
	if not ok:
		var pc := _prolapse()
		if pc and pc.has_method("force_ball_rod_prolapse") and bool(pc.call("force_ball_rod_prolapse", ctx)):
			caught = true
			prolapse_trigger_count += 1
			cervix_pressure = 0.0
			cervix_pulse = 1.0
			_caught_target = tip_world()
			prolapse_caught.emit(true)
			ok = true
	if ok:
		_follow_cervix()
	_update_bent_shaft()


func _ensure_bent_shaft() -> void:
	if _bent_shaft and is_instance_valid(_bent_shaft):
		return
	var t := AdnexaChain.new()
	t.name = "BallRodBentShaft"
	t.set("radius", SHAFT_RADIUS)
	t.set("taper", false)
	t.material_override = ChromeScript.chrome_material()
	if _root and _root.get_parent():
		_root.get_parent().add_child(t)
	else:
		add_child(t)
	_bent_shaft = t
	t.visible = false


func _hide_bent_shaft() -> void:
	if _bent_shaft and is_instance_valid(_bent_shaft):
		_bent_shaft.visible = false
	if _shaft_mi:
		_shaft_mi.visible = true


## 0.4.25：金属杆永远是刚性直杆。软组织可以跟着走，杆本身不再沿悬挂路径折弯。
func _update_bent_shaft() -> void:
	_hide_bent_shaft()


static func _resample_pts(pts: PackedVector3Array, n: int) -> PackedVector3Array:
	return LinkScript._resample(pts, n)


func debug_bent_shaft() -> MeshInstance3D:
	return _bent_shaft


func _begin_screen_drag(screen: Vector2) -> void:
	_drag_screen0 = screen
	_drag_depth0 = depth
	_drag_screen_on = false
	_drag_screen_in = Vector2.ZERO
	_drag_mpp = 0.0
	var cam := _player_camera()
	if cam == null or not screen.is_finite():
		return
	var opening := _opening_world()
	var axis := rod_axis_world()
	if axis.length_squared() < 1e-8:
		return
	var a := tip_world()
	if a.length_squared() < 1e-12:
		a = opening + axis * maxf(depth, 0.02)
	var b := a + axis * 0.04
	if cam.is_position_behind(a) or cam.is_position_behind(b):
		a = opening + axis * 0.03
		b = a + axis * 0.04
		if cam.is_position_behind(a) or cam.is_position_behind(b):
			return
	var sa: Vector2 = cam.unproject_position(a)
	var sb: Vector2 = cam.unproject_position(b)
	var v: Vector2 = sb - sa
	if v.length() < 2.0:
		return
	_drag_screen_in = v.normalized()
	_drag_mpp = 0.04 / v.length()
	_drag_screen_on = true


func _player_camera() -> Camera3D:
	if player and player.has_method("get_camera"):
		var cam = player.call("get_camera")
		if cam is Camera3D:
			return cam
	return null


func _desired_for_drag(screen: Vector2, origin: Vector3, dir: Vector3) -> float:
	var opening := _opening_world()
	var axis := _inward_axis_world()
	var abs_des := (project_pointer(origin, dir) - opening).dot(axis)
	if dragging and _drag_screen_on and screen.is_finite() and screen.x < 1.0e8:
		# 屏幕沿插入轴的增量：往体外/外口方向拖 = 深度减小，顶到宫底后再沿轴向里拖 = 深度超过触壁、触发顶升。
		return _drag_depth0 + (screen - _drag_screen0).dot(_drag_screen_in) * _drag_mpp
	return abs_des


## 脱垂子宫已完全出来且球在体外时，点中宫口则把球放到宫颈并沿宫腔轴插入。
func try_begin_os_insert(origin: Vector3, dir: Vector3) -> bool:
	if caught or _link_on() or _link_reeling():
		return false
	if through_cervix and depth > _gate_depth() + 0.008:
		return false
	var pc := _prolapse()
	if pc == null or not bool(pc.call("is_active")):
		return false
	if float(pc.get("descent")) < 0.02:
		return false
	var os: Vector3 = pc.call("cervix_world")
	var model = pc.call("soft_organ") if pc.has_method("soft_organ") else null
	if model and model.has_method("os_center_ab") and organs and organs.has_method("abdomen_frame"):
		var xf: Transform3D = organs.call("abdomen_frame")
		var osc: Vector3 = xf * (model.call("os_center_ab") as Vector3)
		if osc.length_squared() > 1e-10:
			os = osc
	var d := dir.normalized() if dir.length_squared() > 1e-12 else Vector3.FORWARD
	var t := (os - origin).dot(d)
	if t <= 0.02:
		return false
	var perp := (origin + d * t).distance_to(os)
	var hit_os := perp <= 0.030
	if not hit_os and pc.has_method("ray_pick"):
		var hit: Dictionary = pc.call("ray_pick", origin, dir)
		hit_os = (not hit.is_empty()) and int(hit.get("node", -1)) == 0
	if not hit_os:
		return false
	var nodes: PackedVector3Array = pc.call("node_positions")
	var din := _inward_axis_world() * -1.0
	if nodes.size() >= 2:
		var v: Vector3 = nodes[1] - nodes[0]
		if v.length_squared() > 1e-8:
			din = v.normalized()
	var ball := os + din * (radius() + 0.004)
	if _root == null or not _root.visible:
		activate()
	caught = true
	through_cervix = true
	lateral = Vector3.ZERO
	_prolapse_latch = float(pc.get("descent")) >= PROLAPSE_LATCH
	var opening := _opening_world()
	var z := (ball - opening)
	if z.length_squared() < 1e-8:
		z = din
	z = z.normalized()
	var up := _up_world()
	var x := up.cross(z)
	if x.length_squared() < 1e-8:
		x = Vector3.RIGHT.cross(z)
	x = x.normalized()
	if _root:
		_root.global_transform = Transform3D(Basis(x, z.cross(x).normalized(), z), ball)
	depth = (ball - opening).dot(_inward_axis_world())
	_hide_bent_shaft()
	if not bool(pc.call("is_driving")):
		pc.call("begin_drive", "ball_rod", 0, ball, true)
	_caught_target = ball
	prolapse_caught.emit(true)
	_apply_deform()
	return true


func debug_insert_state() -> Dictionary:
	var pc := _prolapse()
	var branch := "体内"
	if _link_reeling():
		branch = "悬挂顶回"
	elif _link_on():
		branch = "悬挂路径"
	elif caught:
		branch = "脱垂卡住"
	elif not through_cervix:
		branch = "阴道内"
	var des := _last_desired if _last_desired != INF else depth
	return {
		"branch": branch,
		"through_cervix": through_cervix,
		"caught": caught,
		"latch": _prolapse_latch,
		"link_on": _link_on(),
		"reeling": _link_reeling(),
		"desired": des,
		"depth": depth,
		"contact0": _fundus_contact_depth(),
		"lift": _fundus_lift,
		"lift_max": FUNDUS_LIFT_MAX,
		"clamp": _clamp_reason,
		"descent": float(pc.get("descent")) if pc else 0.0,
		"screen_drag": _drag_screen_on,
	}
