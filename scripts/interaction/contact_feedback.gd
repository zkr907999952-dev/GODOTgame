extends RefCounted

var flush: Node
var secondary
var face
var saved := {}
var active := false
var director := preload("pair_gaze_director.gd").new()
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


func stimulate(pos: Vector3, intensity: float, kind: String) -> void:
	director.stimulate(pos,intensity,kind)
	if secondary and intensity>=.6:
		secondary.blink_now()
		blink_in = 1.55


func update(contacts: Array, weight: float, pulse: float, delta: float, tense: bool) -> void:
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
		blink_in -= delta*(1.+.4*pulse+.8*director.attention)
		if blink_in<=0.:
			secondary.blink_now()
			blink_in = 3.1
		secondary.pair_tracking = not director.authored_flexion
		secondary.set_gaze_target(director.target)
		var hit := director.shock*weight
		var contact := director.attention*weight
		secondary.pair_breath_target = clampf((.16+.48*pulse)*weight+.52*hit+.18*contact,saved.boost,1.)
		if face:
			face.pair_response = (.12+.52*pulse)*weight+.28*contact+.3*hit
			face.pair_wince = (.32 if director.gentle else 1.)*hit+(.14*contact if tense else 0.)
			face.pair_gasp = hit+.24*contact
			face.set_lip_curve(saved.curve+(-.32 if tense else .21)*face.pair_response)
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
		secondary.pair_breath_target = -1.
		secondary.set_breath_boost(saved.boost)
		secondary.pair_tracking = false
		secondary.pair_spine_weight = 0.
		# A subsequent grip must not inherit the previous pair's torso lean.
		secondary.clear_gaze()
		secondary.gaze_target = saved.target
		secondary.gaze_want = saved.want
		if face:
			face.pair_response = 0.
			face.pair_wince = 0.
			face.pair_gasp = 0.
			face.set_lip_curve(saved.curve)
