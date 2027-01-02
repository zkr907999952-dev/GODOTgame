shader_type spatial;
render_mode depth_draw_always, cull_disabled, unshaded, fog_disabled;
#include "res://shaders/coast_rain.gdshaderinc"
#include "res://shaders/ocean_common.gdshaderinc"
uniform float snell_cos = .661;
uniform float tir_width = .035;
uniform float lod_distance = 220.;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_color : hint_screen_texture, filter_linear, repeat_disable;
uniform float refraction_strength = 1.;
uniform bool refract_below = true;
uniform float clear_depth = .6;
uniform float opaque_depth = 12.;
uniform float foam_amount = 1.;
uniform sampler2D foam_tex : filter_linear_mipmap, repeat_enable;
uniform int detail = 3;
varying vec3 pos;
varying float compression;
varying highp float depth_m;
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
uniform float runup_height;
uniform bool contact_foam = true;
uniform float foam_width = .45;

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
	highp float depth = sea_level + tide_offset - VERTEX.y;
	float edge_gain = 1.-smoothstep(1050.,1340.,distance(p,basin_center));
	float swash = edge_gain*runup_height*sin(.93*clock+.85*depth)*(1.-smoothstep(runup_height,shore_depth,abs(depth)));
	float fade_depth = amplitude * smoothstep(0.,shore_depth,depth)*edge_gain;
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
	highp float raw = textureLod(scene_depth, uv, 0.).r;
	highp vec4 hit = inv_projection * vec4(uv * 2. - 1., mix(CLIP_SPACE_FAR, 1., raw), 1.);
	return -hit.z / max(hit.w, .00001);
}

// World XZ on the displaced surface. Only pixels inside a ship's swept
// bounds search its polyline. Each sample stores XZ, arc length and 1/ds².
uniform int wake_count = 0;
uniform vec4 wake_bounds[4];
uniform vec4 wake_hulls[4];
uniform vec4 wake_data[4];
uniform vec4 wake_points[48];

float ship_foam(vec2 p, float eddy) {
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
		float ridge = .38*data.x + .354*along + eddy*(.14*data.x+.037*along);
		float band = .28*data.x + .065*along;
		float arms = 1. - smoothstep(.1,1.,abs(across-ridge)/band);
		float wash = 1. - smoothstep(.05,.48,across/(data.x + .26*along));
		float start_fade = smoothstep(-.24, .14, (aft-size_m+along)/data.x);
		float fade = (1. - smoothstep(.18,1.,age)) * smoothstep(0.,min(data.x,tail+.001),tail-along);
		float froth = max(arms, wash*(1.38-age)) * fade * start_fade;
		result = max(result, data.y * max(bow, froth));
	}
	return clamp(result, 0., 1.);
}

vec3 froth_pattern(vec2 p, float footprint, vec2 ripple) {
	vec2 uv = p/4.6 + clock*vec2(-.029,.012) + .013*ripple;
	float lod = log2(max(1.,footprint*111.));
	vec3 foam = textureLod(foam_tex,uv,lod).rgb;
	if(detail >= 3) {
		vec3 bubbles = textureLod(foam_tex,golden*uv*2.27+clock*.043,lod+1.18).rgb;
		foam.r = max(foam.r,bubbles.r*.66);
		foam.g += .36*(bubbles.g-.5);
		foam.b = bubbles.b;
	}
	return foam;
}

void fragment() {
	float radius = distance(pos.xz,basin_center);
	if(radius>=1440.) discard;
	highp float dist = distance(pos,CAMERA_POSITION_WORLD);
	float lod_factor = 1.-smoothstep(20.,lod_distance,max(dist,abs(CAMERA_POSITION_WORLD.y)*1.6));
	float footprint = length(fwidth(pos.xz));
	float edge_mix = smoothstep(1340.,1430.,radius);
	float far_depth = mix(depth_m,160.,edge_mix);
	float blend = max(edge_mix,smoothstep(65.,350.,dist)*smoothstep(1.,max(6.,opaque_depth),depth_m));
	if (edge_mix >= 1. && (submerged || !FRONT_FACING || CAMERA_POSITION_WORLD.y < sea_level+tide_offset)) {
		ALBEDO = outer_below(pos,CAMERA_POSITION_WORLD);
		ALPHA = 1.;
	} else if (FRONT_FACING && blend >= 1.) {
		ALBEDO = offshore(pos,CAMERA_POSITION_WORLD,far_depth,footprint);
		ALPHA = 1.;
	} else if (!FRONT_FACING && dist*underwater_density > 7.) {
		ALBEDO = underwater_blue;
		ALPHA = 1.;
	} else {
		vec2 ripple = vec2(0.);
		if(lod_factor>0. && normal_strength>0.) {
			vec2 drift = clock*(vec2(.033,-.024)+coast_weather.xy*.002);
			ripple = sea_slope(pos.xz/9.6-drift,footprint/9.6);
			if(detail >= 2) {
				vec2 fine = sea_slope(golden*pos.xz/2.65+drift.yx*1.84,footprint/2.65);
				ripple += .62*(fine*golden);
			}
			if(detail >= 4) {
				ripple += .26*sea_slope(pos.zx/.92+drift*3.17,footprint/.92).yx;
			}
		}
		vec2 g = lod_factor*(slope-ripple*(.145+.009*length(coast_weather.xy)));
		vec3 ring = rain_ring(pos.xz,dist,coast_rain.z);
		g += ring.xy;
		float wake = 0.;
		vec3 froth = vec3(0.,.5,0.);
		if (FRONT_FACING && !submerged && lod_factor>0. && (foam_amount>0. || wake_count>0)) {
			froth = froth_pattern(pos.xz,footprint,ripple);
			if (wake_count > 0) {
				wake = ship_foam(pos.xz+.29*ripple,froth.g-.5);
				float aerated = smoothstep(.23,.85,froth.g+.26*wake);
				wake *= lod_factor*(.24+.44*aerated+.32*froth.r);
				g += .21*wake*ripple;
			}
		}
		vec3 n = normalize(vec3(-g.x, 1., -g.y));
		vec3 v = normalize(CAMERA_POSITION_WORLD - pos);
		float mu = abs(dot(n, v));
		vec3 sun = normalize(sun_dir);
		float crest = smoothstep(.048, .145, compression);
		if (FRONT_FACING) {
			// Depth of the first opaque object along this ray, including hulls and piers.
			highp float gap = max(0., view_depth(SCREEN_UV, INV_PROJECTION_MATRIX) + VERTEX.z);
			highp float clearance = gap * dist / max(.01, -VERTEX.z);
			highp float path = min(max(0., depth_m) / max(.32, mu), clearance);
			highp float absorption = mix(.04, .26, smoothstep(0., clear_depth, path));
			absorption += .74 * smoothstep(clear_depth, opaque_depth, path);
			highp vec3 sea = water_column(min(depth_m,path));
			sea += deep_light(n)*smoothstep(1.,5.,path);
			vec3 reflected = reflect(-v,n);
			float fresnel = .025 + .88 * pow(max(0., 1. - mu), 5.);
			vec3 reflection = sea_sky(reflected);
			float shine = clamp(dot(reflected,sun),0.,1.);
			// Broaden unresolved highlights while preserving the narrow solar core.
			float sharp = 1.-smoothstep(.025,.22,footprint);
			float glitter = (1.2+6.8*sharp)*pow(shine,420.+1980.*sharp)+.29*pow(shine,62.);
			float scatter = crest * pow(max(dot(-v, sun), 0.), 2.);
			vec3 color = water_light * (sea + vec3(.045,.65,.48) * scatter);
			color = mix(color, reflection, fresnel) + solar * glitter;
			float foam = 0.;
			if (!submerged && foam_amount > 0. && lod_factor > 0.) {
				float eddy = froth.g-.5;
				// Depth is measured vertically, clearance along the view ray.
				// Reuse the unperturbed absorption tap before refraction.
				float shore = 1.-smoothstep(.006,.16+.13*eddy,abs(depth_m));
				float contact = contact_foam ? 1.-smoothstep(.01,foam_width*(1.+.45*eddy),clearance) : 0.;
				float fringe = max(shore,contact);
				float lace = smoothstep(.18,.83,.78*froth.r+.22*froth.b);
				float wash = smoothstep(.39,.79,froth.g+.12*fringe);
				float edge = fringe*(.035+.82*lace+.09*wash)*(.56+.44*wash);
				edge = max(edge, contact*(.52+.38*lace));
				// Phase travels toward shallower water with the swash.
				float zone = 1.-smoothstep(.58,1.,abs(depth_m)/shore_depth);
				float phase = .93*clock+.85*depth_m+.35*eddy;
				float bands = smoothstep(.6,.99,sin(phase));
				if (detail >= 2) bands = max(bands,.67*smoothstep(.74,.99,sin(2.*phase+eddy)));
				if (detail >= 4) bands = max(bands,.43*smoothstep(.82,1.,sin(3.*phase+froth.b)));
				edge += .68*zone*bands*(.19+.56*lace+.16*wash);
				edge *= 1.-smoothstep(12.,85.,dist);
				float lip = smoothstep(.043,.117,compression+.026*eddy);
				float breaking = lip*(1.-.75*smoothstep(18.,110.,dist))*(.10+.49*lace+.31*smoothstep(.26,.76,froth.g+crest*.25));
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
			color = mix(color,air_horizon,marine_fog(dist));
			if (blend > 0.) color = mix(color,offshore(pos,CAMERA_POSITION_WORLD,far_depth,footprint),blend);
			ALBEDO = color;
			ALPHA = mix(opacity,1.,max(blend,smoothstep(35.,100.,dist)));
		}
		if (!FRONT_FACING) {
			float window = smoothstep(snell_cos-tir_width,snell_cos+tir_width,mu);
			vec3 ray = refract_below ? refract(-v,-n,1.333) : -v;
			vec3 air = vec3(0.);
			if (window > 0.) {
				air = sea_sky(ray);
				air += water_light * vec3(.15,.38,.48);
				if (refract_below && window > 0. && lod_factor > 0. && dist < 60.) {
					// Pull sky and silhouettes towards the centre of Snell's window.
					// Reject offsets onto a nearer submerged object or outside the frame.
					vec2 bend = (mat3(VIEW_MATRIX)*(ray+v)).xy;
					vec2 edge = min(SCREEN_UV,1.-SCREEN_UV);
					vec2 uv = SCREEN_UV + bend*.29*(1.-smoothstep(35.,60.,dist))*smoothstep(0.,.15,min(edge.x,edge.y))*lod_factor;
					if (view_depth(uv,INV_PROJECTION_MATRIX)+VERTEX.z > .01) {
						air = mix(air,textureLod(scene_color,uv,0.).rgb,.48);
					}
				}
				float alignment = max(0.,dot(ray,sun));
				air += solar*(3.5*pow(alignment,460.)+.74*pow(alignment,10.));
			}
			vec3 mirror = reflect(-v,n);
			float glint = pow(clamp(dot(mirror,-sun),0.,1.),48.);
			float rim = 4.*window*(1.-window);
			vec3 tir = mix(vec3(.002,.036,.14),vec3(.063,.42,.74),clamp(.87+mirror.y+.23*crest+.17*ripple.x,0.,1.));
			tir += vec3(.51,.91,1.)*(glint+.58*rim);
			vec3 underside = mix(tir*water_light,air,window);
			float transmission = exp(-dist*underwater_density);
			ALBEDO = mix(underwater_blue,underside,transmission);
			ALPHA = 1. - .08*window*transmission;
			if (edge_mix > 0.) {
				ALBEDO = mix(ALBEDO,outer_below(pos,CAMERA_POSITION_WORLD),edge_mix);
				ALPHA = mix(ALPHA,1.,edge_mix);
			}
		}
	}
}
