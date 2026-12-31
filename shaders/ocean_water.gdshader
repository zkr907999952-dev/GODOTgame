shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled;
#include "res://shaders/coast_rain.gdshaderinc"
#include "res://shaders/ocean_common.gdshaderinc"
uniform float snell_cos = .661;
uniform float tir_width = .035;
uniform float lod_distance = 220.;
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
	float depth = UV.x + sea_level + tide_offset;
	float swash = .245*sin(.93*clock+.85*depth)*(1.-smoothstep(.25,2.,abs(depth)));
	float fade_depth = smoothstep(0.,shore_depth,depth)*(1.-smoothstep(1050.,1340.,distance(p,basin_center)));
	vec3 offset = vec3(0.);
	vec3 dx = vec3(1.,0.,0.);
	vec3 dz = vec3(0.,0.,1.);
	swell(wave0,p,fade_depth,offset,dx,dz);
	swell(wave1,p,fade_depth,offset,dx,dz);
	swell(wave2,p,fade_depth,offset,dx,dz);
	vec3 normal = cross(dz,dx);
	slope = -normal.xz / normal.y;
	VERTEX = vec3(p.x,sea_level+tide_offset+swash,p.y) + offset;
	pos = VERTEX;
	depth_m = UV.x + pos.y;
}
void fragment() {
	float radius = distance(pos.xz,basin_center);
	if(radius>=1440.) discard;
	float dist = distance(pos,CAMERA_POSITION_WORLD);
	float lod_factor = 1.-smoothstep(20.,lod_distance,max(dist,abs(CAMERA_POSITION_WORLD.y)*1.6));
	vec2 p = pos.xz + .47*sin(golden*pos.xz*.317+clock*.24);
	float footprint = length(fwidth(p));
	float coarse = lod_factor*(1.-smoothstep(.12,.42,footprint));
	float medium_wave = coarse*(1.-smoothstep(.04,.16,footprint));
	float detail = medium_wave*(1.-smoothstep(.014,.055,footprint));
	vec2 drift = coarse*sin(golden*p * 2.3 + clock * 1.7 + sin(p.yx * 1.4 - clock));
	vec2 chop = medium_wave*sin(p.yx * 6.7 - clock * 3.2 + drift * 1.8);
	vec2 fine = detail*sin(golden*p * 16. + p.yx * 7. + clock * vec2(4., -5.) + chop);
	vec2 ripple = drift + .53 * chop + .34 * fine + .15 * detail*(1.-smoothstep(.008,.03,footprint))*sin(p.yx * 37. + fine + clock * 5.);
	float gale = smoothstep(5.,19.,length(coast_weather.xy));
	vec2 g = slope*lod_factor + ripple*(.033+.004*length(coast_weather.xy));
	g += coast_weather.xy*.006*medium_wave*chop.x;
	vec3 ring = rain_ring(pos.xz,dist,coast_rain.z);
	g += ring.xy;
	vec3 n = normalize(vec3(-g.x, 1., -g.y));
	vec3 v = normalize(CAMERA_POSITION_WORLD - pos);
	float mu = abs(dot(n, v));
	// Optical path through the column, capped near the horizon.
	float path = max(depth_m, 0.) / max(.45, mu);
	float absorption = 1. - exp(-.24 * path);
	vec3 sea = mix(vec3(.025,.88,.99), vec3(.006,.105,.82), smoothstep(.45, 6., depth_m));
	float fresnel = .025 + .52 * pow(max(0., 1. - mu), 4.);
	vec3 sky = vec3(.095,.51,1.);

	vec3 sun = normalize(sun_dir);
	float shine = max(dot(reflect(-v, n), sun), 0.);
	float glitter = 5.5 * pow(shine, 640.) + .28 * pow(shine, 48.);
	float crest = smoothstep(.12, .31, pos.y - sea_level - tide_offset + .55 * length(slope));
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
	foam += gale*.29*smoothstep(.72,1.42,drift.x+chop.y*.6);
	foam = foam*medium_wave + fringe*.38*coarse*(.7+.3*sin(clock*2.6-depth_m*9.+drift.y));
	foam += .24*ring.z;
	float horizon = smoothstep(45., 310., length(CAMERA_POSITION_WORLD - pos));
	ALBEDO = water_light*(mix(mix(sea, sky, fresnel), vec3(.035,.25,.76), horizon * .72) + vec3(.045,1.,.73) * scatter + vec3(foam)) + solar*glitter + fresnel*air_glow*pow(max(0.,dot(reflect(-v,n),day_dir)),5.);
	ALPHA = clamp(.1 + .88 * absorption + .34 * horizon + fresnel + foam + glitter + .19 * scatter, .1, .98);
	float blend = max(smoothstep(1080.,1410.,radius), smoothstep(65.,350.,dist)*smoothstep(1.,6.,depth_m));
	ALBEDO = mix(ALBEDO,air_horizon,marine_fog(dist));
	ALBEDO = mix(ALBEDO,offshore(pos,CAMERA_POSITION_WORLD),blend);
	ALPHA = mix(ALPHA,1.,blend);
	if (!FRONT_FACING) {
		float window = smoothstep(snell_cos-tir_width,snell_cos+tir_width,mu);
		vec3 ray = refract(-v,-n,1.333);
		float r = length(ray-sun);
		float cloud = smoothstep(.4,1.8,sin(ray.x*13.+clock*.08)+sin(ray.z*9.));
		vec3 air = mix(air_horizon,sky*water_light,sqrt(max(0.,ray.y))) + .18*cloud*water_light;
		air += solar*(3.*exp(-900.*r*r)+.65*exp(-3500.*pow(abs(r-.065),2.)));
		float glint = pow(max(0.,dot(reflect(-v,n),-sun)),36.);
		vec3 tir = mix(vec3(.006,.085,.31),vec3(.04,.48,.68),.25+.65*crest);
		tir += vec3(.59,.94,1.)*(glint+.14*abs(ripple.x)*crest);
		ALBEDO = mix(tir*water_light,air,window);
		ALPHA = mix(.97,.49,window);
	}
}
