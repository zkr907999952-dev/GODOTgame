global uniform vec4 coast_weather;
global uniform vec2 coast_mist;

// Both water passes disable engine fog. Keep the original clear horizon.
float marine_fog(float dist){
	return coast_mist.y*smoothstep(.065,1.,dist/coast_mist.x);
}
uniform float sea_level = -4.6;
uniform float tide_offset;
uniform float clock;
uniform vec3 sun_dir = vec3(.48154,.8427,.24077);
uniform vec3 water_light = vec3(1.);
uniform vec3 air_horizon = vec3(.81,.905,.99);
uniform vec3 day_dir = vec3(0.,1.,0.);
uniform vec3 air_glow;
uniform vec3 solar = vec3(1.);
const vec2 basin_center = vec2(-269.,29.);
const mat2 golden = mat2(vec2(-.73737,.67549),vec2(-.67549,-.73737));

vec3 offshore(vec3 p, vec3 eye) {
	vec3 d = normalize(p-eye);
	vec2 q = p.xz*.007;
	q += sin(golden*q*.618+clock*.038);
	vec2 swell = sin(q+clock*.11)+.63*sin(golden*q*2.618-clock*.16);
	swell *= .74+.05*length(coast_weather.xy);
	vec3 n = normalize(vec3(.026*swell.x,1.,.026*swell.y));
	float shine = max(0.,dot(reflect(d,n),sun_dir));
	vec3 blue = water_light*vec3(.022,.198,.787)*(1.+.047*(swell.x+swell.y));
	blue += solar*.38*pow(shine,96.);
	// Match dynamic_sky's downward rays, including the flight-altitude dip.
	float mu = clamp(dot(d,day_dir),-1.,1.);
	vec3 haze = mix(air_horizon*vec3(.32,.69,1.08)*(.88+.12*mu*mu),air_horizon,exp(-10.*abs(d.y)));
	haze = mix(haze,air_horizon*vec3(.22,.26,.27),smoothstep(0.,.32,-d.y));
	haze += air_glow*exp(-6.*abs(d.y))*(.07+pow(max(0.,mu),4.));
	mu = dot(d,sun_dir);
	haze += solar*.00816/pow(max(.09,1.49-1.4*mu),1.5);
	float dist = distance(eye,p);
	return mix(blue,haze,max(marine_fog(dist),smoothstep(2600.,21800.,dist)));
}
