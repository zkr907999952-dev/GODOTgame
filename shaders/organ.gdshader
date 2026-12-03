// 体内脏器（大肠/小肠/子宫/膀胱/卵巢…）：湿润、微透光的粉红组织。
// 顶点：肠蠕动（网页 GutPeristalsis）+ 击腹冲击波（BellyStrike，仅肠）+ 拖拽软组织位移（organs soft=0.82）+ 特写果冻挤开。
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://shaders/organ_common.gdshaderinc"

// 拳交时把被杆撑出的脏器限制在（含鼓包的）体表剖面内，避免穿出皮肤。
uniform int organ_contain = 0;
uniform int prof_n = 0;
uniform sampler2D prof_tex : hint_default_black, filter_nearest, repeat_disable;
uniform vec4 prof_bias = vec4(0.0);
uniform vec4 prof_scale = vec4(1.0);
uniform vec4 fist_bulge = vec4(0.0);
uniform vec2 fist_lean = vec2(0.0);
uniform vec4 fist_par = vec4(1.4, 1.0, 0.7, 1.0);
uniform float contain_margin = 0.008;

vec4 organ_prof_at(int i) {
	vec4 s = texture(prof_tex, vec2((float(i) + 0.5) / 24.0, 0.5));
	return s * prof_scale + prof_bias;
}

vec3 organ_torso_profile(float y) {
	if (prof_n <= 0) return vec3(0.15, 0.01, -0.13);
	vec4 a = organ_prof_at(0);
	if (y <= a.r) return a.gba;
	for (int i = 1; i < 24; i++) {
		if (i >= prof_n) break;
		vec4 b = organ_prof_at(i);
		if (y <= b.r) {
			float t = (y - a.r) / max(1e-5, b.r - a.r);
			return mix(a.gba, b.gba, t);
		}
		a = b;
	}
	return a.gba;
}

vec3 organ_fist_offset(vec3 l) {
	if (fist_bulge.w <= 0.0 || fist_bulge.z <= 0.0) return vec3(0.0);
	float over = fist_bulge.z;
	float front = clamp((l.z + 0.124) / 0.11, 0.0, 1.0);
	float d = length(l.xy - fist_bulge.xy);
	float r = 0.16 * max(0.2, fist_par.y);
	float t = d / max(r, 1e-4);
	float b = 0.0;
	if (t < 1.0) {
		float u = 1.0 - t;
		b = u * u * u * (u * (u * 6.0 - 15.0) + 10.0) * front;
	}
	float rise = fist_par.z;
	vec3 o = vec3(0.0);
	o.z += over * 0.9 * fist_par.x * rise * b;
	o.y += over * 0.26 * fist_par.x * rise * b;
	o.x += fist_lean.x * 0.07 * over * b * 6.0 * fist_par.w * rise;
	o.z += fist_lean.y * 0.05 * over * b * 6.0 * fist_par.w * rise;
	return o;
}

vec3 contain_inside_skin(vec3 l) {
	if (organ_contain <= 0 || prof_n <= 0) return l;
	vec3 pr = organ_torso_profile(l.y);
	vec3 bulge = organ_fist_offset(l);
	float hx = max(pr.x - contain_margin, 0.02);
	float zf = pr.y + bulge.z - contain_margin;
	float zb = pr.z + min(bulge.z, 0.0) + contain_margin;
	vec3 q = l;
	if (abs(q.x) > hx) q.x = sign(q.x) * hx;
	if (q.z > zf) q.z = zf;
	if (q.z < zb) q.z = zb;
	return q;
}


uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_tex = false;
uniform vec4 base_color : source_color = vec4(0.77, 0.47, 0.42, 1.0);
uniform float roughness = 0.48;
uniform float normal_scale = 0.9;
uniform float wet = 0.45;
uniform float vessel_amp = 0.0;
uniform bool is_gut = false;
uniform bool is_uterus = false;
// 0.4.36：输卵管/卵巢跟宫体同一实例变换刚体移动，不走任何内脏/通道位移。
uniform bool rigid_follow = false;
// 0.4.36：阴道顶端跟随宫颈（canal_stretch）只给阴道；其它脏器 0，免得被顶升拉扯。
uniform float canal_stretch_k = 1.0;
uniform float uterus_live = 0.0;
uniform vec3 uterus_live_c = vec3(0.0);

vec3 uterus_live_offset(vec3 p) {
	if (uterus_live < 0.5 && !is_uterus) return vec3(0.0);
	float on = max(uterus_live, is_uterus ? 1.0 : 0.0);
	vec3 c = uterus_live_c;
	vec3 d = p - c;
	float r = length(d);
	// 缓慢周期性收缩约 0.22 Hz，幅度约 1.1 mm；细微不规则颤动约 0.3 mm。
	float wave = 0.5 + 0.5 * sin(TIME * 1.38 + r * 28.0);
	float wave2 = 0.5 + 0.5 * sin(TIME * 0.97 + p.x * 40.0);
	float contract = (wave * 0.65 + wave2 * 0.35) * 0.00115;
	vec3 off = r > 1e-5 ? (-d / r * contract) : vec3(0.0);
	float tt = TIME;
	vec3 trem = vec3(
		sin(tt * 17.3 + p.y * 60.0) * 0.31 + sin(tt * 23.1 + p.z * 45.0) * 0.18,
		sin(tt * 19.7 + p.x * 52.0) * 0.28 + sin(tt * 13.9 + p.z * 38.0) * 0.16,
		sin(tt * 21.5 + p.y * 48.0) * 0.22 + sin(tt * 15.6 + p.x * 55.0) * 0.14
	) * 0.00032;
	return (off + trem) * on;
}
uniform float organ_soft = 0.82;
uniform float strike_k = 1.0;
uniform float peri_amp = 0.3;
uniform float peri_on = 1.0;
uniform float peri_waves = 1.55;  // 蠕动波数（沿肠管）
uniform float peri_seg = 1.0;     // 分节收缩强度倍数

float lobe(float frac, float width) {
	float d = min(frac, 1.0 - frac);
	float t = 1.0 - min(1.0, d / max(1e-4, width));
	return t * t * (3.0 - 2.0 * t);
}

// clk = 脚本里按速度积分的三个时钟：∫(0.03+0.2s)dt、∫(0.45+0.9s)dt、∫(0.25+0.5s)dt
// （速度滑条实时调整时相位连续，不会跳变）
uniform vec3 peri_clock = vec3(0.0);
// 被扯出后隐藏对应长度的体内肠管。xy = along 区间 [lo, hi]，z = 强度（0 关闭）。
// 靠路径端点的一边实心隐藏，只在朝向扯出点的内沿淡出，窗口变宽时已藏段不会重新出现。
uniform vec4 gut_eat[4];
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

float pulse(float along, vec3 clk, float amp) {
	float n = max(0.2, peri_waves);
	float p = fract(along * n - clk.x * n);
	float perist = lobe(p, 0.34);
	float p2 = fract(along * 0.85 - clk.x * 0.55);
	float perist2 = lobe(p2, 0.42);
	float haustra = 0.5 + 0.5 * sin(along * 12.0 * PI - clk.y);
	float mixv = 0.5 + 0.5 * sin(along * 7.0 * PI + clk.z);
	float hs = haustra * haustra * (3.0 - 2.0 * haustra);
	float ms = mixv * mixv * (3.0 - 2.0 * mixv);
	float seg = hs * 0.45 + ms * 0.25;
	float shape = perist * 0.62 + perist2 * 0.28 + seg * 0.18 * peri_seg;
	return shape * (0.16 + amp * 0.42);
}

float gut_eat_k(float along) {
	float eat = 0.0;
	for (int i = 0; i < 4; i++) {
		float lo = gut_eat[i].x;
		float hi = gut_eat[i].y;
		float s = gut_eat[i].z;
		if (s > 0.0 && hi - lo > 1e-6) {
			float fade = max((hi - lo) * 0.16, 0.012);
			float k_lo = lo <= 0.001 ? 1.0 : smoothstep(lo, lo + fade, along);
			float k_hi = hi >= 0.999 ? 1.0 : (1.0 - smoothstep(hi - fade, hi, along));
			eat = max(eat, k_lo * k_hi * clamp(s, 0.0, 1.0));
		}
	}
	return eat;
}

void vertex() {
	v_eat = 0.0;
	v_phys_hide = 0.0;
	if (is_gut && peri_on > 0.0) {
		float k = pulse(CUSTOM0.x, peri_clock, peri_amp) * peri_on;
		VERTEX -= CUSTOM0.yzw * k;
	}
	if (is_gut) {
		float eat = gut_eat_k(CUSTOM0.x);
		v_eat = eat;
		// 半径收到中线，被扯出的那段从体内模型上消失。
		VERTEX -= CUSTOM0.yzw * eat;
	}
	// 宫体/宫腔/附件只走实例变换，不被软球撑开。
	if (!is_uterus && !rigid_follow) {
		VERTEX = soft_ball_push(VERTEX);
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
	vec3 off = strike_offset(l) * strike_k + drag_offset(l) * organ_soft + dent_offset(l) * organ_soft + ball_tear(l) + jello_offset(l);
	// 腹部鼓包/搅动时，肠子和其它脏器跟着体表一起走（对照网页 FistPlay.deformColon + 肚皮 fist_offset）。
	// 以前只在 contain 里当边界，脏器不会随腹部鼓起或左右搅动。
	vec3 belly = organ_fist_offset(l);
	if (belly_follow.w > 0.5 && fist_bulge.w <= 0.0) {
		belly = belly_follow_offset(l);
	}
	if (is_gut) {
		off += belly * 0.95;
		off += viscera_uterus_push(l + off);
		off += rod_offset(l + off);
	} else if (is_uterus || rigid_follow) {
		// 顶升宫体/附件只走刚体实例变换。腹壁跟随、内脏挤开、搅动、杆推、着色器拉直/顶升都不加。
		// 0.4.36：可见宫腔比钢球窄，宫体/宫腔只保留被球（和杆）撑开，球始终包在可见宫腔里。
		if (is_uterus) {
			off += uterus_ball_offset(l + off);
		}
	} else {
		// 阴道等：不加内脏胶囊排斥，以免宫颈端被挤扭。
		off += canal_stir_offset(l + off);
		off += speculum_offset(l + off);
		off += dilate_offset(l + off);
		off += cervix_canal_offset(l + off);
		// 0.4.12：子宫脱垂时阴道内翻 / 撑开（只对阴道网格开）。
		vec4 po = prolapse_offset4(l + off);
		off += po.xyz;
		if (po.w > 0.5) {
			NORMAL = -NORMAL;
		}
	}
	// 0.4.11：阴道宫颈端跟随脱出的柔体子宫颈（未脱出时 canal_stretch_on=0）。
	// 宫体自身不再走这些着色器位移（实例变换已经把它整块带走）。
	if (!is_uterus && !rigid_follow) {
		off += canal_stretch(l + off) * canal_stretch_k;
		off += fundus_lift_offset(l + off);
	}
	off += uterus_live_offset(l + off);
	vec3 off_w = ab_dir_to_world(off);
	wp += off_w;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off_w;
	if (organ_contain > 0) {
		vec3 l2 = to_ab(wp);
		vec3 c = contain_inside_skin(l2);
		vec3 dw = ab_dir_to_world(c - l2);
		if (dot(dw, dw) > 1e-12) {
			wp += dw;
			VERTEX += inverse(mat3(MODEL_MATRIX)) * dw;
		}
	}
	v_deform = 0.0;
	if (dilate_p.x > 0.001 || dilate_s01.y > dilate_s01.x + 1e-5 || uter_ball_p.x > 0.001 || fundus_lift > 0.001 || prol_o.w > 0.5) {
		v_deform = 1.0;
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
	// 断面切片着色器会丢掉插入物占用的宫壁像素；主视图（含透视）必须保留包住球体的宫壁，否则会破面。
	vec3 c = base_color.rgb;
	if (use_tex) {
		c = texture(albedo_tex, UV).rgb * base_color.rgb;
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	if (v_deform > 0.5) {
		// 扩张/脱垂后用屏幕空间导数重算法线，避免原 NORMAL/NORMAL_MAP 和变形后的面打架、破面发黑。
		vec3 ng = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		if (length(ng) > 1e-5) {
			if (dot(ng, NORMAL) < 0.0) {
				ng = -ng;
			}
			NORMAL = ng;
		}
		NORMAL_MAP_DEPTH = 0.0;
	}
	float hurt = 0.0;
	for (int i = 0; i < 12; i++) {
		if (dmg[i].w <= 0.0) continue;
		vec3 dd = v_l0 - dmg[i].xyz;
		hurt = max(hurt, dmg[i].w * exp(-dot(dd, dd) / (0.03 * 0.03)));
	}
	hurt = max(hurt, ball_hurt(v_l0) * 0.9);
	c *= vec3(1.0, 1.0 - hurt * 0.88, 1.0 - hurt * 0.9);
	if (vessel_amp > 0.001) {
		// 细微血管：沿腹部坐标的浅红色细纹，只在膀胱等开启 vessel_amp 的器官上出现。
		vec3 p = v_ab * 78.0;
		float v1 = abs(sin(p.x * 1.65 + p.y * 0.45 + p.z * 0.85));
		float v2 = abs(sin(p.y * 2.15 - p.x * 0.55 + p.z * 0.35));
		float v3 = abs(sin(p.z * 1.9 + p.x * 0.7));
		float veins = smoothstep(0.90, 0.995, 1.0 - min(v1, min(v2, v3)));
		c = mix(c, c * vec3(0.78, 0.48, 0.50), veins * clamp(vessel_amp, 0.0, 1.0));
	}
	if (!FRONT_FACING) c *= 0.55;
	ALBEDO = c;
	METALLIC = 0.0;
	// Mobile 渲染器没有清漆层和皮下散射：写了那些内置输出会导致整段 shader 在真机上编译失败，
	// 内脏回退成原来的不透明材质，透视窗口里什么也看不见。用粗糙度 + 微弱自发光近似湿润感。
	ROUGHNESS = clamp(roughness * (1.0 - wet * 0.28), 0.18, 0.95);
	SPECULAR = 0.55;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = c * (fres * 0.06 + wet * 0.035);
}
