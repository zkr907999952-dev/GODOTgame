// 0.4.84：organ.gdshader 用不到的子宫 / 弹道孔函数从 organ_common 挪到这里（v0480 语句预算腾出空间给肠壁损伤着色）。
// 其它着色器（section_* / skin_xray）在 #include organ_common 之后再 #include 本文件。organ.gdshader 不要 include 它。
#include "res://shaders/belly_common.gdshaderinc"

// 只逆线性部分。保留非均匀缩放和镜像，退化骨架不施加位移。
mat3 skin_basis_inverse(mat3 basis) {
	highp vec3 a = cross(basis[1], basis[2]);
	highp vec3 b = cross(basis[2], basis[0]);
	highp vec3 c = cross(basis[0], basis[1]);
	highp float det = dot(basis[0], a);
	if (!(abs(det) > 1e-10)) return mat3(vec3(0.0), vec3(0.0), vec3(0.0));
	return transpose(mat3(a, b, c)) * (1.0 / det);
}

// t183u（0.4.88）：皮肤膨腹。hx = 该高度躯干半宽（之外是手臂，不推）；depth = 顶点在体表内侧多深（手术壁按同一体表位移跟着走）。
const float BELLY_W = 0.022;
vec3 belly_skin_offset(vec3 l, float hx, float depth) {
	if (belly_b.w <= 0.0) return vec3(0.0);
	highp float f = belly_f(l.y);
	highp vec2 d = vec2(l.x, l.z - belly_a.x);
	// 与 OrganRig._skin_ray_shift / _skin_ray_radius 一致，目标椭圆不变。
	highp float shift = 0.065 * f * belly_g.z * smoothstep(-0.09, -0.03, d.y) * smoothstep(0.09, 0.135, abs(l.y));
	d.y += shift;
	highp float tp = length(d);
	if (f <= 0.0 || tp < 1e-5) return vec3(0.0);
	highp vec2 u = d / max(tp, 1e-5);
	highp float axx = max(belly_b.x * f, 1e-4);
	highp vec2 ax = vec2(axx, max((u.y * axx > shift * abs(u.x) ? belly_b.y : belly_b.z) * f, 1e-4));
	highp vec2 q = u / ax;
	highp float tb = inversesqrt(max(dot(q, q), 1e-8));
	if (shift > 0.0) {
		highp float b = shift / ax.y;
		highp float proj = b * u.y * tb / ax.y;
		tb *= proj + sqrt(max(1.0 - b * b + proj * proj, 0.0));
	}
	highp float ts = tp + depth;
	highp float h = clamp(0.5 + 0.5 * (ts - tb) / BELLY_W, 0.0, 1.0);
	highp float nt = mix(tb, ts, h) + BELLY_W * h * (1.0 - h);
	highp float m = smoothstep(-0.170, -0.140, l.y) * belly_low_mask(l.y, -0.19, -0.125) * (1.0 - smoothstep(0.16, 0.23, l.y)) * (1.0 - smoothstep(hx + 0.005, hx + 0.03, abs(l.x))) * belly_b.w;
	// t188u：下半球再略向下垂（孕妇腹底向下兜起），按外推量和圆润度
	highp float sag = 0.09 * belly_g.z * (1.0 - smoothstep(belly_a.y - 0.08, belly_a.y, l.y));
	return vec3(u.x, -sag, u.y) * ((nt - ts) * m) + belly_jig * (clamp((nt - ts) / 0.06, 0.0, 1.0) * m);
}

vec3 uter_offset(vec3 p) {
	vec3 q = p - uter_pivot;
	vec3 sax = uter_sq.xyz;
	float ca = uter_sq.w;
	if (ca > 1e-5 && dot(sax, sax) > 0.25) {
		sax = normalize(sax);
		q -= sax * dot(q, sax) * ca;
	}
	float ang = uter_rot.w;
	vec3 rax = uter_rot.xyz;
	if (abs(ang) > 1e-5 && dot(rax, rax) > 0.25) {
		rax = normalize(rax);
		float c = cos(ang);
		float s = sin(ang);
		q = q * c + cross(rax, q) * s + rax * dot(rax, q) * (1.0 - c);
	}
	return (uter_pivot + q + uter_off) - p;
}

// t89u：片段是否落在钢球/杆的撑开体积内（不含宫壁额外厚度）。
// 宫腔大三角弦会切过球体，看起来像穿模的粉色面；在 organ 着色器里丢掉这些片段。
bool inside_uter_insert(vec3 p, float slop) {
	float R = uter_ball.w;
	float mixv = uter_ball_p.x;
	if (R <= 1e-6 || mixv <= 0.001) return false;
	float shaft = max(uter_ball_p.w, 0.0);
	float capr = uter_ball_p.z;
	vec3 c = uter_ball.xyz;
	vec3 ax = uterus_ball_axis;
	float al = length(ax);
	vec3 d;
	float need;
	if (al > 1e-5 && shaft > 1e-5) {
		ax /= al;
		float slen = max(dilate_o.w, 0.0) + R;
		vec3 a = c;
		vec3 b = c - ax * slen;
		vec3 ab = b - a;
		float tt = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-8), 0.0, 1.0);
		vec3 q = a + ab * tt;
		d = p - q;
		float kball = 1.0 - smoothstep(0.0, max(R, 0.010), tt * slen);
		need = mix(shaft, R, kball);
	} else {
		d = p - c;
		need = R;
	}
	if (capr > 1e-5) need = min(need, capr);
	return length(d) < need - slop;
}

float ball_wound(vec3 l) {
	float h = 0.0;
	for (int i = 0; i < 4; i++) {
		if (ball_b[i].w <= 0.0) continue;
		float t;
		vec3 radial;
		float dist = ball_dist(l, i, t, radial);
		float rad = max(ball_a[i].w, 0.0035);
		h = max(h, 1.0 - smoothstep(rad * 0.4, rad * 1.05, dist));
		float te = length(l - ball_a[i].xyz);
		float tx = length(l - (ball_a[i].xyz + ball_b[i].xyz * ball_b[i].w));
		h = max(h, 1.0 - smoothstep(rad * 0.7, rad * 1.7, min(te, tx)));
	}
	return clamp(h, 0.0, 1.0);
}

vec3 uterus_straighten_offset(vec3 p) {
	float a = clamp(uter_str, 0.0, 1.0);
	if (a < 1e-4) return vec3(0.0);
	vec3 from = uter_str_from;
	vec3 to = uter_str_to;
	float fl = length(from);
	float tl = length(to);
	if (fl < 1e-5 || tl < 1e-5) return vec3(0.0);
	from /= fl;
	to /= tl;
	vec3 q = p - uter_str_pivot;
	float along = dot(q, from);
	if (along < -0.004) return vec3(0.0);
	float w = clamp(along / max(uter_str_len, 0.01), 0.0, 1.0);
	w = w * w * (3.0 - 2.0 * w);
	float cd = clamp(dot(from, to), -1.0, 1.0);
	float ang = acos(cd) * a * w;
	if (abs(ang) < 1e-5) return vec3(0.0);
	vec3 rax = cross(from, to);
	float rl = length(rax);
	if (rl < 1e-6) return vec3(0.0);
	rax /= rl;
	float c = cos(ang);
	float s = sin(ang);
	vec3 q2 = q * c + cross(rax, q) * s + rax * dot(rax, q) * (1.0 - c);
	return q2 - q;
}

vec3 viscera_uterus_push(vec3 p) {
	if (viscera_u.w <= 1e-5 || viscera_k.x <= 1e-5) return vec3(0.0);
	vec3 c = viscera_u.xyz;
	vec3 ax = viscera_ax.xyz;
	float al = length(ax);
	if (al < 1e-5) return vec3(0.0);
	ax /= al;
	float halfL = max(viscera_ax.w, 0.01);
	float R = viscera_u.w;
	float margin = max(viscera_k.z, 0.004);
	vec3 v = p - c;
	float s = clamp(dot(v, ax), -halfL, halfL);
	vec3 mid = c + ax * s;
	vec3 rad = p - mid;
	float len = length(rad);
	float want = R + margin;
	// 两端收成半球，构成胶囊。
	float overhang = max(abs(dot(v, ax)) - halfL, 0.0);
	if (overhang > 0.0) {
		want = length(vec2(want, 0.0)); // keep radius; distance already includes axial leftover below
	}
	float dist;
	vec3 nrm;
	if (abs(dot(v, ax)) <= halfL) {
		dist = len;
		nrm = len > 1e-5 ? rad / len : normalize(cross(ax, vec3(0.0, 0.0, 1.0)));
	} else {
		vec3 endp = c + ax * sign(dot(v, ax)) * halfL;
		vec3 er = p - endp;
		dist = length(er);
		nrm = dist > 1e-5 ? er / dist : ax * sign(dot(v, ax));
	}
	if (dist < want) {
		// 只沿径向推到胶囊表面。轴向附加会把已经在面上的点再送回囊内。
		// 0.4.36：囊内始终推满（不穿模）；viscera_k.x 只调囊外的顶开/拉扯带。
		return nrm * (want - dist);
	}
	float soft = want + 0.016;
	if (dist < soft) {
		float w = 1.0 - smoothstep(want, soft, dist);
		w = w * w;
		return nrm * (soft - dist) * 0.22 * viscera_k.x * w + ax * viscera_k.y * 0.35 * w;
	}
	return vec3(0.0);
}
