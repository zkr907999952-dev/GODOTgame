// 断面图切割填充：真正的几何裁剪后，只把跨越剖切面的那一层压平，形成组织色平切面。
// 不是把整个背面投影到平面上（空腔 / 开口子宫 / 离面的金属棒会被投影撕碎并涂黑）。
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, depth_test_disabled, cull_disabled, unshaded, shadows_disabled;

#include "res://shaders/organ_common.gdshaderinc"
#include "res://shaders/organ_common_extra.gdshaderinc"
#include "res://shaders/organ_vertex.gdshaderinc"

uniform vec4 cap_color : source_color = vec4(0.91, 0.55, 0.60, 1.0);
uniform int tissue = 3;
// 0.4.37：organ_mode = 1 时（脏器拷贝）走和主视图 organ.gdshader 完全相同的顶点位移。
uniform int organ_mode = 0;
uniform float section_on = 0.0;
uniform vec3 section_point = vec3(0.0);
uniform vec3 section_normal = vec3(0.0, 0.0, 1.0);
uniform vec3 canal_open_ab = vec3(0.0);
uniform vec3 canal_axis_ab = vec3(0.0, 1.0, 0.0);
uniform float stylize_layers = 1.0;
// 参与切面填充的最大深度（米）。薄壁（皮肤/宫壁）用小值，实心金属棒用大于半径的值。
uniform float cap_thickness = 0.016;
uniform float exclude_limbs = 0.0;
uniform vec3 limb_a[8];
uniform vec3 limb_b[8];
uniform float limb_r[8];
uniform int limb_count = 0;


// t198u：断面里的子宫气球拷贝（balloon_inflate = 1）巨胀时走与主视图气球相同的椭球重映射
// （belly_common.uterus_inflate_offset，厚度为负 = 贴在宫腔内侧）。
uniform float balloon_inflate = 0.0;
uniform float balloon_thick = -0.004;

varying vec3 v_world;
varying vec3 v_ab;
varying float v_s;

void vertex() {
	vec3 gc = VERTEX - CUSTOM0.yzw;   // t210u A：肠管截面中心（与 organ.gdshader 同式）
	if (organ_mode == 1) {
		float eat0 = 0.0;
		VERTEX = organ_pre_vertex(VERTEX, CUSTOM0, eat0);
	}
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 l = to_ab(wp);

	{
		vec3 n_w = normalize(mat3(MODEL_MATRIX) * NORMAL);
		_shell_n = vec3(dot(n_w, ab_right), dot(n_w, ab_up), dot(n_w, ab_fwd));
	}
	vec3 off = vec3(0.0);
	if (organ_mode == 1) {
		// 0.4.37：脏器拷贝与主视图 organ.gdshader 同一段位移代码、同一组 uniform。
		off = organ_offsets(l, gut_spread.x > 0.5 ? to_ab((MODEL_MATRIX * vec4(gc, 1.0)).xyz) : l, NORMAL);
	} else {
		off = strike_offset(l) + drag_offset(l) + dent_offset(l) + speculum_offset(l) + dilate_offset(l) + cervix_canal_offset(l) + canal_stir_offset(l) + uterus_straighten_offset(l) + uterus_ball_offset(l);
		off += prolapse_offset4(l + off).xyz;
		off += canal_stretch(l + off) * canal_stretch_k;
		off += fundus_lift_offset(l + off);
		off += belly_follow_offset(l + off);
		off += viscera_uterus_push(l + off);
		off += rod_offset(l + off);
	}
	if (balloon_inflate > 0.5 && uinf_a.w > 0.0) {
		off += uterus_inflate_offset(l + off, balloon_thick);
	}
	vec3 off_w = ab_dir_to_world(off);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off_w;
	wp += off_w;
	if (organ_mode == 1) {
		vec3 dw = organ_contain_delta(wp);
		if (dot(dw, dw) > 1e-12) {
			wp += dw;
			VERTEX += inverse(mat3(MODEL_MATRIX)) * dw;
		}
	}
	v_s = 1.0;
	if (section_on > 0.5) {
		vec3 n = section_normal;
		float nl = length(n);
		if (nl > 1e-5) {
			n /= nl;
			float s = dot(wp - section_point, n);
			v_s = s;
			// 只把跨越切面的薄层压到平面上，略向两侧各扩一点，与腹膜背景重叠，避免黑缝。
			// 远离切面的顶点不动：不会把整面后壁或离面的棒身摊到切面上。
			if (s < 0.0008 && s > -cap_thickness) {
				vec3 dw = n * (-s + 0.0002);
				wp += dw;
				VERTEX += inverse(mat3(MODEL_MATRIX)) * dw;
			}
		}
	}
	v_world = wp;
	v_ab = l + off;
}

vec3 tissue_color(int id) {
	if (id == 0) return vec3(0.91, 0.75, 0.66);
	if (id == 1) return vec3(0.95, 0.86, 0.62);
	if (id == 2) return vec3(0.72, 0.28, 0.32);
	if (id == 3) return vec3(0.91, 0.55, 0.60);
	if (id == 4) return vec3(0.84, 0.44, 0.41);
	if (id == 5) return vec3(0.45, 0.16, 0.22);
	if (id == 6) return vec3(0.78, 0.82, 0.86);
	// 0.4.45：小肠 / 大肠 / 膀胱用接近主视图的组织色（原先用肌壁红，和腹腔暗红底色几乎一样，断面里看起来像没有肠子）。
	if (id == 7) return vec3(0.95, 0.70, 0.58);
	if (id == 8) return vec3(0.86, 0.56, 0.42);
	if (id == 9) return vec3(0.90, 0.82, 0.80);
	if (id == 10) return vec3(0.90, 0.56, 0.54);       // 胃壁（0.4.56）
	if (id == 11) return vec3(0.80, 0.46, 0.46);       // 食管壁（0.4.56）
	return cap_color.rgb;
}


bool in_excluded_limb(vec3 wp) {
	if (exclude_limbs < 0.5 || limb_count < 1) return false;
	int n = min(limb_count, 8);
	for (int i = 0; i < n; i++) {
		vec3 a = limb_a[i];
		vec3 b = limb_b[i];
		float r = limb_r[i] + 0.008;
		vec3 ab = b - a;
		float den = dot(ab, ab);
		float u = den > 1e-10 ? clamp(dot(wp - a, ab) / den, 0.0, 1.0) : 0.0;
		if (length(wp - (a + ab * u)) <= r) return true;
	}
	return false;
}

void fragment() {
	if (section_on > 0.5) {
		// 只画原来就在被裁侧、且贴近切面的片段 = 真实交线处的平切填充。
		// 保留侧由 cut pass 绘制；远离切面的几何不投影、不填充。
		if (v_s > 0.0008) {
			discard;
		}
		if (v_s < -cap_thickness) {
			discard;
		}
	}
	if (in_excluded_limb(v_world)) {
		discard;
	}
	// 宫壁/内膜切面不要盖住钢球体（大三角弦会切出粉色穿模面）。
	if ((tissue == 4 || tissue == 5) && inside_uter_insert(v_ab, 0.0004)) {
		discard;
	}
	int id = tissue;
	if (stylize_layers > 0.5 && tissue == 3) {
		vec3 ax = canal_axis_ab;
		float al = length(ax);
		if (al > 1e-5) {
			ax /= al;
			vec3 v = v_ab - canal_open_ab;
			float pr = length(v - ax * dot(v, ax));
			if (pr < 0.008) id = 3;
			else if (pr < 0.013) id = 2;
			else if (pr < 0.020) id = 1;
			else id = 0;
		}
	}
	vec3 col = tissue_color(id);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	if (tissue == 6) {
		ROUGHNESS = 0.12;
	}
}
