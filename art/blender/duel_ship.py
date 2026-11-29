"""
Duel weapons and the Torch Ship for the Donation MMO.

    /Applications/Blender.app/Contents/MacOS/Blender --background --python art/blender/duel_ship.py -- [--closeups]

Outputs art/blender/out/duel_ship.glb, imported with src/server/Dev/ItemAssetImporter.luau
(the importer knows these names too). Same layout contract as lobby_props.py.

Pivots:
  - Sword / Razor: the grip point; blade runs up Blender +Z (Roblox +Y), edge faces -Y
  - TorchShip: centre of the deck floor; bow toward Blender -Y (Roblox -Z)
"""

import math
import os
import sys

import bmesh
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import lobby_props as kit  # noqa: E402

GRID = 90.0
ASSET_ORDER = ["Sword", "Razor", "TorchShip", "Dagger", "Pistol", "Blaster", "Saber", "PulseFist"]
TAU = math.tau

kit.PREVIEW.update({
    "Blade": (0.85, 0.87, 0.9),
    "Grip": (0.12, 0.1, 0.1),
    "Guard": (0.8, 0.65, 0.25),
    "Glow": (1.0, 0.75, 0.35),
    "Hull": (0.93, 0.92, 0.88),
    "Trim": (0.85, 0.68, 0.25),
    "Glass": (0.6, 0.8, 0.95),
    "Deck": (0.4, 0.3, 0.22),
    "Engine": (0.2, 0.2, 0.24),
    "Hatch": (0.3, 0.28, 0.25),
    "Body": (0.25, 0.26, 0.3),
    "Frame": (0.6, 0.6, 0.65),
})


def root(name, index):
    r = kit.make_root(name, index)
    r.location = (index * GRID, 0, 0)
    return r


def build_sword(index):
    name = "Sword"
    r = root(name, index)
    bm = bmesh.new()
    # Diamond-section straight blade with a point.
    length, width, thick = 3.6, 0.32, 0.07
    base_z = 0.75
    verts_lo = [bm.verts.new(v) for v in [(0, -width, base_z), (thick, 0, base_z), (0, width, base_z), (-thick, 0, base_z)]]
    verts_hi = [bm.verts.new(v) for v in [(0, -width * 0.8, base_z + length), (thick * 0.8, 0, base_z + length), (0, width * 0.8, base_z + length), (-thick * 0.8, 0, base_z + length)]]
    tip = bm.verts.new((0, 0, base_z + length + 0.5))
    for k in range(4):
        k2 = (k + 1) % 4
        bm.faces.new((verts_lo[k], verts_lo[k2], verts_hi[k2], verts_hi[k]))
        bm.faces.new((verts_hi[k], verts_hi[k2], tip))
    bm.faces.new(list(reversed(verts_lo)))
    kit.finish(bm, name, "Blade", r, smooth_angle=20)

    bm = bmesh.new()
    kit.box(bm, (0, 0, 0.7), (0.22, 1.1, 0.12))  # cross guard
    kit.sphere(bm, (0, 0, -0.62), 0.12, subdivisions=1)  # pommel
    kit.finish(bm, name, "Guard", r, smooth_angle=30)

    bm = bmesh.new()
    kit.lathe(bm, [(0.0, -0.55), (0.08, -0.55), (0.09, 0.62), (0.0, 0.62)], segments=10)
    kit.finish(bm, name, "Grip", r, smooth_angle=50)


def build_razor(index):
    name = "Razor"
    r = root(name, index)
    # A Razor: a flexible whip-blade held rigid - a long, slightly curved blade made of
    # overlapping segments, with a glowing edge line.
    bm = bmesh.new()
    segments = 12
    for i in range(segments):
        t0, t1 = i / segments, (i + 0.92) / segments
        def point(t):
            z = 0.8 + 4.6 * t
            y = -0.55 * t * t  # gentle backward curve
            return Vector((0, y, z))
        p0, p1 = point(t0), point(t1)
        w0 = 0.3 * (1 - 0.55 * t0)
        w1 = 0.3 * (1 - 0.55 * t1)
        a = [bm.verts.new(p0 + Vector((0.05, -w0, 0))), bm.verts.new(p0 + Vector((0.05, w0 * 0.6, 0))),
             bm.verts.new(p0 + Vector((-0.05, w0 * 0.6, 0))), bm.verts.new(p0 + Vector((-0.05, -w0, 0)))]
        b = [bm.verts.new(p1 + Vector((0.05, -w1, 0))), bm.verts.new(p1 + Vector((0.05, w1 * 0.6, 0))),
             bm.verts.new(p1 + Vector((-0.05, w1 * 0.6, 0))), bm.verts.new(p1 + Vector((-0.05, -w1, 0)))]
        for k in range(4):
            k2 = (k + 1) % 4
            bm.faces.new((a[k], a[k2], b[k2], b[k]))
        bm.faces.new(list(reversed(a)))
        bm.faces.new(b)
    kit.finish(bm, name, "Blade", r, smooth_angle=25)

    bm = bmesh.new()
    pts = [Vector((0, -0.3 * (1 - 0.55 * (i / 10)) - 0.55 * (i / 10) ** 2 - 0.02, 0.8 + 4.6 * (i / 10))) for i in range(11)]
    kit.tube_along(bm, pts, 0.035, sides=4)
    kit.finish(bm, name, "Glow", r, smooth_angle=60)

    bm = bmesh.new()
    kit.lathe(bm, [(0.0, -0.8), (0.1, -0.8), (0.11, 0.7), (0.0, 0.7)], segments=10)
    kit.finish(bm, name, "Grip", r, smooth_angle=50)
    bm = bmesh.new()
    kit.lathe(bm, [(0.0, 0.62), (0.26, 0.66), (0.22, 0.82), (0.0, 0.84)], segments=12)
    kit.lathe(bm, [(0.0, -0.95), (0.16, -0.92), (0.12, -0.78), (0.0, -0.76)], segments=12)
    kit.finish(bm, name, "Guard", r, smooth_angle=40)


def prism(bm, outline, z0, z1):
    """Extrude a flat XY polygon (list of (x, y)) between z0 and z1."""
    lo = [bm.verts.new((x, y, z0)) for x, y in outline]
    hi = [bm.verts.new((x, y, z1)) for x, y in outline]
    n = len(outline)
    bm.faces.new(list(reversed(lo)))
    bm.faces.new(hi)
    for k in range(n):
        k2 = (k + 1) % n
        bm.faces.new((lo[k], lo[k2], hi[k2], hi[k]))


def build_torch_ship(index):
    """The Torch Ship: a long luxury interceptor - ivory fuselage, gold trim, delta wings,
    twin canted tail fins and three engines. Pivot at the belly, bow toward Blender -Y.
    Passengers board through the Hatch on the +X side (Roblox -X)."""
    name = "TorchShip"
    r = root(name, index)
    L, R = 80.0, 5.0
    stations, around = 40, 20

    def radius(t):
        if t < 0.28:
            return R * math.sin(math.pi / 2 * t / 0.28) ** 0.75 + 0.05
        if t > 0.82:
            return R * (1 - 0.35 * (t - 0.82) / 0.18)
        return R

    bm = bmesh.new()
    rows = []
    for i in range(stations + 1):
        t = i / stations
        y = -L / 2 + L * t
        rr = radius(t)
        w, h = rr * 1.15, rr * 0.85
        ring = []
        for k in range(around):
            a = TAU * k / around
            ring.append(bm.verts.new((w * math.cos(a), y, R * 0.85 + h * math.sin(a))))
        rows.append(ring)
    for a_, b_ in zip(rows, rows[1:]):
        for k in range(around):
            bm.faces.new((a_[k], a_[(k + 1) % around], b_[(k + 1) % around], b_[k]))
    bm.faces.new(list(reversed(rows[0])))
    bm.faces.new(rows[-1])
    # Delta wings and canted tail fins.
    zw = R * 0.55
    for side in (-1, 1):
        wing = [(side * 4.5, -4), (side * 27, 24), (side * 27, 30), (side * 4.5, 30)]
        prism(bm, wing if side > 0 else list(reversed(wing)), zw - 0.45, zw + 0.45)
        fin = [(0, 26), (0, 38), (0.01, 38), (0.01, 26)]
        fbm = bmesh.new()
        prism(fbm, [(-0.35, 27), (0.35, 27), (0.35, 39), (-0.35, 39)], 0, 1)
        # Build fins directly: a swept quad in the YZ plane, canted outward.
        verts = []
        base_y0, base_y1, top_y0, top_y1, height = 27, 39, 35, 40, 11
        for (y, z) in [(base_y0, 0), (base_y1, 0), (top_y1, height), (top_y0, height)]:
            verts.append((y, z))
        cant = side * 0.35
        lo, hi = [], []
        for y, z in verts:
            x = side * 3.2 + math.sin(cant) * z
            zz = R * 1.5 + math.cos(cant) * z
            lo.append(bm.verts.new((x - 0.3, y, zz)))
            hi.append(bm.verts.new((x + 0.3, y, zz)))
        bm.faces.new(list(reversed(lo)))
        bm.faces.new(hi)
        for k in range(4):
            k2 = (k + 1) % 4
            bm.faces.new((lo[k], lo[k2], hi[k2], hi[k]))
        fbm.free()
    kit.finish(bm, name, "Hull", r, smooth_angle=35)

    # Gold trim: sheer stripes, wing leading edges, nose spire.
    bm = bmesh.new()
    for side in (-1, 1):
        pts = []
        for i in range(4, stations - 1):
            t = i / stations
            rr = radius(t)
            pts.append((side * rr * 1.16, -L / 2 + L * t, R * 0.85 + 0.2))
        kit.tube_along(bm, pts, 0.28, sides=6)
        kit.tube_along(bm, [(side * 4.5, -4, zw + 0.1), (side * 27, 24, zw + 0.1)], 0.35, sides=6)
        kit.tube_along(bm, [(side * 27, 24, zw), (side * 27, 30, zw)], 0.5, sides=6)
    kit.tube_along(bm, [(0, -L / 2 + 0.2, R * 0.85), (0, -L / 2 - 7, R * 0.85)], 0.45, sides=8, taper=lambda t: 1 - 0.85 * t)
    kit.finish(bm, name, "Trim", r, smooth_angle=40)

    # Canopy.
    bm = bmesh.new()
    kit.sphere(bm, (0, 0, 0), 1.0, subdivisions=3)
    for v in bm.verts:
        v.co = Vector((v.co.x * 3.0, v.co.y * 10.0 - L / 2 + 20, v.co.z * 2.4 + R * 1.55))
    kit.finish(bm, name, "Glass", r, smooth_angle=60)

    # Boarding hatch on the +X flank.
    bm = bmesh.new()
    kit.box(bm, (R * 1.12, -L / 2 + 30, R * 0.85), (0.4, 5, 6.2))
    kit.finish(bm, name, "Hatch", r, smooth_angle=20)

    # Engines (axes along +Y), with glowing exhausts and hover pads under the belly.
    bm = bmesh.new()
    glow = bmesh.new()
    for x, z, rad, back in ((0, R * 0.85, 2.6, 0), (-5.2, R * 0.6, 2.0, -3), (5.2, R * 0.6, 2.0, -3)):
        y0 = L / 2 - 6 + back
        steps = [(rad * 0.9, 0), (rad, 2), (rad * 1.05, 7), (rad * 0.85, 9)]
        rings = []
        for rr, dy in steps:
            rings.append([bm.verts.new((x + rr * math.cos(TAU * k / 18), y0 + dy, z + rr * math.sin(TAU * k / 18))) for k in range(18)])
        for a_, b_ in zip(rings, rings[1:]):
            for k in range(18):
                bm.faces.new((a_[k], a_[(k + 1) % 18], b_[(k + 1) % 18], b_[k]))
        bm.faces.new(list(reversed(rings[0])))
        disc = [glow.verts.new((x + rad * 0.78 * math.cos(TAU * k / 18), y0 + 9.05, z + rad * 0.78 * math.sin(TAU * k / 18))) for k in range(18)]
        glow.faces.new(disc)
    for y in (-20, 6, 22):
        disc = [glow.verts.new((1.8 * math.cos(TAU * k / 16), y + 1.8 * math.sin(TAU * k / 16), -0.05)) for k in range(16)]
        glow.faces.new(list(reversed(disc)))
    kit.finish(bm, name, "Engine", r, smooth_angle=45)
    kit.finish(glow, name, "Glow", r, smooth_angle=60)


def build_dagger(index):
    name = "Dagger"
    r = root(name, index)
    bm = bmesh.new()
    lo = [bm.verts.new(v) for v in [(0, -0.22, 0.45), (0.05, 0, 0.45), (0, 0.22, 0.45), (-0.05, 0, 0.45)]]
    tip = bm.verts.new((0, 0.05, 2.0))
    for k in range(4):
        bm.faces.new((lo[k], lo[(k + 1) % 4], tip))
    bm.faces.new(list(reversed(lo)))
    kit.finish(bm, name, "Blade", r, smooth_angle=15)
    bm = bmesh.new()
    kit.box(bm, (0, 0, 0.42), (0.16, 0.7, 0.1))
    kit.finish(bm, name, "Guard", r, smooth_angle=30)
    bm = bmesh.new()
    kit.lathe(bm, [(0.0, -0.45), (0.07, -0.45), (0.075, 0.4), (0.0, 0.4)], segments=8)
    kit.finish(bm, name, "Grip", r, smooth_angle=50)
    bm = bmesh.new()
    kit.tube_along(bm, [(0, -0.2, 0.5), (0, 0.02, 1.9)], 0.02, sides=4)
    kit.finish(bm, name, "Glow", r, smooth_angle=60)


def build_pistol(index):
    """Grip at the origin pointing down; barrel along Blender -Y (Roblox -Z, forward)."""
    name = "Pistol"
    r = root(name, index)
    bm = bmesh.new()
    kit.box(bm, (0, -0.55, 0.45), (0.3, 1.6, 0.4))
    kit.finish(bm, name, "Body", r, smooth_angle=20)
    bm = bmesh.new()
    kit.box(bm, (0, 0.05, -0.1), (0.26, 0.38, 0.9), Matrix.Rotation(-0.25, 4, "X"))
    kit.finish(bm, name, "Grip", r, smooth_angle=20)
    bm = bmesh.new()
    kit.box(bm, (0, -1.38, 0.5), (0.18, 0.12, 0.18))
    kit.box(bm, (0, -0.4, 0.68), (0.08, 0.9, 0.06))
    kit.finish(bm, name, "Glow", r, smooth_angle=20)


def build_blaster(index):
    name = "Blaster"
    r = root(name, index)
    bm = bmesh.new()
    kit.box(bm, (0, -0.9, 0.5), (0.42, 2.6, 0.55))
    kit.box(bm, (0, 0.8, 0.45), (0.3, 1.0, 0.45))
    kit.finish(bm, name, "Body", r, smooth_angle=20)
    bm = bmesh.new()
    kit.box(bm, (0, 0.05, -0.15), (0.3, 0.4, 0.9), Matrix.Rotation(-0.2, 4, "X"))
    kit.finish(bm, name, "Grip", r, smooth_angle=20)
    bm = bmesh.new()
    for i in range(3):
        kit.box(bm, (0, -1.4 + i * 0.5, 0.82), (0.46, 0.12, 0.08))
    kit.lathe(bm, [(0.0, 0), (0.16, 0), (0.16, 0.05), (0.0, 0.05)], segments=12, center=(0, 0, 0))
    kit.finish(bm, name, "Glow", r, smooth_angle=30)
    glow = kit.bpy.data.objects[f"{name}_Glow"]
    bm2 = bmesh.new()
    kit.lathe(bm2, [(0.0, 0.0), (0.18, 0.0), (0.18, 0.4), (0.0, 0.4)], segments=12)
    for v in bm2.verts:
        v.co = Vector((v.co.x, -2.2 - v.co.z, 0.5 + v.co.y))
    kit.finish(bm2, name, "Frame", r, smooth_angle=40)


def build_saber(index):
    """A light, curved saber with a long glowing fuller."""
    name = "Saber"
    r = root(name, index)
    bm = bmesh.new()
    seg = 14
    for i in range(seg):
        def pt(t):
            return Vector((0, -0.6 * t * t, 0.8 + 4.2 * t))
        t0, t1 = i / seg, (i + 1) / seg
        p0, p1 = pt(t0), pt(t1)
        w0, w1 = 0.2 * (1 - 0.6 * t0), 0.2 * (1 - 0.6 * t1)
        a = [bm.verts.new(p0 + Vector((0.035, -w0, 0))), bm.verts.new(p0 + Vector((0.035, w0, 0))), bm.verts.new(p0 + Vector((-0.035, w0, 0))), bm.verts.new(p0 + Vector((-0.035, -w0, 0)))]
        b = [bm.verts.new(p1 + Vector((0.035, -w1, 0))), bm.verts.new(p1 + Vector((0.035, w1, 0))), bm.verts.new(p1 + Vector((-0.035, w1, 0))), bm.verts.new(p1 + Vector((-0.035, -w1, 0)))]
        for k in range(4):
            bm.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
        if i == 0:
            bm.faces.new(list(reversed(a)))
        if i == seg - 1:
            bm.faces.new(b)
    kit.finish(bm, name, "Blade", r, smooth_angle=25)
    bm = bmesh.new()
    kit.tube_along(bm, [(0, -0.6 * (i / 10) ** 2, 0.9 + 3.9 * (i / 10)) for i in range(11)], 0.045, sides=4)
    kit.finish(bm, name, "Glow", r, smooth_angle=60)
    bm = bmesh.new()
    kit.tube_along(bm, [(0, 0.15, 0.75), (0, 0.45, 0.3), (0, 0.35, -0.6)], 0.06, sides=6)
    kit.box(bm, (0, 0, 0.72), (0.18, 0.55, 0.08))
    kit.finish(bm, name, "Guard", r, smooth_angle=40)
    bm = bmesh.new()
    kit.lathe(bm, [(0.0, -0.65), (0.08, -0.65), (0.085, 0.7), (0.0, 0.7)], segments=10)
    kit.finish(bm, name, "Grip", r, smooth_angle=50)


def build_pulse_fist(index):
    """One gauntlet, centred on the hand; ItemService welds one to each hand."""
    name = "PulseFist"
    r = root(name, index)
    bm = bmesh.new()
    kit.lathe(bm, [(0.0, -0.9), (0.42, -0.85), (0.5, -0.2), (0.46, 0.35), (0.38, 0.5), (0.0, 0.52)], segments=14)
    kit.finish(bm, name, "Body", r, smooth_angle=40)
    bm = bmesh.new()
    for i in range(4):
        kit.box(bm, (-0.25 + i * 0.17, -0.42, -0.95), (0.12, 0.16, 0.22))
    kit.lathe(bm, [(0.0, 0.0), (0.5, 0.0), (0.5, 0.06), (0.0, 0.06)], segments=16, center=(0, 0, -0.35))
    kit.finish(bm, name, "Glow", r, smooth_angle=30)
    bm = bmesh.new()
    kit.lathe(bm, [(0.47, -0.55), (0.53, -0.55), (0.53, -0.4), (0.47, -0.4)], segments=16)
    kit.lathe(bm, [(0.44, 0.1), (0.5, 0.1), (0.5, 0.25), (0.44, 0.25)], segments=16)
    kit.finish(bm, name, "Trim", r, smooth_angle=40)


def build_all():
    kit.reset_scene()
    for index, fn in enumerate([build_sword, build_razor, build_torch_ship, build_dagger, build_pistol, build_blaster, build_saber, build_pulse_fist]):
        fn(index)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    build_all()
    kit.export_glb(os.path.join(kit.OUT_DIR, "duel_ship.glb"))
    if "--closeups" in argv:
        kit.ASSET_ORDER[:] = ASSET_ORDER
        os.makedirs(os.path.join(kit.OUT_DIR, "duel"), exist_ok=True)
        kit.render_closeups(os.path.join(kit.OUT_DIR, "duel"))
    print("DUEL_DONE")
