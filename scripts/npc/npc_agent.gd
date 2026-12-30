extends CharacterBody3D

const Graph = preload("res://scripts/npc/sidewalk_graph.gd")
enum State { IDLE, PICK_GOAL, WALK, WAIT, AVOID, RECOVER, FOLLOW, FLEE, INTERACT }

# Each row is a complete outfit (top, bottom, accent). Keep indices stable.
const PALETTES := [
	[Color("#e7eef4"), Color("#283c55"), Color("#b84c48")],
	[Color("#97ae92"), Color("#e8dcc1"), Color("#76513c")],
	[Color("#bc6950"), Color("#433943"), Color("#f2c678")],
	[Color("#c4b3d7"), Color("#4d506c"), Color("#f4ecdf")],
	[Color("#34777b"), Color("#273941"), Color("#e8a55e")],
	[Color("#efd1c8"), Color("#79545f"), Color("#faf3eb")],
]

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
	palette_id = rng.randi_range(0, PALETTES.size() - 1)
	outfit_colors = PALETTES[palette_id]
	var shade := rng.randf()
	skin_tone = clampf(shade * shade, 0.0, 1.0)


func activate(graph: Graph, rng: RandomNumberGenerator, pos: Vector3, node: int,
		gender: String, kind: String, tint: Material, persistent: bool) -> void:
	_graph = graph
	_rng = rng
	sex = gender
	category = kind
	manual = persistent
	sample_appearance(rng)
	$Body.material_override = tint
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


func set_active(enabled: bool) -> void:
	visible = enabled
	collision_layer = 2 if enabled else 0
	collision_mask = 3 if enabled else 0


# Integrate every physics frame. The spawner schedules steering separately.
func move_tick(delta: float) -> void:
	_elapsed += delta
	velocity.x = _direction.x * _speed
	velocity.z = _direction.z * _speed
	velocity.y = -0.5 if is_on_floor() else velocity.y - 12.0*delta
	move_and_slide()


func think() -> void:
	var dt := _elapsed
	_elapsed = 0.0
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
	return floor_hit.is_empty() or floor_hit.normal.y < .8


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
