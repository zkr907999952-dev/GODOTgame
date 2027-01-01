"""Bake sidewalk sites after the population, lighting and traffic maps are updated."""

import json

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd

from build_city_population import ORIGIN, PINK, ROAD, SIZE, terrain
from extract_city_lights import City, MAPS


def pixel(point):
    return tuple(((np.array(point)[::2] - ORIGIN) * 2).astype(int))


def exclusions():
    # Half-metre raster. Keep the whole footprint clear of through routes.
    mask = Image.new("L", SIZE)
    draw = ImageDraw.Draw(mask)
    nodes = json.loads((MAPS / "city_population.json").read_text())["nodes"]
    for node in nodes:
        start = pixel(node["pos"])
        for index in node["links"]:
            draw.line([start, pixel(nodes[index]["pos"])], 1, 5)
    traffic = json.loads((MAPS / "city_traffic.json").read_text())
    for lane in traffic["lanes"] + traffic["connectors"]:
        draw.line([pixel(p) for p in lane["points"]], 1, 11)
    for crossing in traffic["crosswalks"]:
        draw.polygon([pixel([x, 0, z]) for x, z in crossing["polygon"]], 1)
    for chunk in json.loads((MAPS / "city_lights.json").read_text())["chunks"].values():
        for entry in chunk:
            if entry["type"] == "street":
                x, y = pixel(entry["pos"])
                draw.ellipse((x - 6, y - 6, x + 6, y + 6), 1)
    for _, material, points, faces, pole, _ in City().meshes():
        if material == "MAT_Trees" or pole is not None:
            for tri in points[faces]:
                if tri[:, 1].min() < 2:
                    draw.polygon([pixel(p) for p in tri], 1)
    return np.asarray(mask, bool)


def build():
    height, kind, walls, _, _ = terrain()
    valid = (kind == PINK) & ~walls & ~exclusions()
    safe = nd.binary_erosion(valid, structure=np.ones((3, 3)))
    distance, closest = nd.distance_transform_edt(kind != ROAD, return_indices=True)
    rows = np.argwhere(safe & (distance < 11) & (height > -0.1) & (height < 0.6))
    np.random.default_rng(212).shuffle(rows)
    sites = []
    for y, x in rows:
        if not safe[y, x]:
            continue
        v, u = closest[:, y, x]
        if min(abs(v - y), abs(u - x)) > 1:
            continue
        # Check a 2.5 x 1.5 m rectangle parallel to the dominant curb axis.
        dy, dx = (2, 1) if abs(u - x) > abs(v - y) else (1, 2)
        area = np.s_[y - dy:y + dy + 1, x - dx:x + dx + 1]
        if not valid[area].all() or np.ptp(height[area]) > 0.07:
            continue
        wx, wz = ORIGIN + np.array([x + 0.5, y + 0.5]) / 2
        yaw = np.arctan2(u - x, v - y)
        sites.append([float(wx), round(float(height[y, x]), 3), float(wz), round(float(yaw), 3)])
        safe[max(0, y - 29):y + 30, max(0, x - 29):x + 30] = False
    (MAPS / "city_streets.json").write_text(json.dumps(sites, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    build()
