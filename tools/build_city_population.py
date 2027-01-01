"""Bake the pedestrian graph. Requires NumPy, SciPy, Pillow, Shapely 2 and libzstd."""

import ctypes
import json
import struct
from collections import Counter
from pathlib import Path

import numpy as np
import shapely as sh
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as nd
from scipy.spatial import cKDTree
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components, dijkstra
from extract_city_lights import City, MAPS

CATEGORIES = "office student worker police tourist nude_bikini".split()
DISTRICTS = [
    ("beach", 2.0, [2, 3, 3, 2, 35, 55]),
    ("commercial", 1.5, [45, 12, 12, 8, 23, 0]),
    ("industrial", 0.8, [10, 5, 65, 8, 12, 0]),
    ("residential", 1.2, [25, 25, 15, 5, 30, 0]),
    ("normal_street", 1.0, [25, 15, 15, 5, 40, 0]),
    ("wilderness", 0.1, [3, 5, 12, 2, 73, 5]),
]
# Half-metre pixels, covering the landmass.
ORIGIN = np.array([-1150, -550])
SIZE = (3300, 2200)


def boxes(mask):
    """Merge identical horizontal runs on consecutive rows into XZ rectangles."""
    result, previous = [], {}
    for row, pixels in enumerate(mask):
        current = {}
        for left, right in np.flatnonzero(np.diff(pixels.astype(int), prepend=0, append=0)).reshape(
            -1, 2
        ):
            key = (left, right)
            if key in previous:
                rect = previous[key]
                rect[3] = row + 1
            else:
                rect = [left, row, right, row + 1]
                result.append(rect)
            current[key] = rect
        previous = current
    return np.asarray(result) / 2 + np.tile(ORIGIN, 2)


PREVIEW = Path("/workspace/notes/wip/npc_graph_zones_v2.png")
OPEN, ROAD, PINK, SAND = range(1, 5)


def repairs():
    """Read this map's RSCC ArrayMesh (463 triangles, positions precede normals)."""
    raw = (MAPS / "city_paving.res").read_bytes()
    assert struct.unpack_from("<4sIII", raw) == (b"RSCC", 2, 4096, 31110)
    lib = ctypes.CDLL("libzstd.so.1")
    buf = ctypes.create_string_buffer(4096)
    o = 48
    data = b""
    for size in struct.unpack_from("<8I", raw, 16):
        n = lib.ZSTD_decompress(buf, 4096, raw[o : o + size], size)
        assert 0 < n <= 4096
        data += buf.raw[:n]
        o += size
    start = data.index(struct.pack("<I", 1389 * 20)) + 4
    return np.frombuffer(data, "<f4", 4167, start).reshape(-1, 3, 3)


def raster(height, kind, t, label):
    """Keep the top walkable face at each half-metre pixel centre."""
    a, b, c = t
    normal = np.cross(b - a, c - a)
    if abs(normal[1]) < 0.01:
        return
    xz = (t[:, ::2] - ORIGIN) * 2
    i, j = np.ceil(xz.min(0) - 0.5).astype(int)
    r, s = np.floor(xz.max(0) - 0.5).astype(int)
    if r < i or s < j:
        return
    z, x = np.ogrid[j : s + 1, i : r + 1]
    mask = True
    for (u, v), (w, h) in zip(xz, xz[[1, 2, 0]]):
        mask = mask & (
            ((x + 0.5 - u) * (h - v) - (z + 0.5 - v) * (w - u)) * np.sign(normal[1]) >= -0.00001
        )
    y = (
        a[1]
        - (
            (ORIGIN[0] + x * 0.5 + 0.25 - a[0]) * normal[0]
            + (ORIGIN[1] + z * 0.5 + 0.25 - a[2]) * normal[2]
        )
        / normal[1]
    )
    old = height[j : s + 1, i : r + 1]
    mask &= y >= old
    old[mask] = y[mask]
    kind[j : s + 1, i : r + 1][mask] = label


def terrain(viaduct=None):
    height = np.full(SIZE[::-1], -99.0, np.float32)
    kind = np.zeros_like(height, np.uint8)
    walls = Image.new("L", SIZE)
    draw = ImageDraw.Draw(walls)
    banks, marks, seeds = [], [], []
    city = City()
    for name, m, p, f, pole, pr in city.meshes():
        if m == "MAT_Trees" or pole is not None or name.startswith(("HotelD_Water", "Sea_")):
            continue
        t = p[f]
        lo = t[:, :, 1].min(1)
        hi = t[:, :, 1].max(1)
        airport = name.startswith("AirPort_Track") and m == "MAT_Airport"
        if m != "MAT_Miami_Ground":
            if hi.max() > 4 and any(
                s in name
                for s in (
                    "House",
                    "Villa",
                    "Skyscraper",
                    "Hotel",
                    "Mall",
                    "Harbor",
                    "AirPort",
                    "Restaurant",
                    "Factory",
                )
            ):
                district = (
                    3
                    if name.startswith(("Harbor", "AirPort", "Factory"))
                    else 2 if name.startswith(("House", "Villa")) else 1
                )
                seeds.append([*np.mean([p.min(0), p.max(0)], 0)[::2], district])
            for tri in ((t[(hi > 0.45) | ("Water_reflection" in m), :, ::2] - ORIGIN) * 2).astype(int):
                draw.polygon(tri.flatten().tolist(), fill=1)
            if not airport:
                for tri in t[(hi < 0.45) & (lo > -0.45)]:
                    raster(height, kind, tri, OPEN)
                continue
        normal = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
        up = normal[:, 1] / np.maximum(1e-9, np.linalg.norm(normal, axis=1))
        k = np.ones(len(f), int)
        if not airport:
            # city_5 atlas: lower right asphalt, rose tiles just right of the curb,
            # white paint beneath the yellow line, two sand swatches.
            u, v = city.array(pr["attributes"]["TEXCOORD_0"])[f].mean(1).T
            k[(u > 0.75) & (v > 0.5)] = ROAD
            k[(u > 0.521) & (u < 0.75) & (v > 0.5)] = PINK
            k[((u > 0.375) & (u < 0.75) & (v < 0.375)) | ((u < 0.109) & (v > 0.75) & (v < 0.875))] = SAND
            # Lane paint and zebra bars overlay the road, not open terrain.
            k[(u > 0.375) & (u < 0.5) & (v > 0.75)] = ROAD
            white = (u > 0.47) & (u < 0.5) & (v > 0.875)
            marks.extend(t[white & (up > 0.95) & (normal[:, 1] > 0.52)])
            if "Ground" in name.split("_MAT")[0] or "Little_Havana" in name:
                rim = (lo <= -4.6) & (hi >= -4.6) & (abs(up) > 0.01)
                banks.extend(t[rim])
                lip = np.unique(f[rim])
                banks.extend(
                    t[
                        (lo > -4.6)
                        & (lo <= -0.4)
                        & (abs(up) < 0.82)
                        & (abs(up) > 0.01)
                        & np.isin(f, lip).any(1)
                    ]
                )
        valid = (up > 0.84) & (hi > -4.6)
        # Traffic needs the street below the elevated freeway as a separate layer.
        layer = viaduct if viaduct is not None and name.startswith("MainBridge") else (height, kind)
        for tri, label in zip(t[valid], k[valid]):
            raster(*layer, tri, label)
    for tri in repairs():
        raster(height, kind, tri, OPEN)
    shoreline(height, kind, banks)
    return height, kind, np.asarray(walls).astype(bool), marks, np.array(seeds)


def shoreline(height, kind, banks):
    """Mirror OceanWaterSystem._build_banks near sea level. Deep basin omitted."""
    bed = np.full((429, 609), -99.0)
    for a, b, c in banks:
        n = int(np.ceil(max(np.linalg.norm(b - a), np.linalg.norm(c - a))))
        for frac in np.linspace(0, 1, n + 1):
            line = np.linspace(
                a + frac * (b - a),
                a + frac * (c - a),
                1 + max(1, int(np.ceil(frac * np.linalg.norm(c - b)))),
            )
            cell = (line[:, ::2] + [1000, 560]) / 2.5
            for delta in ((0, 0), (0, 1), (1, 0), (1, 1)):
                ij = cell.astype(int) + delta
                np.maximum.at(
                    bed,
                    tuple(ij.T[::-1]),
                    line[:, 1] - 0.36 * np.maximum(0, np.linalg.norm(cell - ij, axis=1) * 2.5 - 1.6),
                )
    # 0.9 m drop per axial step. Nine steps extend past the dry shoreline.
    for _ in range(9):
        bed = np.maximum(bed, nd.grey_dilation(bed, structure=-0.9 * np.hypot(*np.mgrid[-1:2, -1:2])))
    z, x = np.where(nd.zoom(bed > -6.0, 5, order=0))
    x, z = x + 300, z - 20
    ok = (z >= 0) & (z < height.shape[0])
    x, z = x[ok], z[ok]
    i, j = (x - 300) // 5, (z + 20) // 5
    u, v = (x - 300) % 5 / 5 + 0.1, (z + 20) % 5 / 5 + 0.1
    y = (
        bed[j, i] * (1 - u - v)
        + bed[j, i + 1] * u
        + bed[j + 1, i] * v
        + np.maximum(0, u + v - 1) * (bed[j, i] + bed[j + 1, i + 1] - bed[j + 1, i] - bed[j, i + 1])
    )
    wet = (y >= -4.6) & (y > height[z, x])
    height[z[wet], x[wet]] = y[wet]
    kind[z[wet], x[wet]] = SAND


def zebra(marks):
    """Join triangles into bars, then cluster parallel bars across each street."""
    bars = sh.get_parts(sh.union_all(sh.polygons(np.array(marks)[:, :, ::2])))
    centers = sh.get_coordinates(sh.centroid(bars))
    axis = []
    for bar in bars:
        edges = np.diff(sh.get_coordinates(bar.minimum_rotated_rectangle), axis=0)
        e = edges[np.linalg.norm(edges, axis=1).argmax()]
        axis.append(e / np.linalg.norm(e))
    pairs = []
    for i, j in cKDTree(centers).query_pairs(2.1):
        if abs(axis[i] @ axis[j]) > 0.97 and abs((centers[i] - centers[j]) @ axis[i]) < 0.38:
            pairs.append((i, j))
    _, groups = connected_components(
        coo_matrix((np.ones(len(pairs)), np.array(pairs).T), shape=(len(bars),) * 2), directed=False
    )
    for g, count in Counter(groups).items():
        if count < 4:
            continue
        pts = centers[groups == g]
        direction = np.linalg.svd(pts - pts.mean(0), full_matrices=False)[2][0]
        offset = direction * (np.ptp(pts @ direction) / 2 + 1.65)
        yield [pts.mean(0) - offset, pts.mean(0) + offset]


def skeleton(pink):
    """Zhang-Suen thinning, returning junctions and endpoints first."""
    sk = pink.copy()
    z, x = np.where(sk)
    while True:
        before = len(z)
        for a, b, c, d in [(0, 2, 4, 6), (4, 6, 0, 2)]:
            f = np.array(
                [
                    sk[z + j, x + i]
                    for j, i in [(-1, 0), (-1, 1), (0, 1), (1, 1), (1, 0), (1, -1), (0, -1), (-1, -1)]
                ]
            )
            n = f.sum(0)
            remove = (
                (n >= 2)
                & (n <= 6)
                & ((f & ~np.roll(f, 1, axis=0)).sum(0) == 1)
                & ~(f[a] & f[b] & f[c])
                & ~(f[b] & f[c] & f[d])
            )
            sk[z[remove], x[remove]] = False
            z, x = z[~remove], x[~remove]
        if len(z) == before:
            break
    degree = nd.convolve(sk.astype("u1"), np.ones((3, 3)))[z, x] - 1
    return x, z, degree


def samples(height, kind, safe, marks, zones):
    pink = (kind == PINK) & safe
    side = np.argwhere(pink)[:, ::-1]
    _, ix = cKDTree(side * 0.5 + ORIGIN + 0.25).query(list(zebra(marks)))
    points = []
    occupied = np.zeros_like(safe)

    def add(x, z, r):
        if occupied[z, x]:
            return
        points.append([x, z])
        occupied[z - r : z + r + 1, x - r : x + r + 1] |= np.hypot(*np.ogrid[-r : r + 1, -r : r + 1]) < r

    for x, z in side[ix].reshape(-1, 2):
        add(x, z, 4)
    crossings = cKDTree(points).query(side[ix])[1].tolist()
    occupied = nd.maximum_filter(occupied, 17)
    rng = np.random.default_rng(640)
    x, z, degree = skeleton(pink)
    for i in np.argsort(rng.random(len(z)) + (degree == 2)):
        add(x[i], z[i], 16)
    occupied[:] = False
    occupied[tuple(np.array(points).T[::-1])] = True
    occupied = nd.maximum_filter(occupied, 17)
    for k, r in [(SAND, 18), (OPEN, 26)]:
        sites = np.argwhere((kind == k) & nd.minimum_filter(safe, 3))
        for j, i in rng.permutation(sites)[:50000]:
            if not occupied[j, i]:
                add(i, j, r)
    # Narrow banks may miss the random pass. Seed the highest safe pixel
    # where possible, subject to the same subsequent connectivity checks.
    beach = np.argwhere((kind == SAND) & safe)[:, ::-1]
    sampled = np.array(points)
    sampled = sampled[kind[tuple(sampled.T[::-1])] == SAND]
    for zone in zones:
        if not zone["id"].startswith("beach_"):
            continue
        poly = sh.Polygon(zone["polygon"])
        if sh.intersects_xy(poly, *(sampled * 0.5 + ORIGIN + 0.25).T).any():
            continue
        local = beach[sh.intersects_xy(poly, *(beach * 0.5 + ORIGIN + 0.25).T)]
        if len(local):
            points.append(local[height[tuple(local.T[::-1])].argmax()].tolist())
    return np.array(points), crossings


class Graph:
    def __init__(self, height, kind, blocked, marks, zones):
        self.height, self.kind = height, kind
        # Leave clearance above spring tide plus swash and around buildings.
        self.safe = (height > -3.95) & ~nd.maximum_filter(blocked, 3)
        self.points, self.crossings = samples(height, kind, self.safe, marks, zones)
        self.links = [set() for _ in self.points]
        self.parent = list(range(len(self.points)))
        self.shortcuts = []
        for i, j in self.crossings:
            assert i != j and self.profile(self.points[i], self.points[j]) is not None
            self.link(i, j, 1)
        edges = []
        for i, j in cKDTree(self.points * 0.5).query_pairs(30):
            if j in self.links[i]:
                continue
            cost = self.profile(self.points[i], self.points[j])
            if cost is None or cost == 4:
                continue
            length = np.linalg.norm(self.points[i] - self.points[j]) * 0.5
            edges.append((cost, length, i, j))
        for cost, length, i, j in sorted(edges):
            if self.root(i) == self.root(j) and (
                length > {1: 15, 1.2: 17, 1.8: 21}[cost] or self.links[i] & self.links[j]
            ):
                continue
            self.link(i, j, cost)
        self.reconnect(False)
        self.reconnect(True)

    def root(self, i):
        while self.parent[i] != i:
            self.parent[i] = self.parent[self.parent[i]]
            i = self.parent[i]
        return i

    def link(self, i, j, cost):
        self.links[i].add(j)
        self.links[j].add(i)
        self.parent[self.root(i)] = self.root(j)
        if cost != 1:
            self.shortcuts.append([i, j, cost])

    def profile(self, a, b):
        delta = np.subtract(b, a)
        x, z = np.rint(a + delta * np.linspace(0, 1, 2 * max(abs(delta)) + 1)[:, None]).astype(int).T
        if not self.safe[z, x].all() or np.max(abs(np.diff(self.height[z, x])), initial=0) > 0.55:
            return None
        k = self.kind[z, x]
        if (k == ROAD).any():
            return 4
        if (k == PINK).all():
            return 1
        return 1.2 if (k == SAND).mean() > 0.5 else 1.8

    def reconnect(self, road):
        """Multi-source shortest paths meet on pixel boundaries. Only retain
        detours joining separate components, exhausting road-free options first."""
        allowed = self.safe if road else self.safe & (self.kind != ROAD)
        rows, cols = np.where(allowed)
        ids = np.full(allowed.shape, -1, np.int32)
        ids[rows, cols] = np.arange(len(rows))
        ids = ids.ravel()
        pix = np.flatnonzero(allowed)
        h = self.height.ravel()
        cost = np.where(self.kind.ravel() == ROAD, 4.0, 1.0)
        data = []
        for step in [1, allowed.shape[1]]:
            a = pix[(ids[pix + step] >= 0) & (abs(h[pix] - h[pix + step]) <= 0.38)]
            data.append((ids[a], ids[a + step], cost[a]))
        graph = coo_matrix(
            (
                np.concatenate([d[2] for d in data]),
                (np.concatenate([d[0] for d in data]), np.concatenate([d[1] for d in data])),
            ),
            shape=(len(pix),) * 2,
        ).tocsr()
        src = ids[np.ravel_multi_index(tuple(self.points.T[::-1]), allowed.shape)]
        lookup = {v: i for i, v in enumerate(src) if v >= 0}
        distance, prev, source = dijkstra(
            graph,
            directed=False,
            indices=list(lookup),
            return_predecessors=True,
            min_only=True,
            limit=650,
        )
        candidates = {}
        roots = np.array([self.root(i) for i in range(len(self.points))])
        for a, b, w in data:
            keep = (source[a] != source[b]) & (source[a] >= 0) & (source[b] >= 0)
            for u, v, weight in zip(a[keep], b[keep], w[keep]):
                i, j = lookup[source[u]], lookup[source[v]]
                if roots[i] == roots[j]:
                    continue
                key = tuple(sorted((i, j)))
                path = (distance[u] + distance[v] + weight, u, v)
                if key not in candidates or path < candidates[key]:
                    candidates[key] = path

        def trace(u):
            path = []
            while u >= 0:
                path.append((cols[u], rows[u]))
                u = prev[u]
            return path

        for _, u, v in sorted(candidates.values()):
            i, j = lookup[source[u]], lookup[source[v]]
            if self.root(i) == self.root(j):
                continue
            route = trace(u)[::-1] + trace(v)
            a = 0
            while a < len(route) - 1:
                for b in range(min(a + 32, len(route) - 1), a, -1):
                    tier = self.profile(route[a], route[b])
                    if tier and (road or tier != 4):
                        break
                else:
                    raise ValueError("Disconnected pixel path")
                dest = j
                if b < len(route) - 1:
                    dest = len(self.points)
                    self.points = np.vstack((self.points, route[b]))
                    self.links.append(set())
                    self.parent.append(dest)
                self.link(i, dest, tier)
                a, i = b, dest


def outline(mask, step=1):
    base = np.tile(ORIGIN, 2)
    return sh.union_all(sh.box(*((boxes(mask) - base) * step + base).T))


def pieces(g):
    if g.geom_type == "Polygon":
        yield g
    elif hasattr(g, "geoms"):
        for v in g.geoms:
            yield from pieces(v)


def simple(g):
    # Godot uses a single exterior ring. Cut through holes rather than filling them.
    if not g.interiors:
        yield g
    else:
        x = sh.Polygon(g.interiors[0]).representative_point().x
        for l, r in [(-1300, x), (x, 600)]:
            for p in pieces(g.intersection(sh.box(l, -600, r, 600))):
                yield from simple(p)


def districts(kind, seeds):
    zones = []

    def add(label, geometry, tol, minimum):
        _, density, weights = next(row for row in DISTRICTS if row[0] == label)
        count = 0
        for poly in sorted(pieces(geometry), key=lambda p: -p.area):
            if poly.area < minimum:
                continue
            for part in simple(poly.simplify(tol)):
                count += 1
                key = (
                    label
                    if label == "wilderness" or (label == "normal_street" and count == 1)
                    else label + "_" + str(count)
                )
                polygon = np.round(part.exterior.coords, 2)[:-1].tolist()
                zones.append(dict(id=key, density=density, weights=weights, polygon=polygon))

    sand = outline(kind == SAND).buffer(1.6).buffer(-1.6)
    add("beach", sand.buffer(0.85), 0.55, 12)
    # Five nearest building votes on the urban footprint at 5 m resolution.
    z, x = np.mgrid[0 : kind.shape[0] : 10, 0 : kind.shape[1] : 10]
    idx = cKDTree(seeds[:, :2]).query(np.stack((x, z), axis=-1) * 0.5 + ORIGIN, k=5)[1]
    district = np.argmax(np.stack([(seeds[idx, 2] == n).sum(2) for n in range(1, 4)]), axis=0) + 1
    urban = nd.binary_closing(nd.maximum_filter(kind > 0, 11)[::10, ::10], iterations=3)
    for n, label in enumerate(["commercial", "residential", "industrial"], 1):
        mask = nd.binary_opening(urban & (district == n), iterations=3)
        geo = outline(mask, 10).buffer(-12).buffer(5).difference(sand.buffer(1))
        add(label, geo, 6, 3000)
    add("normal_street", outline(urban, 10).buffer(6), 5, 1000)
    add("wilderness", sh.box(-1800, -1500, 1300, 1600), 1, 0)
    return zones


def export(graph, blocked, zones):
    coords = graph.points * 0.5 + ORIGIN + 0.25
    types = graph.kind[tuple(graph.points.T[::-1])]
    roots = np.array([graph.root(i) for i in range(len(coords))])
    sizes = Counter(roots.tolist())
    main = sizes.most_common(1)[0][0]
    # Exclude singletons and disconnected open-only fragments (e.g. parapets).
    keep = {g for g, k in zip(roots, types) if k in (PINK, SAND) and sizes[g] >= 2}
    ids = {i: j for j, i in enumerate(i for i, g in enumerate(roots) if g in keep)}
    print("Omitted samples", len(roots) - len(ids))
    for g in sorted(keep - {main}):
        print("Isolated patch", sizes[g], coords[roots == g].mean(0).round(2))
    polys = [sh.Polygon(q["polygon"]) for q in zones]
    assert all(p.is_valid for p in polys)
    nodes = []
    for i, j in ids.items():
        x, z = coords[i]
        zone = next(q["id"] for q, p in zip(zones, polys) if sh.intersects_xy(p, x, z))
        kind = ["", "open", "road", "sidewalk", "beach"][types[i]]
        if kind == "beach":
            assert zone.startswith("beach_")
        y = round(float(graph.height[tuple(graph.points[i, ::-1])]), 2)
        nodes.append(
            dict(id=j, pos=[x, y, z], links=sorted(ids[v] for v in graph.links[i]), zone=zone, kind=kind)
        )
    crossings = [[ids[i], ids[j]] for i, j in graph.crossings]
    shortcuts = [[ids[i], ids[j], cost] for i, j, cost in graph.shortcuts if i in ids]
    stats = dict(
        nodes=len(ids),
        kinds=Counter(n["kind"] for n in nodes),
        links=sum(len(n["links"]) for n in nodes) // 2,
        crossings=len(crossings),
        components=len(keep),
        largest=sizes[main],
        percent=round(100 * sizes[main] / len(ids), 2),
    )
    assert stats["percent"] >= 95
    return dict(
        categories=CATEGORIES,
        nodes=nodes,
        zones=zones,
        forbidden=boxes(blocked).tolist(),
        crossings=crossings,
        shortcuts=shortcuts,
        stats=stats,
    )


def build():
    height, kind, blocked, marks, seeds = terrain()
    zones = districts(kind, seeds)
    graph = Graph(height, kind, blocked, marks, zones)
    result = export(graph, blocked, zones)
    payload = json.dumps(result, separators=(",", ":")) + "\n"
    print(len(payload), result["stats"], Counter(q["id"].split("_")[0] for q in result["zones"]))
    assert len(payload) < 2000000
    (MAPS / "city_population.json").write_text(payload)
    preview(result, kind, blocked)


def preview(result, kind, blocked):
    palette = np.array(
        [
            [41, 97, 144],
            [151, 184, 147],
            [63, 65, 76],
            [232, 132, 160],
            [229, 190, 126],
            [151, 157, 165],
        ],
        np.uint8,
    )
    im = Image.fromarray(palette[np.where(blocked, 5, kind)]).resize((1600, 1067))
    draw = ImageDraw.Draw(im, "RGBA")

    def screen(p):
        return tuple(np.round((np.array(p) - ORIGIN) * 1600 / 1650).astype(int))

    colors = dict(
        beach=(255, 184, 58),
        residential=(172, 130, 250),
        commercial=(76, 183, 247),
        industrial=(243, 127, 87),
        normal=(220, 230, 232),
    )
    labels = []
    for q in reversed(result["zones"]):
        key = q["id"].split("_")[0]
        if key not in colors:
            continue
        rgb = colors[key]
        draw.polygon(
            [screen(v) for v in q["polygon"]], rgb + (42 if key != "normal" else 10,), rgb + (235,), 2
        )
        p = sh.Polygon(q["polygon"])
        if key != "normal" and (p.area > 9000 or (key == "beach" and p.area > 4000)):
            labels.append(
                (screen(p.representative_point().coords[0]), q["id"].replace("_", " ").title())
            )
    nodes = result["nodes"]
    coords = [screen(n["pos"][::2]) for n in nodes]
    costs = {(min(i, j), max(i, j)): k for i, j, k in result["shortcuts"]}
    for i, node in enumerate(nodes):
        for j in node["links"]:
            if j <= i:
                continue
            k = costs.get((i, j), 1)
            color = (
                (21, 241, 255, 255)
                if k == 1
                else (255, 160, 125, 225) if k == 4 else (190, 254, 105, 175)
            )
            draw.line([coords[i], coords[j]], color, 2 if k == 1 else 1)
    for i, j in result["crossings"]:
        draw.line([coords[i], coords[j]], (255, 200, 26), 3)

    def font(n):
        return ImageFont.truetype("DejaVuSans.ttf", n)

    placed = []
    for (x, y), label in reversed(labels):
        if any(abs(x - u) < 110 and abs(y - v) < 22 for u, v in placed):
            continue
        draw.text(
            (x, y),
            label,
            font=font(14),
            fill="white",
            stroke_width=2,
            stroke_fill="#1b354f",
            anchor="mm",
        )
        placed.append((x, y))
    stats = result["stats"]
    kinds = stats["kinds"]
    draw.rounded_rectangle((18, 22, 231, 283), 14, fill=(12, 33, 54, 245))
    draw.text((32, 38), "PEDESTRIANS", font=font(21), fill="white")
    lines = [
        ("Sidewalk", kinds["sidewalk"], "#17efff"),
        ("Zebra crossings", stats["crossings"], "#ffc81a"),
        ("Open", kinds["open"], "#beff69"),
        ("Beach", kinds["beach"], "#beff69"),
        ("Road connectors", kinds["road"], "#ffae9a"),
    ]
    for n, (label, count, color) in enumerate(lines):
        y = 84 + 23 * n
        draw.line((32, y, 46, y), color, 3)
        draw.text((54, y), label, font=font(14), anchor="lm", fill="white")
        draw.text((217, y), f"{count:,}", font=font(14), anchor="rm", fill="white")
    draw.text(
        (32, 200),
        f"{stats['nodes']:,} nodes\n{stats['links']:,} links  /  {stats['components']} groups\nLargest  {stats['percent']}%",
        font=font(15),
        fill="white",
        spacing=6,
    )
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    im.save(PREVIEW)


if __name__ == "__main__":
    build()
