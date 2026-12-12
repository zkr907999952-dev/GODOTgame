shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, blend_mix;

// 内窥镜内容物表现（独立网格，不占用 organ.gdshader 语句预算）：
// - 液体：半透明琥珀液面，带简单菲涅尔高光；随重力「底」翻转
// - 气体：上方更亮的薄雾/气泡闪点
uniform float liquid_frac : hint_range(0.0, 1.0) = 0.0;   // 液体占管腔截面高度 0..1
uniform float gas_frac : hint_range(0.0, 1.0) = 0.0;
uniform vec3 liquid_color : source_color = vec3(0.45, 0.28, 0.12);
uniform vec3 gas_color : source_color = vec3(0.85, 0.93, 1.0);
uniform float time_phase = 0.0;

varying vec3 v_local;
varying float v_along_y;

void vertex() {
	v_local = VERTEX;
	v_along_y = VERTEX.y;
}

void fragment() {
	float lf = clamp(liquid_frac, 0.0, 1.0);
	float gf = clamp(gas_frac, 0.0, 1.0);
	// 局部 y：-r..+r，液面在 -r + 2r*lf
	float y = v_local.y;
	float r = max(length(v_local.xz), 1e-4);
	float level = mix(-r, r, lf);
	float wobble = 0.0012 * sin(time_phase * 3.1 + v_local.x * 80.0) * lf;
	level += wobble;
	bool in_liquid = lf > 0.02 && y <= level + 0.0008;
	float fres = pow(1.0 - clamp(abs(dot(normalize(VIEW), normalize(NORMAL))), 0.0, 1.0), 2.0);
	vec3 col = vec3(0.0);
	float alpha = 0.0;
	if (in_liquid) {
		col = liquid_color * (0.75 + 0.25 * fres);
		alpha = mix(0.35, 0.72, clamp(lf, 0.0, 1.0));
		// 液面附近亮边
		alpha += 0.2 * smoothstep(0.0025, 0.0, abs(y - level));
	} else if (gf > 0.02) {
		// 气体空间：淡雾 + 稀疏闪点
		float spark = step(0.97, fract(sin(dot(v_local.xz * 40.0 + time_phase, vec2(12.9898, 78.233))) * 43758.5453));
		col = gas_color * (0.55 + 0.45 * spark);
		alpha = 0.08 + 0.18 * gf + 0.25 * spark * gf;
	} else {
		discard;
	}
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.85);
	EMISSION = col * (0.15 + 0.4 * float(in_liquid) * fres);
}
