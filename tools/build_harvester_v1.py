"""RETIRED 2026-12-20 (the user: "Why do they look lowtech instead of weird dune scifi?"); kept for reference, writes art/*_v1 files only.

Builds Wormrider's harvester: a weathered hull like a boat's carried high on six jointed legs, with deck cabins,
glowing glass tanks, chimneys, canvas awnings, glowing pipes along its sides and a ribbed hose that drinks the
glowing sand. From the concept `conceptArt/harvester_strider.jpg` (2026-12-20).

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_harvester.py
    blender -b --factory-startup --python tools/build_harvester.py -- <folder>     # and pictures from four sides

Writes models/harvester.glb and the editable art/harvester.blend (atlas pictures art/harvester_colour.png and
art/harvester_glow.png).

Size (metres; Godot axes after export: y up, its front facing -Z, the feet on y = 0, its middle over x = z = 0):
the hull is 36 long and 20 wide, its keel 20 above the sand and its deck 27; the tank tops reach 38 and the
chimneys 41; the feet stand 38 apart side to side and 28 front to back.

Bones: `body` (the hull and all on it), per leg `thigh_<L|R><1..3>` (1 at the front), `shin_..` and `foot_..`, and
`hose_0`..`hose_3` (belly to mouth). One action, `work` (4 s, looping): it strides on the spot in a tripod gait
(legs L1 R2 L3 together, then R1 L2 R3), the hull bobbing, the hose swinging as it drinks. The feet slide back
8 m in each 2 s stance, so moved forward at 4 m/s the feet stay put on the sand.

Colour in one painted atlas (numpy), one material: base colour, plus an emission picture for the tanks, pipes,
hose mouth and windows. Claude's design after the concept; not any film's or book's machine.
"""

import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Quaternion, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import prop_kit as kit  # noqa: E402

OUT_GLB = os.path.join(ROOT, "art", "harvester_v1.glb")
OUT_BLEND = os.path.join(ROOT, "art", "harvester_v1.blend")
PIC_COLOUR = os.path.join(ROOT, "art", "harvester_v1_colour.png")
PIC_GLOW = os.path.join(ROOT, "art", "harvester_v1_glow.png")

# the hull
HULL_LEN = 18.0         # half length
HULL_W = 10.0           # half width
DECK = 27.0
KEEL = 16.5
RIM = 1.4               # bulwark above the deck
# the legs
THIGH = 9.0
SHIN = 19.0
HIP_X = 6.4
HIP_Z = 18.6
LEG_Y = (11.0, 0.0, -11.0)
FOOT_X = 17.0
FOOT_Y = (14.0, 0.0, -14.0)
# the walk
CYCLE = 120             # frames at 30 fps: 4 s
STRIDE = 8.0
LIFT = 2.6
BOB = 0.35

T = kit.Tile
TILES = {
    "hull": T(0, 0, 2, 1),
    "deck": T(2, 0),
    "cabin": T(3, 0),
    "roof": T(0, 1),
    "glass": T(1, 1),
    "copper": T(2, 1),
    "iron": T(3, 1),
    "leg": T(0, 2, 2, 1),
    "hose": T(2, 2),
    "glow": T(3, 2),
    "canvas": T(0, 3),
    "foot": T(1, 3),
}


# ---------------------------------------------------------------- shape

def hull_rings():
    """The hull from keel to the top of the bulwark: a rounded bowl, a little boxy in plan."""
    rings = []
    n = 28
    levels = [KEEL + (DECK - KEEL) * f for f in (0.0, 0.06, 0.16, 0.3, 0.46, 0.64, 0.82)] + [DECK, DECK + RIM]
    for z in levels:
        d = min(max((DECK - z) / (DECK - KEEL), 0.0), 1.0)
        k = math.sqrt(max(1 - d ** 2.2, 0.0)) if z < DECK else 1.0
        k = max(k, 0.16)
        pts = []
        for i in range(n):
            a = 2 * math.pi * i / n
            c, s = math.cos(a), math.sin(a)
            # a superellipse in plan, with a fuller bow than stern
            e = 2.6
            x = HULL_W * k * math.copysign(abs(c) ** (2 / e), c)
            y = HULL_LEN * k * math.copysign(abs(s) ** (2 / e), s)
            pts.append(Vector((x, y, z)))
        rings.append(pts)
    return rings


def hull_x_at(z):
    d = (DECK - z) / (DECK - KEEL)
    return HULL_W * math.sqrt(max(1 - d ** 2.2, 0.0))


def legs():
    """Per leg: name, hip, rest foot, side (+1 right, -1 left)."""
    out = []
    for side, tag in ((-1, "L"), (1, "R")):
        for i in range(3):
            hip = Vector((side * HIP_X, LEG_Y[i], HIP_Z))
            foot = Vector((side * FOOT_X, FOOT_Y[i], 0.0))
            out.append(("%s%d" % (tag, i + 1), hip, foot, side))
    return out


def knee_of(hip, foot, side):
    """The knee of a two-part leg reaching from hip to foot, bent out to the side and up."""
    d = foot - hip
    dist = min(d.length, THIGH + SHIN - 0.01)
    a = (THIGH ** 2 - SHIN ** 2 + dist ** 2) / (2 * dist)
    h = math.sqrt(max(THIGH ** 2 - a ** 2, 0.0))
    pole = Vector((side, 0, 0.6)).normalized()
    dn = d.normalized()
    perp = (pole - dn * pole.dot(dn)).normalized()
    return hip + dn * a + perp * h


def leg_plane_z(hip, foot, side):
    """The bones' Z: square to the plane the leg bends in."""
    d = (foot - hip).normalized()
    pole = Vector((side, 0, 0.6)).normalized()
    return d.cross(pole).normalized()


HOSE = [Vector((0, 4.0, KEEL + 0.4)), Vector((0, 5.0, 11.5)), Vector((0, 7.0, 6.8)), Vector((0, 9.5, 3.2)),
        Vector((0, 11.5, 0.6))]
HOSE_R = [1.3, 1.2, 1.1, 1.0, 1.0]


def build_parts():
    parts = []
    P = kit.Part

    hull = P("hull", "body")
    kit.loft(hull, hull_rings(), TILES["hull"], TILES["deck"])
    parts.append(hull)

    # deck cabins
    for name, lo, hi in (("cabin_front", (-4.5, 8.0, DECK), (4.5, 14.0, DECK + 4.2)),
                         ("cabin_back", (-3.5, -16.0, DECK), (3.5, -10.5, DECK + 3.8)),
                         ("cabin_side", (5.0, -7.0, DECK), (8.6, -2.0, DECK + 3.2))):
        c = P(name, "body")
        kit.box(c, Vector(lo), Vector(hi), TILES["cabin"], TILES["roof"])
        parts.append(c)
        r = P(name + "_roof", "body")
        lo2 = Vector(lo) + Vector((-0.6, -0.6, hi[2] - lo[2]))
        hi2 = Vector(hi) + Vector((0.6, 0.6, 0.7))
        kit.box(r, lo2, hi2, TILES["roof"], TILES["roof"], taper=0.8)
        parts.append(r)

    # glowing tanks with copper domes and feet
    for i, (x, y, h) in enumerate(((-2.4, 3.0, 8.5), (2.2, -1.5, 10.5), (-1.8, -6.5, 8.0))):
        t = P("tank_%d" % i, "body")
        kit.cylinder(t, Vector((x, y, DECK + 1.2)), Vector((x, y, DECK + h)), 2.3, n=12, tile=TILES["glass"],
                     cap_tile=TILES["copper"])
        parts.append(t)
        base = P("tank_base_%d" % i, "body")
        kit.cylinder(base, Vector((x, y, DECK - 0.2)), Vector((x, y, DECK + 1.3)), 2.6, 2.5, n=12,
                     tile=TILES["copper"])
        parts.append(base)
        dome = P("tank_dome_%d" % i, "body")
        kit.cylinder(dome, Vector((x, y, DECK + h - 0.1)), Vector((x, y, DECK + h + 1.6)), 2.55, 0.5, n=12,
                     tile=TILES["copper"], rings=3)
        parts.append(dome)

    # chimneys
    for i, (x, y, top) in enumerate(((-2.0, 6.0, 41.0), (1.2, 6.4, 39.5), (6.2, -12.5, 38.0), (-6.4, -9.0, 37.0))):
        c = P("chimney_%d" % i, "body")
        kit.cylinder(c, Vector((x, y, DECK - 0.2)), Vector((x, y, top)), 0.75, 0.65, n=8, tile=TILES["iron"])
        parts.append(c)
        lip = P("chimney_lip_%d" % i, "body")
        kit.cylinder(lip, Vector((x, y, top - 0.5)), Vector((x, y, top + 0.3)), 0.95, n=8, tile=TILES["iron"])
        parts.append(lip)

    # canvas awnings on poles, sloping out over the sides
    for side in (-1, 1):
        a = P("awning_%d" % side, "body")
        x_in, x_out = side * 4.6, side * 9.6
        zz_in, zz_out = DECK + 4.6, DECK + 3.0
        y0, y1 = 0.5, 7.0
        bm = a.bm
        top = [Vector((x_in, y0, zz_in)), Vector((x_out, y0, zz_out)), Vector((x_out, y1, zz_out)),
               Vector((x_in, y1, zz_in))]
        th = Vector((0, 0, -0.18))
        kit.loft(a, [[p + th for p in top], top], TILES["canvas"], TILES["canvas"])
        parts.append(a)
        for y in (y0 + 0.3, y1 - 0.3):
            pole = P("awning_pole_%d_%d" % (side, int(y)), "body")
            kit.cylinder(pole, Vector((x_out * 0.97, y, DECK)), Vector((x_out * 0.97, y, zz_out)), 0.14, n=6,
                         tile=TILES["iron"])
            parts.append(pole)

    # glowing pipes: one along each side, risers up to the tanks
    for side in (-1, 1):
        z = 23.0
        x = side * (hull_x_at(z) + 0.45)
        p = P("pipe_%d" % side, "body")
        kit.cylinder(p, Vector((x, -8.0, z)), Vector((x, 8.0, z)), 0.5, n=8, tile=TILES["glow"])
        parts.append(p)
        for y in (-6.0, 4.5):
            r = P("riser_%d_%d" % (side, int(y)), "body")
            kit.cylinder(r, Vector((x, y, z - 0.3)), Vector((x, y, DECK + RIM + 0.6)), 0.42, n=8, tile=TILES["glow"])
            parts.append(r)
            top = P("riser_top_%d_%d" % (side, int(y)), "body")
            kit.cylinder(top, Vector((x * 1.02, y, DECK + RIM + 0.6)), Vector((side * 2.0, y * 0.55, DECK + RIM + 0.6)),
                         0.42, n=8, tile=TILES["glow"])
            parts.append(top)

    # legs: thigh with its hip and knee joints, shin, foot
    for name, hip, foot, side in legs():
        knee = knee_of(hip, foot, side)
        n_plane = leg_plane_z(hip, foot, side)
        th = P("thigh_" + name, "thigh_" + name)
        kit.cylinder(th, hip, knee, 1.05, 0.85, n=8, tile=TILES["leg"], cap_tile=TILES["iron"])
        parts.append(th)
        for at, r, bone in ((hip, 1.7, "thigh_" + name), (knee, 1.45, "thigh_" + name)):
            j = P("joint_%s_%d" % (name, int(r * 10)), bone)
            kit.cylinder(j, at - n_plane * 0.9, at + n_plane * 0.9, r, n=12, tile=TILES["copper"],
                         cap_tile=TILES["copper"])
            parts.append(j)
        sh = P("shin_" + name, "shin_" + name)
        ankle = foot + Vector((0, 0, 1.6))
        kit.cylinder(sh, knee, ankle, 0.9, 0.6, n=8, tile=TILES["leg"], cap_tile=TILES["iron"])
        parts.append(sh)
        ft = P("foot_" + name, "foot_" + name)
        kit.loft(ft, [kit.ring(foot + Vector((0, 0, 0.0)), Vector((0, 0, 1)), 3.0, n=8, phase=math.pi / 8),
                      kit.ring(foot + Vector((0, 0, 0.5)), Vector((0, 0, 1)), 3.0, n=8, phase=math.pi / 8),
                      kit.ring(foot + Vector((0, 0, 1.9)), Vector((0, 0, 1)), 0.8, n=8, phase=math.pi / 8)],
                 TILES["foot"], TILES["foot"])
        parts.append(ft)

    # the hose, bending with four bones, and its flared mouth
    hose = P("hose")
    params = kit.tube_path(hose, HOSE, HOSE_R, n=10, tile=TILES["hose"], subdiv=4)
    segs = len(HOSE) - 1
    hose_pts = HOSE

    def hose_weights(co):
        # the nearest point along the path decides the bone, blended half a bone either side of each joint
        best = None
        for j in range(segs):
            a, b = hose_pts[j], hose_pts[j + 1]
            ab = b - a
            f = max(0.0, min(1.0, (co - a).dot(ab) / ab.length_squared))
            d = (a + ab * f - co).length
            if best is None or d < best[0]:
                best = (d, j, f)
        _, j, f = best
        out = {"hose_%d" % k: 0.0 for k in range(segs)}
        if f < 0.25 and j > 0:
            w = 0.5 + 2 * f
            out["hose_%d" % j] = w
            out["hose_%d" % (j - 1)] = 1 - w
        else:
            out["hose_%d" % j] = 1.0
        return out
    hose.weights = hose_weights
    parts.append(hose)
    mouth = P("hose_mouth", "hose_%d" % (segs - 1))
    end = HOSE[-1]
    axis = (HOSE[-1] - HOSE[-2]).normalized()
    kit.cylinder(mouth, end - axis * 1.6, end + axis * 0.3, 1.1, 2.3, n=10, tile=TILES["iron"],
                 cap_tile=TILES["glow"], rings=3)
    parts.append(mouth)
    return parts


# ---------------------------------------------------------------- bones and the walk

def bone_list():
    bones = [("body", Vector((0, 0, DECK - 4)), Vector((0, 0, DECK + 2)), None, Vector((0, 1, 0)), False)]
    for name, hip, foot, side in legs():
        knee = knee_of(hip, foot, side)
        z = leg_plane_z(hip, foot, side)
        ankle = foot
        bones.append(("thigh_" + name, hip, knee, "body", z, False))
        bones.append(("shin_" + name, knee, ankle, "thigh_" + name, z, True))
        bones.append(("foot_" + name, foot, foot + Vector((0, 0, 2.0)), "shin_" + name, Vector((0, 1, 0)), False))
    for j in range(len(HOSE) - 1):
        bones.append(("hose_%d" % j, HOSE[j], HOSE[j + 1], "body" if j == 0 else "hose_%d" % (j - 1),
                      Vector((1, 0, 0)), j > 0))
    return bones


TRIPOD_A = ("L1", "R2", "L3")


def foot_at(rest, phase):
    """Where a foot is at a point of its step: back along the sand for the first half (stance), lifted forward for
    the second (swing). Phase 0 is the front of the stance."""
    p = phase % 1.0
    if p < 0.5:
        q = p / 0.5
        dy = STRIDE / 2 - STRIDE * q
        dz = 0.0
    else:
        q = (p - 0.5) / 0.5
        s = q * q * (3 - 2 * q)
        dy = -STRIDE / 2 + STRIDE * s
        dz = LIFT * math.sin(math.pi * q)
    return rest + Vector((0, dy, dz))


def key_work(arm):
    arm.animation_data_create()
    act = bpy.data.actions.new("work")
    arm.animation_data.action = act
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    rest_body = arm.data.bones["body"].matrix_local.copy()
    for frame in range(0, CYCLE + 1):
        t = frame / CYCLE
        bob = Vector((0, 0, BOB * math.cos(4 * math.pi * t)))
        roll = 0.012 * math.sin(2 * math.pi * t)
        mb = rest_body.copy()
        mb.translation = mb.translation + bob
        rot = Quaternion((0, 1, 0), roll).to_matrix().to_4x4()
        arm.pose.bones["body"].matrix = rot @ mb
        bpy.context.view_layer.update()
        for name, hip0, foot0, side in legs():
            phase = t + (0.0 if name in TRIPOD_A else 0.5)
            hip = rot @ (hip0 + bob)
            foot = foot_at(foot0, phase)
            knee = knee_of(hip, foot, side)
            z = leg_plane_z(hip, foot, side)
            arm.pose.bones["thigh_" + name].matrix = kit.bone_matrix(hip, knee - hip, z)
            bpy.context.view_layer.update()
            arm.pose.bones["shin_" + name].matrix = kit.bone_matrix(knee, foot - knee, z)
            bpy.context.view_layer.update()
            arm.pose.bones["foot_" + name].matrix = kit.bone_matrix(foot, Vector((0, 0, 1)), Vector((0, 1, 0)))
        bpy.context.view_layer.update()
        # the hose swings forward and back and a little sideways as it drinks
        for j in range(len(HOSE) - 1):
            pb = arm.pose.bones["hose_%d" % j]
            a = 0.05 * (j + 1) * math.sin(2 * math.pi * t - 0.7 * j)
            b = 0.03 * math.sin(4 * math.pi * t + j)
            pb.rotation_quaternion = Quaternion((1, 0, 0), a) @ Quaternion((0, 0, 1), b)
        for pb in arm.pose.bones:
            if pb.name.startswith("hose_"):
                pb.keyframe_insert("rotation_quaternion", frame=frame)
            else:
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                pb.keyframe_insert("location", frame=frame)
    bpy.ops.object.mode_set(mode="OBJECT")
    for fc in act.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
    kit.stack_action(arm, act)
    bpy.context.scene.frame_start = 0
    bpy.context.scene.frame_end = CYCLE
    return act


# ---------------------------------------------------------------- painting

def grime(S, T, rng, cells=8, amount=0.18):
    return 1 - amount * kit.vnoise(S.shape[0], S.shape[1], cells, cells, rng)


def p_hull(S, T, rng):
    h, w = S.shape
    cream = np.array([0.88, 0.82, 0.68])
    rust = np.array([0.64, 0.33, 0.17])
    teal = np.array([0.22, 0.56, 0.56])
    rgb = np.where((T > 0.56)[..., None], cream, rust)
    band = (T > 0.50) & (T < 0.58)
    rgb = np.where(band[..., None], teal, rgb)
    rgb = np.where((T < 0.2)[..., None], rust * 0.75, rgb)
    # rust streaks running down from the rim
    streak = kit.vnoise(h, w, 2, 90, rng)
    run = np.clip((streak - 0.55) * 3.5, 0, 1) * np.clip((T - 0.4) * 2, 0, 1)
    rgb = rgb * (1 - run[..., None] * 0.45) + rust * run[..., None] * 0.45
    patch = kit.vnoise(h, w, 6, 24, rng)
    rgb = np.where((patch > 0.72)[..., None] & (T > 0.5)[..., None], rgb * 0.75 + rust * 0.25, rgb)
    # plate seams
    seam = (np.abs(((S * 28) % 1) - 0.5) > 0.47) | (np.abs(((T * 7) % 1) - 0.5) > 0.46)
    rgb = np.where(seam[..., None], rgb * 0.62, rgb)
    rgb *= grime(S, T, rng, 10, 0.2)[..., None]
    return rgb, None


def p_deck(S, T, rng):
    h, w = S.shape
    wood = np.array([0.55, 0.38, 0.24])
    plank = np.floor(S * 14)
    tone = (np.sin(plank * 12.9898) * 43758.5453) % 1
    rgb = wood * (0.8 + 0.3 * tone)[..., None]
    gap = np.abs(((S * 14) % 1) - 0.5) > 0.45
    rgb = np.where(gap[..., None], rgb * 0.5, rgb)
    rgb *= grime(S, T, rng, 12, 0.25)[..., None]
    return rgb, None


def p_cabin(S, T, rng):
    cream = np.array([0.86, 0.80, 0.66])
    rgb = np.ones(S.shape + (3,)) * cream
    glow = np.zeros(S.shape + (3,))
    # round windows round the walls, a door-dark band at the foot
    cx = (S * 12) % 1 - 0.5
    cy = (T - 0.58) * 3.0
    r = np.sqrt((cx * 1.0) ** 2 + (cy * 0.55) ** 2)
    rim = (r < 0.36) & (r > 0.27)
    pane = r <= 0.27
    rgb = np.where(rim[..., None], np.array([0.72, 0.48, 0.24]), rgb)
    lamp = np.array([1.0, 0.82, 0.45])
    rgb = np.where(pane[..., None], lamp, rgb)
    glow = np.where(pane[..., None], lamp * 0.8, glow)
    rgb = np.where((T < 0.08)[..., None], rgb * 0.55, rgb)
    rgb = np.where((T > 0.93)[..., None], np.array([0.5, 0.32, 0.2]), rgb)
    rgb *= grime(S, T, rng, 8, 0.22)[..., None]
    return rgb, glow


def p_roof(S, T, rng):
    base = np.array([0.55, 0.28, 0.16])
    rgb = np.ones(S.shape + (3,)) * base
    ridge = np.abs(((S * 10) % 1) - 0.5) > 0.42
    rgb = np.where(ridge[..., None], rgb * 0.7, rgb)
    rgb *= grime(S, T, rng, 8, 0.3)[..., None]
    return rgb, None


def p_glass(S, T, rng):
    h, w = S.shape
    teal = np.array([0.35, 0.92, 0.85])
    deep = np.array([0.08, 0.45, 0.50])
    fill = T < 0.82
    shimmer = kit.vnoise(h, w, 10, 16, rng)
    rgb = np.where(fill[..., None], teal * (0.75 + 0.35 * shimmer)[..., None], deep * 0.8)
    sparks = rng.random((h, w)) > 0.992
    rgb = np.where((sparks & fill)[..., None], np.array([0.9, 1.0, 1.0]), rgb)
    # the bubbly top of the liquid
    surf = np.abs(T - 0.82) < 0.02
    rgb = np.where(surf[..., None], np.array([0.75, 1.0, 0.95]), rgb)
    # copper hoops
    hoop = np.abs(((T * 4) % 1) - 0.5) > 0.47
    rgb = np.where(hoop[..., None], np.array([0.72, 0.45, 0.25]), rgb)
    glow = np.where((fill & ~hoop)[..., None], rgb * 0.75, 0.0)
    return rgb, glow


def p_copper(S, T, rng):
    h, w = S.shape
    copper = np.array([0.74, 0.46, 0.26])
    verd = np.array([0.36, 0.6, 0.5])
    n = kit.vnoise(h, w, 8, 8, rng)
    rgb = copper * (0.8 + 0.3 * n)[..., None]
    v = kit.vnoise(h, w, 5, 5, rng) > 0.7
    rgb = np.where(v[..., None], rgb * 0.5 + verd * 0.5, rgb)
    rivet = (np.abs(((S * 16) % 1) - 0.5) < 0.12) & (np.abs(T - 0.15) < 0.03)
    rgb = np.where(rivet[..., None], rgb * 0.6, rgb)
    return rgb, None


def p_iron(S, T, rng):
    h, w = S.shape
    iron = np.array([0.30, 0.25, 0.22])
    rgb = iron * (0.8 + 0.4 * kit.vnoise(h, w, 8, 8, rng))[..., None]
    soot = np.clip((T - 0.7) * 3.3, 0, 1)
    rgb = rgb * (1 - 0.7 * soot)[..., None]
    band = np.abs(((T * 5) % 1) - 0.5) > 0.46
    rgb = np.where(band[..., None], rgb * 1.4, rgb)
    return rgb, None


def p_leg(S, T, rng):
    h, w = S.shape
    metal = np.array([0.46, 0.32, 0.23])
    edge = np.array([0.66, 0.50, 0.34])
    rgb = metal * (0.8 + 0.35 * kit.vnoise(h, w, 4, 20, rng))[..., None]
    # pale edges along each strut (four of them round the leg), dark seams, bolt rows
    a = (S * 4) % 1
    rgb = np.where((np.abs(a - 0.5) > 0.38)[..., None], edge * 0.9, rgb)
    rgb = np.where((np.abs(a - 0.5) > 0.47)[..., None], rgb * 0.5, rgb)
    bolts = (np.abs(((T * 12) % 1) - 0.5) < 0.08) & (np.abs(a - 0.5) < 0.06)
    rgb = np.where(bolts[..., None], rgb * 0.45, rgb)
    streak = np.clip((kit.vnoise(h, w, 2, 60, rng) - 0.6) * 3, 0, 1)
    rgb = rgb * (1 - 0.35 * streak)[..., None]
    return rgb, None


def p_hose(S, T, rng):
    h, w = S.shape
    base = np.array([0.38, 0.30, 0.25])
    rib = np.sin(T * 2 * math.pi * 26) * 0.5 + 0.5
    rgb = base * (0.6 + 0.6 * rib)[..., None]
    rgb *= grime(S, T, rng, 6, 0.2)[..., None]
    # glowing grains caught in the ribs near the mouth
    grains = (rng.random((h, w)) > 0.985) & (T > 0.6)
    teal = np.array([0.4, 1.0, 0.9])
    rgb = np.where(grains[..., None], teal, rgb)
    glow = np.where(grains[..., None], teal * 0.8, 0.0)
    return rgb, glow


def p_glow(S, T, rng):
    h, w = S.shape
    teal = np.array([0.38, 0.95, 0.88])
    n = kit.vnoise(h, w, 6, 6, rng)
    rgb = teal * (0.8 + 0.3 * n)[..., None]
    joint = np.abs(((T * 3) % 1) - 0.5) > 0.47
    rgb = np.where(joint[..., None], np.array([0.6, 0.6, 0.6]), rgb)
    glow = np.where(joint[..., None], 0.0, rgb * 0.85)
    return rgb, glow


def p_canvas(S, T, rng):
    h, w = S.shape
    cream = np.array([0.90, 0.84, 0.70])
    ochre = np.array([0.82, 0.62, 0.36])
    stripe = ((S * 8).astype(int) % 2) == 0
    rgb = np.where(stripe[..., None], cream, ochre)
    patch = kit.vnoise(h, w, 4, 4, rng) > 0.75
    rgb = np.where(patch[..., None], rgb * 0.85, rgb)
    rgb *= grime(S, T, rng, 10, 0.18)[..., None]
    return rgb, None


def p_foot(S, T, rng):
    h, w = S.shape
    iron = np.array([0.34, 0.27, 0.22])
    rgb = iron * (0.8 + 0.4 * kit.vnoise(h, w, 6, 6, rng))[..., None]
    sand = np.array([0.78, 0.62, 0.40])
    dust = np.clip(1 - T * 2.5, 0, 1)
    rgb = rgb * (1 - dust)[..., None] + sand * dust[..., None]
    return rgb, None


PAINTERS = [("hull", p_hull), ("deck", p_deck), ("cabin", p_cabin), ("roof", p_roof), ("glass", p_glass),
            ("copper", p_copper), ("iron", p_iron), ("leg", p_leg), ("hose", p_hose), ("glow", p_glow),
            ("canvas", p_canvas), ("foot", p_foot)]


# ---------------------------------------------------------------- the build

def build():
    kit.clean_scene()
    rng = np.random.default_rng(11)
    random.seed(11)
    colour, glow = kit.paint_atlas([(TILES[k], fn) for k, fn in PAINTERS], rng)
    os.makedirs(os.path.dirname(PIC_COLOUR), exist_ok=True)
    img_c = kit.to_image("harvester_colour", colour, PIC_COLOUR)
    img_g = kit.to_image("harvester_glow", glow, PIC_GLOW)
    mat = kit.make_material("harvester", img_c, img_g)
    arm = kit.make_armature("harvester", bone_list())
    whole, report = kit.join_parts("harvester_mesh", build_parts(), arm, mat)
    bad = [(n, w, c) for n, w, c in report if w]
    for n, w, c in bad:
        print("INSIDE-OUT %s: %d of %d faces" % (n, w, c))
    act = key_work(arm)
    tris = kit.export(arm, whole, OUT_GLB, OUT_BLEND)
    co = [whole.matrix_world @ v.co for v in whole.data.vertices]
    lo = Vector((min(p.x for p in co), min(p.y for p in co), min(p.z for p in co)))
    hi = Vector((max(p.x for p in co), max(p.y for p in co), max(p.z for p in co)))
    print("BUILT harvester: %d parts, %d triangles, %d parts inside out; size x %.1f..%.1f, y %.1f..%.1f, "
          "z %.1f..%.1f" % (len(report), tris, len(bad), lo.x, hi.x, lo.y, hi.y, lo.z, hi.z))
    return arm, act


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    arm, act = build()
    if argv:
        # scale references only in the pictures: a person 1.8 m tall and a worm's body 6 m across
        person = bpy.data.objects.new("person", bpy.data.meshes.new("person"))
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(0.5, 0.4, 1.8), verts=bm.verts)
        bmesh.ops.translate(bm, vec=(-24, 20, 0.9), verts=bm.verts)
        bm.to_mesh(person.data)
        bpy.context.scene.collection.objects.link(person)
        worm = bpy.data.objects.new("worm_ref", bpy.data.meshes.new("worm_ref"))
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=3, radius2=3, depth=40)
        bmesh.ops.rotate(bm, cent=(0, 0, 0), matrix=__import__("mathutils").Matrix.Rotation(math.pi / 2, 3, "X"),
                         verts=bm.verts)
        bmesh.ops.translate(bm, vec=(32, 0, 1.5), verts=bm.verts)
        bm.to_mesh(worm.data)
        bpy.context.scene.collection.objects.link(worm)
        mid = (0, 0, 18)
        views = [("front", (0, 200, 18), mid, 70), ("back", (0, -200, 18), mid, 70),
                 ("side", (200, 0, 18), mid, 80), ("top", (0, 0.01, 200), (0, 0, 0), 80),
                 ("three_quarter", (120, 150, 90), mid, 85), ("under", (60, 80, -60), mid, 80)]
        kit.pictures(argv[0], "harvester", arm, act, views, [1, 31])
