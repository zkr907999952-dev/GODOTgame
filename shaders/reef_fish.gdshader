shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/reef_light.gdshaderinc"
uniform float swim_time;
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;

void vertex() {
	float s = clamp(VERTEX.z + 0.5, 0.0, 1.0);
	float phase = INSTANCE_CUSTOM.x + swim_time * 6.2831853 * (1.2 + 3.6 * INSTANCE_CUSTOM.y);
	float bend = 0.12 * INSTANCE_CUSTOM.z * s * s;
	VERTEX.x += bend * sin(phase - 5.0 * s);
	NORMAL.z -= NORMAL.x * INSTANCE_CUSTOM.z * 0.12 * s *
		(2.0 * sin(phase - 5.0 * s) - 5.0 * s * cos(phase - 5.0 * s));
	NORMAL = normalize(NORMAL);
	COLOR.rgb = vec3(INSTANCE_CUSTOM.w);
}

void fragment() {
	vec4 scales = texture(atlas, UV);
	ALBEDO = scales.rgb * COLOR.rgb;
	ALPHA = scales.a;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ROUGHNESS = 0.52;
	EMISSION = vec3(0.);
	reef_light((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,length(VERTEX),ALBEDO,EMISSION);
}
