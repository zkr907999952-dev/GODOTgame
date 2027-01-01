shader_type spatial;
global uniform float city_surface_pbr;
uniform sampler2D sand_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_roughness : filter_linear_mipmap, repeat_enable;
uniform float clock;
uniform float caustics_strength = 1.;
uniform int detail = 3;
uniform float sea_level = -4.6;
uniform float tide_offset;
uniform float swash_high_water = -4.6;
varying vec3 p;
uniform vec3 sand = vec3(.534,.44,.296);
void vertex(){p = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
global uniform vec3 coast_water;
void fragment(){
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(sand) : sand;
	float rough = .89;
	if (city_surface_pbr > .5) {
		vec2 uv = p.xz*.31;
		vec2 slope = texture(sand_normal,uv).rg*2.-1.;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX)*vec3(slope.x,0.,-slope.y)*.78);
		rough = clamp(texture(sand_roughness,uv).r,.84,.94);
	}
	float depth = sea_level+tide_offset-p.y;
	float wet = 1.-smoothstep(swash_high_water-.12,swash_high_water+.17,p.y);
	ALBEDO *= 1.-.34*wet;
	ROUGHNESS = mix(rough,.18,wet);
	SPECULAR = mix(.18,.78,wet);
	float light = 0.;
	float footprint = length(fwidth(p.xz));
	float shallows = smoothstep(.03,.45,depth) * (1.-smoothstep(2.,5.8,depth));
	if (caustics_strength > 0. && shallows > 0. && footprint < .25) {
		// Warped, intersecting wave fronts projected in world space onto the bed.
		vec2 q = p.xz + .28*sin(p.zx*2.2+clock*vec2(.61,-.75));
		if (detail >= 3) q += .105*sin(q.yx*4.6-clock*.91);
		float bands = sin(q.x*4.+clock)+sin(q.y*4.4-clock*.81)+.65*sin(dot(q,vec2(4.,2.))+clock);
		if (detail >= 4) bands += .32*sin(dot(q,vec2(-6.,7.))-clock*1.25);
		light = 1.-smoothstep(.025,.24+footprint,abs(bands));
		light *= shallows * caustics_strength * (1.-smoothstep(.045,.25,footprint));
	}
	EMISSION = coast_water * (vec3(.62,.88,.8)*light + smoothstep(-.1,.6,depth)*ALBEDO*vec3(.13,.28,.44));
}
