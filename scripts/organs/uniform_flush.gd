extends Node
## 0.4.35：帧末把 organ_rig 标脏的材质 uniform 统一写一次（最高 process_priority，排在所有 _process 之后、渲染之前）。

var rig: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000000
	set_process(true)


func _process(delta: float) -> void:
	if rig != null and is_instance_valid(rig):
		flush_contacts()
		rig.call("flush_uniforms")
		rig.call("_sync_belly_fx", delta)


var centers := PackedVector4Array()
var forces := PackedVector4Array()
var contacts_dirty := false


func queue_contacts(points: PackedVector4Array, directions: PackedVector4Array) -> void:
	centers = points
	forces = directions
	contacts_dirty = true


func flush_contacts() -> void:
	if not contacts_dirty:
		return
	for mat in rig._skin_mats:
		mat.set_shader_parameter("contact_pos_rad", centers)
		mat.set_shader_parameter("contact_dir_strength", forces)
	contacts_dirty = false


func displace_mark(p: Vector3) -> Vector3:
	var offset := Vector3.ZERO
	for i in centers.size():
		var c := centers[i]
		if c.w <= 0:
			break
		var f := forces[i]
		var d := p.distance_to(Vector3(c.x,c.y,c.z))
		offset += Vector3(f.x,f.y,f.z) * f.w * (1.0 - smoothstep(0, c.w, d))
	return p + offset.limit_length(0.008)
