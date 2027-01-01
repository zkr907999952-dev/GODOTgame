shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
varying float power;

void vertex() {
	power = INSTANCE_CUSTOM.r;
}

void fragment() {
	float d = 1.0 - UV.y;
	float across = abs(UV.x - 0.5);
	float edge = 1.0 - smoothstep(0.06, 0.19 + 0.31*d, across);
	ALBEDO = vec3(1.0, 0.95, 0.8);
	ALPHA = power * 0.38 * edge * smoothstep(0.0, 0.08, d) * (1.0 - smoothstep(0.15, 1.0, d));
}
