extends RefCounted
## 数据驱动的阴道互动工具表。模式只认 id，具体工具由资源描述。
class_name VaginaToolRegistry

const ToolScript := preload("res://scripts/interact/vagina_tool.gd")

var _items: Array = []
var _by_id := {}


func setup_defaults() -> void:
	_items.clear()
	_by_id.clear()
	register(_make("speculum", "阴道扩张器", false, "speculum_angle"))
	var ball = _make("ball_rod", "长柄金属球", false, "ball_diameter")
	ball.inserter_script = "res://scripts/body/vulva/sphere_inserter.gd"
	ball.controller_script = "res://scripts/interact/ball_rod_tool.gd"
	register(ball)
	# 0.4.46：肛门金属球（直杆沿直肠下段插入肛门，球径滑条共用）
	var anal = _make("anal_ball", "肛门金属球", false, "ball_diameter")
	anal.controller_script = "res://scripts/interact/anal_ball_tool.gd"
	register(anal)
	# 0.4.89（t183u / t184u）：子宫气球（占用原预留位 3）
	var ub = _make("uterus_balloon", "子宫气球", false, "balloon_size")
	ub.controller_script = "res://scripts/interact/uterus_balloon_tool.gd"
	register(ub)


func _make(id: String, title: String, reserved: bool, settings: String):
	var t = ToolScript.new()
	t.id = id
	t.display_name = title
	t.reserved = reserved
	t.settings_kind = settings
	return t


func register(tool) -> void:
	if tool == null or str(tool.id).is_empty():
		return
	if _by_id.has(tool.id):
		for i in _items.size():
			if str(_items[i].id) == str(tool.id):
				_items[i] = tool
				break
	else:
		_items.append(tool)
	_by_id[tool.id] = tool


func all_tools() -> Array:
	return _items.duplicate()


func usable_tools() -> Array:
	var out: Array = []
	for t in _items:
		if t and bool(t.is_usable()):
			out.append(t)
	return out


func get_tool(id: String):
	return _by_id.get(id, null)


func has_tool(id: String) -> bool:
	return _by_id.has(id)
