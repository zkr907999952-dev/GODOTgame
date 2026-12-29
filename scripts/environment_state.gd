extends RefCounted

# Continuous inputs for interpolated weather. Distances in metres, wind in m/s.
class Weather:
	var coverage := .25
	var density := 1.
	var base := 140.
	var thickness := 340.
	var wind := Vector2(5.,1.7)
	var gust := 1.
	var visibility := 3400.
	var direct := 1.
	var precipitation := 0.
	var snow_fraction := 0.
	var wetness := 0.
	var lightning_interval := Vector2.ZERO
	var temperature := 23.

const POLAR := Vector3(0,.422618,-.906308)
const NOON := Vector3(0,.906308,.422618)
var weather := Weather.new()
var sun_dir := NOON
var moon_dir := -NOON
var key_dir := NOON
var sidereal := 0.
var phase := 0.
var daylight := 0.
var twilight := 0.
var stars := 0.
var energy := 0.
var key_color := Color.WHITE
var solar := Vector3.ZERO
var zenith := Vector3.ZERO
var horizon := Vector3.ZERO
var glow := Vector3.ZERO
var cloud_base := Vector3.ZERO
var cloud_top := Vector3.ZERO
var water := Vector3.ZERO
var visibility := 3400.
var transmission := 1.
var _target := 1.
var _sample_age := 0.


func evaluate(day: int, seconds: float, eye := Vector3.ZERO, delta := 0., jump := false):
	var days := day-1+seconds/86400.
	var angle := TAU*(seconds/86400.-.5)
	sidereal = fposmod(angle+TAU*days/365.2422,TAU)
	# Avoid float32 rotation putting both horizon presets just below zero.
	sun_dir = (NOON*cos(angle)-Vector3.RIGHT*sin(angle)).normalized()
	var elongation := PI+TAU*fmod(days,29.53059)/29.53059
	moon_dir = NOON.rotated(POLAR,elongation-angle).normalized()
	phase = .5-.5*sun_dir.dot(moon_dir)
	var h := sun_dir.y
	if absf(h)<.000001:
		h = 0.
	var morning := sun_dir.x > 0.
	daylight = smoothstep(-.13,.32,h)
	twilight = smoothstep(-.22,-.035,h)*(1.-smoothstep(.015,.36,h))
	var moon := smoothstep(0.,.55,moon_dir.y)*phase*phase
	stars = (1.-smoothstep(-.24,-.055,h))*(1.-.65*moon)
	var direct := clampf(weather.direct,0,1)
	if h >= 0.:
		key_dir = sun_dir
		energy = .72*(1.-exp(-6.*h))+.235*smoothstep(.24,.84,h)
		key_color = Color(1,.48,.21).lerp(Color(1,.84,.64),smoothstep(0.,.4,h)).lerp(Color("#fff4d6"),smoothstep(.32,.83,h))
	else:
		key_dir = moon_dir
		energy = .055*moon*(1.-smoothstep(-.16,0.,h))
		key_color = Color(.72,.82,1)
	_sample_age += delta
	if jump or _sample_age >= .25:
		_target = _sun_transmission(eye)
		_sample_age = 0.
	transmission = _target if jump else lerpf(transmission,_target,1.-exp(-delta*2.))
	# Blend with the regional mean so a single puff cannot black out the city.
	energy *= direct
	if h > 0.:
		energy *= lerpf(.76,1.,transmission)
	var c := key_color.srgb_to_linear()
	solar = Vector3(c.r,c.g,c.b)*energy
	var blue := smoothstep(-.24,-.075,h)*(1.-daylight)
	zenith = Vector3(.0016,.003,.011)*(1.+moon)+Vector3(.012,.035,.13)*blue
	zenith = zenith.lerp(Vector3(.028,.195,.69),daylight)
	horizon = Vector3(.016,.024,.052)*(1.+moon)+Vector3(.16,.15,.26)*blue
	horizon = horizon.lerp(Vector3(.81,.905,.99),daylight)
	glow = (Vector3(1.1,.44,.16) if morning else Vector3(1.42,.32,.085))*twilight*direct
	var overcast := 1.-direct
	var milk := weather.snow_fraction
	stars *= direct
	horizon = horizon.lerp(horizon*Vector3(.51,.53,.57)*(1.+.55*milk),overcast)
	zenith = zenith.lerp(horizon*.67,overcast)
	cloud_base = horizon*Vector3(.38,.53,.74)+glow*.13
	cloud_top = horizon*.22+solar*1.12+glow*.57
	cloud_top = cloud_top.lerp(horizon*1.18,overcast)
	cloud_base = cloud_base.lerp(horizon*.88,milk)
	water = Vector3(.026,.042,.078)*(1.+moon)+blue*Vector3(.12,.13,.24)
	water = water.lerp(Vector3.ONE,daylight)+glow*.11
	water *= 1.-overcast*.55
	visibility = weather.visibility*(1.-twilight*(.42 if morning else .25))


const TURN := Transform2D(Vector2(-.73737,.67549),Vector2(-.67549,-.73737),Vector2.ZERO)


func lattice(x:int,y:int)->float:
	var u := (x*1597334677 ^ y*3812015801)&0xffffffff
	u = ((u ^ (u>>16))*2246822519)&0xffffffff
	u = ((u ^ (u>>13))*3266489917)&0xffffffff
	return float(u ^ (u>>16))/4294967296.


func noise(p:Vector2)->float:
	var i := Vector2i(p.floor())
	var f := p-p.floor()
	f = f*f*(Vector2.ONE*3.-2.*f)
	return lerpf(lerpf(lattice(i.x,i.y),lattice(i.x+1,i.y),f.x),
		lerpf(lattice(i.x,i.y+1),lattice(i.x+1,i.y+1),f.x),f.y)


# Mirror cloud_field.gdshaderinc. Input positions already include wind displacement.
func coverage_bias(c: float) -> float:
	# Six samples along 8192 rays, retaining the original clear-sky threshold.
	return .277*(c-.25)+.045*smoothstep(.78,.95,c)+.14*smoothstep(.95,1.,c)-.38*(1.-smoothstep(0.,.18,c))


func density(pos:Vector2,h:float)->float:
	var w := (pos+Vector2(.18,-.08)*h)/1900.+Vector2(3.84,7.2)
	var warp := Vector2(noise(w),noise(TURN*w+Vector2.ONE*17.))-Vector2.ONE*.5
	var p := w+warp*.48
	var q := p*4.19
	var r := TURN*q*2.732
	var n := .34*noise(TURN*p*1.618)+.39*noise(q)+.18*noise(r)+.09*noise(TURN*r*1.618)
	var z := 2.*(h-weather.base)/weather.thickness-1.
	return smoothstep(.562,.592,n-.21*z*z+coverage_bias(weather.coverage))


func _sun_transmission(eye: Vector3) -> float:
	var slope := sun_dir.y
	if slope <= .025 or eye.y >= weather.base+weather.thickness:
		return 1.
	var start := maxf(0.,(weather.base-eye.y)/slope)
	var span := minf(950.,(weather.base+weather.thickness-eye.y)/slope-start)
	var optical := 0.
	for i in 6:
		var p := eye+sun_dir*(start+(i+.5)*span/6.)
		optical += density(Vector2(p.x,p.z),p.y)
	var fade := smoothstep(.025,.16,slope)*(1.-smoothstep(3500.,9000.,start))
	return lerpf(1.,exp(-optical*span*.004*weather.density),fade)
