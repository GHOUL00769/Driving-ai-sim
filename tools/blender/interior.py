"""Low-poly interiors, added only where something is missing. Pure numpy, so the
layout can be checked without Blender. Frame: +X right, +Y forward, +Z up.
Drivers sit on the left, as in the source models. No rev counter."""
import math
import re
import numpy as np

MATERIALS = {  # name: (linear RGB, roughness)
    "Int_Dark": ((0.018, 0.02, 0.024), 0.8), "Int_Trim": ((0.09, 0.095, 0.105), 0.6),
    "Int_Seat": ((0.07, 0.055, 0.045), 0.9), "Int_Sport": ((0.35, 0.015, 0.012), 0.6),
    "Int_Metal": ((0.35, 0.36, 0.38), 0.35), "Int_White": ((0.8, 0.82, 0.85), 0.5),
    "Int_Red": ((0.8, 0.03, 0.02), 0.5), "Int_Amber": ((0.85, 0.4, 0.02), 0.5),
    "Int_Mirror": ((0.25, 0.35, 0.42), 0.15),
}
UP, FORWARD, RIGHT = np.array([0, 0, 1.0]), np.array([0, 1.0, 0]), np.array([1.0, 0, 0])

class Part:
    def __init__(self, name, origin=(0, 0, 0)):
        self.name, self.origin = name, np.array(origin, float)
        self.verts, self.faces = [], []  # faces: (indices, material)

    def poly(self, points, material):
        n = len(self.verts)
        self.verts += [np.array(p, float) for p in points]
        self.faces.append((list(range(n, n + len(points))), material))

    def box(self, centre, size, material, axes=None):
        """axes: three unit vectors (right-handed) along which size is measured."""
        x, y, z = axes if axes is not None else (RIGHT, FORWARD, UP)
        c = np.array(centre, float)
        h = [x * size[0] / 2, y * size[1] / 2, z * size[2] / 2]
        p = lambda i, j, k: c + h[0] * i + h[1] * j + h[2] * k
        for quad in ([(1,-1,-1),(1,1,-1),(1,1,1),(1,-1,1)], [(-1,1,-1),(-1,-1,-1),(-1,-1,1),(-1,1,1)],
                     [(1,1,-1),(-1,1,-1),(-1,1,1),(1,1,1)], [(-1,-1,-1),(1,-1,-1),(1,-1,1),(-1,-1,1)],
                     [(-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1)], [(-1,1,-1),(1,1,-1),(1,-1,-1),(-1,-1,-1)]):
            self.poly([p(*q) for q in quad], material)

    def bar(self, a, b, thick, material):
        a, b = np.array(a, float), np.array(b, float)
        z = unit(b - a)
        x = unit(np.cross(FORWARD if abs(z @ FORWARD) < 0.9 else UP, z))
        self.box((a + b) / 2, (thick, thick, np.linalg.norm(b - a)), material, (x, np.cross(z, x), z))

def unit(v):
    return v / max(np.linalg.norm(v), 1e-12)

def facing(normal):
    """Right and up vectors of a flat face whose front looks along normal."""
    n = unit(np.array(normal, float))
    u = unit(np.cross(UP, n))
    return u, np.cross(n, u), n

def disc(part, centre, normal, radius, material, sides=12):
    u, v, _ = facing(normal)
    ring = [centre + (u * math.cos(t) + v * math.sin(t)) * radius for t in np.arange(sides) * 2 * math.pi / sides]
    part.poly(ring, material)

def flat(part, centre, normal, w, h, material, angle=0.0):
    u, v, _ = facing(normal)
    u, v = u * math.cos(angle) + v * math.sin(angle), v * math.cos(angle) - u * math.sin(angle)
    part.poly([centre + u * sx * w / 2 + v * sy * h / 2 for sx, sy in ((-1,-1),(1,-1),(1,1),(-1,1))], material)

def instruments(centre, width):
    """Speedometer, fuel gauge, gear display and warning lamps, facing the driver."""
    normal = unit(np.array([0, -1.0, 0.25]))
    u, v, n = facing(normal)
    c = np.array(centre, float)
    k = width / 0.34
    pod = Part("Instrument_Cluster")
    pod.box(c - n * 0.025 * k, (width, 0.05 * k, 0.15 * k), "Int_Dark", (u, -n, v))
    needles = []
    for name, dx, radius in (("Needle_Speed", -0.07, 0.062), ("Needle_Fuel", 0.075, 0.042)):
        d = c + u * dx * k + n * 0.002
        disc(pod, d, n, radius * k, "Int_Trim")
        for t in np.linspace(math.radians(220), math.radians(-40), 7 if radius > 0.05 else 3):
            flat(pod, d + (u * math.cos(t) + v * math.sin(t)) * radius * 0.8 * k + n * 0.001, n,
                 0.004 * k, 0.012 * k, "Int_White", t - math.pi / 2)
        needle = Part(name, d + n * 0.004)  # pivot at the dial centre, turns about the face normal
        tilt = math.radians(210)
        tip = (u * math.cos(tilt) + v * math.sin(tilt))
        side = np.cross(n, tip)
        needle.poly([needle.origin - side * 0.004 * k, needle.origin + tip * radius * 0.85 * k,
                     needle.origin + side * 0.004 * k], "Int_Red")
        if np.cross(needle.verts[1] - needle.verts[0], needle.verts[2] - needle.verts[0]) @ n < 0:
            needle.faces[0] = (needle.faces[0][0][::-1], "Int_Red")
        needles.append(needle)
    g = c + u * 0.02 * k + v * 0.038 * k + n * 0.002  # gear display showing N
    flat(pod, g, n, 0.034 * k, 0.042 * k, "Int_Trim")
    for dx, angle in ((-0.009, 0.0), (0.009, 0.0), (0.0, 0.55)):
        flat(pod, g + u * dx * k + n * 0.001, n, 0.005 * k, 0.028 * k, "Int_White", angle)
    for i, mat in enumerate(("Int_Red", "Int_Amber", "Int_White")):
        flat(pod, c + u * (0.004 + i * 0.016) * k - v * 0.048 * k + n * 0.002, n, 0.01 * k, 0.01 * k, mat)
    return [pod] + needles

def steering_wheel(centre, radius, tilt=0.4):
    part = Part("SteeringWheel", centre)
    c = np.array(centre, float)
    n = unit(np.array([0, -1.0, tilt]))
    u, v, _ = facing(n)
    ring = lambda t, r, o: c + (u * math.cos(t) + v * math.sin(t)) * r + n * o
    seg, t = 16, 2 * math.pi / 16
    w = radius * 0.11
    section = [(radius - w, 0), (radius, w), (radius + w, 0), (radius, -w)]
    for i in range(seg):
        for j in range(4):
            (r1, o1), (r2, o2) = section[j], section[(j + 1) % 4]
            part.poly([ring(i * t, r1, o1), ring(i * t, r2, o2), ring((i + 1) * t, r2, o2), ring((i + 1) * t, r1, o1)], "Int_Dark")
    part.box(c, (radius * 0.55, radius * 0.18, radius * 0.4), "Int_Trim", (u, -n, v))
    for angle in (0, math.pi, -math.pi / 2):
        part.bar(c, ring(angle, radius, 0), radius * 0.12, "Int_Trim")
    return part

def mirror(position):
    part = Part("Rear_View_Mirror")
    c = np.array(position, float)
    part.box(c, (0.22, 0.03, 0.065), "Int_Dark")
    flat(part, c - FORWARD * 0.017, -FORWARD, 0.2, 0.05, "Int_Mirror")
    part.bar(c + UP * 0.03, c + UP * 0.09 + FORWARD * 0.03, 0.015, "Int_Dark")
    return part

def gear_selector(base):
    b = np.array(base, float)
    part = Part("Gear_Selector", b)
    part.bar(b, b + UP * 0.2 - FORWARD * 0.03, 0.025, "Int_Metal")
    part.box(b + UP * 0.22 - FORWARD * 0.033, (0.055, 0.055, 0.06), "Int_Dark")
    return part

def handbrake(base):
    b = np.array(base, float)
    part = Part("Handbrake", b)
    end = b + UP * 0.1 - FORWARD * 0.2
    part.bar(b, end, 0.03, "Int_Metal")
    part.bar(end + FORWARD * 0.06 - UP * 0.03, end - FORWARD * 0.015 + UP * 0.008, 0.045, "Int_Dark")
    return part

def handle(position, side):
    part = Part("Door_Handle_" + ("L" if side < 0 else "R"))
    part.box(position, (0.025, 0.13, 0.03), "Int_Metal")
    return part

# ---- looking at the existing model -----------------------------------------

def ray(origin, direction, tris):
    o, d = np.array(origin, float), unit(np.array(direction, float))
    e1, e2 = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    p = np.cross(d, e2)
    det = (e1 * p).sum(1)
    ok = np.abs(det) > 1e-12
    inv = np.where(ok, 1 / np.where(ok, det, 1), 0)
    s = o - tris[:, 0]
    u = (s * p).sum(1) * inv
    q = np.cross(s, e1)
    v = (q @ d) * inv
    t = (e2 * q).sum(1) * inv
    hit = ok & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (t > 1e-4)
    return float(t[hit].min()) if hit.any() else None

def islands(verts, tris):
    """Connected pieces, joining vertices that share a position."""
    key, remap = {}, np.empty(len(verts), int)
    for i, p in enumerate(np.round(verts, 4)):
        remap[i] = key.setdefault(tuple(p), len(key))
    parent = list(range(len(key)))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    mapped = remap[tris]
    for t in mapped:
        a = find(t[0])
        for b in t[1:]:
            parent[find(b)] = a
    groups = {}
    for k, t in enumerate(mapped):
        groups.setdefault(find(t[0]), []).append(k)
    return [np.array(g) for g in groups.values()]

def find_steering_wheel(verts, tris, middle=0.0):
    """An existing rim: a thin ring off the centre line. Returns
    (centre, radius, triangle ids of rim and hub) or None."""
    pieces = islands(verts, tris)
    best = None
    for ids in pieces:
        p = verts[np.unique(tris[ids])]
        lo, hi = p.min(0), p.max(0)
        size, c = hi - lo, (lo + hi) / 2
        if not (0.18 < size[0] < 0.75 and max(size[1], size[2]) > 0.08 and size.max() < 0.75 and abs(c[0] - middle) > 0.15 and len(ids) >= 60):
            continue
        q = p - p.mean(0)
        _, _, axes = np.linalg.svd(q, full_matrices=False)
        flatness = np.abs(q @ axes[2]).max()
        radii = np.hypot(q @ axes[0], q @ axes[1])
        if flatness < 0.22 * radii.max() and radii.min() > 0.6 * radii.max() and abs(axes[2][1]) > 0.5:
            if best is None or c[1] > best[0][1]:
                best = (c, float(radii.max()), ids)
    if best is None:
        return None
    c, r, ids = best
    extra = [ids]
    for other in pieces:
        p = verts[np.unique(tris[other])]
        oc = (p.min(0) + p.max(0)) / 2
        if other is not ids and np.linalg.norm(oc - c) < 0.35 * r and np.ptp(p, axis=0).max() < 1.2 * r:
            extra.append(other)
    return c, r, np.concatenate(extra)

def driver_eye(centre, solid, glass, prefer=0.24):
    """A point behind the wheel with a clear view out through the windscreen.
    Tries the natural seat position first, then moves forward and up or down,
    because these stylised cabins seat the driver very close to the wheel."""
    c = np.array(centre, float)
    every = np.vstack((solid, glass)) if len(glass) else solid
    for back in (0.36, 0.3, 0.24, 0.18, 0.12, 0.06):
        for height in sorted((0.1, 0.13, 0.16, 0.19, 0.22, 0.25, 0.28), key=lambda h: abs(h - prefer)):
            eye = c + np.array([0.0, -back, height])
            clear = True
            # Nothing pressed against the camera: roof, seat back or pillar.
            for direction in ((0, 0, 1), (0, -1, 0), (1, 0, 0), (-1, 0, 0), (0, 0, -1)):
                near = ray(eye, direction, every)
                if near is not None and near < 0.035:
                    clear = False
            # The road ahead is visible from both sides of the top spoke.
            for side in (-0.07, 0.07):
                point = eye + np.array([side, 0, 0])
                ahead = ray(point, (0, 1, -0.05), solid)
                window = ray(point, (0, 1, -0.05), glass) if len(glass) else None
                if ahead is not None and (window is None or ahead < window):
                    clear = False
            if clear:
                return eye, True
    return c + np.array([0.0, -0.18, 0.18]), False

def find_driver_seat(verts, tris, middle=0.0):
    """The front left seat back: an upright cushion about half a metre wide."""
    best = None
    for ids in islands(verts, tris):
        p = verts[np.unique(tris[ids])]
        lo, hi = p.min(0), p.max(0)
        size, c = hi - lo, (lo + hi) / 2
        if 0.38 < size[0] < 0.62 and 0.12 < size[1] < 0.32 and 0.38 < size[2] < 0.7 and c[0] < middle - 0.1:
            if best is None or c[1] > best[1]:
                best = c
    return best

def windscreen(tris, height):
    """The front window out of all glass (or dark painted) triangles: high up,
    looking forward, at the front end."""
    if not len(tris):
        return None
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    length = np.linalg.norm(n, axis=1)
    n = n / np.maximum(length, 1e-12)[:, None]
    c = tris.mean(1)
    pick = (n[:, 1] > 0.3) & (np.abs(n[:, 0]) < 0.6) & (n[:, 2] < 0.93) & (c[:, 2] > 0.45 * height) & (length > 1e-5)
    if not pick.any():
        return None
    front = c[pick, 1].max()
    pick &= c[:, 1] > front - 1.3
    found = tris[pick]
    return found if np.ptp(found[:, :, 2]) > 0.15 and np.ptp(found[:, :, 0]) > 0.4 else None

# ---- the three cases ---------------------------------------------------------

def finish_cabin(body_tris, glass_tris, wheel, radius, middle=0.0):
    """A see-through cabin with seats and a wheel: add only the small parts."""
    wx, wy, wz = wheel
    side_of_driver = -1 if wx < middle else 1
    parts = instruments((wx, wy + 0.13, wz + radius * 0.55), min(0.34, radius * 1.9))
    down = lambda x, y: ray((x, y, wz), -UP, body_tris)
    drop = down(middle, wy - 0.02)
    floor = wz - drop if drop else wz - 0.5
    between = down(middle, wy - 0.4)
    bench = between is not None and (wz - between) - floor > 0.1
    if bench:  # a bench seat has no room between: column shifter, brake under the dash
        parts.append(gear_selector((wx - side_of_driver * radius * 1.25, wy + 0.06, wz - 0.18)))
        parts.append(handbrake((wx + side_of_driver * radius * 1.1, wy + 0.1, wz - 0.3)))
    else:
        parts.append(gear_selector((middle, wy - 0.12, floor)))
        parts.append(handbrake((middle - side_of_driver * 0.04, wy - 0.28, floor + 0.06)))
    if len(glass_tris):
        v = glass_tris.reshape(-1, 3)
        front = v[(np.abs(v[:, 0] - middle) < 0.45) & (v[:, 1] > wy)]
        if len(front):
            top = front[np.argmax(front[:, 2])]
            parts.append(mirror((middle, top[1] - 0.06, top[2] - 0.1)))
    for side in (-1, 1):
        reach = ray((middle + side * 0.3, wy - 0.15, wz + 0.02), (side, 0, 0), body_tris)
        if reach and reach < 0.75:
            parts.append(handle((middle + side * (0.3 + reach - 0.02), wy - 0.15, wz + 0.02), side))
    return parts

def missing_wheel(seat_back):
    """A steering wheel and column for a cabin that has seats but no wheel."""
    x, y, z = seat_back
    centre = np.array([x, y + 0.6, z + 0.12])
    column = Part("Steering_Column")
    column.bar(centre, centre + np.array([0, 0.24, -0.13]), 0.045, "Int_Dark")
    return centre, 0.17, [steering_wheel(centre, 0.17), column]

STYLES = {  # wheel radius, dash depth, seat drop below the windscreen, seat material, rows
    "sedan": (0.17, 0.30, 0.56, "Int_Seat", 2), "sports": (0.155, 0.28, 0.52, "Int_Sport", 1),
    "suv": (0.18, 0.30, 0.62, "Int_Seat", 2), "truck": (0.23, 0.26, 0.75, "Int_Seat", 1),
    "bus": (0.25, 0.30, 0.85, "Int_Seat", 1), "van": (0.20, 0.28, 0.68, "Int_Seat", 1),
}

def cockpit(screen_tris, style, extra=None):
    """A first-person cab for a vehicle whose windows are painted on a closed body.
    It is a separate file: the exterior is not touched."""
    radius, depth, drop, seat, rows = STYLES[style]
    v = screen_tris.reshape(-1, 3)
    base_z, top_z = np.percentile(v[:, 2], 2), v[:, 2].max()
    base_y = np.percentile(v[:, 1], 98)
    top_y = v[v[:, 2] > top_z - 0.08, 1].max()
    half = float(np.percentile(np.abs(v[:, 0]), 95))
    floor = max(0.28, base_z - drop)
    driver = -half * 0.5
    wheel = np.array([driver, base_y - depth - 0.06, base_z - 0.04])
    cab = Part("Cab")
    cab.box((0, base_y - depth / 2, base_z - 0.12), (half * 1.94, depth, 0.16), "Int_Trim")
    cab.box((0, base_y - depth / 2, base_z - 0.035), (half * 1.94, depth, 0.012), "Int_Dark")
    cab.box((0, base_y - 0.08, (base_z + floor) / 2 - 0.1), (half * 1.8, 0.06, base_z - floor - 0.2), "Int_Dark")
    back = wheel[1] - (1.55 if rows == 2 else 0.9)
    cab.box((0, (base_y + back) / 2, floor - 0.02), (half * 1.94, base_y - back, 0.04), "Int_Dark")
    for side in (-1, 1):
        x = side * (half + 0.02)
        cab.box((x, (base_y - 0.1 + back) / 2, (floor + base_z - 0.08) / 2), (0.05, base_y - 0.1 - back, base_z - 0.08 - floor), "Int_Trim")
        cab.box((x - side * 0.07, wheel[1] - 0.15, base_z - 0.22), (0.1, 0.5, 0.05), "Int_Dark")  # armrest
        cab.box((x - side * 0.032, wheel[1] - 0.05, base_z - 0.15), (0.025, 0.13, 0.03), "Int_Metal")  # handle
        cab.bar((x, base_y, base_z), (side * half * 0.93, top_y, top_z), 0.07, "Int_Dark")  # pillar
    cab.box((0, top_y - 0.03, top_z + 0.02), (half * 1.95, 0.12, 0.06), "Int_Dark")  # header
    seat_y, seat_z = wheel[1] - 0.4, floor + 0.2
    places = [(driver, seat_y), (-driver, seat_y)]
    if rows == 2:
        places += [(driver, seat_y - 0.85), (-driver, seat_y - 0.85)]
    for x, y in places:
        w = min(0.5, half * 0.8)
        cab.box((x, y, seat_z - 0.05), (w, 0.46, 0.12), seat)
        cab.box((x, y - 0.27, seat_z + 0.28), (w, 0.13, 0.58), seat)
        cab.box((x, y - 0.3, seat_z + 0.66), (w * 0.5, 0.1, 0.16), seat)
        cab.box((x, y, (seat_z + floor) / 2 - 0.05), (w * 0.7, 0.3, seat_z - floor - 0.1), "Int_Dark")
    if style not in ("truck", "bus", "van"):
        cab.box((0, seat_y + 0.22, floor + 0.08), (0.18, 0.75, 0.16), "Int_Trim")
    if extra == "police":
        cab.box((0.05, base_y - depth - 0.01, base_z - 0.09), (0.22, 0.04, 0.14), "Int_Dark")
        flat(cab, np.array([0.05, base_y - depth - 0.032, base_z - 0.09]), -FORWARD, 0.19, 0.11, "Int_Mirror")
    elif extra == "taxi":
        cab.box((0.12, base_y - depth + 0.05, base_z + 0.01), (0.14, 0.08, 0.06), "Int_Dark")
        flat(cab, np.array([0.12, base_y - depth + 0.008, base_z + 0.01]), -FORWARD, 0.1, 0.035, "Int_Amber")
    else:
        for i in range(3):  # radio and heater controls
            cab.box((0.02 + i * 0.06, base_y - depth - 0.008, base_z - 0.12), (0.035, 0.02, 0.035), "Int_Metal")
    column = Part("Steering_Column")
    column.bar(wheel, (driver, base_y - depth + 0.08, base_z - 0.14), 0.045, "Int_Dark")
    parts = [cab, column, steering_wheel(wheel, radius)]
    parts += instruments((driver, base_y - depth + 0.02, base_z + 0.005), 0.3)
    big = style in ("truck", "bus", "van")
    parts.append(gear_selector((driver + 0.33 if big else 0.0, wheel[1] - 0.12, floor + (0.05 if big else 0.16))))
    parts.append(handbrake((driver + 0.4 if big else 0.06, wheel[1] - 0.3, floor + (0.08 if big else 0.17))))
    parts.append(mirror((0.0, top_y - 0.08, top_z - 0.1)))
    return parts

def two_wheeler(handlebar_tris):
    """A small speedometer pod on the handlebars."""
    v = handlebar_tris.reshape(-1, 3)
    top = v[v[:, 2] > v[:, 2].max() - 0.2]
    middle = top[np.abs(top[:, 0]) < 0.1]
    y = middle[:, 1].mean() if len(middle) else top[:, 1].mean()
    z = middle[:, 2].max() if len(middle) else v[:, 2].max() - 0.15
    parts = instruments((0.0, y - 0.04, z + 0.06), 0.17)
    for part in parts:  # the cluster looks up at a standing or seated rider
        part.name = "Bike_" + part.name
    return parts

def style_for(name):
    if "bus" in name and "microbus" not in name:
        return "bus"
    if re.search(r"van|food|ice-cream", name):
        return "van"
    if re.search(r"truck|transporter", name) and not re.search(r"pickup|monster", name):
        return "truck"
    if re.search(r"sports|coupe|muscle", name):
        return "sports"
    if re.search(r"suv|4x4|pickup|monster", name):
        return "suv"
    return "sedan"

def triangles(part):
    return sum(len(f) - 2 for f, _ in part.faces)
