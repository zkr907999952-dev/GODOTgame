"""t126u/t127u：胃放到真实位置——更低、更靠内（不再贴左侧腹壁），幽门在中线右侧、约 L1 高度。
胃本身形状不变（gb29 生成的 J 形，t111u 的双层壁绕序），只做「均匀缩放 S + 旋转 M = Rz(PHI)·Ry(BETA) + 平移 T」，
支点 = 原贲门节点（PIVOT）。Ry 把胃体 / 胃底向后转（胃底本来就靠后，胃窦靠前），胃的左缘因此向内收而贲门仍在中线左侧；
Rz 让胃窦一侧略向下。法线 / 切线同样旋转（均匀缩放不改法线）。
食管（按沿程 along 参数，不按高度）：along ≥ A_FULL（贲门环）跟胃完全一起变换（与胃首环逐点重合）；
A0..A_FULL（腹段 + 胸段最下约 1.5 cm）的中心线换成 Hermite 曲线：从原位 C(A0) 平滑接到新贲门，
每圈顶点按「绕 z 转 φu ∘ 最小旋转对齐新切线」搬过去，管截面不变形；A0 以上（胸段 / 颈段 / 咽 / 口腔）不动。
参数由网格搜索选出（约束：贲门 x 0.8–1.7 cm（中线左侧）、与大肠净距 ≥ 2.5 mm、与侧腹壁 ≥ 20 mm、前腹壁 ≥ 20 mm、后腹壁 ≥ 25 mm、
中线 ±1.5 cm 内 z ≥ 0.038（不进脊柱）；目标：整体尽量低、幽门 x≈-1.2 cm、胃左缘尽量内收）。
下限由横结肠决定：胃大弯已经贴在横结肠上方（净距 ≈ 2.7 mm），再低就要动大肠（两种布局共用），没做。
胃 / 食管是真实 / 经典两种小肠布局**共用**的；经典小肠起点由 gb39_real_gut_layout 里的 bend_classic 跟到新幽门。
用法（库）：em = transform_pack(ms, route)；transform_route(route, em)（先 pack 再 route，route 节点要用原位置建映射）
"""
import numpy as np

PIVOT = np.array([0.01948, 1.21948, 0.06600])
S = 0.96
PHI = np.deg2rad(-2.0)
BETA = np.deg2rad(22.0)
T = np.array([-0.010, -0.008, 0.004])


def _rz(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, -s, 0.0], [s, c, 0.0], [0.0, 0.0, 1.0]])


def _ry(b):
    c, s = np.cos(b), np.sin(b)
    return np.array([[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]])


M_ROT = _rz(PHI) @ _ry(BETA)
A0, A_FULL = 0.80, 0.975


def _rot(V, ang):
    c, s = np.cos(ang), np.sin(ang)
    return np.stack([V[:, 0] * c - V[:, 1] * s, V[:, 0] * s + V[:, 1] * c, V[:, 2]], 1)


def transform(P):
    """胃的刚体 + 均匀缩放变换。"""
    P = np.asarray(P, dtype=float)
    return ((P - PIVOT) * S) @ M_ROT.T + PIVOT + T[None]


def rot_full(V):
    return np.asarray(V, dtype=float) @ M_ROT.T


def _axis_angle(Rm):
    ang = np.arccos(np.clip((np.trace(Rm) - 1) / 2, -1, 1))
    ax = np.array([Rm[2, 1] - Rm[1, 2], Rm[0, 2] - Rm[2, 0], Rm[1, 0] - Rm[0, 1]])
    return ax / max(np.linalg.norm(ax), 1e-12), ang


AX_FULL, ANG_FULL = _axis_angle(M_ROT)


def rot_partial(V, u):
    """绕整体旋转轴转 u × 总角（u 逐点）。u=1 时等于 M_ROT。"""
    V = np.asarray(V, dtype=float)
    ax = np.broadcast_to(AX_FULL, V.shape)
    return _rodrigues(V, ax, ANG_FULL * np.asarray(u, dtype=float))


def _unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def _rodrigues(V, axis, ang):
    """V (n,3) 每行绕各自 axis (n,3 单位) 转 ang (n,)。"""
    c, s = np.cos(ang)[:, None], np.sin(ang)[:, None]
    return V * c + np.cross(axis, V) * s + axis * (axis * V).sum(1, keepdims=True) * (1 - c)


class EsoMap:
    """食管沿程映射。nodes_a / nodes_p：原食管路线节点的 along 与位置（along 单调）。"""

    def __init__(self, nodes_a, nodes_p):
        self.na = np.asarray(nodes_a, dtype=float)
        self.np_ = np.asarray(nodes_p, dtype=float)
        c0, t0 = self.C(A0), self.Tg(A0)
        c1, t1 = self.C(A_FULL), self.Tg(A_FULL)
        self.P0, self.P1 = c0, transform(c1[None])[0]
        self.T0 = t0
        self.T1 = rot_full(t1[None])[0]
        self.L = float(np.linalg.norm(self.P1 - self.P0)) * 0.9

    def C(self, a):
        a = np.atleast_1d(np.asarray(a, dtype=float))
        out = np.stack([np.interp(a, self.na, self.np_[:, k]) for k in range(3)], 1)
        return out if out.shape[0] > 1 else out[0]

    def Tg(self, a):
        a = np.atleast_1d(np.asarray(a, dtype=float))
        e = 0.004
        t = _unit(np.atleast_2d(self.C(np.minimum(a + e, 1.0))) - np.atleast_2d(self.C(np.maximum(a - e, 0.0))))
        return t if t.shape[0] > 1 else t[0]

    def H(self, u):
        u = np.asarray(u, dtype=float)[:, None]
        h00 = 2 * u ** 3 - 3 * u ** 2 + 1
        h10 = u ** 3 - 2 * u ** 2 + u
        h01 = -2 * u ** 3 + 3 * u ** 2
        h11 = u ** 3 - u ** 2
        P = h00 * self.P0 + h10 * self.T0 * self.L + h01 * self.P1 + h11 * self.T1 * self.L
        d = (6 * u ** 2 - 6 * u) * self.P0 + (3 * u ** 2 - 4 * u + 1) * self.T0 * self.L \
            + (-6 * u ** 2 + 6 * u) * self.P1 + (3 * u ** 2 - 2 * u) * self.T1 * self.L
        return P, _unit(d)

    def map(self, P, along, vecs=()):
        """返回新位置与各向量（法线 / 切线）的映射。"""
        P = np.asarray(P, dtype=float)
        a = np.asarray(along, dtype=float)
        Q = P.copy()
        outs = [np.asarray(v, dtype=float).copy() for v in vecs]
        full = a >= A_FULL
        if full.any():
            Q[full] = transform(P[full])
            for o in outs:
                o[full] = rot_full(o[full])
        mid = (a > A0) & ~full
        if mid.any():
            am = a[mid]
            u = (am - A0) / (A_FULL - A0)
            C = np.atleast_2d(self.C(am))
            t = np.atleast_2d(self.Tg(am))
            Hp, Ht = self.H(u)
            sc = 1.0 + (S - 1.0) * u

            def R(V):
                V1 = rot_partial(V, u)
                tz = rot_partial(t, u)
                ax = np.cross(tz, Ht)
                sn = np.linalg.norm(ax, axis=1)
                ang2 = np.arctan2(sn, (tz * Ht).sum(1))
                ax = ax / np.maximum(sn, 1e-12)[:, None]
                return _rodrigues(V1, ax, ang2)

            Q[mid] = Hp + R(P[mid] - C) * sc[:, None]
            for o in outs:
                o[mid] = R(o[mid])
        return Q, outs


def transform_pack(ms, route):
    eso_nodes = [n for n in route["nodes"] if n.get("m") == "esophagus"]
    em = EsoMap([n["a"] for n in eso_nodes], [n["p"] for n in eso_nodes])
    for m in ms:
        if m["name"] == "Stomach":
            Q = transform(m["pos"])
            n = rot_full(m["nrm"])
            t = m["tan"].astype(float)
            t[:, :3] = rot_full(t[:, :3])
        elif m["name"] == "Esophagus":
            t = m["tan"].astype(float)
            Q, (n, t3) = em.map(m["pos"], m["cust"][:, 0], (m["nrm"], t[:, :3]))
            t[:, :3] = t3
        else:
            continue
        m["pos"] = Q.astype(np.float32)
        m["nrm"] = (n / np.linalg.norm(n, axis=1, keepdims=True)).astype(np.float32)
        m["tan"] = t.astype(np.float32)
        m["dirty"] = True
    return em


def transform_route(d, em):
    for nd in d["nodes"]:
        if nd.get("m") == "stomach":
            q = transform(np.array([nd["p"]]))
            nd["p"] = [round(float(x), 5) for x in q[0]]
            if "r" in nd:
                nd["r"] = round(float(nd["r"]) * S, 5)
        elif nd.get("m") == "esophagus":
            q, _ = em.map(np.array([nd["p"]]), np.array([nd["a"]]))
            nd["p"] = [round(float(x), 5) for x in q[0]]
