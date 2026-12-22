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
#include "res://shaders/belly_common.gdshaderinc"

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
// 0.4.82 肠段压力沿 along 存在 1D 贴图：r = 径向扩张，g = 蠕动减弱。覆盖该肠管全部有压力的段，不限 4 窗。
// 0.4.84：1024×2 RGBA8。第 0 行（y=.25）：r 扩张、g 蠕动减弱、b 损伤度(1-hp/100)、a 断裂缺口；第 1 行（y=.75）：rgb 穿孔方向（肠壁径向，0.5+0.5d）、a 穿孔强度。
uniform sampler2D gut_press_tex : hint_default_black, filter_linear, repeat_disable;
// t206u 内窥镜电击痉挛（OrganRig._push_gut_spasm，只在痉挛期间每帧写）：x/y = 受影响段 along 区间，z = 强度 0..1（0 = 关），w = 抽搐相位。
uniform vec4 gut_spasm = vec4(0.0);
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
	return shape * (0.22 + amp * 0.62);   // t170u：蠕动幅度加大（原 0.16 + amp × 0.42，默认 amp 0.3 时 ×1.42）
}

// t117u 内窥镜（scripts/interact/endoscope_mode.gd → OrganRig.set_scope_state）：
// scope_tube 只写给大肠材质（along 是大肠自己的 CUSTOM0.x）：x = 探头尖端 along，y = d(along)/d(米，沿路线朝肛门为正)，
//   z = 插入管撑开半径（管半径 + 壁厚），w = 开关。探头身后（已插入段）的肠腔径向撑到 ≥ z，尖端前 1.2 cm 平滑过渡。
// scope_sph / scope_sph_d 写给所有肠管材质：探头尖端的挤压球（腹部坐标 ab），xyz = 球心，w = 半径（0 = 关）；
//   scope_sph_d.w = 软过渡宽度。尖端处的肠壁局部鼓起，贴着的其它肠袢被推开。
uniform vec4 scope_tube = vec4(0.0);
uniform vec4 scope_sph = vec4(0.0);
uniform vec4 scope_sph_d = vec4(0.0);
// t191u：探头所在肠段的压力扩张额外放大（endoscope_mode._push_scope_dilate）：x/y = 该段 along 区间，z = 两端过渡宽（along），w = 增益（0 = 关）。
uniform vec4 scope_dil = vec4(0.0);
// t210u 肠管膨胀散开：x = A（膨腹位移在肠管截面中心求值，截面整体平移）开关，y = C（压力扩张按中心线净空软夹紧）开关，z = C 软膝宽度。
// 默认全关 = 旧行为；OrganRig._step_gut_spread 按 OrganRig.gut_spread_center / gut_spread_clamp 写入。
uniform vec4 gut_spread = vec4(0.0, 0.0, 0.04, 0.0);
// C：每种肠管 1024×1，r = 该 along 允许的最大扩张 / 1.5（OrganRig.refresh_gut_clamp；白 = 不夹紧）
uniform sampler2D gut_unfold_tex : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D gut_clear_tex : hint_default_white, filter_linear, repeat_disable;
// t124u 生殖道（宫体 / 宫腔 / 输卵管 / 卵巢，rigid 分支）：scope_line = 探头尖端后方的插入管折线（ab，w = 撑开半径，w ≤ 0 = 该点不用），
// 按到折线的距离把壁推到半径外（宫颈管 / 输卵管被插入管撑开）；scope_wall = 该网格额外壁厚（子宫外膜 = 壁厚，内膜 / 输卵管 = 0）。
// t132u：6 → 12 点（输卵管全程 / 宫腔里的插入管都撑开）；肠管也用（弯曲部那一段插入管，scope_wall = 0）。
const int SCOPE_LINE_N = 12;
uniform vec4 scope_line[SCOPE_LINE_N];
uniform float scope_wall = 0.0;

vec3 scope_tube_push(vec3 v, vec4 c0, vec3 rad) {
	float k = scope_tube.y;
	if (abs(k) < 1e-6) {
		return v;
	}
	float dm = (c0.x - scope_tube.x) / k;
	float w = smoothstep(-0.012, 0.0, dm);
	if (w <= 0.0) {
		return v;
	}
	float rl = length(rad);
	if (rl < 1e-5) {
		return v;
	}
	return v + rad / rl * (smooth_push(rl, scope_tube.z, 0.003) * w);
}

vec3 scope_sphere_offset(vec3 p) {
	float R = scope_sph.w;
	if (R <= 1e-5) {
		return vec3(0.0);
	}
	R += scope_wall;
	vec3 v = p - scope_sph.xyz;
	float d = length(v);
	float soft = max(scope_sph_d.w, 0.002);
	if (d >= R + soft || d < 1e-6) {
		return vec3(0.0);
	}
	return v / d * smooth_push(d, R, soft);
}

// t170u：宫颈口（os 环）是阴道 / 子宫外壁 / 宫腔三块网格共用的一圈。内窥镜撑开时三者必须走同一个形变，否则环裂开（实测 2.5–7.4 mm）。
// scope_os_w = 1（离静止 os 中心 ≤ 10 mm）→ 0（≥ 20 mm）：阴道在这里淡出通道扩张、改用插入管折线（壁厚 0），子宫外壁折线壁厚淡到 0。
float scope_os_w(vec3 l) {
	if (cervix_os.w <= 1e-6) {
		return 0.0;
	}
	return 1.0 - smoothstep(0.008, 0.016, length(l - cervix_os.xyz));
}

vec3 scope_line_offset_w(vec3 p, float wall) {
	float best = 1e9;
	vec3 dir = vec3(0.0);
	float need = 0.0;
	for (int i = 0; i < SCOPE_LINE_N - 1; i++) {
		vec4 a = scope_line[i];
		vec4 b = scope_line[i + 1];
		if (a.w <= 0.0 || b.w <= 0.0) {
			continue;
		}
		vec3 ab = b.xyz - a.xyz;
		float t = clamp(dot(p - a.xyz, ab) / max(dot(ab, ab), 1e-10), 0.0, 1.0);
		vec3 d = p - (a.xyz + ab * t);
		float dl = length(d);
		if (dl < best) {
			best = dl;
			dir = d;
			need = mix(a.w, b.w, t);
		}
	}
	if (need <= 0.0 || best < 1e-6) {
		return vec3(0.0);
	}
	need += wall;
	if (best >= need + 0.003) {
		return vec3(0.0);
	}
	return dir / best * smooth_push(best, need, 0.003);
}

vec3 scope_line_offset(vec3 p) {
	return scope_line_offset_w(p, scope_wall);
}

float gut_eat_k(float along) {
	float eat = 0.0;
	for (int i = 0; i < 4; i++) {
		float lo = gut_eat[i].x;
		float hi = gut_eat[i].y;
		float s = gut_eat[i].z;
		if (s > 0.0 && hi - lo > 1e-6) {
			// w > 0：硬边（0.4.53 手术扯出的小肠：切口两端整管径到头，接体外肠段，不再收成尖头）
			float fade = gut_eat[i].w > 0.0 ? gut_eat[i].w : max((hi - lo) * 0.16, 0.012);
			float k_lo = lo <= 0.001 ? 1.0 : smoothstep(lo, lo + fade, along);
			float k_hi = hi >= 0.999 ? 1.0 : (1.0 - smoothstep(hi - fade, hi, along));
			eat = max(eat, k_lo * k_hi * clamp(s, 0.0, 1.0));
		}
	}
	return eat;
}


// 0.4.47 手术钳拉小肠：被夹点两侧的体内肠管沿拉出方向被「扯直」（逐段、越靠近创口越直），
// 窗口 [gut_pull0.x, gut_pull0.y]（along）之外：minus 侧 a < x，plus 侧 a > y，按弧长落在以锚点为起点、
// 沿 dir 的直线上（直线上的管截面绕最小旋转转到新切线），离窗口 Lt（along）处混回原盘曲位置。
// 全部是 uniform + 顶点着色器，不重建网格。strength = gut_pull0.w（0 = 关闭）。
// 另外两组按窗口、两端锚点、两端方向排列。dm.w / dp.w 为沿路线的分界。
uniform vec4 gut_pull_extra[10];
uniform vec4 gut_pull0 = vec4(0.0);     // x = minus 侧起点 along（<0 关闭），y = plus 侧起点 along（>1 关闭），z = 直线段长度 Lt（along），w = 强度
uniform vec4 gut_pull_am = vec4(0.0);   // xyz = minus 侧锚点（网格局部），w = 路径长度 plen（m / along）
uniform vec4 gut_pull_ap = vec4(0.0);   // xyz = plus 侧锚点
uniform vec4 gut_pull_dm = vec4(0.0, 1.0, 0.0, 0.0);   // xyz = minus 侧拉直方向（单位）
uniform vec4 gut_pull_dp = vec4(0.0, 1.0, 0.0, 0.0);

vec3 gut_pull_rot1(vec3 ax, vec3 tn, vec3 o) {
	float c = dot(ax, tn);
	vec3 vv = cross(ax, tn);
	return o * c + cross(vv, o) + vv * (dot(vv, o) / (1.0 + c));
}

// 把管轴 ax 转到 tn（最小旋转）；两者接近反向时改走「先转 90° 再转到 tn」，避免旋转轴不定造成的翻转撕裂。
vec3 gut_pull_rot(vec3 ax, vec3 tn, vec3 o) {
	float c = dot(ax, tn);
	if (c > -0.2) {
		return gut_pull_rot1(ax, tn, o);
	}
	vec3 rf = abs(ax.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 m = normalize(cross(ax, rf));
	vec3 o1 = gut_pull_rot1(ax, m, o);
	float c2 = dot(m, tn);
	vec3 o2 = c2 < -0.95 ? o1 : gut_pull_rot1(m, tn, o1);
	if (c > -0.5) {
		return mix(gut_pull_rot1(ax, tn, o), o2, (-0.2 - c) / 0.3);
	}
	return o2;
}

// 返回 k（0 = 不变形）；s_c = 直线上的新中心，tn = 新切线（沿 along 增加方向）。
float gut_pull_eval(vec4 c0, vec3 axis, out vec3 s_c, out vec3 tn) {
	s_c = vec3(0.0);
	tn = vec3(0.0, 1.0, 0.0);
	float a = c0.x;
	bool first = a < gut_pull_dm.w;
	int j = a < gut_pull_dp.w ? 0 : 5;
	vec4 win = first ? gut_pull0 : gut_pull_extra[j];
	// 隐藏边缘也贴在锚点上，否则跨过窗口边界的三角形会一直拉回原位。
	bool minus_side = win.x >= 0.0 && (win.y > 1.0 || a <= (win.x + win.y) * 0.5);
	float dist = minus_side ? win.x - a : a - win.y;
	if (dist < -0.008 || dist >= win.z || dot(axis, axis) < 0.25) {
		return 0.0;
	}
	dist = max(dist, 0.0);
	vec4 anc = first ? (minus_side ? gut_pull_am : gut_pull_ap) : gut_pull_extra[j + (minus_side ? 1 : 2)];
	vec3 dir = first ? (minus_side ? gut_pull_dm.xyz : gut_pull_dp.xyz) : gut_pull_extra[j + (minus_side ? 3 : 4)].xyz;
	s_c = anc.xyz + dir * (dist * anc.w);
	tn = minus_side ? -dir : dir;
	return win.w * (1.0 - smoothstep(0.45, 1.0, dist / win.z));
}

vec3 gut_pull_deform(vec3 v, vec4 c0, vec3 axis, out vec3 rad) {
	rad = c0.yzw;
	vec3 s_c;
	vec3 tn;
	float k = gut_pull_eval(c0, axis, s_c, tn);
	if (k <= 0.0) {
		return v;
	}
	vec3 o = c0.yzw;
	vec3 o2 = gut_pull_rot(normalize(axis), tn, o);
	rad = mix(o, o2, k);
	return mix(v, s_c + o2, k);
}

vec3 organ_pre_vertex_ax(vec3 v, vec4 c0, vec3 axis, out float eat) {
	eat = 0.0;
	vec3 rad = c0.yzw;
	if (is_gut && gut_pull0.w > 0.0) {
		v = gut_pull_deform(v, c0, axis, rad);
	}
	vec3 gp = is_gut ? texture(gut_press_tex, vec2(clamp(c0.x, 0.0, 1.0), 0.25)).rgb : vec3(0.0);
	if (is_gut && peri_on > 0.0) {
		// t206u：损伤度 gp.z（1 - hp/100）越大蠕动越强：幅度 ×(1 + 0.9·dmg)，并叠一道 2 倍速的收缩波
		float k = (pulse(c0.x, peri_clock, peri_amp) * (1.0 + 0.9 * gp.z) + gp.z * 0.3 * lobe(fract((c0.x - peri_clock.x * 2.0) * peri_waves * 1.3), 0.3)) * peri_on * (1.0 - clamp(gp.y, 0.0, 0.95));
		v -= rad * min(k, 0.9);
	}
	if (is_gut && gut_spasm.z > 0.0) {
		// t206u 电击痉挛：受影响段内高频抽搐收缩，从区间中心向两端渐弱
		float sw = clamp(1.0 - abs(c0.x - (gut_spasm.x + gut_spasm.y) * 0.5) / ((gut_spasm.y - gut_spasm.x) * 0.5 + 0.004), 0.0, 1.0);
		v -= rad * gut_spasm.z * sw * (0.2 + 0.16 * sin(gut_spasm.w + c0.x * 157.0));
	}
	if (is_gut && gp.x > 0.0) {
		// 压力扩张：沿径向（CUSTOM0.yzw）往外推，透视/体外可见；t191u：内窥镜所在段额外撑开（腔内看得出管腔变宽）
		float sdw = scope_dil.w * smoothstep(scope_dil.x - scope_dil.z, scope_dil.x, c0.x) * (1.0 - smoothstep(scope_dil.y, scope_dil.y + scope_dil.z, c0.x));
		float ks = clamp(gp.x * (1.0 + sdw), 0.0, 1.2);
		if (gut_spread.y > 0.5) {
			// t210u C：smooth-min(扩张, 允许值)，碰到邻近肠袢前柔和停住
			float ka = texture(gut_clear_tex, vec2(clamp(c0.x, 0.0, 1.0), 0.5)).r * 1.5;
			float hk = clamp(0.5 + 0.5 * (ka - ks) / gut_spread.z, 0.0, 1.0);
			ks = max(mix(ka, ks, hk) - gut_spread.z * hk * (1.0 - hk), 0.0);
		}
		v += rad * ks;
	}
	if (is_gut) {
		eat = gut_eat_k(c0.x);
		// 半径收到中线，被扯出的那段从体内模型上消失。
		v -= rad * eat;
	}
	if (is_gut && scope_tube.w > 0.5) {
		v = scope_tube_push(v, c0, rad);
	}
	// 宫体/宫腔/附件只走实例变换，不被软球撑开。
	if (!is_uterus && !rigid_follow) {
		v = soft_ball_push(v);
	}
	return v;
}

vec3 organ_pre_vertex(vec3 v, vec4 c0, out float eat) {
	return organ_pre_vertex_ax(v, c0, vec3(0.0), eat);
}

// 0.4.37：阴道顶端连到宫颈。canal_link.xyz = 宫颈位移(ab)，w = 开关；
// canal_link_o.xyz = 休息外口，w = 拉伸起点深度（球没到宫颈时 = 杆尖）；canal_link_a.xyz = 休息通道轴，w = 通道长。
// 顶端附近的顶点从「跟随场给的位移」平滑过渡到「宫颈位移」，所以任意角度都正好落在宫颈上。
uniform vec4 canal_link = vec4(0.0);
uniform vec4 canal_link_o = vec4(0.0);
uniform vec4 canal_link_a = vec4(0.0, 1.0, 0.0, 0.05);
// 0.4.38：canal_link_s.xyz = 跟随场在宫颈点的位移。通道中段按「宫颈处剩余差」线性摊开（直线，沿杆走向），
// 只有顶端 1.5 cm 内逐顶点过渡到宫颈位移（保证穹窿一圈正好接住宫颈）。
uniform vec4 canal_link_s = vec4(0.0);

float canal_link_apex(vec3 p) {
	vec3 ax = normalize(canal_link_a.xyz + vec3(0.0, 1e-6, 0.0));
	float L = max(canal_link_a.w, 0.01);
	float s0 = clamp(canal_link_o.w, 0.0, L - 0.004);
	float s1 = min(L, max(L - 0.010, s0 + 0.008));
	float s = dot(p - canal_link_o.xyz, ax);
	return smoothstep(s1 - 0.015, s1, s);
}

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
	// 球已过宫颈（起点在外口）时线性摊开：跟随场本身沿杆线性，加线性剩余 → 通道是外口到宫颈的直线。
	float lin = 1.0 - smoothstep(0.0, 0.02, s0);
	t = mix(t * t * (3.0 - 2.0 * t), t, lin);
	vec3 mid = canal_link_o.xyz + ax * s;
	float rw = 1.0 - smoothstep(0.055, 0.110, length(p - mid));
	return t * rw * canal_link.w;
}

// 0.4.38：去掉内脏的「子宫胶囊排斥」（圆形空腔）和体腔约束（隐形墙）。
// 子宫附近的肠管改为跟着可见子宫的实例位移（拉直 + 顶升）一起走，离子宫越远越回到「跟随腹壁鼓包」：
// 静止时不在子宫里的肠管，被带着走后也不会穿进子宫，也没有额外的圆形挤开边界。
// uter_carry = 可见子宫在腹部坐标里的位移变换（D），uter_carry_inv = D 的逆；uter_cap_c/a = 静止宫体胶囊（中心/半长，轴/半径）。
uniform mat4 uter_carry = mat4(1.0);
uniform mat4 uter_carry_inv = mat4(1.0);
uniform vec4 uter_cap_c = vec4(0.0);
uniform vec4 uter_cap_a = vec4(0.0, 1.0, 0.0, 0.0);
// carry_k.x = 开关，y = 完全随子宫的距离，z = 回到腹壁跟随的距离（到静止宫体表面）
uniform vec4 carry_k = vec4(0.0, 0.012, 0.075, 0.0);
// 附件韧带牵拉：adnexa_lag.x = 最大滞留比例，y/z = 到静止宫体表面的起止距离（越远越偏回原位）
uniform vec4 adnexa_lag = vec4(0.0, 0.004, 0.090, 0.0);

float uter_cap_dist(vec3 p) {
	if (uter_cap_a.w <= 1e-5) return 1.0;
	vec3 ax = normalize(uter_cap_a.xyz + vec3(0.0, 1e-6, 0.0));
	vec3 v = p - uter_cap_c.xyz;
	float s = clamp(dot(v, ax), -uter_cap_c.w, uter_cap_c.w);
	return max(length(v - ax * s) - uter_cap_a.w, 0.0);
}

// lc = 肠管截面中心（ab；非肠 / 不用 A 时传 l）
// CUSTOM0 只在 vertex 作用域可读。主视图、路线、切片共用调用点。
#define organ_offsets(point,center,normal) organ_offsets_along(point,center,normal,CUSTOM0.x)
vec3 organ_offsets_along(vec3 l, vec3 lc, inout vec3 nrm, float along) {
	// t170u：阴道材质的 scope_wall > 0.5 = 阴道内窥镜开着（organ_rig.set_scope_state 写入；阴道不用壁厚）→ 宫颈口附近（scope_os_w）
	// 的阴道顶点不吃通道扩张 / 杆净空 / 通道弯曲，改和宫腔一样只被插入管折线推开，os 环不裂。金属球 / 窥器不受影响。
	float os_w = (!is_gut && !is_uterus && !rigid_follow && scope_wall > 0.5) ? scope_os_w(l) : 0.0;
	vec3 off = strike_offset(l) * strike_k + drag_offset(l) * organ_soft + dent_offset(l) * organ_soft + ball_tear(l) + jello_offset(l);
	// 腹部鼓包/搅动时，肠子和其它脏器跟着体表一起走（对照网页 FistPlay.deformColon + 肚皮 fist_offset）。
	vec3 belly = organ_fist_offset(l);
	if (belly_follow.w > 0.5 && fist_bulge.w <= 0.0) {
		belly = belly_follow_offset(l);
	}
	vec3 stir_v = vec3(0.0);
	if (is_gut) {
		vec3 fol = belly * 0.95;
		if (carry_k.x > 0.5) {
			float w = 1.0 - smoothstep(carry_k.y, carry_k.z, uter_cap_dist(l));
			vec3 carry = (uter_carry * vec4(l, 1.0)).xyz - l;
			fol = mix(fol, carry, w);
		}
		off += fol;
		// t183u：膨腹时肠子前移 / 侧向铺开，填充鼓起的腹腔（CPU 同式：OrganRig.belly_gut_offset_ab，路线 / 内窥镜 / 气球跟随）
		if (belly_g.w > 0.0) {
			// t210u A：gut_spread.x 开时在截面中心 lc 求值（整圈同一位移，圆管不被拉扁、肠袢间距随腹腔扩张）；关 = 旧的逐顶点
			vec3 lb = gut_spread.x > 0.5 ? lc : l;
			off += belly_gut_offset(lb, organ_torso_profile(lb.y));
		}
		// t183u（0.4.89）：子宫气球巨胀时肠子被挤出椭球（向两侧 / 后上）
		if (uinf_e.w > 0.0) {
			off += uterus_gut_push(l + off);
		}
		if (belly_g.w > 0.0) {
			off += texture(gut_unfold_tex, vec2((clamp(along, 0.0, 1.0) * 1023.0 + 0.5) / 1024.0, 0.5)).rgb;
		}
		off += rod_offset(l + off);
		off += anus_dilate_offset(l + off, 0.0015);
		// t132u：弯曲部插入管（偏离路线中心线）把肠壁沿管推开
		if (scope_line[0].w > 0.0) {
			off += scope_line_offset(l + off);
		}
		off += scope_sphere_offset(l + off);
	} else if (is_uterus || rigid_follow) {
		// 顶升宫体/附件只走刚体实例变换；宫体/宫腔只保留被球（和杆）撑开。
		if (is_uterus) {
			// t170u：宫颈口小通道（cervix_canal_offset）以前只加在阴道上，子宫外壁 / 宫腔在 os 环处不动 →
			// 三块网格共用的 os 环常驻裂开约 2–2.5 mm（内窥镜近看就是「撕裂破面」）。现在宫体 / 宫腔同样加，环保持焊在一起。
			off += cervix_canal_offset(l + off);
			off += uterus_ball_offset(l + off);
		}
		// t124u：阴道内窥镜插入管 / 尖端撑开宫颈管、输卵管，顶动卵巢
		// t132u：先球后折线。球心总在原腔内（宫腔顶壁时球心留在壁内侧、半径伸到尖端前），先把前壁整体顶成帐篷；
		// 以前先折线后球：伸出原腔的那段管先把前壁从中间劈开推向两边，再被球推成横跨球面的长三角形（宫壁被「切开」）。
		off += scope_sphere_offset(l + off);
		if (scope_line[0].w > 0.0) {
			// 推两遍：弯曲处（输卵管）按最近一段推开的顶点可能仍在相邻段的圆柱里，第二遍补齐
			float wall_os = scope_wall * (1.0 - scope_os_w(l));   // t170u：os 环处外壁壁厚淡到 0（和阴道 / 宫腔同一圈）
			off += scope_line_offset_w(l + off, wall_os);
			off += scope_line_offset_w(l + off, wall_os);
			// 折线在球外侧经过时会把已推到球面的顶点又往球心推（宫角 / 输卵管口处尖端净空掉到 0）：再过一遍球
			off += scope_sphere_offset(l + off);
		}
		// 附件：子宫端跟宫体走，远端按到宫体的距离部分滞留回原位（韧带牵拉）。
		if (rigid_follow && adnexa_lag.x > 1e-4) {
			vec3 pr = (uter_carry_inv * vec4(l, 1.0)).xyz;
			float k = adnexa_lag.x * smoothstep(adnexa_lag.y, adnexa_lag.z, uter_cap_dist(pr));
			off += (pr - l) * k;
		}
	} else {
		// 阴道等：不加内脏胶囊排斥，以免宫颈端被挤扭。
		if (shell_classify > 0.5) {
			off += canal_bow_offset(l + off) * (1.0 - os_w);
		}
		stir_v = canal_stir_offset(l + off);
		off += stir_v;
		// 0.4.40（t108u）：阴道顶端连到宫颈的平移放在撑开之前——先把通道整体移到宫颈（杆轴）上，
		// 再按杆/球径向撑开；以前先撑开再平移，宫颈摆到杆轴时会把撑开的穹窿再推偏一次，球从侧面露出。
		if (canal_stretch_k > 0.5) {
			vec3 ref = mix(canal_link_s.xyz, stir_v, canal_link_apex(l));
			off += (canal_link.xyz - ref) * canal_link_w(l);
		}
		off += spec_center_offset(l + off);
		off += speculum_offset(l + off);
		off += dilate_offset(l + off) * (1.0 - os_w);
		off += cervix_canal_offset(l + off);
		if (os_w > 0.0 && scope_line[0].w > 0.0) {
			// t170u：宫颈口附近和宫腔同样被插入管折线推开（两遍、壁厚 0）
			vec3 lo1 = scope_line_offset_w(l + off, 0.0);
			lo1 += scope_line_offset_w(l + off + lo1, 0.0);
			off += lo1 * os_w;
		}
		vec4 po = prolapse_offset4(l + off);
		off += po.xyz;
		if (po.w > 0.5) {
			nrm = -nrm;
		}
	}
	if (!is_uterus && !rigid_follow) {
		off += canal_stretch(l + off) * canal_stretch_k;
		off += fundus_lift_offset(l + off);
		if (!is_gut && shell_classify > 0.5) {
			off += canal_reach_offset(l, l + off);
		}
		if (!is_gut) {
			off += rod_clearance_offset(l + off) * (1.0 - os_w);
		}
	}
	off += uterus_live_offset(l + off);
	// t183u / t184u（0.4.89）：子宫气球巨胀 — 子宫 / 宫腔 / 脱垂子宫模型重映射到椭球（uinf_a.w 只写在这些材质上）
	if (uinf_a.w > 0.0) {
		off += uterus_inflate_offset(l + off, uinf_b.w * step(0.0, dot(_shell_n, l + off - uinf_a.xyz)));
	}
	return off;
}

vec3 organ_contain_delta(vec3 wp) {
	if (organ_contain <= 0) return vec3(0.0);
	vec3 l2 = to_ab(wp);
	vec3 c = contain_inside_skin(l2);
	return ab_dir_to_world(c - l2);
}
