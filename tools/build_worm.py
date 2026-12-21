"""Builds Wormrider's sand worm: one skinned mesh on a chain of spine bones, so the game bends it along the path its
head has taken, and a three-plate head that folds open (the action `gape`, keyed here).

Run from the project root (Blender 4.3):
    blender -b --factory-startup --python tools/build_worm.py
    blender -b --factory-startup --python tools/build_worm.py -- <folder>     # and pictures from four sides, mouth open

Writes models/worm.glb and the editable art/worm.blend.

Shape (Godot axes after export: y up, the head at z = 0 facing -Z, the body running back to the tail at z = +60):
- The body: a tube 3 m in radius, 60 m long, of armour plates 1.8 m long, each widest at its back edge so it
  overlaps the next plate behind (rings that slide over one another as it bends); a wider collar at the head; the
  last 18 m taper to a blunt point. Two low ridges run along the back either side of the spine.
- The head: a cone of engraved stone-bronze split into three heavy plates (the user, 2026-12-20: "I like the tri fold
  mouth more"). Each plate's base is the collar's own ring of points, the next row half its bone's, so the skin
  bends across the fold and never parts; inside, a dark violet mouth and throat, glassy pegs on the plates. The
  action `gape` (frames 1..49, two seconds) folds them back 72 degrees and shuts them; the game holds it part way.
  (The spade head before it is retired as art/build_worm_spade.py, art/worm_spade.*.)
- Bones: `spine_00` (the head, at z = 0) to `spine_24` (the tail tip, at z = 60), 2.5 m apart, none parented to
  another, so the game sets each one's place straight in the skeleton's space; `lip_0`..`lip_2`, children of
  `spine_00`, each at its plate's fold.
- Colour: one painted picture (made here with numpy, 512 x 2048) laid along the body: weathered ochre plates with
  dark creases, paler and dusted along the back, greyer underneath; the flesh of the mouth and throat and the teeth in
  bands at the end of the picture. A plain material uses it: no shader of the worm's own.

Claude's design (2026-12-20, third head); the user asked only for "sand worm riding", then for a three-part mouth.
Its own design: the three parts are the engraved head shield itself, an ancient stone-bronze relic with inlaid
grooves (a strange far-future feel), with pegs in a violet mouth: no rings of needle teeth.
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
AROUND = 36                 # a multiple of three: each mouth plate takes a third of the ring
BONE_GAP = 0.625
BONES = 97
NOSE = 3.4                  # how far the head's cone reaches in front of the head bone
PLATES = 3                  # the cone is split into three plates that fold back to open the mouth
PLATE_THICK = 0.42
PLATE_ROWS = 10
THROAT_DEEP = 3.6
RIDGE = 0.075               # the two low ridges along the back, either side of where the rider stands
Y_TOP = NOSE                # Blender +Y is the head's way (Godot -Z)
Y_BOT = -LENGTH
BODY_V = 0.92               # the body's share of the picture along v; then flesh, then teeth
FLESH_V = (0.925, 0.955)
TEETH_V = (0.965, 0.995)
FRAMES = 49                 # 1..25 opening, 25..49 closing again: it loops
OPEN = math.radians(72.0)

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
    """(r, y, v) down the outside from the collar's front edge to the tail tip, then the rounded snout.
    Returns the closed profile, from the snout's point round to the tail tip."""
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
    return outside + [tip]


def cone_r(t, r0):
    """The head's cone: its radius a share t of the way from the collar ring (radius r0) to the point."""
    return r0 * math.sqrt(max(1.0 - t ** 2.2, 0.0))


def throat_profile(r0):
    """(r, y, v) of the throat, from its deep end (a pole) forward to the ring the plates' insides start from."""
    f0, f1 = FLESH_V
    inner = r0 - PLATE_THICK
    pts = [(0.0, -THROAT_DEEP, f1)]
    for t in (0.92, 0.75, 0.55, 0.35, 0.18, 0.06):
        pts.append((inner * (1.0 - t ** 1.6), -THROAT_DEEP * t, f0 + (f1 - f0) * t))
    pts.append((inner, 0.0, f0))
    return pts


def shape(r, y, phi):
    """Where the point at radius r, y along, angle phi round (0 on top of the back) goes: the round tube made into
    the worm. Along the back two low ridges stand up either side of the spine."""
    taper = 1.0 if y > TAPER_FROM else max(0.0, (y - Y_BOT) / (TAPER_FROM - Y_BOT))
    if y < -1.0:
        a = abs(math.atan2(math.sin(phi), math.cos(phi)))
        ridge = math.exp(-((a - 0.5) / 0.13) ** 2)
        s = ((-y) / PLATE) % 1.0
        r *= 1.0 + RIDGE * ridge * (0.6 + 0.4 * s) * taper * min(1.0, (-1.0 - y) / 4.0)
    x = r * math.sin(phi)
    z = r * math.cos(phi)
    return Vector((x, y, z))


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
                ring.append(bm.verts.new(shape(r, y, phi)))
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
    return faces, [r[1] for r in rings]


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


def plate_hinge(k, r0):
    """Where plate k folds: on the collar ring's inside edge, in the middle of its third."""
    phi = 2 * math.pi * k / PLATES
    return Vector(((r0 - PLATE_THICK * 0.5) * math.sin(phi), 0.0, (r0 - PLATE_THICK * 0.5) * math.cos(phi)))


def plates(bm, uv, collar, throat_ring, r0):
    """The head's cone in three thick plates. Each plate's base is the collar's own ring of points outside and the
    throat's ring inside (shared, so nothing can part there); its other rows are its own. Returns, per plate, its
    faces, its outer and inner grids (rows of points, row 0 shared) and its tip points."""
    per = AROUND // PLATES
    f0, f1 = FLESH_V
    out = []
    for k in range(PLATES):
        first = k * per - per // 2
        cols = [(first + j) % AROUND for j in range(per + 1)]
        outer = [[collar[a] for a in cols]]
        inner = [[throat_ring[a] for a in cols]]
        for i in range(1, PLATE_ROWS):
            t = i / PLATE_ROWS
            y = NOSE * t
            r = cone_r(t, r0)
            # the cone's outward normal in (r, y): from the slope of the profile
            dt = 0.002
            dr = (cone_r(min(t + dt, 1.0), r0) - cone_r(max(t - dt, 0.0), r0)) / (NOSE * 2 * dt)
            n = Vector((1.0, -dr)).normalized()
            ro, ri, yi = [], [], y - n.y * PLATE_THICK
            for j in range(per + 1):
                # the sides held a hair inside the seam, so two plates' sides never lie in one another
                phi = 2 * math.pi * (first + j) / AROUND + (0.004 if j == 0 else -0.004 if j == per else 0.0)
                ro.append(bm.verts.new(shape(r, y, phi)))
                rr = max(r - n.x * PLATE_THICK, 0.05)
                ri.append(bm.verts.new((rr * math.sin(phi), yi, rr * math.cos(phi))))
            outer.append(ro)
            inner.append(ri)
        tip_o = bm.verts.new((0.0, NOSE, 0.0))
        tip_i = bm.verts.new((0.0, NOSE - PLATE_THICK * 1.3, 0.0))
        faces = []

        def put(vs, uvs):
            f = bm.faces.new(vs)
            for loop, c in zip(f.loops, uvs):
                loop[uv].uv = c
            faces.append(f)

        def u_of(j):
            u = (first + j) / AROUND + 0.5
            return u

        shift = 1.0 if u_of(0) >= 1.0 - 1e-9 else 0.0
        for i in range(PLATE_ROWS):
            y0 = NOSE * i / PLATE_ROWS
            y1 = NOSE * (i + 1) / PLATE_ROWS
            vi0 = f0 + (f1 - f0) * 0.4 * i / PLATE_ROWS
            vi1 = f0 + (f1 - f0) * 0.4 * (i + 1) / PLATE_ROWS
            for j in range(per):
                u0, u1 = u_of(j) - shift, u_of(j + 1) - shift
                if i < PLATE_ROWS - 1:
                    put([outer[i][j], outer[i][j + 1], outer[i + 1][j + 1], outer[i + 1][j]],
                        [(u0, body_v(y0)), (u1, body_v(y0)), (u1, body_v(y1)), (u0, body_v(y1))])
                    put([inner[i][j], inner[i + 1][j], inner[i + 1][j + 1], inner[i][j + 1]],
                        [(j / per, vi0), (j / per, vi1), ((j + 1) / per, vi1), ((j + 1) / per, vi0)])
                else:
                    put([outer[i][j], outer[i][j + 1], tip_o],
                        [(u0, body_v(y0)), (u1, body_v(y0)), ((u0 + u1) / 2, body_v(NOSE))])
                    put([inner[i][j], tip_i, inner[i][j + 1]],
                        [(j / per, vi0), ((j + 0.5) / per, vi1), ((j + 1) / per, vi0)])
        edge = [(0.3, f0 + 0.003)] * 4
        for i in range(PLATE_ROWS):
            for j in (0, per):
                o0, i0 = outer[i][j], inner[i][j]
                o1, i1 = (outer[i + 1][j], inner[i + 1][j]) if i < PLATE_ROWS - 1 else (tip_o, tip_i)
                put([o0, o1, i1, i0], edge)
        out.append((faces, outer, inner, (tip_o, tip_i)))
    return out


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
    r0 = profile()[0][0]
    for k in range(PLATES):
        hinge = plate_hinge(k, r0)
        b = arm_data.edit_bones.new("lip_%d" % k)
        b.head = hinge
        b.tail = hinge + Vector((0.0, 1.0, 0.0))
        b.roll = 0.0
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


def save_png(img, path, name):
    h, w = img.shape[:2]
    pic = bpy.data.images.new(name, w, h, alpha=False)
    pic.pixels.foreach_set(np.concatenate([img, np.ones((h, w, 1), dtype=np.float32)], axis=-1).ravel())
    pic.filepath_raw = path
    pic.file_format = "PNG"
    pic.save()
    bpy.data.images.remove(pic)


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
    plate_pos = np.where(y < 0, (-y) / PLATE, y / NOSE)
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
    # bands: every sixth plate darker across the back, a saddle of colour (fading down the sides)
    band = ((plate_idx % 6) == 3) & (y < -2.0)
    col = np.where(band[..., None], col * (1 - 0.35 * np.clip(up + 0.2, 0, 1))[..., None], col)
    # the two ridges along the back caught paler, worn smooth by sand
    ridge_k = np.exp(-((np.abs(phi) - 0.5) / 0.09) ** 2) * (y < -1.5)
    col = col * (1 - 0.3 * ridge_k[..., None]) + dust * 0.3 * ridge_k[..., None]
    # marks along the saddle bands: a strip of short engraved strokes, like worn writing nobody reads any more
    stroke = band & (s > 0.32) & (s < 0.62) & (np.abs(phi) < 1.3) &         (((np.floor(phi * 14) + plate_idx) % 3) != 0) & ((np.abs(((phi * 14) % 1.0) - 0.5) < 0.18) | (np.abs(s - 0.47) < 0.03))
    col = np.where(stroke[..., None], col * 0.55 + np.array([0.42, 0.5, 0.44], dtype=np.float32) * 0.25, col)
    # the head's cone: an ancient shield, weathered stone-bronze in panels, the grooves between them inlaid with a
    # faded pale green (colour only: nothing glows); the three seams where its plates part are deep, dark lines
    shield = (y > -0.25)
    across = y * 1.4
    round_ = phi * 9.0 / math.pi
    groove = np.minimum(np.abs((across % 1.0) - 0.5), np.abs((round_ % 1.0) - 0.5) * 0.8)
    groove = np.clip((0.5 - groove - 0.44) / 0.06, 0, 1)
    panel = noise(14, 60, 21)
    metal = np.array([0.38, 0.34, 0.29], dtype=np.float32) * (0.75 + 0.5 * panel[..., None]) * (0.85 + 0.3 * mott)
    pitted = (noise(80, 800, 22) > 0.68)[..., None]
    metal = np.where(pitted, metal * 0.7, metal)
    inlay = np.array([0.5, 0.66, 0.6], dtype=np.float32) * (0.55 + 0.3 * noise(30, 300, 23))[..., None]
    plate = metal * (1 - groove[..., None]) + inlay * groove[..., None]
    seam_phi = np.abs(((phi - math.pi / 3) % (2 * math.pi / 3)) - math.pi / 3)
    seam = np.clip(1.0 - (math.pi / 3 - seam_phi) / 0.05, 0, 1)
    plate = plate * (1 - 0.75 * seam[..., None])
    col = np.where(shield[..., None], plate, col)
    # the collar just behind: a ring of the same bronze, so the plates sit in a setting
    collar_k = ((y <= -0.25) & (y > -0.9))[..., None]
    col = np.where(collar_k, metal * 0.8, col)
    img[:] = col
    # -- the inside of the mouth and throat: dark violet, darkening deeper in, with ridges
    f0, f1 = FLESH_V
    fl = (V >= f0 - 0.004) & (V < f1 + 0.004)
    t = np.clip((V - f0) / (f1 - f0), 0, 1)
    flesh = np.stack([0.24 - 0.16 * t, 0.12 - 0.08 * t, 0.22 - 0.14 * t], axis=-1)
    ridge = 0.75 + 0.25 * np.sin(U * 2 * math.pi * 24)[..., None]
    img[fl] = (flesh * ridge * (0.85 + 0.3 * noise(48, 800, 14)[..., None]))[fl]
    # -- teeth: ivory, browned at the root
    t0, t1 = TEETH_V
    th = (V >= t0 - 0.004)
    tt = np.clip((V - t0) / (t1 - t0), 0, 1)[..., None]
    # pegs of dark glassy stone, paling to a worn grey at the tip
    tooth = np.array([0.08, 0.08, 0.1]) * (1 - tt) + np.array([0.55, 0.58, 0.58]) * tt
    img[th] = tooth[th]
    img = np.clip(img, 0, 1)
    # the wild worms' skins: the same picture, weathered other ways (see the game's WildWorms)
    for name, gain, mix in (("dusk", np.array([0.62, 0.62, 0.7]), 0.0), ("pale", np.array([1.12, 1.1, 1.05]), 0.25)):
        other = np.clip(img * gain + mix * (np.mean(img, axis=-1, keepdims=True) - img), 0, 1).astype(np.float32)
        save_png(other, os.path.join(ROOT, "models", "worm_skin_%s.png" % name), "worm_skin_" + name)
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

    prof = profile()
    r0 = prof[0][0]
    body, body_rings = revolve(bm, uv, prof, None)
    throat, throat_rings = revolve(bm, uv, throat_profile(r0), None)
    parts = plates(bm, uv, body_rings[0], throat_rings[-1], r0)
    head_faces = body + throat + [f for p in parts for f in p[0]]
    bmesh.ops.recalc_face_normals(bm, faces=head_faces)
    for f in body + throat:
        for v in f.verts:
            if v not in groups:
                groups[v] = {"spine_%02d" % i: w for i, w in spine_weights(min(v.co.y, 0.0)).items()}
    # the plates: row 0 is the collar (the head bone alone); the next row half the plate's, then all of it, so the
    # skin across the fold bends rather than parts
    for k, (faces, outer, inner, tips) in enumerate(parts):
        for i, (ro, ri) in enumerate(zip(outer, inner)):
            if i == 0:
                continue
            w = min(1.0, i / 2.0)
            for v in ro + ri:
                groups[v] = {"lip_%d" % k: w, "spine_00": 1.0 - w}
        for v in tips:
            groups[v] = {"lip_%d" % k: 1.0}
    # pegs of glassy stone on the plates' insides, short and blunt, pointing into the mouth
    tooth_faces = []
    for k, (faces, outer, inner, tips) in enumerate(parts):
        for i, js in ((3, (3, 6, 9)), (5, (4, 8)), (7, (6,))):
            for j in js:
                v = inner[i][j]
                into = (Vector((0.0, v.co.y, 0.0)) - v.co)
                into.y = 0.0
                d = (into.normalized() + Vector((0.0, -0.5, 0.0))).normalized()
                fs = cone(bm, uv, v.co - d * 0.06, d, 0.14, 0.42, sides=5)
                tooth_faces.append(fs)
                for f in fs:
                    for vv in f.verts:
                        groups[vv] = {"lip_%d" % k: 1.0}

    # the head and body are one closed skin now: no edge may have only one face (no hole anywhere)
    open_edges = sum(1 for e in bm.edges if len(e.link_faces) == 1)
    print("CLOSED: %d edges with one face (0: the plates and the collar are one skin)" % open_edges)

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
    w, c = check(head_faces, "body")
    print("WINDING body, head and plates: %d of %d faces face in" % (w, c))
    bad += w + open_edges
    tw = 0
    for fs in tooth_faces:
        w, c = check(fs, "tooth")
        if w > c // 2:
            bmesh.ops.reverse_faces(bm, faces=fs)
            w, c = check(fs, "tooth")
        tw += w
    print("WINDING teeth: %d faces face in (of %d teeth)" % (tw, len(tooth_faces)))
    bad += tw

    # the plates against the collar, shut and wide open, posed as the skin will pose them (each point moved by its
    # weights): the worst gap is the longest the skin across the fold is stretched past its shut length, and how far
    # any plate point at the fold leaves the collar ring
    from mathutils import Matrix
    for label, angle in (("shut", 0.0), ("open", OPEN)):
        worst_edge, worst_leave = 0.0, 0.0
        for k, (faces, outer, inner, tips) in enumerate(parts):
            phi = 2 * math.pi * k / PLATES
            e = Vector((math.sin(phi), 0.0, math.cos(phi)))
            turn = Matrix.Rotation(angle, 3, Vector((0.0, 1.0, 0.0)).cross(e))
            hinge = plate_hinge(k, r0)

            def posed(v):
                w = groups[v].get("lip_%d" % k, 0.0)
                return v.co * (1.0 - w) + (hinge + turn @ (v.co - hinge)) * w

            for grid in (outer, inner):
                for j in range(len(grid[0])):
                    stretch = (posed(grid[1][j]) - posed(grid[0][j])).length - (grid[1][j].co - grid[0][j].co).length
                    worst_edge = max(worst_edge, stretch)
                    worst_leave = max(worst_leave, (posed(grid[0][j]) - grid[0][j].co).length)
        print("PLATE GAP %s: the fold row stays on the collar (moves %.2f m); the skin across the fold stretches "
              "at most %.2f m" % (label, worst_leave, worst_edge))

    mesh = bpy.data.meshes.new("worm")
    bm.to_mesh(mesh)
    order = {v: i for i, v in enumerate(bm.verts)}
    bm.free()
    ob = bpy.data.objects.new("worm_body", mesh)
    bpy.context.collection.objects.link(ob)
    for name in ["spine_%02d" % i for i in range(BONES)] + ["lip_%d" % k for k in range(PLATES)]:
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
    from mathutils import Quaternion
    for frame in range(1, FRAMES + 1):
        # open over the first half, shut again over the second: it loops
        t = 1.0 - abs((frame - 1) / ((FRAMES - 1) / 2.0) - 1.0)
        t = t * t * (3 - 2 * t)
        for k in range(PLATES):
            pb = arm.pose.bones["lip_%d" % k]
            # the fold runs round the head (the axis across the plate's middle); turning about it by a positive angle
            # takes the plate's point outwards and back
            phi = 2 * math.pi * k / PLATES
            e = Vector((math.sin(phi), 0.0, math.cos(phi)))
            axis_world = Vector((0, 1, 0)).cross(e)
            axis_local = pb.bone.matrix_local.to_3x3().inverted() @ axis_world
            pb.rotation_mode = "QUATERNION"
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
        ("open_front", (0, 30, 0), 14.0, 25),
        ("open_side", (40, -1, -2), 16.0, 25),
        ("side", (60, -28, 0), 70.0, 1),
        ("back", (0, -100, 0), 9.0, 1),
        ("top", (0, -28, 70), 70.0, 1),
        ("open_three_quarter", (14, 18, 6), 16.0, 25),
    ]
    for name, at, scale, frame in views:
        scene.frame_set(frame)
        cam.location = at
        target = Vector((0, -28, 0)) if name in ("side", "top") else Vector((0, 0.5, 0))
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
