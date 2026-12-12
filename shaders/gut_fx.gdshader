// t183u（0.4.88）：肠管穿孔唇缘 / 断端网格（GutPerforation / GutStump）。原来是 StandardMaterial3D（顶点色），
// 换成这个小着色器只为了一个整体平移 fx_off（世界坐标）：膨腹时肠子被推开，这些独立的小网格跟着同一位移（OrganRig 按所在路线点算）。
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;
#define SAFE_LIGHT_F0 0.04
#include "res://shaders/safe_light.gdshaderinc"

uniform vec3 fx_off = vec3(0.0);

void vertex() {
	VERTEX += inverse(mat3(MODEL_MATRIX)) * fx_off;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
	ROUGHNESS = 0.35;
}
