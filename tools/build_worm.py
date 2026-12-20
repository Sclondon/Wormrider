"""Builds Wormrider's sand worm: one skinned mesh on a chain of spine bones, so the game bends it along the path its
head has taken, and a three-petal mouth that opens (the action `gape`, keyed here).

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_worm.py
    blender -b --factory-startup --python tools/build_worm.py -- <folder>     # and pictures from four sides, mouth open

Writes models/worm.glb and the editable art/worm.blend.

Shape (Godot axes after export: y up, the head at z = 0 facing -Z, the body running back to the tail at z = +60):
- The body: a tube 3 m in radius, 60 m long, of armour plates 1.8 m long, each widest at its back edge so it
  overlaps the next plate behind (rings that slide over one another as it bends); a wider collar at the head; the
  last 18 m taper to a blunt point. The front is a ring of lip round a throat that runs 4 m back.
- The mouth: three thick petals hinged on the collar, closed into a blunt nose, rows of teeth on their insides and
  two rings of teeth round the throat. The action `gape` (frames 1..25, one second) peels the petals back.
- Bones: `spine_00` (the head, at z = 0) to `spine_24` (the tail tip, at z = 60), 2.5 m apart, none parented to
  another, so the game sets each one's place straight in the skeleton's space; `lip_0`..`lip_2` children of
  `spine_00`, hinged where each petal meets the collar.
- Colour: one painted picture (made here with numpy, 512 x 2048) laid along the body: weathered ochre plates with
  dark creases, paler and dusted along the back, greyer underneath; the flesh of the mouth and throat and the teeth in
  bands at the end of the picture. A plain material uses it: no shader of the worm's own.

Claude's design (2026-12-20); the user asked only for "sand worm riding". Not any film's worm.
"""

import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT_GLB = os.path.join(ROOT, "models", "worm.glb")
OUT_BLEND = os.path.join(ROOT, "art", "worm.blend")
PICTURE = os.path.join(ROOT, "art", "worm_skin.png")

RADIUS = 3.0
COLLAR = 3.3
LENGTH = 60.0
PLATE = 1.8
TAPER_FROM = -42.0
AROUND = 32
BONE_GAP = 2.5
BONES = 25
THROAT_R = 2.15
THROAT_DEEP = 4.0
PETALS = 3
PETAL_LONG = 3.0
PETAL_THICK = 0.32
Y_TOP = PETAL_LONG          # Blender +Y is the head's way (Godot -Z)
Y_BOT = -LENGTH
BODY_V = 0.92               # the body's share of the picture along v; then flesh, then teeth
FLESH_V = (0.925, 0.955)
TEETH_V = (0.965, 0.995)
FRAMES = 25
OPEN = math.radians(80.0)

rng = random.Random(7)


def body_v(y):
    return (Y_TOP - y) / (Y_TOP - Y_BOT) * BODY_V


def base_radius(y):
    """The worm's radius before its plates, at y (Blender)."""
    if y > -2.4:
        k = min(1.0, (y + 2.4) / 2.4)
        return RADIUS + (COLLAR - RADIUS) * (k * k * (3 - 2 * k))
    if y > TAPER_FROM:
        return RADIUS
    t = (y - Y_BOT) / (TAPER_FROM - Y_BOT)      # 1 where the taper starts, 0 at the tip
    t = max(t, 0.0)
    return RADIUS * (0.12 + 0.88 * t ** 0.75) if t > 0.03 else RADIUS * 0.12 * (t / 0.03) ** 0.5


def plate_factor(s):
    """How wide a plate is at s (0 its front, 1 its back edge): widest at the back, overlapping the next."""
    return 0.955 + 0.06 * s ** 1.6


def profile():
    """(r, y, v) down the outside from the collar's front edge to the tail tip, then (r, y, v) of the rim and throat.
    Returns the list of points of the closed profile, from the throat floor's middle round to the tail tip."""
    outside = []
    y = 0.0
    k = 0
    while y > Y_BOT + 2.0:
        for s in (0.0, 0.15, 0.35, 0.55, 0.75, 0.9, 0.985):
            yy = -(k + s) * PLATE
            if yy < Y_BOT + 2.0:
                break
            fade = 1.0 if yy > TAPER_FROM else max(0.25, (yy - Y_BOT) / (TAPER_FROM - Y_BOT))
            f = 1.0 + (plate_factor(s) - 1.0) * fade
            outside.append((base_radius(yy) * f, yy, body_v(yy)))
        k += 1
        y = -k * PLATE
    # the blunt tip
    for t in (0.6, 0.35, 0.15):
        yy = Y_BOT + 2.0 * t
        outside.append((base_radius(yy), yy, body_v(yy)))
    tip = (0.0, Y_BOT, body_v(Y_BOT))
    # the front: rim over to the throat, the throat back to its floor
    f0, f1 = FLESH_V
    rim = [(COLLAR * 0.97, 0.12, f0), (COLLAR * 0.86, 0.22, f0 + 0.002), (THROAT_R * 1.12, 0.12, f0 + 0.004),
           (THROAT_R, -0.1, f0 + 0.006)]
    throat = []
    for i in range(1, 7):
        t = i / 6.0
        throat.append((THROAT_R * (1.0 - 0.25 * t), -0.1 - THROAT_DEEP * t, f0 + 0.006 + (f1 - f0 - 0.006) * t))
    floor_mid = (0.0, -0.1 - THROAT_DEEP, f1)
    # closed profile: floor middle -> throat (front-wards) -> rim -> outside -> tip
    points = [floor_mid] + list(reversed(throat)) + list(reversed(rim)) + outside + [tip]
    return points


def revolve(bm, uv, prof, weights_of):
    """A surface of revolution about Y from the profile (r, y, v); a point with r == 0 is a pole."""
    rings = []
    for (r, y, v) in prof:
        if r <= 1e-6:
            rings.append(("pole", bm.verts.new((0.0, y, 0.0)), v))
        else:
            ring = []
            for a in range(AROUND):
                phi = 2 * math.pi * a / AROUND
                ring.append(bm.verts.new((r * math.sin(phi), y, r * math.cos(phi))))
            rings.append(("ring", ring, v))
    faces = []
    for i in range(len(rings) - 1):
        ka, A, va = rings[i]
        kb, B, vb = rings[i + 1]
        for a in range(AROUND):
            b = (a + 1) % AROUND
            ua, ub = (a / AROUND + 0.5), ((a + 1) / AROUND + 0.5)
            corners = []
            if ka == "ring" and kb == "ring":
                corners = [(A[a], ua, va), (A[b], ub, va), (B[b], ub, vb), (B[a], ua, vb)]
            elif ka == "pole":
                corners = [(A, (ua + ub) / 2, va), (B[b], ub, vb), (B[a], ua, vb)]
            else:
                corners = [(A[a], ua, va), (A[b], ub, va), (B, (ua + ub) / 2, vb)]
            f = bm.faces.new([c[0] for c in corners])
            for loop, c in zip(f.loops, corners):
                shift = 1.0 if min(cc[1] for cc in corners) >= 1.0 - 1e-9 else 0.0
                loop[uv].uv = (c[1] - shift, c[2])
            faces.append(f)
    return faces


def inside_out(bm):
    """How many of a closed solid's faces face inwards: a line out of a face, the way it faces, must leave the skin
    an even number of times (after GameCommon's cutthroat trout)."""
    cut = bm.copy()
    bmesh.ops.triangulate(cut, faces=cut.faces)
    cut.normal_update()
    tree = BVHTree.FromBMesh(cut)
    wrong = 0
    counted = 0
    for f in cut.faces:
        if f.calc_area() > 1e-9:
            counted += 1
            at = f.calc_center_median() + f.normal * 1e-4
            hits = 0
            while hits < 40:
                hit = tree.ray_cast(at, f.normal)
                if hit[0] is None:
                    break
                hits += 1
                at = hit[0] + f.normal * 1e-4
            if hits % 2:
                wrong += 1
    cut.free()
    return wrong, counted


def petal(bm, uv, k):
    """A thick petal of the mouth: centre angle 120 k degrees, closed into the nose. Returns its new faces."""
    centre = 2 * math.pi * k / PETALS
    half = math.pi / PETALS * 0.985
    ns, na = 10, 10
    def outer(s):
        a = s * math.pi / 2
        return COLLAR * 0.99 * math.cos(a) ** 0.8 + 0.12 * s, PETAL_LONG * math.sin(a) + 0.02
    def inner(s):
        r, y = outer(s)
        return max(r - PETAL_THICK * (1.0 - 0.5 * s), 0.08), y - PETAL_THICK * (0.4 + 0.6 * s)
    grid_o, grid_i = [], []
    for i in range(ns + 1):
        s = 0.03 + 0.95 * i / ns
        ro, yo = outer(s)
        ri, yi = inner(s)
        row_o, row_i = [], []
        for j in range(na + 1):
            phi = centre - half + 2 * half * j / na
            row_o.append(bm.verts.new((ro * math.sin(phi), yo, ro * math.cos(phi))))
            row_i.append(bm.verts.new((ri * math.sin(phi), yi, ri * math.cos(phi))))
        grid_o.append(row_o)
        grid_i.append(row_i)
    faces = []
    f0, f1 = FLESH_V
    def put(vs, uvs):
        f = bm.faces.new(vs)
        for loop, c in zip(f.loops, uvs):
            loop[uv].uv = c
        faces.append(f)
    for i in range(ns):
        for j in range(na):
            yo0 = grid_o[i][j].co.y
            yo1 = grid_o[i + 1][j].co.y
            u0 = 0.5 + (j / na - 0.5) * 0.3
            u1 = 0.5 + ((j + 1) / na - 0.5) * 0.3
            put([grid_o[i][j], grid_o[i][j + 1], grid_o[i + 1][j + 1], grid_o[i + 1][j]],
                [(u0, body_v(yo0)), (u1, body_v(yo0)), (u1, body_v(yo1)), (u0, body_v(yo1))])
            vi0 = f0 + (f1 - f0) * 0.15 * i / ns
            vi1 = f0 + (f1 - f0) * 0.15 * (i + 1) / ns
            put([grid_i[i][j], grid_i[i + 1][j], grid_i[i + 1][j + 1], grid_i[i][j + 1]],
                [(u0, vi0), (u0, vi1), (u1, vi1), (u1, vi0)])
    edge_v = f0 + 0.002
    for i in range(ns):          # the two sides
        for j, flip in ((0, False), (na, True)):
            vs = [grid_o[i][j], grid_o[i + 1][j], grid_i[i + 1][j], grid_i[i][j]]
            put(list(reversed(vs)) if flip else vs, [(0.2, edge_v)] * 4)
    for j in range(na):          # the base and the tip
        for i, flip in ((0, False), (ns, True)):
            vs = [grid_o[i][j + 1], grid_o[i][j], grid_i[i][j], grid_i[i][j + 1]]
            put(list(reversed(vs)) if flip else vs, [(0.2, edge_v)] * 4)
    return faces, grid_i, (outer, inner, centre, half)


def cone(bm, uv, base, direction, radius, length, sides=6):
    """A tooth: a closed cone from `base` along `direction`."""
    d = direction.normalized()
    side = d.orthogonal().normalized()
    other = d.cross(side)
    ring = []
    for a in range(sides):
        t = 2 * math.pi * a / sides
        ring.append(bm.verts.new(base + (side * math.cos(t) + other * math.sin(t)) * radius - d * radius * 0.5))
    tip = bm.verts.new(base + d * length)
    t0, t1 = TEETH_V
    faces = []
    for a in range(sides):
        b = (a + 1) % sides
        f = bm.faces.new([ring[a], ring[b], tip])
        for loop, vv in zip(f.loops, (t0, t0, t1)):
            loop[uv].uv = (0.1 + 0.8 * a / sides, vv)
        faces.append(f)
    f = bm.faces.new(list(reversed(ring)))
    for loop in f.loops:
        loop[uv].uv = (0.5, t0)
    faces.append(f)
    return faces


def make_bones():
    arm_data = bpy.data.armatures.new("worm_rig")
    arm = bpy.data.objects.new("worm_rig", arm_data)
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for i in range(BONES):
        b = arm_data.edit_bones.new("spine_%02d" % i)
        b.head = (0.0, -BONE_GAP * i, 0.0)
        b.tail = (0.0, -BONE_GAP * i + 1.0, 0.0)
        b.roll = 0.0
    head = arm_data.edit_bones["spine_00"]
    for k in range(PETALS):
        phi = 2 * math.pi * k / PETALS
        b = arm_data.edit_bones.new("lip_%d" % k)
        b.head = (COLLAR * math.sin(phi), 0.02, COLLAR * math.cos(phi))
        b.tail = (COLLAR * math.sin(phi), 1.02, COLLAR * math.cos(phi))
        b.parent = head
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def spine_weights(y):
    t = min(max(-y / BONE_GAP, 0.0), BONES - 1.0)
    i = int(math.floor(t))
    f = t - i
    if i >= BONES - 1:
        return {BONES - 1: 1.0}
    return {i: 1.0 - f, i + 1: f}


def paint_skin():
    W, H = 512, 2048
    v = (np.arange(H) + 0.5) / H
    u = (np.arange(W) + 0.5) / W
    U, V = np.meshgrid(u, v)
    img = np.zeros((H, W, 3), dtype=np.float32)
    nr = np.random.default_rng(11)

    def noise(cells_u, cells_v, seed):
        g = np.random.default_rng(seed).random((cells_v + 1, cells_u + 1)).astype(np.float32)
        g[:, -1] = g[:, 0]
        x = U * cells_u
        y = V * cells_v
        x0 = np.floor(x).astype(int)
        y0 = np.floor(y).astype(int)
        x0 = np.clip(x0, 0, cells_u - 1)
        y0 = np.clip(y0, 0, cells_v - 1)
        fx = x - x0
        fy = y - y0
        fx = fx * fx * (3 - 2 * fx)
        fy = fy * fy * (3 - 2 * fy)
        a = g[y0, x0] * (1 - fx) + g[y0, x0 + 1] * fx
        b = g[y0 + 1, x0] * (1 - fx) + g[y0 + 1, x0 + 1] * fx
        return a * (1 - fy) + b * fy

    # -- the body: y from v
    y = Y_TOP - V / BODY_V * (Y_TOP - Y_BOT)
    plate_pos = np.where(y < 0, (-y) / PLATE, y / PETAL_LONG)
    plate_idx = np.floor(plate_pos).astype(int)
    s = plate_pos - plate_idx
    phi = (U - 0.5) * 2 * math.pi           # 0 along the top of the back
    up = np.cos(phi)                         # 1 on top, -1 underneath
    base = np.array([0.60, 0.45, 0.30], dtype=np.float32)
    belly = np.array([0.40, 0.35, 0.30], dtype=np.float32)
    crease = np.array([0.3, 0.21, 0.14], dtype=np.float32)
    dust = np.array([0.80, 0.68, 0.50], dtype=np.float32)
    tints = np.repeat(np.random.default_rng(3).uniform(0.86, 1.1, size=(200, 1)), 3, axis=1).astype(np.float32)
    tint = tints[np.clip(plate_idx, 0, 199)]
    k = np.clip((up + 0.35) / 1.0, 0, 1)[..., None]
    col = belly * (1 - k) + base * k
    col = col * tint
    mott = noise(24, 400, 5)[..., None]
    col = col * (0.82 + 0.36 * mott)
    fine = noise(96, 1600, 6)[..., None]
    col = col * (0.9 + 0.2 * fine)
    # wrinkles across each plate, most near its front where it bunches under the plate ahead
    wr = 0.5 + 0.5 * np.sin(s * 2 * math.pi * 9 + noise(30, 300, 8) * 3.0)
    wr_amt = (0.10 + 0.12 * (1 - s))[..., None]
    col = col * (1 - wr_amt * wr[..., None])
    # cracks along: thin dark lines where a stretched noise crosses a level
    cr = noise(60, 120, 9)
    crack = np.clip(1 - np.abs(cr - 0.5) * 40, 0, 1) * (noise(20, 200, 10) > 0.5)
    col = col * (1 - 0.45 * crack[..., None])
    # creases: the step at each plate's back edge, and the front tucked under the plate ahead
    shade = np.clip((s - 0.965) / 0.035, 0, 1) ** 1.5 * 0.8 + np.clip((0.035 - s) / 0.035, 0, 1) ** 1.2 * 0.6
    shade = np.clip(shade, 0, 1)[..., None]
    col = col * (1 - shade) + crease * shade
    # sand along the back: settled in the creases and in patches on top
    sand_k = (np.clip(up - 0.3, 0, 1) * (0.35 + 0.65 * noise(40, 500, 12)) * (0.5 + 0.5 * np.clip((s - 0.6) / 0.4, 0, 1)))
    sand_k = np.clip(sand_k * 0.9, 0, 0.7)[..., None]
    col = col * (1 - sand_k) + dust * sand_k
    # the nose (petals' outsides) a little darker and weathered
    nose = (y > 0)[..., None]
    col = np.where(nose, col * 0.85, col)
    img[:] = col
    # -- the flesh of the mouth and throat: deep red-brown, darkening down the throat, with ridges
    f0, f1 = FLESH_V
    fl = (V >= f0 - 0.004) & (V < f1 + 0.004)
    t = np.clip((V - f0) / (f1 - f0), 0, 1)
    flesh = np.stack([0.55 - 0.45 * t, 0.22 - 0.2 * t, 0.2 - 0.17 * t], axis=-1)
    ridge = 0.75 + 0.25 * np.sin(U * 2 * math.pi * 24)[..., None]
    img[fl] = (flesh * ridge * (0.85 + 0.3 * noise(48, 800, 14)[..., None]))[fl]
    # -- teeth: ivory, browned at the root
    t0, t1 = TEETH_V
    th = (V >= t0 - 0.004)
    tt = np.clip((V - t0) / (t1 - t0), 0, 1)[..., None]
    tooth = np.array([0.42, 0.30, 0.2]) * (1 - tt) + np.array([0.92, 0.88, 0.76]) * tt
    img[th] = tooth[th]
    img = np.clip(img, 0, 1)
    pic = bpy.data.images.new("worm_skin", W, H, alpha=False)
    rgba = np.concatenate([img, np.ones((H, W, 1), dtype=np.float32)], axis=-1)
    pic.pixels.foreach_set(rgba.ravel())
    pic.filepath_raw = PICTURE
    pic.file_format = "PNG"
    pic.save()
    return pic


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    arm = make_bones()
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    groups = {}          # vert -> {bone name: weight}

    body = revolve(bm, uv, profile(), None)
    bmesh.ops.recalc_face_normals(bm, faces=body)
    for f in body:
        for v in f.verts:
            if v not in groups:
                groups[v] = {"spine_%02d" % i: w for i, w in spine_weights(v.co.y).items()}
    # throat teeth: two rings pointing in and a little out of the mouth
    tooth_faces = []
    for ring_y, count, size in ((-0.35, 22, 0.5), (-1.3, 18, 0.4)):
        for a in range(count):
            phi = 2 * math.pi * (a + 0.5 * (ring_y < -1)) / count
            r = THROAT_R * (1.0 - 0.25 * (-ring_y - 0.1) / THROAT_DEEP) - 0.05
            e = Vector((math.sin(phi), 0.0, math.cos(phi)))
            base = Vector((r * e.x, ring_y, r * e.z))
            fs = cone(bm, uv, base, (-e + Vector((0, 0.45, 0))), size * 0.22, size * 1.4)
            tooth_faces.append(fs)
            for f in fs:
                for v in f.verts:
                    groups[v] = {"spine_%02d" % i: w for i, w in spine_weights(v.co.y).items()}
    petal_faces = []
    for k in range(PETALS):
        fs, grid_i, (outer, inner, centre, half) = petal(bm, uv, k)
        bmesh.ops.recalc_face_normals(bm, faces=fs)
        petal_faces.append(fs)
        for f in fs:
            for v in f.verts:
                groups[v] = {"lip_%d" % k: 1.0}
        # teeth on the inside: three rows
        for row, s in enumerate((0.22, 0.45, 0.68)):
            n = 6 - row
            ri, yi = inner(s)
            r2, y2 = inner(s + 0.01)
            dr, dy = r2 - ri, y2 - yi
            for j in range(n):
                phi = centre - half * 0.8 + 1.6 * half * (j + 0.5) / n
                e = Vector((math.sin(phi), 0.0, math.cos(phi)))
                base = Vector((ri * e.x, yi, ri * e.z))
                inward = (-e * dy + Vector((0, dr, 0)))
                inward = (inward.normalized() + Vector((0, -0.15, 0))).normalized()
                size = 0.55 - 0.12 * row
                fs2 = cone(bm, uv, base + inward * 0.05, inward, size * 0.2, size)
                for f in fs2:
                    for v in f.verts:
                        groups[v] = {"lip_%d" % k: 1.0}
                tooth_faces.append(fs2)

    # every closed part checked for facing outwards
    def check(faces, name):
        part = bmesh.new()
        vmap = {}
        for f in faces:
            vs = []
            for v in f.verts:
                if v not in vmap:
                    vmap[v] = part.verts.new(v.co)
                vs.append(vmap[v])
            part.faces.new(vs)
        part.normal_update()
        wrong, counted = inside_out(part)
        part.free()
        return wrong, counted

    bad = 0
    w, c = check(body, "body")
    print("WINDING body: %d of %d faces face in" % (w, c))
    bad += w
    for k, fs in enumerate(petal_faces):
        w, c = check(fs, "petal")
        if w > c // 2:
            bmesh.ops.reverse_faces(bm, faces=fs)
            w, c = check(fs, "petal")
        print("WINDING petal %d: %d of %d faces face in" % (k, w, c))
        bad += w
    tw = 0
    for fs in tooth_faces:
        w, c = check(fs, "tooth")
        if w > c // 2:
            bmesh.ops.reverse_faces(bm, faces=fs)
            w, c = check(fs, "tooth")
        tw += w
    print("WINDING teeth: %d faces face in (of %d teeth)" % (tw, len(tooth_faces)))
    bad += tw

    mesh = bpy.data.meshes.new("worm")
    bm.to_mesh(mesh)
    order = {v: i for i, v in enumerate(bm.verts)}
    bm.free()
    ob = bpy.data.objects.new("worm_body", mesh)
    bpy.context.collection.objects.link(ob)
    for name in ["spine_%02d" % i for i in range(BONES)] + ["lip_%d" % k for k in range(PETALS)]:
        ob.vertex_groups.new(name=name)
    for v, ws in groups.items():
        i = order[v]
        for name, w in ws.items():
            if w > 1e-4:
                ob.vertex_groups[name].add([i], w, "REPLACE")
    ob.parent = arm
    mod = ob.modifiers.new("rig", "ARMATURE")
    mod.object = arm
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(50))

    pic = paint_skin()
    mat = bpy.data.materials.new("worm_skin")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = pic
    mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.85
    mesh.materials.append(mat)

    # the mouth's opening, keyed
    arm.animation_data_create()
    act = bpy.data.actions.new("gape")
    arm.animation_data.action = act
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for frame in range(1, FRAMES + 1):
        t = (frame - 1) / (FRAMES - 1)
        t = t * t * (3 - 2 * t)
        for k in range(PETALS):
            pb = arm.pose.bones["lip_%d" % k]
            # in the bone's own axes: its Y runs along the worm, so opening is a turn about the axis that points
            # round the worm; the bone's rest is along +Y with roll 0, so that axis is its local X turned to the
            # petal's angle
            phi = 2 * math.pi * k / PETALS
            e = Vector((math.sin(phi), 0.0, math.cos(phi)))
            axis_world = Vector((0, 1, 0)).cross(e)
            rest = pb.bone.matrix_local.to_3x3()
            axis_local = rest.inverted() @ axis_world
            pb.rotation_mode = "QUATERNION"
            from mathutils import Quaternion
            pb.rotation_quaternion = Quaternion(axis_local, OPEN * t)
            pb.keyframe_insert("rotation_quaternion", frame=frame)
    # a tiny key on the head bone so the action is never dropped as static
    bpy.ops.object.mode_set(mode="OBJECT")
    arm.animation_data.action = act
    track = arm.animation_data.nla_tracks.new()
    track.strips.new("gape", 1, act)
    arm.animation_data.action = None
    bpy.context.scene.frame_set(1)

    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    pic.pack()
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=False, export_animations=True,
                              export_animation_mode="ACTIONS", export_skins=True, export_yup=True,
                              export_image_format="AUTO")
    tris = sum(len(p.vertices) - 2 for p in mesh.polygons)
    print("BUILT worm: %d points, %d triangles, %d inside-out faces" % (len(mesh.vertices), tris, bad))
    return arm, ob, act


def pictures(folder, arm, act):
    os.makedirs(folder, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.render.resolution_x = 640
    scene.render.resolution_y = 480
    scene.render.film_transparent = False
    world = bpy.data.worlds.new("w")
    scene.world = world
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    arm.animation_data.action = act
    views = [
        ("front", (0, 30, 0), 9.0, 1),
        ("open_front", (0, 30, 0), 12.0, FRAMES),
        ("side", (60, -28, 0), 70.0, 1),
        ("back", (0, -100, 0), 9.0, 1),
        ("top", (0, -28, 70), 70.0, 1),
        ("open_three_quarter", (14, 18, 8), 16.0, FRAMES),
    ]
    for name, at, scale, frame in views:
        scene.frame_set(frame)
        cam.location = at
        target = Vector((0, -28, 0)) if name in ("side", "top") else Vector((0, 0, 0))
        d = (target - Vector(at)).normalized()
        cam.rotation_euler = d.to_track_quat("-Z", "Y" if name != "top" else "Y").to_euler()
        cam_data.ortho_scale = scale
        scene.render.filepath = os.path.join(folder, "worm_%s.png" % name)
        bpy.ops.render.render(write_still=True)
        print("PICTURE", scene.render.filepath)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    arm, ob, act = build()
    if argv:
        pictures(argv[0], arm, act)
