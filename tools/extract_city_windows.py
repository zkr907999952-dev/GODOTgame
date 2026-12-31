"""Project measured glass insets from the city.glb 512 px atlases onto facade quads."""
import math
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
# The fourth facade tile is used by tower 2 and the upper floors of tower 9.
TOWER_GRID = [[rect] for rect in grid(
    [(x+1.4, x+8.6) for x in np.linspace(384, 512, 13, endpoint=False)],
    [(5+i, 30+i) for i in range(0, 128, 32)],
)]
AIRPORT = [
    grid([(227, 260), (265, 278), (283, 309), (314, 349)], [(356, 396), (400, 411)]),
    *[[rect] for rect in grid([(226, 253), (259, 285), (291, 316)],
                              [(418, 445), (449, 473), (478, 508)])],
]


def facades(points, faces, uv, allow_sloped=False, paired=None):
    # Pair right triangles across their common UV diagonal, requiring a
    # wall parallelogram in world space and an affine UV map on both halves.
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
            pending[diagonal] = (dict(zip(corners, face)), lo, hi, tuple(face))
            continue
        indices, a, b, other = pending.pop(diagonal)
        if missing not in indices or max(abs(a-lo).max(), abs(b-hi).max()) > .2:
            continue
        indices.update(zip(corners, face))
        origin, right, down, opposite = points[[indices[i] for i in range(4)]]
        u, v = right-origin, down-origin
        if np.linalg.norm(right+down-origin-opposite) > .012:
            continue
        if abs(u[1]) > .01 or abs(v[1]) < .05:
            continue
        if np.linalg.norm(v[::2]) > (.35*abs(v[1]) if allow_sloped else .01):
            continue
        p, q, r = points[face]
        normal = np.cross(q-p, r-p)
        if np.linalg.norm(normal[::2]) < .05:
            continue
        if paired is not None:
            paired.update((other, tuple(face)))
        yield lo, hi, origin, u/(hi[0]-lo[0]), v/(hi[1]-lo[1]), normal/np.linalg.norm(normal)


def clip_polygon(poly, axis, edge, sign):
    clipped = []
    previous = poly[-1]
    for point in poly:
        a = sign*(previous[axis]-edge)
        b = sign*(point[axis]-edge)
        if (a < 0) != (b < 0):
            clipped.append(previous + (point-previous)*(a/(a-b)))
        if b >= 0:
            clipped.append(point)
        previous = point
    return clipped


def split_tower_panes(points, faces, uv, paired):
    # Each rejected face still has its own affine UV chart. Clip the measured
    # glass to that triangle, preserving tapered walls and mirrored strip UVs.
    for face in faces:
        if tuple(face) in paired:
            continue
        tex = uv[face]
        lo, hi = tex.min(0), tex.max(0)
        if not (lo[1] < 128 and hi[1] > 0 and np.ptp(tex, axis=0).min() > 8):
            continue
        p, q, r = points[face]
        normal = np.cross(q-p, r-p)
        length = np.linalg.norm(normal[::2])
        if length < .05 or abs(normal[1]) > .35*length:
            continue
        matrix = tex[1:]-tex[0]
        if abs(np.linalg.det(matrix)) < .1:
            continue
        axes = np.linalg.solve(matrix, np.array([q-p, r-p]))
        for [(x, y, a, b)] in TOWERS + TOWER_GRID:
            if x >= hi[0] or a <= lo[0] or y >= hi[1] or b <= lo[1]:
                continue
            w, h = np.linalg.norm(axes, axis=1)*[a-x, b-y]
            if not (.08 < w < 3 and .08 < h < 3.6):
                continue
            poly = list(tex)
            for axis, edge, sign in [(0, x, 1), (0, a, -1), (1, y, 1), (1, b, -1)]:
                poly = clip_polygon(poly, axis, edge, sign)
                if not poly:
                    break
            if len(poly) < 3:
                continue
            verts = p + (np.array(poly)-tex[0]) @ axes
            # Keep clipped pieces from the same pane on the same night switch.
            switch = p + (np.array([(x+a)/2, (y+b)/2])-tex[0]) @ axes
            if verts[:, 1].min() < .35:
                continue
            if len(poly) == 4 and (np.isclose(poly, [x, y]) | np.isclose(poly, [a, b])).all():
                u, v = axes * np.array([[a-x], [b-y]])
                panes = [np.round([*switch, w, h, *u, *v], 5).tolist()]
                yield switch, normal[::2]/length, panes
                continue
            panes = []
            for i in range(1, len(verts)-1):
                tri = verts[[0, i, i+1]]
                u, v = tri[1:]-tri[0]
                if np.linalg.norm(np.cross(u, v)) < .001:
                    continue
                panes.append(np.round([*tri.mean(0), w, h, *u, *v, 1], 5).tolist())
            if panes:
                yield switch, normal[::2]/length, panes


def windows(city):
    rng = random.Random(18302)
    result = {"commercial": [], "residential": []}
    seen = set()
    split = {}
    additions = []
    new_rng = random.Random(660)
    for name, mat, points, faces, _, primitive in city.meshes():
        if mat == "MAT_Boulevard_Havana":
            atlas = HAVANA
        elif mat == "MAT_Villas" and name.startswith("Skyscraper"):
            atlas = TOWERS + TOWER_GRID
        elif mat == "MAT_Airport" and name.startswith(("AirPort_MAT_", "Airport_Front_", "Harbor_Factory_")):
            atlas = AIRPORT
        else:
            continue
        zone = "residential" if name.startswith(("House", "BigHouse", "Apartment")) else "commercial"
        uv = city.array(primitive["attributes"]["TEXCOORD_0"])*512
        tower = name.startswith("Skyscraper")
        paired = set() if tower else None
        for lo, hi, origin, u, v, normal in facades(points, faces, uv, tower, paired):
            sloped = np.linalg.norm(v[::2])*(hi[1]-lo[1]) > .01
            horizontal = normal[::2]/np.linalg.norm(normal[::2])
            # The glTF textures repeat. Check only the tiles touched by this face.
            for i in range(math.floor(lo[0]/512), math.ceil(hi[0]/512)):
                for j in range(math.floor(lo[1]/512), math.ceil(hi[1]/512)):
                    tx, ty = i*512, j*512
                    for group_index, group in enumerate(atlas):
                        panes = []
                        for x, y, a, b in group:
                            if x+tx < lo[0] or y+ty < lo[1] or a+tx > hi[0] or b+ty > hi[1]:
                                continue
                            dx, dy = (x+a)/2+tx-lo[0], (y+b)/2+ty-lo[1]
                            center = origin + u*dx + v*dy
                            w, h = np.linalg.norm(u)*(a-x), np.linalg.norm(v)*(b-y)
                            key = tuple(center.round(2))
                            if key in seen or center[1]-abs(v[1])*(b-y)/2 < .35 or not (.08 < w < 3 and .08 < h < 3.6):
                                continue
                            seen.add(key)
                            pane = np.round([*center, w, h], 3).tolist()
                            if np.linalg.norm(v[::2])*(b-y) > .01:
                                # UV axes (in metres) keep the quad on inclined glass.
                                pane.extend(np.round([*(u*(a-x)), *(v*(b-y))], 5))
                            panes.append(pane)
                        if panes:
                            if i or j or sloped or atlas is AIRPORT or (tower and group_index >= len(TOWERS)):
                                additions.append((zone, [new_rng.getrandbits(30), *horizontal.round(5), panes]))
                            else:
                                result[zone].append([rng.getrandbits(30), *horizontal.round(5), panes])
        if paired is not None:
            for switch, normal, panes in split_tower_panes(points, faces, uv, paired):
                key = (*switch.round(1), *normal.round(1))
                if key not in split:
                    split[key] = [0, *normal.round(5), []]
                split[key][3].extend(panes)
    for zone, row in additions:
        result[zone].append(row)
    for row in split.values():
        row[0] = new_rng.getrandbits(30)
        result["commercial"].append(row)
    for zone, rows in result.items():
        lit = sum(row[0] % 100 < (58 if zone == "commercial" else 46) for row in rows)
        print(f"{zone}: {lit}/{len(rows)} windows, {sum(len(r[3]) for r in rows)} panes")
    return result
