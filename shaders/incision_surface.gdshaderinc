// t202u（0.4.98）手术切割预览 / 切口涂鸦 / 虚线 / 手柄 共用的「贴皮」顶点变形。
// 与皮肤着色器（skin_common.gdshaderinc vertex）同一套：strike / drag / dent / 手术拉扯 + belly_skin_offset（球形膨腹 + jiggle），
// 再沿**变形后**的皮肤法线外浮 lift，避免腹部膨胀后预览卡进腹壁内部（不再沿旧法线抬）。只用 uniform，不重建网格。
// 使用前需先 include organ_common / organ_common_extra / surgery_pull。
#ifndef INCISION_SURFACE_INC
#define INCISION_SURFACE_INC
#include "res://shaders/skin_deform.gdshaderinc"

// vtx / nrm：模型空间（蒙皮后）。lift 为 0 时不算法线（手柄用）。
vec3 incision_surface_vertex(vec3 vtx, vec3 nrm, mat4 model, float lift) {
	highp vec3 wp = (model * vec4(vtx, 1.0)).xyz;
	highp vec3 l = to_ab(wp);
	highp vec3 off = strike_offset(l) + drag_offset(l) + dent_offset(l) + surgery_pull_offset(l);
	highp mat3 model_basis = mat3(model);
	highp mat3 inv_basis = skin_basis_inverse(model_basis);
	highp vec3 lift_n = nrm;
	if (belly_b.w > 0.0) {
		highp float bhx = skin_half_width(l.y);
		highp vec3 bo = belly_skin_offset(l, bhx, 0.0);
		off += bo;
		if (lift != 0.0 && dot(bo, bo) > 1e-10) {
			lift_n = skin_belly_normal(l, bhx, bo, nrm, model_basis, inv_basis);
		}
	}
	return vtx + inv_basis * ab_dir_to_world(off) + lift_n * lift;
}
#endif
