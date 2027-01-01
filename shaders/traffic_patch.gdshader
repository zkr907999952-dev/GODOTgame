shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
global uniform vec4 street_finish;
uniform vec3 beam_color = vec3(1.0, 0.95, 0.8);
varying float power;

void vertex() {
	power = INSTANCE_CUSTOM.r;
}

void fragment() {
	float d = 1.0 - UV.y;
	float across = abs(UV.x - 0.5);
	float edge = 1.0 - smoothstep(0.06, 0.19 + 0.31*d, across);
	ALBEDO = beam_color;
	float tracks = 1. - smoothstep(.012, .095, abs(across - .105));
	ALPHA = power * (.38 + street_finish.z * tracks * .6) * edge * smoothstep(0.0, 0.08, d) * (1.0 - smoothstep(0.15, 1.0, d));
}
