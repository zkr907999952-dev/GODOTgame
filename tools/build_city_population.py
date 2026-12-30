"""Bake city_population.json. Requires numpy, Pillow and scipy."""
import json
from collections import Counter

import numpy as np
from PIL import Image, ImageDraw
from scipy.spatial import cKDTree

from extract_city_lights import City, MAPS, Terrain

CATEGORIES = "office student worker police tourist nude_bikini".split()
# Districts in priority order. Later rectangles supply the street and rural defaults.
DISTRICTS = [
    ("beach", 2., [2, 3, 3, 2, 35, 55], (310, -448, 415, -96)),
    ("commercial", 1.5, [45, 12, 12, 8, 23, 0], (-925, 62, -416, 450)),
    ("industrial", .8, [10, 5, 65, 8, 12, 0], (-950, -500, -556, -267)),
    ("residential", 1.2, [25, 25, 15, 5, 30, 0], (-475, -430, -30, 144)),
    ("normal_street", 1., [25, 15, 15, 5, 40, 0], (-920, -456, 405, 410)),
    ("wilderness", .1, [3, 5, 12, 2, 73, 5], (-1800, -1500, 1300, 1600)),
]
# Half-metre pixels, covering the landmass.
ORIGIN = np.array([-1150, -550])
SIZE = (3300, 2200)


def bake_terrain():
    city, terrain = City(), Terrain()
    obstacles = Image.new("L", SIZE)
    land = Image.new("L", SIZE)
    walls, floor = ImageDraw.Draw(obstacles), ImageDraw.Draw(land)
    for name, material, points, faces, pole, primitive in city.meshes():
        triangles = points[faces]
        height = triangles[:, :, 1]
        if material == "MAT_Miami_Ground" and "Grass" not in name:
            uv = city.array(primitive["attributes"]["TEXCOORD_0"])[faces]
            terrain.add(triangles, True, uv)
            selected = triangles[(height.min(1) >= -.45) & (height.max(1) <= .6)]
            draw = floor
        elif material not in ("MAT_Trees", "MAT_Miami_Ground") and pole is None:
            # Project roofs as well as walls so enclosed interiors are blocked.
            selected = triangles[height.max(1) > .45]
            draw = walls
        else:
            continue
        for triangle in ((selected[:, :, ::2]-ORIGIN)*2).astype(int):
            draw.polygon(triangle.ravel().tolist(), fill=1)
    return terrain, np.asarray(obstacles), np.asarray(land)


def boxes(mask):
    """Merge identical horizontal runs on consecutive rows into XZ rectangles."""
    result, previous = [], {}
    for row, pixels in enumerate(mask):
        current = {}
        for left, right in np.flatnonzero(np.diff(pixels, prepend=0, append=0)).reshape(-1, 2):
            key = (left, right)
            if key in previous:
                rect = previous[key]
                rect[3] = row+1
            else:
                rect = [left, row, right, row+1]
                result.append(rect)
            current[key] = rect
        previous = current
    return (np.asarray(result)/2 + np.tile(ORIGIN, 2)).tolist()


def build():
    terrain, blocked, land = bake_terrain()
    points, axes = [], []

    def candidate(x, z, axis):
        i, j = ((np.array([x, z])-ORIGIN)*2).astype(int)
        if blocked[j-1:j+2, i-1:i+2].any():
            return
        hit = terrain.sample(x, z)
        if hit and not hit[1] and -.4 <= hit[0] <= .55:
            points.append([round(float(x), 2), round(float(hit[0]), 3), round(float(z), 2)])
            axes.append(axis)

    for axis, x, z, width in sorted(terrain.tiles):
        along = np.eye(2)[axis]
        for side in (-1, 1):
            for step in (-5, 0, 5):
                pos = [x, z] + step*along + side*(width+1.15)*along[::-1]
                candidate(*pos, axis)
    for x in range(312, 412, 10):
        for z in range(-444, -96, 10):
            candidate(x, z, 2)

    coords = np.array(points)[:, ::2]
    tree = cKDTree(coords)
    removed = set()
    for i, j in sorted(tree.query_pairs(3.5)):
        if i not in removed:
            removed.add(j)
    links = [set() for _ in points]
    parent = list(range(len(points)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    # Prefer aligned sidewalk segments. Use longer clear crossings to join fragments.
    edges = []
    for i, j in tree.query_pairs(26):
        if i in removed or j in removed:
            continue
        delta = abs(coords[i]-coords[j])
        length = np.linalg.norm(delta)
        aligned = axes[i] == axes[j] and (axes[i] == 2 or delta[1-axes[i]] < 2)
        edges.append((not aligned, length, i, j))
    for crossing, length, i, j in sorted(edges):
        a, b = root(i), root(j)
        # Also close local junctions when two streets already meet elsewhere.
        junction = axes[i] != axes[j] and min(len(links[i]), len(links[j])) <= 1
        if a == b and ((crossing and not junction) or length > 10.1 or links[i] & links[j]):
            continue
        x, z = ((np.linspace(coords[i], coords[j], int(length*3)+1)-ORIGIN)*2).astype(int).T
        if blocked[z, x].any() or not land[z, x].all():
            continue
        links[i].add(j)
        links[j].add(i)
        parent[a] = b

    sizes = Counter(root(i) for i in range(len(points)))
    retained = (i for i in range(len(points)) if sizes[root(i)] >= 4)
    ids = {i: k for k, i in enumerate(retained)}
    nodes, zones = [], []
    for name, density, weights, (x, z, u, v) in DISTRICTS:
        zones.append(dict(id=name, density=density, weights=weights,
                          polygon=[[x, z], [u, z], [u, v], [x, v]]))
    for i, index in ids.items():
        x, _, z = points[i]
        zone = next(name for name, _, _, (l, t, r, b) in DISTRICTS if l <= x <= r and t <= z <= b)
        nodes.append(dict(id=index, pos=points[i], links=sorted(ids[j] for j in links[i]), zone=zone))
    forbidden = boxes(blocked)
    data = dict(categories=CATEGORIES, zones=zones, nodes=nodes, forbidden=forbidden)
    (MAPS/"city_population.json").write_text(json.dumps(data, separators=(",", ":"))+"\n")
    print("nodes", len(ids), "links", sum(len(links[i]) for i in ids)//2,
          "components", len({root(i) for i in ids}), "forbidden", len(forbidden))
    print("zones", Counter(z["id"] for z in zones), "nodes by zone", Counter(n["zone"] for n in nodes))


if __name__ == "__main__":
    build()
