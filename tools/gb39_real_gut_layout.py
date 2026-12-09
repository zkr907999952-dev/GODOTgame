#!/usr/bin/env python3
"""t126u/t127u：真实布局消化道重排（胃更低更靠内 + 十二指肠紧凑 C 环 + 小肠单层薄片）。

整条生成链一次跑完，输入固定取 git 里 gb38 之前的资源（BASE_REV = 02cce7e，t111u），保证可重跑、结果确定：
  1. 胃 + 食管：gb39_stomach_medial（以贲门为支点均匀缩放 0.96、胃底 / 胃体向后转 22°、绕 z 转 -2°、平移 (-10, -8, +4) mm），食管腹段沿程平滑接到新贲门。
  2. 十二指肠：新的紧凑 C 环（DUO 控制点）：幽门 → 球部向后向右 → 降部沿脊柱右侧下行 → 水平部在胃下方经脊柱前方
     向左横过中线 → 升部上到胃体下方左侧的十二指肠空肠曲；整体在小肠片后方（腹膜后，z≈0.045–0.06）。
  3. 空肠 + 回肠：gb36 的绳索压实，但掩膜换成「蛋形冠状轮廓 × 前凸薄壳」：前表面 z_front(r) 贴前腹壁内侧，
     后表面 = 前表面 − THICK，肠袢只铺成一层薄片（不再是 7 cm 深的一大团）。胃也当障碍物。
  4. gb38（回盲部 / 盲肠 / 阑尾）在新小肠上重新跑（E0_RING 按新环数自动算）。
  5. 经典小肠（si_classic.bin + gut_route_si_classic.json，胃是两种布局共用的）：起点 6 cm 内平滑跟到新幽门，其余不动。
  6. gb37 接缝法线平滑。
用法： python3 tools/gb39_real_gut_layout.py        （覆盖 assets/organs/ 下 organs_mesh.bin / gut_route.json / si_classic.bin / gut_route_si_classic.json）
之后跑：v0468 / v0470 / v0475_real_gut_layout / v0456 / v0466 / v0461 / v0446 / v0448 / v0469 / v0472 / v0473。
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gb25_pack import load_pack, write_pack  # noqa: E402
import gb26_rebuild_guts as g  # noqa: E402
import gb39_stomach_medial as st  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OUT = Path(os.environ.get("GB39_OUT", str(ROOT / "assets/organs")))   # 试参数时可指到别的目录
BASE_REV = os.environ.get("GB39_BASE_REV", "02cce7e")

# ---- 十二指肠 C 环（未缩放坐标：x 负 = 人体右侧，y 向上，z 向前）；DUO[0] 由新幽门末端决定
DUO_REST = np.array([
    [-0.0185, 1.1535, 0.0760],   # 球部：从幽门（胃窦在前）向后向右
    [-0.0260, 1.1470, 0.0640],   # 上曲
    [-0.0330, 1.1370, 0.0540],
    [-0.0380, 1.1200, 0.0470],   # 降部（脊柱右侧）
    [-0.0385, 1.1060, 0.0465],
    [-0.0345, 1.0940, 0.0480],   # 下曲
    [-0.0230, 1.0880, 0.0500],   # 水平部（脊柱 / 主动脉前方，向左横过中线）
    [-0.0080, 1.0860, 0.0520],
    [0.0070, 1.0890, 0.0520],    # 升部
    [0.0170, 1.0980, 0.0520],
    [0.0215, 1.1100, 0.0550],    # 十二指肠空肠曲（胃体下方、中线左侧）
])

# ---- 小肠薄片掩膜（给 gb36 的 coronal_r 用的参数 + 新的前后两面）
SHEET = dict(XC=-0.003, YC=1.048, Y_TOP=1.114, Y_BOT=0.978, W_TOP=0.064, W_BOT=0.046)
Z_FRONT = float(os.environ.get("SHEET_ZF", "0.1045"))   # 中央前表面（前腹壁内侧）
DOME = float(os.environ.get("SHEET_DOME", "0.012"))     # 边缘比中央后退
THICK = float(os.environ.get("SHEET_THICK", "0.036"))   # 薄片厚度（管外缘到管外缘）
SI_R = float(os.environ.get("SI_R", "0.0062"))
LC = float(os.environ.get("LC", "1.80"))
SEED = int(os.environ.get("GB39_SEED", "2"))
CLASSIC_BEND = 0.06   # 经典小肠起点跟随段长度（米）


def log(*a):
    print(*a, flush=True)


def git_bytes(rev, rel):
    return subprocess.check_output(["git", "show", "%s:%s" % (rev, rel)], cwd=ROOT)


# ------------------------------------------------------------------ 1. 胃 / 食管
def step_stomach(ms, route):
    em = st.transform_pack(ms, route)
    st.transform_route(route, em)
    sn = [n for n in route["nodes"] if n.get("m") == "stomach"]
    log("stomach: cardia %s  pylorus %s" % (np.round(sn[0]["p"], 4), np.round(sn[-1]["p"], 4)))
    return np.array(sn[-1]["p"]), np.array(sn[-1]["p"]) - np.array(sn[-3]["p"])


# ------------------------------------------------------------------ 2/3. 十二指肠 + 小肠薄片
def setup_sheet(a):
    for k, v in SHEET.items():
        setattr(a, k, v)

    def z_front(r):
        rr = np.clip(r, 0.0, 1.0)
        return Z_FRONT - DOME * rr ** 2

    def project(P, pad):
        P = P.copy()
        for _ in range(3):
            r = a.coronal_r(P, pad)
            o = r > 1.0
            if not o.any():
                break
            P[o, 0] = a.XC + (P[o, 0] - a.XC) / r[o]
            P[o, 1] = a.YC + (P[o, 1] - a.YC) / r[o]
        r = a.coronal_r(P, pad)
        zf = z_front(r) - pad
        zb = z_front(r) - THICK + pad
        P[:, 2] = np.clip(P[:, 2], zb, np.maximum(zf, zb))
        return P

    a.project = project
    a.z_front = z_front
    # gb36.compact 的吸引点 z = ZB + 0.022 → 放到薄片中层
    a.ZB = Z_FRONT - THICK * 0.5 - 0.022


# 回肠最后 4 cm 固定成 BASE_REV 旧真实小肠的末段（IC 前 40/30/20/10 mm 处的路线点）：
# gb38 的回盲部尾巴规划（TAIL_* / VALVE_* 常量）是按这一段调的，末段一样它才稳定。
TAIL_BACK = (0.040, 0.030, 0.020, 0.010)


def old_tail_points(route):
    P = np.array([n["p"] for n in route["nodes"] if n.get("m") == "small_intestine"], dtype=float)
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    out = []
    for back in TAIL_BACK:
        t = s[-1] - back
        out.append([np.interp(t, s, P[:, k]) for k in range(3)])
    return np.array(out)


def compact_fixed_tail(a, m, Pc, Cc, Rc, ob, duo, s0, iters, tail):
    """gb36_si_arch.compact 的副本，只多了：IC 前的控制点固定为 tail（旧末段），掩膜对末 12 点放宽照旧。"""
    R, H, GAP, NEED, THMAX, CTR = m.R, m.H, m.GAP, m.NEED, m.THMAX, m.CTR
    nt = len(tail)
    C = np.vstack([Pc.copy(), m.scale(tail, s0), m.scale(m.IC, s0)[None]])
    n = len(C)
    fixed = np.zeros(n, bool)
    fixed[:2] = True
    fixed[-(nt + 1):] = True
    inv = (~fixed).astype(float)[:, None]
    idx = np.arange(n)
    far = np.abs(idx[:, None] - idx[None]) >= 3
    dmin2 = 2 * H * np.cos(THMAX / 2)
    tdir = duo[-1] - duo[-4]
    tdir /= np.linalg.norm(tdir)
    sh = int(iters * 0.6)
    attract = np.array([a.XC, a.YC + 0.012, a.ZB + 0.022])
    for it in range(iters):
        s = s0 + (1 - s0) * min(1, it / sh)
        Ccs, obs, duos = m.scale(Cc, s), m.scale(ob, s), m.scale(duo, s)
        Rcs = Rc * s
        C[0] = duos[-1]
        C[1] = duos[-1] + tdir * H
        C[-(nt + 1):-1] = m.scale(tail, s)
        C[-1] = m.scale(m.IC, s)
        D = C[:, None] - C[None]
        dd = np.sqrt((D ** 2).sum(-1)) + np.eye(n)
        ii, jj = np.nonzero(np.triu(far & (dd < NEED), 1))
        if len(ii):
            dv = D[ii, jj] / dd[ii, jj][:, None]
            pen = (NEED - dd[ii, jj])[:, None] * 0.5
            wi = inv[ii]
            wj = inv[jj]
            tot = np.maximum(wi + wj, 1e-9)
            np.add.at(C, ii, dv * pen * wi / tot)
            np.add.at(C, jj, -dv * pen * wj / tot)
        Dd = C[:, None] - duos[None, :-5]
        ddd = np.sqrt((Dd ** 2).sum(-1))
        jd = ddd.argmin(1)
        dmd = ddd[idx, jd]
        b = np.nonzero((dmd < NEED) & ~fixed & (idx > 5))[0]
        if len(b):
            C[b] += Dd[b, jd[b]] / dmd[b][:, None] * (NEED - dmd[b])[:, None]
        Dc = C[:, None] - Ccs[None]
        dc = np.sqrt((Dc ** 2).sum(-1)) - Rcs[None]
        j = dc.argmin(1)
        dm = dc[idx, j]
        b = np.nonzero((dm < R + GAP * 2.5) & ~fixed & (idx < n - 4))[0]
        if len(b):
            dv = Dc[b, j[b]]
            dv /= np.linalg.norm(dv, axis=1, keepdims=True)
            C[b] += dv * (R + GAP * 2.5 - dm[b])[:, None]
        Do = C[:, None] - obs[None]
        do = np.sqrt((Do ** 2).sum(-1))
        jo = do.argmin(1)
        dmo = do[idx, jo]
        b = np.nonzero((dmo < R + 0.0025) & ~fixed)[0]
        if len(b):
            C[b] += Do[b, jo[b]] / dmo[b][:, None] * (R + 0.0025 - dmo[b])[:, None]
        Cu = CTR + (C - CTR) / s
        Pj = a.project(Cu, R / s)
        free = ~fixed & (idx < n - 12)
        Cu[free] = Pj[free]
        C = np.where(fixed[:, None], C, CTR + (Cu - CTR) * s)
        if it < iters * 0.9:
            tg = CTR + (attract - CTR) * s
            dv = tg - C
            dl = np.linalg.norm(dv, axis=1, keepdims=True) + 1e-9
            C += inv * dv / dl * a.PULL
        for _ in range(3):
            e0 = C[:-2]
            e2 = C[2:]
            e = e2 - e0
            el = np.linalg.norm(e, axis=1)
            bad = el < dmin2
            if bad.any():
                corr = (e / np.maximum(el, 1e-9)[:, None]) * ((dmin2 - el) * 0.5 * bad)[:, None]
                wa = inv[:-2]
                wc = inv[2:]
                tot = np.maximum(wa + wc, 1e-9)
                C[:-2] -= corr * wa / tot * 2
                C[2:] += corr * wc / tot * 2
            e = C[1:] - C[:-1]
            el = np.linalg.norm(e, axis=1)
            tgt = np.full(len(el), H)
            tgt[-nt:] = el[-nt:]
            tgt[-(nt + 1)] = np.clip(el[-(nt + 1)], H * 0.5, H)
            corr = e / np.maximum(el, 1e-9)[:, None] * (el - tgt)[:, None] * 0.5
            wa = inv[:-1]
            wb = inv[1:]
            tot = np.maximum(wa + wb, 1e-9)
            C[:-1] += corr * wa / tot * 2
            C[1:] -= corr * wb / tot * 2
    return C


def step_si(ms, route, pyl_p, pyl_t):
    os.environ["SI_R"] = str(SI_R)
    import gb32_si_natural as m
    import gb36_si_arch as a
    m.R = SI_R
    m.NEED = 2 * SI_R + m.GAP
    setup_sheet(a)
    t = pyl_t / np.linalg.norm(pyl_t)
    duo_ctrl = np.vstack([pyl_p, pyl_p + t * 0.004, DUO_REST])
    m.DUO = duo_ctrl
    Cc, Rc = g.colon_centerline(ms)
    obst = [mm["pos"][::3] for mm in ms if mm["group"] != 0]
    sto = next(mm for mm in ms if mm["name"] == "Stomach")
    obst.append(sto["pos"][: len(sto["pos"]) // 2][::4])
    ob = np.concatenate(obst).astype(float)
    ob = ob[:: max(1, len(ob) // 1800)]
    d = g.catmull(duo_ctrl, 10)
    d, _ = g.resample(d, np.full(len(d), SI_R), g.SPACING)
    duo = d
    rng = np.random.default_rng(SEED)
    Pc, ok = a.saw(rng, LC, Cc, Rc, ob, duo, m.S0)
    log("saw", ok, len(Pc))
    Cctl = compact_fixed_tail(a, m, Pc, Cc, Rc, ob, duo, m.S0, m.ITERS, old_tail_points(route))
    C = m.finalize(Cctl, duo, Cc, Rc)
    nd = len(duo) - 1
    m.report(C, nd, Cc, Rc, "chain")
    Cs2, _ = g.resample(C, np.full(len(C), SI_R), g.SPACING)
    for _ in range(30):
        br = m.bend_radii(Cs2)
        sharp = np.where(br < SI_R * 1.05)[0]
        if len(sharp) == 0:
            break
        for i0 in sharp:
            i = i0 + 1
            if 1 <= i < len(Cs2) - 1:
                Cs2[i] = 0.5 * Cs2[i] + 0.25 * (Cs2[i - 1] + Cs2[i + 1])
        if len(sharp) > 3:
            Cs2, _ = g.resample(Cs2, np.full(len(Cs2), SI_R), g.SPACING)
    Rs2 = m.clearance_radius(Cs2, np.full(len(Cs2), SI_R), Cc, Rc)
    L2 = m.arc_len(Cs2)
    br2 = m.bend_radii(Cs2)
    log("final L=%.3f bend_min=%.1fmm r_min=%.1f r_med=%.1f" % (L2, br2.min() * 1000, Rs2.min() * 1000, np.median(Rs2) * 1000))
    sm = ms[13]
    assert sm["name"].startswith("Tunntarm")
    ref_s, ref_sb, ref_sw = sm["pos"], sm["bone"], sm["wt"]
    spos, sctr, suv, ssv, sidx, stv = g.tube(Cs2, Rs2, g.SI_SIDES, haustra=0.0, cap_start=True, uv_rep=0.04)
    Ls = float(ssv.max())
    g.fill_mesh(sm, spos, sctr, suv, ssv / Ls, sidx, ref_s, ref_sb, ref_sw, stv)
    s_si = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Cs2, axis=0), axis=1))])
    i_ic = int(np.argmin(np.linalg.norm(Cs2 - m.IC, axis=1)))
    jdj = int(np.argmin(np.linalg.norm(Cs2[: len(duo) + 10] - duo_ctrl[-1], axis=1))) + 1
    # 段名：球部 / 降部 / 水平部 / 升部按 C 环的弯曲点切
    def near(p):
        return int(np.argmin(np.linalg.norm(Cs2[: nd + 5] - p, axis=1)))
    i_d, i_h, i_a = near(DUO_REST[1]), near(DUO_REST[5]), near(DUO_REST[8])
    i_j = int(np.searchsorted(s_si, s_si[jdj - 1] + 0.4 * (s_si[i_ic] - s_si[jdj - 1])))
    names = []
    for i in range(len(Cs2)):
        if i >= i_ic:
            names.append("ileocecal")
        elif i >= i_j:
            names.append("ileum")
        elif i >= jdj - 1:
            names.append("jejunum")
        elif i >= i_a:
            names.append("duodenum_ascending")
        elif i >= i_h:
            names.append("duodenum_horizontal")
        elif i >= i_d:
            names.append("duodenum_descending")
        else:
            names.append("duodenum_bulb")
    nn = g.nearest(ref_s, Cs2)
    si_nodes = [{"p": p.round(5).tolist(), "a": round(float(s_si[i] / Ls), 5), "m": "small_intestine",
                 "seg": names[i], "r": round(float(Rs2[i]), 4),
                 "b": ref_sb[nn[i]].tolist(), "w": np.round(ref_sw[nn[i]], 4).tolist()} for i, p in enumerate(Cs2)
                if i > 0 or np.linalg.norm(p - pyl_p) > 0.0008]   # 首点与幽门末节点重合时不重复（v0446 要求步长 > 0.5 mm）
    out, done = [], False
    for n in route["nodes"]:
        if n.get("m") == "small_intestine":
            if not done:
                out.extend(si_nodes)
                done = True
            continue
        out.append(n)
    route["nodes"] = out
    route["si_len"] = Ls
    route["note"] = ("t126u gb39: stomach lower/medial, compact duodenal C loop, SI single-layer sheet "
                     "(THICK %.0f mm, R %.1f mm, LC %.2f, seed %d)" % (THICK * 1000, SI_R * 1000, LC, SEED))
    return len(Cs2)


# ------------------------------------------------------------------ 5. 经典小肠起点跟随新幽门
def step_classic(pack_in, route_in, pack_out, route_out):
    raw, he, ms = load_pack(pack_in)
    m = ms[0]
    d = json.loads(route_in.read_text())
    L = float(d.get("si_len", 1.72))
    a1 = CLASSIC_BEND / L

    def f(a):
        t = np.clip(np.asarray(a, dtype=float) / a1, 0.0, 1.0)
        return 1.0 - t * t * (3 - 2 * t)

    def move(P, a):
        P = np.asarray(P, dtype=float)
        Q = st.transform(P)
        w = f(a)
        return P + (Q - P) * w[:, None], w

    P, w = move(m["pos"], m["cust"][:, 0])
    m["pos"] = P.astype(np.float32)
    n = st.rot_partial(m["nrm"], w)
    m["nrm"] = (n / np.linalg.norm(n, axis=1, keepdims=True)).astype(np.float32)
    tt = m["tan"].astype(float)
    tt[:, :3] = st.rot_partial(tt[:, :3], w)
    m["tan"] = tt.astype(np.float32)
    m["dirty"] = True
    write_pack(raw, he, ms, pack_out)
    for nd in d["nodes"]:
        q, _ = move(np.array([nd["p"]]), np.array([nd["a"]]))
        nd["p"] = [round(float(x), 5) for x in q[0]]
    d["note"] = str(d.get("note", "")) + " | t126u gb39: first %.0f cm follow the lowered pylorus" % (CLASSIC_BEND * 100)
    route_out.write_text(json.dumps(d, ensure_ascii=False, indent=2))   # 保持原文件的缩进格式
    log("classic SI start ->", d["nodes"][0]["p"])


ILEOCECAL_LEN = 0.015   # 回肠末 1.5 cm 标成 ileocecal（回盲部）：只有 1 个节点时内窥镜 1 cm 步进可能整段跳过「回盲部」


def relabel_ileocecal(route_path):
    d = json.loads(route_path.read_text())
    idx = [i for i, n in enumerate(d["nodes"]) if n.get("m") == "small_intestine"]
    P = np.array([d["nodes"][i]["p"] for i in idx])
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    k = 0
    for j, i in enumerate(idx):
        if s[-1] - s[j] <= ILEOCECAL_LEN and d["nodes"][i]["seg"] == "ileum":
            d["nodes"][i]["seg"] = "ileocecal"
            k += 1
    route_path.write_text(json.dumps(d, ensure_ascii=False, separators=(",", ":")))
    log("ileocecal relabel: +%d nodes (last %.0f mm)" % (k, ILEOCECAL_LEN * 1000))


def main():
    tmp = Path(tempfile.mkdtemp(prefix="gb39_"))
    OUT.mkdir(parents=True, exist_ok=True)
    (tmp / "base.bin").write_bytes(git_bytes(BASE_REV, "assets/organs/organs_mesh.bin"))
    (tmp / "base.json").write_bytes(git_bytes(BASE_REV, "assets/organs/gut_route.json"))
    (tmp / "classic.bin").write_bytes(git_bytes(BASE_REV, "assets/organs/si_classic.bin"))
    (tmp / "classic.json").write_bytes(git_bytes(BASE_REV, "assets/organs/gut_route_si_classic.json"))
    raw, he, ms = load_pack(tmp / "base.bin")
    route = json.loads((tmp / "base.json").read_text())
    old_rings = (ms[13]["vc"] - 1) // 17
    pyl_p, pyl_t = step_stomach(ms, route)
    n_nodes = step_si(ms, route, pyl_p, pyl_t)
    write_pack(raw, he, ms, tmp / "si.bin")
    (tmp / "si.json").write_text(json.dumps(route, ensure_ascii=False, separators=(",", ":")))
    import gb38_cecum_ileocecal as c
    _, _, ms2 = load_pack(tmp / "si.bin")
    new_rings = (ms2[13]["vc"] - 1) // c.W_S
    c.E0_RING = new_rings - (old_rings - 692)
    log("gb38: SI rings %d (old %d) → E0_RING %d" % (new_rings, old_rings, c.E0_RING))
    rc = c.main(["gb38", str(tmp / "si.bin"), str(tmp / "si.json"),
                 str(OUT / "organs_mesh.bin"), str(OUT / "gut_route.json")])
    assert rc == 0, rc
    relabel_ileocecal(OUT / "gut_route.json")
    step_classic(tmp / "classic.bin", tmp / "classic.json",
                 OUT / "si_classic.bin", OUT / "gut_route_si_classic.json")
    subprocess.check_call([sys.executable, str(ROOT / "tools/gb37_smooth_seams.py"), str(OUT / "organs_mesh.bin")], cwd=ROOT)
    log("DONE (tmp %s)" % tmp)


if __name__ == "__main__":
    main()
