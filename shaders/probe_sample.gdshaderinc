// 在 fragment 内展开，使画布内置 TEXTURE 保持在有效作用域内。
vec3 color = texture(PROBE_TEXTURE, uv).rgb;
if (near_blur > 0.0) {
	vec2 d = vec2(1.5 * near_blur) / max(ts, vec2(1.0));
	vec2 dx = vec2(d.x, 0.0);
	vec2 dy = vec2(0.0, d.y);
	vec3 cross_sum = texture(PROBE_TEXTURE, clamp(uv + dx, 0.0, 1.0)).rgb
		+ texture(PROBE_TEXTURE, clamp(uv - dx, 0.0, 1.0)).rgb
		+ texture(PROBE_TEXTURE, clamp(uv + dy, 0.0, 1.0)).rgb
		+ texture(PROBE_TEXTURE, clamp(uv - dy, 0.0, 1.0)).rgb;
	color = mix(color, cross_sum * 0.25, 0.35 * near_blur);
}
color *= exposure_gain;
