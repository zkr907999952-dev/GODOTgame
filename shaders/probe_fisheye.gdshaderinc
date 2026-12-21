// t146u 内窥镜画面轻微鱼眼（桶形畸变）——HUD 小窗 / 全屏（canvas_item）和无线显示器屏幕（spatial unshaded）共用。
// 不打光、不加灯，仅处理显示层。强度常量在 scripts/fx/probe_fisheye.gd STRENGTH。
// uv ∈ [0,1]²；k = 强度；aspect = 纹理宽 / 高（圆形畸变）。返回采样 uv（已钳到 [0,1]），mask = 角上渐暗（0..1）。
// 映射：长边中点不动，中心放大 (1 + k·L²) 倍（L = 长边 / 短边），越靠边越压缩；角落超出画面的一小块渐暗成黑色暗角。
uniform bool optics_on = true;
uniform float exposure_gain = 1.0;
uniform float near_blur = 0.0;

vec2 probe_fisheye_uv(vec2 uv, float k, float aspect, out float mask) {
	float a = (aspect > 0.01 && aspect < 100.0) ? aspect : 1.0;
	float kk = clamp(k, 0.0, 1.0);
	vec2 c = uv * 2.0 - 1.0;
	c.x *= max(a, 1.0);
	c.y *= max(1.0 / a, 1.0);
	float r2 = min(dot(c, c), 8.0);
	float L = max(a, 1.0 / a);   // 长边半长（圆形坐标）
	vec2 s = c * (1.0 + kk * r2) / (1.0 + kk * L * L);
	s.x /= max(a, 1.0);
	s.y /= max(1.0 / a, 1.0);
	vec2 o = s * 0.5 + 0.5;
	// NaN / 越界保护：NaN → 画面中心 + 黑；越出画面 → 黑（暗角）
	bool bad = any(isnan(o)) || any(isinf(o));
	if (bad) {
		o = vec2(0.5);
	}
	vec2 over = max(max(-o, o - 1.0), vec2(0.0));
	float edge = max(over.x, over.y);
	mask = bad ? 0.0 : 1.0 - smoothstep(0.0, 0.02, edge);
	float rr = sqrt(max(r2, 0.0));
	// 保留越界淡出，镜头衰减替换旧径向暗角，避免叠乘。
	if (optics_on) {
		mask *= 1.0 - 0.20 * smoothstep(0.30, 1.15, rr);
	} else {
		mask *= 1.0 - 0.35 * smoothstep(1.0, 1.45, rr);
	}
	return clamp(o, vec2(0.0), vec2(1.0));
}
