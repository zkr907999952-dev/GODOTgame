shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_premul_alpha, shadows_disabled;

// 内窥镜肠内内容物（0.4.84 重做）：探头摄像机前的全屏四边形，读场景深度还原肠壁世界坐标，
// 在「世界水平」液面（world Y = liquid_level）处解析求交：
//   液体 = 沿视线的水下吸收（清液/淡黄）+ 液面反光/涟漪/弯月面亮线 + 水线泡沫；
//   气体 = 世界空间缓慢上升的细小气泡 + 薄雾 + 充气压力下肠壁的掠射光感。
// t191u 肠腔撑开：随 expand / tension 叠加 —— 黏膜被撑薄的湿润镜面热点 + 掠射绷紧光泽、透红与细血管网显露（近处肠壁）、
//   远处管腔加深（纵深感）、液面以上的明亮气腔穹顶；气泡随扩张更活跃。全部在本全屏四边形里，不占 organ.gdshader 预算。
// 无网格重建、无灯光；仅在探头 SubViewport 里被探头摄像机渲染（专用层）。
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float liquid_level = 0.0;        // 世界 Y（m）
uniform float liquid_amt : hint_range(0.0, 1.0) = 0.0;
uniform float gas_amt : hint_range(0.0, 1.0) = 0.0;
uniform float pressure : hint_range(0.0, 1.0) = 0.0;
uniform float time_phase = 0.0;
// t191u：管腔扩张度 0..1（=压力占容比）、黏膜绷紧度（expand^1.3）、有效管腔半径（m）
uniform float expand : hint_range(0.0, 1.0) = 0.0;
uniform float tension : hint_range(0.0, 1.0) = 0.0;
uniform float lumen_rad = 0.0065;
// t193u：内窥镜喷水 / 喷气强度（0..1，平滑）与镜头水珠湿润度（松开后略慢于喷射褪去）
uniform float spray_water : hint_range(0.0, 1.0) = 0.0;
uniform float spray_air : hint_range(0.0, 1.0) = 0.0;
uniform float lens_wet : hint_range(0.0, 1.0) = 0.0;
uniform vec3 liquid_color : source_color = vec3(0.78, 0.74, 0.38);
uniform vec3 gas_color : source_color = vec3(0.86, 0.93, 1.0);

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// 世界空间气泡层：q 上升，返回 x=环边亮度 y=高光
vec2 bubbles(vec3 p, float cs, float dens, float t) {
	vec3 q = p / cs;
	q.y -= t * 0.45;
	q.x += 0.18 * sin(t * 0.8 + q.y * 1.7);
	vec3 id = floor(q);
	vec3 f = fract(q);
	float h0 = hash13(id);
	if (h0 > dens) {
		return vec2(0.0);
	}
	float h1 = hash13(id + 17.1);
	float h2 = hash13(id + 53.7);
	vec3 c = vec3(0.3 + 0.4 * h1, 0.3 + 0.4 * h2, 0.3 + 0.4 * fract(h1 * 7.3 + h2));
	float r = 0.12 + 0.2 * h2;
	vec3 dv = f - c;
	float d = length(dv);
	float rim = smoothstep(r * 0.5, r, d) * (1.0 - smoothstep(r * 0.95, r * 1.12, d));
	float hl = (1.0 - smoothstep(0.0, r * 0.35, length(dv.xy - vec2(-0.35, 0.4) * r))) * step(d, r);
	return vec2(rim, hl);
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float la = clamp(liquid_amt, 0.0, 1.0);
	float ga = clamp(gas_amt, 0.0, 1.0);
	float ex = clamp(expand, 0.0, 1.0);
	float tk = clamp(tension, 0.0, 1.0);
	float dz = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, dz);
	vec4 vp = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vp.xyz /= vp.w;
	vec3 C = INV_VIEW_MATRIX[3].xyz;
	vec3 P = (INV_VIEW_MATRIX * vec4(vp.xyz, 1.0)).xyz;
	vec3 vray = normalize(vp.xyz);
	if (dz < 1e-6) {
		// 无几何（管腔深处）：取一个有限远的点，保证雾/水仍有长度
		vec4 vf = vec4(vray * 0.25, 1.0);
		P = (INV_VIEW_MATRIX * vf).xyz;
	}
	vec3 rd = P - C;
	float D = max(length(rd), 1e-5);
	vec3 d = rd / D;
	float t = time_phase;

	vec3 acc = vec3(0.0);   // 预乘颜色
	float a = 0.0;          // 累计不透明度

	// ---------- 液体 ----------
	if (la > 0.005) {
		float L = liquid_level;
		float sdist = abs(d.y) > 1e-5 ? (L - C.y) / d.y : 1e9;
		bool cam_in = C.y < L;
		float t0 = 0.0;
		float t1 = 0.0;
		bool surf = false;
		if (cam_in) {
			t1 = D;
			if (d.y > 0.0 && sdist < D) {
				t1 = sdist;
				surf = true;
			}
		} else if (d.y < 0.0 && sdist < D) {
			t0 = sdist;
			t1 = D;
			surf = true;
		}
		float plen = min(max(t1 - t0, 0.0), 0.08);
		// 水下吸收：越深越浓，封顶，避免糊死
		float wa = (1.0 - exp(-plen * 55.0)) * 0.78;
		vec3 wcol = liquid_color * mix(1.0, 0.55, wa);
		acc += wcol * wa;
		a += wa;
		if (surf) {
			vec3 S = C + d * sdist;
			// 涟漪：几组方向不同的小波叠加，解析梯度作法线扰动
			vec2 sp = S.xz;
			float amp = 0.10 + 0.10 * ga + 0.34 * spray_water + 0.20 * spray_air;
			float g1 = cos(sp.x * 420.0 + sp.y * 170.0 + t * 2.3);
			float g2 = cos(sp.x * -230.0 + sp.y * 380.0 + t * 1.7);
			float g3 = cos(sp.x * 610.0 + sp.y * -90.0 - t * 3.1);
			vec3 n = normalize(vec3(-(g1 * 420.0 + g2 * -230.0 + g3 * 610.0) * 0.00028 * amp * 10.0,
				1.0,
				-(g1 * 170.0 + g2 * 380.0 + g3 * -90.0) * 0.00028 * amp * 10.0));
			// 喷射搅动：高频细碎涟漪（喷水 → 冲击水花，喷气 → 吹动波纹）
			float chop = spray_water + 0.7 * spray_air;
			if (chop > 0.01) {
				float g4 = cos(sp.x * 980.0 + sp.y * 740.0 + t * 13.0);
				float g5 = cos(sp.x * -760.0 + sp.y * 910.0 - t * 17.0);
				n = normalize(n + vec3(-(g4 * 980.0 - g5 * 760.0), 0.0, -(g4 * 740.0 + g5 * 910.0)) * 0.00016 * chop);
			}
			if (cam_in) {
				n = -n;
			}
			float nd = abs(dot(n, d));
			float fres = 0.04 + 0.96 * pow(1.0 - nd, 3.0);
			float sa = clamp(0.16 + 0.6 * fres, 0.0, 0.8);
			// 探头灯在镜头处：镜面热点 = n·(-d)，随距离衰减
			float spec = pow(clamp(dot(n, -d), 0.0, 1.0), 55.0) / (1.0 + pow(sdist * 38.0, 2.0));
			vec3 sky = vec3(0.62, 0.72, 0.80);
			vec3 srgb = (sky * fres * 0.9 + liquid_color * 0.18 + vec3(1.0, 0.98, 0.92) * spec * 1.6);
			if (cam_in) {
				sa = clamp(0.25 + 0.55 * fres, 0.0, 0.85);
				srgb = sky * (0.35 + 0.5 * fres);
			}
			// 弯月面：靠近肠壁交线处的亮边 + 水线泡沫
			float sd = length(S - P);
			float men = (1.0 - smoothstep(0.0, 0.0045, sd));
			srgb += vec3(0.9, 0.9, 0.8) * men * 0.22;
			vec2 fb = bubbles(S + vec3(0.0, 0.0, 0.0), 0.0016, 0.55, t * 0.2);
			float foam = (fb.x * 0.8 + fb.y) * men * (0.35 + 0.65 * ga + 1.1 * spray_water + 0.4 * spray_air);
			// 水花泛白：喷水时液面整体泛起白色飞沫
			vec2 sb = bubbles(S, 0.0011, 0.7, t * 1.6);
			srgb += vec3(0.97) * (sb.x * 0.5 + sb.y) * spray_water * 0.55;
			sa = clamp(sa + (sb.x + sb.y) * spray_water * 0.25, 0.0, 0.95);
			srgb += vec3(0.95) * foam;
			sa = clamp(sa + foam * 0.5 + men * 0.12, 0.0, 0.9);
			acc = srgb * sa * 0.9 + acc * (1.0 - sa);
			a = sa + a * (1.0 - sa);
		}
		// 肠壁水线：贴壁的细亮弯月线 + 泡沫带
		float wy = P.y - L;
		if (dz >= 1e-6 && abs(wy) < 0.004) {
			float line = (1.0 - smoothstep(0.0, 0.0007, abs(wy - 0.0002)));
			vec2 wb = bubbles(P, 0.0014, 0.6, t * 0.15);
			float band = smoothstep(-0.0012, 0.0004, wy) * (1.0 - smoothstep(0.0008, 0.0032, wy));
			float wf = (wb.x * 0.7 + wb.y) * band * (0.3 + 0.7 * ga);
			float wl = line * 0.5 + wf;
			acc += vec3(0.95, 0.96, 0.9) * wl * 0.8;
			a = clamp(a + wl * 0.25, 0.0, 1.0);
		}
		// 水中细气泡（与气量成正比，缓慢上升）
		float bd = 0.05 + 0.5 * ga + 0.2 * ex * ga + 0.5 * spray_air + 0.25 * spray_water;
		float bacc = 0.0;
		float bhl = 0.0;
		for (int i = 0; i < 4; i++) {
			float tt = 0.006 + 0.0085 * float(i * i + i);
			if (tt > t0 && tt < t1) {
				vec2 b = bubbles(C + d * tt, 0.0042, bd, t * (1.0 + 1.8 * spray_air + 0.6 * spray_water));
				bacc += b.x;
				bhl += b.y;
			}
		}
		acc += vec3(0.92, 0.97, 1.0) * (bacc * 0.55 + bhl * 0.9);
		a = clamp(a + (bacc * 0.3 + bhl * 0.4), 0.0, 1.0);
	}

	// ---------- 气体 ----------
	if (ga > 0.005) {
		// 液面以上的气腔里：空气中缓慢飘升的微小颗粒/泡
		float bacc2 = 0.0;
		for (int j = 0; j < 4; j++) {
			float tt2 = 0.005 + 0.0075 * float(j * j + j);
			if (tt2 < D) {
				vec3 pp = C + d * tt2;
				bool inw = la > 0.005 && pp.y < liquid_level;
				if (!inw) {
					vec2 b2 = bubbles(pp + vec3(3.7, 1.3, 9.1), 0.0035, 0.1 + 0.28 * ga + 0.12 * ex, t * (0.8 + 0.6 * ex));
					bacc2 += b2.x * 0.5 + b2.y;
				}
			}
		}
		acc += gas_color * bacc2 * 0.5;
		a = clamp(a + bacc2 * 0.25, 0.0, 1.0);
		// 薄雾：随气量，沿视线积累
		float mist = (1.0 - exp(-min(D, 0.2) * 14.0)) * 0.16 * ga;
		acc += gas_color * mist * 0.8;
		a = a + (1.0 - a) * mist;
		// 充气扩张光感：肠壁在高压下绷紧，掠射角出现冷白光泽
		if (dz >= 1e-6) {
			vec3 nw = normalize(cross(dFdx(P), dFdy(P)));
			float gl = pow(1.0 - clamp(abs(dot(nw, d)), 0.0, 1.0), 2.2);
			float sheen = gl * (0.10 + 0.34 * pressure) * ga;
			acc += gas_color * sheen;
			a = clamp(a + sheen * 0.3, 0.0, 1.0);
		}
	}

	// ---------- t191u 肠腔撑开 ----------
	if (ex > 0.01) {
		bool under = la > 0.005 && C.y < liquid_level;
		if (dz >= 1e-6) {
			vec3 nw2 = normalize(cross(dFdx(P), dFdy(P)));
			float ndv = clamp(abs(dot(nw2, d)), 0.0, 1.0);
			float near = 1.0 - smoothstep(0.015, 0.09, D);
			bool dry = !(la > 0.005 && P.y < liquid_level);
			// 被撑薄的黏膜：透红 + 细血管网（世界空间，毫米级，三组扭曲正弦取最小 → 分叉细线）
			vec3 q = P * 650.0;
			float w1 = abs(sin(q.x * 1.65 + q.y * 0.45 + q.z * 0.85 + 1.3 * sin(q.y * 0.7 + q.z * 0.3)));
			float w2 = abs(sin(q.y * 2.15 - q.x * 0.55 + q.z * 0.35 + 1.1 * sin(q.x * 0.9)));
			float w3 = abs(sin(q.z * 1.9 + q.x * 0.7 - q.y * 0.4));
			float veins = smoothstep(0.935, 0.995, 1.0 - min(w1, min(w2, w3)));
			float vk = veins * near * tk * (dry ? 0.6 : 0.3) * (1.0 - a);
			acc += vec3(0.40, 0.02, 0.05) * vk;
			a += vk;
			float flush = 0.12 * tk * near * (1.0 - a);
			acc += vec3(0.86, 0.32, 0.30) * flush;
			a += flush;
			// 绷紧的湿润表面：探头灯在镜头处 → 正对处镜面热点（随距离衰减）+ 掠射冷白光泽
			float hot = pow(ndv, 28.0) / (1.0 + pow(D * 26.0, 2.0));
			float graz = pow(1.0 - ndv, 2.4);
			float sh = (hot * 0.85 + graz * 0.22) * (0.25 + 0.75 * tk) * ex * (dry ? 1.0 : 0.4);
			acc += vec3(1.0, 0.97, 0.94) * sh * 0.65;
			a = clamp(a + sh * 0.18, 0.0, 1.0);
		}
		// 管腔纵深：远处更暗（像被吹胀的长管道），近处不受影响
		float deep = smoothstep(lumen_rad * 5.0, lumen_rad * 28.0, D) * 0.38 * ex;
		a = a + (1.0 - a) * deep;
		acc *= 1.0 - deep * 0.5;
		// 液面以上的明亮扩张气腔穹顶
		if (!under) {
			float dome = smoothstep(0.05, 0.85, d.y) * ex * (0.05 + 0.10 * ga);
			acc += gas_color * dome;
			a = clamp(a + dome * 0.3, 0.0, 1.0);
		}
	}

	// ---------- t193u 镜头水珠：喷水时画面边缘附着的小水珠（折射亮边 + 高光），随 lens_wet 淡出 ----------
	if (lens_wet > 0.01) {
		vec2 suv = SCREEN_UV;
		vec2 gsz = vec2(9.0, 7.0);
		vec2 gp = suv * gsz;
		vec2 gid = floor(gp);
		vec2 gf = fract(gp);
		float hh = hash13(vec3(gid, 3.7));
		float edgew = smoothstep(0.22, 0.62, length((suv - 0.5) * vec2(1.25, 1.0)) * 1.5);
		if (hh < lens_wet * (0.25 + 0.75 * edgew) * 0.9) {
			vec2 cc = vec2(0.3 + 0.4 * hash13(vec3(gid, 9.1)), 0.3 + 0.4 * hash13(vec3(gid, 21.3)));
			float rr = 0.10 + 0.14 * hash13(vec3(gid, 33.7));
			vec2 dv = (gf - cc) * vec2(1.0, 1.15);
			float dd = length(dv);
			float body = 1.0 - smoothstep(rr * 0.8, rr, dd);
			float ring = smoothstep(rr * 0.45, rr * 0.95, dd) * body;
			float hl = (1.0 - smoothstep(0.0, rr * 0.28, length(dv - vec2(-0.3, -0.34) * rr))) * body;
			acc += vec3(0.9, 0.95, 1.0) * (ring * 0.35 + hl * 0.9) * lens_wet;
			float da = body * 0.10 + ring * 0.16 + hl * 0.4;
			a = clamp(a + da * lens_wet, 0.0, 1.0);
		}
		float haze = smoothstep(0.35, 0.75, length((suv - 0.5) * vec2(1.25, 1.0)) * 1.5) * 0.07 * lens_wet;
		acc += vec3(0.85, 0.92, 0.95) * haze;
		a = clamp(a + haze, 0.0, 1.0);
	}

	ALBEDO = acc;
	ALPHA = clamp(a, 0.0, 1.0);
}
