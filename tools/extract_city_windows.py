"""Project measured glass insets from the city.glb 512 px atlases onto facade quads."""
import random

import numpy as np


def grid(xs, ys):
    return [(x, y, u, v) for x, u in xs for y, v in ys]


# Each group shares one switch. Leave frames, shutters and mullions dark.
HAVANA = [
    grid([(132, 147), (152, 167), (173, 187)], [(197, 213), (217, 232), (236, 250)]),
    grid([(131, 140), (145, 154)], [(131+i, 138+i) for i in range(0, 60, 10)]),
    grid([(262, 270), (274, 282)], [(170, 181), (184, 195), (200, 210), (214, 224)]),
    grid([(5, 19), (25, 39), (45, 59)], [(261, 313)]),
    grid([(70, 93), (100, 122)], [(261, 285), (291, 314)]),
    grid([(202, 225)], [(5, 22), (26, 43), (47, 64), (68, 85)]),
]
for x in (407, 473):
    for y in (16, 55, 93):
        HAVANA.append(grid([(x, x+7), (x+11, x+18)], [(y, y+7), (y+11, y+18)]))

TOWERS = [[rect] for rect in (
    grid([(2+i, 13+i) for i in range(0, 128, 16)], [(15+i, 29+i) for i in range(0, 128, 32)])
    + grid([(131+i, 147+i) for i in (0, 21, 42, 64, 85, 106)], [(3, 38), (45, 81), (88, 124)])
    + grid([(258+i, 275+i) for i in (0, 21, 42, 64, 85, 106)], [(4, 22), (28, 61), (66, 85), (90, 124)])
)]


def facades(points, faces, uv):
    # Pair right triangles across their common UV diagonal, requiring a
    # vertical rectangle in world space and an affine UV map on both halves.
    pending = {}
    tex = uv[faces]
    candidates = np.ptp(tex, axis=1).min(1) > 8
    for face, coords in zip(faces[candidates], tex[candidates]):
        lo, hi = coords.min(0), coords.max(0)
        bits = (coords-lo)/(hi-lo)
        if np.abs(bits-bits.round()).max() > .004:
            continue
        corners = bits.round().astype(int) @ [1, 2]
        if len(set(corners)) != 3:
            continue
        missing = 6-sum(corners)
        diagonal = tuple(sorted(face[corners != 3-missing]))
        if diagonal not in pending:
            pending[diagonal] = (dict(zip(corners, face)), lo, hi)
            continue
        indices, a, b = pending.pop(diagonal)
        if missing not in indices or max(abs(a-lo).max(), abs(b-hi).max()) > .2:
            continue
        indices.update(zip(corners, face))
        origin, right, down, opposite = points[[indices[i] for i in range(4)]]
        u, v = right-origin, down-origin
        if np.linalg.norm(right+down-origin-opposite) > .012:
            continue
        if abs(u[1]) > .01 or np.linalg.norm(v[::2]) > .01:
            continue
        p, q, r = points[face]
        normal = np.cross(q-p, r-p)
        normal[1] = 0
        if np.linalg.norm(normal) < .05:
            continue
        yield lo, hi, origin, u/(hi[0]-lo[0]), v/(hi[1]-lo[1]), normal/np.linalg.norm(normal)


def windows(city):
    rng = random.Random(18302)
    result = {"commercial": [], "residential": []}
    seen = set()
    for name, mat, points, faces, _, primitive in city.meshes():
        if mat == "MAT_Boulevard_Havana":
            atlas = HAVANA
        elif mat == "MAT_Villas" and name.startswith("Skyscraper"):
            atlas = TOWERS
        else:
            continue
        zone = "residential" if name.startswith(("House", "BigHouse", "Apartment")) else "commercial"
        uv = city.array(primitive["attributes"]["TEXCOORD_0"])*512
        for lo, hi, origin, u, v, normal in facades(points, faces, uv):
            for group in atlas:
                panes = []
                for x, y, a, b in group:
                    if x < lo[0] or y < lo[1] or a > hi[0] or b > hi[1]:
                        continue
                    center = origin + u*((x+a)/2-lo[0]) + v*((y+b)/2-lo[1])
                    w, h = np.linalg.norm(u)*(a-x), abs(v[1])*(b-y)
                    key = tuple(center.round(2))
                    if key in seen or center[1]-h/2 < .35 or not (.08 < w < 3 and .08 < h < 3.6):
                        continue
                    seen.add(key)
                    panes.append(np.round([*center, w, h], 3).tolist())
                if panes:
                    result[zone].append([rng.getrandbits(30), *normal[::2].round(5), panes])
    for zone, rows in result.items():
        lit = sum(row[0] % 100 < (58 if zone == "commercial" else 46) for row in rows)
        print(f"{zone}: {lit}/{len(rows)} windows, {sum(len(r[3]) for r in rows)} panes")
    return result
