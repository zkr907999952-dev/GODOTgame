shader_type spatial;
render_mode cull_disabled;

uniform sampler2D base_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap;
uniform sampler2D scalp_mask : filter_linear_mipmap;
uniform vec3 scalp_color : source_color;
uniform float normal_scale;
uniform float rough_scale;
// Mirrored Head_0 UVs, centre relative to U=0.5, then ellipse radii.
uniform vec4 socket = vec4(0.090, 0.623, 0.066, 0.043);
uniform vec4 ala = vec4(0.041, 0.496, 0.018, 0.027);
uniform vec4 seam = vec4(0.0, 0.404, 0.077, 0.022);
uniform vec4 chin = vec4(0.0, 0.304, 0.082, 0.026);
uniform vec2 neck_fade = vec2(0.28, 0.30);

float spot(vec2 p, vec4 region) {
	vec2 d = (p - region.xy) / region.zw;
	return 1.0 - smoothstep(0.0, 1.0, dot(d,d));
}

void fragment() {
	vec2 p = vec2(abs(UV.x - 0.5), UV.y);
	float scalp = texture(scalp_mask, UV).r;
	float face = smoothstep(neck_fade.x, neck_fade.y, p.y) * (1.0 - scalp);
	float shade = 0.044*spot(p, socket) + 0.045*spot(p, ala)
		+ 0.055*spot(p, seam) + 0.034*spot(p, chin);
	float lips = spot(p, vec4(0.0, 0.406, 0.082, 0.047));
	float blush = spot(p, vec4(0.115, 0.535, 0.072, 0.066))
		+ spot(p, vec4(0.0, 0.52, 0.028, 0.032));
	// Both key lights are elevated. Tint the transition around horizontal normals.
	float up = (mat3(INV_VIEW_MATRIX) * NORMAL).y;
	float wrap = (1.0 - smoothstep(0.0, 0.48, abs(up + 0.12)))
		* spot(p, vec4(0.0, 0.51, 0.24, 0.25));
	vec3 skin = texture(base_tex, UV).rgb;
	skin *= 1.0 + face*(wrap*vec3(0.036,0.014,0.008) + blush*vec3(0.024,-0.005,-0.006) - shade);
	ALBEDO = mix(skin, scalp_color, scalp);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	ROUGHNESS = max(0.45, rough_scale*texture(orm_tex, UV).g) - 0.048*lips*face;
	SPECULAR = 0.45;
	METALLIC = 0.0;
	AO = 1.0;
}
