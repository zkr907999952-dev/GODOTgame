extends RefCounted
## 0.4.48 肠段分节框架：把肠道路线（GutRoute）切成一节一节，每节带自己的状态，供后续损伤 / 穿孔 / 内容物 / 压力 / 肠镜等功能读写。
## - 顺序 = 口腔 → 肛管（0.4.56 起前接 口腔 / 咽 / 食管颈胸腹段 / 贲门 / 胃底 / 胃体 / 胃窦 / 幽门）：十二指肠球部 / 降部 / 水平部 / 升部 → 空肠 → 回肠 → 回盲部 → 升结肠 → 横结肠 → 降结肠 → 乙状结肠 → 直肠 → 肛管。
## - 段名 = 解剖学名词 + 数字序号（每个名词内从 1 开始）：十二指肠降部2、空肠7、回肠12、横结肠3 …；route_seg 与 GutRoute 段名一一对应（映射）。
## - 小肠分得密（目标每节约 SMALL_LEN），大肠分得疏（约 COLON_LEN）。
## - 每节属性：hp 生命值 0..100（默认 100）、pressure 压力 0..100（默认 0 = 静息）、ruptured 是否断裂、perforated 是否破损穿孔、
##   content 内容物状态（CONTENT_*）、gas_ml / fluid_ml（毫升，共享容量上限）、peri_speed / peri_amp（蠕动）、extra 预留。
##   读写走 get_value / set_value / set_hp 等，修改会 revision += 1 并发 changed。
## 真实步进（扩散 / 超限掉血 / 关口）见 gut_physics.gd；本类只管数据与查询。
class_name GutSegments

signal changed(id: int)

const SMALL_LEN := 0.035          # 小肠每节目标长度（m，静止弧长）
const COLON_LEN := 0.075          # 大肠每节目标长度（m）
const ESOPHAGUS_LEN := 0.045      # 口腔 / 咽 / 食管每节目标长度（m）
const STOMACH_LEN := 0.030        # 胃每节目标长度（m）
const KIND_LABEL := {"esophagus": "食管", "stomach": "胃", "small_intestine": "小肠", "colon": "大肠"}
const SEG_LEN := {"esophagus": ESOPHAGUS_LEN, "stomach": STOMACH_LEN, "small_intestine": SMALL_LEN, "colon": COLON_LEN}
const HP_MAX := 100.0
const CONTENT_EMPTY := "empty"    # 空
const CONTENT_CHYME := "chyme"    # 食糜
const CONTENT_FLUID := "fluid"    # 液体
const CONTENT_GAS := "gas"        # 气体
const CONTENT_STOOL := "stool"    # 粪便
const CONTENT_BLOOD := "blood"    # 血
const CONTENTS := [CONTENT_EMPTY, CONTENT_CHYME, CONTENT_FLUID, CONTENT_GAS, CONTENT_STOOL, CONTENT_BLOOD]
const CONTENT_LABEL := {"empty": "空", "chyme": "食糜", "fluid": "液体", "gas": "气体", "stool": "粪便", "blood": "血液"}
## 路线段名 → 肠段名词（与 GutRoute.SEG_LABEL 一致；肛管 / 回盲部各 1 节起）
const FIELDS := ["hp", "pressure", "ruptured", "perforated", "content", "gas_ml", "fluid_ml", "peri_speed", "peri_amp", "extra"]

## 生命值颜色：100 绿 → 66 黄 → 33 橙 → 0 红（参考常见游戏血条 / 热力图配色）
const HP_STOPS := [
	[0.0, Color(0.86, 0.14, 0.14)],
	[33.0, Color(0.97, 0.52, 0.12)],
	[66.0, Color(0.96, 0.85, 0.18)],
	[100.0, Color(0.20, 0.78, 0.30)],
]

var segs: Array = []              # Array[Dictionary]，下标 = id（按小肠入口 → 肛管的顺序）
var revision: int = 0
var _by_name: Dictionary = {}
var _route_seg_ids: Dictionary = {}   # route_seg -> Array[int]
var ok := false


static func hp_color(hp: float) -> Color:
	hp = clampf(hp, 0.0, HP_MAX)
	for i in range(1, HP_STOPS.size()):
		var a: Array = HP_STOPS[i - 1]
		var b: Array = HP_STOPS[i]
		if hp <= float(b[0]):
			var t := (hp - float(a[0])) / maxf(float(b[0]) - float(a[0]), 1e-6)
			return (a[1] as Color).lerp(b[1] as Color, t)
	return (HP_STOPS[HP_STOPS.size() - 1] as Array)[1]


## 从路线建段。route 是 GutRoute 实例（已 load_data）。
func build(route) -> bool:
	segs.clear()
	_by_name.clear()
	_route_seg_ids.clear()
	ok = false
	if route == null or not bool(route.ok):
		return false
	var order: Array = route.segment_names()
	var label: Dictionary = route.SEG_LABEL
	var n: int = route.node_count()
	# 每个路线段的 [首节点, 末节点]
	var first := {}
	var last := {}
	for i in n:
		var sg: String = route.SEG[i]
		if not first.has(sg):
			first[sg] = i
		last[sg] = i
	var name_count: Dictionary = {}
	for sg2 in order:
		var i0: int = first[sg2]
		var i1: int = last[sg2]
		var s0: float = route.S[i0]
		var s1: float = route.S[i1]
		var kind: String = route.K[i0]
		var target := float(SEG_LEN.get(kind, COLON_LEN))
		var cnt := maxi(1, int(round((s1 - s0) / target)))
		var base_name := str(label.get(sg2, sg2))
		for k in cnt:
			var a0 := s0 + (s1 - s0) * float(k) / float(cnt)
			var a1 := s0 + (s1 - s0) * float(k + 1) / float(cnt)
			var idx: int = int(name_count.get(base_name, 0)) + 1
			name_count[base_name] = idx
			var rec := {
				"id": segs.size(), "name": "%s%d" % [base_name, idx], "kind": kind, "route_seg": sg2, "index": idx,
				"group": "duodenum" if str(sg2).begins_with("duodenum") else kind,
				"s0": a0, "s1": a1,
				"along0": _along_at(route, a0), "along1": _along_at(route, a1),
				"hp": HP_MAX, "pressure": 0.0, "ruptured": false, "perforated": false, "content": CONTENT_EMPTY,
				"gas_ml": 0.0, "fluid_ml": 0.0, "peri_speed": 1.0, "peri_amp": 1.0, "extra": {},
			}
			_by_name[rec["name"]] = segs.size()
			if not _route_seg_ids.has(sg2):
				_route_seg_ids[sg2] = []
			(_route_seg_ids[sg2] as Array).append(segs.size())
			segs.append(rec)
	ok = not segs.is_empty()
	revision += 1
	return ok


static func _along_at(route, s: float) -> float:
	var sm: Dictionary = route.sample(s, false)
	return float(sm.get("along", 0.0)) if not sm.is_empty() else 0.0


func count(kind: String = "") -> int:
	if kind == "":
		return segs.size()
	var c := 0
	for r in segs:
		if r["kind"] == kind:
			c += 1
	return c


## 矩阵分组：esophagus（口腔、咽、食管）/ stomach（贲门 → 幽门）/ duodenum（十二指肠）/ small_intestine（空肠、回肠、回盲部）/ colon（大肠）
func count_group(group: String) -> int:
	var c := 0
	for r in segs:
		if r["group"] == group:
			c += 1
	return c


func ids_group(group: String) -> Array:
	var out: Array = []
	for r in segs:
		if r["group"] == group:
			out.append(int(r["id"]))
	return out


func ids(kind: String = "") -> Array:
	var out: Array = []
	for r in segs:
		if kind == "" or r["kind"] == kind:
			out.append(int(r["id"]))
	return out


func names(kind: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	for r in segs:
		if kind == "" or r["kind"] == kind:
			out.append(str(r["name"]))
	return out


func id_of(seg_name: String) -> int:
	return int(_by_name.get(seg_name, -1))


func ids_of_route_seg(route_seg: String) -> Array:
	return (_route_seg_ids.get(route_seg, []) as Array).duplicate()


func record(id: int) -> Dictionary:
	if id < 0 or id >= segs.size():
		return {}
	return segs[id]


## 按路线静止弧长 s 取肠段 id
func id_at_arc(s: float) -> int:
	if segs.is_empty():
		return -1
	for r in segs:
		if s <= float(r["s1"]) + 1e-6:
			return int(r["id"])
	return segs.size() - 1


## 按肠管（small_intestine / colon）的 along 取肠段 id
func id_at_along(kind: String, along: float) -> int:
	var best := -1
	for r in segs:
		if r["kind"] != kind:
			continue
		best = int(r["id"])
		if along <= float(r["along1"]) + 1e-6:
			return best
	return best


func get_value(id: int, field: String):
	var r := record(id)
	return r.get(field) if not r.is_empty() else null


## 写属性；类型 / 范围会规整。返回是否有效写入。
func set_value(id: int, field: String, value) -> bool:
	if id < 0 or id >= segs.size() or not FIELDS.has(field):
		return false
	var r: Dictionary = segs[id]
	match field:
		"hp":
			value = clampf(float(value), 0.0, HP_MAX)
		"pressure":
			value = clampf(float(value), 0.0, 100.0)
		"gas_ml", "fluid_ml":
			value = maxf(float(value), 0.0)
		"peri_speed", "peri_amp":
			value = clampf(float(value), 0.0, 4.0)
		"ruptured", "perforated":
			value = bool(value)
		"content":
			if not CONTENTS.has(str(value)):
				return false
			value = str(value)
		"extra":
			if not (value is Dictionary):
				return false
	if r[field] == value:
		return true
	r[field] = value
	revision += 1
	changed.emit(id)
	return true


func set_hp(id: int, hp: float) -> bool:
	return set_value(id, "hp", hp)


## 预留扩展字段（任意键值），不影响现有字段
func set_extra(id: int, key: String, value) -> bool:
	if id < 0 or id >= segs.size():
		return false
	(segs[id]["extra"] as Dictionary)[key] = value
	revision += 1
	changed.emit(id)
	return true


func get_extra(id: int, key: String, default = null):
	var r := record(id)
	return (r["extra"] as Dictionary).get(key, default) if not r.is_empty() else default


func reset(id: int = -1) -> void:
	for r in segs:
		if id >= 0 and int(r["id"]) != id:
			continue
		r["hp"] = HP_MAX
		r["pressure"] = 0.0
		r["ruptured"] = false
		r["perforated"] = false
		r["content"] = CONTENT_EMPTY
		r["gas_ml"] = 0.0
		r["fluid_ml"] = 0.0
		r["peri_speed"] = 1.0
		r["peri_amp"] = 1.0
		r["spasm"] = 0.0
		r["shock_boost"] = 0.0
		r["extra"] = {}
	revision += 1
	changed.emit(id)


## 详情文本（HUD 悬停 / 点选）
func describe(id: int) -> String:
	var r := record(id)
	if r.is_empty():
		return ""
	var g := float(r.get("gas_ml", 0.0))
	var f := float(r.get("fluid_ml", 0.0))
	var ex: Dictionary = r.get("extra", {})
	var bl := ""
	if ex.has("balloon_ml"):
		bl = "\n气球：%.0f ml（压力 %d）%s" % [float(ex["balloon_ml"]), int(round(float(ex.get("balloon_p", 0.0)))), "　已堵住" if bool(ex.get("balloon_block", false)) else ""]
	return "%s（%s）\n生命值 %d / 100　压力 %d\n气体 %.0f ml　液体 %.0f ml（共 %.0f）\n断裂：%s　穿孔：%s\n内容物：%s%s" % [
		r["name"], KIND_LABEL.get(r["kind"], "大肠"), int(round(float(r["hp"]))), int(round(float(r["pressure"]))),
		g, f, g + f,
		"是" if r["ruptured"] else "否", "是" if r["perforated"] else "否", CONTENT_LABEL.get(r["content"], r["content"]), bl]


func to_dict() -> Dictionary:
	var out: Array = []
	for r in segs:
		out.append((r as Dictionary).duplicate(true))
	return {"revision": revision, "segments": out}
