// 体内脏器（大肠/小肠/子宫/膀胱/卵巢…）：湿润、微透光的粉红组织。
// 顶点：肠蠕动（网页 GutPeristalsis）+ 击腹冲击波（BellyStrike，仅肠）+ 拖拽软组织位移（organs soft=0.82）+ 特写果冻挤开。
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://shaders/organ_common.gdshaderinc"
#include "res://shaders/organ_vertex.gdshaderinc"
// t128u：小肠黏膜（内壁皱襞 / 绒毛 / 湿润粉橙），只在 mucosa_on > 0.5 的小肠材质、背面（腔内）生效。
#include "res://shaders/gut_mucosa.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_tex = false;
uniform vec4 base_color : source_color = vec4(0.77, 0.47, 0.42, 1.0);
uniform float roughness = 0.48;
uniform float normal_scale = 0.9;
// 0.4.63：法线贴图开关。真机 Mobile 默认关（organ_rig 按平台设），桌面开。
uniform bool nmap_on = true;
uniform float wet = 0.45;
// 0.4.56（GB-29）：胃 / 食管内壁（UV.x ≥ 50）乘黏膜色；其它器官 UV.x < 50，不受影响。
uniform vec3 inner_tint : source_color = vec3(1.0);
uniform float vessel_amp = 0.0;
// 子宫渐进物理化：沿宫颈→宫底的 along 大于 cut 的静态网格隐藏，交给柔体。
uniform float uterus_phys_on = 0.0;
uniform float uterus_phys_cut = 2.0;
uniform vec3 uterus_phys_origin = vec3(0.0);
uniform vec3 uterus_phys_axis = vec3(0.0, 1.0, 0.0);
uniform float uterus_phys_blend = 0.01;
// 肠道伤痕（网页 GutHealth 掉血变红）：xyz = ab-local，w = 程度
uniform vec4 dmg[12];
varying vec3 v_l0;
varying vec3 v_ab;
varying float v_eat;
varying float v_phys_hide;
varying float v_deform;
varying vec3 v_rad;    // 0.4.84：CUSTOM0.yzw 肠壁径向，穿孔孔洞按它定朝向
varying float v_alg;   // t128u：CUSTOM0.x（along），小肠黏膜沿路线毫米坐标用
// 0.4.51 肠段高亮：gut_hl = (along 下界, 上界, 强度, 0)，按 CUSTOM0.x（体内 along；悬挂肠段也写体内对应 along）判断。
uniform vec4 gut_hl = vec4(0.0);
varying float v_hl;

void vertex() {
	v_alg = CUSTOM0.x;
	v_eat = 0.0;
	v_phys_hide = 0.0;
	v_rad = CUSTOM0.yzw;
	v_hl = 0.0;
	if (is_gut && gut_hl.z > 0.0) {
		// 体内网格与体外悬挂肠段（GutRope，CUSTOM0.x = 对应的体内 along）同一判断
		v_hl = step(gut_hl.x, CUSTOM0.x) * step(CUSTOM0.x, gut_hl.y);
	}
	float eat0 = 0.0;
	vec3 gc = VERTEX - CUSTOM0.yzw;   // t210u A：截面中心（静止径向；扯直段下面按 kpc 退回顶点）
	float kpc = 0.0;
	VERTEX = organ_pre_vertex_ax(VERTEX, CUSTOM0, is_gut ? cross(NORMAL, TANGENT) : vec3(0.0), eat0);
	v_eat = eat0;
	if (is_gut && gut_pull0.w > 0.0) {
		vec3 ax_g = cross(NORMAL, TANGENT);
		vec3 s_g;
		vec3 tn_g;
		float kg = gut_pull_eval(CUSTOM0, ax_g, s_g, tn_g);
		kpc = kg;
		if (kg > 0.0) {
			vec3 axn = normalize(ax_g);
			NORMAL = normalize(mix(NORMAL, gut_pull_rot(axn, tn_g, NORMAL), kg));
			TANGENT = normalize(mix(TANGENT, gut_pull_rot(axn, tn_g, TANGENT), kg));
		}
	}
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 l = to_ab(wp);
	v_l0 = l;

	{
		vec3 n_w = normalize(mat3(MODEL_MATRIX) * NORMAL);
		_shell_n = vec3(dot(n_w, ab_right), dot(n_w, ab_up), dot(n_w, ab_fwd));
	}
	if (uterus_phys_on > 0.5) {
		float al = dot(l - uterus_phys_origin, uterus_phys_axis);
		float bl = max(uterus_phys_blend, 1e-4);
		v_phys_hide = smoothstep(uterus_phys_cut - bl, uterus_phys_cut + bl * 0.15, al);
	}
	// 0.4.37：脏器顶点位移整段移到 organ_vertex.gdshaderinc，断面拷贝走同一条路径。
	vec3 off = organ_offsets(l, gut_spread.x > 0.5 ? mix(to_ab((MODEL_MATRIX * vec4(gc, 1.0)).xyz), l, kpc) : l, NORMAL);
	if (uinf_a.w > 0.0) {
		// 子宫气球椭球：法线取椭球梯度（保持原朝向：宫腔内面仍朝里），按重映射强度混合
		vec3 ug = (l + off - uinf_b.xyz) / max(uinf_e.xyz * uinf_e.xyz, vec3(1e-6));
		ug = normalize(ug + vec3(0.0, 1e-7, 0.0)) * (dot(_shell_n, ug) < 0.0 ? -1.0 : 1.0);
		float uw = uinf_a.w * smoothstep(0.003, uinf_p.w, length(l + off - uinf_p.xyz));
		NORMAL = normalize(mix(NORMAL, transpose(mat3(MODEL_MATRIX)) * ab_dir_to_world(ug), uw));
	}
	vec3 off_w = ab_dir_to_world(off);
	wp += off_w;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off_w;
	vec3 dw = organ_contain_delta(wp);
	if (dot(dw, dw) > 1e-12) {
		wp += dw;
		VERTEX += inverse(mat3(MODEL_MATRIX)) * dw;
	}
	v_deform = 0.0;
	if (dilate_p.x > 0.001 || dilate_s01.y > dilate_s01.x + 1e-5 || uter_ball_p.x > 0.001 || fundus_lift > 0.001 || prol_o.w > 0.5) {
		v_deform = 1.0;
		// 0.4.39（t104u）：阴道被撑开 / 顶升时，旧法线在片段里靠 dFdx/dFdy 逐三角面求一次，看起来像多边形。
		// 改成顶点级：在切平面取两个邻点，走同一条位移链，用位移后的叉积当平滑法线，交给光栅插值。
		// 只对阴道类材质、只在形变时多算两次位移；脱垂外翻（prol_o.w>0.5）仍走旧路径。
		if (!is_gut && !is_uterus && !rigid_follow && prol_o.w <= 0.5) {
			vec3 nab = normalize(_shell_n + vec3(0.0, 1e-7, 0.0));
			vec3 rf = abs(nab.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
			vec3 t1 = normalize(cross(nab, rf));
			vec3 t2 = cross(nab, t1);
			vec3 la = l + t1 * 0.003;
			vec3 lb = l + t2 * 0.003;
			vec3 na = NORMAL;
			vec3 nb = NORMAL;
			vec3 pa = la + organ_offsets(la, la, na);
			vec3 pb = lb + organ_offsets(lb, lb, nb);
			vec3 dn = cross(pa - (l + off), pb - (l + off));
			if (dot(dn, dn) > 1e-14) {
				dn = normalize(dn);
				if (dot(dn, nab) < 0.0) {
					dn = -dn;
				}
				NORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * ab_dir_to_world(dn));
				v_deform = 2.0;
			}
		}
	}
	v_ab = to_ab(wp);
}

void fragment() {
	if (v_eat > 0.62) {
		discard;
	}
	if (v_phys_hide > 0.62) {
		discard;
	}
	// 0.4.42：丢掉扩张器管腔里的阴道弦面，镜头才能看到内壁。
	if (!is_gut && !is_uterus && !rigid_follow && shell_classify > 0.5) {
		if (speculum_lumen_sdf(v_ab) < -0.002) {
			discard;
		}
	}
	// 断面切片着色器会丢掉插入物占用的宫壁像素；主视图（含透视）必须保留包住球体的宫壁，否则会破面。
	vec3 c = base_color.rgb;
	if (use_tex) {
		c = texture(albedo_tex, UV).rgb * base_color.rgb;
		if (UV.x > 50.0) {
			c *= inner_tint;
		}
	}
	bool nmap_ok = use_tex && nmap_on && v_deform < 0.5;
	if (v_deform > 1.5) {
	} else if (v_deform > 0.5) {
		// 扩张/脱垂后用屏幕空间导数重算法线，避免原 NORMAL/NORMAL_MAP 和变形后的面打架、破面发黑。
		vec3 ng = cross(dFdx(VERTEX), dFdy(VERTEX));
		float ng2 = dot(ng, ng);
		if (ng2 > 1e-10) {
			ng *= inversesqrt(ng2);
			if (dot(ng, NORMAL) < 0.0) {
				ng = -ng;
			}
			NORMAL = ng;
		}
	}
	// 0.4.57：真机 Mobile 半精度下蒙皮+法线贴图偶发 NORMAL 非有限/接近 0，
	// GGX 高光算出 NaN → 片元纯黑斑（桌面/llvmpipe 复现不了）。比较式对 NaN 为假。
	{
		float n2 = dot(NORMAL, NORMAL);
		if (!(n2 > 1e-8)) {
			NORMAL = vec3(0.0, 0.0, 1.0);
			nmap_ok = false;
		} else {
			NORMAL *= inversesqrt(n2);
		}
	}
	// 0.4.63（t153u 黑斑）：不再写 NORMAL_MAP。引擎内置的法线贴图路径会 normalize(插值 TANGENT/BINORMAL)，
	// 切线在接缝 / 变形处插值到 0 时得 NaN，即使 NORMAL_MAP_DEPTH = 0 也会 0×NaN = NaN → 光照 NaN → 纯黑 (0,0,0)。
	// 这里手动做 TBN，切线 / 副切线 / 结果任何一个退化或非有限就保留几何法线。
	if (nmap_ok) {
		vec3 nm = texture(normal_tex, UV).rgb * 2.0 - 1.0;
		nm.z = sqrt(max(0.0, 1.0 - dot(nm.xy, nm.xy)));
		float t2 = dot(TANGENT, TANGENT);
		float b2 = dot(BINORMAL, BINORMAL);
		if (t2 > 1e-6 && b2 > 1e-6) {
			vec3 pn = TANGENT * (inversesqrt(t2) * nm.x) + BINORMAL * (inversesqrt(b2) * nm.y) + NORMAL * nm.z;
			pn = mix(NORMAL, pn, clamp(normal_scale, 0.0, 1.5));
			float p2 = dot(pn, pn);
			if (p2 > 1e-6 && p2 < 1e6) {
				pn *= inversesqrt(p2);
				if (dot(pn, NORMAL) > 0.05) {
					NORMAL = pn;
				}
			}
		}
	}
	float hurt = 0.0;
	for (int i = 0; i < 12; i++) {
		if (dmg[i].w <= 0.0) continue;
		vec3 dd = v_l0 - dmg[i].xyz;
		hurt = max(hurt, dmg[i].w * exp(-dot(dd, dd) / (0.03 * 0.03)));
	}
	hurt = max(hurt, ball_hurt(v_l0) * 0.9);
	// 0.4.84：肠壁损伤（贴图 b 通道 = 1-hp/100）直接驱动本体变红 → 暗红 → 紫红；a 通道 / 第 1 行 = 断裂缺口 / 穿孔孔洞（discard + 暗红创缘）。
	float dmg_k = 0.0;
	float hole = -1.0;
	float mu_x = 0.0;
	float jg = sin(v_l0.x * 520.0 + v_l0.y * 410.0) + sin(v_l0.z * 470.0 - v_l0.x * 330.0);
	if (is_gut) {
		vec4 gq = texture(gut_press_tex, vec2(clamp(v_alg, 0.0, 1.0), 0.25));
		vec4 gh = texture(gut_press_tex, vec2(clamp(v_alg, 0.0, 1.0), 0.75));
		float sd = dot(v_rad, gh.rgb * 2.0 - 1.0) / max(length(v_rad), 1e-4);
		dmg_k = gq.b;
		mu_x = gq.r;
		hole = max(gq.a + jg * 0.12 - 0.7, gh.a * (sd * 2.0 + 2.0) - 2.9 + jg * 0.1);
	}
	if (hole > 0.0) {
		discard;
	}
	vec3 hurt_k = vec3(1.0, 1.0 - hurt * 0.88, 1.0 - hurt * 0.9);
	hurt_k *= mix(vec3(1.0), vec3(1.0, 0.22, 0.2), smoothstep(0.0, 0.45, dmg_k)) * mix(vec3(1.0), vec3(0.5, 0.45, 0.9), smoothstep(0.4, 0.95, dmg_k));
	c *= hurt_k;
	if (vessel_amp > 0.001) {
		// 细微血管：沿腹部坐标的浅红色细纹，只在膀胱等开启 vessel_amp 的器官上出现。
		vec3 p = v_ab * 78.0;
		float v1 = abs(sin(p.x * 1.65 + p.y * 0.45 + p.z * 0.85));
		float v2 = abs(sin(p.y * 2.15 - p.x * 0.55 + p.z * 0.35));
		float v3 = abs(sin(p.z * 1.9 + p.x * 0.7));
		float veins = smoothstep(0.90, 0.995, 1.0 - min(v1, min(v2, v3)));
		c = mix(c, c * vec3(0.78, 0.48, 0.50), veins * clamp(vessel_amp, 0.0, 1.0));
	}
	// t128u / t144u：消化道腔内一侧（小肠 / 大肠 = 背面；胃 / 食管 = UV.x ≥ 50 的内层）= 粉橙湿润黏膜 + 皱襞 + 微细节 + 黏液膜；外表面和其它器官不走这里。
	bool mu_on = mucosa_on > 0.5 && is_gut && (mucosa_mode > 0.5 ? UV.x > 50.0 : !FRONT_FACING);
	float mu_rough = 0.0;
	float mu_spec = 0.0;
	float mu_film = 0.0;
	if (mu_on) {
		vec3 mu_c;
		gut_mucosa(v_alg, UV.x, VERTEX, NORMAL, smoothstep(0.04, 0.45, mu_x), mu_c, mu_rough, mu_spec, mu_film);
		c = mu_c * hurt_k;
	} else if (!FRONT_FACING) {
		c *= 0.55;
	}
	// 0.4.84：裂痕（随损伤变宽变密）+ 破口 / 穿孔创缘暗红血肉
	float ck = smoothstep(0.0, 0.1 + dmg_k * 0.2, abs(sin(v_l0.x * 610.0 + v_l0.y * 430.0 + v_l0.z * 370.0 + jg * 1.3)));
	c = mix(c, vec3(0.05, 0.0, 0.01), (1.0 - ck) * smoothstep(0.2, 0.6, dmg_k) * 0.9);
	c = mix(c, vec3(0.4, 0.015, 0.025), clamp((hole + 0.35) * 3.0, 0.0, 1.0));
	if (v_hl > 0.5) {
		c = mix(c, vec3(1.0, 0.86, 0.22), 0.5 * clamp(gut_hl.z, 0.0, 1.0));
	}
	// 0.4.57：掐掉可能的 NaN 颜色，避免写入纯黑。
	c = max(c, vec3(0.0));
	if (!(dot(c, c) >= 0.0)) {
		c = base_color.rgb;
	}
	ALBEDO = c;
	METALLIC = 0.0;
	// Mobile 渲染器没有清漆层和皮下散射：写了那些内置输出会导致整段 shader 在真机上编译失败，
	// 内脏回退成原来的不透明材质，透视窗口里什么也看不见。用粗糙度 + 微弱自发光近似湿润感。
	ROUGHNESS = clamp(roughness * (1.0 - wet * 0.28), 0.18, 0.95);
	SPECULAR = 0.55;
	if (mu_on) {
		ROUGHNESS = mu_rough;
		SPECULAR = mu_spec;
	}
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 3.0);
	EMISSION = c * (fres * 0.06 + wet * 0.035);
	if (mu_on) {
		// 绒毛绒面 + 次表面透光感：掠射角处的柔和暖粉边缘光；黏液膜处略多一点自发光（湿亮）
		EMISSION += c * vec3(1.0, 0.62, 0.55) * (pow(1.0 - ndv, 2.0) * 0.12 + mu_film * 0.03);
	}
	// 底板自发光：即使光照路径在真机上算出 0/NaN，肠管/脏器也不会落到 RGB(0,0,0)。
	EMISSION = max(EMISSION, c * 0.03);
	if (v_hl > 0.5) {
		EMISSION += vec3(1.0, 0.75, 0.12) * 0.42 * clamp(gut_hl.z, 0.0, 1.0);
	}
}

// 0.4.65（t164u 黑影根因）：Godot 4.5+ Mobile 渲染器的内置光照 light_compute() 用显式 FP16（PR #107119）。
// 其中 H = normalize(V + L) 在光源位于表面「背后」（L ≈ -V，BellyLight 就埋在肠团中间）时 V+L 在半精度下下溢为 0，
// normalize 得 NaN → GGX 高光 NaN → 整个片元输出 (0,0,0)；NaN×0 仍是 NaN，所以自发光底板 / light_specular=0 都救不回来
// （上游 godotengine/godot#124969，Adreno/Mali 等报告 FP16 的真机才出现，lavapipe 走 FP32 复现不了）。
// 用户 light() 代码保持全精度：这里按引擎同一套 Burley 漫反射 + Schlick-GGX 高光重写，并对 V+L、衰减、结果做有限值保护。
void light() {
	vec3 n = NORMAL;
	vec3 l = LIGHT;
	vec3 v = VIEW;
	float ndl = dot(n, l);
	float att = ATTENUATION;
	vec3 lc = LIGHT_COLOR;
	bool ok = ndl > 0.0 && att > 0.0 && att < 1e4 && dot(lc, lc) < 1e8;
	if (ok) {
		float cndl = min(ndl, 1.0);
		float cndv = clamp(dot(n, v), 1e-4, 1.0);
		vec3 hv = v + l;
		float h2 = dot(hv, hv);
		float cldh = 0.0;
		float cndh = 0.0;
		bool spec_ok = h2 > 1e-6;
		if (spec_ok) {
			vec3 h = hv * inversesqrt(h2);
			cldh = clamp(dot(l, h), 0.0, 1.0);
			cndh = clamp(dot(n, h), 0.0, 1.0);
		}
		float r = clamp(ROUGHNESS, 0.05, 1.0);
		float fd90m1 = 2.0 * cldh * cldh * r - 0.5;
		float fv = 1.0 - cndv;
		float fl = 1.0 - cndl;
		float fdv = 1.0 + fd90m1 * fv * fv * fv * fv * fv;
		float fdl = 1.0 + fd90m1 * fl * fl * fl * fl * fl;
		vec3 dl = lc * att * ((1.0 / PI) * fdv * fdl * cndl);
		if (dot(dl, dl) >= 0.0 && dot(dl, dl) < 1e8) {
			DIFFUSE_LIGHT += dl;
		}
		if (spec_ok) {
			float a = r * r;
			float ah = cndh * a;
			float kd = a / max(1.0 - cndh * cndh + ah * ah, 1e-7);
			float D = kd * kd * (1.0 / PI);
			float G = 0.5 / max(mix(2.0 * cndl * cndv, cndl + cndv, a), 1e-5);
			float f0 = 0.0484;
			float lh5 = pow(1.0 - cldh, 5.0);
			float F = f0 + (1.0 - f0) * lh5;
			vec3 sl = lc * att * (cndl * D * G * F * SPECULAR_AMOUNT);
			if (dot(sl, sl) >= 0.0 && dot(sl, sl) < 1e8) {
				SPECULAR_LIGHT += sl;
			}
		}
	}
}
