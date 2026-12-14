extends RefCounted
## t204u 非网格穿孔的皮肤弹孔贴图：子弹打中皮肤、但皮肤网格没有被真正冲出弹孔时，
## 在命中点贴一张写实弹孔贴图（assets/props/skin_bullet_hole.png，自绘：中心深色创口、暗红凝血缘、擦伤圈、血晕，边缘柔和淡出）。
## 每个 OrganRig（主角 / 分身）各一份，互不影响。
## 定位：命中点绑定到皮肤网格三角形（重心坐标）；每帧用该网格当前蒙皮姿态（含布娃娃物理骨）重建三角形，
## 再叠加与皮肤着色器同一套 belly_skin_offset_ab（膨腹 + 颤动），所以贴图始终贴在当前皮肤表面上。
## 显示：每处一个固定 QuadMesh 的 MeshInstance3D，只改位姿，不重建网格；共用一个 StandardMaterial3D。
const TEX := preload("res://assets/props/skin_bullet_hole.png")
const MAX_MARKS := 16
const LIFT := 0.0018          # 沿外法线外浮，避免与皮肤 z-fighting

var marks: Array = []        # {"mi", "i0", "i1", "i2", "bary": Vector3, "size", "exit", "hidden"}
var nodes: Array = []
var mat: StandardMaterial3D = null
static var _quad: QuadMesh = null


static func quad() -> QuadMesh:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE
	return _quad


func add(mark: Dictionary) -> void:
	marks.append(mark)
	while marks.size() > MAX_MARKS:
		marks.pop_front()


func clear() -> void:
	marks.clear()
	for n in nodes:
		if n != null and is_instance_valid(n):
			(n as MeshInstance3D).visible = false


func ensure_nodes(parent: Node, layers: int) -> void:
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_texture = TEX
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.roughness = 0.55
		mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	while nodes.size() < MAX_MARKS:
		var mi := MeshInstance3D.new()
		mi.name = "SkinBulletMark_%d" % nodes.size()
		mi.mesh = quad()
		mi.material_override = mat
		mi.top_level = true
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mi.layers = layers
		mi.visible = false
		mi.add_to_group("skin_bullet_mark")
		parent.add_child(mi)
		nodes.append(mi)
