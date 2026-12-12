// t202u（0.4.98）手术切割预览 / 切口涂鸦 / 虚线 / 手柄 共用的「贴皮」顶点变形。
// 与皮肤着色器（skin_common.gdshaderinc vertex）同一套：strike / drag / dent / 手术拉扯 + belly_skin_offset（球形膨腹 + jiggle），
// 再沿**变形后**的皮肤法线外浮 lift，避免腹部膨胀后预览卡进腹壁内部（不再沿旧法线抬）。只用 uniform，不重建网格。
// 使用前需先 include organ_common / organ_common_extra / surgery_pull。
#ifndef INCISION_SURFACE_INC
#define INCISION_SURFACE_INC
const int INC_PROF_MAX = 24;
uniform int prof_n = 0;
uniform sampler2D prof_tex : hint_default_black, filter_nearest, repeat_disable;
uniform vec4 prof_bias = vec4(0.0);
uniform vec4 prof_scale = vec4(1.0);

float incision_torso_half_x(float y) {
	if (prof_n <= 0) return 0.15;
	vec4 a = texture(prof_tex, vec2(0.5 / 24.0, 0.5)) * prof_scale + prof_bias;
	if (y <= a.r) return a.g;
	for (int i = 1; i < INC_PROF_MAX; i++) {
		if (i >= prof_n) break;
		vec4 b = texture(prof_tex, vec2((float(i) + 0.5) / 24.0, 0.5)) * prof_scale + prof_bias;
		if (y <= b.r) {
			float t = (y - a.r) / max(1e-5, b.r - a.r);
			return mix(a.g, b.g, t);
		}
		a = b;
	}
	return a.g;
}

// vtx / nrm：模型空间（蒙皮后）；返回位移 + 外浮后的模型空间顶点。lift 为 0 时不算法线（手柄用）。
vec3 incision_surface_vertex(vec3 vtx, vec3 nrm, mat4 model, float lift) {
	vec3 wp = (model * vec4(vtx, 1.0)).xyz;
	vec3 l = to_ab(wp);
	vec3 off = strike_offset(l) + drag_offset(l) + dent_offset(l) + surgery_pull_offset(l);
	vec3 lift_n = nrm;
	if (belly_b.w > 0.0) {
		float bhx = incision_torso_half_x(l.y);
		vec3 bo = belly_skin_offset(l, bhx, 0.0);
		if (dot(bo, bo) > 1e-10) {
			off += bo;
			if (lift != 0.0) {
				// 与皮肤着色器相同：切平面两邻点走同一位移，取位移后的叉积作为膨腹后的体表法线。
				vec3 n_w = normalize(mat3(model) * nrm);
				vec3 nab = vec3(dot(n_w, ab_right), dot(n_w, ab_up), dot(n_w, ab_fwd));
				vec3 rf = abs(nab.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
				vec3 t1 = normalize(cross(nab, rf));
				vec3 t2 = cross(nab, t1);
				vec3 pa = t1 * 0.004 + belly_skin_offset(l + t1 * 0.004, bhx, 0.0) - bo;
				vec3 pb = t2 * 0.004 + belly_skin_offset(l + t2 * 0.004, bhx, 0.0) - bo;
				vec3 nn = cross(pa, pb);
				if (dot(nn, nn) > 1e-14) {
					vec3 nm = inverse(mat3(model)) * ab_dir_to_world(normalize(nn));
					if (dot(nm, nm) > 1e-12) lift_n = normalize(nm);
				}
			}
		}
	}
	return vtx + inverse(mat3(model)) * ab_dir_to_world(off) + lift_n * lift;
}
#endif
