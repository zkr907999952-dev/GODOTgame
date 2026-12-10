#!/usr/bin/env python3
"""t144u: repair the cervix (os) junction of the outer uterus and the cavity lining.

Root cause (found with v0488 / this script's --check):
  tools/build_uterus_cavity.py zips the os hole to the 12-vertex vaginal ring with
  `zipper_equal` on *angle-sorted* loops and then picks ONE orientation for the whole
  strip from a summed "faces point into the hole" score.
  * Outer uterus (Object_6): the os loop has 88 vertices; 94 of the 100 zipper
    triangles end up wound opposite to the adjacent uterus triangles (104 edges with
    inconsistent winding, 1 non-manifold edge, all within 6 mm of the os). The organ
    shader is cull_disabled and darkens / flips the normal of back faces, so the
    whole cervical cuff renders as dark, wrongly lit patches = "broken" cervix.
  * Cavity lining (UterusCavity): the inward shrink collapses the os hole into
    several tiny loops (4 / 4 / 13 / 1 vertices, radius 1-1.8 mm); the zipper
    is built from 15 vertices that are not on any boundary loop -> holes and
    crossing triangles (torn lining at the os).

Repair (indices only; vertex arrays untouched, so skin weights / CUSTOM / UVs stay):
  * delete the old zipper triangles (they are the ones touching the 12 appended ring
    vertices at the end of each mesh);
  * cavity only: also delete the collapsed lining faces around the os (radius <
    CAV_CUT_R from the cervical axis, axial window) until one clean loop is left;
  * re-zip the os loop to the ring in *topological* order, aligned by angle and
    stepped by normalised arc length, and wind every triangle so it uses each loop
    edge opposite to its neighbouring mesh triangle (consistent manifold winding).

Idempotent: always works from the current pack (zipper = triangles touching the last
RING_N vertices). Run:  python3 tools/gb44_cervix_rezip.py   (--check = report only)
"""
from __future__ import annotations

import importlib.util
import json
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
_spec = importlib.util.spec_from_file_location("buc", ROOT / "tools/build_uterus_cavity.py")
buc = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(buc)

PACK = ROOT / "assets/organs/organs_mesh.bin"
META = ROOT / "assets/organs/organs_meta.json"
RING_N = 12
NEAR = 0.015            # report radius around the os
CAV_CUT_R = (0.0030, 0.0036, 0.0042, 0.0048)   # tried in order until the lining has one os loop
CAV_CUT_S = (-0.006, 0.003)


def weld(P):
    key, w = {}, np.zeros(len(P), dtype=np.int64)
    for i, p in enumerate(np.round(P / 2e-5).astype(np.int64)):
        w[i] = key.setdefault(tuple(p), len(key))
    return w


def topo_stats(P, T, osc):
    w = weld(P)
    E = defaultdict(list)
    for ti, (a, b, c) in enumerate(T):
        for u, v in ((a, b), (b, c), (c, a)):
            E[(min(w[u], w[v]), max(w[u], w[v]))].append(1 if w[u] < w[v] else -1)
    wpos = {w[i]: P[i] for i in range(len(P))}
    out = dict(boundary=0, wind=0, nonman=0, boundary_near=0, wind_near=0, nonman_near=0, degenerate=0)
    for e, l in E.items():
        near = np.linalg.norm((wpos[e[0]] + wpos[e[1]]) * 0.5 - osc) < NEAR
        k = "boundary" if len(l) == 1 else ("nonman" if len(l) > 2 else ("wind" if l[0] == l[1] else None))
        if k:
            out[k] += 1
            if near:
                out[k + "_near"] += 1
    f = P[T]
    out["degenerate"] = int((np.linalg.norm(np.cross(f[:, 1] - f[:, 0], f[:, 2] - f[:, 0]), axis=1) < 1e-12).sum())
    return out


def directed_edges(T):
    d = {}
    for a, b, c in T:
        for u, v in ((a, b), (b, c), (c, a)):
            d[(int(u), int(v))] = True
    return d


def loop_param(P, L):
    seg = np.linalg.norm(P[np.roll(L, -1)] - P[L], axis=1)
    cum = np.concatenate([[0.0], np.cumsum(seg)[:-1]])
    return cum / max(seg.sum(), 1e-12)


def rezip(P, T_keep, loop, ring, osc, ax):
    """Zip `loop` (boundary of T_keep) to `ring` (free loop) with consistent winding."""
    de = directed_edges(T_keep)
    L = list(loop)
    # orient the loop so that mesh triangles contain (L[i] -> L[i+1]); zipper tris then use (L[i+1] -> L[i])
    fwd = sum(1 for i in range(len(L)) if (L[i], L[(i + 1) % len(L)]) in de)
    if fwd < len(L) / 2:
        L = L[::-1]
    L = np.array(L, dtype=np.int64)
    # ring in the same rotational sense around the axis as the loop
    def ang(idx):
        r = P[idx] - osc
        r = r - np.outer(r @ ax, ax)
        ref = np.array([1.0, 0.0, 0.0]) - ax * ax[0]
        ref /= np.linalg.norm(ref)
        y = np.cross(ax, ref)
        return np.arctan2(r @ y, r @ ref)
    la = np.unwrap(ang(L))
    sense = np.sign(la[-1] - la[0]) or 1.0
    R = np.array(ring, dtype=np.int64)
    ra = ang(R)
    order = np.argsort(ra * sense)
    R = R[order]
    # start the ring at the vertex angle-closest to L[0]
    a0 = ang(L[:1])[0]
    d = np.abs(np.angle(np.exp(1j * (ang(R) - a0))))
    R = np.roll(R, -int(np.argmin(d)))
    tl, tr = loop_param(P, L), loop_param(P, R)
    na, nb = len(L), len(R)
    i = j = 0
    tris = []
    while i < na or j < nb:
        fa = tl[i + 1] if i + 1 < na else 1.0
        fb = tr[j + 1] if j + 1 < nb else 1.0
        if i < na and (j >= nb or fa <= fb):
            a1, a2, b1 = L[i], L[(i + 1) % na], R[j % nb]
            tris.append((a2, a1, b1))          # loop edge reversed vs the mesh
            i += 1
        else:
            b1, b2, a1 = R[j % nb], R[(j + 1) % nb], L[i % na]
            tris.append((a1, b1, b2))
            j += 1
    tris = np.array(tris, dtype=np.int64)
    # ring-side edges must be traversed consistently with the loop-side ones: check one ring tri
    # (b1 -> b2 with the same sense as a2 -> a1 when both loops turn the same way)
    return tris


def boundary_loops_near(T, P, osc, lim=0.008):
    out = []
    for L in buc.boundary_loops(T.reshape(-1)):
        if len(L) >= 3 and np.linalg.norm(P[L].mean(0) - osc) < lim:
            out.append(L)
    return out


def ring_indices(m, ring_pos):
    """Vertices of m that sit exactly on the vaginal os ring (copied ring verts)."""
    P = m["pos"].astype(np.float64)
    out = []
    for q in ring_pos:
        d = np.linalg.norm(P - q, axis=1)
        out.append(int(np.argmin(d)))
        if d.min() > 1e-6:
            raise SystemExit(f"{m['name']}: os ring vertex not found")
    return out


def fix_mesh(m, osc, ax, is_cavity, ring):
    P = m["pos"].astype(np.float64)
    T = m["idx"].reshape(-1, 3).astype(np.int64)
    rs = set(ring)
    zip_mask = np.array([any(int(v) in rs for v in t) for t in T])
    T0 = T[~zip_mask]
    cuts = CAV_CUT_R if is_cavity else (0.0,)
    for cr in cuts:
        Tk = T0
        if cr > 0.0:
            f = P[Tk]
            r = f - osc
            s = r @ ax
            rad = np.linalg.norm(r - s[..., None] * ax, axis=2)
            bad = ((rad < cr) & (s > CAV_CUT_S[0]) & (s < CAV_CUT_S[1])).any(1)
            Tk = Tk[~bad]
        loops = boundary_loops_near(Tk, P, osc)
        if len(loops) == 1:
            break
    if len(loops) != 1:
        raise SystemExit(f"{m['name']}: expected one os loop, got {[len(L) for L in loops]}")
    loop = loops[0]
    zt = rezip(P, Tk, loop, ring, osc, ax)
    Tn = np.concatenate([Tk, zt])
    # final orientation pass: flip any zipper triangle whose winding disagrees with a neighbour
    for _ in range(3):
        de = directed_edges(Tn[: len(Tk)])
        changed = 0
        for k in range(len(Tk), len(Tn)):
            a, b, c = Tn[k]
            agree = sum(1 for u, v in ((a, b), (b, c), (c, a)) if (int(u), int(v)) in de)
            opp = sum(1 for u, v in ((a, b), (b, c), (c, a)) if (int(v), int(u)) in de)
            if agree > opp:
                Tn[k] = (a, c, b)
                changed += 1
            for u, v in ((Tn[k][0], Tn[k][1]), (Tn[k][1], Tn[k][2]), (Tn[k][2], Tn[k][0])):
                de[(int(u), int(v))] = True
        if changed == 0:
            break
    # Godot front face = clockwise seen from the camera = OPPOSITE to the right-hand cross (HANDOFF §7.8).
    # Every organ mesh has rh-cross opposite its vertex normals; the lining was built the other way round
    # (6559 / 6626 faces), i.e. seen from the lumen it is a BACK face: shader darkens it ×0.55 and the engine
    # flips its normal (lit from behind). Flip the whole mesh when most faces agree with their normals.
    f = P[Tn]
    cr = np.cross(f[:, 1] - f[:, 0], f[:, 2] - f[:, 0])
    nn = m["nrm"].astype(np.float64)[Tn].sum(1)
    agree = int((np.einsum("ij,ij->i", cr, nn) > 0).sum())
    flipped = agree > len(Tn) // 2
    if flipped:
        Tn = Tn[:, [0, 2, 1]]
    # ring vertices are only used by the cuff: normals from the cuff faces (Godot convention n = -rh-cross)
    f = P[Tn]
    cr = np.cross(f[:, 1] - f[:, 0], f[:, 2] - f[:, 0])
    acc = np.zeros_like(P)
    for k in range(3):
        np.add.at(acc, Tn[:, k], -cr)
    nrm = m["nrm"].copy()
    for v in ring:
        ln = np.linalg.norm(acc[v])
        if ln > 1e-14:
            nrm[v] = (acc[v] / ln).astype(np.float32)
    m["nrm"] = nrm
    tan = m["tan"].copy()
    tan[ring] = buc.recompute_tangents(nrm[ring].astype(np.float32))
    m["tan"] = tan
    m["idx"] = Tn.reshape(-1).astype(np.uint32)
    print(f"{m['name']}: whole-mesh winding flipped={flipped} (faces agreeing with normals before: {agree}/{len(Tn)})")
    return len(T) - int(zip_mask.sum()) - len(Tk), len(loop), len(zt)


def main():
    check = "--check" in sys.argv
    meta = json.loads(META.read_text())
    osc = np.array(meta["uterus_cavity"]["os_center"], dtype=np.float64)
    ver, bones, meshes = buc.load_pack(PACK)
    by = {m["name"]: m for m in meshes}
    ut = by["Object_6"]
    cav = by["UterusCavity"]
    # cervical axis: os centre -> cavity centre (same idea as build_uterus_cavity)
    c_mid = cav["pos"].mean(0)
    ax = (c_mid - osc) / np.linalg.norm(c_mid - osc)
    for m in (ut, cav):
        print(m["name"], "before", topo_stats(m["pos"], m["idx"].reshape(-1, 3), osc))
    if check:
        return
    # os ring = the RING_N vertices appended last to the outer uterus (copies of the vaginal os ring);
    # in the lining the same positions sit right after the shrunk copy (horn cuff verts follow them)
    ring_pos = ut["pos"][len(ut["pos"]) - RING_N:].astype(np.float64)
    rr = ring_pos - osc
    rad = np.linalg.norm(rr - np.outer(rr @ ax, ax), axis=1)
    if rad.max() > 0.008:
        raise SystemExit(f"uterus tail verts are not the os ring (radius {rad.max():.4f})")
    for m, isc in ((ut, False), (cav, True)):
        removed, nl, nz = fix_mesh(m, osc, ax, isc, ring_indices(m, ring_pos))
        print(f"{m['name']}: removed {removed} collapsed faces, os loop {nl} verts, {nz} zipper tris")
        print(m["name"], "after ", topo_stats(m["pos"], m["idx"].reshape(-1, 3), osc))
    meta["uterus_cavity"]["tris"] = int(cav["idx"].size // 3)
    meta["uterus_cavity"]["cervix_rezip"] = "gb44"
    buc.write_pack(PACK, ver, bones, meshes)
    META.write_text(json.dumps(meta, indent=1) + "\n")


if __name__ == "__main__":
    main()
