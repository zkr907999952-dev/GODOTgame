"""Bake world-space city lighting from the uncompressed glTF scene."""
import json
import random
import re
import struct
from collections import defaultdict
from pathlib import Path

import numpy as np

if __package__:
    from .extract_city_windows import windows
else:
    from extract_city_windows import windows

MAPS = Path(__file__).resolve().parents[1] / "assets/maps"


def transform(node):
    if "matrix" in node:
        return np.array(node["matrix"]).reshape(4, 4).T
    x, y, z, w = node.get("rotation", (0, 0, 0, 1))
    cross = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    out = np.eye(4)
    out[:3, :3] = (np.eye(3) + 2 * (w * cross + cross @ cross)) * node.get("scale", 1)
    out[:3, 3] = node.get("translation", 0)
    return out


class City:
    def __init__(self):
        with (MAPS / "city.glb").open("rb") as f:
            f.seek(12)
            size, _ = struct.unpack("<II", f.read(8))
            self.data = json.loads(f.read(size))
            f.read(8)
            self.buffer = f.read()

    def array(self, index):
        a = self.data["accessors"][index]
        view = self.data["bufferViews"][a["bufferView"]]
        dtype = np.dtype({5122: "<i2", 5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[a["componentType"]])
        width = {"SCALAR": 1, "VEC3": 3, "VEC2": 2}[a["type"]]
        values = np.ndarray((a["count"], width), dtype, self.buffer,
                          view.get("byteOffset", 0) + a.get("byteOffset", 0),
                          (view.get("byteStride", width * dtype.itemsize), dtype.itemsize))
        return np.maximum(values / np.iinfo(dtype).max, -1.) if a.get("normalized") else values

    def meshes(self):
        def walk(index, parent, pole=None):
            node = self.data["nodes"][index]
            world = parent @ transform(node)
            if re.fullmatch(r"LightPole(?:__\d+_|_\d+)?", node["name"]):
                pole = world[:3, 3]
            if "mesh" in node:
                for p in self.data["meshes"][node["mesh"]]["primitives"]:
                    points = self.array(p["attributes"]["POSITION"]) @ world[:3, :3].T + world[:3, 3]
                    material = self.data["materials"][p["material"]]["name"]
                    yield node["name"], material, points, self.array(p["indices"]).reshape(-1, 3), pole, p
            for child in node.get("children", []):
                yield from walk(child, world, pole)

        for root in self.data["scenes"][self.data.get("scene", 0)]["nodes"]:
            yield from walk(root, np.eye(4))


def vec(point):
    return point.round(3).tolist()


class Terrain:
    """Spatial index for downward samples and conservative pole clearance."""
    def __init__(self):
        self.cells = defaultdict(list)
        self.tiles = set()

    def add(self, triangles, ground, uv=None):
        for i, triangle in enumerate(triangles):
            lo, hi = triangle.min(0), triangle.max(0)
            if hi[1] < -.2 or lo[1] > 6 or (not ground and hi[1] < .3):
                continue
            # Atlas cells under the great majority of existing lamp heads.
            road = ground and tuple((uv[i].mean(0)*16).astype(int)) in {
                (13, 10), (14, 10), (13, 13), (14, 13)}
            if road and max(abs(lo[1]), abs(hi[1])) < .25:
                size = (hi-lo)[::2]
                axis = int(size.argmax())
                if 9 <= size[axis] <= 30 and 4.9 <= size[1-axis] <= 8.1:
                    self.tiles.add((axis, *np.round((hi+lo)[::2]/2, 2), round(size[1-axis]/2, 2)))
            for x in range(int((lo[0]-.5)//16), int((hi[0]+.5)//16)+1):
                for z in range(int((lo[2]-.5)//16), int((hi[2]+.5)//16)+1):
                    self.cells[x, z].append((lo, hi, triangle, ground, road))

    def sample(self, x, z, clearance=False):
        hits = []
        for lo, hi, t, ground, road in self.cells[int(x//16), int(z//16)]:
            if not ground:
                if clearance and lo[0]-.45 <= x <= hi[0]+.45 and lo[2]-.45 <= z <= hi[2]+.45:
                    return None
                continue
            if not (lo[0] <= x <= hi[0] and lo[2] <= z <= hi[2]):
                continue
            a = (t[1:, ::2]-t[0, ::2]).T
            if abs(np.linalg.det(a)) < 1e-6:
                continue
            b = np.linalg.solve(a, [x, z]-t[0, ::2])
            if b.min() >= -1e-5 and b.sum() <= 1.00001:
                hits.append((t[0, 1] + b @ (t[1:, 1]-t[0, 1]), road))
        return max(hits, default=None)

    def fill(self, lamps):
        occupied = [np.array(entry["pos"])[::2] for entry in lamps]
        # Sample along each straight road edge on a 30 m grid. Shift a
        # candidate by up to 5 m for blocked sidewalks or short end tiles.
        for axis, x, z, width in sorted(self.tiles):
            along = np.eye(2)[axis]
            tile = np.array([x, z])
            for offset in (0, -2.5, 2.5, -5, 5):
                coord = 30 * round(tile[axis]/30) + offset
                if abs(coord-tile[axis]) > 10:
                    continue
                center = tile.copy()
                center[axis] = coord
                if not all((self.sample(*(center+step*along)) or (0, False))[1]
                           for step in (-12, -6, 0, 6, 12)):
                    continue
                for side in (1, -1):
                    edge = center + side * (width+.65) * along[::-1]
                    if np.min(np.linalg.norm(occupied-edge, axis=1)) < 25:
                        continue
                    hit = self.sample(*edge, clearance=True)
                    if not hit or hit[1] or abs(hit[0]) > .25:
                        continue
                    base = np.array([edge[0], hit[0], edge[1]])
                    lamps.append(dict(type="street", procedural=True, pos=vec(base),
                                      head=vec(base+[0, 5.4, 0]), ground=vec(base), axis=axis))
                    occupied.append(edge)
                    break
                else:
                    continue
                break

    def cover_gaps(self, lamps):
        # Short roads can fail the 24 m continuous-road test. Start with
        # the worst remaining gap and try clear ground by the tile edge.
        tiles = np.array(sorted(self.tiles))
        centers = tiles[:, 1:3]
        while True:
            heads = np.array([e["head"] for e in lamps])[:, ::2]
            distances = np.linalg.norm(centers[:, None]-heads, axis=2).min(1)
            i = distances.argmax()
            if distances[i] <= 25:
                print(f"tiles={len(tiles)} max distance={distances[i]:.3f} m")
                return centers.tolist()
            axis, x, z, width = tiles[i]
            axis = int(axis)
            for offset in (0, 3, -3, 6, -6, 9, -9, 12, -12):
                for side in (-1, 1):
                    edge = centers[i] + np.roll([offset, side*(width+.65)], axis)
                    hit = self.sample(*edge, clearance=True)
                    if not hit or hit[1] or abs(hit[0]) > .25:
                        continue
                    base = np.array([edge[0], hit[0], edge[1]])
                    lamps.append(dict(type="street", procedural=True, pos=vec(base),
                                      head=vec(base+[0, 5.4, 0]), ground=vec(base), axis=axis))
                    break
                else:
                    continue
                break
            else:
                raise ValueError(f"No clear sidewalk near {x}, {z}")


def main():
    city = City()
    terrain = Terrain()
    lamps, signs = [], []
    for name, material, points, faces, pole, primitive in city.meshes():
        if pole is not None:
            top = points[points[:, 1] > points[:, 1].max()-.24]
            # The outboard end of the arm contains the lens.
            distance = np.linalg.norm((top-pole)[:, ::2], axis=1)
            head = top[distance > distance.max()-.5].mean(0)
            head[1] = top[:, 1].min()-.035
            lamps.append(dict(type="street", pos=vec(pole), head=vec(head)))
        elif material in ("MAT_BoulevardSigns", "MAT_Commercial_Signs"):
            lo, hi = points.min(0), points.max(0)
            signs.append(dict(type="sign", name=name, material=material,
                              pos=vec((lo+hi)/2), bounds=[vec(lo), vec(hi)]))
        else:
            ground = material == "MAT_Miami_Ground" and "Grass" not in name
            uv = city.array(primitive["attributes"]["TEXCOORD_0"])[faces] if ground else None
            terrain.add(points[faces], ground, uv)

    for lamp in lamps:
        x, _, z = lamp["head"]
        hit = terrain.sample(x, z)
        y = round(float(hit[0]), 3) if hit and abs(hit[0]) < .4 else lamp["pos"][1]
        lamp["ground"] = [x, y, z]
    original = len(lamps)
    terrain.fill(lamps)
    before = len(lamps)
    roads = terrain.cover_gaps(lamps)
    chunks = defaultdict(list)
    rng = random.Random(183)
    # Keep the original sign and lamp seeds stable.
    for entry in lamps[:before] + signs + lamps[before:]:
        x, _, z = entry["pos"]
        seed = rng.getrandbits(32)
        entry.update(seed=seed, group=(seed >> 16) % 8)
        chunks[f"{int(x//64)},{int(z//64)}"].append(entry)
    data = dict(version=1, chunk_size=64, chunks=chunks, roads=roads, windows=windows(city))
    with (MAPS / "city_lights.json").open("w") as file:
        json.dump(data, file, separators=(",", ":"))
        file.write("\n")
    print(f"model={original} procedural={len(lamps)-original} signs={len(signs)} chunks={len(chunks)}")


if __name__ == "__main__":
    main()
