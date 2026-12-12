// 消化道腔内黏膜（t128u 小肠 → t144u 全消化道 + 黏液膜）：皱襞 / 绒毛 / 小凹 + 粉橙湿润黏膜 + 黏液膜高光。
// 只在 organ.gdshader 里 mucosa_on > 0.5 且「是腔内一侧」时调用：
//   mucosa_mode 0 = 背面（真实 / 经典小肠、大肠：外表面是正面，v0468 断言过绕序）；
//   mucosa_mode 1 = UV.x ≥ 50 的内层（胃 / 食管是双层壁，内层朝腔内，是正面）。
// 外表面、子宫 / 膀胱 / 输卵管 / 卵巢 / 阴道 mucosa_on = 0，一行都不走。
//
// ★ 着色器预算（t144u，HANDOFF §7.14）：0.4.70 因 organ.gdshader 变大（小肠黏膜 +131 行）、真机 Mobile Vulkan 在
//   第一次出现 SpotLight3D 时编不过那份特化管线 → 脏器整体不显示。所以这里**只许越改越小**：
//   - 不加灯型 / render_mode / 新的 varying（只有 v_alg 一个）/ 循环 / 大数组；不要 light()（organ.gdshader 自带 FP16 防护版）；
//   - 微细节（绒毛 / 小凹 / 黏液斑）全部来自一张 128×128 平铺贴图（tools/gen_mucosa_tex.py），一次采样 3 通道 + 一次采样 alpha，
//     取代了原来每像素的哈希 / 圆丘数学（哈希 9 → 2，超越函数 10 → 约 9，语句 85 → 约 80，行数 111 → 约 105，见 HANDOFF 的对照）；
//     贴图 mipmap 自带远处渐隐，不用 fwidth；
//   - 不用 log：皱襞相位用 x / (p0 + 0.5·s·x) 近似 ∫dx/p(x)（误差 2%，间距渐变）；
//   - 全消化道共用同一段代码，差别只在 uniform（organ_rig._apply_gut_mucosa 按器官写），不会多出任何分支 / 变体。
//
// 坐标：沿路线毫米 x = along × mucosa_len（along = CUSTOM0.x，顶点里写进 varying v_alg）；绕圈 u = UV.x（× mucosa_uscale）。
//   皱襞 mucosa_axis = 0：环形，跨 x 方向（小肠 Kerckring / 大肠袋）；= 1：纵向，跨 u 方向（胃皱襞 / 食管纵褶）。
//   经典小肠网格的 UV 是贴图图集，没有可靠的绕圈坐标 → mucosa_micro = 0，只出环形皱襞。

uniform float mucosa_on = 0.0;
uniform float mucosa_mode = 0.0;
uniform float mucosa_axis = 0.0;
uniform float mucosa_len = 1862.0;              // along = 1 对应的路线长度（mm）
uniform float mucosa_circ = 35.2;               // 管腔周长（mm），= 整数 × mucosa_tile 且是 4 的倍数（贴图平铺不接缝）
uniform float mucosa_uscale = 1.0;              // UV.x 一圈 = 1 个周期的缩放（胃 0.25：UV.x 0..4）
uniform float mucosa_tile = 4.4;                // 贴图一块对应的毫米数
uniform float mucosa_micro = 0.7;               // 微细节增益：> 0 绒毛（凸），< 0 小凹，0 无
uniform vec2 fold_period = vec2(5.0, 8.0);      // 皱襞间距（mm）：起点 → 终点
uniform vec2 fold_height = vec2(1.25, 0.20);    // 皱襞高度（mm）：高而密 → 低而疏
uniform vec2 fold_cover = vec2(1.0, 0.50);      // 出现皱襞的比例
uniform float fold_strength = 1.0;
uniform vec3 mucosa_color : source_color = vec3(0.90, 0.52, 0.45);
uniform float mucosa_wet = 0.9;                 // 0..1 湿润度（粗糙度 / 高光）
uniform float mucosa_film = 0.65;               // 黏液膜覆盖（0..1）：光滑、更亮、盖住微细节
uniform sampler2D mucosa_tex : hint_normal, filter_linear_mipmap, repeat_enable;

float mu_h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

// nrm：视图空间法线（朝向观察者 = 朝腔内），返回扰动后的法线、颜色、粗糙度、镜面强度、黏液膜量。
// t191u：fl_k = 管腔扩张度（gut_press_tex.r 平滑）：皱襞随撑开变低（×1-0.75f）、间距拉宽（×1+0.6f），黏膜被撑薄 → 更亮更粉、更湿更光滑。
void gut_mucosa(float along, float uraw, vec3 vtx, inout vec3 nrm, float fl_k, out vec3 col, out float rough, out float spec_k, out float film) {
	float u = (uraw - 50.0 * step(50.0, uraw)) * mucosa_uscale;
	float x = along * mucosa_len;
	float t = smoothstep(0.08, 1.0, along);
	float xp = mix(x, u * mucosa_circ, mucosa_axis);          // 皱襞相位坐标（mm）
	float p0 = fold_period.x;
	float sl = (fold_period.y - p0) / max(mucosa_len, 1.0) * (1.0 - mucosa_axis);
	float ph = xp / ((p0 + 0.5 * sl * xp) * (1.0 + 0.6 * fl_k));
	float p_here = (p0 + sl * xp) * (1.0 + 0.6 * fl_k);
	// 贴图：斜率 + 高度（细节）与黏液膜遮罩（另一个缩放，打破重复；遮罩同时让皱襞环弯曲 / 局部缺口，不再额外算 sin）
	vec2 tc = vec2(u * mucosa_circ, x) / mucosa_tile;
	vec4 mt = texture(mucosa_tex, tc);
	float mask = texture(mucosa_tex, tc * 0.25 + vec2(0.37, 0.11)).a;
	float phw = ph + (mask - 0.5) * 0.45;
	float fi = mod(floor(phw), mix(100000.0, mucosa_circ / p0, mucosa_axis));   // 纵向皱襞：绕一圈整数道，缝处编号回绕
	float ff = phw - floor(phw);
	float hr = mu_h11(fi + 1.0);
	float hr2 = mu_h11(fi * 1.7 + 11.0);
	float ridge = mix(fold_height.x, fold_height.y, t) * (0.65 + 0.35 * hr2) * step(hr, mix(fold_cover.x, fold_cover.y, t));
	ridge *= 1.0 - 0.7 * smoothstep(0.93, 1.0, along);        // 出口 / 瓣前渐消
	ridge *= mix(1.0, smoothstep(0.25, 0.65, mask), 0.15 + 0.5 * t) * fold_strength * (1.0 - 0.75 * fl_k);   // 远端：不完整的环
	float sn = sin(3.14159265 * ff);
	float bump = sn * sn * (3.0 - 2.0 * sn);
	float slope_f = clamp(ridge * 6.0 * sn * (1.0 - sn) * 3.14159265 * cos(3.14159265 * ff) / p_here, -1.6, 1.6);

	float wf = clamp(ridge, 0.0, 1.0);
	film = clamp(mucosa_film * smoothstep(0.30, 0.75, mask + (1.0 - bump) * wf * 0.35), 0.0, 1.0);   // 黏液积在沟里
	float mg = mucosa_micro * (1.0 - 0.75 * film);            // 黏液膜盖住微细节
	vec2 ms = (mt.rg - 0.5) * 3.0 * mg;

	// 表面方向（视图空间，由屏幕空间导数反解，不依赖网格切线）
	vec3 dp1 = dFdx(vtx) * 1000.0;
	vec3 dp2 = dFdy(vtx) * 1000.0;
	vec2 uvm = vec2(u * mucosa_circ, x);
	vec2 d1 = dFdx(uvm);
	vec2 d2 = dFdy(uvm);
	float det = d1.x * d2.y - d1.y * d2.x;
	if (abs(det) > 1e-9) {
		float idet = 1.0 / det;
		vec3 pu = (dp1 * d2.y - dp2 * d1.y) * idet;        // 沿 u（mm）
		vec3 pv = (dp2 * d1.x - dp1 * d2.x) * idet;        // 沿 x（mm）
		float lu = dot(pu, pu);
		float lv = dot(pv, pv);
		vec3 nn = nrm;
		if (lu > 1e-10) {
			nn -= clamp(ms.x + slope_f * mucosa_axis, -1.8, 1.8) * pu * inversesqrt(lu);
		}
		if (lv > 1e-10) {
			nn -= clamp(ms.y + slope_f * (1.0 - mucosa_axis), -1.8, 1.8) * pv * inversesqrt(lv);
		}
		float n2 = dot(nn, nn);
		if (n2 > 1e-6 && n2 < 1e6) {
			nn *= inversesqrt(n2);
			if (dot(nn, nrm) > 0.15) {
				nrm = nn;
			}
		}
	}

	// 颜色：沟里暗偏红、脊顶略亮；微细节高处亮、低处暗（绒毛尖亮根暗 / 小凹发暗）；黏液膜处偏亮偏透
	vec3 c = mucosa_color;
	c *= mix(1.0, mix(0.66, 1.05, bump), wf);
	c = mix(c, c * vec3(0.96, 0.80, 0.80), (1.0 - bump) * wf * 0.45);
	c *= mix(1.0, mix(0.82, 1.06, mt.b), clamp(abs(mucosa_micro), 0.0, 1.0) * (1.0 - 0.6 * film));
	c = mix(c, c * vec3(1.06, 1.02, 1.0) + vec3(0.025), film * 0.4);
	col = mix(c, c * vec3(1.08, 0.84, 0.86) + vec3(0.07, 0.01, 0.01), fl_k * 0.55);
	rough = clamp(mix(mix(0.40, 0.26, mucosa_wet), 0.13, film * mucosa_wet) - 0.04 * bump * wf - 0.10 * fl_k, 0.12, 0.55);
	spec_k = 0.40 + 0.35 * film * mucosa_wet + 0.10 * mucosa_wet + 0.30 * fl_k;
}
