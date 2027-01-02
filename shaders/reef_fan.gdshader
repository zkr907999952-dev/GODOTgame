shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/reef_light.gdshaderinc"
uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform float sway;
void vertex() {
	float phase = TIME*1.38 + MODEL_MATRIX[3].x*.63 + MODEL_MATRIX[3].z*.42;
	VERTEX.z += sin(phase)*pow(max(VERTEX.y,0.),2.)*.02*sway;
}
void fragment() {
	vec3 fan = texture(atlas,vec2(.505,.005)+UV*.49).rgb;
	ALPHA = 1.-fan.g;
	ALPHA_SCISSOR_THRESHOLD = .23;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	ALBEDO = vec3(max(.52,fan.r),.032,.019);
	EMISSION = ALBEDO*.12;
	ROUGHNESS = .84;
	reef_light((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,length(VERTEX),ALBEDO,EMISSION);
}
