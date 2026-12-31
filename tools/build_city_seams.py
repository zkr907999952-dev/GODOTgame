#!/usr/bin/env python3
"""Bake GB-200 repairs from the archived diagnostics (NumPy, Shapely >= 2.1).

Export the existing paving triangles with tools/save_city_seams.gd --
--export-paving <paving.bin> before running. Pass the resulting bake JSON
back to the Godot cooker to save the two prebuilt resources.
Working format is diagnostic (X, -Z, Y); the cooker converts to Godot.
"""
import argparse
import csv
import json
from collections import defaultdict
from pathlib import Path

import numpy as np
import shapely
from shapely.geometry import LineString, Point, Polygon


def polygons(geometry):
    if isinstance(geometry, Polygon):
        if not geometry.is_empty:
            yield geometry
    elif hasattr(geometry, "geoms"):
        for part in geometry.geoms:
            yield from polygons(part)


def endpoints(polygon):
    points = np.asarray(polygon.exterior.coords)
    _, _, axes = np.linalg.svd(points - points.mean(0), full_matrices=False)
    projection = points @ axes[0]
    return points[[projection.argmin(), projection.argmax()]]


def xy(point):
    return np.asarray(point) * [1, -1]


def ray_hits(origin, direction, faces):
    a = faces[:, 0]
    e1, e2 = faces[:, 1] - a, faces[:, 2] - a
    p = np.cross(direction, e2)
    det = np.einsum("ij,ij->i", e1, p)
    inv = np.divide(1, det, where=abs(det) > 1e-10, out=np.zeros_like(det))
    q = np.cross(origin - a, e1)
    u = np.einsum("ij,ij->i", origin - a, p) * inv
    v = (q @ direction) * inv
    t = np.einsum("ij,ij->i", e2, q) * inv
    return np.any((inv != 0) & (u >= -1e-5) & (v >= -1e-5) &
                  (u + v <= 1.00001) & (t >= 0) & (t <= 1))


class Bake:
    def __init__(self, directory, paving_faces):
        self.directory = directory
        source = np.load(directory / "ground.npz")
        self.tri = source["T"].astype(float)
        self.uv = source["UV"]
        self.mat = source["M"]
        names = np.array(json.loads((directory / "ground_names.json").read_text()))
        self.owner = names[source["O"]]
        self.footprints = shapely.polygons(self.tri[:, :, :2])
        self.ground = np.flatnonzero(shapely.area(self.footprints) > 1e-9)
        self.tree = shapely.STRtree(self.footprints[self.ground])
        paving = np.fromfile(paving_faces, dtype="<f4").reshape(-1, 3, 3)
        paving = paving[:, :, [0, 2, 1]].astype(float) * [1, -1, 1]
        self.walls = np.concatenate((np.load(directory / "walls.npy"), paving)).astype(float)
        bounds = np.column_stack((self.walls[:, :, :2].min(1), self.walls[:, :, :2].max(1)))
        self.wall_tree = shapely.STRtree(shapely.box(*bounds.T))
        self.union = shapely.from_wkb((directory / "union_imported.wkb").read_bytes())
        self.paving = shapely.union_all(shapely.polygons(paving[:, :, :2]))
        self.surfaces = defaultdict(list)
        self.coverage = {}

    def interpolate(self, index, points):
        tri = self.tri[index]
        bary = np.linalg.solve((tri[1:, :2] - tri[0, :2]).T, (points - tri[0, :2]).T).T
        weights = np.column_stack((1 - bary.sum(1), bary))
        return weights @ tri[:, 2], weights @ self.uv[index]

    def top(self, point, owners):
        candidates = self.ground[self.tree.query(Point(point), predicate="intersects")]
        hits = [(self.interpolate(i, point[None])[0][0], i) for i in candidates
                if self.owner[i] in owners]
        return max(hits, default=None)

    def emit(self, points, heights, donor, kind):
        # Stay inside the donor atlas island even on wider gaps and sloped skirts.
        footprint = self.footprints[donor]
        source = np.array([p if footprint.covers(Point(p)) else
                           shapely.shortest_line(Point(p), footprint).coords[-1] for p in points])
        _, uv = self.interpolate(donor, source)
        xyz = np.column_stack((points, heights))
        for vertex, texcoord in zip(xyz, uv):
            self.surfaces[f"{kind}:{self.mat[donor]}"].append(
                [*np.round(vertex, 7), texcoord[0], 1 - texcoord[1]])

    def floor(self, geometry, owners):
        probes = []
        for poly in polygons(geometry):
            if poly.area < 1e-9:
                continue
            # Split long edges so the texture donor follows local road/sidewalk UVs.
            triangles = shapely.constrained_delaunay_triangles(poly.segmentize(.8))
            for face in triangles.geoms:
                points = np.asarray(face.exterior.coords)[:3]
                center = Point(points.mean(0))
                candidates = self.ground[self.tree.query(center, predicate="dwithin", distance=.4)]
                candidates = [i for i in candidates if self.owner[i] in owners and self.mat[i] not in (5, 9)]
                if not candidates:
                    raise ValueError(f"No floor texture donor at {center}")
                distances = shapely.distance(self.footprints[candidates], center)
                donor = candidates[int(distances.argmin())]
                heights, _ = self.interpolate(donor, points)
                # Clamp extrapolation outside the source face, e.g. across a sloping curb.
                heights = np.clip(heights, self.tri[donor, :, 2].min(), self.tri[donor, :, 2].max()) - .004
                # Godot front faces are clockwise. The diagnostic XY plane maps to Godot X/-Z.
                if face.exterior.is_ccw:
                    points, heights = points[::-1], heights[::-1]
                self.emit(points, heights, donor, "floor")
                probes.append([*points.mean(0), float(heights.mean())])
        return probes

    def floors(self, report):
        holes = [Polygon(ring) for poly in polygons(self.union) for ring in poly.interiors]
        holes = [hole for hole in holes if hole.area >= .00005 and hole.length >= 1]
        pairs = np.array([endpoints(hole) for hole in holes])
        imported = json.loads((self.directory / "imported_seams.json").read_text())
        for i, seam in enumerate(report["gaps"], 1):
            pair = np.array([xy(seam[key]) for key in ("a", "b")])
            errors = np.minimum(np.linalg.norm(pairs - pair, axis=(1, 2)),
                                np.linalg.norm(pairs[:, ::-1] - pair, axis=(1, 2)))
            nearest = int(errors.argmin())
            assert errors[nearest] < .016, (i, errors[nearest])
            # Interior rings can enclose islands from other union components.
            hole = holes[nearest].difference(self.union)
            exposed = hole.difference(self.paving)
            # Recover the untruncated donor inventory from the matching imported diagnostic.
            original = next(row for row in imported if row["a"] == seam["a"] and row["b"] == seam["b"])
            probes = self.floor(exposed, set(original["owners"]))
            self.coverage[f"G{i}"] = {
                "status": "floor" if probes else "existing_paving",
                "probes": probes,
                "overlap_area": exposed.intersection(self.union).area + exposed.intersection(self.paving).area,
                "existing_paving_area": hole.area - exposed.area,
            }
        wide = report["wide"][0]
        pair = np.array([xy(wide[key]) for key in ("a", "b")])
        errors = np.minimum(np.linalg.norm(pairs - pair, axis=(1, 2)),
                            np.linalg.norm(pairs[:, ::-1] - pair, axis=(1, 2)))
        assert errors.min() < .016
        hole = holes[int(errors.argmin())].difference(self.union).difference(self.paving)
        rich, garden, water, house = wide["owners"]
        adjacent = [shapely.union_all(self.footprints[self.owner == name]) for name in (rich, garden)]
        protected = shapely.union_all(self.footprints[np.isin(self.owner, [water, house])])
        # The reported hole includes the inward-facing villa perimeter. Only
        # bridge the strip bounded by the two separately authored ground meshes.
        strip = hole.intersection(adjacent[0].buffer(.48)).intersection(adjacent[1].buffer(.48))
        strip = strip.difference(protected.buffer(.015))
        # Keep only the pieces between opposing boundaries, excluding recesses
        # where both closest ground points are on the same side of the opening.
        facing = []
        for poly in polygons(strip):
            for cell in shapely.constrained_delaunay_triangles(poly.segmentize(.3)).geoms:
                center = cell.centroid
                directions = [np.asarray(shapely.shortest_line(center, ground).coords[-1])
                              - np.asarray(center.coords[0]) for ground in adjacent]
                distances = [np.linalg.norm(d) for d in directions]
                if sum(distances) <= .49 and directions[0] @ directions[1] < -.5 * np.prod(distances):
                    facing.append(cell)
        strip = shapely.union_all(facing)
        self.coverage["VillaStrip"] = {"status": "floor", "probes": self.floor(strip, {rich, garden}),
                                       "repair_area": strip.area, "excluded_area": hole.area - strip.area}

    def skirts(self, report):
        edges = json.loads((self.directory / "height_edges.json").read_text())
        for i, seam in enumerate(report["height"], 1):
            key = f"H{i}"
            owners = set(seam["owners"])
            axis = LineString([xy(seam["a"]), xy(seam["b"])])
            probes, closed = [], []
            covered = []
            for edge in edges:
                if not edge["step"] or set(edge["owners"]) != owners or abs(edge["dh"]) >= .6:
                    continue
                ab = np.array([xy([edge[k][0], edge[k][2]]) for k in ("a", "b")])
                line = LineString(ab)
                if not axis.buffer(.13, cap_style="flat").covers(line.interpolate(.5, normalized=True)):
                    continue
                along = (ab[1] - ab[0]) / line.length
                normal = np.array([-along[1], along[0]])
                if abs(along @ (np.diff(np.asarray(axis.coords), axis=0)[0] / axis.length)) < .995:
                    continue
                for segment in shapely.get_parts(line.difference(shapely.union_all(covered).buffer(.008, cap_style="flat"))):
                    if segment.length < .006:
                        continue
                    nodes = np.array([segment.interpolate(t, normalized=True).coords[0]
                                      for t in np.linspace(0, 1, max(2, int(np.ceil(segment.length / .32)) + 1))])
                    for a, b in zip(nodes[:-1], nodes[1:]):
                        midpoint = (a + b) * .5
                        left = self.top(midpoint + normal * .008, owners)
                        right = self.top(midpoint - normal * .008, owners)
                        if not left or not right or abs(left[0] - right[0]) < .014:
                            continue
                        if self.owner[left[1]] == self.owner[right[1]]:
                            continue
                        origin = np.r_[midpoint - normal * .04, (left[0] + right[0]) * .5]
                        ray = np.r_[normal * .08, 0.]
                        candidates = self.wall_tree.query(LineString([origin[:2], (origin + ray)[:2]]))
                        if ray_hits(origin, ray, self.walls[candidates]):
                            closed.append([origin.tolist(), (origin + ray).tolist()])
                            covered.append(LineString([a, b]))
                            continue
                        # Embed top and bottom into their respective terrain edges.
                        side = normal if left[0] > right[0] else -normal
                        high, low = (left[1], right[1]) if left[0] > right[0] else (right[1], left[1])
                        upper = np.array([a, b]) + side * .012
                        lower = np.array([a, b]) - side * .012
                        upper_h = self.interpolate(high, upper)[0] + .014
                        lower_h = self.interpolate(low, lower)[0] - .02
                        quad = np.array([upper[0], upper[1], lower[1], lower[0]])
                        y = np.array([upper_h[0], upper_h[1], lower_h[1], lower_h[0]])
                        for face in ([0, 1, 2], [0, 2, 3]):
                            self.emit(quad[face], y[face], low, "skirt")
                        covered.append(LineString([a, b]))
                        probes.append([origin.tolist(), (origin + ray).tolist()])
            status = "skirt" if probes else "already_closed"
            if not probes and not closed:
                raise ValueError(f"No verifiable segments for {key}")
            self.coverage[key] = {"status": status, "probes": probes, "closed_probes": closed}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("diagnostics", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--paving-faces", type=Path, required=True)
    args = parser.parse_args()
    bake = Bake(args.diagnostics, args.paving_faces)
    report = json.loads((args.diagnostics / "final_seams.json").read_text())
    bake.floors(report)
    bake.skirts(report)
    with (args.diagnostics / "SEAMS.csv").open(newline="") as stream:
        inventory = {row["id"] for row in csv.DictReader(stream)}
    assert inventory == bake.coverage.keys() - {"VillaStrip"}
    args.output.write_text(json.dumps({"surfaces": bake.surfaces, "coverage": bake.coverage},
                                     separators=(",", ":")) + "\n")
    for status in ("floor", "skirt", "already_closed", "existing_paving"):
        print(status, sum(row["status"] == status for row in bake.coverage.values()))
    print("villa", {k: v for k, v in bake.coverage["VillaStrip"].items() if k != "probes"})
    print("triangles", {key: len(vertices) // 3 for key, vertices in bake.surfaces.items()})


if __name__ == "__main__":
    main()
