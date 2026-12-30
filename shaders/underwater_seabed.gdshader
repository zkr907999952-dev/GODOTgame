shader_type spatial;
global uniform float city_surface_pbr;
uniform sampler2D sand_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_roughness : filter_linear_mipmap, repeat_enable;
uniform float clock;
uniform float sea_level = -4.6;
uniform float tide_offset;
uniform float swash_high_water = -4.6;
varying vec3 p;
uniform vec3 sand = vec3(.534,.44,.296);
void vertex(){p = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
global uniform vec3 coast_water;
void fragment(){
	vec2 q = p.xz + .3*sin(p.zx*2.+clock*.7);
	float bands = sin(q.x*3.+clock)+sin(q.y*3.4-clock*.81)+.6*sin(dot(q,vec2(4.,2.))+clock);
	float light = 1.-smoothstep(.0,.16,abs(bands));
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
	EMISSION = coast_water*smoothstep(-.1,.6,depth) * (vec3(.32,.63,.82)*light + ALBEDO*vec3(.13,.28,.44));
}
