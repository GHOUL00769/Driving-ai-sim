"""Vehicle asset processor. Run with Blender:
  blender -b --factory-startup --python process_vehicles.py -- --work DIR --out DIR --reports DIR
It never writes to the source folder."""
import argparse, csv, json, os, re, struct, sys, traceback
import bpy, bmesh
from mathutils import Matrix, Vector

LODS = [("LOD0", 1.0, 1.0, 1024), ("LOD1", 0.48, 0.6, 512), ("LOD2", 0.18, 0.3, 256)]  # name, body, wheel, texture
AIRCRAFT = r"airship|biplane|plane|helicopter|\bjet\b|-jet|glider|drone"
CATEGORIES = [  # first match wins: pattern, category, folder
    (r"motorcycle|motorbike|moped|^scooter", "Motorcycle", "Motorcycles"),
    (r"e-scooter|bicycle|mountain-bike|tuk-tuk|buggy|dragster", "Other road vehicle", "Other_Vehicles"),
    (r"pickup|monster-truck", "Pickup truck", "Trucks"),
    (r"food-truck|ice-cream|microbus|van", "Van", "Cars"),
    (r"bus", "Bus", "Other_Vehicles"),
    (r"truck|lorry|transporter", "Truck", "Trucks"),
    (r"suv|4x4", "SUV", "Cars"),
    (r"sports|muscle|race|rally|supercar", "Sports car", "Cars"),
    (r"sedan|taxi|police", "Sedan", "Cars"),
    (r"car|coupe|roadster|convertible|hatchback|lowrider", "Car (other body)", "Cars"),
]
BUDGET = {"Cars": 24000, "Motorcycles": 18000, "Trucks": 35000, "Other_Vehicles": 30000}
LOW_POLY = 1500  # triangles
LIGHT = re.compile(r"lamp|light|beacon", re.I)

def category(name):
    low = name.lower()
    if re.search(AIRCRAFT, low):
        return "Aircraft", None
    for pattern, cat, folder in CATEGORIES:
        if re.search(pattern, low):
            return cat, folder
    return "Unrecognised road vehicle", "Other_Vehicles"

def clean_name(n):
    return re.sub(r"\.\d{3}$", "", n)

def load(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path, merge_vertices=True)
    bpy.context.view_layer.update()

def meshes():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]

def tris(o):
    o.data.calc_loop_triangles()
    return len(o.data.loop_triangles)

def bounds(objs):
    pts = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    lo = Vector(min(p[i] for p in pts) for i in range(3))
    hi = Vector(max(p[i] for p in pts) for i in range(3))
    return lo, hi

def is_wheel(o):
    n = o.name.lower()
    return "wheel" in n and "steering" not in n

def end_of(o):
    """'front', 'rear' or None, from a wheel's name."""
    n = clean_name(o.name.lower())
    if re.search(r"(_|wheel)(fl|fr|f)$|front", n):
        return "front"
    if re.search(r"_(rl|rr|r\d[lr]|d\d?[lr])$|rear", n):
        return "rear"
    return None

def stats():
    objs = meshes()
    lo, hi = bounds(objs)
    d = hi - lo
    return {
        "triangles": sum(tris(o) for o in objs),
        "vertices": sum(len(o.data.vertices) for o in objs),
        "objects": sorted(o.name for o in bpy.context.scene.objects),
        "materials": len({s.material for o in objs for s in o.material_slots if s.material}),
        "textures": [list(i.size) for i in bpy.data.images if i.size[0]],
        "size_m": [round(d.x, 3), round(d.y, 3), round(d.z, 3)],
        "wheels": sorted(clean_name(o.name) for o in objs if is_wheel(o)),
        "steering": sorted(o.name for o in objs if "steering" in o.name.lower()),
        "animations": len(bpy.data.actions),
    }

def bake_transforms(problems):
    """Faces the vehicle to Godot -Z (Blender +Y), gives every object a clean
    transform and puts each wheel's origin at its centre."""
    bpy.context.view_layer.update()
    ends = {"front": [], "rear": []}
    for o in meshes():
        if is_wheel(o) and end_of(o):
            lo, hi = bounds([o])
            ends[end_of(o)].append((lo.y + hi.y) / 2)
    turn = Matrix.Identity(4)
    if ends["front"] and ends["rear"]:
        if sum(ends["front"]) / len(ends["front"]) < sum(ends["rear"]) / len(ends["rear"]):
            turn = Matrix.Rotation(3.14159265358979, 4, "Z")
    else:
        problems.append("front direction could not be determined from wheel names; orientation left unchanged")
    objs = list(bpy.context.scene.objects)
    world = {o: turn @ o.matrix_world.copy() for o in objs}
    origin = {}
    for o in objs:
        origin[o] = world[o].translation.copy()
        if o.type == "MESH":
            if o.data.users > 1:
                o.data = o.data.copy()
            if is_wheel(o):
                pts = [world[o] @ v.co for v in o.data.vertices]
                origin[o] = Vector((min(p[i] for p in pts) + max(p[i] for p in pts)) / 2 for i in range(3))
            o.data.transform(Matrix.Translation(-origin[o]) @ world[o])
            if world[o].determinant() < 0:
                o.data.flip_normals()

    def depth(o):
        return 0 if o.parent is None else 1 + depth(o.parent)
    for o in sorted(objs, key=depth):
        o.matrix_world = Matrix.Translation(origin[o])
        bpy.context.view_layer.update()

def clean_geometry():
    removed = 0
    for o in meshes():
        bm = bmesh.new()
        bm.from_mesh(o.data)
        seen, bad = set(), []
        for f in bm.faces:
            key = frozenset(v.index for v in f.verts)
            if key in seen or f.calc_area() < 1e-10:
                bad.append(f)
            seen.add(key)
        removed += len(bad)
        bmesh.ops.delete(bm, geom=bad, context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bm.to_mesh(o.data)
        bm.free()
    return removed

def signature(m):
    values = [clean_name(m.name)]
    if m.use_nodes:
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image:
                values.append(("image", n.image.name))
            if n.type == "BSDF_PRINCIPLED":
                for key in ("Base Color", "Metallic", "Roughness", "Alpha", "Emission Color", "Emission Strength"):
                    s = n.inputs.get(key)
                    if s is not None and not s.is_linked:
                        v = s.default_value
                        values.append(tuple(round(x, 3) for x in v) if hasattr(v, "__len__") else round(v, 3))
    return repr(values)

def merge_materials():
    keep = {}
    for o in meshes():
        for s in o.material_slots:
            if s.material:
                s.material = keep.setdefault(signature(s.material), s.material)
        # Join slots that now hold the same material and drop unused ones.
        mats, index = [], []
        for m in o.data.materials:
            if m not in mats:
                mats.append(m)
            index.append(mats.index(m))
        used = [index[p.material_index] if index else 0 for p in o.data.polygons]
        order = sorted(set(used))
        o.data.materials.clear()
        for i in order:
            if i < len(mats):
                o.data.materials.append(mats[i])
        for p, u in zip(o.data.polygons, used):
            p.material_index = order.index(u)

def limit_textures(size, tmp):
    for img in list(bpy.data.images):
        w, h = img.size
        if max(w, h) <= size:
            continue
        name, space = img.name, img.colorspace_settings.name
        jpeg = img.file_format == "JPEG"
        k = size / max(w, h)
        img.scale(max(1, round(w * k)), max(1, round(h * k)))
        path = os.path.join(tmp, re.sub(r"\W", "_", name) + f"_{size}" + (".jpg" if jpeg else ".png"))
        img.filepath_raw = path
        img.file_format = "JPEG" if jpeg else "PNG"
        img.save()
        small = bpy.data.images.load(path)
        small.colorspace_settings.name = space
        small.pack()
        img.user_remap(small)
        bpy.data.images.remove(img)
        small.name = name

def split_lights():
    """Moves faces that have a lamp or light material into named objects."""
    made = []
    for o in meshes():
        lit = {i for i, s in enumerate(o.material_slots) if s.material and LIGHT.search(clean_name(s.material.name))}
        if not lit:
            continue
        groups = {}
        for p in o.data.polygons:
            if p.material_index in lit:
                c = o.matrix_world @ p.center
                mat = o.material_slots[p.material_index].material.name.lower()
                kind = "Beacon" if "beacon" in mat else ("HeadLight" if c.y > 0 else "TailLight")
                side = "_L" if c.x < -0.15 else ("_R" if c.x > 0.15 else "_C")
                groups.setdefault(kind + side, set()).add(p.index)
        everything = set().union(*groups.values()) if groups else set()
        if not groups or len(everything) == len(o.data.polygons):
            continue
        def keep_only(mesh, wanted):
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bm.faces.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in wanted], context="FACES")
            bm.to_mesh(mesh)
            bm.free()
        for name, faces in sorted(groups.items()):
            part = o.copy()
            part.data = o.data.copy()
            part.name = name
            bpy.context.scene.collection.objects.link(part)
            keep_only(part.data, faces)
            part.parent = o
            part.matrix_world = o.matrix_world.copy()
            made.append(part.name)
        keep_only(o.data, set(range(len(o.data.polygons))) - everything)
    return made

def weld(o):
    """Reconnects faces that glTF stores apart (flat shading, seams), so that
    reduction cannot tear them and they are not mistaken for small loose parts.
    UVs live on face corners and survive. Creases over 40 degrees stay sharp."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0002)
    bm.to_mesh(o.data)
    bm.free()
    normals = o.data.attributes.get("custom_normal")
    if normals:
        o.data.attributes.remove(normals)
    o.data.polygons.foreach_set("use_smooth", [True] * len(o.data.polygons))
    o.data.set_sharp_from_angle(angle=0.7)

def drop_small_parts(o, smallest):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    seen, doomed = set(), []
    for start in bm.verts:
        if start in seen:
            continue
        stack, island = [start], []
        seen.add(start)
        while stack:
            v = stack.pop()
            island.append(v)
            for e in v.link_edges:
                n = e.other_vert(v)
                if n not in seen:
                    seen.add(n)
                    stack.append(n)
        if max(max(v.co[i] for v in island) - min(v.co[i] for v in island) for i in range(3)) < smallest:
            doomed += island
    if len(doomed) < len(bm.verts) * 0.5:
        bmesh.ops.delete(bm, geom=doomed, context="VERTS")
        bm.to_mesh(o.data)
    bm.free()

def decimate(o, ratio):
    mod = o.modifiers.new("lod", "DECIMATE")
    mod.ratio = ratio
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(o.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph)
    o.modifiers.remove(mod)
    o.data = mesh

def guarded_decimate(o, ratio):
    """Reduces as far as the outline allows: on very low-poly meshes a strong
    ratio can move corners, so it backs off until the part keeps its size."""
    original = o.data
    lo, hi = bounds([o])
    while ratio < 0.95:
        decimate(o, ratio)
        new_lo, new_hi = bounds([o])
        if max(max(abs(a - b) for a, b in zip(lo, new_lo)), max(abs(a - b) for a, b in zip(hi, new_hi))) <= 0.02:
            return
        o.data = original
        ratio *= 1.4

def reduce(level, body_ratio, wheel_ratio, folder):
    total = sum(tris(o) for o in meshes())
    lo, hi = bounds(meshes())
    if total <= LOW_POLY:  # reducing these smears textures and gains almost nothing
        return
    if level == "LOD0":
        if total <= BUDGET[folder]:
            return
        body_ratio = wheel_ratio = max(0.7, BUDGET[folder] / total)
    for o in meshes():
        glass = any(s.material and "glass" in s.material.name.lower() for s in o.material_slots)
        light = re.match(r"(HeadLight|TailLight|Beacon)", o.name)
        if not (glass or light):
            weld(o)
        if level == "LOD2" and not (glass or light or is_wheel(o)):
            drop_small_parts(o, max(hi - lo) * 0.022)
        if glass or light or tris(o) < 200:
            continue
        guarded_decimate(o, wheel_ratio if is_wheel(o) else body_ratio)

def read_glb_json(path):
    with open(path, "rb") as f:
        head = f.read(20)
        return json.loads(f.read(struct.unpack("<I", head[12:16])[0]))

def validate(path, source, level, limit):
    errors = []
    if not os.path.isfile(path) or os.path.getsize(path) == 0:
        return None, [f"{level}: file missing"]
    required = read_glb_json(path).get("extensionsRequired", [])
    if required:
        errors.append(f"{level}: requires unsupported extensions {required}")
    load(path)
    s = stats()
    allow = 0.06 if level == "LOD2" else 0.03
    # Turning by 180 degrees keeps every dimension, so they compare directly.
    for i, axis in enumerate("XYZ"):
        a, b = source["size_m"][i], s["size_m"][i]
        if abs(a - b) > max(0.03, a * allow):
            errors.append(f"{level}: {axis} size changed from {a} to {b} m")
    if s["wheels"] != source["wheels"]:
        errors.append(f"{level}: wheel objects changed")
    if len(s["steering"]) < len(source["steering"]):
        errors.append(f"{level}: steering component lost")
    missing = [n for n in source["objects"] if n not in s["objects"]]
    if missing:
        errors.append(f"{level}: objects lost {missing}")
    for o in meshes():
        if is_wheel(o):
            lo, hi = bounds([o])
            if ((lo + hi) / 2 - o.matrix_world.translation).length > 0.02:
                errors.append(f"{level}: {o.name} pivot is off centre")
    if any(max(t) > limit for t in s["textures"]):
        errors.append(f"{level}: texture larger than {limit}px")
    if source["textures"] and not s["textures"]:
        errors.append(f"{level}: textures lost")
    return s, errors

def render(path):
    scene = bpy.context.scene
    lo, hi = bounds(meshes())
    centre, radius = (lo + hi) / 2, (hi - lo).length / 2
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    scene.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = radius * 2.0
    direction = Vector((0.75, 1.0, 0.55)).normalized()  # front quarter view
    cam.location = centre + direction * radius * 4
    cam.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    for i, (energy, rot) in enumerate([(3.0, (0.7, 0.2, 2.4)), (1.5, (1.0, -0.3, -0.8)), (0.8, (2.6, 0, 0))]):
        sun = bpy.data.objects.new(f"sun{i}", bpy.data.lights.new(f"sun{i}", "SUN"))
        sun.data.energy = energy
        sun.rotation_euler = rot
        scene.collection.objects.link(sun)
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 8
    scene.render.resolution_x, scene.render.resolution_y = 420, 300
    scene.render.film_transparent = True
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)

def interior_note(source_materials, folder, name):
    if folder == "Motorcycles" or "bike" in name or "scooter" in name:
        return "Two-wheeler: no car interior. Instrument cluster and levers not added (manual modelling)."
    if any("glass" in m and blend for m, blend in source_materials):
        return "See-through glass: existing cabin preserved. Gauges and controls not added (manual modelling)."
    return "No visible cabin (opaque windows): needs manual modelling. Not changed."

def process(model, work, out, reports):
    path = os.path.join(work, "models", model)
    name = os.path.splitext(model)[0]
    cat, folder = category(name)
    row = {"file": model, "category": cat, "original_bytes": os.path.getsize(path), "status": "FAIL",
           "original_tris": "", "lod0_tris": "", "lod1_tris": "", "lod2_tris": "", "processed_bytes": "",
           "interior": "", "mechanical": "", "problems": ""}
    problems, errors = [], []
    try:
        load(path)
        source = stats()
        source_materials = [(clean_name(m.name).lower(), getattr(m, "surface_render_method", "") == "BLENDED"
                             or getattr(m, "blend_method", "") == "BLEND") for m in bpy.data.materials]
        row["original_tris"] = source["triangles"]
        row["inventory"] = source
        if folder is None:
            row.update(status="EXCLUDED", problems="Not a road vehicle")
            return row
        row["interior"] = interior_note(source_materials, folder, name)
        target = os.path.join(out, folder, name)
        os.makedirs(target, exist_ok=True)
        lights = []
        for level, body, wheel, texture in LODS:
            load(path)
            before = sum(tris(o) for o in meshes())
            bake_transforms(problems if level == "LOD0" else [])
            dropped = clean_geometry()
            merge_materials()
            limit_textures(texture, os.path.join(work, "tex"))
            made = split_lights()
            if level == "LOD0":
                lights = made
                if dropped:
                    problems.append(f"{dropped} degenerate or duplicate faces removed")
            baked = stats()  # expected size and names, after turning
            reduce(level, body, wheel, folder)
            dest = os.path.join(target, f"{name}_{level}.glb")
            bpy.ops.export_scene.gltf(filepath=dest, export_format="GLB", export_yup=True,
                                      export_image_format="AUTO")
            result, found = validate(dest, baked, level, texture)
            errors += found
            if result:
                row[level.lower() + "_tris"] = result["triangles"]
                if level == "LOD0":
                    row["processed_bytes"] = os.path.getsize(dest)
                    row["materials"] = f"{source['materials']} -> {result['materials']}"
                if level != "LOD1":
                    try:
                        render(os.path.join(reports, "Previews", f"{name}_{level}.png"))
                    except Exception as e:
                        problems.append(f"{level} preview failed: {e}")
        parts = [f"{len(source['wheels'])} wheel objects, pivots centred"]
        parts.append("steering part: " + ", ".join(source["steering"]) if source["steering"] else "no separate steering part")
        parts.append("lights split: " + ", ".join(lights) if lights else "no separable light materials")
        row["mechanical"] = "; ".join(parts)
        if folder != "Motorcycles" and len(source["wheels"]) < 4 and not re.search(r"tuk|bike|scooter", name):
            problems.append("fewer than four wheel objects")
        if row["lod0_tris"] and row["lod0_tris"] <= LOW_POLY:
            problems.append("already low-poly: LOD1 and LOD2 keep full geometry, with smaller textures")
        elif row["lod0_tris"] and row["lod2_tris"] > row["lod0_tris"] * 0.4:
            problems.append("LOD2 reduction target not reached")
        counts = [row["lod0_tris"], row["lod1_tris"], row["lod2_tris"]]
        if not errors and not (counts[0] >= counts[1] >= counts[2]):
            errors.append("triangle counts do not decrease across LODs")
        row["status"] = "FAIL" if errors else ("PASS_WITH_NOTES" if problems else "PASS")
    except Exception as e:
        errors.append(f"{type(e).__name__}: {e}")
        traceback.print_exc()
    row["problems"] = "; ".join(errors + problems)
    return row

COLUMNS = ["file", "category", "status", "original_tris", "lod0_tris", "lod1_tris", "lod2_tris",
           "original_bytes", "processed_bytes", "materials", "interior", "mechanical", "problems"]

def write_reports(folder, rows, listing):
    with open(os.path.join(folder, "report.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, COLUMNS, extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)
    with open(os.path.join(folder, "inventory.json"), "w") as f:
        json.dump({r["file"]: r.get("inventory") for r in rows}, f, indent=1)
    with open(os.path.join(folder, "report.md"), "w") as f:
        count = lambda s: sum(r["status"] == s for r in rows)
        f.write(f"# Vehicle processing report\n\n{len(rows)} models of {len(listing['models'])} found: "
                f"{count('PASS')} passed, {count('PASS_WITH_NOTES')} passed with notes, "
                f"{count('EXCLUDED')} excluded, {count('FAIL')} failed.\n\n")
        f.write("|" + "|".join(COLUMNS) + "|\n|" + "---|" * len(COLUMNS) + "\n")
        for r in rows:
            f.write("|" + "|".join(str(r.get(c, "")).replace("|", "/") for c in COLUMNS) + "|\n")
        for key, title in (("unsupported", "Unsupported files (not processed)"), ("errors", "Archive problems")):
            if listing[key]:
                f.write(f"\n## {title}\n" + "".join(f"- {x}\n" for x in listing[key]))

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--work", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--reports", required=True)
    p.add_argument("--only", default="", help="regular expression on file names")
    p.add_argument("--allow-failures", action="store_true")
    a = p.parse_args(sys.argv[sys.argv.index("--") + 1:])
    work, out, reports = (os.path.abspath(x) for x in (a.work, a.out, a.reports))
    for d in (out, os.path.join(reports, "Previews"), os.path.join(work, "tex")):
        os.makedirs(d, exist_ok=True)
    with open(os.path.join(work, "listing.json")) as f:
        listing = json.load(f)
    wanted = [m["file"] for m in listing["models"] if re.search(a.only, m["file"])]
    rows = []
    for i, model in enumerate(sorted(wanted), 1):
        print(f"=== [{i}/{len(wanted)}] {model}", flush=True)
        rows.append(process(model, work, out, reports))
        print(f"--- {rows[-1]['status']} {rows[-1]['problems']}", flush=True)
        write_reports(reports, rows, listing)
    write_reports(reports, rows, listing)
    failed = [r["file"] for r in rows if r["status"] == "FAIL"]
    if not rows or len(rows) != len(wanted):
        sys.exit(1)
    if failed and not a.allow_failures:
        print("FAILED:", ", ".join(failed))
        sys.exit(1)

main()
