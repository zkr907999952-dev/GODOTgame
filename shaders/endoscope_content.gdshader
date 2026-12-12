shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, blend_mix, shadows_disabled;

// 内窥镜管腔内气/液（独立网格）。局部坐标：圆管半径在 xz，沿 -Z 深入；
// 运行时把网格的局部 -Y 对齐世界重力，液体沉在 -Y，气体在上方。
uniform float liquid_frac : hint_range(0.0, 1.0) = 0.0;
uniform float gas_frac : hint_range(0.0, 1.0) = 0.0;
uniform float tube_radius = 0.0075;
uniform vec3 liquid_color : source_color = vec3(0.42, 0.26, 0.10);
uniform vec3 gas_color : source_color = vec3(0.88, 0.95, 1.0);
uniform float time_phase = 0.0;

varying vec3 v_local;

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	float lf = clamp(liquid_frac, 0.0, 1.0);
	float gf = clamp(gas_frac, 0.0, 1.0);
	if (lf < 0.02 && gf < 0.02) {
		discard;
	}
	float R = max(tube_radius, 1e-4);
	float y = v_local.y;
	// 液面高度：-R .. +R
	float level = mix(-R, R, lf);
	float wobble = 0.0009 * sin(time_phase * 2.7 + v_local.x * 55.0 + v_local.z * 40.0) * lf;
	level += wobble;
	bool in_liquid = lf > 0.02 && y <= level + 0.0006;
	float fres = pow(1.0 - clamp(abs(dot(normalize(VIEW), normalize(NORMAL))), 0.0, 1.0), 2.2);
	vec3 col;
	float alpha;
	if (in_liquid) {
		// 液体：琥珀半透明 + 液面亮边，不挡死
		float depth_k = clamp((level - y) / max(R * 2.0, 1e-4), 0.0, 1.0);
		col = liquid_color * (0.65 + 0.35 * fres) * (0.85 + 0.2 * depth_k);
		alpha = mix(0.22, 0.55, clamp(lf, 0.0, 1.0));
		alpha += 0.28 * smoothstep(0.0022, 0.0, abs(y - level));
		alpha = min(alpha, 0.62);
	} else {
		// 气体空腔：很淡的雾 + 稀疏小泡，保持能看清黏膜
		float spark = step(0.985, fract(sin(dot(v_local.xz * 70.0 + time_phase * 1.3, vec2(12.9898, 78.233))) * 43758.5453));
		col = gas_color * (0.7 + 0.3 * spark);
		alpha = 0.04 + 0.10 * gf + 0.18 * spark * gf;
		alpha = min(alpha, 0.28);
	}
	ALBEDO = col;
	ALPHA = alpha;
	EMISSION = col * (in_liquid ? (0.12 + 0.35 * fres) : (0.05 + 0.2 * gf));
}
