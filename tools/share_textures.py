"""Moves the textures out of the vehicle GLBs into one shared folder.

Most textures are used by several files (a model and its first-person copy,
colour variants), and Godot would store a copy for each. Colour maps keep their
size; normal and roughness maps, which are barely visible, are halved.

    python3 -I tools/share_textures.py assets/vehicles

Run it after copying new models from the vehicle-models branch. Needs Pillow.
"""
import hashlib
import io
import json
import os
import struct
import sys

from PIL import Image

MAP_SIZE = 512
IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/normal_map={normal}
mipmaps/generate=true
"""


def read(path):
    data = open(path, "rb").read()
    length = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + length])
    return gltf, data[28 + length:]


def write(path, gltf, binary):
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    binary += b"\0" * (-len(binary) % 4)
    total = 28 + len(text) + len(binary)
    with open(path, "wb") as out:
        out.write(struct.pack("<4sII", b"glTF", 2, total))
        out.write(struct.pack("<I4s", len(text), b"JSON") + text)
        out.write(struct.pack("<I4s", len(binary), b"BIN\0") + binary)


def kinds(gltf):
    """What each image is used for: base, normal or other."""
    out = {}
    for material in gltf.get("materials", []):
        pbr = material.get("pbrMetallicRoughness", {})
        for kind, slot in [("other", pbr.get("metallicRoughnessTexture")),
                           ("other", material.get("occlusionTexture")),
                           ("normal", material.get("normalTexture")),
                           ("base", material.get("emissiveTexture")),
                           ("base", pbr.get("baseColorTexture"))]:
            if slot:
                out[gltf["textures"][slot["index"]]["source"]] = kind
    return out


def share(path, folder):
    gltf, binary = read(path)
    images = gltf.get("images", [])
    taken = {image["bufferView"] for image in images if "bufferView" in image}
    if not taken:
        return
    used = kinds(gltf)
    views = gltf["bufferViews"]
    for number, image in enumerate(images):
        view = views[image["bufferView"]]
        start = view.get("byteOffset", 0)
        raw = binary[start:start + view["byteLength"]]
        kind = used.get(number, "base")
        ending = "png" if raw[:4] == b"\x89PNG" else "jpg"
        name = "%s_%s.%s" % (kind, hashlib.sha1(raw).hexdigest()[:10], ending)
        target = os.path.join(folder, name)
        if not os.path.exists(target):
            picture = Image.open(io.BytesIO(raw))
            if kind != "base" and max(picture.size) > MAP_SIZE:
                picture.thumbnail((MAP_SIZE, MAP_SIZE), Image.LANCZOS)
                picture.save(target, quality=90)
            else:
                open(target, "wb").write(raw)
            open(target + ".import", "w").write(IMPORT.format(normal=1 if kind == "normal" else 0))
        image.clear()
        image["uri"] = "textures/" + name
    # Close the gaps the pictures leave in the binary part.
    packed = bytearray()
    index = {}
    kept = []
    for number, view in enumerate(views):
        if number in taken:
            continue
        start = view.get("byteOffset", 0)
        packed += b"\0" * (-len(packed) % 4)
        index[number] = len(kept)
        kept.append(dict(view, byteOffset=len(packed)))
        packed += binary[start:start + view["byteLength"]]
    for accessor in gltf["accessors"]:
        assert "sparse" not in accessor
        accessor["bufferView"] = index[accessor["bufferView"]]
    gltf["bufferViews"] = kept
    packed += b"\0" * (-len(packed) % 4)
    gltf["buffers"] = [{"byteLength": len(packed)}]
    write(path, gltf, bytes(packed))


def main():
    source = sys.argv[1]
    folder = os.path.join(source, "textures")
    os.makedirs(folder, exist_ok=True)
    for name in sorted(os.listdir(source)):
        if name.endswith(".glb"):
            share(os.path.join(source, name), folder)


if __name__ == "__main__":
    main()
