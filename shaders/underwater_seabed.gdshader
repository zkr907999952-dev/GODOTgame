shader_type spatial;
#include "res://shaders/beach_sand.gdshaderinc"
#include "res://shaders/underwater_caustics.gdshaderinc"
global uniform float city_surface_pbr;
uniform sampler2D sand_normal : filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_roughness : filter_linear_mipmap, repeat_enable;
uniform sampler2D coast_sand : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D reef_rock : source_color, filter_linear_mipmap, repeat_enable;
uniform float clock;
uniform float caustics_strength = 1.;
uniform bool outcrop = false;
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
	vec3 n = abs(mat3(INV_VIEW_MATRIX)*NORMAL);
	float dist = distance(CAMERA_POSITION_WORLD,p);
	float span = length(fwidth(p.xz));
	float mud = smoothstep(26.,55.,depth);
	float deep = smoothstep(12.,52.,depth);
	float macro = sin(dot(p.xz,vec2(.051,.037))) * cos(dot(p.xz,vec2(-.029,.086)));
	vec3 bed = vec3(.085,.145,.17)*(1.+.19*macro);
	float rock = outcrop ? 1. : 0.;
	if (depth < 55. || outcrop) {
		float patchiness = .5+.25*sin(p.x*.48+p.z*.23)+.25*cos(p.z*.61-p.x*.17);
		if (!outcrop) rock = max(1.-smoothstep(.788,.978,n.y),smoothstep(.45,.84,patchiness)
			*smoothstep(3.,9.,depth)*(1.-smoothstep(18.,32.,depth)));
		if (rock < 1.) {
			vec2 rotated = mat2(vec2(.8,.6),vec2(-.6,.8))*p.xz;
			vec3 grain = texture(coast_sand,p.xz*.19).rgb;
			vec3 dunes = texture(coast_sand,rotated*.073).rgb;
			bed = mix(mix(grain,dunes,.43+.18*macro)*(1.+.12*macro),bed,mud);
		}
		if (rock > 0.) {
			vec3 q = p/1.8;
			vec3 stone;
			if (detail>=3 && dist<18. && n.y<.93 && depth<40.) {
				vec3 w = n*n*n*n;
				w /= max(.001,w.x+w.y+w.z);
				stone = texture(reef_rock,q.yz).rgb*w.x+texture(reef_rock,q.xz).rgb*w.y+texture(reef_rock,q.xy).rgb*w.z;
			} else {
				stone = texture(reef_rock,n.y>=max(n.x,n.z)?q.xz:(n.x>n.z?q.yz:q.xy)).rgb;
			}
			bed = mix(bed,stone,rock);
		}
	}
	ALBEDO = mix(ALBEDO,bed,smoothstep(.4,1.4,depth));
	ALBEDO *= mix(vec3(1.),vec3(.21,.42,.56),deep)*(1.-.65*smoothstep(40.,160.,depth));
	float rough = .89;
	if (city_surface_pbr > .5 && depth < 55. && dist < (detail>=3 ? 60. : 24.)) {
		vec2 uv = p.xz*.31;
		vec2 slope = texture(sand_normal,uv).rg*2.-1.;
		if (detail>=2 && dist<18. && rock<1. && depth<40.) {
			slope.x += .28*sin(25.*p.x+1.4*sin(3.*p.z)+2.*macro)*(1.-smoothstep(8.,18.,dist))
				*(1.-rock)*(1.-mud)*smoothstep(.45,1.,depth);
		}
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX)*vec3(slope.x,0.,-slope.y)*.78);
		float grain = texture(sand_roughness,uv).r;
		ALBEDO *= 1.+exposed*.26*(grain-.89);
		rough = clamp(grain,.84,.94);
	}
	float wet = 1.-smoothstep(swash_high_water-.12,swash_high_water+.17,p.y);
	ALBEDO *= 1.-.34*wet;
	ROUGHNESS = mix(mix(rough,.18+.17*exposed,wet),.92,mud*(1.-rock));
	SPECULAR = mix(.18,.78-.47*exposed,wet)*(1.-.93*deep);
	float light = 0.;
	if (caustics_strength>0. && depth<24.) light = caustic_light(p.xz,depth,span,clock,caustics_strength,detail,false);
	EMISSION = coast_water * (vec3(.62,.88,.8)*light + (1.-deep)*smoothstep(-.1,.6,depth)*ALBEDO*vec3(.13,.28,.44));
}
