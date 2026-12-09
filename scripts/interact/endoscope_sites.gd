extends RefCounted
## t117u 内窥镜插入位置表。新位置 = 在 SITES 里加一条 + 在 build_path() 里写它的入口 / 体内节点表。
##  - anus（肛门，已实现）：入口 = OrganRig.anus_world()，轴 = anus_axis_world()，体内 = GutRoute 的大肠节点倒序（肛管 → 直肠 → 乙状 → 降 → 横 → 升 → 盲肠 / 回盲部）。
##  - vagina（阴道，待开发）：入口 = OrganRig.vagina_canal()["opening_world"]，轴 = 通道轴；体内节点需要一条阴道 → 宫颈 → 宫腔的中心线（目前 GutRoute 里没有，要新建）。
##  - mouth（口腔，待开发）：GutRoute 从 0（口腔）开始正序：咽 → 食管 → 胃 → 十二指肠 → 小肠…；入口 = 第一个节点外侧（唇前），轴 = 前两个节点方向。
const EndoscopePathScript := preload("res://scripts/interact/endoscope_path.gd")

const SITES := [
	{"id": "anus", "label": "肛门", "enabled": true},
	{"id": "vagina", "label": "阴道", "enabled": false},
	{"id": "mouth", "label": "口腔", "enabled": false},
]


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


## 建路径；不支持 / 数据缺失返回 null。
static func build_path(id: String, organs: Node):
	if organs == null or not is_enabled(id):
		return null
	var route = organs.call("gut_route") if organs.has_method("gut_route") else null
	if route == null or not bool(route.ok):
		return null
	match id:
		"anus":
			var nodes := PackedInt32Array()
			var K: PackedStringArray = route.K
			for i in range(K.size() - 1, -1, -1):
				if K[i] == "colon":
					nodes.append(i)
			var anus_rest: Vector3 = organs.get("ANUS_REST")
			var p = EndoscopePathScript.new()
			var ok: bool = p.build("anus", organs, route, nodes, anus_rest,
				func() -> Vector3: return organs.call("anus_world"),
				func() -> Vector3: return organs.call("anus_axis_world"))
			return p if ok else null
	return null
