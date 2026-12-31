"""Collects the source models: joins split ZIPs, unpacks nested ZIPs, lists everything.
Plain Python. Usage: prepare.py SOURCE_DIR WORK_DIR"""
import io, json, os, re, shutil, sys, zipfile

MODELS = (".glb", ".gltf")
UNSUPPORTED = (".fbx", ".obj", ".blend", ".dae", ".stl", ".usdz", ".rar", ".7z")
LIMIT = 2_000_000_000  # total unpacked bytes

def main(src, work):
    out = os.path.join(work, "models")
    os.makedirs(out, exist_ok=True)
    listing = {"models": [], "unsupported": [], "errors": []}
    seen, total = {}, [0]

    def add(name, data):
        base, ext = os.path.splitext(os.path.basename(name))
        base = re.sub(r"[^A-Za-z0-9._ -]", "_", base)
        seen[base.lower()] = seen.get(base.lower(), 0) + 1
        if seen[base.lower()] > 1:
            base = f"{base}_{seen[base.lower()]}"
        with open(os.path.join(out, base + ext.lower()), "wb") as f:
            f.write(data)
        listing["models"].append({"file": base + ext.lower(), "from": name})

    def visit(name, data, depth):
        low = name.lower()
        if low.endswith(".zip"):
            if depth > 4:
                listing["errors"].append(f"{name}: ZIP nested too deeply")
                return
            try:
                with zipfile.ZipFile(io.BytesIO(data)) as z:
                    for info in z.infolist():
                        if info.is_dir() or "__MACOSX" in info.filename:
                            continue
                        total[0] += info.file_size
                        if total[0] > LIMIT:
                            raise ValueError("unpacked size limit exceeded")
                        visit(info.filename, z.read(info), depth + 1)
            except Exception as e:
                listing["errors"].append(f"{name}: {e}")
        elif low.endswith(MODELS):
            add(name, data)
            if low.endswith(".gltf"):
                listing["errors"].append(f"{name}: .gltf with external files is not supported, use .glb")
        elif low.endswith(UNSUPPORTED):
            listing["unsupported"].append(name)

    split = {}
    for root, _, files in os.walk(src):
        for f in sorted(files):
            path = os.path.join(root, f)
            m = re.match(r"(.*\.zip)\.(\d+)$", f, re.I)
            if m:
                split.setdefault(os.path.join(root, m.group(1)), []).append((int(m.group(2)), path))
            elif not f.startswith("."):
                with open(path, "rb") as fh:
                    visit(f, fh.read(), 0)
    for name, parts in split.items():
        visit(os.path.basename(name), b"".join(open(p, "rb").read() for _, p in sorted(parts)), 0)

    with open(os.path.join(work, "listing.json"), "w") as f:
        json.dump(listing, f, indent=1)
    print(f"{len(listing['models'])} models, {len(listing['unsupported'])} unsupported files, {len(listing['errors'])} errors")

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
