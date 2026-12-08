"""0.4.66（t164u）：真实模式小肠按「经典」布局重排——紧凑一团填满大肠框，
上缘贴横结肠下方，左右两侧圆弧内收（上宽、向盆腔收窄），前表面呈穹顶（中间隆起、两侧后收），无直边。
在 gb32_si_natural 的绳索压实上，把轴对齐盒子换成「蛋形冠状轮廓 × 穹顶深度」的软掩膜，
重力换成向掩膜中心的吸引，让肠团往上填满上腹空隙。
环境变量同 gb32（SI_R / SI_GAP / LC / H / GB323_SEED / GB323_SRC_PACK / GB323_SRC_ROUTE）。
"""
import os, sys
import numpy as np
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gb32_si_natural as m

# ---- 掩膜（未缩放坐标）
XC, YC = float(os.environ.get("ARCH_XC", "-0.004")), float(os.environ.get("ARCH_YC", "1.050"))
Y_TOP, Y_BOT = float(os.environ.get("ARCH_YTOP", "1.117")), float(os.environ.get("ARCH_YBOT", "0.984"))
W_TOP, W_BOT = float(os.environ.get("ARCH_WTOP", "0.066")), float(os.environ.get("ARCH_WBOT", "0.044"))
P_TOP, P_BOT = 3.0, 2.0
ZB = 0.034
Z_FRONT = float(os.environ.get("ARCH_ZF", "0.104"))
EDGE = 0.38
PULL = float(os.environ.get("ARCH_PULL", "3e-5"))
DUO_DY = float(os.environ.get("DUO_DY", "0.010"))


def _wpa(y):
    t = np.clip((y - (YC - 0.05)) / 0.08, 0.0, 1.0)
    s = t * t * (3 - 2 * t)
    W = W_BOT + (W_TOP - W_BOT) * s
    A = np.where(y >= YC, Y_TOP - YC, YC - Y_BOT)
    p = np.where(y >= YC, P_TOP, P_BOT)
    return W, A, p


def coronal_r(P, pad):
    x, y = P[:, 0], P[:, 1]
    W, A, p = _wpa(y)
    u = np.abs(x - XC) / np.maximum(W - pad, 1e-4)
    v = np.abs(y - YC) / np.maximum(A - pad, 1e-4)
    return (u ** p + v ** p) ** (1.0 / p)


def z_front(r):
    q = np.clip(1.0 - np.clip(r, 0, 1) ** 2.5, 0.0, 1.0) ** 0.4
    return ZB + (Z_FRONT - ZB) * (EDGE + (1 - EDGE) * q)


def project(P, pad):
    P = P.copy()
    for _ in range(3):
        r = coronal_r(P, pad)
        o = r > 1.0
        if not o.any():
            break
        P[o, 0] = XC + (P[o, 0] - XC) / r[o]
        P[o, 1] = YC + (P[o, 1] - YC) / r[o]
    r = coronal_r(P, pad)
    P[:, 2] = np.clip(P[:, 2], ZB + pad, np.maximum(z_front(r) - pad, ZB + pad))
    return P


def inside(P, pad):
    return np.linalg.norm(project(P, pad) - P, axis=1) < 1e-7


def shift_duo():
    D = m.DUO.copy()
    w = np.array([1.0, 0.9, 0.7, 0.45, 0.2] + [0.0] * (len(D) - 5))
    D[:, 1] -= DUO_DY * w
    m.DUO = D


def saw(rng, Lc, Cc, Rc, ob, duo, s0):
    R, H, GAP, NEED, THMAX, CTR = m.R, m.H, m.GAP, m.NEED, m.THMAX, m.CTR
    Ccs, obs, duos = m.scale(Cc, s0), m.scale(ob, s0), m.scale(duo, s0); Rcs = Rc * s0
    root = m.scale(m.root_curve(80), s0)
    t = duos[-1] - duos[-4]; t /= np.linalg.norm(t)
    pts = [duos[-1].copy(), duos[-1] + t * H]
    n = int(Lc / H); fails = 0
    while len(pts) - 1 < n and fails < 5000:
        k = len(pts) - 1; ph = k / n
        P = np.asarray(pts); t = P[-1] - P[-2]; t /= np.linalg.norm(t)
        tgt = root[int(ph * (len(root) - 1))] + np.array([0, 0.004, 0.012]) * s0
        best = None; bs = -1e9
        for a in range(30):
            kick = rng.normal(size=3) * np.array([1.5 - 1.3 * ph, 0.12 + 1.6 * ph, 0.65])
            des = t + 0.9 * kick + (tgt - P[-1]) * 3.0; des /= np.linalg.norm(des)
            ang = np.arccos(np.clip(np.dot(t, des), -1, 1))
            if ang > THMAX * 0.8:
                ax = np.cross(t, des); ax /= np.linalg.norm(ax) + 1e-12
                th = THMAX * 0.8; des = t * np.cos(th) + np.cross(ax, t) * np.sin(th)
            q = P[-1] + des * H
            qu = CTR + (q - CTR) / s0
            if not inside(qu[None], R / s0)[0]:
                pu = CTR + (P[-1] - CTR) / s0
                e_q = np.linalg.norm(project(qu[None], R / s0)[0] - qu)
                e_p = np.linalg.norm(project(pu[None], R / s0)[0] - pu)
                lim = 0.016 if ph > 0.93 else (0.02 if k < 10 else max(e_p, 0.004) + 0.0005)
                if e_q > lim:
                    continue
            old = P[:-3]
            cl = np.linalg.norm(old - q, axis=1).min() if len(old) else 1
            cd = np.linalg.norm(duos[:-12] - q, axis=1).min()
            if min(cl, cd) < NEED * 1.02: continue
            cc = (np.linalg.norm(Ccs - q, axis=1) - Rcs).min()
            if cc < R + GAP * 1.5: continue
            if np.linalg.norm(obs - q, axis=1).min() < R + 0.003: continue
            sc = min(cl, 0.04) * 8 + min(cc, 0.03) * 4 - np.linalg.norm(tgt - q) * 3 + rng.normal() * 0.03
            if sc > bs: bs = sc; best = q
        if best is None:
            fails += 1
            b = min(3, len(pts) - 2)
            if b > 0: del pts[-b:]
            continue
        pts.append(best)
    return np.asarray(pts), len(pts) - 1 >= n


def compact(Pc, Cc, Rc, ob, duo, s0, iters=6000):
    R, H, GAP, NEED, THMAX, CTR = m.R, m.H, m.GAP, m.NEED, m.THMAX, m.CTR
    C = Pc.copy()
    C = np.vstack([C, m.scale(m.IC, s0)[None]]); n = len(C)
    fixed = np.zeros(n, bool); fixed[:2] = True; fixed[-1] = True
    inv = (~fixed).astype(float)[:, None]; idx = np.arange(n)
    far = np.abs(idx[:, None] - idx[None]) >= 3
    dmin2 = 2 * H * np.cos(THMAX / 2)
    tdir = duo[-1] - duo[-4]; tdir /= np.linalg.norm(tdir)
    sh = int(iters * 0.6)
    attract = np.array([XC, YC + 0.012, ZB + 0.022])
    for it in range(iters):
        s = s0 + (1 - s0) * min(1, it / sh)
        Ccs, obs, duos = m.scale(Cc, s), m.scale(ob, s), m.scale(duo, s); Rcs = Rc * s
        C[0] = duos[-1]; C[1] = duos[-1] + tdir * H; C[-1] = m.scale(m.IC, s)
        D = C[:, None] - C[None]; dd = np.sqrt((D ** 2).sum(-1)) + np.eye(n)
        ii, jj = np.nonzero(np.triu(far & (dd < NEED), 1))
        if len(ii):
            dv = D[ii, jj] / dd[ii, jj][:, None]; pen = (NEED - dd[ii, jj])[:, None] * 0.5
            wi = inv[ii]; wj = inv[jj]; tot = np.maximum(wi + wj, 1e-9)
            np.add.at(C, ii, dv * pen * wi / tot); np.add.at(C, jj, -dv * pen * wj / tot)
        Dd = C[:, None] - duos[None, :-5]; ddd = np.sqrt((Dd ** 2).sum(-1)); jd = ddd.argmin(1); dmd = ddd[idx, jd]
        b = np.nonzero((dmd < NEED) & ~fixed & (idx > 5))[0]
        if len(b): C[b] += Dd[b, jd[b]] / dmd[b][:, None] * (NEED - dmd[b])[:, None]
        Dc = C[:, None] - Ccs[None]; dc = np.sqrt((Dc ** 2).sum(-1)) - Rcs[None]
        j = dc.argmin(1); dm = dc[idx, j]; b = np.nonzero((dm < R + GAP * 2.5) & ~fixed & (idx < n - 4))[0]
        if len(b):
            dv = Dc[b, j[b]]; dv /= np.linalg.norm(dv, axis=1, keepdims=True); C[b] += dv * (R + GAP * 2.5 - dm[b])[:, None]
        Do = C[:, None] - obs[None]; do = np.sqrt((Do ** 2).sum(-1)); jo = do.argmin(1); dmo = do[idx, jo]
        b = np.nonzero((dmo < R + 0.0025) & ~fixed)[0]
        if len(b): C[b] += Do[b, jo[b]] / dmo[b][:, None] * (R + 0.0025 - dmo[b])[:, None]
        # 掩膜：缩放回原坐标投影；末端 12 点（接回盲部）放宽
        Cu = CTR + (C - CTR) / s
        Pj = project(Cu, R / s)
        free = ~fixed & (idx < n - 12)
        Cu[free] = Pj[free]
        C = np.where(fixed[:, None], C, CTR + (Cu - CTR) * s)
        if it < iters * 0.9:
            tg = CTR + (attract - CTR) * s
            dv = tg - C; dl = np.linalg.norm(dv, axis=1, keepdims=True) + 1e-9
            C += inv * dv / dl * PULL
        for _ in range(3):
            a = C[:-2]; c = C[2:]; e = c - a; el = np.linalg.norm(e, axis=1); bad = el < dmin2
            if bad.any():
                corr = (e / np.maximum(el, 1e-9)[:, None]) * ((dmin2 - el) * 0.5 * bad)[:, None]
                wa = inv[:-2]; wc = inv[2:]; tot = np.maximum(wa + wc, 1e-9)
                C[:-2] -= corr * wa / tot * 2; C[2:] += corr * wc / tot * 2
            e = C[1:] - C[:-1]; el = np.linalg.norm(e, axis=1)
            tgt = np.full(len(el), H); tgt[-1] = np.clip(el[-1], H * 0.5, H)
            corr = e / np.maximum(el, 1e-9)[:, None] * (el - tgt)[:, None] * 0.5
            wa = inv[:-1]; wb = inv[1:]; tot = np.maximum(wa + wb, 1e-9)
            C[:-1] += corr * wa / tot * 2; C[1:] -= corr * wb / tot * 2
    return C
