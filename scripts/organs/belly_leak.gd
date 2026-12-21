extends RefCounted
## t200u（0.4.96+）膨胀腹壁破腹喷水泄压：每个 OrganRig（主角 / 分身）各持一个，状态完全独立。
## 前提：体内气 + 液总量（含腹腔游离量）> 500 ml，且存在腹壁破口：
##   · 弹孔（只认能在腹壁留孔的子弹），孔要么「弹道经过肠道」（前提 B），要么本分身消化道已穿孔 / 断裂 / 腹腔有游离量（前提 A）；
##   · 手术腹壁破损（切口 / 皮瓣）只认前提 A，按 SURGERY_MULT 倍单孔流速泄压。
## 流速 = 权重（活跃弹孔数 + 手术 4）× HOLE_K × 富余量^0.75（富余量 = 总量 − 500）：内容物越多越快，接近 500 平滑归零，
## 有限时间内停在 500 ml（每步扣量不超过富余量，绝不低于 500）。最多同时 5 个弹孔（再打新孔替换最旧的）。
## 视觉：6 个固定拓扑抛物线水流（5 弹孔 + 1 手术口）共用一个静态 ArrayMesh，只改 uniform / 位姿，不重建网格。
const MAX_HOLES := 5
const RESIDUAL_ML := 500.0
const HOLE_K := 0.30            # ml/s ÷ 富余量^LEAK_EXP（单孔：4000 ml 时 ≈ 136 ml/s，约 1.7 分钟泄回 500）
const LEAK_EXP := 0.75
const SURGERY_MULT := 4.0       # 手术破口 = 4 个弹孔的流速
const FADE_ML := 120.0          # 富余量低于此值时水流强度随之淡出
const STRONG_ML := 3500.0       # 富余量达到此值 = 满压（射程 / 粗细最大）
const VIS_EASE := 6.0
const SPRAY_SHADER := preload("res://shaders/belly_leak_spray.gdshader")
const RADIAL := 8
const LENGTH := 24

static var _mesh: ArrayMesh = null

var holes: Array = []           # {"ab": 静止腹部局部坐标, "n_ab": 外法线(ab), "via_gut": bool, "id": int, "seed": float}
var surgery_open := false
var surgery_ab := Vector3.ZERO
var surgery_n_ab := Vector3(0, 0, 1)
var leak_rate := 0.0            # 当前总流速 ml/s
var leak_weight := 0.0
var active_holes := 0
var surgery_active := false
var excess_ml := 0.0
var vis := PackedFloat32Array()  # 0..MAX_HOLES-1 = 弹孔，MAX_HOLES = 手术口（平滑后的显示强度）
var nodes: Array = []            # MeshInstance3D × (MAX_HOLES + 1)
var mats: Array = []
var gp_serial := -1
var time := 0.0
var _serial := 0


func _init() -> void:
	vis.resize(MAX_HOLES + 1)
	vis.fill(0.0)


static func spray_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in LENGTH + 1:
		var t := float(j) / float(LENGTH)
		for i in RADIAL + 1:
			var u := float(i) / float(RADIAL)
			var a := u * TAU
			verts.append(Vector3(cos(a), sin(a), t))
			norms.append(Vector3(cos(a), sin(a), 0.0))
			uvs.append(Vector2(u, t))
	for j in LENGTH:
		for i in RADIAL:
			var a0 := j * (RADIAL + 1) + i
			var b0 := a0 + RADIAL + 1
			idx.append_array(PackedInt32Array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return _mesh


## 弹药能否在腹壁留下穿孔：手枪 / 冲锋枪 / 步枪 / 霰弹（实弹）可以；橡皮弹 / 布袋弹 / 钝器 / 拳脚等不行。
## par["wall_hole"] 显式指定时以它为准。
static func ammo_leaves_wall_hole(par: Dictionary) -> bool:
	if par.has("wall_hole"):
		return bool(par["wall_hole"])
	var cat := str(par.get("category", ""))
	if cat in ["rubber", "beanbag", "blunt", "foam", "bb", "stun", "taser", "fist", "melee", "water", "paint"]:
		return false
	var e := float(par.get("energy", 0.5))
	if cat in ["pistol", "smg", "rifle", "shotgun", "sniper"]:
		return e >= 0.15
	return e >= 0.3


func add_hole(ab: Vector3, n_ab: Vector3, via_gut: bool) -> void:
	_serial += 1
	holes.append({"ab": ab, "n_ab": n_ab.normalized() if n_ab.length_squared() > 1e-8 else Vector3(0, 0, 1), "via_gut": via_gut, "id": _serial, "seed": fmod(float(_serial) * 0.618, 1.0) * 10.0})
	while holes.size() > MAX_HOLES:
		holes.pop_front()
		# 被挤掉的旧孔对应的显示槽整体左移，避免新孔沿用旧孔强度跳变
		for i in MAX_HOLES - 1:
			vis[i] = vis[i + 1]
		vis[MAX_HOLES - 1] = 0.0


func clear() -> void:
	holes.clear()
	surgery_open = false
	leak_rate = 0.0
	leak_weight = 0.0
	active_holes = 0
	surgery_active = false
	excess_ml = 0.0
	vis.fill(0.0)
	for n in nodes:
		if n and is_instance_valid(n):
			(n as MeshInstance3D).visible = false
			((n as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("intensity", 0.0)


func hole_active(i: int, gp) -> bool:
	if i < 0 or i >= holes.size():
		return false
	return holes[i]["n_ab"].z > 0.0 and (bool(holes[i]["via_gut"]) or bool(gp.has_digestive_leak()))


static func rate_for(total_ml: float, weight: float) -> float:
	var e := maxf(total_ml - RESIDUAL_ML, 0.0)
	if e <= 0.0 or weight <= 0.0:
		return 0.0
	return weight * HOLE_K * pow(e, LEAK_EXP)


## 推进一次泄压；返回本步排出量（ml）。
func step(dt: float, gp) -> float:
	time += dt
	active_holes = 0
	for i in holes.size():
		if hole_active(i, gp):
			active_holes += 1
	surgery_active = surgery_open and surgery_n_ab.z > 0.0 and bool(gp.has_digestive_leak())
	leak_weight = float(active_holes) + (SURGERY_MULT if surgery_active else 0.0)
	var total := float((gp.total_contents() as Dictionary)["total"])
	excess_ml = maxf(total - RESIDUAL_ML, 0.0)
	if excess_ml < 0.01:
		excess_ml = 0.0   # 浮点累加误差死区：视为已停在 500
	leak_rate = rate_for(total, leak_weight) if excess_ml > 0.0 else 0.0
	var out := 0.0
	if dt > 0.0 and leak_rate > 0.0:
		var want := minf(leak_rate * dt, excess_ml)
		if excess_ml - want < 0.05:
			want = excess_ml
		out = float((gp.drain_external(want) as Dictionary)["total"])
		excess_ml = maxf(excess_ml - out, 0.0)
		if excess_ml < 0.01:
			excess_ml = 0.0
			leak_rate = 0.0   # 已泄回 500：本步之后不再流
	# 显示强度：活跃且有富余 → 按富余淡入；否则淡出到 0
	var fade := smoothstep(0.0, FADE_ML, excess_ml) if leak_weight > 0.0 else 0.0
	var a := 1.0 if dt <= 0.0 else 1.0 - exp(-VIS_EASE * dt)
	for i in MAX_HOLES:
		var tgt := fade if hole_active(i, gp) else 0.0
		vis[i] = tgt if absf(tgt - vis[i]) < 1e-3 or tgt == 0.0 and excess_ml <= 0.0 else vis[i] + (tgt - vis[i]) * a
	var st := fade if surgery_active else 0.0
	vis[MAX_HOLES] = st if absf(st - vis[MAX_HOLES]) < 1e-3 or st == 0.0 and excess_ml <= 0.0 else vis[MAX_HOLES] + (st - vis[MAX_HOLES]) * a
	return out


## 满压比 0..1（射程 / 粗细用）。
func strength() -> float:
	return clampf(sqrt(excess_ml / STRONG_ML), 0.0, 1.0)


func ensure_nodes(parent: Node) -> void:
	if nodes.size() == MAX_HOLES + 1 and is_instance_valid(nodes[0]):
		return
	nodes.clear()
	mats.clear()
	for i in MAX_HOLES + 1:
		var label := "BellyLeakSpray_%d" % i if i < MAX_HOLES else "BellyLeakSpray_Surgery"
		var mi := make_spray(parent, label, float(i) * 1.37)
		nodes.append(mi)
		mats.append(mi.material_override)


static func make_spray(parent: Node, label: String, seed_value: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = spray_mesh()
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-2.5, -3.0, -2.5), Vector3(5.0, 5.0, 5.0))
	mi.ignore_occlusion_culling = true
	mi.visible = false
	var mat := ShaderMaterial.new()
	mat.shader = SPRAY_SHADER
	mat.render_priority = 40
	mat.set_shader_parameter("seed", seed_value)
	mi.material_override = mat
	parent.add_child(mi)
	return mi


## 摆放第 i 条水流：origin / dir 为世界坐标；surgery = 手术大口（更粗、更猛的涌流）。
func place(i: int, origin: Vector3, dir: Vector3, surgery: bool) -> void:
	if i < 0 or i >= nodes.size():
		return
	update_spray(nodes[i], origin, dir, surgery, vis[i], strength(), time)


static func update_spray(mi: MeshInstance3D, origin: Vector3, dir: Vector3, surgery: bool, v: float, s: float, phase: float) -> void:
	var mat := mi.material_override as ShaderMaterial
	if v <= 0.01 or not origin.is_finite():
		if mi.visible:
			mi.visible = false
			mat.set_shader_parameter("intensity", 0.0)
		return
	mi.global_transform = Transform3D(Basis.IDENTITY, origin)
	mat.set_shader_parameter("intensity", v)
	mat.set_shader_parameter("strength", s)
	mat.set_shader_parameter("time_phase", phase)
	mat.set_shader_parameter("dir_w", dir.normalized() if dir.length_squared() > 1e-8 else Vector3.FORWARD)
	if surgery:
		mat.set_shader_parameter("speed", lerpf(0.30, 1.9, s))
		mat.set_shader_parameter("flight", lerpf(0.28, 0.46, s))
		mat.set_shader_parameter("r0", lerpf(0.007, 0.016, s))
		mat.set_shader_parameter("r1", lerpf(0.018, 0.048, s))
	else:
		mat.set_shader_parameter("speed", lerpf(0.30, 3.2, s))
		mat.set_shader_parameter("flight", lerpf(0.22, 0.42, s))
		mat.set_shader_parameter("r0", lerpf(0.0016, 0.0034, s))
		mat.set_shader_parameter("r1", lerpf(0.005, 0.017, s))
	mi.visible = true


func visible_count() -> int:
	var n := 0
	for mi in nodes:
		if mi and is_instance_valid(mi) and (mi as MeshInstance3D).visible:
			n += 1
	return n
