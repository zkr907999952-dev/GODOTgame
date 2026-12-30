extends RefCounted

const Clock = preload("res://scripts/game_clock.gd")

var enabled := true
var distance := 30.0
var night := true
var night_scale := 0.55
var awareness_radius := 3.0
var clock: Clock
var _minimum_dot := cos(deg_to_rad(30.0))
var _ray := PhysicsRayQueryParameters3D.new()
var _excluded := RID()


func configure(active: bool, angle: float, meters: float, shorten: bool, source: Clock,
		minimum_night_scale := 0.55, awareness_meters := 3.0) -> void:
	enabled = active
	_minimum_dot = cos(deg_to_rad(angle * .5))
	distance = meters
	night = shorten
	clock = source
	night_scale = minimum_night_scale
	awareness_radius = awareness_meters


func range_scale() -> float:
	if not clock or not enabled:
		return 1.
	var hour := clock.seconds / 3600.
	var daylight := smoothstep(5., 7., hour) * (1. - smoothstep(18., 20., hour))
	var weather := clock.weather.current
	var haze := 1. - smoothstep(360., 1000., weather.visibility)
	var intensity := clampf(maxf(haze, weather.precipitation), 0., 1.)
	return (lerpf(night_scale, 1., daylight) if night else 1.) - .1 * intensity


func clear_sight(space: PhysicsDirectSpaceState3D, origin: Vector3, target: Vector3, exclude := RID()) -> bool:
	_ray.from = origin
	_ray.to = target
	_ray.collision_mask = 1
	if exclude != _excluded:
		_excluded = exclude
		_ray.exclude = [exclude] if exclude.is_valid() else []
	return space.intersect_ray(_ray).is_empty()


# Forward is a unit vector. Vehicles supply their own collider to exclude.
func can_see(space: PhysicsDirectSpaceState3D, eye: Vector3, forward: Vector3, target: Vector3,
		exclude := RID(), legacy_range := 30.) -> bool:
	var offset := target - eye
	var d2 := offset.length_squared()
	var limit := distance * range_scale() if enabled else legacy_range
	if d2 > limit * limit:
		return false
	if enabled and d2 > awareness_radius * awareness_radius and forward.dot(offset.normalized()) + .000001 < _minimum_dot:
		return false
	return clear_sight(space, eye, target, exclude)
