extends RigidBody3D
## Sports-car physics: RigidBody3D + per-wheel RayCast3D suspension, ported
## from the mature Godot 4.6 + Jolt project simonfruehauf/custom-3d-car
## (https://github.com/simonfruehauf/custom-3d-car) and retuned for this
## 1760 kg GT-weight coupe (shorter travel, stiffer springs, nitro, existing W/S A/D
## Shift/Space binds). Lateral tire force is what lets the car actually turn.
class_name CarController

const CarSkidMarksScript := preload("res://scripts/vehicles/car_skids.gd")

const KIND := "car"
const TRAFFIC_LAYER := 1 << 23
const CAR_LAYER := 1 << 25
const ENTER_RADIUS := 4.2
const MASS_KG := 1760.0
const MAX_STEER := 0.70  # rad (~40°); more lock at low and driving speeds
const STEER_SPEED := 5.2
const IDLE_RPM := 900.0
const REDLINE_RPM := 8200.0
const PEAK_RPM := 5200.0
const FINAL_DRIVE := 3.54
const GEAR_RATIOS := [0.0, 3.21, 2.11, 1.47, 1.14, 0.92, 0.74]
# custom-3d-car: ENGINE_POWER = 15 * HP at ~1000 kg. Scale ~1.42 for this mass.
# 0.2.29: nitro is only the 氮气加速 button / Shift (not W or the joystick).
const ENGINE_POWER := 18800.0
const ENGINE_POWER_NITRO := 36000.0
const ENGINE_POWER_SHIFT := 42000.0
const ENGINE_POWER_REV := 9600.0
const TIRE_MU := 1.62
const ARCADE_GRIP := 5.4
const LONG_SLIP_STIFF := 2800.0
const WHEEL_INERTIA := 1.15
const BRAKE_FORCE_MULT := 1.5
const HANDBRAKE_MULT := 2.2
# Suspension: weight/wheel ≈ 3480 N. 0.2.28 raises the chassis relative to
# the wheels so the tires sit in the wells with a visible gap and no longer
# clip / hang up in the body. REST_DISTANCE is spring travel; RIDE_LIFT
# lowers the visual and ray-cast wheel centres in body space, which is what
# actually lifts the ride (travel length alone does not).
const SPRING_STRENGTH := 80000.0
const SPRING_DAMP := 5000.0
const REST_DISTANCE := 0.44
const RIDE_LIFT := 0.08
const TIRE_GRIP := 11800.0
const GRIP_FALLOFF := 0.018
const MAX_LATERAL_FORCE := 23000.0
const ROLLING_FRICTION := 28.0
const HULL_CLEARANCE := 0.12
# GTA-like turn plant: extra downward (and inward) load while steering at speed.
const TURN_DOWNFORCE := 7400.0
const TURN_INWARD := 2100.0
# Mid-air attitude (wheels unloaded): rotational control so a jumping car can be leveled.
const AIR_ROLL := 9800.0
const AIR_YAW := 7200.0
const AIR_PITCH := 6400.0
const AIR_DAMP := 4200.0

signal occupied_changed(on: bool)

var vehicle_id: String = ""
var is_default: bool = false
var is_menu_spawned: bool = false
var occupied: bool = false
var door: float = 0.0
var door_target: float = 0.0
var throttle_in: float = 0.0
var steer_in: float = 0.0
var brake_in: float = 0.0
var handbrake: bool = false
var nitro: bool = false
var nitro_auto: bool = false
var nitro_active: bool = false
var _skids: Node
var _wheel_slip: PackedFloat32Array = PackedFloat32Array()
var _wheel_hit_pos: PackedVector3Array = PackedVector3Array()
var _wheel_hit_n: PackedVector3Array = PackedVector3Array()
var _wheel_side: PackedVector3Array = PackedVector3Array()
var gear: int = 1
var rpm: float = IDLE_RPM
var steer_angle: float = 0.0
var wheel_spin: float = 0.0
const FleetVisuals := preload("fleet_visuals.gd")
const FleetPhysics := preload("fleet_physics.gd")
var fleet_entry: Dictionary = {}
var fleet: FleetPhysics
var lift_input := 0.
var deck_height := 3.14
var hitch_pose := Transform3D.IDENTITY
var visuals: CarVisuals
var _wheels: Array[RayCast3D] = []
var _wheel_rest: Array[Vector3] = []
var _wheel_steer: Array[bool] = []
var _wheel_drive: Array[bool] = []
var _wheel_prev_len: PackedFloat32Array = PackedFloat32Array()
var _wheel_in_contact: Array[bool] = []
var _wheel_omega: PackedFloat32Array = PackedFloat32Array()
var core_options: Dictionary = {}
var _wheel_long_slip: PackedFloat32Array = PackedFloat32Array()
var _vis_spin: float = 0.0
var _launch_slip: float = 0.0  # brief, slight burnout window on a hard start
var spawn_map: String = "city"


# Jolt resolves one-way masks as an immovable contact on the unmasked side.
func set_traffic_contact(enabled: bool) -> void:
	collision_layer = (collision_layer & ~CAR_LAYER) | (CAR_LAYER if enabled else 0)
	collision_mask = (collision_mask & ~TRAFFIC_LAYER) | (TRAFFIC_LAYER if enabled else 0)


var immersion := preload("vehicle_flooding.gd").new()


func _ready() -> void:
	mass = MASS_KG
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.30, 0.06)
	gravity_scale = 1.18
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 8
	collision_layer = 1
	collision_mask = 1
	can_sleep = true
	linear_damp = 0.06
	angular_damp = 0.14
	if physics_material_override == null:
		var mat := PhysicsMaterial.new()
		mat.friction = 0.28
		mat.bounce = 0.0
		physics_material_override = mat
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	visuals = CarVisuals.new() if fleet_entry.is_empty() else FleetVisuals.new(fleet_entry, core_options)
	visuals.name = "Visuals"
	add_child(visuals)
	if not visuals.setup():
		push_error("CarController: visual setup failed")
		return
	if visuals is FleetVisuals:
		fleet = FleetPhysics.new(self, visuals, core_options)
		VehicleCommon.apply_baked_hulls(self, fleet_entry.model.get_base_dir() + "/hulls.tres")
		# The baked rail proxy fills the entire standing volume above the deck.
		if fleet_entry.id == "scissor_lift_platform":
			$Collision_Rails.disabled = true
			if fleet.mode == "lift":
				$Collision_Scissor.shape = $Collision_Scissor.shape.duplicate()
				visuals.baked = visuals.baked.duplicate(true)
				_set_deck(core_options.get("fleet_lift_height", 3.14))
	else:
		_apply_ride_lift()
	_build_wheels()
	if not fleet:
		_build_collision()
	_freeze_parked(true)
	if not fleet:
		_skids = CarSkidMarksScript.new()
		add_child(_skids)
		_skids.setup()
	_wheel_slip.resize(4)
	_wheel_hit_pos.resize(4)
	_wheel_hit_n.resize(4)
	_wheel_side.resize(4)
	_wheel_omega.resize(4)
	_wheel_long_slip.resize(4)
	call_deferred("_restore_wheel_positions")


func _apply_ride_lift() -> void:
	## Drop the visual wheel hubs in body space so the chassis sits higher
	## on the same tires. Must run after visuals.setup() and before the
	## ray-cast wheels are built from wheel_layout().
	if visuals == null:
		return
	for w in visuals.wheels:
		var rp: Vector3 = w["rest_pos"]
		rp.y -= RIDE_LIFT
		w["rest_pos"] = rp
		w["offset"] = rp
		var hub: Node3D = w["root"]
		if hub:
			hub.position = rp


func _build_collision() -> void:
	var n := 0
	var baked := false
	if visuals and visuals.wrap:
		n = VehicleCommon.apply_baked_hulls(self, VehicleCommon.CAR_HULLS_PATH)
		baked = n >= 2
		if not baked:
			n = VehicleCommon.add_convexes_from_visual(self, visuals.wrap, VehicleCommon.WHEELISH_RE, 0.05)
	if n < 2:
		var wr: float = visuals.wheel_r if visuals else 0.34
		var hl: float = visuals.half_l if visuals else 2.4
		var hw: float = minf(visuals.half_w if visuals else 1.0, 0.85)
		var h: float = visuals.height if visuals else 1.2
		var bottom := wr + 0.06
		VehicleCommon.add_box_shape(self, "body", Vector3(0.0, bottom + (h - bottom) * 0.38, 0.05), Vector3(hw * 1.7, (h - bottom) * 0.7, hl * 1.55))
		VehicleCommon.add_box_shape(self, "cabin", Vector3(0.0, bottom + (h - bottom) * 0.7, 0.05), Vector3(hw * 1.25, (h - bottom) * 0.5, hl * 0.8))
	# Always keep hulls above the equilibrium contact + sag, including baked
	# or fallback shapes — otherwise the chassis snags the road after sag.
	_lift_hulls_for_ride()


func _build_wheels() -> void:
	var layout: Array = visuals.wheel_layout() if visuals else []
	if layout.is_empty():
		layout = [
			{"x": -0.92, "y": 0.34, "z": -1.42, "steer": true},
			{"x": 0.92, "y": 0.34, "z": -1.42, "steer": true},
			{"x": -0.95, "y": 0.34, "z": 1.38, "steer": false},
			{"x": 0.95, "y": 0.34, "z": 1.38, "steer": false},
		]
	var r := visuals.wheel_r if visuals else 0.34
	_wheel_prev_len.resize(layout.size())
	for i in layout.size():
		var w: Dictionary = layout[i]
		var ray := RayCast3D.new()
		ray.name = "Wheel_%d" % i
		add_child(ray)
		# Attachment sits REST_DISTANCE above the visual wheel centre so the
		# ray (down through the rest length + radius) sits on the pavement
		# at rest, matching custom-3d-car's RayCast3D layout.
		var wy := float(w["y"])
		# Fleet origins are at ground level. Preload the suspension so even
		# proxies reaching y=0 (tracks, bicycle wheels) clear the road.
		if fleet:
			wy -= fleet.sag + 0.02
		ray.position = Vector3(float(w["x"]), wy + REST_DISTANCE, float(w["z"]))
		ray.target_position = Vector3(0.0, -(REST_DISTANCE + r + 0.08), 0.0)
		ray.collision_mask = 1
		ray.exclude_parent = true
		ray.enabled = true
		ray.hit_from_inside = true
		_wheels.append(ray)
		_wheel_rest.append(ray.position)
		var is_steer := bool(w["steer"])
		_wheel_steer.append(is_steer)
		# Rear-wheel drive (custom-3d-car default) with light front help off the line.
		_wheel_drive.append(fleet.driven(is_steer) if fleet else not is_steer)
		_wheel_in_contact.append(false)
		_wheel_prev_len[i] = REST_DISTANCE - fleet.sag if fleet else REST_DISTANCE


func _freeze_parked(on: bool) -> void:
	if immersion.active:
		return
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = on and not occupied
	if fleet:
		for ray in _wheels:
			ray.enabled = not freeze
			if not freeze:
				ray.force_raycast_update()
	if freeze:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		if fleet:
			_wheel_omega.fill(0.)
			fleet.track_speed = Vector2.ZERO
		sleeping = true
	_restore_wheel_positions()


func _restore_wheel_positions() -> void:
	for i in _wheels.size():
		if i < _wheel_rest.size() and _wheel_rest[i].length_squared() > 0.01:
			if fleet and fleet.mode == "loader" and _wheel_steer[i]:
				continue
			if _wheels[i].position.distance_squared_to(_wheel_rest[i]) > 0.0001:
				_wheels[i].position = _wheel_rest[i]
				_wheels[i].rotation = Vector3(0.0, steer_angle if (i < _wheel_steer.size() and _wheel_steer[i]) else 0.0, 0.0)
				_wheels[i].reset_physics_interpolation()


func _trim_hulls_above_wheels() -> void:
	var floor_y := -1.0e9
	var r := visuals.wheel_r if visuals else 0.34
	for w in _wheels:
		floor_y = maxf(floor_y, w.position.y - REST_DISTANCE - r)
	if floor_y < -1.0e8 and visuals:
		for w in visuals.wheel_layout():
			floor_y = maxf(floor_y, float(w["y"]) - visuals.wheel_r)
	var min_keep := floor_y + 0.04
	for c in get_children():
		if not (c is CollisionShape3D):
			continue
		var cs := c as CollisionShape3D
		var y := VehicleCommon.shape_lowest_y(cs)
		if y < min_keep:
			if cs.shape is BoxShape3D:
				var box := cs.shape as BoxShape3D
				var lift := min_keep - y
				cs.position.y += lift * 0.5
				box.size.y = maxf(0.08, box.size.y - lift)
			else:
				cs.queue_free()


func _lift_hulls_for_ride() -> void:
	## Raise collision hulls so they stay clear of the pavement after the
	## springs sag under the car's weight. Uses body-space lowest points.
	var r := visuals.wheel_r if visuals else 0.34
	var contact := 1.0e9
	if _wheels:
		for w in _wheels:
			contact = minf(contact, w.position.y - REST_DISTANCE - r)
	elif visuals:
		for w in visuals.wheel_layout():
			contact = minf(contact, float(w["y"]) - r)
	if contact > 1.0e8:
		contact = -r
	var sag := (MASS_KG * 9.81 / maxf(float(_wheels.size()), 4.0)) / SPRING_STRENGTH
	var min_keep := contact + sag + HULL_CLEARANCE
	for c in get_children():
		if not (c is CollisionShape3D):
			continue
		var cs := c as CollisionShape3D
		var y := VehicleCommon.shape_lowest_y(cs)
		if y >= min_keep - 0.001:
			continue
		var lift := min_keep - y
		if cs.shape is BoxShape3D:
			var box := cs.shape as BoxShape3D
			cs.position.y += lift * 0.5
			box.size.y = maxf(0.08, box.size.y - lift)
		else:
			cs.position.y += lift


func spawn_lift() -> float:
	if fleet:
		return 0.02
	var r := visuals.wheel_r if visuals else 0.34
	var contact := 1.0e9
	if _wheels:
		for w in _wheels:
			contact = minf(contact, w.position.y - REST_DISTANCE - r)
	elif visuals:
		for w in visuals.wheel_layout():
			contact = minf(contact, float(w["y"]) - visuals.wheel_r)
	if contact > 1.0e8:
		contact = -0.48
	return -contact + 0.02


func set_driver_input(throttle: float, steer: float, brake: float, hb: bool, nt: bool) -> void:
	if immersion.active:
		return
	throttle_in = clampf(throttle, -1.0, 1.0)
	steer_in = clampf(steer, -1.0, 1.0) if core_options.get("car_steering", true) else 0.0
	brake_in = clampf(brake, 0.0, 1.0) if core_options.get("car_service_brake", true) else 0.0
	handbrake = hb and core_options.get("vehicle_handbrake", true)
	nitro = nt


func stop_water_engine() -> void:
	throttle_in = 0.
	steer_in = 0.
	lift_input = 0.
	brake_in = 0.
	handbrake = false
	nitro = false
	nitro_active = false
	rpm = 0.
	_wheel_omega.fill(0.)
	_wheel_in_contact.fill(false)
	if fleet:
		fleet.track_speed = Vector2.ZERO


func _physics_process(delta: float) -> void:
	door += (door_target - door) * (1.0 - exp(-8.0 * delta))
	if fleet and freeze and not occupied:
		# Fleet hubs have fixed local mounts. Let bikes finish straightening.
		if fleet.mode == "bike" and visuals.rotation.z != 0.:
			visuals.rotation.z = lerpf(visuals.rotation.z, 0., 1. - exp(-8. * delta))
		return
	_restore_wheel_positions()
	if not occupied or immersion.active:
		throttle_in = 0.0
		steer_in = 0.0
		brake_in = 1.0
		nitro = false
		nitro_auto = false
		nitro_active = false
		_apply_visuals(delta)
		return
	_drive(delta)
	_apply_visuals(delta)


func _set_deck(height: float) -> void:
	if is_equal_approx(height, deck_height):
		return
	deck_height = height
	var offset := height - 3.14
	var rig := visuals as FleetVisuals
	# Compress the arm hierarchy between its base and platform, keeping the deck rigid.
	var ratio := 1. + offset / rig.scissors.to_local(rig.platform.global_position).y
	rig.scissors.scale.y = ratio
	rig.platform.scale.y = 1. / ratio
	rig.cockpit.y = 4.32 + offset
	rig.baked.walkable[0].height = height
	rig.baked.roof.height = height
	$Collision_Platform.position.y = 3.045 + offset
	$Collision_Rails.position.y = 3.66 + offset
	$Collision_Scissor.position.y = 2.075 + offset * .5
	$Collision_Scissor.shape.size.y = 1.75 + offset


func _articulate() -> void:
	var rig := visuals as FleetVisuals
	var yaw := Basis(Vector3.UP, steer_angle)
	hitch_pose = Transform3D(yaw, rig.hitch - yaw * rig.hitch)
	for part in [$Collision_FrontUnit, $Collision_Bucket]:
		part.transform = hitch_pose * rig.baked.hull_transforms[rig.baked.hull_names.find(part.name)]


func _drive(delta: float) -> void:
	var speed := linear_velocity.length()
	var fwd := -global_transform.basis.z
	var long_speed := linear_velocity.dot(fwd)
	# Nitro only when the dedicated 氮气加速 button or Shift set the nitro flag.
	# W / movement-joystick throttle does not start it. Flames follow this.
	nitro_auto = false
	nitro_active = occupied and nitro and core_options.get("vehicle_nitro", true) and (not fleet or core_options.get("fleet_boost", true))
	# Brief slight slip on a hard standing start, then grip returns quickly.
	# Not a prolonged spin that throws the car out of control.
	if occupied and throttle_in > 0.72 and absf(long_speed) < 2.4:
		_launch_slip = minf(_launch_slip + delta * 5.0, 0.18)
	else:
		_launch_slip = maxf(_launch_slip - delta * 4.0, 0.0)
	var steer_limit := MAX_STEER * float(core_options.get("car_steer_scale", 1.)) / (1.0 + speed * 0.022)
	if fleet:
		steer_angle = fleet.steer_toward(steer_angle, steer_in, long_speed, linear_velocity.dot(global_basis.x), delta, nitro_active)
	else:
		var steer_target := steer_in * steer_limit
		steer_angle = move_toward(steer_angle, steer_target, STEER_SPEED * delta * (1.25 if absf(steer_in) < .02 else 1.))
	if fleet and fleet.mode == "loader":
		_articulate()
	if fleet and fleet.mode == "lift":
		var ceiling := float(core_options.get("fleet_lift_height", 3.14))
		var step := float(core_options.get("fleet_lift_speed", .6)) * delta
		_set_deck(move_toward(deck_height, clampf(deck_height + lift_input * step, 1.6, ceiling), step))
	var wheel_r := visuals.wheel_r if visuals else 0.34
	_update_gear(long_speed, wheel_r)
	var ratio: float = GEAR_RATIOS[gear] * FINAL_DRIVE
	var wheel_rad_s := long_speed / maxf(wheel_r, 0.2)
	var shaft_rpm := absf(wheel_rad_s) * ratio * 60.0 / TAU
	var want_rpm := maxf(IDLE_RPM, shaft_rpm)
	if absf(throttle_in) > 0.05 and absf(long_speed) < 1.0:
		want_rpm = lerpf(want_rpm, lerpf(IDLE_RPM, REDLINE_RPM, absf(throttle_in)), 0.55)
	rpm = move_toward(rpm, clampf(want_rpm, IDLE_RPM, REDLINE_RPM), 6000.0 * delta)
	if (fleet and nitro_active) or absf(throttle_in) > 0.02 or absf(steer_in) > 0.02 or speed > 0.4:
		sleeping = false


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if immersion.active:
		immersion.integrate(state)
		return
	if _wheels.is_empty() or (fleet and freeze and not occupied):
		return
	var dt := state.step
	if dt <= 0.0:
		return
	var r := visuals.wheel_r if visuals else 0.34
	var xf := state.transform
	var origin := xf.origin
	var up := xf.basis.y.normalized()
	var fwd := -xf.basis.z
	var engine_scale: float = core_options.get("vehicle_engine_scale", 1.)
	var power := ENGINE_POWER_NITRO if nitro_active else ENGINE_POWER
	if throttle_in < -0.02:
		power = ENGINE_POWER_REV
	# Shift alone mirrors touch acceleration for fleet vehicles. Keep reverse
	# and explicit braking in control, including lift operation.
	var pedal := 1. if fleet and nitro_active and throttle_in >= -.02 else throttle_in
	var tracks := fleet != null and fleet.mode == "tracks"
	if fleet and fleet.mode == "bike":
		# Stabilize roll about the current heading, leaving slope pitch and yaw free.
		state.angular_velocity = state.angular_velocity.slide(fwd) + fwd * xf.basis.x.y * 10.
	if tracks:
		var travel := state.linear_velocity.dot(fwd)
		var differential: float = state.angular_velocity.dot(up) * visuals.half_track
		fleet.track_speed = Vector2(travel - differential, travel + differential)
	var drive_count := 0
	for d in _wheel_drive:
		if d:
			drive_count += 1
	if drive_count <= 0:
		drive_count = 1
	for i in _wheels.size():
		var ray := _wheels[i]
		var steer := steer_angle if (i < _wheel_steer.size() and _wheel_steer[i]) else 0.0
		if fleet and fleet.mode == "fork":
			steer = 0. if _wheel_steer[i] else -steer_angle
		if fleet and fleet.mode == "loader" and _wheel_steer[i]:
			ray.position = hitch_pose * _wheel_rest[i]
		ray.rotation = Vector3(0.0, steer, 0.0)
		ray.force_raycast_update()
		var attach: Vector3 = xf * ray.position
		var hit := ray.is_colliding()
		_wheel_in_contact[i] = hit
		if not hit:
			_wheel_prev_len[i] = REST_DISTANCE
			if i < _wheel_slip.size():
				_wheel_slip[i] = 0.0
				_wheel_in_contact[i] = false
			if i < _wheel_long_slip.size():
				_wheel_long_slip[i] = 0.0
			continue
		var point := ray.get_collision_point()
		var dist := attach.distance_to(point)
		var spring_length := clampf(dist - r, 0.0, REST_DISTANCE)
		var spring_force := SPRING_STRENGTH * float(core_options.get("car_spring_scale", 1.)) * (REST_DISTANCE - spring_length)
		var spring_vel := (_wheel_prev_len[i] - spring_length) / dt
		var damper := SPRING_DAMP * float(core_options.get("car_damper_scale", 1.)) * spring_vel
		if fleet:
			spring_force = fleet.spring * (REST_DISTANCE - spring_length)
			damper = fleet.damper * spring_vel
		_wheel_prev_len[i] = spring_length
		var susp_n := spring_force + damper
		if fleet:
			susp_n = maxf(0., susp_n)
		var wheel_up := (xf.basis * ray.basis).y.normalized()
		if wheel_up.dot(up) < 0.0:
			wheel_up = up
		state.apply_force(wheel_up * susp_n, attach - origin)
		var wheel_basis: Basis = (xf.basis * ray.basis).orthonormalized()
		var wheel_fwd := -wheel_basis.z
		var wheel_side := wheel_basis.x
		var vel := state.linear_velocity + state.angular_velocity.cross(point - origin)
		# Lateral grip (custom-3d-car _apply_lateral_force) — this is the turn force.
		var lat_v := vel.dot(wheel_side)
		if tracks:
			# Allow lateral skid around the track midpoint.
			lat_v = state.linear_velocity.dot(wheel_side)
		if i < _wheel_slip.size():
			_wheel_slip[i] = absf(lat_v)
			_wheel_hit_pos[i] = point
			_wheel_hit_n[i] = ray.get_collision_normal()
			_wheel_side[i] = wheel_side
		var desired_lat := -lat_v * TIRE_GRIP
		var spd := state.linear_velocity.length()
		var grip_factor := 1.0 / (1.0 + spd * GRIP_FALLOFF)
		if handbrake and not _wheel_steer[i]:
			# Keep enough rear grip for a controllable slide, not a spin-out.
			grip_factor *= 0.32
		var max_lat := MAX_LATERAL_FORCE * grip_factor
		var lat := clampf(desired_lat, -max_lat, max_lat)
		if fleet:
			lat = fleet.lateral(lat_v, _wheel_steer[i], handbrake, mass)
		state.apply_force(wheel_side * lat, point - origin)
		# Rolling resistance and brakes.
		var long_v := vel.dot(wheel_fwd)
		if fleet:
			var braking := 1.0 if handbrake else brake_in
			if fleet.bicycle and fleet.pedestrian_surface(ray.get_collider()):
				braking = 1.
			var speed := state.linear_velocity.dot(fwd) if tracks else long_v
			var force := fleet.longitudinal(speed, pedal, braking, drive_count if _wheel_drive[i] else 0, mass, dt, nitro_active)
			if tracks:
				var target := steer_in * deg_to_rad(float(core_options.get("fleet_turn_rate", 45.))) * (1. - braking)
				target *= fleet.response(nitro_active)
				var error := target - state.angular_velocity.dot(up)
				force += signf(ray.position.x) * mass * clampf(error * visuals.half_track * 4., -2.45, 2.45)
			state.apply_force(wheel_fwd * force, point - origin)
			_wheel_omega[i] = long_v / r
			continue
		var long_force := -long_v * ROLLING_FRICTION
		if handbrake:
			long_force *= HANDBRAKE_MULT
		elif brake_in > 0.05:
			var demand := brake_in * power * BRAKE_FORCE_MULT * (float(core_options.get("car_brake_scale", 1.)) if occupied else 1.)
			long_force -= signf(long_v) * minf(demand, mass * absf(long_v) / dt) / _wheels.size()
		# Drive: rear wheels, force along the visual nose (-Z), capped by
		# tire friction so a hard launch can spin the wheels (burnout).
		if occupied and _wheel_drive[i] and not handbrake:
			var power_use := power
			if nitro and nitro_active:
				power_use = ENGINE_POWER_SHIFT
			elif nitro_active:
				power_use = ENGINE_POWER_NITRO
			if throttle_in < -0.02:
				power_use = ENGINE_POWER_REV
			var mult := power_use * engine_scale / float(drive_count)
			var ratio: float = GEAR_RATIOS[gear] * FINAL_DRIVE * 0.22
			mult *= maxf(ratio, 0.4)
			if rpm > REDLINE_RPM:
				mult = 0.0
			# Braking if throttle is against current motion.
			if throttle_in * long_v < -0.05 and absf(long_v) > 1.0:
				long_force += -signf(long_v) * absf(throttle_in) * power_use * BRAKE_FORCE_MULT / float(drive_count)
			else:
				var want := wheel_fwd.dot(fwd) * throttle_in * mult
				# Arcade grip stays punchy and predictable (force is always
				# along the requested drive). A hard standing-start still
				# exceeds the cap so the drive wheels can spin (burnout) and
				# leave black marks, without yawing the car chaotically.
				var mu := TIRE_MU * ARCADE_GRIP
				if _launch_slip > 0.02 and absf(long_v) < 3.2 and throttle_in > 0.7:
					mu *= lerpf(1.0, 0.90, clampf(_launch_slip / 0.18, 0.0, 1.0))
				var max_fx := maxf(mu * maxf(susp_n, 2000.0), 2500.0)
				var fx := clampf(want, -max_fx, max_fx)
				long_force += fx
				var ground_w := long_v / maxf(r, 0.2)
				var omega := _wheel_omega[i] if i < _wheel_omega.size() else ground_w
				if _launch_slip > 0.02 and absf(want) > max_fx * 1.02 and absf(throttle_in) > 0.7 and absf(long_v) < 3.2:
					var extra := (absf(want) - max_fx) / maxf(WHEEL_INERTIA, 0.2)
					var spin := clampf(extra * 0.06, 0.0, 14.0) * signf(want)
					omega = ground_w + spin
				else:
					# Grip returns promptly once the brief launch slip is over.
					omega = lerpf(omega, ground_w, clampf(dt * 12.0, 0.0, 1.0))
				if i < _wheel_omega.size():
					_wheel_omega[i] = omega
				if i < _wheel_long_slip.size():
					_wheel_long_slip[i] = absf(omega * r - long_v)
		else:
			# Non-driven / coasting: wheel speed follows the road.
			var ground_w := long_v / maxf(r, 0.2)
			if i < _wheel_omega.size():
				_wheel_omega[i] = lerpf(_wheel_omega[i], ground_w, clampf(dt * 8.0, 0.0, 1.0))
			if i < _wheel_long_slip.size():
				_wheel_long_slip[i] = 0.0
		if i < _wheel_slip.size():
			var long_s := float(_wheel_long_slip[i]) if i < _wheel_long_slip.size() else 0.0
			_wheel_slip[i] = maxf(_wheel_slip[i], long_s)
		state.apply_force(wheel_fwd * long_force, point - origin)
	if not fleet:
		_apply_turn_and_air(state, xf, up, fwd)
	elif _wheels.size() == 4:
		if occupied and not handbrake and grounded_wheel_count() >= 3:
			fleet.stabilize(state)
		# Couple only grounded wheels on the same axle. Opposing forces add
		# roll stiffness without changing net lift or suppressing pitch.
		var bar := fleet.spring * .32 * float(core_options.get("fleet_anti_roll", 1.))
		for i in 3:
			if not _wheel_in_contact[i]:
				continue
			for j in range(i + 1, 4):
				if _wheel_steer[i] == _wheel_steer[j] and _wheel_in_contact[j]:
					var load := clampf((_wheel_prev_len[j] - _wheel_prev_len[i]) * bar, -mass, mass)
					state.apply_force(up * load, xf.basis * _wheels[i].position)
					state.apply_force(-up * load, xf.basis * _wheels[j].position)


# _wheel_slip includes both lateral speed and driven-wheel spin (m/s).
func wheel_marks_road(i: int, options: Dictionary) -> bool:
	return options.get("vehicle_skid_tracks", true) and (handbrake or
		(i < _wheel_slip.size() and _wheel_slip[i] >= options.get("vehicle_mark_slip", CarSkidMarksScript.SLIP_ON)))


func grounded_wheel_count() -> int:
	var n := 0
	for c in _wheel_in_contact:
		if c:
			n += 1
	return n


func is_chassis_airborne() -> bool:
	return grounded_wheel_count() == 0


func _apply_turn_and_air(state: PhysicsDirectBodyState3D, xf: Transform3D, up: Vector3, fwd: Vector3) -> void:
	if not occupied:
		return
	var contacts := grounded_wheel_count()
	var spd := state.linear_velocity.length()
	var right := xf.basis.x
	if right.length_squared() < 1e-8:
		right = fwd.cross(up)
	else:
		right = right.normalized()
	var steer_mag := absf(steer_in)
	if contacts >= 2:
		# Planted, GTA-like cornering: extra downward load at speed, more when
		# turning, plus an inward force toward the inside of the turn.
		var spd_k := clampf(spd / 16.0, 0.0, 1.0)
		var plant := TURN_DOWNFORCE * spd_k * spd_k + TURN_DOWNFORCE * 1.15 * steer_mag * spd_k
		state.apply_central_force(-up * plant)
		# Positive steer (about +Y) yaws the nose (-Z) toward -X (left).
		var inward := -right * signf(steer_angle if absf(steer_angle) > 1e-5 else steer_in) * TURN_INWARD * steer_mag * spd_k
		state.apply_central_force(inward)
		return
	if contacts > 0:
		return
	# Wheels unloaded: mid-air attitude control (roll / yaw from steering,
	# pitch from throttle / brake) so a jumping car can be leveled or rotated.
	var air_s := clampf(spd / 10.0, 0.40, 1.0)
	var roll_t := -steer_in * AIR_ROLL * air_s
	var yaw_t := steer_in * AIR_YAW * air_s
	var pitch_t := -throttle_in * AIR_PITCH * 0.70 * air_s
	if brake_in > 0.08:
		pitch_t += brake_in * AIR_PITCH * air_s
	elif throttle_in < -0.08:
		pitch_t += -throttle_in * AIR_PITCH * air_s
	var torque := fwd * roll_t + up * yaw_t + right * pitch_t
	torque -= state.angular_velocity * AIR_DAMP
	state.apply_torque(torque)


func _update_gear(long_speed: float, wheel_r: float) -> void:
	if long_speed < -0.6 and throttle_in < -0.1:
		gear = 1
		return
	var best := gear
	var best_score := 1e9
	for g in range(1, GEAR_RATIOS.size()):
		var ratio: float = GEAR_RATIOS[g] * FINAL_DRIVE
		var rv := absf(long_speed / maxf(wheel_r, 0.2)) * ratio * 60.0 / TAU
		if rv < IDLE_RPM * 0.8 or rv > REDLINE_RPM * 1.05:
			continue
		var score := absf(rv - PEAK_RPM)
		if score < best_score:
			best_score = score
			best = g
	if best > gear:
		gear = mini(gear + 1, best)
	elif best < gear:
		gear = maxi(gear - 1, best)
	gear = clampi(gear, 1, GEAR_RATIOS.size() - 1)


func _apply_visuals(delta: float) -> void:
	if visuals == null or not visuals.ready_ok:
		return
	var fwd := -global_transform.basis.z
	var long_speed := linear_velocity.dot(fwd)
	# Forward motion (or a burnout wheel-spin) rotates the mesh so the
	# contact patch travels backward (negative local X). See custom-3d-car.
	var spin_w := long_speed / maxf(visuals.wheel_r, 0.2)
	if _wheel_omega.size() >= 1:
		var acc := 0.0
		var n := 0
		for i in _wheel_omega.size():
			if i < _wheel_drive.size() and _wheel_drive[i]:
				acc += _wheel_omega[i]
				n += 1
		if n > 0:
			spin_w = acc / float(n)
	# Sign: -(long_speed / radius) so forward travel spins the contact patch backward.
	_vis_spin += -spin_w * delta
	var susp: Array = []
	var travels: Array = []
	for i in _wheels.size():
		var k := 0.4
		var travel := 0.0
		if i < _wheel_in_contact.size() and _wheel_in_contact[i]:
			var spring_len := float(_wheel_prev_len[i])
			var sag := (REST_DISTANCE - spring_len) / maxf(REST_DISTANCE, 0.05)
			k = 0.4 + clampf(sag, 0.0, 1.0) * 0.25
			# Body-space wheel centre sits at rest_y + (REST - spring_len) so
			# the tire stays on the pavement when the chassis rides higher.
			travel = REST_DISTANCE - spring_len
		else:
			k = 0.25
			travel = 0.0
		susp.append(k)
		travels.append(travel)
	var lean := 0.
	if fleet and fleet.mode == "bike" and occupied:
		lean = steer_in * deg_to_rad(float(core_options.get("fleet_lean", 24.))) * minf(absf(long_speed) / 4., 1.)
	visuals.apply_pose({
		"lean": lean,
		"track_speed": fleet.track_speed if fleet else Vector2.ZERO,
		"steer_angle": steer_angle,
		"wheel_spin": _vis_spin,
		"susp": susp,
		"wheel_travel": travels,
		"nitro": nitro_active,
		"door": door,
	}, delta, Time.get_ticks_msec() * 0.001)
	if _skids:
		var enabled: bool = core_options.get("vehicle_tyre_tracks", true) and core_options.get("vehicle_skid_tracks", true)
		_skids.visible = enabled
		var marks: Array = []
		for i in _wheels.size():
			var side := Vector3.RIGHT
			if i < _wheel_side.size() and _wheel_side[i].length_squared() > 1e-6:
				side = _wheel_side[i]
			marks.append({
				"pos": _wheel_hit_pos[i] if i < _wheel_hit_pos.size() else global_position,
				"normal": _wheel_hit_n[i] if i < _wheel_hit_n.size() else Vector3.UP,
				"mark": enabled and occupied and wheel_marks_road(i, core_options),
				"slip": float(_wheel_slip[i]) if i < _wheel_slip.size() else 0.0,
				"contact": bool(_wheel_in_contact[i]) if i < _wheel_in_contact.size() else false,
				"side": side,
			})
		_skids.update(marks, delta)


func pose_state() -> Dictionary:
	return {
		"kind": KIND,
		"steer_angle": steer_angle,
		"wheel_spin": _vis_spin,
		"speed": linear_velocity.length(),
		"gear": float(gear),
		"rpm": rpm,
		"door": door,
	}


func cockpit_offset() -> Vector3:
	if visuals:
		return Vector3(float(visuals.cockpit["x"]), float(visuals.cockpit["y"]), float(visuals.cockpit["z"]))
	return Vector3(-0.38, 0.42, 0.22)


func exit_offset() -> Vector3:
	return global_transform.basis * Vector3(-(visuals.half_w if visuals else 1.1) - 0.7, 0.0, cockpit_offset().z if fleet else 0.0)


func on_enter() -> void:
	if immersion.active:
		return
	occupied = true
	door_target = 1.0
	_freeze_parked(false)
	sleeping = false
	occupied_changed.emit(true)


func on_exit() -> void:
	occupied = false
	door_target = 0.0
	throttle_in = 0.0
	steer_in = 0.0
	brake_in = 1.0
	handbrake = false
	nitro = false
	nitro_auto = false
	nitro_active = false
	_launch_slip = 0.0
	occupied_changed.emit(false)
	get_tree().create_timer(0.8).timeout.connect(func():
		if not occupied and linear_velocity.length() < 0.6:
			_freeze_parked(true)
	)


func passenger_seat_count() -> int:
	return int(fleet_entry.get("traffic_passenger", false)) if fleet else 1


# Front right eye anchor, before the shared seated eye trim.
func passenger_seat_local() -> Transform3D:
	var eye := cockpit_offset()
	eye.x = -eye.x
	return Transform3D(Basis.IDENTITY, eye)


func passenger_exit_offset() -> Vector3:
	return -exit_offset()
