extends RefCounted
const FleetVisuals := preload("fleet_visuals.gd")

var top_speed: float
var engine_force: float
var grip: float
var brake_force: float
var steer: float
var drive: String
var sag: float
var spring: float
var damper: float
var options: Dictionary


func _init(body: RigidBody3D, rig: FleetVisuals, settings: Dictionary) -> void:
	options = settings
	var profile: Dictionary = rig.entry.physics_profile
	body.mass = profile.mass_kg
	body.gravity_scale = 1.0
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.linear_damp = 0.0
	body.center_of_mass = Vector3(0, minf(0.28, rig.half_track * 0.32), (rig.front_z + rig.rear_z) / 2)
	top_speed = profile.top_speed_kmh / 3.6
	var a: Dictionary = profile.acceleration
	engine_force = body.mass * (a.m_s2 if a.has("m_s2") else a.target_kmh / 3.6 / a.seconds)
	grip = profile.grip
	brake_force = body.mass * profile.braking_m_s2
	steer = deg_to_rad(profile.steer_angle_deg if profile.steer_angle_deg != null else 35.0)
	drive = profile.drive
	# Four equal corner loads. Allow longer travel on wider, longer chassis.
	sag = clampf(0.014 * (rig.rear_z - rig.front_z + 2 * rig.half_track), 0.045, 0.095)
	spring = body.mass * 9.8 / (4 * sag)
	damper = 1.3 * sqrt(spring * body.mass / 4)


func driven(front: bool) -> bool:
	if drive in ["四驱", "后驱/四驱", "电驱", "履带"]:
		return true
	return front == (drive == "前驱")


func longitudinal(speed: float, throttle: float, brake: float, driven_count: int, mass: float, dt: float) -> float:
	if speed * throttle < 0 and absf(speed) > 0.5:
		brake = maxf(brake, absf(throttle))
	if brake > 0.0:
		var force: float = brake_force * options.get("fleet_brake", 1.0) * brake
		return -signf(speed) * minf(force, absf(speed) * mass / dt) / 4
	if absf(throttle) < 0.02:
		return -speed * mass * 0.025
	if driven_count == 0:
		return 0.0
	var limit: float = top_speed * options.get("fleet_speed", 1.0)
	if throttle < 0:
		limit = minf(limit, 8.0)
	var available := maxf(0, limit - signf(throttle) * speed) * mass / dt
	var thrust: float = engine_force * options.get("fleet_accel", 1.0)
	return signf(throttle) * minf(available, absf(throttle) * thrust) / driven_count
