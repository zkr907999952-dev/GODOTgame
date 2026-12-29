extends RefCounted

# One independent attention state per participant. SoftSecondary supplies the
# eye lead, damped joint pursuit, fixation darts and breath sway.
var armed := true
var age := INF
var site := Vector3.ZERO
var strength := 0.
var gentle := false
# Only a fresh impact can interrupt a settled face fixation. Never queue
# missed impacts or let repeated contacts extend a glance.
var glancing := false
var dwell := 0.
var glance_site := Vector3.ZERO
var bulge := false
var stare := 0.
var avert := 0.
var mutual := false
var attention := 0.
var shock := 0.
var target := Vector3.ZERO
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
	if not gentle and not glancing and dwell>=3.:
		glancing = true
		glance_site = pos
		bulge = kind=="bulge"
		dwell = 0.
	age = 0.
	stare = 0.
	avert = 0.
	mutual = false


func advance(delta: float, focus: Vector3, eyes: Vector3, other: Vector3, camera: Camera3D) -> void:
	shock = strength*(1.-smoothstep(.055,.42,age))
	if glancing and dwell>=1.:
		glancing = false
		dwell = 0.
	dwell += delta
	var reflex := glancing or age < (.24 if gentle else .41)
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
	authored_flexion = glancing and bulge
	target = other
	if glancing:
		target = focus if authored_flexion else glance_site


# Sample at the time of the pose solve, before advance consumes this frame.
func flexion(delta: float) -> float:
	return pow(sin(PI*minf(1.,dwell+delta)),4) if authored_flexion else 0.
