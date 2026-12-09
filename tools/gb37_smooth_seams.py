#!/usr/bin/env python3
"""t111u：消化道网格 UV 缝（管子绕一圈的首尾重复顶点）与大肠两半接口处的「分裂法线」平滑。

gb26 的 tube() 每圈多放一个重复顶点（th 含 0 和 2π）并按各自相邻面累加法线，缝上两侧只看到半边面，
真实小肠沿管一条线上有最多 25° 的法线折痕（高光里是一条纵线）；经典小肠（0.4.46 前）没有。
这里把「位置相同、同一层（胃 / 食管内层 uv.x>=50 与外层分开）、法线夹角 < 60°」的顶点法线取平均，
切线重新对法线正交化。夹角更大的（真正的折边，如胃 / 食管内外层端环）保持不动。

用法： python3 tools/gb37_smooth_seams.py [organs_mesh.bin]   （原地改写；先自行备份）
"""
import sys
from pathlib import Path
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gb25_pack import load_pack, write_pack  # noqa: E402

COS_LIM = 0.5  # 60°


def smooth_group(meshes):
    """meshes: 同一个「焊接池」里的 mesh dict 列表（如大肠两半）。返回改动的顶点数。"""
    pos = np.vstack([m['pos'] for m in meshes]).astype(np.float64)
    nrm = np.vstack([m['nrm'] for m in meshes]).astype(np.float64)
    tan = np.vstack([m['tan'] for m in meshes]).astype(np.float64)
    layer = np.concatenate([(m['uv'][:, 0] >= 50.0).astype(np.int64) for m in meshes])
    q = np.round(pos / 2e-5).astype(np.int64)
    key = np.hstack([q, layer[:, None]])
    uq, inv = np.unique(key, axis=0, return_inverse=True)
    inv = inv.ravel()
    cnt = np.bincount(inv)
    order = np.argsort(inv, kind='stable')
    start = np.searchsorted(inv[order], np.arange(len(uq)))
    changed = 0
    for g in np.where(cnt > 1)[0]:
        ids = order[start[g]:start[g] + cnt[g]]
        nn = nrm[ids]
        if (nn @ nn.T).min() < COS_LIM:
            continue
        mean = nn.sum(0)
        ln = np.linalg.norm(mean)
        if ln < 1e-9:
            continue
        mean /= ln
        nrm[ids] = mean
        for i in ids:
            t = tan[i, :3] - mean * np.dot(tan[i, :3], mean)
            lt = np.linalg.norm(t)
            if lt > 1e-9:
                tan[i, :3] = t / lt
        changed += len(ids)
    o = 0
    for m in meshes:
        n = len(m['pos'])
        m['nrm'] = nrm[o:o + n].astype(np.float32)
        m['tan'] = tan[o:o + n].astype(np.float32)
        m['dirty'] = True
        o += n
    return changed


def main():
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / 'assets/organs/organs_mesh.bin'
    raw, he, ms = load_pack(path)
    colon = [m for m in ms if m['name'].startswith('Tjocktarm')]
    pools = [colon] + [[m] for m in ms if m['name'].startswith(('Tunntarm', 'Esophagus', 'Stomach'))]
    for pool in pools:
        n = smooth_group(pool)
        print('smoothed', [m['name'] for m in pool], 'vertices:', n)
    write_pack(raw, he, ms, path)


if __name__ == '__main__':
    main()
