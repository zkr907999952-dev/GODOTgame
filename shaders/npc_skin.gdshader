shader_type spatial;
render_mode specular_disabled;
uniform sampler2D complexion : source_color, hint_default_white;
uniform vec4 base_color : source_color = vec4(1.0);
instance uniform vec4 skin_tint : source_color = vec4(1.0);

void fragment() {
	ALBEDO = texture(complexion, UV).rgb * base_color.rgb * skin_tint.rgb;
	ROUGHNESS = 0.85;
}
