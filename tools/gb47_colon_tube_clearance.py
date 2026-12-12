#!/usr/bin/env python3
"""t176u：大肠让开输卵管（输卵管内窥镜撑大后大肠不再穿入 / 遮挡）。就地改 organs_mesh.bin + gut_route.json，一次性（note 含 gb47 时拒绝重跑）。

问题：左输卵管壶腹弓正好从降 / 乙状结肠交界处的管腔里穿过去（折线到大肠壁 -6 mm）；右侧盲肠内侧壁 + 回肠末端离右输卵管只有 7–8 mm。
内窥镜在输卵管里把管撑到 TUBE_LINE_R 9.5 mm（尖端球 ≥ 10.35 mm），大肠网格不参与撑开（阴道内窥镜里 gut=false），所以大肠壁必须离输卵管折线 ≥ 12 mm（实测验收线 11.5 mm）。

左侧（乙状结肠绕行）：路线节点 890..985（降结肠下段 → 乙状结肠 → 直肠上段）重新走：
  初值 = 整段抬高 30 mm / 后移 12 mm（钟形权重），再迭代：节点离输卵管折线 / 子宫 / 卵巢 / 小肠 / 腹壁保持「环半径 + 间隙」、局部圆角（转角 > 8° 的节点强拉普拉斯）、
  段长允许压缩到 0.85（只许缩，不许拉长），两端各 3 个节点固定（切线连续）。
  网格：每个环按 CUSTOM0.x（= 路线 a）在相邻两节点间插值「刚体变换」（节点最小旋转 + 平移），法线 / 切线同旋转 → 环形状不变、无折角、不裂缝；窗口外位移 0。
右侧（盲肠 + 回盲部尾巴 + 阑尾）：不是沿线管，用空间高斯场 F(x)（Shepard 归一化）：迭代推开违规顶点，
  回盲环 W 上大肠顶点与小肠末端顶点位置重合 → 同一个 F，缝隙保持 0；小肠只动 a > 0.95 的末端（smoothstep 渐入）。
  法线 / 切线用 F 的雅可比（有限差分）变换；路线节点、阑尾路径、ileocecal.p / n 同样过 F。
用法：python3 tools/gb47_colon_tube_clearance.py [--check]   （--check 只报告当前净空）
备份：/workspace/notes/wip/organs_mesh.pre_gb47.bin / gut_route.pre_gb47.json（不在仓库里）。
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gb25_pack import load_pack, write_pack  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "assets/organs/organs_mesh.bin"
ROUTE = ROOT / "assets/organs/gut_route.json"
REPRO = ROOT / "assets/organs/repro_route.json"

# ---- 参数
TUBE_LINE_R = 0.0095          # = endoscope_mode.TUBE_LINE_R
CLEAR_TARGET = 0.0128         # 优化目标：大肠壁 → 输卵管折线
CLEAR_TEST = 0.0115           # 验收线（v0534 同值）
L_I0, L_I1 = 890, 985
L_SHIFT = np.array([0.0, 0.030, -0.012])
L_RAMP = 8
L_BEND_OK, L_SCALE_MIN = 1.0, 0.55
L_SM, L_TMAX, L_CMIN, L_NIT = 0.30, 8.0, 0.85, 1200
R_TARGET = 0.0125
R_NIT = 100
SIG, EPS0, VOX = 0.009, 0.05, 0.005


def crom(P, n=16):
    P = np.array(P, float)
    Pp = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    out = []
    for i in range(1, len(Pp) - 2):
        p0, p1, p2, p3 = Pp[i - 1:i + 3]
        for t in np.linspace(0, 1, n, endpoint=False):
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(P[-1])
    return np.array(out)


def dense(m, h=0.0015):
    P = m["pos"].astype(float)
    pts = []
    for a, b, c in m["idx"]:
        A, B, C = P[a], P[b], P[c]
        e = max(np.linalg.norm(B - A), np.linalg.norm(C - B), np.linalg.norm(A - C))
        n = max(1, int(np.ceil(e / h)))
        for i in range(n + 1):
            for j in range(n + 1 - i):
                u = i / n
                v = j / n
                pts.append(A * (1 - u - v) + B * u + C * v)
    return np.array(pts)


def nn(Q, S, chunk=128):
    D = np.empty(len(Q))
    J = np.empty(len(Q), int)
    for k in range(0, len(Q), chunk):
        d = ((Q[k:k + chunk, None] - S[None]) ** 2).sum(2)
        j = d.argmin(1)
        J[k:k + chunk] = j
        D[k:k + chunk] = np.sqrt(d[np.arange(len(j)), j])
    return D, J


def turns(P):
    u = np.diff(P, axis=0)
    u = u / np.linalg.norm(u, axis=1, keepdims=True)
    return np.degrees(np.arccos(np.clip((u[:-1] * u[1:]).sum(1), -1, 1)))


def min_rot(a, b):
    """把单位向量 a 转到 b 的最小旋转矩阵。"""
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    v = np.cross(a, b)
    c = float(a @ b)
    if c < -0.999999:
        raise SystemExit("rotation too large")
    K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + K + K @ K / (1 + c)


def tangents(P):
    t = np.zeros_like(P)
    t[1:-1] = P[2:] - P[:-2]
    t[0] = P[1] - P[0]
    t[-1] = P[-1] - P[-2]
    return t / np.linalg.norm(t, axis=1, keepdims=True)


def _rot_scaled(a, b, w):
    """min_rot(a, b) 的转角乘 w。"""
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    ax = np.cross(a, b)
    sn = np.linalg.norm(ax)
    if sn < 1e-9:
        return np.eye(3)
    ax = ax / sn
    ang = np.arctan2(sn, float(a @ b)) * w
    K = np.array([[0, -ax[2], ax[1]], [ax[2], 0, -ax[0]], [-ax[1], ax[0], 0]])
    return np.eye(3) + np.sin(ang) * K + (1 - np.cos(ang)) * (K @ K)


class Ctx:
    def __init__(self):
        self.raw, self.head_end, self.ms = load_pack(PACK)
        self.route = json.loads(ROUTE.read_text())
        self.repro = json.loads(REPRO.read_text())
        self.nodes = self.route["nodes"]
        ms = self.ms
        self.colon = [ms[11], ms[12]]
        self.si = ms[13]
        self.uterus = ms[9]["pos"].astype(float)
        self.ovary = np.vstack([ms[0]["pos"], ms[3]["pos"]]).astype(float)
        self.line = {k: crom([t["p"] for t in self.repro[k]]) for k in ("tube_l", "tube_r")}


def report(cx, label):
    """当前网格的净空（顶点采样）。"""
    print("== %s ==" % label)
    cp = np.vstack([dense(m) for m in cx.colon])
    out = {}
    for k, L in cx.line.items():
        d, _ = nn(L, cp)
        out[k] = d.min()
        print("  %s 折线 → 大肠壁最小净空 %.2f mm（%d / %d 点 < %.1f mm）" % (k, d.min() * 1000, int((d < CLEAR_TEST).sum()), len(d), CLEAR_TEST * 1000))
    cv = np.vstack([m["pos"] for m in cx.colon]).astype(float)
    for nm, S in (("子宫", cx.uterus), ("卵巢", cx.ovary), ("小肠", cx.si["pos"].astype(float))):
        d, _ = nn(cv, S)
        print("  大肠 → %s 顶点最小距离 %.2f mm" % (nm, d.min() * 1000))
    return out


# ------------------------------------------------------------------ 左侧：节点重走 + 环刚体变换
def left_reroute(cx):
    nodes = cx.nodes
    idx = list(range(L_I0, L_I1 + 1))
    assert nodes[L_I0]["seg"] == "descending" and nodes[L_I1]["seg"] == "rectum", "节点编号变了，先改 L_I0/L_I1"
    P0 = np.array([nodes[i]["p"] for i in idx], float)
    P0c = [np.array(n["p"], float) for n in nodes]
    A = np.array([nodes[i]["a"] for i in idx], float)
    R0 = np.array([nodes[i]["r"] for i in idx], float)
    cm = cx.ms[11]
    cxa = cm["cust"][:, 0].astype(float)
    pos = cm["pos"].astype(float)
    Rm = R0.copy()
    for k in range(len(idx)):
        s = np.abs(cxa - A[k]) < 6e-4
        if s.any():
            Rm[k] = max(R0[k], np.linalg.norm(pos[s] - P0[k], axis=1).max())
    LL = cx.line["tube_l"]
    lo, hi = P0.min(0) - 0.15, P0.max(0) + 0.15

    def box(S):
        return S[np.all((S >= lo) & (S <= hi), axis=1)]
    Pu, Po, Ps = box(cx.uterus), box(cx.ovary), box(cx.si["pos"].astype(float))

    def nearest(p, S):
        d = ((S - p) ** 2).sum(1)
        j = d.argmin()
        return np.sqrt(d[j]), S[j]
    n = len(idx)
    fixed = np.zeros(n, bool)
    fixed[:3] = True
    fixed[-3:] = True
    L0 = np.linalg.norm(np.diff(P0, axis=0), axis=1)
    w = np.zeros(n)
    for k in range(n):
        x = (k + 0.5) / n
        e = min(1.0, min(x, 1 - x) / 0.3)
        w[k] = e * e * (3 - 2 * e)
    P = P0 + w[:, None] * L_SHIFT[None]
    P[fixed] = P0[fixed]
    for it in range(L_NIT):
        for k in range(n):
            if fixed[k]:
                continue
            for S, need in ((LL, Rm[k] + CLEAR_TARGET), (Pu, Rm[k] + 0.005), (Po, Rm[k] + 0.005), (Ps, Rm[k] + 0.0025)):
                d, q = nearest(P[k], S)
                if d < need:
                    v = P[k] - q
                    P[k] += v / (np.linalg.norm(v) + 1e-9) * (need - d)
            if P[k, 1] < 1.07 and P[k, 2] + Rm[k] > 0.090:
                P[k, 2] = 0.090 - Rm[k]
        Q = P.copy()
        tt = np.concatenate([[0], turns(P), [0]])
        for k in range(1, n - 1):
            if not fixed[k]:
                s = L_SM if tt[k] < L_TMAX else 0.5
                Q[k] = P[k] + s * (0.5 * (P[k - 1] + P[k + 1]) - P[k])
        P = Q
        P[~fixed] += 0.003 * (P0[~fixed] - P[~fixed])
        for _ in range(6):
            for k in range(n - 1):
                d = P[k + 1] - P[k]
                l = np.linalg.norm(d)
                lt = min(max(l, L_CMIN * L0[k]), 1.02 * L0[k])
                c = (l - lt) / l * 0.5 * d
                if fixed[k] and fixed[k + 1]:
                    continue
                if fixed[k]:
                    P[k + 1] -= 2 * c
                elif fixed[k + 1]:
                    P[k] += 2 * c
                else:
                    P[k] += c
                    P[k + 1] -= c
    print("左：路线最大转角 %.1f° → %.1f°；节点最大位移 %.1f mm；段长比 %.2f–%.2f" % (
        turns(P0).max(), turns(P).max(), np.linalg.norm(P - P0, axis=1).max() * 1000,
        (np.linalg.norm(np.diff(P, axis=0), axis=1) / L0).min(), (np.linalg.norm(np.diff(P, axis=0), axis=1) / L0).max()))
    # 内弯折叠保护：弯曲半径 < 环外半径时内侧壁会翻折。
    # 用网格圈心（路线节点与圈心有 ~0.5–3 mm 偏差，直接用路线节点会低估曲率）算外接圆弯曲半径 rho，
    # 网格圈外半径 Rmesh；要求 rho >= 1.0 * 缩放后外半径。缩放沿节点平滑（先向两侧扩散取最小，再平均）。
    rings = []
    allc = [i for i, n in enumerate(nodes) if n["m"] == "colon"]
    CP0 = np.array([P0c[i] for i in allc])
    cm = cx.ms[11]
    av0 = np.round(cm["cust"][:, 0].astype(float), 5)
    V0 = cm["pos"].astype(float)
    for u in np.unique(av0):
        rr_ = np.where(av0 == u)[0]
        c = V0[rr_].mean(0)
        jj = int(np.argmin(np.linalg.norm(CP0 - c, axis=1)))
        gi = allc[jj]
        if L_I0 <= gi <= L_I1 and np.linalg.norm(CP0[jj] - c) < 0.006:
            rings.append((gi - L_I0, c, float(np.linalg.norm(V0[rr_] - c, axis=1).max())))
    rings.sort(key=lambda e: e[0])
    Rc = np.array([e[1] + (P[e[0]] - P0[e[0]]) for e in rings])   # 圈心随节点平移后的位置
    sc = np.ones(n)
    for q in range(1, len(rings) - 1):
        p_, q_, r_ = Rc[q - 1], Rc[q], Rc[q + 1]
        la = np.linalg.norm(q_ - p_)
        lb = np.linalg.norm(r_ - q_)
        lc = np.linalg.norm(r_ - p_)
        ss = (la + lb + lc) / 2
        area = np.sqrt(max(ss * (ss - la) * (ss - lb) * (ss - lc), 1e-20))
        rho = la * lb * lc / (4 * max(area, 1e-20))
        k = rings[q][0]
        sc[k] = min(sc[k], float(np.clip(rho / (rings[q][2] * L_BEND_OK), L_SCALE_MIN, 1.0)))
    for _ in range(4):
        sc2 = sc.copy()
        for k in range(1, n - 1):
            sc2[k] = min(sc[k], min(sc[k - 1], sc[k + 1]) + 0.04)
        sc = sc2
    sc = np.minimum(sc, np.convolve(np.pad(sc, 2, mode="edge"), np.ones(5) / 5, mode="valid") + 0.03)
    sc[:3] = 1.0
    sc[-3:] = 1.0
    print("左：环半径缩放最小 %.2f" % sc.min())
    # 节点变换
    T0, T1 = tangents(P0), tangents(P)
    # 窗口两端过渡：固定节点之后的头几个节点原本几乎不平移、但切线已转了十几度，圈跟着转 → 与固定圈之间的面被扭翻。
    # 把「位移 + 旋转」按到固定端的距离 smoothstep 渐入（L_RAMP 个节点），路线节点同步。
    def _blend(k):
        d = min(k - 2, (n - 3) - k)
        x = float(np.clip(d / L_RAMP, 0.0, 1.0))
        return x * x * (3 - 2 * x)
    Wr = np.array([_blend(k) for k in range(n)])
    P = P0 + (P - P0) * Wr[:, None]
    T1 = tangents(P)
    Rots = [min_rot(T0[k], T1[k]) for k in range(n)]
    for k in range(n):
        if fixed[k]:
            Rots[k] = np.eye(3)
        elif Wr[k] < 1.0:
            Rots[k] = _rot_scaled(T0[k], T1[k], Wr[k])
    # 网格：按「圈」整体做刚体变换。圈的 CUSTOM0.x 与节点 a 有偏差（最多 ~0.005），按 a 在节点间插值会把同一圈的顶点
    # 分到不同节点对、圈被扭斜 → 相邻圈互相穿插翻面。所以每圈先按圈心找最近的旧节点，整圈用该节点的旋转 / 缩放，
    # 再整体平移 (新节点 − 旧节点)。
    allc = [i for i, n in enumerate(nodes) if n["m"] == "colon"]
    CP0 = np.array([P0c[i] for i in allc])
    for m in (cx.ms[11], cx.ms[12]):
        V = m["pos"].astype(float)
        N = m["nrm"].astype(float)
        T = m["tan"].astype(float)
        av = np.round(m["cust"][:, 0].astype(float), 5)
        newV, newN, newT = V.copy(), N.copy(), T.copy()
        moved = 0
        mx = 0.0
        for u in np.unique(av):
            ring = np.where(av == u)[0]
            c = V[ring].mean(0)
            jj = int(np.argmin(np.linalg.norm(CP0 - c, axis=1)))
            gi = allc[jj]
            if not (L_I0 < gi < L_I1) or np.linalg.norm(CP0[jj] - c) > 0.006:
                continue
            k = gi - L_I0
            if fixed[k]:
                continue
            R = Rots[k]
            nv = P[k] + sc[k] * ((V[ring] - P0[k]) @ R.T)
            step = np.linalg.norm(nv - V[ring], axis=1)
            if step.max() < 1e-7:
                continue
            newV[ring] = nv
            nn_ = N[ring] @ R.T
            newN[ring] = nn_ / np.linalg.norm(nn_, axis=1, keepdims=True)
            tt_ = T[ring, :3] @ R.T
            newT[ring, :3] = tt_ / np.linalg.norm(tt_, axis=1, keepdims=True)
            moved += len(ring)
            mx = max(mx, step.max())
        if moved:
            m["pos"][:] = newV.astype(np.float32)
            m["nrm"][:] = newN.astype(np.float32)
            m["tan"][:] = newT.astype(np.float32)
            m["dirty"] = True
            print("  %s: 移动 %d 个顶点（最大 %.1f mm）" % (m["name"], moved, mx * 1000))
    for k, i in enumerate(idx):
        nodes[i]["p"] = np.round(P[k], 5).tolist()
        nodes[i]["r"] = round(float(nodes[i]["r"]) * float(sc[k]), 5)


# ------------------------------------------------------------------ 右侧：高斯场
class Field:
    def __init__(self, C, D):
        self.C, self.D = C, D

    def __call__(self, Q):
        Q = np.atleast_2d(Q)
        out = np.empty_like(Q)
        for k in range(0, len(Q), 512):
            d = ((Q[k:k + 512, None] - self.C[None]) ** 2).sum(2)
            G = np.exp(-d / (2 * SIG * SIG))
            out[k:k + 512] = (G @ self.D) / (G.sum(1, keepdims=True) + EPS0)
        return out

    def jac(self, Q, h=2e-4):
        Q = np.atleast_2d(Q)
        J = np.zeros((len(Q), 3, 3))
        for a in range(3):
            e = np.zeros(3)
            e[a] = h
            J[:, :, a] = (self(Q + e) - self(Q - e)) / (2 * h)
        return J


def ramp(a):
    x = np.clip((np.asarray(a, float) - 0.93) / 0.03, 0, 1)
    return x * x * (3 - 2 * x)


def right_field(cx):
    LL = cx.line["tube_r"]
    cm = cx.ms[12]
    Pc = cm["pos"].astype(float)
    Ps = cx.si["pos"].astype(float)
    asi = cx.si["cust"][:, 0].astype(float)
    tail = asi > 0.93
    dl, _ = nn(Pc, LL)
    dls, _ = nn(Ps, LL)
    mv_c = dl < 0.07
    mv_s = tail & (dls < 0.07)
    Pm = np.vstack([Pc[mv_c], Ps[mv_s]])
    isSI = np.concatenate([np.zeros(mv_c.sum(), bool), np.ones(mv_s.sum(), bool)])
    wm = np.concatenate([np.ones(mv_c.sum()), ramp(asi[mv_s])])
    keys = np.floor(Pm / VOX).astype(int)
    _, ui = np.unique(keys, axis=0, return_index=True)
    C = Pm[ui]
    print("右：活动顶点 %d（小肠末端 %d），高斯中心 %d" % (len(Pm), mv_s.sum(), len(C)))
    lo, hi = Pm.min(0) - 0.05, Pm.max(0) + 0.05

    def box(S):
        return S[np.all((S >= lo) & (S <= hi), axis=1)]
    Pu, Po = box(cx.uterus), box(cx.ovary)
    Poth = box(Ps[~tail])
    D = np.zeros((len(C), 3))
    G = np.empty((len(Pm), len(C)), np.float32)
    for k in range(0, len(Pm), 512):
        G[k:k + 512] = np.exp(-((Pm[k:k + 512, None] - C[None]) ** 2).sum(2) / (2 * SIG * SIG))
    Gn = G / (G.sum(1, keepdims=True) + EPS0)
    Gw = Gn * wm[:, None]
    for it in range(R_NIT):
        Q = Pm + Gw @ D
        push = np.zeros_like(Q)
        cnt = np.zeros(len(Q))
        for S, need, sel in ((LL, R_TARGET, None), (Pu, 0.005, None), (Po, 0.005, None), (Poth, 0.0025, ~isSI), (Poth, 0.0018, isSI)):
            ii = np.arange(len(Q)) if sel is None else np.where(sel)[0]
            d, j = nn(Q[ii], S)
            v = Q[ii] - S[j]
            viol = d < need
            push[ii[viol]] += v[viol] / (np.linalg.norm(v[viol], axis=1, keepdims=True) + 1e-9) * (need - d[viol])[:, None]
            cnt[ii[viol]] += 1
        for ax, lim, sgn in ((2, 0.090, 1), (0, -0.092, -1), (0, 0.088, 1)):
            over = (sgn * (Q[:, ax] - lim)) > 0
            push[over, ax] -= sgn * (sgn * (Q[over, ax] - lim))
            cnt[over] += 1
        P_ = push / np.maximum(cnt, 1)[:, None]
        D += (Gw.T @ P_) / np.maximum(Gw.sum(0), 0.5)[:, None]
    return Field(C, D)


def right_apply(cx, F):
    for m, is_si in ((cx.ms[12], False), (cx.ms[11], False), (cx.si, True)):
        V = m["pos"].astype(float)
        a = m["cust"][:, 0].astype(float)
        sel = np.where(ramp(a) > 0)[0] if is_si else np.arange(len(V))
        if is_si:
            lo_, hi_ = cx.ms[12]["pos"].min(0) - 0.15, cx.ms[12]["pos"].max(0) + 0.15
            sel = sel[np.all((V[sel] >= lo_) & (V[sel] <= hi_), axis=1)]
        else:
            # 只取离右侧区域近的（其余 F ≈ 0）
            pass
        f = F(V[sel])
        wv = ramp(a[sel]) if is_si else 1.0
        f = f * (wv[:, None] if is_si else 1.0)
        moved = np.linalg.norm(f, axis=1) > 1e-6
        sel, f = sel[moved], f[moved]
        if not len(sel):
            continue
        J = F.jac(V[sel])
        if is_si:
            J = J * wv[moved][:, None, None]
        M = np.eye(3)[None] + J
        N = m["nrm"][sel].astype(float)
        T = m["tan"][sel, :3].astype(float)
        Nn = np.einsum("nij,nj->ni", np.linalg.inv(M).transpose(0, 2, 1), N)
        Nn /= np.linalg.norm(Nn, axis=1, keepdims=True)
        Tn = np.einsum("nij,nj->ni", M, T)
        Tn /= np.linalg.norm(Tn, axis=1, keepdims=True)
        m["pos"][sel] = (V[sel] + f).astype(np.float32)
        m["nrm"][sel] = Nn.astype(np.float32)
        m["tan"][sel, :3] = Tn.astype(np.float32)
        m["dirty"] = True
        print("  %s: 右场移动 %d 顶点（最大 %.1f mm）" % (m["name"], len(sel), np.linalg.norm(f, axis=1).max() * 1000))
    # 路线节点
    nodes = cx.nodes
    ids = [i for i, n in enumerate(nodes) if n["m"] == "colon" or (n["m"] == "small_intestine" and n["a"] > 0.93)]
    Pn = np.array([nodes[i]["p"] for i in ids], float)
    wn = np.array([float(ramp(nodes[i]["a"])) if nodes[i]["m"] == "small_intestine" else 1.0 for i in ids])
    fn = F(Pn) * wn[:, None]
    for i, p, f in zip(ids, Pn, fn):
        if np.linalg.norm(f) > 1e-6 and i not in range(L_I0, L_I1 + 1):
            nodes[i]["p"] = np.round(p + f, 5).tolist()
    g = cx.route
    ic = g["ileocecal"]
    p = np.array(ic["p"])
    Jn = F.jac(p)[0]
    n_ = np.linalg.inv(np.eye(3) + Jn).T @ np.array(ic["n"])
    ic["p"] = np.round(p + F(p)[0], 5).tolist()
    ic["n"] = np.round(n_ / np.linalg.norm(n_), 5).tolist()
    ap = g["appendix"]
    for key in ("root", "tip"):
        q = np.array(ap[key])
        ap[key] = np.round(q + F(q)[0], 5).tolist()
    ap["path"] = [np.round(np.array(q) + F(np.array(q))[0], 5).tolist() for q in ap["path"]]


def main():
    check = "--check" in sys.argv
    cx = Ctx()
    if check:
        report(cx, "当前")
        return
    if "gb47" in str(cx.route.get("note", "")):
        raise SystemExit("gb47 已应用过（note 含 gb47）；要重跑请先从 /workspace/notes/wip/*.pre_gb47.* 还原")
    report(cx, "之前")
    left_reroute(cx)
    F = right_field(cx)
    right_apply(cx, F)
    cn = [n for n in cx.nodes if n["m"] == "colon"]
    Pn = np.array([n["p"] for n in cn])
    cx.route["colon_len"] = float(np.linalg.norm(np.diff(Pn, axis=0), axis=1).sum())
    cx.route["note"] = str(cx.route.get("note", "")) + " | gb47(t176u): colon rerouted off both fallopian tubes (sigmoid lifted ~30 mm, cecum/ileocecal tail pushed away, clearance to tube line >= %.1f mm)" % (CLEAR_TEST * 1000)
    write_pack(cx.raw, cx.head_end, cx.ms, PACK)
    ROUTE.write_text(json.dumps(cx.route, ensure_ascii=False, separators=(",", ":")))
    report(Ctx(), "之后")


if __name__ == "__main__":
    main()
