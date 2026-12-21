// 皮肤和切口共用。CPU 沿 ab.y 等距采样 20 个半宽，grid = (首点高度, 间距的倒数)。
// 三角权重只留下相邻两点，跨 vec4 边界仍连续。无顶点纹理、动态下标或查表循环。
uniform highp vec2 skin_grid = vec2(0.0);
uniform highp vec4 skin_hx0 = vec4(0.15);
uniform highp vec4 skin_hx1 = vec4(0.15);
uniform highp vec4 skin_hx2 = vec4(0.15);
uniform highp vec4 skin_hx3 = vec4(0.15);
uniform highp vec4 skin_hx4 = vec4(0.15);

float skin_half_width(float y) {
	highp float x = clamp((y - skin_grid.x) * skin_grid.y, 0.0, 19.0);
	highp vec4 d = vec4(x) - vec4(0.0, 1.0, 2.0, 3.0);
	return dot(skin_hx0, max(1.0 - abs(d), vec4(0.0)))
		+ dot(skin_hx1, max(1.0 - abs(d - 4.0), vec4(0.0)))
		+ dot(skin_hx2, max(1.0 - abs(d - 8.0), vec4(0.0)))
		+ dot(skin_hx3, max(1.0 - abs(d - 12.0), vec4(0.0)))
		+ dot(skin_hx4, max(1.0 - abs(d - 16.0), vec4(0.0)));
}

// 法线用逆转置进入世界空间，按相邻两条变形切线重算，再用转置回到模型空间。
// 退化时保留原法线。法线运算不参与皮肤顶点位置计算。
vec3 skin_belly_normal(vec3 l, float bhx, vec3 bo, vec3 nrm, mat3 model_basis, mat3 inv_basis) {
	highp vec3 nw = transpose(inv_basis) * nrm;
	highp vec3 nab = vec3(dot(nw, ab_right), dot(nw, ab_up), dot(nw, ab_fwd));
	highp float n2 = dot(nab, nab);
	if (!(n2 > 1e-12)) return nrm;
	nab *= inversesqrt(n2);
	highp vec3 rf = abs(nab.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	highp vec3 t1 = cross(nab, rf);
	t1 *= inversesqrt(max(dot(t1, t1), 1e-12));
	highp vec3 t2 = cross(nab, t1);
	highp vec3 pa = t1 * 0.004 + belly_skin_offset(l + t1 * 0.004, bhx, 0.0) - bo;
	highp vec3 pb = t2 * 0.004 + belly_skin_offset(l + t2 * 0.004, bhx, 0.0) - bo;
	highp vec3 nn = cross(pa, pb);
	highp float nn2 = dot(nn, nn);
	if (!(nn2 > 1e-14)) return nrm;
	highp vec3 nm = transpose(model_basis) * ab_dir_to_world(nn * inversesqrt(nn2));
	highp float nm2 = dot(nm, nm);
	if (!(nm2 > 1e-12)) return nrm;
	return nm * inversesqrt(nm2);
}
