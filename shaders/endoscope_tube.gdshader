// t117u 内窥镜插入管：一根静态圆管网格（UV.y = 沿管的点序号，UV.x = 圆周 0..1），
// 中心线由脚本每帧写入 pts[]（世界坐标），顶点着色器用 Catmull-Rom 插值出弯曲的管子 → 不每帧重建网格。
// 受光：引入 safe_light.gdshaderinc（Mobile FP16 光照 NaN 防护，HANDOFF 第 7 节第 1 / 12 条）。
shader_type spatial;
render_mode world_vertex_coords, cull_back, diffuse_burley, specular_schlick_ggx;

const int NPTS = 256;
uniform vec4 pts[NPTS];
uniform int npts = 2;
uniform float radius = 0.0039;   // 脚本写入 EndoscopeMode.TUBE_R
uniform vec4 base_color : source_color = vec4(0.035, 0.035, 0.04, 1.0);
uniform float rough = 0.42;

#define SAFE_LIGHT_F0 0.05
#include "res://shaders/safe_light.gdshaderinc"

vec3 P(int i) {
	return pts[clamp(i, 0, max(npts - 1, 0))].xyz;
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
	vec3 d = 0.5 * ((-p0 + p2) + 2.0 * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * f + 3.0 * (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * f2);
	if (dot(d, d) < 1e-12) {
		d = p2 - p1;
	}
	if (dot(d, d) < 1e-12) {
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
	TANGENT = T;
	BINORMAL = cross(n, T);
}

void fragment() {
	ALBEDO = base_color.rgb;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	SPECULAR = 0.5;
}
