#!/usr/bin/env python3
"""t170u：关口路线接口平滑（贲门 / 回盲部），同 gb45_pylorus_smooth 的做法，通用版。

窗口内的路线节点做双调和（最小曲率）平滑，窗口两端各固定 3 个节点（切线连续）；
各肠管网格（食管 / 胃 / 小肠 / 大肠）的顶点按自己的 CUSTOM0.x（= 路线 a）插值同一肠管节点的位移平移，
截面 / 半径 / 径向不变；窗口外位移为 0。就地改当前包与路线，确定性。
  cardia    ：食管腹段末 → 贲门 → 胃（节点按 seg 自动找）
  ileocecal ：回肠末 → 回盲部；回盲部与盲肠共用的那圈（回盲部最后 3 个节点）固定不动
用法：python3 tools/gb46_junction_smooth.py cardia|ileocecal [--check]
"""
import json
import os
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gb25_pack import load_pack, write_pack  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "assets/organs/organs_mesh.bin"
ROUTE = ROOT / "assets/organs/gut_route.json"
KIND_MESH = {"esophagus": ["Esophagus"], "stomach": ["Stomach"], "small_intestine": ["Tunntarm"], "colon": ["Tjocktarm"]}


def turn_angles(P):
    u = np.diff(P, axis=0)
    u /= np.linalg.norm(u, axis=1, keepdims=True)
    return np.degrees(np.arccos(np.clip((u[:-1] * u[1:]).sum(1), -1, 1)))


def min_curvature(P, f0, f1):
    """直接解最小二阶差分（离散最小曲率）：P[f0:f1] 可动，其余固定。线性最小二乘，一次到位（迭代法对 30+ 点收敛太慢）。"""
    n = len(P)
    nf = f1 - f0
    rows, rhs = [], []
    for i in range(1, n - 1):
        row = np.zeros(nf)
        b = np.zeros(3)
        for j, c in ((i - 1, 1.0), (i, -2.0), (i + 1, 1.0)):
            if f0 <= j < f1:
                row[j - f0] += c
            else:
                b -= c * P[j]
        rows.append(row)
        rhs.append(b)
    A = np.array(rows)
    B = np.array(rhs)
    X = np.linalg.lstsq(A, B, rcond=None)[0]
    Q = P.copy()
    Q[f0:f1] = X
    return Q


def round_corners(P, f0, f1, max_turn):
    """局部圆角：只对窗口内转角 > max_turn 的节点做小步拉普拉斯（往两邻点中点拉），反复直到都 ≤ max_turn。
    急拐被摊到相邻节点上，远处不动（全局最小曲率在两端固定切线 + 短弦时会鼓包 / 打结，不用）。"""
    Q = P.copy()
    for _ in range(20000):
        t = turn_angles(Q)            # t[k] = 节点 k+1 的转角
        idx = [k + 1 for k in range(len(t)) if t[k] > max_turn and f0 <= k + 1 < f1]
        if not idx:
            break
        for i in idx:
            Q[i] += 0.25 * (0.5 * (Q[i - 1] + Q[i + 1]) - Q[i])
            for j in (i - 1, i + 1):   # 邻点也跟一点，免得把角推给邻点
                if f0 <= j < f1:
                    Q[j] += 0.08 * (0.5 * (Q[j - 1] + Q[j + 1]) - Q[j])
    return Q


def window(nodes, which):
    segs = [n["seg"] for n in nodes]
    if which == "cardia":
        c0 = segs.index("cardia")
        return c0 - int(os.environ.get("JS_BEFORE", "15")), c0 + int(os.environ.get("JS_AFTER", "9"))   # 食管末 15 点（约 4.5 cm）+ 贲门 / 胃侧 9 点
    if which == "ileocecal":
        ic = [i for i, s in enumerate(segs) if s == "ileocecal"]
        return ic[0] - int(os.environ.get("JS_BEFORE", "25")), ic[-1] - 2   # 回肠末 25 点 → 回盲部（最后 3 点 = 与盲肠共用的环，固定）
    raise SystemExit("unknown junction " + which)


def main():
    which = sys.argv[1]
    check = "--check" in sys.argv
    d = json.loads(ROUTE.read_text())
    nodes = d["nodes"]
    f0, f1 = window(nodes, which)
    lo, hi = f0 - 3, f1 + 3
    P = np.array([n["p"] for n in nodes[lo:hi]], float)
    print("%s nodes %d..%d  before: max turn %.1f°" % (which, f0, f1 - 1, turn_angles(P).max()))
    Q = round_corners(P, 3, 3 + (f1 - f0), float(os.environ.get("JS_MAXTURN", "9")))
    # 位移乘窗口权重（两端 smoothstep 淡出到 0）→ 固定点处切线连续，不产生新折角
    nfree = f1 - f0
    u = np.zeros(len(P))
    for k in range(nfree):
        x = (k + 1) / (nfree + 1)
        e = min(x, 1 - x) / float(os.environ.get("JS_RAMP", "0.0001"))
        e = min(e, 1.0)
        u[3 + k] = e * e * (3 - 2 * e)
    Q = P + (Q - P) * u[:, None]
    R = Q   # 不再按弧长重取点（会把窗口端点附近的节点挤动、在固定点处造成新折角）
    delta = R - P
    # 两个网格在交界处共用位置（食管末环 = 胃起始环）：交界两侧的节点用同一位移，网格不裂缝
    for k in range(len(P) - 1):
        ma, mb = nodes[lo + k]["m"], nodes[lo + k + 1]["m"]
        if ma != mb and {ma, mb} == {"esophagus", "stomach"}:
            avg = 0.5 * (delta[k] + delta[k + 1])
            delta[k] = avg
            delta[k + 1] = avg
            R[k] = P[k] + avg
            R[k + 1] = P[k + 1] + avg
    print("after:  max turn %.1f°  max move %.1f mm  turns %s" % (turn_angles(R).max(), np.linalg.norm(delta, axis=1).max() * 1000, np.round(turn_angles(R), 1)))
    if check:
        return
    raw, head_end, ms = load_pack(PACK)
    for kind, prefixes in KIND_MESH.items():
        ks = [k for k in range(len(P)) if nodes[lo + k]["m"] == kind]
        if not ks or np.abs(delta[ks]).max() < 1e-7:
            continue
        an = np.array([nodes[lo + k]["a"] for k in ks])
        dn = delta[ks]
        order = np.argsort(an)
        an, dn = an[order], dn[order]
        for m in ms:
            if not any(m["name"].startswith(p) for p in prefixes):
                continue
            av = m["cust"][:, 0].astype(float)
            # 只动这段节点 along 范围内的顶点（含首末节点外侧 = 端环）；其余位移 0
            pad = 0.02
            sel = (av >= an[0] - pad) & (av <= an[-1] + pad)
            if kind == "colon":
                sel &= av <= an[-1]
            dv = np.stack([np.interp(av[sel], an, dn[:, k]) for k in range(3)], 1)
            if np.abs(dv).max() < 1e-7:
                continue
            m["pos"][sel] += dv.astype(np.float32)
            m["dirty"] = True
            print("  %s: moved %d verts (max %.1f mm)" % (m["name"], int(sel.sum()), np.linalg.norm(dv, axis=1).max() * 1000))
    for k in range(len(P)):
        nodes[lo + k]["p"] = np.round(R[k], 5).tolist()
    write_pack(raw, head_end, ms, PACK)
    ROUTE.write_text(json.dumps(d, ensure_ascii=False, separators=(",", ":")))


if __name__ == "__main__":
    main()
