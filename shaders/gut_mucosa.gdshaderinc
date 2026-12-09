// 小肠黏膜（内壁）程序化细节（t128u）：环形皱襞（Kerckring 瓣）+ 绒毛绒面 + 粉橙色湿润黏膜。
// 只在 organ.gdshader 的「背面」（= 肠腔内壁，真实小肠外面是正面，见 v0468）且 uniform mucosa_on > 0.5 时调用，
// 所以透视 / 内脏模式看到的外表面、大肠、胃、食管都不受影响（它们的 mucosa_on = 0）。
// 全部是片元里的法线扰动 + 明暗（不动顶点、不加几何、不加纹理），内窥镜的管壁撑开（organ_vertex 的 scope_tube / scope_sph）原样工作。
// 坐标：沿路线毫米数 x = along × mucosa_len（along = CUSTOM0.x，在顶点里写进 varying）；
//       绕圈坐标 u = UV.x（真实小肠网格每圈 16 段、UV.x 0..1；经典小肠网格 UV 是贴图图集，不可用 → mucosa_villi = 0，只出皱襞）。
// 不含 light()：organ.gdshader 自带全精度、带保护的 light()（Mobile FP16 NaN，见 HANDOFF 第 7 节）。

uniform float mucosa_on = 0.0;
uniform float mucosa_villi = 0.0;               // 1 = 有 u 坐标：绒毛 + 弯曲 / 不完整的皱襞环
uniform float mucosa_len = 1862.0;              // along = 1 对应的路线长度（mm）：真实 1862 / 经典 1720
uniform float mucosa_circ = 35.0;               // 管腔周长（mm），绒毛格子绕圈用
uniform vec2 fold_period = vec2(5.0, 8.0);      // 皱襞间距（mm）：十二指肠 / 空肠起点 → 回肠末端
uniform vec2 fold_height = vec2(1.25, 0.20);    // 皱襞高度（mm）：高而密（空肠）→ 低而疏（远端回肠）
uniform vec2 fold_cover = vec2(1.0, 0.50);      // 出现皱襞的比例（空肠 100%，回肠末端约一半缺席）
uniform float fold_strength = 1.0;
uniform float villi_cell = 0.55;                // 绒毛格子（mm）
uniform float villi_height = 0.16;              // 绒毛高度（mm，只用来算法线倾斜）
uniform vec3 mucosa_color : source_color = vec3(0.90, 0.52, 0.45);   // 粉橙（三文鱼粉）
uniform float mucosa_wet = 0.75;

float mu_h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float mu_h21(vec2 p) {
	vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 mu_h22(vec2 p) {
	return vec2(mu_h21(p), mu_h21(p + vec2(17.3, 5.1)));
}

// nrm：视图空间法线（背面时已朝向观察者 = 朝腔内），返回扰动后的法线、颜色、粗糙度、镜面强度。
void gut_mucosa(float along, float u, vec3 vtx, inout vec3 nrm, out vec3 col, out float rough, out float spec_k) {
	float x = along * mucosa_len;
	float t = smoothstep(0.08, 1.0, along);           // 0 = 十二指肠 / 空肠起点，1 = 回肠末端
	float p0 = fold_period.x;
	float sl = (fold_period.y - p0) / max(mucosa_len, 1.0);
	float p_here = p0 + sl * x;
	// 间距随位置线性变长：相位 = ∫dx/p(x)（对数式，局部间距精确 = p_here）
	float ph = log(1.0 + sl * x / p0) / max(sl, 1e-6);
	float uu = 6.2831853 * u;
	float wob = 0.0;
	if (mucosa_villi > 0.5) {
		wob = 0.10 * sin(uu * 2.0 + 2.5 * sin(ph * 0.9));
	}
	float phw = ph + wob;
	float fi = floor(phw);
	float ff = phw - fi;
	float hr = mu_h11(fi + 1.0);
	float hr2 = mu_h11(fi * 1.7 + 11.0);
	float cover = mix(fold_cover.x, fold_cover.y, t);
	float present = step(hr, cover);
	float ridge = mix(fold_height.x, fold_height.y, pow(t, 0.8)) * (0.65 + 0.35 * hr2) * present;
	ridge *= 1.0 - 0.7 * smoothstep(0.93, 1.0, along);   // 回盲瓣前皱襞渐消
	float arc = 1.0;
	if (mucosa_villi > 0.5) {
		arc = mix(1.0, smoothstep(-0.2, 0.6, sin(uu + 6.2831853 * hr2)), 0.15 + 0.5 * t);   // 远端回肠：不完整的环
	}
	ridge *= arc * fold_strength;
	float sn = sin(3.14159265 * ff);
	float bump = sn * sn * (3.0 - 2.0 * sn);
	float dbump = 6.0 * sn * (1.0 - sn) * 3.14159265 * cos(3.14159265 * ff);
	float slope_v = clamp(ridge * dbump / p_here, -1.6, 1.6);   // mm / mm（沿管）
	float slope_u = 0.0;

	// 绒毛：六角错位格子上的小圆丘，只出法线倾斜 + 明暗；离远（像素覆盖 > 0.3 格）渐隐防闪烁
	float vil = 0.5;
	float vfade = 0.0;
	if (mucosa_villi > 0.5) {
		vec2 g = vec2(u * mucosa_circ, x) / villi_cell;
		float fw = fwidth(g.x) + fwidth(g.y);
		vfade = 1.0 - smoothstep(0.3, 0.8, fw);
		g.x += 0.5 * mod(floor(g.y), 2.0);
		vec2 gi = floor(g);
		vec2 dd = g - gi - 0.5 - (mu_h22(gi) - 0.5) * 0.30;
		float dome = max(1.0 - dot(dd, dd) / 0.16, 0.0);
		float amp = villi_height * (0.7 + 0.6 * mu_h21(gi + 7.0));
		vil = dome;
		float k = vfade * amp * (-2.0 / 0.16) / villi_cell;
		slope_u = clamp(k * dd.x, -1.2, 1.2);
		slope_v = clamp(slope_v + k * dd.y, -1.8, 1.8);
	}

	// 沿 u / 沿 x 的表面方向（视图空间，由屏幕空间导数反解，不依赖网格切线）
	vec3 dp1 = dFdx(vtx) * 1000.0;
	vec3 dp2 = dFdy(vtx) * 1000.0;
	vec2 uvm = vec2(u * mucosa_circ, x);
	vec2 d1 = dFdx(uvm);
	vec2 d2 = dFdy(uvm);
	float det = d1.x * d2.y - d1.y * d2.x;
	if (abs(det) > 1e-9) {
		float idet = 1.0 / det;
		vec3 pv = (dp2 * d1.x - dp1 * d2.x) * idet;      // 沿 x（mm）
		float lv = dot(pv, pv);
		vec3 nn = nrm;
		if (lv > 1e-10) {
			nn -= slope_v * pv * inversesqrt(lv);
		}
		if (mucosa_villi > 0.5 && slope_u != 0.0) {
			vec3 pu = (dp1 * d2.y - dp2 * d1.y) * idet;  // 沿 u（mm）
			float lu = dot(pu, pu);
			if (lu > 1e-10) {
				nn -= slope_u * pu * inversesqrt(lu);
			}
		}
		float n2 = dot(nn, nn);
		if (n2 > 1e-6 && n2 < 1e6) {
			nn *= inversesqrt(n2);
			if (dot(nn, nrm) > 0.15) {
				nrm = nn;
			}
		}
	}

	// 颜色：沟里暗而偏红，脊顶略亮；绒毛尖亮、根部暗（天鹅绒）
	float wf = clamp(ridge, 0.0, 1.0);
	vec3 c = mucosa_color;
	c *= mix(1.0, mix(0.66, 1.05, bump), wf);
	c = mix(c, c * vec3(0.96, 0.80, 0.80), (1.0 - bump) * wf * 0.45);
	c *= mix(1.0, mix(0.82, 1.06, vil), vfade);
	col = c;
	rough = clamp(0.40 - 0.18 * mucosa_wet - 0.05 * bump * wf, 0.12, 0.6);
	spec_k = 0.35 + 0.30 * mucosa_wet;
}
