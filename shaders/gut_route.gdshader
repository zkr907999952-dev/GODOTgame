// 0.4.47 肠道中心路线显示：与肠壁走同一条顶点位移链（蠕动 / gut_eat / 内脏跟随 / 肛门扩张），
// 中心点 CUSTOM0 = (along, 很小的径向)，骨骼权重取自所在肠段 → 每帧跟着肠子变形，不重建网格。
// 透视时叠在最上层（不做深度测试），按段着色（COLOR）。
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, shadows_disabled;

#include "res://shaders/organ_common.gdshaderinc"
#include "res://shaders/organ_common_extra.gdshaderinc"
#include "res://shaders/organ_vertex.gdshaderinc"

uniform float route_alpha = 1.0;
varying float v_eat;
varying vec3 v_col;

void vertex() {
	float eat0 = 0.0;
	VERTEX = organ_pre_vertex_ax(VERTEX, CUSTOM0, cross(NORMAL, TANGENT), eat0);
	v_eat = eat0;
	v_col = COLOR.rgb;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 l = to_ab(wp);
	{
		vec3 n_w = normalize(mat3(MODEL_MATRIX) * NORMAL);
		_shell_n = vec3(dot(n_w, ab_right), dot(n_w, ab_up), dot(n_w, ab_fwd));
	}
	vec3 nn = NORMAL;
	vec3 off = organ_offsets(l, l, nn);
	vec3 off_w = ab_dir_to_world(off);
	wp += off_w;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off_w;
	vec3 dw = organ_contain_delta(wp);
	if (dot(dw, dw) > 1e-12) {
		VERTEX += inverse(mat3(MODEL_MATRIX)) * dw;
	}
}

void fragment() {
	if (v_eat > 0.62) {
		discard;
	}
	ALBEDO = v_col;
	ALPHA = route_alpha;
}
