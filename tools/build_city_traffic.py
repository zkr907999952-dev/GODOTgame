"""Bake city lanes from the pedestrian atlas raster. Same dependencies as build_city_population."""
import argparse
import json
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
import shapely as sh
from PIL import Image, ImageDraw
from scipy import ndimage as nd
from scipy.spatial import cKDTree
from scipy.sparse.csgraph import connected_components
from scipy.sparse import coo_matrix

from build_city_population import MAPS, ORIGIN, SIZE, ROAD, terrain, skeleton, zebra

OUTPUT = MAPS / "city_traffic.json"
OVERRIDES = MAPS / "city_traffic_overrides.json"


def pixels(points):
    return tuple(np.floor((points - ORIGIN) * 2).astype(int).T[::-1])


def trace(mask):
    """Trace pixel chains, excluding redundant diagonals around corners."""
    x, z, _ = skeleton(mask)
    points = np.column_stack((x, z)) * .5 + ORIGIN + .25
    index = {tuple(p): i for i, p in enumerate(zip(x.tolist(), z.tolist()))}
    neighbors = [[] for _ in index]
    for (i, j), a in index.items():
        for u, v in [(1, 0), (0, 1), (1, 1), (-1, 1)]:
            b = index.get((i + u, j + v))
            if b is None or (u and v and ((i + u, j) in index or (i, j + v) in index)):
                continue
            neighbors[a].append(b)
            neighbors[b].append(a)
    nodes = [i for i, adj in enumerate(neighbors) if len(adj) != 2]
    # Collapse small tangles of branches inside the same intersection.
    pairs = list(cKDTree(points[nodes]).query_pairs(12))
    _, groups = connected_components(coo_matrix((np.ones(len(pairs)), np.array(pairs).T),
                                               shape=(len(nodes),) * 2), directed=False)
    group = dict(zip(nodes, groups.tolist()))
    centers = {g: points[np.asarray(nodes)[groups == g]].mean(0) for g in set(group.values())}
    edges = []
    for i in nodes:
        for j in neighbors[i]:
            path = [i, j]
            while j not in group:
                a, b = neighbors[j]
                j = a if a != path[-2] else b
                path.append(j)
            if j <= i or len(path) < 24:
                continue
            u, v = group[i], group[j]
            if u != v or len(path) > 60:
                edges.append((u, v, np.vstack([centers[u], points[path], centers[v]])))
    return centers, edges


def roads(k, w, a):
    # MainBridge_Begin008 crosses Little Havana. Cut the straight elevated
    # span before thinning, leaving its two slip roads and the lower street.
    # Restore the deck only between its two high endpoints.
    z, x = np.ogrid[-550:550:.5, -1150:500:.5]
    west = (x < -850) & (z > -285) & (z < -150)
    deck = (a == ROAD)
    cut = west & (((x >= -906) & (x < -882)) | (z < -274) | (z > -161))
    asphalt = ((k == ROAD) & ~w) | deck
    # Close narrow medians only for finding road axes, never for lane validation.
    mask = (k == ROAD) | (deck & ~cut)
    mask = nd.binary_closing(mask, iterations=5, structure=np.ones((3, 3)))
    mask = nd.binary_opening(mask, iterations=4)
    labels, _ = nd.label(mask)
    mask = labels == np.bincount(labels.ravel())[1:].argmax() + 1
    centers, edges = trace(mask)
    return centers, edges, mask, asphalt


def span(p, q):
    return np.linspace(p, q, int(np.linalg.norm(q - p) * 2) + 2)


def freeway(centers, edges):
    """Rejoin the two ends of the high deck. Extend the ramp axes to their merges."""
    def endpoint(x, z):
        key = min(centers, key=lambda k: np.linalg.norm(centers[k] - [x, z]))
        assert np.linalg.norm(centers[key] - [x, z]) < 4
        return key

    north, south = endpoint(-899, -300), endpoint(-891, -133)
    for deck, ramp, x, z, sign in [(north, endpoint(-911, -269), -911, -315, -1),
                                    (south, endpoint(-877, -166), -877, -119, 1)]:
        centers[deck] = np.array([-894.25, z])
        for idx, (i, j, p) in enumerate(edges):
            if i == deck:
                p = np.vstack([centers[deck], p[((p[:, 1] - z) * sign > 0) | (p[:, 0] > -850)]])
                p[(abs(p[:, 1] - z) < 25) & (p[:, 0] < -850), 0] = -894.25
            if ramp in (i, j):
                # Ramps remain bidirectional until reviewed.
                tail = p if i == ramp else p[::-1]
                p = np.vstack([centers[deck], span(np.array([x, z]), tail[0]), tail])
                i, j = deck, j if i == ramp else i
            edges[idx] = i, j, p
    edges.append((north, south, span(centers[north], centers[south])))


def unit(v):
    return v / np.maximum(1e-8, np.linalg.norm(v, axis=-1, keepdims=True))


def sample(p, step):
    line = sh.LineString(p)
    return sh.get_coordinates(sh.line_interpolate_point(
        line, np.linspace(0, line.length, int(np.ceil(line.length / step)) + 1)))


def offset_path(p, right, target, clearance, count):
    # Follow the closest drivable strip. Penalize abrupt lateral changes at
    # widened junctions, curved medians and the ends of divided bridges.
    offsets = np.arange(max(.75, target - 4), target + 4.1, .25)
    points = p[:, None] + right[:, None] * offsets[:, None]
    radius = clearance[pixels(points.reshape(-1, 2))].reshape(points.shape[:2])
    if count == 2:
        outer = points + right[:, None] * 3.25
        radius = np.minimum(radius, clearance[pixels(outer.reshape(-1, 2))].reshape(radius.shape))
    cost = (offsets - target) ** 2 + 20 * np.maximum(0, 1.65 - radius) ** 2
    change = 14 * (offsets[:, None] - offsets) ** 2
    prev = []
    for k in range(1, len(p)):
        options = cost[k - 1] + change
        prev.append(options.argmin(axis=1))
        cost[k] += options.min(axis=1)
    indices = [cost[-1].argmin()]
    for row in reversed(prev):
        indices.append(row[indices[-1]])
    return offsets[indices[::-1], None]


def axes(centers, edges, mask, clear):
    freeway(centers, edges)
    radius = nd.distance_transform_edt(mask) * .5
    for road, (i, j, path) in enumerate(edges):
        half = float(np.median(radius[pixels(path)]))
        count = 2 if half >= 6.4 else 1
        if road == len(edges) - 1:  # Restored elevated span above the underpass.
            half, count = 11., 2
        line = sample(path, .5)
        line = nd.gaussian_filter1d(line, 5, axis=0, mode="nearest")
        trim = min(24, len(line) // 3)
        p = line[trim:-trim:2]
        tangent = unit(np.gradient(p, axis=0))
        # Godot +Y up: forward -Z has right +X.
        right = tangent[:, ::-1] * [-1, 1]
        for sign in [1, -1]:
            target = min(half, 10.) - 5.25 if count == 2 else min(2, half / 2)
            offset = offset_path(p, sign * right, target, clear, count)
            for slot in range(count):
                q = p + sign * right * (offset + slot * 3.25)
                yield road, i if sign > 0 else j, j if sign > 0 else i, count, slot, q[::sign]


class Surface:
    def __init__(self, h, k, w, v, a):
        self.street = (k == ROAD) & ~w
        self.deck = a == ROAD
        self.h, self.v = h, v

    def layer(self, lower):
        if lower:
            low = self.deck & (self.v < 1)
            return self.street | low, np.where(low, self.v, self.h)
        return self.street | self.deck, np.where(self.deck, self.v, self.h)


def project(p, surface):
    """Validate the actual rounded polyline, including between saved vertices."""
    mask, height = surface
    p = p.round(3)
    y = height[pixels(p)]
    xyz = np.column_stack([p[:, 0], y, p[:, 1]]).round(3)
    # Interpolate in 3D so a coincident deck cannot conceal a vertical jump.
    delta = np.diff(xyz, axis=0)
    steps = np.maximum(1, np.ceil(np.linalg.norm(delta[:, ::2], axis=1) / .12).astype(int))
    index = np.repeat(np.arange(len(steps)), steps)
    t = (np.arange(len(index)) - (steps.cumsum() - steps)[index]) / steps[index]
    check = np.vstack([xyz[index] + delta[index] * t[:, None], xyz[-1]])
    pixel = pixels(check[:, ::2])
    if mask[pixel].all() and np.max(abs(check[:, 1] - height[pixel])) < .48:
        return xyz
    return None


def lane_points(p, surface):
    # Trim a curb at a dead end instead of extending the lane over it.
    for cut in (0, 2, 5):
        if len(p) <= 2 * cut + 4:
            break
        part = p[cut:len(p) - cut]
        for step in (4., 2., 1.):
            result = project(sample(part, step), surface)
            if result is not None:
                return result
    return None


def lanes_for(centers, edges, mask, asphalt, surfaces):
    clearance = nd.distance_transform_edt(asphalt) * .5
    lanes = []
    for road, i, j, count, slot, p in axes(centers, edges, mask, clearance):
        lower = np.max(abs(p[:, 1] + 217)) < 6 and p[:, 0].min() < -900
        xyz = lane_points(p, surfaces[int(lower)])
        if xyz is None:
            print("Rejected non-road/blocked strip", road, i, j, slot)
            continue
        flags = ["main" if count > 1 else "side"]
        if xyz[:, 1].max() > 1:
            flags.append("bridge")
        if lower:
            flags.append("underpass")
        # No reliable arrow layer; never guess a one-way direction.
        lanes.append(dict(id=len(lanes), road=road, start=i, junction=j, slot=slot,
                          width=3.25 if count == 2 else 3.2, speed=13.9 if count == 2 else 8.33,
                          flags=flags, review_one_way=True, left=-1, right=-1,
                          confidence=round(min(1., float(np.percentile(clearance[pixels(xyz[:, ::2])], 5)) / 1.65), 2),
                          stop_line=xyz[-1].tolist(),
                          next=[], points=xyz.tolist()))
    lookup = {(l["road"], l["start"], l["slot"]): l["id"] for l in lanes}
    for lane in lanes:
        for side, diff in (("left", -1), ("right", 1)):
            lane[side] = lookup.get((lane["road"], lane["start"], lane["slot"] + diff), -1)
    return lanes


def turn(a, b, surface):
    """Cubic turn with endpoint tangents, falling back to tighter handles."""
    p, q = a[-1], b[0]
    if abs(p[1] - q[1]) > 3.5:
        return None
    x, z = p[::2], q[::2]
    u, v = unit(x - a[-2, ::2]), unit(b[1, ::2] - z)
    t = np.linspace(0, 1, 13)[:, None]
    s = 1 - t
    for r in (.45, .65, .25, .1, 0):
        length = r * np.linalg.norm(z - x)
        curve = s**3*x + 3*s*s*t*(x+u*length) + 3*s*t*t*(z-v*length) + t**3*z
        xyz = project(curve, surface)
        if xyz is not None and np.allclose(xyz[[0, -1]], [p, q]):
            cross = u[0]*v[1] - u[1]*v[0]
            kind = "straight" if u @ v > .8 else ("right" if cross > 0 else "left")
            return kind, xyz
    return None


def connections(lanes, surfaces):
    # Each undirected pair of ends has at most one road-checked curve. Same-end
    # pairs are dormant until a lane is reversed by a correction.
    ends = defaultdict(list)
    for lane in lanes:
        lane["next"].clear()
        ends[lane["junction"]].append((lane, False))
        ends[lane["start"]].append((lane, True))
    connectors, alternatives = [], []
    for j, group in sorted(ends.items()):
        group.sort(key=lambda item: item[1])
        for idx, (a, flip) in enumerate(group):
            for b, backward in group[idx+1:]:
                if a["road"] == b["road"]:
                    continue
                lower = any("underpass" in l["flags"] for l in (a, b))
                curve = turn(np.array(a["points"])[::-1 if flip else 1],
                             np.array(b["points"])[::1 if backward else -1], surfaces[int(lower)])
                if curve is None:
                    continue
                kind, xyz = curve
                record = dict(junction=j, source=a["id"], target=b["id"], turn=kind, points=xyz.tolist())
                # Keep a checked but optional connection for manual lane changes.
                optional = (kind == "straight" and a["slot"] != b["slot"]
                            and max(a["left"], a["right"]) >= 0 and max(b["left"], b["right"]) >= 0)
                if flip == backward or optional:
                    alternatives.append(record)
                else:
                    a["next"].append(b["id"])
                    connectors.append(record)
    return connectors, alternatives


def describe_turns(connectors):
    """Geometry only. Conflict IDs refer to other baked curves at this junction."""
    groups = defaultdict(list)
    for i, c in enumerate(connectors):
        p = np.array(c["points"])[:, ::2]
        steps = np.diff(p, axis=0)
        length = np.linalg.norm(steps, axis=1)
        bend = np.linalg.norm(np.diff(unit(steps), axis=0), axis=1)
        peak = np.max(2 * bend / np.maximum(.01, length[:-1] + length[1:]))
        c.update(id=i, curvature=round(float(peak), 4), allowed=["road"], conflicts=[])
        groups[c["junction"]].append((i, sh.LineString(p)))
    for group in groups.values():
        tree = sh.STRtree([line for _, line in group])
        for i, line in group:
            for index in sorted(tree.query(line, predicate="intersects")):
                j = group[index][0]
                if i != j and connectors[i]["source"] != connectors[j]["source"]:
                    connectors[i]["conflicts"].append(j)


def components(lanes):
    pairs = [(l["id"], j) for l in lanes for j in l["next"]]
    _, labels = connected_components(coo_matrix((np.ones(len(pairs)), np.array(pairs).T),
                                               shape=(len(lanes),) * 2), connection="strong")
    print("Strong components", Counter(labels.tolist()).most_common(5))
    main = Counter(labels.tolist()).most_common(1)[0][0]
    print("Outside main", [(l["id"], l["start"], l["junction"]) for l in lanes if labels[l["id"]] != main])
    return int((labels == main).sum())


def crossings(lanes, connectors, marks, signals, centers):
    population = json.loads((MAPS / "city_population.json").read_text())
    paint = sh.STRtree([sh.LineString(pair) for pair in zebra(marks)])
    paths = lanes + connectors
    lines = [sh.LineString(np.asarray(p["points"])[:, [0, 2, 1]]) for p in paths]
    tree = sh.STRtree(lines)
    result = []
    for edge in population["crossings"]:
        a, b = np.array([population["nodes"][i]["pos"] for i in edge])
        axis = sh.LineString([a[::2], b[::2]])
        bar = paint.geometries[paint.nearest(axis.centroid)]
        marked = axis.hausdorff_distance(bar) < 3
        region = (bar if marked else axis).buffer(1.6, cap_style="flat")
        stops = {}
        for idx in tree.query(region, predicate="intersects"):
            line = lines[idx]
            part = line.intersection(region)
            point = line.interpolate(line.project(part.centroid))
            if abs(point.z - (a[1]+b[1])/2) > 1.0:
                continue
            path = paths[idx]
            if "source" in path:
                lane = path["source"]
                stop = lanes[lane]["points"][-1]
            else:
                lane = path["id"]
                stop = np.asarray(line.interpolate(max(0, line.project(point) - 3)).coords[0])[[0, 2, 1]]
            stops[lane] = np.round(stop, 3).tolist()
        nearby = {s["id"]: axis.distance(sh.Point(centers[s["id"]])) for s in signals}
        nearest = min(nearby, key=nearby.get)
        if not stops or nearby[nearest] > 22:
            nearest = -1
        result.append(dict(edge=edge, marked=marked, y=round(float(a[1]+b[1])/2, 3),
                           polygon=np.round(region.exterior.coords[:-1], 3).tolist(),
                           lanes=sorted(stops), stops=[stops[n] for n in sorted(stops)], signal_group=nearest))
    return result


def preview(path, asphalt, lanes, connectors, walks):
    image = Image.fromarray(np.where(asphalt, 70, 12).astype("uint8")).convert("RGB")
    draw = ImageDraw.Draw(image)
    for curve in lanes + connectors:
        p = (np.array(curve["points"])[:, ::2] - ORIGIN) * 2
        draw.line(list(map(tuple, p)), fill="orange" if "source" in curve else "cyan", width=1)
        if "id" in curve:
            b = p[len(p)//2]
            draw.ellipse([*(b-2), *(b+2)], fill="white")
    for walk in walks:
        draw.polygon(list(map(tuple, (np.asarray(walk["polygon"]) - ORIGIN)*2)),
                     outline="lime" if walk["lanes"] else "red")
    image.save(path)


def merge_overrides(lanes, source):
    # The runtime applies the same ordered operations from the sidecar once.
    # Never silently discard an edit or reassign a recycled numeric lane ID.
    data = json.loads(OVERRIDES.read_text()) if OVERRIDES.exists() else dict(schema=1, edits=[])
    edits = {e["uid"]: e for e in data["edits"]}
    if source:
        incoming = json.loads(source.read_text())
        assert incoming["schema"] == 1
        edits.update((e["uid"], e) for e in incoming["edits"])
    for edit in edits.values():
        for ref in [edit["lane"]] + ([edit["target"]] if "target" in edit else []):
            i = int(ref["id"])
            if not 0 <= i < len(lanes) or np.linalg.norm(np.array(lanes[i]["points"][0])-ref["pos"]) > 1:
                print("WARNING unmatched traffic override", edit["uid"], ref)
    if source or not OVERRIDES.exists():
        data["edits"] = list(edits.values())
        OVERRIDES.write_text(json.dumps(data, indent=2) + "\n")


def bake(h, k, w, marks, v, a, args):
    centers, edges, mask, asphalt = roads(k, w, a)
    surface = Surface(h, k, w, v, a)
    layers = [surface.layer(False), surface.layer(True)]
    lanes = lanes_for(centers, edges, mask, asphalt, layers)
    connectors, alternatives = connections(lanes, layers)
    # Asphalt driveways separated from the network by continuous sidewalk.
    used = {c[key] for c in connectors for key in ("source", "target")}
    lookup = {old: i for i, old in enumerate(sorted(used))}
    lanes = [l for l in lanes if l["id"] in used]
    for lane in lanes:
        for key in ("id", "left", "right"):
            lane[key] = lookup.get(lane[key], -1)
        lane["next"] = [lookup[n] for n in lane["next"]]
    alternatives = [c for c in alternatives if c["source"] in used and c["target"] in used]
    for c in connectors + alternatives:
        for key in ("source", "target"):
            c[key] = lookup[c[key]]
    main = components(lanes)
    assert main > .9 * len(lanes)
    junctions, signals = [], []
    for j in sorted({l["junction"] for l in lanes} | {l["start"] for l in lanes}):
        incoming = [l for l in lanes if l["junction"] == j]
        y = np.median([l["points"][-1][1] for l in incoming])
        x, z = centers[j]
        junctions.append(dict(id=j, pos=np.round([x, y, z], 3).tolist(),
                              incoming=[l["id"] for l in incoming],
                              outgoing=[l["id"] for l in lanes if l["start"] == j]))
        if len({l["road"] for l in incoming}) >= 3:
            signals.append(dict(id=j, phases=["main", "side"], protected_left=dict(enabled=False, connectors=[])))
    describe_turns(connectors + alternatives)
    walks = crossings(lanes, connectors, marks, signals, centers)
    unmatched = [w["edge"] for w in walks if not w["lanes"]]
    spawns = [dict(lane=l["id"], pos=l["points"][len(l["points"])//2]) for l in lanes
              if l["next"] and sh.LineString(l["points"]).length >= 40]
    stats = dict(lanes=len(lanes), junctions=len(junctions), connectors=len(connectors),
                 signals=len(signals), spawn_points=len(spawns), main_component=main,
                 matched=len(walks)-len(unmatched), unmatched=len(unmatched))
    print(stats, "unmatched edges", unmatched)
    result = dict(schema=1, handedness="right", lanes=lanes, connectors=connectors,
                  alternatives=alternatives, junctions=junctions, crosswalks=walks,
                  unmatched=unmatched, signals=signals, spawn_points=spawns, stats=stats)
    merge_overrides(lanes, args.merge)
    OUTPUT.write_text(json.dumps(result, separators=(",", ":")) + "\n")
    if args.preview:
        preview(args.preview, asphalt, lanes, connectors, walks)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview", type=Path, help="write a diagnostic PNG outside the repository")
    parser.add_argument("--merge", type=Path, help="merge an exported user correction file into the sidecar")
    args = parser.parse_args()
    v = np.full(SIZE[::-1], -99., np.float32)
    a = np.zeros_like(v, np.uint8)
    h, k, w, marks, _ = terrain((v, a))
    bake(h, k, w, marks, v, a, args)
