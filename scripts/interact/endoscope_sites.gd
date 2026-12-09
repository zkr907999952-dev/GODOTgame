extends RefCounted
## t117u / t121u 内窥镜插入位置表。新位置 = 在 SITES 里加一条 + 在 build_path() 里写它的入口 / 体内节点表 / 出口。
##  - anus（肛门）：入口 = OrganRig.anus_world()，轴 = anus_axis_world()；体内 = GutRoute 全部节点倒序
##    （肛管 → 大肠 → 回盲瓣 → 回肠 → 空肠 → 十二指肠 → 幽门 → 胃 → 食管 → 咽 → 口腔）；出口 = 嘴（唇前），可再伸出 15 cm。
##  - mouth（口腔）：同一条路线正序；入口 = 嘴，出口 = 肛门（可再伸出 15 cm）。
##  - vagina（阴道，待开发）：GutRoute 里没有阴道 → 宫颈 → 宫腔的中心线，要新建（OrganRig.vagina_canal() 有外口 / 宫颈 / 轴）。
## 小肠用当前生效的布局（OrganRig.set_si_mode 会把路线里的小肠节点换成经典路线，build_path 时取 organs.gut_route()）。
const EndoscopePathScript := preload("res://scripts/interact/endoscope_path.gd")

const SITES := [
	{"id": "anus", "label": "肛门", "enabled": true},
	{"id": "vagina", "label": "阴道", "enabled": false},
	{"id": "mouth", "label": "口腔", "enabled": true},
]
const LIP_OUT := 0.014           # 嘴的入口点在口腔路线第一个节点外多远（唇前）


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


## 嘴：口腔路线第 0 个节点（蒙皮）+ 沿前几个节点的反方向往外 LIP_OUT。
static func _mouth_axis_out(route) -> Vector3:
	var pp: PackedVector3Array = route.call("skin_indices", PackedInt32Array([0, 4]))
	var d := pp[0] - pp[1]
	return d.normalized() if d.length_squared() > 1e-10 else Vector3.FORWARD


static func _mouth_world(route) -> Vector3:
	var pp: PackedVector3Array = route.call("skin_indices", PackedInt32Array([0, 4]))
	var d := pp[0] - pp[1]
	var out := d.normalized() if d.length_squared() > 1e-10 else Vector3.FORWARD
	return pp[0] + out * LIP_OUT


static func build_path(id: String, organs: Node):
	if organs == null or not is_enabled(id):
		return null
	var route = organs.call("gut_route") if organs.has_method("gut_route") else null
	if route == null or not bool(route.ok):
		return null
	var P: PackedVector3Array = route.P
	var n: int = P.size()
	var anus_rest: Vector3 = organs.get("ANUS_REST")
	var mouth_rest: Vector3 = P[0] + (P[0] - P[4]).normalized() * LIP_OUT
	var anus_fn := func() -> Vector3: return organs.call("anus_world")
	var anus_in := func() -> Vector3: return organs.call("anus_axis_world")
	var anus_out := func() -> Vector3: return -(organs.call("anus_axis_world") as Vector3)
	var mouth_fn := func() -> Vector3: return _mouth_world(route)
	var mouth_in := func() -> Vector3: return -_mouth_axis_out(route)
	var mouth_out := func() -> Vector3: return _mouth_axis_out(route)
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
	return p if ok else null
