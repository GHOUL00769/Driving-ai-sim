"""Copies only what the game loads out of a finished asset run: each vehicle's
close-up model, its first-person file if it has one, and a small data script."""
import csv, json, os, shutil, sys

source, report, target = sys.argv[1:4]
# these two names already belong to the game's own vehicles
RENAMED = {"sedan": "sedan_classic", "motorcycle": "motorcycle_classic"}
os.makedirs(target, exist_ok=True)
found = {}
for folder, _, files in os.walk(source):
    for f in files:
        found[f] = os.path.join(folder, f)
entries = []
for row in csv.DictReader(open(report)):
    if not row["status"].startswith("PASS"):
        continue
    stem = row["file"].rsplit(".", 1)[0]
    ident = RENAMED.get(stem, stem)
    shutil.copy(found[stem + "_LOD0.glb"], os.path.join(target, ident + ".glb"))
    first = stem + "_FP.glb" in found
    if first:
        shutil.copy(found[stem + "_FP.glb"], os.path.join(target, ident + "_fp.glb"))
    eye = [float(v) for v in row["driver_eye"].split()]
    entries.append({"id": ident, "category": row["category"], "eye": eye, "fp": first})
entries.sort(key=lambda e: e["id"])
with open(os.path.join(target, "model_data.gd"), "w") as out:
    out.write("# Written by tools/publish_models.py. Do not edit by hand.\n")
    out.write("class_name ModelData\nextends RefCounted\n\nconst MODELS := [\n")
    for e in entries:
        out.write("\t" + json.dumps(e) + ",\n")
    out.write("]\n")
print("published", len(entries), "vehicles")
