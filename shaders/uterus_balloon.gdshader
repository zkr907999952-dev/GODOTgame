// t183u / t184u（0.4.89）：子宫气球（黑色乳胶）。小阶段是普通球；巨胀阶段（uinf_a.w > 0）顶点走与子宫同一个椭球重映射
// （belly_common.uterus_inflate_offset，厚度为负 = 贴在宫腔内侧），所以气球始终填满并跟着巨胀子宫 / 脱垂子宫球体。
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;
#define SAFE_LIGHT_F0 0.05
#include "res://shaders/safe_light.gdshaderinc"
#include "res://shaders/belly_common.gdshaderinc"

uniform vec3 ab_navel = vec3(0.0, 1.06, 0.11);
uniform vec3 ab_right = vec3(1.0, 0.0, 0.0);
uniform vec3 ab_up = vec3(0.0, 1.0, 0.0);
uniform vec3 ab_fwd = vec3(0.0, 0.0, 1.0);
uniform float inflate_thick = -0.004;
uniform vec4 rubber_color : source_color = vec4(0.035, 0.032, 0.034, 1.0);

void vertex() {
	if (uinf_a.w > 0.0) {
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 d = wp - ab_navel;
		vec3 l = vec3(dot(d, ab_right), dot(d, ab_up), dot(d, ab_fwd));
		vec3 o = uterus_inflate_offset(l, inflate_thick);
		vec3 ow = o.x * ab_right + o.y * ab_up + o.z * ab_fwd;
		VERTEX += inverse(mat3(MODEL_MATRIX)) * ow;
		vec3 g = (l + o - uinf_b.xyz) / max(uinf_e.xyz * uinf_e.xyz, vec3(1e-6));
		vec3 gw = normalize(g.x * ab_right + g.y * ab_up + g.z * ab_fwd + vec3(0.0, 1e-7, 0.0));
		NORMAL = normalize(mix(NORMAL, normalize(transpose(mat3(MODEL_MATRIX)) * gw), uinf_a.w));
	}
}

void fragment() {
	ALBEDO = rubber_color.rgb;
	ROUGHNESS = 0.28;
	SPECULAR = 0.55;
}
