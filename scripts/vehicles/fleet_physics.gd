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
var mode := ""
var bicycle := false
var supports := 4
var track_speed := Vector2.ZERO



func _init(body: RigidBody3D, rig: FleetVisuals, settings: Dictionary) -> void:
	options = settings
	match rig.entry.id:
		"food_delivery_bicycle", "parked_bicycle":
			bicycle = true
			mode = "bike"
		"cargo_forklift": mode = "fork"
		"wheeled_loader": mode = "loader"
		"tracked_excavator": mode = "tracks"
		"scissor_lift_platform": mode = "lift"
	if mode != "" and not options.get("fleet_" + mode, true):
		mode = ""
	if mode == "bike":
		supports = 2
	rig.configure(mode)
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
	# Equal support loads. Allow longer travel on wider, longer chassis.
	sag = clampf(0.014 * (rig.rear_z - rig.front_z + 2 * rig.half_track), 0.045, 0.095)
	spring = body.mass * 9.8 / (supports * sag)
	damper = 1.3 * sqrt(spring * body.mass / supports)


func driven(front: bool) -> bool:
	if drive in ["四驱", "后驱/四驱", "电驱", "履带"]:
		return true
	return front == (drive == "前驱")


func longitudinal(speed: float, throttle: float, brake: float, driven_count: int, mass: float, dt: float) -> float:
	if speed * throttle < 0 and absf(speed) > 0.5:
		brake = maxf(brake, absf(throttle))
	if brake > 0.0:
		var force: float = brake_force * options.get("fleet_brake", 1.0) * brake
		return -signf(speed) * minf(force, absf(speed) * mass / dt) / supports
	if absf(throttle) < 0.02:
		return -speed * mass * 0.1 / supports
	if driven_count == 0:
		return 0.0
	var limit: float = top_speed * options.get("fleet_speed", 1.0)
	if throttle < 0:
		limit = minf(limit, 8.0)
	var available := maxf(0, limit - signf(throttle) * speed) * mass / dt
	var thrust: float = engine_force * options.get("fleet_accel", 1.0)
	return signf(throttle) * minf(available, absf(throttle) * thrust) / driven_count

func steering_limit() -> float:
	match mode:
		"fork": return deg_to_rad(options.get("fleet_rear_angle", 48.))
		"loader": return deg_to_rad(options.get("fleet_hitch_angle", 35.))
		"tracks": return 0.
	return steer


func pedestrian_surface(node: Node) -> bool:
	if not bicycle or options.get("fleet_pedestrian", true):
		return false
	while node:
		var label := str(node.name).to_lower()
		if node.is_in_group("pedestrian") or "sidewalk" in label or "plaza" in label or label == "park" or label.begins_with("park_"):
			return true
		node = node.get_parent()
	return false
