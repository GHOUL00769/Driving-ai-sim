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
        self.normal = None  # set on turning parts: their axis, towards the driver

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

SEGMENTS = {"0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "8": "abcdefg",
            "E": "afged", "F": "afge"}
STROKES = {"a": (0, 1, 1, 0), "g": (0, 0, 1, 0), "d": (0, -1, 1, 0), "f": (-1, .5, 0, 1),
           "b": (1, .5, 0, 1), "e": (-1, -.5, 0, 1), "c": (1, -.5, 0, 1)}
DIAL_START, DIAL_END, DIAL_MAX_KMH = 220.0, -40.0, 120.0  # needle angles (degrees) at zero and full

def lettering(part, text, centre, normal, height, material="Int_White"):
    """Seven-segment characters, so dials and readouts need no texture."""
    u, v, n = facing(normal)
    w, t = height * 0.5, height * 0.14
    for i, ch in enumerate(text):
        c = centre + u * (i - (len(text) - 1) / 2) * w * 1.35
        for name in SEGMENTS[ch]:
            x, y, flat_, upright = STROKES[name]
            flat(part, c + u * x * w / 2 + v * y * height / 2 + n * 0.0005, n,
                 w if flat_ else t, height / 2 if upright else t, material)

def instruments(centre, width, normal=None, full=True):
    """Speedometer, fuel gauge, gear display and warning lamps, facing the driver.
    full=False gives a speed dial only, as on a bicycle computer."""
    normal = unit(np.array((0, -1.0, 0.25) if normal is None else normal, float))
    u, v, n = facing(normal)
    c = np.array(centre, float)
    k = width / 0.34
    pod = Part("Instrument_Cluster")
    pod.box(c - n * 0.025 * k, (width if full else 0.15 * k, 0.05 * k, 0.15 * k), "Int_Dark", (u, -n, v))
    needles = []
    for name, dx, radius in ((("Needle_Speed", -0.07, 0.062), ("Needle_Fuel", 0.075, 0.042)) if full
                             else (("Needle_Speed", 0.0, 0.062),)):
        d = c + u * dx * k + n * 0.002
        disc(pod, d, n, radius * k, "Int_Trim", 16)
        at = lambda t, r: d + (u * math.cos(math.radians(t)) + v * math.sin(math.radians(t))) * r * k + n * 0.0015
        if radius > 0.05:  # numbers that match the game: 0, 40, 80 and 120 km/h
            for kmh in (0, 40, 80, 120):
                lettering(pod, str(kmh), at(DIAL_START + (DIAL_END - DIAL_START) * kmh / DIAL_MAX_KMH, radius * 0.5), n, 0.011 * k)
        else:
            lettering(pod, "E", at(DIAL_START - 20, radius * 0.45), n, 0.012 * k)
            lettering(pod, "F", at(DIAL_END + 20, radius * 0.45), n, 0.012 * k)
        for t in np.linspace(math.radians(220), math.radians(-40), 7 if radius > 0.05 else 3):
            flat(pod, d + (u * math.cos(t) + v * math.sin(t)) * radius * 0.8 * k + n * 0.001, n,
                 0.004 * k, 0.012 * k, "Int_White", t - math.pi / 2)
        needle = Part(name, d + n * 0.004)  # pivot at the dial centre, turns about the face normal
        needle.normal = n
        tilt = math.radians(DIAL_START)  # modelled at zero / empty
        tip = (u * math.cos(tilt) + v * math.sin(tilt))
        side = np.cross(n, tip)
        needle.poly([needle.origin - side * 0.004 * k, needle.origin + tip * radius * 0.85 * k,
                     needle.origin + side * 0.004 * k], "Int_Red")
        if np.cross(needle.verts[1] - needle.verts[0], needle.verts[2] - needle.verts[0]) @ n < 0:
            needle.faces[0] = (needle.faces[0][0][::-1], "Int_Red")
        needles.append(needle)
    if not full:
        return [pod] + needles
    g = c + u * 0.006 * k + v * 0.042 * k + n * 0.002
    flat(pod, g, n, 0.03 * k, 0.04 * k, "Int_Trim")
    # The gear readout is its own piece: the game replaces it with the real gear.
    glyph = Part("Gear_Display", g + n * 0.002)
    glyph.normal = n
    for dx, angle in ((-0.007, 0.0), (0.007, 0.0), (0.0, 0.5)):
        flat(glyph, g + u * dx * k + n * 0.002, n, 0.004 * k, 0.026 * k, "Int_White", angle)
    needles.append(glyph)
    for i, mat in enumerate(("Int_Red", "Int_Amber", "Int_White")):
        flat(pod, c + u * (0.004 + i * 0.016) * k - v * 0.048 * k + n * 0.002, n, 0.01 * k, 0.01 * k, mat)
    return [pod] + needles

def steering_wheel(centre, radius, tilt=0.4):
    part = Part("SteeringWheel", centre)
    c = np.array(centre, float)
    n = unit(np.array([0, -1.0, tilt]))
    part.normal = n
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
    rim = verts[np.unique(tris[ids])]
    axis = np.linalg.svd(rim - rim.mean(0), full_matrices=False)[2][2]
    extra = [ids]
    for other in pieces:
        p = verts[np.unique(tris[other])]
        oc = (p.min(0) + p.max(0)) / 2
        depth = (p - c) @ axis
        inside = np.linalg.norm(p - c - np.outer(depth, axis), axis=1).max() < 1.12 * r and np.abs(depth).max() < 0.07
        hub = np.linalg.norm(oc - c) < 0.35 * r and np.ptp(p, axis=0).max() < 1.2 * r
        if other is not ids and (hub or inside):  # spokes and horn button turn with the rim
            extra.append(other)
    return c, r, np.concatenate(extra)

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

def windscreen(tris, height, painted=False):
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
    if painted:  # dark trim and grilles also face forward: take the biggest raked area
        pick &= (n[:, 2] > 0.12) & (c[:, 2] > 0.55 * height)
        if not pick.any():
            return None
        area = length * pick
        front = max(c[pick, 1], key=lambda y: area[(c[:, 1] > y - 1.0) & (c[:, 1] <= y)].sum())
        pick &= (c[:, 1] > front - 1.0) & (c[:, 1] <= front)
    else:
        front = c[pick, 1].max()
        pick &= c[:, 1] > front - 1.3
    found = tris[pick]
    return found if np.ptp(found[:, :, 2]) > 0.15 and np.ptp(found[:, :, 0]) > 0.4 else None

# ---- the three cases ---------------------------------------------------------

def boxes_of(verts, tris):
    """(triangle ids, lowest corner, highest corner) of every connected piece."""
    out = []
    for ids in islands(verts, tris):
        p = verts[np.unique(tris[ids])]
        out.append((ids, p.min(0), p.max(0)))
    return out

def headroom(x, y, z, tris):
    """Height of the roof above a point, or None in an open car."""
    hit = ray((x, y, z), UP, tris)
    return z + hit if hit else None

def visible(eye, point, tris):
    """`point`, or the nearest spot to it along the line of sight that is not
    hidden behind the body."""
    way = np.array(point, float) - eye
    far = float(np.linalg.norm(way))
    hit = ray(eye, way, tris)
    return eye + way / far * (hit - 0.04) if hit and hit < far + 0.02 else np.array(point, float)

def resize(parts, about, factor):
    for part in parts:
        part.verts = [about + (v - about) * factor for v in part.verts]
        part.origin = about + (part.origin - about) * factor

def refit_cabin(verts, tris, glass, wheel, old_radius, middle, style, find_seats=True, ceiling=None, base=None):
    """Fits a see-through cabin to a driver. verts/tris: the body without the
    steering wheel. Returns what to move, delete and add; nothing is changed here.
    The wheel keeps its own design: it is only resized and moved."""
    wx, wy, wz = (float(q) for q in wheel)
    side_of_driver = -1 if wx < middle else 1
    big = style in ("truck", "bus", "van")
    problems, parts, moves = [], [], []
    screen = windscreen(glass - np.array((middle, 0, 0)), float(verts[:, 2].max())) if len(glass) else None
    if base is None:
        base = float(np.percentile(screen[:, :, 2], 2)) if screen is not None else wz - 0.05
    pieces = boxes_of(verts, tris)
    # only the body shell and the glass count as a roof, not seats or trim
    shell = np.vstack([verts[tris[ids]] for ids, lo, hi in pieces if len(ids) > 400 or hi[1] - lo[1] > 2.0]
                      + ([glass] if len(glass) else []) + [np.zeros((0, 3, 3))])
    roofs = [r for r in (headroom(wx, wy - d, max(base, wz), shell) for d in (0.35, 0.45)) if r]
    roof = ceiling if ceiling else (min(roofs) if roofs else None)
    eye_z = base + 0.40
    if roof:
        eye_z = min(eye_z, roof - 0.08)
    if eye_z < base + 0.22:
        eye_z = base + 0.22
        problems.append("very low roof")
    radius = float(np.clip(0.34 * (eye_z - base) + 0.045, 0.125, 0.22 if big else 0.18))
    radius = min(radius, old_radius * 1.1)
    top = eye_z - 0.11
    glass_ahead = ray((wx, wy, top), FORWARD, glass) if len(glass) else None
    new_y = wy if glass_ahead is None else wy + float(np.clip(glass_ahead - 0.14, -0.15, 0.12))
    # the wheel stands in front of the dashboard, never sunk into it
    start = new_y - 0.12  # just behind the wheel, ahead of the seat back
    faces = [ray((wx + dx * radius, start, top - (0.92 - dz) * radius), FORWARD, verts[tris])
             for dx in (-0.7, 0.0, 0.7) for dz in (-0.5, 0.0, 0.35)]
    faces = [f for f in faces if f and f > 0.05]  # nearer than that is the seat, not the dash
    if faces:
        new_y = max(new_y - 0.2, min(new_y, start + min(faces) - 0.05))
    centre = np.array((wx, new_y, top - 0.92 * radius))
    eye = np.array((wx, new_y - 0.43, eye_z))

    # the modelled steering column: a thin rod next to the old wheel
    remove = [ids for ids, lo, hi in pieces if len(ids) <= 60 and hi[0] - lo[0] < 0.12 and hi[1] - lo[1] > 0.12
              and np.linalg.norm((lo + hi) / 2 - np.array((wx, wy, wz))) < 0.4]
    # front seat: the foremost upright cushion behind the wheel in front of the driver
    seats = [(ids, lo, hi) for ids, lo, hi in pieces
             if 0.36 < hi[0] - lo[0] < 1.9 and lo[0] - 0.05 <= wx <= hi[0] + 0.05 and len(ids) <= 400
             and wy - 1.1 < (lo[1] + hi[1]) / 2 < wy + 0.1 and hi[1] - lo[1] < 0.55 and hi[2] - lo[2] < 0.85
             and hi[2] < (roof if roof else base + 0.9) + 0.05 and hi[2] > base - 0.25 and find_seats]
    backs = [q for q in seats if q[2][2] - q[1][2] > 0.2 and q[2][1] - q[1][1] < 0.34]
    back = max(backs, key=lambda q: q[2][1], default=None)
    floor_drop = ray((middle, new_y - 0.4, eye_z - 0.15), -UP, verts[tris])
    floor = eye_z - 0.15 - floor_drop if floor_drop else base - 0.45
    seat_top = None
    if back is not None:
        ids, lo, hi = back
        want = max(0.0, float(hi[1]) - (eye[1] - 0.08))
        behind = [q[2][1] for q in backs if q[2][1] < lo[1]]
        limit = min(0.45, float(lo[1]) - max(behind) + 0.05) if behind else 0.45
        shift = min(want, max(limit, 0.0))
        if want - shift > 0.05:
            problems.append("front seat cannot move back far enough")
        if shift > 0.005:
            offset = np.array((0.0, -shift, 0.0))
            moves.append((ids, offset))
            for cid, clo, chi in seats:  # its own cushion moves with it
                if cid is not ids and chi[2] - clo[2] <= 0.2 and abs((clo[1] + chi[1]) / 2 - hi[1]) < 0.35:
                    moves.append((cid, offset))
        seat_top = (float(lo[1]) - shift, float(hi[1]) - shift, float(hi[2]))
    else:
        eye_back = eye[1] - 0.16
        for x in (wx, 2 * middle - wx):
            seat = Part("Seat_" + ("L" if x < middle else "R"))
            seat.box((x, eye_back, base - 0.02), (0.46, 0.1, 0.42), "Int_Seat")
            seat.box((x, eye_back + 0.22, base - 0.26), (0.46, 0.4, 0.09), "Int_Seat")
            parts.append(seat)
        seat_top = (eye_back - 0.05, eye_back + 0.05, base + 0.19)
    for x in (wx, 2 * middle - wx):
        y = seat_top[0] + 0.06
        above = headroom(x, y, seat_top[2] + 0.005, shell)
        height = 0.14 if above is None else min(0.14, above - 0.02 - seat_top[2])
        if height >= 0.05:
            rest = Part("Headrest_" + ("L" if x < middle else "R"))
            rest.box((x, y, seat_top[2] + height / 2), (0.2, 0.08, height), "Int_Seat")
            parts.append(rest)
        elif x == wx:
            problems.append("no room for headrests")

    column = Part("Steering_Column")
    end = centre + np.array((0.0, 0.2, -0.13))
    column.bar(centre + np.array((0, 0.015, -0.008)), end, 0.042, "Int_Dark")
    column.bar(centre + (end - centre) * 0.45, end, 0.08, "Int_Trim")
    parts.append(column)
    # fascia under the windscreen, as wide as this cabin, with a centre stack
    fy, fz = new_y + 0.2, base - 0.1
    reach = [ray((middle, fy - 0.08, fz), (side, 0, 0), verts[tris]) for side in (-1, 1)]
    half = [min(q, 1.1) - 0.02 if q else abs(wx - middle) + 0.25 for q in reach]
    dash = Part("Dashboard_Fascia")
    dash.box((middle + (half[1] - half[0]) / 2, fy, fz), (half[0] + half[1], 0.07, 0.11), "Int_Trim")
    dash.box((middle + (half[1] - half[0]) / 2, fy - 0.045, fz + 0.058), (half[0] + half[1], 0.07, 0.014), "Int_Dark")
    dash.box((middle, fy - 0.05, fz - 0.04), (0.24, 0.05, 0.17), "Int_Dark")
    flat(dash, np.array((middle, fy - 0.076, fz - 0.005)), -FORWARD, 0.17, 0.06, "Int_Mirror")  # radio screen
    for i in (-1, 0, 1):
        dash.box((middle + i * 0.055, fy - 0.08, fz - 0.075), (0.028, 0.012, 0.028), "Int_Metal")
    passenger = 2 * middle - wx
    flat(dash, np.array((passenger, fy - 0.036, fz - 0.015)), -FORWARD, 0.28, 0.005, "Int_Dark")  # glovebox
    parts.append(dash)
    # seen from the eye, the dials sit in the upper half of the wheel, above the hub
    through = centre[2] + radius * 0.55
    pod_y = new_y + 0.09
    pod_z = eye_z + (through - eye_z) * (pod_y - eye[1]) / (new_y - eye[1])
    width = min(0.3, radius * 1.8)
    # both dials must be in sight. If the dashboard would hide them, raise the
    # cluster inside the rim, then bring it a little towards the driver.
    whole = verts[tris]
    best = (0.0, None)
    for lift in np.arange(0.0, 0.055, 0.01):
        pod = np.array((wx, pod_y, pod_z + lift))
        factor = 1.0
        for dx in (-width * 0.22, width * 0.22):
            for dz in (-0.02, 0.01):
                spot = pod + np.array((dx, 0.0, dz))
                seen = visible(eye, spot, whole)
                factor = min(factor, float(np.linalg.norm(seen - eye) / np.linalg.norm(spot - eye)))
        if factor > best[0] + 1e-3:
            best = (factor, pod)
        if factor >= 0.9:
            break
    factor, pod = best
    cluster = instruments(pod, width)
    if factor < 1.0:  # shrink about the eye: same picture, nearer to the driver
        resize(cluster, eye, max(factor, 0.88))  # any nearer and it leaves the wheel behind
    if factor < 0.86:
        problems.append("dashboard partly hides the dials")
    parts += cluster

    bench = back is not None and back[2][0] - back[1][0] > 0.9
    if bench:  # a bench seat has no room between: column shifter, brake under the dash
        parts.append(gear_selector((wx - side_of_driver * radius * 1.45, new_y + 0.08, centre[2] - 0.17)))
        parts.append(handbrake((wx + side_of_driver * radius * 1.25, new_y + 0.12, max(floor + 0.05, base - 0.22))))
    else:
        parts.append(gear_selector((middle, new_y - 0.08, base - 0.44)))
        parts.append(handbrake((middle - side_of_driver * 0.05, new_y - 0.2, base - 0.42)))
    highest = float(verts[np.unique(tris), 2].max())
    if roof is None:  # open car: the mirror hangs from the windscreen frame
        p = verts[np.unique(tris)]
        # the frame's top bar often has corners only, so look across the full width
        frame = p[(np.abs(p[:, 0] - middle) < 1.2) & (p[:, 1] > new_y) & (p[:, 1] < new_y + 1.0)]
        if len(frame):
            high = frame[np.argmax(frame[:, 2])]
            parts.append(mirror((middle, high[1] - 0.03, high[2] - 0.1)))
    elif len(glass):
        v = glass.reshape(-1, 3)
        front = v[(np.abs(v[:, 0] - middle) < 0.45) & (v[:, 1] > new_y)]
        if len(front):
            high = front[np.argmax(front[:, 2])]
            z = min(max(high[2] - 0.08, eye_z + 0.03), roof - 0.06, highest - 0.1)
            spot = np.array((middle, high[1] - 0.05, z))
            hung = mirror(spot)
            seen = visible(eye, spot - UP * 0.01, shell)
            factor = float(np.linalg.norm(seen - eye) / np.linalg.norm(spot - UP * 0.01 - eye))
            if factor < 1.0:
                resize([hung], eye, max(factor, 0.6))
            parts.append(hung)
    for side in (-1, 1):
        hit = ray((middle + side * 0.3, new_y - 0.2, base - 0.08), (side, 0, 0), verts[tris])
        if hit and hit < 0.9:
            parts.append(handle((middle + side * (0.3 + hit - 0.02), new_y - 0.2, base - 0.08), side))
    return {"centre": centre, "radius": radius, "eye": eye, "roof": roof, "base": base,
            "moves": moves, "remove": remove, "parts": parts, "problems": problems}

def missing_wheel(seat_back):
    """A steering wheel for a cabin that has seats but no wheel."""
    x, y, z = seat_back
    centre = np.array([x, y + 0.6, z + 0.12])
    return centre, 0.17, [steering_wheel(centre, 0.17)]

STYLES = {  # wheel radius, dash depth, seat drop below the windscreen, seat material, rows
    "sedan": (0.17, 0.30, 0.56, "Int_Seat", 2), "sports": (0.155, 0.28, 0.52, "Int_Sport", 1),
    "suv": (0.18, 0.30, 0.62, "Int_Seat", 2), "truck": (0.23, 0.26, 0.75, "Int_Seat", 1),
    "bus": (0.25, 0.30, 0.85, "Int_Seat", 1), "van": (0.20, 0.28, 0.68, "Int_Seat", 1),
}

# ---- painted windows: a first-person copy of the vehicle's own body ---------

def along_outline(i, bary, inside, removed):
    """Splits a boundary triangle exactly where its edges cross the outline."""
    odd = int(np.argmax(inside != (inside.sum() > 1)))  # the corner on its own
    a, b, c = bary[odd], bary[(odd + 1) % 3], bary[(odd + 2) % 3]

    def crossing(p, q):
        low, high = 0.0, 1.0
        for _ in range(5):
            middle = (low + high) / 2
            if removed(i, (p + (q - p) * middle)[None])[0] == inside[odd]:
                low = middle
            else:
                high = middle
        return p + (q - p) * (low + high) / 2
    ab, ac = crossing(a, b), crossing(a, c)
    alone = bool(inside[odd])
    return [(i, np.array((a, ab, ac)), alone), (i, np.array((ab, b, c)), not alone), (i, np.array((ab, c, ac)), not alone)]

def split(i, bary, tri, removed, samples, fine):
    corners = bary @ tri
    edge = max(np.linalg.norm(corners[k] - corners[(k + 1) % 3]) for k in range(3))
    inside = removed(i, samples @ bary)
    mixed = inside.any() and not inside.all()
    if edge > fine and (mixed or edge > 0.3):
        ab, bc, ca = (bary[0] + bary[1]) / 2, (bary[1] + bary[2]) / 2, (bary[2] + bary[0]) / 2
        parts = [split(i, np.array(q), tri, removed, samples, fine)
                 for q in ((bary[0], ab, ca), (ab, bary[1], bc), (ca, bc, bary[2]), (ab, bc, ca))]
        if all(len(p) == 1 for p in parts) and len({p[0][2] for p in parts}) == 1:
            return [(i, bary, parts[0][0][2])]  # nothing to separate here after all
        return [q for p in parts for q in p]
    if inside[:3].all() or not inside[:3].any():
        return [(i, bary, bool(inside[:3].all()))]
    return along_outline(i, bary, inside[:3], removed)

def cut(tris, affected, removed, fine):
    """Splits triangles until the window area can be separated from the rest.
    affected(i) says whether triangle i can touch a window; removed(i, bary)
    tells which of the points (rows of barycentric weights) lie in one.
    Returns [(triangle index, 3x3 barycentric corners, is window)]."""
    out = []
    samples = np.array([(1, 0, 0), (0, 1, 0), (0, 0, 1), (.5, .5, 0), (0, .5, .5), (.5, 0, .5), (1 / 3, 1 / 3, 1 / 3)])
    for i, tri in enumerate(tris):
        if not affected(i):
            out.append((i, np.eye(3), False))
            continue
        out += split(i, np.eye(3), tri, removed, samples, fine)
    return out

def first_person(tris, uvs, panes, dark, middle, style, extra=None):
    """tris: the body's triangles (n,3,3); uvs: (n,3,2). panes: triangles of the
    separate window meshes, or None when windows are only painted, in which case
    dark(uv points) says which points of the texture are window.
    Returns None without a windscreen."""
    radius, depth, drop, seat_mat, rows = STYLES[style]
    shift = np.array((middle, 0, 0))
    top = float(tris[:, :, 2].max())
    if panes is None:
        grid = np.array([(a, b, 6 - a - b) for a in range(7) for b in range(7 - a)]) / 6
        mostly = [dark(grid @ u).mean() > 0.6 for u in uvs]
        screen = windscreen(tris[np.array(mostly)] - shift, top, painted=True) if any(mostly) else None
    else:
        screen = windscreen(panes - shift, top)
    if screen is None:
        return None
    v = screen.reshape(-1, 3) + shift
    base_z, top_z = float(np.percentile(v[:, 2], 2)), float(v[:, 2].max())
    base_y = float(np.percentile(v[:, 1], 98))
    top_y = float(v[v[:, 2] > top_z - 0.08, 1].max())
    half = float(np.percentile(np.abs(v[:, 0] - middle), 95))
    floor = max(float(tris[:, :, 2].min()) + 0.12, base_z - drop)

    normals = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normals /= np.maximum(np.linalg.norm(normals, axis=1), 1e-12)[:, None]
    lows, highs = tris.min(1), tris.max(1)
    if panes is not None:
        # only the panes around the driver: a bus's rear windows stay painted
        reach = panes[panes[:, :, 1].max(1) > base_y - 3.5]
        plow, phigh = reach.min(1), reach.max(1)
        near = {}

        def affected(i):
            near[i] = reach[((plow <= highs[i] + 0.15) & (phigh >= lows[i] - 0.15)).all(1)]
            return len(near[i]) > 0

        def removed(i, bary):
            n, out = normals[i], []
            for point in bary @ tris[i]:
                hit = ray(point - n * 0.02, n, near[i])  # a pane just in front of it
                out.append(hit is not None and hit < 0.14)
            return np.array(out)
        pieces = cut(tris, affected, removed, 0.06)
    else:
        belt, back = base_z - 0.04, base_y - 3.2
        # the body's half width, from its large panels: mirrors stick out beyond
        large = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1) > 0.2
        wide = float(np.abs(tris[large, :, 0] - middle).max()) if large.any() else half + 0.2

        def affected(i):
            # flat roofs and bonnets are never windows, whatever their art
            return (highs[i, 2] > belt and highs[i, 1] > back and abs(normals[i, 2]) < 0.93
                    and lows[i, 2] < top_z - 0.02  # nor is anything above the glass
                    and abs(tris[i, :, 0].mean() - middle) < wide + 0.04)  # or the wing mirrors

        def removed(i, bary):
            p = bary @ tris[i]
            return dark(bary @ uvs[i]) & (p[:, 2] > belt) & (p[:, 1] > back)
        pieces = cut(tris, affected, removed, 0.05)

    kept, windows = [], []
    for i, bary, is_window in pieces:
        if is_window:
            if panes is None:
                windows.append(bary @ tris[i])
        else:
            kept.append((i, bary))
    under = []
    if panes is not None:  # body paint lying under the glass is inside the cab: it is the dash
        def below(i, bary):
            p = bary @ tris[i]
            return np.array([normals[i, 2] > 0.15 and q[1] > base_y - 2.2 and base_z - 0.4 < q[2] < base_z + 0.2
                             and ((q[1] < base_y - 0.1 and abs(q[0] - middle) < half + 0.2)  # behind the screen's foot
                                  or (ray(q + UP * 0.02, UP, reach) or 9) < 0.9) for q in p])
        samples = np.array([(1, 0, 0), (0, 1, 0), (0, 0, 1), (.5, .5, 0), (0, .5, .5), (.5, 0, .5), (1 / 3, 1 / 3, 1 / 3)])
        outside = []
        for i, bary in kept:
            for j, piece, is_under in split(i, bary, tris[i], below, samples, 0.08):
                (under if is_under else outside).append((j, piece))
        kept = outside
    body = np.array([bary @ tris[i] for i, bary in kept + under])
    glass = panes if panes is not None else np.array(windows).reshape(-1, 3, 3)

    flat_verts = body.reshape(-1, 3)
    index = np.arange(len(flat_verts)).reshape(-1, 3)
    wheel = (middle - half * 0.46, base_y - 0.28, base_z - 0.04)
    # the roof from above: looking up from inside would meet the sloping windscreen
    falls = [ray((wheel[0], wheel[1] - d, 20.0), -UP, tris) for d in (0.45, 0.6, 0.75)]
    ceiling = max((20.0 - f for f in falls if f), default=top) - 0.06
    ceiling = min(ceiling, base_z + 0.72 * (top_z - base_z) + 0.08)  # eye well inside the glass
    fit = refit_cabin(flat_verts, index, glass, wheel, radius, middle, style, find_seats=False, ceiling=ceiling,
                      base=base_z if panes is None else None)  # a few cut pieces would mislead
    wx, wy, wz = fit["centre"]
    eye = fit["eye"]
    r = fit["radius"]
    parts = fit["parts"] + [steering_wheel(fit["centre"], r)]
    walls = []
    for side in (-1, 1):
        hit = ray((middle, eye[1] + 0.1, base_z - 0.12), (side, 0, 0), body)
        walls.append(min(hit if hit else half + 0.1, half + 0.3) - 0.02)
    left, right = middle - walls[0], middle + walls[1]
    centre_x, width = (left + right) / 2, right - left
    rear = eye[1] - (1.25 if rows == 2 else 0.6)
    front = max(wy + 0.24, base_y - 0.02)
    cab = Part("Cab")
    cab.box((centre_x, (front + wy + 0.14) / 2, base_z - 0.035), (width * 0.97, front - wy - 0.14, 0.04), "Int_Dark")  # dash top
    cab.box((centre_x, (front + rear) / 2, floor - 0.02), (width, front - rear, 0.04), "Int_Dark")
    cab.box((centre_x, rear - 0.03, (floor + base_z) / 2 - 0.03), (width, 0.05, base_z - floor - 0.06), "Int_Trim")
    for x, side in ((left, -1), (right, 1)):
        cab.box((x, (front - 0.15 + rear) / 2, (floor + base_z - 0.06) / 2), (0.04, front - 0.15 - rear, base_z - 0.06 - floor), "Int_Trim")
        cab.box((x - side * 0.06, eye[1] + 0.2, base_z - 0.2), (0.09, 0.45, 0.04), "Int_Dark")  # armrest
    seats = [wx, 2 * middle - wx]
    for x in seats:  # the cushions from the fit stand on the floor
        legs = base_z - 0.305 - floor
        if legs > 0.04:
            cab.box((x, eye[1] + 0.06, floor + legs / 2), (0.34, 0.3, legs), "Int_Dark")
    if rows == 2 and base_z - floor > 0.3:  # a rear bench
        cab.box((centre_x, rear + 0.3, base_z - 0.3), (width * 0.85, 0.42, 0.1), seat_mat)
        cab.box((centre_x, rear + 0.08, base_z - 0.08), (width * 0.85, 0.11, 0.4), seat_mat)
    if extra == "police":
        cab.box((middle + 0.05, wy + 0.16, base_z - 0.02), (0.2, 0.04, 0.12), "Int_Dark")
        flat(cab, np.array([middle + 0.05, wy + 0.137, base_z - 0.02]), -FORWARD, 0.17, 0.09, "Int_Mirror")
    elif extra == "taxi":
        cab.box((middle + 0.1, wy + 0.18, base_z - 0.02), (0.14, 0.08, 0.06), "Int_Dark")
        flat(cab, np.array([middle + 0.1, wy + 0.138, base_z - 0.02]), -FORWARD, 0.1, 0.035, "Int_Amber")
    parts.append(cab)

    # the inside of the shell, so that roof, pillars and doors are solid from within
    inner = ((body[:, :, 1].max(1) > rear - 0.4) & (body[:, :, 1].min(1) < front + 0.05) & (body[:, :, 2].max(1) > floor))
    lining = []
    for tri in body[inner]:
        n = np.cross(tri[1] - tri[0], tri[2] - tri[0])
        lining.append((tri - unit(n) * 0.004)[::-1])
    # The first-person camera is fixed, so what it can never see is left out.
    kept = [q for q, seen in zip(kept, in_view(body[:len(kept)], eye)) if seen]
    under = [q for q, seen in zip(under, in_view(body[len(body) - len(under):], eye)) if seen]
    lining = np.array(lining).reshape(-1, 3, 3)
    facing_eye = (np.cross(lining[:, 1] - lining[:, 0], lining[:, 2] - lining[:, 0]) * (eye - lining.mean(1))).sum(1) > 0
    lining = lining[in_view(lining, eye) & facing_eye]
    glass = np.asarray(glass).reshape(-1, 3, 3)
    return {"glass_seen": glass[in_view(glass, eye)], "kept": kept, "dash": np.array([bary @ tris[i] for i, bary in under]).reshape(-1, 3, 3), "windows": np.array(windows).reshape(-1, 3, 3), "lining": lining, "parts": parts,
            "eye": eye, "radius": r, "problems": fit["problems"]}

VIEW_LOOK = unit(np.array((0.0, 1.0, -0.17)))  # how the first-person camera is aimed

def in_view(tris, eye):
    """False for triangles wholly outside one side of the camera's view. The
    limits are wider than the game's 72 degrees on a very wide phone screen."""
    right = unit(np.cross(VIEW_LOOK, UP))
    p = np.asarray(tris).reshape(-1, 3, 3) - eye
    depth, x, y = p @ VIEW_LOOK, p @ right, p @ np.cross(right, VIEW_LOOK)
    out = (depth < 0.02, x > depth * 2.1, -x > depth * 2.1, y > depth * 0.85, -y > depth * 0.85)
    return ~np.logical_or.reduce([side.all(1) for side in out])

def surface_points(tris, steps=12):
    """Points spread over every triangle, for finding the nearest surface."""
    grid = np.array([(a, b, steps - a - b) for a in range(steps + 1) for b in range(steps + 1 - a)]) / steps
    return (grid @ tris).reshape(-1, 3)

def side_mirror(mount, side, eye):
    """A mirror on a short stalk, turned towards the rider."""
    part = Part("Side_Mirror_" + ("L" if side < 0 else "R"))
    head = mount + np.array((side * 0.1, -0.02, 0.04))
    n = unit(eye - head)
    u, v, _ = facing(n)
    part.bar(mount, head - n * 0.015, 0.016, "Int_Dark")
    part.box(head, (0.12, 0.025, 0.085), "Int_Dark", (u, -n, v))
    flat(part, head + n * 0.014, n, 0.104, 0.07, "Int_Mirror")
    return part

def handlebar_cockpit(name, bar_tris, body_tris):
    """What a rider needs on top of the modelled handlebars. Returns the parts
    that turn with the bars, the parts fixed to the body, and the rider's eye."""
    v = surface_points(bar_tris)
    half = float(np.abs(v[:, 0]).max())
    grips = v[np.abs(v[:, 0]) > 0.85 * half]
    by, bz = float(np.median(grips[:, 1])), float(np.median(grips[:, 2]))
    eye = np.array((0.0, by - 0.48, bz + 0.40))
    # the top of the headlamp or clamp between the grips, where a cluster sits
    middle = v[(np.abs(v[:, 0]) < 0.08) & (np.abs(v[:, 1] - by) < 0.18) & (v[:, 2] < bz + 0.16)]
    top = float(middle[:, 2].max()) if len(middle) else bz
    y = float(middle[middle[:, 2] > top - 0.02, 1].mean()) if len(middle) else by
    bicycle = "bike" in name and "motor" not in name
    width = 0.11 if bicycle else 0.17 if re.search("e-scooter|tuk", name) else 0.19
    centre = np.array((0.0, y, top + (0.036 if bicycle else 0.075 * width / 0.34 + 0.004)))
    on_bar = instruments(centre, width, eye - centre, full=not bicycle)
    for part in on_bar:
        part.name = "Bike_" + part.name
    fixed = []
    if "tuk" in name:  # the only one modelled without levers and mirrors
        for side, label in ((-1, "Clutch"), (1, "Brake")):
            lever = Part(label + "_Lever")
            pivot = np.array((side * (half - 0.16), by + 0.02, bz))
            bend = pivot + np.array((side * 0.02, 0.055, 0.0))
            lever.bar(pivot, bend, 0.022, "Int_Metal")
            lever.bar(bend, np.array((side * (half - 0.02), by + 0.065, bz - 0.005)), 0.014, "Int_Metal")
            on_bar.append(lever)
        frame = surface_points(body_tris, 20)
        for side in (-1, 1):
            want = np.array((side * 0.42, by + 0.2, bz + 0.26))
            mount = frame[np.argmin(((frame - want) ** 2).sum(1))]
            fixed.append(side_mirror(mount, side, eye))
    return on_bar, fixed, eye

def racer_cockpit(name, wheel_tris, body_tris):
    """A display for an open single-seater: on the wheel of the race car (it
    turns with it), above the nose of the dragster."""
    v = surface_points(wheel_tris)
    rim = v[np.abs(v[:, 0] - v[:, 0].mean()) > 0.8 * np.abs(v[:, 0] - v[:, 0].mean()).max()]
    middle = (v.max(0) + v.min(0)) / 2
    eye = np.array((middle[0], float(rim[:, 1].min()) - 0.45, float(rim[:, 2].mean()) + 0.30))
    if "race" in name:
        centre = np.array((middle[0], v[:, 1].min() - 0.012, float(rim[:, 2].mean()) + 0.02))
        return instruments(centre, 0.15, eye - centre), [], eye
    centre = np.array((middle[0], v[:, 1].max() + 0.08, v[:, 2].max() + 0.07))
    parts = instruments(centre, 0.17, eye - centre)
    below = ray(centre, -UP, body_tris)
    stem = Part("Cluster_Stem")
    stem.bar(centre - UP * 0.02 + FORWARD * 0.03, centre + FORWARD * 0.03 - UP * (below or 0.25), 0.02, "Int_Dark")
    return [], parts + [stem], eye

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
