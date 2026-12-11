#!/usr/bin/env python3
"""t170u：幽门 → 十二指肠球部接口平滑（就地后处理当前包与路线，不重跑 gb39 的随机压实）。

问题：gb39 的十二指肠控制点是 [幽门末端, 幽门 + 切线 4 mm, DUO_REST…]，4 mm 后就硬拐向 DUO_REST[0]，
路线在幽门 / 球部交界 3 mm 内转 25° + 16°（看起来「接得生硬」）。
做法：幽门末端（及之前）固定，球部前 N 个节点做双调和（最小曲率）平滑（两端各固定 3 点、切线连续，转角摊到 ~5 cm；最大转角 25° → 8°），
小肠网格顶点按自己的 along（CUSTOM0.x = 路线 a）插值同样的位移平移（截面形状 / 半径 / 径向不变）。
确定性、可重跑（已平滑过的再跑一遍变化很小）。
用法：python3 tools/gb45_pylorus_smooth.py [--check]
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
N_FREE = 18          # 球部前 18 个节点（约 5.4 cm）可动
ITERS = 3000


def turn_angles(P):
    u = np.diff(P, axis=0)
    u /= np.linalg.norm(u, axis=1, keepdims=True)
    c = np.clip((u[:-1] * u[1:]).sum(1), -1, 1)
    return np.degrees(np.arccos(c))


def main():
    check = "--check" in sys.argv
    d = json.loads(ROUTE.read_text())
    nodes = d["nodes"]
    i0 = next(i for i, n in enumerate(nodes) if n["m"] == "small_intestine")   # 球部第一个节点
    lo, hi = i0 - 3, i0 + N_FREE + 3
    P = np.array([n["p"] for n in nodes[lo:hi]], float)
    print("before: max turn %.1f°  %s" % (turn_angles(P).max(), np.round(turn_angles(P)[:8], 1)))
    Q = P.copy()
    free = np.arange(3, 3 + N_FREE)
    for _ in range(ITERS):   # 双调和（最小曲率）平滑：两端各固定 3 点 → 切线连续（C1），转角均匀摊开
        Q[free] = 0.5 * Q[free] + 0.5 * (-Q[free - 2] + 4 * Q[free - 1] + 4 * Q[free + 1] - Q[free + 2]) / 6.0
    # 弧长保持：按原累积弧长重新取点（避免节点挤到一起）
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Q, axis=0), axis=1))])
    s0 = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    t = s0 / s0[-1] * s[-1]
    R = np.stack([np.interp(t, s, Q[:, k]) for k in range(3)], 1)
    R[:3] = P[:3]
    R[-3:] = P[-3:]
    delta = R - P
    print("after:  max turn %.1f°  %s  max move %.1f mm" % (turn_angles(R).max(), np.round(turn_angles(R)[:8], 1), np.abs(np.linalg.norm(delta, axis=1)).max() * 1000))
    if check:
        return
    a_nodes = np.array([nodes[lo + k]["a"] if nodes[lo + k]["m"] == "small_intestine" else -1.0 for k in range(len(P))])
    for k in range(len(P)):
        nodes[lo + k]["p"] = np.round(R[k], 5).tolist()
    raw, head_end, ms = load_pack(PACK)
    sm = next(m for m in ms if m["name"].startswith("Tunntarm"))
    av = sm["cust"][:, 0].astype(float)
    sel = a_nodes >= 0
    an, dn = a_nodes[sel], delta[sel]
    a_end = an[-1]
    mv = (av >= 0.0) & (av <= a_end)
    dv = np.stack([np.interp(av[mv], an, dn[:, k], left=dn[0, k], right=0.0) for k in range(3)], 1)
    sm["pos"][mv] += dv.astype(np.float32)
    sm["dirty"] = True
    write_pack(raw, head_end, ms, PACK)
    ROUTE.write_text(json.dumps(d, ensure_ascii=False, separators=(",", ":")))
    print("moved %d SI vertices" % int(mv.sum()))


if __name__ == "__main__":
    main()
