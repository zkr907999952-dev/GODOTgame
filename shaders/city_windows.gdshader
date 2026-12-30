shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled;

// First 16 groups stay until dawn. The other 16 retire after midnight.
uniform float levels[32];
varying vec3 glow;

void vertex() {
	float d = length(MODELVIEW_MATRIX[3].xyz);
	float intensity = levels[int(round(INSTANCE_CUSTOM.r * 31.0))];
	vec3 tint = mix(vec3(1.0, 0.63, 0.32), vec3(0.65, 0.84, 1.0), INSTANCE_CUSTOM.g);
	glow = tint * intensity * (1.0 - smoothstep(620.0, 800.0, d));
}

void fragment() {
	ALBEDO = glow;
	ALPHA = 1.0;
}
