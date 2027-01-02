"""Removes street furniture that came with a model: the food truck's stools and
sign. Any separate piece of the body that lies wholly outside the truck on that
side and below counter height is dropped, together with its vertices.

    python3 -I tools/remove_stray.py assets/vehicles

Run it after copying new models from the vehicle-models branch. Needs numpy.
"""
import json
import os
import struct
import sys

import numpy as np

# file: (node, pieces with every point left of this x and below this height go)
STRAY = {"food-truck-light.glb": ("food-truck_body", -0.75, 1.2)}
TYPES = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
PARTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def values(gltf, binary, number):
    accessor = gltf["accessors"][number]
    view = gltf["bufferViews"][accessor["bufferView"]]
    kind = np.dtype(TYPES[accessor["componentType"]])
    wide = PARTS[accessor["type"]]
    size = kind.itemsize * wide
    stride = view.get("byteStride", size)
    start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    rows = [binary[start + i * stride:start + i * stride + size] for i in range(accessor["count"])]
    return np.frombuffer(b"".join(rows), kind).reshape(-1, wide)


def pieces(points, triangles):
    """A label per triangle: triangles sharing a corner position are one piece."""
    weld = np.unique(np.round(points, 3), axis=0, return_inverse=True)[1].ravel()
    parent = list(range(weld.max() + 1))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for corners in weld[triangles]:
        first = find(corners[0])
        for other in corners[1:]:
            parent[find(other)] = first
    return np.array([find(a) for a in weld[triangles[:, 0]]])


def add(gltf, binary, array, like):
    binary += b"\0" * (-len(binary) % 4)
    gltf["bufferViews"].append({"buffer": 0, "byteOffset": len(binary), "byteLength": array.nbytes})
    binary += array.tobytes()
    accessor = {k: v for k, v in like.items() if k not in ("byteOffset", "min", "max")}
    accessor.update(bufferView=len(gltf["bufferViews"]) - 1, count=len(array))
    if "min" in like:
        accessor.update(min=array.min(0).tolist(), max=array.max(0).tolist())
    gltf["accessors"].append(accessor)
    return len(gltf["accessors"]) - 1


def clean(path, node_name, left_of, below):
    data = open(path, "rb").read()
    length = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + length])
    binary = bytearray(data[28 + length:])
    node = next(n for n in gltf["nodes"] if n.get("name") == node_name)
    assert "rotation" not in node and "scale" not in node
    shift = np.array(node.get("translation", [0, 0, 0]))
    removed = 0
    for primitive in gltf["meshes"][node["mesh"]]["primitives"]:
        points = values(gltf, bytes(binary), primitive["attributes"]["POSITION"]) + shift
        triangles = values(gltf, bytes(binary), primitive["indices"]).reshape(-1, 3).astype(int)
        label = pieces(points, triangles)
        keep = np.ones(len(triangles), bool)
        for piece in np.unique(label):
            mine = points[triangles[label == piece].ravel()]
            if mine[:, 0].max() < left_of and mine[:, 1].max() < below:
                keep[label == piece] = False
        if keep.all():
            continue
        removed += int((~keep).sum())
        used = np.unique(triangles[keep])
        for name, number in primitive["attributes"].items():
            array = values(gltf, bytes(binary), number)[used].copy()
            primitive["attributes"][name] = add(gltf, binary, array, gltf["accessors"][number])
        indices = np.searchsorted(used, triangles[keep]).astype("<u4").reshape(-1, 1)
        like = dict(gltf["accessors"][primitive["indices"]], componentType=5125)
        primitive["indices"] = add(gltf, binary, indices, like)
    if not removed:
        return 0
    # Drop the data nothing points at any more.
    wanted = sorted({n for mesh in gltf["meshes"] for p in mesh["primitives"]
                     for n in [p["indices"], *p["attributes"].values()]})
    gltf["accessors"] = [gltf["accessors"][n] for n in wanted]
    for mesh in gltf["meshes"]:
        for p in mesh["primitives"]:
            p["indices"] = wanted.index(p["indices"])
            p["attributes"] = {k: wanted.index(v) for k, v in p["attributes"].items()}
    assert not any("bufferView" in image for image in gltf.get("images", []))
    packed = bytearray()
    views = []
    order = {}
    for accessor in gltf["accessors"]:
        number = accessor["bufferView"]
        if number not in order:
            view = gltf["bufferViews"][number]
            start = view.get("byteOffset", 0)
            packed += b"\0" * (-len(packed) % 4)
            order[number] = len(views)
            views.append(dict(view, byteOffset=len(packed)))
            packed += binary[start:start + view["byteLength"]]
        accessor["bufferView"] = order[number]
    packed += b"\0" * (-len(packed) % 4)
    gltf["bufferViews"] = views
    gltf["buffers"] = [{"byteLength": len(packed)}]
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as out:
        out.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(packed)))
        out.write(struct.pack("<I4s", len(text), b"JSON") + text)
        out.write(struct.pack("<I4s", len(packed), b"BIN\0") + bytes(packed))
    return removed


if __name__ == "__main__":
    for name, rule in STRAY.items():
        print(name, "removed triangles:", clean(os.path.join(sys.argv[1], name), *rule))
