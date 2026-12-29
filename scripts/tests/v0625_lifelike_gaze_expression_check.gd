extends SceneTree

var fails := 0
var core
var player
var companion
const DT := 1./60.


func check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL ",label)
		fails += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	player = main.get_node("Player")
	var host
	for node in main.get_children():
		if node.has_method("begin_interaction"):
			host = node
	core = preload("res://scripts/interaction/pair_interaction_controller.gd").new()
	host.add_child(core)
	core.setup(host)
	host.pair_core = core
	main.spawn_clone()
	companion = main._clones_root.get_child(0)
	await process_frame
	host.set_companion(companion,true)
	player.first_person = true
	check(core.registry.size()>=7,"registered interactions")
	for id in core.registry:
		for role in (["actor","receiver"] if id=="mutual_caress_1" else ["actor"]):
			companion.global_position = player.global_position+Vector3.RIGHT*.8
			if not core.begin(id,companion,role):
				check(false,id+" begin")
				continue
			core._process(.3)
			for step in 180:
				if core.state==core.State.ACTIVE:
					break
				core._process(DT)
			check(core.state==core.State.ACTIVE,id+" active")
			if core.state==core.State.ACTIVE:
				core.speed = 0.
				core.phase = 0.
				core._process(DT)
				if core.stomp or core.navel:
					impacts(id)
				if id=="mutual_caress_1":
					camera_view(role)
				gaze(id)
			core.abort()
	main.queue_free()
	await process_frame
	print("v0625_lifelike_gaze_expression_check: fails=",fails)
	quit(int(fails>0))


func impacts(id: String) -> void:
	var fb = core.feedback[1]
	for manual in [false,true]:
		core.auto_thrust = not manual
		for cycle in 3:
			core.phase = 0.
			core.control_depth = -1. if manual else 0.
			core._process(.5)
			core._process(DT)
			check(fb.face.pair_wince<.2,id+" recovery")
			core.phase = .55
			core.control_depth = 1. if manual else 0.
			core._process(DT)
			var label := "%s manual=%s hit %d" % [id,manual,cycle+1]
			check(fb.face.pair_wince>.8 and fb.face.pair_gasp>.8 and fb.secondary.blink_t==0.,label)
			fb.face.update(DT)
			check(fb.face._weights.get("eyeSquint",0.)>.1,label+" squint")
			core._process(.5)
			core._process(DT)
			check(fb.face.pair_wince<.2,label+" held")
			if manual and id=="pair_finger_navel":
				core._process(2.5)
				check(fb.face.pair_wince>.8,label+" delayed puncture")
				core._process(.5)
				core._process(DT)
				check(fb.face.pair_wince<.2,label+" sustained puncture")


func camera_view(role: String) -> void:
	# Let the 0.4 s view transition settle before measuring first person.
	for frame in 30:
		core._process(DT)
	for t in [0.,.25,.5,.75]:
		core.phase = t
		core._process(DT)
		var cam: Camera3D = player._camera
		var gap := INF
		for actor in core.actors:
			# The eye is inside the hidden viewer head/neck by design (v0628).
			var volumes: Array = player._pair_capsules(actor.get_skeleton())
			for v in volumes.slice(2 if actor==player else 0):
				gap = minf(gap,cam.global_position.distance_to(Geometry3D.get_closest_point_to_segment(cam.global_position,v[0],v[1]))-v[2])
		var other = core.surfaces[core.actors.find(companion)]
		var face: Vector3 = other.coarse("C_Head_a",Vector3(0,.045,.056))
		var hand: Vector3 = other.coarse("L_Hand_a",Vector3.ZERO)
		var pitch: float = absf(cam.global_rotation.x)
		check(cam.is_position_in_frustum(other.coarse("C_Spine_d",Vector3.ZERO)),role+" chest")
		check(gap>.065 and is_equal_approx(cam.near,.02),role+" clearance")
		# At the real eye anchor the face-to-hand angle exceeds the vertical
		# field of view. Check the bisector and both directions of manual look.
		var upper := (face-cam.global_position).normalized()
		var lower := (hand-cam.global_position).normalized()
		var error := rad_to_deg((-cam.global_basis.z).angle_to(upper+lower))
		check(pitch<.75 and error<3.,role+" framing")
		var visible := [false,false]
		for dy in [-80.,160.,-80.]:
			player._pair_look(Vector2(0,dy),.005)
			visible[0] = visible[0] or cam.is_position_in_frustum(face)
			visible[1] = visible[1] or cam.is_position_in_frustum(hand)
		print("METRIC ",role," gap=",gap," bisector_deg=",error," visible=",visible)
		check(visible[0] and visible[1],role+" manual framing")


func gaze(id: String) -> void:
	var i: int = core.actors.find(companion)
	var fb = core.feedback[i]
	var d = fb.director
	var sec = fb.secondary
	var eye: Vector3 = core.surfaces[i].coarse("C_Head_a",Vector3(0,.045,.056))
	var other: Vector3 = core.surfaces[1-i].coarse("C_Head_a",Vector3(0,.045,.056))
	var belly: Vector3 = core.surfaces[i].snapshot(["navel"]).navel.p
	if id=="pair_fisting_2":
		var partner_eye: Vector3 = (core.surfaces[1-i].coarse("L_Eye",Vector3.ZERO)+core.surfaces[1-i].coarse("R_Eye",Vector3.ZERO))*.5
		check(sec.gaze_target.distance_to(partner_eye)<.002,"fist 2 starts on partner")
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.global_position = other
	cam.look_at(eye)
	# Let the last cycle's reflex and any prior eye contact clear.
	d.advance(1.1,belly,eye,other,null)
	d.advance(DT,belly,eye,other,null)
	var previous: float = sec.gaze_head_pitch
	for frame in 160:
		d.advance(DT,belly,eye,other,cam)
		fb.update([],1.,0.,DT,id!="mutual_caress_1")
		sec._update_gaze(DT)
		check(absf(sec.gaze_head_pitch-previous)<.06,id+" head step")
		previous = sec.gaze_head_pitch
		if frame==8:
			check(not d.mutual,id+" latency")
		if frame==28:
			check(d.mutual and sec.gaze_target==other and fb.face.pair_gasp>.1,id+" mutual")
	check(d.avert>0. and not d.mutual,id+" aversion")
	for frame in 50:
		d.advance(DT,belly,eye,other,cam)
	check(d.mutual,id+" resume")
	core.notify_stimulus(companion,belly,1.,"impact")
	var before := Vector2(sec.gaze_head_pitch,sec.gaze_head_yaw)
	for frame in 20:
		d.advance(DT,other,eye,other,cam)
		fb.update([],1.,0.,DT,true)
		sec._update_gaze(DT)
	check(not d.mutual and sec.gaze_target==belly,id+" reflex")
	check(before.distance_to(Vector2(sec.gaze_head_pitch,sec.gaze_head_yaw))>.005,id+" turn")
	cam.free()
