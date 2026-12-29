uniform float ab_mask_on = 0.0;
float belly_mask(vec3 l) {
	highp float mx = 1.0 - smoothstep(0.12, 0.22, abs(l.x));
	highp float my = smoothstep(-0.34, -0.22, l.y) * (1.0 - smoothstep(0.2, 0.3, l.y));
	highp float mz = smoothstep(-0.08, 0.0, l.z);
	return mx * my * mz;
}

// 拳交鼓包（网页 soft-skeleton fistDepth 段）：x,y = 拳心(ab-local)，z = 顶出量(wallOver)，w = 开关
uniform highp vec4 fist_bulge = vec4(0.0);
uniform highp vec2 fist_lean = vec2(0.0);
// x = 鼓包强度，y = 范围，z = 抬升，w = 杠杆
uniform highp vec4 fist_par = vec4(1.4, 1.0, 0.7, 1.0);

float smoother(float d, float r) {
	highp float t = d / max(r, 1e-4);
	if (t >= 1.0) return 0.0;
	highp float u = 1.0 - t;
	return u * u * u * (u * (u * 6.0 - 15.0) + 10.0);
}

vec3 fist_offset(vec3 l) {
	if (fist_bulge.w <= 0.0 || fist_bulge.z <= 0.0) return vec3(0.0);
	highp float over = fist_bulge.z;
	// 网页 front = clamp((z_rest + 0.01) / 0.11)，z_rest = ab-local z + 肚脐 z(≈0.114)
	highp float front = clamp((l.z + 0.124) / 0.11, 0.0, 1.0);
	highp float b = smoother(length(l.xy - fist_bulge.xy), 0.16 * max(0.2, fist_par.y)) * front;
	highp float rise = fist_par.z;
	highp vec3 o = vec3(0.0);
	o.z += over * 0.9 * fist_par.x * rise * b;
	o.y += over * 0.26 * fist_par.x * rise * b;
	o.x += fist_lean.x * 0.07 * over * b * 6.0 * fist_par.w * rise;
	o.z += fist_lean.y * 0.05 * over * b * 6.0 * fist_par.w * rise;
	return o;
}

// t117u 内窥镜：探头尖端在体表投影处的小圆鼓包（ab 坐标）。scope_skin.xyz = 离尖端最近的体表点，w = 鼓起高度（0 = 关）；
// scope_skin_n.xyz = 该处向外法线，w = 鼓包半径。OrganRig.set_scope_state 按尖端到体表的距离淡入淡出。
uniform highp vec4 scope_skin = vec4(0.0);
uniform highp vec4 scope_skin_n = vec4(0.0, 0.0, 1.0, 0.03);

vec3 scope_skin_offset(vec3 l) {
	if (scope_skin.w <= 1e-6) return vec3(0.0);
	highp vec3 d = l - scope_skin.xyz;
	// 只鼓同一侧的皮肤（法线方向上离开太远的另一面不动）
	highp float dn = dot(d, scope_skin_n.xyz);
	if (abs(dn) > scope_skin_n.w) return vec3(0.0);
	highp float b = smoother(length(d), scope_skin_n.w);
	return scope_skin_n.xyz * (scope_skin.w * b);
}

// 肚脐形变（网页 navel-morph.ts applyNavelMorph）：杏仁形开口向内凹陷成管，开口外 0.32 圈渐隐。
// navel_m = (hx, hy, D, cap)，navel_s = (squeeze, planeZ)，均为 ab-local（原点 = 肚脐）
uniform highp float navel_on = 0.0;
uniform highp vec4 navel_m = vec4(0.0);
uniform highp vec2 navel_s = vec2(0.0, 0.006);
// 0.4.06：插肚脐时脐周柔和潮红
uniform highp float navel_blush = 0.0;
uniform highp vec3 navel_blush_color : source_color = vec3(0.78, 0.16, 0.18);

float navel_blush_w(vec3 l) {
	if (navel_blush <= 0.001) return 0.0;
	highp float r = length(vec2(l.x, l.y));
	highp float k = 1.0 - smoothstep(0.016, 0.068, r);
	k *= smoothstep(-0.025, 0.008, l.z);
	return clamp(navel_blush * k, 0.0, 1.0);
}

float almond_u(float dx, float dy, float hx, float hy) {
	highp float ny = dy / max(1e-6, hy);
	highp float point = ny >= 0.0 ? 0.58 : 0.34;
	highp float pinch = max(0.16, 1.0 - point * ny * ny);
	return length(vec2(dx / max(1e-6, hx * pinch), ny));
}

vec3 navel_offset(vec3 l) {
	if (navel_on <= 0.0) return vec3(0.0);
	highp float D = navel_m.z;
	highp float sq = navel_s.x;
	highp float pz = navel_s.y;
	if (D < 0.008 * 0.092 && sq < 0.008) return vec3(0.0);
	if (l.z < pz - 0.05 || length(l.xy) > 0.052) return vec3(0.0);
	highp float u = almond_u(l.x, l.y, navel_m.x, navel_m.y);
	if (u > 1.32) return vec3(0.0);
	highp float cap = navel_m.w;
	highp float target_u;
	highp float along;
	if (u <= 1.0) {
		if (u < 0.2) {
			highp float th = (u / 0.2) * PI * 0.5;
			target_u = sin(th);
			along = D - cap * (1.0 - cos(th));
		} else {
			target_u = 1.0;
			along = (D - cap) * (1.0 - (u - 0.2) / 0.8);
		}
	} else {
		highp float f = 1.0 - (u - 1.0) / 0.32;
		highp float s = f * f * (3.0 - 2.0 * f);
		return vec3(0.0, 0.0, (pz - l.z) * s * 0.16);
	}
	if (u < 1e-4) return vec3(-l.x, -l.y, pz - D - l.z);
	highp float k = target_u / max(u, 1e-4);
	highp vec2 t = l.xy * k;
	if (sq > 0.001 && u > 0.12 && u < 1.18) {
		highp float pin = sq * 0.58 * sin(PI * min(1.0, u / 1.05));
		t *= (1.0 - pin);
	}
	return vec3(t - l.xy, pz - along - l.z);
}

// Deep flexion can push front skin behind the ellipse centre. Keep its ray forward.
float front_ray_lift(vec3 l, float front) {
	return ab_mask_on * front * max(belly_a.x + 0.018 - l.z, 0.0);
}

vec3 restore_ray_depth(vec3 bo, float lift) {
	return bo + vec3(0.0, 0.0, lift * smoothstep(0.0, 0.04, bo.z));
}
