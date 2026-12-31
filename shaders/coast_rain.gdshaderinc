// Retained water, puddle impact strength and open-water impact strength.
global uniform vec3 coast_rain;

// One expanding crest per jittered cell. xy perturbs the slope, z catches light.
// Keep each crest inside its cell and fade before it becomes subpixel.
vec3 rain_ring(vec2 xz, float dist, float power) {
	if (power <= 0. || dist >= 22.) return vec3(0.);
	vec2 p = xz * 1.6;
	vec3 seed = fract(floor(p).xyx * vec3(.1031,.1030,.0973));
	seed += dot(seed, seed.yzx + 33.33);
	vec3 h = fract((seed.xxy + seed.yzz) * seed.zyx);
	vec2 d = fract(p) - .5 + .28 * (h.xy - .5);
	float age = fract(TIME * 1.75 + h.z);
	float r = length(d);
	float edge = r - age * .32;
	float crest = (1. - smoothstep(.005,.045,abs(edge))) * (1. - age)
		* power * (1. - smoothstep(10.,22.,dist));
	return vec3(d / max(.025,r) * edge * 10., 1.) * crest;
}
