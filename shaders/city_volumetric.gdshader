shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

uniform float power = 0.;
uniform float progress = 0.;
varying vec3 shaft_color;
varying float drop;

void vertex() {
	drop = .5 - VERTEX.y;
	float dist = distance(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz);
	float fade = smoothstep(2.5, 6., dist) * (1. - smoothstep(95., 140., dist));
	float delay = .3 * INSTANCE_CUSTOM.r;
	float level = fade * power * smoothstep(delay, delay + .7, progress);
	shaft_color = mix(vec3(1., .66, .34), vec3(.58, .75, 1.), INSTANCE_CUSTOM.g) * level;
	if (level <= 0.) {
		VERTEX = vec3(0.);
	}
}

void fragment() {
	float edge = pow(abs(dot(NORMAL, VIEW)), 1.6);
	float falloff = smoothstep(0., .09, drop) * (1. - smoothstep(.12, 1., drop));
	ALBEDO = shaft_color;
	ALPHA = .055 * edge * falloff;
}
