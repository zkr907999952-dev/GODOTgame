// 躯干皮肤（PurpleDress / Skin）：复刻导入的 StandardMaterial3D + 腹壁透视挖孔（网页 attachXray punch 材质）
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/organ_common.gdshaderinc"
#include "res://shaders/organ_common_extra.gdshaderinc"
#include "res://shaders/skin_common.gdshaderinc"
#define SAFE_LIGHT_F0 0.0207
#include "res://shaders/safe_light.gdshaderinc"

// t240u：透视窗内可见的腹壁背面。source_color 让 GLES 与 Mobile 各自按工作色域取色。
uniform vec3 lining_color : source_color = vec3(0.62, 0.36, 0.29);

void fragment() {
	// Mobile 深度预通道对 fragment 丢弃像素往往不打孔，透视窗口被不透明深度挡住、内脏全被挡住。
	// ALPHA_SCISSOR 走裁切管线，Forward+ / Mobile 都能正确写深度。fragment 里不能用 return。
	float hole = xray_hole(v_ab);
	float bw = ball_wound(v_ab);
	bool cut = fp_clipped(v_wp, CAMERA_VISIBLE_LAYERS) || hole > 0.07 || bw > 0.55 || anus_hole_cut(v_ab);
	ALPHA = cut ? 0.0 : 1.0;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	if (!cut) {
		skin_surface(UV, ALBEDO, METALLIC, ROUGHNESS, SPECULAR, AO, NORMAL_MAP, NORMAL_MAP_DEPTH);
		if (!FRONT_FACING && xray > 0.001) {
			// 膨腹后两侧露出的内壁仍要封底。保留受光明暗，给遮光区一层柔和底色。
			// belly_b.w 在 3% 膨胀就饱和，用截面半宽平滑过渡，避免刚充气就跳色。
			float k = belly_b.w * smoothstep(0.10, 0.13, belly_b.x);
			k *= smoothstep(xray_y0 - 0.05, xray_y0, v_ab.y)
				* (1.0 - smoothstep(xray_y1, xray_y1 + 0.05, v_ab.y));
			ALBEDO = mix(cavity_color, lining_color, k);
			EMISSION = lining_color * (0.55 * k);
			METALLIC = 0.0;
			ROUGHNESS = 0.55;
			NORMAL_MAP_DEPTH *= 1.0 - k;
		}
		if (bw > 0.12) {
			ALBEDO = mix(ALBEDO, cavity_color, smoothstep(0.12, 0.55, bw));
		}
		float nb = navel_blush_w(v_ab);
		if (nb > 0.002) {
			ALBEDO = mix(ALBEDO, navel_blush_color, nb * 0.62);
		}
		if (v_wound > 0.002) {
			// 唇缘处深红，几毫米内平滑过渡回正常皮肤；略湿润。
			float wk = smoothstep(0.0, 1.0, v_wound);
			ALBEDO = mix(ALBEDO, wound_tint_color * mix(1.35, 0.85, wk), wk * 0.92);
			ROUGHNESS = mix(ROUGHNESS, 0.38, wk);
		}
		AO_LIGHT_AFFECT = 0.0;
	}
}
