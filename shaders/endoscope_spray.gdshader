shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

// t193u 内窥镜头部喷射特效：灌肠 = 喷水柱（mode 0），充气 = 喷气雾锥（mode 1）。
// 网格是固定拓扑的单位锥壳（脚本只在建相机时建一次，挂在探头相机下、专用 PROBE_FX_LAYER）；
// 顶点着色器按 uniform 把锥壳伸缩成射流（半径随距离展开、水柱受轻微下垂、脉动），
// 片元着色器程序化生成流动噪声 / 水花 / 气丝 / 微尘，intensity 控制整体淡入淡出。
// 只在探头 SubViewport 里被探头摄像机渲染；无灯光、无网格重建。
uniform float mode : hint_range(0.0, 1.0) = 0.0;       // 0 = 水柱，1 = 气流
uniform float intensity : hint_range(0.0, 1.0) = 0.0;  // 平滑后的喷射强度
uniform float time_phase = 0.0;
uniform float length_m = 0.07;     // 射流全长（m）
uniform float r0 = 0.0007;         // 喷口半径
uniform float r1 = 0.006;          // 远端半径（散开）
uniform float droop = 0.004;       // 远端下垂（m，相机局部 -Y）
uniform vec3 tint_a : source_color = vec3(0.86, 0.90, 0.78);
uniform vec3 tint_b : source_color = vec3(0.95, 0.97, 1.0);

varying float v_t;
varying float v_u;

float h21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = h21(i);
	float b = h21(i + vec2(1.0, 0.0));
	float c = h21(i + vec2(0.0, 1.0));
	float d = h21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	float t = UV.y;
	float ang = UV.x * 6.2831853;
	float it = clamp(intensity, 0.0, 1.0);
	float reach = mix(0.35, 1.0, smoothstep(0.0, 0.7, it));
	float pulse = 1.0 + (mode < 0.5 ? 0.22 : 0.10) * sin(t * (mode < 0.5 ? 58.0 : 30.0) - time_phase * (mode < 0.5 ? 34.0 : 52.0) + (mode < 0.5 ? 2.0 * sin(ang * 2.0 + t * 7.0) : 0.0));
	float rr = mix(r0, r1, pow(t, mode < 0.5 ? 1.5 : 1.1)) * pulse * mix(0.55, 1.0, it);
	float z = t * length_m * reach;
	float wob = (mode < 0.5 ? 0.0016 : 0.0012) * t * sin(time_phase * 17.0 + t * 9.0);
	VERTEX = vec3(cos(ang) * rr + wob, sin(ang) * rr - droop * t * t * reach * reach * (mode < 0.5 ? 1.0 : 0.25), -z);
	v_t = t;
	v_u = UV.x;
}

void fragment() {
	float it = clamp(intensity, 0.0, 1.0);
	float t = v_t;
	float u = v_u;
	float ph = time_phase;
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.4);
	float head = smoothstep(0.0, 0.05, t);
	vec3 col;
	float a;
	if (mode < 0.5) {
		// ---- 水柱：管状（边缘亮 / 中心透）、沿流向的流动条纹 + 脉动波纹；前段连贯，远段散成水花与水雾 ----
		float flow = vnoise(vec2(u * 5.0, t * 14.0 - ph * 13.0));
		float streak = vnoise(vec2(u * 14.0, t * 4.0 - ph * 20.0));
		float ripple = 0.5 + 0.5 * sin(t * 70.0 - ph * 40.0 + flow * 4.0);
		float solid = 1.0 - smoothstep(0.38, 0.82, t);
		float bands = 0.5 + 0.5 * sin(u * 6.2831853 * 3.0 + flow * 5.0 + t * 8.0 - ph * 6.0);
		float jet = solid * (0.22 + 0.50 * rim + 0.28 * flow + 0.22 * ripple * rim + 0.18 * bands * (1.0 - rim));
		float cell = vnoise(vec2(u * 18.0, t * 26.0 - ph * 22.0));
		float drops = smoothstep(0.58, 0.74, cell) * smoothstep(0.08, 0.35, t) * (1.0 - smoothstep(0.85, 1.0, t));
		float mist = 0.22 * smoothstep(0.28, 0.8, t) * (1.0 - smoothstep(0.9, 1.0, t)) * (0.4 + 0.6 * flow);
		a = (jet + drops * 0.95 + mist) * head * it;
		float spec = pow(streak, 3.0) * 1.1 + pow(rim, 3.0) * 0.9;
		col = mix(tint_a * 0.80, vec3(1.0), clamp(spec * (0.3 + 0.7 * solid) + drops * 0.6, 0.0, 1.0)) * 1.1;
	} else {
		// ---- 气流：沿射向拉伸的半透明气丝 + 脉动波纹 + 高速微尘（冷白淡青，轻盈、无实体边缘） ----
		float wisp = vnoise(vec2(u * 14.0, t * 2.2 - ph * 30.0));
		float wisp2 = vnoise(vec2(u * 29.0 + 7.0, t * 3.4 - ph * 44.0));
		float pulse = 0.5 + 0.5 * sin(t * 34.0 - ph * 62.0 + wisp * 3.0);
		float prof = (1.0 - 0.9 * rim) * (1.0 - smoothstep(0.5, 1.0, t));
		float body = prof * (0.22 + 0.62 * wisp * wisp2 + 0.14 * pulse);
		float dust = smoothstep(0.76, 0.9, h21(floor(vec2(u * 34.0, t * 44.0 - ph * 70.0)))) * smoothstep(0.04, 0.2, t) * (1.0 - smoothstep(0.65, 1.0, t));
		a = (body + dust * 0.8) * head * it;
		col = mix(tint_b * 0.85, vec3(0.85, 1.0, 1.0), clamp(wisp * 0.8 + dust, 0.0, 1.0)) * 1.1;
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
