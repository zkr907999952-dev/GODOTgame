shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, alpha_to_coverage;

uniform sampler2D base_tex : source_color, filter_linear_mipmap_anisotropic;
uniform float alpha_cut = 0.38;

void fragment() {
	vec4 hair = texture(base_tex, UV);
	ALBEDO = hair.rgb;
	ALPHA = hair.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(base_tex, 0));
	// V follows strands. Modulate the built-in specular lobe across the strand.
	float along = dot(BINORMAL, VIEW);
	float band = 1.0 - smoothstep(0.0, 0.24, along*along);
	float rim = 1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	ROUGHNESS = 0.52 - 0.04*band;
	SPECULAR = 0.31 + 0.065*band + 0.025*rim*rim;
	METALLIC = 0.0;
}
