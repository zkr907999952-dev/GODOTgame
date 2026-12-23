shader_type spatial;
render_mode cull_disabled, unshaded;
uniform float clock;
varying vec3 pos;
varying float depth_m;
varying vec2 slope;
void vertex(){
	vec2 p = VERTEX.xz;
	vec2 a = vec2(dot(p,vec2(.19,.09)),dot(p,vec2(-.12,.31))) + clock*vec2(1.3,1.86);
	vec2 amp = vec2(.115,.052);
	slope = mat2(vec2(.19,.09),vec2(-.12,.31)) * (amp*cos(a));
	VERTEX.y = -4.6 + dot(amp,sin(a));
	pos = VERTEX;
	depth_m = UV.x + pos.y;
}
void fragment() {
	vec2 p = pos.xz;
	vec2 drift = sin(p * 2.3 + clock * 1.7 + sin(p.yx * 1.4 - clock));
	vec2 chop = sin(p.yx * 6.7 - clock * 3.2 + drift * 1.8);
	vec2 fine = sin(p * 16. + p.yx * 7. + clock * vec2(4., -5.) + chop);
	vec2 ripple = drift + .53 * chop + .26 * fine;
	vec2 g = slope + ripple * .054;
	vec3 n = normalize(vec3(-g.x, 1., -g.y));
	vec3 v = normalize(CAMERA_POSITION_WORLD - pos);
	float mu = abs(dot(n, v));
	// Optical path through the column, capped near the horizon.
	float path = max(depth_m, 0.) / max(.45, mu);
	float absorption = 1. - exp(-.085 * path);
	vec3 sea = mix(vec3(.06,.91,.99), vec3(.012,.22,.95), smoothstep(.2, 7., depth_m));
	float fresnel = .025 + .8 * pow(max(0., 1. - mu), 4.);
	vec3 sky = vec3(.48,.8,1.);
	// CityLights Sun points from (80,140,40) to the origin.
	vec3 sun = normalize(vec3(4.,7.,2.));
	float shine = max(dot(reflect(-v, n), sun), 0.);
	float glitter = 4. * pow(shine, 480.) + .28 * pow(shine, 48.);
	float crest = smoothstep(.056, .163, pos.y + 4.6);
	float scatter = crest * pow(max(dot(-v, sun), 0.), 2.);
	float lace = 1. - smoothstep(.02, .24, abs(ripple.x + ripple.y + depth_m * 2.));
	float foam = (1. - smoothstep(.04, .85, abs(depth_m))) * (.12 + .66 * lace)
		+ .43 * crest * smoothstep(.68, 1.45, ripple.y);
	ALBEDO = mix(sea, sky, fresnel) + vec3(.07,.93,.65) * scatter + vec3(glitter + foam);
	ALPHA = clamp(.1 + .68 * absorption + fresnel + foam + glitter + .19 * scatter, .1, .98);
	if (v.y < 0.) {
		float window = smoothstep(.61, .73, mu);
		ALBEDO = mix(vec3(.016,.39,.84), sky, window) + .04 * ripple.x;
		ALPHA = .78 - .54 * window;
	}
}
