extends RefCounted

# One independent attention state per participant. SoftSecondary supplies the
# eye lead, damped joint pursuit, fixation darts and breath sway.
var armed := true
var age := INF
var site := Vector3.ZERO
var strength := 0.
var gentle := false
var follow_belly := false
var stare := 0.
var avert := 0.
var mutual := false
var attention := 0.
var shock := 0.
var target := Vector3.ZERO
var belly_weight := 1.
var authored_flexion := false


func crossing(value: float, threshold: float, valid := true) -> bool:
	if value <= threshold-.09:
		armed = true
	if armed and valid and value >= threshold:
		armed = false
		return true
	return false


func stimulate(pos: Vector3, intensity: float, kind: String) -> void:
	site = pos
	strength = clampf(intensity,0.,1.)
	gentle = kind=="caress"
	follow_belly = kind in ["bulge","strike"]
	age = 0.
	stare = 0.
	avert = 0.
	mutual = false


func advance(delta: float, focus: Vector3, eyes: Vector3, other: Vector3, camera: Camera3D) -> void:
	shock = strength*(1.-smoothstep(.055,.42,age))
	var reflex := age < (.24 if gentle else .41)
	age += delta
	avert = maxf(0.,avert-delta)
	var watched := false
	if camera and not reflex and avert<=0.:
		var ray := eyes-camera.global_position
		watched = ray.length_squared()<4. and -camera.global_basis.z.dot(ray.normalized())>cos(.23 if mutual else .17)
	stare = stare+delta if watched else 0.
	if stare>2.35:
		stare = 0.
		avert = .43
	mutual = stare>=.24
	attention = lerpf(attention,float(mutual),1.-exp(-10.*delta))
	target = focus
	if reflex:
		target = focus if follow_belly else site
	elif mutual:
		target = other
	elif avert>0. and camera:
		target = other+camera.global_basis.x*.105-Vector3.UP*.078
	belly_weight = lerpf(belly_weight,float(target.is_equal_approx(focus)),1.-exp(-9.*delta))
