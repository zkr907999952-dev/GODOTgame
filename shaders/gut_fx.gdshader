shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;
#define SAFE_LIGHT_F0 0.04
#include "res://shaders/safe_light.gdshaderinc"

// 截面局部空间。x 为有效径比，y 为体内可见度。MODEL_MATRIX 由 C1 世界帧提供。
uniform vec2 fx_section = vec2(1.0);

void vertex() {
	VERTEX.xy *= fx_section.x;
	NORMAL = normalize(vec3(NORMAL.xy, NORMAL.z * max(fx_section.x, 0.0001)));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * fx_section.y;
	ROUGHNESS = 0.35;
}
