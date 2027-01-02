shader_type spatial;
#include "res://shaders/beach_sand.gdshaderinc"
#include "res://shaders/underwater_caustics.gdshaderinc"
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
	float depth = sea_level+tide_offset-p.y;
	float exposed = (1.-smoothstep(.0,.45,depth))*smoothstep(.0,.25,CAMERA_POSITION_WORLD.y-sea_level-tide_offset);
	ALBEDO = mix(OUTPUT_IS_SRGB ? sqrt(sand) : sand,beach_albedo(sand,OUTPUT_IS_SRGB),exposed);
	float rough = .89;
	if (city_surface_pbr > .5) {
		vec2 uv = p.xz*.31;
		vec2 slope = texture(sand_normal,uv).rg*2.-1.;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX)*vec3(slope.x,0.,-slope.y)*.78);
		float grain = texture(sand_roughness,uv).r;
		ALBEDO *= 1.+exposed*.26*(grain-.89);
		rough = clamp(grain,.84,.94);
	}
	float wet = 1.-smoothstep(swash_high_water-.12,swash_high_water+.17,p.y);
	ALBEDO *= 1.-.34*wet;
	ROUGHNESS = mix(rough,.18+.17*exposed,wet);
	SPECULAR = mix(.18,.78-.47*exposed,wet);
	float light = caustic_light(p.xz,depth,length(fwidth(p.xz)),clock,caustics_strength,detail);
	EMISSION = coast_water * (vec3(.62,.88,.8)*light + smoothstep(-.1,.6,depth)*ALBEDO*vec3(.13,.28,.44));
}
