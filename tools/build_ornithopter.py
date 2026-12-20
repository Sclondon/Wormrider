"""Builds Wormrider's flapping-wing flyer (second design): a long spindle of seamless ivory ceramic, round at the nose
and drawn out to a needle tail, a low hump over the pilot with a slit of turquoise light, and ten curved blade-wings
down each flank that beat in a wave running from front to back. From the concept `conceptArt/flyer_comb.jpg`
(2026-12-20). The first design (a bamboo kite) is retired as build_ornithopter_v1.py.

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_ornithopter.py
    blender -b --factory-startup --python tools/build_ornithopter.py -- <folder>     # and pictures from four sides

Writes models/ornithopter.glb and the editable art/ornithopter.blend (atlas art/ornithopter_colour.png, glow
art/ornithopter_glow.png).

Size (metres; Godot axes after export: y up, its nose facing -Z): 26 from nose to tail tip, about 19 across the
blades at rest, the hull 3.4 wide and the hump 3 tall. The origin is in the hull under the hump, at the blades'
roots; a pilot would lie in the hump, about 0.8 above the origin and 2.5 in front of it.

Bones: `body`, and `blade_L_0`..`blade_L_9`, `blade_R_0`..`blade_R_9` (0 at the front). One action, `flap` (0.6 s,
looping): every blade beats 35 degrees up and down and twists as it goes, each a little later than the one in front,
so a wave runs down each flank; the hull rises and falls a hand's breadth.

One material: a painted atlas, plus a glow picture for the slit and the tail. Claude's design after the concept: our
own craft (a row of blades, not one or two pairs of wings), not any film's or book's. Name to come (the user's call).
"""

import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import prop_kit as kit  # noqa: E402

OUT_GLB = os.path.join(ROOT, "models", "ornithopter.glb")
OUT_BLEND = os.path.join(ROOT, "art", "ornithopter.blend")
PIC_COLOUR = os.path.join(ROOT, "art", "ornithopter_colour.png")
PIC_GLOW = os.path.join(ROOT, "art", "ornithopter_glow.png")

# hull stations: (y, half width, half height)
HULL = [(9.6, 0.12, 0.1), (9.2, 0.75, 0.6), (8.4, 1.2, 0.92), (7.0, 1.55, 1.12), (4.5, 1.72, 1.24), (1.5, 1.66, 1.2),
        (-1.5, 1.48, 1.06), (-4.5, 1.18, 0.84), (-7.5, 0.82, 0.6), (-10.5, 0.5, 0.38), (-13.5, 0.24, 0.2),
        (-16.4, 0.05, 0.05)]
HUMP = [(5.6, 0.1, 0.1), (5.0, 0.6, 0.5), (3.6, 0.95, 0.85), (1.5, 1.0, 0.9), (-1.0, 0.85, 0.75), (-3.2, 0.5, 0.45),
        (-4.6, 0.08, 0.08)]
HUMP_Z = 0.9
BLADES = 10
BLADE_Y0 = 4.4          # the first blade's root
BLADE_DY = -1.35        # between roots, going back
CYCLE = 18              # frames at 30 fps: 0.6 s
BEAT = math.radians(35)
TWIST = math.radians(18)
LAG = 0.09              # of a cycle, between one blade and the next behind it

T = kit.Tile
TILES = {
    "hull": T(0, 0, 2, 2),
    "hump": T(2, 0, 1, 2),
    "blade": T(0, 2, 2, 2),
    "plain": T(3, 0),
    "knob": T(3, 1),
}


# ---------------------------------------------------------------- shape

def half_width(y):
    for (y0, w0, _), (y1, w1, _) in zip(HULL, HULL[1:]):
        if y1 <= y <= y0:
            f = (y0 - y) / (y0 - y1)
            return w0 + (w1 - w0) * f
    return 0.0


def blade_root(i, side):
    y = BLADE_Y0 + BLADE_DY * i
    return Vector((side * (half_width(y) + 0.15), y, 0.0))


def blade_len(i):
    return 4.2 + 3.6 * math.sin(math.pi * (i + 0.8) / (BLADES + 0.6))


def blade_edges(i, side):
    root = blade_root(i, side)
    L = blade_len(i)

    def spine(s):
        return root + Vector((side * L * s, -0.42 * L * s ** 1.6, 0.35 * L * s * (1 - s)))

    def width(s):
        return max(1.45 * (1 - s) ** 0.6 * (0.55 + 0.45 * math.sin(math.pi / 2 * min(s * 3, 1))), 0.05)

    def lead(s):
        return spine(s) + Vector((0, 0.38 * width(s), 0.04))

    def trail(s):
        return spine(s) - Vector((0, 0.62 * width(s), 0.04))
    return lead, trail


def build_parts():
    P = kit.Part
    parts = []
    hull = P("hull", "body")
    axis = Vector((0, -1, 0))
    kit.loft(hull, [kit.ring(Vector((0, y, 0)), axis, w, h, n=16) for y, w, h in HULL], TILES["hull"], TILES["plain"])
    parts.append(hull)
    hump = P("hump", "body")
    kit.loft(hump, [kit.ring(Vector((0, y, HUMP_Z)), axis, w, h, n=12) for y, w, h in HUMP], TILES["hump"],
             TILES["plain"])
    parts.append(hump)
    for side, tag in ((1, "R"), (-1, "L")):
        for i in range(BLADES):
            bone = "blade_%s_%d" % (tag, i)
            b = P(bone, bone)
            lead, trail = blade_edges(i, side)
            if side > 0:
                kit.membrane(b, lead, trail, 10, 2, TILES["blade"], thick=0.07)
            else:
                kit.membrane(b, trail, lead, 10, 2, TILES["blade"], thick=0.07)
            parts.append(b)
            knob = P("knob_%s_%d" % (tag, i), bone)
            r = blade_root(i, side)
            kit.cylinder(knob, r - Vector((side * 0.55, 0, 0)), r + Vector((side * 0.45, 0, 0)), 0.32, 0.24, n=8,
                         tile=TILES["knob"], cap_tile=TILES["knob"])
            parts.append(knob)
    return parts


# ---------------------------------------------------------------- bones and the flap

def bone_list():
    z = Vector((0, 0, 1))
    bones = [("body", Vector((0, -2.0, 0)), Vector((0, 2.0, 0)), None, z, False)]
    for side, tag in ((1, "R"), (-1, "L")):
        for i in range(BLADES):
            r = blade_root(i, side)
            bones.append(("blade_%s_%d" % (tag, i), r, r + Vector((side * 1.5, 0, 0)), "body", z, False))
    return bones


def key_flap(arm):
    arm.animation_data_create()
    act = bpy.data.actions.new("flap")
    act.use_fake_user = True
    arm.animation_data.action = act
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"

    def local(pb, world_axis):
        return pb.bone.matrix_local.to_3x3().inverted() @ world_axis

    for frame in range(0, CYCLE + 1):
        t = frame / CYCLE
        for side, tag in ((1, "R"), (-1, "L")):
            for i in range(BLADES):
                pb = arm.pose.bones["blade_%s_%d" % (tag, i)]
                ph = 2 * math.pi * (t - LAG * i)
                beat = BEAT * math.cos(ph)
                twist = TWIST * math.sin(ph)
                # up for a right blade is a turn about +Y by a negative angle (mirrored on the left); the twist turns
                # the blade about its own length, leading edge down on the downstroke
                q_beat = Quaternion(local(pb, Vector((0, 1, 0))), -side * beat)
                q_twist = Quaternion(local(pb, Vector((side, 0, 0))), twist)
                pb.rotation_quaternion = q_beat @ q_twist
                pb.keyframe_insert("rotation_quaternion", frame=frame)
        body = arm.pose.bones["body"]
        body.location = Vector((0, 0, 0.12 * math.sin(2 * math.pi * t)))
        body.keyframe_insert("location", frame=frame)
    bpy.ops.object.mode_set(mode="OBJECT")
    kit.stack_action(arm, act)
    bpy.context.scene.frame_start = 0
    bpy.context.scene.frame_end = CYCLE
    return act


# ---------------------------------------------------------------- painting

IVORY = np.array([0.90, 0.87, 0.80])
TEAL = np.array([0.45, 0.98, 0.92])


def ceramic(S, T, rng, cells=(6, 6)):
    h, w = S.shape
    return IVORY * (0.95 + 0.06 * kit.vnoise(h, w, cells[0], cells[1], rng))[..., None]


def p_hull(S, T, rng):
    """S round the hull (0 at the right side, 0.25 the top), T from nose (0) to tail (1)."""
    rgb = ceramic(S, T, rng, (12, 6))
    glow = np.zeros(S.shape + (3,))
    line = lambda m: np.where(m[..., None], rgb * 0.74, rgb)  # noqa: E731
    rgb = line((np.abs(S - 0.0) < 0.004) | (np.abs(S - 1.0) < 0.004) | (np.abs(S - 0.5) < 0.004))
    rgb = line((np.abs(T - 0.22) < 0.003) | (np.abs(T - 0.64) < 0.003))
    rgb = line((np.abs(S - 0.25) < 0.003) & (T > 0.64))
    # the glowing line down the top of the tail
    tail = (np.abs(S - 0.25) < 0.02) & (T > 0.72) & (T < 0.97)
    rgb = np.where(tail[..., None], TEAL, rgb)
    glow = np.where(tail[..., None], TEAL, glow)
    # a warmer, dustier belly
    belly = np.clip(np.cos((S - 0.75) * 2 * math.pi), 0, 1)
    rgb = rgb * (1 - 0.1 * belly)[..., None] + np.array([0.8, 0.68, 0.52]) * (0.1 * belly)[..., None]
    return rgb, glow


def p_hump(S, T, rng):
    rgb = ceramic(S, T, rng, (6, 8))
    glow = np.zeros(S.shape + (3,))
    taper = 0.07 * np.sin(np.clip((T - 0.1) / 0.75, 0, 1) * math.pi)
    slit = (np.abs(S - 0.25) < taper) & (T > 0.1) & (T < 0.85)
    edge = (np.abs(S - 0.25) < taper + 0.012) & (T > 0.08) & (T < 0.87) & ~slit
    rgb = np.where(edge[..., None], rgb * 0.7, rgb)
    rgb = np.where(slit[..., None], TEAL, rgb)
    glow = np.where(slit[..., None], TEAL * 0.95, glow)
    return rgb, glow


def p_blade(S, T, rng):
    """S out along the blade, T across it. Pale and thin-looking toward the edges, a faint vein down the middle."""
    h, w = S.shape
    rgb = ceramic(S, T, rng, (4, 12))
    edge = np.clip(1 - np.minimum(T, 1 - T) * 5, 0, 1)
    rgb = rgb * (1 - 0.22 * edge)[..., None] + np.array([0.98, 0.97, 0.93]) * (0.22 * edge)[..., None]
    vein = np.abs(T - 0.6) < 0.025
    rgb = np.where(vein[..., None], rgb * 0.86, rgb)
    veins = (np.abs(((S * 7 + T * 1.5) % 1) - 0.5) < 0.02) & (T > 0.15) & (T < 0.9)
    rgb = np.where(veins[..., None], rgb * 0.93, rgb)
    return rgb, None


def p_plain(S, T, rng):
    return ceramic(S, T, rng), None


def p_knob(S, T, rng):
    rgb = ceramic(S, T, rng) * 0.88
    return rgb, None


PAINTERS = [("hull", p_hull), ("hump", p_hump), ("blade", p_blade), ("plain", p_plain), ("knob", p_knob)]


# ---------------------------------------------------------------- the build

def build():
    kit.clean_scene()
    rng = np.random.default_rng(9)
    random.seed(9)
    colour, glow = kit.paint_atlas([(TILES[k], fn) for k, fn in PAINTERS], rng)
    os.makedirs(os.path.dirname(PIC_COLOUR), exist_ok=True)
    img_c = kit.to_image("ornithopter_colour", colour, PIC_COLOUR)
    img_g = kit.to_image("ornithopter_glow", glow, PIC_GLOW)
    mat = kit.make_material("ornithopter", img_c, img_g)
    arm = kit.make_armature("ornithopter", bone_list())
    whole, report = kit.join_parts("ornithopter_mesh", build_parts(), arm, mat)
    bad = [(n, w, c) for n, w, c in report if w]
    for n, w, c in bad:
        print("INSIDE-OUT %s: %d of %d faces" % (n, w, c))
    act = key_flap(arm)
    tris = kit.export(arm, whole, OUT_GLB, OUT_BLEND)
    co = [whole.matrix_world @ v.co for v in whole.data.vertices]
    lo = Vector((min(p.x for p in co), min(p.y for p in co), min(p.z for p in co)))
    hi = Vector((max(p.x for p in co), max(p.y for p in co), max(p.z for p in co)))
    print("BUILT ornithopter: %d parts, %d triangles, %d parts inside out; size x %.1f..%.1f, y %.1f..%.1f, "
          "z %.1f..%.1f" % (len(report), tris, len(bad), lo.x, hi.x, lo.y, hi.y, lo.z, hi.z))
    return arm, act


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    arm, act = build()
    if argv:
        person = bpy.data.objects.new("person", bpy.data.meshes.new("person"))
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(0.5, 0.4, 1.8), verts=bm.verts)
        bmesh.ops.translate(bm, vec=(0, 13, -0.3), verts=bm.verts)
        bm.to_mesh(person.data)
        bpy.context.scene.collection.objects.link(person)
        mid = (0, -3, 0)
        views = [("front", (0, 100, 0), mid, 24), ("back", (0, -100, 0), mid, 24), ("side", (100, -3, 0), mid, 30),
                 ("top", (0, -3, 100), mid, 30), ("three_quarter", (40, 40, 30), mid, 30)]
        kit.pictures(argv[0], "ornithopter", arm, act, views, [0, 9])
