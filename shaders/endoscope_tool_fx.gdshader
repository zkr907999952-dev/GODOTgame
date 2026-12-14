shader_type spatial;
// t206u 内窥镜电击放电 / 激光钻孔特效（只在探头相机的 PROBE_FX_LAYER 上显示，固定网格，只改 uniform / 变换）。
// mode 0 = 镜头前放电电弧（贴在镜头前的四边形，从下方钳道口向外劈出 4 条锯齿电弧 + 蓝白闪光）；
// mode 1 = 激光束（单位圆柱，沿 -Z 长度由节点缩放，中心白热、外圈红光、闪烁）；
// mode 2 = 钻孔热点（面向相机的四边形，径向辉光 + 灼烧橙心）。
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform float mode = 0.0;
uniform float intensity = 0.0;
uniform float time_phase = 0.0;
uniform vec4 tint : source_color = vec4(0.55, 0.75, 1.0, 1.0);

float h11(float n) { return fract(sin(n * 127.1) * 43758.5453); }

void vertex() {
	if (mode > 1.5) {
		// 公告板：只保留缩放，朝向相机
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	}
}

void fragment() {
	vec3 col = vec3(0.0);
	float a = clamp(intensity, 0.0, 1.0);
	if (mode < 0.5) {
		vec2 p = UV - vec2(0.5, 0.82);
		p.x *= 1.0;
		float r = length(p);
		float ang = atan(p.x, -p.y);
		float tick = floor(time_phase * 14.0);
		float glow = 0.0;
		for (int i = 0; i < 4; i++) {
			float fi = float(i);
			float base = (h11(tick * 3.1 + fi * 7.7) - 0.5) * 2.4;
			float len = 0.35 + 0.45 * h11(tick + fi * 1.9);
			float jag = (h11(floor(r * 22.0) + tick * 5.0 + fi * 13.0) - 0.5) * 0.35 * r;
			float off = abs(sin(ang - base) * r - jag);
			float along = smoothstep(len, len * 0.6, r);
			glow += along * (0.0025 / (off + 0.0025)) * step(0.0, cos(ang - base));
		}
		float flash = (0.25 + 0.15 * h11(tick)) * (1.0 - smoothstep(0.0, 0.75, length(UV - 0.5)));
		float core = 0.012 / (r + 0.012);
		col = tint.rgb * (glow * 0.9 + flash + core * 0.6) + vec3(1.0) * glow * 0.35;
		col *= a;
	} else if (mode < 1.5) {
		float f = abs(dot(normalize(NORMAL), normalize(VIEW)));
		float fl = 0.85 + 0.15 * sin(time_phase * 61.0 + UV.y * 40.0);
		col = (vec3(1.0, 0.18, 0.08) * pow(f, 1.5) * 1.6 + vec3(1.0, 0.9, 0.8) * pow(f, 8.0)) * fl * a;
	} else {
		float r = length(UV - 0.5) * 2.0;
		float g = clamp(1.0 - r, 0.0, 1.0);
		float fl = 0.8 + 0.2 * sin(time_phase * 47.0);
		col = (vec3(1.0, 0.35, 0.1) * g * g + vec3(1.0, 0.95, 0.75) * pow(g, 6.0) * 1.5) * fl * a;
	}
	ALBEDO = col;
}
