"""The red rock country's stone, second set (the user, 2026-12-20: "The rock formations need to more otherworldly"):
wind-carved shapes too strange for any real desert, sized for the 120 m worm so it can thread the arches and weave
between the spires.

- rock_arch: a thick arch 48 m between its feet, its underside about 18 m up: a worm goes through it.
- rock_blade: a tall blade, 60 m, leaning, wide one way and thin the other.
- rock_hoodoo: a stalk under a broad mushroom cap, 36 m.
- rock_needle: a spire thinning to a needle, 72 m.
- rock_stack: four stones balanced one on another, 40 m.
- rock_horn: one huge curved horn rising out of the sand and arching over, its tip 55 m out.

Each is made of closed parts swept along a path (a thick ring of points moved along it, worked over by gullies and
lumps), checked for inside-out faces. One painted picture for all, `art/rock_skin.png` (256 x 512): strata by height
(v is metres above the sand / 80, the same on every rock so the beds line up from rock to rock): deep reds with bone,
violet and rust layers between, thin dark lines where one bed meets the next, dark varnish streaking down. Colour in
the picture; the game draws them with the imported plain material.

The first set (mesa, spire, outcrop) is retired as art/build_rocks_v1.py, art/rocks_v1.blend, art/rocks_v1.glb.

blender --background --python tools/build_rocks.py [-- <picture folder>]
Writes models/rocks.glb (one object per kind; origin where the sand meets it, +Z up in Blender = +Y in Godot) and
art/rocks.blend. The footprints the game keeps worms out of are in scripts/rocks.gd (`KINDS`): change both together.
"""
import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT_GLB = os.path.join(ROOT, "models", "rocks.glb")
OUT_BLEND = os.path.join(ROOT, "art", "rocks.blend")
PICTURE = os.path.join(ROOT, "art", "rock_skin.png")

SINK = 6.0          # how far each goes on under the sand
V_SPAN = 80.0       # metres of height the picture covers, from -SINK
SIDES = 28


def inside_out(faces):
    """How many of a closed part's faces face inwards (a line out of a face must leave the skin an even number of
    times)."""
    part = bmesh.new()
    vmap = {}
    for f in faces:
        part.faces.new([vmap.setdefault(v, part.verts.new(v.co)) for v in f.verts])
    bmesh.ops.triangulate(part, faces=part.faces)
    part.normal_update()
    tree = BVHTree.FromBMesh(part)
    wrong = 0
    for f in part.faces:
        if f.calc_area() > 1e-9:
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
    part.free()
    return wrong


def bezier(points, steps):
    """Points along a Bezier curve through control points (any number)."""
    out = []
    for i in range(steps + 1):
        t = i / steps
        pts = [Vector(p) for p in points]
        while len(pts) > 1:
            pts = [a.lerp(b, t) for a, b in zip(pts, pts[1:])]
        out.append(pts[0])
    return out


def sweep(bm, uv, path, radii, rng, rough=1.0, up=None):
    """A closed tube along `path` (points), its section an ellipse of radii (across, along `up`-ish) at each point,
    a pole closing each end. Gullies run along it, lumps here and there. Returns its faces."""
    gullies = [(rng.randint(3, 11), rng.uniform(0, math.tau), rng.uniform(0.01, 0.04) * rough) for _ in range(5)]
    lumps = [(rng.uniform(0.05, 0.2), rng.uniform(0, math.tau), rng.uniform(0.03, 0.08) * rough) for _ in range(4)]
    n = len(path)
    tangents = []
    for i in range(n):
        a, b = path[max(i - 1, 0)], path[min(i + 1, n - 1)]
        tangents.append((b - a).normalized())
    ref = up or Vector((0.0, 1.0, 0.0))
    if abs(tangents[0].dot(ref)) > 0.9:
        ref = Vector((1.0, 0.0, 0.0))
    normal = (ref - tangents[0] * ref.dot(tangents[0])).normalized()
    rings = []
    run = 0.0
    for i in range(n):
        t = tangents[i]
        normal = (normal - t * normal.dot(t)).normalized()       # carried along (parallel transport)
        binormal = t.cross(normal)
        if i:
            run += (path[i] - path[i - 1]).length
        ra, rb = radii[i]
        ring = []
        for j in range(SIDES):
            a = math.tau * j / SIDES
            k = 1.0 + sum(w * math.sin(m * a + p + 0.05 * run) for m, p, w in gullies)
            k += sum(w * math.sin(f * run + p + 2.0 * math.sin(a)) for f, p, w in lumps)
            k += rng.uniform(-0.01, 0.01) * rough
            ring.append(bm.verts.new(path[i] + (normal * math.cos(a) * ra + binormal * math.sin(a) * rb) * k))
        rings.append(ring)
    start = bm.verts.new(path[0] - tangents[0] * min(radii[0]) * 0.3)
    end = bm.verts.new(path[-1] + tangents[-1] * min(radii[-1]) * 0.3)
    faces = []

    def v_of(p):
        return min(max((p.z + SINK) / V_SPAN, 0.002), 0.998)

    def put(vs, us):
        f = bm.faces.new(vs)
        for loop, u in zip(f.loops, us):
            loop[uv].uv = (u, v_of(loop.vert.co))
        faces.append(f)

    for i in range(n - 1):
        for j in range(SIDES):
            j2 = (j + 1) % SIDES
            u0, u1 = 3.0 * j / SIDES, 3.0 * (j + 1) / SIDES
            put([rings[i][j], rings[i][j2], rings[i + 1][j2], rings[i + 1][j]], [u0, u1, u1, u0])
    for j in range(SIDES):
        j2 = (j + 1) % SIDES
        u0, u1 = 3.0 * j / SIDES, 3.0 * (j + 1) / SIDES
        put([rings[0][j2], rings[0][j], start], [u1, u0, (u0 + u1) / 2])
        put([rings[-1][j], rings[-1][j2], end], [u0, u1, (u0 + u1) / 2])
    bmesh.ops.recalc_face_normals(bm, faces=faces)
    return faces


def upright(bm, uv, rng, tall, radius_at, lean=Vector((0.0, 0.0, 0.0)), steps=36, rough=1.0):
    """A sweep up a (leaning, gently bowed) line from under the sand to `tall`; radius_at(h) gives the radius at a
    share h of the way up."""
    path, radii = [], []
    for i in range(steps + 1):
        h = i / steps
        z = -SINK + (tall + SINK) * h
        up = max(z, 0.0) / tall
        path.append(Vector((lean.x * up ** 1.5, lean.y * up ** 1.5, z)))
        r = radius_at(min(max(z / tall, 0.0), 1.0))
        radii.append((r, r))
    return sweep(bm, uv, path, radii, rng, rough)


def arch(bm, uv, rng):
    span, thick = 24.0, 4.6
    path, radii = [], []
    path.append(Vector((span, 0.0, -SINK)))
    radii.append((thick * 1.5, 6.5))
    steps = 30
    for i in range(steps + 1):
        a = math.pi * i / steps
        foot = 1.0 + 0.45 * (1.0 - math.sin(a)) ** 2              # heavier at the feet
        path.append(Vector((span * math.cos(a), 0.0, -1.0 + span * 0.9 * math.sin(a))))
        radii.append((thick * foot, 6.0 * foot * (0.85 + 0.15 * math.sin(3 * a))))
    path.append(Vector((-span, 0.0, -SINK)))
    radii.append((thick * 1.5, 6.5))
    return [sweep(bm, uv, path, radii, rng, 0.8, up=Vector((0.0, 0.0, 1.0)))]


def blade(bm, uv, rng):
    path = bezier([(0, 0, -SINK), (0, 0, 20), (9, 0, 42), (16, 0, 60)], 30)
    radii = []
    for i, p in enumerate(path):
        h = i / (len(path) - 1)
        radii.append((max(14.0 * (1.0 - h ** 1.4) + 1.0, 1.0), max(2.6 * (1.0 - h) + 0.5, 0.5)))
    return [sweep(bm, uv, path, radii, rng, 0.6, up=Vector((0.0, 1.0, 0.0)))]


def hoodoo(bm, uv, rng):
    def r(h):
        if h < 0.12:
            return 4.6 + 4.5 * (1.0 - h / 0.12) ** 1.6
        if h < 0.78:
            return 4.6 - 1.2 * math.sin(math.pi * (h - 0.12) / 0.66)
        if h < 0.84:
            return 4.6 + 6.0 * (h - 0.78) / 0.06
        return max(10.6 * math.sqrt(max(1.0 - ((h - 0.84) / 0.16) ** 2, 0.0)), 0.4)
    return [upright(bm, uv, rng, 36.0, r, Vector((2.0, 1.0, 0.0)), 44)]


def needle(bm, uv, rng):
    return [upright(bm, uv, rng, 72.0, lambda h: max(8.0 * (1.0 - h) ** 1.7 + 0.25 * (1.0 - h), 0.08)
                    + (2.5 if h < 0.06 else 0.0) * (1.0 - h / 0.06), Vector((-4.0, 3.0, 0.0)), 48, 0.7)]


def stack(bm, uv, rng):
    parts = []
    z = -SINK
    stones = [(10.0, 13.0, (0, 0)), (8.0, 10.0, (1.5, -1.0)), (9.5, 8.0, (-1.0, 1.5)), (5.5, 7.0, (2.0, 0.5))]
    for i, (r, h, (dx, dy)) in enumerate(stones):
        top = z + h + (SINK if i == 0 else 0.0)
        mid = (z + top) / 2
        half = (top - z) / 2
        path, radii = [], []
        for k in range(17):
            s = -1.0 + 2.0 * k / 16
            path.append(Vector((dx, dy, mid + half * s)))
            rr = r * math.sqrt(max(1.0 - abs(s) ** 2.6, 0.0)) + 0.3
            radii.append((rr * 1.15, rr * 0.9))
        parts.append(sweep(bm, uv, path, radii, rng, 0.8, up=Vector((1.0, 0.0, 0.0))))
        z = top - 0.6                                             # each sits a little into the one below
    return parts


def horn(bm, uv, rng):
    path = bezier([(0, 0, -SINK), (0, 0, 40), (24, 0, 70), (55, 0, 52)], 40)
    radii = []
    for i in range(len(path)):
        h = i / (len(path) - 1)
        r = max(7.5 * (1.0 - h) ** 1.2, 0.2)
        radii.append((r, r * 0.85))
    return [sweep(bm, uv, path, radii, rng, 0.5)]


KINDS = {
    "rock_arch": (arch, 3),
    "rock_blade": (blade, 5),
    "rock_hoodoo": (hoodoo, 7),
    "rock_needle": (needle, 11),
    "rock_stack": (stack, 13),
    "rock_horn": (horn, 17),
}


def paint():
    W, H = 256, 512
    rng = np.random.default_rng(9)
    v = (np.arange(H) + 0.5) / H
    z = v * V_SPAN - SINK
    # beds: each a few metres thick, from a strange set of stone: deep reds mostly, with bone, violet and rust
    red = np.array([0.5, 0.12, 0.09])
    deep = np.array([0.32, 0.07, 0.07])
    bone = np.array([0.86, 0.81, 0.7])
    violet = np.array([0.4, 0.27, 0.44])
    rust = np.array([0.72, 0.32, 0.15])
    palette = [red, deep, red, bone, red, violet, deep, rust, red, bone, violet, red]
    edges = np.cumsum(rng.uniform(1.2, 5.5, size=60)) - SINK
    layer = np.searchsorted(edges, z)
    col = np.array([palette[(k * 7 + 3) % len(palette)] for k in layer])
    # thin dark lines where one bed meets the next
    to_edge = np.min(np.abs(z[:, None] - edges[None, :]), axis=1)
    col = col * (1.0 - 0.45 * np.clip(1.0 - to_edge / 0.25, 0, 1))[:, None]
    img = np.repeat(col[:, None, :], W, axis=1)
    # grain, stretched along the beds
    n = rng.random((H, W))
    for axis, wide in ((1, 11), (0, 3)):
        k = np.ones(wide) / wide
        n = np.apply_along_axis(lambda row: np.convolve(np.concatenate([row[-wide:], row, row[:wide]]), k, "same")[wide:-wide], axis, n)
    n = (n - n.min()) / (n.max() - n.min())
    img *= (0.86 + 0.24 * n)[..., None]
    # dark varnish streaking down in some columns, stronger high up
    streak = np.clip(rng.normal(0, 1, W) - 0.7, 0, None)
    streak = np.convolve(streak, np.ones(5) / 5, mode="same")
    depth = np.clip((v - 0.1) / 0.9, 0, 1) ** 0.6
    img *= (1 - np.clip(streak[None, :] * depth[:, None] * 0.55, 0, 0.5))[..., None]
    img = np.clip(img, 0, 1).astype(np.float32)
    pic = bpy.data.images.new("rock_skin", W, H, alpha=False)
    pic.pixels.foreach_set(np.concatenate([img, np.ones((H, W, 1), dtype=np.float32)], axis=-1).ravel())
    pic.filepath_raw = PICTURE
    pic.file_format = "PNG"
    pic.save()
    return pic


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    pic = paint()
    mat = bpy.data.materials.new("rock_skin")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = pic
    mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.95
    obs = []
    for name, (make, seed) in KINDS.items():
        bm = bmesh.new()
        uv = bm.loops.layers.uv.new("UVMap")
        parts = make(bm, uv, random.Random(seed))
        bad = sum(inside_out(p) for p in parts)
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        ob = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(ob)
        for p in mesh.polygons:
            p.use_smooth = True
        mesh.set_sharp_from_angle(angle=math.radians(45))
        ob.data.materials.append(mat)
        obs.append(ob)
        lo = Vector([min(v.co[i] for v in mesh.vertices) for i in range(3)])
        hi = Vector([max(v.co[i] for v in mesh.vertices) for i in range(3)])
        print("ROCK %s: %d triangles, %d inside-out faces, from %s to %s" % (
            name, sum(len(p.vertices) - 2 for p in mesh.polygons), bad, tuple(round(c, 1) for c in lo),
            tuple(round(c, 1) for c in hi)))
        if bad:
            raise SystemExit("inside-out faces in " + name)
    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
    pic.pack()
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=False, export_yup=True,
                              export_image_format="AUTO")
    print("BUILT rocks")
    return obs


def pictures(folder, obs):
    os.makedirs(folder, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.render.resolution_x = 1200
    scene.render.resolution_y = 420
    scene.world = bpy.data.worlds.new("w")
    for k, ob in enumerate(obs):
        ob.location = (k * 75.0 - 187.5, 0.0, 0.0)
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 480.0
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    centre = Vector((0.0, 0.0, 30.0))
    for name, at in [("front", (0, -400, 30)), ("back", (0, 400, 30)), ("left", (-400, 0, 30)),
                     ("right", (400, 0, 30)), ("above", (0, -150, 400))]:
        cam.location = at
        cam.rotation_euler = (centre - Vector(at)).normalized().to_track_quat("-Z", "Y").to_euler()
        cam_data.ortho_scale = 480.0 if name in ("front", "back", "above") else 160.0
        scene.render.filepath = os.path.join(folder, "rocks_%s.png" % name)
        bpy.ops.render.render(write_still=True)
        print("PICTURE", scene.render.filepath)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    built = build()
    if argv:
        pictures(argv[0], built)
