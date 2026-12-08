extends Node
## 0.4.46 肛门金属球：刚性直杆 + 球，沿直肠下段轴线插入肛门（上下拖动 = 进 / 出，球径滑条共用「长柄金属球」）。
## 撑开 / 包裹 / 弹性回缩由 OrganRig.set_anus_insert + 着色器 anus_dilate_offset 完成（同阴道 dilate 的径向下限）。

const MAX_DEPTH := 0.07
const MIN_DEPTH := -0.03
const ROD_LEN := 0.26
const ROD_R := 0.0035
const DRAG_GAIN := 0.00035  # 每像素深度

var mode: Node
var organs: Node
var player: Node
var depth: float = -0.02
var diameter: float = 0.02
var dragging := false
var _drag_y := 0.0
var _depth0 := 0.0
var _root: Node3D
var _ball: MeshInstance3D
var _rod: MeshInstance3D


func setup(p_mode: Node, p_organs: Node, p_player: Node) -> void:
	mode = p_mode
	organs = p_organs
	player = p_player


func activate() -> void:
	if _root == null:
		_build()
	_root.visible = true
	depth = MIN_DEPTH
	_sync()


func deactivate() -> void:
	if organs and organs.has_method("clear_anus_insert"):
		organs.call("clear_anus_insert")
	if _root:
		_root.visible = false


func set_diameter(d: float) -> void:
	diameter = clampf(d, 0.008, 0.05)
	if _ball:
		(_ball.mesh as SphereMesh).radius = diameter * 0.5
		(_ball.mesh as SphereMesh).height = diameter
	_sync()


func set_depth(d: float) -> void:
	depth = clampf(d, MIN_DEPTH, MAX_DEPTH)
	_sync()


func begin_drag(screen: Vector2, _origin: Vector3, _dir: Vector3) -> bool:
	if _root == null or not _root.visible:
		activate()
	dragging = true
	_drag_y = screen.y
	_depth0 = depth
	return true


func update_drag(screen: Vector2, _origin: Vector3, _dir: Vector3) -> void:
	if not dragging:
		return
	# 往上拖 = 往里推（沿直肠轴）
	set_depth(_depth0 + (_drag_y - screen.y) * DRAG_GAIN)


func end_drag() -> void:
	dragging = false


func is_caught() -> bool:
	return false


func _build() -> void:
	_root = Node3D.new()
	_root.name = "AnalBallRoot"
	add_child(_root)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.82, 0.84, 0.88)
	mat.metallic = 1.0
	mat.roughness = 0.22
	_ball = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = diameter * 0.5
	sm.height = diameter
	sm.radial_segments = 32
	sm.rings = 16
	_ball.mesh = sm
	_ball.material_override = mat
	_root.add_child(_ball)
	_rod = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = ROD_R
	cm.bottom_radius = ROD_R
	cm.height = ROD_LEN
	cm.radial_segments = 16
	_rod.mesh = cm
	_rod.material_override = mat
	_root.add_child(_rod)


func ball_world() -> Vector3:
	if organs == null:
		return Vector3.ZERO
	var a: Vector3 = organs.call("anus_world")
	var ax: Vector3 = organs.call("anus_axis_world")
	return a + ax * depth


func _sync() -> void:
	if organs == null or _root == null:
		return
	var ax: Vector3 = organs.call("anus_axis_world")
	var b := ball_world()
	_ball.global_position = b
	# 杆：从球心往外沿轴伸出
	var c := b - ax * (ROD_LEN * 0.5)
	var up := ax
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var fwd := side.cross(up).normalized()
	_rod.global_transform = Transform3D(Basis(side, up, fwd), c)
	var r := diameter * 0.5
	var mixv := 1.0 if depth + r > -0.004 and _root.visible else 0.0
	organs.call("set_anus_insert", depth, r, ROD_R + 0.0015, mixv)


func _physics_process(_delta: float) -> void:
	if _root and _root.visible:
		_sync()
