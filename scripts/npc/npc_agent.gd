extends CharacterBody3D

const Graph = preload("res://scripts/npc/sidewalk_graph.gd")
enum State { IDLE, PICK_GOAL, WALK, WAIT, AVOID, RECOVER, FOLLOW, FLEE, INTERACT, SURRENDER, BUMP, WITHDRAW, DEAD, WATCH, ATTEND }
var home := Vector3.ZERO
var room_return := false
var recruited := false
var pair_active := false
var recruitable := false
var social_speed := 1.5
var capsule: CollisionShape3D:
	get: return $Collision


static func recruit_chance(gender: String, outfit: Dictionary, options: Dictionary) -> float:
	if gender == "male":
		return options.get("npc_recruit_male_chance", .3)
	var parts: Array = outfit.get("parts", [])
	var tags := int(outfit.get("no_underwear", false))
	tags += int("female:CoralTop" in parts or "female:CoralBrief" in parts or "female:Cutout" in parts)
	tags += int("female:Crop" in parts or "female:Flex" in parts or "female:Sprint" in parts)
	tags += int("female:Mini" in parts or "female:TailMini" in parts or "female:Denim" in parts)
	return minf(.9, options.get("npc_recruit_female_chance", .4) + tags * options.get("npc_recruit_reveal_bonus", .15))


const Palettes = preload("res://scripts/npc/npc_palettes.gd")

const Factory = preload("res://scripts/npc/npc_factory.gd")
const LIFE = preload("res://assets/npc/anim/npc_life.res")
const STANDING = ["talk_phone","fold_arms","look"]
var activity := ""
var swimmer := false
var ocean: Node
var _anchor := Vector3.ZERO
var _remaining := 0.0

const LOCO = preload("res://assets/npc/anim/npc_loco.res")
static var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
	"res://assets/npc/anim/npc_loco.json")).clips
static var walk_mps: float = clips.walk.speed_mps
const Batches = preload("res://scripts/npc/npc_batches.gd")
var batches: Batches
var _models := {}
var _batch_key := ""
var _clip := "idle"
var _phase := 0.0
var _rate := 1.0
var _motion_grace := 0.0
var _last_move_speed := 0.0
var factory: Factory
var character: Node3D
var player: AnimationPlayer

signal animation_tick(delta: float)

enum LOD { NEAR, MID, FAR, STATIC }
const LABEL_FADE_START := 7.0
const LABEL_FADE_END := 10.0
const LIMITS := Vector3(40., 75., 110.)
static var names: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/npc_names.json"))
var pedestrian_name := ""
var _name_label: Label3D
const LOD_HZ := [30.0, 15.0, 5.0, 5.0]
static var PALETTES := Palettes.outfits

var appearance: Dictionary = {}
var lod := LOD.NEAR
var _animation_elapsed := 0.0

var palette_id: int
var outfit_colors: Array
var skin_tone: float  # 0 = lightest, 1 = wheat/light tan.
var sex: String
var category: String
var manual: bool
var core_options: Dictionary = {}
var _vehicle_escape := false
var _avoiding_peer := false
var state := State.IDLE
var _graph: Graph
var _rng: RandomNumberGenerator
var _route: Array[int] = []
var _last := -1
var _previous := -1
var _jaywalk := false
var _approach := Vector3.ZERO
var _returning := false
var _speed := 1.3
var _direction := Vector3.ZERO
var _timer := 0.0
var _best := INF
var _stuck := 0.0
var _hop_cooldown := 0.0
const GRAVITY := 12.0
var _elapsed := 0.0
var _reaction_left := 0.
var _escape := Vector3.ZERO
var _checked_distance := 0.
var _hands := 0.
var panic_cooldown := 0.
var _bump_cooldown := 0.


func sample_appearance(rng: RandomNumberGenerator) -> void:
	_apply_appearance(Palettes.sample(rng, ""))


func _apply_appearance(descriptor: Dictionary) -> void:
	palette_id = descriptor.palette_id
	outfit_colors = PALETTES[palette_id].duplicate()
	skin_tone = descriptor.skin_tone


func activate(graph: Graph, rng: RandomNumberGenerator, pos: Vector3, node: int,
		gender: String, kind: String, descriptor: Dictionary, persistent: bool) -> void:
	_reset_life()
	$Label.hide()
	_graph = graph
	_rng = rng
	sex = gender
	category = kind
	manual = persistent
	appearance = descriptor
	recruitable = rng.randf() < recruit_chance(sex, descriptor, core_options)
	officer = police_identity(kind, descriptor)
	on_duty = officer
	if not appearance.is_empty():
		_apply_appearance(appearance)
		$Body.material_override = Palettes.outfit_material(palette_id)
		$Head.material_override = Palettes.skin_material(appearance.skin_id)
	_build_model()
	reset_lod()
	rotation = Vector3.ZERO
	pedestrian_name = names[sex].pick_random()
	_refresh_label_text()
	global_position = pos
	velocity = Vector3.ZERO
	_direction = Vector3.ZERO
	_speed = rng.randf_range(1.2, 1.5)
	_last = -1
	_approach = pos
	_returning = false
	_jaywalk = false
	_previous = -1
	_route.assign([node])
	_elapsed = 0.0
	_stuck = 0.0
	_best = INF
	state = State.IDLE
	_timer = rng.randf_range(.1, .8)
	set_active(true)


func _clear_model() -> void:
	_leave_batch()
	player = null
	character = null
	for model in _models.values():
		model.free()
	_models.clear()
	$Body.show()
	$Head.show()


func _build_model() -> void:
	_clear_model()
	if appearance.is_empty():
		return
	if not factory:
		factory = Factory.new()
	character = factory.build_character(appearance)
	if not character:
		return
	$Body.hide()
	$Head.hide()
	_attach(character, LOD.NEAR)


func _attach(model: Node3D, tier: LOD) -> void:
	_models[tier] = model
	# Steering faces -Z, the kit faces +Z.
	model.rotation.y = PI
	add_child(model)
	var sk := model.get_node("Skeleton3D") as Skeleton3D
	# Reconfirm the rig path after entering the tree, including stand-ins.
	for mesh in sk.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin and mesh.get_node_or_null(mesh.skeleton) != sk:
			mesh.skeleton = mesh.get_path_to(sk)
	var mixer := AnimationPlayer.new()
	mixer.name = "Locomotion"
	mixer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	mixer.add_animation_library("", LOCO)
	if tier == LOD.NEAR:
		mixer.add_animation_library("life", LIFE)
	model.add_child(mixer)


func set_active(enabled: bool) -> void:
	visible = enabled
	if enabled and not is_in_group("pedestrian_targets"):
		add_to_group("pedestrian_targets")
	elif not enabled and is_in_group("pedestrian_targets"):
		remove_from_group("pedestrian_targets")
	if not enabled:
		cancel_undress()
		ragdoll.freeze()
	enabled = enabled and not is_dead()
	collision_layer = 2 if enabled else 0
	collision_mask = 3 if enabled else 0


func reset_lod() -> void:
	_elapsed = 0.0
	_animation_elapsed = 0.0
	_clip = "idle"
	_phase = 0.0
	_rate = 1.0
	_motion_grace = 0.0
	_last_move_speed = 0.0
	_switch(LOD.NEAR)


func _refresh_label_text() -> void:
	$Label.text = (("M " if sex == "male" else "F ") + category) if core_options.get("npc_show_model_name", false) else pedestrian_name


func update_label(distance_squared: float) -> void:
	if not _name_label:
		_name_label = $Label
	var label := _name_label
	var end: float = core_options.get("npc_label_distance", LABEL_FADE_END)
	var in_range: bool = core_options.get("npc_labels", true) and distance_squared < end * end
	if not in_range and not label.visible:
		return
	var alpha := 1.0 - smoothstep(end * LABEL_FADE_START / LABEL_FADE_END, end, sqrt(distance_squared))
	if not is_equal_approx(label.modulate.a, alpha):
		label.modulate.a = alpha
	if not is_equal_approx(label.outline_modulate.a, alpha):
		label.outline_modulate.a = alpha
	if label.visible != in_range:
		label.visible = in_range


static func lod_limits(options: Dictionary) -> Vector3:
	if not options.get("npc_lod_extended", true):
		return Vector3(25., 55., 80.)
	var near_range: float = options.get("npc_lod_near", LIMITS.x)
	var mid_range := maxf(near_range + 1., options.get("npc_lod_mid", LIMITS.y))
	return Vector3(near_range, mid_range, maxf(mid_range + 1., options.get("npc_lod_far", LIMITS.z)))


func update_lod(distance_squared: float) -> bool:
	if recovery != Recovery.NONE or dodge_left > 0.:
		return false
	if recruited or appearance.get("custom", false) or undressing():
		distance_squared = 0.
	var limits := lod_limits(core_options)
	var target: int = lod
	while target < LOD.STATIC and distance_squared > limits[target] * limits[target]:
		target += 1
	while target > LOD.NEAR and distance_squared < pow(limits[target-1] - 1.0, 2):
		target -= 1
	# A standing MultiMesh cannot represent a fallen pose.
	if is_dead():
		target = mini(target,LOD.FAR)
	if target == lod:
		return false
	if is_dead() and character:
		ragdoll.freeze()
		var old := character.get_node("Skeleton3D") as Skeleton3D
		_switch(target as LOD)
		var sk := character.get_node("Skeleton3D") as Skeleton3D
		for i in old.get_bone_count():
			var idx := sk.find_bone(old.get_bone_name(i))
			if idx >= 0:
				sk.set_bone_pose(idx,old.get_bone_pose(i))
		_fade_meshes.clear()
	else:
		_switch(target as LOD)
	return true


func _switch(target: LOD) -> void:
	if target != LOD.NEAR:
		holster()
		_hands = 0.
		if not activity.is_empty():
			_finish_activity()
	_leave_batch()
	if character:
		character.hide()
	character = null
	player = null
	lod = target
	if _models.is_empty():
		return
	if target == LOD.STATIC:
		if _update_batch():
			return
		lod = LOD.FAR
	if not _models.has(lod):
		var suffix := "_mid" if lod == LOD.MID else "_far"
		var model := factory.build_standin(sex + "_" + category + suffix, appearance)
		if model:
			_attach(model, lod)
	character = _models.get(lod, _models[LOD.NEAR])
	character.show()
	player = character.get_node("Locomotion")
	player.speed_scale = _rate
	player.play(_clip)
	player.seek(_phase, true)
	_flush_animation_pose()


func _flush_animation_pose() -> void:
	# Inherit the root interpolation so rendering and attachments share a transform.
	if core_options.get("npc_skin_pose_sync", true):
		(character.get_node("Skeleton3D") as Skeleton3D).force_update_all_bone_transforms()


func _leave_batch() -> void:
	if not _batch_key.is_empty():
		batches.leave(self, _batch_key)
		_batch_key = ""


func _update_batch() -> bool:
	if not batches:
		return false
	var pose := "walk" if _clip != "idle" else ("idle" if palette_id % 2 else "contrapposto")
	var key := sex + "_" + category + "_" + pose
	if key == _batch_key:
		batches.move(self, key)
		return true
	if not batches.join(self, key):
		return false
	_leave_batch()
	_batch_key = key
	return true


func think_due() -> bool:
	return not pair_active and _elapsed + 0.000001 >= 1.0 / LOD_HZ[lod]


func advance_animation(delta: float) -> void:
	if pair_active or is_dead() or recovery != Recovery.NONE:
		return
	if dodge_left > 0. and player:
		if player.current_animation != "life/hit_knockback":
			player.play("life/hit_knockback")
		player.seek(.46 - dodge_left, true)
		_flush_animation_pose()
		return
	if undressing():
		_undress_tick(delta)
		return
	var explicit_phase: bool = core_options.get("npc_walk_phase_sync", true)
	var speed := Vector2(velocity.x, velocity.z).length()
	var can_move := state in [State.WALK, State.AVOID, State.FLEE, State.WATCH, State.FOLLOW, State.BUMP, State.WITHDRAW]
	var running := _running_away()
	var moving := can_move and speed > 0.01
	if running:
		speed = float(core_options.get("npc_flee_speed", 3.2))
		moving = true
	# Track the stop timer at physics cadence, even when pose updates are throttled.
	if moving and activity.is_empty():
		_last_move_speed = speed
		_motion_grace = float(core_options.get("npc_walk_stop_grace", .2))
	elif not can_move or not activity.is_empty():
		_motion_grace = 0.0
	else:
		_motion_grace = maxf(0.0, _motion_grace - delta)
		if explicit_phase and _motion_grace > 0.0:
			speed = _last_move_speed
			moving = true
	_animation_elapsed += delta
	if not recruited and _animation_elapsed + 0.000001 < 1.0 / LOD_HZ[lod]:
		return
	var elapsed := _animation_elapsed
	_animation_elapsed = 0.0
	if not drawn and _injured_animation(elapsed):
		_flush_animation_pose()
		animation_tick.emit(elapsed)
		return
	if lod == LOD.NEAR and not activity.is_empty():
		var action := "life/" + activity
		if player:
			if player.current_animation != action:
				player.play(action)
			player.speed_scale = 1.
			var anim := LIFE.get_animation(activity)
			_phase += elapsed
			if anim.loop_mode == Animation.LOOP_LINEAR:
				_phase = fposmod(_phase, anim.length)
			player.seek(minf(_phase,anim.length),true)
			_flush_animation_pose()
			if $Label.visible:
				var sk := character.get_node("Skeleton3D") as Skeleton3D
				$Label.position.y = sk.get_bone_global_pose(sk.find_bone("head")).origin.y + character.position.y + .5
		animation_tick.emit(elapsed)
		return
	var clip := ("run" if running or speed > 2.5 else "walk") if moving else "idle"
	_rate = speed / clips[clip].speed_mps if moving else 1.0
	if clip != _clip:
		_phase = 0.0
		_clip = clip
	if player:
		if player.current_animation != clip or not player.is_playing():
			player.play(clip)
		if explicit_phase:
			player.speed_scale = 1.0
			_phase = fposmod(_phase + elapsed * _rate, LOCO.get_animation(clip).length)
			player.seek(_phase, true)
		else:
			player.speed_scale = _rate
			player.advance(elapsed)
			_phase = player.current_animation_position
		if drawn:
			_pose_pistol(elapsed)
		if lod == LOD.NEAR and (state == State.SURRENDER or _hands > 0.):
			_hands = move_toward(_hands, 1. if state == State.SURRENDER else 0., elapsed * 3.)
			if _hands > 0.:
				_raise_hands(character.get_node("Skeleton3D"))
		_flush_animation_pose()
	elif not _batch_key.is_empty():
		_phase = fposmod(_phase + elapsed * _rate, LOCO.get_animation(clip).length)
		_update_batch()
	animation_tick.emit(elapsed)


func deactivate() -> void:
	_reset_life()
	$Label.hide()
	_clear_model()
	set_active(false)
	appearance = {}
	palette_id = -1
	outfit_colors = []
	skin_tone = 0.0
	pedestrian_name = ""
	sex = ""
	category = ""
	manual = false
	_graph = null
	_rng = null
	_route.clear()
	velocity = Vector3.ZERO
	_direction = Vector3.ZERO
	state = State.IDLE
	reset_lod()
	$Body.material_override = null
	$Head.material_override = null
	$Label.text = ""


# Integrate every physics frame. The spawner schedules steering separately.
func move_tick(delta: float) -> void:
	if pair_active or is_dead():
		return
	for i in range(_punch_ages.size() - 1, -1, -1):
		_punch_ages[i] += delta
		if _punch_ages[i] > float(core_options.get("npc_punch_combo_window", 4.)) + .00001:
			_punch_ages.remove_at(i)
	vehicle_cooldown = maxf(0., vehicle_cooldown - delta)
	_dodge_cooldown = maxf(0., _dodge_cooldown - delta)
	if recovery != Recovery.NONE:
		_recover_vehicle(delta)
		return
	dodge_left = maxf(0., dodge_left - delta)
	if on_duty and state == State.FLEE and dodge_left <= 0. and not retreat():
		end_reaction()
	if hit_left > 0.:
		hit_left = maxf(0.,hit_left-delta)
	elif _fall_left > 0.:
		_fall_left = maxf(0.,_fall_left-delta)
	if not injury.is_empty() and state not in [State.FLEE,State.SURRENDER] and injury != "crawl":
		hp = minf(100.,hp+delta*4.)
		leg_damage = maxf(0.,leg_damage-delta*4.)
		if hp >= 100.:
			injury = ""
	_elapsed += delta
	panic_cooldown = maxf(0., panic_cooldown - delta)
	_bump_cooldown = maxf(0., _bump_cooldown - delta)
	if swimmer:
		_swim(delta)
		return
	var speed := social_speed if state in [State.WATCH, State.FOLLOW] else _speed
	if state == State.FLEE:
		speed = core_options.get("npc_flee_speed", 3.2)
		if not core_options.get("npc_flee_run_anim", true):
			speed = lerpf(_speed, speed, clampf(_reaction_left / 1.4, 0., 1.))
	if not injury.is_empty():
		speed = minf(speed, {"crawl":.42,"foot":.85,"leg":1.15,"body":1.35,"neck":1.2}.get(injury,2.2))
		if hit_left > 0. or _fall_left > 0.:
			speed = 0.
	if not _knockback.is_zero_approx():
		velocity = _knockback + Vector3.DOWN * .5
		move_and_slide()
		_knockback = _knockback.move_toward(Vector3.ZERO, 18. * delta)
		return
	if dodge_left > 0.:
		speed = 6.
	if state in [State.FLEE, State.BUMP, State.WITHDRAW] and not _direction.is_zero_approx():
		# Never outrun the last floor probe, even when the AI budget is exhausted.
		_checked_distance -= speed * delta
		if _checked_distance < 0. or (not room_return and _graph.is_forbidden(global_position + _direction * speed * delta)):
			_direction = Vector3.ZERO
	# Think is budgeted, so an avoidance step can outlive the curb probe.
	if state in [State.WALK, State.AVOID, State.WATCH] and obeys_crossings() and not _route.is_empty():
		if not _within_path(global_position + _direction * speed * delta):
			_direction = Vector3.ZERO
			_timer = 0.
	velocity.x = _direction.x * speed
	velocity.z = _direction.z * speed
	velocity.y = -0.5 if is_on_floor() else velocity.y - GRAVITY * delta
	_hop_cooldown = maxf(0., _hop_cooldown - delta)
	# Use the previous slide contacts. Unobstructed pedestrians need no extra queries.
	if is_on_floor() and is_on_wall() and _hop_cooldown <= 0. and speed > 0. \
			and _direction.dot(get_wall_normal()) < -.5 and core_options.get("npc_step_up", true) \
			and dodge_left <= 0. and injury != "crawl" and activity.is_empty():
		_try_hop()
	move_and_slide()


func _try_hop() -> void:
	_hop_cooldown = .35
	var limit := float(core_options.get("npc_step_height", .30))
	# Probe just beyond the 32 cm capsule rim, even for narrow curbs.
	var normal := get_wall_normal().slide(Vector3.UP).normalized()
	var probe := global_position - normal * .35
	var ray := PhysicsRayQueryParameters3D.create(probe + Vector3.UP * (limit + .01), probe, 1)
	var top := get_world_3d().direct_space_state.intersect_ray(ray)
	if top.is_empty() or not top.collider is StaticBody3D or top.normal.y < .8:
		return
	var rise: float = top.position.y - global_position.y
	if rise < .01 or rise > limit or _blocked(_direction):
		return
	var lift := Vector3.UP * (rise + .08)
	if test_move(global_transform, lift) or test_move(global_transform.translated(lift), _direction * .45):
		return
	velocity.y = sqrt(2. * GRAVITY * (rise + .05))


func social_move(next: State, goal: Vector3, center: Vector3, stop: float) -> void:
	if obeys_crossings() and crossing_edge().x >= 0:
		return # Finish the crossing before stopping to watch.
	if state != next:
		_interrupt()
		state = next
	if not activity.is_empty():
		return
	var offset := (goal - global_position).slide(Vector3.UP)
	_direction = Vector3.ZERO
	if offset.length() > stop and not (next == State.WATCH and obeys_crossings() and _route.is_empty()):
		var forward := offset.normalized()
		for angle in [0., .85, -.85]:
			var step := forward.rotated(Vector3.UP, angle)
			if not _blocked(step):
				_direction = step
				break
		social_speed = clampf(offset.length() * 2., 1., 5. if recruited else 1.6)
	var face := center - global_position if _direction.is_zero_approx() else _direction
	if face.length_squared() > .001:
		rotation.y = atan2(-face.x, -face.z)


func think() -> void:
	if drawn:
		_elapsed = 0.
		return
	if is_dead() or recovery != Recovery.NONE or hit_left > 0.:
		return
	var dt := _elapsed
	_elapsed = 0.0
	if swimmer and state == State.FLEE:
		_react(dt)
		return
	if not activity.is_empty():
		if state == State.SURRENDER:
			_reaction_left -= dt
		_remaining -= dt
		if _remaining <= 0:
			_next_activity()
		return
	if state in [State.FLEE, State.SURRENDER, State.BUMP, State.WITHDRAW]:
		_react(dt)
		return
	_timer -= dt
	match state:
		State.IDLE, State.WAIT:
			if _timer <= 0:
				state = State.PICK_GOAL
		State.PICK_GOAL:
			if _route.is_empty():
				# Roll once per trip. A long red light never retries the roll.
				var chance: float = core_options.get("npc_jaywalk_probability", 0.)
				_jaywalk = chance > 0. and _rng.randf() < chance
				var strict := obeys_crossings()
				var goal := _graph.random_destination(_last, _previous, _rng, strict)
				_route = _graph.path(_last, goal, 16, strict)
			state = State.WALK if not _route.is_empty() else State.RECOVER
		State.WALK, State.AVOID:
			_steer(dt)
		State.RECOVER:
			if _timer <= 0.:
				_return_to_walk()


func obeys_crossings() -> bool:
	return core_options.get("npc_obey_crossings", true) and not _jaywalk and not drawn \
		and not recruited and not room_return and state not in [State.FLEE, State.WITHDRAW]


func _return_to_walk() -> void:
	_direction = Vector3.ZERO
	_jaywalk = false
	var nearest := -1
	_approach = global_position
	_returning = false
	if obeys_crossings():
		var walk := _graph.nearest_walk(global_position, 60.)
		if not walk.is_empty():
			nearest = walk.node
			_approach = walk.point
			_returning = true
	else:
		nearest = _graph.nearest_node(global_position, 60.)
	if nearest >= 0:
		_last = -1
		_route.assign([nearest])
		_best = INF
		_stuck = 0.
		state = State.PICK_GOAL
	else:
		state = State.RECOVER
		_timer = 1.


func _within_path(point: Vector3) -> bool:
	var start := _graph.positions[_last] if _last >= 0 else _approach
	var end := _graph.positions[_route[0]]
	var a := Vector2(start.x, start.z)
	var b := Vector2(end.x, end.z)
	var p := Vector2(point.x, point.z)
	var q := Geometry2D.get_closest_point_to_segment(p, a, b) if a != b else a
	if p.distance_squared_to(q) <= .25:
		return true
	# Allow a pedestrian pushed out of the corridor to walk back in.
	return p.distance_squared_to(q) < Vector2(global_position.x, global_position.z).distance_squared_to(q)


func _blocked(direction: Vector3) -> bool:
	var origin := global_position + Vector3.UP * .8
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * 1.15, 3, [get_rid()])
	var space := get_world_3d().direct_space_state
	var ahead := origin + direction * .65
	if state in [State.WALK, State.AVOID, State.WATCH] and obeys_crossings() and not _route.is_empty() and not _within_path(global_position + direction * .35):
		return true
	if (not recruited and not room_return and _graph.is_forbidden(ahead)) or not space.intersect_ray(ray).is_empty():
		return true
	# Don't sidestep off a quay or follow an edge across a gap in collision.
	var floor_ray := PhysicsRayQueryParameters3D.create(ahead, ahead + Vector3.DOWN * 1.25, 1)
	var floor_hit := space.intersect_ray(floor_ray)
	return floor_hit.is_empty() or floor_hit.normal.y < .8 or too_deep(ocean,floor_hit.position)


func crossing_edge() -> Vector2i:
	if _graph and state in [State.WALK, State.AVOID] and not _route.is_empty() and _graph.is_crossing(_last, _route[0]):
		return _graph._edge(_last, _route[0])
	return Vector2i(-1, -1)


func _steer(dt: float) -> void:
	if _last >= 0 and obeys_crossings() and not _graph.walkable_edge(_last, _route[0]):
		_direction = Vector3.ZERO
		_route.clear()
		state = State.RECOVER
		return
	var offset := _graph.positions[_route[0]] - global_position
	# Return to the closest point first rather than cutting across a corner
	# to reach the segment endpoint after fleeing.
	if _returning and obeys_crossings():
		var delta := (_approach - global_position).slide(Vector3.UP)
		if delta.length_squared() >= .16:
			offset = delta
		else:
			_returning = false
	offset.y = 0
	var distance := offset.length()
	if distance < .4:
		_previous = _last
		_last = _route.pop_front()
		_best = INF
		_stuck = 0
		_direction = Vector3.ZERO
		state = State.WAIT if _route.is_empty() else State.WALK
		_timer = _rng.randf_range(.4, 2.4)
		if core_options.get("npc_rest", true) and lod == LOD.NEAR and _graph.node_kind(_last) == "beach" and _rng.randf() < .38:
			start_rest()
		elif core_options.get("npc_idle_actions", true) and injury.is_empty() and state == State.WAIT and lod == LOD.NEAR and _rng.randf() < .35:
			_begin(STANDING[_rng.randi_range(0,2)],_rng.randf_range(4.,9.))
		return
	if obeys_crossings() and _graph.crossing_gate.is_valid() and _graph.is_crossing(_last, _route[0]) \
			and not _graph.crossing_gate.call(self, crossing_edge()):
		_direction = Vector3.ZERO
		_stuck = 0.
		return
	if distance < _best - .12:
		_best = distance
		_stuck = 0
	else:
		_stuck += dt
	if _stuck > 3.0:
		state = State.RECOVER
		_direction = Vector3.ZERO
		return
	if state == State.AVOID and _timer > 0:
		return
	_direction = offset.normalized()
	_avoiding_peer = false
	state = State.WALK
	if _blocked(_direction):
		state = State.AVOID
		_timer = .55
		var side := _direction.cross(Vector3.UP)
		if _blocked(side):
			side = -side
			if _blocked(side):
				side = Vector3.ZERO
		_direction = side
	if not _direction.is_zero_approx():
		rotation.y = atan2(-_direction.x, -_direction.z)


func _reset_life() -> void:
	cancel_undress()
	room_return = false
	recruited = false
	recruitable = false
	holster()
	pistol = null
	officer = false
	on_duty = false
	reinforcement = false
	magazine = MAG_SIZE
	reserve = 60
	reload_left = 0.
	cooldown = 0.
	reset_damage()
	_reaction_left = 0.
	_checked_distance = 0.
	_escape = Vector3.ZERO
	_hands = 0.
	panic_cooldown = 0.
	_bump_cooldown = 0.
	_hop_cooldown = 0.
	$Label.position.y = 2.
	$Collision.position.y = .88
	activity = ""
	_remaining = 0.
	swimmer = false
	ocean = null
	_anchor = Vector3.ZERO


func _begin(action: String, duration := 0.) -> void:
	activity = action
	_remaining = duration if duration > 0 else LIFE.get_animation(action).length
	_direction = Vector3.ZERO
	velocity = Vector3.ZERO
	_phase = 0.
	_rate = 1.


func _finish_activity() -> void:
	$Label.position.y = 2.
	activity = ""
	_clip = "idle"
	_phase = 0.
	_timer = 0.


func apply_core_toggle(key: String) -> void:
	if key in ["npc_obey_crossings", "npc_jaywalk_probability"]:
		_jaywalk = false
	if key == "npc_show_model_name":
		_refresh_label_text()
		return
	if core_options.get(key, true):
		return
	match key:
		"npc_flee", "police_retreat":
			if recovery == Recovery.NONE and state == State.FLEE and not _vehicle_escape and on_duty == (key == "police_retreat"):
				dodge_left = 0.
				end_reaction()
		"npc_surrender":
			if recovery == Recovery.NONE and state in [State.SURRENDER, State.WITHDRAW]:
				end_reaction()
		"npc_peer_avoid":
			if state == State.AVOID and _avoiding_peer:
				_timer = 0.
				_direction = Vector3.ZERO
				state = State.WALK
		"npc_bump":
			if state == State.BUMP:
				end_reaction()
		"npc_chat":
			if activity == "talk":
				_finish_activity()
		"npc_hit_reaction":
			hit_left = 0.
			_injury_phase = 0.
		"npc_injury_foot", "npc_injury_leg", "npc_injury_body", "npc_injury_neck", "npc_injury_crawl":
			if key == "npc_injury_" + injury:
				injury = ""
				_fall_left = 0.
				_injury_phase = 0.
		"npc_vehicle_getup":
			if recovery == Recovery.GETUP:
				recovery = Recovery.DOWN
				_recovery_time = 0.
				var sk := character.get_node("Skeleton3D") as Skeleton3D
				for i in sk.get_bone_count():
					_down_pose.append(sk.get_bone_pose(i))
				player.play("life/lie_idle")
		"npc_rest", "npc_rest_sit", "npc_rest_lie":
			if (key != "npc_rest_lie" and activity in ["sit_floor_enter", "sit_floor_idle"]) or (key != "npc_rest_sit" and activity in ["lie_down", "lie_idle"]):
				_interrupt()
		"npc_idle_actions":
			if activity in STANDING:
				_finish_activity()
		"npc_vehicle_ragdoll", "npc_kick_ragdoll", "npc_punch_ragdoll":
			if key == "npc_punch_ragdoll":
				_punch_ages.clear()
			if recovery == Recovery.SIMULATING and key == "npc_" + _recovery_kind + "_ragdoll":
				_cancel_recovery()
		"npc_death_ragdoll":
			if is_dead() and ragdoll.sim and not _animated_death:
				ragdoll.freeze()
				_seek_death()
				_animated_death = corpse_age < LIFE.get_animation("death").length


func start_rest() -> bool:
	if not core_options.get("npc_rest", true) or not injury.is_empty() or lod != LOD.NEAR or swimmer or not activity.is_empty():
		return false
	var zone := _graph.zone_at(global_position)
	if not str(zone.get("id","")).begins_with("beach_") or too_deep(ocean,global_position):
		return false
	var lie: bool = core_options.get("npc_rest_lie", true)
	var sit: bool = core_options.get("npc_rest_sit", true)
	if not (lie or sit):
		return false
	_begin("lie_down" if lie and (not sit or _rng.randf() < .5) else "sit_floor_enter")
	return true


func chat_with(other) -> bool:
	if not core_options.get("npc_chat", true) or drawn or other.drawn:
		return false
	for a in [self,other]:
		if not a.injury.is_empty() or a.lod != LOD.NEAR or not a.activity.is_empty() or a.state not in [State.WAIT,State.IDLE,State.WALK]:
			return false
	var offset: Vector3 = other.global_position-global_position
	if offset.length() < .95 or offset.length() > 2.6 or absf(offset.y) > .35:
		return false
	rotation.y = atan2(-offset.x,-offset.z)
	other.rotation.y = rotation.y + PI
	var duration := _rng.randf_range(4.,9.)
	_begin("talk",duration)
	other._begin("talk",duration)
	return true


func _next_activity() -> void:
	if state in [State.FLEE, State.SURRENDER] and not swimmer:
		var stood := activity in ["sit_floor_exit", "lie_standup"]
		_finish_activity()
		if stood and state == State.FLEE and lod == LOD.NEAR and not _running_away():
			_begin("scared", .45)
		return
	match activity:
		"sit_floor_enter": _begin("sit_floor_idle",_rng.randf_range(12.,32.))
		"lie_down": _begin("lie_idle",_rng.randf_range(18.,45.))
		"sit_floor_idle": _begin("sit_floor_exit")
		"lie_idle": _begin("lie_standup")
		"swim_idle":
			rotation.y = _rng.randf_range(-PI,PI)
			if global_position.distance_squared_to(_anchor) > 9:
				var back := _anchor-global_position
				rotation.y = atan2(-back.x,-back.z)
			_begin("swim_fwd",_rng.randf_range(2.,5.))
		"swim_fwd": _begin("swim_idle",_rng.randf_range(3.,7.))
		_: _finish_activity()


static func too_deep(water: Node, p: Vector3) -> bool:
	if not is_instance_valid(water):
		return false
	# Avoid wave interpolation for the city above high tide.
	if p.y > water.live_sea_level + 1.5 and not water.city_pools.at(p.x,p.z):
		return false
	if not water.is_in_water_bounds(p.x,p.z):
		return false
	return water.get_water_level_at(p.x,p.z) - p.y > .25


static func swim_site(water: Node, p: Vector3) -> bool:
	if not water.is_in_water_bounds(p.x,p.z) or water.city_pools.at(p.x,p.z):
		return false
	var depth: float = water.get_water_level_at(p.x,p.z)-water.get_seabed_height_at(p.x,p.z)
	return depth >= 1.65 and depth <= 5.5


func start_swimming(water: Node) -> void:
	ocean = water
	swimmer = true
	$Collision.position.y = -.55
	_anchor = global_position
	_begin("swim_idle",_rng.randf_range(2.,6.))
	_swim(0.)


func _swim(delta: float) -> void:
	if not is_instance_valid(ocean):
		return
	var p := global_position
	if activity == "swim_fwd":
		var next := p - global_basis.z * ((1.55 if state == State.FLEE else .85)*delta)
		if next.distance_squared_to(_anchor) <= 36 and not _graph.is_forbidden(next) and swim_site(ocean,next):
			p = next
		elif state == State.FLEE:
			rotation.y += _rng.randf_range(1.6, 2.7)
		else:
			_next_activity()
	p.y = ocean.get_water_level_at(p.x,p.z)
	global_position = p


func _interrupt() -> void:
	_direction = Vector3.ZERO
	velocity = Vector3.ZERO
	_checked_distance = 0.
	_timer = 0.
	if activity in ["sit_floor_exit", "lie_standup"]:
		return
	if activity.begins_with("sit_"):
		_begin("sit_floor_exit")
	elif activity.begins_with("lie_"):
		_begin("lie_standup")
	else:
		_finish_activity()


func _running_away() -> bool:
	return state == State.FLEE and not swimmer and injury.is_empty() and core_options.get("npc_flee_run_anim", true)


func flee(origin: Vector3, seen := false) -> void:
	if on_duty and not retreat():
		return
	if (not on_duty and not core_options.get("npc_flee", true)) or is_dead() or state == State.FLEE:
		return
	_interrupt()
	state = State.FLEE
	_vehicle_escape = false
	_reaction_left = _rng.randf_range(4., 6.)
	var away := global_position - origin
	away.y = 0.
	if away.is_zero_approx():
		away = Vector3.FORWARD.rotated(Vector3.UP, _rng.randf_range(-PI, PI))
	_escape = away.normalized().rotated(Vector3.UP, deg_to_rad(_rng.randf_range(-70., 70.)))
	if swimmer:
		rotation.y = atan2(-_escape.x, -_escape.z)
		_begin("swim_fwd", _reaction_left)
	elif _running_away() and activity.is_empty():
		_elapsed = 1. / LOD_HZ[lod]
		_animation_elapsed = _elapsed
	elif lod == LOD.NEAR and activity.is_empty():
		_begin("scared", .35 if seen else .55)


func surrender(origin: Vector3) -> void:
	if recruited or on_duty or not core_options.get("npc_surrender", true):
		return
	if is_dead() or swimmer or lod != LOD.NEAR or state == State.FLEE:
		return
	if state != State.SURRENDER:
		_interrupt()
		state = State.SURRENDER
	_reaction_left = core_options.get("npc_surrender_time", 3.)
	_escape = (global_position - origin).slide(Vector3.UP).normalized()
	rotation.y = atan2(_escape.x, _escape.z)


func bump(origin: Vector3) -> void:
	if drawn or not core_options.get("npc_bump", true):
		return
	if swimmer or lod != LOD.NEAR or _bump_cooldown > 0. or not activity.is_empty():
		return
	if state not in [State.WALK, State.AVOID, State.IDLE, State.WAIT, State.PICK_GOAL, State.ATTEND, State.WATCH]:
		return
	_interrupt()
	state = State.BUMP
	_bump_cooldown = 2.
	_reaction_left = .75
	_escape = (global_position - origin).slide(Vector3.UP).normalized()
	rotation.y = atan2(_escape.x, _escape.z)


func end_reaction() -> void:
	var return_to_graph := state in [State.FLEE, State.WITHDRAW, State.WATCH, State.FOLLOW, State.ATTEND]
	if state == State.FLEE:
		panic_cooldown = 8.
	if not activity.is_empty():
		_finish_activity()
	_direction = Vector3.ZERO
	_best = INF
	_stuck = 0.
	state = State.PICK_GOAL
	_vehicle_escape = false
	if swimmer:
		state = State.IDLE
		_begin("swim_idle", 3.)
		return
	# Walk back to an actual node before asking for the next graph path.
	if return_to_graph or _route.is_empty():
		_return_to_walk()


func _react(dt: float) -> void:
	if state == State.SURRENDER and undressing():
		return
	_reaction_left -= dt
	if _reaction_left <= 0.:
		if state == State.SURRENDER:
			state = State.WITHDRAW
			_reaction_left = 1.2
			return
		end_reaction()
		return
	if swimmer or state == State.SURRENDER:
		return
	if state == State.BUMP:
		if _reaction_left <= .38 and _checked_distance == 0. and not _blocked(_escape):
			_direction = _escape
			_checked_distance = .55
		return
	_timer -= dt
	if _timer > 0. or (_checked_distance > .16 and not _direction.is_zero_approx()):
		return
	_direction = Vector3.ZERO
	if dodge_left > 0.:
		if not _blocked(_escape):
			_direction = _escape
			_checked_distance = .63
		else:
			dodge_left = 0.
		return
	var turn := PI / 3. if _rng.randf() < .5 else -PI / 3.
	for step in [0, 1, -1, 2, -2, 3]:
		var candidate := _escape.rotated(Vector3.UP, turn * step)
		if not _blocked(candidate):
			_escape = candidate
			_direction = candidate
			_checked_distance = .63
			rotation.y = atan2(-candidate.x, -candidate.z)
			return
	# A fully enclosed pedestrian should not retry all six rays every think.
	_timer = .25


func avoid_peer(offset: Vector3) -> void:
	if not core_options.get("npc_peer_avoid", true):
		return
	if state != State.WALK or not activity.is_empty() or _direction.dot(offset) <= 0.:
		return
	var side := _direction.cross(Vector3.UP)
	if side.dot(offset) > .1:
		side = -side
	if not _blocked(side):
		_direction = side
		state = State.AVOID
		_avoiding_peer = true
		_timer = .35


# Align each segment in skeleton space after the manual animation evaluation.
# Use the animated child offset so both mirrored MPFB arms use the same math.
func _raise_hands(sk: Skeleton3D) -> void:
	for suffix in ["_l", "_r"]:
		var upper := sk.find_bone("upperarm" + suffix)
		var lower := sk.find_bone("lowerarm" + suffix)
		var hand := sk.find_bone("hand" + suffix)
		var finger := sk.find_bone("index_01" + suffix)
		var side := signf(sk.get_bone_global_pose(upper).origin.x)
		_align(sk, upper, lower, Vector3(side, .22, .15))
		_align(sk, lower, hand, Vector3(-side * .14, 1., .18))
		_align(sk, hand, finger, Vector3(side * .1, 1., 0.))


func _align(sk: Skeleton3D, bone: int, child: int, target: Vector3) -> void:
	var pose := sk.get_bone_global_pose(bone)
	var axis := sk.get_bone_global_pose(child).origin - pose.origin
	var local := pose.basis.inverse()
	var turn := Quaternion((local * axis).normalized(), (local * target).normalized())
	sk.set_bone_pose_rotation(bone, sk.get_bone_pose_rotation(bone) * Quaternion.IDENTITY.slerp(turn, _hands))


const Damage = preload("res://scripts/npc/npc_damage.gd")
const CORPSE_SECONDS := 20.
const CRAWL_DAMAGE := 42.
enum Recovery { NONE, SIMULATING, DOWN, GETUP }
const DOWN_SECONDS := .32
var recovery := Recovery.NONE
var _recovery_time := 0.
var _recovery_kind := ""
var _punch_ages: Array[float] = []
var _down_pose: Array[Transform3D] = []
var vehicle_cooldown := 0.
var dodge_left := 0.
var _dodge_cooldown := 0.
var _knockback := Vector3.ZERO


static func vehicle_damage(speed: float) -> float:
	return 0. if speed < 2. else minf(120., (speed - 1.) * (5. + .2 * speed))


func can_dodge() -> bool:
	return recovery == Recovery.NONE and _dodge_cooldown <= 0. and hit_left <= 0. and injury != "crawl" and activity.is_empty()


func dodge_vehicle(side: Vector3) -> void:
	if _blocked(side):
		return
	holster()
	_interrupt()
	state = State.FLEE
	_vehicle_escape = true
	_reaction_left = 5.
	_escape = side
	_direction = side
	_checked_distance = .63
	rotation.y = atan2(-side.x, -side.z)
	dodge_left = .46
	_dodge_cooldown = 2.


func vehicle_hit(v: Vector3, damage_scale := 1.0, attacker: Node = null) -> void:
	if not damage_enabled or is_dead() or vehicle_cooldown > 0. or recovery != Recovery.NONE:
		return
	var speed := (v - velocity).slide(Vector3.UP).length()
	var amount := vehicle_damage(speed) * damage_scale
	if amount <= 0.:
		return
	vehicle_cooldown = 1.25
	var impulse := v.normalized() * clampf(speed * 2.5, 6., 40.)
	apply_damage(amount, {"kind":"vehicle", "attacker":attacker, "dir":v, "impulse":impulse})
	if is_dead():
		return
	if core_options.get("npc_injury_crawl", true) and (hp <= 35. or leg_damage >= CRAWL_DAMAGE):
		injury = "crawl"
	if not core_options.get("npc_vehicle_ragdoll", true) or lod != LOD.NEAR or not character:
		_knockback = impulse.slide(Vector3.UP) * .18
		return
	_start_recovery(impulse, "vehicle")


func _start_recovery(impulse: Vector3, kind: String) -> void:
	cancel_undress()
	_punch_ages.clear()
	_recovery_kind = kind
	hit_left = 0.
	_fall_left = 0.
	_elapsed = 0.
	recovery = Recovery.SIMULATING
	_recovery_time = 0.
	ragdoll.start(character.get_node("Skeleton3D"), impulse, global_position + Vector3.UP)


# Recover where the pelvis landed if the capsule can follow safely. Keep the
# frozen bones in world space while moving the character origin underneath.
func _follow_pelvis(sk: Skeleton3D) -> void:
	var idx := sk.find_bone("pelvis")
	var pose := sk.get_bone_global_pose(idx)
	var target := sk.to_global(pose.origin)
	var travel := (target - global_position).slide(Vector3.UP)
	if travel.length_squared() < .01 or _blocked(travel.normalized()):
		return
	var dest := global_position + travel
	if _graph.is_forbidden(dest):
		return
	var ray := PhysicsRayQueryParameters3D.create(dest + Vector3.UP * .5, dest + Vector3.DOWN * .5, 1)
	if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		return
	move_and_collide(travel)
	pose.origin = sk.to_local(target)
	sk.set_bone_global_pose(idx, pose)


func _recover_vehicle(delta: float) -> void:
	_recovery_time += delta
	var sk := character.get_node("Skeleton3D") as Skeleton3D
	if recovery == Recovery.SIMULATING:
		# The shared cap may have already frozen this skeleton.
		if ragdoll.sim and _recovery_time < 3.:
			var pelvis := ragdoll.sim.get_child(0) as PhysicalBone3D
			if _recovery_time < .65 or pelvis.linear_velocity.length_squared() > .16:
				return
		ragdoll.freeze()
		_follow_pelvis(sk)
		for i in sk.get_bone_count():
			_down_pose.append(sk.get_bone_pose(i))
		recovery = Recovery.DOWN
		_recovery_time = 0.
		player.play("life/lie_idle")
	if recovery == Recovery.DOWN:
		player.seek(0., true)
		var weight := minf(1., _recovery_time / float(core_options.get("npc_vehicle_down_time", DOWN_SECONDS)))
		for i in _down_pose.size():
			sk.set_bone_pose(i, _down_pose[i].interpolate_with(sk.get_bone_pose(i), weight))
		_flush_animation_pose()
		if weight < 1.:
			return
		if injury != "crawl" and not core_options.get("npc_vehicle_getup", true):
			return
		_down_pose.clear()
		_recovery_time = 0.
		if injury == "crawl":
			recovery = Recovery.NONE
			return
		recovery = Recovery.GETUP
		player.play("life/getup")
	var duration := LIFE.get_animation("getup").length
	player.seek(minf(_recovery_time, duration - .001), true)
	_flush_animation_pose()
	if _recovery_time >= duration:
		recovery = Recovery.NONE


var ragdoll := Damage.new()
var damage_enabled := true
var hp := 100.
var injury := ""
var leg_damage := 0.
var wound_bone := ""
var wound_local := Vector3.ZERO
var reaction := ""
var hit_left := 0.
var corpse_age := 0.
var _animated_death := false
var _fall_left := 0.
var _injury_phase := 0.
var _fade_meshes: Array[Node] = []

func _exit_tree() -> void:
	ragdoll.freeze()

func is_dead() -> bool:
	return hp <= 0.

func _cancel_recovery() -> void:
	ragdoll.freeze()
	recovery = Recovery.NONE
	_recovery_time = 0.
	_down_pose.clear()
	dodge_left = 0.
	_knockback = Vector3.ZERO


func reset_damage() -> void:
	_punch_ages.clear()
	_recovery_kind = ""
	_cancel_recovery()
	vehicle_cooldown = 0.
	_dodge_cooldown = 0.
	hp = 100.
	injury = ""
	leg_damage = 0.
	wound_bone = ""
	wound_local = Vector3.ZERO
	reaction = ""
	hit_left = 0.
	corpse_age = 0.
	_animated_death = false
	_fall_left = 0.
	_injury_phase = 0.
	_fade_meshes.clear()
	$Body.transparency = 0.
	$Head.transparency = 0.

func pedestrian_trace(a: Vector3, b: Vector3, padding := 0., poses := {}) -> Dictionary:
	if not character or is_dead():
		return {}
	if not poses.has(self):
		poses[self] = Damage.sample_pose(character.get_node("Skeleton3D"))
	return Damage.trace(poses[self],a,b,padding)

func _bullet_impulse(info: Dictionary) -> Vector3:
	if not core_options.get("npc_bullet_push", true):
		return Vector3.ZERO
	var dir: Vector3 = info.get("dir", Vector3.FORWARD)
	var par: Dictionary = info.get("par", {})
	# Preserve the old 7 N·s kick for a standard pistol round.
	var impulse: Vector3 = info.get("impulse", dir.normalized() * 7. * float(par.get("impulse", .4)) / .4)
	return impulse * float(core_options.get("npc_bullet_force", 1.))

func push_corpse(bone: PhysicalBone3D, info: Dictionary) -> void:
	_push_bone(bone, _bullet_impulse(info))


func _push_bone(bone: PhysicalBone3D, impulse: Vector3) -> void:
	if not ragdoll.sim or not is_instance_valid(bone) or bone.get_parent() != ragdoll.sim:
		return
	if not impulse.is_zero_approx():
		bone.apply_central_impulse(impulse)

# Simulated bones can travel well beyond the standing agent capsule.
func melee_push(a: Vector3, b: Vector3, radius: float, direction: Vector3, kick: bool) -> bool:
	if not ragdoll.sim or not core_options.get("npc_melee_push", true):
		return false
	var closest: PhysicalBone3D
	var best := INF
	for bone: PhysicalBone3D in ragdoll.sim.get_children():
		var shape := bone.get_child(0) as CollisionShape3D
		var capsule := shape.shape as CapsuleShape3D
		var center := shape.global_position
		var axis := shape.global_basis.y * (capsule.height * .5 - capsule.radius)
		var points := Geometry3D.get_closest_points_between_segments(a, b, center - axis, center + axis)
		var distance := points[0].distance_squared_to(points[1])
		if distance < best and distance <= (radius + capsule.radius) ** 2:
			closest = bone
			best = distance
	if not closest:
		return false
	var force: float = core_options.get("npc_kick_push", 1.2) if kick else core_options.get("npc_punch_push", .6)
	_push_bone(closest, direction.normalized() * 7. * force)
	return true


func _melee_recovery(kind: String, origin: Vector3, dir: Vector3) -> void:
	if swimmer or lod != LOD.NEAR or not character or not core_options.get("npc_" + kind + "_ragdoll", true):
		return
	if kind == "punch":
		_punch_ages.append(0.)
		if _punch_ages.size() < int(core_options.get("npc_punch_ragdoll_count", 3)):
			return
	if core_options.get("npc_injury_crawl", true) and (hp <= 35. or leg_damage >= CRAWL_DAMAGE):
		injury = "crawl"
	var away := (global_position - origin).slide(Vector3.UP).normalized()
	if away.is_zero_approx():
		away = dir.normalized()
	var strength := 12. * float(core_options.get("npc_kick_impulse", 1.)) if kind == "kick" else 7.
	_start_recovery((away + Vector3.UP * .25).normalized() * strength, kind)


func apply_damage(amount: float, info: Dictionary) -> void:
	if not damage_enabled or is_dead() or amount <= 0.:
		return
	cancel_undress()
	var kind: String = info.get("kind","gun")
	if kind in ["kick", "punch"] and recovery == Recovery.SIMULATING:
		return
	_cancel_recovery()
	var part: String = info.get("part", info.get("zone","body"))
	var impact: Vector3 = info.get("entry",global_position + Vector3.UP)
	var dir: Vector3 = info.get("dir",Vector3.FORWARD)
	if part == "head" and kind == "gun":
		amount = hp
	elif part == "neck":
		amount *= 2.
	hp = maxf(0., hp - amount)
	holster()
	if info.get("attacker") != null:
		assault.emit(self, info.attacker)
	_hands = 0.
	_finish_activity()
	_direction = Vector3.ZERO
	velocity = Vector3.ZERO
	if is_dead():
		state = State.DEAD
		recruited = false
		swimmer = false
		$Label.hide()
		collision_layer = 0
		collision_mask = 0
		if lod == LOD.STATIC:
			_switch(LOD.FAR)
		if character:
			if lod == LOD.NEAR and core_options.get("npc_death_ragdoll", true):
				var impulse: Vector3 = _bullet_impulse(info) if kind == "gun" else info.get("impulse", dir.normalized()*7.)
				var bone: String = info.get("bone", "") if kind == "gun" else ""
				ragdoll.start(character.get_node("Skeleton3D"), impulse, impact, true, bone)
			else:
				_animated_death = true
				_seek_death()
		return
	if part in ["foot","leg"]:
		leg_damage += amount
	if injury != "crawl":
		var crawl: bool = core_options.get("npc_injury_crawl", true) and leg_damage >= CRAWL_DAMAGE
		injury = "crawl" if crawl else (part if core_options.get("npc_injury_" + part, true) else "")
		if injury == "crawl":
			_fall_left = .65
		wound_bone = info.get("bone","spine_03")
		if character:
			var sk := character.get_node("Skeleton3D") as Skeleton3D
			var idx := sk.find_bone(wound_bone)
			if idx >= 0:
				wound_local = sk.get_bone_global_pose(idx).affine_inverse() * sk.to_local(impact)
	state = State.IDLE
	flee(info.get("origin",global_position-dir))
	if not swimmer:
		_finish_activity()
	reaction = {"gun":"hit_chest","punch":"hit_head","kick":"hit_knockback"}.get(kind,"hit_chest")
	hit_left = (.55 if kind == "kick" else .34) if core_options.get("npc_hit_reaction", true) else 0.
	_injury_phase = 0.
	if kind in ["kick", "punch"]:
		_melee_recovery(kind, info.get("origin", global_position - dir), dir)

func _seek_death() -> void:
	if not player.has_animation_library("life"):
		player.add_animation_library("life", LIFE)
	if player.current_animation != "life/death":
		player.play("life/death")
	player.seek(minf(corpse_age,LIFE.get_animation("death").length),true)
	_flush_animation_pose()

func corpse_tick(delta: float) -> bool:
	corpse_age += delta
	# Let nearby bones sleep until hit. LOD, eviction and pooling still freeze them.
	if _animated_death:
		_animation_elapsed += delta
		if _animation_elapsed >= 1. / LOD_HZ[lod]:
			_animation_elapsed = 0.
			_seek_death()
			_animated_death = corpse_age < LIFE.get_animation("death").length
	if corpse_age >= CORPSE_SECONDS - 2.:
		if _fade_meshes.is_empty():
			_fade_meshes = find_children("*","MeshInstance3D",true,false)
		for mesh in _fade_meshes:
			if is_instance_valid(mesh):
				mesh.transparency = clampf((corpse_age - CORPSE_SECONDS + 2.)*.5,0.,1.)
	return corpse_age >= CORPSE_SECONDS

func _injured_animation(dt: float) -> bool:
	if not player or (injury.is_empty() and hit_left <= 0.) or swimmer or lod != LOD.NEAR:
		return false
	if _fall_left > 0. and hit_left <= 0.:
		if player.current_animation != "life/getup":
			player.play("life/getup")
		player.seek((LIFE.get_animation("getup").length - .001) * _fall_left / .65,true)
		return true
	var clip: String = reaction if hit_left > 0. else {
		"body":"hurt_walk","neck":"hurt_walk","leg":"limp_walk","foot":"walk","crawl":"crawl"
	}.get(injury,"")
	if clip.is_empty():
		return false
	var key := "walk" if clip == "walk" else "life/" + clip
	if player.current_animation != key:
		player.play(key)
		_injury_phase = 0.
	var length := player.get_animation(key).length
	if hit_left > 0.:
		_injury_phase = minf(length,_injury_phase + dt)
	elif not _direction.is_zero_approx():
		_injury_phase = fposmod(_injury_phase + dt * (.64 if injury == "foot" else 1.),length)
	player.seek(_injury_phase,true)
	var sk := character.get_node("Skeleton3D") as Skeleton3D
	if hit_left > 0.:
		var spine := sk.find_bone("spine_03")
		sk.set_bone_pose_rotation(spine,sk.get_bone_pose_rotation(spine)*Quaternion(Vector3.RIGHT,.14*sin(hit_left*34.)))
	elif injury == "foot":
		var side := wound_bone.right(2)
		# Hold the trailing knee nearly straight and point the toe down.
		for bone in ["thigh","calf","foot"]:
			var idx := sk.find_bone(bone+side)
			if idx >= 0:
				var rest := sk.get_bone_rest(idx).basis.get_rotation_quaternion()
				var angle := .48 if bone == "foot" else -.22 if bone == "thigh" else .04
				sk.set_bone_pose_rotation(idx,rest * Quaternion(Vector3.RIGHT,angle))
	elif injury in ["body","neck"] and sk.find_bone(wound_bone) >= 0:
		var target := sk.get_bone_global_pose(sk.find_bone(wound_bone)) * wound_local
		var side := "_r" if target.x > 0 else "_l"
		var upper := sk.find_bone("upperarm"+side)
		var elbow := sk.find_bone("lowerarm"+side)
		var hand := sk.find_bone("hand"+side)
		var shoulder := sk.get_bone_global_pose(upper).origin
		var mid := sk.get_bone_global_pose(elbow).origin
		var u := shoulder.distance_to(mid)
		var v := mid.distance_to(sk.get_bone_global_pose(hand).origin)
		var axis := shoulder.direction_to(target)
		var reach := clampf(shoulder.distance_to(target),.01,u+v)
		var along := (u*u-v*v+reach*reach)/(2.*reach)
		var pole := Vector3(signf(shoulder.x),-1.,.6).slide(axis).normalized()
		_hands = 1.
		_align(sk,upper,elbow,axis*along + pole*sqrt(maxf(0.,u*u-along*along)))
		_align(sk,elbow,hand,target-sk.get_bone_global_pose(elbow).origin)
		_hands = 0.
	return true


signal assault(victim: Node3D, attacker: Node)
const MAG_SIZE := 15
var officer := false
var on_duty := false
var reinforcement := false
var magazine := MAG_SIZE
var reserve := 60
var reload_left := 0.
var cooldown := 0.
var burst := 0
var drawn := false
var pistol: Node3D
var draw_time := 0.
var recoil := 0.
var aim_pitch := 0.


static func police_identity(kind: String, descriptor: Dictionary) -> bool:
	return kind == "police" or descriptor.get("category") == "police" or descriptor.get("preset") in [
		"female:police_f", "female:police_f2", "male:Police"]


func retreat() -> bool:
	return core_options.get("police_retreat", true) and (hp <= 30. or magazine + reserve <= 0)


func holster() -> void:
	drawn = false
	burst = 0
	draw_time = 0.
	aim_pitch = 0.
	recoil = 0.
	if is_instance_valid(pistol):
		pistol.hide()


func draw_pistol() -> void:
	if drawn:
		return
	_interrupt()
	_finish_activity()
	state = State.IDLE
	drawn = true
	if character:
		if not pistol:
			var sk := character.get_node("Skeleton3D") as Skeleton3D
			var grip := BoneAttachment3D.new()
			grip.name = "PistolGrip"
			sk.add_child(grip)
			grip.bone_name = "hand_r"
			pistol = load("res://assets/weapons/pistol/pistol.scn").instantiate()
			grip.add_child(pistol)
		pistol.show()
		_pose_pistol(0.)


# MPFB faces +Z. Drive the hand and the M1911's +X barrel in skeleton space.
func _pose_pistol(dt: float) -> void:
	var sk := character.get_node("Skeleton3D") as Skeleton3D
	draw_time += dt
	recoil = move_toward(recoil, 0., dt * 1.4)
	var pitch := aim_pitch + recoil - .95 * (1. - smoothstep(0., .45, draw_time))
	if reload_left > 0.:
		pitch -= .8 * sin(reload_left * PI * .5)
	var aim := Basis(Vector3.RIGHT, -pitch)
	_hands = 1.
	_align(sk, sk.find_bone("upperarm_r"), sk.find_bone("lowerarm_r"), aim * Vector3(.12,-.25,1.))
	_align(sk, sk.find_bone("lowerarm_r"), sk.find_bone("hand_r"), aim * Vector3(.16,.28,1.))
	_align(sk, sk.find_bone("hand_r"), sk.find_bone("index_01_r"), aim.z)
	_align(sk, sk.find_bone("upperarm_l"), sk.find_bone("lowerarm_l"), aim * Vector3(-.3,-.42,1.))
	_align(sk, sk.find_bone("lowerarm_l"), sk.find_bone("hand_l"), aim * Vector3(-.7,.35,1.))
	_hands = 0.
	var hand := sk.get_bone_global_pose(sk.find_bone("hand_r"))
	pistol.transform = Transform3D(hand.basis.inverse() * aim * Basis(Vector3.UP, -PI*.5),
		hand.basis.inverse() * aim * Vector3(0.,-.06,.07))


const ClothingDrop = preload("res://scripts/npc/npc_clothing_drop.gd")
var _removing: Array[String] = []
var _piece_time := 0.
var _forced := false


func edit_outfit(id: String, wear: bool) -> bool:
	if not character or is_dead() or recovery != Recovery.NONE or lod != LOD.NEAR:
		return false
	var next := factory.catalog.edited(appearance, id, wear, core_options.get("npc_accessory_limit", 16))
	if next.is_empty():
		return false
	var model := factory._assemble(next, next.preset, next.parts)
	if not model:
		return false
	if not wear and factory.catalog.parts[id].slot in factory.catalog.GARMENTS:
		ClothingDrop.new().place(self, character.get_node("Skeleton3D"), id, core_options)
	# Retain the live rig, pose, animation clock and any non-clothing attachments.
	var rig := character.get_node("Skeleton3D")
	for child in rig.get_children():
		if child.has_meta("part"):
			child.free()
	for child in model.get_node("Skeleton3D").get_children():
		if child.has_meta("part"):
			child.reparent(rig, false)
	character.position.y = model.position.y
	model.free()
	appearance = next
	return true


func color_item(id: String, color: Variant) -> void:
	if not character or is_dead() or recovery != Recovery.NONE or id not in appearance.parts or factory.catalog.parts[id].slot in ["body", "genitals"]:
		return
	var colors: Dictionary = appearance.get("colors", {}).duplicate()
	if color == null:
		colors.erase(id)
	else:
		colors[id] = color
	appearance = appearance.duplicate()
	appearance.colors = colors
	appearance.custom = true
	for mesh in character.get_node("Skeleton3D").get_children():
		if mesh.get_meta("part", "") == id:
			for i in mesh.mesh.get_surface_count():
				mesh.set_surface_override_material(i, null)
			factory._tint(mesh, factory.catalog.parts[id], appearance, false)


func undressing() -> bool:
	return not _removing.is_empty()


func cancel_undress() -> void:
	_removing.clear()
	_piece_time = 0.
	_forced = false


func start_undress(single: bool) -> void:
	if undressing() or not character or is_dead() or recovery != Recovery.NONE:
		return
	if single:
		if recruited or state != State.SURRENDER or not core_options.get("npc_force_undress", true):
			return
	elif not recruited or not core_options.get("npc_undress", true):
		return
	for slot in factory.catalog.GARMENTS:
		for id in appearance.parts:
			if factory.catalog.parts[id].slot == slot:
				_removing.append(id)
				break
		if single and undressing():
			break
	if undressing():
		_forced = single
		_interrupt()
		update_lod(0.)


func _undress_tick(delta: float) -> void:
	if (_forced and (state != State.SURRENDER or not core_options.get("npc_force_undress", true))) or (
			not _forced and (not recruited or not core_options.get("npc_undress", true))):
		cancel_undress()
		return
	var id := _removing[0]
	_piece_time += delta
	var progress := minf(1., _piece_time / float(core_options.get("npc_undress_step_time", 1.2)))
	if player.current_animation != "idle":
		player.play("idle")
	player.speed_scale = 1.
	player.advance(delta)
	_hands = 0.
	if core_options.get("npc_undress_anim", true):
		var high: bool = factory.catalog.parts[id].slot in ["top", "outerwear", "full_body", "insert"]
		_reach_clothing(character.get_node("Skeleton3D"), high, progress)
	_flush_animation_pose()
	if progress >= .99999:
		_removing.pop_front()
		_piece_time = 0.
		if not edit_outfit(id, false):
			cancel_undress()
		if state == State.SURRENDER:
			_reaction_left = maxf(_reaction_left, 1.)


func _reach_clothing(sk: Skeleton3D, high: bool, t: float) -> void:
	_hands = smoothstep(0., .36, t) * (1. - smoothstep(.78, 1., t))
	var pull := smoothstep(.38, .8, t)
	for suffix in ["_l", "_r"]:
		var upper := sk.find_bone("upperarm" + suffix)
		var lower := sk.find_bone("lowerarm" + suffix)
		var hand := sk.find_bone("hand" + suffix)
		var side := signf(sk.get_bone_global_pose(upper).origin.x)
		_align(sk, upper, lower, Vector3(side * .17, -1., .35 if high else .12))
		var reach := Vector3(side * (-.68 + pull * .8), .35 + pull, .55)
		if not high:
			reach = Vector3(-side * .2, -.6 - pull, .42)
		_align(sk, lower, hand, reach)
	_hands = 0.
