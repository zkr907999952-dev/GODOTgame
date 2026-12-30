#!/usr/bin/env python3
"""Normalize preview manifests and read rest bounds from GLB headers."""
import argparse
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
KITS = Path("/workspace/notes/wip/npc_mpfb")
CATEGORIES = {
    "female": {
        "office": "office_suit gallery executive rosewood city reception merlot",
        "student": "college denim_day skate tennis",
        "worker": "cafe studio cycle",
        "police": "",
        "nude_bikini": "base bikini nude nude_heels azure citrus regatta riviera micro",
    },
    "male": {
        "office": ("Office", "Business", "Smart casual"),
        "student": ("Casual", "Sport"),
        "worker": ("Construction", "Firefighter", "Lifeguard", "Supervisor"),
        "police": ("Police",),
        "nude_bikini": ("Beach", "nude_fit"),
    },
}
SWIM = set("CoralTop CoralBrief Triangle String Bandeau HighCut Racer Surf Plunge Petal PetalTie Trunks".split())
RULES = ("requires_any", "requires_all", "excludes", "shoe_options")


def glb_header(stream):
    stream.seek(12)
    size = struct.unpack("<I", stream.read(4))[0]
    stream.seek(20)
    return json.loads(stream.read(size))


def rest_min_y(doc):
    return min(doc["accessors"][primitive["attributes"]["POSITION"]]["min"][1]
               for mesh in doc["meshes"] for primitive in mesh["primitives"])


def normalize(data, sex, catalog, folder):
    def ns(name):
        return f"{sex}:{name}"

    parts = data["parts"]
    body = "Vera" if sex == "female" else "Atlas"
    body_age = parts[body]["age"] if sex == "female" else data["body_variants"][body]["age"]
    mask_names = parts[body].get("masks", {})
    accessory_slots = data.get("accessory_rules", {}).get("slots", {})
    catalog["accessory_slots"][sex] = list(accessory_slots)
    categories = {
        name: category for category, names in CATEGORIES[sex].items()
        for name in (names.split() if isinstance(names, str) else names)
    }
    for name, part in parts.items():
        slot = part.get("slot", part["category"])
        if name == "HiVis" and slot == "top":
            slot = "outerwear"  # Layered over Tee in worker_f.
        if slot in ("dress", "suit"):
            slot = "full_body"
        tags = [part["category"]]
        if name in SWIM:
            tags.append("swimwear")
        if name == "CoralBrief":
            tags.append("underwear")
        mask = part.get("mask", name if name in mask_names else None)
        with (folder / part["file"]).open("rb") as stream:
            min_y = rest_min_y(glb_header(stream))
        record = {
            "min_y": min_y,
            "sex": sex, "slot": slot, "tags": tags, "tris": part["tris"],
            "tints": list(part.get("tints", {})) if part.get("tintable", True) else [],
            "bodies": [ns(b) for b in part.get("compatible_bodies", [body])],
            "path": f"res://assets/npc/parts/{sex}/{Path(part['file']).name}",
            "masks": [mask] if mask else [],
        }
        for rule in RULES:
            if part.get(rule):
                record[rule] = [ns(p) for p in part[rule]]
        if sex == "male" and slot == "headgear":
            record["requires_all"] = [ns("Part")]
        catalog["parts"][ns(name)] = record

    for name, preset in data["presets"].items():
        outfit = [body] + [p for p in preset["parts"] if p != body]
        category = preset.get("category", categories.get(name, "tourist"))
        age = preset.get("age", body_age)
        record = {
            "sex": sex, "category": category, "age": age if age >= 23 else body_age,
            "body": ns(body), "parts": [ns(p) for p in outfit],
            "no_underwear": preset.get("no_underwear", name in ("nude", "nude_heels", "nude_fit")),
            "mask_parts": [ns(p) for p in preset.get("mask_parts", outfit if sex == "male" else [])],
            "shape_weights": preset["shape_weights"],
        }
        if sex == "male":
            assert preset["build"] == "Fit"
            record["build"] = "Fit"
            if name == "nude_fit":
                record["shape_weights"] = {"NudeAthletic": 1}
        if name in data.get("accessory_rules", {}).get("preset_exceptions", {}):
            record["requirement_exceptions"] = [ns("Navel")]
        catalog["presets"][ns(name)] = record


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--female", type=Path, default=KITS / "kit_v5/manifest.json")
    parser.add_argument("--male", type=Path, default=KITS / "kit_male_v1/manifest.json")
    parser.add_argument("--output", type=Path, default=ROOT / "assets/npc/npc_catalog.json")
    args = parser.parse_args()
    catalog = {
        "version": 1, "triangle_limit": 20000, "max_accessories": 3,
        "exclusive_slots": {"full_body": ["top", "bottom", "insert"]},
        "accessory_slots": {}, "parts": {}, "presets": {},
    }
    for sex in ("female", "male"):
        manifest = getattr(args, sex)
        normalize(json.loads(manifest.read_text()), sex, catalog, manifest.parent)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(catalog, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    main()
