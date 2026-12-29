shader_type spatial;
render_mode cull_disabled;
global uniform vec4 coast_weather;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.);
uniform float dry_roughness;
varying float up;
void vertex(){
	up = smoothstep(.6,.94,(MODEL_NORMAL_MATRIX*NORMAL).y);
}
void fragment(){
	vec3 base = texture(atlas,UV).rgb*tint.rgb;
	float wet = coast_weather.z*up;
	float frost = coast_weather.w*up;
	ALBEDO = mix(base*(1.-.34*wet),vec3(.8,.88,.96),frost*.32);
	ROUGHNESS = mix(mix(dry_roughness,.29,wet),.95,frost);
}
