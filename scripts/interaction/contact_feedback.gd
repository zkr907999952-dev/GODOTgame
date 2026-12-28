extends RefCounted

var flush: Node
var secondary
var face
var saved := {}
var active := false
var blink_in := 1.8


func _init(actor: Node) -> void:
	var rig = actor.get_organs()
	rig._ensure_flush_node()
	flush = rig._flush_node
	secondary = actor.get_secondary()
	if secondary:
		face = actor.get_loco().face_expression
		saved = {"boost":secondary.breath_boost,"want":secondary.gaze_want,
			"target":secondary.gaze_target,"curve":face._curve if face else 0.0}


func update(contacts: Array, gaze: Vector3, weight: float, pulse := 0., delta := 0., impact := false, exact_gaze := false) -> void:
	var points := PackedVector4Array()
	var forces := PackedVector4Array()
	points.resize(4)
	forces.resize(4)
	var chest := false
	for i in mini(4,contacts.size()):
		var hit: Dictionary = contacts[i]
		var p: Vector3 = hit.p
		var dir: Vector3 = -hit.n
		points[i] = Vector4(p.x,p.y,p.z,hit.radius)
		forces[i] = Vector4(dir.x,dir.y,dir.z,hit.depth*weight)
		chest = chest or hit.region.begins_with("chest") or hit.region.begins_with("nipple")
	flush.queue_contacts(points,forces)
	if secondary:
		blink_in -= delta*(1.+.4*pulse)
		if blink_in<=0.:
			secondary.blink_now()
			blink_in = 3.1
		secondary.set_gaze_target(gaze if exact_gaze else gaze-Vector3.UP*(.025+.075*pulse)*weight)
		secondary.set_breath_boost(maxf(saved.boost,(.16+.48*pulse)*weight))
		if face:
			face.pair_response = (.12+.72*pulse)*weight
			face.set_lip_curve(saved.curve+(-.32 if impact else .21)*face.pair_response)
		if chest and not active and secondary.breasts:
			var f := forces[0]
			secondary.breasts.apply_impulse(Vector3(f.x,f.y,f.z)*.012*weight)
	active = chest


func clear() -> void:
	if is_instance_valid(flush) and is_instance_valid(flush.rig):
		var zeros := PackedVector4Array()
		zeros.resize(4)
		flush.queue_contacts(zeros,zeros)
		flush.flush_contacts()
	if secondary:
		secondary.set_breath_boost(saved.boost)
		secondary.gaze_target = saved.target
		secondary.gaze_want = saved.want
		if face:
			face.pair_response = 0.
			face.set_lip_curve(saved.curve)
