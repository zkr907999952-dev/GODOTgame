shader_type spatial;
render_mode cull_disabled;
global uniform vec4 street_style;
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_enable;

void fragment() {
	// Keep a constant leaf scale and trim the edges of each overlapping spray.
	vec4 leaf = texture(leaf_tex, UV * 1.82 + UV2);
	vec2 q = UV*2.-1.;
	float border = dot(q,q) + .27*(.42-leaf.g);
	ALPHA = leaf.a * (1.-smoothstep(.68,1.04,border));
	ALPHA_SCISSOR_THRESHOLD = .39;
	float green = OUTPUT_IS_SRGB ? leaf.g : sqrt(leaf.g);
	float vein = smoothstep(.29,.62,green);
	// Limit blue sky reflection and retain warm highlights on upper leaves.
	vec3 pigment = OUTPUT_IS_SRGB ? vec3(.79,.64,.54) : vec3(.91,.84,.71);
	ALBEDO = leaf.rgb * COLOR.rgb * pigment * (1. + street_style.y *
		mix(vec3(-.14,-.12,-.12),vec3(.16,.06,-.04),vein));
	ROUGHNESS = mix(.89,.71,vein);
	SPECULAR = .12;
	// Smooth crown normals, independent of which face of a card is visible.
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
