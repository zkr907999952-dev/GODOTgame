shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled;
uniform vec3 sun_dir = vec3(.48154,.8427,.24077);
uniform vec3 solar = vec3(1.);
uniform float clock;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
varying vec3 pos;
varying float depth_m;
varying vec2 slope;
uniform vec4 wave0;
uniform vec4 wave1;
uniform vec4 wave2;
uniform float chop_ratio;
uniform float shore_depth;

void swell(vec4 wave, vec2 p, float fade_depth, inout vec3 offset, inout vec3 dx, inout vec3 dz) {
	float phase = dot(wave.xy,p) + wave.z * clock;
	vec2 dir = normalize(wave.xy) * chop_ratio;
	float h = wave.w * fade_depth * sin(phase);
	float c = wave.w * fade_depth * cos(phase);
	offset += vec3(dir.x*c,h,dir.y*c);
	vec3 tangent = vec3(-dir.x*h,c,-dir.y*h);
	dx += tangent * wave.x;
	dz += tangent * wave.y;
}
void vertex(){
	vec2 p = VERTEX.xz;
	float fade_depth = smoothstep(0., shore_depth, UV.x - 4.6);
	vec3 offset = vec3(0.);
	vec3 dx = vec3(1.,0.,0.);
	vec3 dz = vec3(0.,0.,1.);
	swell(wave0,p,fade_depth,offset,dx,dz);
	swell(wave1,p,fade_depth,offset,dx,dz);
	swell(wave2,p,fade_depth,offset,dx,dz);
	vec3 normal = cross(dz,dx);
	slope = -normal.xz / normal.y;
	VERTEX = vec3(p.x,-4.6,p.y) + offset;
	pos = VERTEX;
	depth_m = UV.x + pos.y;
}
void fragment() {
	vec2 p = pos.xz;
	vec2 drift = sin(p * 2.3 + clock * 1.7 + sin(p.yx * 1.4 - clock));
	vec2 chop = sin(p.yx * 6.7 - clock * 3.2 + drift * 1.8);
	vec2 fine = sin(p * 16. + p.yx * 7. + clock * vec2(4., -5.) + chop);
	vec2 ripple = drift + .53 * chop + .34 * fine + .15 * sin(p.yx * 37. + fine + clock * 5.);
	vec2 g = slope + ripple * .054;
	vec3 n = normalize(vec3(-g.x, 1., -g.y));
	vec3 v = normalize(CAMERA_POSITION_WORLD - pos);
	float mu = abs(dot(n, v));
	// Optical path through the column, capped near the horizon.
	float path = max(depth_m, 0.) / max(.45, mu);
	float absorption = 1. - exp(-.24 * path);
	vec3 sea = mix(vec3(.025,.88,.99), vec3(.006,.105,.82), smoothstep(.45, 6., depth_m));
	float fresnel = .025 + .52 * pow(max(0., 1. - mu), 4.);
	vec3 sky = vec3(.095,.51,1.);
	// CityLights Sun points from (80,140,40) to the origin.
	vec3 sun = normalize(sun_dir);
	float shine = max(dot(reflect(-v, n), sun), 0.);
	float glitter = 5.5 * pow(shine, 640.) + .28 * pow(shine, 48.);
	float crest = smoothstep(.12, .31, pos.y + 4.6 + .55 * length(slope));
	float scatter = crest * pow(max(dot(-v, sun), 0.), 2.);
	float cells = ripple.x + ripple.y + .35 * fine.x;
	float lace = 1. - smoothstep(.04, .36, abs(cells));
	// Include opaque walls and rocks that are absent from the bathymetry.
	float depth = textureLod(scene_depth, SCREEN_UV, 0.).r;
	vec3 ndc = vec3(SCREEN_UV * 2. - 1., mix(CLIP_SPACE_FAR, 1., depth));
	vec4 hit = INV_PROJECTION_MATRIX * vec4(ndc, 1.);
	float contact = min(abs(depth_m), abs(VERTEX.z - hit.z / hit.w));
	float surf = sin(contact * 14. - clock * 2.6 + drift.x + .55 * chop.y);
	float fringe = 1. - smoothstep(.03, 1.25, contact);
	float foam = fringe * (.14 + .52 * lace + .45 * smoothstep(.38,.95,surf + .28*fine.y))
		+ crest * (.74 * lace + .65 * smoothstep(.16,1.2,cells));
	float horizon = smoothstep(45., 310., length(CAMERA_POSITION_WORLD - pos));
	ALBEDO = mix(mix(sea, sky, fresnel), vec3(.035,.25,.76), horizon * .72) + vec3(.045,1.,.73) * scatter + solar * glitter + vec3(foam);
	ALPHA = clamp(.1 + .88 * absorption + .34 * horizon + fresnel + foam + glitter + .19 * scatter, .1, .98);
	if (v.y < 0.) {
		float window = smoothstep(.61, .73, mu);
		ALBEDO = mix(vec3(.016,.39,.84), sky, window) + .04 * ripple.x;
		ALPHA = .78 - .54 * window;
	}
}
