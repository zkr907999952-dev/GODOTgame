shader_type spatial;
render_mode cull_disabled;

uniform sampler2D base_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform float normal_scale = 1.0;
uniform vec2 iris_radii = vec2(0.21, 0.26);

void fragment() {
	vec2 p = UV - vec2(0.5);
	float iris = 1.0 - smoothstep(iris_radii.x, iris_radii.y, length(p));
	// V grows upwards. The lower lid rises towards both corners.
	float wet = (1.0 - smoothstep(0.006, 0.035, abs(UV.y - 0.295 - 0.85*p.x*p.x)))
		* (1.0 - smoothstep(0.24, 0.36, abs(p.x)));
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = texture(base_tex, UV).rgb;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	AO = 1.0;
	METALLIC = 0.0;
	ROUGHNESS = mix(0.43, 0.29, iris) - 0.025*wet;
	SPECULAR = 0.46 + 0.11*iris + 0.045*rim*rim + 0.035*wet;
}
