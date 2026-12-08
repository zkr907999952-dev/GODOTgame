#!/usr/bin/env python3
"""0.4.53 小肠排布按真实解剖重做（t132u–t134u），取代 gb26 里「从原网格提取中心线」的小肠路径。

解剖走向（腹部坐标：x 负 = 角色右侧，y 上，z 前）：
- 十二指肠 C 形：幽门后的球部（右上、向后）→ 降部（右侧下行）→ 水平部（向左横过，最靠后）→ 升部（上行）→ 十二指肠空肠曲（左上）。
- 空肠：先盘在左上 / 中上腹（横结肠下方），袢多为横行。
- 回肠：中下腹 → 右下腹并垂入盆腔入口，末段从内侧（左下方）进入盲肠（回盲部）。
- 小肠被大肠框在中间，前后约三层，袢之间间隙 ≈ SI_GAP，不互穿、不穿大肠 / 盆腔器官。
做法：腹腔内按管径铺三维格点（间距 = 2r + 间隙），排除大肠 / 器官 / 十二指肠附近的格点；从十二指肠空肠曲出发，
用 Warnsdorff + 方位偏好（先左上、后右下）的随机深度优先找一条尽量长、终点在回盲部附近的不自交格点路径；
再做抖动 + 平滑 + gb26 的碰撞松弛（relax_si），回盲部桥接 / 管网格 / 路线由 gb26_rebuild_guts.main 生成。
用法：python3 tools/gb27_si_layout.py [pack_in] [pack_out]   （pack_in 通常是 notes/wip/organs_mesh.pre_gb26.bin）
"""
import importlib.util
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("g26", HERE / "gb26_rebuild_guts.py")
g = importlib.util.module_from_spec(spec)
sys.path.insert(0, str(HERE))
spec.loader.exec_module(g)

R = g.SI_R
D = 2 * R + g.SI_GAP + 0.0006          # 格点间距
SEED = 7
TRIES = 120
import os
PRUNE = float(os.environ.get("SI_PRUNE", "-1"))

# 十二指肠控制点（幽门 → 球部 → 降部 → 水平部 → 升部 → 十二指肠空肠曲）
DUO = np.array([
    [-0.006, 1.172, 0.074],   # 幽门出口（横结肠上方）
    [-0.022, 1.170, 0.064],   # 球部：向右、向后
    [-0.036, 1.160, 0.052],
    [-0.042, 1.140, 0.047],   # 降部：右侧下行（贴后壁，胰头外侧）
    [-0.042, 1.110, 0.046],
    [-0.038, 1.083, 0.045],
    [-0.024, 1.068, 0.045],   # 水平部：向左横过（最靠后）
    [-0.004, 1.066, 0.045],
    [0.012, 1.074, 0.046],
    [0.020, 1.092, 0.047],    # 升部：上行
    [0.024, 1.110, 0.052],    # 十二指肠空肠曲（左上，横结肠下）
])
DUO_MARKS = {"duodenum_descending": 2, "duodenum_horizontal": 5, "duodenum_ascending": 8, "jejunum": 10}
IC_TARGET = np.array([-0.030, 0.992, 0.074])   # 回肠末端（盲肠内侧）


def colon_clear(P, Cc, Rc):
    d = np.linalg.norm(P[:, None, :] - Cc[None, :, :], axis=2) - Rc[None, :]
    return d.min(1)


def obst_clear(P, obst):
    out = np.empty(len(P))
    for i in range(0, len(P), 256):
        out[i:i + 256] = np.linalg.norm(P[i:i + 256, None, :] - obst[None, :, :], axis=2).min(1)
    return out


def build_lattice(Cc, Rc, obst, duo):
    lo = np.array([-0.082 + R, 0.975 + R * 0.5, 0.034 + R])
    hi = np.array([0.066 - R, 1.19 - R, 0.1018 - 0.0025 - R])
    cands = []
    for ox in np.linspace(0, D, 5, endpoint=False):
        for oy in np.linspace(0, D, 4, endpoint=False):
            xs = np.arange(lo[0] + ox, hi[0] + 1e-9, D)
            ys = np.arange(lo[1] + oy, 1.125, D)
            zs = np.arange(hi[2], lo[2] - 1e-9, -D)[::-1]
            G = np.stack(np.meshgrid(xs, ys, zs, indexing="ij"), -1).reshape(-1, 3)
            ok = colon_clear(G, Cc, Rc) > R + g.SI_GAP - 0.003
            ok &= obst_clear(G, obst) > R + 0.0022
            # 大肠框住小肠：正面投影里格点中心不压在升 / 降结肠管上（横结肠下缘以下的部分），大肠轮廓保持可见
            side = (Cc[:, 1] < 1.12)
            d2 = np.linalg.norm(G[:, None, :2] - Cc[None, side, :2], axis=2) - Rc[None, side]
            ok &= d2.min(1) > PRUNE
            dd = np.linalg.norm(G[:, None, :] - duo[None, :, :], axis=2).min(1)
            ok &= dd > D - 0.001
            cands.append((int(ok.sum()), G, ok, (len(xs), len(ys), len(zs))))
    cands.sort(key=lambda c: -c[0])
    return [c[1:] for c in cands[:6]]


def phi(P):
    """方位偏好：0 = 左上（空肠起始），1 = 右下 / 盆腔（回肠末端）。"""
    y = (1.125 - P[:, 1]) / 0.14
    x = (0.05 - P[:, 0]) / 0.10
    return np.clip(0.62 * y + 0.38 * x, 0, 1.2)


def search(G, ok, shape, start_pt, end_pt, rng):
    """起点（十二指肠空肠曲旁）→ 终点（回盲部旁）的格点路径：先走最短路，再反复做「方块绕行」
    （路径上相邻 a→b 换成 a→c→d→b，c、d 未占用且相邻），直到填满可用格点；多次随机取最长。
    绕行只在最短路附近逐层展开，所以靠近起点（左上）的格点先被空肠占用，靠近终点（右下 / 盆腔）的归回肠。"""
    cells = np.where(ok)[0]
    P = G[cells]
    ijk = np.stack(np.unravel_index(cells, shape), 1)
    lut = {tuple(v): k for k, v in enumerate(ijk)}
    nb = []
    for v in ijk:
        out = []
        for d in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)):
            k = lut.get((v[0] + d[0], v[1] + d[1], v[2] + d[2]))
            if k is not None:
                out.append(k)
        nb.append(set(out))
    s0 = int(np.argmin(np.linalg.norm(P - start_pt, axis=1)))
    t0 = int(np.argmin(np.linalg.norm(P - end_pt, axis=1)))
    # BFS 最短路
    prev = {s0: None}; fr = [s0]
    while fr and t0 not in prev:
        nf = []
        for c in fr:
            for k in nb[c]:
                if k not in prev:
                    prev[k] = c; nf.append(k)
        fr = nf
    if t0 not in prev:
        raise SystemExit("no lattice path from DJ flexure to ileocecal")
    base = [t0]
    while prev[base[-1]] is not None:
        base.append(prev[base[-1]])
    base = base[::-1]
    best = base
    for _t in range(TRIES):
        path = list(base); used = set(path)
        changed = True
        while changed:
            changed = False
            order = rng.permutation(len(path) - 1)
            for i in order:
                if i >= len(path) - 1:
                    continue
                a, b = path[i], path[i + 1]
                ca = [c for c in nb[a] if c not in used]
                rng.shuffle(ca)
                done = False
                for c in ca:
                    for d in nb[c]:
                        if d not in used and d != c and b in nb[d]:
                            path[i + 1:i + 1] = [c, d]; used.add(c); used.add(d)
                            done = True; changed = True
                            break
                    if done:
                        break
        if len(path) > len(best):
            best = path
        if len(best) >= len(P) - 1:
            break
    return P[np.array(best, int)], len(P)


def round_corners(P, k=0.5523, n=14):
    """折线 → 拐角处用三次贝塞尔近似圆弧（相邻边中点相切，90° 拐角半径 = 半个格距 ≈ 10.4 mm > 管半径），
    U 形折返 = 两段四分之一圆 = 半圆，内壁不折叠；直段保持直。"""
    out = [P[0]]
    for i in range(1, len(P) - 1):
        m0 = (P[i - 1] + P[i]) * 0.5; m1 = (P[i] + P[i + 1]) * 0.5
        c0 = m0 + (P[i] - m0) * k; c1 = m1 + (P[i] - m1) * k
        for tt in np.linspace(0, 1, n, endpoint=False):
            u = 1 - tt
            out.append(u ** 3 * m0 + 3 * u * u * tt * c0 + 3 * u * tt * tt * c1 + tt ** 3 * m1)
    out.append(P[-1])
    return np.array(out)


def turns_ok(Q):
    # 不允许同一处连续两次 90° 拐弯形成的「原地 U 形」在同一平面紧贴（会折叠），这里只统计
    d = np.diff(Q, axis=0); d /= np.linalg.norm(d, axis=1, keepdims=True)
    return int((np.einsum("ij,ij->i", d[:-1], d[1:]) < 0.5).sum())


def make_si(ms, Cc, Rc, obst):
    duo = g.catmull(DUO, 16)
    best = None
    for G, ok, shape in build_lattice(Cc, Rc, obst, duo):
        rng = np.random.default_rng(SEED)
        try:
            Q, ncell = search(G, ok, shape, DUO[-1] + np.array([0.012, -0.004, 0.012]), IC_TARGET, rng)
        except SystemExit:
            continue
        if np.linalg.norm(Q[0] - DUO[-1]) > 0.035 or np.linalg.norm(Q[-1] - IC_TARGET) > 0.03:
            continue
        if best is None or len(Q) > len(best[0]):
            best = (Q, ncell)
    Q, ncell = best
    print("lattice cells %d, path cells %d (%.2f m), turns %d" % (ncell, len(Q), (len(Q) - 1) * D, turns_ok(Q)))
    # 格点不抖动：抖动会让 10.4 mm 的拐弯半径掉到管半径以下（内壁折叠）
    # 十二指肠 + 格点路径 + 回盲部末端，catmull 连接
    head = g.catmull(DUO, 16)[:-17]          # 到 DUO[-2] 为止，最后一段交给 round_corners（切线连续、不回折）
    body = round_corners(np.vstack([DUO[-2:], Q]))   # 终点 = 回盲部旁的格点，回盲部桥接由 gb26 main 生成
    C = np.vstack([head, body])
    C, _ = g.resample(C, np.full(len(C), R), g.SPACING)
    C = g.smooth_curve(C, 2)
    C, _ = g.resample(C, np.full(len(C), R), g.SPACING)
    return C, duo


_STATE = {}


def stats(C, Cc, Rc, obst, tag=""):
    n = len(C)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    far = np.abs(s[:, None] - s[None, :]) > np.pi * R * 1.6
    d = np.linalg.norm(C[:, None, :] - C[None, :, :], axis=2)
    self_min = d[far].min()
    cc = colon_clear(C[:-20], Cc, Rc).min()
    oc = obst_clear(C, obst).min()
    k = 3
    a = C[:-2 * k]; b = C[k:-k]; c = C[2 * k:]
    ab = np.linalg.norm(b - a, axis=1); bc = np.linalg.norm(c - b, axis=1); ca = np.linalg.norm(a - c, axis=1)
    area2 = np.linalg.norm(np.cross(b - a, c - a), axis=1)
    rca = ab * bc * ca / np.maximum(2 * area2, 1e-12)
    rc = rca.min()
    bad = np.where(rca < R * 1.05)[0] + k
    if len(bad):
        print("   tight bends (<1.05R) at s =", sorted(set((s[bad] / s[-1] * 100).round().astype(int).tolist()))[:40], "% ; n =", len(bad))
    print("%s L %.3f m | self min %.1f mm (need %.1f) | colon clear %.1f mm (need %.1f) | organ clear %.1f mm | min bend radius %.1f mm" % (
        tag, s[-1], self_min * 1000, (2 * R + g.SI_GAP) * 1000, cc * 1000, (R + g.SI_GAP) * 1000, oc * 1000, rc * 1000))
    return self_min, cc, oc, rc


def separate(C, Cc, Rc, obst, iters=200):
    """小步分离：只解决互穿（自身 / 大肠 / 器官），每步位移带局部平滑，边长保持；不做整体平滑（保留弯曲）。"""
    C = C.copy(); n = len(C)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    far = np.abs(s[:, None] - s[None, :]) > np.pi * R * 1.6
    seg0 = np.linalg.norm(np.diff(C, axis=0), axis=1).mean()
    need = 2 * R + g.SI_GAP
    fixed = np.zeros(n, bool); fixed[:4] = True; fixed[-6:] = True
    for it in range(iters):
        mv = np.zeros_like(C)
        D_ = C[:, None, :] - C[None, :, :]
        d = np.linalg.norm(D_, axis=2) + np.eye(n)
        ii, jj = np.where(far & (d < need))
        if len(ii):
            dv = D_[ii, jj] / d[ii, jj][:, None]
            np.add.at(mv, ii, dv * (need - d[ii, jj])[:, None] * 0.5)
        Dc = C[:, None, :] - Cc[None, :, :]
        dc = np.linalg.norm(Dc, axis=2) - Rc[None, :]
        jm = dc.argmin(1); dm = dc[np.arange(n), jm]
        b = np.where(dm < R + g.SI_GAP)[0]; b = b[b < n - 20]
        if len(b):
            dv = Dc[b, jm[b]]; dv /= np.linalg.norm(dv, axis=1, keepdims=True)
            mv[b] += dv * (R + g.SI_GAP - dm[b])[:, None]
        Do = C[:, None, :] - obst[None, :, :]
        do = np.linalg.norm(Do, axis=2); jo = do.argmin(1); dmo = do[np.arange(n), jo]
        b = np.where(dmo < R + 0.0028)[0]
        if len(b):
            mv[b] += Do[b, jo[b]] / dmo[b][:, None] * (R + 0.0028 - dmo[b])[:, None]
        if not mv.any():
            break
        for _k in range(2):
            P = np.concatenate([mv[:1], mv, mv[-1:]]); mv = (P[:-2] + P[1:-1] * 2 + P[2:]) / 4 * 1.3
        mv[fixed] = 0
        C += mv * 0.6
        for _ in range(3):
            e = C[1:] - C[:-1]; el = np.linalg.norm(e, axis=1, keepdims=True)
            corr = e / np.maximum(el, 1e-9) * (el - seg0) * 0.5
            C[:-1] += corr * 0.5 * (~fixed[:-1])[:, None]; C[1:] -= corr * 0.5 * (~fixed[1:])[:, None]
    return C


def si_centerline(ms, Cc=None, Rc=None, obst=None):
    C, duo = make_si(ms, Cc, Rc, obst)
    stats(C, Cc, Rc, obst, "raw")
    C = separate(C, Cc, Rc, obst)
    C, _ = g.resample(C, np.full(len(C), R), g.SPACING)
    stats(C, Cc, Rc, obst, "sep")
    _STATE["marks"] = {k: DUO[i].copy() for k, i in DUO_MARKS.items()}
    for k in _STATE["marks"]:
        _STATE["marks"][k] = C[int(np.argmin(np.linalg.norm(C - _STATE["marks"][k], axis=1)[: len(C) // 3]))].copy()
    return C, np.full(len(C), R)


def relax_keep(C, Cc, Rc, obst, n_duo):
    """gb26 的碰撞松弛（位置法），十二指肠段只允许小幅移动（拉回原位）。"""
    C0 = C.copy()
    C = g.relax_si(C, Cc, Rc, obst, iters=500, w=2, el_min=0.9, dw=3, dgain=1.2)
    k = np.clip(1.0 - (np.arange(len(C)) - n_duo) / 20.0, 0, 1)[:, None] * 0.6
    return C * (1 - k) + C0 * k


def si_segments(C, s, i_ic):
    n = len(C)
    m = _STATE.get("marks", {})
    def near(p):
        return int(np.argmin(np.linalg.norm(C - p, axis=1)[: n // 3]))
    i_d = near(m["duodenum_descending"]); i_h = near(m["duodenum_horizontal"])
    i_a = near(m["duodenum_ascending"]); i_dj = near(m["jejunum"])
    i_j = int(np.searchsorted(s, s[i_dj] + 0.4 * (s[i_ic] - s[i_dj])))
    names = []
    for i in range(n):
        if i >= i_ic: names.append("ileocecal")
        elif i >= i_j: names.append("ileum")
        elif i >= i_dj: names.append("jejunum")
        elif i >= i_a: names.append("duodenum_ascending")
        elif i >= i_h: names.append("duodenum_horizontal")
        elif i >= i_d: names.append("duodenum_descending")
        else: names.append("duodenum_bulb")
    return names


def clearance_radius(C, Rr, other, other_r, gap=0.025):
    """同 gb26，但限值按实际不折叠 / 不互穿的条件：半径 ≤ 与非相邻肠袢距离的一半 − 半个间隙，≤ 0.95 × 弯曲半径（gb26 用 0.48 / 0.75，
    格点排布的折返弯半径约 10 mm，会把整条小肠削细到 7–8 mm）。"""
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    lim = np.full(len(C), 1.0)
    D_ = np.linalg.norm(C[:, None, :] - C[None, :, :], axis=2)
    far = np.abs(s[:, None] - s[None, :]) > gap
    D_[~far] = 9.0
    lim = 0.5 * D_.min(1) - g.SI_GAP * 0.5
    for k in (1, 2, 3, 5):
        a = C[:-2 * k]; b = C[k:-k]; c = C[2 * k:]
        ab = np.linalg.norm(b - a, axis=1); bc = np.linalg.norm(c - b, axis=1); ca = np.linalg.norm(a - c, axis=1)
        area2 = np.linalg.norm(np.cross(b - a, c - a), axis=1)
        rc = ab * bc * ca / np.maximum(2 * area2, 1e-12)
        lim[k:-k] = np.minimum(lim[k:-k], 0.95 * rc)
    dco = np.linalg.norm(C[:, None, :] - other[None, :, :], axis=2) - other_r[None, :]
    lim_c = dco.min(1) - g.SI_GAP * 0.5
    lim_c[s > s[-1] - 0.04] = 1.0
    out = np.clip(np.minimum(Rr, np.minimum(lim, lim_c)), 0.003, g.SI_R_MAX)
    for _ in range(6):
        sm = out.copy(); sm[1:-1] = 0.25 * out[:-2] + 0.5 * out[1:-1] + 0.25 * out[2:]
        out = np.minimum(out, sm) * 0.5 + sm * 0.5
        out = np.minimum(out, np.maximum(np.minimum(lim, lim_c), 0.003))
    return out


g.clearance_radius = clearance_radius
g.si_centerline = si_centerline
g.si_segments = si_segments

if __name__ == "__main__":
    g.main()
