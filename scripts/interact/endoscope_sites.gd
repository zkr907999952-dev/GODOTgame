extends RefCounted
## t117u / t121u 内窥镜插入位置表。新位置 = 在 SITES 里加一条 + 在 build_path() 里写它的入口 / 体内节点表 / 出口。
##  - anus（肛门）：入口 = OrganRig.anus_world()，轴 = anus_axis_world()；体内 = GutRoute 全部节点倒序
##    （肛管 → 大肠 → 回盲瓣 → 回肠 → 空肠 → 十二指肠 → 幽门 → 胃 → 食管 → 咽 → 口腔）；出口 = 嘴（唇前），可再伸出 15 cm。
##  - mouth（口腔）：同一条路线正序；入口 = 嘴，出口 = 肛门（可再伸出 15 cm）。
##  - vagina（阴道，t124u）：ReproRoute（assets/organs/repro_route.json）阴道 → 宫颈 → 内口；进宫腔后自由模式（endoscope_mode），
##    对准输卵管口突破后换成 build_vagina_path(organs, "l"/"r") 那条带输卵管的路径。
## 小肠用当前生效的布局（OrganRig.set_si_mode 会把路线里的小肠节点换成经典路线，build_path 时取 organs.gut_route()）。
const EndoscopePathScript := preload("res://scripts/interact/endoscope_path.gd")

const SITES := [
	{"id": "anus", "label": "肛门", "enabled": true},
	{"id": "vagina", "label": "阴道", "enabled": true},
	{"id": "mouth", "label": "口腔", "enabled": true},
]
const OPEN_LIPS := Vector3(0, 1.4745, 0.1196) # jawOpen=1 时两唇缘中点（绑定空间）


static func site_label(id: String) -> String:
	for s in SITES:
		if str(s["id"]) == id:
			return str(s["label"])
	return id


static func is_enabled(id: String) -> bool:
	for s in SITES:
		if str(s["id"]) == id:
			return bool(s["enabled"])
	return false


## t124u：当前不能用的原因（"" = 可用）。阴道：子宫脱垂中 / 子宫已摘除或隐藏 / 缺少生殖道路线数据 → 禁用并在选择框里显示原因。
static func block_reason(id: String, organs: Node) -> String:
	if not is_enabled(id):
		return "待开发"
	if id != "vagina" or organs == null:
		return ""
	var rr = organs.call("repro_route") if organs.has_method("repro_route") else null
	if rr == null or not bool(rr.ok):
		return "缺少生殖道路线"
	if organs.has_method("has_prolapse") and bool(organs.call("has_prolapse")):
		return "子宫脱垂中"
	if organs.has_method("uterus_in_body_visible") and not bool(organs.call("uterus_in_body_visible")):
		return "子宫已摘除"
	return ""


## t124u 阴道：路线节点 = ReproRoute main 里阴道 / 宫颈节点 + 第一个子宫腔节点（宫颈内口）；side = "l"/"r" 时再接上该侧输卵管
## （内口 → 输卵管口是宫腔里的一段直线，关口在输卵管口）。入口 = main 第 0 个节点（阴道外口，蒙皮）。
static func build_vagina_path(organs: Node, side: String = ""):
	var rr = organs.call("repro_route") if organs and organs.has_method("repro_route") else null
	if rr == null or not bool(rr.ok):
		return null
	var main_ids: PackedInt32Array = rr.indices("main")
	var nodes := PackedInt32Array()
	for k in range(1, main_ids.size()):
		var i := main_ids[k]
		var sg := str(rr.SEG[i])
		if sg == "cavity":
			nodes.append(i)
			break
		nodes.append(i)
	if side != "":
		for i in rr.indices("tube_" + side):
			nodes.append(i)
	var i0: int = main_ids[0]
	var i2: int = main_ids[mini(2, main_ids.size() - 1)]
	# t132u：入口 / 阴道段钉在 OrganRig.vagina_canal()（蒙皮后的通道：外口 + 直轴，金属球和 set_canal_dilate 用的同一条），
	# 以前用路线节点，外口差 1.4 cm、阴道里偏 4–9 mm → 管从阴道壁 / 外阴里穿过去、入口撑开对不上。
	var canal_fn := func() -> Array:
		var c: Dictionary = organs.call("vagina_canal") if organs.has_method("vagina_canal") else {}
		if c.is_empty():
			return []
		var fr: Transform3D = organs.get("_frame")
		var ax: Vector3 = (fr.basis * (c["axis_ab"] as Vector3)).normalized()
		return [fr * (c["opening_ab"] as Vector3), ax, float(c.get("length", 0.06))]
	var entry_fn := func() -> Vector3:
		var c: Array = canal_fn.call()
		return c[0] if not c.is_empty() else rr.skin_indices(PackedInt32Array([i0]))[0]
	var axis_fn := func() -> Vector3:
		var c: Array = canal_fn.call()
		if not c.is_empty():
			return c[1]
		var pp: PackedVector3Array = rr.skin_indices(PackedInt32Array([i0, i2]))
		var d := pp[1] - pp[0]
		return d.normalized() if d.length_squared() > 1e-10 else Vector3.UP
	var p = EndoscopePathScript.new()
	if not p.build("vagina", rr, nodes, rr.P[i0], entry_fn, axis_fn):
		return null
	var vag_ks := PackedInt32Array()
	for k in p.idx.size():
		if str(rr.SEG[p.idx[k]]) == "vagina":
			vag_ks.append(k + 2)
	p.post_fn = func(pts: PackedVector3Array) -> PackedVector3Array:
		var c: Array = canal_fn.call()
		if c.is_empty():
			return pts
		var o: Vector3 = c[0]
		var ax: Vector3 = c[1]
		var L: float = c[2]
		for k in vag_ks:
			pts[k] = o + ax * clampf((pts[k] - o).dot(ax), 0.0, L)
		return pts
	return p


static func build_path(id: String, organs: Node):
	if organs == null or not is_enabled(id):
		return null
	if id == "vagina":
		return build_vagina_path(organs) if block_reason(id, organs) == "" else null
	var route = organs.call("gut_route") if organs.has_method("gut_route") else null
	if route == null or not bool(route.ok):
		return null
	var P: PackedVector3Array = route.P
	var n: int = P.size()
	var anus_rest: Vector3 = organs.get("ANUS_REST")
	var sk: Skeleton3D = organs.get("_skel")
	var head := sk.find_bone("C_Head_a")
	var inv := sk.get_bone_global_rest(head).affine_inverse()
	var head_pose := func() -> Transform3D:
		return organs._skel_world_xf() * sk.get_bone_global_pose(head) * inv
	var mouth_rest := OPEN_LIPS
	var anus_fn := func() -> Vector3: return organs.anus_world()
	var anus_in := func() -> Vector3: return organs.anus_axis_world()
	var anus_out := func() -> Vector3: return -organs.anus_axis_world()
	var mouth_fn := func() -> Vector3: return head_pose.call() * OPEN_LIPS
	var mouth_in := func() -> Vector3: return -head_pose.call().basis.z
	var mouth_out := func() -> Vector3: return head_pose.call().basis.z
	var nodes := PackedInt32Array()
	var p = EndoscopePathScript.new()
	var ok := false
	match id:
		"anus":
			for i in range(n - 1, -1, -1):
				nodes.append(i)
			ok = p.build("anus", route, nodes, anus_rest, anus_fn, anus_in, mouth_rest, mouth_fn, mouth_out)
		"mouth":
			for i in n:
				nodes.append(i)
			ok = p.build("mouth", route, nodes, mouth_rest, mouth_fn, mouth_in, anus_rest, anus_fn, anus_out)
	if not ok:
		return null
	# 两个方向共用相同的口腔、肛管定位。只处理端部，逐渐接回咽和直肠蒙皮。
	var oral := {}
	var anal := {}
	var axis: Vector3 = (organs.ANUS_AXIS_TO - anus_rest).normalized()
	for k in p.idx.size():
		var i: int = p.idx[k]
		var pt := P[i]
		if str(route.SEG[i]) in ["oral_cavity", "pharynx"] and pt.y > 1.445:
			var y := OPEN_LIPS.y + 0.004 * (1.0 - smoothstep(0.076, 0.108, pt.z))
			oral[k+2] = [Vector3(0, minf(y, pt.y), pt.z), smoothstep(1.445, 1.475, pt.y)]
		elif str(route.SEG[i]) in ["anus", "rectum"]:
			var d := (pt - anus_rest).dot(axis)
			if d < 0.070:
				anal[k+2] = Vector2(d, 1.0 - smoothstep(0.042, 0.070, d))
	p.post_fn = func(pts: PackedVector3Array) -> PackedVector3Array:
		var h: Transform3D = head_pose.call()
		for k in oral:
			pts[k] = pts[k].lerp(h * (oral[k][0] as Vector3), oral[k][1])
		var origin: Vector3 = anus_fn.call()
		var inward: Vector3 = anus_in.call()
		for k in anal:
			pts[k] = pts[k].lerp(origin + inward * anal[k].x, anal[k].y)
		return pts
	return p
