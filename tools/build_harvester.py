"""Builds Wormrider's harvester (second design): a colossal halo of seamless pale ceramic held 100 m up on four
tusk-like legs, a thin inner ring hanging inside it, and a slender stem rising from the sand under its middle that
holds a glowing core between two prongs; glowing sand streams up the stem into the core. From the concept
`conceptArt/harvester_halo.jpg` (2026-12-20). The first design (a rusty walker) is retired as
build_harvester_v1.py.

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_harvester.py
    blender -b --factory-startup --python tools/build_harvester.py -- <folder>     # and pictures from four sides

Writes models/harvester.glb and the editable art/harvester.blend (atlas art/harvester_colour.png, glow
art/harvester_glow.png).

Size (metres; Godot axes after export: y up, its front facing -Z, the feet and the stem's foot on y = 0, its middle
over x = z = 0): the halo is 152 across and 103 up at its top; the feet stand on a circle 84 from the middle (119 apart
side to side and front to back); the core floats 90 up, the stem's foot 3 under the sand.

Bones: `body` (halo, stem, prongs), `lip` (the inner ring), `core`, and per leg `leg_<FL|FR|BL|BR>_upper` and
`_lower`. Two looping actions:
- `work` (6 s): the core spins and swells, the inner ring turns slowly (a sixteenth of a turn, which looks the same
  each time round). Standing still.
- `walk` (12 s): the legs step one at a time (FL, BR, FR, BL), each lifted 8 m and put down 24 m on; the feet slide
  back on the sand in between, so moved forward at 2 m/s (24 m per 12 s) the feet stay put. The core and ring go on
  as in `work`.

One material: a painted atlas, plus a glow picture for the core, the stem's lines and the slits of light. Claude's
design after the concept: our own machine, not any film's or book's.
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

OUT_GLB = os.path.join(ROOT, "models", "harvester.glb")
OUT_BLEND = os.path.join(ROOT, "art", "harvester.blend")
PIC_COLOUR = os.path.join(ROOT, "art", "harvester_colour.png")
PIC_GLOW = os.path.join(ROOT, "art", "harvester_glow.png")

PLATE = [(76.0, 100.2), (72.0, 101.6), (64.0, 102.6), (52.0, 102.4), (48.5, 101.6), (47.5, 100.4), (48.5, 99.2),
         (54.0, 98.4), (66.0, 98.6), (73.0, 99.4)]
LIP = [(42.5, 94.6), (43.0, 93.4), (46.5, 93.2), (47.2, 94.6), (46.5, 96.0), (43.0, 95.8)]
SEGMENTS = 48
HIP_R = 62.0
HIP_Z = 99.0
FOOT_R = 84.0
UPPER = 52.5
LOWER = 52.5
LEGS = (("FR", 45.0), ("FL", 135.0), ("BL", 225.0), ("BR", 315.0))   # angle from +X round to +Y (the front)
CORE_Z = 90.0
CORE_R = 6.5
WORK = 180              # frames at 30 fps: 6 s
WALK = 360              # 12 s
STRIDE = 24.0
LIFT = 8.0
STEP_ORDER = ("FL", "BR", "FR", "BL")

T = kit.Tile
TILES = {
    "plate": T(0, 0, 1, 4),
    "lip": T(1, 0, 1, 4),
    "leg": T(2, 0, 1, 2),
    "stem": T(2, 2, 1, 2),
    "core": T(3, 0),
    "plain": T(3, 1),
}


# ---------------------------------------------------------------- shape

def leg_ends(angle):
    a = math.radians(angle)
    d = Vector((math.cos(a), math.sin(a), 0))
    return Vector((d.x * HIP_R, d.y * HIP_R, HIP_Z)), Vector((d.x * FOOT_R, d.y * FOOT_R, 0.0)), d


def pole_of(radial):
    return (radial + Vector((0, 0, 0.3))).normalized()


def knee_of(hip, foot, radial):
    d = foot - hip
    dist = min(d.length, UPPER + LOWER - 0.01)
    a = (UPPER ** 2 - LOWER ** 2 + dist ** 2) / (2 * dist)
    h = math.sqrt(max(UPPER ** 2 - a ** 2, 0.0))
    dn = d.normalized()
    pole = pole_of(radial)
    perp = (pole - dn * pole.dot(dn)).normalized()
    return hip + dn * a + perp * h


def plane_z(hip, foot, radial):
    return (foot - hip).normalized().cross(pole_of(radial)).normalized()


def leg_radius(t):
    pts = ((0.0, 8.0), (0.05, 5.6), (0.3, 3.8), (0.7, 2.7), (0.93, 1.5), (1.0, 0.35))
    for (t0, r0), (t1, r1) in zip(pts, pts[1:]):
        if t <= t1:
            f = (t - t0) / (t1 - t0)
            return r0 + (r1 - r0) * f
    return pts[-1][1]


def build_leg(part, name, angle):
    hip, foot, radial = leg_ends(angle)
    knee = knee_of(hip, foot, radial)
    ctrl = knee * 2 - (hip + foot) / 2          # the curve passes through the knee halfway
    top = hip + Vector((0, 0, 2.5))
    rings = []
    ts = [i / 18 for i in range(19)]
    tangential = Vector((0, 0, 1)).cross(radial).normalized()
    for t in ts:
        if t == 0.0:
            c = top
            axis = (hip - top)
        else:
            c = hip * (1 - t) ** 2 + ctrl * 2 * (1 - t) * t + foot * t * t
            axis = (ctrl - hip) * 2 * (1 - t) + (foot - ctrl) * 2 * t
        axis = axis.normalized()
        u = (tangential - axis * tangential.dot(axis)).normalized()
        v = axis.cross(u).normalized()
        r = leg_radius(t)
        rings.append(kit.ring(c, axis, r, r * 0.68, n=10, ref=(u, v)))
    kit.loft(part, rings, TILES["leg"], TILES["plain"])

    def weights(co):
        # how far down the leg this point is, by height: the knee is about halfway
        t = 1 - max(min(co.z / HIP_Z, 1.0), 0.0)
        f = min(max((t - 0.4) / 0.2, 0.0), 1.0)
        return {"leg_%s_upper" % name: 1 - f, "leg_%s_lower" % name: f}
    part.weights = weights


def sphere_rings(center, r, lat=9, around=16):
    rings = []
    for k in range(lat):
        phi = -math.pi / 2 + math.pi * (k + 0.5) / lat
        rings.append(kit.ring(center + Vector((0, 0, r * math.sin(phi))), Vector((0, 0, 1)), r * math.cos(phi),
                              n=around))
    return rings


def build_parts():
    P = kit.Part
    parts = []
    plate = P("plate", "body")
    kit.revolve(plate, PLATE, SEGMENTS, TILES["plate"])
    parts.append(plate)
    lip = P("lip", "lip")
    kit.revolve(lip, LIP, SEGMENTS, TILES["lip"])
    parts.append(lip)
    for name, angle in LEGS:
        leg = P("leg_" + name)
        build_leg(leg, name, angle)
        parts.append(leg)
    stem = P("stem", "body")
    kit.tube_path(stem, [Vector((0, 0, -3)), Vector((0, 0, 30)), Vector((0, 0, 62)), Vector((0, 0, 78)),
                         Vector((0, 0, 82))], [1.7, 1.35, 1.5, 2.4, 3.4], n=10, tile=TILES["stem"],
                  cap_tile=TILES["plain"], subdiv=2)
    parts.append(stem)
    for side in (-1, 1):
        prong = P("prong_%d" % side, "body")
        kit.tube_path(prong, [Vector((side * 1.8, 0, 80.5)), Vector((side * 6.5, 0, 85)), Vector((side * 8.0, 0, 92)),
                              Vector((side * 5.5, 0, 99))], [1.5, 1.2, 0.8, 0.12], n=8, tile=TILES["stem"],
                      cap_tile=TILES["plain"], subdiv=3)
        parts.append(prong)
    core = P("core", "core")
    kit.loft(core, sphere_rings(Vector((0, 0, CORE_Z)), CORE_R), TILES["core"], TILES["core"])
    parts.append(core)
    return parts


# ---------------------------------------------------------------- bones and actions

def bone_list():
    up = Vector((0, 1, 0))
    bones = [("body", Vector((0, 0, HIP_Z - 5)), Vector((0, 0, HIP_Z + 5)), None, up, False),
             ("lip", Vector((0, 0, 94.6)), Vector((0, 0, 104.6)), "body", up, False),
             ("core", Vector((0, 0, CORE_Z)), Vector((0, 0, CORE_Z + CORE_R)), "body", up, False)]
    for name, angle in LEGS:
        hip, foot, radial = leg_ends(angle)
        knee = knee_of(hip, foot, radial)
        z = plane_z(hip, foot, radial)
        bones.append(("leg_%s_upper" % name, hip, knee, "body", z, False))
        bones.append(("leg_%s_lower" % name, knee, foot, "leg_%s_upper" % name, z, True))
    return bones


def key_turners(arm, frame, t_work):
    """The inner ring and the core: t_work counts work cycles (1 per 6 s)."""
    lip = arm.pose.bones["lip"]
    lip.rotation_quaternion = Quaternion((0, 1, 0), 2 * math.pi / 16 * t_work)
    lip.keyframe_insert("rotation_quaternion", frame=frame)
    core = arm.pose.bones["core"]
    core.rotation_quaternion = Quaternion((0, 1, 0), 2 * math.pi * t_work)
    s = 1.0 + 0.1 * (0.5 - 0.5 * math.cos(2 * math.pi * t_work))
    core.scale = Vector((s, s, s))
    core.keyframe_insert("rotation_quaternion", frame=frame)
    core.keyframe_insert("scale", frame=frame)


def start_action(arm, name):
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.location = Vector()
        pb.rotation_quaternion = Quaternion()
        pb.scale = Vector((1, 1, 1))
    return act


def foot_at(rest, phase, forward):
    """A foot's place at a point of the walk: lifted and carried forward in its quarter of the cycle, sliding back
    the rest of the time. phase 0 is the start of its lift."""
    p = phase % 1.0
    if p < 0.25:
        q = p / 0.25
        s = q * q * (3 - 2 * q)
        return rest + forward * (-STRIDE / 2 + STRIDE * s) + Vector((0, 0, LIFT * math.sin(math.pi * q)))
    q = (p - 0.25) / 0.75
    return rest + forward * (STRIDE / 2 - STRIDE * q)


def key_walk(arm):
    act = start_action(arm, "walk")
    rest_body = arm.data.bones["body"].matrix_local.copy()
    forward = Vector((0, 1, 0))
    for frame in range(0, WALK + 1, 2):
        t = frame / WALK
        # the body leans a little away from the leg in the air and dips as each foot lands
        lean = Vector()
        for k, name in enumerate(STEP_ORDER):
            p = (t - k / 4) % 1.0
            if p < 0.25:
                _, _, radial = leg_ends(dict(LEGS)[name])
                lean -= radial * 1.5 * math.sin(math.pi * p / 0.25)
        dip = -0.6 * (0.5 - 0.5 * math.cos(8 * math.pi * t))
        mb = rest_body.copy()
        mb.translation = mb.translation + lean + Vector((0, 0, dip))
        arm.pose.bones["body"].matrix = mb
        bpy.context.view_layer.update()
        offset = lean + Vector((0, 0, dip))
        for k, name in enumerate(STEP_ORDER):
            hip0, foot0, radial = leg_ends(dict(LEGS)[name])
            hip = hip0 + offset
            foot = foot_at(foot0, t - k / 4, forward)
            knee = knee_of(hip, foot, radial)
            z = plane_z(hip, foot, radial)
            arm.pose.bones["leg_%s_upper" % name].matrix = kit.bone_matrix(hip, knee - hip, z)
            bpy.context.view_layer.update()
            arm.pose.bones["leg_%s_lower" % name].matrix = kit.bone_matrix(knee, foot - knee, z)
            bpy.context.view_layer.update()
        key_turners(arm, frame, 2 * t)
        for pb in arm.pose.bones:
            if pb.name.startswith("leg_") or pb.name == "body":
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                pb.keyframe_insert("location", frame=frame)
    return act


def key_work(arm):
    act = start_action(arm, "work")
    for frame in range(0, WORK + 1, 2):
        t = frame / WORK
        key_turners(arm, frame, t)
        for pb in arm.pose.bones:
            if pb.name.startswith("leg_") or pb.name == "body":
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                pb.keyframe_insert("location", frame=frame)
        # the body breathes a hair so the action is never flat
        body = arm.pose.bones["body"]
        body.location = Vector((0, 0.05 * math.sin(2 * math.pi * t), 0))
        body.keyframe_insert("location", frame=frame)
    return act


def make_actions(arm):
    arm.animation_data_create()
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    work = key_work(arm)
    walk = key_walk(arm)
    bpy.ops.object.mode_set(mode="OBJECT")
    for act in (work, walk):
        for fc in act.fcurves:
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"
        kit.stack_action(arm, act)
    return work, walk


# ---------------------------------------------------------------- painting

IVORY = np.array([0.88, 0.85, 0.78])
TEAL = np.array([0.45, 0.98, 0.92])


def ceramic(S, T, rng, cells=(6, 6)):
    h, w = S.shape
    n = kit.vnoise(h, w, cells[0], cells[1], rng)
    return IVORY * (0.95 + 0.06 * n)[..., None]


def engraved(rgb, mask, depth=0.72):
    return np.where(mask[..., None], rgb * depth, rgb)


def lit(rgb, glow, mask):
    rgb = np.where(mask[..., None], TEAL, rgb)
    glow = np.where(mask[..., None], TEAL * 0.95, glow)
    return rgb, glow


def p_plate(S, T, rng):
    """S round the profile (0 at the outer edge, over the top to the inner edge, then the underside back out), T
    round the halo."""
    rgb = ceramic(S, T, rng, (24, 6))
    glow = np.zeros(S.shape + (3,))
    seams = np.abs(((T * 16) % 1) - 0.5) > 0.494
    rgb = engraved(rgb, seams & (S < 0.6))
    rgb = engraved(rgb, np.abs(S - 0.15) < 0.004)
    rgb = engraved(rgb, np.abs(S - 0.42) < 0.004)
    # slits of light: short dashes just inside the outer edge, between the seams, and along the inner rim
    dash = (np.abs(((T * 16) % 1) - 0.5) < 0.06)
    rgb, glow = lit(rgb, glow, dash & (np.abs(S - 0.09) < 0.012))
    rgb, glow = lit(rgb, glow, (np.abs(((T * 48) % 1) - 0.5) < 0.18) & (np.abs(S - 0.5) < 0.008))
    # the underside a little warmer with dust
    under = np.clip((S - 0.62) * 4, 0, 1)
    rgb = rgb * (1 - 0.12 * under)[..., None] + np.array([0.78, 0.66, 0.5]) * (0.12 * under)[..., None]
    return rgb, glow


def p_lip(S, T, rng):
    rgb = ceramic(S, T, rng, (24, 4))
    glow = np.zeros(S.shape + (3,))
    rgb, glow = lit(rgb, glow, (np.abs(S - 0.55) < 0.025) & (np.abs(((T * 64) % 1) - 0.5) < 0.38))
    rgb = engraved(rgb, np.abs(((T * 16) % 1) - 0.5) > 0.49)
    return rgb, glow


def p_leg(S, T, rng):
    """S round the leg, T down it (0 at the halo, 1 at the point)."""
    rgb = ceramic(S, T, rng, (12, 4))
    glow = np.zeros(S.shape + (3,))
    for line in (0.25, 0.75):
        rgb = engraved(rgb, (np.abs(S - line) < 0.006) & (T > 0.05))
    rgb, glow = lit(rgb, glow, (np.abs(S - 0.25) < 0.012) & (T > 0.12) & (T < 0.24))
    rgb, glow = lit(rgb, glow, (np.abs(S - 0.75) < 0.012) & (T > 0.12) & (T < 0.24))
    rgb = engraved(rgb, np.abs(T - 0.06) < 0.004)
    sand = np.array([0.80, 0.64, 0.42])
    dust = np.clip((T - 0.78) * 4.5, 0, 1) ** 1.5
    rgb = rgb * (1 - 0.7 * dust)[..., None] + sand * (0.7 * dust)[..., None]
    return rgb, glow


def p_stem(S, T, rng):
    """S round the stem, T along it. Two lines of rising light, beaded so they read as streaming grains."""
    rgb = ceramic(S, T, rng, (16, 4))
    glow = np.zeros(S.shape + (3,))
    for line in (0.0, 0.5, 1.0):
        band = np.abs(S - line) < 0.07
        beads = (((T * 60) % 1) < 0.6) | (np.abs(S - line) < 0.03)
        rgb, glow = lit(rgb, glow, band & beads)
    return rgb, glow


def p_core(S, T, rng):
    h, w = S.shape
    n = kit.vnoise(h, w, 6, 6, rng)
    rgb = np.array([0.55, 1.0, 0.95]) * (0.85 + 0.2 * n)[..., None]
    rgb = np.clip(rgb + (np.abs(T - 0.5) < 0.2)[..., None] * 0.15, 0, 1)
    return rgb, rgb * 0.95


def p_plain(S, T, rng):
    return ceramic(S, T, rng), None


PAINTERS = [("plate", p_plate), ("lip", p_lip), ("leg", p_leg), ("stem", p_stem), ("core", p_core),
            ("plain", p_plain)]


# ---------------------------------------------------------------- the build

def build():
    kit.clean_scene()
    rng = np.random.default_rng(21)
    random.seed(21)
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
    work, walk = make_actions(arm)
    bpy.context.scene.frame_start = 0
    bpy.context.scene.frame_end = WALK
    tris = kit.export(arm, whole, OUT_GLB, OUT_BLEND)
    co = [whole.matrix_world @ v.co for v in whole.data.vertices]
    lo = Vector((min(p.x for p in co), min(p.y for p in co), min(p.z for p in co)))
    hi = Vector((max(p.x for p in co), max(p.y for p in co), max(p.z for p in co)))
    print("BUILT harvester: %d parts, %d triangles, %d parts inside out; size x %.1f..%.1f, y %.1f..%.1f, "
          "z %.1f..%.1f" % (len(report), tris, len(bad), lo.x, hi.x, lo.y, hi.y, lo.z, hi.z))
    return arm, work, walk


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    arm, work, walk = build()
    if argv:
        # scale references only in the pictures: a person 1.8 m tall and a worm's body 6 m across, 60 m long
        person = bpy.data.objects.new("person", bpy.data.meshes.new("person"))
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(0.5, 0.4, 1.8), verts=bm.verts)
        bmesh.ops.translate(bm, vec=(10, 30, 0.9), verts=bm.verts)
        bm.to_mesh(person.data)
        bpy.context.scene.collection.objects.link(person)
        worm = bpy.data.objects.new("worm_ref", bpy.data.meshes.new("worm_ref"))
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=3, radius2=3, depth=60)
        bmesh.ops.rotate(bm, cent=(0, 0, 0), matrix=Matrix.Rotation(math.pi / 2, 3, "X"), verts=bm.verts)
        bmesh.ops.translate(bm, vec=(40, 0, 1.5), verts=bm.verts)
        bm.to_mesh(worm.data)
        bpy.context.scene.collection.objects.link(worm)
        mid = (0, 0, 50)
        views = [("front", (0, 600, 50), mid, 200), ("back", (0, -600, 50), mid, 200),
                 ("side", (600, 0, 50), mid, 200), ("top", (0, 0.01, 600), (0, 0, 0), 200),
                 ("three_quarter", (300, 380, 160), mid, 210), ("low", (60, 150, 4), (0, 0, 70), 230)]
        kit.pictures(argv[0], "harvester_walk", arm, walk, views[:4] + views[4:5], [0, 90])
        kit.pictures(argv[0], "harvester_work", arm, work, views[4:], [0])
