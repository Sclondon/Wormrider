"""RETIRED 2026-12-20 (the user: "Why do they look lowtech instead of weird dune scifi?"); kept for reference, writes art/*_v1 files only.

Builds Wormrider's flapping-wing kite: one pair of broad ribbed canvas wings on a bamboo frame, a striped fan tail,
a crank wheel on the spine, and an open wicker basket with a small engine slung underneath. From the concept
`conceptArt/ornithopter_kite.jpg` (2026-12-20).

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_ornithopter.py
    blender -b --factory-startup --python tools/build_ornithopter.py -- <folder>     # and pictures from four sides

Writes models/ornithopter.glb and the editable art/ornithopter.blend (atlas art/ornithopter_colour.png).

Size (metres; Godot axes after export: y up, its nose facing -Z): about 22 from wing tip to wing tip, 13 from the nose
of the spine to the end of the tail, 4.5 from the basket's floor to the crank wheel. The origin is on the spine,
between the wing roots; the basket hangs 2.3 to 3.4 below it (a seated pilot's hips go about 2.9 below the origin,
0.5 in front of it).

Bones: `body` (frame, basket, engine), `wing_L` / `wing_R` (inner wing) and `wing_L_tip` / `wing_R_tip` (outer
wing), `tail`. One action, `flap` (1.2 s, looping): the wings beat 30 degrees up and down at the root, the outer wing
lagging behind the inner, the frame rising a little on each downstroke and the tail nodding.

One material, one painted atlas (numpy). Claude's design after the concept: a desert kite on one pair of bird- or
bat-like wings, not any book's or film's aircraft. Name to come (the user's call).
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

OUT_GLB = os.path.join(ROOT, "art", "ornithopter_v1.glb")
OUT_BLEND = os.path.join(ROOT, "art", "ornithopter_v1.blend")
PIC_COLOUR = os.path.join(ROOT, "art", "ornithopter_v1_colour.png")

ROOT_X = 0.9            # where a wing meets the frame
TIP_X = 10.6
ELBOW_X = 5.4           # where the inner and outer wing bones meet
RIBS = (0.0, 0.22, 0.44, 0.66, 0.86)
SPINE_FRONT = 3.4
SPINE_BACK = -6.6
TAIL_LEN = 3.6
BASKET_Y = 0.5
BASKET_TOP = -2.3
BASKET_BOT = -3.4
CYCLE = 36              # frames at 30 fps: 1.2 s
FLAP = math.radians(30)
TIP_FLAP = math.radians(18)

T = kit.Tile
TILES = {
    "wing": T(0, 0, 2, 2),
    "tail": T(2, 0),
    "bamboo": T(3, 0),
    "wicker": T(2, 1),
    "iron": T(3, 1),
    "brass": T(0, 2),
}


# ---------------------------------------------------------------- shape

def leading(s):
    """The leading edge of the right wing at span fraction s."""
    return Vector((ROOT_X + (TIP_X - ROOT_X) * s, 1.1 - 0.9 * s * s, 0.12 + 0.35 * s))


def chord(s):
    return 3.6 * (1 - s) ** 0.55 + 0.35


def trailing(s):
    """The trailing edge, scalloped in between the ribs like a bat's wing."""
    le = leading(s)
    scallop = 0.0
    for a, b in zip(RIBS, list(RIBS[1:]) + [1.0]):
        if a <= s <= b:
            f = (s - a) / (b - a)
            scallop = 0.45 * math.sin(math.pi * f) * (0.6 + 0.4 * (1 - s))
    return Vector((le.x - 0.25 * s, le.y - chord(s) + scallop, le.z - 0.12))


def membrane(part, edge_a, edge_b, ns, nc, tile, thick=0.05, mirror=1):
    """A thin closed sheet between two edges (functions of 0..1): top grid, bottom grid and a rim. UV: s along
    the edges, t from edge_b (0) to edge_a (1)."""
    bm, uvl = part.bm, part.uv
    top = []
    bot = []
    for i in range(ns + 1):
        s = i / ns
        a, b = edge_a(s), edge_b(s)
        rt, rb = [], []
        for j in range(nc + 1):
            t = j / nc
            p = b.lerp(a, t)
            p = Vector((p.x * mirror, p.y, p.z))
            rt.append(bm.verts.new(p))
            rb.append(bm.verts.new(p - Vector((0, 0, thick))))
        top.append(rt)
        bot.append(rb)

    def quad(vs, uvs):
        f = bm.faces.new(vs)
        for loop, uv in zip(f.loops, uvs):
            loop[uvl].uv = tile.uv(*uv)

    for i in range(ns):
        for j in range(nc):
            uvs = [(i / ns, j / nc), ((i + 1) / ns, j / nc), ((i + 1) / ns, (j + 1) / nc), (i / ns, (j + 1) / nc)]
            quad([top[i][j], top[i + 1][j], top[i + 1][j + 1], top[i][j + 1]], uvs)
            quad([bot[i][j + 1], bot[i + 1][j + 1], bot[i + 1][j], bot[i][j]], list(reversed(uvs)))
    # the rim, round all four sides
    rim = [(i, 0) for i in range(ns)] + [(ns, j) for j in range(nc)] + \
          [(i, nc) for i in range(ns, 0, -1)] + [(0, j) for j in range(nc, 0, -1)]
    for k, (i, j) in enumerate(rim):
        i2, j2 = rim[(k + 1) % len(rim)]
        uvs = [(i / ns, j / nc), (i2 / ns, j2 / nc), (i2 / ns, j2 / nc), (i / ns, j / nc)]
        quad([top[i][j], top[i2][j2], bot[i2][j2], bot[i][j]], uvs)


def wing_weights(side):
    tag = "R" if side > 0 else "L"

    def fn(co):
        x = abs(co.x)
        f = min(max((x - (ELBOW_X - 0.8)) / 1.6, 0.0), 1.0)
        return {"wing_%s" % tag: 1 - f, "wing_%s_tip" % tag: f}
    return fn


def build_parts():
    P = kit.Part
    parts = []
    # the frame: three bamboo poles along the spine, two cross poles at the wing roots
    for x, z in ((0.0, 0.28), (-0.42, 0.0), (0.42, 0.0)):
        p = P("spine_%d" % int(x * 10), "body")
        kit.cylinder(p, Vector((x, SPINE_FRONT, z)), Vector((x, SPINE_BACK, z)), 0.1, 0.08, n=6,
                     tile=TILES["bamboo"])
        parts.append(p)
    for y in (1.0, -1.6):
        p = P("cross_%d" % int(y * 10), "body")
        kit.cylinder(p, Vector((-0.95, y, 0.12)), Vector((0.95, y, 0.12)), 0.09, n=6, tile=TILES["bamboo"])
        parts.append(p)
    # the crank wheel on a post
    post = P("crank_post", "body")
    kit.cylinder(post, Vector((0, -0.3, 0.3)), Vector((0, -0.3, 1.0)), 0.08, n=6, tile=TILES["iron"])
    parts.append(post)
    wheel = P("crank_wheel", "body")
    kit.cylinder(wheel, Vector((-0.08, -0.3, 1.0)), Vector((0.08, -0.3, 1.0)), 0.7, n=14, tile=TILES["brass"],
                 cap_tile=TILES["brass"])
    parts.append(wheel)

    # the wings
    for side in (1, -1):
        tag = "R" if side > 0 else "L"
        w = P("wing_" + tag)
        membrane(w, leading, trailing, 14, 3, TILES["wing"], mirror=side)
        w.weights = wing_weights(side)
        parts.append(w)

        def mir(v):
            return Vector((v.x * side, v.y, v.z))
        spar = P("spar_" + tag)
        pts = [mir(leading(s)) for s in (0.0, 0.25, 0.5, 0.75, 1.0)]
        pts.append(mir(leading(1.0) + Vector((0.7, -0.15, 0.08))))
        kit.tube_path(spar, pts, [0.13, 0.12, 0.1, 0.09, 0.07, 0.05], n=6, tile=TILES["bamboo"], subdiv=2)
        spar.weights = wing_weights(side)
        parts.append(spar)
        for k, s in enumerate(RIBS[1:]):
            rib = P("rib_%s_%d" % (tag, k))
            a = mir(leading(s) + Vector((0, -0.05, 0.07)))
            b = mir(trailing(s) + Vector((0, 0.05, 0.07)))
            kit.cylinder(rib, a, b, 0.06, 0.045, n=5, tile=TILES["bamboo"])
            rib.weights = wing_weights(side)
            parts.append(rib)
        # the root rib
        rib = P("rib_%s_root" % tag)
        kit.cylinder(rib, mir(leading(0.0) + Vector((0, 0, 0.07))), mir(trailing(0.0) + Vector((0, 0, 0.07))),
                     0.08, n=5, tile=TILES["bamboo"])
        rib.bone = "wing_" + tag
        parts.append(rib)

    # the tail fan, tipped up a little
    tilt = Matrix.Rotation(math.radians(10), 3, "X")
    root = Vector((0, SPINE_BACK + 0.3, 0.15))
    spread = math.radians(42)

    def fan_edge(r):
        def edge(s):
            a = -spread + 2 * spread * s
            d = Vector((math.sin(a), -math.cos(a), 0))
            rr = r
            if r > 0.5:       # scalloped outer edge between the five ribs
                rr = r * (1 - 0.12 * abs(math.sin(math.pi * 4 * s)))
            return root + tilt @ (d * TAIL_LEN * rr)
        return edge
    tail = P("tail_fan", "tail")
    membrane(tail, fan_edge(1.0), fan_edge(0.12), 12, 2, TILES["tail"], thick=0.04)
    parts.append(tail)
    for k in range(5):
        s = k / 4
        rib = P("tail_rib_%d" % k, "tail")
        kit.cylinder(rib, fan_edge(0.05)(s) + Vector((0, 0, 0.06)), fan_edge(1.05)(s) + Vector((0, 0, 0.06)),
                     0.05, 0.035, n=5, tile=TILES["bamboo"])
        parts.append(rib)

    # the basket: an open wicker tub (outer wall, rim, inner wall, floor)
    basket = P("basket", "body")
    c = Vector((0, BASKET_Y, 0))

    def rect(hx, hy, z):
        return [Vector((c.x + sx * hx, c.y + sy * hy, z)) for sx, sy in
                ((-1, -1), (-0.0001, -1.08), (1, -1), (1.04, 0), (1, 1), (0, 1.08), (-1, 1), (-1.04, 0))]
    kit.loft(basket, [rect(0.62, 0.92, BASKET_BOT), rect(0.78, 1.08, BASKET_TOP), rect(0.68, 0.98, BASKET_TOP),
                      rect(0.55, 0.84, BASKET_BOT + 0.14)], TILES["wicker"], TILES["wicker"])
    parts.append(basket)
    # the engine behind it, and its exhaust
    eng = P("engine", "body")
    kit.box(eng, Vector((-0.42, BASKET_Y - 1.9, BASKET_BOT + 0.3)), Vector((0.42, BASKET_Y - 1.05, BASKET_TOP + 0.35)),
            TILES["iron"], TILES["brass"], taper=0.85)
    parts.append(eng)
    ex = P("exhaust", "body")
    kit.tube_path(ex, [Vector((0.25, BASKET_Y - 1.5, BASKET_TOP + 0.3)), Vector((0.3, BASKET_Y - 1.6, BASKET_TOP + 0.9)),
                       Vector((0.3, BASKET_Y - 2.0, BASKET_TOP + 1.2))], [0.1, 0.1, 0.13], n=6, tile=TILES["iron"],
                  subdiv=2)
    parts.append(ex)
    # struts from the basket's corners up to the frame
    for sx in (-1, 1):
        for sy, ty in ((1, 1.0), (-1, -1.6)):
            s = P("strut_%d_%d" % (sx, sy), "body")
            kit.cylinder(s, Vector((sx * 0.72, BASKET_Y + sy * 1.0, BASKET_TOP + 0.05)),
                         Vector((sx * 0.42, ty, 0.0)), 0.06, n=5, tile=TILES["bamboo"])
            parts.append(s)
    return parts


# ---------------------------------------------------------------- bones and the flap

def bone_list():
    z = Vector((0, 0, 1))
    bones = [("body", Vector((0, -1.0, 0)), Vector((0, 1.0, 0)), None, z, False)]
    for side, tag in ((1, "R"), (-1, "L")):
        root = Vector((side * ROOT_X, 0.0, 0.12))
        elbow = Vector((side * ELBOW_X, 0.0, 0.12 + 0.35 * (ELBOW_X - ROOT_X) / (TIP_X - ROOT_X)))
        tip = Vector((side * TIP_X, 0.0, 0.47))
        bones.append(("wing_" + tag, root, elbow, "body", z, False))
        bones.append(("wing_%s_tip" % tag, elbow, tip, "wing_" + tag, z, True))
    bones.append(("tail", Vector((0, SPINE_BACK + 0.3, 0.15)), Vector((0, SPINE_BACK - 2.0, 0.15)), "body", z, False))
    return bones


def key_flap(arm):
    arm.animation_data_create()
    act = bpy.data.actions.new("flap")
    arm.animation_data.action = act
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    fwd = Vector((0, 1, 0))
    side_axis = Vector((1, 0, 0))
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"

    def turn(pb, world_axis, angle):
        rest = pb.bone.matrix_local.to_3x3()
        if pb.parent is not None:
            # a child's turn is in its parent's frame of rest: the same world axis, seen from the bone itself
            pass
        local = rest.inverted() @ world_axis
        return Quaternion(local, angle)

    for frame in range(0, CYCLE + 1):
        t = frame / CYCLE
        root_a = FLAP * math.cos(2 * math.pi * t)
        tip_a = TIP_FLAP * math.cos(2 * math.pi * t - 0.9)
        for side, tag in ((1, "R"), (-1, "L")):
            # tip up for the right wing is a turn about +Y by a negative angle; mirrored for the left
            pb = arm.pose.bones["wing_" + tag]
            pb.rotation_quaternion = turn(pb, fwd, -side * root_a)
            pb.keyframe_insert("rotation_quaternion", frame=frame)
            pb = arm.pose.bones["wing_%s_tip" % tag]
            pb.rotation_quaternion = turn(pb, fwd, -side * tip_a)
            pb.keyframe_insert("rotation_quaternion", frame=frame)
        body = arm.pose.bones["body"]
        # the frame rises on the downstroke (wings going down: root_a falling), the tail nods with it
        lift = 0.18 * math.sin(2 * math.pi * t)
        body.location = Vector((0, 0, lift))      # body bone: Y forward, Z up, so local z is up
        body.keyframe_insert("location", frame=frame)
        body.keyframe_insert("rotation_quaternion", frame=frame)
        tail = arm.pose.bones["tail"]
        tail.rotation_quaternion = turn(tail, side_axis, math.radians(6) * math.sin(2 * math.pi * t + 0.6))
        tail.keyframe_insert("rotation_quaternion", frame=frame)
    bpy.ops.object.mode_set(mode="OBJECT")
    kit.stack_action(arm, act)
    bpy.context.scene.frame_start = 0
    bpy.context.scene.frame_end = CYCLE
    return act


# ---------------------------------------------------------------- painting

def p_wing(S, T, rng):
    h, w = S.shape
    cream = np.array([0.93, 0.86, 0.70])
    saffron = np.array([0.93, 0.70, 0.36])
    rust = np.array([0.74, 0.36, 0.20])
    # panels between the ribs, every other one saffron
    edges = np.array(list(RIBS) + [1.0])
    panel = np.searchsorted(edges, S, side="right") - 1
    rgb = np.where((panel % 2 == 1)[..., None], saffron, cream)
    # a rust zigzag band along the span near the leading edge, a thin one near the trailing edge
    zz = 0.035 * np.abs(((S * 40) % 1) - 0.5) * 2
    band = (T > 0.74 + zz) & (T < 0.82 + zz)
    rgb = np.where(band[..., None], rust, rgb)
    edge_band = (T > 0.86 + zz * 0.5) & (T < 0.88 + zz * 0.5)
    rgb = np.where(edge_band[..., None], rust, rgb)
    lo_band = (T > 0.14 + zz) & (T < 0.19 + zz)
    rgb = np.where((lo_band & (S < 0.66))[..., None], rust * 1.1, rgb)
    # the painted sun: a disc and rays, drawn as an ellipse in UV so it is round on the wing
    for cs, ct in ((0.55, 0.45),):
        dx = (S - cs) / 0.085
        dy = (T - ct) / 0.30
        r = np.sqrt(dx * dx + dy * dy)
        ang = np.arctan2(dy, dx)
        disc = (r < 0.42) & (r > 0.3)
        core = r <= 0.18
        rays = (r > 0.55) & (r < 0.95 - 0.35 * np.abs(((ang / (2 * math.pi) * 12) % 1) - 0.5) * 2) & \
               (np.abs(((ang / (2 * math.pi) * 12) % 1) - 0.5) < 0.22)
        rgb = np.where((disc | core | rays)[..., None], rust * 1.05, rgb)
    # patches with dark stitched borders
    for _ in range(9):
        x0, y0 = rng.random() * 0.9, rng.random() * 0.8
        pw, ph = 0.03 + rng.random() * 0.05, 0.1 + rng.random() * 0.15
        inside = (S > x0) & (S < x0 + pw) & (T > y0) & (T < y0 + ph)
        border = inside & ((S < x0 + 0.004) | (S > x0 + pw - 0.004) | (T < y0 + 0.012) | (T > y0 + ph - 0.012))
        tone = np.array([0.84, 0.78, 0.62]) if rng.random() < 0.5 else np.array([0.80, 0.58, 0.34])
        rgb = np.where(inside[..., None], tone, rgb)
        rgb = np.where(border[..., None], tone * 0.55, rgb)
    # sun-faded and dusty, darker toward the trailing edge
    rgb *= (0.86 + 0.14 * np.clip(T * 3, 0, 1))[..., None]
    rgb *= (1 - 0.14 * kit.vnoise(h, w, 8, 14, rng))[..., None]
    return rgb, None


def p_tail(S, T, rng):
    h, w = S.shape
    cream = np.array([0.93, 0.87, 0.72])
    rust = np.array([0.76, 0.38, 0.22])
    stripe = (((T * 5) % 1) > 0.55) | ((((S * 8) % 1) > 0.42) & (((S * 8) % 1) < 0.58))
    rgb = np.where(stripe[..., None], rust, cream)
    rgb *= (1 - 0.14 * kit.vnoise(h, w, 6, 6, rng))[..., None]
    return rgb, None


def p_bamboo(S, T, rng):
    h, w = S.shape
    tan = np.array([0.80, 0.66, 0.40])
    rgb = tan * (0.85 + 0.25 * kit.vnoise(h, w, 30, 3, rng))[..., None]
    node = np.abs(((T * 7) % 1) - 0.5) > 0.46
    rgb = np.where(node[..., None], rgb * 0.62, rgb)
    lash = (np.abs(((T * 7) % 1) - 0.5) > 0.36) & (np.abs(((T * 7) % 1) - 0.5) < 0.42)
    rope = np.array([0.55, 0.42, 0.28])
    rgb = np.where(lash[..., None], rope * (0.8 + 0.3 * (((S * 30) % 1) > 0.5))[..., None], rgb)
    return rgb, None


def p_wicker(S, T, rng):
    a = np.sin(S * 2 * math.pi * 24)
    b = np.sin(T * 2 * math.pi * 10)
    weave = np.where((a * b) > 0, 0.95, 0.72)
    base = np.array([0.66, 0.50, 0.30])
    rgb = base * weave[..., None]
    rim = T > 0.9
    rgb = np.where(rim[..., None], base * 0.8, rgb)
    return rgb, None


def p_iron(S, T, rng):
    h, w = S.shape
    iron = np.array([0.30, 0.27, 0.25])
    rgb = iron * (0.8 + 0.4 * kit.vnoise(h, w, 8, 8, rng))[..., None]
    band = np.abs(((T * 4) % 1) - 0.5) > 0.44
    rgb = np.where(band[..., None], np.array([0.72, 0.55, 0.28]), rgb)
    return rgb, None


def p_brass(S, T, rng):
    h, w = S.shape
    brass = np.array([0.80, 0.62, 0.30])
    rgb = brass * (0.8 + 0.3 * kit.vnoise(h, w, 6, 6, rng))[..., None]
    spokes = np.abs(((np.arctan2(T - 0.5, S - 0.5) / (2 * math.pi) * 6) % 1) - 0.5) < 0.08
    rgb = np.where(spokes[..., None], rgb * 0.6, rgb)
    return rgb, None


PAINTERS = [("wing", p_wing), ("tail", p_tail), ("bamboo", p_bamboo), ("wicker", p_wicker), ("iron", p_iron),
            ("brass", p_brass)]


# ---------------------------------------------------------------- the build

def build():
    kit.clean_scene()
    rng = np.random.default_rng(5)
    random.seed(5)
    colour, _ = kit.paint_atlas([(TILES[k], fn) for k, fn in PAINTERS], rng)
    os.makedirs(os.path.dirname(PIC_COLOUR), exist_ok=True)
    img = kit.to_image("ornithopter_colour", colour, PIC_COLOUR)
    mat = kit.make_material("ornithopter", img, None)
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
        bmesh.ops.scale(bm, vec=(0.45, 0.35, 1.0), verts=bm.verts)
        bmesh.ops.translate(bm, vec=(0, BASKET_Y + 0.2, BASKET_BOT + 0.6), verts=bm.verts)
        bm.to_mesh(person.data)
        bpy.context.scene.collection.objects.link(person)
        mid = (0, -1.5, -1)
        views = [("front", (0, 100, -1), mid, 25), ("back", (0, -100, -1), mid, 25),
                 ("side", (100, -1.5, -1), mid, 16), ("top", (0, -1.5, 100), (0, -1.5, 0), 25),
                 ("three_quarter", (40, 45, 25), mid, 25), ("below", (30, 40, -40), mid, 25)]
        kit.pictures(argv[0], "ornithopter", arm, act, views, [1, 19])
