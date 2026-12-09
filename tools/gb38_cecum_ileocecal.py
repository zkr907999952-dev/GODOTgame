#!/usr/bin/env python3
"""t112u：盲肠重做 + 回盲部（回肠末端汇入盲肠）+ 阑尾。

问题（0.4.67）：真实布局小肠末端（-0.030, 0.992, 0.074）悬在盲肠细尖（半径 11 mm 的横向小管）正上方，
和大肠根本没接上；盲肠比升结肠（17 mm）还细，没有圆钝的盲端，也没有阑尾。

做法（在当前 organs_mesh.bin / gut_route.json 上就地后处理，生成器链的最后一环；不是从头重建，
所以带幂等保护：路线 note 含 "gb38" 就拒绝再跑。重跑 gb26 / gb32 / gb36 后需要重新跑本脚本，再跑 gb37）：
1. 大肠近端网格（ms[12]）：丢掉旧的 0..K-1 圈（盲肠细管 + 过渡），用新中心线重建「圆钝盲端 + 比升结肠粗的盲肠」，
   第 K 圈起沿用旧顶点（接缝位置、法线、haustra 相位都对得上）；结肠袋 / 结肠带沿用 gb26 的公式，
   三条结肠带向阑尾根部收拢。
2. 回盲部：盲肠内侧后壁挖一个孔，孔边缘与「小肠末端环」之间用 zipper 带缝合；孔内是向肠腔内凸起的回盲瓣乳头（圆顶 + 唇），
   整体在大肠网格里闭合 → 经典小肠模式下也是封闭的盲肠，不会漏洞。
3. 小肠真实网格（ms[13]）：丢掉旧末端若干圈，用新路径（平滑弯向盲肠内侧壁）重建，末端环 W 与大肠网格里的环 W 顶点逐点重合（间隙 0），
   末端略喇叭口外翻形成领口，法线取平均。
4. 阑尾：盲肠后内侧回盲瓣下方，细管（≈ 7 mm 粗，≈ 6 cm 长，卷向盆腔），与盲肠壁同样用孔 + zipper 缝合，尖端圆钝；并入大肠近端网格。
5. 路线 gut_route.json：小肠末端节点换新路径，大肠起始节点换「瓣口 → 盲肠腔 → 升结肠」；记录 appendix 元数据。
用法： python3 tools/gb38_cecum_ileocecal.py [pack_in] [route_in] [pack_out] [route_out]   （默认就地）
之后必须： python3 tools/gb37_smooth_seams.py ；再跑 v0468_check / v0470_ileocecal_check。
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gb25_pack import load_pack, write_pack  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
W_C = 25                 # 大肠每圈顶点（24 边 + 接缝重复）
SIDES_C = 24
W_S = 17                 # 小肠每圈顶点（16 边 + 接缝重复）
SIDES_S = 16
K_RING = 20              # 大肠近端：旧第 20 圈起保留
E0_RING = 692            # 小肠：旧第 692 圈保留，之后重建
HAUSTRA = 0.07
HAUSTRA_PERIOD = 0.016
UV_REP_C = 0.07
UV_REP_S = 0.04
UV_REP_A = 0.04

# ---- 设计参数（绑定空间：x 负 = 人体右侧，y 向上，z 向前）
POUCH_BOTTOM = np.array([-0.0610, 0.9665, 0.0715])
R_POUCH = 0.0178         # 盲肠半径（升结肠 17 mm；t115u 由 21.5 缩小）
R_ASC = 0.0170
VALVE_Y = 0.9825         # 回盲瓣中心高度（盲端以上约 3.4 cm）
VALVE_DIR = np.array([0.88, 0.0, -0.47])   # 内侧偏后（+x 内侧，-z 后）
R_COLLAR = 0.0072        # 瓣口环（领口）半径
R_CUT_VALVE = 0.0105
LIFT = 0.0003
PRE_GB38_REV = '02cce7e'   # gb38 之前最后一个提交（t111u）
DIR_Z = 0.30
TAIL_RB = (0.008, 0.010, 0.012, 0.015)
TAIL_YT = (0.955, 0.962, 0.970, 0.978, 0.986)
APP_Y = 0.981
APP_DIR = np.array([0.42, -0.10, -0.90])   # 后内侧
R_APP = 0.0025
APP_LEN = 0.040
R_APP_BASE = 0.0034
R_CUT_APP = 0.0046


def unit(v):
    v = np.asarray(v, float)
    return v / max(np.linalg.norm(v), 1e-12)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def hermite(P0, T0, P1, T1, n):
    t = np.linspace(0, 1, n)[:, None]
    h00 = 2 * t ** 3 - 3 * t ** 2 + 1
    h10 = t ** 3 - 2 * t ** 2 + t
    h01 = -2 * t ** 3 + 3 * t ** 2
    h11 = t ** 3 - t ** 2
    return h00 * P0 + h10 * T0 + h01 * P1 + h11 * T1


def arclen(C):
    return np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])


def resample_poly(C, step, extra=None):
    s = arclen(C)
    n = max(2, int(round(s[-1] / step)) + 1)
    t = np.linspace(0, s[-1], n)
    out = np.stack([np.interp(t, s, C[:, k]) for k in range(3)], 1)
    return out


def tangents(C):
    T = np.gradient(C, axis=0)
    return T / np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-12)


def frames_from(C, N0, from_end=False):
    """平行移动标架。from_end=True 时 N0 给在最后一圈，向前回推。"""
    T = tangents(C)
    n = len(C)
    N = np.zeros_like(C)
    order = range(n - 1, -1, -1) if from_end else range(n)
    prev = None
    for i in order:
        if prev is None:
            v = N0 - T[i] * np.dot(N0, T[i])
        else:
            v = prev - T[i] * np.dot(prev, T[i])
        ln = np.linalg.norm(v)
        v = v / ln if ln > 1e-9 else (prev if prev is not None else unit(np.cross(T[i], [0, 0, 1.0])))
        N[i] = v
        prev = v
    B = np.cross(T, N)
    return T, N, B


def ring_center_radius(pos, w, i):
    pts = pos[i * w:(i + 1) * w - 1]
    c = pts.mean(0)
    return c, np.linalg.norm(pts - c, axis=1).mean()


def rays_hit(orig, d, P, F, outward=None):
    """射线 / 三角形（Möller–Trumbore）。返回最近命中 (t, tri)，找不到返回 None。"""
    a, b, c = P[F[:, 0]], P[F[:, 1]], P[F[:, 2]]
    e1, e2 = b - a, c - a
    h = np.cross(d, e2)
    det = (e1 * h).sum(1)
    ok = np.abs(det) > 1e-14
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s = orig - a
    u = (s * h).sum(1) * inv
    q = np.cross(s, e1)
    v = (d * q).sum(1) * inv
    t = (e2 * q).sum(1) * inv
    hit = ok & (u >= -1e-9) & (v >= -1e-9) & (u + v <= 1 + 1e-9) & (t > 0)
    if not hit.any():
        return None
    ids = np.where(hit)[0]
    k = ids[np.argmax(t[ids])] if outward else ids[np.argmin(t[ids])]
    return float(t[k]), int(k)


def face_normals_godot(P, F):
    """Godot 正面法向（= -右手叉积），未归一化。"""
    return -np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]])


def vertex_normals(P, F):
    fn = face_normals_godot(P, F)
    n = np.zeros_like(P)
    for k in range(3):
        np.add.at(n, F[:, k], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def grid_tris(n_rings, w, off=0):
    """与 gb26 tube() 反转后一致：(a,c,b),(b,c,d)，Godot 正面朝外。"""
    t = []
    for i in range(n_rings - 1):
        for j in range(w - 1):
            a = off + i * w + j
            b = a + 1
            c = a + w
            d = c + 1
            t.append((a, c, b))
            t.append((b, c, d))
    return np.array(t, np.int64)


# --------------------------------------------------------------------------- 大肠近端：盲肠
def build_cecum_rings(old, K, appendix_dir_world, y_app):
    """返回新盲肠的环数组 dict（pos / uv / along / ctr / N / B / T / R / s）与中心线。"""
    pos = old['pos'].astype(np.float64)
    cK = np.array([ring_center_radius(pos, W_C, i)[0] for i in range(K - 1, K + 2)])
    cK0 = cK[1]
    TK = unit(cK[2] - cK[0])
    v0 = pos[K * W_C] - cK0
    N_K = unit(v0 - TK * np.dot(v0, TK))
    # 旧整条中心线弧长（环心）到第 K 圈
    cen_old = np.array([ring_center_radius(pos, W_C, i)[0] for i in range(K + 1)])
    s_old_K = arclen(cen_old)[-1]
    a_K = float(old['cust'][K * W_C, 0])
    v_K = float(old['uv'][K * W_C, 1])
    # 新中心线：盲端底 B → 第 K 圈环心，Hermite（起点切线向上，略向外侧倾）
    B0 = POUCH_BOTTOM
    chord = np.linalg.norm(cK0 - B0)
    Tb = unit(np.array([-0.05, 1.0, 0.0]))
    C_dense = hermite(B0, Tb * chord * 1.0, cK0, TK * chord * 1.0, 400)
    C_dense = resample_poly(C_dense, 0.0005)
    s_dense = arclen(C_dense)
    L = s_dense[-1]
    # 半径剖面：圆钝盲端（半球） + 逐渐收到升结肠
    s_h = R_POUCH
    def R_of(s):
        s = np.asarray(s, float)
        cap = np.sqrt(np.clip(1 - ((s_h - s) / s_h) ** 2, 0, 1)) * R_POUCH
        taper = R_POUCH + (R_ASC - R_POUCH) * smoothstep(0.020, L, s)
        return np.where(s < s_h, cap, taper)
    # 取环：半球部分按极角等分，其后每 2.5 mm
    s_rings = []
    nc = 6
    for k in range(1, nc + 1):
        phi = k * (np.pi / 2) / nc
        s_rings.append(s_h * (1 - np.cos(phi)))
    s_next = s_h + 0.0025
    while s_next < L - 0.0012:
        s_rings.append(s_next)
        s_next += 0.0025
    s_rings = np.array(s_rings)
    Cr = np.stack([np.interp(s_rings, s_dense, C_dense[:, k]) for k in range(3)], 1)
    Rr = R_of(s_rings)
    # 最后一圈 = 旧第 K 圈（不在新环里），把它的环心接在末尾做标架
    C_all = np.vstack([Cr, cK0[None]])
    T_all, N_all, B_all = frames_from(C_all, N_K, from_end=True)
    # 结肠带：三条（真实结肠有三条带），收向阑尾根部
    s_all = np.concatenate([s_rings, [L]])
    # 阑尾根部在环系中的角度 θ_a(i)
    s_app = np.interp(y_app, C_dense[:, 1], s_dense)       # 阑尾根高度对应弧长
    rings = []
    th = np.linspace(0, 2 * np.pi, SIDES_C + 1)
    s_off = s_old_K - L
    for i in range(len(s_rings)):
        Ci, Ri, Ni, Bi = Cr[i], Rr[i], N_all[i], B_all[i]
        s_arc = s_rings[i]
        s_old_like = s_off + s_arc
        hf = 1.0 + HAUSTRA * (0.5 + 0.5 * np.cos(2 * np.pi * s_old_like / HAUSTRA_PERIOD))
        # 带的角度：从 K 圈的 2πk/3 渐变到收拢向阑尾角
        u_a = appendix_dir_world
        theta_a = np.arctan2(np.dot(u_a, Bi), np.dot(u_a, Ni))
        wgt = float(smoothstep(L, s_app, s_arc)) if s_arc >= s_app else 1.0
        amp = 1.0 if s_arc >= s_app else float(0.15 + 0.85 * smoothstep(0.0, s_app, s_arc) ** 1.5)
        pts = []
        for tj in th:
            notch = 0.0
            for k in range(3):
                base = 2 * np.pi * k / 3
                d = (theta_a - base + np.pi) % (2 * np.pi) - np.pi
                thk = base + wgt * d * 0.80
                notch += max(0.0, np.cos(tj - thk)) ** 108
            notch = min(notch, 1.0)
            rr = Ri * hf * (1.0 - HAUSTRA * 0.8 * notch * amp)
            pts.append(Ci + rr * (np.cos(tj) * Ni + np.sin(tj) * Bi))
        rings.append(np.array(pts))
    rings = np.array(rings)
    info = dict(Cr=Cr, Rr=Rr, s_rings=s_rings, L=L, N=N_all[:-1], B=B_all[:-1], T=T_all[:-1],
                a_K=a_K, v_K=v_K, s_old_K=s_old_K, cK0=cK0, TK=TK, C_dense=C_dense, s_dense=s_dense, R_of=R_of)
    return rings, info


def nearest_idx(src, dst, chunk=1500):
    out = np.zeros(len(dst), np.int64)
    s2 = (src ** 2).sum(1)
    for i in range(0, len(dst), chunk):
        d = dst[i:i + chunk]
        out[i:i + chunk] = np.argmin(s2[None, :] - 2 * d @ src.T, 1)
    return out


def boundary_loop(removed, kept, P):
    """被删三角形与保留三角形之间的边界：返回顶点环（有序）。"""
    def edges(F):
        E = np.vstack([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]])
        return E
    Er = edges(removed)
    Ek = edges(kept)
    ks = set(map(tuple, np.sort(Ek, axis=1).tolist()))
    bnd = [tuple(e) for e in Er.tolist() if tuple(sorted(e)) in ks]
    # 也要排除删除区内部共享边（出现两次的）
    from collections import Counter
    cnt = Counter(tuple(sorted(e)) for e in Er.tolist())
    bnd = [e for e in bnd if cnt[tuple(sorted(e))] == 1]
    adj = {}
    for a, b in bnd:
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)
    start = bnd[0][0]
    loop = [start]
    prev = None
    cur = start
    while True:
        nxt = [x for x in adj[cur] if x != prev]
        if prev is None:
            nxt = adj[cur][:1]
        if not nxt:
            break
        n_ = nxt[0]
        if n_ == start:
            break
        loop.append(n_)
        prev, cur = cur, n_
        if len(loop) > 500:
            raise RuntimeError("boundary loop did not close")
    if len(loop) != len(adj):
        raise RuntimeError("boundary has multiple loops: loop %d vs verts %d" % (len(loop), len(adj)))
    return np.array(loop)


def zipper(loopA, angA, ringW, angW):
    """两个封闭环（各自按角度升序）之间的三角带；返回 [(a_idx|None, ...)] 以 ('A', i, j) / ('W', i, j) 表示。"""
    V = len(loopA)
    M = len(ringW)
    # 旋转 A 使其从第一个 >= angW[0] 的顶点开始
    a = np.array(angA)
    w = np.array(angW)
    w0 = w[0]
    a_rel = (a - w0) % (2 * np.pi)
    start = int(np.argmin(a_rel))
    order = [(start + k) % V for k in range(V)]
    a_un = a_rel[order]
    a_un = np.concatenate([a_un, [a_un[0] + 2 * np.pi]])
    w_un = (w - w0) % (2 * np.pi)
    w_un = np.concatenate([w_un, [2 * np.pi]])
    ia = jw = 0
    tris = []
    while ia < V or jw < M:
        adv_a = ia < V and (jw >= M or a_un[ia + 1] <= w_un[jw + 1])
        ai = loopA[order[ia % V]]
        if adv_a:
            tris.append((ai, loopA[order[(ia + 1) % V]], ringW[jw % M]))
            ia += 1
        else:
            tris.append((ai, ringW[(jw + 1) % M], ringW[jw % M]))
            jw += 1
    return np.array(tris, np.int64)


def orient_tris(P, F, want_dirs):
    """每个三角形的 Godot 正面法向要与 want_dirs[k] 同向；反了就换序。"""
    F = F.copy()
    fn = face_normals_godot(P, F)
    flip = (fn * want_dirs).sum(1) < 0
    F[flip] = F[flip][:, [0, 2, 1]]
    return F


def band(ringA, ringB):
    """两个等长封闭环之间的四边形带（环内顶点按角度对应），返回三角形。"""
    m = len(ringA)
    t = []
    for j in range(m):
        a0, a1 = ringA[j], ringA[(j + 1) % m]
        b0, b1 = ringB[j], ringB[(j + 1) % m]
        t.append((a0, a1, b0))
        t.append((a1, b1, b0))
    return np.array(t, np.int64)


# --------------------------------------------------------------------------- 主流程
def find_meshes(ms):
    colon = si = None
    for i, m in enumerate(ms):
        if m['name'].startswith('Tjocktarm') and m['vc'] % W_C == 1:
            colon = i
        if m['name'].startswith('Tunntarm'):
            si = i
    return colon, si


def nodes_dense(C, Rr):
    return C, Rr


def appendix_path(P_root, d0, n_out, length, obstacles, step=0.002):
    """从根部沿向外法线出发，渐渐弯向盆腔（下 + 内），避开障碍点云。返回 (C, dirs)。"""
    best = None
    down = np.array([0.0, -1.0, 0.0])
    med = np.array([1.0, 0.0, 0.0])
    for kappa in (22.0, 28.0, 16.0, 34.0, 10.0, 40.0):
        for sw in (0.0, 0.5, -0.5, 1.0):
            d = unit(d0)
            P = P_root.copy()
            C = [P.copy()]
            n_steps = int(round(length / step))
            for k in range(n_steps):
                tgt = unit(down + med * (0.5 + sw) * 0.6 + np.array([0, 0, -0.15]))
                d = unit(d + (tgt - d * np.dot(tgt, d)) * kappa * step)
                P = P + d * step
                C.append(P.copy())
            C = np.array(C)
            dist = np.min(np.linalg.norm(obstacles[None, ::1] - C[::3, None, :], axis=2), axis=1) if len(obstacles) else np.full(len(C[::3]), 1.0)
            # 前 8 mm 是离开盲肠的出口段，不参与碰撞判断
            md = dist[3:].min() if len(dist) > 3 else dist.min()
            if best is None or md > best[0]:
                best = (md, C, kappa, sw)
    return best


def build_pack(raw, he, ms, route, report=None, quiet=False):
    ci, si = find_meshes(ms)
    old = ms[ci]
    sm = ms[si]
    log = (lambda *a: None) if quiet else print
    posC = old['pos'].astype(np.float64)
    nC_old = old['vc'] if 'vc' in old else len(posC)
    nC_old = len(posC)
    n_rings_old = nC_old // W_C
    # ---------------- 盲肠中心线与环
    # 阑尾根方向（世界）→ 环的 θ_a 用
    app_dir_world = unit(APP_DIR)
    rings, info = build_cecum_rings(old, K_RING, app_dir_world, APP_Y)
    n_new = len(rings)
    log("盲肠新环", n_new, "L=%.4f" % info['L'])
    Cd, sd = info['C_dense'], info['s_dense']
    # ---------------- 阀口位置
    y_valve = VALVE_Y
    s_e = float(np.interp(y_valve, Cd[:, 1], sd))
    A_e = np.array([np.interp(s_e, sd, Cd[:, k]) for k in range(3)])
    n_dir = unit(VALVE_DIR)
    # 先用新环构造一个临时网格以射线求交
    base_pos = rings.reshape(-1, 3)
    # 与旧环（>= K）一起
    old_keep = posC[K_RING * W_C:(n_rings_old) * W_C]
    P_body = np.vstack([base_pos, old_keep])
    n_tot_rings = n_new + n_rings_old - K_RING
    F_body = grid_tris(n_tot_rings, W_C)
    # 本函数返回 P_body 与 F_body 前向外朝向的校正 -> 检查
    fn = face_normals_godot(P_body, F_body)
    ctr_idx = np.repeat(np.arange(n_tot_rings), W_C - 1)
    # 外向检验：三角形法向与（质心-环心）点积
    cen_ring = np.array([P_body[i * W_C:(i + 1) * W_C - 1].mean(0) for i in range(n_tot_rings)])
    tri_ring = (F_body[:, 0] // W_C)
    tri_cent = P_body[F_body].mean(1)
    outward = ((fn * (tri_cent - cen_ring[tri_ring])).sum(1) > 0).mean()
    log("盲肠网格朝外面比例（需=1）%.4f" % outward)
    assert outward > 0.99
    # ---- 回肠末端：沿旧路径继续 → 圆弧转向 → 直线插入盲肠内侧壁（射线求交得瓣口）
    plan = plan_tail(sm, P_body, F_body, ms, ci, si, log)
    P_e, n_e = plan['P_e'], plan['n_e']
    ctx = dict(P_body=P_body, F_body=F_body, P_e=P_e, n_e=n_e, A_e=A_e, info=info, ci=ci, si=si, plan=plan,
               n_new=n_new, n_tot_rings=n_tot_rings, old=old, sm=sm, n_rings_old=n_rings_old, log=log)
    return stage2(raw, he, ms, route, ctx)


def _bnd_adj(removed, kept):
    from collections import Counter
    def edges(F):
        return np.vstack([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]])
    Er = edges(removed)
    ks = set(map(tuple, np.sort(edges(kept), axis=1).tolist())) if len(kept) else set()
    cnt = Counter(tuple(sorted(e)) for e in Er.tolist())
    bnd = [e for e in cnt if cnt[e] == 1 and e in ks]
    adj = {}
    for a, b in bnd:
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)
    return adj


def _loops(adj):
    seen = set()
    loops = []
    for st in adj:
        if st in seen:
            continue
        lp = [st]
        seen.add(st)
        prev, cur = None, st
        while True:
            nx = [x for x in adj[cur] if x != prev and x not in seen]
            if not nx:
                break
            prev, cur = cur, nx[0]
            seen.add(cur)
            lp.append(cur)
        loops.append(lp)
    return loops


def cut_hole(P, F, centre, radius, others=None):
    """删掉质心在球内的三角形，并清理成「单一封闭边界环」。返回 (保留, 删除, 环顶点)。"""
    cent = P[F].mean(1)
    rem = np.linalg.norm(cent - centre, axis=1) < radius
    # UV 接缝上位置相同的重复顶点在拓扑分析里按位置焊接
    q = np.round(P / 1e-6).astype(np.int64)
    _, first, inv = np.unique(q, axis=0, return_index=True, return_inverse=True)
    canon = first[inv.ravel()]
    Fc = canon[F]
    for _ in range(40):
        removed, kept = F[rem], F[~rem]
        keep_all = Fc[~rem]
        adj = _bnd_adj(Fc[rem], keep_all)
        bad = [v for v, nb in adj.items() if len(nb) != 2]
        loops = _loops(adj)
        if not bad and len(loops) == 1:
            return kept, removed, np.array(loops[0])
        kill = set(bad)
        if len(loops) > 1:
            loops.sort(key=len, reverse=True)
            for lp in loops[1:]:
                kill.update(lp)
        if not kill:
            break
        km = np.isin(Fc, list(kill)).any(1)
        rem = rem | km
    raise RuntimeError("hole cleanup failed")


def circle_basis(n):
    """n 的正交基：e_h（偏水平）、e_v。"""
    up = np.array([0.0, 1.0, 0.0])
    e_h = unit(np.cross(up, n))
    e_v = unit(np.cross(n, e_h))
    return e_h, e_v


def arc_path(c0, T0, dirF, Rb, d1, step=0.0005):
    pts = [c0]
    p = c0.copy()
    for _ in range(int(round(d1 / step))):
        p = p + T0 * step
        pts.append(p.copy())
    th = float(np.arccos(np.clip(np.dot(T0, dirF), -1, 1)))
    ax = np.cross(T0, dirF)
    ax = unit(ax) if np.linalg.norm(ax) > 1e-9 else unit(np.cross(T0, [0, 0, 1.0]))
    perp = np.cross(ax, T0)
    n_arc = max(2, int(round(Rb * th / step)))
    for k in range(1, n_arc + 1):
        ph = th * (k - 0.5) / n_arc
        d = T0 * np.cos(ph) + perp * np.sin(ph)
        p = p + d * (Rb * th / n_arc)
        pts.append(p.copy())
    return np.array(pts)


def plan_tail(sm, P_body, F_body, ms, ci, si, log):
    pos = sm['pos'].astype(np.float64)
    cen = lambda i: pos[i * W_S:(i + 1) * W_S - 1].mean(0)
    rid = np.arange(len(pos) - 1) // W_S
    obst_l = [pos[:-1][rid < E0_RING - 6][::2]]
    for k, m in enumerate(ms):
        if k not in (ci, si):
            obst_l.append(m['pos'].astype(np.float64)[::3])
    obst_base = np.vstack(obst_l)
    c0 = cen(E0_RING)
    T0 = unit(cen(E0_RING + 1) - cen(E0_RING - 1))
    R0 = float(np.linalg.norm(pos[E0_RING * W_S:(E0_RING + 1) * W_S - 1] - c0, axis=1).mean())
    best = None
    for Rb in TAIL_RB:
        for yt in TAIL_YT:
            dirF = unit(np.array([-0.93, -0.12, DIR_Z]))
            cand = None
            for it in range(6):
                bestd = None
                for d1 in np.arange(0.0, 0.045, 0.002):
                    pts = arc_path(c0, T0, dirF, Rb, d1)
                    h = rays_hit(pts[-1], dirF, P_body, F_body)
                    if h is None:
                        continue
                    if np.dot(face_normals_godot(P_body, F_body[h[1]:h[1] + 1])[0], dirF) > 0:
                        continue   # 射线从盲肠内部出发（命中的是背面）
                    if h[0] < 0.008:
                        continue   # 弧末到壁至少 8 mm 直线段，末环才能垂直插入
                    Ph = pts[-1] + dirF * h[0]
                    sc = abs(Ph[1] - yt)
                    if bestd is None or sc < bestd[0]:
                        bestd = (sc, d1, pts, Ph, h)
                if bestd is None:
                    break
                sc, d1, pts, Ph, h = bestd
                nw = unit(face_normals_godot(P_body, F_body[h[1]:h[1] + 1])[0])
                if np.dot(nw, dirF) > 0:
                    nw = -nw
                # nw 指向壁外（与 dirF 反向）
                new_dir = unit(0.4 * dirF + 0.6 * (-nw))
                cand = (d1, pts, Ph, nw, dirF.copy(), h)
                dirF = new_dir
            if cand is None:
                continue
            d1, pts, Ph, nw, dF, h = cand
            tilt = np.degrees(np.arccos(np.clip(np.dot(-dF, nw), -1, 1)))
            path = np.vstack([pts, [Ph - dF * LIFT]])
            ob = obst_base[np.linalg.norm(obst_base - Ph, axis=1) < 0.12]
            body_far = P_body[np.linalg.norm(P_body - Ph, axis=1) > 0.024]
            ob = np.vstack([ob, body_far[::2][np.linalg.norm(body_far[::2] - Ph, axis=1) < 0.12]])
            q = path[6::4]
            clr = float(np.sqrt(((q[:, None, :] - ob[None]) ** 2).sum(2).min())) - R0
            plen = float(arclen(path)[-1])
            # 回肠末端环（半径 R_COLLAR、垂直于入口轴）也要算进 v0466「小肠下部两侧内收」的半宽
            e1, e2 = circle_basis(-dF)
            ringp = np.array([path[-1] + R_COLLAR * (np.cos(t) * e1 + np.sin(t) * e2) for t in np.linspace(0, 2 * np.pi, 24)])
            allp = np.vstack([path[:, None, :] + 0 * path[:, None, :], ])[:, 0, :]
            tubep = np.vstack([ringp, np.array([p_ + R0 * v_ for p_ in path[::2] for v_ in (np.array([1.0, 0, 0]), np.array([-1.0, 0, 0]))])])
            band = tubep[(tubep[:, 1] > 0.995) & (tubep[:, 1] < 1.03)]
            wide = float(np.abs(band[:, 0]).max()) if len(band) else 0.0
            score = min(clr, 0.006) * 200 - plen * 20 - tilt * 0.05 + (0 if clr > 0.0025 else -10) + (0 if tilt < 10.0 else -20) + 0
            if best is None or score > best[0]:
                best = (score, dict(path=path, P_e=Ph, n_e=-dF, wall_n=nw, tilt=tilt, Rb=Rb, yt=yt, clr=clr, len=plen, c0=c0, T0=T0, R0=R0))
    if best is None:
        raise RuntimeError("no tail plan")
    pl = best[1]
    log("回盲部规划：Rb=%.0f mm  瓣口高度 %.4f  路径 %.1f mm  净距 %.1f mm  入口倾角 %.1f°  P_e=%s" % (pl['Rb'] * 1000, pl['yt'], pl['len'] * 1000, pl['clr'] * 1000, pl['tilt'], np.round(pl['P_e'], 4)))
    return pl


def build_si_tail(sm, plan):
    """小肠第 E0_RING 圈之后重建：沿 plan 路径（旧路径延续 → 圆弧 → 垂直插入盲肠壁），末 12 mm 略喇叭口外翻。"""
    pos = sm['pos'].astype(np.float64)
    c0, R0 = plan['c0'], plan['R0']
    path = plan['path']
    s_d = arclen(path)
    L = s_d[-1]
    n_steps = max(3, int(round(L / 0.0029)))
    sv = np.linspace(0, L, n_steps + 1)
    C = np.stack([np.interp(sv, s_d, path[:, k]) for k in range(3)], 1)
    C[0] = c0
    C[-1] = path[-1]
    N0 = pos[E0_RING * W_S] - c0
    T, N, B = frames_from(C, N0, from_end=False)
    # 末环必须正好垂直于瓣口轴（plan['n_e']），这样末端环平面 = 圆顶 / 孔的平面
    T[-1] = -plan['n_e']
    N[-1] = unit(N[-1] - T[-1] * np.dot(N[-1], T[-1]))
    B[-1] = np.cross(T[-1], N[-1])
    Rr = R0 + (R_COLLAR - R0) * smoothstep(L - 0.012, L, sv)
    th = np.arange(W_S) * 2 * np.pi / SIDES_S
    rings = np.array([[C[i] + Rr[i] * (np.cos(t) * N[i] + np.sin(t) * B[i]) for t in th] for i in range(1, len(C))])
    d1 = np.gradient(C, axis=0)
    d2 = np.gradient(d1, axis=0)
    ds = np.linalg.norm(d1, axis=1)
    curv = np.linalg.norm(np.cross(d1, d2), axis=1) / np.maximum(ds ** 3, 1e-12)
    return dict(rings=rings, C=C[1:], C_all=C, N=N[1:], B=B[1:], T=T[1:], R=Rr[1:], s=sv[1:], len=L,
                min_bend=1.0 / max(curv[2:-2].max(), 1e-9), c0=c0, R0=R0, clr=plan['clr'], score=0.0)


def stage2(raw, he, ms, route, ctx):
    log = ctx['log']
    P_body, F_body = ctx['P_body'], ctx['F_body']
    P_e, n_e, info = ctx['P_e'], ctx['n_e'], ctx['info']
    old, sm = ctx['old'], ctx['sm']
    n_tot_rings = ctx['n_tot_rings']
    n_new = ctx['n_new']
    nb = len(P_body)

    # ---- 阑尾根：在盲肠壁射线求交
    Cd, sd = info['C_dense'], info['s_dense']
    s_a = float(np.interp(APP_Y, Cd[:, 1], sd))
    A_a = np.array([np.interp(s_a, sd, Cd[:, k]) for k in range(3)])
    d_a = unit(APP_DIR)
    hit = rays_hit(A_a, d_a, P_body, F_body)
    P_a = A_a + d_a * hit[0]
    n_a = unit(face_normals_godot(P_body, F_body[hit[1]:hit[1] + 1])[0])
    if np.dot(n_a, d_a) < 0:
        n_a = -n_a
    log("阑尾根", P_a.round(4), "法向", n_a.round(3))

    # ---- 挖孔
    F1, removed_v, loop_v = cut_hole(P_body, F_body, P_e, R_CUT_VALVE)
    F_keep, removed_a, loop_a = cut_hole(P_body, F1, P_a, R_CUT_APP)
    log("孔边界顶点 瓣口 %d 阑尾 %d；删三角形 %d / %d" % (len(loop_v), len(loop_a), len(removed_v), len(removed_a)))

    # ---- 回肠末端新路径（小肠网格）→ 末端环 W
    e_h, e_v = circle_basis(n_e)
    lift = LIFT
    P_w = P_e + n_e * lift
    tail = build_si_tail(sm, ctx['plan'])
    log("小肠新尾巴 %d 圈，路径长 %.1f mm，最小弯曲半径 %.1f mm，表面净距 %.1f mm" % (len(tail['rings']), tail['len'] * 1000, tail['min_bend'] * 1000, tail['clr'] * 1000))
    W_pos = tail['rings'][-1][:SIDES_S]
    rW = W_pos - P_w
    dome_spec = [(0.0020, 0.0066, 0.0050), (0.0038, 0.0050, 0.0030), (0.0046, 0.0027, 0.0010)]
    D_rings = []
    for depth, a_h, a_v in dome_spec:
        D_rings.append(np.array([P_w - n_e * depth + (np.dot(r, e_h) * a_h / R_COLLAR) * e_h
                                 + (np.dot(r, e_v) * a_v / R_COLLAR) * e_v for r in rW]))
    D_apex = P_w - n_e * 0.0049

    # ---- 阑尾管
    obstacles = []
    for k, m in enumerate(ms):
        if k in (ctx['ci'],):
            continue
        if k == ctx['si']:
            continue
        obstacles.append(m['pos'].astype(np.float64)[::2])
    # 小肠：只取离盲肠 > 5 cm 的圈之外所有（排除我们要改的尾巴）
    spos = sm['pos'].astype(np.float64)
    ring_ids = np.arange(len(spos) - 1) // W_S
    obstacles.append(spos[:-1][ring_ids < E0_RING][::2])
    # 大肠远端各半中靠近的也算（ms[ci] 里 K 之后的圈：升结肠）
    obstacles.append(old['pos'].astype(np.float64)[K_RING * W_C::2])
    obst = np.vstack(obstacles)
    obst = obst[np.linalg.norm(obst - P_a, axis=1) < 0.12]
    P_root = P_a + n_a * 0.0004
    md, C_app, kappa, sw = appendix_path(P_root, n_a, n_a, APP_LEN, obst)
    log("阑尾路径：最近障碍净距 %.1f mm（含管半径前）kappa=%.0f sw=%.1f" % (md * 1000, kappa, sw))
    # 阑尾环
    s_app_arr = arclen(C_app)
    rings_app_s = []
    n_ap = int(round(APP_LEN / 0.0025))
    s_vals = np.linspace(0.0, APP_LEN, n_ap + 1)
    # 半径剖面
    def R_app(s):
        r = R_APP + (R_APP_BASE - R_APP) * (1 - smoothstep(0.0, 0.016, s))
        # 末端半球
        rem = APP_LEN - s
        cap = np.sqrt(np.clip(1 - np.maximum(0.0, (R_APP - rem)) ** 2 / R_APP ** 2, 0, 1)) if rem < R_APP else 1.0
        return r * cap
    Ca = np.stack([np.interp(s_vals, s_app_arr, C_app[:, k]) for k in range(3)], 1)
    Ta, Na, Ba = frames_from(Ca, e_h - n_a * np.dot(e_h, n_a))
    SA = 12
    th_a = np.linspace(0, 2 * np.pi, SA + 1)
    app_rings = []
    for i, sv in enumerate(s_vals):
        # 最后一圈半径趋零（尖端闭合）：用 apex 顶点 + 少数圈
        r = max(R_app(sv), 1e-4)
        app_rings.append(np.array([Ca[i] + r * (np.cos(t) * Na[i] + np.sin(t) * Ba[i]) for t in th_a]))
    app_rings = np.array(app_rings)
    n_app_rings = len(app_rings)
    A_tip = Ca[-1] + Ta[-1] * 0.0012
    return assemble(raw, he, ms, route, ctx, dict(
        F_keep=F_keep, loop_v=loop_v, loop_a=loop_a, W_pos=W_pos, D_rings=D_rings, D_apex=D_apex,
        app_rings=app_rings, A_tip=A_tip, Ca=Ca, Na=Na, Ba=Ba, Ta=Ta, P_a=P_a, n_a=n_a, e_h=e_h, e_v=e_v,
        P_w=P_w, s_vals=s_vals, tail=tail, md=md, P_root=P_root))


def tan_from(n, axis):
    """gb26 约定 cross(NORMAL, TANGENT) = 管轴 → tangent = cross(axis_perp, n)。"""
    a = axis - n * (axis * n).sum(1, keepdims=True)
    a = a / np.maximum(np.linalg.norm(a, axis=1, keepdims=True), 1e-12)
    t = np.cross(a, n)
    return t / np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-12)


def assemble(raw, he, ms, route, ctx, S):
    log = ctx['log']
    old, sm, info = ctx['old'], ctx['sm'], ctx['info']
    ci, si = ctx['ci'], ctx['si']
    n_new = ctx['n_new']
    n_rings_old = ctx['n_rings_old']
    tail = S['tail']
    P_w, n_e, e_h, e_v = S['P_w'], ctx['n_e'], S['e_h'], S['e_v']
    P_body = ctx['P_body']
    nb = len(P_body)
    old_pos = old['pos'].astype(np.float64)
    old_n_main = n_rings_old * W_C

    def skin_of(points):
        idx = nearest_idx(old_pos, points)
        return old['bone'][idx], old['wt'][idx]

    # ====================================================== 大肠网格
    pos_l = [P_body]
    rings = ctx['rings'] if 'rings' in ctx else None
    Cr, Rr, s_rings, L = info['Cr'], info['Rr'], info['s_rings'], info['L']
    a_K, v_K, s_old_K = info['a_K'], info['v_K'], info['s_old_K']
    rings_new = ctx['P_body'][:n_new * W_C].reshape(n_new, W_C, 3)
    uv_new = np.zeros((n_new, W_C, 2))
    uv_new[:, :, 0] = (np.arange(W_C) / SIDES_C)[None, :]
    uv_new[:, :, 1] = ((s_old_K - (L - s_rings)) / UV_REP_C)[:, None]
    al_new = np.repeat((a_K * s_rings / L)[:, None], W_C, 1)
    rad_new = rings_new - Cr[:, None, :]
    cust_new = np.concatenate([al_new[..., None], rad_new], axis=2).reshape(-1, 4)
    keep_sl = slice(K_RING * W_C, old_n_main)
    uv_b = np.vstack([uv_new.reshape(-1, 2), old['uv'][keep_sl]])
    cust_b = np.vstack([cust_new, old['cust'][keep_sl]])
    bone_new, wt_new = skin_of(P_body[:n_new * W_C])
    bone_b = np.vstack([bone_new, old['bone'][keep_sl]])
    wt_b = np.vstack([wt_new, old['wt'][keep_sl]])
    nrm_b = np.vstack([np.zeros((n_new * W_C, 3)), old['nrm'][keep_sl]])
    ax_b = np.vstack([np.repeat(info['T'], W_C, axis=0), np.zeros((nb - n_new * W_C, 3))])
    # 旧环的 axis：用旧 tan/nrm 恢复（cross(n,t)）
    ax_old = np.cross(old['nrm'][keep_sl].astype(np.float64), old['tan'][keep_sl, :3].astype(np.float64))
    ax_b[n_new * W_C:] = ax_old
    ring_ctr_new = np.repeat(Cr, W_C, axis=0)

    tan_b = np.vstack([np.zeros((n_new * W_C, 4)), old['tan'][keep_sl]])
    V = dict(pos=[P_body], uv=[uv_b], cust=[cust_b], bone=[bone_b], wt=[wt_b], nrm=[nrm_b], ax=[ax_b], tan=[tan_b])
    count = [nb]

    def add(pos, uv, cust, bone, wt, ax):
        pos = np.asarray(pos, float)
        V['pos'].append(pos)
        V['uv'].append(np.asarray(uv, float))
        V['cust'].append(np.asarray(cust, float))
        V['bone'].append(np.asarray(bone))
        V['wt'].append(np.asarray(wt))
        V['nrm'].append(np.zeros_like(pos))
        V['ax'].append(np.asarray(ax, float))
        V['tan'].append(np.zeros((len(pos), 4)))
        i0 = count[0]
        count[0] += len(pos)
        return i0

    # 盲端顶点
    B0 = Cr[0] - info['T'][0] * (s_rings[0] * 1.0)
    B0 = info['C_dense'][0]
    ia = add(B0[None], [[0.5, uv_new[0, 0, 1] - 0.3 * 0.0 - 0.012]], [[0.0, 0, 0, 0]],
             *skin_of(B0[None]), info['T'][0][None])
    # 瓣口：W 环
    skW_b, skW_w = skin_of(P_w[None])
    skW_b = np.repeat(skW_b, SIDES_S, 0)
    skW_w = np.repeat(skW_w, SIDES_S, 0)
    W_pos = S['W_pos']
    uvW = old['uv'][nearest_idx(old_pos, W_pos)]
    s_e_along = a_K * float(np.interp(P_w[1], info['C_dense'][:, 1], info['s_dense'])) / L
    rad_scale = 0.2
    cust_W_si = np.concatenate([np.full((SIDES_S, 1), 1.0), (W_pos - P_w) * rad_scale], axis=1)
    cust_W_col = cust_W_si.copy()
    cust_W_col[:, 0] = s_e_along
    iw = add(W_pos, uvW, cust_W_col, skW_b, skW_w, np.repeat((-n_e)[None], SIDES_S, 0))
    W_idx = iw + np.arange(SIDES_S)
    # 圆顶
    D_idx = []
    for ring in S['D_rings']:
        uvd = old['uv'][nearest_idx(old_pos, ring)]
        cd = np.concatenate([np.full((SIDES_S, 1), s_e_along), (ring - ring.mean(0)) * rad_scale], axis=1)
        i0 = add(ring, uvd, cd, skW_b, skW_w, np.repeat((-n_e)[None], SIDES_S, 0))
        D_idx.append(i0 + np.arange(SIDES_S))
    uvd = old['uv'][nearest_idx(old_pos, S['D_apex'][None])]
    d_apex = add(S['D_apex'][None], uvd, [[s_e_along, 0, 0, 0]], skW_b[:1], skW_w[:1], (-n_e)[None])
    # 阑尾
    app_rings = S['app_rings']
    n_app = len(app_rings)
    Ca, Na, Ba, Ta = S['Ca'], S['Na'], S['Ba'], S['Ta']
    skA_b, skA_w = skin_of(app_rings.reshape(-1, 3))
    root_uv = old['uv'][nearest_idx(old_pos, S['P_a'][None])][0]
    a_app = a_K * float(np.interp(S['P_a'][1], info['C_dense'][:, 1], info['s_dense'])) / L
    uv_a = np.zeros((n_app, 13, 2))
    uv_a[:, :, 0] = (np.arange(13) / 12.0)[None, :] + 3.0
    uv_a[:, :, 1] = root_uv[1] + (S['s_vals'] / UV_REP_A)[:, None]
    rad_a = app_rings - Ca[:, None, :]
    cust_a = np.concatenate([np.full((n_app, 13, 1), a_app), rad_a], axis=2)
    ax_a = np.repeat(Ta[:, None, :], 13, 1)
    ia0 = add(app_rings.reshape(-1, 3), uv_a.reshape(-1, 2), cust_a.reshape(-1, 4), skA_b, skA_w, ax_a.reshape(-1, 3))
    tip = add(S['A_tip'][None], [[3.5, uv_a[-1, 0, 1] + 0.05]], [[a_app, 0, 0, 0]], skA_b[-1:], skA_w[-1:], Ta[-1][None])

    # ---------------- 三角形
    Pall_now = np.vstack(V['pos'])
    tris = [S['F_keep']]
    # 盲端扇
    fan = np.array([[ia, j + 1, j] for j in range(SIDES_C)], np.int64)
    fan = orient_tris(Pall_now, fan, np.repeat((-info['T'][0])[None], len(fan), 0))
    tris.append(fan)
    # 瓣口 zipper（loop_v 与 W 环）
    basis_N, basis_B = tail['N'][-1], tail['B'][-1]
    def ang(pts, centre, n_, b_):
        r = pts - centre
        return np.arctan2(r @ b_, r @ n_)
    loop_v = S['loop_v']
    ang_loop = ang(Pall_now[loop_v], P_w, basis_N, basis_B)
    ang_W = ang(W_pos, P_w, basis_N, basis_B)
    zv = zipper(loop_v, ang_loop, W_idx, ang_W)
    zv = orient_tris(Pall_now, zv, np.repeat(n_e[None], len(zv), 0))
    tris.append(zv)
    # 圆顶带
    rings_d = [W_idx] + D_idx
    for a_, b_ in zip(rings_d[:-1], rings_d[1:]):
        bt = band(a_, b_)
        cent = Pall_now[bt].mean(1)
        r = cent - P_w
        r = r - np.outer(r @ n_e, n_e)
        tris.append(orient_tris(Pall_now, bt, r))
    cap_d = np.array([[d_apex, D_idx[-1][(j + 1) % SIDES_S], D_idx[-1][j]] for j in range(SIDES_S)], np.int64)
    tris.append(orient_tris(Pall_now, cap_d, np.repeat((-n_e)[None], len(cap_d), 0)))
    # 阑尾 zipper
    loop_a = S['loop_a']
    base_a = ia0 + np.arange(12)
    ang_la = ang(Pall_now[loop_a], S['P_root'], Na[0], Ba[0])
    ang_ba = np.array([2 * np.pi * j / 12 for j in range(12)])
    za = zipper(loop_a, ang_la, base_a, ang_ba)
    za = orient_tris(Pall_now, za, np.repeat(S['n_a'][None], len(za), 0))
    tris.append(za)
    # 阑尾管
    ga = grid_tris(n_app, 13, ia0)
    cen_a = Ca[(ga[:, 0] - ia0) // 13]
    ga = orient_tris(Pall_now, ga, Pall_now[ga].mean(1) - cen_a)
    tris.append(ga)
    last = ia0 + (n_app - 1) * 13
    ct = np.array([[tip, last + j + 1, last + j] for j in range(12)], np.int64)
    tris.append(orient_tris(Pall_now, ct, np.repeat(Ta[-1][None], len(ct), 0)))
    F_col = np.vstack(tris)

    # ---------------- 压缩（去掉被删三角形留下的孤立顶点）
    used = np.zeros(len(Pall_now), bool)
    used[F_col.ravel()] = True
    remap = -np.ones(len(Pall_now), np.int64)
    remap[used] = np.arange(used.sum())
    F_col = remap[F_col]
    def pick(key):
        return np.vstack(V[key])[used]
    pos_c = pick('pos')
    uv_c, cust_c = pick('uv'), pick('cust')
    bone_c, wt_c = pick('bone'), pick('wt')
    nrm_c = pick('nrm')
    ax_c = pick('ax')
    tan_c = pick('tan')
    W_c = remap[W_idx]
    # 法线（右手累加 + Godot 正面 = -右手）
    nrm_acc = vertex_normals(pos_c, F_col)
    rec_full = np.zeros(len(Pall_now), bool)
    rec_full[:(n_new + 1) * W_C] = True        # 新环 + 旧第 K 圈
    rec_full[nb:] = True                       # 所有新增顶点
    bnd_ids = np.unique(np.concatenate([S['loop_v'], S['loop_a']]))
    qa = np.round(Pall_now / 1e-6).astype(np.int64)
    bset = set(map(tuple, qa[bnd_ids].tolist()))
    rec_full |= np.array([tuple(r) in bset for r in qa.tolist()])   # 孔边界 + 其接缝重复顶点
    recompute = rec_full[used]
    first_extra = int(used[:nb].sum())
    nrm_c = np.where(recompute[:, None], nrm_acc, nrm_c)
    # 与边界重合的接缝重复顶点：位置相同者取同一法线
    return dict(recompute=recompute, tan_c=tan_c, pos_c=pos_c, F_col=F_col, uv_c=uv_c, cust_c=cust_c, bone_c=bone_c, wt_c=wt_c, nrm_c=nrm_c, ax_c=ax_c,
                W_c=W_c, ctx=ctx, S=S, remap=remap, cust_W_si=cust_W_si, first_extra=first_extra, n_new=n_new,
                skW=(skW_b, skW_w), a_e=s_e_along)


def finish(raw, he, ms, route, col):
    ctx, S = col['ctx'], col['S']
    log = ctx['log']
    old, sm, info = ctx['old'], ctx['sm'], ctx['info']
    ci, si = ctx['ci'], ctx['si']
    tail = S['tail']
    P_w, n_e = S['P_w'], ctx['n_e']
    # ---------------- 大肠切线（保持 gb26 约定）
    nrm_c = col['nrm_c'].astype(np.float64)
    tan_c = col['tan_c'].copy()
    rc = col['recompute']
    tnew = tan_from(nrm_c[rc], col['ax_c'][rc])
    tan_c[rc, :3] = tnew
    tan_c[rc, 3] = 1.0
    # ---------------- 小肠网格
    E0 = E0_RING
    n_keep = (E0 + 1) * W_S
    pos_s = sm['pos'].astype(np.float64)
    m_new = len(tail['rings'])
    n_s = E0 + 1 + m_new
    new_pos = tail['rings'].reshape(-1, 3)
    cap_old = len(pos_s) - 1
    cap_pos = pos_s[cap_old]
    pos_n = np.vstack([pos_s[:n_keep], new_pos, cap_pos[None]])
    # 旧网格索引规律校验
    g_old = grid_tris(E0 + 1, W_S)
    assert np.array_equal(sm['idx'][:len(g_old)], g_old), "SI grid pattern mismatch"
    cap_rows = sm['idx'][(len(pos_s) - 1) // W_S * 0 + (cap_old // W_S - 1) * (W_S - 1) * 2:]
    cap_rows = cap_rows[(cap_rows == cap_old).any(1)]
    cap_new = n_s * W_S
    cap_rows = np.where(cap_rows == cap_old, cap_new, cap_rows)
    F_s = np.vstack([grid_tris(n_s, W_S), cap_rows])
    # 属性
    Lt = tail['len']
    s_rel = tail['s']
    a_E0 = float(sm['cust'][E0 * W_S, 0])
    along = a_E0 + (1.0 - a_E0) * s_rel / Lt
    along[-1] = 1.0
    f = 1.0 - 0.8 * smoothstep(Lt - 0.015, Lt, s_rel)
    rad = (tail['rings'] - tail['C'][:, None, :]) * f[:, None, None]
    cust_new = np.concatenate([np.repeat(along[:, None, None], W_S, 1), rad], axis=2).reshape(-1, 4)
    # W 环：与大肠里的环顶点逐点一致，along = 1.0（小肠末端）
    wr = m_new - 1
    cust_new[wr * W_S:(wr + 1) * W_S] = np.concatenate([np.full((W_S, 1), 1.0), (tail['rings'][-1] - P_w) * 0.2], axis=1)
    cW_si = col['cust_W_si']       # 16 个唯一点；第 17 个（接缝）= 第 0 个
    v0 = float(sm['uv'][E0 * W_S, 1])
    v_last = float(sm['uv'][(E0 + 8) * W_S, 1]) if E0 + 8 < len(pos_s) // W_S else v0
    cen = lambda i: pos_s[i * W_S:(i + 1) * W_S - 1].mean(0)
    arc8 = sum(np.linalg.norm(cen(i + 1) - cen(i)) for i in range(E0, E0 + 8))
    rate = (v_last - v0) / max(arc8, 1e-9)
    uv_new = np.zeros((m_new, W_S, 2))
    uv_new[:, :, 0] = sm['uv'][E0 * W_S:(E0 + 1) * W_S, 0][None, :]
    uv_new[:, :, 1] = (v0 + rate * s_rel)[:, None]
    b0 = sm['bone'][E0 * W_S]
    w0 = sm['wt'][E0 * W_S].astype(np.float64)
    bW, wW = col['skW'][0][0], col['skW'][1][0].astype(np.float64)
    if np.array_equal(np.sort(b0), np.sort(bW)) and np.array_equal(b0, bW):
        tt = (s_rel / Lt)[:, None]
        wts = w0[None] * (1 - tt) + wW[None] * tt
        bones = np.repeat(b0[None], m_new, 0)
    else:
        tt = (s_rel / Lt)[:, None]
        bones = np.where(tt > 0.5, bW[None], b0[None])
        wts = np.where(tt > 0.5, wW[None], w0[None])
    bone_new = np.repeat(bones[:, None, :], W_S, 1).reshape(-1, 4)
    wt_new = np.repeat(wts[:, None, :], W_S, 1).reshape(-1, 4)
    # W 环 skin 与大肠里完全一致
    bone_new[wr * W_S:(wr + 1) * W_S] = bW
    wt_new[wr * W_S:(wr + 1) * W_S] = wW
    uv_all = np.vstack([sm['uv'][:n_keep], uv_new.reshape(-1, 2), sm['uv'][cap_old][None]])
    cust_all = np.vstack([sm['cust'][:n_keep], cust_new, sm['cust'][cap_old][None]])
    bone_all = np.vstack([sm['bone'][:n_keep], bone_new, sm['bone'][cap_old][None]])
    wt_all = np.vstack([sm['wt'][:n_keep], wt_new, sm['wt'][cap_old][None]])
    nrm_acc_s = vertex_normals(pos_n, F_s)
    nrm_all = np.vstack([sm['nrm'][:n_keep].astype(np.float64), nrm_acc_s[n_keep:-1], sm['nrm'][cap_old][None].astype(np.float64)])
    # E0 环自己也重算（邻接面变了）
    nrm_all[E0 * W_S:(E0 + 1) * W_S] = nrm_acc_s[E0 * W_S:(E0 + 1) * W_S]
    tan_all = np.vstack([sm['tan'][:n_keep].astype(np.float64), np.zeros((m_new * W_S, 4)), sm['tan'][cap_old][None].astype(np.float64)])
    ax_new = np.repeat(tail['T'][:, None, :], W_S, 1).reshape(-1, 3)
    sel = slice(n_keep, n_keep + m_new * W_S)
    tan_all[sel, :3] = tan_from(nrm_all[sel], ax_new)
    tan_all[sel, 3] = 1.0
    e0s = slice(E0 * W_S, (E0 + 1) * W_S)
    ax_e0 = np.cross(sm['nrm'][e0s].astype(np.float64), sm['tan'][e0s, :3].astype(np.float64))
    tan_all[e0s, :3] = tan_from(nrm_all[e0s], ax_e0)
    tan_all[e0s, 3] = 1.0
    # ---------------- W 环法线：两个网格取同一条（平均）
    W_si = np.arange(wr * W_S, wr * W_S + SIDES_S) + n_keep
    W_col = col['W_c']
    nW = unit_rows(nrm_all[W_si] + nrm_c[W_col])
    nrm_all[W_si] = nW
    nrm_all[n_keep + wr * W_S + SIDES_S] = nW[0]          # 接缝重复点
    nrm_c[W_col] = nW
    axW = np.repeat((-n_e)[None], SIDES_S, 0)
    tan_all[W_si, :3] = tan_from(nW, axW)
    tan_all[W_si, 3] = 1.0
    tan_all[n_keep + wr * W_S + SIDES_S, :3] = tan_all[W_si[0], :3]
    tan_c[W_col, :3] = tan_all[W_si, :3]
    tan_c[W_col, 3] = 1.0
    # ---------------- 写回
    def put(m, pos, nrm, tan, uv, bone, wt, cust, idx):
        m['pos'] = pos.astype(np.float32)
        m['nrm'] = nrm.astype(np.float32)
        m['tan'] = tan.astype(np.float32)
        m['uv'] = uv.astype(np.float32)
        m['bone'] = np.asarray(bone).astype(np.uint8)
        m['wt'] = wt.astype(np.float32)
        m['cust'] = cust.astype(np.float32)
        m['idx'] = idx.astype(np.int32)
        m['vc'] = len(pos)
        m['ic'] = idx.size
        m['dirty'] = True
    put(sm, pos_n, nrm_all, tan_all, uv_all, bone_all, wt_all, cust_all, F_s)
    put(old, col['pos_c'], nrm_c, tan_c, col['uv_c'], col['bone_c'], col['wt_c'], col['cust_c'], col['F_col'])
    log("大肠近端：%d 顶点 %d 三角形；小肠：%d 顶点 %d 三角形" % (len(col['pos_c']), len(col['F_col']), len(pos_n), len(F_s)))
    # ---------------- 路线
    new_route = update_route(route, ctx, col, tail, a_E0, bW, wW)
    return new_route


def unit_rows(v):
    return v / np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-12)


def update_route(route, ctx, col, tail, a_E0, bW, wW):
    info = ctx['info']
    S = col['S']
    R = json.loads(json.dumps(route))
    nodes = R['nodes']
    # 小肠：丢掉 along >= a_E0 的节点，换成新尾巴
    keep = []
    last_si = None
    for n in nodes:
        if n['m'] == 'small_intestine' and n['a'] >= a_E0 - 2e-4:
            continue
        keep.append(n)
    # 位置：第一个被丢的 SI 节点在 keep 里的位置
    first_drop = next(i for i, n in enumerate(nodes) if n['m'] == 'small_intestine' and n['a'] >= a_E0 - 2e-4)
    prev_si = nodes[first_drop - 1]
    si_nodes = []
    Cc = tail['C_all']
    Lt = tail['len']
    s_all = np.concatenate([[0.0], tail['s']])
    for i in range(len(Cc)):
        t = s_all[i] / Lt
        a = a_E0 + (1 - a_E0) * t
        w_old = np.array(prev_si['w'], float)
        if prev_si['b'] == [int(x) for x in bW]:
            w = (w_old * (1 - t) + wW * t)
            b = list(prev_si['b'])
        else:
            w = wW if t > 0.5 else w_old
            b = [int(x) for x in (bW if t > 0.5 else prev_si['b'])]
        Rn = float(tail['R0'] + (R_COLLAR - tail['R0']) * smoothstep(Lt - 0.012, Lt, s_all[i]))
        si_nodes.append({'p': [round(float(x), 5) for x in Cc[i]], 'a': round(float(a), 5), 'm': 'small_intestine',
                         'seg': 'ileocecal' if i == len(Cc) - 1 else 'ileum', 'r': round(Rn, 5), 'b': b,
                         'w': [round(float(x), 4) for x in w]})
    si_nodes[-1]['a'] = 1.0
    # 大肠：第一个 colon 节点 = 瓣口正对的盲肠腔中心，沿盲肠中心线到旧第 K 圈
    Cd, sd = info['C_dense'], info['s_dense']
    P_e = ctx['P_e']
    k = int(np.argmin(np.linalg.norm(Cd - P_e, axis=1)))
    s_v = float(sd[k])
    L = info['L']
    colon_old = [n for n in nodes if n['m'] == 'colon']
    a_K = info['a_K']
    # 旧路线节点的 along 与网格 along 有微小偏差，所以按「位置」切：第一个越过旧第 K 圈环心 1.5 mm 的旧节点起保留
    cK0 = info['cK0']
    TK = info['TK']
    idx_first_keep = next(i for i, n in enumerate(colon_old) if np.dot(np.array(n['p']) - cK0, TK) > 0.0015)
    a_end = min(a_K, colon_old[idx_first_keep]['a'] - 0.0003)
    skin = col['skW']
    sb = [int(x) for x in skin[0][0]]
    sw_ = [round(float(x), 4) for x in skin[1][0]]
    col_nodes = []
    s_vals = [s_v]
    s_nx = s_v + 0.003
    while s_nx < L - 0.0015:
        s_vals.append(s_nx)
        s_nx += 0.003
    s_vals.append(L)     # 正好落在旧第 K 圈环心，和保留下来的旧节点接上
    for s_ in s_vals:
        p = np.array([np.interp(s_, sd, Cd[:, kk]) for kk in range(3)])
        col_nodes.append({'p': [round(float(x), 5) for x in p], 'a': round(a_end * s_ / L, 5), 'm': 'colon', 'seg': 'ascending',
                          'r': round(float(info['R_of'](s_)), 5), 'b': sb, 'w': sw_})
    # 瓣口环 W 中心 → 盲肠腔中心线：每 ≤ 4 mm 一个过渡节点（路线连续，经典小肠模式下首个结肠节点也紧挨经典末端）
    P_w0 = np.array(si_nodes[-1]['p'])
    A_v = np.array(col_nodes[0]['p'])
    n_mid = max(1, int(np.ceil(np.linalg.norm(A_v - P_w0) / 0.004)))
    mid_nodes = []
    for i in range(1, n_mid):
        t = i / n_mid
        mid_nodes.append({'p': [round(float(x), 5) for x in (P_w0 + (A_v - P_w0) * t)], 'a': col_nodes[0]['a'], 'm': 'colon',
                          'seg': 'ascending', 'r': round(float(R_COLLAR + (col_nodes[0]['r'] - R_COLLAR) * t), 5), 'b': sb, 'w': sw_})
    colon_new = mid_nodes + col_nodes + colon_old[idx_first_keep:]
    out = []
    placed = False
    for n in keep:
        if n['m'] == 'colon':
            if not placed:
                out.extend(si_nodes)   # SI 尾巴紧接旧 SI 节点（keep 里 SI 在前）
                out.extend(colon_new)
                placed = True
            continue
        out.append(n)
    if not placed:
        out.extend(si_nodes)
        out.extend(colon_new)
    # si_nodes 要插在最后一个 SI 节点之后、第一个 colon 节点之前 —— 上面保证了（keep 中 SI 节点都在 colon 之前）
    R['nodes'] = out
    def plen(pred):
        pts = [np.array(n['p']) for n in out if pred(n)]
        return float(sum(np.linalg.norm(b - a) for a, b in zip(pts[:-1], pts[1:])))
    R['colon_len'] = plen(lambda n: n['m'] == 'colon')
    R['si_len'] = plen(lambda n: n['m'] == 'small_intestine')
    R['note'] = str(R.get('note', '')) + " | gb38(t112u): ileocecal junction (ileum end fused to cecum via shared ring), rebuilt cecum, appendix"
    Ca = S['Ca']
    step = max(1, len(Ca) // 14)
    R['ileocecal'] = {'p': [round(float(x), 5) for x in ctx['P_e']], 'n': [round(float(x), 4) for x in ctx['n_e']],
                      'collar_r': R_COLLAR, 'lift': LIFT}
    R['appendix'] = {'root': [round(float(x), 5) for x in S['P_a']], 'tip': [round(float(x), 5) for x in S['A_tip']],
                     'length': APP_LEN, 'radius': R_APP, 'path': [[round(float(x), 5) for x in Ca[i]] for i in range(0, len(Ca), step)]}
    return R


def main(argv):
    """用法：
      python3 tools/gb38_cecum_ileocecal.py [pack_in] [route_in] [pack_out] [route_out]   就地应用（只能跑一次）
      python3 tools/gb38_cecum_ileocecal.py --rebuild [REV]   （t115u）从 git 里 gb38 之前的资源（默认 02cce7e = t111u 提交）
          取出 organs_mesh.bin / gut_route.json 作为输入，按当前脚本参数重新生成并覆盖工作区资源。改了几何常量要重调时用它。
      之后都要跑 python3 tools/gb37_smooth_seams.py 。
    """
    if len(argv) > 1 and argv[1] == '--rebuild':
        import subprocess
        import tempfile
        rev = argv[2] if len(argv) > 2 else PRE_GB38_REV
        tmp = Path(tempfile.mkdtemp(prefix='gb38_'))
        for rel in ('assets/organs/organs_mesh.bin', 'assets/organs/gut_route.json'):
            data = subprocess.check_output(['git', 'show', '%s:%s' % (rev, rel)], cwd=ROOT)
            (tmp / Path(rel).name).write_bytes(data)
        argv = [argv[0], str(tmp / 'organs_mesh.bin'), str(tmp / 'gut_route.json'),
                str(ROOT / 'assets/organs/organs_mesh.bin'), str(ROOT / 'assets/organs/gut_route.json')]
    pack_in = Path(argv[1]) if len(argv) > 1 else ROOT / 'assets/organs/organs_mesh.bin'
    route_in = Path(argv[2]) if len(argv) > 2 else ROOT / 'assets/organs/gut_route.json'
    pack_out = Path(argv[3]) if len(argv) > 3 else pack_in
    route_out = Path(argv[4]) if len(argv) > 4 else route_in
    route = json.loads(route_in.read_text())
    if 'gb38' in str(route.get('note', '')):
        print("gb38 already applied (route note has 'gb38'); refusing to run twice. 重新生成请先恢复 gb26/gb32/gb36 的输出。")
        return 1
    raw, he, ms = load_pack(pack_in)
    col = build_pack(raw, he, ms, route)
    new_route = finish(raw, he, ms, route, col)
    write_pack(raw, he, ms, pack_out)
    route_out.write_text(json.dumps(new_route, ensure_ascii=False, indent=None, separators=(',', ':')))
    print("written", pack_out, route_out, "— 接着跑 python3 tools/gb37_smooth_seams.py")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
