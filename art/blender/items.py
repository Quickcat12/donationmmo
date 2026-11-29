"""
Lobby item models for the Donation MMO (vehicles and toys), built procedurally.

Run headless:
    /Applications/Blender.app/Contents/MacOS/Blender --background --python art/blender/items.py -- [--closeups]

Outputs art/blender/out/items.glb. Same layout contract as lobby_props.py (see its
docstring): one Empty per asset at (index * GRID, 0, 0), child meshes "<Asset>_<Role>",
imported with src/server/Dev/ItemAssetImporter.luau into ServerStorage.ItemAssets.

Pivots (Roblox space after import):
  - vehicles: ground contact point under the rider's feet, front = Roblox -Z
  - hand toys: the grip point (where the right hand closes), barrel/top = Roblox -Z / +Y
  - Jetpack: the point that touches the middle of the rider's back, thrusters down
"""

import math
import os
import sys

import bmesh
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import lobby_props as kit  # noqa: E402  (shared mesh helpers)

GRID = 20.0
ASSET_ORDER = ["Scooter", "Hoverboard", "Hoverbike", "Jetpack", "MoneyGun", "ConfettiPopper", "Balloon"]
TAU = math.tau

kit.PREVIEW.update({
    "Deck": (0.85, 0.85, 0.88),
    "Frame": (0.55, 0.57, 0.62),
    "Rubber": (0.08, 0.08, 0.09),
    "Wheel": (0.9, 0.9, 0.92),
    "Body": (0.95, 0.45, 0.2),
    "Seat": (0.12, 0.12, 0.13),
    "Thruster": (0.25, 0.26, 0.3),
    "Glow": (1.0, 0.6, 0.3),
    "Tank": (0.8, 0.8, 0.85),
    "Bill": (0.4, 0.8, 0.45),
    "Paper": (1.0, 0.5, 0.8),
    "Latex": (0.95, 0.25, 0.3),
    "String": (0.95, 0.95, 0.95),
})


def root(name, index):
    r = kit.make_root(name, index)
    r.location = (index * GRID, 0, 0)
    return r


def build_scooter(index):
    name = "Scooter"
    r = root(name, index)
    # Deck: a rounded slab, rider stands on it. Front = -Y.
    bm = bmesh.new()
    kit.box(bm, (0, 0.2, 0.55), (1.3, 3.4, 0.18))
    for y in (-1.5, 1.9):
        kit.lathe(bm, [(0.0, -0.09), (0.65, -0.09), (0.65, 0.09), (0.0, 0.09)], segments=16, center=(0, y, 0.55))
    kit.finish(bm, name, "Deck", r, smooth_angle=40)

    bm = bmesh.new()
    # Fork + steering column rising from the front wheel, angled back toward the rider.
    kit.tube_along(bm, [(0, -1.9, 0.45), (0, -2.15, 1.4), (0, -2.35, 3.9)], 0.12, sides=8)
    kit.tube_along(bm, [(-0.9, -2.35, 3.9), (0.9, -2.35, 3.9)], 0.1, sides=8)  # handlebar
    kit.tube_along(bm, [(0, 1.9, 0.6), (0, 2.25, 0.5)], 0.08, sides=6)  # rear brake
    kit.finish(bm, name, "Frame", r, smooth_angle=50)

    bm = bmesh.new()
    for side in (-1, 1):
        kit.tube_along(bm, [(side * 0.62, -2.35, 3.9), (side * 1.05, -2.35, 3.9)], 0.15, sides=8)
    kit.finish(bm, name, "Rubber", r, smooth_angle=50)

    bm = bmesh.new()
    for y in (-2.0, 2.0):
        prof = [(0.0, -0.18), (0.38, -0.18), (0.45, -0.1), (0.45, 0.1), (0.38, 0.18), (0.0, 0.18)]
        rings = []
        # Wheel axis along X: build around Z then rotate by placing verts manually.
        sub = bmesh.new()
        kit.lathe(sub, prof, segments=20)
        rot = Matrix.Translation(Vector((0, y, 0.45))) @ Matrix.Rotation(math.pi / 2, 4, "Y")
        for v in sub.verts:
            v.co = rot @ v.co
        mesh_tmp = sub
        # merge into bm
        vmap = {}
        for v in mesh_tmp.verts:
            vmap[v] = bm.verts.new(v.co)
        for f in mesh_tmp.faces:
            bm.faces.new([vmap[v] for v in f.verts])
        sub.free()
        del rings
    kit.finish(bm, name, "Wheel", r, smooth_angle=50)


def build_hoverboard(index):
    name = "Hoverboard"
    r = root(name, index)
    bm = bmesh.new()
    # Surfboard-like deck: an elongated lens, slightly upturned nose and tail.
    rows = []
    segs = 24
    for i in range(segs + 1):
        t = i / segs
        y = -2.4 + 4.8 * t
        w = 0.85 * math.sin(math.pi * t) ** 0.55 + 0.02
        z = 0.12 * ((2 * t - 1) ** 4) * 4
        row_top = [bm.verts.new((w * math.cos(a), y, z + 0.09 + 0.04 * math.sin(a))) for a in [math.pi * k / 8 for k in range(9)]]
        row_bot = [bm.verts.new((w * math.cos(a), y, z - 0.09)) for a in [math.pi * k / 8 for k in range(9)]]
        rows.append((row_top, row_bot))
    for (ta, ba), (tb, bb) in zip(rows, rows[1:]):
        for k in range(8):
            bm.faces.new((ta[k], ta[k + 1], tb[k + 1], tb[k]))
            bm.faces.new((ba[k + 1], ba[k], bb[k], bb[k + 1]))
        bm.faces.new((ta[0], tb[0], bb[0], ba[0]))
        bm.faces.new((ta[8], ba[8], bb[8], tb[8]))
    bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, 0.4))
    kit.finish(bm, name, "Deck", r, smooth_angle=50)

    bm = bmesh.new()
    for y in (-1.5, 1.5):
        kit.lathe(bm, [(0.0, 0.18), (0.5, 0.18), (0.55, 0.28), (0.0, 0.28)], segments=20, center=(0, y, 0))
    kit.finish(bm, name, "Glow", r, smooth_angle=50)


def build_hoverbike(index):
    name = "Hoverbike"
    r = root(name, index)
    # Rider sits around (0, 0.6, 2.4). Long sleek body, front = -Y.
    bm = bmesh.new()
    rows = []
    stations = 18
    for i in range(stations + 1):
        t = i / stations
        y = -3.8 + 7.2 * t
        w = 0.9 * math.sin(math.pi * (0.08 + 0.84 * t)) ** 0.6
        h = 0.55 + 0.45 * math.sin(math.pi * t) ** 1.5
        zc = 1.6 + 0.25 * t
        ring = [bm.verts.new((w * math.cos(TAU * k / 12), y, zc + h * math.sin(TAU * k / 12))) for k in range(12)]
        rows.append(ring)
    for a, b in zip(rows, rows[1:]):
        for k in range(12):
            bm.faces.new((a[k], a[(k + 1) % 12], b[(k + 1) % 12], b[k]))
    bm.faces.new(list(reversed(rows[0])))
    bm.faces.new(rows[-1])
    # Front fairing fins.
    for side in (-1, 1):
        kit.box(bm, (side * 0.95, -2.4, 1.7), (0.15, 1.6, 0.5), Matrix.Rotation(side * 0.25, 4, "Y"))
    kit.finish(bm, name, "Body", r, smooth_angle=40)

    bm = bmesh.new()
    kit.box(bm, (0, 0.8, 2.35), (0.9, 1.9, 0.22))
    kit.box(bm, (0, 1.75, 2.6), (0.9, 0.3, 0.5))
    kit.finish(bm, name, "Seat", r, smooth_angle=30)

    bm = bmesh.new()
    kit.tube_along(bm, [(0, -2.4, 2.1), (0, -2.6, 2.9)], 0.1, sides=8)
    kit.tube_along(bm, [(-0.9, -2.6, 2.95), (0.9, -2.6, 2.95)], 0.09, sides=8)
    for side in (-1, 1):
        kit.lathe(bm, [(0.0, 0), (0.42, 0), (0.42, 1.2), (0.32, 1.35), (0.0, 1.35)], segments=16,
                  center=(side * 0.85, 2.6, 1.3))
    kit.finish(bm, name, "Thruster", r, smooth_angle=45)

    bm = bmesh.new()
    for y in (-2.6, 2.2):
        kit.lathe(bm, [(0.0, 0.95), (1.0, 0.95), (1.0, 1.05), (0.0, 1.05)], segments=24, center=(0, y, 0))
    for side in (-1, 1):
        kit.lathe(bm, [(0.0, 0), (0.3, 0), (0.0, 0.01)], segments=12, center=(side * 0.85, 2.6, 1.28))
    kit.box(bm, (0, -3.75, 1.75), (0.7, 0.08, 0.18))  # headlight strip
    kit.finish(bm, name, "Glow", r, smooth_angle=50)


def build_jetpack(index):
    name = "Jetpack"
    r = root(name, index)
    # Origin = middle of the rider's back; pack extends toward +Y (behind).
    bm = bmesh.new()
    for side in (-1, 1):
        kit.lathe(bm, [(0.0, -1.1), (0.45, -1.0), (0.5, -0.7), (0.5, 0.8), (0.35, 1.05), (0.0, 1.1)], segments=16,
                  center=(side * 0.55, 0.65, 0.0))
    kit.finish(bm, name, "Tank", r, smooth_angle=45)
    bm = bmesh.new()
    kit.box(bm, (0, 0.25, 0.0), (1.6, 0.35, 1.9))
    for side in (-1, 1):
        kit.lathe(bm, [(0.3, 0), (0.42, -0.45), (0.0, -0.45)], segments=16, center=(side * 0.55, 0.65, -1.05))
    kit.finish(bm, name, "Thruster", r, smooth_angle=40)
    bm = bmesh.new()
    for side in (-1, 1):
        kit.lathe(bm, [(0.0, -0.4), (0.36, -0.4), (0.0, -0.39)], segments=12, center=(side * 0.55, 0.65, -1.1))
    kit.finish(bm, name, "Glow", r, smooth_angle=50)


def build_money_gun(index):
    name = "MoneyGun"
    r = root(name, index)
    # Grip at origin, barrel toward -Y (Roblox -Z), top up.
    bm = bmesh.new()
    kit.box(bm, (0, -0.9, 0.55), (0.55, 2.2, 0.7))  # body
    kit.box(bm, (0, 0.05, 0.0), (0.45, 0.5, 1.2), Matrix.Rotation(0.25, 4, "X"))  # grip
    kit.lathe(bm, [(0.0, 0), (0.3, 0), (0.3, 0.6), (0.0, 0.6)], segments=16, center=(0, -2.0, 0.55))
    kit.finish(bm, name, "Frame", r, smooth_angle=30)
    bm = bmesh.new()
    kit.box(bm, (0, -1.0, 1.05), (0.7, 1.4, 0.35))  # cash magazine on top
    kit.finish(bm, name, "Bill", r, smooth_angle=20)


def build_popper(index):
    name = "ConfettiPopper"
    r = root(name, index)
    bm = bmesh.new()
    # A party popper cone pointing forward (-Y) from the grip.
    sub = bmesh.new()
    kit.lathe(sub, [(0.0, 0.0), (0.16, 0.0), (0.42, 1.6), (0.46, 1.65), (0.0, 1.65)], segments=20)
    rot = Matrix.Rotation(-math.pi / 2 - 0.4, 4, "X")
    vmap = {}
    for v in sub.verts:
        vmap[v] = bm.verts.new(rot @ v.co)
    for f in sub.faces:
        bm.faces.new([vmap[v] for v in f.verts])
    sub.free()
    kit.finish(bm, name, "Paper", r, smooth_angle=40)


def build_balloon(index):
    name = "Balloon"
    r = root(name, index)
    bm = bmesh.new()
    kit.lathe(bm, [(0.0, 5.0), (0.25, 5.05), (0.9, 5.4), (1.25, 6.1), (1.2, 6.9), (0.8, 7.5), (0.0, 7.7)], segments=24)
    kit.lathe(bm, [(0.0, 4.82), (0.14, 4.85), (0.08, 5.02), (0.0, 5.02)], segments=10)
    kit.finish(bm, name, "Latex", r, smooth_angle=60)
    bm = bmesh.new()
    kit.tube_along(bm, [(0, 0, 0), (0.15, 0.05, 1.6), (-0.1, 0, 3.2), (0.0, 0, 4.85)], 0.025, sides=4)
    kit.finish(bm, name, "String", r, smooth_angle=60)


def build_all():
    kit.reset_scene()
    builders = [build_scooter, build_hoverboard, build_hoverbike, build_jetpack, build_money_gun, build_popper, build_balloon]
    for index, fn in enumerate(builders):
        fn(index)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    build_all()
    kit.export_glb(os.path.join(kit.OUT_DIR, "items.glb"))
    if "--closeups" in argv:
        kit.ASSET_ORDER[:] = ASSET_ORDER
        kit.render_closeups(os.path.join(kit.OUT_DIR, "items"))
    print("ITEMS_DONE")
