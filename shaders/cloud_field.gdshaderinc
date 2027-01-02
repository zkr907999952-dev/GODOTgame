#ifdef COAST_SKY
global uniform vec4 coast_eye;
global uniform vec4 coast_sun;
global uniform vec4 coast_moon;
global uniform vec2 coast_drift;
#define cloud_drift coast_drift
#else
uniform vec2 cloud_drift;
uniform vec3 sun_dir;

uniform float wind_time;
uniform float camera_altitude;
uniform vec2 eye_xz;
uniform float cloud_immersion;
#endif
uniform vec3 solar;
uniform vec3 cloud_base;
uniform vec3 cloud_top;
#ifdef COAST_SKY
global uniform vec4 coast_layer;
#define cloud_layer coast_layer
#else
uniform vec4 cloud_layer = vec4(140.,340.,.25,1.);
#endif

vec2 cloud_interval(float altitude, float dy){
	float slope = max(.025,abs(dy));
	float bottom = cloud_layer.x, top = bottom+cloud_layer.y;
	float start = max(0.,(dy>0.?bottom-altitude:altitude-top)/slope);
	return vec2(start,min(950.,(dy>0.?top-altitude:altitude-bottom)/slope-start));
}

float cloud_fade(vec2 interval, float dy){
	return smoothstep(.025,.16,abs(dy))*(1.-smoothstep(3500.,9000.,interval.x));
}

float hash_cell(vec2 p) {
	// Integer avalanche keeps the CPU coverage probe and GPU lattice in sync.
	uint u = uint(int(p.x))*1597334677u ^ uint(int(p.y))*3812015801u;
	u = (u ^ (u >> 16u))*2246822519u;
	u = (u ^ (u >> 13u))*3266489917u;
	return float(u ^ (u >> 16u))/4294967296.;
}

float noise2d(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash_cell(i),hash_cell(i+vec2(1,0)),f.x),
		mix(hash_cell(i+vec2(0,1)),hash_cell(i+1.),f.x),f.y);
}

const mat2 turn = mat2(vec2(-.73737,.67549),vec2(-.67549,-.73737));

// Keep the unthresholded field for lighting cloud shoulders in the sky.
float cloud_field(vec2 pos, float h) {
	vec2 w = (pos - cloud_drift + vec2(.18,-.08)*h)/1900.+vec2(3.84,7.2);
	vec2 warp = vec2(noise2d(w),noise2d(turn*w+17.))-.5;
	vec2 p = w+warp*.48;
	float front = noise2d(turn*p*1.618);
	vec2 q = p*4.19;
	vec2 r = turn*q*2.732;
	float n = .34*front+.39*noise2d(q)+.18*noise2d(r)+.09*noise2d(turn*r*1.618);
	float z = 2.*(h-cloud_layer.x)/cloud_layer.y-1.;
	float c = cloud_layer.z;
	float bias = .277*(c-.25)+.045*smoothstep(.78,.95,c)+.14*smoothstep(.95,1.,c)-.38*(1.-smoothstep(0.,.18,c));
	return n-.21*z*z+bias;
}

float cloud_density(float field) {
	return smoothstep(.562,.592,field);
}

float density(vec2 pos, float h) {
	return cloud_density(cloud_field(pos,h));
}

float phase_sun(float mu) {
	return .51/pow(max(.09,1.49-1.4*mu),1.5);
}

#ifdef CLOUD_DETAIL
// Keep the weather lattice and the CPU sun probe intact. Erode only the
// visible envelope. R = clustered lobes, G = turbulence, B = wind filaments.
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform int cloud_detail = 2;

vec2 cloud_relief(vec2 uv, float lod) {
	vec2 texel = textureLod(cloud_tex,uv,lod).rg-.5;
	if(cloud_detail >= 2) {
		texel += .28*(textureLod(cloud_tex,turn*uv*3.13,lod+1.65).gr-.5);
	}
	if(cloud_detail >= 3) {
		texel += .12*(textureLod(cloud_tex,uv*8.41,lod+3.).rg-.5);
	}
	return texel;
}
#endif
