"""Red sandstone rocks for the red rock country: a mesa, a spire (a hoodoo with a cap) and a low outcrop.

Each is a closed solid turned about its upright axis, its radius worked over by gullies that run down it and by the
harder beds standing out as ledges. All three share one painted picture, `art/rock_skin.png` (256 x 512): beds of
red, orange and buff sandstone by height (v is height above the sand, metres / 30, the same on every rock so the beds
line up), streaks of dark desert varnish running down from the top. Colour lives in the picture; the game draws them
with the imported plain material.

blender --background --python tools/build_rocks.py [-- <picture folder>]
Writes models/rocks.glb (objects rock_mesa, rock_spire, rock_outcrop; origin where the sand meets them, +Z up in
Blender = +Y in Godot) and art/rocks.blend, and checks every rock for inside-out faces.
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

SINK = 4.0          # how far each goes on under the sand
V_SPAN = 34.0       # metres of height the picture covers, from -SINK
AROUND = 48
# how much longer than wide, east-west (a mesa is a long table, not a round one)
STRETCH = {"rock_mesa": 1.5}

# kind: (height, radius, profile(h) -> radius share, seed)


def mesa(h):
    if h < 0.28:                                      # the talus slope at its foot
        return 1.0 + 0.6 * (1.0 - h / 0.28) ** 1.6
    return 1.0 - 0.05 * (h - 0.28)


def spire(h):
    if h < 0.18:
        return 1.0 + 0.9 * (1.0 - h / 0.18) ** 1.5
    if h < 0.8:                                       # the neck, narrowing under the cap
        return 1.0 - 0.3 * ((h - 0.18) / 0.62) ** 1.3
    if h < 0.86:
        return 0.7 + 0.65 * (h - 0.8) / 0.06
    return 1.35 - 0.25 * ((h - 0.86) / 0.14) ** 2


def outcrop(h):
    return 0.15 + 0.85 * math.sqrt(max(1.0 - h ** 1.6, 0.0))


KINDS = {
    "rock_mesa": (26.0, 20.0, mesa, 3),
    "rock_spire": (17.0, 3.6, spire, 5),
    "rock_outcrop": (6.5, 8.0, outcrop, 11),
}


def inside_out(bm):
    """How many of a closed solid's faces face inwards: a line out of a face, the way it faces, must leave the skin
    an even number of times."""
    cut = bm.copy()
    bmesh.ops.triangulate(cut, faces=cut.faces)
    cut.normal_update()
    tree = BVHTree.FromBMesh(cut)
    wrong = 0
    for f in cut.faces:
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
    cut.free()
    return wrong


def hardness(z):
    """How much a bed at height z stands out (harder beds make ledges)."""
    return 0.5 + 0.5 * math.sin(z * 1.9) * math.sin(z * 0.57 + 1.0)


def rock(name, tall, radius, profile, seed):
    rng = random.Random(seed)
    gullies = [(rng.randint(4, 15), rng.uniform(0, math.tau), rng.uniform(0.006, 0.02)) for _ in range(6)]
    lumps = [(rng.randint(2, 4), rng.uniform(0, math.tau), rng.uniform(0.05, 0.12)) for _ in range(3)]
    zs = [-SINK, -0.5]
    steps = max(int(tall / 0.7), 10)
    zs += [tall * k / steps for k in range(steps + 1)]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    rings = []
    for z in zs:
        h = min(max(z / tall, 0.0), 1.0)
        base = radius * profile(h)
        ring = []
        for i in range(AROUND):
            a = math.tau * i / AROUND
            g = sum(w * math.sin(k * a + p + 0.15 * z) for k, p, w in gullies)
            l = sum(w * math.sin(k * a + p) for k, p, w in lumps)
            r = base * (1.0 + g + l + 0.035 * hardness(z) + rng.uniform(-0.012, 0.012))
            ring.append(bm.verts.new((r * math.cos(a) * STRETCH.get(name, 1.0), r * math.sin(a), z)))
        rings.append(ring)
    top = bm.verts.new((0.0, 0.0, tall + (0.0 if profile is not outcrop else 0.3)))
    bottom = bm.verts.new((0.0, 0.0, -SINK))

    def v_of(z):
        return (z + SINK) / V_SPAN

    for j in range(len(rings) - 1):
        for i in range(AROUND):
            a, b = rings[j][i], rings[j][(i + 1) % AROUND]
            c, d = rings[j + 1][(i + 1) % AROUND], rings[j + 1][i]
            f = bm.faces.new((a, b, c, d))
            u0, u1 = i / AROUND, (i + 1) / AROUND
            for loop, (u, v) in zip(f.loops, [(u0, zs[j]), (u1, zs[j]), (u1, zs[j + 1]), (u0, zs[j + 1])]):
                loop[uv].uv = (u * 4.0, v_of(v))
    for i in range(AROUND):
        a, b = rings[-1][i], rings[-1][(i + 1) % AROUND]
        f = bm.faces.new((a, b, top))
        for loop in f.loops:
            # the top: weathered pale caprock, the picture's top rows, spread round
            loop[uv].uv = (loop.vert.co.x / 40.0, 0.985)
        f = bm.faces.new((rings[0][(i + 1) % AROUND], rings[0][i], bottom))
        for loop in f.loops:
            loop[uv].uv = (0.5, 0.01)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bad = inside_out(bm)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    for p in mesh.polygons:
        p.use_smooth = True
    mesh.set_sharp_from_angle(angle=math.radians(40))
    return ob, bad


def paint():
    W, H = 256, 512
    rng = np.random.default_rng(4)
    v = (np.arange(H) + 0.5) / H
    z = v * V_SPAN - SINK
    # beds: a colour for each metre or so of height, from three sandstones
    red = np.array([0.6, 0.25, 0.13])
    orange = np.array([0.74, 0.38, 0.19])
    buff = np.array([0.82, 0.6, 0.42])
    bed = 0.5 + 0.5 * np.sin(z * 1.9) * np.sin(z * 0.57 + 1.0)
    pick = 0.5 + 0.5 * np.sin(z * 0.31 + 2.0)
    col = red[None] * (1 - pick[:, None]) + orange[None] * pick[:, None]
    pale = np.clip((np.sin(z * 0.23 - 1.3) - 0.75) * 4.0, 0, 1)            # a few pale buff bands
    col = col * (1 - pale[:, None]) + buff[None] * pale[:, None]
    col = col * (0.88 + 0.2 * bed[:, None])
    img = np.repeat(col[:, None, :], W, axis=1)
    # grain: fine noise, a little stretched along the beds
    n = rng.random((H, W))
    for axis, wide in ((1, 9), (0, 3)):
        k = np.ones(wide) / wide
        n = np.apply_along_axis(lambda row: np.convolve(np.concatenate([row[-wide:], row, row[:wide]]), k, "same")[wide:-wide], axis, n)
    n = (n - n.min()) / (n.max() - n.min())
    img *= (0.9 + 0.18 * n)[..., None]
    # desert varnish: dark streaks running down from the top, in some columns
    streak = np.clip(rng.normal(0, 1, W) - 0.6, 0, None)
    streak = np.convolve(streak, np.ones(5) / 5, mode="same")
    depth = np.clip((v - 0.15) / 0.85, 0, 1) ** 0.6                         # stronger high up
    img *= (1 - np.clip(streak[None, :] * depth[:, None] * 0.6, 0, 0.55))[..., None]
    # the caprock rows at the very top: pale and weathered
    img[-12:] = buff * 0.92
    img = np.clip(img, 0, 1).astype(np.float32)
    pic = bpy.data.images.new("rock_skin", W, H, alpha=False)
    rgba = np.concatenate([img, np.ones((H, W, 1), dtype=np.float32)], axis=-1)
    pic.pixels.foreach_set(rgba.ravel())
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
    for x, (name, (tall, radius, profile, seed)) in enumerate(KINDS.items()):
        ob, bad = rock(name, tall, radius, profile, seed)
        ob.data.materials.append(mat)
        obs.append(ob)
        tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
        print("ROCK %s: %d triangles, %d inside-out faces" % (name, tris, bad))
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
    scene.render.resolution_x = 900
    scene.render.resolution_y = 420
    world = bpy.data.worlds.new("w")
    scene.world = world
    # set them in a row
    for k, ob in enumerate(obs):
        ob.location = (k * 50.0 - 50.0, 0.0, 0.0)
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 150.0
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    centre = Vector((0.0, 0.0, 10.0))
    for name, at in [("front", (0, -200, 10)), ("back", (0, 200, 10)), ("left", (-200, 0, 10)),
                     ("right", (200, 0, 10)), ("above", (0, -60, 200))]:
        cam.location = at
        cam.rotation_euler = (centre - Vector(at)).normalized().to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(folder, "rocks_%s.png" % name)
        bpy.ops.render.render(write_still=True)
        print("PICTURE", scene.render.filepath)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    built = build()
    if argv:
        pictures(argv[0], built)
