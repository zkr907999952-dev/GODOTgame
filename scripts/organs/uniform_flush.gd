extends Node
## 0.4.35：帧末把 organ_rig 标脏的材质 uniform 统一写一次（最高 process_priority，排在所有 _process 之后、渲染之前）。

var rig: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000000
	set_process(true)


func _process(delta: float) -> void:
	if rig != null and is_instance_valid(rig):
		rig.call("flush_uniforms")
		rig.call("_sync_belly_fx", delta)
