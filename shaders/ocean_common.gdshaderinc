uniform float sea_level = -4.6;
uniform float tide_offset;
uniform float clock;
uniform vec3 sun_dir = vec3(.48154,.8427,.24077);
uniform vec3 solar = vec3(1.);
const vec2 basin_center = vec2(-269.,29.);
const mat2 golden = mat2(vec2(-.73737,.67549),vec2(-.67549,-.73737));

vec3 offshore(vec3 p, vec3 eye) {
	vec3 d = normalize(p-eye);
	vec2 q = p.xz*.007;
	q += sin(golden*q*.618+clock*.038);
	vec2 swell = sin(q+clock*.11)+.63*sin(golden*q*2.618-clock*.16);
	vec3 n = normalize(vec3(.026*swell.x,1.,.026*swell.y));
	float shine = max(0.,dot(reflect(d,n),sun_dir));
	vec3 blue = vec3(.022,.198,.787)*(1.+.047*(swell.x+swell.y));
	blue += solar*.38*pow(shine,96.);
	// Match dynamic_sky's downward rays, including the flight-altitude dip.
	float mu = clamp(dot(d,sun_dir),-1.,1.);
	vec3 haze = mix(vec3(.235,.63,1.08)*(.88+.12*mu*mu),vec3(.81,.905,.99),exp(-10.*abs(d.y)));
	haze = mix(haze,vec3(.18,.24,.27),smoothstep(0.,.32,-d.y));
	haze += solar*.00816/pow(max(.09,1.49-1.4*mu),1.5);
	return mix(blue,haze,smoothstep(2600.,21800.,distance(eye,p)));
}
