uniform vec3 sun_dir;
uniform vec3 solar;
uniform float wind_time;
uniform float camera_altitude;
uniform vec2 eye_xz;
uniform float cloud_immersion;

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

float density(vec2 pos, float h) {
	vec2 w = (pos - vec2(5.,1.7)*wind_time + vec2(.18,-.08)*h)/1900.+vec2(3.84,7.2);
	vec2 warp = vec2(noise2d(w),noise2d(turn*w+17.))-.5;
	vec2 p = w+warp*.48;
	float front = noise2d(turn*p*1.618);
	vec2 q = p*4.19;
	vec2 r = turn*q*2.732;
	float n = .34*front+.39*noise2d(q)+.18*noise2d(r)+.09*noise2d(turn*r*1.618);
	float z = (h-310.)/170.;
	return smoothstep(.562,.592,n-.21*z*z);
}

float phase_sun(float mu) {
	return .51/pow(max(.09,1.49-1.4*mu),1.5);
}
