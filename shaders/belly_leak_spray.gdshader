shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

// t200u 破腹喷水：膨胀腹壁弹孔 / 手术破口喷出的微红半透明液体水流。
// 网格 = 固定拓扑单位圆管（UV.x 周向、UV.y 沿流向，脚本只建一次、所有身体共用）；节点 top_level、basis = 单位阵，
// 顶点着色器按 uniform 把圆管弯成重力抛物线（出口速度 speed 沿外法线 dir_w、重力 gravity、飞行时长 flight），
// 半径沿程散开 + 脉动；片元程序化生成流动条纹、前段连贯水柱、远端碎成水滴 / 水雾。intensity 控制整体淡入淡出。
uniform float intensity : hint_range(0.0, 1.0) = 0.0;  // 平滑后的显示强度（接近 1500 ml 时 → 0）
uniform float strength : hint_range(0.0, 1.0) = 0.0;   // 腹内压（富余量）比例：射程 / 粗细 / 连贯度
uniform float time_phase = 0.0;
uniform vec3 dir_w = vec3(0.0, 0.0, 1.0);
uniform float speed = 2.0;
uniform float flight = 0.4;
uniform float gravity = 9.8;
uniform float r0 = 0.002;
uniform float r1 = 0.012;
uniform float seed = 0.0;
uniform vec3 tint : source_color = vec3(0.86, 0.34, 0.30);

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
	float tt = t * flight;
	vec3 d = normalize(dir_w);
	float pulse = 1.0 + 0.09 * sin(time_phase * 19.0 + seed * 3.1);
	float v = speed * pulse;
	vec3 c = d * v * tt + vec3(0.0, -0.5 * gravity * tt * tt, 0.0);
	vec3 tg = normalize(d * v + vec3(0.0, -gravity * tt, 0.0));
	vec3 up = abs(tg.y) > 0.95 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	vec3 sx = normalize(cross(tg, up));
	vec3 sy = cross(sx, tg);
	c += sx * (0.006 * t * t * sin(time_phase * 11.0 + t * 7.0 + seed));
	float rr = mix(r0, r1, pow(t, 1.25)) * mix(0.45, 1.0, it) * (1.0 + 0.16 * sin(t * 38.0 - time_phase * 24.0 + seed));
	vec3 rn = sx * cos(ang) + sy * sin(ang);
	VERTEX = c + rn * rr;
	NORMAL = rn;
	v_t = t;
	v_u = UV.x;
}

void fragment() {
	float it = clamp(intensity, 0.0, 1.0);
	float s = clamp(strength, 0.0, 1.0);
	float t = v_t;
	float u = v_u;
	float ph = time_phase + seed;
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.3);
	float flow = vnoise(vec2(u * 5.0, t * 16.0 - ph * 14.0));
	float streak = vnoise(vec2(u * 13.0, t * 5.0 - ph * 21.0));
	float ripple = 0.5 + 0.5 * sin(t * 64.0 - ph * 36.0 + flow * 4.0);
	// 高压时连贯段更长；低压时很快碎成滴落
	float solid_end = mix(0.30, 0.72, s);
	float solid = 1.0 - smoothstep(solid_end - 0.12, solid_end + 0.14, t);
	float jet = solid * (0.30 + 0.45 * rim + 0.25 * flow + 0.18 * ripple * rim);
	float cell = vnoise(vec2(u * 16.0, t * 28.0 - ph * 24.0));
	float drops = smoothstep(0.60, 0.76, cell) * smoothstep(solid_end - 0.2, solid_end + 0.1, t) * (1.0 - smoothstep(0.9, 1.0, t));
	float mist = 0.18 * smoothstep(solid_end, 1.0, t) * (0.4 + 0.6 * flow);
	float head = smoothstep(0.0, 0.03, t);
	float a = (jet + drops * 0.9 + mist) * head * it;
	float spec = pow(streak, 3.0) * 0.9 + pow(rim, 3.0) * 0.7;
	vec3 base = mix(tint, tint * vec3(0.72, 0.55, 0.55), flow * 0.6);
	vec3 col = mix(base, vec3(1.0, 0.9, 0.88), clamp(spec * (0.35 + 0.65 * solid) + drops * 0.35, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(a * 0.85, 0.0, 0.92);
}
