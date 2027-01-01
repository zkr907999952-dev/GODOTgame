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
var launch := 1.58
var bite := 20.0
var rear_grip := 1.0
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
	# Scale the catalog average acceleration by the available launch torque.
	match rig.entry.id:
		"gt3_gymkhana_car", "police_cruiser":
			launch = 1.48
			bite = 23.
		"muscle_car_60s":
			rear_grip = .91
		"aviation_fuel_tanker_truck", "istanbul_yellow_city_bus", "box_delivery_truck", "los_angeles_taco_truck":
			launch = 1.95
			bite = 15.
			rear_grip = 1.12
		_:
			if a.has("m_s2"):
				launch = 1.85
	sag = clampf(0.012 * (rig.rear_z - rig.front_z + 2 * rig.half_track), 0.045, 0.095)
	spring = body.mass * 9.8 / (supports * sag)
	damper = 1.52 * sqrt(spring * body.mass / supports)


func driven(front: bool) -> bool:
	if drive in ["四驱", "后驱/四驱", "电驱", "履带"]:
		return true
	return front == (drive == "前驱")


func response(boost: bool) -> float:
	return sqrt(float(options.get("fleet_boost_mult", 1.45))) if boost else 1.


func longitudinal(speed: float, throttle: float, brake: float, driven_count: int, mass: float, dt: float, boost: bool) -> float:
	if speed * throttle < 0 and absf(speed) > 0.5:
		brake = maxf(brake, absf(throttle))
	if brake > 0.0:
		var force: float = brake_force * 1.18 * options.get("fleet_brake", 1.0) * brake
		return -signf(speed) * minf(force, absf(speed) * mass / dt) / supports
	var limit: float = top_speed * options.get("fleet_speed", 1.0)
	if throttle < 0:
		limit = minf(limit, 8.0)
	if boost:
		limit *= float(options.get("fleet_boost_top_mult", 1.18))
	var ratio := absf(speed) / limit
	var thrust: float = engine_force * options.get("fleet_accel", 1.0)
	# Rolling resistance and quadratic drag, scaled to leave power in reserve
	# at the governor even at minimum acceleration. Coast down after boost.
	var drag := thrust * (.045 + .21 * minf(ratio * ratio, 4.))
	if absf(throttle) < .02 or ratio > 1.001:
		return -signf(speed) * minf(drag + mass * absf(speed) * .025, absf(speed) * mass / dt) / supports
	if driven_count == 0:
		return 0.
	if options.get("fleet_torque_curve", true):
		thrust *= lerpf(launch, .86, smoothstep(.04, 1., ratio))
	if boost:
		thrust *= float(options.get("fleet_boost_mult", 1.45))
	var available := maxf(0., limit - signf(throttle) * speed) * mass / dt
	var net := throttle * thrust - signf(speed) * drag
	return clampf(net, -available, available) / driven_count


func steer_toward(angle: float, input: float, forward: float, side: float, dt: float, boost: bool) -> float:
	var speed := absf(forward)
	var assist := float(options.get("fleet_steer_assist", 1.))
	var limit := steering_limit() / (1. + .028 * speed + .0028 * speed * speed)
	var correction := clampf(side / maxf(speed, 4.), -.25, .25) * smoothstep(2., 9., forward)
	var target := limit * clampf(input - correction * assist * (1. - absf(input)), -1., 1.)
	var rate := (2.8 + 2.4 * assist) / (1. + .065 * speed)
	if mode != "":
		rate *= response(boost)
	return move_toward(angle, target, minf(rate, absf(target - angle) * (9. + 6. * assist)) * dt)


func lateral(slip: float, front: bool, handbrake: bool, mass: float) -> float:
	var traction: float = grip * options.get("fleet_grip", 1.)
	var peak := 9.8 * traction * (1. if front else rear_grip)
	if handbrake and not front:
		peak *= .35
	return -mass / supports * peak * tanh(slip * bite * traction / peak)


# Dampen sideslip and yaw beyond the tyres' turning capacity. Blend in
# parking-speed damping without resisting a normal rolling turn.
func stabilize(state: PhysicsDirectBodyState3D) -> void:
	if mode != "" or not options.get("fleet_stability", true):
		return
	var strength := float(options.get("fleet_stability_strength", 1.))
	var axes := state.transform.basis
	var speed := absf(state.linear_velocity.dot(axes.z))
	var slow := 1. - smoothstep(.2, 3., speed)
	var side := state.linear_velocity.dot(axes.x)
	var yaw := state.angular_velocity.dot(axes.y)
	var limit := 9.8 * grip * float(options.get("fleet_grip", 1.)) / maxf(speed, 6.)
	var excess := yaw - clampf(yaw, -limit, limit)
	var step := state.step * strength
	state.linear_velocity -= axes.x * side * minf(1., step * (2.5 + 5. * slow))
	state.angular_velocity -= axes.y * (yaw * (.65 + 6. * slow) + excess * 10.) * minf(step, .055)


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
