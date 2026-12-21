// 断面图：同一套腹部变形，再按剖切面做真正的几何裁剪（丢掉切面一侧），正面画组织色。
// 切面填充由下一 pass 的 section_cap 负责，这里不做投影。
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded, shadows_disabled, specular_schlick_ggx;

#include "res://shaders/organ_common.gdshaderinc"
#include "res://shaders/organ_common_extra.gdshaderinc"
#include "res://shaders/organ_vertex.gdshaderinc"

uniform vec4 cap_color : source_color = vec4(0.81, 0.60, 0.57, 1.0);
// 0=皮肤 1=脂肪 2=肌壁 3=黏膜 4=子宫壁 5=宫腔 6=金属插入物
uniform int tissue = 3;
// 0.4.37：organ_mode = 1 时（脏器拷贝）走和主视图 organ.gdshader 完全相同的顶点位移。
uniform int organ_mode = 0;
uniform float section_on = 0.0;
uniform vec3 section_point = vec3(0.0);
uniform vec3 section_normal = vec3(0.0, 0.0, 1.0);
uniform vec3 canal_open_ab = vec3(0.0);
uniform vec3 canal_axis_ab = vec3(0.0, 1.0, 0.0);
uniform float stylize_layers = 1.0;
uniform int cap_pass = 0;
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
		// 0.4.12：脱垂时阴道内翻 / 撑开（只有阴道拷贝的 prol_o.w = 1）。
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
	v_world = wp;
	v_ab = l + off;
}

vec3 tissue_color(int id) {
	if (id == 0) return vec3(0.91, 0.75, 0.66);       // 皮肤
	if (id == 1) return vec3(0.95, 0.86, 0.62);       // 脂肪
	if (id == 2) return vec3(0.72, 0.28, 0.32);       // 肌壁
	if (id == 3) return vec3(0.91, 0.55, 0.60);       // 黏膜粉
	if (id == 4) return vec3(0.84, 0.44, 0.41);       // 子宫壁（与脱垂黏膜同色）
	if (id == 5) return vec3(0.45, 0.16, 0.22);       // 宫腔
	if (id == 6) return vec3(0.78, 0.82, 0.86);
	// 0.4.45：小肠 / 大肠 / 膀胱用接近主视图的组织色（原先用肌壁红，和腹腔暗红底色几乎一样，断面里看起来像没有肠子）。
	if (id == 7) return vec3(0.95, 0.70, 0.58);
	if (id == 8) return vec3(0.86, 0.56, 0.42);
	if (id == 9) return vec3(0.90, 0.82, 0.80);       // 镀铬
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
		vec3 n = section_normal;
		float nl = length(n);
		if (nl > 1e-5) {
			n /= nl;
			float s = dot(v_world - section_point, n);
			// 真正的几何裁剪：丢掉剖切面朝相机一侧（s<0），保留切面后方的组织。
			if (s < 0.00015) {
				discard;
			}
		}
	}
	if (in_excluded_limb(v_world)) {
		discard;
	}
	int id = tissue;
	if (stylize_layers > 0.5 && tissue == 3) {
		// 阴道壁按离轴线距离画成黏膜 / 肌壁 / 脂肪 / 皮肤的漫画分层。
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
	// 靠近剖切面画很窄的深色轮廓，不要把整片组织涂黑。
	if (section_on > 0.5) {
		vec3 n = normalize(section_normal);
		float s = dot(v_world - section_point, n);
		float edge = 1.0 - smoothstep(0.00015, 0.0009, s);
		ALBEDO = mix(ALBEDO, vec3(0.18, 0.10, 0.11), edge * 0.35);
	}
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	if (tissue == 6) {
		METALLIC = 1.0;
		ROUGHNESS = 0.12;
		ALBEDO = tissue_color(6);
	}
}
