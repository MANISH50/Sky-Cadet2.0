# Builds the premium SC-320 (an original twin-jet airliner design) for the Core art pack.
#
#   blender -b --factory-startup -P tools/blender/airliner.py -- --out dlc/core/sc320 --ao 2048
#
# Writes sc320.gltf + sc320.bin + baked ambient-occlusion maps (sc320_ao_*.png) and the
# Godot .import files.
#
# Everything is modelled in GODOT coordinates (x right, y up, nose towards -z, metres),
# under a root empty that turns them into Blender's z-up frame; the glTF exporter turns
# them back, so every node below arrives in Godot with exactly the numbers used here.
#
# The moving parts sit on the SAME hinge points as the built-in model in
# scripts/aircraft/aircraft_visual.gd, so the game animates them with its existing code:
#   Wing_0/1 (frames)  -> Flap_0..3, Aileron_0/1, Spoiler_0..5
#   Stab_0/1 (frames)  -> Elevator_0/1
#   Engine_0/1 (frames)-> Fan_0/1, Reverser_0/1
#   Rudder, Gear_0..2 (struts), Axle_0..2 (wheels)
# Index order matches the built-in arrays: left side (-x) first.
# Mesh names starting with "ext_" are hidden in the cockpit view (like the built-in
# fuselage). Material names start with paint / livery / grey / metal / dark / window /
# glass / rubber; the game gives each its look and uses the baked map for shading.
import math
import os
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from godot_uid import uid_for  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default):
    return argv[argv.index(name) + 1] if name in argv else default


OUT = os.path.abspath(arg("--out", "dlc/core/sc320"))
AO = int(arg("--ao", "2048"))
SAMPLES = int(arg("--samples", "32"))
RES = "res://dlc/core/sc320/"

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
world = bpy.data.worlds.new("World")
scene.world = world
world.light_settings.distance = 1.5

# ----------------------------------------------------------------------------- helpers

MATS = {}


def mat(name, col, rough=0.5, metal=0.0):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (col[0], col[1], col[2], 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    MATS[name] = m
    return m


def look(kind, key):
    """A material of one kind ("paint", "livery", "grey") for one baked object."""
    base = {"paint": ((0.92, 0.93, 0.95), 0.3, 0.0), "livery": ((0.05, 0.22, 0.55), 0.3, 0.0),
            "grey": ((0.62, 0.64, 0.67), 0.45, 0.1)}[kind]
    return mat("%s.%s" % (kind, key), base[0], base[1], base[2])


METAL = mat("metal", (0.7, 0.71, 0.73), 0.28, 0.9)
DARK = mat("dark", (0.07, 0.07, 0.08), 0.5, 0.4)
WINDOW = mat("window", (0.05, 0.06, 0.08), 0.15, 0.2)
GLASS = mat("glass", (0.03, 0.04, 0.05), 0.05, 0.3)
RUBBER = mat("rubber", (0.03, 0.03, 0.03), 0.9)
STRUT = mat("metal_strut", (0.75, 0.76, 0.78), 0.3, 0.9)
FANMAT = mat("dark_fan", (0.16, 0.16, 0.17), 0.35, 0.8)

ROOT = bpy.data.objects.new("SC320", None)
scene.collection.objects.link(ROOT)
ROOT.rotation_euler = (math.pi / 2, 0, 0)   # Godot (x, y, z) -> Blender (x, -z, y)


def godot_basis(rot_deg):
    """Godot's Euler order (YXZ): B = Ry * Rx * Rz."""
    rx, ry, rz = (math.radians(a) for a in rot_deg)
    return (Matrix.Rotation(ry, 3, "Y") @ Matrix.Rotation(rx, 3, "X") @ Matrix.Rotation(rz, 3, "Z"))


def frame(name, pos, rot_deg=(0, 0, 0), parent=None):
    e = bpy.data.objects.new(name, None)
    scene.collection.objects.link(e)
    e.parent = parent or ROOT
    m = godot_basis(rot_deg).to_4x4()
    m.translation = Vector(pos)
    e.matrix_parent_inverse = Matrix.Identity(4)
    e.matrix_basis = m
    return e


def new_obj(name, bm, mats, parent, smooth=True, angle=40.0):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    for p in me.polygons:
        p.use_smooth = smooth
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    ob.parent = parent
    ob.matrix_parent_inverse = Matrix.Identity(4)
    if smooth:
        mod = ob.modifiers.new("smooth", "EDGE_SPLIT")
        mod.split_angle = math.radians(angle)
    return ob


def catmull(keys, t):
    n = len(keys)
    i = max(0, min(n - 2, int(math.floor(t))))
    u = t - i
    p0, p1, p2, p3 = keys[max(i - 1, 0)], keys[i], keys[i + 1], keys[min(i + 2, n - 1)]
    return 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (-p0 + 3 * p1 - 3 * p2 + p3) * u * u * u)


def quad(bm, a, b, c, d, mi=0):
    f = bm.faces.new([bm.verts.new(a), bm.verts.new(b), bm.verts.new(c), bm.verts.new(d)])
    f.material_index = mi
    return f


def box(bm, center, size, basis=None, mi=0):
    cx, cy, cz = center
    sx, sy, sz = (s / 2 for s in size)
    B = basis or Matrix.Identity(3)
    vs = []
    for dx, dy, dz in ((-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1), (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)):
        p = B @ Vector((dx * sx, dy * sy, dz * sz))
        vs.append(bm.verts.new((cx + p.x, cy + p.y, cz + p.z)))
    for idx in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (1, 2, 6, 5), (0, 4, 7, 3)):
        bm.faces.new([vs[i] for i in idx]).material_index = mi


def lathe(bm, profile, axis_pos, sides=32, mats=None):
    """Revolve [(z, r), ...] around the z axis through axis_pos (x, y)."""
    rings = []
    for (z, r) in profile:
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            ring.append(bm.verts.new((axis_pos[0] + math.cos(a) * r, axis_pos[1] + math.sin(a) * r, z)))
        rings.append(ring)
    for i in range(len(rings) - 1):
        for k in range(sides):
            k2 = (k + 1) % sides
            f = bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]))
            f.material_index = mats[i] if mats else 0
    return rings


def cylinder(bm, p0, p1, r, sides=12, mi=0, caps=True):
    p0, p1 = Vector(p0), Vector(p1)
    d = (p1 - p0).normalized()
    up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
    u = d.cross(up).normalized()
    v = d.cross(u).normalized()
    r0, r1 = [], []
    for k in range(sides):
        a = 2 * math.pi * k / sides
        o = (u * math.cos(a) + v * math.sin(a)) * r
        r0.append(bm.verts.new(p0 + o))
        r1.append(bm.verts.new(p1 + o))
    for k in range(sides):
        k2 = (k + 1) % sides
        bm.faces.new((r0[k], r0[k2], r1[k2], r1[k])).material_index = mi
    if caps:
        bm.faces.new(list(reversed(r0))).material_index = mi
        bm.faces.new(r1).material_index = mi


def airfoil(n=14):
    """Unit-chord section points (x along chord 0..1, y thickness fraction), closed loop:
    upper surface from the trailing edge to the leading edge, then the lower back."""
    pts = []
    for i in range(n + 1):
        x = 1.0 - 0.5 * (1 - math.cos(math.pi * i / n))
        pts.append((x, 1.0))
    for i in range(1, n):
        x = 0.5 * (1 - math.cos(math.pi * i / n))
        pts.append((x, -1.0))
    out = []
    for (x, s) in pts:
        t = 5 * (0.2969 * math.sqrt(max(x, 0)) - 0.126 * x - 0.3516 * x * x + 0.2843 * x ** 3 - 0.1036 * x ** 4)
        y = t * (1.0 if s > 0 else 0.62)   # flatter underside
        out.append((x, s * y))
    return out


AF = airfoil()


def wing_loft(bm, sections, mi=0, cap_mi=None, along="x"):
    """sections: [(span, le, chord, thick, height)]; the chord runs along +z (trailing edge
    at le + chord), thickness along y. along="y" builds a vertical surface (fin)."""
    rings = []
    for (s, le, c, t, h) in sections:
        ring = []
        for (x, y) in AF:
            zc = le + x * c
            if along == "x":
                ring.append(bm.verts.new((s, h + y * t * c, zc)))
            else:
                ring.append(bm.verts.new((h + y * t * c, s, zc)))
        rings.append(ring)
    n = len(AF)
    for i in range(len(rings) - 1):
        for k in range(n):
            k2 = (k + 1) % n
            bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k])).material_index = mi
    bm.faces.new(list(reversed(rings[0]))).material_index = mi if cap_mi is None else cap_mi
    bm.faces.new(rings[-1]).material_index = mi if cap_mi is None else cap_mi


def plate(bm, x0, x1, z0, z1, y, t0, t1, mi=0):
    """A control surface: a thin wedge from z0 (hinge, thickness t0) to z1 (edge, t1)."""
    pts = []
    for x in (x0, x1):
        pts.append([(x, y + t0 / 2, z0), (x, y + t1 / 2, z1), (x, y - t1 / 2, z1), (x, y - t0 / 2, z0)])
    a = [bm.verts.new(p) for p in pts[0]]
    b = [bm.verts.new(p) for p in pts[1]]
    for k in range(4):
        k2 = (k + 1) % 4
        bm.faces.new((a[k], a[k2], b[k2], b[k])).material_index = mi
    bm.faces.new(list(reversed(a))).material_index = mi
    bm.faces.new(b).material_index = mi


# ----------------------------------------------------------------------------- fuselage

# (z, centre y, half width, top, bottom): nose at -z.
FUS = [
    (-18.95, -0.32, 0.02, 0.02, 0.02),
    (-18.75, -0.3, 0.42, 0.42, 0.38),
    (-18.2, -0.24, 0.86, 0.92, 0.8),
    (-17.3, -0.15, 1.34, 1.45, 1.24),
    (-16.0, -0.06, 1.74, 1.86, 1.66),
    (-14.6, 0.0, 1.95, 1.98, 1.92),
    (-13.0, 0.0, 1.98, 1.98, 1.98),
    (11.5, 0.0, 1.98, 1.98, 1.98),
    (13.5, 0.12, 1.88, 1.86, 1.84),
    (15.5, 0.38, 1.58, 1.56, 1.36),
    (17.5, 0.72, 1.12, 1.12, 0.86),
    (19.4, 1.02, 0.6, 0.6, 0.42),
    (20.6, 1.15, 0.26, 0.26, 0.22),
    (21.05, 1.18, 0.12, 0.12, 0.12),
]
AROUND = 40


def fus_at(z):
    """Interpolated section at a z (Catmull-Rom between the keys)."""
    zs = [s[0] for s in FUS]
    if z <= zs[0]:
        return FUS[0]
    if z >= zs[-1]:
        return FUS[-1]
    i = 0
    while zs[i + 1] < z:
        i += 1
    t = i + (z - zs[i]) / (zs[i + 1] - zs[i])
    keys = list(zip(*FUS))
    return tuple(catmull(list(k), t) for k in keys)


def fus_point(z, ang, out=0.0):
    """A point on the skin: ang 0 = right side (+x), +90 = top."""
    _, yc, w, ht, hb = fus_at(z)
    c, s = math.cos(ang), math.sin(ang)
    h = ht if s >= 0 else hb
    return Vector(((w + out) * c, yc + (h + out) * s, z))


def build_fuselage():
    bm = bmesh.new()
    zs = []
    for i in range(len(FUS) - 1):
        z0, z1 = FUS[i][0], FUS[i + 1][0]
        steps = max(2, int((z1 - z0) / 0.9))
        if i < 5 or i > 7:
            steps = max(steps, 6)
        for j in range(steps):
            zs.append(z0 + (z1 - z0) * j / steps)
    zs.append(FUS[-1][0])
    rings = []
    for z in zs:
        rings.append([bm.verts.new(fus_point(z, 2 * math.pi * k / AROUND)) for k in range(AROUND)])
    for i in range(len(rings) - 1):
        for k in range(AROUND):
            k2 = (k + 1) % AROUND
            bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    # Belly fairing under the wing box.
    bb = bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=12, radius=1.0)
    for v in bb["verts"]:
        v.co = Vector((v.co.x * 1.72, -1.55 + v.co.y * 0.72, 1.0 + v.co.z * 5.6))
        for f in v.link_faces:
            f.material_index = 1
    # Tail cone exhaust (APU).
    cylinder(bm, (0, 1.18, 20.9), (0, 1.18, 21.3), 0.1, 12, 2)
    return new_obj("ext_Fuselage", bm, [look("paint", "fus"), look("grey", "fus"), METAL], ROOT, angle=50)


def skin_strip(bm, z0, z1, a0, a1, out, mi, steps=None):
    steps = steps or max(1, int((z1 - z0) / 0.6))
    prev = None
    for j in range(steps + 1):
        z = z0 + (z1 - z0) * j / steps
        row = [bm.verts.new(fus_point(z, a0, out)), bm.verts.new(fus_point(z, a1, out))]
        if prev:
            bm.faces.new((prev[0], row[0], row[1], prev[1])).material_index = mi
        prev = row


def angle_for_height(z, y, side):
    """The skin angle on one side at a height y."""
    _, yc, w, ht, hb = fus_at(z)
    h = ht if y >= yc else hb
    s = max(-0.999, min(0.999, (y - yc) / h))
    a = math.asin(s)
    return a if side > 0 else math.pi - a


def build_details():
    # Cabin windows, door outlines, the cheatline and the cockpit windscreen.
    bm = bmesh.new()
    for side in (-1, 1):
        z = -12.2
        while z < 11.8:
            if abs(z + 13.0) > 1.0 and abs(z - 12.6) > 1.0 and abs(z - 1.2) > 0.4:
                a0 = angle_for_height(z, 0.4, side)
                a1 = angle_for_height(z, 0.74, side)
                lo, hi = (a0, a1) if side > 0 else (a1, a0)
                skin_strip(bm, z - 0.12, z + 0.12, lo, hi, 0.012, 0, 1)
            z += 0.53
        # Cheatline in the airline colour, sweeping up into the nose.
        a0 = angle_for_height(0, -0.42, side)
        a1 = angle_for_height(0, -0.22, side)
        lo, hi = (a0, a1) if side > 0 else (a1, a0)
        skin_strip(bm, -15.5, 14.0, lo, hi, 0.01, 1, 40)
        # Doors (front and rear): darker panel outline.
        for dz in (-13.1, 12.6):
            a0 = angle_for_height(dz, -0.75, side)
            a1 = angle_for_height(dz, 1.1, side)
            lo, hi = (a0, a1) if side > 0 else (a1, a0)
            skin_strip(bm, dz - 0.44, dz - 0.4, lo, hi, 0.008, 2, 1)
            skin_strip(bm, dz + 0.4, dz + 0.44, lo, hi, 0.008, 2, 1)
            for y in (-0.75, 1.1):
                b0 = angle_for_height(dz, y - 0.02, side)
                b1 = angle_for_height(dz, y + 0.02, side)
                lo2, hi2 = (b0, b1) if side > 0 else (b1, b0)
                skin_strip(bm, dz - 0.44, dz + 0.44, lo2, hi2, 0.008, 2, 1)
        # Cockpit side windows.
        for (za, zb) in ((-17.15, -16.55), (-16.45, -15.75)):
            a0 = angle_for_height((za + zb) / 2, 0.55, side)
            a1 = angle_for_height((za + zb) / 2, 1.08, side)
            lo, hi = (a0, a1) if side > 0 else (a1, a0)
            skin_strip(bm, za, zb, lo, hi, 0.012, 3, 2)
    # Front windscreen: four panes across the top of the nose.
    for (za, zb) in ((-17.75, -17.2),):
        for (aa, ab) in ((math.radians(48), math.radians(78)), (math.radians(80), math.radians(100)), (math.radians(102), math.radians(132))):
            skin_strip(bm, za, zb, aa, ab, 0.012, 3, 2)
    return new_obj("ext_Details", bm, [WINDOW, look("livery", "fus"), DARK, GLASS], ROOT, smooth=False)


def build_tail():
    # Vertical fin, swept back, in the airline colour, with the rudder hinged at its back.
    bm = bmesh.new()
    sweep = math.tan(math.radians(38))
    secs = []
    for (y, c, t) in ((1.0, 6.4, 0.12), (2.0, 5.6, 0.12), (4.5, 4.1, 0.11), (7.4, 2.5, 0.1)):
        le = 12.8 + (y - 1.0) * sweep
        secs.append((y, le, c * 0.78, t, 0.0))   # the fixed fin: 78% of the chord
    wing_loft(bm, secs, 0, along="y")
    fin = new_obj("ext_Fin", bm, [look("livery", "fin")], ROOT, angle=60)
    # Rudder: hinge line along the fin's 78% chord line, tilted back.
    y0, y1 = 1.6, 7.2
    z0 = 12.8 + (y0 - 1.0) * sweep + 0.78 * (6.4 + (5.6 - 6.4) * (y0 - 1.0)) + 0.02
    z1 = 12.8 + (y1 - 1.0) * sweep + 0.78 * 2.6
    tilt = math.degrees(math.atan2(z1 - z0, y1 - y0))
    piv = frame("Rudder", (0.0, (y0 + y1) / 2, (z0 + z1) / 2), (tilt, 0, 0))
    rb = bmesh.new()
    half = math.hypot(z1 - z0, y1 - y0) / 2
    for i in range(8):
        ya = -half + 2 * half * i / 8
        yb = -half + 2 * half * (i + 1) / 8
        ca = 1.45 - 0.85 * (i / 8)
        cb = 1.45 - 0.85 * ((i + 1) / 8)
        pts = [(0.11, ya, 0), (0.11, yb, 0), (0.015, yb, cb), (0.015, ya, ca)]
        quad(rb, *pts)
        quad(rb, *[(-p[0], p[1], p[2]) for p in reversed(pts)])
    rb2 = rb
    bmesh.ops.remove_doubles(rb2, verts=rb2.verts, dist=0.001)
    new_obj("ext_RudderSkin", rb2, [look("livery", "fin")], piv, angle=60)
    return fin


def build_stabs():
    for i, side in enumerate((-1, 1)):
        st = frame("Stab_%d" % i, (side * 0.8, 0.9, 16.3), (0, -side * 30.0, side * 5.0))
        bm = bmesh.new()
        secs = []
        for (x, le, c, t) in ((-0.3, -1.4, 2.7, 0.11), (3.0, -1.0, 2.3, 0.1), (6.2, -0.55, 1.75, 0.09)):
            secs.append((side * x, le, c, t, 0.0))
        if side < 0:
            secs.reverse()
        wing_loft(bm, secs, 0)
        new_obj("ext_StabSkin_%d" % i, bm, [look("paint", "stab%d" % i)], st, angle=60)
        el = frame("Elevator_%d" % i, (side * 3.0, 0, 1.3), parent=st)
        eb = bmesh.new()
        plate(eb, -2.9, 2.9, 0.0, 0.95, 0.0, 0.11, 0.02, 0)
        new_obj("ext_ElevatorSkin_%d" % i, eb, [look("grey", "elev%d" % i)], el, angle=60)


def build_wings():
    for i, side in enumerate((-1, 1)):
        w = frame("Wing_%d" % i, (side * 1.6, -1.0, 0.2), (0, -side * 25.0, side * 5.0))
        bm = bmesh.new()
        # (span, leading edge, chord, thickness, height). The trailing edge leaves room for
        # the flaps (hinges at z 2.5 / 2.0) and the aileron (hinge at z 1.7).
        secs = [(-0.6, -2.75, 5.25, 0.13, 0.0), (0.4, -2.65, 5.15, 0.13, 0.0), (4.9, -2.35, 4.85, 0.12, 0.02),
                (5.1, -2.33, 4.33, 0.12, 0.02), (10.0, -1.6, 3.6, 0.11, 0.05), (11.4, -1.38, 3.08, 0.105, 0.06),
                (15.6, -0.75, 2.4, 0.1, 0.09), (16.0, -0.68, 2.25, 0.1, 0.1)]
        secs = [(side * s, le, c, t, h) for (s, le, c, t, h) in secs]
        if side < 0:
            secs.reverse()
        wing_loft(bm, secs, 0)
        # Winglet: a swept fin rising from the tip, in the airline colour.
        wl = []
        for (y, le, c) in ((0.1, -0.62, 2.1), (0.6, -0.35, 1.6), (2.3, 0.35, 0.75)):
            wl.append((y, le, c, 0.09, side * (16.0 + 0.18 * y)))
        wing_loft(bm, wl, 1, along="y")
        # Flap-track fairings under the wing.
        for x in (4.0, 7.6, 10.2):
            ft = bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=6, radius=1.0)
            for v in ft["verts"]:
                v.co = Vector((side * x + v.co.x * 0.18, -0.32 + v.co.y * 0.22, 2.4 + v.co.z * 1.5))
                for f in v.link_faces:
                    f.material_index = 2
        new_obj("Wing_%dSkin" % i, bm, [look("paint", "wing%d" % i), look("livery", "wing%d" % i), look("grey", "wing%d" % i)], w, angle=55)
        # Flaps: two panels per side (inner first), aileron, three spoilers.
        for k in range(2):
            f = frame("Flap_%d" % (i * 2 + k), (side * (2.5 + k * 5.0), -0.1, 2.5 - k * 0.5), parent=w)
            fb = bmesh.new()
            plate(fb, -2.4, 2.4, 0.0, 1.5 - 0.15 * k, 0.04, 0.13, 0.02)
            new_obj("FlapSkin_%d" % (i * 2 + k), fb, [look("grey", "flap")], f, angle=60)
        a = frame("Aileron_%d" % i, (side * 13.5, 0.03, 1.7), parent=w)
        ab = bmesh.new()
        plate(ab, -2.0, 2.0, 0.0, 0.85, 0.0, 0.1, 0.02)
        new_obj("AileronSkin_%d" % i, ab, [look("grey", "ail")], a, angle=60)
        for k in range(3):
            s = frame("Spoiler_%d" % (i * 3 + k), (side * (5.0 + k * 2.6), 0.19 - 0.025 * k, 1.35 - 0.12 * k), parent=w)
            sb = bmesh.new()
            plate(sb, -1.2, 1.2, 0.0, 0.95, 0.0, 0.04, 0.015)
            new_obj("SpoilerSkin_%d" % (i * 3 + k), sb, [look("grey", "spoiler")], s, angle=60)


def build_engines():
    for i, side in enumerate((-1, 1)):
        e = frame("Engine_%d" % i, (side * 5.8, -2.2, -3.2))
        bm = bmesh.new()
        prof = [(-1.72, 0.86), (-2.0, 0.89), (-2.12, 0.95), (-2.1, 1.03), (-1.9, 1.09), (-1.2, 1.12), (0.2, 1.1),
                (1.3, 1.0), (2.05, 0.82), (2.08, 0.66), (2.9, 0.52), (3.35, 0.4)]
        mats = [2, 2, 1, 1, 0, 0, 0, 0, 2, 2, 2]
        lathe(bm, prof, (0, 0), 36, mats)
        # Exhaust cone.
        lathe(bm, [(3.0, 0.32), (3.6, 0.22), (3.95, 0.03)], (0, 0), 24, [2, 2])
        # Pylon up into the wing.
        for (z0, z1, y0, y1, w0) in ((-1.4, 2.6, 0.85, 1.25, 0.34),):
            box(bm, (0, (y0 + y1) / 2 + 0.15, (z0 + z1) / 2 + 0.3), (w0, y1 - y0 + 0.5, z1 - z0 + 0.6), mi=0)
        # Fan face behind the blades.
        lathe(bm, [(-1.55, 0.0001), (-1.55, 0.87)], (0, 0), 24, [3])
        new_obj("Nacelle_%d" % i, bm, [look("paint", "eng%d" % i), METAL, look("grey", "eng%d" % i), DARK], e, angle=35)
        fan = frame("Fan_%d" % i, (0, 0, -1.8), parent=e)
        fb = bmesh.new()
        for b in range(20):
            ang = 2 * math.pi * b / 20
            B = Matrix.Rotation(ang, 3, "Z") @ Matrix.Rotation(math.radians(32), 3, "Y")
            box(fb, (math.cos(ang + math.pi / 2) * -0.5, math.sin(ang + math.pi / 2) * -0.5, 0.1), (0.2, 0.0, 0.02), B, 0)
        for b in range(20):
            ang = 2 * math.pi * b / 20
            B = Matrix.Rotation(ang, 3, "Z") @ Matrix.Rotation(math.radians(34), 3, "Y")
            p = Vector((0, 0.5, 0))
            p.rotate(Matrix.Rotation(ang, 3, "Z"))
            box(fb, (p.x, p.y, 0.12), (0.18, 0.66, 0.025), B, 0)
        lathe(fb, [(-0.42, 0.0001), (-0.3, 0.12), (-0.05, 0.26), (0.2, 0.28)], (0, 0), 20, [1, 1, 1])
        new_obj("FanSkin_%d" % i, fb, [FANMAT, METAL], fan, smooth=False)
        rv = frame("Reverser_%d" % i, (0, 0, 1.2), parent=e)
        rb = bmesh.new()
        lathe(rb, [(-0.4, 1.135), (0.4, 1.135)], (0, 0), 28, [0])
        new_obj("Reverser_%d" % i + "Skin", rb, [look("grey", "rev")], rv)


def build_gear():
    specs = [(0, -1.6, -12.8), (-3.8, -1.6, 1.2), (3.8, -1.6, 1.2)]
    for i, p in enumerate(specs):
        g = frame("Gear_%d" % i, p)
        wheel_r = 0.38 if i == 0 else 0.58
        bm = bmesh.new()
        cylinder(bm, (0, 0.2, 0), (0, -1.75 + wheel_r, 0), 0.13, 12, 0)
        cylinder(bm, (0, -0.6, 0), (0, -1.65 + wheel_r, 0), 0.09, 10, 0)   # oleo
        # Side brace.
        cylinder(bm, (0, -0.6, 0), (0.0, 0.2, 0.9 if i == 0 else -0.9), 0.05, 8, 0)
        # Gear doors.
        box(bm, (0.0 if i == 0 else -0.55 * (1 if p[0] > 0 else -1), -0.55, 0.0), (0.04 if i else 0.04, 1.3, 1.2 if i else 1.1), mi=1)
        new_obj("GearLeg_%d" % i, bm, [STRUT, look("paint", "gear")], g, angle=50)
        ax = frame("Axle_%d" % i, (0, -(3.3 - 1.6) + wheel_r, 0), parent=g)
        wb = bmesh.new()
        xs = [-0.25, 0.25] if i == 0 else [-0.45, 0.45]
        for dx in xs:
            # Tyre with a rounded shoulder and a metal hub.
            prof = [(-0.17, wheel_r * 0.55), (-0.18, wheel_r * 0.82), (-0.14, wheel_r * 0.97), (-0.06, wheel_r),
                    (0.06, wheel_r), (0.14, wheel_r * 0.97), (0.18, wheel_r * 0.82), (0.17, wheel_r * 0.55)]
            rings = lathe(wb, prof, (0, 0), 20, [0] * 7)
            for v in [v for r in rings for v in r]:
                v.co = Vector((v.co.z + dx, v.co.y, -v.co.x))
            hub = lathe(wb, [(-0.16, 0.0001), (-0.16, wheel_r * 0.55), (0.16, wheel_r * 0.55), (0.16, 0.0001)], (0, 0), 14, [1, 1, 1])
            for v in [v for r in hub for v in r]:
                v.co = Vector((v.co.z + dx, v.co.y, -v.co.x))
        cylinder(wb, (xs[0], 0, 0), (xs[-1], 0, 0), 0.06, 8, 1)
        new_obj("Wheels_%d" % i, wb, [RUBBER, METAL], ax, angle=50)


fus = build_fuselage()
details = build_details()
build_tail()
build_stabs()
build_wings()
build_engines()
build_gear()

# Apply the edge-split modifiers (the exporter does with export_apply, the bake needs them too).
os.makedirs(OUT, exist_ok=True)

# ----------------------------------------------------------------------------- bake AO
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = SAMPLES
scene.cycles.use_denoising = False   # Ubuntu's Blender has no OpenImageDenoise: denoised bakes come out black


def bake(obj, key, size):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(55.0), island_margin=0.003)
    bpy.ops.object.mode_set(mode="OBJECT")
    img = bpy.data.images.new("sc320_ao_" + key, size, size, alpha=False)
    img.generated_color = (1, 1, 1, 1)
    made = []
    for m in obj.data.materials:
        if m is None or "." not in m.name:
            continue
        nt = m.node_tree
        tn = nt.nodes.new("ShaderNodeTexImage")
        tn.image = img
        nt.nodes.active = tn
        made.append((m, tn))
    bpy.ops.object.bake(type="AO", margin=8, use_clear=False)
    img.filepath_raw = os.path.join(OUT, "sc320_ao_%s.png" % key)
    img.file_format = "PNG"
    img.save()
    for m, tn in made:
        b = m.node_tree.nodes["Principled BSDF"]
        m.node_tree.links.new(tn.outputs["Color"], b.inputs["Base Color"])
    print("AO baked:", img.filepath_raw)
    return "sc320_ao_%s.png" % key


baked = [bake(fus, "fus", AO)]
fin = bpy.data.objects["ext_Fin"]
baked.append(bake(fin, "fin", max(256, AO // 4)))
for i in range(2):
    baked.append(bake(bpy.data.objects["Wing_%dSkin" % i], "wing%d" % i, max(256, AO // 2)))
    baked.append(bake(bpy.data.objects["Nacelle_%d" % i], "eng%d" % i, max(256, AO // 4)))
    baked.append(bake(bpy.data.objects["ext_StabSkin_%d" % i], "stab%d" % i, max(256, AO // 8)))

# ----------------------------------------------------------------------------- export
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "sc320.gltf"), export_format="GLTF_SEPARATE",
                          export_yup=True, export_apply=True, export_texcoords=True, export_normals=True,
                          export_materials="EXPORT", export_cameras=False, export_lights=False,
                          export_image_format="AUTO", export_texture_dir="")

TEX_IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"
uid="%s"

[deps]

source_file="%s"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/normal_map=2
mipmaps/generate=true
detect_3d/compress_to=0
"""
for f in baked:
    with open(os.path.join(OUT, f + ".import"), "w") as fh:
        fh.write(TEX_IMPORT % (uid_for(RES + f), RES + f))
with open(os.path.join(OUT, "sc320.gltf.import"), "w") as fh:
    fh.write("""[remap]

importer="scene"
importer_version=1
type="PackedScene"
uid="%s"

[deps]

source_file="%ssc320.gltf"

[params]

nodes/root_type=""
nodes/root_name="SC320"
meshes/ensure_tangents=false
meshes/generate_lods=true
meshes/create_shadow_meshes=true
meshes/light_baking=0
animation/import=false
gltf/embedded_image_handling=1
""" % (uid_for(RES + "sc320.gltf"), RES))
faces = sum(len(o.data.polygons) for o in scene.objects if o.type == "MESH")
print("sc320 done: %d faces, out %s" % (faces, OUT))
