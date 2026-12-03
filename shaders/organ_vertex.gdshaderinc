// 0.4.37：脏器（阴道/子宫/宫腔/附件/肠/膀胱）顶点位移，organ.gdshader 与断面 section_cap/section_cut 共用，
// 保证断面拷贝和主视图同一帧同一位置（以前断面着色器自己拼了一套，宫体/肠/阴道各走错几项）。
// 需要先 include organ_common.gdshaderinc。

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


vec3 organ_pre_vertex(vec3 v, vec4 c0, out float eat) {
	eat = 0.0;
	if (is_gut && peri_on > 0.0) {
		float k = pulse(c0.x, peri_clock, peri_amp) * peri_on;
		v -= c0.yzw * k;
	}
	if (is_gut) {
		eat = gut_eat_k(c0.x);
		// 半径收到中线，被扯出的那段从体内模型上消失。
		v -= c0.yzw * eat;
	}
	// 宫体/宫腔/附件只走实例变换，不被软球撑开。
	if (!is_uterus && !rigid_follow) {
		v = soft_ball_push(v);
	}
	return v;
}

// 0.4.37：阴道顶端连到宫颈。canal_link.xyz = 宫颈位移(ab)，w = 开关；
// canal_link_o.xyz = 休息外口，w = 拉伸起点深度（球没到宫颈时 = 杆尖）；canal_link_a.xyz = 休息通道轴，w = 通道长。
// 顶端附近的顶点从「跟随场给的位移」平滑过渡到「宫颈位移」，所以任意角度都正好落在宫颈上。
uniform vec4 canal_link = vec4(0.0);
uniform vec4 canal_link_o = vec4(0.0);
uniform vec4 canal_link_a = vec4(0.0, 1.0, 0.0, 0.05);

float canal_link_w(vec3 p) {
	if (canal_link.w <= 1e-5) return 0.0;
	vec3 ax = canal_link_a.xyz;
	float al = length(ax);
	if (al < 1e-5) return 0.0;
	ax /= al;
	float L = max(canal_link_a.w, 0.01);
	float s0 = clamp(canal_link_o.w, 0.0, L - 0.004);
	float s = dot(p - canal_link_o.xyz, ax);
	// 顶端 1 cm（穹窿一圈）整体等于宫颈位移，过渡段在它下面。
	float s1 = min(L, max(L - 0.010, s0 + 0.008));
	float t = clamp((s - s0) / max(s1 - s0, 1e-4), 0.0, 1.0);
	t = t * t * (3.0 - 2.0 * t);
	vec3 mid = canal_link_o.xyz + ax * s;
	float rw = 1.0 - smoothstep(0.055, 0.110, length(p - mid));
	return t * rw * canal_link.w;
}

vec3 organ_offsets(vec3 l, inout vec3 nrm) {
	vec3 off = strike_offset(l) * strike_k + drag_offset(l) * organ_soft + dent_offset(l) * organ_soft + ball_tear(l) + jello_offset(l);
	// 腹部鼓包/搅动时，肠子和其它脏器跟着体表一起走（对照网页 FistPlay.deformColon + 肚皮 fist_offset）。
	vec3 belly = organ_fist_offset(l);
	if (belly_follow.w > 0.5 && fist_bulge.w <= 0.0) {
		belly = belly_follow_offset(l);
	}
	vec3 stir_v = vec3(0.0);
	if (is_gut) {
		off += belly * 0.95;
		off += viscera_uterus_push(l + off);
		off += rod_offset(l + off);
	} else if (is_uterus || rigid_follow) {
		// 顶升宫体/附件只走刚体实例变换；宫体/宫腔只保留被球（和杆）撑开。
		if (is_uterus) {
			off += uterus_ball_offset(l + off);
		}
	} else {
		// 阴道等：不加内脏胶囊排斥，以免宫颈端被挤扭。
		stir_v = canal_stir_offset(l + off);
		off += stir_v;
		off += speculum_offset(l + off);
		off += dilate_offset(l + off);
		off += cervix_canal_offset(l + off);
		vec4 po = prolapse_offset4(l + off);
		off += po.xyz;
		if (po.w > 0.5) {
			nrm = -nrm;
		}
	}
	if (!is_uterus && !rigid_follow) {
		off += canal_stretch(l + off) * canal_stretch_k;
		off += fundus_lift_offset(l + off);
		if (!is_gut && canal_stretch_k > 0.5) {
			off += (canal_link.xyz - stir_v) * canal_link_w(l);
		}
	}
	off += uterus_live_offset(l + off);
	return off;
}

vec3 organ_contain_delta(vec3 wp) {
	if (organ_contain <= 0) return vec3(0.0);
	vec3 l2 = to_ab(wp);
	vec3 c = contain_inside_skin(l2);
	return ab_dir_to_world(c - l2);
}
