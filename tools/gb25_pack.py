#!/usr/bin/env python3
"""organs_mesh.bin (ORGN) 读写。字段顺序与 organ_rig._parse_organ_pack 一致。"""
import gzip, struct
import numpy as np
from pathlib import Path

FIELDS = [('pos', 3, '<f4'), ('nrm', 3, '<f4'), ('tan', 4, '<f4'), ('uv', 2, '<f4'),
          ('bone', 4, 'u1'), ('wt', 4, '<f4'), ('cust', 4, '<f4')]


def load_pack(path):
    raw = Path(path).read_bytes()
    if raw[:4] != b'ORGN':
        raw = gzip.decompress(raw)
    off = 8
    nb = struct.unpack_from('<I', raw, off)[0]; off += 4
    def rstr(o):
        n = struct.unpack_from('<H', raw, o)[0]
        return raw[o + 2:o + 2 + n].decode('utf-8'), o + 2 + n
    for _ in range(nb):
        _, off = rstr(off)
    head_end = off + 4
    mc = struct.unpack_from('<I', raw, off)[0]; off += 4
    meshes = []
    for _ in range(mc):
        rec = off
        mname, off = rstr(off)
        mat, off = rstr(off)
        group = raw[off]
        off += 2 + 16
        hdr_end = off
        vc, ic = struct.unpack_from('<II', raw, off); off += 8
        d = dict(name=mname, mat=mat, group=group, vc=vc, ic=ic, rec=rec, hdr_end=hdr_end)
        for key, cnt, dt in FIELDS:
            d[key] = np.frombuffer(raw, dtype=dt, count=vc * cnt, offset=off).reshape(-1, cnt).copy()
            off += np.dtype(dt).itemsize * cnt * vc
        d['idx'] = np.frombuffer(raw, dtype='<i4', count=ic, offset=off).copy().reshape(-1, 3)
        off += ic * 4
        d['end'] = off
        meshes.append(d)
    return raw, head_end, meshes


def write_pack(raw, head_end, meshes, out_path):
    out = bytearray(raw[:head_end])
    for m in meshes:
        if not m.get('dirty'):
            out += raw[m['rec']:m['end']]
            continue
        out += raw[m['rec']:m['hdr_end']]
        out += struct.pack('<II', len(m['pos']), len(m['idx']) * 3)
        for key, cnt, dt in FIELDS:
            out += np.ascontiguousarray(m[key], dtype=dt).tobytes()
        out += np.ascontiguousarray(m['idx'], dtype='<i4').tobytes()
    Path(out_path).write_bytes(gzip.compress(bytes(out), compresslevel=9))
