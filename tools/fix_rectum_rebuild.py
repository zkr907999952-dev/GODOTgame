#!/usr/bin/env python3
"""0.4.45 重建大肠末段（乙状结肠下段→直肠→肛门）。

旧网格问题：bake 时 lift_guts_off_uterus 把该段顶点钳在子宫顶上方的 y=0.9983 平面上（压扁），
抽稀后只剩首尾两圈顶点，被拉成 9 cm 长、最大边 93 mm 的细长片。
这里把 along>=CUT 的部分删掉，沿平滑路径（子宫底上方 → 子宫后方 → 肛门）重建一根圆管。
肛门端：终点环中心与旧附着点一致 (0, 0.9045, -0.002)。
用法：python3 tools/fix_rectum_rebuild.py [pack]    （幂等：总是先删 along>=CUT 再重建）
"""
import sys
from pathlib import Path
import numpy as np
from gb25_pack import load_pack, write_pack

ROOT = Path(__file__).resolve().parents[1]
PACK = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "assets/organs/organs_mesh.bin"
COLON = "Tjocktarm_Default Material_0"
COLON2 = "Tjocktarm_Default Material_0.001"
CUT = 0.745
SIDES = 20
SPACING = 0.003
OLD_END_C = np.array([0.00174621, 0.92391135, 0.00307776])  # 旧 along>=0.88 顶点均值（organ_rig._colon_cache 用）

# 控制点 (x, y, z, 半径)。P0 在上游切口环中心之前 8 mm（运行时由切口环算出），其余固定。
FIXED = [
    (0.030, 0.999, 0.071, 0.0140),
    (0.013, 1.011, 0.050, 0.0125),
    (0.002, 1.010, 0.024, 0.0110),
    (0.000, 0.996, 0.004, 0.0100),
    (0.001, 0.960, 0.003, 0.0090),
    (0.001, 0.930, 0.002, 0.0065),
    (0.0005, 0.9045, -0.002, 0.0045),
]


def catmull(P, n=40):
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


def main():
    raw, he, ms = load_pack(PACK)
    mi = next(i for i, m in enumerate(ms) if m["name"] == COLON)
    m = ms[mi]
    P = m["pos"].astype(float); A = m["cust"][:, 0]
    # ---- 上游切口环
    ring = (A > CUT - 0.012) & (A < CUT) & (P[:, 1] < 1.2) & (np.abs(P[:, 1] - 0.998308) > 1e-4)
    ring_prev = (A > CUT - 0.032) & (A < CUT - 0.016) & (P[:, 1] < 1.2)
    # 只取主 x>0.02 的上游（排除左半结肠其他段：along 同值但位置远）
    cen = P[ring].mean(0)
    near = ring & (np.linalg.norm(P - cen, axis=1) < 0.04)
    cen = P[near].mean(0)
    r_b = float(np.median(np.linalg.norm(P[near] - cen, axis=1)))
    near_p = ring_prev & (np.linalg.norm(P - cen, axis=1) < 0.05)
    cen_p = P[near_p].mean(0)
    d = cen - cen_p
    d /= np.linalg.norm(d)
    print("cut ring center", np.round(cen, 4), "r_b %.1f mm" % (r_b * 1000), "dir", np.round(d, 2), "n", int(near.sum()))
    r_b = min(r_b, 0.0145)
    p_back = cen - d * 0.008
    ctrl = [(*p_back, r_b * 0.96), (*cen, r_b)] + FIXED
    ctrl = np.array(ctrl)
    dense = catmull(ctrl[:, :3])
    rr = catmull(np.stack([ctrl[:, 3], np.zeros(len(ctrl)), np.zeros(len(ctrl))], 1))[:, 0]
    seg = np.linalg.norm(np.diff(dense, axis=0), axis=1)
    s = np.concatenate([[0], np.cumsum(seg)])
    L = s[-1]
    n_ring = int(round(L / SPACING)) + 1
    sa = np.linspace(0, L, n_ring)
    C = np.stack([np.interp(sa, s, dense[:, k]) for k in range(3)], 1)
    R = np.interp(sa, s, rr)
    # 平滑半径（只在内部，端点不动）
    for _ in range(3):
        R[1:-1] = 0.25 * R[:-2] + 0.5 * R[1:-1] + 0.25 * R[2:]
    T = np.gradient(C, axis=0)
    T /= np.linalg.norm(T, axis=1, keepdims=True)
    # 平行移动框架
    ref = np.array([1.0, 0, 0]) if abs(T[0, 0]) < 0.9 else np.array([0, 0, 1.0])
    N = np.zeros_like(C); B = np.zeros_like(C)
    N[0] = np.cross(T[0], ref); N[0] /= np.linalg.norm(N[0]); B[0] = np.cross(T[0], N[0])
    for i in range(1, n_ring):
        v = np.cross(T[i - 1], T[i]); sn = np.linalg.norm(v)
        if sn < 1e-9:
            N[i] = N[i - 1]
        else:
            ax = v / sn; ang = np.arctan2(sn, float(np.dot(T[i - 1], T[i])))
            N[i] = N[i - 1] * np.cos(ang) + np.cross(ax, N[i - 1]) * np.sin(ang) + ax * np.dot(ax, N[i - 1]) * (1 - np.cos(ang))
        N[i] -= T[i] * np.dot(N[i], T[i]); N[i] /= np.linalg.norm(N[i]); B[i] = np.cross(T[i], N[i])
    th = np.linspace(0, 2 * np.pi, SIDES, endpoint=False)
    rad_dir = np.cos(th)[None, :, None] * N[:, None, :] + np.sin(th)[None, :, None] * B[:, None, :]   # (ring, side, 3)
    verts = C[:, None, :] + rad_dir * R[:, None, None]
    # ---- along 映射：切口 CUT → 0.88 在 y=0.945 处 → 1.0 在末端
    s_cut = float(sa[np.argmin(np.abs(sa - 0.008))])  # 环 1 (cen) 对应 s≈0.008
    low = np.where((C[:, 1] <= 0.945) & (np.arange(n_ring) > n_ring // 2))[0]
    i88 = int(low[0])
    along_ring = np.where(sa <= sa[i88], CUT + (0.88 - CUT) * np.clip((sa - 0.008) / (sa[i88] - 0.008), 0, 1),
                          0.88 + 0.12 * (sa - sa[i88]) / (sa[-1] - sa[i88]))
    # 起点（回退 8mm）along 取略小于 CUT
    along_ring[sa < 0.008] = CUT - 0.003 * (1 - sa[sa < 0.008] / 0.008)
    # ---- 保留的旧顶点
    keep_v = ~((A >= CUT) & (np.linalg.norm(P - cen, axis=1) < 1.0) & (P[:, 1] < 1.2))
    # 仅删主连通分量里的尾段：A>=CUT 的顶点全部删（左半结肠 along 到 0.3，不受影响）
    idx = m["idx"]
    tri_keep = keep_v[idx].all(axis=1)
    used = np.zeros(len(P), bool); used[idx[tri_keep].ravel()] = True
    remap = -np.ones(len(P), int); kv = np.where(used)[0]; remap[kv] = np.arange(len(kv))
    old_idx = remap[idx[tri_keep]]
    n_old = len(kv)
    # ---- 朝向：用旧管三角形判断「外向」绕序
    tri = old_idx
    sel = (A[kv][tri].mean(1) > 0.55) & (A[kv][tri].mean(1) < 0.7)
    pk = P[kv]
    ck = m["cust"][kv]
    tt = tri[sel][:2000]
    fn = np.cross(pk[tt[:, 1]] - pk[tt[:, 0]], pk[tt[:, 2]] - pk[tt[:, 0]])
    rv = ck[tt].mean(1)[:, 1:]
    sign = np.sign(np.sum(np.einsum('ij,ij->i', fn, rv) > 0) - len(tt) / 2)
    print("old winding outward sign", sign, "of", len(tt))
    # ---- 新顶点
    nv = n_ring * SIDES + 1
    npos = np.zeros((nv, 3)); ncust = np.zeros((nv, 4)); nn = np.zeros((nv, 3)); ntan = np.zeros((nv, 4))
    for i in range(n_ring):
        for j in range(SIDES):
            k = i * SIDES + j
            npos[k] = verts[i, j]
            ncust[k] = [along_ring[i], *(verts[i, j] - C[i])]
            nn[k] = rad_dir[i, j]
            ntan[k] = [*T[i], 1.0]
    apex = n_ring * SIDES
    npos[apex] = C[-1] + T[-1] * 0.001; ncust[apex] = [1.0, 0, 0, 0]; nn[apex] = T[-1]; ntan[apex] = [*T[-1], 1.0]
    ntri = []
    for i in range(n_ring - 1):
        for j in range(SIDES):
            a = i * SIDES + j; b = i * SIDES + (j + 1) % SIDES
            c = (i + 1) * SIDES + j; d2 = (i + 1) * SIDES + (j + 1) % SIDES
            ntri += [(a, c, b), (b, c, d2)]
    for j in range(SIDES):
        ntri.append(((n_ring - 1) * SIDES + j, apex, (n_ring - 1) * SIDES + (j + 1) % SIDES))
    ntri = np.array(ntri)
    # 判定新绕序：第 5 环侧面三角
    k0 = 5 * (SIDES * 2)
    t0 = ntri[k0]
    fn0 = np.cross(npos[t0[1]] - npos[t0[0]], npos[t0[2]] - npos[t0[0]])
    out0 = np.dot(fn0, nn[t0[0]])
    if (out0 > 0) != (sign > 0):
        ntri = ntri[:, ::-1]
    ntri = ntri + n_old
    # ---- 蒙皮 / UV：沿用上游
    ref_v = kv[(A[kv] > CUT - 0.03) & (np.linalg.norm(P[kv] - cen, axis=1) < 0.04)]
    uv0 = np.median(m["uv"][ref_v], axis=0)
    new = dict(m)
    new["pos"] = np.vstack([m["pos"][kv], npos]).astype(np.float32)
    new["nrm"] = np.vstack([m["nrm"][kv], nn]).astype(np.float32)
    new["tan"] = np.vstack([m["tan"][kv], ntan]).astype(np.float32)
    new["uv"] = np.vstack([m["uv"][kv], np.tile(uv0, (nv, 1))]).astype(np.float32)
    new["bone"] = np.vstack([m["bone"][kv], np.tile(np.array([0, 1, 2, 3], np.uint8), (nv, 1))])
    new["wt"] = np.vstack([m["wt"][kv], np.tile(np.array([1.0, 0, 0, 0], np.float32), (nv, 1))]).astype(np.float32)
    new["cust"] = np.vstack([m["cust"][kv], ncust]).astype(np.float32)
    new["idx"] = np.vstack([old_idx, ntri]).astype(np.int32)
    new["dirty"] = True
    ms[mi] = new
    # ---- 报告
    Pn = new["pos"].astype(float); An = new["cust"][:, 0]
    e = An >= 0.88
    print("new end_c", np.round(Pn[e].mean(0), 5), "old", OLD_END_C, "diff mm %.2f" % (np.linalg.norm(Pn[e].mean(0) - OLD_END_C) * 1000))
    print("rings", n_ring, "path len %.1f mm" % (L * 1000), "verts", len(Pn), "tris", len(new["idx"]))
    # ---- mesh 12：删掉长边碎片三角
    mj = next(i for i, x in enumerate(ms) if x["name"] == COLON2)
    m2 = ms[mj]; p2 = m2["pos"]; i2 = m2["idx"]
    Lm = np.maximum.reduce([np.linalg.norm(p2[i2[:, a]] - p2[i2[:, b]], axis=1) for a, b in ((0, 1), (1, 2), (2, 0))])
    bad = Lm > 0.02
    print("mesh12 drop long tris", int(bad.sum()))
    if bad.any():
        k = i2[~bad]
        u = np.zeros(len(p2), bool); u[k.ravel()] = True
        rm = -np.ones(len(p2), int); kk = np.where(u)[0]; rm[kk] = np.arange(len(kk))
        n2 = dict(m2)
        for key in ("pos", "nrm", "tan", "uv", "bone", "wt", "cust"):
            n2[key] = m2[key][kk]
        n2["idx"] = rm[k].astype(np.int32)
        n2["dirty"] = True
        ms[mj] = n2
    write_pack(raw, he, ms, PACK)
    print("wrote", PACK)


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    main()
