#!/usr/bin/env python3
"""从 0.4.46 重建前的 pack 导出经典模式小肠网格 + 中心路线。"""
from __future__ import annotations

import gzip
import json
import struct
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gb25_pack import load_pack  # noqa: E402
from gb26_rebuild_guts import SPACING, field_centerline, resample, smooth_curve  # noqa: E402
from gb26_gut_lib import adjacency, dijkstra, topo, weld  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
SRC = Path("/workspace/notes/wip/organs_mesh.pre_gb26.bin")
OUT_MESH = ROOT / "assets/organs/si_classic.bin"
OUT_ROUTE = ROOT / "assets/organs/gut_route_si_classic.json"


def classic_si_centerline(m):
    wid, wp = weld(m["pos"])
    n = len(wp)
    F, u, c, roots = topo(wid[m["idx"]], n)
    adj = adjacency(u, wp, n)
    mv = np.unique(F)
    s0 = int(mv[np.argmax(wp[mv, 1])])
    d0 = dijkstra(adj, [s0], n)
    far = int(mv[np.argmax(d0[mv])])
    d1 = dijkstra(adj, [far], n)
    s0 = int(mv[np.argmax(d1[mv])])
    dA = dijkstra(adj, [s0], n)
    L = float(dA[mv].max())
    f = dA / max(L, 1e-6)
    cap0 = mv[dA[mv] < 0.004]
    cap1 = mv[dA[mv] > L - 0.004]
    f[cap0] = 0.0
    f[cap1] = 1.0
    fixed = np.concatenate([cap0, cap1])
    fv = f[fixed].copy()
    src = np.concatenate([u[:, 0], u[:, 1]])
    dst = np.concatenate([u[:, 1], u[:, 0]])
    deg = np.bincount(src, minlength=n).astype(float)
    deg[deg == 0] = 1.0
    for _ in range(2500):
        f = 0.5 * f + 0.5 * np.bincount(src, weights=f[dst], minlength=n) / deg
        f[fixed] = fv
    C, R = field_centerline(wp, mv, f * L, win=0.006, step=0.003)
    C = smooth_curve(C, 10)
    C, R = resample(C, R, SPACING)
    R = np.clip(R, 0.0045, 0.014)
    return C, R, L


def segment_of(t: float) -> str:
    if t < 0.40:
        return "jejunum"
    if t < 0.96:
        return "ileum"
    return "ileocecal"


def nearest_bone_weights(C, m):
    P = m["pos"]
    B = m["bone"].astype(np.int32)
    W = m["wt"].astype(np.float32)
    step = max(1, len(P) // 4000)
    Ps, Bs, Ws = P[::step], B[::step], W[::step]
    out_b, out_w = [], []
    for p in C:
        j = int(np.linalg.norm(Ps - p, axis=1).argmin())
        out_b.append([int(x) for x in Bs[j]])
        out_w.append([float(x) for x in Ws[j]])
    return out_b, out_w


def write_single_mesh_pack(src_path: Path, mesh_index: int, out_path: Path) -> None:
    raw, he, ms = load_pack(src_path)
    m = ms[mesh_index]
    out = bytearray(raw[: he - 4])
    out += struct.pack("<I", 1)
    out += raw[m["rec"] : m["end"]]
    out_path.write_bytes(gzip.compress(bytes(out), compresslevel=9))


def main():
    raw, he, ms = load_pack(SRC)
    m = ms[13]
    assert "Tunntarm" in m["name"], m["name"]
    C, R, geo_L = classic_si_centerline(m)
    bones, weights = nearest_bone_weights(C, m)
    seg_len = np.linalg.norm(np.diff(C, axis=0), axis=1)
    acc = np.concatenate([[0.0], np.cumsum(seg_len)])
    total = float(acc[-1])
    nodes = []
    for i, p in enumerate(C):
        t = float(acc[i] / max(total, 1e-9))
        nodes.append(
            {
                "p": [round(float(x), 5) for x in p],
                "a": round(t, 5),
                "r": round(float(R[i]), 5),
                "m": "small_intestine",
                "seg": segment_of(t),
                "b": bones[i],
                "w": [round(float(x), 5) for x in weights[i]],
            }
        )
    OUT_ROUTE.write_text(
        json.dumps(
            {
                "version": 1,
                "note": "classic SI centreline from organs_mesh.pre_gb26.bin (pre-0.4.46 mesh13)",
                "si_len": total,
                "geodesic_len": float(geo_L),
                "nodes": nodes,
            },
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )
    write_single_mesh_pack(SRC, 13, OUT_MESH)
    print(
        "classic SI: verts %d tris %d | route %d nodes len %.3f m (geodesic %.3f) | %s %s"
        % (m["vc"], m["ic"] // 3, len(nodes), total, geo_L, OUT_MESH.name, OUT_ROUTE.name)
    )


if __name__ == "__main__":
    main()
