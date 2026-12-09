#!/usr/bin/env python3
"""GB-29：程序化生成 食管（咽后 → 贲门，穿膈肌，沿脊柱前方）+ 胃（贲门 → 胃底 → 胃体 → 胃窦 → 幽门，接十二指肠球部），
双层管壁（外 = 浆膜，内 = 黏膜，胃内有纵行皱襞），追加到 organs_mesh.bin，并把 gut_route.json 前接 口腔 → 咽 → 食管 → 胃。
输入：/workspace/notes/wip/organs_mesh.pre_gb29.bin、gut_route.pre_gb29.json（只读）。
坐标：模型空间，x 负 = 人物右侧，y 上，z 前。
"""
import json, struct, gzip, sys, os
import numpy as np
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from gb25_pack import load_pack, FIELDS

SRC_PACK = os.environ.get('GB29_SRC_PACK', '/workspace/notes/wip/organs_mesh.pre_gb29.bin')
SRC_ROUTE = os.environ.get('GB29_SRC_ROUTE', '/workspace/notes/wip/gut_route.pre_gb29.json')
OUT_PACK = 'assets/organs/organs_mesh.bin'
OUT_ROUTE = 'assets/organs/gut_route.json'
SIDES = 48
NEW_BONES = ['C_Neck_a', 'C_Head_a']
PYLORUS = np.array([-0.006, 1.172, 0.074])

# ---- 中心线控制点 (x, y, z, 外半径, 段名)
# 口腔路线点（只进路线，不建网格）
ORAL = [((0.0, 1.486, 0.108), 0.006, 'oral_cavity'), ((0.0, 1.482, 0.080), 0.006, 'oral_cavity'), ((0.0, 1.478, 0.056), 0.006, 'oral_cavity')]
# 食管：咽后（口腔后壁）→ 咽 → 颈段（颈椎前）→ 胸段（胸椎前、略偏左）→ 膈肌食管裂孔 → 腹段 → 贲门
ESO = [
    ((0.000, 1.478, 0.046), 0.0110, 'pharynx'),
    ((0.000, 1.462, 0.036), 0.0105, 'pharynx'),
    ((0.000, 1.440, 0.029), 0.0095, 'pharynx'),
    ((0.000, 1.415, 0.027), 0.0085, 'esophagus_cervical'),
    ((0.001, 1.385, 0.030), 0.0082, 'esophagus_cervical'),
    ((0.002, 1.350, 0.038), 0.0082, 'esophagus_thoracic'),
    ((0.004, 1.315, 0.047), 0.0084, 'esophagus_thoracic'),
    ((0.007, 1.285, 0.055), 0.0084, 'esophagus_thoracic'),
    ((0.010, 1.258, 0.061), 0.0086, 'esophagus_thoracic'),
    ((0.013, 1.244, 0.064), 0.0088, 'esophagus_abdominal'),   # 膈肌食管裂孔 ≈ y 1.245
    ((0.019, 1.232, 0.066), 0.0092, 'esophagus_abdominal'),
]
# 胃：贲门 → 胃底（左上穹顶）→ 胃体（沿左侧下行）→ 角切迹 → 胃窦（向右、偏前）→ 幽门
STO = [
    ((0.026, 1.226, 0.066), 0.0100, 'cardia'),
    ((0.036, 1.233, 0.062), 0.0175, 'cardia'),
    ((0.048, 1.246, 0.057), 0.0245, 'fundus'),
    ((0.060, 1.247, 0.056), 0.0270, 'fundus'),
    ((0.068, 1.232, 0.058), 0.0280, 'stomach_body'),
    ((0.070, 1.212, 0.062), 0.0270, 'stomach_body'),
    ((0.063, 1.196, 0.068), 0.0245, 'stomach_body'),
    ((0.049, 1.188, 0.076), 0.0215, 'antrum'),
    ((0.032, 1.184, 0.082), 0.0185, 'antrum'),
    ((0.016, 1.180, 0.083), 0.0145, 'antrum'),
    ((0.004, 1.176, 0.080), 0.0110, 'pylorus'),
    ((-0.006, 1.172, 0.074), 0.0098, 'pylorus'),
    ((-0.0085, 1.1718, 0.0725), 0.0098, 'pylorus'),   # 伸进十二指肠球部 2.5 mm，接口无缝
]
SEG_LABEL = {'oral_cavity': '口腔', 'pharynx': '咽', 'esophagus_cervical': '食管颈段', 'esophagus_thoracic': '食管胸段',
             'esophagus_abdominal': '食管腹段', 'cardia': '贲门', 'fundus': '胃底', 'stomach_body': '胃体', 'antrum': '胃窦', 'pylorus': '幽门'}


def catmull(ctrl, step):
    P = np.array([c[0] for c in ctrl], float); R = np.array([c[1] for c in ctrl], float)
    segs = [c[2] for c in ctrl]
    Pe = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    Re = np.concatenate([[R[0]], R, [R[-1]]])
    out = []; rr = []; sg = []
    for i in range(len(P) - 1):
        p0, p1, p2, p3 = Pe[i], Pe[i + 1], Pe[i + 2], Pe[i + 3]
        L = np.linalg.norm(p2 - p1)
        n = max(2, int(np.ceil(L / step)))
        for k in range(n):
            t = k / n
            t2, t3 = t * t, t * t * t
            q = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
            out.append(q)
            h = t * t * (3 - 2 * t)
            rr.append(Re[i + 1] * (1 - h) + Re[i + 2] * h)
            sg.append(segs[i] if t < 0.5 else segs[i + 1])
    out.append(P[-1]); rr.append(R[-1]); sg.append(segs[-1])
    return np.array(out), np.array(rr), sg


def resample(C, R, sg, step):
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    n = max(2, int(np.ceil(s[-1] / step)) + 1)
    st = np.linspace(0, s[-1], n)
    Cn = np.stack([np.interp(st, s, C[:, k]) for k in range(3)], 1)
    Rn = np.interp(st, s, R)
    idx = np.clip(np.searchsorted(s, st), 0, len(sg) - 1)
    return Cn, Rn, [sg[i] for i in idx], st


def frames(C, n0=None):
    T = np.gradient(C, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True)
    N = np.zeros_like(C)
    if n0 is None:
        a = np.array([0.0, 0.0, 1.0]) if abs(T[0, 2]) < 0.9 else np.array([1.0, 0.0, 0.0])
        n0 = np.cross(T[0], a)
    N[0] = n0 - T[0] * np.dot(n0, T[0]); N[0] /= np.linalg.norm(N[0])
    for i in range(1, len(C)):
        v = N[i - 1] - T[i] * np.dot(N[i - 1], T[i])
        ln = np.linalg.norm(v)
        N[i] = v / ln if ln > 1e-8 else N[i - 1]
    return T, N, np.cross(T, N)


def bone_weights(y):
    """沿身体高度的骨骼权重（索引：0 Hip, 1 Spine_a, 2 Spine_b, 3 Spine_c, 4 Spine_d, 5 Neck_a, 6 Head_a）。"""
    keys = [(1.10, {2: 0.6, 3: 0.4}), (1.19, {3: 0.7, 2: 0.15, 4: 0.15}), (1.26, {4: 0.8, 3: 0.2}), (1.33, {4: 0.75, 5: 0.25}),
            (1.38, {5: 0.85, 4: 0.15}), (1.43, {5: 0.9, 6: 0.1}), (1.465, {6: 0.85, 5: 0.15}), (1.60, {6: 1.0})]
    if y <= keys[0][0]:
        d = keys[0][1]
    elif y >= keys[-1][0]:
        d = keys[-1][1]
    else:
        for (y0, d0), (y1, d1) in zip(keys[:-1], keys[1:]):
            if y0 <= y <= y1:
                t = (y - y0) / (y1 - y0)
                d = {}
                for k, v in d0.items():
                    d[k] = d.get(k, 0) + v * (1 - t)
                for k, v in d1.items():
                    d[k] = d.get(k, 0) + v * t
                break
    return d


def to4(d):
    it = sorted(d.items(), key=lambda kv: -kv[1])[:4]
    s = sum(v for _, v in it)
    b = [k for k, _ in it] + [0] * (4 - len(it)); w = [v / s for _, v in it] + [0.0] * (4 - len(it))
    return b, w


def mix_w(d, b2, w2, t):
    out = {k: v * (1 - t) for k, v in d.items()}
    for k, v in zip(b2, w2):
        if v > 0:
            out[k] = out.get(k, 0) + v * t
    return out


def curvature(C):
    """整条中心线（食管 + 胃连起来）的曲率大小 / 方向；大小取邻域最大，避免平滑后低估急弯。"""
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    Tg = np.gradient(C, axis=0); Tg /= np.linalg.norm(Tg, axis=1, keepdims=True)
    ds = np.maximum(np.gradient(s), 1e-9)
    K = np.gradient(Tg, axis=0) / ds[:, None]
    kap = np.linalg.norm(K, axis=1)
    for _ in range(3):
        K[1:-1] = 0.25 * K[:-2] + 0.5 * K[1:-1] + 0.25 * K[2:]
    khat = K / np.maximum(np.linalg.norm(K, axis=1)[:, None], 1e-9)
    for _ in range(6):
        kap[1:-1] = 0.25 * kap[:-2] + 0.5 * kap[1:-1] + 0.25 * kap[2:]
    return kap, khat


def wall_tube(C, R, T, N, B, along, kind, curv, duo_bw=None):
    """外壁 + 内壁 + 两端环面。返回网格数组字典。"""
    n = len(C)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    th = np.linspace(0, 2 * np.pi, SIDES + 1)
    is_sto = kind == 'stomach'
    wall = np.where(is_sto, 0.0042, 0.0030) * np.ones(n)
    flat = 0.84 if is_sto else 0.92  # 前后略扁
    folds = 8 if is_sto else 6
    amp = 0.0042 if is_sto else 0.0024
    # 胃两端（贲门 / 幽门）皱襞减弱
    fade = np.ones(n)
    if is_sto:
        fade = np.clip(np.minimum(s / 0.025, (s[-1] - s) / 0.02), 0.15, 1.0)
    uv_rep_u = max(1, int(round(2 * np.pi * R.max() / 0.045))) if is_sto else 1
    uv_rep_v = 0.045
    # 曲率：弯内侧（胃小弯 / 角切迹 / 胃底转折）半径限制在 0.85 / κ 以内，管壁不自交
    kap, khat = curv
    def clamp_r(i, d, r):
        c = float(np.dot(d, khat[i]))
        if c <= 0.0 or kap[i] < 1e-6:
            return r
        lim = 0.9 / kap[i] / c
        # 平滑上限：r → lim 附近软饱和
        return r if r < 0.6 * lim else min(r, 0.6 * lim + 0.4 * lim * np.tanh((r - 0.6 * lim) / (0.4 * lim)))
    pos = []; ctr = []; uv = []; tg = []; al = []; bw = []; inner = []
    for layer in (0, 1):
        for i in range(n):
            bd = bone_weights(C[i, 1])
            if duo_bw is not None and along[i] > 0.82:
                bd = mix_w(bd, duo_bw[0], duo_bw[1], min(1.0, (along[i] - 0.82) / 0.18))
            b4, w4 = to4(bd)
            for j, t in enumerate(th):
                d = np.cos(t) * N[i] + np.sin(t) * B[i]
                dz = d.copy(); dz[2] *= (flat if not is_sto else 0.92 + (flat - 0.92) * min(1.0, s[i] / 0.015))  # 贲门环与食管同扁度
                if layer == 0:
                    r = R[i]
                else:
                    wav = 0.9 * np.sin(2 * np.pi * s[i] / (0.030 if is_sto else 0.05)) + 0.35 * np.sin(2 * np.pi * s[i] / 0.011 + 1.3)
                    f = max(0.0, np.cos(folds * t + wav)) ** 3
                    r = max(R[i] - wall[i] - amp * fade[i] * f, R[i] * 0.22 if not is_sto else 0.003)
                    if not is_sto:
                        r = max(R[i] - wall[i] - amp * f, 0.0016)
                if layer == 1:
                    r = min(r, clamp_r(i, d, R[i]) - wall[i] * 0.8)
                    r = max(r, 0.0016)
                else:
                    r = clamp_r(i, d, r)
                pos.append(C[i] + dz * r); ctr.append(C[i])
                uv.append((j / SIDES * uv_rep_u + (100.0 if layer else 0.0), s[i] / uv_rep_v))
                tg.append(-np.sin(t) * N[i] + np.cos(t) * B[i]); al.append(along[i]); bw.append((b4, w4)); inner.append(layer)
    pos = np.array(pos); ctr = np.array(ctr)
    w = SIDES + 1
    off = n * w
    idx = []
    for i in range(n - 1):
        for j in range(SIDES):
            a = i * w + j; b = a + 1; c = a + w; d = c + 1
            idx += [(a, b, c), (b, d, c)]                       # 外壁
            a2, b2, c2, d2 = a + off, b + off, c + off, d + off
            idx += [(a2, c2, b2), (b2, c2, d2)]                 # 内壁（反向）
    for i in (0, n - 1):                                         # 两端环面（外环 → 内环）
        for j in range(SIDES):
            a = i * w + j; b = a + 1; a2 = a + off; b2 = b + off
            if i == 0:
                idx += [(a, a2, b), (b, a2, b2)]
            else:
                idx += [(a, b, a2), (b, b2, a2)]
    idx = np.array(idx, np.int64)
    # 法线：外层朝外，内层朝腔内（指向中心）
    fn = np.cross(pos[idx[:, 1]] - pos[idx[:, 0]], pos[idx[:, 2]] - pos[idx[:, 0]])
    nrm = np.zeros_like(pos)
    for k in range(3):
        np.add.at(nrm, idx[:, k], fn)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
    inner = np.array(inner)
    outw = ((pos - ctr) * nrm).sum(1)
    # t111u：Godot 正面 = 从相机看顺时针，与上面右手叉积相反。法线（外层朝外 / 内层朝腔内）已按右手算好，
    # 这里只反转绕序，使外层从外面看、内层从腔内看都是正面（否则全是背面：法线被翻转 + organ.gdshader 背面压暗 0.55）。
    idx = idx[:, [0, 2, 1]]
    bad_o = ((inner == 0) & (outw < 0)).mean(); bad_i = ((inner == 1) & (outw > 0)).mean()
    tg = np.array(tg); tg = tg - nrm * (tg * nrm).sum(1, keepdims=True)
    tg /= np.maximum(np.linalg.norm(tg, axis=1, keepdims=True), 1e-9)
    rad = (pos - ctr) * 0.30   # 蠕动 / 位移用的径向量：上消化道只取 30 %（胃不随肠蠕动大幅鼓缩）
    bones = np.array([b for b, _ in bw], np.uint8); wts = np.array([w_ for _, w_ in bw], np.float32)
    return dict(pos=pos.astype(np.float32), nrm=nrm.astype(np.float32), tan=np.hstack([tg, np.ones((len(pos), 1))]).astype(np.float32),
                uv=np.array(uv, np.float32), bone=bones, wt=wts, cust=np.hstack([np.array(al)[:, None], rad]).astype(np.float32),
                idx=idx.astype(np.int32)), (bad_o, bad_i)


def mesh_record(name, mat, group, tex, col, m):
    def ws(s):
        b = s.encode('utf-8'); return struct.pack('<H', len(b)) + b
    out = bytearray(ws(name) + ws(mat))
    out += struct.pack('<Bb', group, tex) + struct.pack('<4f', *col)
    out += struct.pack('<II', len(m['pos']), len(m['idx']) * 3)
    for key, cnt, dt in FIELDS:
        out += np.ascontiguousarray(m[key], dtype=dt).tobytes()
    out += np.ascontiguousarray(m['idx'], dtype='<i4').tobytes()
    return bytes(out)


def build():
    raw, head_end, ms = load_pack(SRC_PACK)
    nb = struct.unpack_from('<I', raw, 8)[0]
    off = 12; names = []
    for _ in range(nb):
        n = struct.unpack_from('<H', raw, off)[0]; names.append(raw[off + 2:off + 2 + n].decode()); off += 2 + n
    assert names == ['C_Hip_a', 'C_Spine_a', 'C_Spine_b', 'C_Spine_c', 'C_Spine_d'], names
    mc = struct.unpack_from('<I', raw, off)[0]
    body_start = off + 4
    route = json.load(open(SRC_ROUTE))
    duo0 = route['nodes'][0]
    duo_bw = (duo0['b'], duo0['w'])

    # 中心线：食管 + 胃连成一条（贲门环共用）
    # 食管 + 胃一条 Catmull-Rom（贲门处切线连续），再在贲门点切开
    Cf, Rf, Sf = catmull(ESO + STO, 0.0008)
    kc = int(np.argmin(np.linalg.norm(Cf - np.array(STO[0][0]), axis=1)))
    Ce, Re, Se = Cf[:kc + 1], Rf[:kc + 1], Sf[:kc + 1]
    Cs, Rs, Ss = Cf[kc:], Rf[kc:], Sf[kc:]
    Ce, Re, Se, se = resample(Ce, Re, Se, 0.0030)
    Cs, Rs, Ss, ss = resample(Cs, Rs, Ss, 0.0020)
    Call = np.vstack([Ce, Cs[1:]])
    Tall, Nall, Ball = frames(Call)
    ne = len(Ce)
    Te, Ne, Be = Tall[:ne], Nall[:ne], Ball[:ne]
    Ts, Ns, Bs = Tall[ne - 1:], Nall[ne - 1:], Ball[ne - 1:]
    ae = se / se[-1]; as_ = ss / ss[-1]
    kap, khat = curvature(Call)
    eso, bad1 = wall_tube(Ce, Re, Te, Ne, Be, ae, 'esophagus', (kap[:ne], khat[:ne]))
    sto, bad2 = wall_tube(Cs, Rs, Ts, Ns, Bs, as_, 'stomach', (kap[ne - 1:], khat[ne - 1:]), duo_bw)
    print('normal orientation bad (eso, sto):', bad1, bad2)
    print('len eso %.3f m  stomach %.3f m  verts %d + %d' % (se[-1], ss[-1], len(eso['pos']), len(sto['pos'])))

    # 碰撞检查：外壁到其它网格顶点的最小距离
    others = []
    for i, m in enumerate(ms):
        P = m['pos']
        if i == 13:
            P = P[m['cust'][:, 0] > 0.012]   # 十二指肠起点（接口）除外
        others.append((i, m['name'], P))
    for nm, mesh, C, R in (('eso', eso, Ce, Re), ('sto', sto, Cs, Rs)):
        nC = len(C); outer = mesh['pos'][:nC * (SIDES + 1)]
        for i, name, P in others:
            sel = P[(P[:, 1] > outer[:, 1].min() - 0.03) & (P[:, 1] < outer[:, 1].max() + 0.03)]
            if len(sel) == 0:
                continue
            # 点在管内？用中心线距离 - 半径
            dc = np.linalg.norm(sel[:, None, :] - C[None, :, :], axis=2) - R[None, :]
            k = dc.min(1)
            j = np.argmin(dc, 1)
            if k.min() < 0.004:
                worst = np.argmin(k)
                print('  %s vs %d %s: min clearance %.1f mm at %s (centre idx %d / %d)' % (nm, i, name, k.min() * 1000, np.round(sel[worst], 3), j[worst], nC))

    # 网格写回：新骨骼追加到骨骼表，新网格追加到末尾
    head = bytearray(raw[:8]) + struct.pack('<I', nb + len(NEW_BONES))
    for n in names + NEW_BONES:
        b = n.encode(); head += struct.pack('<H', len(b)) + b
    head += struct.pack('<I', mc + 2)
    body = raw[body_start:]
    rec_e = mesh_record('Esophagus', 'Esophagus', 0, 3, (0.86, 0.60, 0.58, 1.0), eso)
    rec_s = mesh_record('Stomach', 'Stomach', 0, 2, (0.90, 0.66, 0.62, 1.0), sto)
    out = bytes(head) + body + rec_e + rec_s
    Path(OUT_PACK).write_bytes(gzip.compress(out, compresslevel=9))

    # 路线：口腔 → 咽 → 食管 → 胃 → 原十二指肠起点
    nodes = []
    def add(p, a, kind, seg, r):
        bd = bone_weights(p[1])
        if kind == 'stomach' and a > 0.82:
            bd = mix_w(bd, duo_bw[0], duo_bw[1], min(1.0, (a - 0.82) / 0.18))
        b4, w4 = to4(bd)
        nodes.append({'p': [round(float(x), 5) for x in p], 'a': round(float(a), 5), 'm': kind, 'seg': seg, 'r': round(float(r), 5), 'b': b4, 'w': [round(float(x), 4) for x in w4]})
    Co, Ro, So = catmull(ORAL + [ESO[0]], 0.0015)
    Co, Ro, So, _ = resample(Co, Ro, So, 0.0030)
    for p, r, sg in zip(Co[:-1], Ro[:-1], So[:-1]):
        add(p, 0.0, 'esophagus', sg, r)
    # 路线在管腔中心，半径 = 腔半径（外径 - 壁厚）
    step_e = max(1, int(round(0.003 / 0.003)))
    for i in range(0, ne - 1, step_e):
        add(Ce[i], ae[i], 'esophagus', Se[i], max(Re[i] - 0.003, 0.002))
    # 胃路线在 0.0020 采样里每隔 1 个取一个（≈ 4 mm），最后一个点在幽门（不含伸进十二指肠的那 2.5 mm）
    ipy = int(np.argmin(np.linalg.norm(Cs - PYLORUS, axis=1)))
    for i in list(range(0, ipy, 2)):
        add(Cs[i], as_[i], 'stomach', Ss[i], max(Rs[i] - 0.0042, 0.003))
    new_route = dict(route)
    new_route['nodes'] = nodes + route['nodes']
    new_route['note'] = 'GB-29 full GI centre route: oral cavity -> pharynx -> esophagus -> stomach -> duodenum -> jejunum -> ileum -> ileocecal -> colon -> anus'
    new_route['eso_len'] = float(se[-1]); new_route['stomach_len'] = float(ss[ipy])
    json.dump(new_route, open(OUT_ROUTE, 'w'), ensure_ascii=False, separators=(',', ':'))
    print('route nodes %d (+%d)' % (len(new_route['nodes']), len(nodes)))
    return Ce, Re, Cs, Rs


if __name__ == '__main__':
    build()
