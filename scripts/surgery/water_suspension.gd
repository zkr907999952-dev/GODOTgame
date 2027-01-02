extends RefCounted
## One water sample per chain. Drag on relative point velocities also damps rotation.
var immersion := 0.
var retention := 1.
var gravity_scale := 1.
var drift := Vector3.ZERO
var _last := Vector3.INF


func sample(chain: Node, anchor: Vector3, dt: float) -> void:
	var ocean = chain.get_tree().get_first_node_in_group("ocean_water") if chain.is_inside_tree() else null
	var target := 0.
	var options: Dictionary = {}
	var flow := Vector3.ZERO
	if ocean and ocean.is_visible_in_tree():
		options = ocean.core_options
		if options.get("organ_water_suspension", true) and anchor.y > ocean.get_seabed_height_at(anchor.x,anchor.z):
			target = smoothstep(0., .32, ocean.get_water_height_at(anchor) - anchor.y)
			if target > 0.:
				flow = ocean.surface_current(anchor)
	if target == 0. and immersion == 0.:
		_last = anchor
		return
	immersion = lerpf(immersion, target, 1.-exp(-5.*dt))
	if immersion < .0001 and target == 0.:
		immersion = 0.
	var body := Vector3.ZERO
	if _last.is_finite() and dt > 0.:
		body = ((anchor-_last)/dt).limit_length(1.)
	_last = anchor
	gravity_scale = 1.-immersion*float(options.get("organ_water_buoyancy",.99))
	retention = exp(-immersion*float(options.get("organ_water_drag",6.))*dt)
	drift = (flow-body*.12)*(1.-retention)*dt
