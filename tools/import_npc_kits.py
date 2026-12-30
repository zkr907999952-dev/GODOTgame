#!/usr/bin/env python3
"""Import the pedestrian kits. Requires Pillow. Run Godot --import afterwards."""
import base64
import hashlib
import io
import json
import os
import struct
import subprocess
import sys
import zlib

from PIL import Image

from build_npc_catalog import KITS, ROOT, glb_header, rest_min_y

OUT = ROOT / "assets/npc"
written = set()


def write(path, data):
    written.add(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)


def texture(data):
    image = Image.open(io.BytesIO(data)).convert("RGBA")
    opaque = image.getextrema()[3] == (255, 255)
    image.thumbnail((1024, 1024), Image.Resampling.LANCZOS)
    stream = io.BytesIO()
    if opaque:
        image.convert("RGB").save(stream, "JPEG", quality=88, optimize=True)
    else:
        image.save(stream, "PNG", optimize=True)
    raw = stream.getvalue()
    name = hashlib.sha256(raw).hexdigest()[:24] + (".jpg" if opaque else ".png")
    path = OUT / "textures" / name
    write(path, raw)
    return path


def glb(source, dest):
    raw = source.read_bytes()
    stream = io.BytesIO(raw)
    doc = glb_header(stream)
    binary = raw[stream.tell()+8:]
    views = doc["bufferViews"]
    removed = set()
    for image in doc.get("images", []):
        view_id = image.pop("bufferView")
        removed.add(view_id)
        view = views[view_id]
        start = view.get("byteOffset", 0)
        path = texture(binary[start:start+view["byteLength"]])
        image.pop("mimeType", None)
        image["uri"] = os.path.relpath(path, dest.parent)
    if removed:
        # Repack without changing accessor indices, including sparse morph targets.
        buf = bytearray()
        for i, view in enumerate(views):
            start = view.get("byteOffset", 0)
            if i in removed:
                views[i] = {"buffer": 0, "byteLength": 4, "byteOffset": 0}
                continue
            view["byteOffset"] = len(buf)
            buf.extend(binary[start:start+view["byteLength"]])
            buf.extend(bytes(-len(buf) % 4))
        binary = buf
        doc["buffers"][0]["byteLength"] = len(buf)
        header = json.dumps(doc, separators=(",", ":")).encode()
        header += b" " * (-len(header) % 4)
        raw = (struct.pack("<4sIII4s", b"glTF", 2, 28+len(header)+len(buf), len(header), b"JSON")
               + header + struct.pack("<I4s", len(buf), b"BIN\0") + buf)
    write(dest, raw)
    # No generated LODs on skinned meshes. Several solid fabrics lack UVs.
    config = dest.with_suffix(".glb.import")
    settings = config.read_text() if config.exists() else '[remap]\nimporter="scene"\n[params]\n'
    for option in ("ensure_tangents", "generate_lods", "create_shadow_meshes"):
        key = "meshes/" + option + "="
        if key not in settings:
            settings += key + "false\n"
        settings = settings.replace(key + "true", key + "false")
    if not config.exists() or config.read_text() != settings:
        config.write_text(settings)
    return doc, binary


def triangle_keys(doc, binary):
    # Godot changes both vertex and triangle order. Use a winding-independent
    # checksum of the original float bits. Require a bijection on both ends.
    def accessor(index):
        a = doc["accessors"][index]
        view = doc["bufferViews"][a["bufferView"]]
        assert not view.get("byteStride")
        return a, view.get("byteOffset", 0) + a.get("byteOffset", 0)

    primitive = doc["meshes"][0]["primitives"][0]
    a, offset = accessor(primitive["attributes"]["POSITION"])
    assert a["componentType"] == 5126
    hashes = []
    for i in range(a["count"]):
        x, y, z = struct.unpack_from("<III", binary, offset + 12*i)
        hashes.append(((x ^ (x >> 16))*73856093 ^ (y ^ (y >> 16))*19349663 ^ (z ^ (z >> 16))*83492791) & 0xffffffff)
    a, offset = accessor(primitive["indices"])
    fmt = {5123: "H", 5125: "I"}[a["componentType"]]
    ids = struct.unpack_from(f"<{a['count']}{fmt}", binary, offset)
    keys = [sum(hashes[j] for j in ids[i:i+3]) & 0xffffffff for i in range(0, len(ids), 3)]
    assert len(keys) == len(set(keys))
    return keys


def kit(sex, folder):
    data = json.loads((folder / "manifest.json").read_bytes())
    parts = data["parts"]
    used = set()
    for key in ("presets", "random_combinations", "random_combos"):
        for combo in data.get(key, {}).values():
            used.update(combo["parts"])
            if "body" in combo:
                used.add(combo["body"])
    slots = data.get("accessory_rules", {}).get("slots", {})
    for name, part in parts.items():
        slot = part.get("slot", part["category"])
        if slot in slots or slot in ("body", "hair"):
            used.add(name)
    print(sex, "skipped", sorted(parts.keys() - used))
    for name in sorted(used):
        source = folder / parts[name]["file"]
        doc, binary = glb(source, OUT / "parts" / sex / source.name)
        if parts[name]["category"] != "body":
            continue
        keys = triangle_keys(doc, binary)
        count = len(keys)
        masks = parts[name].get("masks") or json.loads((folder / "masks.json").read_bytes())["hide_triangles"]
        for values in masks.values():
            assert all(0 <= i < count for i in values)
        packed = struct.pack(f"<{count}I", *keys)
        payload = {"triangles": count, "keys": base64.b64encode(packed).decode(), "masks": masks}
        write(OUT / "masks" / (sex + ".json"), json.dumps(payload, separators=(",", ":")).encode())


def main():
    kit("female", KITS / "kit_v5")
    kit("male", KITS / "kit_male_v1")
    lod = KITS / "lod_far"
    manifest = json.loads((lod / "manifest.json").read_bytes())
    for record in manifest["files"]:
        path = lod / record["path"]
        doc, _ = glb(path, OUT / "lod" / path.name)
        record["min_y"] = rest_min_y(doc)
    write(OUT / "lod/manifest.json", (json.dumps(manifest, indent=2) + "\n").encode())
    subprocess.run([sys.executable, ROOT / "tools/build_npc_catalog.py"], check=True)
    for folder in sorted({p.parent for p in written}):
        files = [p for p in written if p.parent == folder]
        print(folder.relative_to(OUT), len(files), sum(p.stat().st_size for p in files),
              "deflated", sum(len(zlib.compress(p.read_bytes(), 9)) for p in files))


if __name__ == "__main__":
    main()
