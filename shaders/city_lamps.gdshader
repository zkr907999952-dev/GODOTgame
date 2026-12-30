shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled;

uniform bool pool = false;
uniform float power = 0.0;
uniform float progress = 0.0;
varying float intensity;

void vertex() {
	float delay = INSTANCE_CUSTOM.r * 0.3;
	// Fade each instance before Godot culls its entire 64 m chunk.
	float range_end = pool ? 90.0 : 800.0;
	float d = length(MODELVIEW_MATRIX[3].xyz);
	float fade = 1.0 - smoothstep(range_end * 0.78, range_end, d);
	intensity = power * smoothstep(delay, delay + 0.7, progress) * fade;
}

void fragment() {
	vec2 offset = UV * 2.0 - 1.0;
	float falloff = max(0.0, 1.0 - dot(offset, offset));
	ALBEDO = vec3(1.0, 0.71, 0.40) * intensity * (pool ? 0.26 * falloff * falloff : 3.2);
	ALPHA = 1.0;
}
