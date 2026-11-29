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

GRID = 40.0
ASSET_ORDER = ["Sword", "Razor", "TorchShip"]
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


def build_torch_ship(index):
    name = "TorchShip"
    r = root(name, index)
    # Hull: long, sleek, luxurious - ivory with gold trim. Bow toward -Y.
    bm = bmesh.new()
    rows = []
    stations = 26
    length = 46.0
    for i in range(stations + 1):
        t = i / stations  # 0 = bow, 1 = stern
        y = -length / 2 + length * t
        w = 6.2 * (math.sin(math.pi * (0.04 + 0.86 * t)) ** 0.55)
        h = 3.2 * (math.sin(math.pi * (0.05 + 0.8 * t)) ** 0.7) + 0.4
        ring = []
        for k in range(14):
            a = TAU * k / 14
            x = w * math.cos(a)
            z = (h if math.sin(a) > 0 else h * 1.4) * math.sin(a)
            ring.append(bm.verts.new((x, y, z - 0.6)))
        rows.append(ring)
    for a_, b_ in zip(rows, rows[1:]):
        for k in range(14):
            bm.faces.new((a_[k], a_[(k + 1) % 14], b_[(k + 1) % 14], b_[k]))
    bm.faces.new(list(reversed(rows[0])))
    bm.faces.new(rows[-1])
    # Swept wings.
    for side in (-1, 1):
        kit.box(bm, (side * 8.5, 7, -0.8), (7, 9, 0.5), Matrix.Rotation(side * -0.35, 4, "Z"))
    kit.finish(bm, name, "Hull", r, smooth_angle=40)

    bm = bmesh.new()
    # Gold trim: a band along the sheer line and wing edges.
    pts_l, pts_r = [], []
    for i in range(stations + 1):
        t = i / stations
        y = -length / 2 + length * t
        w = 6.2 * (math.sin(math.pi * (0.04 + 0.86 * t)) ** 0.55) + 0.05
        pts_l.append((w, y, 0.1))
        pts_r.append((-w, y, 0.1))
    kit.tube_along(bm, pts_l, 0.22, sides=6)
    kit.tube_along(bm, pts_r, 0.22, sides=6)
    for side in (-1, 1):
        kit.box(bm, (side * 11.6, 10.5, -0.8), (1.0, 6.5, 0.6), Matrix.Rotation(side * -0.35, 4, "Z"))
    # Bow spire.
    kit.tube_along(bm, [(0, -length / 2 + 0.5, 0.2), (0, -length / 2 - 4, 0.6)], 0.3, sides=8, taper=lambda t: 1 - 0.8 * t)
    kit.finish(bm, name, "Trim", r, smooth_angle=40)

    bm = bmesh.new()
    # Deck the passengers stand on, and a raised rear cabin.
    kit.box(bm, (0, 2, 0.15), (8.5, 26, 0.3))
    kit.box(bm, (0, 13, 2.2), (8, 8, 4))
    kit.finish(bm, name, "Deck", r, smooth_angle=20)

    bm = bmesh.new()
    kit.box(bm, (0, 8.9, 2.6), (7.6, 0.25, 3.2))  # cabin front window
    for side in (-1, 1):
        kit.box(bm, (side * 4.05, 13, 2.6), (0.25, 7, 2.4))
    kit.finish(bm, name, "Glass", r, smooth_angle=20)

    bm = bmesh.new()
    for x in (-2.6, 2.6):
        kit.lathe(bm, [(0.0, 0), (1.7, 0), (2.1, 2.6), (1.5, 3.4), (0.0, 3.4)], segments=18,
                  center=(x, length / 2 + 0.2, -0.6))
    kit.finish(bm, name, "Engine", r, smooth_angle=45)
    # Engines face +Y: rotate their lathe axes from Z to Y.
    eng = kit.bpy.data.objects[f"{name}_Engine"]
    eng.data.transform(Matrix.Translation((0, length / 2, -0.6)) @ Matrix.Rotation(-math.pi / 2, 4, "X") @ Matrix.Translation((0, -length / 2, 0.6)))

    bm = bmesh.new()
    for x in (-2.6, 2.6):
        kit.lathe(bm, [(0.0, 3.3), (1.3, 3.3), (0.0, 3.32)], segments=18, center=(x, length / 2 + 0.2, -0.6))
    kit.finish(bm, name, "Glow", r, smooth_angle=50)
    glow = kit.bpy.data.objects[f"{name}_Glow"]
    glow.data.transform(Matrix.Translation((0, length / 2, -0.6)) @ Matrix.Rotation(-math.pi / 2, 4, "X") @ Matrix.Translation((0, -length / 2, 0.6)))


def build_all():
    kit.reset_scene()
    for index, fn in enumerate([build_sword, build_razor, build_torch_ship]):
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
