#include "res://shaders/coast_day.gdshaderinc"
global uniform vec4 coast_weather;
uniform sampler2D ripple_tex : filter_linear_mipmap, repeat_enable;
uniform float normal_strength = 1.;
uniform float clear_day = 1.;
uniform vec3 air_zenith = vec3(.028,.195,.69);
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

vec3 sea_sky(vec3 ray) {
	float y = clamp(ray.y,0.,1.);
	float mu = clamp(dot(ray,day_dir),-1.,1.);
	vec3 air = mix(air_horizon,air_zenith,sqrt(y));
	vec3 blue = clear_gradient(y,mu,air_zenith,air_horizon,0.);
	return mix(air,blue,min(1.,clear_day*sky_depth)) + air_glow*pow(max(0.,mu),5.);
}

// Explicit LOD keeps mip selection stable inside divergent water branches.
vec2 sea_slope(vec2 uv, float pixel_span) {
	float lod = log2(max(1.,512.*pixel_span));
	return (textureLod(ripple_tex,uv,lod).rg*2.-1.)*normal_strength;
}

// Let long wave slopes modulate the upwelling light away from the sun.
vec3 deep_light(vec3 normal) {
	float slope_light = clamp(dot(normal.xz,day_dir.xz)*2.+.32*normal.x,-.32,.32);
	vec3 tint = vec3(.007,.095,.19)*slope_light;
	return OUTPUT_IS_SRGB ? vec3(.018,.114,.21)+tint*1.6 : tint;
}

const vec3 OFFSHORE_BLUE = vec3(.005,.075,.255);
vec3 offshore(vec3 p, vec3 eye) {
	vec3 d = normalize(p-eye);
	vec2 swell = sea_slope(p.xz/184.+clock*vec2(.002,-.003),length(fwidth(p.xz))/184.);
	swell *= .74+.05*length(coast_weather.xy);
	vec3 n = normalize(vec3(.12*swell.x,1.,.12*swell.y));
	vec3 ray = reflect(d,n);
	float shine = clamp(dot(ray,sun_dir),0.,1.);
	vec3 blue = water_light*(OFFSHORE_BLUE+deep_light(n));
	blue = mix(blue,sea_sky(ray),.025+.72*pow(max(0.,1.-abs(dot(d,n))),5.));
	blue += solar*(.38*pow(shine,96.)+1.3*pow(shine,760.));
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
