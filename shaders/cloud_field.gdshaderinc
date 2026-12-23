uniform vec3 sun_dir;
uniform vec3 solar;
uniform float wind_time;
uniform float camera_altitude;
uniform vec2 eye_xz;
uniform float cloud_immersion;

float hash_cell(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx + 33.33);
	return fract((q.x+q.y)*q.z);
}

float noise2d(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash_cell(i),hash_cell(i+vec2(1,0)),f.x),
		mix(hash_cell(i+vec2(0,1)),hash_cell(i+1.),f.x),f.y);
}

float density(vec2 pos, float h) {
	vec2 p = (pos - vec2(5.,1.7)*wind_time + vec2(.32,-.15)*h)/220.;
	float n = .68*noise2d(p)+.32*noise2d(p*3.1+wind_time*.018);
	return smoothstep(.44,.73,n-.13*pow(abs(h-310.)/170.,2.));
}

float phase_sun(float mu) {
	return .51/pow(max(.09,1.49-1.4*mu),1.5);
}
