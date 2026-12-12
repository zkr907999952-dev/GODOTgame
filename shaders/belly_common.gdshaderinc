// t183u（0.4.88）真实腹部膨胀：皮肤（skin_xray / 手术壁 / 断面体表）和肠管（organ_vertex）共用的球形膨腹场。
// 全部在腹部坐标（ab，肚脐为原点，x 右 / y 上 / z 前）里算，只用 uniform，不重建网格。OrganRig._push_belly_uniforms 写入。
// belly_a = (Cz 球心 z, cy 球心 y, 上半径 ry_up, 下半径 ry_lo)；belly_b = (半宽 rx, 前半径 rz_f, 后半径 rz_b, 皮肤强度 0..1，0 = 关)；
// belly_g = (肠子填充比例, 肠前缘离腹壁余量 m, 预留（阶段 2 子宫挤肠）, 肠子位移强度 0..1，0 = 关)。
// 每个高度 y 的膨腹截面 = 以 (0, Cz) 为心的半椭圆（前 rz_f、后 rz_b、宽 rx）× belly_f(y)；皮肤在 xz 平面内沿径向平滑推到截面外（smax），
// y 不动，所以不会在上缘挤出褶。肠子：前后线性拉伸（脊柱前 3.5 cm 不动 → 前腹壁处前移 T）+ 侧向按截面宽度放大。
#ifndef BELLY_COMMON_INC
#define BELLY_COMMON_INC
uniform vec4 belly_a = vec4(0.0);
uniform vec4 belly_b = vec4(0.0);
uniform vec4 belly_g = vec4(0.0);

float belly_f(float y) {
	float u = (y - belly_a.y) / max(y > belly_a.y ? belly_a.z : belly_a.w, 1e-3);
	// 上半 1.1 次方：在肋弓下缘切线连续地并回胸廓（无台阶）；下半 0.7：圆润垂到耻骨上方
	return u * u >= 1.0 ? 0.0 : pow(1.0 - u * u, y > belly_a.y ? 1.1 : 0.7);
}

// 肠子位移：pr = 该高度的躯干截面 (半宽, 前 z, 后 z)（organ_torso_profile）。
vec3 belly_gut_offset(vec3 l, vec3 pr) {
	float f = belly_f(l.y);
	float z0 = pr.z + 0.035;
	float r = clamp((l.z - z0) / max(pr.y - z0, 0.02), 0.0, 1.0) * smoothstep(-0.17, -0.11, l.y) * (1.0 - smoothstep(0.15, 0.21, l.y)) * belly_g.w;
	float t = max(belly_a.x + belly_b.y * f - belly_g.y - pr.y + 0.02, 0.0) * belly_g.x;
	float sx = max((belly_b.x * f - 0.03) / max(pr.x - 0.015, 0.03) - 1.0, 0.0);
	return f > 0.0 ? vec3(l.x * sx, 0.0, t) * r : vec3(0.0);
}
#endif
