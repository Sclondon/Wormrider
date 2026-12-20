"""Shared helpers for Wormrider's scripted machine models (build_harvester.py, build_ornithopter.py).

Each model is a few closed parts built with bmesh (lofts of rings), checked one by one for inside-out faces, given
UVs into tiles of one painted atlas (numpy), weighted to bones and joined into one skinned mesh with one material
(base colour picture, plus an emission picture for the parts that glow). Pictures from four sides come from
`pictures()`.

Axes: Blender +Y is the model's front (Godot -Z after export with +Y up), +Z up, the ground (or the craft's middle) at
z = 0.
"""

import math
import os

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ATLAS = 1024
GRID = 4                       # tiles are cells of a GRID x GRID grid; a tile may span several cells
CELL = ATLAS // GRID
PAD = 6                        # pixels kept inside a tile's edge so mip levels don't bleed


def clean_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30
    return scene


# ---------------------------------------------------------------- tiles and UVs

class Tile:
    """A rectangle of the atlas in cells: column, row (row 0 at the bottom, as UV v), width and height in cells."""

    def __init__(self, col, row, w=1, h=1):
        self.col, self.row, self.w, self.h = col, row, w, h

    def uv(self, s, t):
        """Atlas UV of the point (s, t) in 0..1 of this tile, kept PAD pixels inside its edges."""
        pad = PAD / ATLAS
        x0 = self.col / GRID + pad
        y0 = self.row / GRID + pad
        w = self.w / GRID - 2 * pad
        h = self.h / GRID - 2 * pad
        s = min(max(s, 0.0), 1.0)
        t = min(max(t, 0.0), 1.0)
        return (x0 + s * w, y0 + t * h)

    def pixels(self):
        """(x0, y0, w, h) in pixels."""
        return self.col * CELL, self.row * CELL, self.w * CELL, self.h * CELL


# ---------------------------------------------------------------- parts

class Part:
    """One closed piece: its own bmesh, and the bone(s) it follows."""

    def __init__(self, name, bone=None):
        self.name = name
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.bone = bone            # a bone name, or None when weights() is given
        self.weights = None         # optional: function(co) -> {bone: weight}


def frame_of(axis):
    """Two unit vectors at right angles to `axis` (and to each other), U x V = axis."""
    w = axis.normalized()
    helper = Vector((0, 0, 1)) if abs(w.z) < 0.9 else Vector((1, 0, 0))
    u = helper.cross(w).normalized()
    v = w.cross(u).normalized()
    return u, v


def ring(center, axis, rx, ry=None, n=8, phase=0.0, ref=None):
    """Points of an ellipse round `center` at right angles to `axis`."""
    ry = rx if ry is None else ry
    if ref is None:
        u, v = frame_of(axis)
    else:
        u, v = ref
    pts = []
    for i in range(n):
        a = 2 * math.pi * i / n + phase
        pts.append(center + u * (math.cos(a) * rx) + v * (math.sin(a) * ry))
    return pts


def loft(part, rings, tile, cap_tile=None, caps=(True, True), v_span=(0.0, 1.0), u_repeat=1.0):
    """Faces between rings of equal point count (closed round), with flat caps at either end. Side UVs: u round the
    ring, v along the rings; caps are projected flat into `cap_tile` (or `tile`). Normals are made to face out
    afterwards by `finish()`."""
    bm, uvl = part.bm, part.uv
    n = len(rings[0])
    verts = [[bm.verts.new(p) for p in r] for r in rings]
    k_count = len(rings)
    for k in range(k_count - 1):
        v0 = v_span[0] + (v_span[1] - v_span[0]) * k / (k_count - 1)
        v1 = v_span[0] + (v_span[1] - v_span[0]) * (k + 1) / (k_count - 1)
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((verts[k][i], verts[k][j], verts[k + 1][j], verts[k + 1][i]))
            u0 = i / n * u_repeat
            u1 = (i + 1) / n * u_repeat
            for loop, (uu, vv) in zip(f.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                loop[uvl].uv = tile.uv(uu % 1.0000001 if u_repeat > 1 else uu, vv)
    ct = cap_tile or tile
    for end, ok in ((0, caps[0]), (k_count - 1, caps[1])):
        if not ok:
            continue
        ring_v = verts[end]
        pts = [v.co for v in ring_v]
        c = sum(pts, Vector()) / n
        r = max((p - c).length for p in pts) or 1.0
        nrm = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        if nrm.length < 1e-9:
            nrm = Vector((0, 0, 1))
        u, v = frame_of(nrm)
        f = bm.faces.new(ring_v if end else list(reversed(ring_v)))
        for loop in f.loops:
            d = loop.vert.co - c
            loop[uvl].uv = ct.uv(0.5 + 0.5 * d.dot(u) / r, 0.5 + 0.5 * d.dot(v) / r)
    return verts


def loft_loop(part, rings, tile, u_span=(0.0, 1.0), v_span=(0.0, 1.0)):
    """Faces between rings of equal point count where the last ring joins the first again (a revolved profile, a
    torus): no caps. UV: u round each ring, v along the loop."""
    bm, uvl = part.bm, part.uv
    n = len(rings[0])
    k_count = len(rings)
    verts = [[bm.verts.new(p) for p in r] for r in rings]
    for k in range(k_count):
        k2 = (k + 1) % k_count
        v0 = v_span[0] + (v_span[1] - v_span[0]) * k / k_count
        v1 = v_span[0] + (v_span[1] - v_span[0]) * (k + 1) / k_count
        for i in range(n):
            j = (i + 1) % n
            u0 = u_span[0] + (u_span[1] - u_span[0]) * i / n
            u1 = u_span[0] + (u_span[1] - u_span[0]) * (i + 1) / n
            f = bm.faces.new((verts[k][i], verts[k][j], verts[k2][j], verts[k2][i]))
            for loop, (uu, vv) in zip(f.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                loop[uvl].uv = tile.uv(uu, vv)
    return verts


def revolve(part, profile, segments, tile, v_span=(0.0, 1.0)):
    """A closed (r, z) profile turned once round the Z axis: a ring with no ends."""
    rings = []
    for k in range(segments):
        a = 2 * math.pi * k / segments
        c, s = math.cos(a), math.sin(a)
        rings.append([Vector((r * c, r * s, z)) for r, z in profile])
    return loft_loop(part, rings, tile, v_span=v_span)


def membrane(part, edge_a, edge_b, ns, nc, tile, thick=0.05):
    """A thin closed sheet between two edges (functions of 0..1 returning points): top grid, bottom grid (`thick`
    under it) and a rim. UV: s along the edges, t from edge_b (0) to edge_a (1)."""
    bm, uvl = part.bm, part.uv
    top, bot = [], []
    for i in range(ns + 1):
        s = i / ns
        a, b = edge_a(s), edge_b(s)
        rt, rb = [], []
        for j in range(nc + 1):
            p = b.lerp(a, j / nc)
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
    rim = [(i, 0) for i in range(ns)] + [(ns, j) for j in range(nc)] + \
          [(i, nc) for i in range(ns, 0, -1)] + [(0, j) for j in range(nc, 0, -1)]
    for k, (i, j) in enumerate(rim):
        i2, j2 = rim[(k + 1) % len(rim)]
        uvs = [(i / ns, j / nc), (i2 / ns, j2 / nc), (i2 / ns, j2 / nc), (i / ns, j / nc)]
        quad([top[i][j], top[i2][j2], bot[i2][j2], bot[i][j]], uvs)


def cylinder(part, p0, p1, r0, r1=None, n=8, tile=None, cap_tile=None, caps=(True, True), rings=2, ref=None):
    """A straight tube from p0 to p1, radius r0 to r1."""
    r1 = r0 if r1 is None else r1
    axis = (p1 - p0)
    if ref is None:
        ref = frame_of(axis)
    rs = []
    for k in range(rings):
        t = k / (rings - 1)
        rs.append(ring(p0.lerp(p1, t), axis, r0 + (r1 - r0) * t, n=n, ref=ref))
    return loft(part, rs, tile, cap_tile, caps)


def box(part, lo, hi, tile, cap_tile=None, taper=1.0):
    """An upright box from corner `lo` to corner `hi`; `taper` scales the top."""
    c = (lo + hi) / 2
    hx, hy = (hi.x - lo.x) / 2, (hi.y - lo.y) / 2

    def rect(z, k):
        return [Vector((c.x + sx * hx * k, c.y + sy * hy * k, z))
                for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    return loft(part, [rect(lo.z, 1.0), rect(hi.z, taper)], tile, cap_tile)


def tube_path(part, pts, radii, n=8, tile=None, cap_tile=None, caps=(True, True), subdiv=3):
    """A bent tube along points, a ring at each point (and `subdiv` between), radius from `radii`. Returns the
    along-the-path parameter (in segments) of each ring, for weights."""
    smooth = []
    params = []
    for i in range(len(pts) - 1):
        for s in range(subdiv):
            f = s / subdiv
            p = pts[i].lerp(pts[i + 1], f)
            r = radii[i] + (radii[i + 1] - radii[i]) * f
            smooth.append((p, r))
            params.append(i + f)
    smooth.append((pts[-1], radii[-1]))
    params.append(len(pts) - 1)
    rings_ = []
    prev_u = None
    for k, (p, r) in enumerate(smooth):
        a = smooth[max(k - 1, 0)][0]
        b = smooth[min(k + 1, len(smooth) - 1)][0]
        axis = (b - a).normalized()
        if prev_u is None:
            u, _ = frame_of(axis)
        else:
            u = (prev_u - axis * prev_u.dot(axis)).normalized()   # parallel transport: no twist
        v = axis.cross(u).normalized()
        prev_u = u
        rings_.append(ring(p, axis, r, n=n, ref=(u, v)))
    loft(part, rings_, tile, cap_tile, caps)
    return params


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
            while hits < 60:
                hit = tree.ray_cast(at, f.normal)
                if hit[0] is None:
                    break
                hits += 1
                at = hit[0] + f.normal * 1e-4
            if hits % 2:
                wrong += 1
    cut.free()
    return wrong, counted


def finish(part):
    """Turn every face of the part outwards, then count the ones still facing in (should be 0)."""
    bm = part.bm
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    # recalc_face_normals is not proof: fix any piece the ray test says is inside out
    wrong, counted = inside_out(bm)
    if wrong > counted // 2:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
        bm.normal_update()
        wrong, counted = inside_out(bm)
    return wrong, counted


# ---------------------------------------------------------------- the skinned mesh

def make_armature(name, bones):
    """bones: list of (name, head, tail, parent or None, z_vector, connect)."""
    arm_data = bpy.data.armatures.new(name)
    arm = bpy.data.objects.new(name, arm_data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for bname, head, tail, parent, zvec, connect in bones:
        eb = arm_data.edit_bones.new(bname)
        eb.head, eb.tail = head, tail
        eb.align_roll(zvec)
        if parent:
            eb.parent = arm_data.edit_bones[parent]
            eb.use_connect = connect
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def join_parts(name, parts, arm, material):
    """Every part to an object with its weights, all joined into one mesh skinned to `arm`. Returns the object and
    the inside-out count per part."""
    report = []
    objs = []
    for part in parts:
        wrong, counted = finish(part)
        report.append((part.name, wrong, counted))
        me = bpy.data.meshes.new(part.name)
        part.bm.to_mesh(me)
        ob = bpy.data.objects.new("part_" + part.name, me)
        bpy.context.scene.collection.objects.link(ob)
        if part.bone:
            vg = ob.vertex_groups.new(name=part.bone)
            vg.add(list(range(len(me.vertices))), 1.0, "REPLACE")
        else:
            groups = {}
            for v in me.vertices:
                for bname, w in part.weights(v.co).items():
                    if bname not in groups:
                        groups[bname] = ob.vertex_groups.new(name=bname)
                    if w > 0:
                        groups[bname].add([v.index], w, "REPLACE")
        me.materials.append(material)
        objs.append(ob)
        part.bm.free()
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    whole = bpy.context.view_layer.objects.active
    whole.name = name
    whole.data.name = name
    for poly in whole.data.polygons:
        poly.use_smooth = False
    whole.parent = arm
    mod = whole.modifiers.new("skin", "ARMATURE")
    mod.object = arm
    return whole, report


def bone_matrix(head, direction, zvec):
    """An armature-space bone matrix: Y along `direction`, Z as near `zvec` as it can be."""
    y = direction.normalized()
    x = y.cross(zvec).normalized()
    z = x.cross(y).normalized()
    m = Matrix((x, y, z)).transposed().to_4x4()
    m.translation = head
    return m


# ---------------------------------------------------------------- pictures (numpy) and the material

def vnoise(h, w, cells_y, cells_x, rng):
    """Smooth value noise in 0..1, h x w."""
    grid = rng.random((cells_y + 2, cells_x + 2))
    ys = np.linspace(0, cells_y, h)
    xs = np.linspace(0, cells_x, w)
    y0 = np.floor(ys).astype(int)
    x0 = np.floor(xs).astype(int)
    fy = (ys - y0)[:, None]
    fx = (xs - x0)[None, :]
    fy = fy * fy * (3 - 2 * fy)
    fx = fx * fx * (3 - 2 * fx)
    a = grid[y0][:, x0]
    b = grid[y0][:, x0 + 1]
    c = grid[y0 + 1][:, x0]
    d = grid[y0 + 1][:, x0 + 1]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def paint_atlas(painters, rng):
    """painters: list of (Tile, function(S, T, rng) -> (rgb, emission rgb or None)), S and T the tile's 0..1 grids
    (T up). Returns (colour, emission) arrays ATLAS x ATLAS x 4, row 0 at the bottom (Blender's order)."""
    col = np.zeros((ATLAS, ATLAS, 4), np.float32)
    col[..., :3] = 0.5
    col[..., 3] = 1
    emi = np.zeros((ATLAS, ATLAS, 4), np.float32)
    emi[..., 3] = 1
    for tile, fn in painters:
        x0, y0, w, h = tile.pixels()
        S, T = np.meshgrid((np.arange(w) + 0.5) / w, (np.arange(h) + 0.5) / h)
        # the tile's own 0..1 runs inside its padding, as Tile.uv does
        pw = PAD / w
        ph = PAD / h
        S = np.clip((S - pw) / (1 - 2 * pw), 0, 1)
        T = np.clip((T - ph) / (1 - 2 * ph), 0, 1)
        rgb, glow = fn(S, T, rng)
        col[y0:y0 + h, x0:x0 + w, :3] = np.clip(rgb, 0, 1)
        if glow is not None:
            emi[y0:y0 + h, x0:x0 + w, :3] = np.clip(glow, 0, 1)
    return col, emi


def to_image(name, arr, path):
    img = bpy.data.images.new(name, ATLAS, ATLAS, alpha=False)
    img.pixels.foreach_set(arr.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    img.pack()
    return img


def make_material(name, colour_img, glow_img):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = colour_img
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.85
    bsdf.inputs["Metallic"].default_value = 0.0
    if glow_img is not None:
        gtex = nodes.new("ShaderNodeTexImage")
        gtex.image = glow_img
        links.new(gtex.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 1.0
    return mat


def stack_action(arm, act):
    """Keep the action in an NLA track (so the exporter writes it) and leave none active."""
    arm.animation_data.action = act
    track = arm.animation_data.nla_tracks.new()
    track.name = act.name
    track.strips.new(act.name, int(act.frame_range[0]), act)
    arm.animation_data.action = None


def export(arm, whole, glb, blend):
    os.makedirs(os.path.dirname(glb), exist_ok=True)
    os.makedirs(os.path.dirname(blend), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    whole.select_set(True)
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_animations=True,
                              export_animation_mode="ACTIONS", export_skins=True, export_yup=True,
                              export_image_format="JPEG", export_jpeg_quality=85)
    tris = sum(len(p.vertices) - 2 for p in whole.data.polygons)
    return tris


def pictures(folder, stem, arm, act, views, frames, refs=()):
    """Workbench pictures with the painted colours: views = [(name, camera position, look-at, ortho size)], each at
    every frame in `frames`. refs: extra objects (scale references) made only for the pictures."""
    os.makedirs(folder, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.render.resolution_x = 900
    scene.render.resolution_y = 700
    world = bpy.data.worlds.new("w")
    world.color = (0.55, 0.5, 0.45)
    scene.world = world
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.clip_end = 2000
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    arm.animation_data.action = act
    for name, at, target, scale in views:
        for frame in frames:
            scene.frame_set(frame)
            cam.location = Vector(at)
            d = (Vector(target) - Vector(at)).normalized()
            cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
            cam_data.ortho_scale = scale
            scene.render.filepath = os.path.join(folder, "%s_%s_f%03d.png" % (stem, name, frame))
            bpy.ops.render.render(write_still=True)
            print("PICTURE", scene.render.filepath)
    arm.animation_data.action = None
