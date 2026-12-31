shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled;

uniform float pool_gain = 1.;
uniform bool pool = false;
uniform float power = 0.0;
uniform float progress = 0.0;
uniform float sight = 3400.0;
uniform float range_end = 800.0;
uniform float wetness = 0.0;
uniform float snow = 0.0;
uniform float closing = 0.0;
varying float intensity;
varying vec3 reflection;

void vertex() {
	float delay = INSTANCE_CUSTOM.r * 0.3;
	// Fade each instance before Godot culls its entire 64 m chunk.
	if (pool) {
		float rain = wetness * (1.0 - snow);
		VERTEX.xz *= vec2(1.0, 1.0 + 0.55 * rain) * (1.0 + 0.45 * snow);
		float neon = INSTANCE_CUSTOM.g * (1.0 - INSTANCE_CUSTOM.a * closing);
		vec3 tint = mix(vec3(1.0, 0.24, 0.45), vec3(0.24, 0.65, 1.0), INSTANCE_CUSTOM.b);
		reflection = rain * mix(vec3(1.0, 0.71, 0.40), tint, neon);
	} else {
		reflection = vec3(0.0);
	}
	float d = length(MODELVIEW_MATRIX[3].xyz);
	float fade = 1.0 - smoothstep(range_end * 0.78, range_end, d);
	if (!pool) {
		fade *= 1.0 - smoothstep(sight * 0.4, sight, d);
	}
	intensity = power * (pool ? pool_gain : 1.) * smoothstep(delay, delay + 0.7, progress) * fade;
}

void fragment() {
	vec2 offset = UV * 2.0 - 1.0;
	float falloff = max(0.0, 1.0 - dot(offset, offset));
	ALBEDO = vec3(1.0, 0.71, 0.40) * intensity * (pool ? 0.26 * falloff * falloff : 3.2);
	if (pool) {
		float streak = max(0.0, 1.0 - dot(offset * vec2(5.0, 1.0), offset * vec2(5.0, 1.0)));
		ALBEDO *= 1.0 - 0.38 * snow;
		ALBEDO += reflection * intensity * (0.52 * streak * streak);
	}
	ALPHA = 1.0;
}
