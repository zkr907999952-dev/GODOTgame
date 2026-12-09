#!/usr/bin/env python3
"""0.4.46 按中心线重建整条肠道（小肠 + 大肠 + 直肠），并导出肠道中心路线。

问题（原网格）：
- 大肠两块材质片（Tjocktarm_0 / _0.001）交错拼接，焊接后 43 个连通块、2400+ 条开放边、
  多处管口断开约 8 mm、乙状结肠下方 r≈30 mm 的大洞；0.4.45 的直肠只是套进切口，没缝合。
- 两块大肠的 CUSTOM0.along 互不一致（同一处 0.13 / 0.53），蠕动与 gut_eat 不同步。
- 小肠闭合但抽稀后最长边 26.6 mm，测地 along 有分叉带。
做法：从原网格提取中心线（测地 / 平滑场 + 窗口环心 + 曲线平滑），沿中心线重建干净圆管：
- 大肠：盲肠(封口) → 升 → 横 → 降 → 乙状 → 直肠 → 肛门（终点 = 0.4.45 肛门环，不动）。
  along 全局 0(盲肠)→1(肛门)，拆成 mesh12(近端) / mesh11(远端)，接缝环位置完全相同。
- 小肠：起点(空肠起始，模型里没有十二指肠)封口 → 回肠末端伸入盲肠上方的大肠腔（回盲部）。
- UV 绕管一周 u∈[0,1]，沿管按周长重复（tile 贴图）；骨骼权重取最近原顶点。
输出：organs_mesh.bin（就地）+ assets/organs/gut_route.json（路线节点：位置/along/段/骨骼权重/所属 mesh）。
用法：python3 tools/gb26_rebuild_guts.py [pack_in] [pack_out]
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gb25_pack import load_pack, write_pack  # noqa: E402
from gb26_gut_lib import ANUS, weld, topo, adjacency, dijkstra  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
SPACING = 0.003
COLON_SIDES = 24
SI_SIDES = 16
SI_R = 0.0095          # 0.4.47 小肠目标半径（直径 19 mm，约为大肠的 0.73）
SI_R_MIN = 0.0070
SI_R_MAX = 0.0105
SI_EXPAND = np.array([1.3, 1.25, 1.6])
SI_GAP = 0.0012        # 管壁之间 / 与其他器官保留的间隙
# 小肠活动空间（绑定空间，中心点范围；半径另扣）：腹腔后壁到前腹壁、膈下到盆腔入口
# 0.4.45 直肠控制点（x, y, z, 半径），终点 = 肛门（不动）
RECTUM = [
    (0.030, 0.999, 0.071, 0.0135),
    (0.013, 1.011, 0.050, 0.0125),
    (0.002, 1.010, 0.024, 0.0110),
    (0.000, 0.996, 0.004, 0.0100),
    (0.001, 0.960, 0.003, 0.0090),
    (0.001, 0.930, 0.002, 0.0065),
    (0.0005, 0.9045, -0.002, 0.0045),
]
COLON_SPLICE_T = 0.50  # 原大肠中心线弧长 (m) 处接入直肠控制点


def catmull(P, n=24):
    P = np.asarray(P, float)
    Q = np.vstack([P[0] * 2 - P[1], P, P[-1] * 2 - P[-2]])
    out = []
    for i in range(1, len(Q) - 2):
        p0, p1, p2, p3 = Q[i - 1], Q[i], Q[i + 1], Q[i + 2]
        for t in np.linspace(0, 1, n, endpoint=False):
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(Q[-2])
    return np.array(out)


def resample(C, R, step):
    seg = np.linalg.norm(np.diff(C, axis=0), axis=1)
    acc = np.concatenate([[0], np.cumsum(seg)])
    n = max(2, int(round(acc[-1] / step)) + 1)
    t = np.linspace(0, acc[-1], n)
    Cn = np.stack([np.interp(t, acc, C[:, k]) for k in range(3)], 1)
    Rn = np.interp(t, acc, R)
    return Cn, Rn


def smooth_curve(C, it, keep_ends=True):
    C = C.copy()
    for _ in range(it):
        C[1:-1] = 0.5 * C[1:-1] + 0.25 * (C[:-2] + C[2:])
    return C


def smooth1(x, it):
    x = x.copy()
    for _ in range(it):
        x[1:-1] = 0.5 * x[1:-1] + 0.25 * (x[:-2] + x[2:])
    return x


def field_centerline(wp, mv, g, win=0.008, step=0.003):
    gv = g[mv]
    out = []; rad = []
    for s in np.arange(0, gv.max() + 1e-9, step):
        w = np.abs(gv - s) < win
        if w.sum() < 6:
            continue
        c = wp[mv[w]].mean(0)
        out.append(c); rad.append(np.median(np.linalg.norm(wp[mv[w]] - c, axis=1)))
    return np.array(out), np.array(rad)


def merged(ms, ids):
    pos = np.concatenate([ms[i]['pos'] for i in ids]); off = 0; Fs = []
    for i in ids:
        Fs.append(ms[i]['idx'] + off); off += len(ms[i]['pos'])
    wid, wp = weld(pos)
    n = len(wp)
    F, u, c, roots = topo(wid[np.concatenate(Fs)], n)
    used = np.unique(F)
    cr, cc = np.unique(roots[used], return_counts=True)
    main = cr[np.argmax(cc)]
    mv = used[roots[used] == main]
    return wp, u, mv, n


def colon_centerline(ms):
    wp, u, mv, n = merged(ms, (11, 12))
    adj = adjacency(u, wp, n)
    s0 = mv[np.argmin(np.linalg.norm(wp[mv] - ANUS, axis=1))]
    d0 = dijkstra(adj, [s0], n)
    far = mv[np.argmax(np.where(d0[mv] < 1e11, d0[mv], -1))]   # 盲肠底
    d = dijkstra(adj, [far], n)
    C, R = field_centerline(wp, mv, d)
    C = smooth_curve(C, 30)
    seg = np.linalg.norm(np.diff(C, axis=0), axis=1)
    acc = np.concatenate([[0], np.cumsum(seg)])
    k = int(np.searchsorted(acc, COLON_SPLICE_T))
    R = np.clip(smooth1(R, 20), 0.011, 0.017)
    up_C, up_R = C[:k], R[:k]
    rc = np.array([p[:3] for p in RECTUM]); rr = np.array([p[3] for p in RECTUM])
    # 拼接：上游最后几个点 + 直肠控制点做 catmull，保证切线连续
    ctrl = np.vstack([up_C[-12::6], rc])
    ctrl_r = np.concatenate([up_R[-12::6], rr])
    tail = catmull(ctrl, 24)
    tail_r = np.interp(np.linspace(0, 1, len(tail)), np.linspace(0, 1, len(ctrl_r)), ctrl_r)
    C2 = np.vstack([up_C[:-12], tail]); R2 = np.concatenate([up_R[:-12], tail_r])
    C2, R2 = resample(C2, R2, SPACING)
    C2[1:-1] = smooth_curve(C2, 6)[1:-1]
    C2[-1] = np.array(RECTUM[-1][:3])
    return C2, R2


def si_centerline(ms, Cc=None, Rc=None, obst=None):
    m = ms[13]
    wid, wp = weld(m['pos']); n = len(wp)
    F, u, c, roots = topo(wid[m['idx']], n)
    adj = adjacency(u, wp, n); mv = np.unique(F)
    s0 = mv[np.argmax(wp[mv, 1])]
    d0 = dijkstra(adj, [s0], n); far = mv[np.argmax(d0[mv])]
    d1 = dijkstra(adj, [far], n); s0 = mv[np.argmax(d1[mv])]
    dA = dijkstra(adj, [s0], n)
    L = dA[mv].max()
    f = dA / L
    cap0 = mv[dA[mv] < 0.004]; cap1 = mv[dA[mv] > L - 0.004]
    f[cap0] = 0; f[cap1] = 1
    fixed = np.concatenate([cap0, cap1]); fv = f[fixed]
    src = np.concatenate([u[:, 0], u[:, 1]]); dst = np.concatenate([u[:, 1], u[:, 0]])
    deg = np.bincount(src, minlength=n).astype(float); deg[deg == 0] = 1
    for _ in range(4000):
        f = 0.5 * f + 0.5 * np.bincount(src, weights=f[dst], minlength=n) / deg
        f[fixed] = fv
    C, R = field_centerline(wp, mv, f * L, win=0.006, step=0.003)
    C = smooth_curve(C, 12)
    C, R = resample(C, R, SPACING)
    if Cc is not None:
        ctr = C[:-60].mean(0); wgt = np.clip((len(C) - 1 - np.arange(len(C))) / 80.0, 0, 1)[:, None]
        C = C + (ctr + (C - ctr) * SI_EXPAND - C) * wgt          # 先整体向腹腔外围撑开，再松弛
        C = relax_si(C, Cc, Rc, obst)
        C = smooth_curve(C, 8)                      # 去掉碰撞推挤留下的毫米级锯齿
        C, _ = resample(C, np.full(len(C), SI_R), SPACING)
        C = push_out(C, obst, SI_R + 0.0018)
    R = np.full(len(C), SI_R)
    return C, R


def relax_si(C, Cc, Rc, obst, iters=700, R_end=None, w=3, el_min=0.85, dw=5, dgain=1.4):
    """位置法松弛小肠中心线：半径从当前逐渐放大到 SI_R，肠袢互相 / 与大肠 / 与盆腔器官 / 与腹腔壁保持间隙；
    平滑窗口 ±w 点（抑制急弯 / 折叠）；边长只允许缩短到 el_min*原长（不拉伸）。终点（回盲部）固定。"""
    R_end = SI_R if R_end is None else R_end
    C = C.copy(); n = len(C)
    seg0 = np.linalg.norm(np.diff(C, axis=0), axis=1).mean()
    idx = np.arange(n)
    sep = np.abs(idx[:, None] - idx[None, :]) * seg0
    fixed = np.zeros(n, bool); fixed[-10:] = True
    near_ic = np.zeros(n, bool); near_ic[-18:] = True
    rng = np.random.default_rng(1)
    for it in range(iters):
        r = 0.005 + (R_end - 0.005) * min(1.0, it / (iters * 0.6))
        far = sep > (np.pi * r * 1.6)
        lo = np.array([-0.082 + r, 0.975 + r * 0.5, 0.034 + r])
        hi = np.array([0.066 - r, 1.19 - r, 0.1018 - 0.0025 - r])
        # 1) 平滑（窗口 ±w）
        P = np.concatenate([np.repeat(C[:1], w, 0), C, np.repeat(C[-1:], w, 0)])
        sm = sum(P[j:j + n] for j in range(2 * w + 1)) / (2 * w + 1)
        k = 0.25 if it < iters * 0.6 else 0.10
        mv = (sm - C) * k; mv[fixed] = 0; C += mv
        if it == 0:
            C += rng.normal(0, 2e-4, C.shape)
        C0_ = C.copy()
        # 2) 自碰撞
        D = C[:, None, :] - C[None, :, :]
        d = np.maximum(np.linalg.norm(D, axis=2) + np.eye(n) * 1e3, 1e-5)
        need = 2 * r + SI_GAP
        viol = far & (d < need)
        ii, jj = np.where(viol)
        m = ii < jj
        ii, jj = ii[m], jj[m]
        if len(ii):
            dv = D[ii, jj] / d[ii, jj][:, None]
            pen = (need - d[ii, jj])[:, None] * 0.5 * 0.5
            np.add.at(C, ii, dv * pen)
            np.add.at(C, jj, -dv * pen)
        # 3) 大肠
        Dc = C[:, None, :] - Cc[None, :, :]
        dc = np.linalg.norm(Dc, axis=2) - Rc[None, :]
        needc = r + SI_GAP
        jmin = dc.argmin(1); dm = dc[idx, jmin]
        b = np.where((dm < needc) & ~near_ic)[0]
        if len(b):
            dv = Dc[b, jmin[b]]; dv /= np.linalg.norm(dv, axis=1, keepdims=True)
            C[b] += dv * (needc - dm[b])[:, None] * 0.7
        # 4) 其他器官
        if obst is not None and len(obst):
            Do = C[:, None, :] - obst[None, :, :]
            do = np.linalg.norm(Do, axis=2)
            jo = do.argmin(1); dmo = do[idx, jo]; neo = r + 0.0028
            b = np.where(dmo < neo)[0]
            if len(b):
                dv = Do[b, jo[b]] / dmo[b][:, None]
                C[b] += dv * (neo - dmo[b])[:, None] * 0.8
        dC = C - C0_
        if dw > 0:
            P = np.concatenate([np.repeat(dC[:1], dw, 0), dC, np.repeat(dC[-1:], dw, 0)])
            dS = sum(P[j:j + n] for j in range(2 * dw + 1)) / (2 * dw + 1)
            C = C0_ + dS * dgain
        # 5) 边长约束：不拉伸，最短 el_min
        for _ in range(4):
            e = C[1:] - C[:-1]; el = np.linalg.norm(e, axis=1, keepdims=True)
            tgt = np.clip(el, el_min * seg0, seg0)
            corr = e / np.maximum(el, 1e-9) * (el - tgt) * 0.5
            wa = np.where(fixed[:-1], 0.0, 1.0)[:, None]; wb = np.where(fixed[1:], 0.0, 1.0)[:, None]
            tot = np.maximum(wa + wb, 1e-9)
            C[:-1] += corr * wa / tot
            C[1:] -= corr * wb / tot
        C = np.clip(C, lo, hi)
    return C


def push_out(C, obst, need, iters=40):
    """平滑之后的收尾：把离其他器官太近的中心线点推开（局部、带平滑），不引入锯齿。"""
    C = C.copy(); n = len(C)
    for _ in range(iters):
        Do = C[:, None, :] - obst[None, :, :]
        do = np.linalg.norm(Do, axis=2); jo = do.argmin(1); dm = do[np.arange(n), jo]
        b = dm < need
        if not b.any():
            break
        mv = np.zeros_like(C)
        mv[b] = Do[b, jo[b]] / dm[b][:, None] * (need - dm[b])[:, None]
        mv[-40:] = 0
        for _k in range(3):
            P = np.concatenate([mv[:1], mv, mv[-1:]]); mv = (P[:-2] + P[1:-1] + P[2:]) / 3 * 1.2
        mv[-14:] = 0
        nm = np.linalg.norm(mv, axis=1, keepdims=True); mv = mv * np.minimum(1.0, 0.0008 / np.maximum(nm, 1e-9)); C += mv
    return C


def si_segments(C, s, i_ic):
    """小肠分段（解剖学）：十二指肠 C 形（球部 / 降部 / 水平部 / 升部）→ 空肠 → 回肠 → 回盲部。
    分界按形态：球部 = 起点到弧长 8.5%（刚离开最上方）；降部 = 一路向下到最低点（y 最小，约 21%）；
    水平部 = 最低点附近折返（到最低点 + 5% 弧长）；升部 = 一路向上到十二指肠空肠曲（y 最高点，约 35-38%，
    之后进入腹部中央盘曲区）；其后空肠 : 回肠 = 2 : 3（按弧长，到回盲部之前）。"""
    n = len(C); L = s[-1]
    a_low = int(np.argmin(np.where(s < 0.35 * L, C[:, 1], 9.0)))
    i_b = int(np.searchsorted(s, 0.085 * L))
    i_h = int(np.searchsorted(s, s[a_low] + 0.05 * L))
    win = np.where((s > s[i_h] + 0.03 * L) & (s < 0.40 * L))[0]
    i_dj = int(win[np.argmax(C[win, 1])])
    i_j = int(np.searchsorted(s, s[i_dj] + 0.4 * (s[i_ic] - s[i_dj])))
    names = []
    for i in range(n):
        if i >= i_ic: names.append("ileocecal")
        elif i >= i_j: names.append("ileum")
        elif i >= i_dj: names.append("jejunum")
        elif i >= i_h: names.append("duodenum_ascending")
        elif i >= a_low - int(0.0 * n) and i >= int(np.searchsorted(s, s[a_low] - 0.01 * L)): names.append("duodenum_horizontal")
        elif i >= i_b: names.append("duodenum_descending")
        else: names.append("duodenum_bulb")
    return names


def clearance_radius(C, R, other, other_r, gap=0.025):
    """小肠盘绕很紧：半径不超过与「非相邻」肠袢 / 大肠距离的一半，避免管壁互穿。"""
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    lim = np.full(len(C), 1.0)
    for i in range(len(C)):
        far = np.abs(s - s[i]) > gap
        if far.any():
            lim[i] = 0.48 * np.linalg.norm(C[far] - C[i], axis=1).min()
    # 急弯：半径不超过曲率半径的 0.8，内侧环不翻折
    for k in (1, 2, 3, 5):
        a = C[:-2 * k]; b = C[k:-k]; c = C[2 * k:]
        ab = np.linalg.norm(b - a, axis=1); bc = np.linalg.norm(c - b, axis=1); ca = np.linalg.norm(a - c, axis=1)
        area2 = np.linalg.norm(np.cross(b - a, c - a), axis=1)
        rc = ab * bc * ca / np.maximum(2 * area2, 1e-12)
        lim[k:-k] = np.minimum(lim[k:-k], 0.75 * rc)
    # 大肠：中心距 - 大肠半径（回盲部最后 40 mm 允许伸入）
    dco = np.linalg.norm(C[:, None, :] - other[None, :, :], axis=2) - other_r[None, :]
    lim_c = dco.min(1) * 0.95
    lim_c[s > s[-1] - 0.04] = 1.0
    out = np.minimum(R, np.minimum(lim, lim_c))
    out = np.clip(out, 0.003, SI_R_MAX)
    for _ in range(6):  # 平滑但只向下取，保持不互穿
        sm = out.copy(); sm[1:-1] = 0.25 * out[:-2] + 0.5 * out[1:-1] + 0.25 * out[2:]
        out = np.minimum(out, sm) * 0.5 + sm * 0.5
        out = np.minimum(out, np.maximum(np.minimum(lim, lim_c), 0.003))
    return out


def frames(C):
    T = np.gradient(C, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True)
    N = np.zeros_like(C)
    a = np.array([0.0, 0.0, 1.0]) if abs(T[0, 2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    N[0] = np.cross(T[0], a); N[0] /= np.linalg.norm(N[0])
    for i in range(1, len(C)):
        v = N[i - 1] - T[i] * np.dot(N[i - 1], T[i])
        ln = np.linalg.norm(v)
        N[i] = v / ln if ln > 1e-8 else N[i - 1]
    B = np.cross(T, N)
    return T, N, B


def tube(C, R, sides, haustra=0.0, cap_start=True, uv_rep=0.05):
    T, N, B = frames(C)
    n = len(C)
    seg = np.linalg.norm(np.diff(C, axis=0), axis=1)
    s = np.concatenate([[0], np.cumsum(seg)])
    th = np.linspace(0, 2 * np.pi, sides + 1)
    pos = []; ctr = []; uv = []; sv = []; tv = []
    for i in range(n):
        r = R[i] * (1.0 + haustra * (0.5 + 0.5 * np.cos(2 * np.pi * s[i] / 0.016)))
        for j, t in enumerate(th):
            rr = r * (1.0 - (haustra * 0.8 * max(0.0, np.cos(3 * t)) ** 12))
            pos.append(C[i] + rr * (np.cos(t) * N[i] + np.sin(t) * B[i]))
            ctr.append(C[i]); uv.append((j / sides, s[i] / uv_rep)); sv.append(s[i])
            tv.append(-np.sin(t) * N[i] + np.cos(t) * B[i])
    pos = np.array(pos); ctr = np.array(ctr); uv = np.array(uv); sv = np.array(sv); tv = np.array(tv)
    w = sides + 1
    idx = []
    for i in range(n - 1):
        for j in range(sides):
            a = i * w + j; b = a + 1; c = a + w; d = c + 1
            idx += [(a, c, b), (b, c, d)]
    if cap_start:
        ci = len(pos)
        pos = np.vstack([pos, C[0] - T[0] * R[0] * 0.6]); ctr = np.vstack([ctr, C[0]])
        uv = np.vstack([uv, (0.5, -0.3)]); sv = np.append(sv, 0.0); tv = np.vstack([tv, N[0]])
        for j in range(sides):
            idx.append((ci, j, j + 1))
    return pos, ctr, uv, sv, np.array(idx, np.int64), tv


def normals(pos, idx):
    fn = np.cross(pos[idx[:, 1]] - pos[idx[:, 0]], pos[idx[:, 2]] - pos[idx[:, 0]])
    n = np.zeros_like(pos)
    for k in range(3):
        np.add.at(n, idx[:, k], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def nearest(src, dst, chunk=1500):
    out = np.zeros(len(dst), np.int64)
    s2 = (src ** 2).sum(1)
    for i in range(0, len(dst), chunk):
        d = dst[i:i + chunk]
        dd = s2[None, :] - 2 * d @ src.T
        out[i:i + chunk] = np.argmin(dd, 1)
    return out


def fill_mesh(m, pos, ctr, uv, along, idx, ref_pos, ref_bone, ref_wt, tv):
    nrm = normals(pos, idx)
    # 法线朝外（远离中心）
    flip = ((pos - ctr) * nrm).sum(1).mean() < 0
    if flip:
        idx = idx[:, [0, 2, 1]]; nrm = -nrm
    # t109u（大肠 / 真实小肠偏暗根因）：Godot 的正面是「从相机看顺时针」，与上面右手叉积的朝向相反。
    # 顶点法线朝外时，若三角形绕序也按右手朝外，从外面看到的是背面：引擎把背面的 NORMAL 翻向管内，
    # 且 organ.gdshader 的 `if (!FRONT_FACING) c *= 0.55` 再压暗 → 整体发暗。
    # 经典小肠（0.4.46 前）绕序相反，外面是正面，所以不黑。这里只反转绕序、保留朝外的顶点法线，与经典一致。
    idx = idx[:, [0, 2, 1]]
    tg = tv - nrm * (tv * nrm).sum(1, keepdims=True)
    tg = tg / np.maximum(np.linalg.norm(tg, axis=1, keepdims=True), 1e-9)
    nn = nearest(ref_pos, pos)
    rad = pos - ctr
    ln = np.linalg.norm(rad, axis=1)
    rad = rad * np.where(ln > 0.022, 0.022 / np.maximum(ln, 1e-9), 1)[:, None]
    m['pos'] = pos.astype(np.float32); m['nrm'] = nrm.astype(np.float32)
    m['tan'] = np.hstack([tg, np.ones((len(pos), 1))]).astype(np.float32)
    m['uv'] = uv.astype(np.float32)
    m['bone'] = ref_bone[nn].copy(); m['wt'] = ref_wt[nn].copy()
    m['cust'] = np.hstack([along[:, None], rad]).astype(np.float32)
    m['idx'] = idx.astype(np.int32)
    m['dirty'] = True
    return nn


def seg_colon(C):
    seg = np.linalg.norm(np.diff(C, axis=0), axis=1)
    s = np.concatenate([[0], np.cumsum(seg)]); L = s[-1]
    xneg = np.where(C[:, 0] < -0.02)[0]
    hep = xneg[np.argmax(C[xneg, 1])]
    xpos = np.where((C[:, 0] > 0.02) & (s < 0.5 * L + 0.2))[0]
    spl = xpos[np.argmax(C[xpos, 1])]
    # 降结肠最低点 → 乙状结肠起点；直肠起点 = 最靠近控制点 (0, 0.996, 0.004)
    after = np.arange(spl, len(C))
    sig = after[np.argmin(C[after, 1] + np.where(C[after, 2] > 0.04, 0, 1))]
    rec = int(np.argmin(np.linalg.norm(C - np.array(RECTUM[3][:3]), axis=1)))
    return s, {"cecum": 0, "ascending": 0, "transverse": int(hep), "descending": int(spl), "sigmoid": int(sig), "rectum": rec}


def main():
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "assets/organs/organs_mesh.bin"
    dst = Path(sys.argv[2]) if len(sys.argv) > 2 else src
    raw, he, ms = load_pack(src)
    assert ms[11]['name'].startswith('Tjocktarm') and ms[12]['name'].startswith('Tjocktarm') and ms[13]['name'].startswith('Tunntarm')
    ref_c = np.concatenate([ms[11]['pos'], ms[12]['pos']])
    ref_cb = np.concatenate([ms[11]['bone'], ms[12]['bone']]); ref_cw = np.concatenate([ms[11]['wt'], ms[12]['wt']])
    ref_s = ms[13]['pos']; ref_sb = ms[13]['bone']; ref_sw = ms[13]['wt']
    Cc, Rc = colon_centerline(ms)
    obst = np.concatenate([m['pos'][::3] for m in ms if m['group'] != 0]).astype(float)
    Cs, Rs = si_centerline(ms, Cc, Rc, obst)
    # 小肠方向：起点 = 远离盲肠的一端
    if np.linalg.norm(Cs[0] - Cc[0]) < np.linalg.norm(Cs[-1] - Cc[0]):
        Cs = Cs[::-1].copy(); Rs = Rs[::-1].copy()
    # 回盲部：回肠末端接到盲肠上方大肠中心线（取离回肠末端最近、且离盲肠底 >= 25 mm 的点）
    sc = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Cc, axis=0), axis=1))])
    cand = np.where((sc > 0.025) & (sc < 0.12))[0]
    j_ic = cand[np.argmin(np.linalg.norm(Cc[cand] - Cs[-1], axis=1))]
    tail = Cs[-1] + (Cs[-1] - Cs[-4]) / max(1e-6, np.linalg.norm(Cs[-1] - Cs[-4])) * 0.008
    # 0.4.53：Cs[-7] 只用来定切线，去掉 Cs[-7]→Cs[-1] 那一段（原来会和 Cs[:-1] 重复走一遍，末端打结）
    bridge = catmull(np.vstack([Cs[-7], Cs[-1], tail * 0.5 + Cc[j_ic] * 0.5, Cc[j_ic]]), 16)[16:]
    br_r = np.linspace(Rs[-1], Rs[-1] * 1.15, len(bridge))
    n_si = len(Cs)
    Cs2, Rs2 = resample(np.vstack([Cs[:-1], bridge]), np.concatenate([Rs[:-1], br_r]), SPACING)
    # 0.4.53：回肠末端与回盲部桥接处局部平滑（catmull 接头切线不连续会形成小折角，管半径被弯曲限值削细）
    jn = int(np.argmin(np.linalg.norm(Cs2 - Cs[-1], axis=1)))
    a0, a1 = max(1, jn - 12), min(len(Cs2) - 2, jn + 12)
    for _ in range(30):
        Cs2[a0:a1] = 0.5 * Cs2[a0:a1] + 0.25 * (Cs2[a0 - 1:a1 - 1] + Cs2[a0 + 1:a1 + 1])
    Rs2 = clearance_radius(Cs2, Rs2, Cc, Rc)
    # ---- 大肠管
    pos, ctr, uv, sv, idx, tv = tube(Cc, Rc, COLON_SIDES, haustra=0.07, cap_start=True, uv_rep=0.07)
    Lc = sv.max(); along = sv / Lc
    w = COLON_SIDES + 1; nring = len(Cc); half = nring // 2
    cap_tris = idx[(idx >= nring * w).any(1)]
    body = idx[~(idx >= nring * w).any(1)]
    ring_of = lambda t: t.min(1) // w
    prox = np.vstack([body[ring_of(body) < half], cap_tris]); dist_t = body[ring_of(body) >= half]
    for mi, tris in ((12, prox), (11, dist_t)):
        used = np.unique(tris); remap = -np.ones(len(pos), np.int64); remap[used] = np.arange(len(used))
        fill_mesh(ms[mi], pos[used], ctr[used], uv[used], along[used], remap[tris], ref_c, ref_cb, ref_cw, tv[used])
    # ---- 小肠管
    spos, sctr, suv, ssv, sidx, stv = tube(Cs2, Rs2, SI_SIDES, haustra=0.0, cap_start=True, uv_rep=0.04)
    Ls = ssv.max()
    fill_mesh(ms[13], spos, sctr, suv, ssv / Ls, sidx, ref_s, ref_sb, ref_sw, stv)
    write_pack(raw, he, ms, dst)
    # ---- 路线（十二指肠缺失：起点 = 空肠起始）
    s_si = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Cs2, axis=0), axis=1))])
    s_c, marks = seg_colon(Cc)
    nn_s = nearest(ref_s, Cs2); nn_c = nearest(ref_c, Cc)
    nodes = []
    i_ic = int(np.argmin(np.abs(s_si - (s_si[-1] - np.linalg.norm(np.diff(bridge, axis=0), axis=1).sum()))))
    si_names = si_segments(Cs2, s_si, i_ic)
    for i, p in enumerate(Cs2):
        segname = si_names[i]
        nodes.append({"p": p.round(5).tolist(), "a": round(float(s_si[i] / Ls), 5), "m": "small_intestine",
                      "seg": segname, "r": round(float(Rs2[i]), 4),
                      "b": ref_sb[nn_s[i]].tolist(), "w": np.round(ref_sw[nn_s[i]], 4).tolist()})
    order = sorted(marks.items(), key=lambda kv: kv[1])
    for i in range(j_ic + 1, len(Cc)):
        segname = "ascending"
        for name, k in order:
            if i >= k and name != "cecum":
                segname = name
        nodes.append({"p": Cc[i].round(5).tolist(), "a": round(float(s_c[i] / s_c[-1]), 5), "m": "colon",
                      "seg": segname, "r": round(float(Rc[i]), 4),
                      "b": ref_cb[nn_c[i]].tolist(), "w": np.round(ref_cw[nn_c[i]], 4).tolist()})
    nodes[-1]["seg"] = "anus"
    if False: nodes.append({"p": list(RECTUM[-1][:3]), "a": 1.0, "m": "colon", "seg": "anus", "r": RECTUM[-1][3],
                  "b": ref_cb[nn_c[-1]].tolist(), "w": np.round(ref_cw[nn_c[-1]], 4).tolist()})
    out = {"version": 1, "note": "GB-26 gut centre route: duodenum (bulb/descending/horizontal/ascending) -> jejunum -> ileum -> ileocecal -> colon -> anus",
           "colon_len": float(s_c[-1]), "si_len": float(Ls), "nodes": nodes}
    (ROOT / "assets/organs/gut_route.json").write_text(json.dumps(out, separators=(",", ":")))
    print("colon L %.3f m rings %d verts %d/%d | SI L %.3f m verts %d | route nodes %d ic@%.3f" % (
        Lc, nring, len(ms[12]['pos']), len(ms[11]['pos']), Ls, len(ms[13]['pos']), len(nodes), s_c[j_ic]))
    print("colon marks", {k: round(float(s_c[v]), 3) for k, v in marks.items()})


if __name__ == "__main__":
    main()
