extends Node3D
## t147u「内窥镜显示器」：载具菜单里生成的可放置道具（vehicle_system.spawn_at_aim("endo_monitor")）。
## 无线（t148u）：和内窥镜之间没有连线。屏幕直接用探头 SubViewport 的纹理（不另开摄像机）；内窥镜开机（插入中 / 保持中 / 取出中）
## 显示实时画面，关机后黑屏。屏幕材质 unshaded（Mobile FP16 光照 / 管线变体安全，HANDOFF §7）。
## 靠近后按载具的「上载具」流程（F / 屏幕按钮）= interact（t149u）：有镜子在体内 → 直接进内窥镜模式看它；没有 → 打开插入位置选择。
## 画面更新：endoscope_mode.feed_policy() 查 is_watched()（这台显示器在主相机视野里）决定保持中是否隔帧刷新探头视口。
const ProbeFisheye := preload("res://scripts/fx/probe_fisheye.gd")   # t146u 鱼眼

const KIND := "endo_monitor"
## t153u：屏幕线性 ×4（0.56×0.42 → 2.24×1.68 m）。t170u：**只放大屏幕**（边框 / 厚度适度 ×FRAME_SCALE），
## 底座、立杆、名牌恢复到放大前（缩放 1）的尺寸；立杆顶 = 原来屏幕下沿高度，机身下沿坐在立杆顶上（不悬空、不插进底座）。
const SCREEN_LINEAR_SCALE := 4.0
const FRAME_SCALE := 2.0           # 机身边框 / 厚度的放大（屏幕部分）
const SCREEN_BASE := Vector2(0.56, 0.42)   # 缩放 1 时的屏幕（0.4.72 的尺寸；再之前的占位显示器 0.30 × 0.225）
const SCREEN_SIZE := SCREEN_BASE * SCREEN_LINEAR_SCALE
const CASE_PAD := 0.03 * FRAME_SCALE
const CASE_DEPTH := 0.05 * FRAME_SCALE
const BASE_R_TOP := 0.22           # 底座（原尺寸）
const BASE_R_BOTTOM := 0.25
const BASE_H := 0.04
const POLE_R := 0.016              # 立杆（原粗细）
const POLE_TOP := 1.32 - 0.42 * 0.5   # 原来屏幕下沿高度 1.11 m
const CASE_BOTTOM := POLE_TOP
const SCREEN_Y := CASE_BOTTOM + CASE_PAD + SCREEN_SIZE.y * 0.5   # 屏幕中心离地高度（≈ 2.01 m）
const DISPLAY_NAME := "内窥镜显示器"

var vehicle_id := ""
var is_default := false
var is_menu_spawned := false
var spawn_map := ""
var occupied := false                      # 载具系统接口：显示器永远不可「乘坐」

var _screen: MeshInstance3D
var _screen_mat: ShaderMaterial   # t146u：unshaded 鱼眼屏幕（scripts/fx/probe_fisheye.gd）
var _notifier: VisibleOnScreenNotifier3D
var _shown_tex: Texture2D = null
var _powered := false
var core_options: Dictionary = {}


func _ready() -> void:
	add_to_group("endoscope_monitors")
	name = "EndoscopeMonitor" if name == "" else name
	_build()
	set_process(true)


func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED   # Mobile FP16 光照黑块（HANDOFF §7 第 12 条）
	return m


func _build() -> void:
	var body_c := Color(0.12, 0.12, 0.13)
	# 底座 + 立杆
	var base := MeshInstance3D.new()
	base.name = "Base"
	var bm := CylinderMesh.new()
	bm.top_radius = BASE_R_TOP
	bm.bottom_radius = BASE_R_BOTTOM
	bm.height = BASE_H
	bm.radial_segments = 16
	base.mesh = bm
	base.material_override = _flat(Color(0.18, 0.18, 0.2))
	base.position = Vector3(0, bm.height * 0.5, 0)
	add_child(base)
	var pole := MeshInstance3D.new()
	pole.name = "Pole"
	var pm := CylinderMesh.new()
	pm.top_radius = POLE_R
	pm.bottom_radius = POLE_R
	pm.height = POLE_TOP + CASE_PAD   # 顶端伸进机身下沿一点（机身背面挂在杆上）
	pm.radial_segments = 8
	pole.mesh = pm
	pole.material_override = _flat(Color(0.2, 0.2, 0.22))
	pole.position = Vector3(0, pm.height * 0.5, -0.03)
	add_child(pole)
	# 机身
	var case := MeshInstance3D.new()
	case.name = "Case"
	var cm := BoxMesh.new()
	cm.size = Vector3(SCREEN_SIZE.x + CASE_PAD * 2.0, SCREEN_SIZE.y + CASE_PAD * 2.0, CASE_DEPTH)
	case.mesh = cm
	case.material_override = _flat(body_c)
	case.position = Vector3(0, SCREEN_Y, 0)
	add_child(case)
	# 屏幕（+Z 面，生成时朝向玩家）
	_screen = MeshInstance3D.new()
	_screen.name = "Screen"
	var qm := QuadMesh.new()
	qm.size = SCREEN_SIZE
	_screen.mesh = qm
	_screen_mat = ProbeFisheye.new_screen_material()   # unshaded、黑屏起步；和 HUD 小窗同一个鱼眼函数 / 强度
	_screen.material_override = _screen_mat
	_screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_screen.position = Vector3(0, SCREEN_Y, CASE_DEPTH * 0.5 + 0.001)
	add_child(_screen)
	# 名牌
	var lbl := Label3D.new()
	lbl.name = "NameTag"
	lbl.text = DISPLAY_NAME
	lbl.font_size = 28
	lbl.pixel_size = 0.0012
	lbl.modulate = Color(0.85, 0.88, 0.92)
	lbl.position = Vector3(0, SCREEN_Y - SCREEN_SIZE.y * 0.5 - CASE_PAD * 0.5, CASE_DEPTH * 0.5 + 0.003)
	add_child(lbl)
	_notifier = VisibleOnScreenNotifier3D.new()
	_notifier.name = "OnScreen"
	_notifier.aabb = AABB(Vector3(-SCREEN_SIZE.x * 0.5, -SCREEN_SIZE.y * 0.5, -CASE_DEPTH * 0.6), Vector3(SCREEN_SIZE.x, SCREEN_SIZE.y, CASE_DEPTH * 1.2))
	_notifier.position = Vector3(0, SCREEN_Y, 0)
	add_child(_notifier)


## 场景里受控角色的内窥镜（endoscope_mode.gd 在 setup 时进 "endoscope_mode" 组）；优先已开机的那个。
func endoscope() -> Node:
	var first: Node = null
	for e in get_tree().get_nodes_in_group("endoscope_mode"):
		if not is_instance_valid(e):
			continue
		if e.has_method("is_powered") and bool(e.call("is_powered")):
			return e
		if first == null:
			first = e
	return first


func is_powered() -> bool:
	return _powered


## 屏幕当前显示的纹理（null = 黑屏）。
func screen_texture() -> Texture2D:
	return _shown_tex


## 这台显示器在主相机里能看到（决定保持中的探头画面要不要继续刷新）。
func is_watched() -> bool:
	return core_options.get("prop_monitor_video", true) and is_visible_in_tree() and _notifier != null and _notifier.is_on_screen()


func _process(_dt: float) -> void:
	var em := endoscope()
	var on := bool(core_options.get("prop_monitor_video", true)) and em != null and bool(em.call("is_powered"))
	var tex: Texture2D = em.call("probe_texture") if on else null
	if tex == _shown_tex and on == _powered:
		return
	_powered = on
	_shown_tex = tex
	ProbeFisheye.set_screen(_screen_mat, tex)


## t149u：像上载具一样交互。有镜子在体内 → 进内窥镜模式；没有 → 打开插入位置选择（HUD 的 endoscope_ui）。
## 返回 "resume" / "picker" / ""（失败）。
func interact() -> String:
	if not core_options.get("prop_monitor_access", true):
		return ""
	var em := endoscope()
	if em == null:
		return ""
	if bool(em.call("is_active")):
		return "resume"
	if em.has_method("is_inserted") and bool(em.call("is_inserted")):
		return "resume" if bool(em.call("resume")) else ""
	for ui in get_tree().get_nodes_in_group("endoscope_ui"):
		if ui.has_method("open_picker") and bool(ui.call("open_picker")):
			return "picker"
	return ""
