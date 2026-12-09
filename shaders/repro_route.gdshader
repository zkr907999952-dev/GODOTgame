// t124u 生殖道中心路线显示（阴道 / 宫颈 / 子宫腔 / 左右输卵管）：静态细圆管网格（UV.y = 点序号，UV.x = 圆周），
// 中心线由 ReproRoute 每帧写入 pts[]（世界坐标，w = 调色板下标），Catmull-Rom 插值 → 跟着宫体顶升 / 脱垂 / 骨骼走，不重建网格。
// 与肠道路线一样透视时叠在最上层（unshaded、不做深度测试），不受光，所以不需要 safe_light。
shader_type spatial;
render_mode world_vertex_coords, unshaded, cull_disabled, depth_test_disabled, shadows_disabled;

const int NPTS = 32;
uniform vec4 pts[NPTS];
uniform int npts = 2;
uniform float radius = 0.0013;
uniform float route_alpha = 1.0;
varying vec3 v_col;

vec3 P(int i) {
	return pts[clamp(i, 0, max(npts - 1, 0))].xyz;
}

vec3 pal(float k) {
	int i = int(k + 0.5);
	if (i == 0) return vec3(1.0, 0.45, 0.75);   // 阴道
	if (i == 1) return vec3(1.0, 0.85, 0.3);    // 宫颈
	if (i == 2) return vec3(1.0, 0.3, 0.35);    // 子宫腔
	if (i == 3) return vec3(0.3, 0.95, 1.0);    // 左输卵管
	if (i == 4) return vec3(0.55, 1.0, 0.45);   // 右输卵管
	return vec3(1.0, 1.0, 1.0);                 // 卵巢
}

void vertex() {
	float t = clamp(UV.y, 0.0, float(max(npts - 1, 0)));
	int i = int(floor(t));
	if (i >= npts - 1) {
		i = max(npts - 2, 0);
	}
	float f = clamp(t - float(i), 0.0, 1.0);
	vec3 p0 = P(i - 1);
	vec3 p1 = P(i);
	vec3 p2 = P(i + 1);
	vec3 p3 = P(i + 2);
	float f2 = f * f;
	float f3 = f2 * f;
	vec3 c = 0.5 * ((2.0 * p1) + (-p0 + p2) * f + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * f2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * f3);
	vec3 d = p2 - p1;
	if (dot(d, d) < 1e-14) {
		d = vec3(0.0, 1.0, 0.0);
	}
	vec3 T = normalize(d);
	vec3 ref = abs(T.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 N = normalize(cross(ref, T));
	vec3 B = cross(T, N);
	float a = UV.x * 6.28318530718;
	vec3 n = N * cos(a) + B * sin(a);
	VERTEX = c + n * radius;
	NORMAL = n;
	int k = clamp(int(floor(t + 0.5)), 0, max(npts - 1, 0));
	v_col = pal(pts[k].w);
}

void fragment() {
	ALBEDO = v_col;
	ALPHA = route_alpha;
}
