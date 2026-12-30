shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled, cull_disabled;

uniform vec3 tint;
uniform float offset;
uniform float energy = 0.0;

void vertex() {
	// Put the card just outside the camera-facing side of the thin sign.
	VERTEX.z += offset * sign(dot(MODELVIEW_MATRIX[2].xyz, -MODELVIEW_MATRIX[3].xyz));
}

void fragment() {
	vec2 edge = abs(UV * 2.0 - 1.0);
	float radius = max(edge.x, edge.y);
	float halo = smoothstep(0.48, 0.8, radius) * (1.0 - smoothstep(0.8, 1.0, radius));
	ALBEDO = tint * energy * (0.24 * halo);
	ALPHA = 1.0;
}
