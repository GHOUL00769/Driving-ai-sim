"""Vehicle asset processor. Run with Blender:
  blender -b --factory-startup --python process_vehicles.py -- --work DIR --out DIR --reports DIR
It never writes to the source folder."""
import argparse, csv, json, math, os, re, struct, sys, traceback
import bpy, bmesh
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import interior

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

# ---- interiors --------------------------------------------------------------

def arrays(o):
    """World vertex positions, triangles and each triangle's polygon index."""
    m = o.data
    m.calc_loop_triangles()
    co = np.empty(len(m.vertices) * 3)
    m.vertices.foreach_get("co", co)
    mw = np.array(o.matrix_world)
    v = co.reshape(-1, 3) @ mw[:3, :3].T + mw[:3, 3]
    t = np.empty(len(m.loop_triangles) * 3, dtype=np.int64)
    m.loop_triangles.foreach_get("vertices", t)
    poly = np.empty(len(m.loop_triangles), dtype=np.int64)
    m.loop_triangles.foreach_get("polygon_index", poly)
    return v, t.reshape(-1, 3), poly

def soup(objs):
    parts = [arrays(o) for o in objs]
    return np.vstack([v[t] for v, t, _ in parts]) if parts else np.zeros((0, 3, 3))

def dark_triangles(o):
    """Triangles painted very dark: the windows of texture-only models."""
    m = o.data
    v, t, poly = arrays(o)
    if not m.uv_layers.active:
        return np.zeros((0, 3, 3))
    loops = np.empty(len(m.loop_triangles) * 3, dtype=np.int64)
    m.loop_triangles.foreach_get("loops", loops)
    uv = np.empty(len(m.loops) * 2, dtype=np.float32)
    m.uv_layers.active.data.foreach_get("uv", uv)
    centre = uv.reshape(-1, 2)[loops.reshape(-1, 3)].mean(1)
    material_of = np.array([m.polygons[i].material_index for i in poly])
    found = []
    for index, slot in enumerate(o.material_slots):
        mat = slot.material
        image = next((n.image for n in mat.node_tree.nodes if n.type == "TEX_IMAGE" and n.image), None) if mat and mat.use_nodes else None
        if image is None:
            continue
        w, h = image.size
        pixels = np.empty(w * h * image.channels, dtype=np.float32)
        image.pixels.foreach_get(pixels)
        pixels = pixels.reshape(h, w, image.channels)
        x = (np.mod(centre[:, 0], 1) * (w - 1)).astype(int)
        y = (np.mod(centre[:, 1], 1) * (h - 1)).astype(int)
        luminance = pixels[y, x, :3] @ np.array([0.2126, 0.7152, 0.0722])
        pick = (material_of == index) & (luminance < 0.22)
        found.append(v[t[pick]])
    return np.vstack(found) if found else np.zeros((0, 3, 3))

def int_material(name):
    m = bpy.data.materials.get(name)
    if m is None:
        colour, rough = interior.MATERIALS[name]
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        m.use_backface_culling = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (*colour, 1)
        bsdf.inputs["Roughness"].default_value = rough
    return m

def build(parts, parent=None):
    for part in parts:
        mesh = bpy.data.meshes.new(part.name)
        # turning parts get their own axis: local -Y here, local +Z in Godot
        turn = (Vector((0, -1, 0)).rotation_difference(Vector(part.normal)).to_matrix()
                if part.normal is not None else Matrix.Identity(3))
        mesh.from_pydata([tuple(turn.inverted() @ Vector(v - part.origin)) for v in part.verts], [], [f for f, _ in part.faces])
        names = sorted({m for _, m in part.faces})
        for n in names:
            mesh.materials.append(int_material(n))
        for polygon, (_, m) in zip(mesh.polygons, part.faces):
            polygon.material_index = names.index(m)
        mesh.update()
        o = bpy.data.objects.new(part.name, mesh)
        bpy.context.scene.collection.objects.link(o)
        o.matrix_world = Matrix.Translation(Vector(part.origin)) @ turn.to_4x4()
        bpy.context.view_layer.update()
        if parent:
            o.parent = parent
            o.matrix_parent_inverse = parent.matrix_world.inverted()

def extract_wheel(body, triangle_ids, centre):
    """Moves the modelled rim and hub into their own SteeringWheel object."""
    wanted = set(arrays(body)[2][triangle_ids].tolist())
    part = body.copy()
    part.data = body.data.copy()
    part.name = "SteeringWheel"
    bpy.context.scene.collection.objects.link(part)
    for obj, keep in ((part, True), (body, False)):
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if (f.index in wanted) != keep], context="FACES")
        bm.to_mesh(obj.data)
        bm.free()
    world = body.matrix_world.copy()
    pivot = Vector(centre)
    part.data.transform(Matrix.Translation(-pivot) @ world)
    part.matrix_world = Matrix.Translation(pivot)
    bpy.context.view_layer.update()
    part.parent = body
    part.matrix_parent_inverse = world.inverted()

def refit_wheel(wheel, old, new, scale):
    """Resizes and moves the modelled wheel, and turns its axis into local -Y."""
    v, _, _ = arrays(wheel)
    axis = np.linalg.svd(v - v.mean(0), full_matrices=False)[2][2]
    if axis[1] > 0:
        axis = -axis  # towards the driver
    turn = Vector((0, -1, 0)).rotation_difference(Vector(axis)).to_matrix().to_4x4()
    target = Matrix.Translation(Vector(new)) @ turn
    move = (target.inverted() @ Matrix.Translation(Vector(new)) @ Matrix.Scale(scale, 4)
            @ Matrix.Translation(-Vector(old)) @ wheel.matrix_world)
    wheel.data = wheel.data.copy()
    wheel.data.transform(move)
    wheel.matrix_world = target
    bpy.context.view_layer.update()

def move_and_remove(body, moves, remove):
    """Slides the listed pieces (triangle ids) and then deletes the others."""
    v, t, poly = arrays(body)
    inverse = body.matrix_world.inverted()
    for ids, offset in moves:
        for i in np.unique(t[ids]):
            body.data.vertices[int(i)].co = inverse @ Vector(v[i] + offset)
    if remove:
        wanted = set(poly[np.concatenate(remove)].tolist())
        bm = bmesh.new()
        bm.from_mesh(body.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index in wanted], context="FACES")
        bm.to_mesh(body.data)
        bm.free()
    body.data.update()

def eye_point(centre, height, tris_):
    """The driver's eye behind the wheel, 10 cm under the roof if there is one."""
    seat = Vector(centre) + Vector((0, -0.36, 0))
    fall = interior.ray((seat.x, seat.y, 10.0), (0, 0, -1), tris_)
    if fall:
        headroom = 10.0 - fall - seat.z  # negative or tiny on open cars
        if headroom > 0.1:
            height = min(height, headroom - 0.1)
    return seat + Vector((0, 0, height))

def add_interior(name, folder):
    """Fits or adds the interior. Returns a note, the triangles added to LOD0,
    separate cockpit parts (or None), the driver's eye position and the things
    that still need a hand."""
    objs = meshes()
    road = [o for o in objs if is_wheel(o)]
    middle = float(np.median([sum(b.x for b in bounds([o])) / 2 for o in road])) if road else 0.0
    steering = next((o for o in objs if "steering" in o.name.lower()), None)
    if re.search(r"motorcycle|moped|^scooter", name):
        if steering is None:
            return "Two-wheeler without a separate handlebar object: not changed.", 0, None, None, []
        parts = interior.two_wheeler(soup([steering]))
        build(parts, steering)
        return ("Added a small speedometer and fuel cluster to the handlebars.",
                sum(map(interior.triangles, parts)), None, None, [])
    if folder == "Motorcycles" or re.search(r"bike|scooter|tuk-tuk", name):
        return "Handlebar vehicle: nothing needed or no safe position. Not changed.", 0, None, None, []
    if re.search(r"race-car|dragster", name):
        return "Open single-seat racer: left as modelled.", 0, None, None, []
    glass = [o for o in objs if "window" in o.name.lower()
             or any(s.material and "glass" in s.material.name.lower() for s in o.material_slots)]
    see_through = any(s.material and (getattr(s.material, "surface_render_method", "") == "BLENDED")
                      for o in glass for s in o.material_slots)
    others = [o for o in objs if o not in glass and o not in road and o is not steering]
    if see_through:
        body = max(others, key=tris)
        v, t, _ = arrays(body)
        made, wheel_added = [], False
        if steering:
            lo, hi = bounds([steering])
            centre = np.array((lo + hi) / 2)
            radius = max(hi.x - lo.x, hi.z - lo.z) / 2
        else:
            found = interior.find_steering_wheel(v, t, middle)
            if found:
                centre, radius, ids = found
                extract_wheel(body, ids, centre)
            else:
                seat = interior.find_driver_seat(v, t, middle)
                if seat is None:
                    return "See-through cabin without a recognisable seat or wheel: not changed.", 0, None, None, []
                centre, radius, made = interior.missing_wheel(seat)
                wheel_added = True
        if wheel_added:
            build(made, body)
        wheel = next(o for o in meshes() if o is steering) if steering else bpy.data.objects["SteeringWheel"]
        v, t, _ = arrays(body)
        fit = interior.refit_cabin(v, t, soup(glass), centre, radius, middle, interior.style_for(name))
        move_and_remove(body, fit["moves"], fit["remove"])
        refit_wheel(wheel, centre, fit["centre"], fit["radius"] / radius)
        build(fit["parts"], body)
        note = (f"Cabin fitted to the driver: wheel {fit['radius'] * 200:.0f} cm with a new column, numbered dials, "
                "dashboard fascia, mirror, headrests where there is room, gear selector and handbrake.")
        if wheel_added:
            note += " The model had no steering wheel: one was added."
        added = sum(map(interior.triangles, fit["parts"])) + sum(map(interior.triangles, made))
        return note, added, None, Vector(fit["eye"]), fit["problems"]
    if glass:
        screen = soup(glass)
    else:
        dark = [dark_triangles(o) for o in others]
        screen = np.vstack(dark) if dark else np.zeros((0, 3, 3))
    top = bounds(objs)[1].z
    shift = np.array((middle, 0, 0))
    screen = interior.windscreen(screen - shift, top) if len(screen) else None
    if screen is None:
        return "Closed body and no windscreen found: needs manual modelling. Not changed.", 0, None, None, []
    style = interior.style_for(name)
    extra = "police" if "police" in name else ("taxi" if "taxi" in name else None)
    parts = interior.cockpit(screen, style, extra)
    for part in parts:
        part.verts = [v + shift for v in part.verts]
        part.origin = part.origin + shift
    wheel = next(p for p in parts if p.name == "SteeringWheel")
    eye = eye_point(wheel.origin, 0.3, soup(others + glass))
    return (f"Painted windows on a closed body: added a separate first-person {style} cockpit file. Exterior unchanged.",
            0, parts, eye, [])

def render_cabin(path, eye):
    scene = bpy.context.scene
    cam = bpy.data.objects.new("eye", bpy.data.cameras.new("eye"))
    scene.collection.objects.link(cam)
    cam.data.sensor_fit, cam.data.clip_start = "VERTICAL", 0.04
    cam.data.lens = cam.data.sensor_height / (2 * math.tan(math.radians(36)))  # the game's 72 degrees
    cam.location = eye
    cam.rotation_euler = Vector((0.0, 1, -0.17)).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    for energy, offset, kind in ((6.0, (0.06, 0.1, -0.02), "POINT"), (2.5, (0, 0, 0), "SUN")):
        light = bpy.data.objects.new("l", bpy.data.lights.new("l", kind))
        light.data.energy = energy
        light.location = eye + Vector(offset)
        light.rotation_euler = (0.7, 0.2, 2.4)
        scene.collection.objects.link(light)
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 12
    scene.render.resolution_x, scene.render.resolution_y = 480, 270
    scene.render.film_transparent = True
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)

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
    scene.render.resolution_x, scene.render.resolution_y = 480, 270
    scene.render.film_transparent = True
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)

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
        row["original_tris"] = source["triangles"]
        row["inventory"] = source
        if folder is None:
            row.update(status="EXCLUDED", problems="Not a road vehicle")
            return row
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
            cockpit, eye, added = None, None, 0
            if level == "LOD0":
                row["interior"], added, cockpit, eye, unfinished = add_interior(name, folder)
                problems.extend(unfinished)
                row["interior_tris"] = added
                if eye:  # in Godot axes: x right, y up, z back
                    row["driver_eye"] = f"{eye.x:.2f} {eye.z:.2f} {-eye.y:.2f}"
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
                if level == "LOD0" and (eye or cockpit):
                    if cockpit:
                        bpy.ops.wm.read_factory_settings(use_empty=True)
                        build(cockpit)
                        cab = os.path.join(target, f"{name}_Cockpit.glb")
                        bpy.ops.export_scene.gltf(filepath=cab, export_format="GLB", export_yup=True)
                        load(cab)
                        row["cockpit_tris"] = sum(tris(o) for o in meshes())
                        if row["cockpit_tris"] > 1500:
                            errors.append("cockpit is over 1500 triangles")
                    else:
                        load(dest)
                    try:
                        render_cabin(os.path.join(reports, "Previews", f"{name}_CAB.png"), eye)
                    except Exception as e:
                        problems.append(f"cabin preview failed: {e}")
                    load(dest)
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
           "original_bytes", "processed_bytes", "materials", "interior_tris", "cockpit_tris", "driver_eye", "interior", "mechanical", "problems"]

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
