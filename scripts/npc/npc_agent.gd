extends CharacterBody3D

const Graph = preload("res://scripts/npc/sidewalk_graph.gd")
enum State { IDLE, PICK_GOAL, WALK, WAIT, AVOID, RECOVER, FOLLOW, FLEE, INTERACT }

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
var factory: Factory
var character: Node3D
var player: AnimationPlayer

signal animation_tick(delta: float)

enum LOD { NEAR, MID, FAR, STATIC }
const LABEL_FADE_START := 7.0
const LABEL_FADE_END := 10.0
const LIMITS := [25.0, 55.0, 80.0]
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
var state := State.IDLE
var _graph: Graph
var _rng: RandomNumberGenerator
var _route: Array[int] = []
var _last := -1
var _previous := -1
var _speed := 1.3
var _direction := Vector3.ZERO
var _timer := 0.0
var _best := INF
var _stuck := 0.0
var _elapsed := 0.0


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
	if not appearance.is_empty():
		_apply_appearance(appearance)
		$Body.material_override = Palettes.outfit_material(palette_id)
		$Head.material_override = Palettes.skin_material(appearance.skin_id)
	_build_model()
	reset_lod()
	rotation = Vector3.ZERO
	$Label.text = ("M " if sex == "male" else "F ") + category
	global_position = pos
	velocity = Vector3.ZERO
	_direction = Vector3.ZERO
	_speed = rng.randf_range(1.2, 1.5)
	_last = -1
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
	var mixer := AnimationPlayer.new()
	mixer.name = "Locomotion"
	mixer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	mixer.add_animation_library("", LOCO)
	if tier == LOD.NEAR:
		mixer.add_animation_library("life", LIFE)
	model.add_child(mixer)


func set_active(enabled: bool) -> void:
	visible = enabled
	collision_layer = 2 if enabled else 0
	collision_mask = 3 if enabled else 0


func reset_lod() -> void:
	_elapsed = 0.0
	_animation_elapsed = 0.0
	_clip = "idle"
	_phase = 0.0
	_rate = 1.0
	_switch(LOD.NEAR)


func update_label(distance_squared: float) -> void:
	var label := $Label as Label3D
	var in_range := distance_squared < LABEL_FADE_END * LABEL_FADE_END
	if not in_range and not label.visible:
		return
	var alpha := 1.0 - smoothstep(LABEL_FADE_START, LABEL_FADE_END, sqrt(distance_squared))
	if not is_equal_approx(label.modulate.a, alpha):
		label.modulate.a = alpha
	if not is_equal_approx(label.outline_modulate.a, alpha):
		label.outline_modulate.a = alpha
	if label.visible != in_range:
		label.visible = in_range


func update_lod(distance_squared: float) -> bool:
	var target: int = lod
	while target < LOD.STATIC and distance_squared > LIMITS[target] * LIMITS[target]:
		target += 1
	while target > LOD.NEAR and distance_squared < pow(LIMITS[target-1] - 1.0, 2):
		target -= 1
	if target == lod:
		return false
	_switch(target as LOD)
	return true


func _switch(target: LOD) -> void:
	if target != LOD.NEAR and not activity.is_empty():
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
	return _elapsed + 0.000001 >= 1.0 / LOD_HZ[lod]


func advance_animation(delta: float) -> void:
	_animation_elapsed += delta
	if _animation_elapsed + 0.000001 < 1.0 / LOD_HZ[lod]:
		return
	var elapsed := _animation_elapsed
	_animation_elapsed = 0.0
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
			if $Label.visible:
				var sk := character.get_node("Skeleton3D") as Skeleton3D
				$Label.position.y = sk.get_bone_global_pose(sk.find_bone("head")).origin.y + character.position.y + .5
		animation_tick.emit(elapsed)
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	var moving := speed > 0.01 and state in [State.WALK, State.AVOID, State.FLEE, State.FOLLOW]
	var clip := ("run" if speed > 2.5 else "walk") if moving else "idle"
	_rate = speed / clips[clip].speed_mps if moving else 1.0
	if clip != _clip:
		_phase = 0.0
		_clip = clip
	if player:
		if player.current_animation != clip:
			player.play(clip)
		player.speed_scale = _rate
		player.advance(elapsed)
		_phase = player.current_animation_position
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
	_elapsed += delta
	if swimmer:
		_swim(delta)
		return
	velocity.x = _direction.x * _speed
	velocity.z = _direction.z * _speed
	velocity.y = -0.5 if is_on_floor() else velocity.y - 12.0*delta
	move_and_slide()


func think() -> void:
	var dt := _elapsed
	_elapsed = 0.0
	if not activity.is_empty():
		_remaining -= dt
		if _remaining <= 0:
			_next_activity()
		return
	_timer -= dt
	match state:
		State.IDLE, State.WAIT:
			if _timer <= 0:
				state = State.PICK_GOAL
		State.PICK_GOAL:
			if _route.is_empty():
				var goal := _graph.random_destination(_last, _previous, _rng)
				_route = _graph.path(_last, goal)
			state = State.WALK if not _route.is_empty() else State.RECOVER
		State.WALK, State.AVOID:
			_steer(dt)
		State.RECOVER:
			var nearest := _graph.nearest_node(global_position)
			if nearest >= 0:
				_previous = _route[0] if not _route.is_empty() else -1
				_last = nearest
				_route.clear()
				_best = INF
				_stuck = 0
				state = State.PICK_GOAL


func _blocked(direction: Vector3) -> bool:
	var origin := global_position + Vector3.UP * .8
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * 1.15, 3, [get_rid()])
	var space := get_world_3d().direct_space_state
	var ahead := origin + direction * .65
	if _graph.is_forbidden(ahead) or not space.intersect_ray(ray).is_empty():
		return true
	# Don't sidestep off a quay or follow an edge across a gap in collision.
	var floor_ray := PhysicsRayQueryParameters3D.create(ahead, ahead + Vector3.DOWN * 1.25, 1)
	var floor_hit := space.intersect_ray(floor_ray)
	return floor_hit.is_empty() or floor_hit.normal.y < .8 or too_deep(ocean,floor_hit.position)


func _steer(dt: float) -> void:
	var offset := _graph.positions[_route[0]] - global_position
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
		if lod == LOD.NEAR and _graph.node_kind(_last) == "beach" and _rng.randf() < .38:
			start_rest()
		elif state == State.WAIT and lod == LOD.NEAR and _rng.randf() < .35:
			_begin(STANDING[_rng.randi_range(0,2)],_rng.randf_range(4.,9.))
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


func start_rest() -> bool:
	if lod != LOD.NEAR or swimmer or not activity.is_empty():
		return false
	var zone := _graph.zone_at(global_position)
	if not str(zone.get("id","")).begins_with("beach_") or too_deep(ocean,global_position):
		return false
	_begin("lie_down" if _rng.randf() < .5 else "sit_floor_enter")
	return true


func chat_with(other) -> bool:
	for a in [self,other]:
		if a.lod != LOD.NEAR or not a.activity.is_empty() or a.state not in [State.WAIT,State.IDLE,State.WALK]:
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
	if p.y > water.SEA + 1.5 and not water.city_pools.at(p.x,p.z):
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
		var next := p - global_basis.z * (.85*delta)
		if next.distance_squared_to(_anchor) <= 36 and swim_site(ocean,next):
			p = next
		else:
			_next_activity()
	p.y = ocean.get_water_level_at(p.x,p.z)
	global_position = p
