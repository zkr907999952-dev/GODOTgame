// t170u：透视 + 路径模式下的内窥镜上层显示（插入管体内段）。顶点同 endoscope_tube.gdshader（pts[] / Catmull-Rom），
// pts.w = 1 表示该点在体内（脚本 _update_tube 写入），体外段半径收成 0。unshaded + 不测深度 → 透过皮肤 / 脏器画在最上层；
// 不受光（不进任何灯光变体，HANDOFF §7）。
shader_type spatial;
render_mode world_vertex_coords, unshaded, depth_test_disabled, cull_back, blend_mix, shadows_disabled, fog_disabled;

const int NPTS = 256;
uniform vec4 pts[NPTS];
uniform int npts = 2;
uniform float radius = 0.0039;
uniform vec4 color : source_color = vec4(0.25, 0.95, 1.0, 0.85);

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
	float w = mix(pts[clamp(i, 0, max(npts - 1, 0))].w, pts[clamp(i + 1, 0, max(npts - 1, 0))].w, f);
	VERTEX = c + n * radius * step(0.5, w);   // w = 0：体外段 → 收成一条线（不显示）
	NORMAL = n;
	TANGENT = T;
	BINORMAL = cross(n, T);
}

void fragment() {
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = color.rgb * (0.75 + 0.5 * rim);
	ALPHA = color.a;
}
