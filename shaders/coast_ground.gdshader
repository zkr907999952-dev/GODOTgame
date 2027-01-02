shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
global uniform vec4 street_finish;
#include "res://shaders/coast_rain.gdshaderinc"
#include "res://shaders/beach_sand.gdshaderinc"

global uniform vec4 coast_weather;
global uniform vec3 coast_horizon;
global uniform vec3 coast_zenith;

global uniform float city_terrain_detail;
global uniform float city_surface_pbr;
global uniform float city_ao_strength;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool city_atlas;
uniform vec4 tint : source_color = vec4(1.);
uniform sampler2D grass_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D asphalt_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D concrete_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D asphalt_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D concrete_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D wet_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D wet_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D frost_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D frost_roughness : filter_linear_mipmap, repeat_enable;
varying vec3 world_pos;
varying float up;

// Same world-space field as CoastWeatherFX.puddle_at.
float puddle_mask(vec2 p, float amount) {
	float h = sin(p.x*1.7 + p.y*.63) + sin(p.y*2.2 - p.x*.48) + .45*sin(p.x*4.7 + p.y*3.8);
	return smoothstep(2.45,2.75,h+amount*1.8)*smoothstep(.15,.55,amount);
}

// Value noise and analytic XZ derivatives share the same four corner hashes.
vec3 field(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	vec2 w = f*f*(3.-2.*f);
	vec4 h = fract((cell.x + vec4(0.,1.,0.,1.)) * .1031
		+ (cell.y + vec4(0.,0.,1.,1.)) * .13787);
	h *= h + 33.33;
	h = fract(h * (h + h)) * 2. - 1.;
	vec2 rows = mix(h.xz,h.yw,w.x);
	vec2 d = vec2(mix(h.y-h.x,h.w-h.z,w.y),rows.y-rows.x);
	return vec3(mix(rows.x,rows.y,w.y),d*6.*f*(1.-f));
}

vec3 fbm(vec2 p) {
	return .65 * field(p) + .35 * field(p*2.13+17.) * vec3(1.,2.13,2.13);
}

// Smooth thresholds in display space, independent of the renderer's color space.
vec4 weights(vec3 base, float height) {
	vec3 c = OUTPUT_IS_SRGB ? base : sqrt(max(base,vec3(0.)));
	float grass = smoothstep(0.,.045,min(c.g-c.r*1.04,c.g-c.b*1.06));
	float sand = smoothstep(0.,.06,min(c.r-c.b*1.12,min(c.r-.45,c.g-.38)))
		* (1.-grass) * (1.-.35*smoothstep(2.,7.,height));
	float chroma = max(c.r,max(c.g,c.b))-min(c.r,min(c.g,c.b));
	float road = (1.-smoothstep(.28,.36,dot(c,vec3(.299,.587,.114))))
		* (1.-smoothstep(.035,.12,chroma)) * (1.-grass-sand);
	return vec4(grass,sand,road,1.-grass-sand-road);
}

void vertex() {
	up = smoothstep(.75,.95,NORMAL.y);
	// Only indexed terrain interiors carry a relief weight. Repair rims and
	// the independently authored edges they meet stay at matching heights.
	if (city_terrain_detail > .0 && CUSTOM0.x > .0) {
		vec4 m = weights(textureLod(atlas,UV,1.).rgb*tint.rgb,VERTEX.y);
		float fade = smoothstep(.02,.48,VERTEX.y) * smoothstep(.4,.95,m.x+m.y);
		VERTEX.y += .06 * city_terrain_detail * CUSTOM0.x * up * fade * fbm(VERTEX.xz*.105).x;
	}
	world_pos = VERTEX;
}

vec3 tile_data(sampler2D normals, sampler2D rough, vec2 p) {
	return vec3(texture(normals,p).rg*2.-1.,texture(rough,p).r);
}

void fragment() {
	vec3 base = texture(atlas,UV).rgb*tint.rgb;
	// The first duplicated grass UV edge is at -0.35 m, before the
	// grass/sand split at -1.8 m. Finish blending above both edges.
	float bank = up*(1.-smoothstep(-.34,.0,world_pos.y));
	vec3 beach = beach_albedo(vec3(.534,.44,.296), OUTPUT_IS_SRGB);
	base = mix(base,beach,bank);
	vec4 m = mix(weights(base,world_pos.y),vec4(0.,1.,0.,0.),bank);
	vec2 p = world_pos.xz;
	float organic = up*(m.x+m.y);
	vec3 relief = vec3(0.);
	if (city_terrain_detail + city_ao_strength > .0) {
		relief = fbm(p*.38);
	}
	vec2 slope = relief.yz * vec2(-.035,.035) * organic * city_terrain_detail;
	float rough = dot(m,vec4(.94,.89,.81,.84));
	if (city_surface_pbr > .5) {
		vec3 grass = tile_data(grass_normal,grass_roughness,p*.72);
		vec3 sand = tile_data(sand_normal,sand_roughness,p*.31);
		vec3 road = tile_data(asphalt_normal,asphalt_roughness,p*.41);
		vec3 slab = tile_data(concrete_normal,concrete_roughness,p*.29);
		grass.z = clamp(grass.z,.90,.98);
		sand.z = clamp(sand.z,.84,.94);
		vec3 detail = grass*m.x + sand*m.y + road*m.z + slab*m.w;
		slope += detail.xy * up * .78;
		rough = mix(rough,detail.z,up);
	}
	float film = 0.;
	float pool_amount = coast_rain.x;
	if (city_atlas && UV.y > .5 && up > .95) {
		if (UV.x > .75 && street_finish.x > .0) {
			float near_road = 1. - smoothstep(38.,65.,length(VERTEX));
			film = street_finish.x * near_road;
			pool_amount = max(pool_amount,street_finish.y);
		} else if (street_finish.w > .0 && UV.x > .5 && UV.x < .75 && length(VERTEX) < 34.) {
			// Staggered sandstone courses and pale precast edging.
			bool curb = UV.x < .521;
			vec2 q = p * (curb ? vec2(1.) : vec2(1.65,2.5));
			q.x += .5 * mod(floor(q.y),2.);
			vec2 rim = abs(fract(q)-.5);
			float joint = smoothstep(.46,.499,max(rim.x,rim.y));
			float grain = fract(dot(floor(q),vec2(.318,.739)));
			base *= 1. + street_finish.w * (1.-smoothstep(12.,34.,length(VERTEX))) *
				((curb ? .26 : -.08) + .14*grain - .39*joint);
		}
	}
	float wet = max(coast_weather.z*up,film);
	float frost = coast_weather.w*up;
	float wet_r = .29;
	float frost_r = .95;
	if (city_surface_pbr > .5) {
		if (coast_weather.z > .0) {
			vec3 film = tile_data(wet_normal,wet_roughness,p*.31);
			slope = mix(slope,film.xy,wet*.75);
			wet_r = film.z;
		}
		if (coast_weather.w > .0) {
			vec3 ice = tile_data(frost_normal,frost_roughness,p*.54);
			slope = mix(slope,ice.xy,frost);
			frost_r = ice.z;
		}
	}
	if (film > coast_weather.z) {
		slope *= 1. - .68 * film;
		wet_r = .17;
	}
	float pool = 0.;
	vec3 ring = vec3(0.);
	if (pool_amount > .15 && up > .95) {
		float dist = distance(world_pos,CAMERA_POSITION_WORLD);
		if (dist < 65.) {
			pool = puddle_mask(p,pool_amount)*(1.-smoothstep(38.,65.,dist));
		}
		if (pool > .0) {
			ring = rain_ring(p,dist,coast_rain.y);
			slope = mix(slope,slope*.09+ring.xy,pool);
		}
	}
	float luma = dot(base,vec3(.299,.587,.114));
	float crevice = (1.-smoothstep(.025,.32,luma))*.12;
	float tuft = organic * (.5-.5*relief.x) * .19;
	AO = 1.-city_ao_strength*(tuft+crevice+min(.12,dot(slope,slope)));
	AO_LIGHT_AFFECT = .55;
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX)*vec3(slope.x,0.,-slope.y));
	base *= 1.+relief.x*.14*organic*city_terrain_detail;
	ALBEDO = mix(base*(1.-.34*wet),vec3(.8,.88,.96),frost*.32);
	ROUGHNESS = mix(mix(rough,wet_r,wet),frost_r,frost);
	SPECULAR = mix(mix(dot(m,vec4(.10,.18,.42,.32)),.5,wet),.22,frost);
	if (pool > .0) {
		vec3 reflected = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
		vec3 sky = mix(coast_horizon,coast_zenith,clamp(reflected.y,0.,1.));
		float grazing = 1.-clamp(dot(VIEW,NORMAL),0.,1.);
		float fresnel = .08 + .62*grazing*grazing*grazing;
		ALBEDO *= 1.-pool*(.25+fresnel);
		EMISSION = pool*sky*(fresnel+.32*ring.z);
		ROUGHNESS = mix(ROUGHNESS,.085,pool);
		SPECULAR = mix(SPECULAR,.58,pool);
	}
}
