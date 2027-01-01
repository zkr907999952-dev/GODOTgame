extends RigidBody3D
## Ground-relative proxy. The lane supplies height and attitude until impact.
## No wheel rays, second visual, or collision with terrain / ship decks.
const PEER_LAYER := 1 << 24
var impact := false
var incoming := Vector3.ZERO


func setup(entry: Dictionary, xf: Transform3D) -> void:
	mass = entry.physics_profile.mass_kg
	gravity_scale = 0.
	continuous_cd = true
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	linear_damp = 2.8
	angular_damp = 3.
	contact_monitor = true
	max_contacts_reported = 6
	body_entered.connect(_contact)
	var size: Dictionary = entry.dimensions_m
	var box := BoxShape3D.new()
	box.size = Vector3(size.width * .94, size.height - .25, size.length * .98)
	var hull := CollisionShape3D.new()
	hull.position.y = .25 + box.size.y * .5
	hull.shape = box
	add_child(hull)
	transform = xf


func filters(cars: bool, peers: bool) -> void:
	collision_layer = (CarController.TRAFFIC_LAYER if cars else 0) | (PEER_LAYER if peers else 0)
	collision_mask = (CarController.CAR_LAYER if cars else 0) | (PEER_LAYER if peers else 0)


func follow(xf: Transform3D, velocity: Vector3) -> void:
	global_transform = xf
	incoming = velocity
	linear_velocity = velocity
	angular_velocity = Vector3.ZERO


func _contact(other: Node) -> void:
	if other is RigidBody3D:
		impact = true
