extends Node
## t117u 内窥镜模式（第一版：功能优先，模型是占位几何）。挂在受控角色上（player_controller 创建，get_endoscope()）。
## 流程：HUD「内窥镜」→ 选插入位置（肛门 / 阴道待开发 / 口腔待开发）→ enter(site) → 探头从体外起点沿路径前进 / 后退。
##  - 路径：endoscope_sites.gd 建 EndoscopePath（体外起点 → 入口 → GutRoute 体内节点，静止弧长参数 s）。
##  - 输入：电脑滚轮（上 = 前进），手机 HUD 右侧「前进 / 后退」按住连续移动；hold(dir) / wheel(steps) / advance(dm)。
##  - 探头摄像机：SubViewport + Camera3D 跟随尖端，默认朝路径切线；「切换·控制」（toggle_play_mode）在内窥镜里改为
##    切换 view_control，开着时拖动 / 划屏转探头朝向（相对切线 yaw / pitch，有上限）。同轴 SpotLight3D 很暗，只照脏器层。
##  - 形变：肛门 = OrganRig.set_anus_insert（同肛门金属球）；大肠 = set_scope_state（着色器 scope_tube 撑开已插入段 +
##    scope_sph 尖端挤压球推开肠壁 / 相邻肠袢），不重建网格。
##  - 插入管：endoscope_tube.gdshader，静态圆管网格，中心线每帧写进 uniform 数组（体内沿路径，体外悬垂到显示器）。
class_name EndoscopeMode

const SitesScript := preload("res://scripts/interact/endoscope_sites.gd")
const EndoscopePathScript := preload("res://scripts/interact/endoscope_path.gd")
const TUBE_SHADER := preload("res://shaders/endoscope_tube.gdshader")

signal mode_changed(active: bool)
signal view_control_changed(on: bool)

const TUBE_R := 0.0055           # 插入管半径（真实肠镜外径 ≈ 11–13 mm）
const TIP_R := 0.0065            # 先端部半径
const TIP_LEN := 0.024           # 先端部长度
const WALL := 0.0015             # 撑开时保留的壁厚
const WHEEL_STEP := 0.015        # 滚轮一格（米）
const HOLD_SPEED := 0.08         # 按住前进 / 后退（米 / 秒）
const MOVE_SPEED := 0.30         # 实际深度追目标的最大速度（米 / 秒）
const YAW_MAX := deg_to_rad(70.0)
const PITCH_MAX := deg_to_rad(60.0)
const DRAG_RAD_PER_PX := 0.006
const VIEW_SIZE := Vector2i(320, 240)
const TUBE_LAYER := 1 << 11      # 插入管 / 先端部：探头摄像机不渲染
const ORGAN_LIGHT_LAYER := 1 << 19
const SECTION_BITS := (1 << 13) | (1 << 15) | (1 << 16)
const NPTS := 128                # 与 endoscope_tube.gdshader 的 NPTS 一致
const NPTS_PATH := 96            # 体内 + 体外起点段的中心线点数，其余给体外悬垂段
const SPOT_ENERGY := 0.35
const PROBE_EXPOSURE := 0.6     # 探头画面曝光倍率        # 同轴照明：暗，够看清即可

var player: Node
var active := false
var site := ""
var path: EndoscopePathScript = null
var depth := 0.0                 # 尖端静止弧长（0 = 体外起点）
var depth_goal := 0.0
var hold_dir := 0
var view_control := false
var yaw := 0.0
var pitch := 0.0
var last_step_usec := 0

var _organs: Node = null
var _resume_play_mode := -1
var _standing := false
var _rotating := false
var _rig: Node3D
var _tube: MeshInstance3D
var _tube_mat: ShaderMaterial
var _tip: Node3D
var _spot: SpotLight3D
var _monitor: Node3D
var _screen: MeshInstance3D
var _viewport: SubViewport
var _cam: Camera3D
var _pts := PackedVector4Array()


func setup(p: Node) -> void:
	player = p
	set_process(true)


func is_active() -> bool:
	return active


func organs() -> Node:
	if player and player.has_method("get_organs"):
		return player.call("get_organs")
	return null


func _game() -> Node:
	return player.get_parent() if player else null


## 能否进入：活着、在检查床上或观察视角站立，阴道互动 / 手术都没开。
func can_enter() -> bool:
	if active or player == null:
		return false
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return false
	var vm: Node = player.call("get_vagina_mode") if player.has_method("get_vagina_mode") else null
	if vm and bool(vm.call("is_active")):
		return false
	var surg: Node = player.call("active_surgery") if player.has_method("active_surgery") else null
	if surg and bool(surg.call("is_active")):
		return false
	if str(player.get("occupancy")) == "exam_bed":
		return true
	var g := _game()
	return g != null and g.has_method("can_enter_body_mode_from_observe") and bool(g.call("can_enter_body_mode_from_observe"))


func enter(p_site: String = "anus") -> bool:
	if active:
		return site == p_site
	if not SitesScript.is_enabled(p_site) or not can_enter():
		return false
	var o := organs()
	var pth = SitesScript.build_path(p_site, o)
	if pth == null:
		return false
	_organs = o
	path = pth
	site = p_site
	_standing = str(player.get("occupancy")) == ""
	_resume_play_mode = int(player.get("play_mode")) if "play_mode" in player else -1
	if player.has_method("set_play_mode") and _resume_play_mode != 0:
		player.call("set_play_mode", 0)
	if _standing and player.has_method("set_body_mode_hold"):
		player.call("set_body_mode_hold", true)
	depth = 0.0
	depth_goal = 0.0
	hold_dir = 0
	yaw = 0.0
	pitch = 0.0
	view_control = false
	_rotating = false
	if o.has_method("set_gut_route_suppressed"):
		o.call("set_gut_route_suppressed", true)
	_ensure_rig()
	_rig.visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	active = true
	_frame_camera()
	_update(0.0)
	mode_changed.emit(true)
	view_control_changed.emit(false)
	return true


func exit() -> void:
	if not active:
		return
	active = false
	hold_dir = 0
	_rotating = false
	view_control = false
	var o := _organs if is_instance_valid(_organs) else null
	if o:
		if o.has_method("clear_anus_insert"):
			o.call("clear_anus_insert")
		if o.has_method("clear_scope_state"):
			o.call("clear_scope_state")
		if o.has_method("set_gut_route_suppressed"):
			o.call("set_gut_route_suppressed", false)
	if _rig:
		_rig.visible = false
	if _viewport:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if player and player.has_method("clear_orbit_anchor"):
		player.call("clear_orbit_anchor")
	if _standing:
		if player and player.has_method("set_body_mode_hold"):
			player.call("set_body_mode_hold", false)
		if player and player.has_method("tp_home") and str(player.get("occupancy")) == "":
			player.call("tp_home", false)
	_standing = false
	if _resume_play_mode > 0 and player and player.has_method("set_play_mode"):
		player.call("set_play_mode", _resume_play_mode)
	_resume_play_mode = -1
	path = null
	_organs = null
	site = ""
	depth = 0.0
	depth_goal = 0.0
	mode_changed.emit(false)
	view_control_changed.emit(false)


func toggle_view_control() -> void:
	if not active:
		return
	view_control = not view_control
	_rotating = false
	view_control_changed.emit(view_control)


func set_view_control(on: bool) -> void:
	if active and on != view_control:
		toggle_view_control()


func path_length() -> float:
	return path.length() if path else 0.0


## 立即前进 / 后退 dm 米（目标与当前一起动，测试 / 按键用）。
func advance(dm: float) -> void:
	if not active:
		return
	depth_goal = clampf(depth_goal + dm, 0.0, path_length())


## 滚轮：steps > 0 前进。
func wheel(steps: float) -> void:
	advance(steps * WHEEL_STEP)


## 手机按钮按住：1 = 前进，-1 = 后退，0 = 停。
func hold(dir: int) -> void:
	hold_dir = clampi(dir, -1, 1)


## 直接设深度（测试用，跳过平滑）。
func set_depth_now(d: float) -> void:
	if not active:
		return
	depth = clampf(d, 0.0, path_length())
	depth_goal = depth
	_update(0.0)


func current_segment() -> String:
	return path.segment_at(depth) if path else ""


## 尖端在入口里多深（米，<0 = 还在体外）。
func depth_in_body() -> float:
	return depth - path.entry_s if path else -1.0


## 探头画面上叠加的位置文字：与路线标签 / 肠段矩阵同一套命名（GutSegments：「乙状结肠2」「空肠1」…）。
## 体外 = 「体外」；大肠起点（回盲瓣口）3 cm 内 = 「盲肠」（路线里盲肠没有单独的段名）。
const CECUM_ARC := 0.03


func location_text() -> String:
	if path == null:
		return ""
	if depth < path.entry_s - 0.002:
		return "体外"
	var ra: float = path.route_arc_at(depth)
	var route = path.route
	if path.kind_at(depth) == "colon":
		var c0 := INF
		for i in route.K.size():
			if route.K[i] == "colon":
				c0 = float(route.S[i])
				break
		if ra - c0 < CECUM_ARC:
			return "盲肠"
	var gs = _organs.call("gut_segments") if _organs and _organs.has_method("gut_segments") else null
	if gs != null and bool(gs.ok):
		var rec: Dictionary = gs.record(int(gs.id_at_arc(ra)))
		if not rec.is_empty():
			return str(rec["name"])
	var seg: String = path.segment_at(depth)
	return str(route.SEG_LABEL.get(seg, seg))


func tip_world() -> Vector3:
	return path.position_at(depth) if path else Vector3.ZERO


func tip_tangent() -> Vector3:
	return path.tangent_at(depth) if path else Vector3.FORWARD


## 探头朝向（世界单位向量）：切线按 yaw / pitch 转过。
func view_dir() -> Vector3:
	return -_view_basis().z


func probe_camera() -> Camera3D:
	return _cam


func probe_viewport() -> SubViewport:
	return _viewport


func probe_texture() -> Texture2D:
	return _viewport.get_texture() if _viewport else null


# ------------------------------------------------------------------ 探头转向（view_control 时拖动）
func begin_rotate(_screen: Vector2) -> bool:
	if not active or not view_control:
		return false
	_rotating = true
	return true


func rotate_by_pixels(rel: Vector2) -> void:
	if not active:
		return
	yaw = clampf(yaw - rel.x * DRAG_RAD_PER_PX, -YAW_MAX, YAW_MAX)
	pitch = clampf(pitch - rel.y * DRAG_RAD_PER_PX, -PITCH_MAX, PITCH_MAX)


func end_rotate() -> void:
	_rotating = false


func is_rotating() -> bool:
	return _rotating


func reset_view_dir() -> void:
	yaw = 0.0
	pitch = 0.0


# ------------------------------------------------------------------ 每帧
func _process(delta: float) -> void:
	if not active:
		return
	if not _session_ok():
		exit()
		return
	_update(delta)


func _session_ok() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return false
	var o := organs()
	return o != null and o == _organs and path != null


func _update(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var L := path_length()
	if hold_dir != 0 and delta > 0.0:
		depth_goal = clampf(depth_goal + float(hold_dir) * HOLD_SPEED * delta, 0.0, L)
	if delta > 0.0:
		depth = move_toward(depth, depth_goal, MOVE_SPEED * delta)
	depth = clampf(depth, 0.0, L)
	var tip := path.position_at(depth)
	var basis := _view_basis()
	_tip.global_transform = Transform3D(basis, tip)
	_cam.global_transform = Transform3D(basis, tip - basis.z * 0.0006)
	_update_tube(tip)
	_update_monitor()
	_push_deform(tip)
	if player and player.has_method("set_orbit_anchor_world") and _organs:
		player.call("set_orbit_anchor_world", _organs.call("anus_world") if site == "anus" else path.position_at(path.entry_s))
	last_step_usec = int(Time.get_ticks_usec() - t0)


## 探头基：-Z = 视线（切线转 yaw / pitch），+Y 尽量朝身体前方（腹侧）。
func _view_basis() -> Basis:
	var t := tip_tangent()
	var ref := Vector3.UP
	if _organs and _organs.get("_frame") != null:
		var fr: Transform3D = _organs.get("_frame")
		ref = fr.basis.z.normalized()
		if absf(ref.dot(t)) > 0.92:
			ref = fr.basis.y.normalized()
	if absf(ref.dot(t)) > 0.98:
		ref = Vector3.RIGHT
	var b := Basis.looking_at(t, ref)
	if yaw != 0.0 or pitch != 0.0:
		b = b * Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	return b.orthonormalized()


func _push_deform(tip: Vector3) -> void:
	var o := _organs
	if o == null:
		return
	var d_in := depth - path.entry_s
	if site == "anus" and o.has_method("set_anus_insert"):
		# 同肛门金属球：球 = 先端部（球心在尖端后 TIP_R），杆 = 插入管
		var ball_c := d_in - TIP_R
		var mixv := 1.0 if d_in > -0.004 else 0.0
		o.call("set_anus_insert", ball_c, TIP_R, TUBE_R + WALL, mixv)
	if not o.has_method("set_scope_state"):
		return
	if d_in <= -0.002:
		o.call("set_scope_state", {})
		return
	# skin_k：体表鼓包淡入（刚进入肛门的 3 cm 内不鼓，避免肛周皮肤被顶起）
	var st := {"tip": tip, "soft": 0.006, "clear_r": TUBE_R + WALL, "skin_k": clampf((d_in - 0.03) / 0.04, 0.0, 1.0)}
	var lr: float = path.lumen_radius_at(depth)
	st["sph_r"] = maxf(lr * 1.12, TIP_R + 0.0025) * clampf(d_in / 0.01, 0.0, 1.0)
	if path.kind_at(depth) == "colon" or d_in < 0.02:
		var a0: float = path.along_at(depth)
		var a1: float = path.along_at(maxf(depth - 0.01, path.entry_s))
		var k := (a1 - a0) / 0.01
		if absf(k) < 1e-6:
			a1 = path.along_at(minf(depth + 0.01, path_length()))
			k = (a0 - a1) / 0.01
		st["colon_along"] = a0
		st["along_per_m"] = k
	o.call("set_scope_state", st)


func _frame_camera() -> void:
	if player == null or _organs == null or not player.has_method("apply_orbit_pose"):
		return
	var a: Vector3 = _organs.call("anus_world")
	var ax: Vector3 = _organs.call("anus_axis_world")
	var fr: Transform3D = _organs.get("_frame")
	var from := (-fr.basis.z * 0.75 - ax * 0.35 + fr.basis.x * 0.45).normalized()
	player.call("apply_orbit_pose", a, from, 0.8, false)


# ------------------------------------------------------------------ 模型（占位几何）
func _ensure_rig() -> void:
	if _rig:
		return
	_rig = Node3D.new()
	_rig.name = "EndoscopeRig"
	_rig.top_level = true
	add_child(_rig)
	# 插入管
	_tube = MeshInstance3D.new()
	_tube.name = "Tube"
	_tube.mesh = _build_tube_mesh(8, 2)
	_tube_mat = ShaderMaterial.new()
	_tube_mat.shader = TUBE_SHADER
	_tube_mat.set_shader_parameter("radius", TUBE_R)
	_tube.material_override = _tube_mat
	_tube.layers = TUBE_LAYER
	_tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tube.custom_aabb = AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))
	_rig.add_child(_tube)
	_pts.resize(NPTS)
	# 先端部：黑色圆柱 + 前端面镜头 + 两个导光窗 + 钳道口（-Z = 前）
	_tip = Node3D.new()
	_tip.name = "Tip"
	_rig.add_child(_tip)
	var black := _flat_mat(Color(0.03, 0.03, 0.035), false)
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = TIP_R
	cm.bottom_radius = TIP_R
	cm.height = TIP_LEN
	cm.radial_segments = 16
	cm.rings = 1
	body.mesh = cm
	body.material_override = black
	body.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	body.position = Vector3(0, 0, TIP_LEN * 0.5)
	_tip.add_child(body)
	var face := [
		["Lens", Vector2(0.0, 0.0015), 0.0021, Color(0.05, 0.08, 0.14)],
		["LightL", Vector2(-0.0036, -0.0012), 0.0013, Color(0.95, 0.95, 0.9)],
		["LightR", Vector2(0.0036, -0.0012), 0.0013, Color(0.95, 0.95, 0.9)],
		["Channel", Vector2(0.0, -0.0040), 0.0014, Color(0.0, 0.0, 0.0)],
	]
	for f in face:
		var mi := MeshInstance3D.new()
		mi.name = f[0]
		var dm := CylinderMesh.new()
		dm.top_radius = f[2]
		dm.bottom_radius = f[2]
		dm.height = 0.0006
		dm.radial_segments = 12
		dm.rings = 1
		mi.mesh = dm
		mi.material_override = _flat_mat(f[3], true)
		mi.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		mi.position = Vector3((f[1] as Vector2).x, (f[1] as Vector2).y, -0.0002)
		_tip.add_child(mi)
	_set_layers(_tip, TUBE_LAYER)
	# 同轴照明：暗、近距离、只照脏器层，不投影
	_spot = SpotLight3D.new()
	_spot.name = "ScopeLight"
	_spot.light_energy = SPOT_ENERGY
	_spot.light_color = Color(1.0, 0.97, 0.92)
	_spot.spot_range = 0.14
	_spot.spot_angle = 55.0
	_spot.spot_attenuation = 1.2
	_spot.shadow_enabled = false
	_spot.light_cull_mask = ORGAN_LIGHT_LAYER
	_spot.light_specular = 0.3
	_tip.add_child(_spot)
	# 探头画面
	_viewport = SubViewport.new()
	_viewport.name = "ProbeViewport"
	_viewport.size = VIEW_SIZE
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.positional_shadow_atlas_size = 0
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.handle_input_locally = false
	_viewport.gui_disable_input = true
	add_child(_viewport)
	_cam = Camera3D.new()
	_cam.name = "ProbeCamera"
	_cam.fov = 100.0
	_cam.near = 0.002
	_cam.far = 3.0
	_cam.cull_mask = 0xFFFFF & ~(TUBE_LAYER | SECTION_BITS)
	# 腔内画面整体压暗一点（肠壁本身也受场景灯光照着，不靠这一点就会像开着灯），探头灯仍是主要的近处照明
	var attrs := CameraAttributesPractical.new()
	attrs.exposure_multiplier = PROBE_EXPOSURE
	_cam.attributes = attrs
	_viewport.add_child(_cam)
	_cam.current = true
	# 显示器（占位）：机身 + 屏幕（显示探头画面）+ 支架
	_monitor = Node3D.new()
	_monitor.name = "Monitor"
	_rig.add_child(_monitor)
	var case := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.34, 0.25, 0.04)
	case.mesh = bm
	case.material_override = _flat_mat(Color(0.12, 0.12, 0.13), false)
	_monitor.add_child(case)
	_screen = MeshInstance3D.new()
	_screen.name = "Screen"
	var qm := QuadMesh.new()
	qm.size = Vector2(0.30, 0.225)
	_screen.mesh = qm
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_texture = _viewport.get_texture()
	_screen.material_override = sm
	_screen.position = Vector3(0, 0, 0.0205)
	_monitor.add_child(_screen)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.012
	pm.bottom_radius = 0.012
	pm.height = 1.0
	pm.radial_segments = 8
	pole.mesh = pm
	pole.material_override = _flat_mat(Color(0.2, 0.2, 0.22), false)
	pole.position = Vector3(0, -0.625, -0.02)
	_monitor.add_child(pole)
	_rig.visible = false


func _set_layers(n: Node, layers: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = layers
	for c in n.get_children():
		_set_layers(c, layers)


## 占位材质：unshaded（灯窗 / 镜头）或只漫反射（关镜面，避开 Mobile FP16 光照黑块，HANDOFF 第 7 节第 12 条）。
func _flat_mat(c: Color, unshaded: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


## 静态圆管：每个中心线点 sub 圈，每圈 sides+1 个顶点（UV.y = 点序号，UV.x = 圆周）。
func _build_tube_mesh(sides: int, sub: int) -> ArrayMesh:
	var rings := (NPTS - 1) * sub + 1
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var ind := PackedInt32Array()
	for r in rings:
		var t := float(r) / float(sub)
		for k in sides + 1:
			var a := TAU * float(k) / float(sides)
			v.append(Vector3(cos(a), sin(a), t) * 0.001)
			n.append(Vector3(cos(a), sin(a), 0.0))
			uv.append(Vector2(float(k) / float(sides), t))
	for r in rings - 1:
		for k in sides:
			var a0 := r * (sides + 1) + k
			var b0 := a0 + sides + 1
			ind.append_array([a0, a0 + 1, b0, a0 + 1, b0 + 1, b0])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = ind
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## 中心线：[尖端 → 沿路径回到体外起点]（NPTS_PATH 点）+ [体外起点 → 显示器接口] 的悬垂曲线（其余点）。
func _update_tube(tip: Vector3) -> void:
	var inner: PackedVector3Array = path.sample_points(depth, 0.0, NPTS_PATH)
	for k in NPTS_PATH:
		var p := inner[k]
		_pts[k] = Vector4(p.x, p.y, p.z, 0.0)
	var s0 := inner[NPTS_PATH - 1]
	var out_dir: Vector3 = -(path.axis_fn.call() as Vector3)
	var m := _monitor_connector()
	var c1 := s0 + out_dir * 0.18
	var c2 := m + Vector3.DOWN * 0.35
	var n_ext := NPTS - NPTS_PATH
	for k in n_ext:
		var t := float(k + 1) / float(n_ext)
		var u := 1.0 - t
		var p := s0 * (u * u * u) + c1 * (3.0 * u * u * t) + c2 * (3.0 * u * t * t) + m * (t * t * t)
		_pts[NPTS_PATH + k] = Vector4(p.x, p.y, p.z, 0.0)
	_tube_mat.set_shader_parameter("pts", _pts)
	_tube_mat.set_shader_parameter("npts", NPTS)


func _monitor_pos() -> Vector3:
	var a: Vector3 = path.position_at(0.0)
	var right := Vector3.RIGHT
	if _organs and _organs.get("_frame") != null:
		right = (_organs.get("_frame") as Transform3D).basis.x
	right.y = 0.0
	if right.length_squared() < 1e-6:
		right = Vector3.RIGHT
	return a + right.normalized() * 0.55 + Vector3.UP * 0.3


func _monitor_connector() -> Vector3:
	return _monitor.global_position + Vector3.DOWN * 0.13 if _monitor else _monitor_pos()


func _update_monitor() -> void:
	var p := _monitor_pos()
	var face := path.position_at(0.0) - p
	face.y = 0.0
	if face.length_squared() < 1e-6:
		face = Vector3.FORWARD
	# 屏幕（+Z 面）朝向身体
	_monitor.global_transform = Transform3D(Basis.looking_at(-face.normalized(), Vector3.UP), p)
