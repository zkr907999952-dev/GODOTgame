shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/reef_light.gdshaderinc"
uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform sampler2D arms : source_color, filter_linear_mipmap;
uniform int kind;
uniform float sway;
varying float variant_id;

void vertex() {
	variant_id = INSTANCE_CUSTOM.r;
	float tip = max(0.,VERTEX.y);
	float bend = kind == 0 ? .24 : (kind == 4 ? .2 : (kind == 5 ? .04 : 0.));
	float phase = TIME*1.38 + MODEL_MATRIX[3].x*.63 + MODEL_MATRIX[3].z*.42;
	VERTEX.x += sin(phase)*tip*tip*bend*sway;
}

void fragment() {
	vec2 tile = mix(vec2(.016),vec2(.984),UV);
	vec3 color;
	if (kind == 0) {
		color = texture(arms,vec2(.28)+tile*.44).rgb;
		color *= mix(vec3(1.,.54,.29),vec3(1.,.96,.83),1.-UV.y);
	} else if (kind == 1) {
		color = texture(atlas,.5*(tile+vec2(step(.65,variant_id),1.))).rgb;
		if (variant_id>.32 && variant_id<.65) { color = color.rrg*vec3(1.,.23,1.6); }
		color = mix(color,vec3(1.,.76,.59),.58*smoothstep(.78,1.,1.-UV.y));
	} else if (kind == 2) {
		color = texture(atlas,.5*tile).rgb;
		color *= mix(vec3(.67,1.,.85),vec3(1.2,.84,.62),variant_id);
	} else {
		color = mix(vec3(.022,.095,.048),vec3(.38,.57,.12),1.-UV.y);
		color *= .8+.2*sin(UV.x*30.);
	}
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	ALBEDO = color;
	EMISSION = color*.11;
	ROUGHNESS = .74;
	reef_light((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,length(VERTEX),ALBEDO,EMISSION);
}
