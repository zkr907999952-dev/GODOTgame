shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled;
#include "res://shaders/coast_rain.gdshaderinc"
#include "res://shaders/ocean_common.gdshaderinc"
uniform float snell_cos = .661;
uniform float tir_width = .035;
uniform float lod_distance = 220.;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_color : hint_screen_texture, filter_linear, repeat_disable;
uniform float refraction_strength = 1.;
uniform bool refract_below = true;
uniform float underwater_density;
uniform vec3 underwater_blue;
uniform float clear_depth = .6;
uniform float opaque_depth = 6.;
uniform float foam_amount = 1.;
uniform vec3 air_zenith = vec3(.028,.195,.69);
uniform int detail = 3;
varying vec3 pos;
varying float compression;
varying float depth_m;
varying vec2 slope;
uniform vec4 wave0;
uniform vec4 wave1;
uniform vec4 wave2;
uniform vec4 wave3;
uniform vec4 wave4;
uniform int wave_count;
uniform float wave_time;
uniform float amplitude;
uniform float chop_ratio;
uniform float shore_depth;

void swell(vec4 wave, vec2 p, float fade_depth, inout vec3 offset, inout vec3 dx, inout vec3 dz) {
	float phase = dot(wave.xy,p) + wave.z * wave_time;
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
	float depth = sea_level + tide_offset - VERTEX.y;
	float swash = .245*sin(.93*clock+.85*depth)*(1.-smoothstep(.25,2.,abs(depth)));
	float fade_depth = amplitude * smoothstep(0.,shore_depth,depth)*(1.-smoothstep(1050.,1340.,distance(p,basin_center)));
	vec3 offset = vec3(0.);
	vec3 dx = vec3(1.,0.,0.);
	vec3 dz = vec3(0.,0.,1.);
	swell(wave0,p,fade_depth,offset,dx,dz);
	swell(wave1,p,fade_depth,offset,dx,dz);
	if (wave_count >= 3) swell(wave2,p,fade_depth,offset,dx,dz);
	if (wave_count >= 4) swell(wave3,p,fade_depth,offset,dx,dz);
	if (wave_count >= 5) swell(wave4,p,fade_depth,offset,dx,dz);
	// Horizontal Jacobian shrinks at a breaking crest.
	compression = 1. - (dx.x * dz.z - dx.z * dz.x);
	vec3 normal = cross(dz,dx);
	slope = -normal.xz / normal.y;
	VERTEX = vec3(p.x,sea_level+tide_offset+swash,p.y) + offset;
	pos = VERTEX;
	depth_m = depth + swash + offset.y;
}
// Reverse Z. CLIP_SPACE_FAR is 0 on Mobile and -1 on Compatibility.
float view_depth(vec2 uv, mat4 inv_projection) {
	float raw = textureLod(scene_depth, uv, 0.).r;
	vec4 hit = inv_projection * vec4(uv * 2. - 1., mix(CLIP_SPACE_FAR, 1., raw), 1.);
	return -hit.z / max(hit.w, .00001);
}

// World XZ on the displaced surface. Only pixels inside a ship's swept
// bounds search its polyline. Each sample stores XZ, arc length and 1/ds².
uniform int wake_count = 0;
uniform vec4 wake_bounds[4];
uniform vec4 wake_hulls[4];
uniform vec4 wake_data[4];
uniform vec4 wake_points[48];

float ship_foam(vec2 p, vec2 noise_wave) {
	float result = 0.;
	for (int i = 0; i < wake_count; i++) {
		vec4 box = wake_bounds[i];
		if (any(lessThan(p,box.xy)) || any(greaterThan(p,box.zw))) continue;
		vec4 hull = wake_hulls[i];
		vec4 data = wake_data[i];
		int start = i * 12;
		vec4 a = wake_points[start];
		vec2 axis = a.xy - hull.xy;
		float size_m = length(axis);
		axis /= size_m;
		vec2 local_p = p - hull.xy;
		float aft = dot(local_p,axis);
		float side = abs(dot(local_p,vec2(-axis.y,axis.x)));
		// Bow curls out into two narrow white shoulders along the hull.
		float shoulder = hull.z * (.1 + .48 * smoothstep(0., .34*size_m, aft));
		float bow = 1. - smoothstep(.03, .22, abs(side - shoulder) / hull.z);
		bow *= smoothstep(-.04, .08, aft/size_m) * (1. - smoothstep(.28, 1., aft/size_m)) * hull.w;
		float best = 1e8;
		float along = 0.;
		float tail = 0.;
		for (int j = 1; j <= int(data.w); j++) {
			vec4 b = wake_points[start+j];
			vec2 delta = b.xy - a.xy;
			vec2 rel = p - a.xy;
			float t = clamp(dot(rel,delta) * b.w, 0., 1.);
			vec2 off = rel - delta*t;
			float d2 = dot(off,off);
			if (d2 < best) {
				along = mix(a.z,b.z,t);
				best = d2;
			}
			tail = b.z;
			a = b;
		}
		// Kelvin half-angle ~19.5 degrees. Broaden and break the crests
		// with distance, leaving a narrower turbulent streak on centre.
		float across = sqrt(best);
		float age = along * data.z;
		float ridge = .38*data.x + .354*along;
		float band = .28*data.x + .065*along;
		float arms = 1. - smoothstep(.1,1.,abs(across-ridge)/band);
		float wash = 1. - smoothstep(.05,.48,across/(data.x + .26*along));
		float start_fade = smoothstep(-.24, .14, (aft-size_m+along)/data.x);
		float fade = (1. - smoothstep(.18,1.,age)) * smoothstep(0.,min(data.x,tail+.001),tail-along);
		float froth = max(arms, wash*(1.38-age)) * fade * start_fade;
		result = max(result, data.y * max(bow, froth));
	}
	float cells = abs(noise_wave.x + noise_wave.y);
	return clamp(result * (.57 + .52*smoothstep(.13,1.3,cells)), 0., .98);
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
	float detail_mask = medium_wave*(1.-smoothstep(.014,.055,footprint));
	vec2 drift = coarse*sin(golden*p * 2.3 + clock * 1.7 + sin(p.yx * 1.4 - clock));
	vec2 chop = vec2(0.);
	vec2 fine = vec2(0.);
	if (detail >= 2) chop = medium_wave*sin(p.yx * 6.7 - clock * 3.2 + drift * 1.8);
	if (detail >= 3) fine = detail_mask*sin(golden*p * 16. + p.yx * 7. + clock * vec2(4., -5.) + chop);
	vec2 ripple = drift + .53 * chop + .34 * fine;
	if (detail >= 4) ripple += .15 * detail_mask*(1.-smoothstep(.008,.03,footprint))*sin(p.yx * 37. + fine + clock * 5.);
	vec2 g = slope*lod_factor + ripple*(.033+.004*length(coast_weather.xy));
	g += coast_weather.xy*.006*medium_wave*chop.x;
	vec3 ring = rain_ring(pos.xz,dist,coast_rain.z);
	g += ring.xy;
	float wake = 0.;
	if (FRONT_FACING && wake_count > 0) {
		wake = ship_foam(pos.xz + .13*ripple, ripple);
		g += .12 * wake * ripple;
	}
	vec3 n = normalize(vec3(-g.x, 1., -g.y));
	vec3 v = normalize(CAMERA_POSITION_WORLD - pos);
	float mu = abs(dot(n, v));
	vec3 sun = normalize(sun_dir);
	float crest = smoothstep(.048, .145, compression);
	if (FRONT_FACING) {
		// Depth of the first opaque object along this ray, including hulls and piers.
		float gap = max(0., view_depth(SCREEN_UV, INV_PROJECTION_MATRIX) + VERTEX.z);
		float clearance = gap * dist / max(.01, -VERTEX.z);
		float path = min(max(0., depth_m) / max(.32, mu), clearance);
		float absorption = mix(.04, .26, smoothstep(0., clear_depth, path));
		absorption += .74 * smoothstep(clear_depth, opaque_depth, path);
		vec3 sea = mix(vec3(.014,.79,.78), vec3(.004,.092,.74), smoothstep(.45, 6., depth_m));
		vec3 reflected = reflect(-v,n);
		float fresnel = .025 + .88 * pow(max(0., 1. - mu), 5.);
		vec3 reflection = mix(air_horizon, air_zenith, sqrt(max(0., reflected.y)));
		reflection += air_glow * pow(max(0.,dot(reflected,day_dir)),5.);
		float shine = max(dot(reflected, sun), 0.);
		float glitter = 4.8 * pow(shine, 560.) + .32 * pow(shine, 48.);
		float scatter = crest * pow(max(dot(-v, sun), 0.), 2.);
		vec3 color = water_light * (sea + vec3(.045,.65,.48) * scatter);
		color = mix(color, reflection, fresnel) + solar * glitter;
		float foam = 0.;
		if (foam_amount > 0.) {
			float shore = 1. - smoothstep(.02, .92, abs(depth_m));
			// Narrow bright rim at the hull or limb, broken fringe farther out.
			float contact = 1. - smoothstep(.045, .36 + .07*drift.x, clearance);
			float fringe = max(shore, contact);
			float wash = sin(depth_m*10. - clock*2.6 + drift.x + .5*chop.y);
			float cells = ripple.x + ripple.y + .45*fine.x;
			float lace = 1. - smoothstep(.07, .56, abs(cells));
			float breaking = crest * (.31 + .48*lace + .21*smoothstep(.1,1.,cells));
			float edge = fringe * (.35 + .31*lace + .27*smoothstep(-.2,.95,wash));
			edge = max(edge,.68*contact*contact);
			foam = clamp(foam_amount * (lod_factor*(edge + breaking) + .18*ring.z), 0., .96);
			color = mix(color, vec3(.91,.99,1.)*water_light, foam);
		}
		color = mix(color, vec3(.91,.99,1.)*water_light, wake);
		foam = max(foam, wake);
		float opacity = clamp(absorption + fresnel + foam + solar.g*glitter, .04, 1.);
		if (refraction_strength > 0. && opacity < 1. && lod_factor > 0.) {
			// One offset tap. Reject foreground silhouettes and fade at screen edges.
			vec2 edge_uv = min(SCREEN_UV, 1. - SCREEN_UV);
			float weight = smoothstep(0., .04, min(edge_uv.x,edge_uv.y)) * smoothstep(0., .7, path);
			vec2 bend = (mat3(VIEW_MATRIX) * vec3(g.x,0.,g.y)).xy;
			vec2 uv = SCREEN_UV + bend * (.056 * refraction_strength * weight * lod_factor);
			if (view_depth(uv, INV_PROJECTION_MATRIX) + VERTEX.z > .01) {
				vec3 bottom = textureLod(scene_color, uv, 0.).rgb;
				color = mix(bottom, color, opacity);
				opacity = 1.;
			}
		}
		float blend = max(smoothstep(1080.,1410.,radius), smoothstep(65.,350.,dist)*smoothstep(1.,6.,depth_m));
		color = mix(color,air_horizon,marine_fog(dist));
		ALBEDO = mix(color,offshore(pos,CAMERA_POSITION_WORLD),blend);
		ALPHA = mix(opacity,1.,blend);
	}
	if (!FRONT_FACING) {
		float window = smoothstep(snell_cos-tir_width,snell_cos+tir_width,mu);
		vec3 ray = refract_below ? refract(-v,-n,1.333) : -v;
		vec3 air = mix(air_horizon,air_zenith,sqrt(max(0.,ray.y)));
		air += water_light * vec3(.09,.29,.38);
		if (refract_below && window > 0. && lod_factor > 0.) {
			// Pull sky and silhouettes towards the centre of Snell's window.
			// Reject offsets onto a nearer submerged object or outside the frame.
			vec2 bend = (mat3(VIEW_MATRIX)*(ray+v)).xy;
			vec2 edge = min(SCREEN_UV,1.-SCREEN_UV);
			vec2 uv = SCREEN_UV + bend*.29*smoothstep(0.,.15,min(edge.x,edge.y))*lod_factor;
			if (view_depth(uv,INV_PROJECTION_MATRIX)+VERTEX.z > .01) {
				air = mix(air,textureLod(scene_color,uv,0.).rgb,.48);
			}
		}
		float alignment = max(0.,dot(ray,sun));
		air += solar*(3.5*pow(alignment,460.)+.74*pow(alignment,10.));
		float glint = pow(max(0.,dot(reflect(-v,n),-sun)),36.);
		float rim = 4.*window*(1.-window);
		vec3 tir = mix(vec3(.004,.061,.28),vec3(.045,.47,.82),.18+.52*crest+.24*abs(ripple.x));
		tir += vec3(.51,.91,1.)*(glint+.41*rim);
		vec3 underside = mix(tir*water_light,air,window);
		float transmission = exp(-dist*underwater_density);
		ALBEDO = mix(underwater_blue,underside,transmission);
		ALPHA = 1. - .08*window*transmission;
	}
}
