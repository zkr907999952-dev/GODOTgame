// t183u（0.4.88）真实腹部膨胀：皮肤（skin_xray / 手术壁 / 断面体表）和肠管（organ_vertex）共用的球形膨腹场。
// 全部在腹部坐标（ab，肚脐为原点，x 右 / y 上 / z 前）里算，只用 uniform，不重建网格。OrganRig._push_belly_uniforms 写入。
// belly_a = (Cz 球心 z, cy 球心 y, 上半径 ry_up, 下半径 ry_lo)；belly_b = (半宽 rx, 前半径 rz_f, 后半径 rz_b, 皮肤强度 0..1，0 = 关)；
// belly_g = (肠子填充比例, 肠前缘离腹壁余量 m, 圆润度 r 0..1（t186u–t188u：k≥0.45 起渐变到孕妇式圆球腹，见 belly_round）, 肠子位移强度 0..1，0 = 关)。
// 每个高度 y 的膨腹截面 = 以 (0, Cz) 为心的半椭圆（前 rz_f、后 rz_b、宽 rx）× belly_f(y)；皮肤在 xz 平面内沿径向平滑推到截面外（smax），
// y 不动，所以不会在上缘挤出褶。肠子：前后线性拉伸（脊柱前 3.5 cm 不动 → 前腹壁处前移 T）+ 侧向按截面宽度放大。
#ifndef BELLY_COMMON_INC
#define BELLY_COMMON_INC
uniform highp vec4 belly_a = vec4(0.0);
uniform highp vec4 belly_b = vec4(0.0);
uniform highp vec4 belly_g = vec4(0.0);
// t190u（0.4.89）：膨腹轻微惯性颤动（ab 位移，OrganRig 弹簧阻尼，最大约 1.6 cm × k）；按鼓起量叠加到皮肤 / 肠子
uniform highp vec3 belly_jig = vec3(0.0);

float belly_f(float y) {
	highp float u = (y - belly_a.y) / max(y > belly_a.y ? belly_a.z : belly_a.w, 1e-3);
	// 上半 1.1 次方：在肋弓下缘切线连续地并回胸廓（无台阶）；下半 0.7：圆润垂到耻骨上方
	// t186u–t188u：圆润度 r → 上下都趋近球面 sqrt(1-u²)（0.5 次方），侧面是饱满圆弧而不是前冲尖峰
	return pow(max(1.0 - u * u, 0.0), y > belly_a.y ? mix(0.85, 0.56, belly_g.z) : mix(0.7, 0.5, belly_g.z));
}

// 下缘遮罩：圆润时下缘下移（-0.215 → -0.165），下腹向下圆润兜起，不在耻骨上方平切出折痕
float belly_low_mask(float y, float a0, float b0) {
	return smoothstep(mix(a0, a0 - 0.025, belly_g.z), mix(b0, b0 - 0.04, belly_g.z), y);
}

// 肠子位移：pr = 该高度的躯干截面 (半宽, 前 z, 后 z)（organ_torso_profile）。
vec3 belly_gut_offset(vec3 l, vec3 pr) {
	float f = belly_f(l.y);
	float z0 = pr.z + 0.035;
	float r = clamp((l.z - z0) / max(pr.y - z0, 0.02), 0.0, 1.0) * belly_low_mask(l.y, -0.17, -0.11) * (1.0 - smoothstep(0.16, 0.23, l.y)) * belly_g.w;
	float t = max(belly_a.x + belly_b.y * f - belly_g.y - pr.y + 0.02, 0.0) * belly_g.x;
	float sx = max((belly_b.x * f - 0.03) / max(pr.x - 0.015, 0.03) - 1.0, 0.0);
	return f > 0.0 ? (vec3(l.x * sx, 0.0, t) + belly_jig * f) * r : vec3(0.0);
}

// ======== t183u / t184u（0.4.89）子宫气球：子宫 / 宫腔 / 脱垂子宫模型重映射到椭球；肠子被挤出椭球 ========
// uinf_a = (源中心 c0：气球所在宫腔中心, 重映射强度 0..1；只写在子宫 / 宫腔 / 脱垂模型材质上，其它材质为 0)
// uinf_b = (椭球中心 c1, 外壁厚度（只加在法线朝外的面上；宫腔 / 内壁 0）)
// uinf_e = (椭球半轴 xyz, 挤肠强度 0..1)
// uinf_p = (锚点 A：宫颈（体内）/ 阴道口颈部（脱垂）, 锚点附近淡入长度)
// 顶点按「从 c0 出发的方向 n」放到椭球面 c1 + n·(E + thick)；n 接近指向锚点的方向收成漏斗（子宫下段 / 脱垂颈）接回锚点。
uniform vec4 uinf_a = vec4(0.0);
uniform vec4 uinf_b = vec4(0.0);
uniform vec4 uinf_e = vec4(0.0);
uniform vec4 uinf_p = vec4(0.0);

vec3 uterus_inflate_offset(vec3 p, float thick) {
	vec3 n = normalize(p - uinf_a.xyz + vec3(0.0, 1e-6, 0.0));
	vec3 t = uinf_b.xyz + n * (uinf_e.xyz + thick);
	float pin = smoothstep(0.55, 0.97, dot(n, normalize(uinf_p.xyz - uinf_a.xyz + vec3(0.0, 1e-6, 0.0))));
	t = mix(t, uinf_p.xyz + (t - uinf_p.xyz) * 0.18, pin * pin);
	return (t - p) * uinf_a.w * smoothstep(0.003, uinf_p.w, length(p - uinf_p.xyz));
}

// 肠子：在（椭球 + 2.2 cm）内的点沿偏向两侧 / 后上的方向推到表面外（向前、向下的分量压小，不顶穿前腹壁 / 盆底）。
vec3 uterus_gut_push(vec3 p) {
	vec3 e = uinf_e.xyz + 0.022;
	vec3 q = (p - uinf_b.xyz) / e;
	vec3 n = normalize(q * vec3(1.0, q.y < 0.0 ? 0.4 : 1.0, q.z > 0.0 ? 0.3 : 1.0) + vec3(0.0, 1e-5, 0.0));
	float b = dot(q, n);
	float t = sqrt(max(b * b - dot(q, q) + 1.0, 0.0)) - b;
	return n * e * max(t, 0.0) * uinf_e.w;
}
#endif
